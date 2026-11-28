local mod = get_mod("Realms")
local RoomDifficulty = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_difficulty")
local RoomRegion = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_region")
local RoomName = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_name")
local RoomMetadata = {}

local SCHEMA_VERSION = 1
-- EOS_LOBBYMODIFICATION_MAX_ATTRIBUTES / MAX_ATTRIBUTE_LENGTH (SDK key length).
-- Mirror REALMS_EOS_ROOM_* in darktide_realms.h; CODE and PUBLIC reserve two attributes.
local MAX_ATTRIBUTES = 64 - 2
local MAX_KEY_SIZE = 64
local MAX_VALUE_SIZE = 900 -- Realms advertisement budget, not an SDK search/string-value limit.
local MAX_PAYLOAD_SIZE = MAX_ATTRIBUTES * (MAX_KEY_SIZE + MAX_VALUE_SIZE + 2) -- key TAB value LF.
local MAX_MISSION_ID_SIZE = 256 -- REALMS_EOS_MISSION_ID_MAX_BYTES; application ID contract.
local MAX_INTEGER = 2147483647
local MAX_PLAYERS = 255
local MAX_TAG_SIZE = 64
local MAX_ENCODED_TAG_SIZE = 4 * math.ceil(MAX_TAG_SIZE / 3)

local TEXT_FIELDS = {
	ROOM_ID = "room_id",
	STEAM_ID = "steam_id",
	MISSION = "mission_name",
	CIRCUMSTANCE = "circumstance_name",
	PHASE = "phase",
}
local NUMBER_FIELDS = {
	CHALLENGE = "challenge",
	RESISTANCE = "resistance",
	HAVOC_RANK = "havoc_rank",
}
local PROTOCOL_FIELDS = {
	SESSION_PROTOCOL = "session_protocol",
	NATIVE_WIRE = "native_wire",
}
local SUMMARY_CONTEXT = {
	mission_name = true,
	challenge = true,
	resistance = true,
	circumstance_name = true,
	havoc_rank = true,
}
local PRIORITY_CONTEXT = { side_mission = true, havoc_circumstances = true }

local function finite(value)
	return type(value) == "number" and value > -math.huge and value < math.huge
end

local function integer_in_range(value, min, max)
	return finite(value) and value >= min and value <= max and value % 1 == 0
end

local function valid_utf8(value)
	local i = string.find(value, "[\128-\255]")

	while i do
		local first, second = string.byte(value, i, i + 1)
		local size = first < 224 and 2 or first < 240 and 3 or 4

		if first < 194 or first > 244 or not second
			or second < (first == 224 and 160 or first == 240 and 144 or 128)
			or second > (first == 237 and 159 or first == 244 and 143 or 191)
		then
			return false
		end

		for j = i + 2, i + size - 1 do
			local byte = string.byte(value, j)

			if not byte or byte < 128 or byte > 191 then
				return false
			end
		end

		i = string.find(value, "[\128-\255]", i + size)
	end

	return true
end

local function printable_utf8(value)
	return not string.find(value, "[%z\1-\31\127]") and not string.find(value, "\194[\128-\159]") and valid_utf8(value)
end

local function valid_wire_value(value)
	return not string.find(value, "[%z\t\r\n]") and valid_utf8(value)
end

local function valid_code(value, max_size)
	return type(value) == "string" and #value > 0 and #value <= max_size
		and not string.find(value, "[%z\1-\31\127]") and valid_utf8(value)
end

function RoomMetadata.valid_mission_filter_id(value)
	return valid_code(value, MAX_MISSION_ID_SIZE) and printable_utf8(value) and not string.find(value, ";", 1, true)
end

function RoomMetadata.valid_protocol_version(value)
	return integer_in_range(value, 1, MAX_INTEGER)
end

local function valid_summary(data)
	local steam_id = data.steam_id

	return valid_code(data.room_id, 128) and valid_code(data.mission_name, MAX_MISSION_ID_SIZE) and valid_code(data.phase, 64)
		and (data.circumstance_name == nil or valid_code(data.circumstance_name, MAX_VALUE_SIZE))
		and (steam_id == nil or type(steam_id) == "string" and #steam_id >= 17 and #steam_id <= 20 and string.match(steam_id, "^[0-9]+$"))
		and integer_in_range(data.players, 0, MAX_PLAYERS) and integer_in_range(data.max_players, 1, MAX_PLAYERS)
		and type(data.password_required) == "boolean" and type(data.joinable) == "boolean"
end

local function byte_order(a, b)
	for i = 1, math.min(#a, #b) do
		local left, right = string.byte(a, i), string.byte(b, i)

		if left ~= right then
			return left < right
		end
	end

	return #a < #b
end

local function array_size(value)
	if type(value) ~= "table" or getmetatable(value) ~= nil then
		return nil
	end

	local count, last = 0, 0

	for key in next, value do
		if not integer_in_range(key, 1, MAX_INTEGER) then
			return nil
		end

		count, last = count + 1, math.max(last, key)
	end

	return count == last and count or nil
end

local function valid_tag(tag)
	return type(tag) == "string" and #tag > 0 and #tag <= MAX_TAG_SIZE and not string.find(tag, "[\r\n]")
end

-- Check types CJSON may otherwise coerce or accept, and stop walking a field
-- once even a lower bound on its encoded size exceeds the entire value budget.
local function json_budget(value, budget, visiting)
	local kind = type(value)

	if kind == "string" then
		if #value + 2 <= budget and valid_utf8(value) then
			return budget - #value - 2
		end
	elseif kind == "table" then
		if budget < 2 or visiting[value] then
			return nil
		end

		visiting[value], budget = true, budget - 2

		for key, child in next, value do
			if type(key) == "string" then
				budget = json_budget(key, budget - 1, visiting)
			elseif not finite(key) then
				return nil
			end

			budget = budget and json_budget(child, budget, visiting)
			if not budget then
				return nil
			end
		end

		visiting[value] = nil
		return budget
	elseif budget >= 1 and (finite(value) or kind == "boolean" or value == cjson.null) then
		return budget - 1
	end
end

local function encode_context_field(key, value)
	local budget = type(key) == "string" and json_budget(key, MAX_VALUE_SIZE - 3, {})

	if not budget or not json_budget(value, budget, {}) then
		return nil
	end

	local ok, fragment = pcall(function()
		return cjson.encode(key) .. ":" .. cjson.encode(value)
	end)

	if ok and #fragment + 2 <= MAX_VALUE_SIZE and valid_wire_value(fragment) then
		return fragment
	end
end

local function encode_context(context, summary)
	if type(context) ~= "table" then
		return "{}", context == nil
	end

	local fields, size, complete = {}, 1, true

	for key, value in next, context do
		if not (SUMMARY_CONTEXT[key] and summary[key] ~= nil) then
			local fragment = encode_context_field(key, value)

			if fragment then
				fields[#fields + 1] = { key = key, fragment = fragment }
				size = size + #fragment + 1
			else
				complete = false
			end
		end
	end

	if size > MAX_VALUE_SIZE then
		-- Keep priority fields first; evict the largest fields within each group.
		table.sort(fields, function(a, b)
			if PRIORITY_CONTEXT[a.key] ~= PRIORITY_CONTEXT[b.key] then
				return not PRIORITY_CONTEXT[a.key]
			end
			if #a.fragment ~= #b.fragment then
				return #a.fragment > #b.fragment
			end
			return byte_order(a.key, b.key)
		end)

		local kept = {}
		for _, field in ipairs(fields) do
			if size > MAX_VALUE_SIZE then
				size = size - #field.fragment - 1
			else
				kept[#kept + 1] = field
			end
		end
		fields, complete = kept, false
	end

	table.sort(fields, function(a, b) return byte_order(a.key, b.key) end)

	local fragments = {}
	for i, field in ipairs(fields) do
		fragments[i] = field.fragment
	end

	return "{" .. table.concat(fragments, ",") .. "}", complete
end

local function encode_compat(input)
	local count = array_size(input)
	if not count then
		return nil
	end

	local tags, seen = {}, {}
	for i = 1, count do
		local tag = input[i]

		if not valid_tag(tag) or seen[tag] then
			return nil
		end
		tags[i], seen[tag] = tag, true
	end

	table.sort(tags, byte_order)

	local entries, size = {}, 2
	for i, tag in ipairs(tags) do
		local entry = printable_utf8(tag) and cjson.encode(tag) or ('{"base64":"' .. string.encode_base64(tag) .. '"}')

		size = size + #entry + (i == 1 and 0 or 1)
		if size > MAX_VALUE_SIZE then
			break
		end
		entries[i] = entry
	end

	return "[" .. table.concat(entries, ",") .. "]", tostring(count)
end

local function bool_wire(value)
	return value and "1" or "0"
end

function RoomMetadata.encode(data)
	if type(data) ~= "table" or not valid_summary(data) then
		return nil, "Realms room metadata fields are invalid"
	end

	local attrs = {
		ROOM_SCHEMA = tostring(SCHEMA_VERSION),
		ROOM_NAME = RoomName.normalize(data.room_name),
		PLAYERS = string.format("%d", data.players),
		MAX_PLAYERS = string.format("%d", data.max_players),
		PASSWORD_REQUIRED = bool_wire(data.password_required),
		JOINABLE = bool_wire(data.joinable),
		REGION = RoomRegion.normalize(data.region),
	}

	for attr, field in pairs(TEXT_FIELDS) do
		attrs[attr] = data[field]
	end
	for attr, field in pairs(NUMBER_FIELDS) do
		local value = data[field]

		if value ~= nil then
			if not finite(value) then
				return nil, "Realms room metadata has an invalid numeric mission field"
			end
			attrs[attr] = string.format("%.17g", value)
		end
	end

	if RoomDifficulty.group_index(data.difficulty_group) then
		attrs.DIFFICULTY_GROUP = data.difficulty_group
	end
	for attr, field in pairs(PROTOCOL_FIELDS) do
		local value = data[field]

		if RoomMetadata.valid_protocol_version(value) then
			attrs[attr] = string.format("%d", value)
		end
	end

	local context, complete = encode_context(rawget(data, "mission_context"), data)
	local ok, compat, count = pcall(encode_compat, rawget(data, "compat_tags"))

	if not ok or not compat then
		return nil, "Realms room metadata compatibility tags are invalid"
	end

	attrs.CTX, attrs.CTX_COMPLETE, attrs.COMPAT, attrs.COMPAT_COUNT = context, bool_wire(complete), compat, count

	local keys, lines = {}, {}
	for key in pairs(attrs) do
		keys[#keys + 1] = key
	end

	table.sort(keys, byte_order)
	for i, key in ipairs(keys) do
		lines[i] = key .. "\t" .. attrs[key] .. "\n"
	end

	return table.concat(lines)
end

local function parse_integer(value)
	if value and (value == "0" or string.match(value, "^[1-9][0-9]*$")) then
		return tonumber(value)
	end
end

local function parse_bool(value)
	if value == "1" then
		return true
	elseif value == "0" then
		return false
	end
end

local function decode_json(value, opening)
	if value and string.match(value, "^ *(.)") == opening then
		local ok, decoded = pcall(cjson.decode, value)

		if ok and type(decoded) == "table" then
			return decoded
		end
	end
end

local function decode_context(attrs, summary)
	local context = decode_json(attrs.CTX, "{")
	local complete = context ~= nil and attrs.CTX_COMPLETE == "1"

	context = context or {}
	for key, value in next, context do
		if not json_budget(key, MAX_VALUE_SIZE, {}) or not json_budget(value, MAX_VALUE_SIZE, {}) then
			context[key], complete = nil, false
		end
	end
	for key in pairs(SUMMARY_CONTEXT) do
		if summary[key] ~= nil then
			context[key] = summary[key]
		end
	end

	return context, complete
end

local function decode_tag(entry)
	if type(entry) == "string" then
		return printable_utf8(entry) and entry or nil
	end
	if type(entry) ~= "table" then
		return nil
	end

	local value = entry.base64
	if type(value) ~= "string" or #value > MAX_ENCODED_TAG_SIZE or #value % 4 ~= 0
		or not string.match(value, "^[A-Za-z0-9+/]+=?=?$")
	then
		return nil
	end
	for key in next, entry do
		if key ~= "base64" then
			return nil
		end
	end

	local decoded = string.decode_base64(value)
	if type(decoded) == "string" and not printable_utf8(decoded) and string.encode_base64(decoded) == value then
		return decoded
	end
end

local function decode_tags(json)
	local entries = decode_json(json, "[")
	local size = array_size(entries)
	if not size then
		return nil
	end

	local tags, seen = {}, {}
	for i = 1, size do
		local tag = decode_tag(entries[i])

		if not valid_tag(tag) or seen[tag] then
			return nil
		end
		tags[i], seen[tag] = tag, true
	end

	return tags
end

function RoomMetadata.decode(packet)
	if type(packet) ~= "string" or #packet == 0 or #packet > MAX_PAYLOAD_SIZE or string.sub(packet, -1) ~= "\n" then
		return nil, "Realms room metadata packet size or framing is invalid"
	end

	local attrs, attributes = {}, 0
	for line in string.gmatch(packet, "([^\n]*)\n") do
		local key, value = string.match(line, "^([A-Z][A-Z0-9_]*)\t(.*)$")

		attributes = attributes + 1
		if attributes > MAX_ATTRIBUTES or not key or #key > MAX_KEY_SIZE or #value > MAX_VALUE_SIZE or not valid_wire_value(value) then
			return nil, "Realms room metadata has an invalid EOS attribute or too many attributes"
		end
		if attrs[key] ~= nil then
			return nil, "Realms room metadata has a duplicate attribute"
		end

		attrs[key] = value
	end

	if attrs.ROOM_SCHEMA ~= tostring(SCHEMA_VERSION) then
		return nil, "Realms room metadata schema is missing or unsupported"
	end

	local summary = {
		schema = SCHEMA_VERSION,
		room_name = RoomName.normalize(attrs.ROOM_NAME),
		players = parse_integer(attrs.PLAYERS),
		max_players = parse_integer(attrs.MAX_PLAYERS),
		password_required = parse_bool(attrs.PASSWORD_REQUIRED),
		joinable = parse_bool(attrs.JOINABLE),
		region = RoomRegion.normalize(attrs.REGION),
	}
	for attr, field in pairs(TEXT_FIELDS) do
		summary[field] = attrs[attr]
	end
	for attr, field in pairs(NUMBER_FIELDS) do
		if attrs[attr] ~= nil then
			local value = tonumber(attrs[attr])

			if not finite(value) then
				return nil, "Realms room metadata has an invalid numeric mission attribute"
			end
			summary[field] = value
		end
	end

	if not valid_summary(summary) then
		return nil, "Realms room metadata fields are invalid"
	end

	if RoomDifficulty.group_index(attrs.DIFFICULTY_GROUP) then
		summary.difficulty_group = attrs.DIFFICULTY_GROUP
	end
	for attr, field in pairs(PROTOCOL_FIELDS) do
		local value = parse_integer(attrs[attr])

		if RoomMetadata.valid_protocol_version(value) then
			summary[field] = value
		end
	end

	local context, context_complete = decode_context(attrs, summary)
	summary.mission_context, summary.context_complete = context, context_complete
	if valid_code(context.side_mission, MAX_VALUE_SIZE) then
		summary.side_mission = context.side_mission
	end

	local circumstances = context.havoc_circumstances
	local size = array_size(circumstances)
	if size then
		for i = 1, size do
			if not valid_code(circumstances[i], 256) or not printable_utf8(circumstances[i]) then
				size = nil
				break
			end
		end
		if size then
			summary.havoc_circumstances = circumstances
		end
	end

	local ok, tags = pcall(decode_tags, attrs.COMPAT)
	tags = ok and tags or nil
	local count = parse_integer(attrs.COMPAT_COUNT)
	if not integer_in_range(count, tags and #tags or 0, MAX_INTEGER) then
		count = nil
	end
	summary.compat = { tags = tags or {}, count = count, complete = tags ~= nil and #tags == count }

	return summary
end

RoomMetadata.SCHEMA_VERSION = SCHEMA_VERSION
RoomMetadata.MAX_PAYLOAD_SIZE = MAX_PAYLOAD_SIZE

return RoomMetadata
