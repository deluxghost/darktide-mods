local mod = get_mod("SoloPlay")
local Promise = require("scripts/foundation/utilities/promise")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local CircumstanceTemplates = require("scripts/settings/circumstance/circumstance_templates")
local DangerSettings = require("scripts/settings/difficulty/danger_settings")
local DANGER_LEVELS = DangerSettings.danger_levels
local MatchmakingConstants = require("scripts/settings/network/matchmaking_constants")
local DifficultyManager = require("scripts/managers/difficulty/difficulty_manager")
local GameModeSurvival = require("scripts/managers/game_mode/game_modes/game_mode_survival")
local PacingManager = require("scripts/managers/pacing/pacing_manager")
local PacingTemplates = require("scripts/managers/pacing/pacing_templates")
local RoamerPacing = require("scripts/managers/pacing/roamer_pacing/roamer_pacing")
local PickupSystem = require("scripts/extension_systems/pickups/pickup_system")
local PickupSettings = require("scripts/settings/pickup/pickup_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local WwiseGameSyncSettings = require("scripts/settings/wwise_game_sync/wwise_game_sync_settings")
local ExpeditionLevelsLoader = require("scripts/loading/loaders/expedition_levels_loader")
local SoloPlaySettings = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/SoloPlaySettings")
mod.settings = SoloPlaySettings

local function preload_campaigns(menu)
	local profile = menu and menu._selected_profile
	if not profile and menu and menu._character_profiles then
		profile = menu._character_profiles[1]
	end
	SoloPlaySettings.campaigns.load(profile and profile.character_id)
end

mod:hook_safe(CLASS.MainMenuView, "_event_profiles_changed", preload_campaigns)

SoloPlaySettings.campaigns.on_loaded = function ()
	SoloPlaySettings.refresh()
	local view = Managers.ui:view_instance("soloplay_mod_view")
	if view then
		view:_refresh_campaign_options()
	end
end

mod.on_unload = function ()
	SoloPlaySettings.campaigns.destroy()
end

if mod:get("havoc_circumstances") == nil then
	local first, second = mod:get("havoc_circumstance1"), mod:get("havoc_circumstance2")
	if first ~= nil or second ~= nil then
		local valid = SoloPlaySettings.order.havoc_circumstances
		local selected = {}
		if table.array_contains(valid, first) then
			selected[#selected + 1] = first
		end
		if second ~= first and table.array_contains(valid, second) then
			selected[#selected + 1] = second
		end
		mod:set("havoc_circumstances", selected)
	end
end

local expedition_config = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/expedition_config")
mod.expedition_config = expedition_config
local mission_seed = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/mission_seed")
mod.mission_seed = mission_seed

local HOST_TYPES = MatchmakingConstants.HOST_TYPES
local DISTRIBUTION_TYPES = PickupSettings.distribution_types

mod.on_all_mods_loaded = function ()
	mod.load_package("packages/ui/views/end_player_view/end_player_view")
	local menu = Managers.ui and Managers.ui:view_instance("main_menu_view")
	preload_campaigns(menu)
end

mod.is_soloplay = function ()
	if not Managers.state.game_mode then
		return false
	end
	local game_mode_name = Managers.state.game_mode:game_mode_name()
	if game_mode_name == "training_grounds" or game_mode_name == "shooting_range" then
		return false
	end
	if not Managers.multiplayer_session then
		return false
	end
	local host_type = Managers.multiplayer_session:host_type()
	return host_type == HOST_TYPES.singleplay
end

mod.has_local_gameplay_authority = function ()
	local multiplayer_session = Managers.multiplayer_session
	if not multiplayer_session then
		return false
	end

	local host_type = multiplayer_session:host_type()
	if host_type ~= HOST_TYPES.singleplay and host_type ~= HOST_TYPES.player then
		return false
	end

	local game_session = Managers.state and Managers.state.game_session
	return game_session and game_session:is_server()
end

mod.is_player_host = function ()
	local multiplayer_session = Managers.multiplayer_session
	if not multiplayer_session or multiplayer_session:host_type() ~= HOST_TYPES.player then
		return false
	end

	local connection = Managers.connection
	return connection and connection:is_host()
end

mod.load_package = function (package_name)
	if not Managers.package:is_loading(package_name) and not Managers.package:has_loaded(package_name) then
		Managers.package:load(package_name, "solo_play", nil, true)
	end
end

mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/havoc")
mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/mission_brief")
mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/system_menu")
mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/workarounds/workarounds")

local function _mission_giver_vo_override(mission_name, selected_mission_giver)
	if selected_mission_giver ~= "default" then
		return selected_mission_giver
	end
	local mission = MissionTemplates[mission_name]
	local mission_brief_vo = mission and mission.mission_brief_vo
	if not mission_brief_vo then
		return nil
	end
	return mission_brief_vo.vo_profile or "sergeant_a"
end

local function shared_difficulty_context(mission_name)
	local difficulty = DANGER_LEVELS[mod:get("choose_difficulty")] or DANGER_LEVELS[3]
	return {
		mission_name = mission_name,
		challenge = difficulty.challenge,
		resistance = difficulty.resistance,
	}
end

mod.gen_normal_mission_context = function ()
	SoloPlaySettings.refresh()
	local mission_name = mod:get("choose_mission")
	if not SoloPlaySettings.loc.missions[mission_name] then
		mission_name = SoloPlaySettings.order.missions[1]
	end
	local mission_context = shared_difficulty_context(mission_name)
	mission_context.circumstance_name = mod:get("choose_circumstance") or "default"
	mission_context.side_mission = mod:get("choose_side_mission") or "default"
	mission_context.mission_giver_vo_override = _mission_giver_vo_override(mission_name, mod:get("choose_mission_giver"))
	for map_name, override in pairs(SoloPlaySettings.context_override) do
		if mission_context.mission_name == map_name then
			for key, settings in pairs(override) do
				mission_context[key] = settings.value
			end
		end
	end
	return mission_context
end

mod.gen_mortis_mission_context = function ()
	SoloPlaySettings.refresh()
	local island = mod:get("choose_mortis_island")
	mod:set("_horde_selected_island", SoloPlaySettings.loc.mortis_islands[island] and island or "")
	return shared_difficulty_context("psykhanium")
end

mod.gen_campaign_mission_context = function ()
	local chapter = SoloPlaySettings.campaigns.get_chapter(
		mod:get("campaign_name"),
		mod:get("campaign_mission")
	)
	if not chapter then
		return nil
	end
	local context = shared_difficulty_context(chapter.mission_name)
	context.circumstance_name = chapter.circumstance_name
	context.mission_giver_vo_override = chapter.mission_giver_vo_override
	context.side_mission = "default"
	local overrides = SoloPlaySettings.context_override[chapter.mission_name]
	for key, setting in pairs(overrides or {}) do
		context[key] = type(setting.value) == "table" and table.clone(setting.value) or setting.value
	end
	return context
end

mod.gen_expedition_mission_context = function ()
	local context = shared_difficulty_context("exp_wastes")
	expedition_config.apply_context(context)
	return context
end

mod.gen_havoc_mission_context = function ()
	SoloPlaySettings.refresh()
	local raw_rank = mod:get("havoc_difficulty")
	local rank = (type(raw_rank) == "number" and raw_rank == raw_rank and raw_rank >= 1 and raw_rank < math.huge and raw_rank == math.floor(raw_rank))
			and raw_rank
		or 16
	local challenge, resistance
	if rank <= 10 then
		challenge = 3
		resistance = 3
	elseif rank >= 11 and rank <= 20 then
		challenge = 4
		resistance = 4
	elseif rank >= 21 and rank <= 30 then
		challenge = 5
		resistance = 4
	else
		challenge = 5
		resistance = 5
	end

	local mission = mod:get("havoc_mission")
	if not table.array_contains(SoloPlaySettings.order.havoc_missions, mission) then
		mission = SoloPlaySettings.order.havoc_missions[1]
	end
	local faction = mod:get("havoc_faction") or "mixed"
	local theme_circumstance = mod:get("havoc_theme_circumstance")
	local difficulty_circumstance = mod:get("havoc_difficulty_circumstance")
	local theme = SoloPlaySettings.lookup.theme_of_circumstances[theme_circumstance] or "default"

	local chosen_circumstances_table = {}
	local seen = {}
	local function append(name)
		if type(name) == "string" and name ~= "" and name ~= "default" and not seen[name] then
			seen[name] = true
			chosen_circumstances_table[#chosen_circumstances_table + 1] = name
		end
	end
	local selected = mod:get("havoc_circumstances")
	if type(selected) == "table" then
		for _, name in ipairs(selected) do
			if CircumstanceTemplates[name] and not SoloPlaySettings.invalid_circumstances[name] then
				append(name)
			end
		end
	end
	if theme ~= "default" then
		append(theme_circumstance)
	end
	if CircumstanceTemplates[difficulty_circumstance] and not SoloPlaySettings.invalid_circumstances[difficulty_circumstance] then
		append(difficulty_circumstance)
	end
	-- Keep empty lists between semicolons; the native splitter drops empty fields but parses ":" as an empty list.
	local chosen_circumstances = #chosen_circumstances_table > 0 and table.concat(chosen_circumstances_table, ":") or ":"

	local virtual_modifiers = SoloPlaySettings.lookup.virtual_havoc_modifiers
	local chosen_modifiers_table = {}
	for modifier_name, max_level in pairs(SoloPlaySettings.lookup.havoc_modifiers_max_level) do
		if not virtual_modifiers[modifier_name] then
			local modifier_id = NetworkLookup.havoc_modifiers[modifier_name]
			local level = mod:get("havoc_modifier_" .. modifier_name)
			if type(level) == "number" and level == level and level > 0 and level < math.huge and level == math.floor(level) then
				chosen_modifiers_table[#chosen_modifiers_table + 1] = string.format("%d.%d", modifier_id, math.min(level, max_level))
			end
		end
	end
	local chosen_modifiers = #chosen_modifiers_table > 0 and table.concat(chosen_modifiers_table, ":") or ":"

	local default_min_marks, default_max_marks = SoloPlaySettings.default_grudge_marks_for_rank(rank)
	local max_marks_limit = SoloPlaySettings.lookup.havoc_modifiers_max_level.grudge_marks_max or 3
	local function sanitize_grudge_marks(key, fallback)
		local raw = mod:get(key)
		if type(raw) == "number" and raw == raw and raw >= 0 and raw < math.huge and raw == math.floor(raw) then
			return math.min(raw, max_marks_limit)
		end
		return fallback
	end
	local grudge_marks_max = sanitize_grudge_marks("havoc_modifier_grudge_marks_max", default_max_marks)
	local grudge_marks_min = math.min(
		sanitize_grudge_marks("havoc_modifier_grudge_marks_min", default_min_marks),
		grudge_marks_max
	)

	local data = string.format("%s;%d;%s;%s;%s;%s;%s;%s", mission, rank, theme, faction, chosen_circumstances, chosen_modifiers, challenge, resistance)

	local mission_context = {
		mission_name = mission,
		challenge = challenge,
		resistance = resistance,
		mission_giver_vo_override = _mission_giver_vo_override(mission, mod:get("havoc_mission_giver")),
		havoc_data = data,
		soloplay_grudge_marks = {
			min = grudge_marks_min,
			max = grudge_marks_max,
		},
	}
	return mission_context
end

mod:hook(DifficultyManager, "friendly_fire_enabled", function (func, self, target_is_player, target_is_minion)
	local ret = func(self, target_is_player, target_is_minion)
	if mod.has_local_gameplay_authority() and mod:get("friendly_fire_enabled") then
		return true
	end
	return ret
end)

mod:hook(GameModeSurvival, "select_random_island", function (func, self)
	local selected_island_name = mod:get("_horde_selected_island")
	if not selected_island_name or selected_island_name == "" then
		return func(self)
	end

	if not self._is_server then
		return
	end

	self._island_selected = selected_island_name
	Log.info("GameModeSurvival", "Server selected Island to play: %s", selected_island_name)

	local level = Managers.state.mission:mission_level()
	local game_mode_name = Managers.state.game_mode and Managers.state.game_mode:game_mode_name()

	if game_mode_name and level then
		local island_selected_level_event_name = "horde_mode_" .. selected_island_name .. "_selected"
		Level.trigger_event(level, island_selected_level_event_name)
	end

	local island_name_id = NetworkLookup.hordes_island_names[selected_island_name]
	Managers.state.game_session:send_rpc_clients("rpc_client_hordes_set_selected_island", island_name_id)
end)

mod:hook(PacingManager, "init", function (func, self, world, nav_world, level_seed, pacing_control, pacing_template)
	func(self, world, nav_world, level_seed, pacing_control, pacing_template)
	local is_havoc = Managers.state.difficulty:get_parsed_havoc_data()
	if not is_havoc then
		if Managers.mechanism and Managers.mechanism._mechanism and Managers.mechanism._mechanism._mechanism_data then
			local mechanism_data = Managers.mechanism._mechanism._mechanism_data
			local mission_name = mechanism_data.mission_name
			if mission_name and not SoloPlaySettings.loc.missions[mission_name] and MissionTemplates[mission_name] then
				SoloPlaySettings.refresh()
			end
			local pacing_override = SoloPlaySettings.pacing_override[mission_name]
			if pacing_override and PacingTemplates[pacing_override] then
				local template = PacingTemplates[pacing_override]
				local game_mode_settings = Managers.state.game_mode:settings()
				local side_sub_faction_types = game_mode_settings.side_sub_faction_types
				local sub_faction_types = side_sub_faction_types[self._side_name]
				self._template = template
				self._roamer_pacing = RoamerPacing:new(nav_world, template.roamer_pacing_template, level_seed, sub_faction_types)
			end
		end
	end
end)

mod:hook(PickupSystem, "spawn_spread_pickups", function (func, self, pickup_spawners, distribution_type, pickup_pool, seed)
	if distribution_type == DISTRIBUTION_TYPES.side_mission and mod:get("random_side_mission_seed") then
		self._seed = func(self, pickup_spawners, distribution_type, pickup_pool, self._seed)
		return self._seed
	end
	return func(self, pickup_spawners, distribution_type, pickup_pool, seed)
end)

mod:hook(ExpeditionLevelsLoader, "start_loading", function (func, self, context)
	self._soloplay_pending_context = context

	local mechanism_manager = Managers.mechanism
	local mechanism_name = mechanism_manager and mechanism_manager:mechanism_name()
	local mechanism = mechanism_manager and mechanism_manager:current_mechanism()
	local levels_spawner = mechanism and mechanism.levels_spawner and mechanism:levels_spawner()

	if mechanism_name == "expedition" and not levels_spawner then
		self._nothing_loaded = false
		self._levels_spawner_missing = false
		return
	end

	return func(self, context)
end)

mod:hook(ExpeditionLevelsLoader, "is_loading_done", function (func, self)
	if self._soloplay_pending_context and #self._level_loaders == 0 then
		local mechanism_manager = Managers.mechanism
		local mechanism = mechanism_manager and mechanism_manager:current_mechanism()
		local levels_spawner = mechanism and mechanism.levels_spawner and mechanism:levels_spawner()

		if levels_spawner then
			local pending_context = self._soloplay_pending_context
			self._soloplay_pending_context = nil
			self._nothing_loaded = false
			self._levels_spawner_missing = false
			self:start_loading(pending_context)
		end
	end

	return func(self)
end)

local context_generators = {
	normal = "gen_normal_mission_context",
	mortis = "gen_mortis_mission_context",
	campaign = "gen_campaign_mission_context",
	havoc = "gen_havoc_mission_context",
	expedition = "gen_expedition_mission_context",
}

local function prepare_mission(mode)
	local generator_name = context_generators[mode] or context_generators.normal
	local mission_context = mod[generator_name]()
	local mission_name = mission_context.mission_name
	return mission_context, MissionTemplates[mission_name].mechanism_name
end

local main_menu_want_solo_play = nil
local main_menu_waiting_transition = false

mod:hook(CLASS.StateMainMenu, "update", function (func, self, main_dt, main_t)
	if main_menu_waiting_transition then
		local next_state, state_context = Managers.mechanism:wanted_transition()
		if next_state then
			main_menu_waiting_transition = false
			return next_state, state_context
		end
	end

	if self._continue and not self:_waiting_for_synchronizations() then
		if main_menu_want_solo_play then
			local mode = main_menu_want_solo_play
			main_menu_want_solo_play = nil

			local mission_context, mechanism_name = prepare_mission(mode)

			Managers.multiplayer_session:boot_singleplayer_session()
			Managers.mechanism:change_mechanism(mechanism_name, mission_context)
			Managers.mechanism:trigger_event("all_players_ready")

			main_menu_waiting_transition = true
			local next_state, state_context = Managers.mechanism:wanted_transition()
			if next_state then
				main_menu_waiting_transition = false
				return next_state, state_context
			end
			return
		end
	elseif self._continue then
		self._continue = false
	end

	local next_state, next_state_params = func(self, main_dt, main_t)
	return next_state, next_state_params
end)

local function in_hub_or_psykhanium()
	if not Managers.state or not Managers.state.game_mode then
		return false
	end
	local game_mode_name = Managers.state.game_mode:game_mode_name()
	return (game_mode_name == "hub" or game_mode_name == "prologue_hub" or game_mode_name == "shooting_range")
end

local function on_main_menu()
	if not Managers.ui then
		return false
	end
	return Managers.ui:view_active("main_menu_view")
end

mod.can_start_game = function ()
	if mod.is_soloplay() or mod.is_player_host() or on_main_menu() then
		return true
	end
	if not in_hub_or_psykhanium() then
		return false
	end

	local multiplayer_session = Managers.multiplayer_session
	return not multiplayer_session or multiplayer_session:host_type() ~= HOST_TYPES.player
end

mod.start_game = function (mode)
	mode = mode or "normal"
	if mode == "campaign" then
		local chapter = SoloPlaySettings.campaigns.get_chapter(
			mod:get("campaign_name"),
			mod:get("campaign_mission")
		)
		if not chapter then
			return
		end
	end
	if not mod.can_start_game() then
		mod:notify(mod:localize("msg_not_in_hub_or_mission"))
		return
	end

	if on_main_menu() then
		main_menu_want_solo_play = mode
		Managers.event:trigger("event_state_main_menu_continue")
		return
	end

	local mission_context, mechanism_name = prepare_mission(mode)

	Managers.multiplayer_session:reset("Hosting SoloPlay session")
	Managers.multiplayer_session:boot_singleplayer_session()
	if not Managers.state or not Managers.state.game_session then
		Managers.mechanism:change_mechanism(mechanism_name, mission_context)
		Managers.mechanism:trigger_event("all_players_ready")

		return
	end

	Promise.until_true(function ()
		if not Managers.multiplayer_session._session_boot or not Managers.multiplayer_session._session_boot.leaving_game_session then
			return false
		end
		return true
	end):next(function ()
		Managers.mechanism:change_mechanism(mechanism_name, mission_context)
		Managers.mechanism:trigger_event("all_players_ready")
	end)
end

local custom_tabs = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/custom_tabs")
mod._custom_tabs = custom_tabs
mod.register_tab = custom_tabs.register
mod.unregister_tab = custom_tabs.unregister

mod:add_require_path("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view")
mod:register_view({
	view_name = "soloplay_mod_view",
	view_settings = {
		package = {
			"packages/ui/views/inventory_view/inventory_view",
			"packages/ui/views/mission_board_view/mission_board_view",
		},
		init_view_function = function (ingame_ui_context)
			return true
		end,
		state_bound = true,
		path = "SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view",
		class = "SoloPlayModView",
		disable_game_world = false,
		load_always = true,
		load_in_hub = true,
		game_world_blur = 1.1,
		enter_sound_events = {
			UISoundEvents.system_menu_enter,
		},
		exit_sound_events = {
			UISoundEvents.system_menu_exit,
		},
		wwise_states = {
			options = WwiseGameSyncSettings.state_groups.options.ingame_menu,
		},
		context = {
			use_item_categories = false,
		},
	},
	view_transitions = {},
	view_options = {
		close_all = false,
		close_previous = false,
		close_transition_time = nil,
		transition_time = nil,
	},
})

mod.open_solo_view = function (initial_page)
	if not Managers.ui:view_instance("soloplay_mod_view") then
		Managers.ui:open_view("soloplay_mod_view", nil, nil, nil, nil, initial_page and { page = initial_page } or {})
	end
end

mod.keybind_open_solo_view = function ()
	if not Managers.ui:chat_using_input() then
		mod.open_solo_view()
	end
end

mod.keybind_open_inventory = function ()
	if Managers.ui:chat_using_input() then
		return
	end
	if not mod.is_soloplay() then
		return
	end
	if Managers.ui:has_active_view() then
		return
	end
	Managers.ui:open_view("inventory_background_view", nil, nil, nil, nil, nil)
end

mod:command("solo", mod:localize("solo_command_desc"), function ()
	mod.open_solo_view()
end)
