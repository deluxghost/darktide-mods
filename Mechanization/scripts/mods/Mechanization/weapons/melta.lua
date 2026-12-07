local mod = get_mod("Mechanization")
local Collision = mod.load_module("physics/collision")
local HitScan = require("scripts/utilities/attack/hit_scan")
local HitZone = require("scripts/utilities/attack/hit_zone")
local Health = require("scripts/utilities/health")
local Breed = require("scripts/utilities/breed")
local Attack = require("scripts/utilities/attack/attack")
local AttackSettings = require("scripts/settings/damage/attack_settings")
local Explosion = require("scripts/utilities/attack/explosion")
local DamageProfileTemplates = require("scripts/settings/damage/damage_profile_templates")
local Damage = mod.load_module("weapons/damage")
local Laser = mod.load_module("weapons/laser")
local attack_results = AttackSettings.attack_results
local Melta = {}

local BEAM_PARTICLE = "content/fx/particles/weapons/rifles/meltagun/meltagun_beam_3p"
local MUZZLE_PARTICLE = "content/fx/particles/weapons/rifles/meltagun/meltagun_beam_muzzle_3p"
local IMPACT_PARTICLE = "content/fx/particles/weapons/rifles/meltagun/meltagun_beam_end"
local FIRE_SOUND = "wwise/events/weapon/play_meltagun_fire_v2"
local STOP_FIRE_SOUND = "wwise/events/weapon/stop_meltagun_fire_v2"
local IMPACT_SOUND = "wwise/events/weapon/play_bullet_hits_meltagun"
local STOP_IMPACT_SOUND = "wwise/events/weapon/stop_bullet_hits_meltagun"
local HOLD_TIMEOUT = 0.23
local TICK_INTERVAL = 0.04
local TICKS_PER_SLICE = 5
local SLICE_DAMAGE_SCALE = 0.5
local PROXIMITY_BUFF_NAME = "flamer_assault"
local KILL_BUFF_NAME = "melting"
local PROXIMITY_BUFF_COOLDOWN = 0.2

Melta.tick_interval = TICK_INTERVAL
Melta.ticks_per_slice = TICKS_PER_SLICE

local function build_profile (power, armor, radius, splash_fraction)
	local base = DamageProfileTemplates.default_meltagun_primary or DamageProfileTemplates.default_lasgun_bfg
	local tick_power = (power * SLICE_DAMAGE_SCALE) / TICKS_PER_SLICE
	local direct = Damage.profile(base, tick_power, armor)
	direct.ignore_shield = true
	local splash_power = power * SLICE_DAMAGE_SCALE * splash_fraction
	local splash = Damage.profile(base, splash_power, armor)
	splash.ignore_shield = true
	local impact_value = splash.power_distribution.impact
	if type(impact_value) == "table" then
		impact_value = impact_value[2] or impact_value[1] or 1
	end
	splash.power_distribution_ranged = {
		attack = { near = splash_power, far = 0 },
		impact = { near = impact_value, far = 0 },
	}
	return {
		direct = direct,
		explosion = {
			name = "mechanization_melta_impact",
			radius = radius,
			close_radius = 0,
			broadphase_explosion_filter = { "heroes", "villains" },
			damage_profile = splash,
			close_damage_profile = splash,
			damage_type = "plasma",
			close_damage_type = "plasma",
			damage_falloff = true,
			skip_ragdoll_interaction = true,
		},
	}
end

Melta.profile = function (power, melta_multiplier, armor, radius, splash_fraction)
	return {
		normal = build_profile(power, armor, radius, splash_fraction),
		close = build_profile(power * melta_multiplier, armor, radius, splash_fraction),
	}
end

local function can_apply_proximity_buff (v, unit, actor)
	return HEALTH_ALIVE[unit] and Breed.is_minion(Breed.unit_breed_or_nil(unit))
		and not Collision.contains_unit(v, unit) and not Collision.contains_player(v, unit)
		and HitZone.get_name(unit, actor) ~= "afro" and Health.can_actor_collide_with_attack_type(unit, actor, "ranged")
end

local function add_buff (unit, buff_name, attacker, time)
	local buff_ext = ScriptUnit.has_extension(unit, "buff_system")
	if not buff_ext then
		return
	end
	local t = Managers.time and Managers.time:has_timer("gameplay") and Managers.time:time("gameplay") or time
	if buff_ext.add_internally_controlled_buff_with_stacks then
		pcall(buff_ext.add_internally_controlled_buff_with_stacks, buff_ext, buff_name, 1, t, "owner_unit", attacker)
	elseif buff_ext.add_internally_controlled_buff then
		pcall(buff_ext.add_internally_controlled_buff, buff_ext, buff_name, t, "owner_unit", attacker)
	end
end

local function apply_proximity_buff (v, unit, attacker, time)
	local timers = v.melta_buff_timers
	if not timers then
		timers = {}
		v.melta_buff_timers = timers
	end
	local ready_at = timers[unit]
	if ready_at and time < ready_at then
		return
	end
	if not ScriptUnit.has_extension(unit, "buff_system") then
		return
	end
	timers[unit] = time + PROXIMITY_BUFF_COOLDOWN
	add_buff(unit, PROXIMITY_BUFF_NAME, attacker, time)
end

Melta.apply_proximity_buff = function (v, position, rotation, distance, proximity_radius, attacker, time)
	if not proximity_radius or proximity_radius <= 0 then
		return
	end
	local direction = Quaternion.forward(rotation)
	local physics = World.physics_world(v.world)
	local hits = HitScan.sphere_sweep(physics, position, direction, math.max(0.5, distance), "both", nil, nil, proximity_radius) or {}
	local seen = {}
	for _, hit in ipairs(hits) do
		local actor = hit.actor
		local unit = Actor.unit(actor)
		if not seen[unit] and can_apply_proximity_buff(v, unit, actor) then
			seen[unit] = true
			apply_proximity_buff(v, unit, attacker, time)
		end
	end
end

Melta.damage = function (v, profile_pair, hit, distance, half_range, rotation, attacker, time, with_splash)
	local profile = distance <= half_range and profile_pair.close or profile_pair.normal
	local actor = hit[4]
	local unit = Actor.unit(actor)
	local endpoint = hit[1]
	if HEALTH_ALIVE[unit] then
		local _, attack_result = Attack.execute(
			unit, profile.direct, "power_level", 500, "charge_level", 1,
			"attack_direction", Quaternion.forward(rotation), "hit_zone_name", HitZone.get_name(unit, actor),
			"hit_actor", actor, "hit_world_position", endpoint, "attacking_unit", attacker,
			"attack_type", "ranged", "damage_type", "plasma"
		)
		if Breed.is_minion(Breed.unit_breed_or_nil(unit)) then
			if attack_result == attack_results.died then
				add_buff(unit, KILL_BUFF_NAME, attacker, time)
			else
				apply_proximity_buff(v, unit, attacker, time)
			end
		end
	end

	if with_splash then
		local explosion = table.shallow_copy(profile.explosion)
		explosion.target_validation_func = function (target)
			return target ~= unit and not Collision.contains_unit(v, target) and not Collision.contains_player(v, target)
		end
		Explosion.create_explosion(
			v.world, World.physics_world(v.world), endpoint, rotation, attacker, explosion,
			500, 1, "ranged", false, false, nil, nil, nil, nil, nil, nil, nil, true
		)
	end
end

local function set_particle_var (world, particle_id, name, var_name, value)
	local variable = World.find_particles_variable(world, name, var_name)
	if variable then
		World.set_particles_variable(world, particle_id, variable, value)
	end
end

local function stop_particle (world, particle_id, immediate)
	if particle_id and World.are_particles_playing(world, particle_id) then
		if immediate then
			World.destroy_particles(world, particle_id)
		else
			World.stop_spawning_particles(world, particle_id)
		end
	end
end

local function stop_impact (v, stream, immediate)
	stop_particle(v.world, stream.impact_id, immediate)
	stream.impact_id = nil
	if stream.impact_source then
		WwiseWorld.trigger_resource_event(v.wwise, STOP_IMPACT_SOUND, stream.impact_source)
		WwiseWorld.destroy_manual_source(v.wwise, stream.impact_source)
		stream.impact_source = nil
	end
end

local function stop_stream (v, stream, immediate)
	-- Match vanilla MeltagunBeamEffects: beam & muzzle particles loop indefinitely unless destroyed.
	stop_particle(v.world, stream.muzzle_id, true)
	stream.muzzle_id = nil
	stop_particle(v.world, stream.beam_id, true)
	stream.beam_id = nil
	stop_impact(v, stream, immediate)
	if stream.fire_source then
		WwiseWorld.trigger_resource_event(v.wwise, STOP_FIRE_SOUND, stream.fire_source)
		WwiseWorld.destroy_manual_source(v.wwise, stream.fire_source)
		stream.fire_source = nil
	end
	stream.active = false
end

local function update_stream_pose (v, stream, position, rotation, endpoint, hit)
	local world = v.world
	local direction = Quaternion.forward(rotation)
	local distance = math.max(0.5, Vector3.dot(endpoint - position, direction))
	local group = v.particle_group
	if stream.muzzle_id and World.are_particles_playing(world, stream.muzzle_id) then
		World.move_particles(world, stream.muzzle_id, position, rotation)
	else
		local ms = stream.muzzle_scale
		stream.muzzle_id = World.create_particles(world, MUZZLE_PARTICLE, position, rotation, Vector3(ms, ms, ms), group)
	end
	if stream.beam_id and World.are_particles_playing(world, stream.beam_id) then
		World.move_particles(world, stream.beam_id, position, rotation)
	else
		stream.beam_id = World.create_particles(world, BEAM_PARTICLE, position, rotation, nil, group)
	end
	local size = Vector3(stream.beam_width, distance, stream.beam_width)
	set_particle_var(world, stream.beam_id, BEAM_PARTICLE, "hit_distance", size)
	set_particle_var(world, stream.beam_id, BEAM_PARTICLE, "billboard_distance", size)
	if stream.fire_source then
		WwiseWorld.set_source_position(v.wwise, stream.fire_source, position)
	else
		stream.fire_source = WwiseWorld.make_manual_source(v.wwise, position)
		WwiseWorld.trigger_resource_event(v.wwise, FIRE_SOUND, stream.fire_source)
	end
	if hit then
		local impact_rot = Quaternion.look(-direction)
		if stream.impact_id and World.are_particles_playing(world, stream.impact_id) then
			World.move_particles(world, stream.impact_id, endpoint, impact_rot)
		else
			local scale = stream.impact_scale
			stream.impact_id = World.create_particles(world, IMPACT_PARTICLE, endpoint, impact_rot, Vector3(scale, scale, scale), group)
		end
		if stream.impact_source then
			WwiseWorld.set_source_position(v.wwise, stream.impact_source, endpoint)
		else
			stream.impact_source = WwiseWorld.make_manual_source(v.wwise, endpoint)
			WwiseWorld.trigger_resource_event(v.wwise, IMPACT_SOUND, stream.impact_source)
		end
	else
		stop_impact(v, stream, false)
	end
end

Melta.effect = function (v, is_left, position, rotation, endpoint, hit, settings)
	local key = is_left and "left" or "right"
	local streams = v.melta_streams
	if not streams then
		streams = {}
		v.melta_streams = streams
	end
	local stream = streams[key]
	if not stream then
		stream = { is_left = is_left, active = false }
		streams[key] = stream
	end
	stream.remaining = HOLD_TIMEOUT
	stream.muzzle_scale = settings.muzzle_scale or 1.4
	stream.beam_width = settings.beam_width or 1.2
	stream.impact_scale = settings.impact_scale or 1.4
	stream.range = settings.range or 35
	stream.beam_radius = settings.beam_radius
	stream.active = true
	update_stream_pose(v, stream, position, rotation, endpoint, hit)
end

Melta.has_active_streams = function (v)
	local streams = v.melta_streams
	if not streams then
		return false
	end
	for _, stream in pairs(streams) do
		if stream.active then
			return true
		end
	end
	return false
end

Melta.update_pulses = function (v, dt, muzzle_fn)
	local streams = v.melta_streams
	if not streams or dt <= 0 then
		return
	end
	for _, stream in pairs(streams) do
		if stream.active then
			stream.remaining = stream.remaining - dt
			if stream.remaining <= 0 then
				stop_stream(v, stream, false)
			elseif muzzle_fn then
				local position, rotation = muzzle_fn(v, stream.is_left)
				local endpoint, hit = Laser.trace(v, position, rotation, stream.range, stream.beam_radius)
				update_stream_pose(v, stream, position, rotation, endpoint, hit)
			end
		end
	end
end

Melta.cleanup = function (v)
	local streams = v.melta_streams
	if streams then
		for key, stream in pairs(streams) do
			stop_stream(v, stream, true)
			streams[key] = nil
		end
		v.melta_streams = nil
	end
	v.melta_buff_timers = nil
end

return Melta
