local mod = get_mod("CrosshairGenius")
local valid_identifier = mod.utils.valid_identifier

local ComponentRegistry = {}
ComponentRegistry.__index = ComponentRegistry
local INTERNAL_SOURCE = "CrosshairGenius"

local function validate_definition(source, definition)
	if not valid_identifier(source) then
		return false, "Component source must be a non-empty string."
	end
	if type(definition) ~= "table" then
		return false, "Component definition must be a table."
	end
	if not valid_identifier(definition.id) then
		return false, "Component id must be a non-empty string."
	end
	if type(definition.display_name) ~= "string" then
		return false, "Component display_name must be a string."
	end
	if type(definition.pass_template) ~= "table" then
		return false, "Component pass_template must be a table."
	end

	local seen_style_ids = {}

	for i = 1, #definition.pass_template do
		local pass = definition.pass_template[i]
		local style_id = type(pass) == "table" and pass.style_id

		if style_id ~= nil then
			if not valid_identifier(style_id) then
				return false, string.format("Component pass %d style_id must be a non-empty string.", i)
			end
			if seen_style_ids[style_id] then
				return false, string.format("Component pass_template has duplicate style_id `%s`.", style_id)
			end

			seen_style_ids[style_id] = true
		end
	end
	if definition.property_definitions ~= nil and type(definition.property_definitions) ~= "table" then
		return false, "Component property_definitions must be a table."
	end
	if definition.default_base_properties ~= nil then
		local valid_defaults, defaults_error = mod.component_properties.validate_default_base_properties(definition.default_base_properties)

		if not valid_defaults then
			return false, defaults_error
		end
	end
	if definition.set_color ~= nil and type(definition.set_color) ~= "function" then
		return false, "Component set_color must be a function when provided."
	end
	if definition.update and type(definition.update) ~= "function" then
		return false, "Component update must be a function when provided."
	end
	if definition.packages ~= nil then
		if type(definition.packages) ~= "table" then
			return false, "Component packages must be an array of package names."
		end

		for i = 1, #definition.packages do
			if not valid_identifier(definition.packages[i]) then
				return false, string.format("Component package %d must be a non-empty string.", i)
			end
		end
	end
	local property_definitions = definition.property_definitions or {}
	local property_ids = {}

	for i = 1, #property_definitions do
		local valid, error_message = mod.component_properties.validate_definition(property_definitions[i], i, property_ids)

		if not valid then
			return false, error_message
		end
	end

	return true
end

ComponentRegistry.new = function (class)
	return setmetatable({
		_by_source = {},
		_order_by_source = {},
		_next_order = 0,
		_list = nil,
		_revision = 1,
	}, class)
end

ComponentRegistry.revision = function (self)
	return self._revision
end

ComponentRegistry.register = function (self, source, definition)
	local valid, error_message = validate_definition(source, definition)

	if not valid then
		return false, error_message
	end

	local id = definition.id
	local source_registry = self._by_source[source]

	if not source_registry then
		source_registry = {}
		self._by_source[source] = source_registry
	end
	if source_registry[id] then
		return false, string.format("Component `%s:%s` is already registered.", source, id)
	end

	local order_registry = self._order_by_source[source]

	if not order_registry then
		order_registry = {}
		self._order_by_source[source] = order_registry
	end

	local stored_definition = definition

	if definition.property_definitions == nil or definition.default_base_properties ~= nil then
		stored_definition = {}

		for k, v in pairs(definition) do
			stored_definition[k] = v
		end

		if stored_definition.property_definitions == nil then
			stored_definition.property_definitions = {}
		end
		if stored_definition.default_base_properties ~= nil then
			stored_definition.default_base_properties = table.clone(stored_definition.default_base_properties)
		end
	end

	self._next_order = self._next_order + 1
	source_registry[id] = stored_definition
	order_registry[id] = self._next_order
	self._list = nil
	self._revision = self._revision + 1

	return true
end

ComponentRegistry.get = function (self, source, id)
	local source_registry = self._by_source[source]

	return source_registry and source_registry[id]
end

ComponentRegistry.list = function (self)
	if not self._list then
		local entries = {}

		for source, source_registry in pairs(self._by_source) do
			local order_registry = self._order_by_source[source]

			for id, definition in pairs(source_registry) do
				entries[#entries + 1] = {
					source = source,
					id = id,
					definition = definition,
					order = order_registry and order_registry[id] or math.huge,
				}
			end
		end

		table.sort(entries, function (left, right)
			local left_builtin = left.source == INTERNAL_SOURCE
			local right_builtin = right.source == INTERNAL_SOURCE

			if left_builtin ~= right_builtin then
				return left_builtin
			end
			if left.source ~= right.source then
				return left.source < right.source
			end
			if left.order ~= right.order then
				return left.order < right.order
			end

			return left.id < right.id
		end)

		self._list = entries
	end

	local copy = {}

	for i = 1, #self._list do
		local entry = self._list[i]

		copy[i] = {
			source = entry.source,
			id = entry.id,
			definition = entry.definition,
		}
	end

	return copy
end

return ComponentRegistry
