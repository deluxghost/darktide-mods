local mod = get_mod("CrosshairGenius")

local SOURCE = "CrosshairGenius"
local Preset = {}

local function apply_overrides(target, overrides, owner)
	if type(overrides) ~= "table" then
		return
	end

	for key, value in pairs(overrides) do
		if target[key] == nil then
			error(string.format("Crosshair preset specifies unknown property `%s` on %s.", tostring(key), owner))
		end

		target[key] = type(value) == "table" and table.clone(value) or value
	end
end

Preset.component = function (id, properties, base_properties, category_id)
	local definition = mod.component_registry:get(SOURCE, id)

	if not definition then
		error(string.format("Crosshair preset references unknown component `%s:%s`.", SOURCE, id))
	end

	category_id = category_id or mod.component_categories.crosshair

	local resolved_base_properties = mod.component_properties.default_base_values(category_id, "", definition)
	local resolved_properties = mod.component_properties.default_component_values(definition)

	apply_overrides(resolved_base_properties, base_properties, string.format("%s:%s base_properties", SOURCE, id))
	apply_overrides(resolved_properties, properties, string.format("%s:%s properties", SOURCE, id))

	return {
		component = {
			source = SOURCE,
			id = id,
		},
		base_properties = resolved_base_properties,
		properties = resolved_properties,
	}
end

Preset.create = function (id, display_name, components, options)
	local categories = mod.component_categories
	local data = categories.create_crosshair_data(id, display_name)

	data.categories[categories.crosshair].components = components

	if options and type(options.category_properties) == "table" then
		for category_id, overrides in pairs(options.category_properties) do
			local category_data = data.categories[category_id]

			if not category_data then
				error(string.format("Crosshair preset `%s` references unknown category `%s`.", tostring(id), tostring(category_id)))
			end

			apply_overrides(category_data.properties, overrides, string.format("category `%s`", tostring(category_id)))
		end
	end

	if not (options and options.no_special_indicator) then
		data.categories[categories.special_indicator].components = {
			Preset.component("weapon_special", nil, nil, categories.special_indicator),
		}
	end

	data.categories[categories.hit_indicator].components = {
		Preset.component(
			"hitmarker",
			nil,
			{
				hit_display_mode = "hide_matching",
				hit_match_types = { "weakspot" },
			},
			categories.hit_indicator
		),
		Preset.component(
			"hitmarker_weakspot",
			nil,
			{
				hit_display_mode = "show_matching",
				hit_match_types = { "weakspot" },
			},
			categories.hit_indicator
		),
	}

	return data
end

return Preset
