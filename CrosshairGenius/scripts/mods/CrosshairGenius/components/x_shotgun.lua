local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local RadialSegments = mod.load_module("components/shared/radial_segments")

local MATERIAL = "content/ui/materials/hud/crosshairs/shotgun_spread_2"
local calculate_layout = RadialSegments.make_line_layout(10, true)
local INV_SQRT2 = math.sqrt(0.5)
local DEFAULT_LENGTH = 8
local DEFAULT_WIDTH = 24
local DEFAULT_MIN_SPREAD = 12

local segment_specs = {
	{
		id = "top_left",
		angle = math.rad(45),
		display_name_key = "crosshair_genius_property_show_top_left",
		sign_x = -1,
		sign_y = -1,
	},
	{
		id = "top_right",
		angle = math.rad(-45),
		display_name_key = "crosshair_genius_property_show_top_right",
		sign_x = 1,
		sign_y = -1,
	},
	{
		id = "bottom_left",
		angle = math.rad(135),
		display_name_key = "crosshair_genius_property_show_bottom_left",
		sign_x = -1,
		sign_y = 1,
	},
	{
		id = "bottom_right",
		angle = math.rad(-135),
		display_name_key = "crosshair_genius_property_show_bottom_right",
		sign_x = 1,
		sign_y = 1,
	},
}

local pass_template = {}
local property_definitions = {}

for i = 1, #segment_specs do
	local spec = segment_specs[i]

	pass_template[i] = {
		pass_type = "rotated_texture",
		value = MATERIAL,
		style_id = spec.id,
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = spec.angle,
			offset = { 0, 0, 1 },
			size = { DEFAULT_WIDTH, DEFAULT_LENGTH },
			pivot = { DEFAULT_WIDTH * 0.5, DEFAULT_LENGTH * 0.5 },
			color = UIHudSettings.color_tint_main_1,
		},
	}

	property_definitions[i] = {
		id = "show_" .. spec.id,
		display_name = mod:localize(spec.display_name_key),
		type = "boolean",
		default_value = true,
	}
end

property_definitions[#property_definitions + 1] = {
	id = "element_length",
	display_name = mod:localize("crosshair_genius_property_element_length"),
	type = "number",
	default_value = DEFAULT_LENGTH,
	range = { 1, 32 },
	step_size_value = 1,
	decimals_number = 0,
}
property_definitions[#property_definitions + 1] = {
	id = "element_width",
	display_name = mod:localize("crosshair_genius_property_element_width"),
	type = "number",
	default_value = DEFAULT_WIDTH,
	range = { 1, 64 },
	step_size_value = 1,
	decimals_number = 0,
}
property_definitions[#property_definitions + 1] = {
	id = "min_spread_distance",
	display_name = mod:localize("crosshair_genius_property_min_spread_distance"),
	type = "number",
	default_value = DEFAULT_MIN_SPREAD,
	range = { 0, 64 },
	step_size_value = 0.5,
	decimals_number = 1,
}

local component = {
	id = "x_shotgun",
	display_name = mod:localize("crosshair_genius_component_x_shotgun"),
	packages = {
		"packages/ui/hud/crosshair/crosshair",
	},
	pass_template = pass_template,
	property_definitions = property_definitions,
}

component.set_color = function (instance, widget, color)
	local style = widget.style
	local style_ids = instance.style_ids

	for i = 1, #segment_specs do
		set_style_color(style[style_ids[segment_specs[i].id]].color, color)
	end
end

component.update = function (instance, widget, properties, context)
	local style = widget.style
	local style_ids = instance.style_ids
	local width, height, horizontal_offset, vertical_offset = calculate_layout(properties, context)
	local x = horizontal_offset * INV_SQRT2
	local y = vertical_offset * INV_SQRT2

	for i = 1, #segment_specs do
		local spec = segment_specs[i]
		local segment_style = style[style_ids[spec.id]]

		segment_style.visible = properties["show_" .. spec.id]
		segment_style.size[1] = width
		segment_style.size[2] = height
		segment_style.pivot[1] = width * 0.5
		segment_style.pivot[2] = height * 0.5
		segment_style.offset[1] = x * spec.sign_x
		segment_style.offset[2] = y * spec.sign_y
	end
end

return component
