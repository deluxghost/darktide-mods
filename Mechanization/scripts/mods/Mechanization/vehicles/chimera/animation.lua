local mod = get_mod("Mechanization")
local Recipe = mod.load_module("vehicles/chimera/recipe")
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
		local dy, dz = c[1] - b[1], c[2] - b[2]
		local length = math.sqrt(dy * dy + dz * dz)
		assert(length > 0, "Chimera track recipe has a zero-length segment")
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

-- Closed splines in source mesh (Y = -forward, Z = up) space.
-- Curve 1 = side -1 (source -X = right track); Curve 2 = side +1 (source +X = left track).
local paths = { build_path(Recipe.curves[1]), build_path(Recipe.curves[2]) }
local parts = {}
for _, part in ipairs(Recipe.parts) do
	if part.kind == "track" then
		local side = part.side == -1 and 1 or 2
		local center = part.center
		local rest = paths[side].segments[part.index + 1]
		parts[#parts + 1] = {
			name = part.name,
			side = side,
			y = center[2],
			z = center[3],
			start = rest.start,
			rest_angle = rest.angle,
		}
	end
end

Animation.capture = function (unit)
	local nodes = {}
	for index, part in ipairs(parts) do
		nodes[index] = assert(Unit.node(unit, part.name), "Missing Chimera track node: " .. part.name)
	end
	local mesh_offset = Unit.local_position(unit, Mesh.node(Unit.mesh(unit, 1)))
	return { nodes = nodes, distance = { 0, 0 }, mesh_offset = Vector3Box(mesh_offset) }
end

Animation.advance = function (state, left_speed, right_speed, dt)
	local distance = state.distance
	-- Bottom run runs from -Y (front) toward +Y (rear), so moving forward (+speed) advances +distance.
	-- side 1 = right track (-X in source), side 2 = left track (+X in source).
	distance[1] = (distance[1] + right_speed * dt) % paths[1].length
	distance[2] = (distance[2] + left_speed * dt) % paths[2].length
end

Animation.pose = function (unit, state)
	-- In source mesh space (Y, Z): positive angle around +X rotates +Y toward +Z.
	local axis = Vector3(1, 0, 0)
	local offset = state.mesh_offset:unbox()
	for index, part in ipairs(parts) do
		local side = part.side
		local y, z, tangent = sample(paths[side], part.start + state.distance[side])
		local angle = tangent - part.rest_angle
		local rotation = Quaternion.axis_angle(axis, angle)
		local cos, sin = math.cos(angle), math.sin(angle)
		-- Keep the mesh-space link center on the sampled YZ loop after rotation around +X.
		local position = Vector3(offset.x, offset.y + y - (cos * part.y - sin * part.z), offset.z + z - (sin * part.y + cos * part.z))
		local node = state.nodes[index]
		Unit.set_local_rotation(unit, node, rotation)
		Unit.set_local_position(unit, node, position)
	end
end

return Animation
