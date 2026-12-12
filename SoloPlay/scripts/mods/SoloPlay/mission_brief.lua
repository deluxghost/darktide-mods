local mod = get_mod("SoloPlay")
local DMF = get_mod("DMF")
local MatchmakingConstants = require("scripts/settings/network/matchmaking_constants")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local GameModeSettings = require("scripts/settings/game_mode/game_mode_settings")
local ProfileUtils = require("scripts/utilities/profile_utils")
local BotSpawning = require("scripts/managers/bot/bot_spawning")
local PlayerUnitSpawnManager = require("scripts/managers/player/player_unit_spawn_manager")
local MissionIntroView = require("scripts/ui/views/mission_intro_view/mission_intro_view")
local ConstantElementLoading = require("scripts/ui/constant_elements/elements/loading/constant_element_loading")
local HOST_TYPES = MatchmakingConstants.HOST_TYPES

mod:hook(ConstantElementLoading, "_update_state_views", function (func, self, state_view_settings)
	for i = 1, #state_view_settings do
		local settings = state_view_settings[i]
		if settings.view_name == "mission_intro_view" and not settings.__soloplay_modified then
			local orig_validation_func = settings.validation_func
			-- scripts/ui/constant_elements/elements/loading/constant_element_loading.lua
			settings.validation_func = function ()
				local host_type = Managers.multiplayer_session:host_type()
				if not mod:get("mission_brief_enabled") or host_type ~= HOST_TYPES.singleplay then
					return orig_validation_func()
				end

				if Managers.ui:view_active("lobby_view") then
					return false
				end
				if host_type ~= HOST_TYPES.singleplay then
					return false
				end

				local mechanism_state = Managers.mechanism:mechanism_state()
				if mechanism_state == "adventure_selected" then
					return false
				end
				if mechanism_state == "expedition_selected" then
					return false
				end

				if mechanism_state == "adventure" or mechanism_state == "expedition" then
					local unit_spawner_manager = Managers.state.unit_spawner
					local hot_join_sync_complete = unit_spawner_manager and unit_spawner_manager:is_hot_join_sync_complete()
					if not hot_join_sync_complete then
						return true, {
							loading_icon = true,
							loading_icon_delay = 3,
						}
					end
				end

				local mechanism_data = Managers.mechanism:current_mechanism() and Managers.mechanism:mechanism_data()
				local mission_name = mechanism_data and mechanism_data.mission_name
				if mission_name == nil then
					return false
				end

				local mission = MissionTemplates[mission_name]
				local mission_brief_vo = mission and mission.mission_brief_vo
				if not mission_brief_vo or not mission_brief_vo.vo_events then
					return false
				end

				return true
			end
			settings.__soloplay_modified = true
			break
		end
	end

	return func(self, state_view_settings)
end)

local function _get_initial_bot_seed(mechanism_data)
	if not mechanism_data then
		return
	end
	mechanism_data.__soloplay_initial_bot_seed = mechanism_data.__soloplay_initial_bot_seed or math.random(1, 2147483646)
	return mechanism_data.__soloplay_initial_bot_seed
end

local function _get_bot_config_identifier(challenge)
	if challenge == nil then
		return
	end
	if challenge >= 5 then
		return "high"
	elseif challenge == 3 or challenge == 4 then
		return "medium"
	else
		return "low"
	end
end

local function get_Tertium4Or5()
	local tertium4or5 = get_mod("Tertium4Or5")
	if tertium4or5 and tertium4or5:is_enabled() then
		return tertium4or5
	end
	return nil
end

local function _get_tertium4or5_profile(index)
	local tertium4or5 = get_Tertium4Or5()
	if not tertium4or5 then
		return nil
	end
	local character_id = tertium4or5:get("character_" .. index)
	if character_id == nil or character_id == "none" then
		return nil
	end
	local profiles = tertium4or5:persistent_table("profiles")
	return profiles and profiles[character_id]
end

local function _character_widget_count(widget)
	local setting_id = widget.setting_id
	local index = setting_id and string.match(setting_id, "^character_(%d+)$")
	local count = index and tonumber(index) or 0
	local sub_widgets = widget.sub_widgets

	if sub_widgets then
		for i = 1, #sub_widgets do
			count = math.max(count, _character_widget_count(sub_widgets[i]))
		end
	end

	return count
end

local function _get_tertium4or5_character_widget_count()
	local options_widgets_data = DMF.options_widgets_data
	if not options_widgets_data then
		return nil
	end

	local count = 0
	for _, mod_widget_data in ipairs(options_widgets_data) do
		for _, widget in ipairs(mod_widget_data) do
			if widget.mod_name == "Tertium4Or5" then
				count = math.max(count, _character_widget_count(widget))
			end
		end
	end
	return count > 0 and count or nil
end

local function _get_tertium4or5_extra_bots()
	local tertium4or5 = get_Tertium4Or5()
	if not tertium4or5 then
		return 0
	end
	if not tertium4or5:get("four_bots") then
		return 0
	end
	local character_widget_count = _get_tertium4or5_character_widget_count()
	return character_widget_count and math.max(character_widget_count - 3, 0) or 0
end

local function _initial_bot_profile_names(mechanism_data)
	local initial_bot_seed = _get_initial_bot_seed(mechanism_data)
	if not initial_bot_seed then
		return
	end

	local mission = MissionTemplates[mechanism_data.mission_name]
	local game_mode_name = mission and mission.game_mode_name
	local settings = game_mode_name and GameModeSettings[game_mode_name]
	if not settings or not settings.bot_backfilling_allowed then
		return
	end

	local max_players = GameParameters.max_players
	local num_players = table.size(Managers.player:players())
	local max_bots = settings.max_bots or 0
	local desired_bot_count = math.clamp(max_players - num_players, 0, max_bots) + _get_tertium4or5_extra_bots()
	if desired_bot_count <= 0 then
		return
	end

	local bot_ids = {
		1,
		2,
		3,
		4,
		5,
		6,
	}

	table.shuffle(bot_ids, initial_bot_seed)

	local bot_config_identifier = _get_bot_config_identifier(mechanism_data.challenge)
	if not bot_config_identifier then
		return
	end

	local profile_names = {}
	for i = 1, desired_bot_count do
		local bot_id = bot_ids[i]
		profile_names[i] = bot_id and bot_config_identifier .. "_bot_" .. bot_id or false
	end

	return profile_names
end

local function _fake_bot_player(profile, index)
	return {
		breed_name = function ()
			return profile.archetype.breed
		end,
		is_human_controlled = function ()
			return false
		end,
		profile = function ()
			return profile
		end,
		slot = function ()
			return index + 1
		end,
		unique_id = function ()
			return "soloplay_mission_brief_bot_" .. index
		end,
	}
end

local function _get_mission_brief_bot_profile(profile_name, index)
	local tertium4or5_profile = _get_tertium4or5_profile(index)
	if tertium4or5_profile then
		return tertium4or5_profile
	end
	if not profile_name then
		return nil
	end

	local profile = ProfileUtils.get_bot_profile(profile_name)
	profile.identifier = profile_name
	return profile
end

mod:hook(MissionIntroView, "_assign_player_slots", function (func, self)
	local multiplayer_session = Managers.multiplayer_session
	if not multiplayer_session or multiplayer_session:host_type() ~= HOST_TYPES.singleplay or not mod:get("mission_brief_enabled") then
		return func(self)
	end

	if self.__soloplay_slots_assigned then
		return
	end

	if next(Managers.player:human_players()) == nil then
		return func(self)
	end

	func(self)

	local mechanism_data = Managers.mechanism:current_mechanism() and Managers.mechanism:mechanism_data()
	local profile_names = _initial_bot_profile_names(mechanism_data)
	if not profile_names then
		return
	end

	local assigned_fake_bot = false
	for i = 1, #profile_names do
		local profile_name = profile_names[i]
		local profile = _get_mission_brief_bot_profile(profile_name, i)

		if profile then
			local player = _fake_bot_player(profile, i)
			local unique_id = player:unique_id()
			local slot_id = self:_player_slot_id(unique_id)
			if not slot_id then
				slot_id = self:_get_free_slot_id(player)
				local slot = slot_id and self._spawn_slots[slot_id]
				if slot then
					self:_assign_player_to_slot(player, slot)
					assigned_fake_bot = true
				end
			else
				assigned_fake_bot = true
			end
		end
	end

	if assigned_fake_bot then
		self.__soloplay_slots_assigned = true
	end
end)

mod:hook(PlayerUnitSpawnManager, "_handle_initial_bot_spawning", function (func, self)
	if not mod.is_soloplay() then
		return func(self)
	end

	local mechanism_data = Managers.mechanism:current_mechanism() and Managers.mechanism:mechanism_data()
	local initial_bot_seed = _get_initial_bot_seed(mechanism_data)
	if not initial_bot_seed then
		return func(self)
	end

	local initial_bot_id_table = {
		1,
		2,
		3,
		4,
		5,
		6,
	}

	table.shuffle(initial_bot_id_table, initial_bot_seed)

	while self._queued_bots_n > 0 do
		local bot_id = initial_bot_id_table[1]
		local bot_config_identifier = BotSpawning.get_bot_config_identifier()
		local profile_name = bot_config_identifier .. "_bot_" .. bot_id

		BotSpawning.spawn_bot_character(profile_name)
		table.remove(initial_bot_id_table, 1)

		self._queued_bots_n = self._queued_bots_n - 1
	end
end)
