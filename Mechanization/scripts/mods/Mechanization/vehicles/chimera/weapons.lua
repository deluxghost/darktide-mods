local mod = get_mod("Mechanization")
local Settings = mod.load_module("vehicles/chimera/settings")
local Laser = mod.load_module("weapons/laser")
local Flamer = mod.load_module("weapons/flamer")
local LasgunArray = mod.load_module("weapons/lasgun_array")
local Weapons = {}

local MAIN_LASER_EFFECT = {
	muzzle_scale = Settings.main_muzzle_scale,
	beam_width = Settings.main_beam_width,
	trail_scale = Settings.main_trail_width_scale,
	impact_scale = Settings.main_impact_scale,
}

Weapons.configure = function (v)
	v.weapon_profiles = {
		main = Laser.profile(v.config.main_damage, Settings.main_armor, Settings.main_splash_radius, Settings.main_splash_fraction),
		front = Flamer.profile(v.config.front_damage, Settings.front_armor),
		side = LasgunArray.profile(v.config.side_damage, Settings.side_armor),
	}
end

Weapons.update = function (v, time)
	if v.rounds == 0 and time >= v.next_shot then
		v.rounds = Settings.magazine_size
	end
	if v.front_rounds == 0 and time >= v.next_front_shot then
		v.front_rounds = Settings.front_magazine_size
	end
	if v.left_lasgun_rounds == 0 and time >= v.next_left_lasgun_shot then
		v.left_lasgun_rounds = Settings.side_magazine_size
	end
	if v.right_lasgun_rounds == 0 and time >= v.next_right_lasgun_shot then
		v.right_lasgun_rounds = Settings.side_magazine_size
	end
end

Weapons.effect = function (vehicle, v, event)
	vehicle.pose(v)
	if event.weapon == "main" then
		local position, rotation = vehicle.muzzle(v)
		Laser.effect(v.world, position, rotation, Vector3(unpack(event.endpoint)), event.hit, MAIN_LASER_EFFECT, v.particle_group)
		WwiseWorld.trigger_resource_event(v.wwise, "wwise/events/world/play_valkyrie_lascannon_near", v.source)
		return
	end

	if event.weapon == "front" then
		local position, rotation = vehicle.front_muzzle(v)
		Flamer.effect(v, position, rotation, Vector3(unpack(event.endpoint)), event.hit)
		return
	end

	local is_left = event.weapon == "left_lasgun"
	local shots = {}
	local sound_pos
	for index = 1, 3 do
		local ep = event.endpoints[index]
		local position, rotation = vehicle.side_muzzle(v, is_left, index)
		shots[index] = {
			position = position,
			rotation = rotation,
			endpoint = Vector3(unpack(ep)),
		}
		if index == 2 then
			sound_pos = position
		end
	end
	LasgunArray.effect(v, shots, sound_pos)
end

Weapons.fire = function (vehicle, v, action, time, attacker)
	if action == "main" then
		if time < v.next_shot then
			return
		end
		vehicle.pose(v)
		local position, rotation = vehicle.muzzle(v)
		local endpoint, hit = Laser.trace(v, position, rotation, Settings.shot_range, Settings.main_beam_radius)
		v.rounds = v.rounds - 1
		local delay = v.rounds == 0 and Settings.reload_time or Settings.shot_interval
		v.next_shot = time + delay
		if hit then
			Laser.damage(v, v.weapon_profiles.main, hit, rotation, attacker)
		end
		return { weapon = "main", endpoint = { endpoint.x, endpoint.y, endpoint.z }, hit = hit ~= nil }
	end

	if action == "front" then
		if time < v.next_front_shot then
			return
		end
		vehicle.pose(v)
		local position, rotation = vehicle.front_muzzle(v)
		local endpoint, distance, hit_normal = Flamer.trace(v, position, rotation, Settings.front_range)
		v.front_rounds = v.front_rounds - 1
		local delay = v.front_rounds == 0 and Settings.front_reload_time or Settings.front_shot_interval
		v.next_front_shot = time + delay
		Flamer.damage(v, v.weapon_profiles.front, position, rotation, distance, Settings.front_cone_radius, attacker)
		return { weapon = "front", endpoint = { endpoint.x, endpoint.y, endpoint.z }, hit = hit_normal ~= nil }
	end

	local is_left = action == "left_lasgun"
	local can_fire_field = is_left and "left_lasgun_can_fire" or "right_lasgun_can_fire"
	if v[can_fire_field] == false then
		return
	end
	local ready_field = is_left and "next_left_lasgun_shot" or "next_right_lasgun_shot"
	local rounds_field = is_left and "left_lasgun_rounds" or "right_lasgun_rounds"
	if time < v[ready_field] then
		return
	end
	vehicle.pose(v)
	local endpoints = {}
	for index = 1, 3 do
		local position, rotation = vehicle.side_muzzle(v, is_left, index)
		local endpoint, hit = LasgunArray.trace(v, position, rotation, Settings.side_range, Settings.side_beam_radius)
		if hit then
			LasgunArray.damage(v.weapon_profiles.side, hit, rotation, attacker)
		end
		endpoints[index] = { endpoint.x, endpoint.y, endpoint.z }
	end
	v[rounds_field] = math.max(0, v[rounds_field] - 3)
	local delay = v[rounds_field] == 0 and Settings.side_reload_time or Settings.side_shot_interval
	v[ready_field] = time + delay
	return { weapon = action, endpoints = endpoints }
end

Weapons.tick_fx = function (vehicle, v, dt)
	Flamer.update(v, dt, vehicle.front_muzzle)
end

Weapons.cleanup = function (v)
	Flamer.cleanup(v)
end

return Weapons
