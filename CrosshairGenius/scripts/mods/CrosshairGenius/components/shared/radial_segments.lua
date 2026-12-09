local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local RadialSegments = {}
local direction_order = {
	"top",
	"bottom",
	"left",
	"right",
}
local direction_display_names = {
	top = mod:localize("crosshair_genius_property_show_top"),
	bottom = mod:localize("crosshair_genius_property_show_bottom"),
	left = mod:localize("crosshair_genius_property_show_left"),
	right = mod:localize("crosshair_genius_property_show_right"),
}
local pass_template = {
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "top",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = 0,
			offset = { 0, 0, 1 },
			size = { 0, 0 },
			pivot = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "bottom",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = 0,
			offset = { 0, 0, 1 },
			size = { 0, 0 },
			pivot = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "left",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = 0,
			offset = { 0, 0, 1 },
			size = { 0, 0 },
			pivot = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
	{
		pass_type = "rotated_texture",
		value = "",
		style_id = "right",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			angle = 0,
			offset = { 0, 0, 1 },
			size = { 0, 0 },
			pivot = { 0, 0 },
			color = UIHudSettings.color_tint_main_1,
		},
	},
}

RadialSegments.ALL_DIRECTIONS = {
	top = true,
	bottom = true,
	left = true,
	right = true,
}

RadialSegments.HORIZONTAL_ONLY = {
	top = false,
	bottom = false,
	left = true,
	right = true,
}

RadialSegments.CARDINAL_ANGLES = {
	top = math.rad(0),
	bottom = math.rad(180),
	left = math.rad(90),
	right = math.rad(-90),
}

RadialSegments.make_line_layout = function (spread_scale, swap_dimensions)
	return function (properties, context)
		local spread = context and context.spread
		local yaw = spread and spread.yaw or 0
		local pitch = spread and spread.pitch or 0
		local length = properties.element_length
		local minimum_distance = properties.min_spread_distance
		local horizontal_offset = length * 0.5 + math.max(yaw * spread_scale, minimum_distance)
		local vertical_offset = length * 0.5 + math.max(pitch * spread_scale, minimum_distance)

		if swap_dimensions then
			return properties.element_width,
				length,
				horizontal_offset,
				vertical_offset
		end

		return length,
			properties.element_width,
			horizontal_offset,
			vertical_offset
	end
end

local function direction_property(direction, default_value)
	return {
		id = "show_" .. direction,
		display_name = direction_display_names[direction],
		type = "boolean",
		default_value = default_value,
	}
end

local function number_property(id, localization_key, spec, step_size_value, decimals_number)
	return {
		id = id,
		display_name = mod:localize(localization_key),
		type = "number",
		default_value = spec.default,
		range = spec.range,
		step_size_value = step_size_value,
		decimals_number = decimals_number,
	}
end

local function build_standard_properties(spec)
	return {
		number_property("element_length", "crosshair_genius_property_element_length", spec.element_length, 1, 0),
		number_property("element_width", "crosshair_genius_property_element_width", spec.element_width, 1, 0),
		number_property("min_spread_distance", "crosshair_genius_property_min_spread_distance", spec.min_spread_distance, 0.5, 1),
	}
end

local function property_definitions(settings, extra_properties)
	local properties = {}

	for i = 1, #direction_order do
		local direction = direction_order[i]

		properties[#properties + 1] = direction_property(direction, settings.visible_directions[direction])
	end

	for i = 1, #extra_properties do
		properties[#properties + 1] = extra_properties[i]
	end

	return properties
end

local function update_segment(style, visible, width, height, x, y)
	style.visible = visible
	style.size[1] = width
	style.size[2] = height
	style.pivot[1] = width * 0.5
	style.pivot[2] = height * 0.5

	if x ~= nil then
		style.offset[1] = x
	end

	if y ~= nil then
		style.offset[2] = y
	end
end

local function default_properties(extra_properties)
	local properties = {}

	for i = 1, #extra_properties do
		local property = extra_properties[i]

		properties[property.id] = property.default_value
	end

	return properties
end

local function configure_passes(passes, settings, extra_properties)
	local properties = default_properties(extra_properties)
	local context = {
		spread = {
			yaw = 0,
			pitch = 0,
		},
	}
	local width, height = settings.calculate_layout(properties, context)

	for i = 1, #direction_order do
		local direction = direction_order[i]
		local pass = passes[i]

		pass.value = settings.material
		pass.style.angle = settings.angles[direction]
		pass.style.size[1] = width
		pass.style.size[2] = height
		pass.style.pivot[1] = width * 0.5
		pass.style.pivot[2] = height * 0.5
	end
end

RadialSegments.set_color = function (instance, widget, color)
	local style = widget.style
	local style_ids = instance.style_ids

	for i = 1, #direction_order do
		set_style_color(style[style_ids[direction_order[i]]].color, color)
	end
end

RadialSegments.create = function (settings)
	local passes = table.clone(pass_template)
	local extra_properties = settings.property_definitions or build_standard_properties(settings.standard_properties)

	configure_passes(passes, settings, extra_properties)

	return {
		id = settings.id,
		display_name = settings.display_name,
		packages = settings.packages or {
			"packages/ui/hud/crosshair/crosshair",
		},
		pass_template = passes,
		property_definitions = property_definitions(settings, extra_properties),
		set_color = RadialSegments.set_color,
		update = function (instance, widget, properties, context)
			local style_ids = instance.style_ids
			local style = widget.style
			local width, height, horizontal_offset, vertical_offset = settings.calculate_layout(properties, context)

			update_segment(style[style_ids.top], properties.show_top, width, height, 0, -vertical_offset)
			update_segment(style[style_ids.bottom], properties.show_bottom, width, height, 0, vertical_offset)
			update_segment(style[style_ids.left], properties.show_left, width, height, -horizontal_offset, 0)
			update_segment(style[style_ids.right], properties.show_right, width, height, horizontal_offset, 0)
		end,
	}
end

return RadialSegments
