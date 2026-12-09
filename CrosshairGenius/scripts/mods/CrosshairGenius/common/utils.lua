local mod = get_mod("CrosshairGenius")

local Utils = {}

Utils.trimmed = function (value)
	return type(value) == "string" and string.gsub(value, "^%s*(.-)%s*$", "%1") or ""
end

Utils.valid_identifier = function (value)
	return type(value) == "string" and value ~= ""
end

Utils.finite_number = function (value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

Utils.array_length = function (value)
	if type(value) ~= "table" then
		return nil
	end

	local length = 0

	for key in pairs(value) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 then
			return nil
		end

		length = length + 1
	end

	for i = 1, length do
		if value[i] == nil then
			return nil
		end
	end

	return length
end

Utils.is_string_array = function (value)
	if type(value) ~= "table" then
		return false
	end

	local count = 0

	for key, item in pairs(value) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or type(item) ~= "string" or item == "" then
			return false
		end

		count = count + 1
	end

	for i = 1, count do
		if value[i] == nil then
			return false
		end
	end

	return true
end

Utils.valid_color = function (value)
	if type(value) ~= "table" then
		return false
	end

	local element_count = 0

	for key, channel in pairs(value) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > 4 or not Utils.finite_number(channel) or channel < 0 or channel > 255 then
			return false
		end

		element_count = element_count + 1
	end

	return element_count == 4
end

Utils.copy_color = function (color, fallback)
	if type(color) == "table" then
		return {
			color[1] or 255,
			color[2] or 255,
			color[3] or 255,
			color[4] or 255,
		}
	end
	if type(fallback) == "table" then
		return {
			fallback[1] or 255,
			fallback[2] or 255,
			fallback[3] or 255,
			fallback[4] or 255,
		}
	end

	return { 255, 255, 255, 255 }
end

Utils.set_style_color = function (target, color)
	if not target or not color then
		return
	end

	target[1] = color[1]
	target[2] = color[2]
	target[3] = color[3]
	target[4] = color[4]
end

local function values_equal(left, right)
	if left == right then
		return true
	end
	if type(left) ~= "table" or type(right) ~= "table" then
		return false
	end

	for key, value in pairs(left) do
		if not values_equal(value, right[key]) then
			return false
		end
	end
	for key in pairs(right) do
		if left[key] == nil then
			return false
		end
	end

	return true
end

Utils.values_equal = values_equal

Utils.format_summary_multi = function (values, options)
	if type(values) ~= "table" or #values == 0 then
		return mod:localize("crosshair_genius_multi_any")
	end

	local first_id = values[1]
	local first_name = tostring(first_id)

	if type(options) == "table" then
		for i = 1, #options do
			if options[i].id == first_id then
				first_name = options[i].display_name or options[i].name or first_id

				break
			end
		end
	end

	if #values == 1 then
		return first_name
	end

	return string.format("%s +%d", first_name, #values - 1)
end

local INTERNAL_SOURCE = "CrosshairGenius"

local function resolve_mod_display_name(source)
	if type(source) ~= "string" or source == "" then
		return tostring(source or "")
	end

	local source_mod = type(get_mod) == "function" and get_mod(source) or nil

	if source_mod then
		local readable_name = type(source_mod.get_readable_name) == "function" and Utils.trimmed(source_mod:get_readable_name()) or ""

		if readable_name ~= "" and readable_name ~= source then
			return readable_name
		end

		local metadata_name = type(source_mod.get_metadata) == "function" and Utils.trimmed(source_mod:get_metadata("name")) or ""

		if metadata_name ~= "" then
			return metadata_name
		end

		if readable_name ~= "" then
			return readable_name
		end
	end

	return source
end

Utils.format_source_label = function (source, is_user)
	if is_user or source == "user" then
		return mod:localize("crosshair_genius_source_user")
	end
	if source == INTERNAL_SOURCE then
		return mod:localize("crosshair_genius_source_builtin")
	end

	return resolve_mod_display_name(source)
end

local debug_getinfo = (Mods and Mods.lua and Mods.lua.debug and Mods.lua.debug.getinfo) or (debug and debug.getinfo)

Utils.registration_source = function ()
	if not debug_getinfo then
		return "unknown"
	end

	local saw_internal = false

	for level = 2, 64 do
		local info = debug_getinfo(level, "S")

		if not info then
			break
		end

		local path = type(info.source) == "string" and string.gsub(info.source, "\\", "/") or nil
		local source = path and string.match(path, "/mods/([^/]+)/scripts/")

		if source and source ~= "dmf" then
			if source ~= INTERNAL_SOURCE then
				return source
			end

			saw_internal = true
		end
	end

	return saw_internal and INTERNAL_SOURCE or "unknown"
end

return Utils
