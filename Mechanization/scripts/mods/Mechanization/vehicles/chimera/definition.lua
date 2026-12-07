local mod = get_mod("Mechanization")
local Allowlists = mod.load_module("runtime/package_allowlists")
local Interpolation = mod.load_module("network/interpolation")
local Settings = mod.load_module("vehicles/chimera/settings")
local Controller = mod.load_module("vehicles/chimera/controller")
local Weapons = mod.load_module("vehicles/chimera/weapons")

local Chimera = {
	id = "chimera",
	name = "vehicle_chimera",
	packages = {
		assert(Allowlists.chimera, "Missing Chimera package allowlist"),
		assert(Allowlists.camera_demolisher, "Missing Chimera audio allowlist"),
		assert(Allowlists.barber_both, "Missing Chimera exhaust allowlist"),
		"content/levels/ui/mission_intro/mission_intro",
		"content/fx/particles/weapons/rifles/lasgun/lasgun_beam_krieg_charged",
		"content/fx/particles/weapons/rifles/lasgun/lasgun_beam_krieg_linger_bfg",
		"content/fx/particles/weapons/rifles/lasgun/lasgun_bfg_muzzle",
		"content/fx/particles/impacts/weapons/lasgun/lasgun_impact_surface_bfg_player",
		"content/fx/particles/weapons/rifles/player_flamer/flamer_code_control_3p",
		"content/fx/particles/weapons/rifles/zealot_flamer/zealot_flamer_impact_delay",
		"wwise/events/weapon/play_flamethrower_fire_loop_3d",
		"wwise/events/weapon/stop_flamethrower_fire_loop_3d",
		"content/fx/particles/weapons/rifles/lasgun/lasgun_muzzle",
		"content/fx/particles/weapons/rifles/lasgun/lasgun_beam",
		"wwise/events/weapon/play_weapon_lasgun_p1_m1",
	},
	derived = { recipe = "chimera", source = Settings.source_unit, unit = Settings.unit },
	configure = Weapons.configure,
	settings = Settings,
	controller = Controller,
	crosshairs = {
		unarmed = { crosshair_type = "cross", spread_scalar = 0 },
		main = { crosshair_type = "cross", spread_scalar = 0 },
		front = { crosshair_type = "cross", spread_scalar = 0 },
		left_lasgun = { crosshair_type = "cross", spread_scalar = 0 },
		right_lasgun = { crosshair_type = "cross", spread_scalar = 0 },
	},
	controls = {
		throttle = { "move_forward", "move_backward" },
		steer = { "move_right", "move_left" },
	},
	camera = {
		distance = 11.5,
		offset = 0,
		height = 5.2,
		min_pitch = math.rad(-30),
		max_pitch = math.rad(45),
		vertical_fov = math.rad(60),
	},
	contacts = {
		damage = 1400,
		tick_interval = 0.35,
		stagger_power = 600,
	},
	-- Seat 1: driver (inherits unoccupied weapons). Seat 2: turret multi-laser.
	-- Seat 3: left 3-lasgun array. Seat 4: right 3-lasgun array. Seats 5-6: passengers.
	seats = {
		{ position = { 0, 0, 1 }, yaw = 0, visible = false, protected = true, movement = true, actions = { "main", "front", "left_lasgun", "right_lasgun" } },
		{ position = { 0, 0, 1 }, yaw = 0, visible = false, protected = true, movement = false, actions = { "main" } },
		{ position = { 0, 0, 1 }, yaw = 0, visible = false, protected = true, movement = false, actions = { "left_lasgun" } },
		{ position = { 0, 0, 1 }, yaw = 0, visible = false, protected = true, movement = false, actions = { "right_lasgun" } },
		{ position = { 0, 0, 1 }, yaw = 0, visible = false, protected = true, movement = false, allow_ogryn = true, actions = {} },
		{ position = { 0, 0, 1 }, yaw = 0, visible = false, protected = true, movement = false, allow_ogryn = true, actions = {} },
	},
	actions = {
		main = "action_one_hold",
		front = "action_two_hold",
		left_lasgun = "weapon_extra_hold",
		right_lasgun = "weapon_extra_hold",
	},
}

local STATE_FIELDS = {
	"turret_yaw", "pitch", "front_yaw", "front_pitch",
	"speed", "turn", "left_speed", "right_speed",
	"rounds", "front_rounds", "left_lasgun_rounds", "right_lasgun_rounds",
	"main_wait", "front_wait", "left_lasgun_wait", "right_lasgun_wait",
}
local LERP_FIELDS = {
	"pitch", "front_yaw", "front_pitch",
	"speed", "turn", "left_speed", "right_speed",
}
local WEAPON_ACTIONS = { "main", "front", "left_lasgun", "right_lasgun" }
local VALID_WEAPONS = { main = true, front = true, left_lasgun = true, right_lasgun = true }

Chimera.snapshot = function (v, time)
	local normal = v.normal:unbox()
	return {
		normal = { normal.x, normal.y, normal.z },
		turret_yaw = v.turret_yaw,
		pitch = v.pitch,
		front_yaw = v.front_yaw,
		front_pitch = v.front_pitch,
		left_lasgun_yaws = { unpack(v.left_lasgun_yaws) },
		left_lasgun_pitches = { unpack(v.left_lasgun_pitches) },
		right_lasgun_yaws = { unpack(v.right_lasgun_yaws) },
		right_lasgun_pitches = { unpack(v.right_lasgun_pitches) },
		speed = v.speed,
		turn = v.turn,
		left_speed = v.left_speed,
		right_speed = v.right_speed,
		rounds = v.rounds,
		front_rounds = v.front_rounds,
		left_lasgun_rounds = v.left_lasgun_rounds,
		right_lasgun_rounds = v.right_lasgun_rounds,
		main_wait = math.max(0, v.next_shot - time),
		front_wait = math.max(0, v.next_front_shot - time),
		left_lasgun_wait = math.max(0, v.next_left_lasgun_shot - time),
		right_lasgun_wait = math.max(0, v.next_right_lasgun_shot - time),
	}
end

Chimera.validate_state = function (state, finite)
	assert(type(state) == "table" and type(state.normal) == "table" and #state.normal == 3, "Invalid Chimera state")
	for index = 1, 3 do
		assert(finite(state.normal[index]), "Invalid Chimera ground normal")
	end
	for _, field in ipairs(STATE_FIELDS) do
		assert(finite(state[field]), "Invalid Chimera state field: " .. field)
	end
	for _, array_field in ipairs({ "left_lasgun_yaws", "left_lasgun_pitches", "right_lasgun_yaws", "right_lasgun_pitches" }) do
		assert(type(state[array_field]) == "table" and #state[array_field] == 3, "Invalid Chimera side array: " .. array_field)
		for index = 1, 3 do
			assert(finite(state[array_field][index]), "Invalid Chimera side angle")
		end
	end
end

Chimera.apply_state = function (v, state, time)
	v.rounds = state.rounds
	v.front_rounds = state.front_rounds
	v.left_lasgun_rounds = state.left_lasgun_rounds
	v.right_lasgun_rounds = state.right_lasgun_rounds
	v.next_shot = time + state.main_wait
	v.next_front_shot = time + state.front_wait
	v.next_left_lasgun_shot = time + state.left_lasgun_wait
	v.next_right_lasgun_shot = time + state.right_lasgun_wait
end

Chimera.interpolate = function (v, from, to, fraction)
	v.normal:store(Interpolation.normal(from.normal, to.normal, fraction))
	v.turret_yaw = Interpolation.angle(from.turret_yaw, to.turret_yaw, fraction)
	for _, field in ipairs(LERP_FIELDS) do
		v[field] = math.lerp(from[field], to[field], fraction)
	end
	for index = 1, 3 do
		v.left_lasgun_yaws[index] = math.lerp(from.left_lasgun_yaws[index], to.left_lasgun_yaws[index], fraction)
		v.left_lasgun_pitches[index] = math.lerp(from.left_lasgun_pitches[index], to.left_lasgun_pitches[index], fraction)
		v.right_lasgun_yaws[index] = math.lerp(from.right_lasgun_yaws[index], to.right_lasgun_yaws[index], fraction)
		v.right_lasgun_pitches[index] = math.lerp(from.right_lasgun_pitches[index], to.right_lasgun_pitches[index], fraction)
	end
end

Chimera.update = function (v, time, emit)
	Weapons.update(v, time)
	for _, action in ipairs(WEAPON_ACTIONS) do
		local control = v.input.actions[action]
		if control and control.pressed then
			local event = Weapons.fire(Controller, v, action, time, control.unit)
			if event then
				Weapons.effect(Controller, v, event)
				emit(v, event)
			end
		end
	end
end

Chimera.receive_event = function (v, event, finite)
	assert(type(event) == "table" and VALID_WEAPONS[event.weapon], "Invalid Chimera weapon")
	if event.weapon == "main" or event.weapon == "front" then
		assert(type(event.hit) == "boolean" and type(event.endpoint) == "table" and #event.endpoint == 3, "Invalid Chimera impact")
		for index = 1, 3 do
			assert(finite(event.endpoint[index]), "Invalid Chimera impact coordinate")
		end
	else
		assert(type(event.endpoints) == "table" and #event.endpoints == 3, "Invalid Chimera lasgun array endpoints")
		for index = 1, 3 do
			local ep = event.endpoints[index]
			assert(type(ep) == "table" and #ep == 3, "Invalid Chimera lasgun endpoint")
			for axis = 1, 3 do
				assert(finite(ep[axis]), "Invalid Chimera lasgun coordinate")
			end
		end
	end
	Weapons.effect(Controller, v, event)
end

local function weapon_status (v, weapon, time)
	local remaining = math.max(0, v[weapon.ready_at] - time)
	local rounds = v[weapon.rounds]
	local reloading = rounds == 0 and remaining > 0
	local state = mod:localize("hud_ready")
	if remaining > 0 then
		state = mod:localize(reloading and "hud_reload" or "hud_cooldown", remaining)
	end
	local label_name = mod:localize(weapon.label)
	return {
		action = weapon.action,
		label = string.format("%s %d/%d", label_name, rounds, weapon.capacity),
		label_reference = string.format("%s %d/%d", label_name, weapon.capacity, weapon.capacity),
		text = state,
		text_reference = mod:localize("hud_reload", weapon.reload),
		progress = math.clamp(1 - remaining / (reloading and weapon.reload or weapon.interval), 0, 1),
	}
end

local STATUS_WEAPONS = {
	{
		action = "main",
		label = "hud_lascannon",
		rounds = "rounds",
		ready_at = "next_shot",
		capacity = Settings.magazine_size,
		reload = Settings.reload_time,
		interval = Settings.shot_interval,
	},
	{
		action = "front",
		label = "hud_flamer",
		rounds = "front_rounds",
		ready_at = "next_front_shot",
		capacity = Settings.front_magazine_size,
		reload = Settings.front_reload_time,
		interval = Settings.front_shot_interval,
	},
	{
		action = "left_lasgun",
		label = "hud_left_lasgun",
		rounds = "left_lasgun_rounds",
		ready_at = "next_left_lasgun_shot",
		capacity = Settings.side_magazine_size,
		reload = Settings.side_reload_time,
		interval = Settings.side_shot_interval,
	},
	{
		action = "right_lasgun",
		label = "hud_right_lasgun",
		rounds = "right_lasgun_rounds",
		ready_at = "next_right_lasgun_shot",
		capacity = Settings.side_magazine_size,
		reload = Settings.side_reload_time,
		interval = Settings.side_shot_interval,
	},
}

Chimera.summary = function (v)
	local max_speed = math.max(Settings.forward_speed, Settings.reverse_speed)
	return string.format("%.1f km/h", math.abs(v.speed) * 3.6), string.format("%.1f km/h", max_speed * 3.6)
end

Chimera.status = function (v, time)
	local rows = {}
	for index, weapon in ipairs(STATUS_WEAPONS) do
		rows[index] = weapon_status(v, weapon, time)
	end
	return rows
end

return Chimera
