local mod = get_mod("Mechanization")
local Settings = mod.load_module("vehicles/dozer/settings")
local Animation = mod.load_module("vehicles/dozer/animation")
local Arm = mod.load_module("vehicles/dozer/arm")
local Weapons = mod.load_module("vehicles/dozer/weapons")
local Attachments = mod.load_module("vehicles/dozer/attachments")
local Materials = mod.load_module("vehicles/dozer/materials")
local Lighting = mod.load_module("vehicles/lighting")
local Exhaust = mod.load_module("vehicles/exhaust")
local Chassis = mod.load_module("physics/wheel_chassis")
local GroundInertia = mod.load_module("physics/ground_inertia")
local GroundMotion = mod.load_module("physics/ground_motion")
local Motion = mod.load_module("physics/motion")
local Surfaces = mod.load_module("physics/surfaces")
local rotation_at = mod.load_module("physics/wheel_terrain").rotation
local Vehicle = {}
local EngineAudio = Settings.engine_audio
local ArmAudio = Settings.arm_audio
-- Retain failed teardown handles across reloads.
local pending_cleanup = mod:persistent_table("dozer_pending_cleanup")
local MAX_STEP = 1 / 60
local MIN_NORMAL_Z = math.cos(Settings.max_slope)
local PROBE_LIFT = Settings.max_step_height + Settings.suspension_travel
local TREAD_THICKNESS = 0.025
local CONTACT_GAP = 0.02
local TRACK_SIDES = { -1, 1 }

local function tread_hit (v, world, origin, destination, half, rotation)
	local nearest
	for _, hit in ipairs(PhysicsWorld.linear_obb_sweep(world, origin, destination, half, rotation,
		16, "collision_filter", "filter_player_mover") or {}) do
		if hit.normal.z >= MIN_NORMAL_Z and not v.parts[Actor.unit(hit.actor)] and Surfaces.is_ground(hit.actor)
			and (not nearest or hit.distance < nearest.distance) then
			nearest = hit
		end
	end
	if nearest then
		nearest.support = true
	end
	return nearest
end

local function tread_hits (v, origin, destination, rotation, lift, leading)
	local hits = {}
	local world = World.physics_world(v.world)
	local half = Vector3(Settings.track_half_width, Settings.track_contact_half_length, TREAD_THICKNESS)
	for _, side in ipairs(TRACK_SIDES) do
		local x = side * Settings.track_half_gauge
		for _, y in ipairs(Settings.track_contact_y) do
			local offset = Quaternion.rotate(rotation, Vector3(x, y, Settings.track_contact_bottom + TREAD_THICKNESS + lift))
			hits[#hits + 1] = tread_hit(v, world, origin + offset, destination + offset, half, rotation)
		end
		if leading then
			for _, segment in ipairs(Settings.track_leading_segments) do
				local first = Vector3(x, segment[1], segment[2])
				local last = Vector3(x, segment[3], segment[4])
				local axis = Vector3.normalize(last - first)
				local up = Vector3.cross(Vector3.right(), axis)
				local offset = Quaternion.rotate(rotation, (first + last) * 0.5 + up * TREAD_THICKNESS + Vector3.up() * lift)
				local segment_half = Vector3(Settings.track_half_width, Vector3.distance(first, last) * 0.5, TREAD_THICKNESS)
				local segment_rotation = Quaternion.multiply(rotation, Quaternion.look(axis, up))
				hits[#hits + 1] = tread_hit(v, world, origin + offset, destination + offset, segment_half, segment_rotation)
			end
		end
	end
	return hits
end

local function support (v, position, rotation)
	local origin = position + Vector3.up() * PROBE_LIFT
	local destination = position - Vector3.up() * 4
	local nearest, normals = nil, Vector3.zero()
	for _, hit in ipairs(tread_hits(v, origin, destination, rotation, 0, true)) do
		normals = normals + hit.normal
		if not nearest or hit.distance < nearest.distance then
			nearest = hit
		end
	end
	if nearest then
		return origin.z - nearest.distance + CONTACT_GAP, nearest.actor, Vector3.normalize(normals)
	end
end

local function support_normal (v, position, yaw)
	-- Use yaw-only probes so current tilt cannot change the fitted support plane.
	local rotation = Quaternion.from_yaw_pitch_roll(yaw, 0, 0)
	local origin = position + Vector3.up() * PROBE_LIFT
	local destination = position - Vector3.up() * 4
	local hits = tread_hits(v, origin, destination, rotation, 0)
	local count = #hits
	if count == 0 then
		return
	end
	local normals = Vector3.zero()
	local x, y, z, xx, yy, xy, xz, yz = 0, 0, 0, 0, 0, 0, 0, 0
	for _, hit in ipairs(hits) do
		local point = hit.position - position
		local px, py, pz = point.x, point.y, point.z
		x, y, z = x + px, y + py, z + pz
		xx, yy, xy = xx + px * px, yy + py * py, xy + px * py
		xz, yz = xz + px * pz, yz + py * pz
		normals = normals + hit.normal
	end
	if count >= 3 then
		local a, b, c = xx - x * x / count, xy - x * y / count, yy - y * y / count
		local d, e = xz - x * z / count, yz - y * z / count
		local determinant = a * c - b * b
		if determinant > math.max(a * c * 0.000001, 0.000001) then
			local lateral = Vector3((b * e - c * d) / determinant, (b * d - a * e) / determinant, 0)
			local slope = Vector3.length(lateral)
			local limit = math.tan(Settings.max_slope)
			if slope > limit then
				lateral = lateral * (limit / slope)
			end
			return Vector3.normalize(lateral + Vector3.up())
		end
	end
	-- Average contact normals when the plane fit is underdetermined.
	return Vector3.normalize(normals)
end

Vehicle.spawn_position = function (world, position)
	return Surfaces.ground(world, position, Settings.max_step_height, 4, MIN_NORMAL_Z)
end

Vehicle.bounds = function ()
	return Vector3(unpack(Settings.bounds_center)), Vector3(unpack(Settings.bounds_half))
end

Vehicle.supports_contact = function (_, normal)
	return normal.z >= MIN_NORMAL_Z
end

Vehicle.support_height = support

Vehicle.sweep_support = function (v, origin, destination, rotation)
	if destination.x == origin.x and destination.y == origin.y and destination.z > origin.z then
		return {}
	end
	return tread_hits(v, origin, destination, rotation, Settings.suspension_travel, true)
end

Vehicle.visual_bounds = function ()
	return Vector3(unpack(Settings.visual_bounds_center)), Vector3(unpack(Settings.visual_bounds_half))
end

local function configure_render (unit)
	Unit.set_unit_culling(unit, false)
	for i = 1, Unit.num_lod_objects(unit) do
		LODObject.set_static_select(Unit.lod_object(unit, i), 0)
	end
end

Vehicle.create = function (world, position, yaw)
	local unit
	local attachments, headlight = {}, {}
	local exhausts
	local engine = { load = 0 }
	local arm_audio = {}
	local ok, vehicle = pcall(function ()
		-- Spawn without the prop's flow; apply the facing correction below the gameplay root.
		unit = assert(World.spawn_unit_ex(world, Settings.unit, nil, position, Quaternion.identity(), false), "Failed to spawn Dozer unit")
		local facing = Quaternion.from_yaw_pitch_roll(math.pi, 0, 0)
		local actors = Chassis.capture_actors(unit, position, facing)
		local hit_actor = assert(actors[1], "Dozer unit has no query actor").actor
		for _, entry in ipairs(actors) do
			Actor.set_collision_enabled(entry.actor, false)
			Actor.set_scene_query_enabled(entry.actor, true)
		end
		local animation = Animation.capture(unit)
		local animation_nodes = {}
		for _, node in ipairs(animation.nodes) do
			assert(Unit.scene_graph_parent(unit, node) == 1, "Dozer animation node is not a root child")
			animation_nodes[node] = true
		end
		for node = 2, Unit.num_scene_graph_items(unit) do
			if not animation_nodes[node] and Unit.scene_graph_parent(unit, node) == 1 then
				Unit.set_local_position(unit, node, Quaternion.rotate(facing, Unit.local_position(unit, node)))
				Unit.set_local_rotation(unit, node, Quaternion.multiply(facing, Unit.local_rotation(unit, node)))
			end
		end
		World.update_unit_and_children(world, unit)
		for _, spec in ipairs(Settings.attachments) do
			if spec.node == "ap_03" then
				assert(spec.spawnPath and spec.spawnPath ~= spec.sourcePath, "Dozer requires its private derived arm")
			end
		end
		Attachments.spawn(world, unit, Settings.attachments, attachments)
		Materials.apply(unit, Settings.source_unit)
		configure_render(unit)
		local arm_index, skull_index
		for index, child in ipairs(attachments) do
			Materials.apply(child.unit, child.sourcePath)
			configure_render(child.unit)
			if child.node == "ap_03" then
				arm_index = index
			elseif child.node == "ap_04" then
				skull_index = index
			end
		end
		-- Reverse teardown removes the skull before its arm parent.
		assert(arm_index and skull_index and skull_index > arm_index, "Invalid Dozer arm attachment order")
		World.update_unit_and_children(world, unit)
		local arm_unit = attachments[arm_index].unit
		local arm = Arm.capture(arm_unit)
		World.update_unit_and_children(world, unit)
		Attachments.mount_skull(world, attachments[skull_index], arm_unit, Arm.shoulder_node(arm))
		World.update_unit_and_children(world, unit)
		Lighting.create_groups(world, unit, Settings.lighting, headlight)
		Lighting.try_configure_lens(unit, Settings.lighting.main_lens)
		Lighting.try_configure_lens(unit, Settings.lighting.side_lens)
		exhausts = {}
		Exhaust.create(world, unit, Settings.exhausts, exhausts)
		engine.wwise = Managers.world:wwise_world(world)
		engine.source = assert(WwiseWorld.make_manual_source(engine.wwise, unit, 1), "Failed to create Dozer engine source")
		WwiseWorld.set_source_parameter(engine.wwise, engine.source, "payload_speed", 0)
		WwiseWorld.set_dry_environment_for_source(engine.wwise, engine.source, EngineAudio.idle_dry)
		engine.event = assert(WwiseWorld.trigger_resource_event(engine.wwise, EngineAudio.event, engine.source), "Failed to start Dozer engine loop")
		arm_audio.wwise = engine.wwise
		arm_audio.source = assert(WwiseWorld.make_manual_source(arm_audio.wwise, arm_unit, Arm.shoulder_node(arm)), "Failed to create Dozer arm audio source")
		WwiseWorld.set_dry_environment_for_source(arm_audio.wwise, arm_audio.source, ArmAudio.move_dry)
		return {
			engine = engine,
			arm_audio = arm_audio,
			unit = unit,
			parts = { [unit] = true },
			attachments = attachments,
			arm_state = arm,
			headlight = headlight,
			exhausts = exhausts,
			world = world,
			actors = actors,
			hit_actor = hit_actor,
			facing = QuaternionBox(facing),
			animation = animation,
			position = Vector3Box(position),
			normal = Vector3Box(Vector3.up()),
			horizontal_velocity = Vector3Box(Vector3.zero()),
			yaw = yaw,
			airborne = false,
			drive_speed = 0,
			turn_velocity = 0,
			vertical_speed = 0,
			speed = 0,
			turn = 0,
			left_speed = 0,
			right_speed = 0,
		}
	end)
	if not ok then
		if unit then
			local cleaned, cleanup_error = pcall(Vehicle.destroy, {
				world = world, unit = unit, attachments = attachments, headlight = headlight, exhausts = exhausts, engine = engine, arm_audio = arm_audio,
			})
			if not cleaned then
				error(string.format("%s; Dozer rollback failed: %s", tostring(vehicle), tostring(cleanup_error)), 0)
			end
		end
		error(vehicle, 0)
	end
	return vehicle
end

Vehicle.can_spawn = function (v, vehicles, ignored_units)
	local position = v.position:unbox()
	local normal = support_normal(v, position, v.yaw)
	if not normal then
		return false
	end
	local rotation = rotation_at(v.yaw, normal)
	local height = support(v, position, rotation)
	if not height then
		return false
	end
	position.z = height
	if not Motion.spawn_clear(v, position, rotation, vehicles, ignored_units) then
		return false
	end
	v.position:store(position)
	v.normal:store(normal)
	return true
end

local function approach (value, target, acceleration, braking, dt)
	local rate = (value * target < 0 or math.abs(target) < math.abs(value)) and braking or acceleration
	return value + math.clamp(target - value, -rate * dt, rate * dt)
end

local function set_tracks (v, speed, turn)
	local difference = turn * Settings.track_half_gauge
	v.left_speed, v.right_speed = speed - difference, speed + difference
end

local function move (v, axes, dt, vehicles)
	local origin = v.position:unbox()
	local old_yaw, old_normal = v.yaw, v.normal:unbox()
	local target_speed = axes.throttle * (axes.throttle >= 0 and Settings.forward_speed or Settings.reverse_speed)
	v.drive_speed = approach(v.drive_speed, target_speed, Settings.acceleration, Settings.braking_deceleration, dt)
	local steering_direction = axes.throttle ~= 0 and axes.throttle or v.drive_speed
	steering_direction = steering_direction < 0 and -1 or 1
	local target_turn = -axes.steer * Settings.turn_speed * steering_direction
	v.turn_velocity = approach(v.turn_velocity, target_turn, Settings.turn_acceleration, Settings.turn_deceleration, dt)
	local current_rotation = rotation_at(old_yaw, old_normal)
	if GroundInertia.step(v, support(v, origin, current_rotation), current_rotation, dt, vehicles) then
		v.turn = 0
		set_tracks(v, v.airborne and v.drive_speed or v.speed, v.airborne and v.turn_velocity or 0)
		return
	end
	local pivot = Vector3(unpack(Settings.track_pivot))
	local anchor = origin + Vector3.flat(Quaternion.rotate(current_rotation, pivot))
	local yaw = old_yaw + v.turn_velocity * dt
	local turn_root = anchor - Vector3.flat(Quaternion.rotate(rotation_at(yaw, old_normal), pivot))
	local forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll((old_yaw + yaw) * 0.5, 0, 0))
	local requested = forward * (v.drive_speed * dt)
	local normal = support_normal(v, turn_root + requested, yaw)
	if normal then
		local tilt = math.acos(math.clamp(Vector3.dot(old_normal, normal), -1, 1))
		if tilt > 0 then
			local blend = math.min(1 - math.exp(-Settings.suspension_response * dt), Settings.suspension_speed * dt / tilt)
			normal = Vector3.normalize(Vector3.lerp(old_normal, normal, blend))
		end
	else
		normal = old_normal
	end
	yaw, normal, turn_root = GroundMotion.turn(v, yaw, normal, vehicles, rotation_at, pivot, dt)
	forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll((old_yaw + yaw) * 0.5, 0, 0))
	requested = forward * (v.drive_speed * dt)
	local destination = turn_root + requested
	local rotation = rotation_at(yaw, normal)
	local height = support(v, destination, rotation)
	v.position:store(turn_root)
	destination.z = GroundInertia.height(v, height, dt)
	local position, terminal = GroundMotion.translate(v, destination, rotation, vehicles, requested, dt, target_speed)
	if position.z > destination.z + 0.001 and v.vertical_speed < 0 then
		v.vertical_speed = 0
	end
	v.position:store(position)
	v.normal:store(normal)
	v.yaw = yaw
	v.turn = (yaw - old_yaw) / dt
	-- Exclude the root's swing around the tread pivot from drive speed.
	v.speed = Vector3.dot(Vector3.flat(position - turn_root), forward) / dt
	v.turn_velocity = v.turn
	set_tracks(v, v.speed, v.turn)
	GroundInertia.record(v, turn_root, dt, terminal)
end

Vehicle.step = function (v, input, dt, vehicles)
	if dt <= 0 then
		return
	end
	local count = math.ceil(dt / MAX_STEP)
	for _ = 1, count do
		local vectors, quaternions, matrices = Script.temp_count()
		move(v, input.axes, dt / count, vehicles)
		Script.set_temp_count(vectors, quaternions, matrices)
	end
end

Vehicle.animate = function (v, dt)
	-- The -Y to +Y facing correction swaps the track sides.
	Animation.advance(v.animation, v.right_speed, v.left_speed, dt)
	local engine = v.engine
	if engine and engine.event and dt > 0 then
		-- Interpolated track speeds drive client audio; only the host adds throttle load.
		local track_speed = math.max(math.abs(v.left_speed), math.abs(v.right_speed))
		local throttle = v.input and math.abs(v.input.axes.throttle) or 0
		local target = math.clamp(math.max(track_speed / Settings.forward_speed, throttle * EngineAudio.throttle_load), 0, 1)
		engine.load = math.lerp(engine.load, target, 1 - math.exp(-EngineAudio.response * dt))
		WwiseWorld.set_source_parameter(engine.wwise, engine.source, "payload_speed", engine.load * EngineAudio.max_payload_speed)
		WwiseWorld.set_dry_environment_for_source(engine.wwise, engine.source, math.lerp(EngineAudio.idle_dry, EngineAudio.loaded_dry, engine.load))
	end
	local arm = Vehicle.arm(v)
	local arm_audio = v.arm_audio
	if arm and arm_audio and arm_audio.source and dt > 0 then
		local yaw, shoulder, elbow, wrist, extension, closure = Arm.parameters(arm)
		if arm_audio.last_yaw ~= nil then
			local dyaw = (yaw - arm_audio.last_yaw + math.pi) % (2 * math.pi) - math.pi
			local delta = math.abs(dyaw) + math.abs(shoulder - arm_audio.last_shoulder)
				+ math.abs(elbow - arm_audio.last_elbow) + math.abs(wrist - arm_audio.last_wrist) * 0.6
				+ math.abs(extension - arm_audio.last_extension) * 2.5
			local moving = delta / dt > ArmAudio.stop_speed
			arm_audio.idle = moving and 0 or (arm_audio.idle or 0) + dt
			arm_audio.travel = moving and ((arm_audio.travel or 0) + delta) or (arm_audio.moving and (arm_audio.travel or 0) or 0)
			if moving and not arm_audio.moving and arm_audio.travel >= ArmAudio.start_travel then
				if arm_audio.stop_event then
					WwiseWorld.stop_event(arm_audio.wwise, arm_audio.stop_event)
					arm_audio.stop_event = nil
				end
				arm_audio.move_event = WwiseWorld.trigger_resource_event(arm_audio.wwise, ArmAudio.move_start, arm_audio.source)
				arm_audio.moving = true
			elseif moving and arm_audio.moving and (not arm_audio.move_event or not WwiseWorld.is_playing(arm_audio.wwise, arm_audio.move_event)) then
				arm_audio.move_event = WwiseWorld.trigger_resource_event(arm_audio.wwise, ArmAudio.move_start, arm_audio.source)
			elseif arm_audio.moving and arm_audio.idle >= ArmAudio.stop_delay then
				if arm_audio.move_event then
					WwiseWorld.stop_event(arm_audio.wwise, arm_audio.move_event)
					arm_audio.move_event = nil
				end
				arm_audio.stop_event = WwiseWorld.trigger_resource_event(arm_audio.wwise, ArmAudio.move_stop, arm_audio.source)
				arm_audio.moving = false
				arm_audio.travel = 0
			end
			if arm_audio.last_closure <= 0.05 and closure > 0.05 then
				WwiseWorld.trigger_resource_event(arm_audio.wwise, ArmAudio.clamp_start, arm_audio.source)
			end
			if arm_audio.last_closure < 0.85 and closure >= 0.85 then
				WwiseWorld.trigger_resource_event(arm_audio.wwise, ArmAudio.clamp_hit, arm_audio.source)
			end
		end
		arm_audio.last_yaw = yaw
		arm_audio.last_shoulder = shoulder
		arm_audio.last_elbow = elbow
		arm_audio.last_wrist = wrist
		arm_audio.last_extension = extension
		arm_audio.last_closure = closure
	end
end

Vehicle.arm = function (v)
	local arm = v.arm_state
	return arm and Unit.alive(arm.unit) and arm or nil
end

Vehicle.pose = function (v)
	local position, rotation = v.position:unbox(), rotation_at(v.yaw, v.normal:unbox())
	Unit.set_local_position(v.unit, 1, position)
	Unit.set_local_rotation(v.unit, 1, rotation)
	Animation.pose(v.unit, v.animation, v.facing:unbox())
	local arm = Vehicle.arm(v)
	if arm then
		Arm.pose(arm)
	end
	World.update_unit_and_children(v.world, v.unit)
	Chassis.pose_actors(v.actors, position, rotation)
end

Vehicle.destroy = function (v)
	-- Take cleanup ownership before any engine call can fail.
	pending_cleanup[v.unit] = v
	local arm_audio = v.arm_audio
	if arm_audio then
		if arm_audio.moving and arm_audio.source then
			WwiseWorld.trigger_resource_event(arm_audio.wwise, ArmAudio.move_stop, arm_audio.source)
			arm_audio.moving = false
		end
		if arm_audio.move_event then
			WwiseWorld.stop_event(arm_audio.wwise, arm_audio.move_event)
			arm_audio.move_event = nil
		end
		if arm_audio.source then
			WwiseWorld.destroy_manual_source(arm_audio.wwise, arm_audio.source)
			arm_audio.source = nil
		end
	end
	local engine = v.engine
	if engine then
		if engine.event then
			WwiseWorld.stop_event(engine.wwise, engine.event)
			engine.event = nil
		end
		if engine.source then
			WwiseWorld.destroy_manual_source(engine.wwise, engine.source)
			engine.source = nil
		end
	end
	v.arm_state = nil
	Weapons.cancel(v)
	if v.exhausts then
		Exhaust.destroy(v.exhausts)
	end
	if v.headlight then
		Lighting.destroy_groups(v.world, v.headlight)
	end
	Attachments.destroy(v.world, v.attachments or {})
	if Unit.alive(v.unit) then
		World.destroy_unit(v.world, v.unit)
		assert(not Unit.alive(v.unit), "Dozer parent remains alive")
	end
	pending_cleanup[v.unit] = nil
end

Vehicle.retry_cleanup = function ()
	for _, v in pairs(pending_cleanup) do
		Vehicle.destroy(v)
	end
end

return Vehicle
