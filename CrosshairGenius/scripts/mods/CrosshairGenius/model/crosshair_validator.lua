local mod = get_mod("CrosshairGenius")
local Utils = mod.utils

local CrosshairValidator = {}
local trimmed = Utils.trimmed
local valid_identifier = Utils.valid_identifier
local array_length = Utils.array_length

local function append_error(result, message)
	result.valid = false
	result.errors[#result.errors + 1] = message
end

local function clone_default(value)
	return type(value) == "table" and table.clone(value) or value
end

local function fill_missing_properties(definitions, values, default_overrides)
	if type(definitions) ~= "table" or type(values) ~= "table" then
		return
	end

	for i = 1, #definitions do
		local property = definitions[i]

		if values[property.id] == nil then
			if type(default_overrides) == "table" and default_overrides[property.id] ~= nil then
				values[property.id] = clone_default(default_overrides[property.id])
			else
				values[property.id] = clone_default(property.default_value)
			end
		end
	end
end

CrosshairValidator.fill_missing_defaults = function (data, component_registry, default_source)
	if type(data) ~= "table" then
		return data
	end

	if data.categories == nil then
		data.categories = {}
	end

	if type(data.categories) ~= "table" then
		return data
	end

	local categories = mod.component_categories.list()

	for i = 1, #categories do
		local category = categories[i]
		local category_data = data.categories[category.id]

		if category_data == nil then
			category_data = {
				components = {},
				properties = mod.component_categories.default_properties(category.id),
			}
			data.categories[category.id] = category_data
		elseif type(category_data) == "table" then
			if category_data.properties == nil then
				category_data.properties = mod.component_categories.default_properties(category.id)
			elseif type(category_data.properties) == "table" then
				fill_missing_properties(category.property_definitions, category_data.properties)
			end

			if category_data.components == nil then
				category_data.components = {}
			end

			local component_count = array_length(category_data.components)

			if component_count then
				local base_definitions = mod.component_properties.base_property_definitions(category.id)

				for j = 1, component_count do
					local component_data = category_data.components[j]

					if type(component_data) == "table" then
						local reference = component_data.component

						if type(reference) == "table" and reference.source == nil and valid_identifier(default_source) then
							reference.source = default_source
						end

						if component_data.base_properties == nil then
							component_data.base_properties = {}
						end
						if component_data.properties == nil then
							component_data.properties = {}
						end

						local definition = component_registry
							and type(reference) == "table"
							and valid_identifier(reference.source)
							and valid_identifier(reference.id)
							and component_registry:get(reference.source, reference.id)
							or nil

						if definition then
							if type(component_data.base_properties) == "table" then
								fill_missing_properties(base_definitions, component_data.base_properties, definition.default_base_properties)
							end
							if type(component_data.properties) == "table" then
								fill_missing_properties(
									mod.component_properties.component_property_definitions(definition),
									component_data.properties
								)
							end
						end
					end
				end
			end
		end
	end

	return data
end

CrosshairValidator.validate_structure = function (data, options)
	local require_id = not (options and options.require_id == false)

	if type(data) ~= "table" then
		return false, "Crosshair data must be a table."
	end
	if require_id and not valid_identifier(data.id) then
		return false, "Crosshair id must be a non-empty string."
	end
	if type(data.display_name) ~= "string" then
		return false, "Crosshair display_name must be a string."
	end
	if trimmed(data.display_name) == "" then
		return false, "Crosshair display_name must not be blank."
	end

	local categories = mod.component_categories.list()

	for i = 1, #categories do
		local category = categories[i]
		local category_data = mod.component_categories.data(data, category.id)

		if type(category_data) ~= "table" then
			return false, string.format("Crosshair category `%s` must be a table.", category.id)
		end
		if type(category_data.properties) ~= "table" then
			return false, string.format("Crosshair category `%s` properties must be a table.", category.id)
		end

		local component_count = array_length(category_data.components)

		if component_count == nil then
			return false, string.format("Crosshair category `%s` components must be an array.", category.id)
		end

		for j = 1, component_count do
			local component_data = category_data.components[j]
			local reference = type(component_data) == "table" and component_data.component
			local source = type(reference) == "table" and reference.source
			local id = type(reference) == "table" and reference.id

			if not valid_identifier(source) or not valid_identifier(id) then
				return false, string.format("%s component %d has an invalid reference.", category.id, j)
			end
			if type(component_data.base_properties) ~= "table" then
				return false, string.format("%s component %d base_properties must be a table.", category.id, j)
			end
			if type(component_data.properties) ~= "table" then
				return false, string.format("%s component %d properties must be a table.", category.id, j)
			end
		end
	end

	return true
end

CrosshairValidator.repair_properties = function (data, component_registry)
	local repairs = {}
	local categories = mod.component_categories.list()

	for i = 1, #categories do
		local category = categories[i]
		local category_data = mod.component_categories.data(data, category.id)

		mod.component_properties.repair_values(
			category.property_definitions,
			category_data.properties,
			string.format("crosshair category `%s`", category.id),
			repairs
		)

		for j = 1, #category_data.components do
			local component_data = category_data.components[j]
			local reference = component_data.component
			local definition = component_registry:get(reference.source, reference.id)

			if definition then
				local owner = string.format("%s component %d `%s:%s`", category.id, j, reference.source, reference.id)
				local base_definitions = mod.component_properties.base_property_definitions(category.id)
				local component_definitions = mod.component_properties.component_property_definitions(definition)

				mod.component_properties.repair_values(
					base_definitions,
					component_data.base_properties,
					owner,
					repairs,
					definition.default_base_properties
				)
				mod.component_properties.repair_values(component_definitions, component_data.properties, owner, repairs)
			end
		end
	end

	return repairs
end

CrosshairValidator.validate = function (data, component_registry)
	local result = {
		valid = true,
		errors = {},
		categories = {},
	}
	local categories = mod.component_categories.list()

	for i = 1, #categories do
		local category = categories[i]
		local category_data = mod.component_categories.data(data, category.id)
		local category_result = {
			valid = true,
			properties_valid = true,
			errors = {},
			components = {},
		}

		result.categories[category.id] = category_result

		local properties_valid, properties_error =
			mod.component_properties.validate_values(
				category.property_definitions,
				category_data.properties,
				string.format("Crosshair category `%s`", category.id)
			)

		if not properties_valid then
			category_result.valid = false
			category_result.properties_valid = false
			category_result.errors[#category_result.errors + 1] = properties_error
			append_error(result, properties_error)
		end

		for j = 1, #category_data.components do
			local component_data = category_data.components[j]
			local reference = component_data.component
			local definition = component_registry:get(reference.source, reference.id)
			local component_result = {
				valid = true,
				errors = {},
			}

			category_result.components[j] = component_result

			if not definition then
				component_result.valid = false
				component_result.reason = "missing_component"
				component_result.errors[1] = string.format(
					"%s component %d references unknown component `%s:%s`.",
					category.id,
					j,
					reference.source,
					reference.id
				)
			else
				component_result.definition = definition

				local owner = string.format("%s component %d", category.id, j)
				local base_definitions = mod.component_properties.base_property_definitions(category.id)
				local base_valid, base_error =
					mod.component_properties.validate_values(base_definitions, component_data.base_properties, owner)
				local values_valid = base_valid
				local values_error = base_error

				if base_valid then
					local component_definitions = mod.component_properties.component_property_definitions(definition)

					values_valid, values_error =
						mod.component_properties.validate_values(component_definitions, component_data.properties, owner)
				end

				if not values_valid then
					component_result.valid = false
					component_result.reason = "invalid_properties"
					component_result.errors[1] = values_error
				end
			end

			if not component_result.valid then
				category_result.valid = false
				append_error(result, component_result.errors[1])
			end
		end
	end

	return result
end

return CrosshairValidator
