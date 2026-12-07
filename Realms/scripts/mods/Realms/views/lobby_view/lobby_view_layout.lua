local Layout = {
	screen_size = { 1920, 1080 },
	list_grid_size = { 1060, 656 },
	list_footer_height = 20,
	row_size = { 1044, 88 },
	row_spacing = 8,
	header_font_size = 18,
	columns = {
		{ id = "mission", x = 10, width = 606 },
		{ id = "difficulty", x = 628, width = 220 },
		{ id = "password", x = 860, width = 32, icon = true },
		{ id = "players", x = 904, width = 54, icon = true },
		{ id = "region", x = 970, width = 64, icon = true },
	},
	mission_text_width = 520,
	circumstance_capacity = 5,
	tag_capacity = math.floor((580 + 8) / (23 + 8)),
	panel_top = 228,
	room_grid_top = 268,
	detail_content_top = 360,
	detail_tags_content_top = 430,
	detail_more_content_top = 454,
	detail_bottom = 878,
	detail_status_y = 850,
	filter_height = 48,
	filter_label_y = 132,
	filter_button_y = 160,
	filter_bottom = 208,
	option_height = 48,
	filter_names = { "mission", "difficulty", "password", "region" },
	filters = {
		mission = { x = 80, width = 600 },
		difficulty = { x = 696, width = 400 },
		password = { x = 1112, width = 240 },
		region = { x = 1368, width = 320 },
	},
}

Layout.list_footer_y = Layout.room_grid_top + Layout.list_grid_size[2] + 4

Layout.columns_by_id = {}
for _, column in ipairs(Layout.columns) do
	Layout.columns_by_id[column.id] = column
end

return Layout
