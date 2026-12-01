local mod = get_mod("Mechanization")
local Collision = mod.load_module("physics/collision")
local Contacts = mod.load_module("physics/contacts")
local Motion = {}
local TURN_STEP = math.rad(1)
local MAX_HITS = 64
local MAX_SLIDES = 4
local MAX_PUSH_RESWEEPS = 16
local CONTACT_GAP = 0.02
local MIN_MOVE_SQUARED = 0.0000000001
local DEPTH_STEPS = 16
local DEPTH_EPSILON = 0.0001
local TOI_SLOP = 0.001 -- metres, before subtracting the contact gap
local MAX_CONTACT_PLANES = 6
local PLANE_EPSILON = 0.0000001

local function obstacle (vehicle, actor)
	local unit = Actor.unit(actor)
	if Collision.contains_unit(vehicle, unit) then
		return false
	end
	local data = ScriptUnit.has_extension(unit, "unit_data_system")
	local breed = data and data:breed()
	return not breed or breed.breed_type ~= "player" and breed.breed_type ~= "minion" and breed.breed_type ~= "companion"
end

local function shape_bounds (shape, tolerance, vertical_tolerance, step_height, rotation)
	local center = Vector3(unpack(shape.center))
	local half = Vector3(unpack(shape.half)) - Vector3(tolerance, tolerance, vertical_tolerance)
	if half.x <= 0 or half.y <= 0 or half.z <= 0 then
		return
	end
	if step_height then
		-- Ground support handles low obstacles; the hull sweep must not treat them as walls.
		local right, forward, up = Quaternion.right(rotation), Quaternion.forward(rotation), Quaternion.up(rotation)
		local lateral_height = center.x * right.z + center.y * forward.z
		local lateral_radius = half.x * math.abs(right.z) + half.y * math.abs(forward.z)
		local floor = (step_height - lateral_height + lateral_radius) / up.z
		local bottom = math.max(center.z - half.z, floor)
		local top = center.z + half.z
		if bottom >= top then
			return
		end
		center.z, half.z = (bottom + top) * 0.5, (top - bottom) * 0.5
	end
	return center, half
end

local function overlaps (vehicle, position, rotation, filter, step_height, erosion, only_shape)
	local actors, seen = {}, {}
	local settings = vehicle.type.settings
	for _, shape in ipairs(only_shape and { only_shape } or settings.collision_shapes) do
		local center, half = shape_bounds(
			shape,
			settings.terrain_contact_tolerance + erosion,
			settings.vertical_contact_tolerance + erosion,
			step_height,
			rotation
		)
		if center then
			local hits = PhysicsWorld.immediate_overlap(
				World.physics_world(vehicle.world), "shape", "oobb", "position", position + Quaternion.rotate(rotation, center),
				"rotation", rotation, "size", half, "types", "both", "collision_filter", filter
			)
			for _, actor in ipairs(hits) do
				if not seen[actor] then
					seen[actor] = true
					actors[#actors + 1] = actor
				end
			end
		end
	end
	return actors
end

Motion.overlap = function (vehicle, position, rotation, filter, step_height)
	return overlaps(vehicle, position, rotation, filter, step_height, 0)
end

Motion.spawn_clear = function (vehicle, position, rotation, vehicles, ignored_units)
	if not Collision.clear_players(vehicle, position, rotation, ignored_units)
		or not Collision.clear_vehicles(vehicle, position, rotation, vehicles)
	then
		return false
	end
	if Collision.sweep_minions(vehicle, position, rotation, position, rotation) then
		return false
	end
	for _, filter in ipairs({ "filter_player_mover", "filter_player_character_shooting_raycast" }) do
		for _, actor in ipairs(Motion.overlap(vehicle, position, rotation, filter)) do
			local unit = Actor.unit(actor)
			local relevant = filter == "filter_player_mover" or ScriptUnit.has_extension(unit, "health_system")
			if relevant and not Collision.contains_unit(vehicle, unit) and not (ignored_units and ignored_units[unit])
				and not Collision.contains_player(vehicle, unit)
			then
				return false
			end
		end
	end
	return true
end

Motion.nearby = function (vehicle, margin)
	return overlaps(vehicle, vehicle.position:unbox(), Unit.world_rotation(vehicle.unit, 1), "filter_player_mover", nil, -margin)
end

local function contact_depth (vehicle, position, rotation, actor, shape)
	local low, high = 0, math.min(unpack(shape.half))
	for _ = 1, DEPTH_STEPS do
		local middle = (low + high) * 0.5
		local touching = false
		local clearance = vehicle.type.settings.hull_clearance or vehicle.type.settings.suspension_travel
		for _, hit in ipairs(overlaps(vehicle, position, rotation, "filter_player_mover", clearance, middle, shape)) do
			if hit == actor then
				touching = true
				break
			end
		end
		if touching then
			low = middle
		else
			high = middle
		end
	end
	return high, low
end

local function escaping_contacts (vehicle, origin, rotation, destination, target_rotation, shape, proof)
	local existing, before, before_low, after = {}, 0, 0, 0
	local step_height = vehicle.type.settings.hull_clearance or vehicle.type.settings.suspension_travel
	for _, actor in ipairs(overlaps(vehicle, origin, rotation, "filter_player_mover", step_height, 0, shape)) do
		if obstacle(vehicle, actor) then
			local depth, lower = contact_depth(vehicle, origin, rotation, actor, shape)
			existing[actor] = depth
			before = before + depth
			before_low = before_low + lower
		end
	end
	if before == 0 then
		return
	end
	for _, actor in ipairs(overlaps(vehicle, destination, target_rotation, "filter_player_mover", step_height, 0, shape)) do
		if obstacle(vehicle, actor) then
			local depth = contact_depth(vehicle, destination, target_rotation, actor, shape)
			local tolerance = proof and 0 or DEPTH_EPSILON
			if not existing[actor] or depth > existing[actor] + tolerance then
				return nil, actor
			end
			after = after + depth
		end
	end
	-- An overlap on one hull shape never excuses a new contact on another.
	return (proof == "sample" or proof == "strict" and after < before_low or not proof and after < before - DEPTH_EPSILON) and existing or nil
end

-- A default sweep can omit an actor touching the start. Check the exact
-- accepted endpoint against the same shapes and overlap rules as retreat.
local function endpoint_rejection (vehicle, origin, rotation, destination, target_rotation)
	local settings = vehicle.type.settings
	local clearance = settings.hull_clearance or settings.suspension_travel
	local vectors, quaternions, matrices = Script.temp_count()
	for _, shape in ipairs(settings.collision_shapes) do
		for _, actor in ipairs(overlaps(vehicle, destination, target_rotation, "filter_player_mover", clearance, 0, shape)) do
			if obstacle(vehicle, actor) then
				local escaping, offender = escaping_contacts(vehicle, origin, rotation, destination, target_rotation, shape, "sample")
				if not escaping then
					Script.set_temp_count(vectors, quaternions, matrices)
					return offender or actor
				end
				break -- The retreat sample checked all actors on this shape.
			end
		end
		Script.set_temp_count(vectors, quaternions, matrices)
	end
end

local function checked_endpoint (vehicle, origin, rotation, position_at, fraction)
	local candidate = fraction == 0 and origin or position_at(fraction)
	if fraction == 0 then
		return fraction, candidate
	end
	local rejected = endpoint_rejection(vehicle, origin, rotation, candidate, rotation)
	if not rejected then
		return fraction, candidate
	end
	local low, high, point = 0, fraction, origin
	for _ = 1, DEPTH_STEPS do
		local middle = (low + high) * 0.5
		local sample = position_at(middle)
		local offender = endpoint_rejection(vehicle, origin, rotation, sample, rotation)
		if offender then
			high, rejected = middle, offender
		else
			low, point = middle, sample
		end
	end
	return low, point, rejected
end

local function sweep (vehicle, origin, destination, rotation)
	local settings = vehicle.type.settings
	local results = {}
	local step_height = settings.hull_clearance or settings.suspension_travel
	for _, shape in ipairs(settings.collision_shapes) do
		local center, half = shape_bounds(
			shape, settings.terrain_contact_tolerance, settings.vertical_contact_tolerance, step_height, rotation
		)
		if center then
			local offset = Quaternion.rotate(rotation, center)
			local hits = PhysicsWorld.linear_obb_sweep(
				World.physics_world(vehicle.world), origin + offset, destination + offset, half, rotation, MAX_HITS,
				"collision_filter", "filter_player_mover"
			)
			for _, hit in ipairs(hits or {}) do
				results[#results + 1] = { actor = hit.actor, normal = hit.normal, distance = hit.distance, shape = shape }
			end
		end
	end
	local sweep_support = vehicle.type.controller.sweep_support
	if sweep_support then
		for _, hit in ipairs(sweep_support(vehicle, origin, destination, rotation)) do
			results[#results + 1] = hit
		end
	end
	return results
end

local function world_blocker (vehicle, origin, destination, rotation, ground_drive, collect_planes)
	local travel = destination - origin
	local length = Vector3.length(travel)
	if length == 0 then
		return 1
	end
	local fraction, normal, actor = 1, nil, nil
	local nearest = math.huge
	local candidates = collect_planes and {}
	local escaping = {}
	local lateral = Vector3.length_squared(Vector3.flat(travel)) > MIN_MOVE_SQUARED
	local inward_epsilon = PLANE_EPSILON * length
	local sweep_destination = ground_drive and destination + travel * (CONTACT_GAP / length) or destination
	for _, hit in ipairs(sweep(vehicle, origin, sweep_destination, rotation) or {}) do
		if obstacle(vehicle, hit.actor) then
			local effective = hit.normal
			local supports_contact = vehicle.type.controller.supports_contact
			local ground = not ground_drive and hit.support or supports_contact and supports_contact(vehicle, effective)
			if supports_contact and not ground and lateral and (ground_drive or travel.z == 0)
				and Vector3.length_squared(Vector3.flat(effective)) > 0.000001
			then
				local horizontal = Vector3.normalize(Vector3.flat(effective))
				-- A separating drive can still have a blocked vertical correction.
				if not ground_drive or Vector3.dot(travel, horizontal) < -inward_epsilon then
					effective = horizontal
				end
			end
			if Vector3.dot(travel, effective) < -inward_epsilon then
				local shape = hit.shape
				if hit.distance <= CONTACT_GAP and shape and escaping[shape] == nil then
					escaping[shape] = escaping_contacts(vehicle, origin, rotation, destination, rotation, shape) or false
				end
				local escaped = shape and escaping[shape] and escaping[shape][hit.actor]
				local allowed = math.max(0, (hit.distance - CONTACT_GAP) / length)
				if allowed < 1 and not escaped then
					if hit.distance < nearest then
						nearest = hit.distance
						fraction, normal, actor = allowed, effective, hit.actor
					end
					if candidates then
						candidates[#candidates + 1] = { distance = hit.distance, normal = effective, wall = not ground }
					end
				end
			end
		end
	end
	local safe, _, rejected = checked_endpoint(vehicle, origin, rotation, function (t)
		return origin + travel * t
	end, fraction)
	if rejected then
		-- The fallback proves a safe endpoint, not a surface normal for sliding or landing.
		return safe, nil, rejected, { endpoint_stop = true }
	end
	local planes
	if candidates and #candidates > 1 then
		local walls = {}
		planes = {}
		for _, candidate in ipairs(candidates) do
			if candidate.distance <= nearest + TOI_SLOP then
				local axis = Vector3.normalize(candidate.normal)
				local duplicate
				for _, other in ipairs(planes) do
					if Vector3.dot(axis, other) > 1 - PLANE_EPSILON then
						duplicate = true
						break
					end
				end
				if not duplicate then
					if #planes >= MAX_CONTACT_PLANES then
						planes.overflow = true
						break
					end
					planes[#planes + 1] = axis
				end
				local flat = Vector3.flat(axis)
				if candidate.wall and Vector3.length_squared(flat) > PLANE_EPSILON then
					flat = Vector3.normalize(flat)
					if #walls == 0 then
						walls[1] = flat
					elseif Vector3.dot(flat, walls[1]) <= 1 - PLANE_EPSILON then
						planes.multiple_walls = true
					end
				end
			end
		end
		if #planes < 2 then
			planes = nil
		end
	end
	return fraction, normal, actor, planes
end

local function blocker (vehicle, origin, destination, rotation, ground_drive, collect_planes)
	local fraction, normal, actor, planes = world_blocker(vehicle, origin, destination, rotation, ground_drive, collect_planes)
	local hit = Collision.sweep_minions(vehicle, origin, rotation, destination)
	if hit and (hit.fraction < fraction or hit.fraction == fraction and not normal and not (planes and planes.endpoint_stop)) then
		return hit.fraction, hit.normal, hit.unit, hit
	end
	return fraction, normal, actor, nil, planes
end

-- Closest feasible vector for unit-normal half-spaces. Nonpositive offsets keep zero feasible.
local function project_planes (movement, planes, offsets)
	if planes.overflow then
		return Vector3.zero()
	end
	local vectors, quaternions, matrices = Script.temp_count()
	local best_x, best_y, best_z = 0, 0, 0
	local best_distance = Vector3.length_squared(movement)
	local function bound (index)
		return offsets and offsets[index] or 0
	end
	local function consider (candidate)
		for index, normal in ipairs(planes) do
			if Vector3.dot(candidate, normal) < bound(index) - PLANE_EPSILON then
				return
			end
		end
		local distance = Vector3.length_squared(candidate - movement)
		if distance < best_distance then
			best_x, best_y, best_z = candidate.x, candidate.y, candidate.z
			best_distance = distance
		end
	end
	consider(movement)
	if best_distance > 0 then
		for index, normal in ipairs(planes) do
			local error = Vector3.dot(movement, normal) - bound(index)
			consider(movement - normal * (error / Vector3.length_squared(normal)))
			for other_index = index + 1, #planes do
				local other = planes[other_index]
				local axis = Vector3.cross(normal, other)
				local length_sq = Vector3.length_squared(axis)
				if length_sq > PLANE_EPSILON^2 then
					-- Cross products also preserve the original zero-offset crease projection.
					consider((Vector3.cross(other, axis) * bound(index) + Vector3.cross(axis, normal) * bound(other_index)
						+ axis * Vector3.dot(movement, axis)) / length_sq)
				end
				if offsets then
					for third_index = other_index + 1, #planes do
						local third = planes[third_index]
						local axis = Vector3.cross(other, third)
						local volume = Vector3.dot(normal, axis)
						if math.abs(volume) > PLANE_EPSILON then
							consider((axis * bound(index) + Vector3.cross(third, normal) * bound(other_index)
								+ Vector3.cross(normal, other) * bound(third_index)) / volume)
						end
					end
				end
			end
		end
	end
	Script.set_temp_count(vectors, quaternions, matrices)
	return Vector3(best_x, best_y, best_z)
end

local function vehicle_fraction (vehicle, position, movement, rotation, vehicles, fraction)
	if Collision.clear_vehicles(vehicle, position + movement * fraction, rotation, vehicles) then
		return fraction, false
	end
	local low, high = 0, fraction
	for _ = 1, 8 do
		local middle = (low + high) * 0.5
		if Collision.clear_vehicles(vehicle, position + movement * middle, rotation, vehicles) then
			low = middle
		else
			high = middle
		end
	end
	return low, true
end

local function slide_endpoint (vehicle, position, movement, rotation, vehicles, fraction)
	local limit, stopped = vehicle_fraction(vehicle, position, movement, rotation, vehicles, fraction)
	local _, candidate, rejected = checked_endpoint(vehicle, position, rotation, function (t)
		return position + movement * t
	end, limit)
	if rejected and not Collision.clear_vehicles(vehicle, candidate, rotation, vehicles) then
		-- The earlier world-safe point need not share the later point's vehicle clearance.
		candidate = position
	end
	return candidate, stopped or rejected ~= nil
end

local function record_contact (vehicle, hit, movement, dt, ground_drive)
	if ground_drive then
		-- Suspension correction is not driving pressure into a target.
		hit.approach = math.max(0, -Vector3.dot(Vector3.flat(movement), Vector3.flat(hit.normal)))
	end
	Contacts.record(vehicle, hit, dt)
end

local function slide (vehicle, position, destination, rotation, vehicles, response, dt)
	local remaining = destination - position
	local terminal = remaining
	local contact_normal, contact_unit
	local remaining_dt = dt
	local yielding = {}
	local velocity_planes, velocity_bounds = {}, {}
	local function retain_bound (normal, carried)
		normal = Vector3.normalize(normal)
		local bound = carried and math.min(0, Vector3.dot(normal, carried)) or 0
		for index, previous in ipairs(velocity_planes) do
			if previous.x == normal.x and previous.y == normal.y and previous.z == normal.z then
				velocity_bounds[index] = math.max(velocity_bounds[index], bound)
				return
			end
		end
		if #velocity_planes >= MAX_CONTACT_PLANES then
			velocity_planes.overflow = true
			return
		end
		velocity_planes[#velocity_planes + 1] = normal
		velocity_bounds[#velocity_bounds + 1] = bound
	end
	for _ = 1, MAX_SLIDES do
		if Vector3.length_squared(remaining) < MIN_MOVE_SQUARED then
			return position, contact_normal, terminal, contact_normal == nil, contact_unit
		end
		local fraction, normal, actor, hit, planes = blocker(vehicle, position, position + remaining, rotation, response ~= nil, true)
		local candidate, stopped = slide_endpoint(vehicle, position, remaining, rotation, vehicles, fraction)
		if stopped or planes and planes.endpoint_stop then
			return candidate, contact_normal, Vector3.zero(), false, contact_unit
		end
		local resweeps = 0
		while hit do
			record_contact(vehicle, hit, remaining, remaining_dt, response ~= nil)
			local contact_dt = remaining_dt and remaining_dt * (1 - fraction)
			if not contact_dt or contact_dt <= 0 or yielding[hit.unit] or resweeps >= MAX_PUSH_RESWEEPS then
				break
			end
			local needed = math.max(0, -Vector3.dot(remaining * (1 - fraction), normal))
			local push_speed = Contacts.push_speed(vehicle, hit)
			local moved = Contacts.push(vehicle, hit, needed, contact_dt, vehicles)
			local moved_len = Vector3.length(moved)
			if moved_len <= 0.000001 then
				yielding[hit.unit] = Vector3.zero()
				retain_bound(normal, Vector3.zero())
				break
			end
			-- If the minion yielded all the space the vehicle needed, keep the push capacity as the velocity bound
			-- rather than clamping the vehicle down to the tiny remainder distance / contact_dt.
			local carried_speed = moved_len >= needed - 0.002 and push_speed or (moved_len / contact_dt)
			yielding[hit.unit] = -normal * carried_speed
			retain_bound(normal, yielding[hit.unit] * dt)
			-- The next witness can be a different target. Resolve its push before making it a hard plane.
			resweeps = resweeps + 1
			fraction, normal, actor, hit, planes = blocker(vehicle, position, position + remaining, rotation, response ~= nil, true)
			candidate, stopped = slide_endpoint(vehicle, position, remaining, rotation, vehicles, fraction)
			if stopped or planes and planes.endpoint_stop then
				return candidate, contact_normal, Vector3.zero(), false, contact_unit
			end
		end
		position = candidate
		if not normal then
			terminal = project_planes(terminal, velocity_planes, velocity_bounds)
			return position, contact_normal, terminal, contact_normal == nil and #velocity_planes == 0, contact_unit
		end
		contact_normal, contact_unit = normal, hit and hit.unit or nil
		local velocity = hit and yielding[hit.unit]
		-- Terminal represents velocity over the original call duration, even after sliding.
		local carried = velocity and velocity * dt or Vector3.zero()
		remaining = remaining * (1 - fraction)
		local world_response = response and not hit and actor
		local incoming_terminal, incoming_remaining
		if world_response then
			-- Prior contacts may have bounded the terminal before a re-sweep found this wall.
			incoming_terminal = project_planes(terminal, velocity_planes, velocity_bounds)
			incoming_remaining = remaining
			terminal = incoming_terminal
		end
		if planes then
			remaining = project_planes(remaining, planes)
			for _, plane in ipairs(planes) do
				retain_bound(plane)
			end
			velocity_planes.overflow = velocity_planes.overflow or planes.overflow
		else
			retain_bound(normal, carried)
			remaining = remaining - normal * math.min(0, Vector3.dot(remaining, normal))
		end
		terminal = project_planes(terminal, velocity_planes, velocity_bounds)
		if world_response then
			local multiple_walls = planes and (planes.multiple_walls or planes.overflow)
			local time_after = remaining_dt and remaining_dt * (1 - fraction)
			remaining, terminal = response(remaining, terminal, normal, actor, fraction, multiple_walls, time_after,
				incoming_terminal, incoming_remaining)
			if planes and not multiple_walls then
				remaining = project_planes(remaining, planes)
			end
			-- A later wall response must not restore momentum already removed by another contact.
			terminal = project_planes(terminal, velocity_planes, velocity_bounds)
		end
		if remaining_dt then
			remaining_dt = remaining_dt * (1 - fraction)
		end
	end
	return position, contact_normal, Vector3.zero(), false, contact_unit
end

Motion.translate = function (vehicle, destination, rotation, vehicles, response, dt)
	return slide(vehicle, vehicle.position:unbox(), destination, rotation, vehicles, response, dt)
end

Motion.steering_wall_normal = function (vehicle, origin, destination, rotation)
	local fraction, normal, actor, hit, planes = blocker(vehicle, origin, destination, rotation, true)
	if fraction == 1 or not actor or hit then
		return
	end
	local supports = vehicle.type.controller.supports_contact
	local function wall_normal (axis)
		local flat = Vector3.flat(axis)
		if Vector3.length_squared(flat) > PLANE_EPSILON and not (supports and supports(vehicle, axis)) then
			return Vector3.normalize(flat)
		end
	end
	if normal then
		return wall_normal(normal)
	end
	if planes and planes.endpoint_stop then
		-- The overlap guard names the obstacle but has no normal. Probe past its skin
		-- for a direction to try; this never relaxes the guard on the actual path.
		local direction = Vector3.normalize(destination - origin)
		local best, alignment = nil, 0
		for _, witness in ipairs(sweep(vehicle, origin, destination + direction * (4 * CONTACT_GAP), rotation)) do
			if witness.actor == actor then
				local axis = wall_normal(witness.normal)
				local inward = axis and -Vector3.dot(direction, axis) or 0
				if inward > alignment then
					best, alignment = axis, inward
				end
			end
		end
		-- If the cast misses the overlap actor again, try the opposite of the
		-- blocked input, not an inferred surface normal. The caller checks the path.
		return best or -Vector3.normalize(Vector3.flat(direction))
	end
end

Motion.steering_clearance = function (vehicle, origin, destination, rotation, vehicles)
	local fraction, _, _, hit, planes = blocker(vehicle, origin, destination, rotation, true)
	return fraction == 1 and not hit and not (planes and planes.endpoint_stop)
		and Collision.clear_vehicles(vehicle, Vector3.lerp(origin, destination, 0.5), rotation, vehicles)
		and Collision.clear_vehicles(vehicle, destination, rotation, vehicles)
end

Motion.vertical = function (vehicle, position, height, rotation, vehicles)
	local destination = Vector3(position.x, position.y, height)
	local fraction = blocker(vehicle, position, destination, rotation)
	local _, candidate = checked_endpoint(vehicle, position, rotation, function (t)
		return Vector3.lerp(position, destination, t)
	end, fraction)
	if Collision.clear_vehicles(vehicle, candidate, rotation, vehicles) then
		return candidate
	end
	return position
end

local function rotation_bound (first, second)
	local right = Vector3.length_squared(Quaternion.right(first) - Quaternion.right(second))
	local forward = Vector3.length_squared(Quaternion.forward(first) - Quaternion.forward(second))
	local up = Vector3.length_squared(Quaternion.up(first) - Quaternion.up(second))
	return 2 * math.asin(math.min(1, math.sqrt(math.max(right, forward, up) * (3 / 8))))
end

Motion.pose_fraction = function (vehicle, pose_at, vehicles, curve_error)
	local settings = vehicle.type.settings
	local clearance = settings.hull_clearance or settings.suspension_travel
	local filter = "filter_player_mover"
	local world = World.physics_world(vehicle.world)
	local request_start, previous = pose_at(0)
	local _, rotation = pose_at(1)
	local count = math.max(1, math.ceil(rotation_bound(previous, rotation) / TURN_STEP))
	local retreat_proofs = {}
	local function retreat_proof (shape)
		if retreat_proofs[shape] == nil then
			local vectors, quaternions, matrices = Script.temp_count()
			for prefix = 0, 3 do
				local position, rotation = pose_at(1 / (count * 2^prefix))
				local proof = escaping_contacts(vehicle, request_start, previous, position, rotation, shape, "strict")
				if proof then
					retreat_proofs[shape] = proof
					break
				end
			end
			retreat_proofs[shape] = retreat_proofs[shape] or false
			Script.set_temp_count(vectors, quaternions, matrices)
		end
		return retreat_proofs[shape]
	end
	local function trace (first, last, refinement)
		local vectors, quaternions, matrices = Script.temp_count()
		local from, old = pose_at(first)
		local target, new = pose_at(last)
		local middle = (first + last) * 0.5
		local midpoint, mid = pose_at(middle)
		local hit = Collision.sweep_minions(vehicle, from, old, target, new)
		local width = last - first
		local end_fraction = hit and first + hit.fraction * width or last
		if hit then
			target, new = pose_at(end_fraction)
			midpoint, mid = pose_at((first + end_fraction) * 0.5)
		end
		local angle = math.max(rotation_bound(old, mid), rotation_bound(mid, new))
		local movement = target - from
		local length = Vector3.length(movement)
		local blocked = not Collision.clear_vehicles(vehicle, target, new, vehicles)
			or not Collision.clear_vehicles(vehicle, midpoint, mid, vehicles)
			or endpoint_rejection(vehicle, from, old, target, new) ~= nil
			or endpoint_rejection(vehicle, from, old, midpoint, mid) ~= nil
		for _, shape in ipairs(settings.collision_shapes) do
			if blocked then
				break
			end
			local center, half = shape_bounds(shape, settings.terrain_contact_tolerance, settings.vertical_contact_tolerance, clearance, mid)
			if center then
				local offset = Quaternion.rotate(mid, center)
				local start_center, end_center = from + offset, target + offset
				local extents, touched
				if refinement == 0 then
					-- The midpoint and endpoint are already checked. Skip padding and the start overlap
					-- query here so a grazing contact does not block steering away.
					extents, touched = half, {}
				else
					local radius = Vector3.length(Vector3(unpack(shape.center))) + Vector3.length(Vector3(unpack(shape.half)))
					local pad = radius * angle + (curve_error or 0) * (end_fraction - first)^2
					extents = half + Vector3(pad, pad, pad)
					touched = PhysicsWorld.immediate_overlap(world, "shape", "oobb", "position", start_center,
						"rotation", mid, "size", extents, "types", "both", "collision_filter", filter)
				end
				if length > 0 then
					local swept = PhysicsWorld.linear_obb_sweep(world, start_center, end_center, extents, mid, MAX_HITS, "collision_filter", filter)
					for _, impact in ipairs(swept or {}) do
						if impact.distance > DEPTH_EPSILON or Vector3.dot(movement, impact.normal) < -PLANE_EPSILON then
							touched[#touched + 1] = impact.actor
						end
					end
				end
				local escape
				for _, actor in ipairs(touched) do
					if obstacle(vehicle, actor) then
						if refinement == 0 then
							if escape == nil then
								local first_half = escaping_contacts(vehicle, from, old, midpoint, mid, shape, "sample")
								local whole = first_half and escaping_contacts(vehicle, from, old, target, new, shape, "sample")
								escape = whole and retreat_proof(shape) or false
								if escape then
									for old_actor in pairs(whole) do
										if not escape[old_actor] then
											escape = false
											break
										end
									end
									if escape then
										escape = whole
									end
								end
							end
							if not escape or not escape[actor] then
								blocked = true
								break
							end
						else
							blocked = true
							break
						end
					end
				end
			end
		end
		if blocked then
			Script.set_temp_count(vectors, quaternions, matrices)
			if refinement == 0 then
				return first
			end
			local safe, contact = trace(first, middle, refinement - 1)
			if safe < middle or contact then
				return safe, contact
			end
			return trace(middle, last, refinement - 1)
		end
		if hit then
			hit.fraction = end_fraction
			hit.approach = hit.approach / width
			return end_fraction, hit
		end
		Script.set_temp_count(vectors, quaternions, matrices)
		return last
	end
	for index = 1, count do
		local last = index / count
		local safe, hit = trace((index - 1) / count, last, 7)
		if safe < last or hit then
			return safe, hit
		end
	end
	return 1
end

Motion.rotation_clear = function (vehicle, previous, rotation, vehicles, origin, destination)
	origin = origin or vehicle.position:unbox()
	destination = destination or origin
	local fraction, hit = Motion.pose_fraction(vehicle, function (t)
		return Vector3.lerp(origin, destination, t), Quaternion.lerp(previous, rotation, t)
	end, vehicles)
	return fraction == 1 and not hit, hit
end

local function clear_rotation_position (vehicle, position, rotation, vehicles)
	if not Collision.clear_vehicles(vehicle, position, rotation, vehicles)
		or Collision.sweep_minions(vehicle, position, rotation, position, rotation)
	then
		return false
	end
	for _, actor in ipairs(Motion.overlap(vehicle, position, rotation, "filter_player_mover")) do
		if obstacle(vehicle, actor) then
			return false
		end
	end
	return true
end

Motion.rotation_position = function (vehicle, previous, rotation, vehicles, dt)
	local origin = vehicle.position:unbox()
	local clear, hit = Motion.rotation_clear(vehicle, previous, rotation, vehicles)
	if clear then
		return origin
	end
	local radius = 0
	for _, shape in ipairs(vehicle.type.settings.collision_shapes) do
		radius = math.max(radius, Vector3.length(Vector3(unpack(shape.center))) + Vector3.length(Vector3(unpack(shape.half))))
	end
	local angle = Quaternion.angle(previous, rotation)
	local limit = radius * angle + CONTACT_GAP
	-- Rotation may displace the hull by its swept arc, but cannot push it through a wall.
	local directions = { Vector3.up(), Vector3.down(), Vector3.right(), -Vector3.right(), Vector3.forward(), -Vector3.forward() }
	local distance = math.min(CONTACT_GAP, limit)
	while distance <= limit do
		for _, direction in ipairs(directions) do
			local candidate = origin + direction * distance
			if clear_rotation_position(vehicle, candidate, rotation, vehicles) then
				local low, high = 0, distance
				for _ = 1, 8 do
					local middle = (low + high) * 0.5
					if clear_rotation_position(vehicle, origin + direction * middle, rotation, vehicles) then
						high = middle
					else
						low = middle
					end
				end
				candidate = origin + direction * high
				local reachable = Motion.translate(vehicle, candidate, previous, vehicles)
				if Vector3.distance(reachable, candidate) <= DEPTH_EPSILON
					and Motion.rotation_clear(vehicle, previous, rotation, vehicles, candidate, candidate)
				then
					return candidate
				end
			end
		end
		if distance == limit then
			break
		end
		distance = math.min(distance * 2, limit)
	end
	if hit then
		Contacts.record(vehicle, hit, dt)
		local contact_dt = dt and dt * (1 - hit.fraction)
		local moved = Contacts.push(vehicle, hit, hit.approach * (1 - hit.fraction), contact_dt, vehicles)
		if Vector3.length_squared(moved) > MIN_MOVE_SQUARED
			and Motion.rotation_clear(vehicle, previous, rotation, vehicles, origin, origin)
		then
			return origin
		end
	end
end

Motion.push_from_actor = function (vehicle, actor, previous, current, vehicles)
	local rotation = Unit.world_rotation(vehicle.unit, 1)
	local clearance = vehicle.type.settings.hull_clearance or vehicle.type.settings.suspension_travel
	for _, contact in ipairs(Motion.overlap(vehicle, vehicle.position:unbox(), rotation, "filter_player_mover", clearance)) do
		if contact == actor then
			local center = Actor.world_bounds(actor)
			local point = Collision.closest_point(vehicle, center)
			local relative = Matrix4x4.transform(Matrix4x4.inverse(previous), point)
			local movement = Matrix4x4.transform(current, relative) - point
			local origin = vehicle.position:unbox()
			local destination = origin + movement
			local support_height = vehicle.type.controller.support_height
			if movement.z < 0 and support_height and not vehicle.airborne then
				local floor = support_height(vehicle, Vector3(destination.x, destination.y, origin.z), rotation)
				if floor then
					destination.z = math.max(destination.z, math.min(floor, origin.z))
				end
			end
			local position = Motion.translate(vehicle, destination, rotation, vehicles)
			vehicle.position:store(position)
			return
		end
	end
end

return Motion
