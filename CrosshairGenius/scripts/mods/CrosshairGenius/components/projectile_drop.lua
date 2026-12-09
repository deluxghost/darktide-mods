local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local SIDE_WIDTH = 16
local SIDE_HEIGHT = 4
local HALF_SIDE_WIDTH = SIDE_WIDTH * 0.5
local SPREAD_DISTANCE = 10

local component = {
	id = "projectile_drop",
	display_name = mod:localize("crosshair_genius_component_projectile_drop"),
	packages = {
		"packages/ui/hud/crosshair/crosshair",
	},
	property_definitions = {
		{
			id = "show_center",
			display_name = mod:localize("crosshair_genius_property_show_center"),
			type = "boolean",
			default_value = true,
		},
		{
			id = "show_left",
			display_name = mod:localize("crosshair_genius_property_show_left"),
			type = "boolean",
			default_value = true,
		},
		{
			id = "show_right",
			display_name = mod:localize("crosshair_genius_property_show_right"),
			type = "boolean",
			default_value = true,
		},
		{
			id = "min_spread_distance",
			display_name = mod:localize("crosshair_genius_property_min_spread_distance"),
			type = "number",
			default_value = 7,
			range = { 0, 48 },
			step_size_value = 0.5,
			decimals_number = 1,
		},
	},
}
local pass_template = {
	{
		pass_type = "texture",
		value = "content/ui/materials/hud/crosshairs/projectile_drop_center",
		style_id = "center",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "top",
			offset = { 0, 0, 0 },
			size = { 30, 44 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/hud/crosshairs/default_spread",
		style_id = "left",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			angle = math.rad(-45),
			uvs = {
				{ 1, 0 },
				{ 0, 1 },
			},
			offset = { 0, 0, 1 },
			size = { SIDE_WIDTH, SIDE_HEIGHT },
			pivot = { HALF_SIDE_WIDTH, SIDE_HEIGHT * 0.5 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "content/ui/materials/hud/crosshairs/default_spread",
		style_id = "right",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "center",
			angle = math.rad(45),
			offset = { 0, 0, 1 },
			size = { SIDE_WIDTH, SIDE_HEIGHT },
			pivot = { HALF_SIDE_WIDTH, SIDE_HEIGHT * 0.5 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
}

component.pass_template = pass_template

component.set_color = function (instance, widget, color)
	local style = widget.style
	local style_ids = instance.style_ids

	set_style_color(style[style_ids.center].color, color)
	set_style_color(style[style_ids.left].color, color)
	set_style_color(style[style_ids.right].color, color)
end

component.update = function (instance, widget, properties, context)
	local style_ids = instance.style_ids
	local style = widget.style
	local center_style = style[style_ids.center]
	local left_style = style[style_ids.left]
	local right_style = style[style_ids.right]

	center_style.visible = properties.show_center
	left_style.visible = properties.show_left
	right_style.visible = properties.show_right

	local spread = context and context.spread
	local yaw = spread and spread.yaw or 0
	local spread_distance = yaw * SPREAD_DISTANCE
	local offset = HALF_SIDE_WIDTH + math.max(spread_distance, properties.min_spread_distance)

	left_style.offset[1] = -offset
	left_style.offset[2] = 0
	right_style.offset[1] = offset
	right_style.offset[2] = 0
end

return component
