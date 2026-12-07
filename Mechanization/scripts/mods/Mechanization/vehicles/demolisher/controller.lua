local mod = get_mod("Mechanization")
local Settings = mod.load_module("vehicles/demolisher/settings")
local Animation = mod.load_module("vehicles/demolisher/animation")
local Weapons = mod.load_module("vehicles/demolisher/weapons")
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

-- Source unit 21dac8219c9ec07e faces +X (+Y left, +Z up); rotate +90 deg around Z to face +Y.
local MODEL_FACING_YAW = math.pi * 0.5
local MODEL_TO_FORWARD_YAW = -math.pi * 0.5

-- 1-based Stingray node indices on 21dac8219c9ec07e (preserved in derived unit).
local TURRET_NODE = 7
local LEFT_MELTA_NODE = 60
local RIGHT_MELTA_NODE = 68
local FRONT_NODE = 76

-- Measured muzzle offsets in each weapon node's local space (+X forward, +Z up).
local MAIN_MUZZLE_LOCAL = { 3.25, 0, 0.58 }
local FRONT_MUZZLE_LOCAL = { 1.61, 0, 0 }
local SIDE_MUZZLE_LOCAL = { 1.89, 0, 0 }

-- Measured hull bounds aligned with Lionheart (+Y forward).
local HULL_CENTER = { 0, 0.27, 2.66 }
local HULL_HALF_EXTENTS = { 3.4, 5.16, 2.66 }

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

local function local_aim_rotation (yaw, pitch)
	-- In source +X-forward space: yaw rotates around +Z, pitch rotates around -Y.
	return Quaternion.multiply(
		Quaternion.axis_angle(Vector3.up(), yaw),
		Quaternion.axis_angle(Vector3(0, -1, 0), pitch)
	)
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
		left_melta_yaw = 0,
		left_melta_pitch = 0,
		left_melta_can_fire = true,
		right_melta_yaw = 0,
		right_melta_pitch = 0,
		right_melta_can_fire = true,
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
		turret_node = TURRET_NODE,
		front_node = FRONT_NODE,
		left_melta_node = LEFT_MELTA_NODE,
		right_melta_node = RIGHT_MELTA_NODE,
		turret_rest_rotation = QuaternionBox(Unit.local_rotation(unit, TURRET_NODE)),
		front_rest_rotation = QuaternionBox(Unit.local_rotation(unit, FRONT_NODE)),
		left_melta_rest_rotation = QuaternionBox(Unit.local_rotation(unit, LEFT_MELTA_NODE)),
		right_melta_rest_rotation = QuaternionBox(Unit.local_rotation(unit, RIGHT_MELTA_NODE)),
		wwise = wwise,
		source = source,
		engine = WwiseWorld.trigger_resource_event(wwise, "wwise/events/world/play_tank_mission_engine_loop", source),
		rounds = Settings.magazine_size,
		next_shot = 0,
		front_rounds = Settings.front_magazine_size,
		next_front_shot = 0,
		left_melta_rounds = Settings.side_magazine_size,
		next_left_melta_shot = 0,
		right_melta_rounds = Settings.side_magazine_size,
		next_right_melta_shot = 0,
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

local function step_side_gun (v, inverse_body, control, is_left, dt)
	local can_fire_field = is_left and "left_melta_can_fire" or "right_melta_can_fire"
	if not control then
		v[can_fire_field] = true
		return
	end
	local yaw_field = is_left and "left_melta_yaw" or "right_melta_yaw"
	local pitch_field = is_left and "left_melta_pitch" or "right_melta_pitch"
	local pivot = Vehicle.side_muzzle(v, is_left)
	local direction = View.direction(v, control.yaw, control.pitch, pivot, Settings.shot_range)
	local desired_yaw, desired_pitch = View.angles(Quaternion.rotate(inverse_body, direction))
	local min_yaw = is_left and Settings.side_left_min_yaw or Settings.side_right_min_yaw
	local max_yaw = is_left and Settings.side_left_max_yaw or Settings.side_right_max_yaw
	v[can_fire_field] = SideArc.can_fire(desired_yaw, min_yaw, max_yaw, Settings.side_fire_yaw_margin)
	local target_yaw = math.clamp(desired_yaw, min_yaw, max_yaw)
	local target_pitch = math.clamp(desired_pitch, Settings.side_min_pitch, Settings.side_max_pitch)
	v[yaw_field] = approach(v[yaw_field], target_yaw, Settings.side_turn_speed * dt)
	v[pitch_field] = approach(v[pitch_field], target_pitch, Settings.side_pitch_speed * dt)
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
		local direction = View.direction(v, front.yaw, front.pitch, pivot, Settings.shot_range)
		local front_yaw, front_pitch = View.angles(Quaternion.rotate(inverse_body, direction))
		local target_yaw = math.clamp(front_yaw, -Settings.front_yaw_limit, Settings.front_yaw_limit)
		local target_pitch = math.clamp(front_pitch, Settings.front_min_pitch, Settings.front_max_pitch)
		v.front_yaw = approach(v.front_yaw, target_yaw, Settings.front_turn_speed * dt)
		v.front_pitch = approach(v.front_pitch, target_pitch, Settings.pitch_speed * dt)
	end
	step_side_gun(v, inverse_body, input.actions.left_melta, true, dt)
	step_side_gun(v, inverse_body, input.actions.right_melta, false, dt)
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
	-- Turret rotates in yaw only (no barrel pitch), matching Lionheart.
	local turret_rot = Quaternion.multiply(Quaternion.from_yaw_pitch_roll(angle_delta(v.turret_yaw, v.yaw), 0, 0), v.turret_rest_rotation:unbox())
	Unit.set_local_rotation(v.unit, v.turret_node, turret_rot)
	-- Hull lascannon rotates in yaw & pitch around its node pivot.
	Unit.set_local_rotation(v.unit, v.front_node, Quaternion.multiply(local_aim_rotation(v.front_yaw, v.front_pitch), v.front_rest_rotation:unbox()))
	-- Sponson multi-melta drums rotate in yaw only around their vertical drum axis; pitch adjusts shot trajectory.
	Unit.set_local_rotation(v.unit, v.left_melta_node, Quaternion.multiply(Quaternion.from_yaw_pitch_roll(v.left_melta_yaw, 0, 0), v.left_melta_rest_rotation:unbox()))
	Unit.set_local_rotation(v.unit, v.right_melta_node, Quaternion.multiply(Quaternion.from_yaw_pitch_roll(v.right_melta_yaw, 0, 0), v.right_melta_rest_rotation:unbox()))
	Animation.pose(v.unit, v.tracks)
	World.update_unit_and_children(v.world, v.unit)
end

local function node_muzzle (unit, node, local_offset, extra_pitch)
	local node_pos = Unit.world_position(unit, node)
	local node_rot = Unit.world_rotation(unit, node)
	local pos = node_pos + Quaternion.rotate(node_rot, Vector3(unpack(local_offset)))
	local forward_rot = Quaternion.multiply(node_rot, Quaternion.from_yaw_pitch_roll(MODEL_TO_FORWARD_YAW, 0, 0))
	if extra_pitch and extra_pitch ~= 0 then
		forward_rot = Quaternion.multiply(forward_rot, Quaternion.from_yaw_pitch_roll(0, extra_pitch, 0))
	end
	return pos, forward_rot
end

Vehicle.muzzle = function (v)
	-- Main turret barrel is rigid; pitch affects shot trajectory only, matching Lionheart.
	return node_muzzle(v.unit, v.turret_node, MAIN_MUZZLE_LOCAL, v.pitch)
end

Vehicle.front_muzzle = function (v)
	return node_muzzle(v.unit, v.front_node, FRONT_MUZZLE_LOCAL, 0)
end

Vehicle.side_muzzle = function (v, is_left)
	local node = is_left and v.left_melta_node or v.right_melta_node
	local pitch = is_left and v.left_melta_pitch or v.right_melta_pitch
	return node_muzzle(v.unit, node, SIDE_MUZZLE_LOCAL, pitch)
end

Vehicle.fire_fx = function (v)
	Vehicle.pose(v)
	local position, rotation = Vehicle.muzzle(v)
	World.create_particles(v.world, "content/fx/particles/environment/no_mans_land/tank_muzzle_flash", position, rotation, nil, v.particle_group)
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
