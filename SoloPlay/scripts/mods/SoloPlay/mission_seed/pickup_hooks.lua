local mod = get_mod("SoloPlay")
local HealthStationSystem = require("scripts/extension_systems/health_station/health_station_system")
local PickupSpawnerExtension = require("scripts/extension_systems/pickups/pickup_spawner_extension")
local PickupSystem = require("scripts/extension_systems/pickups/pickup_system")

local orig_pairs = nil
local active_overrides = nil

local function unit_sort_key(unit)
	local unit_spawner = Managers.state and Managers.state.unit_spawner
	if unit_spawner then
		local level_index, level_name_hash = unit_spawner:level_index(unit)
		if type(level_index) == "number" then
			return string.format("L:%s:%08d", tostring(level_name_hash or 0), level_index)
		end
	end
	local pos = Unit.world_position(unit, 1)
	return string.format(
		"P:%+010d,%+010d,%+010d",
		math.floor(pos.x * 100 + 0.5),
		math.floor(pos.y * 100 + 0.5),
		math.floor(pos.z * 100 + 0.5)
	)
end

local function make_sorted_iter(t, key_func)
	local keys = {}
	local sort_keys = key_func and {} or nil
	for k in orig_pairs(t) do
		keys[#keys + 1] = k
		if sort_keys then
			sort_keys[k] = key_func(k)
		end
	end
	if sort_keys then
		table.sort(keys, function (a, b)
			return sort_keys[a] < sort_keys[b]
		end)
	else
		table.sort(keys, function (a, b)
			return tostring(a) < tostring(b)
		end)
	end
	local i = 0
	return function ()
		i = i + 1
		local k = keys[i]
		if k ~= nil then
			return k, t[k]
		end
	end
end

local function deterministic_pairs(t)
	local mode = active_overrides and active_overrides[t]
	if mode == "unit" then
		return make_sorted_iter(t, unit_sort_key)
	elseif mode == "key" then
		return make_sorted_iter(t, nil)
	end
	return orig_pairs(t)
end

local function finish_pairs_scope(prev_overrides, ok, ...)
	active_overrides = prev_overrides
	if not prev_overrides and orig_pairs then
		pairs = orig_pairs
		orig_pairs = nil
	end
	if not ok then
		error(..., 0)
	end
	return ...
end

local function with_sorted_pairs(overrides, func, ...)
	local prev_overrides = active_overrides
	if not prev_overrides then
		orig_pairs = pairs
		pairs = deterministic_pairs
	end
	active_overrides = overrides
	return finish_pairs_scope(prev_overrides, pcall(func, ...))
end

local function register_pool_tables(overrides, pool, depth)
	if type(pool) ~= "table" or depth <= 0 then
		return
	end
	overrides[pool] = "key"
	for _, sub in (orig_pairs or pairs)(pool) do
		if type(sub) == "table" then
			register_pool_tables(overrides, sub, depth - 1)
		end
	end
end

return function (rng)
	mod:hook(HealthStationSystem, "_distribute_charges_to_stations", function (func, self)
		if not rng.is_active() then
			return func(self)
		end
		local overrides = {
			[self._unit_to_extension_map] = "unit",
		}
		return rng.run_stream(
			"scripts/extension_systems/health_station/health_station_system:_distribute_charges_to_stations",
			with_sorted_pairs,
			overrides,
			func,
			self
		)
	end)

	mod:hook(PickupSpawnerExtension, "setup_from_component", function (func, self, component, ...)
		if rng.is_active() and self._is_server then
			self._seed = rng.seed_for("pickup_spawner:" .. unit_sort_key(self._unit) .. ":" .. tostring(#self._components + 1))
		end
		return func(self, component, ...)
	end)

	mod:hook(PickupSystem, "_fetch_settings", function (func, self)
		local pools = func(self)
		if active_overrides and type(pools) == "table" then
			register_pool_tables(active_overrides, pools, 3)
		end
		return pools
	end)

	mod:hook(PickupSystem, "_populate_pickups", function (func, self)
		if not rng.is_active() then
			return func(self)
		end
		local overrides = {
			[self._unit_to_extension_map] = "unit",
		}
		return rng.run_stream(
			"scripts/extension_systems/pickups/pickup_system:_populate_pickups",
			with_sorted_pairs,
			overrides,
			func,
			self
		)
	end)
end
