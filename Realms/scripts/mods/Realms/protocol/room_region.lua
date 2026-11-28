local RoomRegion = {}

-- Search bit order, shared with kRegions in realms_eos.cpp. Labels are supplied
-- by the game's region_localization map; compact values are language-neutral.
RoomRegion.regions = {
	{ id = "unknown", short = "—" },
	{ id = "afr-south", short = "AF-S" },
	{ id = "ap-central", short = "AP-C" },
	{ id = "ap-north", short = "AP-N" },
	{ id = "ap-south", short = "AP-S" },
	{ id = "eu", short = "EU" },
	{ id = "hk", short = "HK" },
	{ id = "mei", short = "CSA" },
	{ id = "sa", short = "SA" },
	{ id = "us-east", short = "NA-E" },
	{ id = "us-west", short = "NA-W" },
}
RoomRegion.UNKNOWN = "unknown"

local by_id = {}
for index, region in ipairs(RoomRegion.regions) do
	by_id[region.id] = { index = index, short = region.short }
end

function RoomRegion.index (id)
	local region = by_id[id]
	return region and region.index or nil
end

function RoomRegion.normalize (id)
	return by_id[id] and id or RoomRegion.UNKNOWN
end

function RoomRegion.short_name (id)
	return by_id[RoomRegion.normalize(id)].short
end

return RoomRegion
