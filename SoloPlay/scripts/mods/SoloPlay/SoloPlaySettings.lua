local mod = get_mod("SoloPlay")
local MutatorTemplates = require("scripts/settings/mutator/mutator_templates")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local CircumstanceTemplates = require("scripts/settings/circumstance/circumstance_templates")
local ExpeditionCircumstanceTemplate = require("scripts/settings/circumstance/templates/expeditions_circumstance_template")
local HavocCircumstanceTemplate = require("scripts/settings/circumstance/templates/havoc_circumstance_template")
local MissionObjectiveTemplates = require("scripts/settings/mission_objective/mission_objective_templates")
local MissionGiverVoSettings = require("scripts/settings/dialogue/mission_giver_vo_settings")
local DialogueSpeakerVoiceSettings = require("scripts/settings/dialogue/dialogue_speaker_voice_settings")
local HavocSettings = require("scripts/settings/havoc_settings")
local CampaignSettings = require("scripts/settings/campaign/campaign_settings")
local HordesModeSettings = require("scripts/settings/hordes_mode_settings")
local havoc_modifier_template = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/havoc_modifier_template")

local TRAINING_GROUND = "tg_shooting_range"
local MORTIS_TRIALS = "psykhanium"
local TWINS_MISSION = "km_enforcer_twins"

local objectives_denylist = {
	"hub",
	"onboarding",
	"training_grounds",
}
local circumstance_denylist = {
	"dummy",
}
local havoc_mission_denylist = {
	TWINS_MISSION,
}
local circumstance_prefer_list = {
	loc_circumstance_hunting_grounds_title = "hunting_grounds_01",
	loc_circumstance_dummy_more_resistance_title = "more_resistance_01",
	loc_circumstance_dummy_less_resistance_title = "less_resistance_01",
	loc_circumstance_darkness_title = "darkness_01",
	loc_circumstance_nurgle_manifestation_title = "heretical_disruption_01",
	loc_circumstance_waves_of_specials_more_resistance_title = "waves_of_specials_more_resistance_01",
	loc_havoc_enemies_corrupted_name = "mutator_havoc_enemies_corrupted",
	loc_circumstance_stolen_rations_destroy_default_title = "rations_destroy",
	loc_circumstance_stolen_rations_destroy_increased_resistance_title = "rations_destroy_more_res",
	loc_circumstance_stolen_rations_destroy_waves_of_specials_title = "rations_destroy_waves_spec",
	loc_circumstance_stolen_rations_destroy_hunting_grounds_title = "rations_destroy_hunt_grou",
}
local circumstance_format_group = {
	high_flash_mission = "format_auric",
}
local havoc_themes = {
	"darkness",
	"ventilation_purge",
	"toxic_gas",
	"ember",
}
local havoc_circumstances_per_theme = {
	darkness = {
		"darkness_01",
		"darkness_hunting_grounds_01",
	},
	ventilation_purge = {
		"ventilation_purge_01",
		"ventilation_purge_with_snipers_01",
	},
	toxic_gas = {
		"toxic_gas_01",
		"toxic_gas_cultist_grenadier",
	},
	ember = {
		"ember_01_havoc",
	},
}
local campaign_circumstances = {
	["player-journey"] = {
		player_journey_01 = 1,
		player_journey_02 = 2,
		player_journey_03 = 3,
		player_journey_04 = 4,
		player_journey_05 = 5,
		player_journey_06_B = 6,
		player_journey_06_A = 7,
		player_journey_07_B = 8,
		player_journey_07_A = 9,
		player_journey_08 = 10,
		player_journey_09 = 11,
		player_journey_010 = 12,
		player_journey_011_A = 13,
		player_journey_012_A = 14,
		player_journey_011_B = 15,
		player_journey_013_A = 16,
		player_journey_014 = 17,
	},
	["no-mans-land"] = {
		story_nomansland_01 = 1,
		story_nomansland_02 = 2,
		story_nomansland_03 = 3,
	},
	spillway = {
		story_spillway_01 = 1,
		story_spillway_02 = 2,
		story_spillway_03 = 3,
	},
}
local function get_campaign(name)
	for campaign, names in pairs(campaign_circumstances) do
		if names[name] ~= nil then
			return campaign
		end
	end
	return nil
end

local settings = {
	context_override = {
		[TWINS_MISSION] = {
			circumstance_name = {
				value = "player_journey_010",
			},
			pacing_control = {
				value = {
					activate_twins = true,
				},
			},
		},
	},
	pacing_override = {},
	loc = {
		missions = {},
		mortis_islands = {},
		side_missions = {},
		circumstances = {},
		havoc_circumstances = {},
		mission_givers = {},
		havoc_modifiers = havoc_modifier_template.loc,
	},
	order = {
		missions = {},
		mortis_islands = {},
		side_missions = {},
		circumstances = {},
		mission_givers = {},
		havoc_missions = {},
		havoc_factions = {},
		havoc_circumstances = {},
		havoc_theme_circumstances = {},
		havoc_difficulty_circumstances = {
			"mutator_increased_difficulty",
			"mutator_highest_difficulty",
		},
		havoc_modifiers = havoc_modifier_template.order,
	},
	description = {
		circumstances = {},
		havoc_circumstances = {},
	},
	lookup = {
		-- use all circumstances if nil
		circumstances_of_missions = {
			[TWINS_MISSION] = {},
		},
		-- use all mission givers if nil
		mission_givers_of_missions = {},
		theme_of_circumstances = {},
		theme_circumstances_of_havoc_missions = {},
		havoc_modifiers_max_level = havoc_modifier_template.max_level,
		virtual_havoc_modifiers = havoc_modifier_template.virtual,
		havoc_circumstances = {}
	},
	default_grudge_marks_for_rank = havoc_modifier_template.default_grudge_marks_for_rank,
	invalid_circumstances = {}
}

local function name_has_havoc_token(name)
	local padded_name = "_" .. string.lower(name) .. "_"

	return string.find(padded_name, "_havoc_", 1, true) ~= nil
end

settings.refresh = function ()
	local HAVOC_LOC = Localize("loc_havoc_name")
	local expedition_circumstances = {}

	settings.pacing_override = {}
	settings.invalid_circumstances = {}

	settings.loc.missions = {}
	settings.loc.mortis_islands = {}
	settings.loc.side_missions = {}
	settings.loc.circumstances = {}
	settings.loc.havoc_circumstances = {}
	settings.loc.mission_givers = {}

	settings.order.missions = {}
	settings.order.mortis_islands = {}
	settings.order.side_missions = {}
	settings.order.circumstances = {}
	settings.order.mission_givers = {}
	settings.order.havoc_missions = {}
	settings.order.havoc_factions = {}
	settings.order.havoc_circumstances = {}
	settings.order.havoc_theme_circumstances = {}

	settings.description.circumstances = {}
	settings.description.havoc_circumstances = {}

	settings.lookup.mission_givers_of_missions = {}
	settings.lookup.theme_of_circumstances = {}
	settings.lookup.theme_circumstances_of_havoc_missions = {}
	settings.lookup.havoc_circumstances = {}

	-- missions
	local missions_loc_array = {}
	local havoc_missions_loc_array = {}
	local produce_mission_loc_entries = function (name, mission)
		local display = Localize(mission.mission_name)
		if string.starts_with(display, "<") then
			display = name
		end
		if name == MORTIS_TRIALS or name == "exp_wastes" then
			return
		elseif name == TRAINING_GROUND then
			display = " " .. Localize("loc_training_grounds_view_display_name") .. " • " .. Localize("loc_training_grounds_view_shooting_range_text")
		end
		missions_loc_array[#missions_loc_array+1] = {
			data = name,
			localized = display,
		}
		local is_adventure = mission.mechanism_name == "adventure" and mission.game_mode_name == "coop_complete_objective" and mission.mission_type ~= "operations"
		if name == TRAINING_GROUND or (is_adventure and not table.array_contains(havoc_mission_denylist, name)) then
			havoc_missions_loc_array[#havoc_missions_loc_array+1] = {
				data = name,
				localized = display,
			}
		end
	end
	for name, mission in pairs(MissionTemplates) do
		if (not mission.objectives) or (not table.array_contains(objectives_denylist, mission.objectives)) or name == TRAINING_GROUND then
			produce_mission_loc_entries(name, mission)

			local mission_brief_vo = mission.mission_brief_vo
			if mission_brief_vo and mission_brief_vo.mission_giver_packs then
				settings.lookup.mission_givers_of_missions[name] = {}
				for mission_giver, _ in pairs(mission_brief_vo.mission_giver_packs) do
					settings.lookup.mission_givers_of_missions[name][mission_giver] = true
				end
			end

			if mission.pacing_template then
				settings.pacing_override[name] = mission.pacing_template
			end
		end
	end
	local mission_sort_function = function (a, b)
		if a.data == TRAINING_GROUND and b.data ~= TRAINING_GROUND then
			return true
		elseif a.data ~= TRAINING_GROUND and b.data == TRAINING_GROUND then
			return false
		end
		return mod.sort_function_localized(a, b)
	end
	table.sort(missions_loc_array, mission_sort_function)
	table.sort(havoc_missions_loc_array, mission_sort_function)
	for index, mission_loc in ipairs(missions_loc_array) do
		settings.loc.missions[mission_loc.data] = mission_loc.localized
		settings.order.missions[index] = mission_loc.data
	end
	for index, mission_loc in ipairs(havoc_missions_loc_array) do
		settings.order.havoc_missions[index] = mission_loc.data
	end

	-- mortis trials
	for index, island in ipairs(HordesModeSettings.island_names) do
		settings.order.mortis_islands[index] = island
		settings.loc.mortis_islands[island] = Localize(string.format("loc_horde_%s_name", island))
	end

	-- side_missions
	local side_missions_loc_array = {}
	for name, side_mission in pairs(MissionObjectiveTemplates.side_mission.objectives) do
		if side_mission.is_testable then
			local display = Localize(side_mission.header)
			if string.starts_with(display, "<") then
				display = name
			end
			side_missions_loc_array[#side_missions_loc_array+1] = {
				data = name,
				localized = display,
			}
		end
	end
	table.sort(side_missions_loc_array, mod.sort_function_localized)
	for index, side_mission_loc in ipairs(side_missions_loc_array) do
		settings.loc.side_missions[side_mission_loc.data] = side_mission_loc.localized
		settings.order.side_missions[index] = side_mission_loc.data
	end

	-- circumstance validation
	for name, circumstance in pairs(CircumstanceTemplates) do
		local mutators = circumstance.mutators
		if mutators then
			for _, mutator_name in ipairs(mutators) do
				if not MutatorTemplates[mutator_name] then
					settings.invalid_circumstances[name] = true
				end
			end
		end
	end

	-- pre-process havoc circumstances
	local havoc_circumstances_loc_fallback = {}
	local havoc_circumstances_lookup_unfiltered = {}

	for circumstance_name, circumstance in pairs(HavocCircumstanceTemplate) do
		local loc_data = HavocSettings.ui_settings.circumstances[circumstance_name]
		if loc_data then
			havoc_circumstances_loc_fallback[circumstance_name] = loc_data.title
		end
	end
	for _, circumstance_name in ipairs(HavocSettings.circumstances) do
		havoc_circumstances_lookup_unfiltered[circumstance_name] = true
	end
	for circumstance_name in pairs(HavocCircumstanceTemplate) do
		havoc_circumstances_lookup_unfiltered[circumstance_name] = true
	end
	for circumstance_name in pairs(CircumstanceTemplates) do
		if not havoc_circumstances_lookup_unfiltered[circumstance_name] and name_has_havoc_token(circumstance_name) then
			havoc_circumstances_lookup_unfiltered[circumstance_name] = true
		end
	end
	for circumstance_name in pairs(ExpeditionCircumstanceTemplate) do
		expedition_circumstances[circumstance_name] = true
	end

	-- circumstances
	local circumstance_property_map = {}
	local circumstance_reverse_map = {}
	for name, circumstance in pairs(CircumstanceTemplates) do
		local havoc_ui = HavocSettings.ui_settings.circumstances[name]
		local description = circumstance.ui and circumstance.ui.description
		settings.description.circumstances[name] = description
		settings.description.havoc_circumstances[name] = havoc_ui and havoc_ui.description or description
		if circumstance.ui then
			local deny = false
			for _, deny_entry in ipairs(circumstance_denylist) do
				if string.find(name, deny_entry, 1, true) ~= nil then
					deny = true
					break
				end
			end
			if settings.invalid_circumstances[name] then
				deny = true
			end
			local format_key = nil
			for pattern, loc_key in pairs(circumstance_format_group) do
				if string.find(name, pattern, 1, true) ~= nil then
					format_key = loc_key
					break
				end
			end
			if expedition_circumstances[name] then
				format_key = "format_expedition"
			end
			local display_name = circumstance.ui.display_name
			local campaign = get_campaign(name)
			if havoc_circumstances_loc_fallback[name] then
				display_name = havoc_circumstances_loc_fallback[name]
			elseif campaign ~= nil then
				local campaign_display = Localize(CampaignSettings[campaign].display_name)
				local campaign_order = campaign_circumstances[campaign][name] or 0
				display_name = Localize(display_name)
				if campaign_order > 0 then
					display_name = string.format("%s %02d: %s", campaign_display, campaign_order, display_name)
				else
					display_name = string.format("%s: %s", campaign_display, display_name)
				end
			end
			local is_havoc = havoc_circumstances_lookup_unfiltered[name]
			local reverse_display_name = is_havoc and string.format("%s: %s", HAVOC_LOC, display_name) or display_name
			local reverse_map_key = format_key and string.format("%s:%s", format_key, reverse_display_name) or reverse_display_name
			if not deny then
				circumstance_reverse_map[reverse_map_key] = circumstance_reverse_map[reverse_map_key] or {}
				table.insert(circumstance_reverse_map[reverse_map_key], name)
			end
			circumstance_property_map[name] = {
				deny = deny,
				format_key = format_key,
				display_name = display_name,
				reverse_map_key = reverse_map_key,
				is_havoc = is_havoc,
			}
		end
	end
	local circumstances_loc_array = {}
	for name, circumstance in pairs(CircumstanceTemplates) do
		local property = circumstance_property_map[name]
		if property then
			if not property.deny then
				local display_name = property.display_name
				local format_key = property.format_key
				local no_loc = false
				local names = circumstance_reverse_map[property.reverse_map_key] or {}
				if #names > 1 then
					if circumstance_prefer_list[display_name] ~= name then
						no_loc = true
					end
				end
				local display = display_name
				if string.starts_with(display, "loc_") then
					display = Localize(display_name)
					if no_loc or string.starts_with(display, "<") then
						display = name
					end
				end
				if format_key then
					display = mod:localize(format_key, display)
				end
				if property.is_havoc then
					settings.loc.havoc_circumstances[name] = display
					display = string.format("%s: %s", HAVOC_LOC, display)
				end
				circumstances_loc_array[#circumstances_loc_array+1] = {
					data = name,
					localized = display,
				}
			end
		end
	end
	local function sort_function_cirsumstances(a, b)
		local a_havoc, b_havoc = havoc_circumstances_lookup_unfiltered[a.data], havoc_circumstances_lookup_unfiltered[b.data]
		if a_havoc and not b_havoc then
			return false
		elseif not a_havoc and b_havoc then
			return true
		end
		return a.localized < b.localized
	end
	table.sort(circumstances_loc_array, sort_function_cirsumstances)
	for index, circumstance_loc in ipairs(circumstances_loc_array) do
		settings.loc.circumstances[circumstance_loc.data] = circumstance_loc.localized
		settings.order.circumstances[index] = circumstance_loc.data
		if havoc_circumstances_lookup_unfiltered[circumstance_loc.data] then
			settings.lookup.havoc_circumstances[circumstance_loc.data] = true
		end
	end

	-- mission_givers
	local mission_giver_reverse_map = {}
	for name, _ in pairs(MissionGiverVoSettings.overrides) do
		if DialogueSpeakerVoiceSettings[name] and DialogueSpeakerVoiceSettings[name].full_name then
			local loc_value = Localize(DialogueSpeakerVoiceSettings[name].full_name)
			mission_giver_reverse_map[loc_value] = mission_giver_reverse_map[loc_value] or {}
			table.insert(mission_giver_reverse_map[loc_value], name)
		end
	end
	local mission_givers_array = {}
	for loc_value, names in pairs(mission_giver_reverse_map) do
		if #names == 1 then
			mission_givers_array[#mission_givers_array+1] = {
				data = names[1],
				localized = loc_value,
			}
		else
			for _, name in ipairs(names) do
				local suffix = string.upper(string.sub(name, -1))
				mission_givers_array[#mission_givers_array+1] = {
					data = name,
					localized = loc_value .. " " .. suffix,
				}
			end
		end
	end
	table.sort(mission_givers_array, mod.sort_function_localized)
	for index, mission_giver_loc in ipairs(mission_givers_array) do
		settings.loc.mission_givers[mission_giver_loc.data] = mission_giver_loc.localized
		settings.order.mission_givers[index] = mission_giver_loc.data
	end

	-- havoc_factions
	settings.order.havoc_factions = table.clone(HavocSettings.factions)

	-- havoc_circumstances
	local havoc_circumstances_array = {}
	for _, circumstance_name in ipairs(HavocSettings.circumstances) do
		havoc_circumstances_array[#havoc_circumstances_array+1] = {
			data = circumstance_name,
			localized = settings.loc.havoc_circumstances[circumstance_name] or settings.loc.circumstances[circumstance_name],
		}
	end
	table.sort(havoc_circumstances_array, mod.sort_function_localized)
	for index, circumstance_loc in ipairs(havoc_circumstances_array) do
		settings.order.havoc_circumstances[index] = circumstance_loc.data
	end

	-- havoc_theme_circumstances
	for _, theme in ipairs(havoc_themes) do
		for _, circumstance_name in ipairs(havoc_circumstances_per_theme[theme]) do
			settings.order.havoc_theme_circumstances[#settings.order.havoc_theme_circumstances+1] = circumstance_name
			settings.lookup.theme_of_circumstances[circumstance_name] = theme
		end
	end

	-- theme_circumstances_of_havoc_missions
	for theme, missions in pairs(HavocSettings.missions) do
		for _, mission_name in ipairs(missions) do
			settings.lookup.theme_circumstances_of_havoc_missions[mission_name] = settings.lookup.theme_circumstances_of_havoc_missions[mission_name] or {}
			if theme ~= "default" then
				for _, theme_circumstance in ipairs(havoc_circumstances_per_theme[theme]) do
					settings.lookup.theme_circumstances_of_havoc_missions[mission_name][theme_circumstance] = true
				end
			end
		end
	end

	-- unused havoc circumstances
	local used_havoc_circumstances = {}
	for _, circumstance in ipairs(settings.order.havoc_circumstances) do
		used_havoc_circumstances[circumstance] = true
	end
	for _, circumstance in ipairs(settings.order.havoc_theme_circumstances) do
		used_havoc_circumstances[circumstance] = true
	end
	for _, circumstance in ipairs(settings.order.havoc_difficulty_circumstances) do
		used_havoc_circumstances[circumstance] = true
	end
	local unused_havoc_circumstances_array = {}
	for circumstance_name in pairs(HavocCircumstanceTemplate) do
		if not used_havoc_circumstances[circumstance_name] then
			local loc = settings.loc.havoc_circumstances[circumstance_name] or settings.loc.circumstances[circumstance_name]
			if loc then
				unused_havoc_circumstances_array[#unused_havoc_circumstances_array+1] = {
					data = circumstance_name,
					localized = loc,
				}
			end
		end
	end
	table.sort(unused_havoc_circumstances_array, mod.sort_function_localized)
	for _, circumstance_loc in ipairs(unused_havoc_circumstances_array) do
		settings.order.havoc_circumstances[#settings.order.havoc_circumstances+1] = circumstance_loc.data
	end

	return settings
end

return settings.refresh()
