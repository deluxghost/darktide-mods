local mod = get_mod("SoloPlay")
local Circumstances = require("scripts/settings/circumstance/circumstance_templates")
local MutatorTemplates = require("scripts/settings/mutator/mutator_templates")
local DangerSettings = require("scripts/settings/difficulty/danger_settings")
local Pickups = require("scripts/settings/pickup/pickups")
local HOST_TYPES = require("scripts/settings/network/matchmaking_constants").HOST_TYPES

local config = {
	SCHEMA_VERSION = 1,
}

local function selected(key)
	local value = mod:get(key)
	local lookup = {}
	if type(value) == "table" then
		for _, id in ipairs(value) do
			lookup[id] = true
		end
	elseif type(value) == "string" then
		for id in value:gmatch("[^:]+") do
			lookup[id] = true
		end
	end
	return lookup
end

local SLIDER_DEFAULTS = {
	exp_zones = 3,
	exp_pois = 4,
	exp_time = 15,
	exp_bonus = 5,
}

local function is_finite_number(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function valid_slider_value(key, value)
	if not is_finite_number(value) then
		return false
	end
	if key == "exp_zones" then
		return value >= 1 and value == math.floor(value)
	elseif key == "exp_pois" then
		return value >= 0 and value == math.floor(value)
	elseif key == "exp_time" then
		return value > 0
	elseif key == "exp_bonus" then
		return value >= 0
	end
	return false
end

function config.sanitize_slider(key, value)
	if valid_slider_value(key, value) then
		return value, true
	end
	return SLIDER_DEFAULTS[key], false
end

local STORE_CATALOG = {
	-- Fixed sanctuary supplies
	{ id = "health_station", price = 25, player_purchase_limit_per_store = 1 },
	{ id = "large_ammunition_crate", price = 10 },
	{ id = "small_grenade", price = 50 },
	-- Pocketable crates
	{ id = "medical_crate_pocketable", price = 75, charges = 1, random_spawn = true },
	{ id = "ammo_cache_pocketable", price = 75, charges = 1, random_spawn = true },
	-- Stimms
	{ id = "syringe_corruption_pocketable", price = 75, charges = 2, random_spawn = true },
	{ id = "syringe_power_boost_pocketable", price = 10, charges = 4, random_spawn = true },
	{ id = "syringe_speed_boost_pocketable", price = 10, charges = 4, random_spawn = true },
	{ id = "syringe_ability_boost_pocketable", price = 10, charges = 4, random_spawn = true },
	{ id = "expedition_time_syringe_timed", price = 100, charges = 1, random_spawn = true },
	-- Mines and snares
	{ id = "motion_detection_mine_explosive_pocketable", price = 75, charges = 2, random_spawn = true },
	{ id = "motion_detection_mine_fire_pocketable", price = 75, charges = 2, random_spawn = true },
	{ id = "motion_detection_mine_shock_pocketable", price = 75, charges = 2, random_spawn = true },
	-- Ordnance and support devices
	{ id = "expedition_grenade_big_pocketable", price = 75, charges = 2, random_spawn = true },
	{ id = "expedition_explosive_luggable_01", price = 50, charges = 1, random_spawn = true },
	{ id = "expedition_deployable_force_field_pocketable", price = 100, charges = 1, random_spawn = true },
	{ id = "expedition_grenade_artillery_strike_pocketable", price = 100, charges = 1, random_spawn = true },
	{ id = "expedition_grenade_airstrike_pocketable", price = 100, charges = 1, random_spawn = true },
	{
		id = "expedition_grenade_valkyrie_hover_pocketable",
		price = 150,
		charges = 1,
		player_purchase_limit_per_store = 1,
		random_spawn = true,
	},
}

local STORE_PRODUCTS = {}
for _, spec in ipairs(STORE_CATALOG) do
	STORE_PRODUCTS[spec.id] = spec
end

config.STORE_CATALOG = STORE_CATALOG
config.STORE_PRODUCTS = STORE_PRODUCTS

local function make_store_product(spec)
	local product = {
		price = spec.price,
	}
	if spec.charges ~= nil then
		product.charges = spec.charges
	end
	if spec.player_purchase_limit_per_store ~= nil then
		product.player_purchase_limit_per_store = spec.player_purchase_limit_per_store
	end
	if spec.random_spawn then
		product.random_spawn = true
	end
	return product
end

local function is_supported_store_product(id)
	return id == "health_station" or Pickups.by_name[id] ~= nil
end

local function append_unique(items, item)
	if not table.contains(items, item) then
		items[#items + 1] = item
	end
end

function config.apply_context(context)
	if context.mission_name ~= "exp_wastes" then
		return context
	end
	local env, heretic = selected("exp_env"), selected("exp_heretic")
	local day = env.storm and "dark" or mod:get("exp_daytime")
	local parts = {}
	if day == "dawn" or day == "dark" then
		parts[#parts + 1] = day
	end
	for _, id in ipairs({ "tornado", "storm", "flies" }) do
		if env[id] then
			parts[#parts + 1] = id
		end
	end
	for _, id in ipairs({ "dogs", "rotarm", "blight" }) do
		if heretic[id] then
			parts[#parts + 1] = id
		end
	end

	-- Native synchronization and audio require a single registered circumstance.
	local primary = parts[1]
	if env.storm then
		primary = heretic.blight and "stormblight" or "storm"
	elseif env.tornado and day == "dark" then
		primary = "tornadark"
	elseif env.tornado and heretic.dogs and day ~= "dawn" then
		primary = "tornadogs"
	elseif day == "dark" and heretic.dogs then
		primary = "darkdogs"
	end
	local danger = DangerSettings.danger_levels[mod:get("choose_difficulty")] or DangerSettings.danger_levels[3]
	local auric = danger and danger.is_auric
	local native = primary and ("exps_" .. primary .. (auric and "_au" or "")) or (auric and "exps_auric" or "default")
	if not Circumstances[native] then
		local base = parts[1] and ("exps_" .. parts[1])
		native = base and Circumstances[base] and base or "default"
		if auric then
			parts[#parts + 1] = "auric"
		end
	end
	context.circumstance_name = native
	context.current_location_index = 1

	local zones = config.sanitize_slider("exp_zones", mod:get("exp_zones"))
	local selection = mod:get("exp_store")
	local store
	if type(selection) == "table" then
		store = {}
		for _, name in ipairs(selection) do
			if type(name) == "string" and is_supported_store_product(name) then
				store[name] = true
			end
		end
		local all = true
		for _, spec in ipairs(STORE_CATALOG) do
			if is_supported_store_product(spec.id) and not store[spec.id] then
				all = false
				break
			end
		end
		if all then
			store = nil
		end
	end
	local options = {
		zones = zones,
		pois = config.sanitize_slider("exp_pois", mod:get("exp_pois")),
		final_extract = zones > 1 and mod:get("exp_final_extract") == true,
		auspex = mod:get("exp_auspex") ~= false,
		timer = mod:get("exp_timer") ~= false,
		minutes = config.sanitize_slider("exp_time", mod:get("exp_time")),
		bonus = zones > 1 and config.sanitize_slider("exp_bonus", mod:get("exp_bonus")) or 0,
		inventory = store,
		free = zones > 1 and mod:get("exp_free") == true,
		drops = mod:get("exp_drops") == true,
		intense = mod:get("exp_intense") == true,
		theme = Circumstances[native].theme_tag or "default",
		events = {},
		extra_mutators = {},
	}
	for _, event in ipairs(Circumstances[native].expedition_environmental_modifiers or {}) do
		append_unique(options.events, event)
	end
	for _, part in ipairs(parts) do
		local template = Circumstances["exps_" .. part]
		if template then
			for _, event in ipairs(template.expedition_environmental_modifiers or {}) do
				append_unique(options.events, event)
			end
			for _, id in ipairs(template.mutators or {}) do
				if not table.contains(Circumstances[native].mutators or {}, id) then
					append_unique(options.extra_mutators, id)
				end
			end
		end
	end
	if options.intense and not table.contains(Circumstances[native].mutators or {}, "mutator_add_resistance") then
		append_unique(options.extra_mutators, "mutator_add_resistance")
	end
	context.soloplay_expedition_options = options
	return context
end

local function requested_options(mechanism)
	local ctx = mechanism and mechanism._context
	if
		ctx
		and ctx.mission_name == "exp_wastes"
		and not ctx.server_channel
		and mechanism._is_owner
		and not mechanism._is_owner_mission_server
	then
		return ctx.soloplay_expedition_options
	end
end

local function launch_options(mechanism)
	local options = requested_options(mechanism)
	if not options then
		return nil
	end
	local session = Managers.multiplayer_session
	local boot = session and session._session_boot
	-- The incoming boot may be ready before it replaces the active session.
	if boot and (boot._connection_host or boot._connection_singleplayer) then
		return options
	end
	local host = session and session:host_type()
	if host == HOST_TYPES.singleplay then
		return options
	end
	if host == HOST_TYPES.player and Managers.connection and Managers.connection:is_host() then
		return options
	end
end

local function distribution_type(rule)
	if rule.type then
		return rule.type
	end
	for _, phase in ipairs(rule.phases) do
		for _, entry in ipairs(phase) do
			for _, tag in ipairs(entry.tags) do
				if tag == "type_opportunity" or tag == "type_extraction" then
					return tag
				end
			end
		end
	end
end

local function extend_curve(curve, zones)
	if curve and #curve > 0 then
		for i = #curve + 1, zones do
			curve[i] = table.clone_instance(curve[i - 1])
		end
	end
end

local function apply_shared_layout(template, options)
	local zones = options.zones
	local original_zones = template.default_session_location_amount
	template.default_session_location_amount = zones
	if options.auspex ~= nil then
		template.auspex_map = options.auspex
	end
	for i = #template.level_slot_distributions, 1, -1 do
		local rule = template.level_slot_distributions[i]
		local kind = distribution_type(rule)
		if kind == "type_opportunity" then
			if options.pois == 0 then
				table.remove(template.level_slot_distributions, i)
			else
				rule.complete_conditions.min, rule.complete_conditions.max = options.pois, options.pois
			end
		elseif kind == "type_extraction" then
			rule.only_final_section = options.final_extract
		end
	end
	-- The pickup distributor indexes these by location, not with a tail fallback.
	if template.loot_settings then
		extend_curve(template.loot_settings.ambient_location_multipliers, zones)
	end
	local scrap = template.scrap_settings and template.scrap_settings.ambient_location_multipliers
	if scrap then
		if #scrap > 1 and scrap[#scrap].max == 0 then
			local last = table.clone_instance(scrap[#scrap])
			local earlier
			for i = #scrap - 1, 1, -1 do
				if scrap[i].max > 0 then
					earlier = scrap[i]
					break
				end
			end
			if earlier then
				for i = original_zones, zones - 1 do
					if not scrap[i] or scrap[i].max == 0 then
						scrap[i] = table.clone_instance(earlier)
					end
				end
			end
			scrap[zones] = last
		else
			extend_curve(scrap, zones)
		end
	end
	if template.pickup_settings then
		extend_curve(template.pickup_settings, zones)
	end
	local store_pickups = template.store_info and template.store_info.pickups
	if store_pickups then
		for _, spec in ipairs(STORE_CATALOG) do
			local id = spec.id
			if
				not store_pickups[id]
				and is_supported_store_product(id)
				and (not options.inventory or options.inventory[id])
			then
				store_pickups[id] = make_store_product(spec)
			end
		end
		for name, product in pairs(store_pickups) do
			if options.inventory and not options.inventory[name] then
				store_pickups[name] = nil
			elseif options.free then
				product.price = 0
			end
		end
	end
	template.theme_tags = { options.theme }
	template.environmental_modifiers = options.events
	template.max_environmental_modifiers_per_location = #options.events
end

config.apply_shared_layout = apply_shared_layout

local function apply_authoritative_settings(template, options)
	template.auspex_map = options.auspex
	if options.timer then
		local timer = template.timer_settings or {}
		timer.per_location = nil
		timer.total_time, timer.max_time = options.minutes * 60, nil
		timer.bonus_from_safe_zone = options.bonus * 60
		template.timer_settings = timer
	else
		template.timer_settings = {}
	end
	if options.drops then
		template.pickup_settings = template.pickup_settings or {}
		local pickups_by_name = Pickups.by_name
		for i = 1, options.zones do
			local location_pickups = template.pickup_settings[i]
			if not location_pickups then
				location_pickups = {}
				template.pickup_settings[i] = location_pickups
			end
			location_pickups.secondary = location_pickups.secondary or {}
			local drops = location_pickups.secondary.expedition_store_drops
			if not drops then
				drops = {}
				location_pickups.secondary.expedition_store_drops = drops
			end
			local store_pickups = template.store_info and template.store_info.pickups or {}
			for name, product in pairs(store_pickups) do
				local pickup = pickups_by_name[name]
				if product.random_spawn and pickup and pickup.group == "pocketable" then
					drops[name] = { 1 }
				end
			end
		end
	end
	if options.intense then
		local pacing = template.pacing_settings
		if pacing then
			if type(pacing.progress_base_rate) == "number" then
				pacing.progress_base_rate = pacing.progress_base_rate * 1.2
			end
			if type(pacing.progress_rate_per_second) == "number" then
				pacing.progress_rate_per_second = math.max(pacing.progress_rate_per_second * 2, 1 / 300)
			end
			if type(pacing.progress_rate_per_location) == "number" then
				pacing.progress_rate_per_location = math.max(pacing.progress_rate_per_location * 2, 0.2)
			end
		end
	end
end

mod:hook("MechanismExpedition", "_setup_levels_spawner", function (func, self, template, seed, layout, circumstance, ...)
	local options = launch_options(self)
	if not options then
		return func(self, template, seed, layout, circumstance, ...)
	end
	local assembled = table.clone_instance(template)
	apply_shared_layout(assembled, options)
	apply_authoritative_settings(assembled, options)
	self._expedition_template = assembled
	-- Generate from the assembled template, without named layout or circumstance overrides.
	return func(self, assembled, seed, nil, "default", ...)
end)

-- Disabled auspex maps never equip slot_device; suppress the empty-slot HUD flash.
mod:hook_safe("ExpeditionNavigationHandler", "set_active", function (self)
	if self._auspex_map == false then
		self._pulse_auspex_weapon = nil
	end
end)

-- Untimed runs can receive time bonuses, but have no timer objective.
mod:hook("ExpeditionTimerHandler", "event_add_expedition_time_bonus", function (func, self, ...)
	if self._is_server and self._enabled == false then
		local mechanism = Managers.mechanism and Managers.mechanism:current_mechanism()
		if requested_options(mechanism) then
			return
		end
	end
	return func(self, ...)
end)

-- Filter disabled fixed sanctuary products before stocking and disable unchecked health stations.
mod:hook("ExpeditionStoreHandler", "_server_update_safe_zone", function (func, self, force_update, ...)
	local mechanism = Managers.mechanism and Managers.mechanism:current_mechanism()
	local options = self._is_server and launch_options(mechanism)
	local safe_zone_section = options
		and options.inventory
		and self._game_mode
		and self._game_mode:get_active_safe_zone_section()
	if safe_zone_section then
		local current_section = self._expedition and self._expedition[safe_zone_section.index]
		local store_product_info = current_section and current_section.store_info and current_section.store_info.pickups
		if store_product_info then
			local store_units = safe_zone_section.store_units
			if store_units and not safe_zone_section.store_stocked then
				for i = #store_units, 1, -1 do
					local store_unit = store_units[i]
					local pickup_ext = ScriptUnit.has_extension(store_unit, "pickup_system")
					if pickup_ext and pickup_ext:has_next_item() and pickup_ext:spawnable_pickups_amount() > 0 then
						local component = pickup_ext._components and pickup_ext._components[1]
						local spawnable = component and component.spawnable_pickups
						if type(spawnable) == "table" then
							local allowed = false
							for _, pickup_name in ipairs(spawnable) do
								if store_product_info[pickup_name] then
									allowed = true
									break
								end
							end
							if not allowed then
								table.remove(store_units, i)
							end
						end
					end
				end
			end
			if not store_product_info.health_station and not safe_zone_section._soloplay_hs_disabled then
				local level = safe_zone_section.safe_zone_level
				if level then
					local ready = true
					local level_units = Level.units(level)
					for i = 1, #level_units do
						local unit = level_units[i]
						local hs = unit and ScriptUnit.has_extension(unit, "health_station_system")
						if hs then
							hs._distributed_charges = 0
							if hs._first_frame_setup then
								if hs:charge_amount() > 0 then
									hs:set_charge_amount(0)
									hs:sync_charge_amount()
									hs:play_anim("close")
								end
								local interactee = ScriptUnit.has_extension(unit, "interactee_system")
								if interactee then
									interactee:set_active(false)
								end
							else
								ready = false
							end
						end
					end
					if ready then
						safe_zone_section._soloplay_hs_disabled = true
					end
				end
			end
		end
	end
	return func(self, force_update, ...)
end)

mod:hook("MutatorManager", "_load_mutators", function (func, self, circumstance, ...)
	local mechanism = Managers.mechanism and Managers.mechanism:current_mechanism()
	local options = self._is_server and launch_options(mechanism)
	if not options then
		return func(self, circumstance, ...)
	end
	func(self, circumstance, ...)
	local names = options.extra_mutators
	for _, name in ipairs(names) do
		local spec = MutatorTemplates[name]
		if spec and not self._mutators[name] then
			local class = require(spec.class)
			local instance = class:new(
				self._is_server,
				self._network_event_delegate,
				spec,
				self._nav_world,
				self._world,
				self._level_seed
			)
			self._mutators[name] = instance
		end
	end
end)

return config
