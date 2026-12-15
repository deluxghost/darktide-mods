local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local Utils = mod.utils

local ComponentProperties = {}
local valid_identifier = Utils.valid_identifier
local finite_number = Utils.finite_number
local valid_color = Utils.valid_color
local NAME_PROPERTY_ID = "name"
local COLOR_PROPERTY_ID = "color"
local SUPPORTED_TYPES = {
	boolean = true,
	color = true,
	multi_option = true,
	number = true,
	option = true,
	string = true,
}
local instance_properties = {
	{
		id = NAME_PROPERTY_ID,
		display_name = mod:localize("crosshair_genius_property_instance_name"),
		type = "string",
		default_value = "",
	},
	{
		id = COLOR_PROPERTY_ID,
		display_name = mod:localize("crosshair_genius_property_initial_color"),
		type = "color",
		default_value = table.clone(UIHudSettings.color_tint_main_1),
	},
}

local function append_definitions(destination, source)
	for i = 1, #source do
		destination[#destination + 1] = source[i]
	end
end

local function clone_value(value)
	return type(value) == "table" and table.clone(value) or value
end

local function option_exists(options, value)
	if type(options) ~= "table" then
		return false
	end

	for i = 1, #options do
		if options[i].id == value then
			return true
		end
	end

	return false
end

local function valid_option_array(options, value)
	if type(value) ~= "table" then
		return false
	end

	local count = 0
	local seen = {}

	for key, item in pairs(value) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or type(item) ~= "string"
			or item == "" or seen[item] or not option_exists(options, item)
		then
			return false
		end

		seen[item] = true
		count = count + 1
	end

	for i = 1, count do
		if value[i] == nil then
			return false
		end
	end

	return true
end

local function valid_stored_value(property, value)
	if property.type == "color" then
		return valid_color(value)
	end
	if property.type == "number" then
		return finite_number(value)
	end
	if property.type == "option" then
		return type(value) == "string" and option_exists(property.options, value)
	end
	if property.type == "multi_option" then
		return valid_option_array(property.options, value)
	end
	if type(value) ~= property.type then
		return false
	end

	return true
end

local function valid_default_value(property, value)
	if not valid_stored_value(property, value) then
		return false
	end
	if property.type == "number" then
		local range = property.range

		return value >= range[1] and value <= range[2]
	end

	return true
end

local function validate_options(property)
	local options = property.options

	if type(options) ~= "table" then
		return false, string.format("Component property `%s` options must be a non-empty array.", property.id)
	end

	local count = 0

	for key in pairs(options) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 then
			return false, string.format("Component property `%s` options must be an array.", property.id)
		end

		count = count + 1
	end

	if count == 0 then
		return false, string.format("Component property `%s` options must not be empty.", property.id)
	end

	local seen_ids = {}

	for i = 1, count do
		local option = options[i]

		if type(option) ~= "table" or not valid_identifier(option.id) or type(option.display_name) ~= "string" then
			return false, string.format(
				"Component property `%s` option %d must have a non-empty string id and string display_name.",
				property.id,
				i
			)
		end
		if seen_ids[option.id] then
			return false, string.format("Component property `%s` has duplicate option id `%s`.", property.id, option.id)
		end

		seen_ids[option.id] = true
	end

	if property.type == "multi_option" and property.empty_text ~= nil and type(property.empty_text) ~= "string" then
		return false, string.format("Component property `%s` empty_text must be a string.", property.id)
	end

	return true
end

ComponentProperties.name_property_id = NAME_PROPERTY_ID
ComponentProperties.color_property_id = COLOR_PROPERTY_ID

ComponentProperties.instance_property_definitions = function ()
	return instance_properties
end

ComponentProperties.category_property_definitions = function (category_id)
	local category = mod.component_categories.get(category_id)

	return category and category.property_definitions
end

ComponentProperties.category_component_property_definitions = function (category_id)
	local category = mod.component_categories.get(category_id)

	return category and category.component_property_definitions
end

ComponentProperties.base_property_definitions = function (category_id)
	local category = mod.component_categories.get(category_id)

	if not category then
		return nil
	end

	local definitions = {}

	append_definitions(definitions, instance_properties)
	append_definitions(definitions, category.component_property_definitions)

	return definitions
end

ComponentProperties.component_property_definitions = function (component)
	if type(component) ~= "table" or type(component.property_definitions) ~= "table" then
		return nil
	end

	return component.property_definitions
end

ComponentProperties.resolve_default_value = function (property, default_overrides)
	if type(default_overrides) == "table" and default_overrides[property.id] ~= nil then
		return clone_value(default_overrides[property.id])
	end

	return clone_value(property.default_value)
end

ComponentProperties.default_base_values = function (category_id, instance_name, component)
	local definitions = ComponentProperties.base_property_definitions(category_id)

	if not definitions then
		return nil
	end

	local default_overrides = type(component) == "table" and component.default_base_properties or nil
	local values = {}

	for i = 1, #definitions do
		local property = definitions[i]

		values[property.id] = ComponentProperties.resolve_default_value(property, default_overrides)
	end

	values[NAME_PROPERTY_ID] = instance_name or ""

	return values
end

ComponentProperties.validate_default_base_properties = function (default_base_properties)
	if type(default_base_properties) ~= "table" then
		return false, "Component default_base_properties must be a table."
	end

	local known_definitions = {}
	local categories = mod.component_categories.list()

	for i = 1, #instance_properties do
		local property = instance_properties[i]

		if property.id ~= NAME_PROPERTY_ID then
			known_definitions[property.id] = { property }
		end
	end

	for i = 1, #categories do
		local category_properties = categories[i].component_property_definitions

		for j = 1, #category_properties do
			local property = category_properties[j]
			local list = known_definitions[property.id]

			if not list then
				list = {}
				known_definitions[property.id] = list
			end

			list[#list + 1] = property
		end
	end

	for key, value in pairs(default_base_properties) do
		if key == NAME_PROPERTY_ID then
			return false, "Component default_base_properties cannot set `name`."
		end

		local definitions = known_definitions[key]

		if not definitions then
			return false, string.format("Component default_base_properties contains unknown base property `%s`.", tostring(key))
		end

		for i = 1, #definitions do
			if not valid_default_value(definitions[i], value) then
				return false, string.format("Component default_base_properties `%s` has an invalid default value.", tostring(key))
			end
		end
	end

	return true
end

ComponentProperties.default_component_values = function (component)
	local definitions = ComponentProperties.component_property_definitions(component)

	if not definitions then
		return nil
	end

	local values = {}

	for i = 1, #definitions do
		local property = definitions[i]

		values[property.id] = clone_value(property.default_value)
	end

	return values
end

ComponentProperties.validate_definition = function (property, index, property_ids)
	if type(property) ~= "table" then
		return false, string.format("Component property %d must be a table.", index)
	end
	if not valid_identifier(property.id) then
		return false, string.format("Component property %d id must be a non-empty string.", index)
	end
	if property_ids[property.id] then
		return false, string.format("Component property id `%s` is duplicated.", property.id)
	end
	if type(property.display_name) ~= "string" then
		return false, string.format("Component property `%s` display_name must be a string.", property.id)
	end
	if property.visibility_function ~= nil and type(property.visibility_function) ~= "function" then
		return false, string.format("Component property `%s` visibility_function must be a function.", property.id)
	end
	if not SUPPORTED_TYPES[property.type] then
		return false, string.format("Component property `%s` has unsupported type `%s`.", property.id, tostring(property.type))
	end
	if property.type == "option" or property.type == "multi_option" then
		local valid_opts, opts_error = validate_options(property)

		if not valid_opts then
			return false, opts_error
		end
	elseif property.type == "color" then
		if property.has_alpha ~= nil and type(property.has_alpha) ~= "boolean" then
			return false, string.format("Component property `%s` has_alpha must be a boolean.", property.id)
		end
	elseif property.type == "number" then
		local range = property.range

		if type(range) ~= "table" or not finite_number(range[1]) or not finite_number(range[2]) or range[1] >= range[2] then
			return false, string.format(
				"Component property `%s` numeric range must have a finite minimum smaller than its maximum.",
				property.id
			)
		end
		if not finite_number(property.step_size_value) or property.step_size_value <= 0 then
			return false, string.format("Component property `%s` step_size_value must be positive.", property.id)
		end
		if type(property.decimals_number) ~= "number" or property.decimals_number < 0 or property.decimals_number % 1 ~= 0 then
			return false, string.format("Component property `%s` decimals_number must not be negative.", property.id)
		end
	end
	if not valid_default_value(property, property.default_value) then
		return false, string.format("Component property `%s` has an invalid default value.", property.id)
	end

	property_ids[property.id] = true

	return true
end

ComponentProperties.valid_stored_value = valid_stored_value

ComponentProperties.find_definition = function (definitions, property_id)
	if type(definitions) ~= "table" or not valid_identifier(property_id) then
		return nil
	end

	for i = 1, #definitions do
		if definitions[i].id == property_id then
			return definitions[i]
		end
	end

	return nil
end

ComponentProperties.validate_values = function (definitions, values, owner)
	if type(values) ~= "table" then
		return false, owner .. " properties must be a table."
	end

	for i = 1, #definitions do
		local property = definitions[i]

		if not valid_stored_value(property, values[property.id]) then
			return false, string.format("%s property `%s` has an invalid `%s` value.", owner, property.id, property.type)
		end
	end

	return true
end

ComponentProperties.repair_values = function (definitions, values, owner, repairs, default_overrides)
	repairs = repairs or {}

	for i = 1, #definitions do
		local property = definitions[i]
		local value = values[property.id]

		if not valid_stored_value(property, value) then
			values[property.id] = ComponentProperties.resolve_default_value(property, default_overrides)
			repairs[#repairs + 1] = {
				actual_type = type(value),
				expected_type = property.type,
				owner = owner,
				property_id = property.id,
			}
		end
	end

	return repairs
end

return ComponentProperties
