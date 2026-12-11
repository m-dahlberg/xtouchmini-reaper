-- Which automation lane, if any, should the fader be driving?
--
-- Selecting a lane in the arrange view hands the fader over from the track's
-- volume to that lane's parameter. The daemon then writes the parameter with
-- the same OSC address the encoders use, so the track's automation mode
-- (touch, latch, write) records it exactly as moving the volume fader would.
--
-- Two kinds of lane can be driven:
--
--   fxparam   written like an encoder: /track/N/fx/F/fxparam/P/value
--   send      a send's volume: /track/N/send/S/volume
--
-- The track's own volume lane is already what the fader drives. Pan, mute,
-- send pan/mute, take and input-FX lanes are left alone: the fader stays on
-- volume, and the lane's name is returned second so the panel can say why.
--
-- Verified against REAPER: Envelope_GetParentTrack returns (track, fx, param)
-- for an FX lane and (track, -1, -1) for a built-in or send one, and a send
-- lane is identified by P_ENV:<VOLENV on the send, which compares equal to
-- the selected envelope and does not create a lane by being asked.

local volume = require "xt.volume"

local M = {}

local MASTER = 0

--- The selected lane as {track, fx, param, name, value, text}, or nil.
-- Second result: the name of a selected lane that cannot be driven, or nil.
-- `api` is the reaper table; a parameter so a stub can stand in for it.
function M.selected(api)
    api = api or reaper
    local env = api.GetSelectedEnvelope(0)
    if not env then return nil end

    local _, name = api.GetEnvelopeName(env)
    name = type(name) == "string" and name or "automation lane"

    local track, fx, param = api.Envelope_GetParentTrack(env)
    -- No track: a take envelope.
    if not track then return nil, name end

    local number = math.floor(api.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER"))
    -- REAPER numbers the master -1; OSC and GetFocusedFX2 call it 0.
    if number < 0 then number = MASTER end

    -- fx < 0: not an FX lane. Volume, pan, mute -- or a send's.
    if type(fx) ~= "number" or fx < 0 then
        for i = 0, api.GetTrackNumSends(track, 0) - 1 do
            if api.GetTrackSendInfo_Value(track, 0, i, "P_ENV:<VOLENV") == env then
                local level = volume.gain_to_slider(
                    api.GetTrackSendInfo_Value(track, 0, i, "D_VOL"))
                return {kind = "send", track = number, send = i,
                        name = name, value = level,
                        text = volume.slider_to_text(level)}, nil
            end
        end
        return nil, name
    end

    -- Input-FX indices carry a flag bit the OSC addresses cannot express.
    if fx >= 0x1000000 or type(param) ~= "number" or param < 0 then
        return nil, name
    end
    -- Wet and bypass lanes report a parameter index past the real ones. The
    -- round trip is what proves the indices really name this envelope.
    if param >= api.TrackFX_GetNumParams(track, fx)
       or api.GetFXEnvelope(track, fx, param, false) ~= env then
        return nil, name
    end

    local _, text = api.TrackFX_GetFormattedParamValue(track, fx, param, "")
    return {
        kind = "fxparam",
        track = number,
        fx = fx,
        param = param,
        name = name,
        value = api.TrackFX_GetParamNormalized(track, fx, param),
        text = type(text) == "string" and text or "",
    }, nil
end

return M
