local mod = get_mod("Mechanization")
local Registry = mod.load_module("vehicles/registry")
local Configuration = mod.load_module("configuration")
local VehicleNetwork = mod.load_module("network/transport")
local Occupants = mod.load_module("players/occupants")
local Boarding = mod.load_module("players/boarding")
local Interaction = mod.load_module("players/interaction")
local Health = mod.load_module("vehicles/health")
local Dismount = mod.load_module("physics/dismount")
local Teleport = mod.load_module("players/teleport")
local Airdrop = mod.load_module("players/airdrop")
local Messages = mod.load_module("network/messages")
local PlayerUnitStatus = require("scripts/utilities/attack/player_unit_status")
local Platform = mod.load_module("players/platform")
local Interpolation = mod.load_module("network/interpolation")
local MovingGround = mod.load_module("physics/moving_ground")
local MovingObstacles = mod.load_module("physics/moving_obstacles")
local Resources = mod.load_module("resources")
local Session = {
	vehicles = {},
	pending_spawns = {},
	pending_vehicles = {},
	peer_ready = {},
	local_loading = nil,
	last_departures = {},
	clock = 0,
	prepare_timeout = 60,
	request_id = 0,
	network_elapsed = 0,
	registry = Registry,
	network = VehicleNetwork,
	occupants = Occupants,
	boarding = Boarding,
	interaction = Interaction,
	health = Health,
	dismount = Dismount,
	resources = Resources,
}
local Contacts = mod.load_module("physics/contacts")
local NETWORK_INTERVAL = 0.05

local function snapshot (v)
	local position = v.position:unbox()
	local platforms = {}
	for index = 1, #v.type.seats do
		platforms[index] = v.occupants[index] and Platform.snapshot(v.occupants[index]) or false
	end
	return {
		time = Session.clock,
		type = v.type.id,
		p = { position.x, position.y, position.z },
		yaw = v.yaw,
		ground = MovingGround.snapshot(v),
		seats = Occupants.snapshot(v),
		platforms = platforms,
		health = v.health:current_health(),
		config = v.config,
		state = v.type.snapshot(v, Session.clock),
	}
end

Session.publish = function (v)
	VehicleNetwork.send("state", "others", v.peer, snapshot(v))
end

Session.spawn = function (peer, vehicle_type, position, yaw, config)
	local player = Occupants.find_player(peer)
	if not player or not player.player_unit or not ALIVE[player.player_unit] then
		return
	end
	config = config or Configuration.read(vehicle_type.id)
	Configuration.validate(vehicle_type.id, config)
	local world = Managers.world:world("level_world")
	local v = vehicle_type.controller.create(world, position, yaw)
	v.type = vehicle_type
	v.particle_group = Resources.particle_group(vehicle_type.id, world)
	v.config = table.clone(config)
	if vehicle_type.configure then
		vehicle_type.configure(v)
	end
	v.peer = peer
	v.occupants = {}
	Health.attach(v, VehicleNetwork)
	Session.vehicles[peer] = v
	vehicle_type.controller.pose(v)
	return v
end

Session.activate = function (v)
	if v.type.controller.activate then
		v.type.controller.activate(v)
	end
end

Session.local_vehicle = function ()
	return Occupants.find_peer(Session.vehicles, VehicleNetwork.local_peer())
end

Session.for_unit = function (unit)
	return Occupants.for_unit(Session.vehicles, unit)
end

Session.protected = function (unit)
	local _, occupant = Session.for_unit(unit)
	return occupant and occupant.seat.protected
end

Session.personal_weapons = Occupants.personal_weapons

Session.remove = function (peer, dismount)
	local v = Session.vehicles[peer]
	if not v then
		return
	end
	if VehicleNetwork.is_host() and v.command_account then
		Session.last_departures[v.command_account] = Session.clock
	end
	local seated = {}
	for _, occupant in pairs(v.occupants) do
		if VehicleNetwork.is_host() or occupant.peer == VehicleNetwork.local_peer() then
			seated[#seated + 1] = occupant
		end
	end
	local positions, drops, frames
	if dismount then
		positions, drops, frames = Dismount.departure(v, seated, Session.vehicles, true)
	end
	Session.vehicles[peer] = nil
	for index, occupant in pairs(v.occupants) do
		local local_occupant = occupant.peer == VehicleNetwork.local_peer()
		local position = positions and positions[occupant.peer]
		Occupants.remove(v, index)
		if position and (VehicleNetwork.is_host() or local_occupant) then
			if drops[occupant.peer] then
				Airdrop.teleport(occupant.player, position, drops[occupant.peer], frames[occupant.peer])
			else
				Teleport.player(occupant.player, position, frames[occupant.peer])
			end
		end
	end
	Health.detach(v)
	v.type.controller.destroy(v)
	ScriptUnit.remove_unit(v.unit)
end

Session.leave_peer = function (peer, dismount)
	local v, occupant = Occupants.find_peer(Session.vehicles, peer)
	if not v then
		return true
	end
	local removing = peer == v.peer
	local positions = {}
	local drops = {}
	local frames = {}
	if dismount then
		local departing = { occupant }
		if removing then
			departing = {}
			for _, seated in pairs(v.occupants) do
				departing[#departing + 1] = seated
			end
		end
		positions, drops, frames = Dismount.departure(v, departing, Session.vehicles, removing)
		if not positions then
			if peer == VehicleNetwork.local_peer() then
				mod:echo(mod:localize("no_exit"))
			elseif VehicleNetwork.is_host() then
				VehicleNetwork.send("departure", peer, v.peer, false, false)
			end
			return false
		end
	end
	if removing then
		for _, seated in pairs(v.occupants) do
			positions[seated.peer] = positions[seated.peer] or false
		end
	else
		positions[peer] = positions[peer] or false
	end
	if VehicleNetwork.is_host() then
		VehicleNetwork.send("departure", "others", v.peer, positions, removing, drops, frames)
	end
	Session.apply_departure(v.peer, positions, removing, drops, frames)
	if VehicleNetwork.is_host() and not removing then
		Session.publish(v)
	end
	return true
end

Session.is_peer_ready = function (peer, type_id)
	if peer == VehicleNetwork.local_peer() then
		return Resources.is_ready(type_id)
	end
	local ready = Session.peer_ready[peer]
	return ready ~= nil and ready[type_id] == true
end

Session.set_peer_ready = function (peer, type_id, state)
	if not state then
		local ready = Session.peer_ready[peer]
		if ready then
			ready[type_id] = nil
		end
		return
	end
	local ready = Session.peer_ready[peer]
	if not ready then
		ready = {}
		Session.peer_ready[peer] = ready
	end
	ready[type_id] = true
end

Session.report_ready = function (type_id)
	local request = Session.local_loading
	local request_id = request and request.type_id == type_id and request.request_id or nil
	VehicleNetwork.send("ready", "host", type_id, true, request_id)
end

Session.cancel_pending_spawn = function (peer, disconnected)
	local request = Session.pending_spawns[peer]
	if not request then
		return
	end
	Session.pending_spawns[peer] = nil
	if peer == VehicleNetwork.local_peer() then
		Session.local_loading = nil
	elseif VehicleNetwork.is_host() and not disconnected then
		VehicleNetwork.send("prepare", peer, request.type_id, false, request.request_id)
	end
end

Session.peer_left = function (peer)
	Session.cancel_pending_spawn(peer, true)
	Session.peer_ready[peer] = nil
	Session.pending_vehicles[peer] = nil
	Session.leave_peer(peer, false)
end

Session.apply_departure = function (owner, positions, removing, drops, frames)
	if removing then
		Session.pending_vehicles[owner] = nil
	end
	local v = Session.vehicles[owner]
	if removing then
		Session.remove(owner, false)
	elseif v then
		for index, occupant in pairs(v.occupants) do
			if positions[occupant.peer] ~= nil then
				Occupants.remove(v, index)
			end
		end
	end
	local local_peer = VehicleNetwork.local_peer()
	for peer, point in pairs(positions) do
		if peer == local_peer then
			Session.exiting = nil
		end
		if point and (VehicleNetwork.is_host() or peer == local_peer) then
			local player = Occupants.find_player(peer)
			if player and player.player_unit and ALIVE[player.player_unit] then
				if drops and drops[peer] then
					Airdrop.teleport(player, point, drops[peer], frames and frames[peer])
				else
					Teleport.player(player, point, frames and frames[peer])
				end
			end
		end
	end
end

Session.eject = function (peer, dismount)
	if VehicleNetwork.is_host() then
		Session.leave_peer(peer, dismount)
	elseif peer == VehicleNetwork.local_peer() then
		if Session.exiting then
			return
		end
		local v = Session.local_vehicle()
		if not v then
			return
		end
		local departure = { owner = v.peer, released = not dismount }
		Session.exiting = departure
		VehicleNetwork.send("leave", "host", dismount)
		if not dismount and v then
			Session.apply_departure(v.peer, { [peer] = false }, peer == v.peer)
			Session.exiting = departure
		end
	end
end

Session.command = function (index, extra, from_command)
	if not index then
		local lines = { mod:localize("vehicle_list") }
		for number, vehicle_type in ipairs(Registry.list) do
			lines[#lines + 1] = string.format("%d. %s", number, mod:localize(vehicle_type.name))
		end
		lines[#lines + 1] = mod:localize("vehicle_create_hint")
		mod:echo("%s", table.concat(lines, "\n"))
		return
	end
	if Session.local_vehicle() or Session.exiting then
		mod:echo(mod:localize("already_boarded"))
		return
	end
	if Session.local_loading or Session.pending_spawns[VehicleNetwork.local_peer()] then
		mod:echo(mod:localize("already_loading"))
		return
	end
	if VehicleNetwork.is_host() and not VehicleNetwork.enabled() then
		mod:echo(mod:localize("creation_disabled"))
		return
	end
	if not VehicleNetwork.available() then
		mod:echo(mod:localize("mission_required"))
		return
	end
	local number = tonumber(index)
	local vehicle_type = number and Registry.list[number]
	if extra or not vehicle_type then
		mod:echo(mod:localize("invalid_vehicle"))
		return
	end
	local player = Managers.player:local_player(1)
	if player and player.player_unit and not Occupants.can_use_seat(vehicle_type.seats[1], player) then
		mod:echo(mod:localize("ogryn_cannot_drive"))
		return
	end
	if VehicleNetwork.is_host() then
		local create = from_command and Session.receive_command or Session.receive_select
		create(VehicleNetwork.local_peer(), vehicle_type.id)
	elseif not VehicleNetwork.host_enabled then
		mod:echo(mod:localize("creation_disabled"))
		VehicleNetwork.refresh()
	else
		Session.request_id = Session.request_id + 1
		Session.local_loading = { type_id = vehicle_type.id, started_at = Session.clock, request_id = Session.request_id }
		local ready = Resources.request(vehicle_type.id)
		if not VehicleNetwork.send(from_command and "select" or "create", "host", vehicle_type.id, Session.request_id, ready) then
			Session.local_loading = nil
		end
	end
end

Session.send_all = function (recipient)
	local prepared = {}
	for peer, v in pairs(Session.vehicles) do
		if not prepared[v.type.id] then
			prepared[v.type.id] = true
			VehicleNetwork.send("prepare", recipient, v.type.id)
		end
		VehicleNetwork.send("state", recipient, peer, snapshot(v))
	end
	for _, request in pairs(Session.pending_spawns) do
		if not prepared[request.type_id] then
			prepared[request.type_id] = true
			VehicleNetwork.send("prepare", recipient, request.type_id)
		end
	end
end

Session.cleanup = function (dismount, immediate_release)
	Session.exiting = nil
	Session.local_loading = nil
	table.clear(Session.pending_spawns)
	table.clear(Session.pending_vehicles)
	table.clear(Session.peer_ready)
	Interaction.reset()
	Boarding.reset()
	if not dismount then
		table.clear(Airdrop.units)
	end
	local destroyed = false
	for peer in pairs(Session.vehicles) do
		Session.remove(peer, dismount)
		destroyed = true
	end
	-- Defer package release past the current physics/scene-query frame whenever
	-- vehicle units were just destroyed in this tick.
	Resources.release_all(destroyed, immediate_release)
end

Session.stop = function (exit_game)
	if VehicleNetwork.available() then
		if VehicleNetwork.is_host() then
			VehicleNetwork.publish("others", false)
		elseif Session.local_vehicle() then
			VehicleNetwork.send("leave", "host", true)
		end
	end
	Session.cleanup(true, exit_game == true)
	VehicleNetwork.host_enabled = false
	Session.running = false
end

Session.settings_changed = function ()
	if not VehicleNetwork.available() or not VehicleNetwork.is_host() then
		return
	end
	VehicleNetwork.publish("others", mod:get("enabled"))
	if not mod:get("enabled") then
		Session.cleanup(true, false)
	end
end

local function read_local_input (v, occupant)
	local orientation = occupant.player:get_orientation()
	local input = Managers.input:get_input_service("Ingame")
	local blocked = Managers.ui:using_input()
	local axes = {}
	for axis, bindings in pairs(v.type.controls) do
		if blocked then
			axes[axis] = 0
		else
			local positive, negative = input:get(bindings[1]), input:get(bindings[2])
			positive = type(positive) == "boolean" and (positive and 1 or 0) or positive
			negative = type(negative) == "boolean" and (negative and 1 or 0) or negative
			axes[axis] = positive - negative
		end
	end
	local actions = {}
	for _, action in ipairs(occupant.seat.actions) do
		if Occupants.action_owner(v, action) == occupant then
			local binding = Occupants.action_binding(v, occupant, action)
			actions[action] = not blocked and not not input:get(binding)
		end
	end
	return {
		seat = occupant.index,
		platform = Platform.snapshot(occupant),
		axes = axes,
		yaw = orientation.yaw,
		pitch = (orientation.pitch + math.pi) % (math.pi * 2) - math.pi,
		actions = actions,
	}
end

local function send_local_input (v, occupant, input, transmit)
	local edge_actions = v.type.edge_actions
	if not edge_actions then
		if transmit then
			VehicleNetwork.send("input", "host", input)
		end
		return
	end
	local sent = occupant.sent_edge_actions or {}
	for action in pairs(edge_actions) do
		-- Deliver both transitions between periodic samples, so a short tap is not lost.
		transmit = transmit or (input.actions[action] == true) ~= (sent[action] == true)
	end
	if transmit and VehicleNetwork.send("input", "host", input) then
		for action in pairs(edge_actions) do
			sent[action] = input.actions[action] == true
		end
		occupant.sent_edge_actions = sent
	end
end

local function emit_event (v, event)
	VehicleNetwork.send("event", "others", v.peer, event)
end

local function update_local (dt, transmit)
	local mine, occupant = Session.local_vehicle()
	local player = Managers.player:local_player(1)
	local blocked = Managers.ui:using_input() or Session.exiting ~= nil
	Boarding.vehicle = not mine and not blocked and VehicleNetwork.enabled() and Boarding.target(Session.vehicles, player) or nil
	local input_service = Managers.input:get_input_service("Ingame")
	local context = mine
	if Boarding.vehicle and Occupants.free_seat(Boarding.vehicle, player) then
		context = Boarding.vehicle
	end
	local gesture = Interaction.update(
		player and player.player_unit, context, input_service:get("interact_hold"), blocked, dt
	)
	if mine then
		if gesture == "hold" then
			Session.eject(occupant.peer, true)
			return
		end
		if gesture == "tap" and not occupant.seat.movement then
			if VehicleNetwork.is_host() then
				Session.receive_switch(occupant.peer)
			else
				VehicleNetwork.send("switch", "host")
			end
		end
		local input = read_local_input(mine, occupant)
		if VehicleNetwork.is_host() then
			Session.receive_input(occupant.peer, input)
		else
			send_local_input(mine, occupant, input, transmit)
		end
	elseif Boarding.vehicle and gesture == "hold" then
		if VehicleNetwork.is_host() then
			Session.receive_board(VehicleNetwork.local_peer(), Boarding.vehicle.peer)
		else
			VehicleNetwork.send("board", "host", Boarding.vehicle.peer)
		end
	end
end

local function update_occupants (v)
	for _, occupant in pairs(v.occupants) do
		local character = ALIVE[occupant.unit] and ScriptUnit.extension(occupant.unit, "unit_data_system"):read_component("character_state")
		if not character or character.state_name == "dead" or PlayerUnitStatus.is_disabled(character) then
			Session.eject(occupant.peer, false)
		end
	end
end

local function active_resource_types ()
	local active = {}
	for _, v in pairs(Session.vehicles) do
		active[v.type.id] = true
	end
	for _, request in pairs(Session.pending_spawns) do
		active[request.type_id] = true
	end
	for _, pending in pairs(Session.pending_vehicles) do
		active[pending.type_id] = true
	end
	if Session.local_loading then
		active[Session.local_loading.type_id] = true
	end
	return active
end

local function update_local_loading ()
	local loading = Session.local_loading
	if not loading then
		return
	end
	if Session.local_vehicle() or Session.exiting or not VehicleNetwork.enabled()
		or not VehicleNetwork.is_host() and Session.clock - loading.started_at >= Session.prepare_timeout + 5
	then
		Session.local_loading = nil
		return
	end
	local player = Managers.player:local_player(1)
	local unit = player and player.player_unit
	if not unit or not ALIVE[unit] then
		Session.local_loading = nil
		return
	end
	local character = ScriptUnit.extension(unit, "unit_data_system"):read_component("character_state")
	if PlayerUnitStatus.is_disabled(character) or character.state_name == "dead" then
		Session.local_loading = nil
	end
end

Session.update = function (dt)
	Session.clock = Session.clock + dt
	if not VehicleNetwork.available() then
		Session.cleanup(false, false)
		Session.running = false
		VehicleNetwork.host_enabled = false
		return
	end
	if not Session.running then
		Session.running = true
		VehicleNetwork.refresh()
	end
	Session.network_elapsed = Session.network_elapsed + dt
	local transmit = Session.network_elapsed >= NETWORK_INTERVAL
	if transmit then
		Session.network_elapsed = 0
	end
	update_local_loading()
	if VehicleNetwork.is_host() then
		Session.update_pending_spawns()
	else
		Session.materialize_pending_vehicles()
	end
	update_local(dt, transmit)
	Airdrop.update()
	for peer, v in pairs(Session.vehicles) do
		if VehicleNetwork.is_host() then
			Health.update(v)
		end
		if VehicleNetwork.is_host() and not v.health:is_alive() then
			Session.leave_peer(peer, true)
		else
			update_occupants(v)
		end
		if Session.vehicles[peer] then
			if VehicleNetwork.is_host() then
				v.input = Occupants.controls(v, Session.clock)
				local step_dt = math.min(dt, 0.1)
				v.ram_push_targets = nil
				Contacts.begin(v, Session.clock, step_dt)
				MovingGround.carry(v, Session.vehicles)
				v.type.controller.pose(v)
				MovingObstacles.update(v, Session.vehicles)
				v.type.controller.step(v, v.input, step_dt, Session.vehicles)
				v.type.controller.pose(v)
				MovingGround.capture(v)
				Contacts.update(v, Session.clock)
				if v.type.update then
					v.type.update(v, Session.clock, emit_event)
				end
				if transmit then
					Session.publish(v)
				end
			elseif v.stream then
				Interpolation.update(v, Session.clock)
			end
			Platform.update(v, dt)
			v.type.controller.animate(v, dt)
			v.type.controller.pose(v)
		end
	end
	Resources.update(Session.clock, active_resource_types())
end

Session.install = function ()
	Airdrop.install()
	Health.install(Session)
	Messages.install(Session)
	Occupants.install(Session)
	VehicleNetwork.install(Session)
	Resources.install({
		ready = function (type_id)
			if VehicleNetwork.available() and VehicleNetwork.enabled() and not VehicleNetwork.is_host() then
				Session.report_ready(type_id)
			end
		end,
		unloaded = function (type_id)
			if VehicleNetwork.available() and not VehicleNetwork.is_host() then
				VehicleNetwork.send("ready", "host", type_id, false)
			end
		end,
		failed = function (type_id)
			if Session.local_loading and Session.local_loading.type_id == type_id then
				Session.local_loading = nil
			end
			local cancelled = {}
			for peer, request in pairs(Session.pending_spawns) do
				if request.type_id == type_id then
					cancelled[#cancelled + 1] = peer
				end
			end
			for _, peer in ipairs(cancelled) do
				Session.cancel_pending_spawn(peer)
			end
		end,
	})
end

return Session
