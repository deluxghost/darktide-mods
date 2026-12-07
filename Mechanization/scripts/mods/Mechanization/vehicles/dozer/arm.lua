local mod = get_mod("Mechanization")
local Recipe = mod.load_module("vehicles/dozer/arm_recipe")
local Settings = mod.load_module("vehicles/dozer/settings")
local Arm = { parameter_count = 6 }

-- Angles are radians relative to the source pin frames.
-- Slide is in meters from full extension; negative stroke preserves rod overlap.
local MIN_YAW, MAX_YAW = -math.pi, math.pi
-- The forward shoulder stop clears the hood.
local MIN_SHOULDER, MAX_SHOULDER = -0.22, 1.74
local MIN_ELBOW, MAX_ELBOW = -0.84, 0
local MIN_WRIST, MAX_WRIST = -2.02, 0.32
local MIN_EXTENSION, MAX_EXTENSION = -0.34, 0
local EPSILON = 0.000001
local atan2 = math.atan2

-- Signed drive angles at eighth-stroke intervals. End stops leave 3 mm per side across LODs.
local FRONT_DRIVE = { 0, -0.340555, -0.471007, -0.559991, -0.626784, -0.678794, -0.719792, -0.751998, Recipe.front_drive_angle }
local REAR_DRIVE = { 0, 0.433745, 0.552298, 0.634396, 0.696457, 0.744957, 0.783244, 0.813319, Recipe.rear_drive_angle }

local function drive_angle (samples, closure)
	local step = closure * (#samples - 1)
	local i = math.min(math.floor(step) + 1, #samples - 1)
	return samples[i] + (samples[i + 1] - samples[i]) * (step - i + 1)
end

local function clamp (n, lo, hi)
	return math.max(lo, math.min(hi, n))
end

local function finite (n)
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

local function rotate_about (rotation, pivot, point)
	return pivot + Quaternion.rotate(rotation, point - pivot)
end

local function perpendicular (axis, v)
	return v - axis * Vector3.dot(axis, v)
end

local function signed_angle (axis, from, to)
	return atan2(Vector3.dot(axis, Vector3.cross(from, to)), Vector3.dot(from, to))
end

local function geometry ()
	local g = {
		offset = Vector3(unpack(Recipe.source_offset)),
		base_axis_origin = Vector3(unpack(Recipe.base_axis_origin)),
		slide_axis = Vector3(unpack(Recipe.slide_axis)),
		grip = Vector3(unpack(Recipe.grip_center)),
		front_tip = Vector3(unpack(Recipe.front_tip)),
		rear_tip = Vector3(unpack(Recipe.rear_tip)),
		ram_rod_pin = Vector3(unpack(Recipe.ram_rod_pin)),
		ram_barrel_pin = Vector3(unpack(Recipe.ram_barrel_pin)),
		strut_fixed = Vector3(unpack(Recipe.front_strut_fixed)),
		strut_gear = Vector3(unpack(Recipe.front_strut_gear)),
	}
	for name, joint in pairs(Recipe.joints) do
		g[name] = { p = Vector3(unpack(joint.pivot)), axis = Vector3.normalize(Vector3(unpack(joint.axis))) }
	end
	return g
end

local function bounded (value, lo, hi, previous)
	return finite(value) and clamp(value, lo, hi) or previous
end

local function in_range (value, lo, hi)
	return finite(value) and value >= lo and value <= hi
end

local function wrap_yaw (yaw)
	return (yaw + math.pi) % (2 * math.pi) - math.pi
end

local function side_clearance (yaw)
	-- Side and rear bearings allow more shoulder travel than the hood permits.
	return clamp((math.abs(wrap_yaw(yaw - 0.586)) - 0.44) / 0.60, 0, 1)
end

local function shoulder_stop (yaw)
	return MAX_SHOULDER + 0.16 * side_clearance(yaw)
end

Arm.validate_parameters = function (yaw, shoulder, elbow, wrist, extension, closure)
	return in_range(yaw, MIN_YAW, MAX_YAW) and in_range(shoulder, MIN_SHOULDER, shoulder_stop(yaw))
		and in_range(elbow, MIN_ELBOW, MAX_ELBOW) and in_range(wrist, MIN_WRIST, MAX_WRIST)
		and in_range(extension, MIN_EXTENSION, MAX_EXTENSION) and in_range(closure, 0, 1)
end

Arm.set_parameters = function (state, yaw, shoulder, elbow, wrist, extension, closure)
	state.yaw = finite(yaw) and wrap_yaw(yaw) or state.yaw
	state.shoulder = clamp(bounded(shoulder, MIN_SHOULDER, shoulder_stop(state.yaw), state.shoulder), MIN_SHOULDER, shoulder_stop(state.yaw))
	state.elbow = bounded(elbow, MIN_ELBOW, MAX_ELBOW, state.elbow)
	state.wrist = bounded(wrist, MIN_WRIST, MAX_WRIST, state.wrist)
	state.extension = bounded(extension, MIN_EXTENSION, MAX_EXTENSION, state.extension)
	state.closure = bounded(closure, 0, 1, state.closure)
end

Arm.parameters = function (state)
	return state.yaw, state.shoulder, state.elbow, state.wrist, state.extension, state.closure
end

Arm.capture = function (unit)
	local nodes = {}
	for part, name in pairs(Recipe.nodes) do
		assert(Unit.has_node(unit, name), "Missing private Dozer arm node: " .. name)
		local node = Unit.node(unit, name)
		assert(Unit.scene_graph_parent(unit, node) == 1, "Dozer arm mesh is not a direct root child: " .. name)
		nodes[part] = node
	end
	-- The skull mount uses this rest pose before the first driven update.
	local state = { unit = unit, nodes = nodes, yaw = 0, shoulder = 0, elbow = 0, wrist = 0, extension = 0, closure = 0 }
	Arm.pose(state)
	return state
end

Arm.shoulder_node = function (state)
	return state.nodes.shoulder
end

-- Swept jaw and link support vertices in the pitch plane, relative to the closed point.
local JAW_SUPPORT = {
	{ 0.753, 0.194 }, { 0.690, -0.273 }, { 0.684, -0.283 }, { -0.085, -0.730 },
	{ -0.543, -0.541 }, { -0.569, -0.512 }, { -0.423, 1.830 }, { -0.553, 1.794 },
	{ 0.093, 1.609 }, { -1.434, 1.123 }, { -1.351, 1.294 }, { -1.259, 1.385 },
	{ -1.449, 0.780 }, { -1.456, 0.808 },
}

local function solve_plane (g, point, previous, forward, yaw, outboard)
	local same_plane = math.abs(wrap_yaw(yaw - previous.yaw)) < 0.12
	local target = rotate_about(Quaternion.axis_angle(Vector3.up(), -yaw), g.base_axis_origin, point) - g.shoulder.p
	local tx, tz = math.max(0.30, Vector3.dot(target, forward)), target.z
	local aim = atan2(tz, tx)
	local max_shoulder = shoulder_stop(yaw)
	local lateral = side_clearance(yaw)
	local hull_heading = math.cos(yaw - 0.586)
	local rear = math.max(0, -hull_heading)
	-- Add rear floor clearance for pin-axis skew omitted by the planar solve.
	local floor_clearance = Settings.track_contact_bottom + (outboard and 0.12 or 0.035) + 0.18 * rear ^ 8
	-- Solve IK in the hinge plane; render FK uses the measured pin axes.
	local a, b, c = g.elbow.p - g.shoulder.p, g.wrist.p - g.elbow.p, g.grip - g.wrist.p
	local ax, az = Vector3.dot(a, forward), a.z
	local bx, bz = Vector3.dot(b, forward), b.z
	local cx, cz = Vector3.dot(c, forward), c.z
	local sx, sz = Vector3.dot(g.slide_axis, forward), g.slide_axis.z
	local best_s, best_e, best_w, best_t, best_cost = 0, 0, 0, 0, math.huge
	local best_clearance = math.huge
	local best_floor_safe = false
	local prior_cost, prior_clearance, prior_floor_safe
	local floor_limit = Settings.track_contact_bottom + 0.025
	local aim_radius = math.sqrt(tx * tx + tz * tz)
	local reach_bound = math.sqrt(ax * ax + az * az) + math.sqrt(bx * bx + bz * bz) + math.sqrt(cx * cx + cz * cz)
	local stretch = clamp((aim_radius - reach_bound) / 0.25, 0, 1)
	local function consider (elbow, wrist, prior)
		elbow = clamp(elbow, MIN_ELBOW, MAX_ELBOW)
		wrist = clamp(wrist, MIN_WRIST, MAX_WRIST)
		local ce, se = math.cos(elbow), math.sin(elbow)
		local cw, sw = math.cos(elbow + wrist), math.sin(elbow + wrist)
		local px, pz = ax + bx * ce + bz * se + cx * cw + cz * sw, az + bz * ce - bx * se + cz * cw - cx * sw
		local function at_slide (extension, shoulder_hint)
			local x, z = px + sx * extension, pz + sz * extension
			local optimal = atan2(z, x) - aim
			local function evaluate (shoulder, measure_prior, repairing_floor)
				shoulder = clamp(shoulder, MIN_SHOULDER, max_shoulder)
				local cs, ss = math.cos(shoulder), math.sin(shoulder)
				local gx, gz = x * cs + z * ss, z * cs - x * ss
				local dx, dz = gx - tx, gz - tz
				local ex, ez = ax + sx * extension, az + sz * extension
				local wx, wz = ex + bx * ce + bz * se, ez + bz * ce - bx * se
				local e_height = ez * cs - ex * ss
				local w_height = wz * cs - wx * ss
				local w_forward = wx * cs + wz * ss
				local gear_forward = w_forward + 0.48 * (gx - w_forward)
				local gear_height = w_height + 0.48 * (gz - w_height)
				-- Keep the boom above the hood and lower the hand past the blade at the wrist.
				local hood = math.max(0, 0.50 - 0.38 * lateral - e_height) ^ 2
					+ math.max(0, 0.10 - 0.48 * lateral - w_height) ^ 2
				local blade = math.min(math.max(0, 3.88 - 0.68 * lateral - gear_forward), math.max(0, 0.02 - gear_height)) ^ 2
				local hand_angle = shoulder + elbow + wrist
				local hsin, hcos = math.sin(hand_angle), math.cos(hand_angle)
				local lowest, nose = gz + g.shoulder.p.z, 0
				local floor_shoulder = shoulder
				if lowest < 2.9 then
					for i = 1, #JAW_SUPPORT do
						local p = JAW_SUPPORT[i]
						local z = gz + g.shoulder.p.z + p[2] * hcos - p[1] * hsin
						lowest = math.min(lowest, z)
						-- Blade face in source axes: Y2.606 at the floor, Y1.70 at the upper rim.
						local front = gx + p[1] * hcos + p[2] * hsin
						if not repairing_floor and z < floor_limit and front > 0.1 then
							-- Raise the swept tooth to the clearance plane with shoulder pitch alone.
							local rise = z - g.shoulder.p.z
							local radius = math.sqrt(front * front + rise * rise)
							local limit = math.asin(clamp((floor_limit + 0.004 - g.shoulder.p.z) / radius, -1, 1))
							floor_shoulder = math.min(floor_shoulder, shoulder + atan2(rise, front) - limit)
						end
						local front_plane = math.max(4.27 - 0.52 * z, 3.53)
						local plane = front_plane + lateral * (1.64 + 0.91 * rear - front_plane)
						local top = 2.12 - 0.34 * lateral + 0.28 * rear
						nose = math.max(nose, math.min(math.max(0, plane - front), math.max(0, top - z)))
					end
				end
				local floor = math.max(0, floor_clearance - lowest) ^ 2
				local clearance = 55 * (hood + blade + floor + nose * nose)
				local cost = dx * dx + dz * dz + clearance + 2 * stretch * extension ^ 2
				local floor_safe = lowest >= floor_limit
				if measure_prior then prior_cost, prior_clearance, prior_floor_safe = cost, clearance, floor_safe end
				if (floor_safe and not best_floor_safe) or (floor_safe == best_floor_safe and cost < best_cost) then
					best_s, best_e, best_w, best_t, best_cost, best_clearance = shoulder, elbow, wrist, extension, cost, clearance
					best_floor_safe = floor_safe
				end
				if not floor_safe and floor_shoulder < shoulder - EPSILON then
					evaluate(floor_shoulder, false, true)
				end
			end
			evaluate(optimal)
			if shoulder_hint then evaluate(shoulder_hint, true) end
			if tz < 0 then
				evaluate(optimal - 0.12)
				evaluate(optimal - 0.24)
			end
		end
		at_slide(MAX_EXTENSION)
		if prior then at_slide(previous.extension, previous.shoulder) end
		at_slide(MIN_EXTENSION)
		local radius2 = tx * tx + tz * tz
		local d = px * sx + pz * sz
		local norm = sx * sx + sz * sz
		local discriminant = d * d - norm * (px * px + pz * pz - radius2)
		if discriminant >= 0 then
			local root = math.sqrt(discriminant)
			at_slide(clamp((-d + root) / norm, MIN_EXTENSION, MAX_EXTENSION))
			at_slide(clamp((-d - root) / norm, MIN_EXTENSION, MAX_EXTENSION))
		end
	end
	if same_plane then consider(previous.elbow, previous.wrist, true) end
	local es, ws = (MAX_ELBOW - MIN_ELBOW) / 4, (MAX_WRIST - MIN_WRIST) / 4
	for e = 0, 4 do
		for w = 0, 4 do
			consider(MIN_ELBOW + e * es, MIN_WRIST + w * ws)
		end
	end
	for _ = 1, 3 do
		es, ws = es * 0.5, ws * 0.5
		local el, wr = best_e, best_w
		for e = -1, 1 do
			for w = -1, 1 do
				consider(el + e * es, wr + w * ws)
			end
		end
	end
	-- Keep the previous branch only within a 7 mm residual tie.
	if prior_cost and prior_floor_safe == best_floor_safe and math.sqrt(prior_cost) <= math.sqrt(best_cost) + 0.007 then
		return yaw, previous.shoulder, previous.elbow, previous.wrist, previous.extension, prior_clearance, prior_floor_safe
	end
	return yaw, best_s, best_e, best_w, best_t, best_clearance, best_floor_safe
end

local function closed_point (g, yaw, shoulder, elbow, wrist, extension)
	local p = rotate_about(Quaternion.axis_angle(g.wrist.axis, wrist), g.wrist.p, g.grip)
	p = rotate_about(Quaternion.axis_angle(g.elbow.axis, elbow), g.elbow.p, p) + g.slide_axis * extension
	p = rotate_about(Quaternion.axis_angle(g.shoulder.axis, shoulder), g.shoulder.p, p)
	return rotate_about(Quaternion.axis_angle(Vector3.up(), yaw), g.base_axis_origin, p)
end

local function solve (g, point, previous)
	local forward = Vector3.normalize(Vector3.cross(g.shoulder.axis, Vector3.up()))
	local function bearing (p)
		local planar = Vector3.flat(p - g.base_axis_origin)
		return Vector3.length_squared(planar) > EPSILON and signed_angle(Vector3.up(), forward, planar) or previous.yaw
	end
	local yaw, shoulder, elbow, wrist, extension, clearance, floor_safe = solve_plane(g, point, previous, forward, bearing(point))
	-- Only try another plane for underbody targets. Source X/Y oppose gameplay X/Y.
	local half = Settings.bounds_half
	local center = Settings.bounds_center
	local min_y, max_y = -center[2] - half[2], -center[2] + half[2]
	if point.z > Settings.track_contact_bottom + 0.30 or math.abs(point.x) > half[1]
		or point.y < min_y or point.y > max_y then
		return yaw, shoulder, elbow, wrist, extension
	end
	local function residual (y, s, e, w, t, penalty)
		return math.sqrt(Vector3.length_squared(closed_point(g, y, s, e, w, t) - point) + penalty)
	end
	local best = residual(yaw, shoulder, elbow, wrist, extension, clearance)
	if best <= 0.25 then return yaw, shoulder, elbow, wrist, extension end

	-- Offset edge candidates for jaw swing and blade/rear guard overhang.
	-- Score each resulting grip position against the original aim, including off-plane error.
	local side = half[1] + 0.99
	local edges = {
		Vector3(-side, point.y, point.z), Vector3(side, point.y, point.z),
		Vector3(point.x, min_y - 0.64, point.z), Vector3(point.x, max_y + 0.35, point.z),
	}
	local candidates = {}
	for i, edge in ipairs(edges) do
		local axis = bearing(edge)
		candidates[i] = { edge = edge, yaw = axis, distance = Vector3.length_squared(edge - point) }
	end
	table.sort(candidates, function (a, b)
		if math.abs(a.distance - b.distance) > 0.0001 then return a.distance < b.distance end
		return math.abs(wrap_yaw(a.yaw - previous.yaw)) < math.abs(wrap_yaw(b.yaw - previous.yaw))
	end)
	local winning_edge
	local function consider_edge (edge, axis)
		local y, s, e, w, t, penalty, safe = solve_plane(g, edge, previous, forward, axis, true)
		local error = residual(y, s, e, w, t, penalty)
		if (safe and not floor_safe) or (safe == floor_safe and (error < best - 0.007
			or (math.abs(error - best) <= 0.007 and math.abs(wrap_yaw(y - previous.yaw)) < math.abs(wrap_yaw(yaw - previous.yaw))))) then
			yaw, shoulder, elbow, wrist, extension, best, floor_safe = y, s, e, w, t, error, safe
			winning_edge = edge
		end
	end
	for i = 1, 2 do
		local c = candidates[i]
		consider_edge(c.edge, c.yaw)
	end
	if winning_edge then
		local inner = point + (winning_edge - point) * 0.83
		consider_edge(inner, bearing(inner))
	end
	return yaw, shoulder, elbow, wrist, extension
end

local function move_towards (n, goal, speed, dt)
	local step = speed * dt
	return n + clamp((goal - n) * (1 - math.exp(-Settings.arm_motion.response * dt)), -step, step)
end

Arm.advance = function (state, dt, target_world, closure)
	local yaw, shoulder, elbow, wrist, extension = 0, 0, -0.28, 0, MIN_EXTENSION
	if target_world and finite(target_world.x) and finite(target_world.y) and finite(target_world.z) then
		local g = geometry()
		local aim = Matrix4x4.transform(Matrix4x4.inverse(Unit.world_pose(state.unit, 1)), target_world) - g.offset
		yaw, shoulder, elbow, wrist, extension = solve(g, aim, state)
	end
	dt = finite(dt) and clamp(dt, 0, 0.25) or 0
	local motion = Settings.arm_motion
	local next_yaw = state.yaw + move_towards(0, wrap_yaw(yaw - state.yaw), motion.yaw_speed, dt)
	Arm.set_parameters(state, next_yaw, move_towards(state.shoulder, shoulder, motion.shoulder_speed, dt),
		move_towards(state.elbow, elbow, motion.elbow_speed, dt), move_towards(state.wrist, wrist, motion.wrist_speed, dt),
		move_towards(state.extension, extension, motion.extension_speed, dt), closure)
end

-- Transform raw source vertices; all driven nodes are direct root children.
local function child (parent, local_rotation, pivot, moved_pivot)
	local r, p = parent[1], parent[2]
	return { Quaternion.multiply(r, local_rotation), p + Quaternion.rotate(r,
		moved_pivot - Quaternion.rotate(local_rotation, pivot)) }
end

local function transform (frame, point)
	return frame[2] + Quaternion.rotate(frame[1], point)
end

local function swivel (rest, posed)
	local axis = Vector3.cross(rest, posed)
	local length = Vector3.length(axis)
	if length <= EPSILON then
		return Quaternion.identity()
	end
	return Quaternion.axis_angle(axis / length, atan2(length, Vector3.dot(rest, posed)))
end

local function piston (parent, from, to, moved_from, moved_to)
	local rotation = swivel(to - from, moved_to - moved_from)
	-- Seat each end on its own pin; the rod and barrel overlap without scaling.
	return child(parent, rotation, from, moved_from), child(parent, rotation, to, moved_to)
end

local function jaw_linkage (parent, gear, jaw, fixed, follower, drive)
	local axis, pivot = jaw.axis, jaw.p
	local turn = Quaternion.axis_angle(axis, drive)
	local moved = rotate_about(turn, gear.p, pivot)
	local jaw_arm = perpendicular(axis, follower - pivot)
	local link_arm = perpendicular(axis, follower - fixed)
	local to_fixed = perpendicular(axis, fixed - moved)
	local r, l, d = Vector3.length(jaw_arm), Vector3.length(link_arm), Vector3.length(to_fixed)
	-- Use the circle-intersection branch through the rest pose.
	local branch = Vector3.dot(axis, Vector3.cross(perpendicular(axis, fixed - pivot), jaw_arm)) < 0 and -1 or 1
	local knee = branch * math.acos(clamp((r * r + d * d - l * l) / (2 * r * d), -1, 1))
	local rotation = Quaternion.axis_angle(axis, signed_angle(axis, jaw_arm, to_fixed) + knee)
	local new_follower = moved + Quaternion.rotate(rotation, follower - pivot)
	local link_rotation = Quaternion.axis_angle(axis, signed_angle(axis, link_arm, perpendicular(axis, new_follower - fixed)))
	return child(parent, turn, gear.p, gear.p), child(parent, rotation, pivot, moved),
		child(parent, link_rotation, fixed, fixed), turn
end

local function frames (state)
	local g, f = geometry(), {}
	local yaw = Quaternion.axis_angle(Vector3.up(), state.yaw)
	local shoulder = Quaternion.axis_angle(g.shoulder.axis, state.shoulder)
	local elbow = Quaternion.axis_angle(g.elbow.axis, state.elbow)
	local wrist = Quaternion.axis_angle(g.wrist.axis, state.wrist)
	local travel = g.slide_axis * state.extension
	local mount = { Quaternion.identity(), g.offset }
	f.yaw_base = child(mount, yaw, g.base_axis_origin, g.base_axis_origin)
	f.hose = f.yaw_base
	f.shoulder = child(f.yaw_base, shoulder, g.shoulder.p, g.shoulder.p)
	f.slide = { f.shoulder[1], transform(f.shoulder, travel) }
	f.elbow = child(f.slide, elbow, g.elbow.p, g.elbow.p)
	f.wrist = child(f.elbow, wrist, g.wrist.p, g.wrist.p)
	local ram_to = travel + rotate_about(elbow, g.elbow.p, g.ram_barrel_pin)
	f.ram_rod, f.ram_barrel = piston(f.shoulder, g.ram_rod_pin, g.ram_barrel_pin, g.ram_rod_pin, ram_to)

	local front_turn
	f.front_gear, f.front_jaw, f.front_link, front_turn = jaw_linkage(f.wrist, g.front_gear, g.front_jaw,
		Vector3(unpack(Recipe.front_link_fixed)), Vector3(unpack(Recipe.front_link_jaw)), drive_angle(FRONT_DRIVE, state.closure))
	f.rear_gear, f.rear_jaw, f.rear_link = jaw_linkage(f.wrist, g.rear_gear, g.rear_jaw,
		Vector3(unpack(Recipe.rear_link_fixed)), Vector3(unpack(Recipe.rear_link_jaw)), drive_angle(REAR_DRIVE, state.closure))
	local moved_strut = rotate_about(front_turn, g.front_gear.p, g.strut_gear)
	f.front_strut, f.front_strut_barrel = piston(f.wrist, g.strut_gear, g.strut_fixed, moved_strut, g.strut_fixed)
	return f, g
end

Arm.pose = function (state)
	local f = frames(state)
	for part, node in pairs(state.nodes) do
		local frame = f[part]
		Unit.set_local_position(state.unit, node, frame[2])
		Unit.set_local_rotation(state.unit, node, frame[1])
	end
end

-- Values are engine temporaries; callers storing sweeps need Vector3Box.
Arm.jaw_segments = function (state)
	local f, g = frames(state)
	local root_pose = Unit.world_pose(state.unit, 1)
	local function segment (part, tip)
		local frame = f[part]
		return { root = Matrix4x4.transform(root_pose, transform(frame, g[part].p)),
			tip = Matrix4x4.transform(root_pose, transform(frame, tip)) }
	end
	return { segment("front_jaw", g.front_tip), segment("rear_jaw", g.rear_tip) }
end

return Arm
