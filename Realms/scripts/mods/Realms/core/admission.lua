local mod = get_mod("Realms")
local DisconnectReason = mod:io_dofile("Realms/scripts/mods/Realms/protocol/disconnect_reason")

local Admission = {}
local MODES = {public = true, private = true, locked = true}
local visibility = mod:get("room_visibility")

function Admission.mode()
	return visibility
end

function Admission.set_visibility(mode)
	local previous_mode = visibility

	if not MODES[mode] then
		mod:set("room_visibility", previous_mode)

		return false, "Room visibility must be public, private or locked"
	end

	visibility = mode
	mod:set("room_visibility", mode)

	local applied, apply_error = mod._session.apply_settings()

	if not applied then
		visibility = previous_mode
		mod:set("room_visibility", previous_mode)

		return false, apply_error
	end

	mod._steam.settings_changed()
	mod._eos.settings_changed()

	return true
end

function Admission.authorize(origin, invite_code)
	local mode = Admission.mode()

	if mode == "locked" then
		return false, DisconnectReason.SERVER_LOCKED
	end
	if not origin or not origin.transport then
		return false, DisconnectReason.CLIENT_DATA_REJECTED
	end
	if origin.transport == "eos" and not mod:get("enable_crossplay") then
		return false, DisconnectReason.EOS_CONNECTION_FAILED
	end
	if mode == "public" or origin.transport == "ip" then
		return true
	end
	if origin.transport == "steam" then
		return origin.steam_friend == true, DisconnectReason.FRIEND_REQUIRED
	end
	if origin.transport == "eos" then
		local expected = mod._eos and mod._eos.host_code()

		if expected and invite_code == expected then
			return true
		end

		return false, DisconnectReason.INVITE_REQUIRED
	end

	return false, DisconnectReason.CLIENT_DATA_REJECTED
end

return Admission
