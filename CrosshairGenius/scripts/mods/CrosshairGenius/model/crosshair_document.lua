local mod = get_mod("CrosshairGenius")
local Utils = mod.utils

local CrosshairDocument = {}
CrosshairDocument.__index = CrosshairDocument

local trimmed = Utils.trimmed
local values_equal = Utils.values_equal

local function file_name(path)
	return type(path) == "string" and string.match(path, "([^/\\]+)$") or ""
end

CrosshairDocument.new = function (class, catalog, component_registry, validator, data, options)
	options = options or {}

	local document = setmetatable({
		_catalog = catalog,
		_component_registry = component_registry,
		_data = data,
		_damage_error = options.damage_error,
		_id = options.id or (type(data) == "table" and data.id or nil),
		_path = options.path,
		_revision = 1,
		_source = options.source,
		_validator = validator,
	}, class)

	if document._damage_error then
		document._validation = {
			valid = false,
			damaged = true,
			errors = {
				document._damage_error,
			},
			categories = {},
		}
	else
		document:revalidate()
	end

	return document
end

CrosshairDocument.data = function (self)
	return self._data
end

CrosshairDocument.revision = function (self)
	return self._revision
end

CrosshairDocument.id = function (self)
	return self._id
end

CrosshairDocument.display_name = function (self)
	local display_name = type(self._data) == "table" and self._data.display_name

	return trimmed(display_name) ~= "" and display_name or file_name(self._path)
end

CrosshairDocument.source = function (self)
	return self._source
end

CrosshairDocument.path = function (self)
	return self._path
end

CrosshairDocument.is_user = function (self)
	return self._path ~= nil
end

CrosshairDocument.is_damaged = function (self)
	return self._damage_error ~= nil
end

CrosshairDocument.damage_error = function (self)
	return self._damage_error
end

CrosshairDocument.is_valid = function (self)
	return self._validation.valid
end

CrosshairDocument.validation = function (self)
	return self._validation
end

CrosshairDocument.revalidate = function (self)
	if self:is_damaged() then
		return self._validation
	end

	self._validation = self._validator.validate(self._data, self._component_registry)

	return self._validation
end

CrosshairDocument.replace_data = function (self, data)
	if self:is_damaged() then
		return false
	end

	self._data = data
	self._revision = self._revision + 1
	self:revalidate()
	if self._catalog and self._catalog.mark_changed then
		self._catalog:mark_changed()
	end

	return true
end

CrosshairDocument.category_data = function (self, category_id)
	return type(self._data) == "table" and mod.component_categories.data(self._data, category_id)
end

CrosshairDocument.category_validation = function (self, category_id)
	return self._validation.categories and self._validation.categories[category_id]
end

CrosshairDocument.category_property = function (self, category_id, property_id)
	local category_data = self:category_data(category_id)

	return category_data and category_data.properties[property_id]
end

CrosshairDocument.component_validation = function (self, category_id, component_or_index)
	local category_data = self:category_data(category_id)
	local category_validation = self._validation.categories[category_id]

	if not category_data or not category_validation then
		return nil
	end

	local index = component_or_index

	if type(component_or_index) ~= "number" then
		index = nil

		for i = 1, #category_data.components do
			if category_data.components[i] == component_or_index then
				index = i

				break
			end
		end
	end

	return index and category_validation.components[index]
end

CrosshairDocument._save = function (self)
	if not self:is_user() or self:is_damaged() then
		return false
	end

	local saved, error_message = self._catalog:save_user(self)

	if not saved then
		mod:error("%s", string.format("Failed to save user crosshair `%s`: %s", tostring(self:id()), tostring(error_message)))
		mod:notify(mod:localize("crosshair_genius_save_failed"))

		return false
	end

	self._revision = self._revision + 1
	self:revalidate()
	if self._catalog and self._catalog.mark_changed then
		self._catalog:mark_changed()
	end

	return true
end

CrosshairDocument.rename_crosshair = function (self, name)
	if not self:is_user() or self:is_damaged() or trimmed(name) == "" then
		return false
	end

	local previous_name = self._data.display_name

	if previous_name == name then
		return true
	end

	self._data.display_name = name

	if self:_save() then
		return true
	end

	self._data.display_name = previous_name

	return false
end

local function set_value(self, values, property_id, value, definitions)
	if not self:is_user() or self:is_damaged() or type(values) ~= "table" then
		return false
	end

	if definitions then
		local definition = mod.component_properties.find_definition(definitions, property_id)

		if not definition or not mod.component_properties.valid_stored_value(definition, value) then
			return false
		end
	end

	local previous_value = values[property_id]

	if values_equal(previous_value, value) then
		return true
	end

	values[property_id] = type(value) == "table" and table.clone(value) or value

	if self:_save() then
		return true
	end

	values[property_id] = previous_value

	return false
end

CrosshairDocument.set_category_property = function (self, category_id, property_id, value)
	local category_data = self:category_data(category_id)
	local definitions = mod.component_properties.category_property_definitions(category_id)

	return set_value(self, category_data and category_data.properties, property_id, value, definitions)
end

CrosshairDocument.set_component_base_property = function (self, category_id, component_data, property_id, value)
	local validation = self:component_validation(category_id, component_data)

	if not validation or not validation.valid then
		return false
	end

	local definitions = mod.component_properties.base_property_definitions(category_id)

	return set_value(self, component_data.base_properties, property_id, value, definitions)
end

CrosshairDocument.set_component_property = function (self, category_id, component_data, property_id, value)
	local validation = self:component_validation(category_id, component_data)

	if not validation or not validation.valid then
		return false
	end

	local definitions = mod.component_properties.component_property_definitions(validation.definition)

	return set_value(self, component_data.properties, property_id, value, definitions)
end

CrosshairDocument.add_component = function (self, category_id, component_reference)
	if not self:is_user() or self:is_damaged() then
		return nil
	end

	local category_data = self:category_data(category_id)

	if not category_data then
		return nil
	end

	local source = component_reference and component_reference.source
	local id = component_reference and component_reference.id
	local component = self._component_registry:get(source, id)

	if not component then
		return nil
	end

	local component_data = {
		component = {
			source = source,
			id = id,
		},
		base_properties = mod.component_properties.default_base_values(category_id, "", component),
		properties = mod.component_properties.default_component_values(component),
	}

	category_data.components[#category_data.components + 1] = component_data

	if self:_save() then
		return component_data
	end

	category_data.components[#category_data.components] = nil

	return nil
end

CrosshairDocument.remove_component = function (self, category_id, component_data)
	if not self:is_user() or self:is_damaged() then
		return false
	end

	local category_data = self:category_data(category_id)
	local components = category_data and category_data.components

	if not components then
		return false
	end

	local index

	for i = 1, #components do
		if components[i] == component_data then
			index = i

			break
		end
	end

	if not index then
		return false
	end

	table.remove(components, index)

	if self:_save() then
		return true
	end

	table.insert(components, index, component_data)

	return false
end

return CrosshairDocument
