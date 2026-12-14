local mod = get_mod("CrosshairGenius")
local Utils = mod.utils
local is_string_array = Utils.is_string_array
local format_summary_multi = Utils.format_summary_multi

local VALID_COMPARE_OPS = {
	eq = true,
	gt = true,
	gte = true,
	lt = true,
	lte = true,
	ne = true,
}

local VALID_EQUIPMENT_CATS = {
	device = true,
	luggable = true,
	melee = true,
	pocketable = true,
	ranged = true,
	special_blitz = true,
	throwable = true,
}

local VALID_AIM_PARTS = {
	backstab = true,
	normal = true,
	weakspot = true,
}

local VALID_EXPLOSIVE_CONTENTS = {
	explosion = true,
	fire = true,
}

local VALID_TARGET_CATS = {
	ally = true,
	enemy = true,
	explosive = true,
	none = true,
}

return function (RuleConditions, helpers)
	local option_name = helpers.option_name
	local array_contains = helpers.array_contains
	local compare_number = helpers.compare_number
	local COMPARE_OP_OPTIONS = RuleConditions.compare_op_options()

local function make_numeric_condition_def(id, display_name_key, resource_field, default_op, default_val)
	return {
		id = id,
		display_name_key = display_name_key,
		is_numeric_pct = true,
		create_default = function ()
			return {
				type = id,
				op = default_op,
				value = default_val,
			}
		end,
		validate = function (cond)
			if not VALID_COMPARE_OPS[cond.op] then
				return false, "Invalid comparison operator."
			end
			if type(cond.value) ~= "number" or cond.value < 0 or cond.value > 100 then
				return false, "Percentage value must be between 0 and 100."
			end

			return true
		end,
		evaluate = function (cond, context)
			local res = context and context.resources
			local actual = res and res[resource_field]

			return compare_number(actual, cond.op, cond.value)
		end,
		format_summary = function (cond)
			return string.format(
				"%s %s %d%%",
				mod:localize(display_name_key),
				option_name(COMPARE_OP_OPTIONS, cond.op),
				math.floor((cond.value or 0) + 0.5)
			)
		end,
	}
end

local definitions = {
	{
		id = "equipment",
		display_name_key = "crosshair_genius_cond_equipment",
		create_default = function (snapshot)
			if snapshot and snapshot.equipment_category then
				local cat = snapshot.equipment_category

				if cat == "melee" or cat == "ranged" then
					return {
						type = "equipment",
						category = cat,
						families = snapshot.equipment_family and { snapshot.equipment_family } or {},
						marks = snapshot.equipment_family and snapshot.equipment_mark and { snapshot.equipment_mark } or {},
						subitems = {},
					}
				elseif cat == "throwable" or cat == "special_blitz" then
					return {
						type = "equipment",
						category = cat,
						families = {},
						marks = {},
						subitems = snapshot.equipment_mark and { snapshot.equipment_mark } or {},
					}
				else
					return {
						type = "equipment",
						category = cat,
						families = {},
						marks = {},
						subitems = {},
					}
				end
			end

			return {
				type = "equipment",
				category = "ranged",
				families = {},
				marks = {},
				subitems = {},
			}
		end,
		validate = function (cond)
			if not VALID_EQUIPMENT_CATS[cond.category] then
				return false, "Invalid equipment category."
			end
			if cond.families ~= nil and not is_string_array(cond.families) then
				return false, "Equipment families must be a string array."
			end
			if cond.marks ~= nil and not is_string_array(cond.marks) then
				return false, "Equipment marks must be a string array."
			end
			if type(cond.marks) == "table" and #cond.marks > 0 and (type(cond.families) ~= "table" or #cond.families == 0) then
				return false, "Equipment marks require at least one family."
			end
			if cond.subitems ~= nil and not is_string_array(cond.subitems) then
				return false, "Equipment subitems must be a string array."
			end

			return true
		end,
		evaluate = function (cond, context)
			local eq = context and context.equipment

			if not eq or eq.category ~= cond.category then
				return false
			end
			if cond.category == "melee" or cond.category == "ranged" then
				if type(cond.families) == "table" and #cond.families > 0 then
					if not array_contains(cond.families, eq.family) then
						return false
					end
					if type(cond.marks) == "table" and #cond.marks > 0 then
						if not array_contains(cond.marks, eq.mark) then
							return false
						end
					end
				end
			elseif cond.category == "throwable" or cond.category == "special_blitz" then
				if type(cond.subitems) == "table" and #cond.subitems > 0 then
					if not array_contains(cond.subitems, eq.mark) then
						return false
					end
				end
			end

			return true
		end,
		format_summary = function (cond)
			local label = mod:localize("crosshair_genius_cond_equipment")
			local cats = RuleConditions.equipment_categories()

			if cond.category == "melee" or cond.category == "ranged" then
				if type(cond.families) == "table" and #cond.families > 0 then
					if type(cond.marks) == "table" and #cond.marks > 0 then
						local marks = mod.game_catalog.weapon_marks(cond.category, cond.families)

						return string.format("%s: %s", label, format_summary_multi(cond.marks, marks))
					end

					local families = mod.game_catalog.weapon_families(cond.category)

					return string.format("%s: %s", label, format_summary_multi(cond.families, families))
				end
			elseif cond.category == "throwable" or cond.category == "special_blitz" then
				if type(cond.subitems) == "table" and #cond.subitems > 0 then
					local subitems = mod.game_catalog.equipment_subitems(cond.category)

					return string.format("%s: %s", label, format_summary_multi(cond.subitems, subitems))
				end
			end

			return string.format("%s: %s", label, option_name(cats, cond.category))
		end,
	},
	{
		id = "equipment_capability",
		display_name_key = "crosshair_genius_cond_equipment_capability",
		create_default = function ()
			return {
				type = "equipment_capability",
				mode = "supported",
				capability = "charge",
			}
		end,
		validate = function (cond)
			if cond.mode ~= "supported" and cond.mode ~= "unsupported" then
				return false, "Invalid capability mode."
			end
			if cond.capability ~= "charge"
				and cond.capability ~= "overheat"
				and cond.capability ~= "special_charges"
				and cond.capability ~= "special_state"
			then
				return false, "Invalid capability."
			end

			return true
		end,
		evaluate = function (cond, context)
			local eq = context and context.equipment

			if not eq or not eq.template then
				return false
			end

			local supported = cond.capability == "charge" and eq.supports_charge == true
				or cond.capability == "overheat" and eq.supports_overheat == true
				or cond.capability == "special_charges" and eq.supports_special_charges == true
				or cond.capability == "special_state" and eq.supports_special_state == true
				or false

			return cond.mode == "supported" and supported or cond.mode == "unsupported" and not supported
		end,
		format_summary = function (cond)
			return string.format(
				"%s %s %s",
				mod:localize("crosshair_genius_cond_equipment_capability"),
				option_name(RuleConditions.capability_modes(), cond.mode),
				option_name(RuleConditions.capability_options(), cond.capability)
			)
		end,
	},
	{
		id = "archetype",
		display_name_key = "crosshair_genius_cond_archetype",
		create_default = function (snapshot)
			return {
				type = "archetype",
				values = snapshot and snapshot.archetype and { snapshot.archetype } or {},
			}
		end,
		validate = function (cond)
			return is_string_array(cond.values), "Archetype values must be a string array."
		end,
		evaluate = function (cond, context)
			if #cond.values == 0 then
				return true
			end

			return array_contains(cond.values, context and context.archetype)
		end,
		format_summary = function (cond)
			return string.format(
				"%s: %s",
				mod:localize("crosshair_genius_cond_archetype"),
				format_summary_multi(cond.values, RuleConditions.archetype_options())
			)
		end,
	},
	{
		id = "action",
		display_name_key = "crosshair_genius_cond_action",
		create_default = function ()
			return {
				type = "action",
				values = { "secondary" },
			}
		end,
		validate = function (cond)
			return is_string_array(cond.values), "Action values must be a string array."
		end,
		evaluate = function (cond, context)
			if #cond.values == 0 then
				return true
			end

			return array_contains(cond.values, context and context.action_role)
		end,
		format_summary = function (cond)
			return string.format(
				"%s: %s",
				mod:localize("crosshair_genius_cond_action"),
				format_summary_multi(cond.values, RuleConditions.action_options())
			)
		end,
	},
	{
		id = "weapon_special",
		display_name_key = "crosshair_genius_cond_weapon_special",
		create_default = function ()
			return {
				type = "weapon_special",
				value = "active",
			}
		end,
		validate = function (cond)
			return cond.value == "active" or cond.value == "inactive",
				"Invalid weapon special state."
		end,
		evaluate = function (cond, context)
			local special = context and context.special_indicator
			local is_active = special and special.weapon_special_active == true or false

			return cond.value == "active" and is_active or cond.value == "inactive" and not is_active
		end,
		format_summary = function (cond)
			return string.format(
				"%s: %s",
				mod:localize("crosshair_genius_cond_weapon_special"),
				option_name(RuleConditions.special_state_options(), cond.value)
			)
		end,
	},
	{
		id = "target",
		display_name_key = "crosshair_genius_cond_target",
		requires_target_scan = true,
		create_default = function ()
			return {
				type = "target",
				category = "enemy",
				enemy_types = {},
				enemies = {},
				contents = {},
			}
		end,
		validate = function (cond)
			if not VALID_TARGET_CATS[cond.category] then
				return false, "Invalid target category."
			end
			if cond.enemy_types ~= nil and not is_string_array(cond.enemy_types) then
				return false, "Enemy types must be a string array."
			end
			if cond.enemies ~= nil and not is_string_array(cond.enemies) then
				return false, "Enemies must be a string array."
			end
			if type(cond.enemies) == "table" and #cond.enemies > 0 and (type(cond.enemy_types) ~= "table" or #cond.enemy_types == 0) then
				return false, "Specific enemies require at least one enemy type."
			end
			if cond.contents ~= nil then
				if not is_string_array(cond.contents) then
					return false, "Explosive contents must be a string array."
				end

				for i = 1, #cond.contents do
					if not VALID_EXPLOSIVE_CONTENTS[cond.contents[i]] then
						return false, "Invalid explosive content."
					end
				end
			end

			return true
		end,
		evaluate = function (cond, context)
			local t = context and context.target

			if not t or t.category ~= cond.category then
				return false
			end
			if cond.category == "enemy" then
				if type(cond.enemy_types) == "table" and #cond.enemy_types > 0 then
					if not array_contains(cond.enemy_types, t.enemy_type) then
						return false
					end
					if type(cond.enemies) == "table" and #cond.enemies > 0 then
						if not array_contains(cond.enemies, t.enemy_id) then
							return false
						end
					end
				end
			elseif cond.category == "explosive" then
				if type(cond.contents) == "table" and #cond.contents > 0 then
					if not array_contains(cond.contents, t.explosive_content) then
						return false
					end
				end
			end

			return true
		end,
		format_summary = function (cond)
			local label = mod:localize("crosshair_genius_cond_target")
			local cats = RuleConditions.target_categories()

			if cond.category == "enemy" then
				if type(cond.enemy_types) == "table" and #cond.enemy_types > 0 then
					if type(cond.enemies) == "table" and #cond.enemies > 0 then
						local enemies = mod.game_catalog.enemies_for_types(cond.enemy_types)

						return string.format("%s: %s", label, format_summary_multi(cond.enemies, enemies))
					end

					return string.format("%s: %s", label, format_summary_multi(cond.enemy_types, RuleConditions.enemy_type_options()))
				end
			elseif cond.category == "explosive" then
				if type(cond.contents) == "table" and #cond.contents > 0 then
					return string.format(
						"%s: %s (%s)",
						label,
						option_name(cats, "explosive"),
						format_summary_multi(cond.contents, RuleConditions.explosive_content_options())
					)
				end
			end

			return string.format("%s: %s", label, option_name(cats, cond.category))
		end,
	},
	{
		id = "aim_part",
		display_name_key = "crosshair_genius_cond_aim_part",
		requires_target_scan = true,
		create_default = function ()
			return {
				type = "aim_part",
				values = { "weakspot" },
			}
		end,
		validate = function (cond)
			if not is_string_array(cond.values) then
				return false, "Aim part values must be a string array."
			end

			for i = 1, #cond.values do
				if not VALID_AIM_PARTS[cond.values[i]] then
					return false, "Invalid aim part."
				end
			end

			return true
		end,
		evaluate = function (cond, context)
			local t = context and context.target

			if not t or t.category ~= "enemy" then
				return false
			end
			if #cond.values == 0 then
				return true
			end

			local parts = t.aim_parts

			if not parts then
				return false
			end

			for i = 1, #cond.values do
				if parts[cond.values[i]] then
					return true
				end
			end

			return false
		end,
		format_summary = function (cond)
			return string.format(
				"%s: %s",
				mod:localize("crosshair_genius_cond_aim_part"),
				format_summary_multi(cond.values, RuleConditions.aim_part_options())
			)
		end,
	},
	{
		id = "hit",
		display_name_key = "crosshair_genius_cond_hit",
		create_default = function ()
			return {
				type = "hit",
				values = { "weakspot" },
			}
		end,
		validate = function (cond)
			return is_string_array(cond.values), "Hit values must be a string array."
		end,
		evaluate = function (cond, context)
			local tags = context and context.hit_tags
			local has_tags

			if tags ~= nil then
				has_tags = context.has_hit_tags == true
			else
				tags = mod.hit_indicator_presentation.active_tags(context and context.hit_indicator)
				has_tags = mod.hit_indicator_presentation.has_any_tag(tags)
			end

			if not has_tags then
				return false
			end
			if #cond.values == 0 then
				return true
			end

			for i = 1, #cond.values do
				if tags[cond.values[i]] then
					return true
				end
			end

			return false
		end,
		format_summary = function (cond)
			return string.format(
				"%s: %s",
				mod:localize("crosshair_genius_cond_hit"),
				format_summary_multi(cond.values, RuleConditions.hit_type_options())
			)
		end,
	},
	make_numeric_condition_def("charge", "crosshair_genius_cond_charge", "charge_pct", "gte", 100),
	make_numeric_condition_def("peril", "crosshair_genius_cond_peril", "peril_pct", "gte", 80),
	make_numeric_condition_def("overheat", "crosshair_genius_cond_overheat", "overheat_pct", "gte", 80),
	make_numeric_condition_def("special_charges", "crosshair_genius_cond_special_charges", "special_charges_pct", "gte", 100),
	make_numeric_condition_def("ammo_clip", "crosshair_genius_cond_ammo_clip", "ammo_clip_pct", "lte", 25),
	make_numeric_condition_def("ammo_total", "crosshair_genius_cond_ammo_total", "ammo_total_pct", "lte", 20),
	{
		id = "vanilla_crosshair",
		display_name_key = "crosshair_genius_cond_vanilla_crosshair",
		create_default = function ()
			return {
				type = "vanilla_crosshair",
				values = { "ironsight" },
			}
		end,
		validate = function (cond)
			return is_string_array(cond.values), "Vanilla crosshair values must be an array."
		end,
		evaluate = function (cond, context)
			if #cond.values == 0 then
				return true
			end

			return array_contains(cond.values, context and context.native_crosshair_type)
		end,
		format_summary = function (cond)
			return string.format(
				"%s: %s",
				mod:localize("crosshair_genius_cond_vanilla_crosshair"),
				format_summary_multi(cond.values, RuleConditions.vanilla_crosshair_options())
			)
		end,
	},
}


	return definitions
end
