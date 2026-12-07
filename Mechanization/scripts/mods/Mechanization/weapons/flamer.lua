local mod = get_mod("Mechanization")
local Collision = mod.load_module("physics/collision")
local HitScan = require("scripts/utilities/attack/hit_scan")
local HitZone = require("scripts/utilities/attack/hit_zone")
local Health = require("scripts/utilities/health")
local Breed = require("scripts/utilities/breed")
local Attack = require("scripts/utilities/attack/attack")
local DamageProfileTemplates = require("scripts/settings/damage/damage_profile_templates")
local Damage = mod.load_module("weapons/damage")
local Flamer = {}

local STREAM_PARTICLE = "content/fx/particles/weapons/rifles/player_flamer/flamer_code_control_3p"
local IMPACT_PARTICLE = "content/fx/particles/weapons/rifles/zealot_flamer/zealot_flamer_impact_delay"
local START_SOUND = "wwise/events/weapon/play_flamethrower_fire_loop_3d"
local STOP_SOUND = "wwise/events/weapon/stop_flamethrower_fire_loop_3d"
local STREAM_SPEED = 35
local HOLD_TIMEOUT = 0.28
local IMPACT_INTERVAL = 0.12

Flamer.profile = function (power, armor)
	local base = DamageProfileTemplates.default_flamer_assault or DamageProfileTemplates.default_lasgun_bfg
	local direct = Damage.profile(base, power, armor)
	direct.ignore_shield = true
	return {
		direct = direct,
	}
end

local function can_hit (vehicle, actor)
	local unit = Actor.unit(actor)
	return not Collision.contains_unit(vehicle, unit) and not Collision.contains_player(vehicle, unit)
		and HitZone.get_name(unit, actor) ~= "afro" and Health.can_actor_collide_with_attack_type(unit, actor, "ranged")
end

Flamer.trace = function (v, position, rotation, range)
	local direction = Quaternion.forward(rotation)
	local physics = World.physics_world(v.world)
	local nearest, hit_normal = range, nil
	for _, hit in ipairs(HitScan.raycast(physics, position, direction, range) or {}) do
		local unit = Actor.unit(hit[4])
		if hit[2] < nearest and can_hit(v, hit[4]) and not Breed.is_minion(Breed.unit_breed_or_nil(unit)) then
			nearest = hit[2]
			hit_normal = hit[3]
		end
	end
	return position + direction * nearest, nearest, hit_normal
end

Flamer.damage = function (v, profile, position, rotation, distance, radius, attacker)
	local direction = Quaternion.forward(rotation)
	local physics = World.physics_world(v.world)
	local hits = HitScan.sphere_sweep(physics, position, direction, math.max(0.5, distance), "both", nil, nil, radius) or {}
	local seen = {}
	local t = Managers.time and Managers.time:has_timer("gameplay") and Managers.time:time("gameplay") or 0
	for _, hit in ipairs(hits) do
		local actor = hit.actor
		local unit = Actor.unit(actor)
		if not seen[unit] and HEALTH_ALIVE[unit] and Breed.is_minion(Breed.unit_breed_or_nil(unit)) and can_hit(v, actor) then
			seen[unit] = true
			Attack.execute(
				unit, profile.direct, "power_level", 500, "charge_level", 1,
				"attack_direction", direction, "hit_zone_name", HitZone.get_name(unit, actor),
				"hit_actor", actor, "hit_world_position", hit.position, "attacking_unit", attacker,
				"attack_type", "ranged", "damage_type", "burning"
			)
			local buff_ext = ScriptUnit.has_extension(unit, "buff_system")
			if buff_ext and buff_ext.add_internally_controlled_buff then
				pcall(buff_ext.add_internally_controlled_buff, buff_ext, "flamer_assault", t, "owner_unit", attacker)
			end
		end
	end
end

local function set_life (world, particle_id, distance)
	local variable = World.find_particles_variable(world, STREAM_PARTICLE, "life")
	if variable then
		local life = math.max(0.05, distance / STREAM_SPEED)
		World.set_particles_variable(world, particle_id, variable, Vector3(life, life, life))
	end
end

local function stop_stream (v, immediate)
	local state = v.flamer_fx
	if not state then
		return
	end
	if state.particle_id then
		if World.are_particles_playing(v.world, state.particle_id) then
			if immediate then
				World.destroy_particles(v.world, state.particle_id)
			else
				World.stop_spawning_particles(v.world, state.particle_id)
			end
		end
		state.particle_id = nil
	end
	if state.sound_source then
		WwiseWorld.trigger_resource_event(v.wwise, STOP_SOUND, state.sound_source)
		WwiseWorld.destroy_manual_source(v.wwise, state.sound_source)
		state.sound_source = nil
	end
	state.active = false
end

Flamer.effect = function (v, position, rotation, endpoint, hit)
	local world = v.world
	local direction = Quaternion.forward(rotation)
	local distance = math.max(0.5, Vector3.dot(endpoint - position, direction))
	local state = v.flamer_fx
	if not state then
		state = { remaining = 0, impact_cooldown = 0, active = false }
		v.flamer_fx = state
	end
	state.remaining = HOLD_TIMEOUT
	state.distance = distance
	if not state.active or not state.particle_id or not World.are_particles_playing(world, state.particle_id) then
		state.particle_id = World.create_particles(world, STREAM_PARTICLE, position, rotation, nil, v.particle_group)
		state.sound_source = WwiseWorld.make_manual_source(v.wwise, position, rotation)
		WwiseWorld.trigger_resource_event(v.wwise, START_SOUND, state.sound_source)
		state.active = true
	else
		World.move_particles(world, state.particle_id, position, rotation)
		if state.sound_source then
			WwiseWorld.set_source_position(v.wwise, state.sound_source, position + direction * math.min(distance * 0.5, 4))
		end
	end
	set_life(world, state.particle_id, distance)
	if hit and state.impact_cooldown <= 0 then
		World.create_particles(world, IMPACT_PARTICLE, endpoint, Quaternion.look(-direction), nil, v.particle_group)
		state.impact_cooldown = IMPACT_INTERVAL
	end
end

Flamer.update = function (v, dt, muzzle_fn)
	local state = v.flamer_fx
	if not state or dt <= 0 then
		return
	end
	if state.impact_cooldown > 0 then
		state.impact_cooldown = math.max(0, state.impact_cooldown - dt)
	end
	if not state.active then
		return
	end
	state.remaining = state.remaining - dt
	if state.remaining <= 0 then
		stop_stream(v, false)
		return
	end
	if muzzle_fn and state.particle_id and World.are_particles_playing(v.world, state.particle_id) then
		local position, rotation = muzzle_fn(v)
		World.move_particles(v.world, state.particle_id, position, rotation)
		if state.sound_source then
			local direction = Quaternion.forward(rotation)
			WwiseWorld.set_source_position(v.wwise, state.sound_source, position + direction * math.min((state.distance or 4) * 0.5, 4))
		end
	end
end

Flamer.cleanup = function (v)
	stop_stream(v, true)
	v.flamer_fx = nil
end

return Flamer
