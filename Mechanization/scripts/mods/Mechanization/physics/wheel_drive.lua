local mod = get_mod("Mechanization")
local Terrain = mod.load_module("physics/wheel_terrain")
local GroundMotion = mod.load_module("physics/ground_motion")
local GroundInertia = mod.load_module("physics/ground_inertia")
local Motion = mod.load_module("physics/motion")
local WheelDrive = {}
local MAX_MOVEMENT_STEP = 1 / 60
local FULL_REVOLUTION = 2 * math.pi

local function wheel_angle (wheel, curvature, wheelbase)
	-- Positive yaw turns the forward (+Y) axis toward the left (-X).
	return wheel.front and math.atan2(curvature * wheelbase, 1 + curvature * wheel.position[1]) or 0
end

local function set_steering (v)
	local settings = v.type.settings
	local curvature = math.tan(v.steering) / settings.wheelbase
	for index, wheel in ipairs(v.wheels) do
		wheel.steering = wheel_angle(settings.wheels[index], curvature, settings.wheelbase)
	end
end

local function advance_phase (wheel, travel, radius)
	wheel.phase = (wheel.phase - travel / radius) % FULL_REVOLUTION
end

local function spin_wheels (v, travel)
	for _, wheel in ipairs(v.wheels) do
		advance_phase(wheel, travel, v.type.settings.wheel_radius)
	end
end

local function roll_wheels (v, origin, position, before, after, steering)
	local travel = Vector3.flat(position - origin)
	if Vector3.length_squared(travel) == 0 then
		return
	end
	-- Derive roll from support-plane travel, excluding spring and step corrections.
	local up = Quaternion.up(before) + Quaternion.up(after)
	travel.z = -Vector3.dot(up, travel) / up.z
	local settings = v.type.settings
	local curvature = math.tan(steering) / settings.wheelbase
	local radius = settings.wheel_radius
	for index, wheel in ipairs(v.wheels) do
		local mount = settings.wheels[index]
		local contact = Vector3(mount.position[1], mount.position[2], mount.position[3] - radius)
		local chord = travel + Quaternion.rotate(after, contact) - Quaternion.rotate(before, contact)
		local mid_angle = (wheel_angle(mount, curvature, settings.wheelbase) + wheel.steering) * 0.5
		local turn = Quaternion.from_yaw_pitch_roll(mid_angle, 0, 0)
		local local_forward = Quaternion.forward(turn)
		local direction = Vector3.normalize(Quaternion.rotate(before, local_forward) + Quaternion.rotate(after, local_forward))
		advance_phase(wheel, Vector3.dot(chord, direction), radius)
	end
end

local function approach (value, target, amount)
	return value + math.clamp(target - value, -amount, amount)
end

local function accelerate (speed, target, settings, dt)
	if target == 0 then
		return approach(speed, 0, settings.coasting_deceleration * dt)
	end
	if speed * target < 0 then
		local stopping_time = math.abs(speed) / settings.braking_deceleration
		if stopping_time >= dt then
			return approach(speed, 0, settings.braking_deceleration * dt)
		end
		return approach(0, target, settings.acceleration * (dt - stopping_time))
	end
	local rate = math.abs(target) < math.abs(speed) and settings.braking_deceleration or settings.acceleration
	return approach(speed, target, rate * dt)
end

local function support_normal (v, position, dt, vehicles)
	local settings = v.type.settings
	local normal = v.normal:unbox()
	local support = Terrain.support(v, position, v.yaw)
	if support then
		local angle = math.acos(math.clamp(Vector3.dot(normal, support), -1, 1))
		if angle > 0 then
			local blend = math.min(1 - math.exp(-settings.suspension_response * dt), settings.suspension_speed * dt / angle)
			normal = Vector3.normalize(Vector3.lerp(normal, support, blend))
		end
	end
	local _, accepted = GroundMotion.turn(v, v.yaw, normal, vehicles, Terrain.rotation)
	v.normal:store(accepted)
end

local function rear_offset (settings)
	local y, count = 0, 0
	for _, wheel in ipairs(settings.wheels) do
		if not wheel.front then
			y, count = y + wheel.position[2], count + 1
		end
	end
	return Vector3(0, y / count, 0)
end

local function drive_destination (origin, rear, offset, distance, yaw, delta, rotation, normal)
	local half_angle = delta * 0.5
	local forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll(yaw + half_angle, 0, 0))
	local chord = distance * (half_angle == 0 and 1 or math.sin(half_angle) / half_angle)
	local travel = forward * chord + (rear - Vector3.flat(Quaternion.rotate(rotation, offset)))
	-- Sweep along the support plane before correcting suspension height.
	travel.z = -Vector3.dot(normal, travel) / normal.z
	return origin + travel
end

local function turn_against_wall (v, origin, destination, rotation, yaw, turn, normal, vehicles)
	local outward = Motion.steering_wall_normal(v, origin, destination, rotation)
	if not outward then
		return
	end
	local retreat = Vector3.normalize(Vector3.flat(origin - destination))
	local radius = 0
	for _, shape in ipairs(v.type.settings.collision_shapes) do
		radius = math.max(radius, Vector3.length(Vector3(unpack(shape.center))) + Vector3.length(Vector3(unpack(shape.half))))
	end
	local heading = Terrain.rotation(yaw + turn, normal)
	local swing = radius * math.abs(turn)
	-- Wall pressure may move the chassis only by the clearance needed for this steering step.
	for _, direction in ipairs({ outward, retreat }) do
		direction.z = -Vector3.dot(normal, direction) / normal.z
		for _, scale in ipairs({ 0.25, 0.5, 1 }) do
			local shift = direction * (swing * scale)
			local point = origin + shift
			if Motion.steering_clearance(v, origin, point, rotation, vehicles)
				and Motion.rotation_clear(v, rotation, heading, vehicles, point, point) then
				return point, heading
			end
		end
	end
end

local function move (v, input, dt, vehicles)
	local settings = v.type.settings
	local origin = v.position:unbox()
	local throttle = input.axes.throttle
	local target = throttle * (throttle >= 0 and settings.forward_speed or settings.reverse_speed)
	if not v.airborne and throttle ~= v.throttle and (target == 0 or target * v.drive_speed < 0) then
		v.drive_speed = math.min(math.abs(v.drive_speed), math.abs(v.speed)) * (v.drive_speed < 0 and -1 or 1)
	end
	v.throttle = throttle
	local steering = v.steering
	local steering_target = -input.axes.steer * settings.steering_angle
	v.drive_speed = accelerate(v.drive_speed, target, settings, dt)
	v.steering = approach(steering, steering_target, settings.steering_speed * dt)
	set_steering(v)
	if not v.airborne then
		support_normal(v, origin, dt, vehicles)
	end
	local normal = v.normal:unbox()
	local current_rotation = Terrain.rotation(v.yaw, normal)
	if GroundInertia.step(v, Terrain.height(v, origin, current_rotation), current_rotation, dt, vehicles) then
		v.wheel_speed = v.airborne and v.drive_speed or v.speed
		if v.airborne then
			spin_wheels(v, v.wheel_speed * dt)
		else
			roll_wheels(v, origin, v.position:unbox(), current_rotation, current_rotation, steering)
		end
		return
	end
	-- The rear axle follows the arc. Capping yaw leaves rack angle and speed unchanged.
	local curvature = math.tan(v.steering) / settings.wheelbase
	local offset = rear_offset(settings)
	local rear = Vector3.flat(Quaternion.rotate(current_rotation, offset))
	local yaw, rotation, position, accepted_speed, terminal = v.yaw, current_rotation
	local travel_distance = v.drive_speed * dt
	local turn = math.clamp(curvature * v.drive_speed, -settings.max_yaw_rate, settings.max_yaw_rate) * dt
	local fraction = 0
	if turn ~= 0 then
		local function pose_at (t)
			local heading = Terrain.rotation(v.yaw + turn * t, normal)
			return drive_destination(origin, rear, offset, travel_distance * t, v.yaw, turn * t, heading, normal), heading
		end
		local curve_error = (math.abs(travel_distance * turn) + Vector3.length(offset) * turn^2) / (8 * normal.z)
		fraction = GroundMotion.drive_pose(v, pose_at, vehicles, curve_error, dt)
		position, rotation = pose_at(fraction)
		yaw = v.yaw + turn * fraction
		if fraction == 1 then
			accepted_speed = v.drive_speed -- Arc speed, not chord speed.
			v.slide_contact = nil
		end
	end
	if fraction < 1 then
		-- Preserve the reachable arc, then slide only over the unused interval.
		local start, old_yaw = position or origin, v.yaw
		local duration = dt * (1 - fraction)
		local forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll(yaw, 0, 0))
		local distance_left = travel_distance * (1 - fraction)
		local requested = forward * distance_left
		local rear_at_start = Vector3.flat(Quaternion.rotate(rotation, offset))
		local destination = drive_destination(start, rear_at_start, offset, distance_left, yaw, 0, rotation, normal)
		local had_arc = fraction > 0
		local saved_drive_speed = v.drive_speed
		v.position:store(start)
		v.yaw = yaw
		position, terminal = GroundMotion.translate(v, destination, rotation, vehicles, requested, duration, target)
		-- When an arc succeeded for part of the step and the remaining slide hit a wall,
		-- do not let a tiny residual duration exaggerate wall braking below the arc's own speed.
		if had_arc and math.abs(v.drive_speed) < math.abs(saved_drive_speed) then
			v.drive_speed = math.lerp(saved_drive_speed, v.drive_speed, 1 - fraction)
		end
		terminal = terminal / (1 - fraction)
		local accepted_travel = Vector3.flat(position - start)
		local accepted_distance = Vector3.dot(accepted_travel, forward)
		-- The sweep can leave a sub-resolution terminal speed without advancing the hull.
		local wall_stalled = math.abs(v.drive_speed) * duration <= 0.00001 and Vector3.length_squared(accepted_travel) <= 1e-10
		if turn ~= 0 and accepted_distance * distance_left > 0 and not wall_stalled then
			local turn_left = turn * (1 - fraction)
			local allowed_turn = math.clamp(curvature * accepted_distance, math.min(0, turn_left), math.max(0, turn_left))
			v.position:store(position)
			local accepted_yaw, _, turned_position = GroundMotion.turn(v, yaw + allowed_turn, normal, vehicles, Terrain.rotation, offset, duration)
			yaw, rotation, position = accepted_yaw, Terrain.rotation(accepted_yaw, normal), turned_position
		elseif turn ~= 0 and throttle > 0 and distance_left > 0 and input.axes.steer ~= 0 and wall_stalled then
			-- A blocked motor still presses the steered wheels against the wall. The
			-- reaction can rotate the chassis at crawl rate without adding drive speed.
			local pressure_speed = math.max(travel_distance / dt, math.min(target, math.sqrt(settings.acceleration * 0.05)))
			local turn_left = math.clamp(curvature * pressure_speed, -settings.max_yaw_rate, settings.max_yaw_rate) * duration
			local point, heading = turn_against_wall(v, position, destination, rotation, yaw, turn_left, normal, vehicles)
			if point then
				position, rotation, yaw = point, heading, yaw + turn_left
			end
		end
		v.yaw = old_yaw
		v.position:store(origin) -- The suspension still integrates from the original height.
	end
	local travel = Vector3.flat(position - origin)
	local floor = Terrain.height(v, position, rotation)
	-- Suspension correction must not slide the chassis sideways along a slope.
	local height = GroundInertia.height(v, floor, dt)
	position = Motion.vertical(v, position, height, rotation, vehicles)
	if v.vertical_speed < 0 and (position.z > height + 0.001 or floor and position.z <= floor + 0.01) then
		v.vertical_speed = 0
	end
	local rear_travel = travel + Vector3.flat(Quaternion.rotate(rotation, offset)) - rear
	local forward = Quaternion.forward(Quaternion.from_yaw_pitch_roll((v.yaw + yaw) * 0.5, 0, 0))
	v.speed = accepted_speed or Vector3.dot(rear_travel, forward) / dt
	v.position:store(position)
	v.yaw = yaw
	v.wheel_speed = v.speed
	roll_wheels(v, origin, position, current_rotation, rotation, steering)
	-- Jumps inherit rear-axle velocity, excluding the visual root's swing.
	v.horizontal_velocity:store(Vector3.flat(terminal or rear_travel) * (1 / dt))
end

WheelDrive.step = function (v, input, dt, vehicles)
	if dt <= 0 then
		return
	end
	local count = math.ceil(dt / MAX_MOVEMENT_STEP)
	for _ = 1, count do
		local vectors, quaternions, matrices = Script.temp_count()
		move(v, input, dt / count, vehicles)
		Script.set_temp_count(vectors, quaternions, matrices)
	end
end

WheelDrive.animate = function (v, dt)
	if not v.stream then
		return -- The authoritative step already integrates the accepted substeps.
	end
	set_steering(v)
	local position, normal = v.position:unbox(), v.normal:unbox()
	local previous = v.wheel_pose
	if not previous then
		v.wheel_pose = { position = Vector3Box(position), normal = Vector3Box(normal), yaw = v.yaw, steering = v.steering }
		return
	end
	-- Wheel speed differing from body speed signals airborne free spin.
	if v.wheel_speed ~= v.speed then
		spin_wheels(v, v.wheel_speed * dt)
	elseif v.wheel_speed ~= 0 then
		local before = Terrain.rotation(previous.yaw, previous.normal:unbox())
		local after = Terrain.rotation(v.yaw, normal)
		roll_wheels(v, previous.position:unbox(), position, before, after, previous.steering)
	end
	previous.position:store(position)
	previous.normal:store(normal)
	previous.yaw, previous.steering = v.yaw, v.steering
end

return WheelDrive
