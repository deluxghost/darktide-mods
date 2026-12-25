local grid_size = { 544, 645 }
local edge_padding = 6
local window_size = {
	grid_size[1] + edge_padding,
	grid_size[2],
}
local grid_spacing = {
	5,
	5,
}
local grid_settings = {
	scrollbar_width = 7,
	use_terminal_background = true,
	title_height = 0,
	grid_spacing = grid_spacing,
	grid_size = grid_size,
	mask_size = window_size,
	edge_padding = edge_padding,
	hide_dividers = true,
	scroll_start_margin = 10,
}

local havoc_conditions_grid_size = { 330, 262 }
local havoc_conditions_edge_padding = 20
local havoc_conditions_grid_settings = {
	scrollbar_width = 6,
	scrollbar_position = { -3, 0, 13 },
	hide_background = true,
	hide_dividers = true,
	title_height = 0,
	grid_spacing = { 0, 4 },
	grid_size = havoc_conditions_grid_size,
	mask_size = { 396, 254 },
	edge_padding = havoc_conditions_edge_padding,
}

local havoc_rank_badges = {
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_1",
		level = 1,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_2",
		level = 5,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_3",
		level = 10,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_4",
		level = 15,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_5",
		level = 20,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_6",
		level = 25,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_7",
		level = 30,
	},
	{
		texture = "content/ui/textures/frames/havoc_ranks/havoc_rank_8",
		level = 35,
	},
}

local view_settings = {
	havoc_max_level = 40,
	havoc_rank_badges = havoc_rank_badges,
	havoc_badge_size = { 200, 160 },
	sub_title_color = { 255, 0, 198, 255 },
	grid_settings = grid_settings,
	havoc_conditions_grid_settings = havoc_conditions_grid_settings,
	havoc_condition_item_size = { 322, 36 },
	unavailable_rects = {
		normal = { 786, 942, 347, 54 },
		havoc = { 1447, 942, 347, 54 },
		expedition = { 786, 942, 347, 54 },
	},
	difficulty_slider_size = { 350, 64 },
	slider_size = { 530, 60 },
	slider_setting_width = 150,
	dropdown_max_visible_options = 6,
	multi = {
		havoc_circumstances = true,
		exp_env = true,
		exp_heretic = true,
		exp_store = true,
	},
	dropdown_all_ids = {
		"normal_mission",
		"normal_side_mission",
		"normal_circumstance",
		"normal_mission_giver",
		"mortis_island",
		"campaign_name",
		"campaign_mission",
		"havoc_mission",
		"havoc_faction",
		"havoc_mission_giver",
		"havoc_difficulty_circumstance",
		"havoc_theme_circumstance",
		"havoc_circumstances",
		"exp_daytime",
		"exp_env",
		"exp_heretic",
		"exp_store",
	},
	dropdown_related_ids = {
		normal_mission = { "normal_circumstance", "normal_mission_giver" },
		campaign_name = { "campaign_mission" },
		havoc_mission = { "havoc_mission_giver" },
	},
	dropdown_setting_keys = {
		normal_mission = "choose_mission",
		normal_side_mission = "choose_side_mission",
		normal_circumstance = "choose_circumstance",
		normal_mission_giver = "choose_mission_giver",
		mortis_island = "choose_mortis_island",
	},
	dropdown_setting_default = {
		normal_mission = "prologue",
		campaign_name = "player-journey",
		campaign_mission = "player_journey_01",
		havoc_mission = "cm_raid",
		havoc_faction = "mixed",
		havoc_difficulty_circumstance = "mutator_increased_difficulty",
	},
	regen_havoc_settings = {
		{ id = "havoc_mission", data = "mission" },
		{ id = "havoc_faction", data = "faction" },
		{ id = "havoc_circumstances", data = "circumstances" },
		{ id = "havoc_theme_circumstance", data = "theme_circumstance" },
		{ id = "havoc_difficulty_circumstance", data = "difficulty_circumstance" },
	},
	exp_sliders = {
		exp_zones = { 1, 5, 3 },
		exp_pois = { 0, 7, 4 },
		exp_time = { 5, 30, 15 },
		exp_bonus = { 0, 15, 5 },
	},
	exp_toggles = {
		exp_timer = true,
		exp_auspex = true,
		exp_free = false,
		exp_drops = false,
		exp_intense = false,
		exp_final_extract = false,
	},
}
for _, id in ipairs(view_settings.dropdown_all_ids) do
	view_settings.dropdown_setting_keys[id] = view_settings.dropdown_setting_keys[id] or id
	view_settings.dropdown_setting_default[id] = view_settings.dropdown_setting_default[id] or "default"
end

return view_settings
