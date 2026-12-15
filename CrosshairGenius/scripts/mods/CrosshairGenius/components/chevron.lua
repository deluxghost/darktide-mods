local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local direction_options = {
	{
		id = "up",
		display_name = mod:localize("crosshair_genius_direction_up"),
	},
	{
		id = "down",
		display_name = mod:localize("crosshair_genius_direction_down"),
	},
}

local component = {
	id = "chevron",
	display_name = mod:localize("crosshair_genius_component_chevron"),
	packages = {
		"packages/ui/views/mission_board_view/mission_board_view",
	},
	property_definitions = {
		{
			id = "direction",
			display_name = mod:localize("crosshair_genius_property_direction"),
			type = "option",
			options = direction_options,
			default_value = "up",
		},
	},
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

local function update_border(style, offset_y, pivot_y, angle)
	style.offset[2] = offset_y
	style.pivot[2] = pivot_y
	style.angle = angle
end

component.update = function (instance, widget, properties)
	local style = widget.style
	local style_ids = instance.style_ids
	local is_down = properties and properties.direction == "down"
	local sign = is_down and -1 or 1
	local outer_pivot_y = is_down and 11 or 0
	local inner_pivot_y = is_down and 7 or 0

	update_border(style[style_ids.border_left_outer], 5 * sign, outer_pivot_y, -math.pi / 4 * sign)
	update_border(style[style_ids.border_left_inner], 8 * sign, inner_pivot_y, -math.pi / 4 * sign)
	update_border(style[style_ids.border_right_outer], 5 * sign, outer_pivot_y, math.pi / 4 * sign)
	update_border(style[style_ids.border_right_inner], 8 * sign, inner_pivot_y, math.pi / 4 * sign)

	local center_style = style[style_ids.center]

	center_style.offset[2] = 5 * sign
	center_style.angle = math.pi / 2 * sign
end

return component
