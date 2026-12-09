local mod = get_mod("CrosshairGenius")
local filesystem = mod.load_module("common/filesystem")
local Utils = mod.utils

local CrosshairCatalog = {}
CrosshairCatalog.__index = CrosshairCatalog

local USER_DIRECTORY = "crosshairs"
local USER_PATH_PATTERN = USER_DIRECTORY .. "/%s.json"
local INTERNAL_SOURCE = "CrosshairGenius"
local RESERVED_USER_SOURCE = "user"
local trimmed = Utils.trimmed
local valid_identifier = Utils.valid_identifier

local function id_from_path(path)
	if type(path) ~= "string" then
		return nil
	end

	local name = string.match(path, "([^/\\]+)$")

	if not name then
		return nil
	end

	local stem = string.gsub(name, "%.[Jj][Ss][Oo][Nn]$", "")

	return stem ~= "" and stem or nil
end

local function write_user_data(path, data)
	local write_success, write_error = pcall(filesystem.write_json, path, data)

	if not write_success then
		return false, tostring(write_error)
	end

	return true
end

local function log_repairs(path, repairs)
	for i = 1, #repairs do
		local repair = repairs[i]

		mod:info(
			"%s",
			string.format(
				"Restored invalid property `%s` on %s to its default for user crosshair `%s` (expected `%s`, got `%s`).",
				repair.property_id,
				repair.owner,
				path,
				repair.expected_type,
				repair.actual_type
			)
		)
	end
end

CrosshairCatalog.new = function (class, document_class, component_registry, validator)
	return setmetatable({
		_component_registry = component_registry,
		_document_class = document_class,
		_generation = 1,
		_registered_by_source = {},
		_registered_documents = {},
		_registered_order = {},
		_next_registered_order = 0,
		_user_by_id = {},
		_user_by_path = {},
		_user_documents = {},
		_validator = validator,
	}, class)
end

CrosshairCatalog.generation = function (self)
	return self._generation
end

CrosshairCatalog.mark_changed = function (self)
	self._generation = self._generation + 1
end

CrosshairCatalog.has_document = function (self, document)
	if not document then
		return false
	end

	local path = document:path()

	if path then
		return self._user_by_path[path] == document
	end

	local source = document:source()
	local id = document:id()
	local source_documents = source and self._registered_by_source[source]

	return source_documents ~= nil and source_documents[id] == document
end

CrosshairCatalog._new_document = function (self, data, options)
	return self._document_class:new(self, self._component_registry, self._validator, data, options)
end

CrosshairCatalog._repair_user_data_copy = function (self, data)
	local repaired_data = table.clone(data)
	local repairs = self._validator.repair_properties(repaired_data, self._component_registry)

	return repaired_data, repairs
end

CrosshairCatalog._insert_user_document = function (self, data, path, damage_error)
	local id = id_from_path(path)
	local document = self:_new_document(data, {
		damage_error = damage_error,
		id = id,
		path = path,
	})

	self._user_by_path[path] = document
	self._user_documents[#self._user_documents + 1] = document

	if not document:is_damaged() and id then
		self._user_by_id[id] = document
	end

	self._generation = self._generation + 1

	return document
end

CrosshairCatalog._insert_damaged_user_document = function (self, data, path, error_message)
	mod:error("%s", string.format("Damaged user crosshair `%s`: %s", path, tostring(error_message)))

	return self:_insert_user_document(data, path, error_message)
end

CrosshairCatalog.register = function (self, source, data)
	if not valid_identifier(source) then
		return nil, "Crosshair source must be a non-empty string."
	end
	if source == RESERVED_USER_SOURCE then
		return nil, "Crosshair source `user` is reserved."
	end

	if type(data) ~= "table" then
		return nil, "Crosshair data must be a table."
	end

	local normalized = table.clone(data)

	self._validator.fill_missing_defaults(normalized, self._component_registry, source)

	local structure_valid, structure_error = self._validator.validate_structure(normalized)

	if not structure_valid then
		return nil, structure_error
	end

	local id = normalized.id
	local source_documents = self._registered_by_source[source]

	if not source_documents then
		source_documents = {}
		self._registered_by_source[source] = source_documents
	end
	if source_documents[id] then
		return nil, string.format("Crosshair `%s:%s` is already registered.", source, id)
	end

	local document = self:_new_document(normalized, {
		id = id,
		source = source,
	})

	self._next_registered_order = self._next_registered_order + 1
	source_documents[id] = document
	self._registered_order[document] = self._next_registered_order
	self._registered_documents[#self._registered_documents + 1] = document
	self._generation = self._generation + 1

	return document
end

CrosshairCatalog.get_registered = function (self, source, id)
	local source_documents = self._registered_by_source[source]

	return source_documents and source_documents[id]
end

CrosshairCatalog.get_user = function (self, id)
	return self._user_by_id[id]
end

CrosshairCatalog.get_user_any = function (self, id)
	if self._user_by_id[id] then
		return self._user_by_id[id]
	end

	for i = 1, #self._user_documents do
		if self._user_documents[i]:id() == id then
			return self._user_documents[i]
		end
	end

	return nil
end

CrosshairCatalog.sort_documents = function (self, docs)
	local registered_order = self._registered_order

	table.sort(docs, function (a, b)
		local a_user = a:is_user()
		local b_user = b:is_user()

		if a_user ~= b_user then
			return a_user
		end

		if a_user then
			local a_name = string.lower(tostring(a:display_name() or ""))
			local b_name = string.lower(tostring(b:display_name() or ""))

			if a_name ~= b_name then
				return a_name < b_name
			end

			return tostring(a:id() or "") < tostring(b:id() or "")
		end

		local a_source = tostring(a:source() or "")
		local b_source = tostring(b:source() or "")
		local a_builtin = a_source == INTERNAL_SOURCE
		local b_builtin = b_source == INTERNAL_SOURCE

		if a_builtin ~= b_builtin then
			return a_builtin
		end
		if a_source ~= b_source then
			return a_source < b_source
		end

		local a_order = registered_order[a] or math.huge
		local b_order = registered_order[b] or math.huge

		if a_order ~= b_order then
			return a_order < b_order
		end

		return tostring(a:id() or "") < tostring(b:id() or "")
	end)

	return docs
end

CrosshairCatalog.documents = function (self)
	local documents = {}

	for i = 1, #self._registered_documents do
		documents[#documents + 1] = self._registered_documents[i]
	end
	for i = 1, #self._user_documents do
		documents[#documents + 1] = self._user_documents[i]
	end

	return documents
end

CrosshairCatalog.suggest_name = function (self, base_name)
	local used_names = {}
	local documents = self:documents()

	for i = 1, #documents do
		local name = documents[i]:display_name()

		if trimmed(name) ~= "" then
			used_names[name] = true
		end
	end

	if not used_names[base_name] then
		return base_name
	end

	local index = 2

	while used_names[string.format("%s (%d)", base_name, index)] do
		index = index + 1
	end

	return string.format("%s (%d)", base_name, index)
end

CrosshairCatalog.suggest_copy_name = function (self, original_name)
	return self:suggest_name(mod:localize("crosshair_genius_copy_name_format", original_name))
end

CrosshairCatalog._next_user_id = function (self)
	repeat
		local id = "user_" .. string.gsub(tostring(math.uuid()), "[^%w_-]", "")
		local path = self:_path_for_id(id)

		if not self._user_by_id[id] and not self._user_by_path[path] then
			return id
		end
	until false
end

CrosshairCatalog._path_for_id = function (self, id)
	return string.format(USER_PATH_PATTERN, id)
end

CrosshairCatalog.collect_users = function (self)
	local list_success, paths = pcall(filesystem.list_json, USER_DIRECTORY)

	if not list_success then
		mod:error("%s", string.format("Failed to enumerate user crosshairs: %s", tostring(paths)))

		return
	end

	self._user_by_id = {}
	self._user_by_path = {}
	self._user_documents = {}
	self._generation = self._generation + 1

	for i = 1, #paths do
		local path = paths[i]
		local read_success, data, content_error = pcall(filesystem.read_json, path)

		if not read_success then
			mod:error("%s", string.format("Failed to read user crosshair `%s`: %s", path, tostring(data)))
		elseif not data then
			self:_insert_damaged_user_document(nil, path, content_error)
		else
			data.id = nil

			if type(data) == "table" and type(data.categories) == "table" then
				self._validator.fill_missing_defaults(data, self._component_registry, nil)
			end

			local structure_valid, structure_error =
				self._validator.validate_structure(data, {
					require_id = false,
				})

			if not structure_valid then
				self:_insert_damaged_user_document(data, path, structure_error)
			else
				local repaired_data, repairs = self:_repair_user_data_copy(data)

				if #repairs > 0 then
					local saved, save_error = write_user_data(path, repaired_data)

					if saved then
						log_repairs(path, repairs)
					else
						mod:error("%s", string.format("Failed to save repaired user crosshair `%s`: %s", path, tostring(save_error)))
					end

					self:_insert_user_document(repaired_data, path)
				else
					self:_insert_user_document(data, path)
				end
			end
		end
	end
end

CrosshairCatalog.save_user = function (self, document)
	if not document or not document:is_user() or document:is_damaged() then
		return false, "Only editable user crosshairs can be saved."
	end

	return write_user_data(document:path(), document:data())
end

CrosshairCatalog.delete_user = function (self, document)
	local path = document and document:path()

	if not path or self._user_by_path[path] ~= document then
		return false, "A cataloged user crosshair is required."
	end

	local delete_success, delete_error = pcall(filesystem.delete, path)

	if not delete_success then
		return false, tostring(delete_error)
	end

	self._user_by_path[path] = nil

	local id = document:id()

	if id and self._user_by_id[id] == document then
		self._user_by_id[id] = nil
	end

	for i = 1, #self._user_documents do
		if self._user_documents[i] == document then
			table.remove(self._user_documents, i)

			break
		end
	end

	self._generation = self._generation + 1

	return true
end

CrosshairCatalog.create_user = function (self, display_name, source_data)
	if trimmed(display_name) == "" then
		return nil, "Crosshair name must not be blank."
	end

	local id = self:_next_user_id()
	local data = source_data and table.clone(source_data) or mod.component_categories.create_crosshair_data(nil, display_name)

	data.id = nil
	data.display_name = display_name

	local structure_valid, structure_error =
		self._validator.validate_structure(data, {
			require_id = false,
		})

	if not structure_valid then
		return nil, structure_error
	end

	local repaired_data, repairs = self:_repair_user_data_copy(data)
	local path = self:_path_for_id(id)
	local saved, save_error = write_user_data(path, repaired_data)

	if not saved then
		return nil, save_error
	end

	local document = self:_insert_user_document(repaired_data, path)

	log_repairs(path, repairs)

	return document
end

CrosshairCatalog.copy_user = function (self, source_document, display_name)
	if not source_document or source_document:is_damaged() or type(source_document:data()) ~= "table" then
		return nil, "A source crosshair is required."
	end

	return self:create_user(display_name, source_document:data())
end

CrosshairCatalog._refresh_user_document = function (self, document)
	if document:is_damaged() then
		return
	end

	self._validator.fill_missing_defaults(document:data(), self._component_registry, nil)

	local repaired_data, repairs = self:_repair_user_data_copy(document:data())

	if #repairs == 0 then
		document:replace_data(document:data())

		return
	end

	local saved, save_error = write_user_data(document:path(), repaired_data)

	if not saved then
		mod:error("%s", string.format("Failed to save repaired user crosshair `%s`: %s", document:path(), tostring(save_error)))
		document:revalidate()

		return
	end

	document:replace_data(repaired_data)
	log_repairs(document:path(), repairs)
end

CrosshairCatalog.refresh_after_component_registration = function (self)
	for i = 1, #self._user_documents do
		self:_refresh_user_document(self._user_documents[i])
	end

	for i = 1, #self._registered_documents do
		local document = self._registered_documents[i]

		self._validator.fill_missing_defaults(document:data(), self._component_registry, document:source())
		document:replace_data(document:data())
	end

	self._generation = self._generation + 1
end

return CrosshairCatalog
