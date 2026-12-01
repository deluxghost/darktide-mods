local mod = get_mod("Mechanization")
local Recipe = mod.load_module("vehicles/dozer/recipe")
local Animation = {}
local TAU = math.pi * 2

local function cubic (a, b, c, d)
	return { 0.5 * (-a + 3 * b - 3 * c + d), 0.5 * (2 * a - 5 * b + 4 * c - d), 0.5 * (c - a), b }
end

local function evaluate (coeff, t)
	local a, b, c, d = coeff[1], coeff[2], coeff[3], coeff[4]
	return ((a * t + b) * t + c) * t + d, (3 * a * t + 2 * b) * t + c
end

local function build_path (points)
	local path = { segments = {}, length = 0 }
	local count = #points
	for index, b in ipairs(points) do
		local a = points[(index - 2) % count + 1]
		local c = points[index % count + 1]
		local d = points[(index + 1) % count + 1]
		local dy, dz = c[1] - b[1], c[2] - b[2]
		local length = math.sqrt(dy * dy + dz * dz)
		assert(length > 0, "Dozer track recipe has a zero-length segment")
		local y = cubic(a[1], b[1], c[1], d[1])
		local z = cubic(a[2], b[2], c[2], d[2])
		path.segments[index] = {
			start = path.length,
			inverse_length = 1 / length,
			y = y,
			z = z,
			angle = math.atan2(z[3], y[3]),
		}
		path.length = path.length + length
	end
	return path
end

local function sample (path, distance)
	distance = distance % path.length
	local segments = path.segments
	local lo, hi = 1, #segments
	while lo < hi do
		local mid = math.floor((lo + hi + 1) / 2)
		if segments[mid].start <= distance then
			lo = mid
		else
			hi = mid - 1
		end
	end
	local segment = segments[lo]
	local t = (distance - segment.start) * segment.inverse_length
	local y, dy = evaluate(segment.y, t)
	local z, dz = evaluate(segment.z, t)
	return y, z, math.atan2(dz, dy)
end

-- Shared closed splines parameterized by cumulative chord length.
local paths = { build_path(Recipe.curves[1]), build_path(Recipe.curves[2]) }
local parts, wheels = {}, {}
for index, part in ipairs(Recipe.parts) do
	local side = part.side == -1 and 1 or 2
	local center = part.center
	local entry = { name = part.name, side = side, y = center[2], z = center[3] }
	if part.kind == "track" then
		local rest = paths[side].segments[part.index + 1]
		entry.start = rest.start
		entry.rest_angle = rest.angle
	else
		assert(part.kind == "wheel" and part.radius > 0, "Invalid Dozer wheel recipe")
		entry.inverse_radius = 1 / part.radius
		wheels[#wheels + 1] = index
	end
	parts[index] = entry
end

Animation.capture = function (unit)
	local nodes, wheel_angles = {}, {}
	for index, part in ipairs(parts) do
		nodes[index] = assert(Unit.node(unit, part.name), "Missing Dozer animation node: " .. part.name)
	end
	for _, index in ipairs(wheels) do
		wheel_angles[index] = 0
	end
	return { nodes = nodes, distance = { 0, 0 }, wheel_angles = wheel_angles }
end

-- Signed speeds are in model units per second. Wheel and track phases wrap independently.
Animation.advance = function (state, left_speed, right_speed, dt)
	local left, right = left_speed * dt, right_speed * dt
	local distance, wheel_angles = state.distance, state.wheel_angles
	distance[1] = (distance[1] + left) % paths[1].length
	distance[2] = (distance[2] + right) % paths[2].length
	for _, index in ipairs(wheels) do
		local part = parts[index]
		local traveled = part.side == 1 and left or right
		wheel_angles[index] = (wheel_angles[index] + traveled * part.inverse_radius) % TAU
	end
end

Animation.pose = function (unit, state, facing)
	local axis = Vector3.right()
	for index, part in ipairs(parts) do
		local angle, y, z
		if part.start then
			local side = part.side
			y, z, angle = sample(paths[side], part.start + state.distance[side])
			angle = angle - part.rest_angle
		else
			angle, y, z = state.wheel_angles[index], part.y, part.z
		end
		local node = state.nodes[index]
		local rotation = Quaternion.axis_angle(axis, angle)
		local cos, sin = math.cos(angle), math.sin(angle)
		-- Keep the mesh-space pivot on the sampled path after rotation.
		local position = Vector3(0, y - (cos * part.y - sin * part.z), z - (sin * part.y + cos * part.z))
		if facing then
			rotation = Quaternion.multiply(facing, rotation)
			position = Quaternion.rotate(facing, position)
		end
		Unit.set_local_rotation(unit, node, rotation)
		Unit.set_local_position(unit, node, position)
	end
end

return Animation
