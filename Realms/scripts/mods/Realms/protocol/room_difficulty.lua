local DangerSettings = require("scripts/settings/difficulty/danger_settings")
local RoomDifficulty = {}

-- Protocol vocabulary and bit order, not a copy of the game's difficulty configuration.
local GROUPS = {
	"uprising", "malice", "heresy", "damnation", "auric",
	"havoc_1_29", "havoc_30_34", "havoc_35_39", "havoc_40_plus", "nonstandard",
}
local INDEX_BY_GROUP = {}
for index, group in ipairs(GROUPS) do
	INDEX_BY_GROUP[group] = index
end

-- Lobby filter ranges chosen for Realms; these are not game difficulty thresholds.
local HAVOC_RANGES = {
	{ min_rank = 40, group = "havoc_40_plus" },
	{ min_rank = 35, group = "havoc_35_39" },
	{ min_rank = 30, group = "havoc_30_34" },
	{ min_rank = 1, group = "havoc_1_29" },
}

function RoomDifficulty.group_index(group)
	return type(group) == "string" and INDEX_BY_GROUP[group] or nil
end

local function valid_index(value)
	return type(value) == "number" and value >= 1 and value < math.huge and value % 1 == 0
end

function RoomDifficulty.classify(challenge, resistance, has_havoc_data, rank)
	if has_havoc_data then
		if not valid_index(rank) then
			return nil
		end
		for _, range in ipairs(HAVOC_RANGES) do
			if rank >= range.min_rank then
				return range.group
			end
		end
		return nil
	end

	if not valid_index(challenge) or not valid_index(resistance) then
		return nil
	end
	for _, level in ipairs(DangerSettings.danger_levels) do
		if challenge == level.challenge and resistance == level.resistance and INDEX_BY_GROUP[level.name] then
			return level.name
		end
	end

	return "nonstandard"
end

return RoomDifficulty
