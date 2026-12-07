local mod = get_mod("Mechanization")
local Recipe = mod.load_module("vehicles/demolisher/recipe")
local Animation = {}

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
		local dx, dz = c[1] - b[1], c[2] - b[2]
		local length = math.sqrt(dx * dx + dz * dz)
		assert(length > 0, "Demolisher track recipe has a zero-length segment")
		local x = cubic(a[1], b[1], c[1], d[1])
		local z = cubic(a[2], b[2], c[2], d[2])
		path.segments[index] = {
			start = path.length,
			inverse_length = 1 / length,
			x = x,
			z = z,
			angle = math.atan2(z[3], x[3]),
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
	local x, dx = evaluate(segment.x, t)
	local z, dz = evaluate(segment.z, t)
	return x, z, math.atan2(dz, dx)
end

-- Closed splines in source mesh (X = forward, Z = up) space.
local paths = { build_path(Recipe.curves[1]), build_path(Recipe.curves[2]) }
local parts = {}
for index, part in ipairs(Recipe.parts) do
	local side = part.side == -1 and 1 or 2
	local center = part.center
	local rest = paths[side].segments[part.index + 1]
	parts[index] = {
		name = part.name,
		side = side,
		x = center[1],
		z = center[3],
		start = rest.start,
		rest_angle = rest.angle,
	}
end

Animation.capture = function (unit)
	local nodes = {}
	for index, part in ipairs(parts) do
		nodes[index] = assert(Unit.node(unit, part.name), "Missing Demolisher track node: " .. part.name)
	end
	return { nodes = nodes, distance = { 0, 0 } }
end

Animation.advance = function (state, left_speed, right_speed, dt)
	local distance = state.distance
	-- Bottom run advances backward (-X) when moving forward (+speed).
	distance[1] = (distance[1] - left_speed * dt) % paths[1].length
	distance[2] = (distance[2] - right_speed * dt) % paths[2].length
end

Animation.pose = function (unit, state)
	-- Source mesh has +X forward, +Y left, +Z up; pitch in XZ rotates around -Y (right).
	local axis = Vector3(0, -1, 0)
	for index, part in ipairs(parts) do
		local side = part.side
		local x, z, tangent = sample(paths[side], part.start + state.distance[side])
		local angle = tangent - part.rest_angle
		local rotation = Quaternion.axis_angle(axis, angle)
		local cos, sin = math.cos(angle), math.sin(angle)
		-- Keep the mesh-space link center on the sampled XZ loop after rotation.
		local position = Vector3(x - (cos * part.x - sin * part.z), 0, z - (sin * part.x + cos * part.z))
		local node = state.nodes[index]
		Unit.set_local_rotation(unit, node, rotation)
		Unit.set_local_position(unit, node, position)
	end
end

return Animation
