local Collision = {}
local CONTACT_GAP = 0.03
local TURN_STEP = math.rad(1)
local SWEEP_EPSILON = 0.000001
-- Broadphase positions are at the feet; current minion heights reach 3.6 m.
local MINION_QUERY_PADDING = 4
local AXES = { "x", "y", "z" }

local function character_shapes (vehicle)
	if vehicle.type.settings.character_collision_shapes then
		return vehicle.type.settings.character_collision_shapes
	end
	local center, half = vehicle.type.controller.bounds(vehicle)
	return { { center = { center.x, center.y, center.z }, half = { half.x, half.y, half.z } } }
end

Collision.contains_unit = function (vehicle, unit)
	return vehicle.parts[unit] == true
end

Collision.player_footprint = function (unit)
	local mover = Unit.mover(unit)
	if mover then
		return Mover.radius(mover)
	end
	local breed = ScriptUnit.extension(unit, "unit_data_system"):breed()
	return breed.player_locomotion_constrain_radius or breed.broadphase_radius
end

Collision.character_size = function (unit)
	local breed = ScriptUnit.extension(unit, "unit_data_system"):breed()
	local first = ScriptUnit.has_extension(unit, "first_person_system")
	local radius = Collision.player_footprint(unit)
	local height = first and first:extrapolated_character_height() + radius or breed.base_height
	return radius, height
end

Collision.closest_point = function (vehicle, position)
	local rotation = Unit.world_rotation(vehicle.unit, 1)
	local local_position = Quaternion.rotate(Quaternion.inverse(rotation), position - vehicle.position:unbox())
	local nearest, distance
	for _, shape in ipairs(character_shapes(vehicle)) do
		local center, half = Vector3(unpack(shape.center)), Vector3(unpack(shape.half))
		local offset = local_position - center
		local point = center + Vector3(math.clamp(offset.x, -half.x, half.x), math.clamp(offset.y, -half.y, half.y), math.clamp(offset.z, -half.z, half.z))
		local length = Vector3.length_squared(point - local_position)
		if not distance or length < distance then
			nearest, distance = point, length
		end
	end
	return vehicle.position:unbox() + Quaternion.rotate(rotation, nearest)
end

Collision.local_position = function (vehicle, position)
	local rotation = Unit.world_rotation(vehicle.unit, 1)
	return Quaternion.rotate(Quaternion.inverse(rotation), position - vehicle.position:unbox())
end

Collision.outside = function (vehicle, position, radius, height)
	local local_position = Collision.local_position(vehicle, position)
	for _, shape in ipairs(character_shapes(vehicle)) do
		local center, half = Vector3(unpack(shape.center)), Vector3(unpack(shape.half))
		local point = local_position - center
		if math.abs(point.x) < half.x + radius and math.abs(point.y) < half.y + radius and point.z < half.z and point.z + height > -half.z then
			return false
		end
	end
	return true
end

Collision.contains_player = function (vehicle, unit)
	for _, occupant in pairs(vehicle.occupants) do
		if occupant.unit == unit then
			return true
		end
	end
	return false
end

Collision.contains_fixed_player = function (vehicle, unit)
	for _, occupant in pairs(vehicle.occupants) do
		if occupant.unit == unit and not occupant.seat.platform then
			return true
		end
	end
	return false
end

Collision.clear_players = function (vehicle, position, rotation, ignored_units)
	local center, half = vehicle.type.controller.bounds(vehicle)
	for _, player in pairs(Managers.player:players()) do
		local unit = player.player_unit
		if unit and not (ignored_units and ignored_units[unit]) and ALIVE[unit] and not Collision.contains_player(vehicle, unit) then
			local radius = Collision.player_footprint(unit)
			local first = ScriptUnit.extension(unit, "first_person_system")
			local height = first:default_height("default") + radius
			local point = Quaternion.rotate(Quaternion.inverse(rotation), Unit.world_position(unit, 1) - position) - center
			local horizontal_overlap = math.abs(point.x) < half.x + radius and math.abs(point.y) < half.y + radius
			if horizontal_overlap and point.z < half.z and point.z + height > -half.z then
				return false
			end
		end
	end
	return true
end

local function box (vehicle, position, rotation)
	local center, half = vehicle.type.controller.bounds(vehicle)
	return {
		center = position + Quaternion.rotate(rotation, center),
		half = { half.x, half.y, half.z },
		axes = { Quaternion.right(rotation), Quaternion.forward(rotation), Quaternion.up(rotation) },
	}
end

local function separated_boxes (first, second, axis)
	if Vector3.length_squared(axis) < 0.000001 then
		return false
	end
	local radius = 0
	for index = 1, 3 do
		radius = radius + first.half[index] * math.abs(Vector3.dot(first.axes[index], axis))
		radius = radius + second.half[index] * math.abs(Vector3.dot(second.axes[index], axis))
	end
	return math.abs(Vector3.dot(second.center - first.center, axis)) >= radius
end

local function boxes_overlap (first, second)
	for index = 1, 3 do
		if separated_boxes(first, second, first.axes[index]) or separated_boxes(first, second, second.axes[index]) then
			return false
		end
		for other = 1, 3 do
			if separated_boxes(first, second, Vector3.cross(first.axes[index], second.axes[other])) then
				return false
			end
		end
	end
	return true
end

Collision.clear_vehicles = function (vehicle, position, rotation, vehicles)
	local candidate = box(vehicle, position, rotation)
	for _, other in pairs(vehicles) do
		if other ~= vehicle then
			local bounds = box(other, other.position:unbox(), Unit.world_rotation(other.unit, 1))
			if boxes_overlap(candidate, bounds) then
				return false
			end
		end
	end
	return true
end

Collision.push = function (vehicles, unit, position, dt, ignored_vehicle)
	local radius, height = Collision.character_size(unit)
	for _, vehicle in pairs(vehicles) do
		if vehicle ~= ignored_vehicle and not Collision.contains_player(vehicle, unit) then
			for _, shape in ipairs(character_shapes(vehicle)) do
				local center, half = Vector3(unpack(shape.center)), Vector3(unpack(shape.half))
				local point = Collision.local_position(vehicle, position) - center
				local overlap_x = half.x + radius - math.abs(point.x)
				local overlap_y = half.y + radius - math.abs(point.y)
				if overlap_x > 0 and overlap_y > 0 and point.z < half.z and point.z + height > -half.z then
					local local_push = overlap_x < overlap_y and Vector3(point.x >= 0 and overlap_x or -overlap_x, 0, 0)
						or Vector3(0, point.y >= 0 and overlap_y or -overlap_y, 0)
					local displacement = Vector3.flat(Quaternion.rotate(Unit.world_rotation(vehicle.unit, 1), local_push))
					local mover = Unit.mover(unit)
					if mover then
						Mover.move(mover, displacement, dt)
						position = Mover.position(mover)
					else
						position = position + Vector3.flat(displacement)
					end
				end
			end
		end
	end
	return position
end

local function intersection (start, finish, lower, upper)
	-- Control effects can release a seated player inside the hull. Allow escape
	-- from this initial overlap; subsequent movement from outside still collides.
	if start.x > lower.x and start.x < upper.x and start.y > lower.y and start.y < upper.y and start.z > lower.z and start.z < upper.z then
		return
	end
	local entry, leave = -math.huge, 1
	local normal
	local direction = finish - start
	for _, axis in ipairs(AXES) do
		local delta = direction[axis]
		if math.abs(delta) < 0.00001 then
			if start[axis] <= lower[axis] or start[axis] >= upper[axis] then
				return
			end
		else
			local first = (lower[axis] - start[axis]) / delta
			local last = (upper[axis] - start[axis]) / delta
			local near = math.min(first, last)
			if near > entry then
				entry = near
				normal = Vector3.zero()
				normal[axis] = delta > 0 and -1 or 1
			end
			leave = math.min(leave, math.max(first, last))
			if entry > leave then
				return
			end
		end
	end
	if entry >= 0 and entry < 1 and leave > entry then
		return entry, normal
	end
end

local function face_gap (point, lower, upper)
	local best, axis, sign = -math.huge
	for _, key in ipairs(AXES) do
		local low, high = lower[key] - point[key], point[key] - upper[key]
		if math.max(low, high) > best then
			best, axis, sign = math.max(low, high), key, low > high and -1 or 1
		end
	end
	local normal = Vector3.zero()
	normal[axis] = sign
	return best, normal, axis
end

local function rotation_bound (first, second)
	if rawequal(first, second) then
		return 0
	end
	-- Basis chords retain small rotations when the quaternion dot rounds to one.
	-- Their squared sum is 8 * sin(angle / 2)^2; use three times the largest as a bound.
	local right = Vector3.length_squared(Quaternion.right(first) - Quaternion.right(second))
	local forward = Vector3.length_squared(Quaternion.forward(first) - Quaternion.forward(second))
	local up = Vector3.length_squared(Quaternion.up(first) - Quaternion.up(second))
	return 2 * math.asin(math.min(1, math.sqrt(math.max(right, forward, up) * (3 / 8))))
end

-- Estimate the signed capsule-to-box gap from sampled spine points, with the
-- corresponding outward normal and a point on the box. The true minimum can lie between samples.
local function capsule_box_gap (center, half, point, up, axis_half, radius)
	local p_rel = point - center
	local best_dist_sq = math.huge
	local best_box, best_seg
	-- Sample the spine endpoints, midpoint, and crossings of the box's slab boundaries.
	local candidates = { -axis_half, 0, axis_half }
	if axis_half > SWEEP_EPSILON then
		for _, key in ipairs(AXES) do
			local u = up[key]
			if math.abs(u) > SWEEP_EPSILON then
				local s1 = (-half[key] - p_rel[key]) / u
				local s2 = (half[key] - p_rel[key]) / u
				if s1 > -axis_half and s1 < axis_half then
					candidates[#candidates + 1] = s1
				end
				if s2 > -axis_half and s2 < axis_half then
					candidates[#candidates + 1] = s2
				end
			end
		end
	end
	for i = 1, #candidates do
		local s = candidates[i]
		local seg = p_rel + up * s
		local bx = math.clamp(seg.x, -half.x, half.x)
		local by = math.clamp(seg.y, -half.y, half.y)
		local bz = math.clamp(seg.z, -half.z, half.z)
		local dx, dy, dz = seg.x - bx, seg.y - by, seg.z - bz
		local d2 = dx * dx + dy * dy + dz * dz
		if d2 < best_dist_sq then
			best_dist_sq = d2
			best_box = Vector3(bx, by, bz)
			best_seg = seg
		end
	end
	if best_dist_sq > SWEEP_EPSILON * SWEEP_EPSILON then
		local dist = math.sqrt(best_dist_sq)
		local outward = (best_seg - best_box) / dist
		return dist - radius, outward, center + best_box
	end
	-- A spine sample is on or very near the box: use the capsule center to choose an exit face.
	local gap, outward, axis = face_gap(p_rel, -half, half)
	local box_pt = Vector3(math.clamp(p_rel.x, -half.x, half.x), math.clamp(p_rel.y, -half.y, half.y), math.clamp(p_rel.z, -half.z, half.z))
	box_pt[axis] = half[axis] * outward[axis]
	return gap - radius, outward, center + box_pt
end

local function minion_shape_sweep (center, half, hull_radius, torso, radius, axis_half, origin, previous, destination, target, angle)
	local travel = destination - origin
	local travel_len = Vector3.length(travel)
	local stationary = angle == 0 and travel_len == 0
	local function sample (fraction)
		local rotation = angle == 0 and previous or Quaternion.lerp(previous, target, fraction)
		local inverse = Quaternion.inverse(rotation)
		local up = Quaternion.rotate(inverse, Vector3.up())
		local point = Quaternion.rotate(inverse, torso - origin - travel * fraction)
		local gap, outward, box_pt = capsule_box_gap(center, half, point, up, axis_half, radius)
		return rotation, gap, outward, box_pt
	end
	local function make_hit (fraction, rotation, outward, box_pt)
		local direction = Quaternion.rotate(rotation, outward)
		local displacement = travel + Quaternion.rotate(target, box_pt) - Quaternion.rotate(previous, box_pt)
		return {
			fraction = fraction,
			normal = -direction,
			approach = math.max(0, Vector3.dot(displacement, direction)),
		}
	end
	local r0, g0, out0, pt0 = sample(0)
	if stationary then
		if g0 < -SWEEP_EPSILON then
			return make_hit(0, r0, out0, pt0)
		end
		return
	end
	-- Compute how fast a point on the hull can approach the capsule over [0, 1].
	local max_step_speed = travel_len + angle * hull_radius
	-- If already overlapping or inside the contact skin at t=0, only block if motion moves deeper.
	if g0 <= CONTACT_GAP + SWEEP_EPSILON then
		local probe_t = math.min(1, math.max(0.05, 0.01 / math.max(max_step_speed, 0.01)))
		local _, gp = sample(probe_t)
		local _, g1 = sample(1)
		local dir0 = Quaternion.rotate(r0, out0)
		local disp0 = travel + Quaternion.rotate(target, pt0) - Quaternion.rotate(previous, pt0)
		local approach0 = Vector3.dot(disp0, dir0)
		-- Strictly separating or sliding parallel along the surface: do not block at t=0.
		if approach0 <= SWEEP_EPSILON and gp >= g0 - SWEEP_EPSILON and g1 >= g0 - SWEEP_EPSILON then
			return
		end
		return make_hit(0, r0, out0, pt0)
	end
	-- Coarse bound: even at full relative speed, can the hull reach CONTACT_GAP?
	if g0 - max_step_speed > CONTACT_GAP + SWEEP_EPSILON then
		return
	end
	-- Sample at uniform fractions based on turn and travel. Contact entirely between samples can be missed.
	local steps = math.max(2, math.ceil(angle / TURN_STEP), math.ceil(travel_len / math.max(0.05, radius * 0.5)))
	local prev_t = 0
	for i = 1, steps do
		local t = i / steps
		local r, g, out, pt = sample(t)
		if g <= CONTACT_GAP + SWEEP_EPSILON then
			-- Refine the bracket ending at the first sample within the contact gap.
			local lo, hi = prev_t, t
			local hit_r, hit_out, hit_pt = r, out, pt
			for _ = 1, 8 do
				local mid = (lo + hi) * 0.5
				local mr, mg, mout, mpt = sample(mid)
				if mg <= CONTACT_GAP + SWEEP_EPSILON then
					hi = mid
					hit_r, hit_out, hit_pt = mr, mout, mpt
				else
					lo = mid
				end
			end
			return make_hit(lo, hit_r, hit_out, hit_pt)
		end
		prev_t = t
	end
end

local function nearby_minions (origin, radius, pinned)
	local system = Managers.state.extension:system("broadphase_system")
	local units = {}
	local count = system.broadphase.query(system.broadphase, origin, radius, units, { "villains" })
	if pinned then
		local seen = {}
		for index = 1, count do
			seen[units[index]] = true
		end
		for unit in pairs(pinned) do
			if not seen[unit] then
				count = count + 1
				units[count] = unit
			end
		end
	end
	return units, count
end

Collision.sweep_minions = function (vehicle, origin, previous_rotation, destination, target_rotation)
	target_rotation = target_rotation or previous_rotation
	local vectors, quaternions, matrices = Script.temp_count()
	local angle = rotation_bound(previous_rotation, target_rotation)
	local shapes, hull_radius = {}, 0
	for _, shape in ipairs(character_shapes(vehicle)) do
		local center, half = Vector3(unpack(shape.center)), Vector3(unpack(shape.half))
		local radius = Vector3.length(center) + Vector3.length(half)
		shapes[#shapes + 1] = { center = center, half = half, radius = radius }
		hull_radius = math.max(hull_radius, radius)
	end
	local travel = destination - origin
	local length_sq = Vector3.length_squared(travel)
	local query_radius = hull_radius + CONTACT_GAP + MINION_QUERY_PADDING + math.sqrt(length_sq)
	local units, count = nearby_minions(origin, query_radius, vehicle.ram_push_targets)
	local nv, nq, nm = Script.temp_count()
	local best
	for index = 1, count do
		local unit = units[index]
		if HEALTH_ALIVE[unit] and not Collision.contains_player(vehicle, unit) then
			local breed = ScriptUnit.extension(unit, "unit_data_system"):breed()
			if breed.breed_type == "minion" then
				local radius, height = Collision.character_size(unit)
				local half_height = height * 0.5
				local axis_half = math.max(0, half_height - radius)
				local extent = axis_half + math.sqrt(3) * radius
				local torso = Unit.world_position(unit, 1) + Vector3.up() * half_height
				local relative = torso - origin
				local along = length_sq > 0 and math.clamp(Vector3.dot(relative, travel) / length_sq, 0, 1) or 0
				local distance = Vector3.length(relative - travel * along)
				local sv, sq, sm = Script.temp_count()
				for _, shape in ipairs(shapes) do
					-- Reject by bounding spheres before sampling the capsule-to-box gap.
					if distance <= shape.radius + extent + CONTACT_GAP * 2 then
						local result = minion_shape_sweep(shape.center, shape.half, shape.radius, torso, radius, axis_half,
							origin, previous_rotation, destination, target_rotation, angle)
						if result and (not best or result.fraction < best.fraction
							or result.fraction == best.fraction and result.approach > best.approach) then
							local normal = result.normal
							result.normal = { normal.x, normal.y, normal.z }
							result.unit, result.breed = unit, breed
							best = result
						end
						Script.set_temp_count(sv, sq, sm)
					end
				end
				Script.set_temp_count(nv, nq, nm)
			end
		end
	end
	Script.set_temp_count(vectors, quaternions, matrices)
	if best then
		best.normal = Vector3(unpack(best.normal))
		best.vehicle_position = Vector3.lerp(origin, destination, best.fraction)
		best.vehicle_rotation = angle == 0 and previous_rotation or Quaternion.lerp(previous_rotation, target_rotation, best.fraction)
	end
	return best
end

local function straight_capsule_fraction (center, half, up, start, finish, radius, axis_half)
	local travel = finish - start
	local travel_len = Vector3.length(travel)
	if travel_len <= SWEEP_EPSILON then
		return 1
	end
	local g0, out0 = capsule_box_gap(center, half, start, up, axis_half, radius)
	if g0 <= CONTACT_GAP + SWEEP_EPSILON then
		if Vector3.dot(travel, out0) < -SWEEP_EPSILON then
			return 0
		end
		return 1
	end
	if g0 - travel_len > CONTACT_GAP + SWEEP_EPSILON then
		return 1
	end
	-- As in the rotating sweep, contact entirely between samples can be missed.
	local steps = math.max(2, math.ceil(travel_len / math.max(0.05, radius * 0.5)))
	local prev_t = 0
	for i = 1, steps do
		local t = i / steps
		local g = capsule_box_gap(center, half, start + travel * t, up, axis_half, radius)
		if g <= CONTACT_GAP + SWEEP_EPSILON then
			local lo, hi = prev_t, t
			for _ = 1, 8 do
				local mid = (lo + hi) * 0.5
				if capsule_box_gap(center, half, start + travel * mid, up, axis_half, radius) <= CONTACT_GAP + SWEEP_EPSILON then
					hi = mid
				else
					lo = mid
				end
			end
			return lo
		end
		prev_t = t
	end
	return 1
end

local function character_fraction (offset, travel, radius, height)
	-- Character pairs use circular footprints, not the hull's conservative box slabs.
	local radial = offset.x * travel.x + offset.y * travel.y
	local gap = offset.x * offset.x + offset.y * offset.y - radius * radius
	if gap <= 0 and math.abs(offset.z) < height then
		-- Preserve the nearest exit feature, not an unrelated tiny change of height.
		local planar_depth = radius - math.sqrt(offset.x * offset.x + offset.y * offset.y)
		local vertical_depth = height - math.abs(offset.z)
		local separates = planar_depth <= vertical_depth and radial >= 0
			or vertical_depth <= planar_depth and offset.z * travel.z >= 0
		return separates and 1 or 0
	end
	local entry, exit = 0, 1
	if travel.z == 0 then
		if math.abs(offset.z) >= height then
			return 1
		end
	else
		local low, high = (-height - offset.z) / travel.z, (height - offset.z) / travel.z
		entry, exit = math.max(entry, math.min(low, high)), math.min(exit, math.max(low, high))
	end
	local planar = travel.x * travel.x + travel.y * travel.y
	if planar == 0 then
		if gap >= 0 then
			return 1
		end
	else
		local discriminant = radial * radial - planar * gap
		if discriminant <= 0 then
			return 1
		end
		local root = math.sqrt(discriminant)
		entry, exit = math.max(entry, (-radial - root) / planar), math.min(exit, (-radial + root) / planar)
	end
	return entry < exit and entry or 1
end

Collision.straight_minion_fraction = function (vehicles, unit, from, destination, ram_vehicle, hit)
	local vectors, quaternions, matrices = Script.temp_count()
	local radius, height = Collision.character_size(unit)
	local half_height = height * 0.5
	local axis_half = math.max(0, half_height - radius)
	local torso = Vector3.up() * half_height
	local start, finish = from + torso, destination + torso
	local sv, sq, sm = Script.temp_count()
	local fraction = 1
	for _, vehicle in pairs(vehicles) do
		local ram_hit = vehicle == ram_vehicle and hit
		local rotation = ram_hit and ram_hit.vehicle_rotation or Unit.world_rotation(vehicle.unit, 1)
		local inverse = Quaternion.inverse(rotation)
		local origin = ram_hit and ram_hit.vehicle_position or vehicle.position:unbox()
		local local_start = Quaternion.rotate(inverse, start - origin)
		local local_finish = Quaternion.rotate(inverse, finish - origin)
		local up = Quaternion.rotate(inverse, Vector3.up())
		for _, shape in ipairs(character_shapes(vehicle)) do
			local center, half = Vector3(unpack(shape.center)), Vector3(unpack(shape.half))
			fraction = math.min(fraction, straight_capsule_fraction(center, half, up, local_start, local_finish, radius, axis_half))
		end
		Script.set_temp_count(sv, sq, sm)
	end
	local function check_character (other)
		if other ~= unit and HEALTH_ALIVE[other] then
			local other_radius, other_height = Collision.character_size(other)
			local center = Unit.world_position(other, 1) + Vector3.up() * (other_height * 0.5)
			local horizontal = radius + other_radius
			local vertical = math.max(radius, half_height) + math.max(other_radius, other_height * 0.5)
			fraction = math.min(fraction, character_fraction(start - center, destination - from, horizontal, vertical))
		end
		Script.set_temp_count(sv, sq, sm)
	end
	if fraction > 0 then
		-- Minions retain native crowd avoidance; their broadphase radius is not a solid body.
		-- The vehicle sweep still checks every minion independently before advancing the hull.
		for _, player in pairs(Managers.player:players()) do
			local other = player.player_unit
			if not ram_vehicle or not Collision.contains_fixed_player(ram_vehicle, other) then
				check_character(other)
			end
		end
	end
	Script.set_temp_count(vectors, quaternions, matrices)
	return fraction
end

Collision.move = function (vehicles, unit, from, destination, ignored_vehicle, minion)
	if not next(vehicles) then
		return destination
	end
	local radius, height = Collision.character_size(unit)
	local torso = minion and Vector3.up() * (height * 0.5) or Vector3.zero()
	local axis_half = math.max(0, height * 0.5 - radius)
	local result = destination
	for _, vehicle in pairs(vehicles) do
		if vehicle ~= ignored_vehicle then
			local rotation = Unit.world_rotation(vehicle.unit, 1)
			for _, shape in ipairs(character_shapes(vehicle)) do
				local center, half = Vector3(unpack(shape.center)), Vector3(unpack(shape.half))
				local start = Collision.local_position(vehicle, from + torso)
				local finish = Collision.local_position(vehicle, result + torso)
				local fraction, normal
				if minion then
					local inverse = Quaternion.inverse(rotation)
					local up = Quaternion.rotate(inverse, Vector3.up())
					local gap, outward = capsule_box_gap(center, half, start, up, axis_half, radius)
					if gap <= CONTACT_GAP + SWEEP_EPSILON then
						-- Starting on/inside the skin is not an instruction to push the NPC out.
						if Vector3.dot(finish - start, outward) < -SWEEP_EPSILON then
							fraction, normal = 0, outward
						end
					else
						local frac = straight_capsule_fraction(center, half, up, start, finish, radius, axis_half)
						if frac < 1 then
							local _, hit_out = capsule_box_gap(center, half, Vector3.lerp(start, finish, frac), up, axis_half, radius)
							fraction, normal = frac, hit_out
						end
					end
				else
					local lower = center - half - Vector3(radius, radius, height)
					local upper = center + half + Vector3(radius, radius, 0)
					fraction, normal = intersection(start, finish, lower, upper)
				end
				if fraction then
					local contact = Vector3.lerp(start, finish, fraction)
					local remaining = finish - contact
					local slide = remaining - normal * Vector3.dot(remaining, normal)
					local point = contact + slide
					if not minion then
						point = point + normal * CONTACT_GAP
					end
					result = vehicle.position:unbox() + Quaternion.rotate(rotation, point) - torso
				end
			end
		end
	end
	return result
end

return Collision
