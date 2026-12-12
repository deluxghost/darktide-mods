local mod = get_mod("SoloPlay")
local Breed = require("scripts/utilities/breed")
local Breeds = require("scripts/settings/breed/breeds")
local MinionSpawnManager = require("scripts/managers/minion/minion_spawn_manager")
local MonsterPacing = require("scripts/managers/pacing/monster_pacing/monster_pacing")
local MutatorManager = require("scripts/managers/mutator/mutator_manager")
local MutatorSpawner = require("scripts/managers/mutator/mutators/mutator_spawner")
local MutatorStimmedMinions = require("scripts/managers/mutator/mutators/mutator_stimmed_minions")
local BtUseStimAction = require("scripts/extension_systems/behavior/nodes/actions/bt_use_stim_action")

-- Active pre-planned spawn key during spawn_minion.
local spawning_plan_key = nil
local spawning_plan_slot = 0

local buff_suffix_cache = {}
local dynamic_key_cache = {}
local boss_stream_key_cache = {}

local function cached_buff_suffix(mutator_name)
	local suffix = buff_suffix_cache[mutator_name]
	if not suffix then
		suffix = "buff:" .. mutator_name
		buff_suffix_cache[mutator_name] = suffix
	end
	return suffix
end

local function cached_dynamic_key(suffix)
	local key = dynamic_key_cache[suffix]
	if not key then
		key = "unit:dynamic:" .. suffix
		dynamic_key_cache[suffix] = key
	end
	return key
end

local function cached_boss_stream_key(suffix)
	local key = boss_stream_key_cache[suffix]
	if not key then
		key = "unit:boss:" .. suffix
		boss_stream_key_cache[suffix] = key
	end
	return key
end

local function is_boss_breed(breed)
	return breed ~= nil and breed.is_boss == true
end

local function mutator_id(mutator)
	local template = mutator._template
	return (template and template.name) or mutator.__class_name or "mutator"
end

local function roamer_key(unit)
	local pacing = Managers.state and Managers.state.pacing
	local lookup = pacing and pacing._roamer_pacing and pacing._roamer_pacing._roamer_lookup
	local roamer = lookup and lookup[unit]
	if not roamer or not roamer.roamer_id then
		return nil
	end
	return string.format("roamer:%d:%s", roamer.roamer_id, tostring(roamer.breed_name))
end

local function unit_random_seed(unit)
	local unit_spawner = Managers.state and Managers.state.unit_spawner
	local game_session_manager = Managers.state and Managers.state.game_session
	local game_object_id = unit_spawner and unit_spawner:game_object_id(unit)
	local game_session = game_session_manager and game_session_manager:game_session()
	if game_object_id and game_session and GameSession.has_game_object_field(game_session, game_object_id, "random_seed") then
		return GameSession.game_object_field(game_session, game_object_id, "random_seed")
	end
	return nil
end

local function plan_location_key(prefix, entry)
	if not entry or not entry.position or entry.travel_distance == nil then
		return nil
	end
	local pos = entry.position:unbox()
	return string.format(
		"%s:%s:%d:%d,%d,%d",
		prefix,
		tostring(entry.breed_name or "node"),
		math.floor(entry.travel_distance * 10 + 0.5),
		math.floor(pos.x * 10 + 0.5),
		math.floor(pos.y * 10 + 0.5),
		math.floor(pos.z * 10 + 0.5)
	)
end

local function finish_plan_spawn(prev_key, prev_slot, ok, ...)
	spawning_plan_key = prev_key
	spawning_plan_slot = prev_slot
	if not ok then
		error(..., 0)
	end
	return ...
end

return function (rng)
	-- Key roamers by roamer_id and bosses by their networked random_seed.
	local function run_for_unit(unit, breed, suffix, func, ...)
		local key = roamer_key(unit)
		if key then
			return rng.run_once_seed(rng.seed_for_pair(key, suffix), func, ...)
		end
		if is_boss_breed(breed) then
			local seed = unit_random_seed(unit)
			if seed then
				return rng.run_once_seed(rng.seed_for_pair("boss_unit:" .. tostring(seed), suffix), func, ...)
			end
			return rng.run_stream(cached_boss_stream_key(suffix), func, ...)
		end
		return rng.run_stream(cached_dynamic_key(suffix), func, ...)
	end

	local function run_with_plan_key(key, func, ...)
		if not rng.is_active() or not key then
			return func(...)
		end
		local prev_key = spawning_plan_key
		local prev_slot = spawning_plan_slot
		spawning_plan_key = key
		spawning_plan_slot = 0
		return finish_plan_spawn(prev_key, prev_slot, pcall(func, ...))
	end

	-- Hook deferred dispatch directly instead of MutatorBase to avoid subclass hook drift.
	mod:hook(MutatorManager, "_flush_deferred_callbacks", function (func, self)
		if not rng.is_active() then
			return func(self)
		end

		local deferred_callbacks = self._deferred_callbacks
		if #deferred_callbacks == 0 then
			return
		end
		self._deferred_callbacks = {}

		local mutators = self._mutators
		for i = 1, #deferred_callbacks do
			local deferred = deferred_callbacks[i]
			local player, unit, callback = deferred.player, deferred.unit, deferred.callback
			if ALIVE[unit] then
				local is_minion_spawn = callback == "_on_minion_unit_spawned"
				local breed = is_minion_spawn and Breed.unit_breed_or_nil(unit) or nil
				for mutator_name, mutator in pairs(mutators) do
					if mutator:is_active() then
						local method = mutator[callback]
						if is_minion_spawn and mutator._is_server then
							run_for_unit(unit, breed, cached_buff_suffix(mutator_name), method, mutator, unit)
						else
							method(mutator, player or unit)
						end
					end
				end
			end
		end
	end)

	mod:hook(MutatorStimmedMinions, "_on_minion_aggroed", function (func, self, unit)
		if not rng.is_active() or not self._is_server then
			return func(self, unit)
		end
		local breed = Breed.unit_breed_or_nil(unit)
		return run_for_unit(unit, breed, "stim_eligible", func, self, unit)
	end)

	mod:hook(BtUseStimAction, "run", function (func, self, unit, breed, blackboard, scratchpad, action_data, dt, t)
		if not rng.is_active() then
			return func(self, unit, breed, blackboard, scratchpad, action_data, dt, t)
		end
		local stim_component = blackboard.stim
		if stim_component and stim_component.t_til_use == 0 then
			return run_for_unit(unit, breed, "stim_delay", func, self, unit, breed, blackboard, scratchpad, action_data, dt, t)
		end
		if scratchpad.apply_buff and t > scratchpad.apply_buff then
			return run_for_unit(unit, breed, "stim_buff", func, self, unit, breed, blackboard, scratchpad, action_data, dt, t)
		end
		return func(self, unit, breed, blackboard, scratchpad, action_data, dt, t)
	end)

	mod:hook(MonsterPacing, "_spawn_monster", function (func, self, monster, ...)
		return run_with_plan_key(plan_location_key("monster", monster), func, self, monster, ...)
	end)

	local function hook_spawner_location(func, self, location, ...)
		local key = plan_location_key("spawner:" .. mutator_id(self), location)
		if not key then
			return func(self, location, ...)
		end
		return run_with_plan_key(key, rng.run_once, key .. ":node", func, self, location, ...)
	end

	mod:hook(MutatorSpawner, "_trigger_runtime_spawn", hook_spawner_location)
	mod:hook(MutatorSpawner, "_trigger_init_spawn", hook_spawner_location)

	mod:hook(MinionSpawnManager, "spawn_minion", function (func, self, breed_name, position, rotation, side_id, optional_param_table)
		if not rng.is_active() then
			return func(self, breed_name, position, rotation, side_id, optional_param_table)
		end
		local resolved_name = self:replacement_breed(breed_name) or breed_name
		if not is_boss_breed(Breeds[resolved_name]) then
			return func(self, breed_name, position, rotation, side_id, optional_param_table)
		end

		local saved_seed = self._seed
		if spawning_plan_key then
			spawning_plan_slot = spawning_plan_slot + 1
			self._seed = rng.seed_for(spawning_plan_key .. ":" .. resolved_name .. ":" .. spawning_plan_slot)
		else
			self._seed = rng.next_seed("boss:loadout")
		end

		local ok, result = pcall(func, self, breed_name, position, rotation, side_id, optional_param_table)
		self._seed = saved_seed
		if not ok then
			error(result, 0)
		end
		return result
	end)

	return function ()
		spawning_plan_key = nil
		spawning_plan_slot = 0
	end
end
