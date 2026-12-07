local mod = get_mod("RememberServerLocation")
local BackendUtilities = require("scripts/foundation/managers/backend/utilities/backend_utilities")
local Promise = require("scripts/foundation/utilities/promise")
local RegionLatencyService = require("scripts/managers/data_service/services/region_latency_service")
local RegionLocalizationMappings = require("scripts/settings/backend/region_localization")

mod.memory = mod:persistent_table("memory")

local function save_region()
	local region = BackendUtilities.prefered_mission_region
	if region and region ~= "" and region ~= mod:get("saved_server_location") then
		mod:info("save server region " .. region)
		mod:set("saved_server_location", region)
	end
end

local function fetch_regions()
	Promise.until_true(function ()
		return Managers.backend
			and Managers.backend:authenticated()
			and Managers.data_service
			and Managers.data_service.region_latency
	end):next(function ()
		mod:info("start fetching regions")
		Managers.data_service.region_latency:fetch_regions_latency():next(function (regions_latency)
			if not regions_latency then
				return
			end
			mod.memory.regions_latency = regions_latency
			if mod:is_enabled() then
				local saved_server_location = mod:get("saved_server_location")
				if saved_server_location and regions_latency[saved_server_location] then
					if BackendUtilities.prefered_mission_region ~= saved_server_location then
						BackendUtilities.prefered_mission_region = saved_server_location
						mod:info("load server region " .. saved_server_location)
					end
				else
					save_region()
				end
			end
		end)
	end)
end

mod.on_all_mods_loaded = function ()
	local saved_server_location = mod:get("saved_server_location") or ""
	if saved_server_location ~= "" and not RegionLocalizationMappings[saved_server_location] then
		mod:info("clear unknown server region " .. saved_server_location)
		saved_server_location = ""
		mod:set("saved_server_location", saved_server_location)
	end
	if mod:is_enabled() then
		BackendUtilities.prefered_mission_region = saved_server_location
	end
	if not mod.memory.regions_latency then
		fetch_regions()
	end
end

mod:hook_safe(RegionLatencyService, "set_prefered_mission_region", function (self, value)
	save_region()
end)
