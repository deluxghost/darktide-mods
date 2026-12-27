local mod = get_mod("SoloPlay")
local CampaignSettings = require("scripts/settings/campaign/campaign_settings")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local CircumstanceTemplates = require("scripts/settings/circumstance/circumstance_templates")
local Promise = require("scripts/foundation/utilities/promise")

local RETRY_DELAY = 5

local catalog = {
	list = {},
}
local campaigns_by_id = {}
local chapters_by_circumstance = {}
local pending
local stopped = false

local function compare_chapter_numbers(a, b)
	return a.number < b.number
end

local function read_campaigns(service)
	local campaigns = {}
	local campaign_lookup = {}
	local chapter_lookup = {}
	for _, entry in ipairs(service:get_campaigns_data()) do
		local campaign = { id = entry.id, missions = {} }
		for _, mission in ipairs(entry.missions or {}) do
			local circumstance = mission.circumstance and mission.circumstance[1]
			local giver = mission.missionGiver and mission.missionGiver[1]
			local number = service:index_in_campaign("mission", mission.mission, mission.category, entry.id)
			if number and MissionTemplates[mission.mission] and CircumstanceTemplates[circumstance] and giver then
				local chapter = {
					campaign_id = entry.id,
					number = number,
					mission_name = mission.mission,
					circumstance_name = circumstance,
					mission_giver_vo_override = giver,
				}
				campaign.missions[#campaign.missions + 1] = chapter
				for _, name in ipairs(mission.circumstance) do
					chapter_lookup[name] = chapter
				end
			end
		end
		table.sort(campaign.missions, compare_chapter_numbers)
		if #campaign.missions > 0 then
			campaigns[#campaigns + 1] = campaign
			campaign_lookup[campaign.id] = campaign
		end
	end
	if #campaigns == 0 then
		error("Campaign data is empty")
	end

	catalog.list = campaigns
	campaigns_by_id = campaign_lookup
	chapters_by_circumstance = chapter_lookup
end

local function fetch_campaigns(service, account_id, character_id)
	if stopped then
		return
	end
	pending = service:fetch_player_journey_data(account_id, character_id, false):next(function ()
		if stopped then
			return
		end
		read_campaigns(service)
		pending = nil
		if catalog.on_loaded then
			catalog.on_loaded()
		end
	end):catch(function (err)
		if stopped then
			return
		end
		mod:warning("Could not load campaigns: %s", tostring(err))
		pending = Promise.delay(RETRY_DELAY):next(function ()
			fetch_campaigns(service, account_id, character_id)
		end)
	end)
end

function catalog.load(character_id)
	if stopped or pending or #catalog.list > 0 then
		return
	end
	if not Managers.backend or not Managers.backend:authenticated() then
		return
	end
	if not Managers.player or not Managers.data_service then
		return
	end

	local player = Managers.player:local_player_safe(1)
	local service = Managers.data_service.mission_board
	if not player or not service then
		return
	end

	local account_id = player:account_id()
	character_id = character_id or player:character_id()
	if account_id and character_id then
		fetch_campaigns(service, account_id, character_id)
	end
end

function catalog.destroy()
	stopped = true
	if pending then
		pending:cancel()
		pending = nil
	end
end

function catalog.get_campaign(id)
	return campaigns_by_id[id] or catalog.list[1]
end

function catalog.get_chapter(campaign_id, circumstance_name)
	local campaign = catalog.get_campaign(campaign_id)
	if not campaign then
		return nil
	end

	local chapter = chapters_by_circumstance[circumstance_name]
	if chapter and chapter.campaign_id == campaign.id then
		return chapter
	end
	return campaign.missions[1]
end

function catalog.find_circumstance(name)
	return chapters_by_circumstance[name]
end

function catalog.display_name(campaign_id)
	local settings = CampaignSettings[campaign_id]
	return settings and Localize(settings.display_name) or campaign_id
end

return catalog
