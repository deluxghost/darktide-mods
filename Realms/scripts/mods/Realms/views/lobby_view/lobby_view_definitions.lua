local mod = get_mod("Realms")
local UIWidget = require("scripts/managers/ui/ui_widget")
local Style = mod:io_dofile("Realms/scripts/mods/Realms/views/realms_view_style")
local Layout = mod:io_dofile("Realms/scripts/mods/Realms/views/lobby_view/lobby_view_layout")
local Blueprints =
	mod:io_dofile("Realms/scripts/mods/Realms/views/lobby_view/lobby_view_blueprints")

local scenegraph_definition = {
	screen = { scale = "fit", size = Layout.screen_size, position = { 0, 0, 0 } },
}
local function node (name, x, y, width, height, z)
	scenegraph_definition[name] = {
		parent = "screen",
		horizontal_alignment = "left",
		vertical_alignment = "top",
		size = { width, height },
		position = { x, y, z or 5 },
	}
end
node("title", 80, 56, 1100, 58)
node("manual_button", 1460, 60, 380, 64, 30)
node("list_panel", 80, Layout.panel_top, 1100, 960 - Layout.panel_top, 2)
node("detail_panel", 1220, Layout.panel_top, 620, 960 - Layout.panel_top, 2)
node("list_header", 102, Layout.room_grid_top - 32, 1044, 28)
node("room_grid", 102, Layout.room_grid_top, Layout.list_grid_size[1], Layout.list_grid_size[2])
node("list_footer", 102, Layout.list_footer_y, 1044, Layout.list_footer_height)
node("detail_header", 1242, Layout.panel_top + 16, 580, 108)
node("detail_tags", 1242, Layout.panel_top + 132, 580, 88)
node(
	"detail_grid",
	1242,
	Layout.detail_more_content_top,
	580,
	Layout.detail_bottom - Layout.detail_more_content_top
)
node("join_button", 1370, 890, 320, 48, 30)
node("join_status", 1242, Layout.detail_status_y, 580, 30, 30)
node("search_button", 1704, Layout.filter_button_y, 136, 48, 30)
node("disabled_panel", 102, Layout.room_grid_top, 1044, 132, 40)
node("disabled_text", 126, Layout.room_grid_top + 16, 730, 100, 42)
node("enable_button", 878, Layout.room_grid_top + 38, 240, 56, 45)
node("dropdown", 80, Layout.filter_bottom, 600, 240, 30)
node("tooltip", 0, 0, 460, 100, 80)
for _, name in ipairs(Layout.filter_names) do
	local filter = Layout.filters[name]
	node(name .. "_label", filter.x, Layout.filter_label_y, filter.width, 24)
	node(
		name .. "_button",
		filter.x,
		Layout.filter_button_y,
		filter.width,
		Layout.filter_height,
		30
	)
end

local function button (scenegraph_id, key, size, dropdown)
	local passes = Style.button_pass_template()
	if dropdown then
		passes[#passes + 1] = {
			pass_type = "texture",
			value = "content/ui/materials/buttons/dropdown_fill",
			style = {
				offset = { size[1] - 48, 14, 3 },
				size = { 38, 20 },
				color = Color.black(255, true),
			},
		}
		passes[#passes + 1] = {
			pass_type = "texture",
			value = "content/ui/materials/buttons/dropdown_line",
			style = {
				offset = { size[1] - 48, 14, 4 },
				size = { 38, 20 },
				color = Style.color("control_icon"),
			},
		}
	end
	return UIWidget.create_definition(
		passes,
		scenegraph_id,
		{ original_text = mod:localize(key) },
		size
	)
end
local function label (scenegraph_id, key, size, color)
	local definition = UIWidget.create_definition({
		Blueprints.text_pass(
			"text",
			0,
			0,
			scenegraph_definition[scenegraph_id].size[1],
			scenegraph_definition[scenegraph_id].size[2],
			size,
			color
		),
	}, scenegraph_id)
	definition.content.text = key and mod:localize(key) or ""
	return definition
end

local widget_definitions = {
	background = Style.create_background("screen"),
	list_panel = Style.create_panel("list_panel"),
	detail_panel = Style.create_panel("detail_panel"),
	manual_button = button("manual_button", "lobby_manual_join", { 380, 64 }),
	join_button = button("join_button", "lobby_join", { 320, 48 }),
	search_button = button("search_button", "lobby_search", { 136, 48 }),
	enable_button = button("enable_button", "enable_crossplay", { 240, 56 }),
	disabled_panel = Style.create_panel("disabled_panel"),
	disabled_text = label("disabled_text", "lobby_crossplay_disabled", 20),
	list_footer = label("list_footer", nil, 16, Style.color("status_idle")),
	detail_header = Blueprints.header("detail_header"),
	detail_tags = Blueprints.tags("detail_tags"),
	join_status = UIWidget.create_definition(
		{ Blueprints.text_pass("text", 0, 0, 580, 30, 18, Color.ui_red_medium(255, true)) },
		"join_status",
		{ text = "" }
	),
}
widget_definitions.enable_button.style.text.font_size = 20
widget_definitions.join_button.style.text.font_size = 24
widget_definitions.title = UIWidget.create_definition({
	Blueprints.text_pass("title", 0, 0, 1100, 58, 42),
}, "title", { title = mod:localize("lobby_title") })

local header_passes = {}
for _, column in ipairs(Layout.columns) do
	local pass = Blueprints.text_pass(
		column.id,
		column.x,
		0,
		column.width,
		34,
		Layout.header_font_size,
		Style.color("header_text")
	)
	if column.icon then
		pass.style.text_horizontal_alignment = column.id ~= "password" and "right" or "center"
	end
	header_passes[#header_passes + 1] = pass
end
widget_definitions.list_header = UIWidget.create_definition(header_passes, "list_header")
for _, column in ipairs(Layout.columns) do
	local id = column.id
	widget_definitions.list_header.content[id] = id == "password" and Blueprints.icons.locked
		or id == "players" and Blueprints.icons.players
		or id == "region" and Blueprints.icons.region
		or mod:localize("lobby_" .. id)
end
for _, name in ipairs(Layout.filter_names) do
	widget_definitions[name .. "_label"] = label(
		name .. "_label",
		name == "password" and "join_server_password" or "lobby_" .. name,
		Layout.header_font_size,
		Style.color("header_text")
	)
	local width = Layout.filters[name].width
	widget_definitions[name .. "_button"] =
		button(name .. "_button", "lobby_any", { width, 48 }, true)
	local text_style = widget_definitions[name .. "_button"].style.text
	text_style.text_horizontal_alignment = "left"
	text_style.offset[1] = 16
	text_style.size = { width - 72, 48 }
	text_style.size_addition = { 0, 0 }
end

return {
	scenegraph_definition = scenegraph_definition,
	widget_definitions = widget_definitions,
	blueprints = {
		room = Blueprints.room,
		detail = Blueprints.detail,
		option = Blueprints.option,
		circumstance = Blueprints.circumstance,
		side_mission = Blueprints.side_mission,
	},
}
