local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local component = {
	id = "chevron",
	display_name = mod:localize("crosshair_genius_component_chevron"),
	packages = {
		"packages/ui/views/mission_board_view/mission_board_view",
	},
	property_definitions = {},
}
local pass_template = {
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/dividers/divider_line_01",
		style_id = "border_left_outer",
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { 0, 5, 10 },
			size = { 2, 11 },
			pivot = { 1, 0 },
			angle = -math.pi / 4,
			color = Color.citadel_nuln_oil(216, true),
		},
	},
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/dividers/divider_line_01",
		style_id = "border_left_inner",
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { 0, 8, 10 },
			size = { 2, 7 },
			pivot = { 1, 0 },
			angle = -math.pi / 4,
			color = Color.citadel_nuln_oil(216, true),
		},
	},
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/dividers/divider_line_01",
		style_id = "border_right_outer",
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { 0, 5, 10 },
			size = { 2, 11 },
			pivot = { 1, 0 },
			angle = math.pi / 4,
			color = Color.citadel_nuln_oil(216, true),
		},
	},
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/dividers/divider_line_01",
		style_id = "border_right_inner",
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { 0, 8, 10 },
			size = { 2, 7 },
			pivot = { 1, 0 },
			angle = math.pi / 4,
			color = Color.citadel_nuln_oil(216, true),
		},
	},
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/buttons/arrow_01",
		style_id = "center",
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			offset = { 0, 5, 1 },
			size = { 14, 14 },
			pivot = { 7, 7 },
			angle = math.pi / 2,
			color = UIHudSettings.color_tint_main_1,
		},
	},
}

component.pass_template = pass_template

component.set_color = function (instance, widget, color)
	set_style_color(widget.style[instance.style_ids.center].color, color)
end

return component
