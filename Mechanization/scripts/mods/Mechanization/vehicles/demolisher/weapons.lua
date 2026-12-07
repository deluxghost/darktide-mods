local mod = get_mod("Mechanization")
local Settings = mod.load_module("vehicles/demolisher/settings")
local Explosion = require("scripts/utilities/attack/explosion")
local ExplosionTemplates = require("scripts/settings/damage/explosion_templates")
local DamageProfileTemplates = require("scripts/settings/damage/damage_profile_templates")
local Damage = mod.load_module("weapons/damage")
local Laser = mod.load_module("weapons/laser")
local Melta = mod.load_module("weapons/melta")
local Weapons = {}

local LASER_EFFECT = {
	muzzle_scale = Settings.front_muzzle_scale,
	beam_width = Settings.front_beam_width,
	trail_scale = Settings.front_trail_width_scale,
	impact_scale = Settings.front_impact_scale,
}
local MELTA_EFFECT = {
	muzzle_scale = Settings.side_muzzle_scale,
	beam_width = Settings.side_beam_width,
	impact_scale = Settings.side_impact_scale,
	range = Settings.side_range,
	beam_radius = Settings.side_beam_radius,
}
local SHELL_IMPACT = "content/fx/particles/explosions/tank_wall_explosion"
local SHELL_EXPLOSION_SOUND = "wwise/events/weapon/play_explosion_grenade_frag_ogryn"
local FIRE_SOUND_DELAY = 0.4
local MAIN_EXPLOSION = table.clone(ExplosionTemplates.tank_wall_explosion)
MAIN_EXPLOSION.radius = Settings.main_explosion_radius
MAIN_EXPLOSION.close_radius = Settings.main_explosion_close_radius

Weapons.configure = function (v)
	local main = table.clone(MAIN_EXPLOSION)
	local damage = Damage.profile(DamageProfileTemplates.no_mans_land_tank_wall_explosion, v.config.main_damage, Settings.main_armor)
	main.damage_profile, main.close_damage_profile = damage, damage
	v.weapon_profiles = {
		main = main,
		front = Laser.profile(v.config.front_damage, Settings.front_armor, Settings.front_splash_radius, Settings.front_splash_fraction),
		side = Melta.profile(
			v.config.side_damage, Settings.side_melta_multiplier,
			Settings.side_armor, Settings.side_splash_radius, Settings.side_splash_fraction
		),
	}
end

local function trace_and_damage_melta (vehicle, v, is_left, attacker, time, with_splash)
	vehicle.pose(v)
	local position, rotation = vehicle.side_muzzle(v, is_left)
	local endpoint, hit = Laser.trace(v, position, rotation, Settings.side_range, Settings.side_beam_radius)
	local distance = hit and Vector3.distance(position, endpoint) or Settings.side_range
	if hit then
		Melta.damage(v, v.weapon_profiles.side, hit, distance, Settings.side_half_range, rotation, attacker, time, with_splash)
	end
	Melta.apply_proximity_buff(v, position, rotation, distance, Settings.side_proximity_radius, attacker, time)
	return endpoint, hit
end

Weapons.update = function (vehicle, v, time)
	if v.rounds == 0 and time >= v.next_shot then
		v.rounds = Settings.magazine_size
	end
	if v.front_rounds == 0 and time >= v.next_front_shot then
		v.front_rounds = Settings.front_magazine_size
	end
	if v.left_melta_rounds == 0 and time >= v.next_left_melta_shot then
		v.left_melta_rounds = Settings.side_magazine_size
	end
	if v.right_melta_rounds == 0 and time >= v.next_right_melta_shot then
		v.right_melta_rounds = Settings.side_magazine_size
	end
	local damage_pulses = v.melta_damage_pulses
	if damage_pulses then
		local owner = v.occupants[1]
		local fallback_attacker = owner and ALIVE[owner.unit] and owner.unit or nil
		for index = #damage_pulses, 1, -1 do
			local pulse = damage_pulses[index]
			while pulse.remaining_ticks > 0 and time >= pulse.next_tick do
				local attacker = ALIVE[pulse.attacker] and pulse.attacker or fallback_attacker
				trace_and_damage_melta(vehicle, v, pulse.is_left, attacker, time, false)
				pulse.remaining_ticks = pulse.remaining_ticks - 1
				pulse.next_tick = pulse.next_tick + Melta.tick_interval
			end
			if pulse.remaining_ticks <= 0 then
				table.remove(damage_pulses, index)
			end
		end
	end
	local shell = v.shell
	if not shell then
		return
	end
	if shell.phase == "fire" then
		if time < shell.fires_at then
			return
		end
		vehicle.pose(v)
		local position, rotation = vehicle.muzzle(v)
		local endpoint, hit = Laser.trace(v, position, rotation, Settings.shot_range)
		if hit then
			shell.phase = "impact"
			shell.arrives_at = time + Vector3.distance(position, endpoint) / Settings.main_shell_speed
			shell.position = Vector3Box(endpoint)
			shell.rotation = QuaternionBox(rotation)
		else
			v.shell = nil
		end
		return { weapon = "main", phase = "fire" }
	end
	if time < shell.arrives_at then
		return
	end

	v.shell = nil
	local endpoint = shell.position:unbox()
	local owner = v.occupants[1]
	local attacker = ALIVE[shell.attacker] and shell.attacker or (owner and ALIVE[owner.unit] and owner.unit or nil)
	Explosion.create_explosion(
		v.world, World.physics_world(v.world), endpoint, shell.rotation:unbox(), attacker,
		v.weapon_profiles.main, 500, 1, "ranged", false, false
	)
	return { weapon = "main", phase = "impact", endpoint = { endpoint.x, endpoint.y, endpoint.z }, hit = true }
end

Weapons.effect = function (vehicle, v, event)
	if event.weapon == "main" then
		if event.phase == "prepare" then
			WwiseWorld.trigger_resource_event(v.wwise, "wwise/events/world/play_tank_mission_turret_fire", v.source)
		elseif event.phase == "fire" then
			vehicle.fire_fx(v)
		else
			local endpoint = Vector3(unpack(event.endpoint))
			World.create_particles(v.world, SHELL_IMPACT, endpoint, Quaternion.identity(), nil, v.particle_group)
			local source = WwiseWorld.make_auto_source(v.wwise, endpoint)
			WwiseWorld.trigger_resource_event(v.wwise, SHELL_EXPLOSION_SOUND, source)
		end
		return
	end

	vehicle.pose(v)
	if event.weapon == "front" then
		local position, rotation = vehicle.front_muzzle(v)
		Laser.effect(v.world, position, rotation, Vector3(unpack(event.endpoint)), event.hit, LASER_EFFECT, v.particle_group)
		WwiseWorld.trigger_resource_event(v.wwise, "wwise/events/world/play_valkyrie_lascannon_near", v.source)
		return
	end

	local is_left = event.weapon == "left_melta"
	local position, rotation = vehicle.side_muzzle(v, is_left)
	Melta.effect(v, is_left, position, rotation, Vector3(unpack(event.endpoint)), event.hit, MELTA_EFFECT)
end

Weapons.fire = function (vehicle, v, action, time, attacker)
	if action == "main" then
		if time < v.next_shot then
			return
		end
		v.rounds = v.rounds - 1
		v.next_shot = time + Settings.reload_time
		v.shell = { phase = "fire", fires_at = time + FIRE_SOUND_DELAY, attacker = attacker }
		return { weapon = "main", phase = "prepare" }
	end

	if action == "front" then
		if time < v.next_front_shot then
			return
		end
		vehicle.pose(v)
		local position, rotation = vehicle.front_muzzle(v)
		local endpoint, hit = Laser.trace(v, position, rotation, Settings.shot_range, Settings.front_beam_radius)
		v.front_rounds = v.front_rounds - 1
		local delay = v.front_rounds == 0 and Settings.front_reload_time or Settings.front_shot_interval
		v.next_front_shot = time + delay
		if hit then
			Laser.damage(v, v.weapon_profiles.front, hit, rotation, attacker)
		end
		return { weapon = "front", phase = "fire", endpoint = { endpoint.x, endpoint.y, endpoint.z }, hit = hit ~= nil }
	end

	local is_left = action == "left_melta"
	local can_fire_field = is_left and "left_melta_can_fire" or "right_melta_can_fire"
	if v[can_fire_field] == false then
		return
	end
	local ready_field = is_left and "next_left_melta_shot" or "next_right_melta_shot"
	local rounds_field = is_left and "left_melta_rounds" or "right_melta_rounds"
	if time < v[ready_field] then
		return
	end
	local endpoint, hit = trace_and_damage_melta(vehicle, v, is_left, attacker, time, true)
	v[rounds_field] = v[rounds_field] - 1
	local delay = v[rounds_field] == 0 and Settings.side_reload_time or Settings.side_shot_interval
	v[ready_field] = time + delay
	if Melta.ticks_per_slice > 1 then
		v.melta_damage_pulses = v.melta_damage_pulses or {}
		v.melta_damage_pulses[#v.melta_damage_pulses + 1] = {
			is_left = is_left,
			remaining_ticks = Melta.ticks_per_slice - 1,
			next_tick = time + Melta.tick_interval,
			attacker = attacker,
		}
	end
	return { weapon = action, phase = "fire", endpoint = { endpoint.x, endpoint.y, endpoint.z }, hit = hit ~= nil }
end

Weapons.tick_fx = function (vehicle, v, dt)
	if Melta.has_active_streams(v) then
		vehicle.pose(v)
	end
	Melta.update_pulses(v, dt, vehicle.side_muzzle)
end
Weapons.cleanup = function (v)
	v.melta_damage_pulses = nil
	Melta.cleanup(v)
end

return Weapons
