local mod = get_mod("SoloPlay")
local HavocSettings = require("scripts/settings/havoc_settings")
local HavocModifierConfig = require("scripts/settings/havoc/havoc_modifier_config")
local GrudgeMarksSettings = require("scripts/settings/boss/grudge_marks/grudge_marks_settings")
local GrudgeMarksUtils = require("scripts/settings/boss/grudge_marks/grudge_marks_utils")
local PacingManager = require("scripts/managers/pacing/pacing_manager")
local PromiseContainer = require("scripts/utilities/ui/promise_container")

local SEED = 2023062419930608

local function _random(...)
	local seed, value = math.next_random(SEED, ...)
	SEED = seed
	return value
end

mod.gen_havoc_data = function (havoc_rank)
	local seed = math.random(23062419930608, 2023062419930608)
	SEED = seed

	local data = {
		circumstances = {},
		theme_circumstance = "default",
		difficulty_circumstance = "default",
		modifiers = {},
	}

	local themes = HavocSettings.themes
	local chance_for_default_theme = HavocSettings.chance_for_default_theme
	local forced_themes_ranks = HavocSettings.forced_themes_ranks
	local circumstances_per_theme = HavocSettings.circumstances_per_theme

	local use_theme = false
	for i = 1, #forced_themes_ranks do
		local checked_rank = forced_themes_ranks[i]
		if havoc_rank == checked_rank then
			use_theme = true
			break
		end
	end
	local value = _random(0, 100)
	value = value * 0.01
	if chance_for_default_theme < value then
		use_theme = true
	end

	local theme
	if not use_theme then
		theme = "default"
	else
		theme = themes[_random(1, #themes)]
		local possible_circumstances = circumstances_per_theme[theme]
		data.theme_circumstance = possible_circumstances[_random(1, #possible_circumstances)]
	end

	local missions = HavocSettings.missions[theme]
	data.mission = missions[_random(1, #missions)]
	local factions = HavocSettings.factions
	data.faction = factions[_random(1, #factions)]

	if havoc_rank >= 16 and havoc_rank <= 29 then
		data.difficulty_circumstance = "mutator_increased_difficulty"
	elseif havoc_rank >= 30 then
		data.difficulty_circumstance = "mutator_highest_difficulty"
	end

	local num_circumstances = math.min(math.floor(havoc_rank / HavocSettings.num_ranks_per_circumstance) + 1, HavocSettings.max_circumstances)
	local circumstances = table.clone(HavocSettings.circumstances)
	for i = 1, math.min(num_circumstances, #circumstances) do
		data.circumstances[i] = table.remove(circumstances, _random(1, #circumstances))
	end

	local modifier_config = HavocModifierConfig[math.clamp(havoc_rank, 1, #HavocModifierConfig)] or {}
	for name, tier_level in pairs(modifier_config) do
		data.modifiers[#data.modifiers+1] = {
			name = name,
			level = tier_level,
		}
	end

	return data
end

-- apply SoloPlay havoc grudge mark min/max overrides without altering the mark pool
local function _soloplay_grudge_marks_override()
	if not mod.has_local_gameplay_authority() then
		return nil
	end
	local mechanism = Managers.mechanism and Managers.mechanism:current_mechanism()
	local context = mechanism and mechanism._context
	local override = context and context.soloplay_grudge_marks
	if type(override) == "table" and not context.server_channel and not mechanism._is_owner_mission_server then
		return override
	end
	return nil
end

local function _apply_grudge_marks_bounds(config, override)
	local max_limit = GrudgeMarksSettings.rules.restrictions.max_grudge_marks_applied or 3
	local max_marks = math.clamp(override.max or 0, 0, max_limit)
	local min_marks = math.clamp(override.min or 0, 0, max_marks)
	local patched = config and table.clone_instance(config) or {
		sets = {
			GrudgeMarksSettings.rules.set.default,
		},
	}
	patched.min_num_grudge_marks = min_marks
	patched.max_num_grudge_marks = max_marks
	patched.num_grudge_marks_by_difficulty = nil
	return patched
end

mod:hook_safe(PacingManager, "_init_grudge_marks", function (self)
	if not self._is_server then
		return
	end
	local override = _soloplay_grudge_marks_override()
	if not override then
		return
	end
	self._grudge_marks_config = _apply_grudge_marks_bounds(self._grudge_marks_config, override)
	if
		(override.max or 0) > 0
		and GrudgeMarksSettings.rules.fetch_backend_settings
		and not self._grudge_marks_backend_promise
	then
		local fallback_key = GrudgeMarksUtils.get_config_key("havoc", 40)
		if fallback_key then
			self._promise_container = self._promise_container or PromiseContainer:new()
			self._grudge_marks_backend_promise = self:fetch_grudge_marks_template(fallback_key)
		end
	end
end)

mod:hook_safe(PacingManager, "_poll_grudge_marks_backend_promise", function (self)
	local backend_config = self._grudge_marks_backend_config
	if not backend_config or backend_config == self._soloplay_patched_grudge_marks_backend_config then
		return
	end
	local override = _soloplay_grudge_marks_override()
	if not override then
		return
	end
	local patched = _apply_grudge_marks_bounds(backend_config, override)
	self._grudge_marks_backend_config = patched
	self._soloplay_patched_grudge_marks_backend_config = patched
end)
