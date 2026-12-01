local mod = get_mod("Mechanization")
local Motion = mod.load_module("physics/motion")
local Contacts = mod.load_module("physics/contacts")
local GroundMotion = {}
local TURN_STEP = math.rad(1)
local MAX_PUSH_RESWEEPS = 16

local WALL_DRAG = 1.6
local WALL_SLIDE_LIMIT = 0.85
local WALL_STALL_COS = 0.35 -- > ~70 deg incidence (nearly head-on) cannot slide meaningfully
local CONTACT_EPSILON = 0.000001

local function scale_horizontal (value, scale)
	return Vector3(value.x * scale, value.y * scale, value.z)
end

GroundMotion.translate = function (vehicle, destination, rotation, vehicles, requested, dt, target_speed)
	requested = Vector3.flat(requested)
	local distance = Vector3.length(requested)
	local previous = vehicle.slide_contact
	vehicle.slide_contact = nil
	if distance <= CONTACT_EPSILON then
		local position = Motion.translate(vehicle, destination, rotation, vehicles)
		vehicle.drive_speed = 0
		return position, Vector3.zero()
	end
	local sign = vehicle.drive_speed < 0 and -1 or 1
	local settings = vehicle.type.settings
	local maximum = target_speed and target_speed * sign > 0 and math.abs(target_speed)
		or (sign < 0 and settings.reverse_speed or settings.forward_speed)
	local contact, walls = nil, 0
	local first_actor, first_normal
	local function response (remaining, terminal, normal, actor, fraction, multiple_walls, time_left, incoming_terminal, incoming_remaining)
		if multiple_walls then
			walls, contact = 2, nil
			return remaining, terminal
		end
		local supports = vehicle.type.controller.supports_contact
		if supports and supports(vehicle, normal) or Vector3.length_squared(Vector3.flat(normal)) <= CONTACT_EPSILON then
			return remaining, terminal
		end
		normal = Vector3.normalize(Vector3.flat(normal))
		if first_normal and first_actor == actor and Vector3.dot(first_normal, normal) > 0.995 then
			return remaining, terminal
		end
		walls = walls + 1
		if walls > 1 then
			contact = nil
			return remaining, terminal
		end
		first_actor, first_normal = actor, normal
		local incoming = Vector3.flat(incoming_terminal)
		local incoming_length = Vector3.length(incoming)
		if incoming_length <= CONTACT_EPSILON then
			return remaining, terminal
		end
		local heading = incoming / incoming_length
		local inward = math.clamp(-Vector3.dot(heading, normal), 0, 1)
		if inward <= CONTACT_EPSILON then
			return remaining, terminal
		end
		local tangent = heading + normal * inward
		local ratio = Vector3.length(tangent)
		local length = Vector3.length(Vector3.flat(terminal))
		if ratio <= CONTACT_EPSILON or length <= CONTACT_EPSILON then
			return scale_horizontal(remaining, 0), scale_horizontal(terminal, 0)
		end
		tangent = tangent / ratio
		-- Nonlinear retention: near head-on (small ratio) stalls out, shallow grazing slides easily but below full speed.
		local factor = ratio <= WALL_STALL_COS and 0
			or WALL_SLIDE_LIMIT * ((ratio - WALL_STALL_COS) / (1 - WALL_STALL_COS))^2
		if factor <= CONTACT_EPSILON then
			return scale_horizontal(remaining, 0), scale_horizontal(terminal, 0)
		end
		local retained = factor
		-- A fresh same-face witness does not pay the same incidence loss again.
		if previous and previous.actor == actor and previous.sign == sign and (previous.factor or 0) > 0
			and Vector3.dot(previous.normal:unbox(), normal) > 0.995
			and Vector3.dot(previous.tangent:unbox(), tangent) > 0
		then
			retained = math.min(1, factor / previous.factor)
		end
		local target = math.min(distance * retained, maximum * dt * factor, incoming_length)
		local drag = WALL_DRAG * inward * time_left
		local decay = math.exp(-drag)
		local mean = drag > CONTACT_EPSILON and (1 - decay) / drag or 1 - drag * 0.5
		local remaining_scale = target / length * mean
		local remaining_length = Vector3.length(Vector3.flat(remaining))
		if remaining_length > 0 then
			remaining_scale = math.min(remaining_scale, Vector3.length(Vector3.flat(incoming_remaining)) / remaining_length)
		end
		contact = { actor = actor, normal = Vector3Box(normal), tangent = Vector3Box(tangent), factor = factor, sign = sign }
		return scale_horizontal(remaining, remaining_scale), scale_horizontal(terminal, target / length * decay)
	end
	local position, _, terminal, clear = Motion.translate(vehicle, destination, rotation, vehicles, response, dt)
	if clear then
		return position, requested
	end
	terminal = Vector3.flat(terminal)
	local length = Vector3.length(terminal)
	if length > distance then
		terminal = terminal * (distance / length)
		length = distance
	end
	vehicle.drive_speed = sign * length / dt
	if walls == 1 and length > CONTACT_EPSILON then
		vehicle.slide_contact = contact
	end
	return position, terminal
end

GroundMotion.drive_pose = function (vehicle, pose_at, vehicles, curve_error, dt)
	local fraction, hit = Motion.pose_fraction(vehicle, pose_at, vehicles, curve_error)
	if hit and dt and dt > 0 then
		local attempted = {}
		for resweeps = 0, MAX_PUSH_RESWEEPS do
			if not hit then
				break
			end
			Contacts.record(vehicle, hit, dt)
			if resweeps == MAX_PUSH_RESWEEPS or attempted[hit.unit] then
				break
			end
			attempted[hit.unit] = true
			local contact_fraction = 1 - hit.fraction
			local needed = hit.approach * contact_fraction
			local moved = Contacts.push(vehicle, hit, needed, dt * contact_fraction, vehicles)
			local moved_len = Vector3.length(moved)
			if moved_len <= 0.000001 then
				break
			end
			fraction, hit = Motion.pose_fraction(vehicle, pose_at, vehicles, curve_error)
		end
	end
	return fraction
end

GroundMotion.turn = function (vehicle, target, normal, vehicles, rotation_at, pivot, dt)
	local delta = (target - vehicle.yaw + math.pi) % (math.pi * 2) - math.pi
	local old_normal = vehicle.normal:unbox()
	local yaw, accepted_normal = vehicle.yaw, old_normal
	local origin, position, anchor
	if pivot then
		origin = vehicle.position:unbox()
		position = origin
		anchor = origin + Vector3.flat(Quaternion.rotate(rotation_at(yaw, old_normal), pivot))
	end
	local count = math.max(1, math.ceil(math.abs(delta) / TURN_STEP))
	for index = 1, count do
		local candidate = vehicle.yaw + delta * index / count
		local turn = candidate - yaw
		if turn ~= 0 then
			local function pose_at (t)
				local rotation = rotation_at(yaw + turn * t, old_normal)
				local root = pivot and anchor - Vector3.flat(Quaternion.rotate(rotation, pivot)) or vehicle.position:unbox()
				return root, rotation
			end
			local curve_error = pivot and Vector3.length(pivot) * turn^2 / 8 or 0
			local fraction = GroundMotion.drive_pose(vehicle, pose_at, vehicles, curve_error, dt and dt / count)
			if pivot then
				position = pose_at(fraction)
			end
			yaw = yaw + turn * fraction
			if fraction < 1 then
				break
			end
		end
	end
	-- A blocked suspension adjustment must not cancel independently valid steering.
	-- Do not shift the root sideways when only the suspension tilt changes.
	local tilt = math.acos(math.clamp(Vector3.dot(old_normal, normal), -1, 1))
	count = math.max(1, math.ceil(tilt / TURN_STEP))
	for index = 1, count do
		local candidate = Vector3.normalize(Vector3.lerp(old_normal, normal, index / count))
		if not Motion.rotation_clear(vehicle, rotation_at(yaw, accepted_normal), rotation_at(yaw, candidate), vehicles, position, position) then
			break
		end
		accepted_normal = candidate
	end
	return yaw, accepted_normal, position
end

return GroundMotion
