local mod = get_mod("Realms")
local RoomDifficulty = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_difficulty")
local RoomMetadata = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_metadata")
local RoomRegion = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_region")
local RoomSearch = {}

local function array_size(values)
	if values == nil then
		return 0
	end
	if type(values) ~= "table" or getmetatable(values) ~= nil then
		return nil
	end

	local size, last = 0, 0
	for key in next, values do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return nil
		end
		size, last = size + 1, math.max(last, key)
	end

	return size == last and size or nil
end

local function mission_list(values, skip)
	local count = array_size(values)
	if not count then
		return nil, "Realms room search mission filter must be an array"
	end

	local missions, seen = {}, {}
	for i = 1, count do
		local id = values[i]
		if not RoomMetadata.valid_mission_filter_id(id) then
			return nil, "Realms room search contains an invalid mission ID"
		end
		if not seen[id] and not (skip and skip[id]) then
			missions[#missions + 1], seen[id] = id, true
		end
	end

	return missions, seen
end

function RoomSearch.encode(filters)
	if filters == nil then
		filters = {}
	elseif type(filters) ~= "table" or getmetatable(filters) ~= nil then
		return nil, "Realms room search filters must be a table"
	end

	local password_required = filters.password_required
	if password_required ~= nil and type(password_required) ~= "boolean" then
		return nil, "Realms room search password filter must be a boolean"
	end

	local include_other = filters.include_other_missions
	if include_other ~= nil and type(include_other) ~= "boolean" then
		return nil, "Realms room search other-missions filter must be a boolean"
	end

	local missions, selected = mission_list(filters.mission_ids)
	if not missions then
		return nil, selected
	end
	if include_other then
		if filters.known_mission_ids == nil then
			return nil, "Realms room search requires the known mission IDs when including other missions"
		end

		-- Selected regular missions and all other missions are the complement
		-- of the known missions the caller did not select.
		local excluded, mission_error = mission_list(filters.known_mission_ids, selected)
		if not excluded then
			return nil, mission_error
		end
		missions = excluded
	end

	local mission_ids = table.concat(missions, ";")
	-- Do not apply the advertisement value budget to an ANYOF/NOTANYOF query.
	-- EOS validates its own search parameters; failures follow the normal search error path.

	local difficulty_groups = filters.difficulty_groups
	local difficulty_count = array_size(difficulty_groups)
	if not difficulty_count then
		return nil, "Realms room search difficulty filter must be an array"
	end

	local mask, seen_groups = 0, {}
	for i = 1, difficulty_count do
		local index = RoomDifficulty.group_index(difficulty_groups[i])
		if not index then
			return nil, "Realms room search contains an invalid difficulty group"
		end
		if not seen_groups[index] then
			mask = mask + 2 ^ (index - 1)
			seen_groups[index] = true
		end
	end

	local region_count = array_size(filters.regions)
	if not region_count then
		return nil, "Realms room search region filter must be an array"
	end
	local region_mask, seen_regions = 0, {}
	for i = 1, region_count do
		local index = RoomRegion.index(filters.regions[i])
		if not index then
			return nil, "Realms room search contains an invalid region"
		end
		if not seen_regions[index] then
			region_mask = region_mask + 2 ^ (index - 1)
			seen_regions[index] = true
		end
	end

	return {
		region_mask = region_mask,
		password_required = password_required == nil and -1 or (password_required and 1 or 0),
		mission_ids = mission_ids,
		mission_exclude = include_other and 1 or 0,
		difficulty_mask = mask,
	}
end

return RoomSearch
