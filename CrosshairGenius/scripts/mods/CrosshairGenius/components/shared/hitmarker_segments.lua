local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local HitmarkerSegments = {}
local segment_order = {
	"top_left",
	"top_right",
	"bottom_left",
	"bottom_right",
}
local pass_template = {
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "top_left",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = math.rad(-45),
			offset = { 0, 0, 1 },
			pivot = { 0, 0 },
			size = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "top_right",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = math.rad(225),
			offset = { 0, 0, 1 },
			pivot = { 0, 0 },
			size = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "bottom_left",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = math.rad(45),
			offset = { 0, 0, 1 },
			pivot = { 0, 0 },
			size = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "bottom_right",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = math.rad(-225),
			offset = { 0, 0, 1 },
			pivot = { 0, 0 },
			size = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
}

local function number_property(id, display_name, default_value, range, step_size_value, decimals_number)
	return {
		id = id,
		display_name = display_name,
		type = "number",
		default_value = default_value,
		range = range,
		step_size_value = step_size_value,
		decimals_number = decimals_number,
	}
end

local function property_definitions(settings)
	return {
		number_property(
			"element_length",
			mod:localize("crosshair_genius_property_element_length"),
			settings.element_length,
			{ 1, 48 },
			1,
			0
		),
		number_property(
			"element_width",
			mod:localize("crosshair_genius_property_element_width"),
			settings.element_width,
			{ 1, 12 },
			1,
			0
		),
		number_property(
			"center_distance",
			mod:localize("crosshair_genius_property_center_distance"),
			settings.center_distance,
			{ 0, 48 },
			0.5,
			1
		),
	}
end

local function configure_passes(passes, settings)
	for i = 1, #passes do
		local pass = passes[i]

		pass.value = settings.material
		pass.style.size[1] = settings.element_length
		pass.style.size[2] = settings.element_width
		pass.style.pivot[1] = settings.element_length * 0.5
		pass.style.pivot[2] = settings.element_width * 0.5
	end
end

HitmarkerSegments.set_color = function (instance, widget, color)
	local style_ids = instance.style_ids

	for i = 1, #segment_order do
		set_style_color(widget.style[style_ids[segment_order[i]]].color, color)
	end
end

HitmarkerSegments.update = function (instance, widget, properties)
	local style_ids = instance.style_ids
	local length = properties.element_length
	local width = properties.element_width
	local center_distance = properties.center_distance

	for i = 1, #segment_order do
		local segment = segment_order[i]
		local style = widget.style[style_ids[segment]]
		local left = segment == "top_left" or segment == "bottom_left"
		local top = segment == "top_left" or segment == "top_right"

		style.size[1] = length
		style.size[2] = width
		style.offset[1] = left and -center_distance or center_distance
		style.offset[2] = top and -center_distance or center_distance
		style.pivot[1] = length * 0.5
		style.pivot[2] = width * 0.5
	end
end

HitmarkerSegments.create = function (settings)
	local passes = table.clone(pass_template)

	configure_passes(passes, settings)

	return {
		id = settings.id,
		display_name = settings.display_name,
		packages = settings.packages or {
			"packages/ui/hud/crosshair/crosshair",
		},
		pass_template = passes,
		property_definitions = property_definitions(settings),
		set_color = HitmarkerSegments.set_color,
		update = HitmarkerSegments.update,
	}
end

return HitmarkerSegments
