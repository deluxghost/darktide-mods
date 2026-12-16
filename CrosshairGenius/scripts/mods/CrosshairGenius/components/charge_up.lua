local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local WIDTH = 24
local HEIGHT = 56
-- charge_up and charge_up_mask share the same 48x112 arc geometry with the inner margin baked in,
-- so keep a 1:1 height to avoid misalignment.
local MASK_HEIGHT = HEIGHT

local component = {
	id = "charge_up",
	display_name = mod:localize("crosshair_genius_component_charge_up"),
	packages = {
		"packages/ui/hud/crosshair/crosshair",
	},
	default_base_properties = {
		metric = "charge",
	},
	property_definitions = {
		{
			id = "center_distance",
			display_name = mod:localize("crosshair_genius_property_center_distance"),
			type = "number",
			default_value = 32,
			range = { 0, 160 },
			step_size_value = 1,
			decimals_number = 0,
		},
	},
}
local pass_template = {
	{
		pass_type = "texture_uv",
		value = "content/ui/materials/hud/crosshairs/charge_up",
		style_id = "charge_left",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			uvs = {
				{ 1, 0 },
				{ 0, 1 },
			},
			offset = { -32, 0, 1 },
			size = { WIDTH, HEIGHT },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "texture",
		value = "content/ui/materials/hud/crosshairs/charge_up",
		style_id = "charge_right",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			offset = { 32, 0, 1 },
			size = { WIDTH, HEIGHT },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "texture_uv",
		value = "content/ui/materials/hud/crosshairs/charge_up_mask",
		style_id = "mask_left",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			uvs = {
				{ 1, 0 },
				{ 0, 1 },
			},
			offset = { -32, 0, 2 },
			size = { WIDTH, MASK_HEIGHT },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "texture_uv",
		value = "content/ui/materials/hud/crosshairs/charge_up_mask",
		style_id = "mask_right",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			uvs = {
				{ 0, 0 },
				{ 1, 1 },
			},
			offset = { 32, 0, 2 },
			size = { WIDTH, MASK_HEIGHT },
			color = UIHudSettings.color_tint_main_1,
		},
	},
}

component.pass_template = pass_template

component.set_color = function (instance, widget, color)
	local style = widget.style
	local style_ids = instance.style_ids

	set_style_color(style[style_ids.charge_left].color, color)
	set_style_color(style[style_ids.charge_right].color, color)
	set_style_color(style[style_ids.mask_left].color, color)
	set_style_color(style[style_ids.mask_right].color, color)
end

component.update = function (instance, widget, properties, context)
	local style_ids = instance.style_ids
	local style = widget.style
	local center_distance = properties.center_distance
	local metric = context and context.metric
	local charge_level = 0

	if metric then
		local span = metric.max - metric.min

		if span > 0 then
			charge_level = math.clamp((metric.value - metric.min) / span, 0, 1)
		end
	end

	local charged_height = MASK_HEIGHT * charge_level
	local charged_offset = MASK_HEIGHT * (1 - charge_level) * 0.5
	local charge_left_style = style[style_ids.charge_left]
	local charge_right_style = style[style_ids.charge_right]
	local mask_left_style = style[style_ids.mask_left]
	local mask_right_style = style[style_ids.mask_right]

	charge_left_style.offset[1] = -center_distance
	charge_right_style.offset[1] = center_distance

	mask_left_style.offset[1] = -center_distance
	mask_left_style.offset[2] = charged_offset
	mask_left_style.size[2] = charged_height
	mask_left_style.uvs[1][2] = 1 - charge_level

	mask_right_style.offset[1] = center_distance
	mask_right_style.offset[2] = charged_offset
	mask_right_style.size[2] = charged_height
	mask_right_style.uvs[1][2] = 1 - charge_level
end

return component
