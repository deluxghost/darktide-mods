local mod = get_mod("CrosshairGenius")
local HitIndicatorPresentation = mod.load_module("render/hit_indicator_presentation")
local hit_indicator_events = HitIndicatorPresentation.events

local ComponentCategories = {}

local hit_type_options = {}

for i = 1, #hit_indicator_events do
	local event = hit_indicator_events[i]

	hit_type_options[i] = {
		id = event.id,
		display_name = mod:localize(event.localization_key),
	}
end

local hit_display_mode_options = {
	{
		id = "any",
		display_name = mod:localize("crosshair_genius_hit_display_mode_any"),
	},
	{
		id = "show_matching",
		display_name = mod:localize("crosshair_genius_hit_display_mode_show_matching"),
	},
	{
		id = "hide_matching",
		display_name = mod:localize("crosshair_genius_hit_display_mode_hide_matching"),
	},
}

local hit_indicator_component_properties = {
	{
		id = "hit_display_mode",
		display_name = mod:localize("crosshair_genius_property_hit_display_mode"),
		type = "option",
		options = hit_display_mode_options,
		default_value = "any",
	},
	{
		id = "hit_match_types",
		display_name = mod:localize("crosshair_genius_property_hit_match_types"),
		type = "multi_option",
		options = hit_type_options,
		default_value = {},
		empty_text = mod:localize("crosshair_genius_multi_none_selected"),
		visibility_function = function (values)
			return values and values.hit_display_mode ~= "any"
		end,
	},
}

local crosshair_component_properties = {
	{
		id = "metric",
		display_name = mod:localize("crosshair_genius_property_metric"),
		type = "option",
		options = mod.metrics.binding_options(),
		default_value = mod.metrics.NONE,
	},
	{
		id = "hide_on_special",
		display_name = mod:localize("crosshair_genius_property_hide_on_special"),
		type = "boolean",
		default_value = false,
	},
}

local category_common_properties = {
	{
		id = "enable_spread",
		display_name = mod:localize("crosshair_genius_property_enable_spread"),
		type = "boolean",
		default_value = true,
	},
}

local categories = {
	{
		id = "crosshair",
		display_name = mod:localize("crosshair_genius_crosshair_root"),
		property_definitions = category_common_properties,
		component_property_definitions = crosshair_component_properties,
	},
	{
		id = "special_indicator",
		display_name = mod:localize("crosshair_genius_special_indicator_root"),
		property_definitions = category_common_properties,
		component_property_definitions = {},
	},
	{
		id = "hit_indicator",
		display_name = mod:localize("crosshair_genius_hit_indicator_root"),
		property_definitions = category_common_properties,
		component_property_definitions = hit_indicator_component_properties,
	},
}
local categories_by_id = {}

for i = 1, #categories do
	categories_by_id[categories[i].id] = categories[i]
end

ComponentCategories.crosshair = "crosshair"
ComponentCategories.special_indicator = "special_indicator"
ComponentCategories.hit_indicator = "hit_indicator"
ComponentCategories.hit_display_mode_options = hit_display_mode_options
ComponentCategories.hit_type_options = hit_type_options

ComponentCategories.list = function ()
	return categories
end

ComponentCategories.get = function (category_id)
	return categories_by_id[category_id]
end

ComponentCategories.data = function (data, category_id)
	return type(data) == "table" and type(data.categories) == "table" and data.categories[category_id]
end

ComponentCategories.default_properties = function (category_id)
	local category = categories_by_id[category_id]

	if not category then
		return nil
	end

	local properties = {}

	for i = 1, #category.property_definitions do
		local property = category.property_definitions[i]
		local value = property.default_value

		properties[property.id] = type(value) == "table" and table.clone(value) or value
	end

	return properties
end

ComponentCategories.create_crosshair_data = function (id, display_name)
	local category_tables = {}

	for i = 1, #categories do
		local category_id = categories[i].id

		category_tables[category_id] = {
			components = {},
			properties = ComponentCategories.default_properties(category_id),
		}
	end

	return {
		id = id,
		display_name = display_name,
		categories = category_tables,
	}
end

return ComponentCategories
