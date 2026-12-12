local mod = get_mod("SoloPlay")
local LoadingHost = require("scripts/loading/loading_host")
local GameplayStateInit = require("scripts/game_states/game/gameplay_sub_states/gameplay_state_init")
local StateGameplay = require("scripts/game_states/game/state_gameplay")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local MatchmakingConstants = require("scripts/settings/network/matchmaking_constants")

local rng = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/mission_seed/rng")
local seeded_methods = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/mission_seed/method_hooks")
local install_unit_hooks = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/mission_seed/unit_hooks")
local install_pickup_hooks = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/mission_seed/pickup_hooks")

local SETTING_KEY = "mission_seed"
local MAX_SEED_LENGTH = 24
local MAX_ENGINE_SEED = 2147483647

local MissionSeed = {
	SETTING_KEY = SETTING_KEY,
	MAX_LENGTH = MAX_SEED_LENGTH,
}

local current_mission_seed = nil
local reset_unit_hooks = install_unit_hooks(rng)
install_pickup_hooks(rng)

local function reset_runtime_state()
	current_mission_seed = nil
	rng.reset()
	reset_unit_hooks()
end

function MissionSeed.parse(raw)
	if type(raw) ~= "string" then
		return nil
	end
	local trimmed = string.trim(raw)
	if trimmed == "" then
		return nil
	end
	if Utf8.string_length(trimmed) > MAX_SEED_LENGTH then
		trimmed = Utf8.sub_string(trimmed, 1, MAX_SEED_LENGTH)
	end
	if trimmed:match("^[1-9]%d*$") then
		local numeric = tonumber(trimmed)
		if numeric and numeric >= 1 and numeric <= MAX_ENGINE_SEED and numeric == math.floor(numeric) then
			return numeric
		end
	end
	return rng.hash(trimmed)
end

function MissionSeed.configured_seed()
	return MissionSeed.parse(mod:get(SETTING_KEY))
end

function MissionSeed.current_level_seed()
	if type(current_mission_seed) == "number" then
		return current_mission_seed
	end
	local mission_manager = Managers.state and Managers.state.mission
	local mission_name = mission_manager and mission_manager:mission_name()
	local template = mission_name and MissionTemplates[mission_name]
	if not template or template.is_hub then
		return nil
	end
	local pacing = Managers.state and Managers.state.pacing
	local pacing_seed = pacing and pacing.level_seed and pacing:level_seed()
	if type(pacing_seed) == "number" then
		return pacing_seed
	end
	local mechanism = Managers.mechanism and Managers.mechanism:current_mechanism()
	local mech_seed = mechanism and mechanism._mechanism_data and mechanism._mechanism_data.level_seed
	if type(mech_seed) == "number" then
		return mech_seed
	end
	return nil
end

local function is_mission(mission_name)
	local template = mission_name and MissionTemplates[mission_name]
	return template ~= nil and not template.is_hub
end

local function is_seedable_mission(mission_name)
	return mission_name ~= "psykhanium" and is_mission(mission_name)
end

local function is_local_player_host()
	local session = Managers.multiplayer_session
	local boot = session and session._session_boot
	if boot and boot._connection_host then
		return true
	end
	local host = session and session:host_type()
	return host == MatchmakingConstants.HOST_TYPES.player
		and Managers.connection ~= nil
		and Managers.connection:is_host()
end

local function is_singleplayer_host()
	local session = Managers.multiplayer_session
	local boot = session and session._session_boot
	if boot and boot._connection_singleplayer then
		return true
	end
	return session ~= nil and session:host_type() == MatchmakingConstants.HOST_TYPES.singleplay
end

mod:hook(LoadingHost, "generate_mission_seed", function (func, self, mission, ...)
	func(self, mission, ...)

	if not is_local_player_host() or not is_seedable_mission(mission) or GameParameters.level_seed then
		return
	end

	local seed = MissionSeed.configured_seed()
	if seed then
		self._mission_seed = seed
	end
end)

local function can_seed_gameplay(shared_state, mission_name)
	return shared_state ~= nil
		and shared_state.is_server
		and is_seedable_mission(mission_name)
		and not GameParameters.level_seed
end

mod:hook(GameplayStateInit, "on_enter", function (func, self, parent, params)
	reset_runtime_state()

	local shared_state = params and params.shared_state
	local mission_name = shared_state and shared_state.mission_name
	local seed = MissionSeed.configured_seed()

	if seed and can_seed_gameplay(shared_state, mission_name) and is_singleplayer_host() then
		shared_state.level_seed = seed
	end

	local result = func(self, parent, params)

	-- Activate after func so player-host adapters (e.g. Realms) have finalized shared_state.level_seed.
	if
		can_seed_gameplay(shared_state, mission_name)
		and type(shared_state.level_seed) == "number"
		and (is_singleplayer_host() or is_local_player_host())
	then
		rng.set_base_seed(shared_state.level_seed)
	end

	if shared_state and is_mission(mission_name) and type(shared_state.level_seed) == "number" then
		current_mission_seed = shared_state.level_seed
	end

	return result
end)

mod:hook_safe(StateGameplay, "on_exit", function ()
	reset_runtime_state()
end)

mod:command("mission_seed", mod:localize("mission_seed_command_desc"), function ()
	local seed = MissionSeed.current_level_seed()
	if not seed then
		mod:error(mod:localize("mission_seed_unavailable"))
		return
	end
	mod:echo(tostring(seed))
end)

for module_path, methods in pairs(seeded_methods) do
	local ok, target = pcall(require, module_path)
	for i = 1, #methods do
		local method = methods[i]
		if ok and type(target) == "table" and type(target[method]) == "function" then
			local base_key = module_path .. ":" .. method
			local keys_by_name = {}
			mod:hook(target, method, function (func, self, ...)
				if not rng.is_active() then
					return func(self, ...)
				end
				local template = type(self) == "table" and self._template
				local name = type(template) == "table" and template.name
				local stream_key = base_key
				if type(name) == "string" then
					stream_key = keys_by_name[name]
					if not stream_key then
						stream_key = base_key .. ":" .. name
						keys_by_name[name] = stream_key
					end
				end
				return rng.run_stream(stream_key, func, self, ...)
			end)
		else
			mod:warning("[MissionSeed] Skipped missing hook target: %s.%s", module_path, method)
		end
	end
end

return MissionSeed
