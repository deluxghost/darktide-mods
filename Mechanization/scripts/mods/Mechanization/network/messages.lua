local mod = get_mod("Mechanization")
local PlayerUnitStatus = require("scripts/utilities/attack/player_unit_status")
local Teleport = mod.load_module("players/teleport")
local Collision = mod.load_module("physics/collision")
local Platform = mod.load_module("players/platform")
local Interpolation = mod.load_module("network/interpolation")
local Configuration = mod.load_module("configuration")
local Surfaces = mod.load_module("physics/surfaces")
local Messages = {}

Messages.install = function (session)
	local VehicleNetwork = session.network
	local Registry = session.registry
	local Occupants = session.occupants
	local Boarding = session.boarding
	local Resources = session.resources

	local function finite (value)
		return type(value) == "number" and value == value and math.abs(value) < math.huge
	end

	local function available_player (peer)
		local player = Occupants.find_player(peer)
		local unit = player and player.player_unit
		if not unit or not ALIVE[unit] then
			return
		end
		local character = ScriptUnit.extension(unit, "unit_data_system"):read_component("character_state")
		if PlayerUnitStatus.is_disabled(character) or character.state_name == "dead" then
			return
		end
		return player
	end

	local function prepare_spawn (v, creator)
		local ignored_units = { [creator.player_unit] = true }
		local bots = {}
		for _, player in pairs(Managers.player:bot_players()) do
			local unit = player.player_unit
			if unit and ALIVE[unit] then
				ignored_units[unit] = true
				bots[#bots + 1] = { player = player, unit = unit }
			end
		end
		if not v.type.controller.can_spawn(v, session.vehicles, ignored_units) then
			return false
		end
		v.type.controller.pose(v)
		local overlapping = {}
		for _, bot in ipairs(bots) do
			local radius, height = Collision.character_size(bot.unit)
			if not Collision.outside(v, Unit.world_position(bot.unit, 1), radius, height) then
				overlapping[#overlapping + 1] = bot
			end
		end
		local positions, _, frames = session.dismount.departure(v, overlapping, session.vehicles, false)
		if not positions then
			return false
		end
		for _, bot in ipairs(overlapping) do
			Teleport.player(bot.player, positions[bot.unit], frames[bot.unit])
		end
		return true
	end

	session.receive_departure = function (sender, owner, positions, removing, drops, frames)
		if not VehicleNetwork.from_host(sender) then
			return
		end
		assert(type(owner) == "string" and type(removing) == "boolean", "Invalid vehicle departure")
		if positions == false then
			session.exiting = nil
			mod:echo(mod:localize("no_exit"))
			return
		end
		assert(type(positions) == "table", "Invalid departure positions")
		assert(type(drops) == "table", "Invalid departure descents")
		assert(type(frames) == "table", "Invalid departure platforms")
		for peer, frame in pairs(frames) do
			assert(positions[peer], "Missing departure platform position")
			Surfaces.validate(frame, finite)
		end
		for peer, speed in pairs(drops) do
			assert(positions[peer] and finite(speed) and speed > 0 and speed <= 20, "Invalid departure descent")
		end
		for peer, point in pairs(positions) do
			assert(type(peer) == "string", "Invalid departing peer")
			if point ~= false then
				assert(type(point) == "table" and #point == 3, "Invalid departure position")
				for index = 1, 3 do
					assert(finite(point[index]), "Invalid departure coordinate")
				end
			end
		end
		session.apply_departure(owner, positions, removing, drops, frames)
	end

	session.receive_leave = function (peer, dismount)
		if VehicleNetwork.is_host() then
			assert(type(dismount) == "boolean", "Invalid vehicle departure")
			session.leave_peer(peer, dismount)
		end
	end

	local function reject_spawn (peer, type_id, request_id, key, value)
		if peer ~= VehicleNetwork.local_peer() then
			VehicleNetwork.send("prepare", peer, type_id, false, request_id)
		end
		if key then
			VehicleNetwork.notice(peer, key, value)
		end
	end

	local function fail_spawn (peer, key)
		session.cancel_pending_spawn(peer)
		VehicleNetwork.notice(peer, key)
	end

	local function complete_spawn (peer, vehicle_type, command_account)
		if not VehicleNetwork.available() or not VehicleNetwork.is_host() or not VehicleNetwork.enabled() then
			session.cancel_pending_spawn(peer)
			return
		end
		if Occupants.find_peer(session.vehicles, peer) then
			session.cancel_pending_spawn(peer)
			return
		end
		local player = available_player(peer)
		if not player then
			session.cancel_pending_spawn(peer)
			return
		end
		if not Occupants.can_use_seat(vehicle_type.seats[1], player) then
			fail_spawn(peer, "ogryn_cannot_drive")
			return
		end
		local character = ScriptUnit.extension(player.player_unit, "unit_data_system"):read_component("character_state")
		if character.state_name ~= "walking" then
			fail_spawn(peer, "not_walking")
			return
		end
		local position = Unit.world_position(player.player_unit, 1)
		local yaw = Quaternion.yaw(Unit.world_rotation(player.player_unit, 1))
		local point = vehicle_type.controller.spawn_position(Managers.world:world("level_world"), position, yaw)
		if not point then
			fail_spawn(peer, "no_ground")
			return
		end
		local v = session.spawn(peer, vehicle_type, point, yaw)
		if not v then
			session.cancel_pending_spawn(peer)
			return
		end
		if not prepare_spawn(v, player) then
			session.remove(peer, false)
			fail_spawn(peer, "no_space")
			return
		end
		session.pending_spawns[peer] = nil
		if peer == VehicleNetwork.local_peer() then
			session.local_loading = nil
		end
		v.command_account = command_account
		session.activate(v)
		Occupants.add(v, 1, peer, session.clock)
		session.publish(v)
		return v
	end

	local function queue_spawn (peer, type_id, command_account, request_id, requester_ready)
		if not VehicleNetwork.is_host() then
			return
		end
		local local_request = peer == VehicleNetwork.local_peer()
		if not local_request and (not finite(request_id) or request_id < 1 or request_id % 1 ~= 0 or type(requester_ready) ~= "boolean") then
			return
		end
		if not VehicleNetwork.available() or not VehicleNetwork.enabled() or Occupants.find_peer(session.vehicles, peer) then
			return reject_spawn(peer, type_id, request_id)
		end
		local pending = session.pending_spawns[peer]
		if pending then
			if local_request or pending.request_id == request_id then
				return VehicleNetwork.notice(peer, "already_loading")
			end
			return reject_spawn(peer, type_id, request_id, "already_loading")
		end
		local vehicle_type = assert(Registry.by_id[type_id], "Unknown vehicle type")
		local player = available_player(peer)
		if not player then
			return reject_spawn(peer, type_id, request_id)
		end
		if not Occupants.can_use_seat(vehicle_type.seats[1], player) then
			return reject_spawn(peer, type_id, request_id, "ogryn_cannot_drive")
		end
		local character = ScriptUnit.extension(player.player_unit, "unit_data_system"):read_component("character_state")
		if character.state_name ~= "walking" then
			return reject_spawn(peer, type_id, request_id, "not_walking")
		end
		local host_ready = Resources.request(type_id)
		session.pending_spawns[peer] = {
			type_id = type_id,
			command_account = command_account,
			started_at = session.clock,
			request_id = request_id,
			requester_ready = requester_ready,
		}
		if not local_request then
			-- The command carries the requester's pinned readiness, not the host's previous cache.
			session.set_peer_ready(peer, type_id, requester_ready)
		end
		VehicleNetwork.send("prepare", "others", type_id)
		if host_ready and (local_request or requester_ready) then
			return complete_spawn(peer, vehicle_type, command_account)
		end
		if local_request then
			session.local_loading = { type_id = type_id, started_at = session.clock }
		end
	end

	session.update_pending_spawns = function ()
		if not VehicleNetwork.available() or not VehicleNetwork.is_host() or not VehicleNetwork.enabled() then
			return
		end
		for peer, request in pairs(session.pending_spawns) do
			local player = available_player(peer)
			if not player or Occupants.find_peer(session.vehicles, peer) or session.clock - request.started_at >= session.prepare_timeout then
				session.cancel_pending_spawn(peer)
			elseif Resources.is_ready(request.type_id) and (peer == VehicleNetwork.local_peer() or request.requester_ready) then
				local vehicle_type = Registry.by_id[request.type_id]
				if vehicle_type then
					complete_spawn(peer, vehicle_type, request.command_account)
				else
					session.cancel_pending_spawn(peer)
				end
			end
		end
	end

	session.receive_prepare = function (sender, type_id, loading, request_id)
		if not VehicleNetwork.available() or not VehicleNetwork.enabled() or not VehicleNetwork.from_host(sender) then
			return
		end
		assert(Registry.by_id[type_id], "Unknown vehicle type")
		assert(loading == nil or type(loading) == "boolean", "Invalid prepare flag")
		if loading == false then
			local request = session.local_loading
			if request and request.type_id == type_id and request.request_id == request_id then
				session.local_loading = nil
			end
			return
		end
		if Resources.request(type_id) then
			session.report_ready(type_id)
		end
	end

	session.receive_ready = function (peer, type_id, ready, request_id)
		if not VehicleNetwork.available() or not VehicleNetwork.is_host() or not VehicleNetwork.enabled() then
			return
		end
		if not Registry.by_id[type_id] or type(ready) ~= "boolean" then
			return
		end
		if request_id ~= nil and (not finite(request_id) or request_id < 1 or request_id % 1 ~= 0) then
			return
		end
		session.set_peer_ready(peer, type_id, ready)
		local pending = session.pending_spawns[peer]
		if pending and pending.type_id == type_id then
			if ready then
				if pending.request_id == request_id then
					pending.requester_ready = true
				end
			elseif request_id == nil or pending.request_id == request_id then
				pending.requester_ready = false
			end
		end
	end

	session.receive_select = function (peer, type_id, request_id, ready)
		return queue_spawn(peer, type_id, nil, request_id, ready)
	end

	session.receive_command = function (peer, type_id, request_id, ready)
		if not VehicleNetwork.is_host() then
			return
		end
		local player = available_player(peer)
		if not player then
			return reject_spawn(peer, type_id, request_id)
		end
		local account = player:account_id()
		local departed = session.last_departures[account]
		local remaining = departed and departed + Configuration.cooldown() - session.clock or 0
		if remaining > 0 then
			return reject_spawn(peer, type_id, request_id, "spawn_wait", math.ceil(remaining))
		end
		return queue_spawn(peer, type_id, account, request_id, ready)
	end

	session.receive_board = function (peer, owner)
		if not VehicleNetwork.enabled() or not VehicleNetwork.available() or not VehicleNetwork.is_host() then
			return
		end
		assert(type(owner) == "string", "Invalid vehicle owner")
		local v = session.vehicles[owner]
		local player = available_player(peer)
		if not v or not player or Occupants.find_peer(session.vehicles, peer) then
			return
		end
		if not session.is_peer_ready(peer, v.type.id) then
			return
		end
		if Boarding.target(session.vehicles, player) ~= v then
			return
		end
		local index = Occupants.free_seat(v, player)
		if index then
			Occupants.add(v, index, peer, session.clock)
			session.publish(v)
		end
	end

	session.receive_switch = function (peer)
		if not VehicleNetwork.available() or not VehicleNetwork.is_host() or not VehicleNetwork.enabled() then
			return
		end
		local v, occupant = Occupants.find_peer(session.vehicles, peer)
		if not occupant or not available_player(peer) then
			return
		end
		local index = Occupants.next_seat(v, occupant)
		if index then
			Occupants.switch(v, occupant, index)
			session.publish(v)
		end
	end

	session.receive_input = function (peer, input)
		if not VehicleNetwork.is_host() then
			return
		end
		assert(type(input) == "table" and type(input.axes) == "table", "Invalid vehicle controls")
		assert(finite(input.yaw) and finite(input.pitch) and math.abs(input.pitch) <= math.pi, "Invalid vehicle aim")
		assert(type(input.actions) == "table", "Invalid vehicle actions")
		local v, occupant = Occupants.find_peer(session.vehicles, peer)
		if occupant then
			assert(type(input.seat) == "number" and input.seat % 1 == 0, "Invalid input seat")
			if input.seat ~= occupant.index then
				return
			end
			for axis in pairs(input.axes) do
				assert(v.type.controls[axis], "Unknown vehicle control axis")
			end
			for axis in pairs(v.type.controls) do
				assert(finite(input.axes[axis]) and math.abs(input.axes[axis]) <= 1, "Invalid vehicle control axis: " .. axis)
			end
			for action, pressed in pairs(input.actions) do
				assert(v.type.actions[action] and type(pressed) == "boolean", "Invalid vehicle action")
			end
			occupant.input = input
			occupant.input_time = session.clock
			if occupant.platform then
				Platform.receive_input(v, occupant, input.platform, finite)
			end
			if v.type.receive_input then
				v.type.receive_input(v, occupant, input)
			end
		end
	end

	local PENDING_VEHICLE_TIMEOUT = 15

	local function apply_state (owner, vehicle_type, data, released)
		local v = session.vehicles[owner]
		assert(not v or v.type == vehicle_type, "Vehicle type changed without departure")
		if v then
			for key, value in pairs(v.config) do
				assert(data.config[key] == value, "Vehicle configuration changed without departure")
			end
		end
		if not v then
			local pending = session.pending_vehicles[owner]
			if pending and data.time < pending.data.time then
				return
			end
			if Resources.request(vehicle_type.id) then
				v = session.spawn(owner, vehicle_type, Vector3(unpack(data.p)), data.yaw, data.config)
			end
			if not v then
				session.pending_vehicles[owner] = {
					type_id = vehicle_type.id,
					data = data,
					released = released,
					updated_at = session.clock,
				}
				return
			end
			session.pending_vehicles[owner] = nil
			session.activate(v)
		end
		if v then
			if owner == VehicleNetwork.local_peer() then
				session.local_loading = nil
			end
			Interpolation.receive(v, data, session.clock)
			v.health.remaining = data.health
			if v.type.receive_state then
				v.type.receive_state(v, data.state, session.clock)
			end
			Occupants.receive(v, data.seats, session.clock, released and VehicleNetwork.local_peer())
		end
	end

	session.materialize_pending_vehicles = function ()
		if not VehicleNetwork.available() or not VehicleNetwork.enabled() or VehicleNetwork.is_host() then
			return
		end
		for owner, pending in pairs(session.pending_vehicles) do
			if session.clock - pending.updated_at >= PENDING_VEHICLE_TIMEOUT then
				session.pending_vehicles[owner] = nil
			elseif Resources.is_ready(pending.type_id) then
				apply_state(owner, Registry.by_id[pending.type_id], pending.data, pending.released)
			end
		end
	end

	session.receive_state = function (sender, owner, data)
		if not VehicleNetwork.available() or not VehicleNetwork.enabled() or not VehicleNetwork.from_host(sender) then
			return
		end
		assert(type(owner) == "string", "Invalid vehicle owner")
		assert(type(data) == "table" and type(data.p) == "table" and #data.p == 3 and finite(data.yaw), "Invalid vehicle state")
		assert(finite(data.time), "Invalid vehicle snapshot time")
		local vehicle_type = assert(Registry.by_id[data.type], "Unknown vehicle type")
		assert(data.ground == false or type(data.ground) == "table", "Invalid vehicle ground frame")
		if data.ground then
			Surfaces.validate(data.ground, finite)
			assert(vehicle_type.controller.support_height and finite(data.ground.yaw), "Invalid grounded vehicle")
			assert(type(data.ground.normal) == "table" and #data.ground.normal == 3, "Invalid platform normal")
			for index = 1, 3 do
				assert(finite(data.ground.normal[index]), "Invalid platform normal coordinate")
			end
		end
		Configuration.validate(data.type, data.config)
		assert(finite(data.health) and data.health >= 0 and data.health <= data.config.health, "Invalid vehicle health")
		for index = 1, 3 do
			assert(finite(data.p[index]), "Invalid vehicle vector")
		end
		vehicle_type.validate_state(data.state, finite)
		local peers = data.seats
		assert(type(peers) == "table" and #peers == #vehicle_type.seats and peers[1] == owner, "Invalid vehicle seats")
		local seen = {}
		for _, peer in ipairs(peers) do
			assert(peer == false or type(peer) == "string", "Invalid vehicle occupant")
			assert(peer == false or not seen[peer], "Duplicate vehicle occupant")
			if peer then
				seen[peer] = true
			end
		end
		assert(type(data.platforms) == "table" and #data.platforms == #vehicle_type.seats, "Invalid platform snapshot")
		for index, state in ipairs(data.platforms) do
			if state then
				assert(vehicle_type.seats[index].platform and state.peer == peers[index], "Invalid platform occupant")
				assert(type(state.p) == "table" and #state.p == 3 and type(state.v) == "table" and #state.v == 3, "Invalid platform state")
				for axis = 1, 3 do
					assert(finite(state.p[axis]) and finite(state.v[axis]), "Invalid platform vector")
				end
			end
		end
		local departure = session.exiting
		local released = departure and departure.owner == owner and departure.released
		if released and owner == VehicleNetwork.local_peer() then
			return
		end
		apply_state(owner, vehicle_type, data, released)
	end

	session.receive_event = function (sender, owner, event)
		if not VehicleNetwork.available() or not VehicleNetwork.from_host(sender) then
			return
		end
		assert(type(owner) == "string", "Invalid vehicle owner")
		local v = session.vehicles[owner]
		if v then
			assert(v.type.receive_event, "Vehicle type has no events")
			v.type.receive_event(v, event, finite)
		end
	end
end

return Messages
