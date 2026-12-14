local mod = get_mod("CrosshairGenius")
local build_definitions = mod.load_module("rules/rule_condition_definitions")

local RuleConditions = {}

local function localized_options(entries)
	local options = {}

	for i = 1, #entries do
		local entry = entries[i]

		options[i] = {
			id = entry.id,
			display_name = mod:localize(entry.localization_key),
			levels = entry.levels,
		}
	end

	return options
end

local function option_name(options, id)
	for i = 1, #options do
		if options[i].id == id then
			return options[i].display_name
		end
	end

	return tostring(id or "")
end

local function array_contains(list, value)
	if type(list) ~= "table" or value == nil then
		return false
	end

	for i = 1, #list do
		if list[i] == value then
			return true
		end
	end

	return false
end

local COMPARE_EPSILON = 1e-4

local function compare_number(actual, op, expected)
	if type(actual) ~= "number" or type(expected) ~= "number" then
		return false
	end
	if op == "gte" then
		return actual >= expected - COMPARE_EPSILON
	elseif op == "lte" then
		return actual <= expected + COMPARE_EPSILON
	elseif op == "gt" then
		return actual > expected + COMPARE_EPSILON
	elseif op == "lt" then
		return actual < expected - COMPARE_EPSILON
	elseif op == "eq" then
		return math.abs(actual - expected) <= COMPARE_EPSILON
	elseif op == "ne" then
		return math.abs(actual - expected) > COMPARE_EPSILON
	end

	return false
end

local EQUIPMENT_CATEGORY_ENTRIES = {
	{ id = "melee", localization_key = "crosshair_genius_equip_melee", levels = 3 },
	{ id = "ranged", localization_key = "crosshair_genius_equip_ranged", levels = 3 },
	{ id = "throwable", localization_key = "crosshair_genius_equip_throwable", levels = 2 },
	{ id = "special_blitz", localization_key = "crosshair_genius_equip_special_blitz", levels = 2 },
	{ id = "pocketable", localization_key = "crosshair_genius_equip_pocketable", levels = 1 },
	{ id = "luggable", localization_key = "crosshair_genius_equip_luggable", levels = 1 },
	{ id = "device", localization_key = "crosshair_genius_equip_device", levels = 1 },
}

local CAPABILITY_MODE_ENTRIES = {
	{ id = "supported", localization_key = "crosshair_genius_cap_supported" },
	{ id = "unsupported", localization_key = "crosshair_genius_cap_unsupported" },
}

local CAPABILITY_ENTRIES = {
	{ id = "charge", localization_key = "crosshair_genius_cap_charge" },
	{ id = "overheat", localization_key = "crosshair_genius_cond_overheat" },
	{ id = "special_charges", localization_key = "crosshair_genius_cond_special_charges" },
	{ id = "special_state", localization_key = "crosshair_genius_cap_special_state" },
}

local ACTION_ENTRIES = {
	{ id = "primary", localization_key = "crosshair_genius_action_primary" },
	{ id = "secondary", localization_key = "crosshair_genius_action_secondary" },
	{ id = "special", localization_key = "crosshair_genius_action_special" },
	{ id = "reload_vent", localization_key = "crosshair_genius_action_reload_vent" },
	{ id = "combat_ability", localization_key = "crosshair_genius_action_combat_ability" },
}

local SPECIAL_STATE_ENTRIES = {
	{ id = "active", localization_key = "crosshair_genius_weapon_special_active" },
	{ id = "inactive", localization_key = "crosshair_genius_weapon_special_inactive" },
}

local VANILLA_CROSSHAIR_ENTRIES = {
	{ id = "dot", localization_key = "crosshair_genius_crosshair_dot" },
	{ id = "cross", localization_key = "crosshair_genius_crosshair_cross" },
	{ id = "assault", localization_key = "crosshair_genius_crosshair_assault" },
	{ id = "flamer", localization_key = "crosshair_genius_crosshair_flamer" },
	{ id = "shotgun", localization_key = "crosshair_genius_crosshair_shotgun" },
	{ id = "shotgun_wide", localization_key = "crosshair_genius_crosshair_shotgun_wide" },
	{ id = "ironsight", localization_key = "crosshair_genius_crosshair_ironsight" },
	{ id = "spray_n_pray", localization_key = "crosshair_genius_crosshair_spray_n_pray" },
	{ id = "projectile_drop", localization_key = "crosshair_genius_crosshair_projectile_drop" },
	{ id = "bfg", localization_key = "crosshair_genius_crosshair_bfg" },
	{ id = "charge_up", localization_key = "crosshair_genius_crosshair_charge_up" },
	{ id = "charge_up_ads", localization_key = "crosshair_genius_crosshair_charge_up_ads" },
	{ id = "none", localization_key = "crosshair_genius_crosshair_none" },
}

local COMPARE_OP_OPTIONS = {
	{ id = "gte", display_name = "≥" },
	{ id = "lte", display_name = "≤" },
	{ id = "gt", display_name = ">" },
	{ id = "lt", display_name = "<" },
	{ id = "eq", display_name = "=" },
	{ id = "ne", display_name = "≠" },
}

local TARGET_CATEGORY_ENTRIES = {
	{ id = "none", localization_key = "crosshair_genius_target_none", levels = 1 },
	{ id = "ally", localization_key = "crosshair_genius_target_ally", levels = 1 },
	{ id = "enemy", localization_key = "crosshair_genius_target_enemy", levels = 3 },
	{ id = "explosive", localization_key = "crosshair_genius_target_explosive", levels = 2 },
}

local ENEMY_TYPE_ENTRIES = {
	{ id = "minion", localization_key = "crosshair_genius_enemy_type_minion" },
	{ id = "elite", localization_key = "crosshair_genius_enemy_type_elite" },
	{ id = "special", localization_key = "crosshair_genius_enemy_type_special" },
	{ id = "monster", localization_key = "crosshair_genius_enemy_type_monster" },
}

local EXPLOSIVE_CONTENT_ENTRIES = {
	{ id = "explosion", localization_key = "crosshair_genius_explosive_explosion" },
	{ id = "fire", localization_key = "crosshair_genius_explosive_fire" },
}

local AIM_PART_ENTRIES = {
	{ id = "normal", localization_key = "crosshair_genius_hit_type_normal" },
	{ id = "weakspot", localization_key = "crosshair_genius_hit_type_weakspot" },
	{ id = "backstab", localization_key = "crosshair_genius_hit_type_backstab" },
}


RuleConditions.equipment_categories = function ()
	return localized_options(EQUIPMENT_CATEGORY_ENTRIES)
end
RuleConditions.capability_modes = function ()
	return localized_options(CAPABILITY_MODE_ENTRIES)
end
RuleConditions.capability_options = function ()
	return localized_options(CAPABILITY_ENTRIES)
end
RuleConditions.action_options = function ()
	return localized_options(ACTION_ENTRIES)
end
RuleConditions.special_state_options = function ()
	return localized_options(SPECIAL_STATE_ENTRIES)
end
RuleConditions.vanilla_crosshair_options = function ()
	return localized_options(VANILLA_CROSSHAIR_ENTRIES)
end
RuleConditions.compare_op_options = function ()
	return COMPARE_OP_OPTIONS
end
RuleConditions.target_categories = function ()
	return localized_options(TARGET_CATEGORY_ENTRIES)
end
RuleConditions.enemy_type_options = function ()
	return localized_options(ENEMY_TYPE_ENTRIES)
end
RuleConditions.explosive_content_options = function ()
	return localized_options(EXPLOSIVE_CONTENT_ENTRIES)
end
RuleConditions.aim_part_options = function ()
	return localized_options(AIM_PART_ENTRIES)
end
RuleConditions.hit_type_options = function ()
	return mod.component_categories.hit_type_options
end
RuleConditions.archetype_options = function ()
	return mod.game_catalog.archetype_options()
end

local definitions = build_definitions(RuleConditions, {
	option_name = option_name,
	array_contains = array_contains,
	compare_number = compare_number,
})

local definitions_by_id = {}

for i = 1, #definitions do
	definitions_by_id[definitions[i].id] = definitions[i]
end

RuleConditions.list = function ()
	return definitions
end

RuleConditions.get = function (condition_type)
	return definitions_by_id[condition_type]
end

RuleConditions.display_name = function (condition_type)
	local def = definitions_by_id[condition_type]

	return def and mod:localize(def.display_name_key) or tostring(condition_type or "")
end

RuleConditions.type_options = function ()
	local opts = {}

	for i = 1, #definitions do
		local def = definitions[i]

		opts[i] = {
			id = def.id,
			display_name = mod:localize(def.display_name_key),
		}
	end

	return opts
end

RuleConditions.create_default = function (condition_type, snapshot)
	local def = definitions_by_id[condition_type]

	if not def then
		return nil
	end

	return def.create_default(snapshot)
end

RuleConditions.validate = function (condition)
	if type(condition) ~= "table" then
		return false, "Condition must be a table."
	end

	local def = definitions_by_id[condition.type]

	if not def then
		return false, string.format("Unknown condition type `%s`.", tostring(condition.type))
	end

	return def.validate(condition)
end

RuleConditions.evaluate = function (condition, context)
	local def = definitions_by_id[condition.type]

	if not def then
		return false
	end

	return def.evaluate(condition, context) == true
end

RuleConditions.requires_target_scan = function (condition)
	local def = type(condition) == "table" and definitions_by_id[condition.type]

	return def and def.requires_target_scan == true or false
end

RuleConditions.format_summary = function (condition)
	local cond_type = type(condition) == "table" and type(condition.type) == "string" and condition.type ~= "" and condition.type or nil
	local def = cond_type and definitions_by_id[cond_type]

	if not def then
		return cond_type or mod:localize("crosshair_genius_status_invalid")
	end

	return def.format_summary(condition)
end

return RuleConditions
