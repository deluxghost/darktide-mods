local mod = get_mod("Mechanization")
local Allowlists = mod.load_module("runtime/package_allowlists")
local Interpolation = mod.load_module("network/interpolation")
local Settings = mod.load_module("vehicles/dozer/settings")
local Arm = mod.load_module("vehicles/dozer/arm")
local Weapons = mod.load_module("vehicles/dozer/weapons")
local Controller = mod.load_module("vehicles/dozer/controller")
local CLAMP_WEAPON = {
	action = "clamp",
	label = "hud_clamp",
	crosshair = { crosshair_type = "cross", spread_scalar = 0 },
}
local Dozer = {
	id = "dozer",
	name = "vehicle_dozer",
	packages = {
		assert(Allowlists.dozer, "Missing Dozer package allowlist"),
		assert(Allowlists.barber_both, "Missing Dozer exhaust package allowlist"),
		assert(Allowlists.vehicle_lens, "Missing vehicle lens material allowlist"),
		-- Tank engine audio only.
		assert(Allowlists.camera_goliath, "Missing tank engine audio allowlist"),
		-- Factory arm movement & clamp audio.
		assert(Allowlists.dozer_arm_audio, "Missing Dozer arm audio allowlist"),
		"content/levels/ui/mission_intro/mission_intro",
	},
	derived = { recipe = "dozer", source = Settings.source_unit, unit = Settings.unit },
	configure = Weapons.configure,
	receive_input = Weapons.receive_input,
	update = Weapons.update,
	settings = Settings,
	controller = Controller,
	crosshairs = {
		unarmed = { crosshair_type = "cross", spread_scalar = 0 },
		[CLAMP_WEAPON.action] = CLAMP_WEAPON.crosshair,
	},
	controls = {
		throttle = { "move_forward", "move_backward" },
		steer = { "move_right", "move_left" },
	},
	camera = {
		distance = 8,
		offset = 0,
		height = 4.2,
		min_pitch = math.rad(-60),
		max_pitch = math.rad(45),
		vertical_fov = math.rad(65),
		ignore_characters = true,
	},
	contacts = {
		damage = 1800,
		tick_interval = 0.4,
		stagger_power = 550, -- Fixed native impact before armor.
	},
	seats = {
		{ position = { 0, 0.35, 1.35 }, yaw = 0, visible = false, protected = true, movement = true, actions = { "clamp" } },
	},
	actions = { clamp = "action_one_hold" },
	edge_actions = { clamp = true },
}

local MOTION_FIELDS = { "speed", "turn", "left_speed", "right_speed" }
local ARM_PARAMETER_COUNT = assert(Arm.parameter_count, "Missing Dozer arm parameter count")

Dozer.snapshot = function (v, time)
	local normal = v.normal:unbox()
	local arm = Controller.arm(v)
	local parameters = arm and { Arm.parameters(arm) } or {}
	if not arm then
		for index = 1, ARM_PARAMETER_COUNT do
			parameters[index] = 0
		end
	end
	return {
		normal = { normal.x, normal.y, normal.z },
		arm = parameters,
		clamp_wait = Weapons.ready_in(v, time),
		speed = v.speed,
		turn = v.turn,
		left_speed = v.left_speed,
		right_speed = v.right_speed,
	}
end

Dozer.validate_state = function (state, finite)
	assert(type(state) == "table" and type(state.normal) == "table" and #state.normal == 3, "Invalid Dozer state")
	for index = 1, 3 do
		assert(finite(state.normal[index]), "Invalid Dozer ground normal")
	end
	assert(state.normal[3] > 0, "Invalid Dozer ground normal")
	local arm = state.arm
	assert(type(arm) == "table" and #arm == ARM_PARAMETER_COUNT and Arm.validate_parameters(unpack(arm, 1, ARM_PARAMETER_COUNT)),
		"Invalid Dozer arm pose")
	for _, field in ipairs(MOTION_FIELDS) do
		assert(finite(state[field]), "Invalid Dozer motion field: " .. field)
	end
	local wait = state.clamp_wait
	assert(wait == nil or finite(wait) and wait >= 0 and wait <= Weapons.attack_interval + 0.001, "Invalid Dozer clamp wait")
end

Dozer.receive_state = function (v, state, time)
	-- Snapshots may omit clamp_wait.
	v.clamp_hud_ready_at = time + (state.clamp_wait or 0)
end

Dozer.interpolate = function (v, from, to, fraction)
	v.normal:store(Interpolation.normal(from.normal, to.normal, fraction))
	for _, field in ipairs(MOTION_FIELDS) do
		v[field] = math.lerp(from[field], to[field], fraction)
	end
	local arm = Controller.arm(v)
	if arm then
		local first, last = from.arm, to.arm
		local parameters = { Interpolation.angle(first[1], last[1], fraction) }
		for index = 2, ARM_PARAMETER_COUNT do
			parameters[index] = math.lerp(first[index], last[index], fraction)
		end
		Arm.set_parameters(arm, unpack(parameters, 1, ARM_PARAMETER_COUNT))
	end
end

Dozer.summary = function (v)
	return string.format("%.1f km/h", math.abs(v.speed) * 3.6), string.format("%.1f km/h", Settings.forward_speed * 3.6)
end

Dozer.status = function (v, time)
	local available = Controller.arm(v) ~= nil
	local ready_at = v.stream and v.clamp_hud_ready_at
	local remaining = ready_at and math.max(0, ready_at - time) or Weapons.ready_in(v, time)
	local state, progress
	if not available then
		state, progress = mod:localize("hud_clamp_unavailable"), 0
	elseif remaining > 0 then
		state = mod:localize("hud_clamp_recovery", math.max(0.1, remaining))
		progress = math.clamp(1 - remaining / Weapons.attack_interval, 0, 1)
	else
		state, progress = mod:localize("hud_ready"), 1
	end
	return { { action = CLAMP_WEAPON.action, label = mod:localize(CLAMP_WEAPON.label), text = state, progress = progress } }
end

return Dozer
