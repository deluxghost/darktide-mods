local mod = get_mod("Realms")
local RoomMetadata = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_metadata")
local RoomDifficulty = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_difficulty")
local MechanismContext = mod:io_dofile("Realms/scripts/mods/Realms/protocol/mechanism_context")
local SessionTicket = mod:io_dofile("Realms/scripts/mods/Realms/protocol/session_ticket")
local Binary = mod:io_dofile("Realms/scripts/mods/Realms/runtime/binary")
local Havoc = require("scripts/utilities/havoc")
local RoomRegion = mod:io_dofile("Realms/scripts/mods/Realms/core/room_region")

local Directory = {}

function Directory.snapshot(connection)
	local accepted, context_error = MechanismContext.host_context()

	if not accepted then
		return nil, context_error
	end

	local data = Managers.mechanism:mechanism_data()
	local challenge = data.challenge
	local resistance = data.resistance
	local group_challenge, group_resistance = challenge, resistance
	local difficulty = Managers.state and Managers.state.difficulty

	if difficulty then
		challenge = challenge or difficulty:get_initial_challenge()
		resistance = resistance or difficulty:get_initial_resistance()
		if group_challenge == nil and group_resistance == nil then
			group_challenge, group_resistance = challenge, resistance
		end
	end

	local havoc

	if type(data.havoc_data) == "string" then
		local parsed, result = pcall(Havoc.parse_data, data.havoc_data)

		if parsed and type(result) == "table" then
			havoc = result
		end
	end

	local havoc_rank = havoc and havoc.havoc_rank
	if type(havoc_rank) ~= "number" or not (havoc_rank > -math.huge and havoc_rank < math.huge) then
		havoc_rank = nil
	end

	return RoomMetadata.encode({
		room_id = connection:host() .. ":" .. tostring(connection:session_seed()),
		room_name = mod:get("room_name"),
		steam_id = accepted.steam_host_id,
		mission_name = accepted.mission_name,
		circumstance_name = data.circumstance_name,
		challenge = challenge,
		resistance = resistance,
		havoc_rank = havoc_rank,
		difficulty_group = RoomDifficulty.classify(group_challenge, group_resistance, data.havoc_data ~= nil, havoc_rank),
		session_protocol = SessionTicket.PROTOCOL_VERSION,
		native_wire = Binary.wire_version(),
		mission_context = {
			side_mission = data.side_mission,
			havoc_circumstances = havoc and havoc.circumstances or {},
		},
		region = RoomRegion.current(),
		phase = accepted.preparation_phase,
		players = table.size(connection:connected_peers()) + 1,
		max_players = connection:max_members(),
		password_required = connection:password_required(),
		joinable = connection:accepting_connections(),
		compat_tags = mod._compat_tags.current(),
	})
end

local function version_mismatch(remote_version, local_version)
	return RoomMetadata.valid_protocol_version(remote_version) and RoomMetadata.valid_protocol_version(local_version)
		and remote_version ~= local_version
end

function Directory.protocol_mismatch(room)
	return version_mismatch(room.session_protocol, SessionTicket.PROTOCOL_VERSION)
		or RoomMetadata.valid_protocol_version(room.native_wire) and version_mismatch(room.native_wire, Binary.wire_version())
end

function Directory.decode(remote, payload)
	local room, decode_error = RoomMetadata.decode(payload)

	if not room then
		return nil, decode_error
	end

	room.remote = remote
	room.protocol_mismatch = Directory.protocol_mismatch(room)

	return room
end

return Directory
