local Archetypes = require("scripts/settings/archetype/archetypes")
local ArchetypeSettings = require("scripts/settings/archetype/archetype_settings")
local Items = require("scripts/utilities/items")
local MasterItems = require("scripts/backend/master_items")
local UiWeaponPatternSettings = require("scripts/settings/ui/ui_weapon_pattern_settings")
local WeaponChargeTemplates = require("scripts/settings/equipment/weapon_handling_templates/weapon_charge_templates")
local WeaponTemplate = require("scripts/utilities/weapon/weapon_template")
local WeaponTemplates = require("scripts/settings/equipment/weapon_templates/weapon_templates")
local WeaponUnlockSettings = require("scripts/settings/weapon_unlock/weapon_unlock_settings")

local CHARGE_ACTION_KINDS = {
	charge = true,
	charge_ammo = true,
	overload_charge = true,
	overload_charge_position_finder = true,
	overload_charge_target_finder = true,
	smite_targeting = true,
}

local SPECIAL_STATE_ACTION_KINDS = {
	activate_special = true,
	overload_charge_weapon_special = true,
	ranged_load_special = true,
	toggle_special = true,
	toggle_special_with_block = true,
}

return function (GameCatalog, helpers)
	local safe_localize = helpers.safe_localize
	local safe_item_display_name = helpers.safe_item_display_name
	local cached_weapon_families
	local cached_template_to_family
	local cached_capabilities = {}
	local cached_action_roles = {}

local function is_action_input_reachable(weapon_template, start_input)
	if not start_input then
		return false
	end

	local hierarchy = weapon_template.action_input_hierarchy

	if type(hierarchy) ~= "table" then
		return true
	end

	local function search(list)
		for i = 1, #list do
			local node = list[i]

			if node.input == start_input then
				return true
			end
			if type(node.transition) == "table" and search(node.transition) then
				return true
			end
		end

		return false
	end

	return search(hierarchy)
end

GameCatalog.weapon_supports_charge = function (weapon_template)
	if type(weapon_template) ~= "table" then
		return false
	end

	local name = weapon_template.name
	local cached = name and cached_capabilities[name]

	if cached and cached.charge ~= nil then
		return cached.charge
	end

	local result = false

	if not WeaponTemplate.is_melee(weapon_template) and type(weapon_template.actions) == "table" then
		for action_name, action in pairs(weapon_template.actions) do
			if type(action) == "table" and CHARGE_ACTION_KINDS[action.kind] and type(action.charge_template) == "string" then
				local template_name = action.charge_template
				local ct = WeaponChargeTemplates[template_name]

				-- Runtime actions may prefix the original template name with the action key.
				if not ct and type(action_name) == "string" then
					local prefix = action_name .. "_"

					if string.sub(template_name, 1, #prefix) == prefix then
						ct = WeaponChargeTemplates[string.sub(template_name, #prefix + 1)]
					end
				end

				if ct and (ct.charge_duration ~= nil or ct.charge_at_total_time ~= nil) and (ct.min_charge or 0) < 1 then
					result = true

					break
				end
			end
		end
	end

	if name then
		cached_capabilities[name] = cached_capabilities[name] or {}
		cached_capabilities[name].charge = result
	end

	return result
end

GameCatalog.weapon_supports_special_state = function (weapon_template)
	if type(weapon_template) ~= "table" then
		return false
	end

	local name = weapon_template.name
	local cached = name and cached_capabilities[name]

	if cached and cached.special_state ~= nil then
		return cached.special_state
	end

	local result = false
	local suppressed = (
		weapon_template.crosshair and weapon_template.crosshair.suppress_weapon_special_indicator == true
	) or weapon_template.flashlight_template ~= nil

	if not suppressed then
		if weapon_template.weapon_special_class ~= nil then
			result = true
		elseif type(weapon_template.actions) == "table" then
			for action_name, action in pairs(weapon_template.actions) do
				if type(action) == "table" then
					if action.activate_special_during_windup == true then
						result = true

						break
					end
					if SPECIAL_STATE_ACTION_KINDS[action.kind] and not string.find(tostring(action_name), "flashlight")
						and is_action_input_reachable(weapon_template, action.start_input)
					then
						result = true

						break
					end
				end
			end
		end
	end

	if name then
		cached_capabilities[name] = cached_capabilities[name] or {}
		cached_capabilities[name].special_state = result
	end

	return result
end

GameCatalog.action_role_map = function (weapon_template)
	if type(weapon_template) ~= "table" then
		return nil
	end

	local name = weapon_template.name

	if name and cached_action_roles[name] then
		return cached_action_roles[name]
	end

	local map = {}
	local action_inputs = weapon_template.action_inputs
	local actions = weapon_template.actions
	local extra_inputs = {}
	local secondary_inputs = {}

	if type(action_inputs) == "table" then
		for input_name, input_def in pairs(action_inputs) do
			local seq = type(input_def) == "table" and input_def.input_sequence

			if type(seq) == "table" then
				for i = 1, #seq do
					local step = seq[i]
					local raw = type(step) == "table" and step.input

					if type(raw) == "string" then
						if string.find(raw, "^weapon_extra") then
							extra_inputs[input_name] = true
						elseif string.find(raw, "^action_two") then
							secondary_inputs[input_name] = true
						end
					end
				end
			end
		end
	end

	if type(actions) == "table" then
		local special_roots = {}
		local secondary_roots = {}

		for action_name, action in pairs(actions) do
			if type(action) == "table" and action.start_input then
				if extra_inputs[action.start_input] then
					map[action_name] = "special"
					special_roots[#special_roots + 1] = action_name
				elseif secondary_inputs[action.start_input] then
					map[action_name] = "secondary"
					secondary_roots[#secondary_roots + 1] = action_name
				end
			end
		end

		local function propagate(roots, role)
			local queue = {}

			for i = 1, #roots do
				queue[i] = roots[i]
			end

			local head = 1

			while head <= #queue do
				local cur_name = queue[head]

				head = head + 1

				local cur = actions[cur_name]
				local chains = type(cur) == "table" and cur.allowed_chain_actions

				if type(chains) == "table" then
					for chain_input, chain_data in pairs(chains) do
						local next_name = type(chain_data) == "table" and chain_data.action_name

						if next_name and not map[next_name]
							and not string.find(chain_input, "^wield") and not string.find(chain_input, "^reload")
							and not string.find(chain_input, "^combat_ability") and not string.find(chain_input, "^grenade_ability")
						then
							local next_action = actions[next_name]
							local next_start = next_action and next_action.start_input

							if not next_start or (role == "special" and extra_inputs[next_start])
								or (role == "secondary" and secondary_inputs[next_start])
							then
								map[next_name] = role
								queue[#queue + 1] = next_name
							end
						end
					end
				end
			end
		end

		propagate(special_roots, "special")
		propagate(secondary_roots, "secondary")
	end

	if name then
		cached_action_roles[name] = map
	end

	return map
end

local function build_weapon_catalog()
	if cached_weapon_families and MasterItems.has_data() then
		return cached_weapon_families, cached_template_to_family
	end

	local master_items = MasterItems.has_data() and MasterItems.get_cached() or {}
	local families_by_cat = {
		melee = {},
		ranged = {},
	}
	local template_to_family = {}

	local unlocked_items = {}

	for archetype_name in pairs(ArchetypeSettings.archetype_names) do
		local level_map = WeaponUnlockSettings[archetype_name]

		if type(level_map) == "table" then
			for _, items in pairs(level_map) do
				if type(items) == "table" then
					for i = 1, #items do
						unlocked_items[items[i]] = true
					end
				end
			end
		end
	end

	for pattern_id, pattern_data in pairs(UiWeaponPatternSettings) do
		if type(pattern_data) == "table" and type(pattern_data.marks) == "table" then
			local has_unlocked_mark = false

			for i = 1, #pattern_data.marks do
				local mark_item = pattern_data.marks[i].item

				if mark_item and unlocked_items[mark_item] then
					has_unlocked_mark = true

					break
				end
			end

			if has_unlocked_mark then
				local category
				local marks = {}
				local seen_marks = {}

				for i = 1, #pattern_data.marks do
					local mark_entry = pattern_data.marks[i]
					local master_item = mark_entry.item and rawget(master_items, mark_entry.item)
					local template_name = (master_item and (master_item.weapon_progression_template or master_item.weapon_template))
						or mark_entry.name
					local wt = template_name and WeaponTemplates[template_name]

					if wt and not seen_marks[template_name] then
						seen_marks[template_name] = true

						if not category then
							if WeaponTemplate.is_melee(wt) then
								category = "melee"
							elseif WeaponTemplate.is_ranged(wt) then
								category = "ranged"
							end
						end

						if category then
							local display_name = master_item and safe_item_display_name(master_item, template_name) or template_name

							marks[#marks + 1] = {
								id = template_name,
								display_name = display_name,
								family_id = pattern_id,
							}
							template_to_family[template_name] = pattern_id
						end
					end
				end

				if category and #marks > 0 then
					table.sort(marks, function (a, b)
						return a.display_name < b.display_name
					end)

					local family_name = safe_localize(pattern_data.display_name, pattern_id)

					families_by_cat[category][#families_by_cat[category] + 1] = {
						id = pattern_id,
						display_name = family_name,
						marks = marks,
					}
				end
			end
		end
	end

	for _, list in pairs(families_by_cat) do
		table.sort(list, function (a, b)
			return a.display_name < b.display_name
		end)
	end

	if MasterItems.has_data() then
		cached_weapon_families = families_by_cat
		cached_template_to_family = template_to_family
	end

	return families_by_cat, template_to_family
end

GameCatalog.weapon_families = function (category_id)
	local families_by_cat = build_weapon_catalog()

	return families_by_cat[category_id] or {}
end

GameCatalog.weapon_marks = function (category_id, family_ids)
	local families = GameCatalog.weapon_families(category_id)
	local filter

	if type(family_ids) == "table" and #family_ids > 0 then
		filter = {}

		for i = 1, #family_ids do
			filter[family_ids[i]] = true
		end
	end

	local marks = {}

	for i = 1, #families do
		local family = families[i]

		if not filter or filter[family.id] then
			for j = 1, #family.marks do
				marks[#marks + 1] = family.marks[j]
			end
		end
	end

	return marks
end

GameCatalog.family_for_weapon_template = function (template_name, item)
	if type(item) == "table" and type(item.parent_pattern) == "string" and item.parent_pattern ~= "" then
		return item.parent_pattern
	end

	local _, template_to_family = build_weapon_catalog()

	return template_name and template_to_family[template_name] or nil
end
end
