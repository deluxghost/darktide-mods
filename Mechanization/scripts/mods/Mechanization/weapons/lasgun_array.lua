local mod = get_mod("Mechanization")
local Collision = mod.load_module("physics/collision")
local HitScan = require("scripts/utilities/attack/hit_scan")
local HitZone = require("scripts/utilities/attack/hit_zone")
local Health = require("scripts/utilities/health")
local Breed = require("scripts/utilities/breed")
local Attack = require("scripts/utilities/attack/attack")
local DamageProfileTemplates = require("scripts/settings/damage/damage_profile_templates")
local Damage = mod.load_module("weapons/damage")
local LasgunArray = {}

local MUZZLE_PARTICLE = "content/fx/particles/weapons/rifles/lasgun/lasgun_muzzle"
local BEAM_PARTICLE = "content/fx/particles/weapons/rifles/lasgun/lasgun_beam"
local FIRE_SOUND = "wwise/events/weapon/play_weapon_lasgun_p1_m1"

LasgunArray.profile = function (power, armor)
	local base = DamageProfileTemplates.default_lasgun_killshot or DamageProfileTemplates.default_lasgun_bfg
	return Damage.profile(base, power, armor)
end

local function can_hit (vehicle, actor)
	local unit = Actor.unit(actor)
	return not Collision.contains_unit(vehicle, unit) and not Collision.contains_player(vehicle, unit)
		and HitZone.get_name(unit, actor) ~= "afro" and Health.can_actor_collide_with_attack_type(unit, actor, "ranged")
end

LasgunArray.trace = function (v, position, rotation, range, radius)
	local direction = Quaternion.forward(rotation)
	local physics = World.physics_world(v.world)
	local nearest, selected = range, nil
	for _, hit in ipairs(HitScan.raycast(physics, position, direction, range) or {}) do
		if hit[2] < nearest and can_hit(v, hit[4]) then
			nearest, selected = hit[2], hit
		end
	end
	if radius then
		local hits = HitScan.sphere_sweep(physics, position, direction, nearest, "both", nil, nil, radius) or {}
		for _, hit in ipairs(hits) do
			local unit = Actor.unit(hit.actor)
			if hit.distance < nearest and HEALTH_ALIVE[unit] and Breed.is_minion(Breed.unit_breed_or_nil(unit)) and can_hit(v, hit.actor) then
				nearest = hit.distance
				selected = { hit.position, hit.distance, hit.normal, hit.actor }
			end
		end
	end
	return selected and selected[1] or position + direction * range, selected
end

LasgunArray.damage = function (profile, hit, rotation, attacker)
	local actor = hit[4]
	local unit = Actor.unit(actor)
	if not HEALTH_ALIVE[unit] then
		return
	end
	Attack.execute(
		unit, profile, "power_level", 500, "charge_level", 1,
		"attack_direction", Quaternion.forward(rotation), "hit_zone_name", HitZone.get_name(unit, actor),
		"hit_actor", actor, "hit_world_position", hit[1], "attacking_unit", attacker,
		"attack_type", "ranged", "damage_type", "laser"
	)
end

LasgunArray.effect = function (v, shots, play_sound_pos)
	local world = v.world
	local group = v.particle_group
	local variable = World.find_particles_variable(world, BEAM_PARTICLE, "hit_distance")
	for _, shot in ipairs(shots) do
		local position = shot.position
		local rotation = shot.rotation
		local endpoint = shot.endpoint
		local direction = Quaternion.forward(rotation)
		local distance = math.max(0.2, Vector3.dot(endpoint - position, direction))
		World.create_particles(world, MUZZLE_PARTICLE, position, rotation, nil, group)
		local beam = World.create_particles(world, BEAM_PARTICLE, position, rotation, nil, group)
		if variable then
			World.set_particles_variable(world, beam, variable, Vector3(0.15, distance, distance))
		end
	end
	if play_sound_pos then
		local source = WwiseWorld.make_auto_source(v.wwise, play_sound_pos)
		WwiseWorld.trigger_resource_event(v.wwise, FIRE_SOUND, source)
	end
end

return LasgunArray
