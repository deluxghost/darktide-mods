local mod = get_mod("CrosshairGenius")
local Action = require("scripts/utilities/action/action")
local Ammo = require("scripts/utilities/ammo")
local AttackPositioning = require("scripts/utilities/attack/attack_positioning")
local AttackSettings = require("scripts/settings/damage/attack_settings")
local Breed = require("scripts/utilities/breed")
local BuffTemplates = require("scripts/settings/buff/buff_templates")
local FixedFrame = require("scripts/utilities/fixed_frame")
local HazardPropSettings = require("scripts/settings/hazard_prop/hazard_prop_settings")
local Health = require("scripts/utilities/health")
local HitZone = require("scripts/utilities/attack/hit_zone")
local PlayerCharacterConstants = require("scripts/settings/player_character/player_character_constants")
local WeaponTemplate = require("scripts/utilities/weapon/weapon_template")

local slot_configuration = PlayerCharacterConstants.slot_configuration
local hazard_content_enum = HazardPropSettings.hazard_content
local hazard_state_enum = HazardPropSettings.hazard_state
local HIT_ZONE_AFRO = HitZone.hit_zone_names.afro

local RuntimeContext = {}

local RELOAD_VENT_ACTION_KINDS = {
	reload_shotgun = true,
	reload_state = true,
	vent_warp_charge = true,
}

local SPECIAL_ACTION_KINDS = {
	activate_special = true,
	melee_explosive = true,
	overload_charge_weapon_special = true,
	ranged_load_special = true,
	toggle_special = true,
	toggle_special_with_block = true,
	vent_overheat = true,
}

local SECONDARY_ACTION_KINDS = {
	aim = true,
	block = true,
	block_aiming = true,
	block_windup = true,
	overload_charge_position_finder = true,
	push = true,
}

local MAX_RAYCAST_RANGE = 80
local DEFAULT_WINDUP_PROC_INTERVAL = 0.25
local BACKSTAB_CACHE_WINDOW = 0.55
local MAX_SWING_CACHE = 16
local DEFAULT_INPUT_KEY = "__default"

local swing_backstab_cache = {}
local active_backstab_flag = false
local active_backstab_expires_t = 0

local windup_chain_cache = {}
local windup_template_cache = {}
local breed_info_cache = {}

local function current_gameplay_t()
	local time_manager = Managers and Managers.time

	if time_manager and time_manager:has_timer("gameplay") then
		return time_manager:time("gameplay")
	end

	return 0
end

local function is_local_player_unit(unit)
	if not unit then
		return false
	end

	local player_manager = Managers and Managers.player
	local player = player_manager and player_manager:local_player(1)

	return player ~= nil and player.player_unit == unit
end

RuntimeContext.record_local_melee_hit = function (hit_unit, player_unit, hit_position, damage_profile)
	if not hit_unit or not player_unit or not is_local_player_unit(player_unit) then
		return
	end

	local ok, is_flanking = pcall(
		AttackPositioning.is_backstabbing,
		hit_unit,
		player_unit,
		AttackSettings.attack_types.melee,
		damage_profile
	)

	if not ok then
		return
	end

	local now = current_gameplay_t()
	local px, py, pz = 0, 0, 0

	if hit_position then
		px, py, pz = Vector3.to_elements(hit_position)
	end

	swing_backstab_cache[#swing_backstab_cache + 1] = {
		is_backstab = is_flanking == true,
		profile_name = damage_profile and damage_profile.name or nil,
		t = now,
		x = px,
		y = py,
		z = pz,
	}

	if #swing_backstab_cache > MAX_SWING_CACHE then
		table.remove(swing_backstab_cache, 1)
	end
end

RuntimeContext.on_attack_result = function (attacked_unit, attacking_unit, attack_type, damage_profile, hit_world_position)
	if not is_local_player_unit(attacking_unit) then
		return
	end

	local now = current_gameplay_t()

	if attack_type ~= AttackSettings.attack_types.melee then
		active_backstab_flag = false
		active_backstab_expires_t = 0

		return
	end

	local is_backstab = false

	if attacked_unit and Unit.alive(attacked_unit) then
		local ok, is_flanking = pcall(AttackPositioning.is_backstabbing, attacked_unit, attacking_unit, attack_type, damage_profile)

		is_backstab = ok and is_flanking == true or false
	else
		local profile_name = damage_profile and damage_profile.name or nil
		local hx, hy, hz
		if hit_world_position then
			hx, hy, hz = Vector3.to_elements(hit_world_position)
		end

		local best_dist_sq = math.huge

		for i = #swing_backstab_cache, 1, -1 do
			local entry = swing_backstab_cache[i]

			if now - entry.t <= BACKSTAB_CACHE_WINDOW then
				local profile_ok = not profile_name or not entry.profile_name or entry.profile_name == profile_name

				if profile_ok then
					if hx then
						local dx = entry.x - hx
						local dy = entry.y - hy
						local dz = entry.z - hz
						local dist_sq = dx * dx + dy * dy + dz * dz

						if dist_sq < best_dist_sq then
							best_dist_sq = dist_sq
							is_backstab = entry.is_backstab
						end
					else
						is_backstab = entry.is_backstab

						break
					end
				end
			end
		end
	end

	active_backstab_flag = is_backstab
	active_backstab_expires_t = now + BACKSTAB_CACHE_WINDOW
end

local function is_in_hub()
	local game_mode = Managers and Managers.state and Managers.state.game_mode

	return game_mode and game_mode:game_mode_name() == "hub" or false
end

local function map_hazard_content(raw_content)
	if raw_content == hazard_content_enum.explosion then
		return "explosion"
	elseif raw_content == hazard_content_enum.fire then
		return "fire"
	end

	return nil
end

local function clear_aim_parts(aim_parts)
	aim_parts.normal = false
	aim_parts.weakspot = false
	aim_parts.backstab = false
end

local function is_backstabbing_fast(hit_unit, player_unit, breed, target_unit_data)
	local attacking_pos = POSITION_LOOKUP[player_unit]
	local attacked_pos = POSITION_LOOKUP[hit_unit]

	if not attacking_pos or not attacked_pos then
		return false
	end

	local px, py = Vector3.to_elements(attacking_pos)
	local tx, ty = Vector3.to_elements(attacked_pos)
	local dx = tx - px
	local dy = ty - py
	local len_sq = dx * dx + dy * dy

	if len_sq <= 1e-8 then
		return false
	end

	local rotation

	if Breed.is_player(breed) then
		local fp = target_unit_data and target_unit_data:read_component("first_person")

		rotation = fp and fp.rotation
	else
		rotation = Unit.world_rotation(hit_unit, 1)
	end

	if not rotation then
		return false
	end

	local fx, fy = Vector3.to_elements(Quaternion.forward(rotation))
	local flen_sq = fx * fx + fy * fy

	if flen_sq <= 1e-8 then
		return false
	end

	return (dx * fx + dy * fy) > 0.5 * math.sqrt(len_sq * flen_sq)
end

local function compute_enemy_aim_parts(target, frame)
	local breed = frame.target_breed
	local hit_zone_name = frame.target_hit_zone_name
	local weakspot_types = breed and breed.hit_zone_weakspot_types
	local weakspot_type = weakspot_types and weakspot_types[hit_zone_name]
	local is_weakspot = weakspot_type ~= nil and weakspot_type ~= "shield"
	local is_backstab = is_backstabbing_fast(frame.target_hit_unit, frame.player_unit, breed, frame.target_unit_data)
	local aim_parts = target.aim_parts

	aim_parts.weakspot = is_weakspot
	aim_parts.backstab = is_backstab
	aim_parts.normal = not is_weakspot and not is_backstab
end

local function breed_info(breed)
	local info = breed_info_cache[breed]

	if not info then
		info = {
			enemy_type = mod.game_catalog.classify_breed_category(breed),
			enemy_id = mod.game_catalog.canonical_breed_id(breed.name),
		}
		breed_info_cache[breed] = info
	end

	return info
end

local function resolve_target_actor(actor, player_unit, target, frame, side_system, need_aim_parts)
	local hit_unit = actor and Actor.unit(actor)

	if not hit_unit or hit_unit == player_unit or not Unit.alive(hit_unit) then
		return false
	end

	local target_unit_data = ScriptUnit.has_extension(hit_unit, "unit_data_system")
	local hit_zone = target_unit_data and target_unit_data:hit_zone(actor)
	local hit_zone_name = hit_zone and hit_zone.name

	if hit_zone_name == HIT_ZONE_AFRO or Health.is_ragdolled(hit_unit) then
		return false
	end

	local hazard_ext = ScriptUnit.has_extension(hit_unit, "hazard_prop_system")

	if hazard_ext then
		local state = hazard_ext:current_state()

		if state ~= hazard_state_enum.broken and state ~= hazard_state_enum.exploding then
			local content = map_hazard_content(hazard_ext:content())

			if content then
				target.category = "explosive"
				target.explosive_content = content
			end
		end

		return true
	end

	local breed = target_unit_data and target_unit_data:breed()

	if breed and HEALTH_ALIVE[hit_unit] then
		if side_system and side_system:is_enemy(player_unit, hit_unit) then
			local info = breed_info(breed)

			target.category = "enemy"
			target.enemy_type = info.enemy_type
			target.enemy_id = info.enemy_id
			frame.target_hit_unit = hit_unit
			frame.target_breed = breed
			frame.target_unit_data = target_unit_data
			frame.target_hit_zone_name = hit_zone_name

			if need_aim_parts then
				compute_enemy_aim_parts(target, frame)
				frame.aim_parts_sampled = true
			end

			return true
		elseif side_system and side_system:is_ally(player_unit, hit_unit) then
			target.category = "ally"

			return true
		end
	end

	if not target_unit_data and not hazard_ext then
		return true
	end

	return false
end

local function update_target_context(target, frame, need_aim_parts)
	target.category = "none"
	target.enemy_type = nil
	target.enemy_id = nil
	target.explosive_content = nil
	clear_aim_parts(target.aim_parts)
	frame.target_hit_unit = nil
	frame.target_breed = nil
	frame.target_unit_data = nil
	frame.target_hit_zone_name = nil

	local player_unit = frame.player_unit
	local unit_data_extension = frame.unit_data_extension

	if not player_unit or not unit_data_extension then
		return
	end

	local level_world = Managers.world and Managers.world:has_world("level_world") and Managers.world:world("level_world")
	local physics_world = level_world and World.physics_world(level_world)

	if not physics_world then
		return
	end

	local first_person_comp = unit_data_extension:read_component("first_person")

	if not first_person_comp then
		return
	end

	local origin = first_person_comp.position
	local forward = Quaternion.forward(first_person_comp.rotation)

	-- Fast path: closest hit avoids Lua table allocation in common cases.
	local closest_hit, _, _, _, closest_actor = PhysicsWorld.raycast(
		physics_world,
		origin,
		forward,
		MAX_RAYCAST_RANGE,
		"closest",
		"types",
		"both",
		"collision_filter",
		"filter_player_character_shooting_raycast"
	)

	if not closest_hit or not closest_actor then
		return
	end

	local side_system = Managers.state and Managers.state.extension and Managers.state.extension:system("side_system")

	if resolve_target_actor(closest_actor, player_unit, target, frame, side_system, need_aim_parts) then
		return
	end

	local hits = PhysicsWorld.raycast(
		physics_world,
		origin,
		forward,
		MAX_RAYCAST_RANGE,
		"all",
		"types",
		"both",
		"max_hits",
		32,
		"collision_filter",
		"filter_player_character_shooting_raycast"
	)

	if not hits then
		return
	end

	for i = 1, #hits do
		if resolve_target_actor(hits[i][4], player_unit, target, frame, side_system, need_aim_parts) then
			return
		end
	end
end

local function resolve_windup_chain_times(action_settings, used_input)
	local by_input = windup_chain_cache[action_settings]
	local input_key = used_input or DEFAULT_INPUT_KEY

	if by_input and by_input[input_key] then
		local cached = by_input[input_key]

		return cached.raw, cached.latest
	end

	local chains = action_settings.allowed_chain_actions
	local heavy_chain = type(chains) == "table" and chains.heavy_attack
	local raw_chain_time = type(heavy_chain) == "table" and heavy_chain.chain_time

	if type(raw_chain_time) == "table" then
		raw_chain_time = raw_chain_time[used_input] or raw_chain_time.default
	end

	local latest_chain_time = type(raw_chain_time) == "number" and raw_chain_time or 0

	if type(chains) == "table" then
		for _, chain_data in pairs(chains) do
			if type(chain_data) == "table" then
				local ct = chain_data.chain_time

				if type(ct) == "table" then
					ct = ct[used_input] or ct.default
				end
				if type(ct) == "number" and ct > latest_chain_time then
					latest_chain_time = ct
				end
			end
		end
	end

	if not by_input then
		by_input = {}
		windup_chain_cache[action_settings] = by_input
	end

	by_input[input_key] = {
		raw = raw_chain_time,
		latest = latest_chain_time,
	}

	return raw_chain_time, latest_chain_time
end

local function resolve_windup_template_triggers(template)
	local cached = windup_template_cache[template]

	if cached ~= nil then
		return cached or 0
	end

	local proc_events = template.proc_events
	local triggers = false

	if type(proc_events) == "table" and proc_events.on_windup_trigger then
		local count = template.max_stacks or 0

		if template.child_buff_template then
			local child = BuffTemplates[template.child_buff_template]

			if child and child.max_stacks then
				count = child.max_stacks
			end
		elseif template.name == "ogryn_windup_increases_power_parent" then
			local child = BuffTemplates.ogryn_windup_increases_power_child

			if child and child.max_stacks then
				count = child.max_stacks
			end
		end

		triggers = count > 0 and count or false
	end

	windup_template_cache[template] = triggers

	return triggers or 0
end

local function compute_melee_windup_charge_pct(context, player_unit, player_extensions, wielded_slot, weapon_action_comp, action_settings)
	if not weapon_action_comp or not action_settings then
		return 0
	end

	local kind = action_settings.kind

	if kind ~= "windup" and kind ~= "block_windup" then
		return 0
	end

	local fixed_t = FixedFrame.get_latest_fixed_time()
	local start_t = weapon_action_comp.start_t or fixed_t
	local elapsed = math.max(0, fixed_t - start_t)
	local time_scale = weapon_action_comp.time_scale or 1
	local raw_chain_time, latest_chain_time = resolve_windup_chain_times(action_settings, weapon_action_comp.used_input)

	local max_triggers = 0
	local buff_ext = player_extensions and player_extensions.buff

	if buff_ext and buff_ext.buffs then
		local buffs = buff_ext:buffs()
		local buff_count = #buffs
		local cache = context._windup_cache

		if cache.player_unit == player_unit and cache.wielded_slot == wielded_slot
			and cache.start_t == start_t and cache.buff_count == buff_count
		then
			max_triggers = cache.max_triggers
		else
			for i = 1, buff_count do
				local buff = buffs[i]
				local template = buff and buff:template()

				if template then
					local triggers = resolve_windup_template_triggers(template)

					if triggers > max_triggers then
						local slot_ok = true

						if buff.item_slot_name then
							local buff_slot = buff:item_slot_name()

							if buff_slot and buff_slot ~= wielded_slot then
								slot_ok = false
							end
						end

						if slot_ok then
							max_triggers = triggers
						end
					end
				end
			end

			cache.player_unit = player_unit
			cache.wielded_slot = wielded_slot
			cache.start_t = start_t
			cache.buff_count = buff_count
			cache.max_triggers = max_triggers
		end
	end

	local proc_interval = action_settings.proc_time_interval or DEFAULT_WINDUP_PROC_INTERVAL
	local target_time

	if max_triggers > 0 and latest_chain_time > 0 then
		target_time = latest_chain_time + (max_triggers - 1) * proc_interval
	elseif type(raw_chain_time) == "number" and raw_chain_time > 0 then
		target_time = raw_chain_time / math.max(0.01, time_scale)
	elseif latest_chain_time > 0 then
		target_time = latest_chain_time / math.max(0.01, time_scale)
	else
		return 0
	end

	local end_t = weapon_action_comp.end_t

	if type(end_t) == "number" and end_t > start_t then
		target_time = math.min(target_time, end_t - start_t)
	end

	if target_time <= 0 then
		return 100
	end

	return math.clamp(elapsed / target_time, 0, 1) * 100
end

local function ensure_current_action(frame)
	if frame.action_resolved then
		return frame.current_action_name, frame.action_settings
	end

	frame.action_resolved = true

	local weapon_action = frame.weapon_action
	local weapon_template = frame.weapon_template

	if weapon_action and weapon_template then
		local action_name, action_settings = Action.current_action(weapon_action, weapon_template)

		frame.current_action_name = action_name
		frame.action_settings = action_settings

		return action_name, action_settings
	end

	frame.current_action_name = nil
	frame.action_settings = nil

	return nil, nil
end

local function resolve_action_role(
	wielded_slot,
	slot_type,
	weapon_template,
	action_role_map,
	current_action_name,
	action_settings,
	unit_data_extension
)
	local combat_ability_action = unit_data_extension:read_component("combat_ability_action")

	if (
		slot_type == "ability" and wielded_slot == "slot_combat_ability"
		and not (weapon_template and WeaponTemplate.is_grenade(weapon_template))
	) or (combat_ability_action and combat_ability_action.current_action_name and combat_ability_action.current_action_name ~= "none") then
		return "combat_ability"
	end

	local action_kind = current_action_name ~= "none" and action_settings and action_settings.kind or nil

	if action_kind and RELOAD_VENT_ACTION_KINDS[action_kind] then
		return "reload_vent"
	end

	local mapped_role = action_role_map and current_action_name and action_role_map[current_action_name]

	if (action_kind and SPECIAL_ACTION_KINDS[action_kind]) or mapped_role == "special" then
		return "special"
	end

	local alternate_fire = unit_data_extension:read_component("alternate_fire")
	local block = unit_data_extension:read_component("block")

	if (alternate_fire and alternate_fire.is_active == true) or (block and block.is_blocking == true)
		or (action_kind and SECONDARY_ACTION_KINDS[action_kind]) or mapped_role == "secondary"
	then
		return "secondary"
	end

	return "primary"
end

RuntimeContext.default_preview_state = function ()
	return {
		hit_active = false,
		hit_parts = {},
		hit_results = {},
		metric_value = 0.6,
		special_active = false,
		spread_locked = true,
		spread_pitch = 1.0,
		spread_yaw = 1.0,
	}
end

RuntimeContext.apply_preview_state = function (context, state)
	local preview_hit_indicator = state.hit_active == true
	local hit_indicator = mod.hit_indicator_presentation.preview_context(state)

	hit_indicator.draw = preview_hit_indicator
	hit_indicator.progress = preview_hit_indicator and 1 or 0

	context._is_preview = true
	context._preview_metric.value = math.clamp(state.metric_value or 0, 0, 1)
	context._preview_metric.min = 0
	context._preview_metric.max = 1
	context._preview_metric.interval = nil
	context.spread.raw_yaw = state.spread_yaw
	context.spread.raw_pitch = state.spread_pitch
	context.spread.scalar = 1
	context.spread.scalar_horizontal = 1
	context.spread.scalar_vertical = 1
	context.spread.yaw = state.spread_yaw
	context.spread.pitch = state.spread_pitch
	context.special_indicator.draw = state.special_active
	context.special_indicator.active = state.special_active
	context.special_indicator.weapon_special_active = state.special_active
	context.hit_indicator = hit_indicator
	context.has_hit_tags = mod.hit_indicator_presentation.fill_active_tags(hit_indicator, context.hit_tags)

	return context
end

RuntimeContext.create = function ()
	return {
		_equip_cache = {
			action_role_map = nil,
			archetype = nil,
			category = nil,
			family = nil,
			has_overheat = false,
			initialized = false,
			item = nil,
			mark = nil,
			max_special_charges = nil,
			player_unit = nil,
			slot_type = nil,
			supports_charge = false,
			supports_special_state = false,
			suppressed_by_template = false,
			weapon_template = nil,
			wielded_slot = nil,
		},
		_equip_revision = 0,
		_frame = {
			action_resolved = false,
			action_role_map = nil,
			action_role_sampled = false,
			action_settings = nil,
			aim_parts_sampled = false,
			ammo_sampled = false,
			charge_sampled = false,
			current_action_name = nil,
			has_overheat = false,
			max_special_charges = nil,
			overheat_sampled = false,
			peril_sampled = false,
			player_extensions = nil,
			player_unit = nil,
			slot_comp = nil,
			slot_comp_resolved = false,
			slot_type = nil,
			special_charges_sampled = false,
			target_breed = nil,
			target_hit_unit = nil,
			target_hit_zone_name = nil,
			target_sampled = false,
			target_unit_data = nil,
			unit_data_extension = nil,
			weapon_action = nil,
			weapon_template = nil,
			wielded_slot = nil,
		},
		_is_preview = false,
		_lazy_active = false,
		_metric_values = {
			ammo_clip = { value = 0, min = 0, max = 1, interval = nil },
			ammo_total = { value = 0, min = 0, max = 1, interval = nil },
			charge = { value = 0, min = 0, max = 1, interval = nil },
			overheat = { value = 0, min = 0, max = 1, interval = nil },
			peril = { value = 0, min = 0, max = 1, interval = nil },
			special_charges = { value = 0, min = 0, max = 1, interval = nil },
		},
		_preview_metric = { value = 0, min = 0, max = 1, interval = nil },
		_windup_cache = {
			buff_count = -1,
			max_triggers = 0,
			player_unit = nil,
			start_t = nil,
			wielded_slot = nil,
		},
		action_role = "primary",
		archetype = nil,
		crosshair_visible = true,
		metric = nil,
		equipment = {
			category = nil,
			family = nil,
			mark = nil,
			slot = nil,
			supports_charge = false,
			supports_overheat = false,
			supports_special_charges = false,
			supports_special_state = false,
			template = nil,
			template_name = "",
		},
		has_hit_tags = false,
		hit_indicator = {
			attack_result = nil,
			backstab = false,
			critical = false,
			damage_efficiency = nil,
			did_damage = true,
			draw = false,
			progress = 0,
			weakspot = false,
		},
		hit_tags = mod.hit_indicator_presentation.create_tags_table(),
		in_hub = false,
		native_crosshair_type = "none",
		resources = {
			charge_pct = nil,
			peril_pct = nil,
			overheat_pct = nil,
			special_charges_pct = nil,
			ammo_clip_pct = nil,
			ammo_total_pct = nil,
		},
		special_indicator = {
			active = false,
			draw = false,
			weapon_special_active = false,
		},
		spread = {
			pitch = 0,
			raw_pitch = 0,
			raw_yaw = 0,
			scalar = 1,
			scalar_horizontal = 1,
			scalar_vertical = 1,
			yaw = 0,
		},
		target = {
			aim_parts = {
				backstab = false,
				normal = false,
				weakspot = false,
			},
			category = "none",
			enemy_id = nil,
			enemy_type = nil,
			explosive_content = nil,
		},
	}
end

local function ensure_weapon_slot_comp(frame)
	if frame.slot_comp_resolved then
		return frame.slot_comp
	end

	frame.slot_comp_resolved = true

	if frame.slot_type == "weapon" and frame.wielded_slot and frame.unit_data_extension then
		frame.slot_comp = frame.unit_data_extension:read_component(frame.wielded_slot)
	else
		frame.slot_comp = nil
	end

	return frame.slot_comp
end

RuntimeContext.ensure_action_role = function (context)
	if not context._lazy_active then
		return context.action_role
	end

	local frame = context._frame

	if frame.action_role_sampled then
		return context.action_role
	end

	frame.action_role_sampled = true

	if frame.unit_data_extension and frame.weapon_template then
		local current_action_name, action_settings = ensure_current_action(frame)

		context.action_role = resolve_action_role(
			frame.wielded_slot,
			frame.slot_type,
			frame.weapon_template,
			frame.action_role_map,
			current_action_name,
			action_settings,
			frame.unit_data_extension
		)
	else
		context.action_role = "primary"
	end

	return context.action_role
end

RuntimeContext.ensure_charge = function (context)
	if not context._lazy_active then
		return context.resources.charge_pct
	end

	local frame = context._frame

	if frame.charge_sampled then
		return context.resources.charge_pct
	end

	frame.charge_sampled = true

	local resources = context.resources

	resources.charge_pct = nil

	if frame.weapon_template and frame.unit_data_extension then
		local equipment = context.equipment

		if equipment.supports_charge then
			local charge_comp = frame.unit_data_extension:read_component("action_module_charge")

			resources.charge_pct = math.clamp(((charge_comp and charge_comp.charge_level) or 0) * 100, 0, 100)
		elseif equipment.category == "melee" then
			local _, action_settings = ensure_current_action(frame)

			resources.charge_pct = compute_melee_windup_charge_pct(
				context,
				frame.player_unit,
				frame.player_extensions,
				frame.wielded_slot,
				frame.weapon_action,
				action_settings
			)
		end
	end

	return resources.charge_pct
end

RuntimeContext.ensure_peril = function (context)
	if not context._lazy_active then
		return context.resources.peril_pct
	end

	local frame = context._frame

	if frame.peril_sampled then
		return context.resources.peril_pct
	end

	frame.peril_sampled = true

	local resources = context.resources

	resources.peril_pct = nil

	if frame.unit_data_extension then
		local warp_charge = frame.unit_data_extension:read_component("warp_charge")

		if warp_charge then
			resources.peril_pct = math.clamp((warp_charge.current_percentage or 0) * 100, 0, 100)
		end
	end

	return resources.peril_pct
end

RuntimeContext.ensure_overheat = function (context)
	if not context._lazy_active then
		return context.resources.overheat_pct
	end

	local frame = context._frame

	if frame.overheat_sampled then
		return context.resources.overheat_pct
	end

	frame.overheat_sampled = true

	local resources = context.resources

	resources.overheat_pct = nil

	if frame.weapon_template and frame.has_overheat then
		local slot_comp = ensure_weapon_slot_comp(frame)

		if slot_comp then
			resources.overheat_pct = math.clamp((slot_comp.overheat_current_percentage or 0) * 100, 0, 100)
		end
	end

	return resources.overheat_pct
end

RuntimeContext.ensure_special_charges = function (context)
	if not context._lazy_active then
		return context.resources.special_charges_pct
	end

	local frame = context._frame

	if frame.special_charges_sampled then
		return context.resources.special_charges_pct
	end

	frame.special_charges_sampled = true

	local resources = context.resources

	resources.special_charges_pct = nil

	if frame.weapon_template and frame.max_special_charges then
		local slot_comp = ensure_weapon_slot_comp(frame)

		if slot_comp then
			local max_charges = type(slot_comp.max_num_special_charges) == "number"
					and slot_comp.max_num_special_charges > 0
					and slot_comp.max_num_special_charges
				or frame.max_special_charges

			resources.special_charges_pct = math.clamp(((slot_comp.num_special_charges or 0) / max_charges) * 100, 0, 100)
		end
	end

	return resources.special_charges_pct
end

RuntimeContext.ensure_ammo = function (context)
	if not context._lazy_active then
		return context.resources
	end

	local frame = context._frame

	if frame.ammo_sampled then
		return context.resources
	end

	frame.ammo_sampled = true

	local resources = context.resources

	resources.ammo_clip_pct = nil
	resources.ammo_total_pct = nil

	local slot_comp = frame.weapon_template and ensure_weapon_slot_comp(frame)

	if slot_comp then
		local max_clip = Ammo.max_ammo_in_clips(slot_comp) or 0
		local cur_clip = max_clip > 0 and (Ammo.current_ammo_in_clips(slot_comp) or 0) or 0

		if max_clip > 0 then
			resources.ammo_clip_pct = math.clamp((cur_clip / max_clip) * 100, 0, 100)
		end

		local max_reserve = Ammo.max_ammo_in_reserve(slot_comp) or 0
		local cur_reserve = max_reserve > 0 and (Ammo.current_ammo_in_reserve(slot_comp) or 0) or 0
		local total_max = max_clip + max_reserve

		if total_max > 0 then
			resources.ammo_total_pct = math.clamp(((cur_clip + cur_reserve) / total_max) * 100, 0, 100)
		end
	end

	return resources
end

RuntimeContext.resolve_metric = function (context, metric_id)
	if not context or not metric_id or metric_id == "none" then
		return nil
	end

	if context._is_preview then
		return context._preview_metric
	end

	local pct

	if metric_id == "charge" then
		pct = RuntimeContext.ensure_charge(context)
	elseif metric_id == "peril" then
		pct = RuntimeContext.ensure_peril(context)
	elseif metric_id == "overheat" then
		pct = RuntimeContext.ensure_overheat(context)
	elseif metric_id == "special_charges" then
		pct = RuntimeContext.ensure_special_charges(context)
	elseif metric_id == "ammo_clip" then
		pct = RuntimeContext.ensure_ammo(context).ammo_clip_pct
	elseif metric_id == "ammo_total" then
		pct = RuntimeContext.ensure_ammo(context).ammo_total_pct
	end

	if pct == nil then
		return nil
	end

	local metric_pool = context._metric_values

	if not metric_pool then
		metric_pool = {}
		context._metric_values = metric_pool
	end

	local metric = metric_pool[metric_id]

	if not metric then
		metric = { value = 0, min = 0, max = 1, interval = nil }
		metric_pool[metric_id] = metric
	end

	metric.value = math.clamp(pct * 0.01, 0, 1)
	metric.min = 0
	metric.max = 1
	metric.interval = nil

	return metric
end

RuntimeContext.ensure_target = function (context)
	if not context._lazy_active then
		return context.target
	end

	local frame = context._frame

	if frame.target_sampled then
		return context.target
	end

	frame.target_sampled = true
	update_target_context(context.target, frame, false)

	return context.target
end

RuntimeContext.ensure_aim_parts = function (context)
	if not context._lazy_active then
		return context.target
	end

	local frame = context._frame

	if frame.aim_parts_sampled then
		return context.target
	end

	if not frame.target_sampled then
		frame.target_sampled = true
		update_target_context(context.target, frame, true)
		frame.aim_parts_sampled = true
	else
		frame.aim_parts_sampled = true

		if context.target.category == "enemy" and frame.target_hit_unit then
			compute_enemy_aim_parts(context.target, frame)
		end
	end

	return context.target
end

RuntimeContext.begin_decision_frame = function (context, hud_element, crosshair_settings, resolved_native_type)
	local in_hub = is_in_hub()

	context.in_hub = in_hub
	context.native_crosshair_type = resolved_native_type or "none"
	context._is_preview = false
	context._lazy_active = true

	local frame = context._frame

	frame.action_resolved = false
	frame.action_role_sampled = false
	frame.charge_sampled = false
	frame.peril_sampled = false
	frame.overheat_sampled = false
	frame.special_charges_sampled = false
	frame.ammo_sampled = false
	frame.target_sampled = false
	frame.aim_parts_sampled = false
	frame.slot_comp_resolved = false
	frame.slot_comp = nil
	frame.current_action_name = nil
	frame.action_settings = nil
	frame.target_hit_unit = nil
	frame.target_breed = nil
	frame.target_unit_data = nil
	frame.target_hit_zone_name = nil

	if in_hub then
		return context
	end

	local hit_progress, _, hit_weakspot = hud_element:hit_indicator()
	local hit_report = hud_element:hit_report_array()
	local hit = context.hit_indicator
	local now = current_gameplay_t()

	hit.progress = hit_progress or 0
	hit.draw = hud_element._hit_indicator_enabled == true
	hit.weakspot = hit_weakspot == true
	hit.attack_result = hit_report and hit_report[3] or nil
	hit.did_damage = hit_report and hit_report[4] or false
	hit.damage_efficiency = hit_report and hit_report[5] or nil
	hit.critical = hit_report and hit_report[7] == true or false

	if hit.progress > 0 and active_backstab_flag and now <= active_backstab_expires_t then
		hit.backstab = true
	else
		hit.backstab = false
		if hit.progress <= 0 then
			active_backstab_flag = false
		end
	end

	context.has_hit_tags = mod.hit_indicator_presentation.fill_active_tags(hit, context.hit_tags)

	local parent = hud_element._parent
	local player = parent and parent.player and parent:player()

	if not player and Managers and Managers.player then
		player = Managers.player:local_player(1)
	end

	local archetype = player and player.archetype_name and player:archetype_name() or nil

	context.archetype = archetype

	local player_unit = player and player.player_unit
	local player_extensions = parent and parent:player_extensions()
	local unit_data_extension = player_extensions and player_extensions.unit_data

	frame.player_unit = player_unit
	frame.player_extensions = player_extensions
	frame.unit_data_extension = unit_data_extension

	local equipment = context.equipment
	local special = context.special_indicator

	special.active = false
	special.draw = false
	special.suppressed = false
	special.weapon_special_active = false

	local wielded_slot
	local weapon_action
	local weapon_template
	local item

	if unit_data_extension then
		local inventory = unit_data_extension:read_component("inventory")

		wielded_slot = inventory and inventory.wielded_slot
		weapon_action = unit_data_extension:read_component("weapon_action")
		weapon_template = weapon_action and WeaponTemplate.current_weapon_template(weapon_action)

		local visual_loadout = player_extensions.visual_loadout

		item = visual_loadout and wielded_slot and wielded_slot ~= "none" and visual_loadout:item_from_slot(wielded_slot) or nil
	end

	frame.wielded_slot = wielded_slot
	frame.weapon_action = weapon_action
	frame.weapon_template = weapon_template

	local cache = context._equip_cache

	if not cache.initialized or cache.player_unit ~= player_unit
		or cache.wielded_slot ~= wielded_slot or cache.weapon_template ~= weapon_template
		or cache.item ~= item or cache.archetype ~= archetype
	then
		local slot_config = wielded_slot and slot_configuration[wielded_slot]
		local slot_type = slot_config and slot_config.slot_type
		local cat, fam, mark
		local supports_charge = false
		local supports_special_state = false
		local has_overheat = false
		local max_special_charges = nil
		local action_role_map = nil
		local suppressed_by_template = false

		if weapon_template then
			cat, fam, mark = mod.game_catalog.classify_held_equipment(wielded_slot, weapon_template, item)
			supports_charge = mod.game_catalog.weapon_supports_charge(weapon_template)
			supports_special_state = mod.game_catalog.weapon_supports_special_state(weapon_template)
			has_overheat = weapon_template.overheat_configuration ~= nil
				or weapon_template.use_special_charge_template_for_overheat_decay == true

			local special_tweak = weapon_template.weapon_special_tweak_data

			if type(special_tweak) == "table" and type(special_tweak.max_charges) == "number" and special_tweak.max_charges > 0 then
				max_special_charges = special_tweak.max_charges
			end

			action_role_map = mod.game_catalog.action_role_map(weapon_template)
			suppressed_by_template = weapon_template.flashlight_template ~= nil
		end

		cache.initialized = true
		cache.player_unit = player_unit
		cache.wielded_slot = wielded_slot
		cache.weapon_template = weapon_template
		cache.item = item
		cache.archetype = archetype
		cache.slot_type = slot_type
		cache.category = cat
		cache.family = fam
		cache.mark = mark
		cache.supports_charge = supports_charge
		cache.supports_special_state = supports_special_state
		cache.has_overheat = has_overheat
		cache.max_special_charges = max_special_charges
		cache.action_role_map = action_role_map
		cache.suppressed_by_template = suppressed_by_template
		context._equip_revision = (context._equip_revision or 0) + 1
	end

	equipment.slot = wielded_slot
	equipment.template = weapon_template
	equipment.template_name = weapon_action and weapon_action.template_name or ""
	equipment.category = cache.category
	equipment.family = cache.family
	equipment.mark = cache.mark
	equipment.supports_charge = cache.supports_charge
	equipment.supports_overheat = cache.has_overheat == true
	equipment.supports_special_charges = cache.max_special_charges ~= nil
	equipment.supports_special_state = cache.supports_special_state

	frame.slot_type = cache.slot_type
	frame.has_overheat = cache.has_overheat
	frame.max_special_charges = cache.max_special_charges
	frame.action_role_map = cache.action_role_map

	if weapon_template and cache.slot_type == "weapon" and player_extensions and player_extensions.weapon then
		local condition_func_params = player_extensions.weapon:condition_func_params(wielded_slot)
		local slot_component = condition_func_params and condition_func_params.inventory_slot_component
		local raw_special_active = slot_component and slot_component.special_active == true or false
		local suppressed = (
			crosshair_settings and crosshair_settings.suppress_weapon_special_indicator == true
		) or cache.suppressed_by_template

		special.suppressed = suppressed
		special.weapon_special_active = raw_special_active and not suppressed
		special.active = special.weapon_special_active
		special.draw = hud_element._dot_special_crosshair_enabled == true and not suppressed
	end

	return context
end

RuntimeContext.populate_for_decision = function (context, hud_element, crosshair_settings, resolved_native_type, needs_target_scan)
	RuntimeContext.begin_decision_frame(context, hud_element, crosshair_settings, resolved_native_type)

	if context.in_hub then
		return context
	end

	RuntimeContext.ensure_action_role(context)
	RuntimeContext.ensure_charge(context)
	RuntimeContext.ensure_peril(context)
	RuntimeContext.ensure_overheat(context)
	RuntimeContext.ensure_special_charges(context)
	RuntimeContext.ensure_ammo(context)

	if needs_target_scan then
		RuntimeContext.ensure_aim_parts(context)
	else
		context.target.category = "none"
		context.target.enemy_type = nil
		context.target.enemy_id = nil
		context.target.explosive_content = nil
		clear_aim_parts(context.target.aim_parts)
	end

	return context
end

return RuntimeContext
