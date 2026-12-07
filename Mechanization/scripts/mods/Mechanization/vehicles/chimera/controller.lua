local mod = get_mod("Mechanization")
local Settings = mod.load_module("vehicles/chimera/settings")
local Animation = mod.load_module("vehicles/chimera/animation")
local Weapons = mod.load_module("vehicles/chimera/weapons")
local SideArc = mod.load_module("weapons/side_arc")
local View = mod.load_module("camera")
local Terrain = mod.load_module("vehicles/lionheart/terrain")
local Motion = mod.load_module("physics/motion")
local GroundMotion = mod.load_module("physics/ground_motion")
local GroundInertia = mod.load_module("physics/ground_inertia")
local Exhaust = mod.load_module("vehicles/exhaust")
local Vehicle = {}

local TAU = math.pi * 2
local TURRET_SOUND_START_ANGLE = math.rad(1)
local TURRET_SOUND_STOP_SPEED = math.rad(0.5)
local TURRET_SOUND_STOP_DELAY = 0.2
local MAX_MOVEMENT_STEP = 1 / 60
local GROUND_EPSILON = 0.001

-- Source unit 853bdcf7c814dfbb faces -Y (+X left, +Z up); rotate 180 deg around Z to face +Y.
local MODEL_FACING_YAW = math.pi

-- Measured mesh-space pivots and muzzle coordinates (in source -Y forward, +X left, +Z up space).
local TURRET_PIVOT = { -0.32, -0.54, 1.57 }
local MAIN_GUN_PIVOT = { -0.33, -1.61, 1.80 }
local MAIN_MUZZLE_MESH = { -0.32, -3.67, 1.80 }
local FRONT_PIVOT = { 0.94, -2.72, 0.59 }
local FRONT_MUZZLE_MESH = { 0.95, -3.58, 0.60 }
local LEFT_LASGUN_PIVOTS = {
	{ 1.26, 0.58, 1.39 },
	{ 1.26, 1.69, 1.39 },
	{ 1.26, 2.81, 1.39 },
}
local RIGHT_LASGUN_PIVOTS = {
	{ -1.25, 0.58, 1.38 },
	{ -1.25, 1.69, 1.38 },
	{ -1.25, 2.81, 1.38 },
}
local LEFT_LASGUN_MUZZLE_OFFSET = { 0.95, 0, 0.06 }
local RIGHT_LASGUN_MUZZLE_OFFSET = { -0.94, 0, 0.10 }

-- Measured hull bounds aligned with +Y forward, +Z up.
local HULL_CENTER = { 0, 0.05, 1.73 }
local HULL_HALF_EXTENTS = { 2.53, 3.62, 1.73 }

local function approach (value, target, amount)
	return value + math.clamp(target - value, -amount, amount)
end

local function drive_towards (value, target, acceleration, braking, dt)
	if value * target < 0 then
		local stopping_time = math.abs(value) / braking
		if stopping_time >= dt then
			return approach(value, 0, braking * dt)
		end
		return approach(0, target, acceleration * (dt - stopping_time))
	end
	local rate = math.abs(target) < math.abs(value) and braking or acceleration
	return approach(value, target, rate * dt)
end

local function angle_delta (target, value)
	return (target - value + math.pi) % TAU - math.pi
end

local function pose_pivoted (unit, node, pivot, rotation, offset, target_pivot)
	local p = Vector3(pivot[1], pivot[2], pivot[3])
	local tp = target_pivot or p
	Unit.set_local_rotation(unit, node, rotation)
	Unit.set_local_position(unit, node, offset + tp - Quaternion.rotate(rotation, p))
end

local SLOPE_S = math.sqrt(0.5)
local SIDE_MIN_ELEVATION = math.rad(8)
local SIDE_MAX_ELEVATION = math.rad(78)
local SIDE_REST_ELEVATION = math.pi * 0.25

local function optional_node (unit, name)
	local ok, node = pcall(Unit.node, unit, name)
	return ok and node or nil
end

local function side_gimbal_rotations (is_left, yaw, pitch)
	local cp = math.cos(pitch)
	local mx = math.sin(yaw) * cp
	local my = -math.cos(yaw) * cp
	local mz = math.sin(pitch)
	local sign = is_left and 1 or -1
	local d_out = sign * mx * SLOPE_S - mz * SLOPE_S
	local d_fwd = -my
	local d_n = sign * mx * SLOPE_S + mz * SLOPE_S
	local spin = math.atan2(d_fwd, d_out)
	local elev = math.clamp(math.asin(math.clamp(d_n, -1, 1)), SIDE_MIN_ELEVATION, SIDE_MAX_ELEVATION)
	local delta_elev = elev - SIDE_REST_ELEVATION
	local slope_axis = Vector3(sign * SLOPE_S, 0, SLOPE_S)
	local base_rot = Quaternion.axis_angle(slope_axis, -sign * spin)
	local pitch_axis = Vector3(0, -sign, 0)
	local gun_rot = Quaternion.multiply(base_rot, Quaternion.axis_angle(pitch_axis, delta_elev))
	return base_rot, gun_rot
end

Vehicle.spawn_position = Terrain.ground
Vehicle.support_height = function (v, position, rotation)
	return Terrain.height(v.world, position, rotation)
end
Vehicle.supports_contact = function (v, normal)
	return normal.z >= math.cos(Settings.max_slope)
end
Vehicle.sweep_support = function (v, origin, destination, rotation)
	return Terrain.sweep(v.world, origin, destination, rotation, Settings.suspension_travel)
end

Vehicle.create = function (world, position, yaw)
	local unit = World.spawn_unit_ex(world, Settings.unit, nil, position, Quaternion.identity(), false)
	local exhausts = Exhaust.create(world, unit, Settings.exhausts)
	Unit.set_unit_culling(unit, false)
	for index = 1, Unit.num_lod_objects(unit) do
		LODObject.set_static_select(Unit.lod_object(unit, index), 0)
	end
	for index = 1, Unit.num_actors(unit) do
		local actor = Unit.actor(unit, index)
		Actor.set_collision_enabled(actor, false)
		Actor.set_scene_query_enabled(actor, true)
	end
	local left_nodes, right_nodes = {}, {}
	local left_base_nodes, right_base_nodes = {}, {}
	for index = 1, 3 do
		left_nodes[index] = assert(Unit.node(unit, "mech_chimera_left_lasgun_" .. index), "Missing Chimera left lasgun node " .. index)
		right_nodes[index] = assert(Unit.node(unit, "mech_chimera_right_lasgun_" .. index), "Missing Chimera right lasgun node " .. index)
		left_base_nodes[index] = optional_node(unit, "mech_chimera_left_lasgun_base_" .. index)
		right_base_nodes[index] = optional_node(unit, "mech_chimera_right_lasgun_base_" .. index)
	end
	local wwise = Managers.world:wwise_world(world)
	local source = WwiseWorld.make_manual_source(wwise, unit, 1)
	WwiseWorld.set_source_parameter(wwise, source, "payload_speed", 0)
	return {
		unit = unit,
		parts = { [unit] = true },
		hit_actor = Unit.actor(unit, 1),
		exhausts = exhausts,
		world = world,
		position = Vector3Box(position),
		normal = Vector3Box(Vector3.up()),
		hull_center = Vector3Box(Vector3(unpack(HULL_CENTER))),
		hull_half_extents = Vector3Box(Vector3(unpack(HULL_HALF_EXTENTS))),
		yaw = yaw,
		turret_yaw = yaw,
		pitch = 0,
		front_yaw = 0,
		front_pitch = 0,
		left_lasgun_yaws = { math.pi * 0.5, math.pi * 0.5, math.pi * 0.5 },
		left_lasgun_pitches = { 0, 0, 0 },
		left_lasgun_can_fire = true,
		right_lasgun_yaws = { -math.pi * 0.5, -math.pi * 0.5, -math.pi * 0.5 },
		right_lasgun_pitches = { 0, 0, 0 },
		right_lasgun_can_fire = true,
		drive_speed = 0,
		vertical_speed = 0,
		horizontal_velocity = Vector3Box(Vector3.zero()),
		airborne = false,
		turn_velocity = 0,
		speed = 0,
		turn = 0,
		left_speed = 0,
		right_speed = 0,
		tracks = Animation.capture(unit),
		mesh_offset = Vector3Box(Unit.local_position(unit, Mesh.node(Unit.mesh(unit, 1)))),
		turret_node = assert(Unit.node(unit, "mech_chimera_turret"), "Missing Chimera turret node"),
		main_gun_node = assert(Unit.node(unit, "mech_chimera_main_gun"), "Missing Chimera main gun node"),
		front_node = assert(Unit.node(unit, "mech_chimera_front_gun"), "Missing Chimera front gun node"),
		left_lasgun_nodes = left_nodes,
		right_lasgun_nodes = right_nodes,
		left_lasgun_base_nodes = left_base_nodes,
		right_lasgun_base_nodes = right_base_nodes,
		wwise = wwise,
		source = source,
		engine = WwiseWorld.trigger_resource_event(wwise, "wwise/events/world/play_tank_mission_engine_loop", source),
		rounds = Settings.magazine_size,
		next_shot = 0,
		front_rounds = Settings.front_magazine_size,
		next_front_shot = 0,
		left_lasgun_rounds = Settings.side_magazine_size,
		next_left_lasgun_shot = 0,
		right_lasgun_rounds = Settings.side_magazine_size,
		next_right_lasgun_shot = 0,
	}
end

Vehicle.bounds = function (v)
	return v.hull_center:unbox(), v.hull_half_extents:unbox()
end

Vehicle.can_spawn = function (v, vehicles, ignored_units)
	local point, normal = Terrain.support(v.world, v.position:unbox(), v.yaw)
	if not point then
		return false
	end
	local rotation = Terrain.rotation(v.yaw, normal)
	local height = Terrain.height(v.world, point, rotation)
	if not height then
		return false
	end
	point.z = height
	v.position:store(point)
	v.normal:store(normal)
	return Motion.spawn_clear(v, point, rotation, vehicles, ignored_units)
end

local function project_support (v, position, rotation, vehicles, dt)
	local height = Terrain.height(v.world, position, rotation)
	if not height or position.z >= height - Settings.suspension_travel then
		return position
	end
	local lift = math.min(height - Settings.suspension_travel, position.z + Settings.suspension_lift_speed * dt)
	v.position:store(position)
	return Motion.translate(v, Vector3(position.x, position.y, lift), rotation, vehicles)
end

local function move (v, input, dt, vehicles)
	local origin = v.position:unbox()
	local old_yaw = v.yaw
	local throttle, steer = input.axes.throttle, input.axes.steer
	local target_speed = throttle * (throttle >= 0 and Settings.forward_speed or Settings.reverse_speed)
	v.drive_speed = drive_towards(v.drive_speed, target_speed, Settings.acceleration, Settings.braking_deceleration, dt)
	local steering_direction = throttle ~= 0 and throttle or v.drive_speed
	steering_direction = steering_direction < 0 and -1 or 1
	local target_turn = -steer * Settings.turn_speed * steering_direction
	v.turn_velocity = drive_towards(v.turn_velocity, target_turn, Settings.turn_acceleration, Settings.turn_deceleration, dt)
	local current_rotation = Terrain.rotation(v.yaw, v.normal:unbox())
	if GroundInertia.step(v, Terrain.height(v.world, origin, current_rotation), current_rotation, dt, vehicles) then
		v.turn = 0
		if v.airborne then
			v.left_speed = v.drive_speed - v.turn_velocity * Settings.track_half_width
			v.right_speed = v.drive_speed + v.turn_velocity * Settings.track_half_width
		else
			v.turn_velocity = 0
			v.left_speed, v.right_speed = v.speed, v.speed
		end
		return
	end
	local yaw = v.yaw + v.turn_velocity * dt
	local forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll(yaw, 0, 0))
	local destination = origin + forward * (v.drive_speed * dt)
	local old_normal = v.normal:unbox()
	local point, normal = Terrain.support(v.world, destination, yaw)
	if point then
		local tilt = math.acos(math.clamp(Vector3.dot(old_normal, normal), -1, 1))
		if tilt > 0 then
			local blend = math.min(1 - math.exp(-Settings.suspension_response * dt), Settings.suspension_speed * dt / tilt)
			normal = Vector3.normalize(Vector3.lerp(old_normal, normal, blend))
		end
	else
		normal = old_normal
	end
	yaw, normal = GroundMotion.turn(v, yaw, normal, vehicles, Terrain.rotation, nil, dt)
	forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll(yaw, 0, 0))
	local requested = forward * (v.drive_speed * dt)
	destination = origin + requested
	local rotation = Terrain.rotation(yaw, normal)
	local height = Terrain.height(v.world, destination, rotation)
	destination.z = GroundInertia.height(v, height, dt)
	local position, terminal = GroundMotion.translate(v, destination, rotation, vehicles, requested, dt, target_speed)
	if position.z > destination.z + GROUND_EPSILON and v.vertical_speed < 0 then
		v.vertical_speed = 0
	end
	position = project_support(v, position, rotation, vehicles, dt)
	v.position:store(position)
	v.normal:store(normal)
	v.yaw = yaw
	v.turn = angle_delta(yaw, old_yaw) / dt
	local horizontal = Vector3.flat(position - origin)
	v.speed = Vector3.length(horizontal) / dt * (v.drive_speed < 0 and -1 or 1)
	v.turn_velocity = math.min(math.abs(v.turn_velocity), math.abs(v.turn)) * (v.turn_velocity < 0 and -1 or 1)
	v.left_speed = v.speed - v.turn * Settings.track_half_width
	v.right_speed = v.speed + v.turn * Settings.track_half_width
	GroundInertia.record(v, origin, dt, terminal)
end

local function step_side_array (v, inverse_body, control, is_left, dt)
	local can_fire_field = is_left and "left_lasgun_can_fire" or "right_lasgun_can_fire"
	if not control then
		v[can_fire_field] = true
		return
	end
	local yaws = is_left and v.left_lasgun_yaws or v.right_lasgun_yaws
	local pitches = is_left and v.left_lasgun_pitches or v.right_lasgun_pitches
	local min_yaw = is_left and Settings.side_left_min_yaw or Settings.side_right_min_yaw
	local max_yaw = is_left and Settings.side_left_max_yaw or Settings.side_right_max_yaw
	local any_in_range = false
	for index = 1, 3 do
		local pivot = Vehicle.side_muzzle(v, is_left, index)
		local direction = View.direction(v, control.yaw, control.pitch, pivot, Settings.side_range)
		local desired_yaw, desired_pitch = View.angles(Quaternion.rotate(inverse_body, direction))
		if SideArc.can_fire(desired_yaw, min_yaw, max_yaw, Settings.side_fire_yaw_margin) then
			any_in_range = true
		end
		local target_yaw = math.clamp(desired_yaw, min_yaw, max_yaw)
		local target_pitch = math.clamp(desired_pitch, Settings.side_min_pitch, Settings.side_max_pitch)
		yaws[index] = approach(yaws[index], target_yaw, Settings.side_turn_speed * dt)
		pitches[index] = approach(pitches[index], target_pitch, Settings.side_pitch_speed * dt)
	end
	v[can_fire_field] = any_in_range
end

Vehicle.step = function (v, input, dt, vehicles)
	if dt <= 0 then
		return
	end
	local count = math.ceil(dt / MAX_MOVEMENT_STEP)
	for _ = 1, count do
		local vectors, quaternions, matrices = Script.temp_count()
		move(v, input, dt / count, vehicles)
		Script.set_temp_count(vectors, quaternions, matrices)
	end
	Vehicle.pose(v)
	local body_rotation = Terrain.rotation(v.yaw, v.normal:unbox())
	local inverse_body = Quaternion.inverse(body_rotation)
	local main = input.actions.main
	if main then
		local pivot = Vehicle.muzzle(v)
		local direction = View.direction(v, main.yaw, main.pitch, pivot, Settings.shot_range)
		local main_yaw, desired_pitch = View.angles(Quaternion.rotate(inverse_body, direction))
		local desired_yaw = v.yaw + main_yaw
		local turn = math.clamp(angle_delta(desired_yaw, v.turret_yaw), -Settings.turret_speed * dt, Settings.turret_speed * dt)
		v.turret_yaw = v.turret_yaw + turn
		v.pitch = approach(v.pitch, math.clamp(desired_pitch, Settings.min_pitch, Settings.max_pitch), Settings.pitch_speed * dt)
	end
	local front = input.actions.front
	if front then
		local pivot = Vehicle.front_muzzle(v)
		local direction = View.direction(v, front.yaw, front.pitch, pivot, Settings.front_range)
		local front_yaw, front_pitch = View.angles(Quaternion.rotate(inverse_body, direction))
		local target_yaw = math.clamp(front_yaw, -Settings.front_yaw_limit, Settings.front_yaw_limit)
		local target_pitch = math.clamp(front_pitch, Settings.front_min_pitch, Settings.front_max_pitch)
		v.front_yaw = approach(v.front_yaw, target_yaw, Settings.front_turn_speed * dt)
		v.front_pitch = approach(v.front_pitch, target_pitch, Settings.front_pitch_speed * dt)
	end
	step_side_array(v, inverse_body, input.actions.left_lasgun, true, dt)
	step_side_array(v, inverse_body, input.actions.right_lasgun, false, dt)
end

Vehicle.animate = function (v, dt)
	Weapons.tick_fx(Vehicle, v, dt)
	Animation.advance(v.tracks, v.left_speed, v.right_speed, dt)
	local track_speed = math.max(math.abs(v.left_speed), math.abs(v.right_speed))
	WwiseWorld.set_source_parameter(v.wwise, v.source, "payload_speed", math.min(track_speed / Settings.forward_speed, 1))
	local delta = math.abs(angle_delta(v.turret_yaw, v.sound_yaw or v.turret_yaw))
	local moving = dt > 0 and delta / dt > TURRET_SOUND_STOP_SPEED
	v.turret_idle = moving and 0 or (v.turret_idle or 0) + dt
	v.turret_sound_anchor = v.turret_sound_anchor or v.turret_yaw
	local travel = math.abs(angle_delta(v.turret_yaw, v.turret_sound_anchor))
	if moving and not v.turret_moving and travel >= TURRET_SOUND_START_ANGLE then
		if v.turret_stop_event then
			WwiseWorld.stop_event(v.wwise, v.turret_stop_event)
			v.turret_stop_event = nil
		end
		v.turret_event = WwiseWorld.trigger_resource_event(v.wwise, "wwise/events/world/play_tank_mission_turret_move_start", v.source)
		v.turret_moving = true
	elseif v.turret_moving and v.turret_idle >= TURRET_SOUND_STOP_DELAY then
		WwiseWorld.stop_event(v.wwise, v.turret_event)
		v.turret_stop_event = WwiseWorld.trigger_resource_event(v.wwise, "wwise/events/world/play_tank_mission_turret_move_stop", v.source)
		v.turret_moving = false
		v.turret_sound_anchor = v.turret_yaw
	end
	v.sound_yaw = v.turret_yaw
end

Vehicle.pose = function (v)
	local body_rotation = Terrain.rotation(v.yaw, v.normal:unbox())
	local model_rotation = Quaternion.multiply(body_rotation, Quaternion.from_yaw_pitch_roll(MODEL_FACING_YAW, 0, 0))
	Unit.set_local_position(v.unit, 1, v.position:unbox())
	Unit.set_local_rotation(v.unit, 1, model_rotation)

	local mesh_offset = v.mesh_offset:unbox()

	-- Turret rotates around +Z at TURRET_PIVOT.
	local turret_rot = Quaternion.axis_angle(Vector3.up(), angle_delta(v.turret_yaw, v.yaw))
	pose_pivoted(v.unit, v.turret_node, TURRET_PIVOT, turret_rot, mesh_offset)

	-- Main Multi-laser pitches around -X at MAIN_GUN_PIVOT, then follows turret yaw around TURRET_PIVOT.
	local gun_pitch_rot = Quaternion.axis_angle(Vector3(-1, 0, 0), v.pitch)
	local gun_rot = Quaternion.multiply(turret_rot, gun_pitch_rot)
	local tp = Vector3(TURRET_PIVOT[1], TURRET_PIVOT[2], TURRET_PIVOT[3])
	local gp = Vector3(MAIN_GUN_PIVOT[1], MAIN_GUN_PIVOT[2], MAIN_GUN_PIVOT[3])
	local gun_target_pivot = tp + Quaternion.rotate(turret_rot, gp - tp)
	pose_pivoted(v.unit, v.main_gun_node, MAIN_GUN_PIVOT, gun_rot, mesh_offset, gun_target_pivot)

	-- Front hull Heavy Flamer mount stays fixed on the hull; aiming is applied to muzzle direction.
	pose_pivoted(v.unit, v.front_node, FRONT_PIVOT, Quaternion.identity(), mesh_offset)

	-- 6 Side Lasgun Arrays: hemispherical base spins only around the 45 deg sloped armor normal;
	-- gun barrel inherits base spin and pitches only in the slot.
	for index = 1, 3 do
		local l_base_rot, l_gun_rot = side_gimbal_rotations(true, v.left_lasgun_yaws[index], v.left_lasgun_pitches[index])
		if v.left_lasgun_base_nodes[index] then
			pose_pivoted(v.unit, v.left_lasgun_base_nodes[index], LEFT_LASGUN_PIVOTS[index], l_base_rot, mesh_offset)
		end
		pose_pivoted(v.unit, v.left_lasgun_nodes[index], LEFT_LASGUN_PIVOTS[index], l_gun_rot, mesh_offset)

		local r_base_rot, r_gun_rot = side_gimbal_rotations(false, v.right_lasgun_yaws[index], v.right_lasgun_pitches[index])
		if v.right_lasgun_base_nodes[index] then
			pose_pivoted(v.unit, v.right_lasgun_base_nodes[index], RIGHT_LASGUN_PIVOTS[index], r_base_rot, mesh_offset)
		end
		pose_pivoted(v.unit, v.right_lasgun_nodes[index], RIGHT_LASGUN_PIVOTS[index], r_gun_rot, mesh_offset)
	end

	Animation.pose(v.unit, v.tracks)
	World.update_unit_and_children(v.world, v.unit)
end

local function world_muzzle (unit, node, mesh_point, mesh_forward)
	local pos = Unit.world_position(unit, node)
	local rot = Unit.world_rotation(unit, node)
	local muzzle_pos = pos + Quaternion.rotate(rot, Vector3(mesh_point[1], mesh_point[2], mesh_point[3]))
	local fwd = Vector3.normalize(Quaternion.rotate(rot, Vector3(mesh_forward[1], mesh_forward[2], mesh_forward[3])))
	return muzzle_pos, Quaternion.look(fwd, Vector3.up())
end

Vehicle.muzzle = function (v)
	return world_muzzle(v.unit, v.main_gun_node, MAIN_MUZZLE_MESH, { 0, -1, 0 })
end

Vehicle.front_muzzle = function (v)
	local pos = Unit.world_position(v.unit, v.front_node)
	local rot = Unit.world_rotation(v.unit, v.front_node)
	local muzzle_pos = pos + Quaternion.rotate(rot, Vector3(FRONT_MUZZLE_MESH[1], FRONT_MUZZLE_MESH[2], FRONT_MUZZLE_MESH[3]))
	local aim_rot = Quaternion.multiply(
		Quaternion.axis_angle(Vector3.up(), v.front_yaw),
		Quaternion.axis_angle(Vector3(-1, 0, 0), v.front_pitch)
	)
	local fwd = Vector3.normalize(Quaternion.rotate(Quaternion.multiply(rot, aim_rot), Vector3(0, -1, 0)))
	return muzzle_pos, Quaternion.look(fwd, Vector3.up())
end

Vehicle.side_muzzle = function (v, is_left, index)
	local node = is_left and v.left_lasgun_nodes[index] or v.right_lasgun_nodes[index]
	local pivot = is_left and LEFT_LASGUN_PIVOTS[index] or RIGHT_LASGUN_PIVOTS[index]
	local offset = is_left and LEFT_LASGUN_MUZZLE_OFFSET or RIGHT_LASGUN_MUZZLE_OFFSET
	local mesh_pt = { pivot[1] + offset[1], pivot[2] + offset[2], pivot[3] + offset[3] }
	local mesh_fwd = is_left and { 1, 0, 0 } or { -1, 0, 0 }
	return world_muzzle(v.unit, node, mesh_pt, mesh_fwd)
end

Vehicle.destroy = function (v)
	Weapons.cleanup(v)
	Exhaust.destroy(v.exhausts)
	WwiseWorld.stop_event(v.wwise, v.engine)
	if v.turret_moving then
		WwiseWorld.stop_event(v.wwise, v.turret_event)
	end
	if v.turret_stop_event then
		WwiseWorld.stop_event(v.wwise, v.turret_stop_event)
	end
	WwiseWorld.destroy_manual_source(v.wwise, v.source)
	World.destroy_unit(v.world, v.unit)
end

return Vehicle
