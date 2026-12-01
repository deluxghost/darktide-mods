local mod = get_mod("Mechanization")
local Collision = mod.load_module("physics/collision")
local Blackboard = require("scripts/extension_systems/blackboard/utilities/blackboard")
local NavQueries = require("scripts/utilities/nav_queries")
local Minions = {}
local APPROACH_MARGIN = 5
local NAV_HEIGHT = 0.5
local CONTACT_GAP = 0.03
local PUSH_GAP = 0.001

local function exposed_vehicle (session, target)
	local vehicle, occupant = session.for_unit(target)
	if occupant and not occupant.seat.protected then
		return vehicle, occupant
	end
end

local function exposed_attack_vehicle (session, unit)
	local blackboard = BLACKBOARDS[unit]
	local vehicle, occupant = exposed_vehicle(session, blackboard.perception.target_unit)
	if not vehicle or occupant.seat.platform then
		return
	end
	local behavior = ScriptUnit.extension(unit, "behavior_system")
	local brain = behavior:brain()
	local node = brain._running_leaf_node
	if not brain:running_action() then
		return
	end
	-- Disabling attacks must reach the exposed rider before the seat is released.
	if node.__class_name == "BtChaosHoundLeapAction" or node.__class_name == "BtMutantChargerChargeAction" then
		return vehicle
	end
end

local function unobstructed_attack (session, attacker, target)
	local vehicle, occupant = exposed_vehicle(session, target)
	if not vehicle or not occupant.seat.platform then
		return true
	end
	local origin = Unit.world_position(attacker, Unit.node(attacker, "j_head"))
	local point = Unit.world_position(target, Unit.node(target, "j_spine"))
	local direction, distance = Vector3.direction_length(point - origin)
	local hits = PhysicsWorld.raycast(
		World.physics_world(vehicle.world), origin, direction, distance,
		"all", "collision_filter", "filter_player_character_shooting_raycast"
	)
	for _, hit in ipairs(hits or {}) do
		if Collision.contains_unit(vehicle, Actor.unit(hit[4])) then
			return false
		end
	end
	return true
end

local function disable_hull_queries (vehicle)
	local actors = {}
	for unit in pairs(vehicle.parts) do
		for index = 1, Unit.num_actors(unit) do
			local actor = Unit.actor(unit, index)
			if Actor.is_scene_query_enabled(actor) then
				actors[#actors + 1] = { unit = unit, actor = actor }
				Actor.set_scene_query_enabled(actor, false)
			end
		end
	end
	return actors
end

local function nearby (vehicles)
	local system = Managers.state.extension:system("broadphase_system")
	local positions = {}
	for _, vehicle in pairs(vehicles) do
		local center, half = vehicle.type.controller.bounds(vehicle)
		local units = {}
		local radius = Vector3.length(center) + Vector3.length(half) + APPROACH_MARGIN
		local count = system.broadphase.query(system.broadphase, vehicle.position:unbox(), radius, units, { "villains" })
		for index = 1, count do
			local unit = units[index]
			if HEALTH_ALIVE[unit] then
				positions[unit] = Vector3Box(Unit.world_position(unit, 1))
			end
		end
	end
	return positions
end

local function terrain_position (unit, from, destination, dt)
	local mover = Unit.mover(unit)
	if mover then
		-- Resolve the complete correction, including the hull slide, through the mover.
		Mover.set_position(mover, from)
		Mover.move(mover, destination - from, dt)
		return Mover.position(mover)
	end
	local locomotion = ScriptUnit.extension(unit, "locomotion_system")
	if locomotion:get_movement_type() == "snap_to_navmesh" then
		local navigation = ScriptUnit.extension(unit, "navigation_system")
		local nav_world, traverse = navigation:nav_world(), navigation:traverse_logic()
		local start = NavQueries.position_on_mesh(nav_world, from, NAV_HEIGHT, NAV_HEIGHT, traverse)
		if not start then
			-- A push cannot start a ground path from an off-mesh animation position.
			return from
		end
		-- The ray stays on connected ground and stops at walls and ledges.
		local _, position = GwNavQueries.raycast(nav_world, start, destination, traverse)
		return position
	end
	-- Script-driven leaps and climbs must keep their altitude instead of snapping to ground.
	local radius, height = Collision.character_size(unit)
	radius = math.min(radius, height * 0.5)
	local direction, distance = Vector3.direction_length(destination - from)
	local travel = distance
	local physics_world = Managers.state.extension:system("locomotion_system")._physics_world
	local samples = math.max(1, math.ceil((height - radius * 2) / radius))
	for index = 0, samples do
		local offset = Vector3.up() * math.lerp(radius, height - radius, index / samples)
		local hits = PhysicsWorld.linear_sphere_sweep(
			physics_world, from + offset, destination + offset, radius - CONTACT_GAP, 1,
			"types", "statics", "collision_filter", "filter_minion_mover"
		)
		if hits and hits[1] then
			travel = math.min(travel, math.max(0, hits[1].distance - CONTACT_GAP))
		end
	end
	return from + direction * travel
end

Minions.push = function (unit, requested_delta, dt, vehicles, ram_vehicle, hit)
	local distance = Vector3.length(requested_delta)
	if not HEALTH_ALIVE[unit] or dt <= 0 or distance <= 0.000001 then
		return Vector3.zero()
	end
	local vectors, quaternions, matrices = Script.temp_count()
	local origin = Unit.world_position(unit, 1)
	local origin_x, origin_y, origin_z = origin.x, origin.y, origin.z
	local direction = requested_delta / distance
	local travel = distance
	local support_z = origin.z
	local locomotion = ScriptUnit.extension(unit, "locomotion_system")
	local nav_z = origin.z
	if locomotion:get_movement_type() == "snap_to_navmesh" then
		local navigation = ScriptUnit.extension(unit, "navigation_system")
		local nav_world, traverse = navigation:nav_world(), navigation:traverse_logic()
		local start = NavQueries.position_on_mesh(nav_world, origin, NAV_HEIGHT, NAV_HEIGHT, traverse)
		if start then
			local complete, position = GwNavQueries.raycast(nav_world, start, start + requested_delta, traverse)
			if (complete or position) and math.abs(start.z - origin.z) <= NAV_HEIGHT then
				support_z = math.max(support_z, start.z)
			end
			if complete then
				local end_mesh = NavQueries.position_on_mesh(nav_world, start + requested_delta, NAV_HEIGHT, NAV_HEIGHT, traverse)
				if end_mesh then
					nav_z = end_mesh.z
				end
			else
				travel = position and math.clamp(Vector3.dot(position - start, direction), 0, travel) or 0
				if position then
					nav_z = position.z
				end
			end
		else
			-- Minion is momentarily off-mesh (e.g. near a ledge/prop); keep travel bounded by physics sweep below.
			support_z = origin.z
		end
	end
	if travel > 0.000001 then
		-- Keep the sweep clear of floor seams and walkable steps; only block on steep walls.
		local radius, height = Collision.character_size(unit)
		local step_clearance = math.min(0.35, height * 0.25)
		local bottom = support_z + step_clearance
		local top = origin.z + height
		if bottom >= top then
			Script.set_temp_count(vectors, quaternions, matrices)
			return Vector3.zero()
		end
		local center = Vector3(origin.x, origin.y, (bottom + top) * 0.5)
		local extents = Vector3(radius * 0.85, radius * 0.85, (top - bottom) * 0.5)
		local physics_world = Managers.state.extension:system("locomotion_system")._physics_world
		local max_hits = 32
		local hits = PhysicsWorld.linear_obb_sweep(physics_world, center, center + direction * travel, extents,
			Quaternion.identity(), max_hits, "collision_filter", "filter_minion_mover", "report_initial_overlap")
		if hits and #hits >= max_hits then
			travel = 0
		else
			for _, sweep_hit in ipairs(hits or {}) do
				local actor_unit = Actor.unit(sweep_hit.actor)
				local vehicle_actor
				for _, vehicle in pairs(vehicles) do
					if Collision.contains_unit(vehicle, actor_unit) then
						vehicle_actor = true
						break
					end
				end
				local fixed_player = ram_vehicle and Collision.contains_fixed_player(ram_vehicle, actor_unit)
				local is_wall = sweep_hit.normal.z < 0.7
				if is_wall and actor_unit ~= unit and not vehicle_actor and not fixed_player and Vector3.dot(direction, sweep_hit.normal) < -0.000001 then
					travel = math.min(travel, math.max(0, sweep_hit.distance - PUSH_GAP))
				end
			end
		end
	end
	if travel > 0.000001 then
		travel = travel * Collision.straight_minion_fraction(vehicles, unit, origin, origin + direction * travel, ram_vehicle, hit)
	end
	local x, y, z = 0, 0, 0
	if travel > 0.000001 then
		local destination = origin + direction * travel
		if locomotion:get_movement_type() == "snap_to_navmesh" and math.abs(nav_z - origin.z) <= NAV_HEIGHT then
			destination.z = nav_z
		end
		if not Vector3.equal(destination, origin) then
			-- Position lookup and broadphase can lag the native teleport. Keep a
			-- candidate pinned, but only report displacement confirmed on the unit.
			if ram_vehicle then
				ram_vehicle.ram_push_targets = ram_vehicle.ram_push_targets or {}
				ram_vehicle.ram_push_targets[unit] = true
			end
			local rotation = Unit.world_rotation(unit, 1)
			local world = ram_vehicle and ram_vehicle.world or Managers.world:world("level_world")
			locomotion:teleport_to(destination, rotation)
			-- Native teleport changes the local root; expose it to the same-step sweeps.
			World.update_unit(world, unit)
			local position = Unit.world_position(unit, 1)
			x, y, z = position.x - origin_x, position.y - origin_y, position.z - origin_z
		end
	end
	Script.set_temp_count(vectors, quaternions, matrices)
	return Vector3(x, y, z)
end

Minions.constrain = function (session, positions, dt)
	local vectors, quaternions, matrices = Script.temp_count()
	for unit, origin in pairs(positions) do
		if HEALTH_ALIVE[unit] then
			local position = Unit.world_position(unit, 1)
			local attack_vehicle = exposed_attack_vehicle(session, unit)
			local destination = Collision.move(session.vehicles, unit, origin:unbox(), position, attack_vehicle, true)
			if not Vector3.equal(destination, position) then
				destination = terrain_position(unit, position, destination, dt)
				if not Vector3.equal(destination, position) then
					local locomotion = ScriptUnit.extension(unit, "locomotion_system")
					locomotion:teleport_to(destination, Unit.world_rotation(unit, 1))
				end
			end
		end
		Script.set_temp_count(vectors, quaternions, matrices)
	end
end

Minions.target = function (session, unit)
	local blackboard = BLACKBOARDS[unit]
	local perception = blackboard.perception
	local vehicle, occupant = session.for_unit(perception.target_unit)
	if not occupant or not occupant.seat.protected then
		return
	end
	local position = Unit.world_position(unit, 1)
	local breed = ScriptUnit.extension(unit, "unit_data_system"):breed()
	local eye = position + Vector3(0, 0, breed.base_height * 0.5)
	local target = Collision.closest_point(vehicle, eye)
	local component = Blackboard.write_component(blackboard, "perception")
	component.target_distance = Vector3.length(Vector3.flat(position - target))
	component.target_distance_z = math.abs(position.z - target.z)
	component.target_position:store(target)
	local direction, length = Vector3.direction_length(target - eye)
	local hit, _, _, _, actor = PhysicsWorld.raycast(
		World.physics_world(vehicle.world), eye, direction, length,
		"closest", "types", "both", "collision_filter", breed.line_of_sight_collision_filter
	)
	component.has_line_of_sight = not hit or Collision.contains_unit(vehicle, Actor.unit(actor))
	local extension = ScriptUnit.extension(unit, "perception_system")
	extension._line_of_sight_lookup[perception.target_unit] = component.has_line_of_sight
	if component.has_line_of_sight then
		extension:set_last_los_position(perception.target_unit, target)
		component.last_los_position:store(target)
		component.has_last_los_position = true
		component.has_good_last_los_position = true
	end
end

Minions.install = function (session)
	for _, class_name in ipairs({ "BtChaosHoundApproachAction", "BtChaosHoundLeapAction", "BtMutantChargerChargeAction" }) do
		mod:hook(class_name, "run", function (func, self, unit, breed, blackboard, ...)
			local vehicle, occupant = exposed_vehicle(session, blackboard.perception.target_unit)
			if not vehicle or occupant.seat.platform then
				return func(self, unit, breed, blackboard, ...)
			end
			-- Native disabler sweeps must reach the rider instead of hitting the seat's prop actor.
			local actors = disable_hull_queries(vehicle)
			local result, evaluate, rate = func(self, unit, breed, blackboard, ...)
			for _, entry in ipairs(actors) do
				if Unit.alive(entry.unit) then
					Actor.set_scene_query_enabled(entry.actor, true)
				end
			end
			return result, evaluate, rate
		end)
	end
	for _, class_name in ipairs({ "BtChaosHoundLeapAction", "BtMutantChargerChargeAction" }) do
		mod:hook(class_name, "_check_colliding_players", function (func, self, unit, ...)
			local target = func(self, unit, ...)
			if target and unobstructed_attack(session, unit, target) then
				return target
			end
		end)
	end
	mod:hook(CLASS.BtMutantChargerChargeAction, "_hit_target", function (func, self, unit, target, ...)
		if unobstructed_attack(session, unit, target) then
			return func(self, unit, target, ...)
		end
	end)
	mod:hook(CLASS.LocomotionSystem, "update", function (func, self, context, dt, ...)
		if not self._is_server or not next(session.vehicles) then
			return func(self, context, dt, ...)
		end
		local positions = nearby(session.vehicles)
		func(self, context, dt, ...)
		-- Walking AI follows the navmesh directly and therefore needs the same swept hull boundary as players.
		Minions.constrain(session, positions, dt)
	end)
	mod:hook(CLASS.AiBrain, "update", function (func, self, unit, ...)
		if next(session.vehicles) then
			Minions.target(session, unit)
		end
		return func(self, unit, ...)
	end)
end

return Minions
