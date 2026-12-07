local mod = get_mod("Mechanization")
local Lighting = mod.load_module("vehicles/lighting")

-- Character and crush tests use the full body outline; terrain can pass under the nose and tail.
local character_hull = {
	{ center = { 0, -0.67, 0.97 }, half = { 1.50, 3.27, 0.89 } },
	{ center = { 0, 0.38, 1.95 }, half = { 1.18, 1.86, 0.61 } },
}
local hull = {
	{ center = { 0, -1.20, 0.97 }, half = { 1.50, 2.16, 0.89 } },
	{ center = { 0, 1.625, 1.505 }, half = { 1.50, 0.985, 0.355 } },
	{ center = { 0, -3.495, 1.23 }, half = { 1.50, 0.455, 0.63 } },
	{ center = { 0, 0.38, 1.95 }, half = { 1.18, 1.86, 0.61 } },
}

local skull = "content/environment/artsets/imperial/global/props/details/cogskull_01/cogskull_01"

return {
	source_unit = "content/environment/artsets/imperial/ice_zone/props/machinery/dozer/dozer_01",
	unit = "mechanization/derived/dozer_01",
	-- Chassis measurements use gameplay +Y forward; the source nose faces -Y.
	bounds_center = { 0, -0.671, 1.32 },
	bounds_half = { 1.507, 3.277, 1.24 },
	-- Visual bounds include the arm at rest, not its sweep.
	visual_bounds_center = { 0, -0.671, 2.790 },
	visual_bounds_half = { 1.507, 3.277, 2.888 },
	attachments = {
		{ node = "ap_01", sourcePath = skull, scale = { 1.5, 1.5, 1.5 } },
		{ node = "ap_02", sourcePath = skull, scale = { 1.5, 1.5, 1.5 } },
		{ node = "ap_03", sourcePath = "content/environment/artsets/imperial/ice_zone/props/machinery/dozer/dozer_02", spawnPath = "mechanization/derived/dozer_02", scale = { 1, 1, 1 } },
		{ node = "ap_04", sourcePath = skull, scale = { 1, 1, 1 } },
	},
	lighting = {
		{
			profile = { color = { 1, 0.84, 0.66 }, intensity = 600, range = 18, inner_angle = math.rad(15), outer_angle = math.rad(32) },
			offsets = { { -0.533691, 1.44, 1.814941 } },
		},
		{ profile = Lighting.wide_main, offsets = { { 0, 1.63, 1.94 } } },
		main_lens = { slot = "mechanization_lens_main", color = { 1, 0.84, 0.66 }, intensity = 100 },
		side_lens = { slot = "mechanization_lens_side", color = { 1, 0.84, 0.66 }, intensity = 80 },
	},
	exhausts = {
		-- Outlet is 0.30 m beyond the pipe rim along its outward axis.
		{ node = 1, offset = { -1.187679, -4.009165, 2.044208 }, direction = { -0.48793, -0.87285, 0.00726 } },
	},
	-- The hulls exclude the antenna and arm.
	collision_shapes = hull,
	character_collision_shapes = character_hull,
	terrain_contact_tolerance = 0.14,
	vertical_contact_tolerance = 0.10,
	hull_clearance = 0.46,
	track_half_gauge = 1.084,
	track_half_width = 0.28,
	-- Bottom tread patches in gameplay axes, between the rear curve and blade.
	track_contact_y = { -2.27, -0.32 },
	track_contact_half_length = 0.975,
	track_contact_bottom = -0.095,
	track_pivot = { 0, -1.295, 0 },
	-- Lower tread return arcs in gameplay axes. Endpoints run in increasing Y to keep normals up.
	track_leading_segments = {
		{ -3.58, 0.22, -3.245, -0.095 },
		{ 0.655, -0.095, 0.995, 0.21 },
		{ 0.995, 0.21, 1.073, 0.56 },
	},
	forward_speed = 4,
	reverse_speed = 2.5,
	engine_audio = {
		event = "wwise/events/world/play_tank_mission_engine_loop",
		response = 5,
		max_payload_speed = 0.90,
		throttle_load = 0.18,
		idle_dry = 0.82,
		loaded_dry = 0.92,
	},
	arm_motion = {
		yaw_speed = 1.25,
		shoulder_speed = 1.0,
		elbow_speed = 0.85,
		wrist_speed = 1.2,
		extension_speed = 0.325,
		response = 4.5,
	},
	arm_audio = {
		move_start = "wwise/events/world/play_door_sliding_big_start",
		move_stop = "wwise/events/world/play_door_sliding_big_stop",
		clamp_start = "wwise/events/world/play_door_sliding_metal_small_02_close_start",
		clamp_hit = "wwise/events/world/play_int_door_airlock_sliding_hit",
		impact_event = "wwise/events/world/play_em_construction_hammer_hit",
		start_travel = 0.03,
		stop_speed = 0.10,
		stop_delay = 0.12,
		move_dry = 1.0,
	},
	acceleration = 2.2,
	braking_deceleration = 6,
	turn_speed = math.rad(34),
	turn_acceleration = math.rad(95),
	turn_deceleration = math.rad(160),
	gravity = 20,
	max_slope = math.rad(38),
	max_step_height = 1.20,
	suspension_travel = 0.30,
	suspension_response = 5,
	suspension_speed = math.rad(36),
}
