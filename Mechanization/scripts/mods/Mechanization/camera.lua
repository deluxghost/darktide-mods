local mod = get_mod("Mechanization")
local Collision = mod.load_module("physics/collision")
local HitZone = require("scripts/utilities/attack/hit_zone")
local Health = require("scripts/utilities/health")
local View = {}

local function character (unit)
	local data = ScriptUnit.has_extension(unit, "unit_data_system")
	local breed = data and data:breed()
	return breed and (breed.breed_type == "player" or breed.breed_type == "minion" or breed.breed_type == "companion")
end

View.pose = function (v, yaw, pitch)
	local settings = v.type.camera
	local rotation = Quaternion.from_yaw_pitch_roll(yaw, math.clamp(pitch, settings.min_pitch, settings.max_pitch), 0)
	local pivot = v.position:unbox() + Vector3(0, 0, settings.height)
	local travel = -Quaternion.forward(rotation) * settings.distance + Quaternion.right(rotation) * settings.offset
	if settings.vertical_offset then
		-- Offset perpendicular to the sight line so pitching does not lift the hull over the reticle.
		travel = travel + Quaternion.up(rotation) * settings.vertical_offset
	end
	local distance = Vector3.length(travel)
	local hits = PhysicsWorld.raycast(
		World.physics_world(v.world), pivot, Vector3.normalize(travel), distance,
		"all", "collision_filter", "filter_player_mover"
	)
	local nearest = distance
	for _, hit in ipairs(hits or {}) do
		local unit = Actor.unit(hit[4])
		if not Collision.contains_unit(v, unit) and not (settings.ignore_characters and character(unit)) and hit[2] < nearest then
			nearest = math.max(0, hit[2] - 0.4)
		end
	end
	local camera_position = pivot + Vector3.normalize(travel) * nearest

	return camera_position, rotation
end

local function raycast_target (v, position, direction, range, min_distance)
	local depth = math.max(min_distance, Vector3.dot(v.position:unbox() - position, direction))
	local nearest = range + depth
	local target = position + direction * nearest
	local hits = PhysicsWorld.raycast(
		World.physics_world(v.world), position, direction, nearest,
		"all", "collision_filter", "filter_player_character_shooting_raycast"
	)

	for _, hit in ipairs(hits or {}) do
		local actor = hit[4]
		local unit = Actor.unit(actor)
		local occupant_hit = false
		for _, occupant in pairs(v.occupants) do
			occupant_hit = occupant_hit or occupant.unit == unit
		end
		if hit[2] > min_distance and hit[2] < nearest
			and not Collision.contains_unit(v, unit) and not occupant_hit
			and HitZone.get_name(unit, actor) ~= "afro"
			and Health.can_actor_collide_with_attack_type(unit, actor, "ranged")
			and not (v.type.camera.ignore_characters and character(unit)) then
			nearest = hit[2]
			target = hit[1]
		end
	end

	return target
end

View.target = function (v, yaw, pitch, range, min_distance)
	local position, rotation = View.pose(v, yaw, pitch)
	return raycast_target(v, position, Quaternion.forward(rotation), range, min_distance or 0)
end

View.direction = function (v, yaw, pitch, pivot, range)
	local position, rotation = View.pose(v, yaw, pitch)
	local forward = Quaternion.forward(rotation)
	local min_distance = math.max(0, Vector3.dot(pivot - position, forward))
	local target = raycast_target(v, position, forward, range, min_distance)
	local direction = target - pivot
	if Vector3.dot(direction, forward) <= 0 then
		return forward, rotation
	end
	return Vector3.normalize(direction), rotation
end

View.angles = function (direction)
	return math.atan2(-direction.x, direction.y), math.asin(math.clamp(direction.z, -1, 1))
end

return View
