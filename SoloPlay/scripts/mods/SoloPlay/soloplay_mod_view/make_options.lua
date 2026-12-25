local mod = get_mod("SoloPlay")
local settings = mod.settings
local flags = require("scripts/settings/expeditions/expedition_mission_flags")
local CircumstanceTemplates = require("scripts/settings/circumstance/circumstance_templates")

local options = {}

local function option(id, name, description)
	return {
		id = id,
		display_name = name,
		description = description,
	}
end

local function catalog(order, names, first, descriptions, allowed)
	local result = first and { option("default", first) } or {}
	for _, id in ipairs(settings.order[order]) do
		if not allowed or allowed[id] then
			result[#result + 1] = option(id, names[id] or id, descriptions and descriptions[id])
		end
	end
	return result
end

function options.normal_mission()
	return catalog("missions", settings.loc.missions)
end

function options.havoc_mission()
	return catalog("havoc_missions", settings.loc.missions)
end

function options.mortis_island()
	local result = { option("default", Localize("loc_randomize")) }
	for _, id in ipairs(settings.order.mortis_islands) do
		local key = "mortis_island_desc_" .. id
		local desc = mod:localize(key)
		if desc == "<" .. key .. ">" then
			desc = nil
		end
		result[#result + 1] = option(id, settings.loc.mortis_islands[id] or id, desc)
	end
	return result
end

function options.normal_side_mission()
	return catalog("side_missions", settings.loc.side_missions, mod:localize("default_text_none"))
end

function options.campaign_name()
	local result = {}
	for _, campaign in ipairs(settings.campaigns.list) do
		result[#result + 1] = option(campaign.id, settings.campaigns.display_name(campaign.id))
	end
	return result
end

function options.campaign_mission(current)
	local result = {}
	local campaign = settings.campaigns.get_campaign(current.campaign_name)
	if not campaign then
		return result
	end
	for _, chapter in ipairs(campaign.missions) do
		local circumstance = chapter.circumstance_name
		local ui = CircumstanceTemplates[circumstance].ui
		local mission_name = settings.loc.missions[chapter.mission_name]
		local description = ui.description and Localize(ui.description)
		result[#result + 1] = option(
			circumstance,
			string.format("%02d. %s", chapter.number, Localize(ui.display_name)),
			description and string.format("%s\n\n%s", mission_name, description) or mission_name
		)
	end
	return result
end

function options.normal_circumstance(current)
	return catalog(
		"circumstances",
		settings.loc.circumstances,
		mod:localize("default_text_none"),
		settings.description.circumstances,
		settings.lookup.circumstances_of_missions[current.normal_mission]
	)
end

for _, page in ipairs({ "normal", "havoc" }) do
	options[page .. "_mission_giver"] = function (current)
		return catalog(
			"mission_givers",
			settings.loc.mission_givers,
			mod:localize("default_text"),
			nil,
			settings.lookup.mission_givers_of_missions[current[page .. "_mission"]]
		)
	end
end

function options.havoc_faction()
	local result = {}
	for _, id in ipairs(settings.order.havoc_factions) do
		result[#result + 1] = option(id, mod:localize("havoc_faction_" .. id))
	end
	return result
end

for _, spec in ipairs({
	{ "havoc_circumstances", "havoc_circumstances" },
	{ "havoc_theme_circumstance", "havoc_theme_circumstances" },
	{ "havoc_difficulty_circumstance", "havoc_difficulty_circumstances" },
}) do
	options[spec[1]] = function ()
		local result = spec[1] == "havoc_circumstances" and {}
			or { option("default", mod:localize("default_text_none")) }
		for _, id in ipairs(settings.order[spec[2]]) do
			result[#result + 1] = option(
				id,
				settings.loc.havoc_circumstances[id] or settings.loc.circumstances[id] or id,
				settings.description.havoc_circumstances[id] or settings.description.circumstances[id]
			)
		end
		return result
	end
end

function options.exp_daytime()
	return {
		option("default", mod:localize("default_text")),
		option("dark", Localize(flags.theme_01.ui.display_string)),
		option("dawn", Localize(flags.theme_02.ui.display_string)),
	}
end

function options.exp_store()
	local catalog_items = mod.expedition_config and mod.expedition_config.STORE_CATALOG or {}
	local pickups = require("scripts/settings/pickup/pickups").by_name
	local result = {}
	for _, spec in ipairs(catalog_items) do
		local id = spec.id
		local pickup = pickups[id]
		if pickup or id == "health_station" then
			local name = pickup and Localize(pickup.description) or Localize("loc_health_station")
			result[#result + 1] = option(id, name, pickup and pickup.extra_description)
		end
	end
	return result
end

local function intel(prefix, entries)
	local result = {}
	for _, item in ipairs(entries) do
		local key = "loc_expeditions_modifier_" .. prefix .. "_" .. item[2]
		result[#result + 1] = option(item[1], Localize(key), key .. "_description")
	end
	return result
end

function options.exp_env()
	return intel(
		"environment",
		{ { "tornado", "sand_vortex" }, { "storm", "lightning_storm" }, { "flies", "necro_flies" } }
	)
end

function options.exp_heretic()
	return intel(
		"enemy",
		{ { "dogs", "hunting_grounds" }, { "rotarm", "rotten_armour" }, { "blight", "blight_spreads" } }
	)
end

return options
