local mod = get_mod("CrosshairGenius")
local Archetypes = require("scripts/settings/archetype/archetypes")
local ArchetypeSettings = require("scripts/settings/archetype/archetype_settings")
local Breed = require("scripts/utilities/breed")
local Breeds = require("scripts/settings/breed/breeds")
local Items = require("scripts/utilities/items")
local MasterItems = require("scripts/backend/master_items")
local PlayerAbilities = require("scripts/settings/ability/player_abilities/player_abilities")
local PlayerCharacterConstants = require("scripts/settings/player_character/player_character_constants")
local WeaponTemplate = require("scripts/utilities/weapon/weapon_template")
local WeaponTemplates = require("scripts/settings/equipment/weapon_templates/weapon_templates")
local attach_weapon_catalog = mod.load_module("runtime/weapon_catalog")

local GameCatalog = {}

local SPECIAL_BLITZ_TEMPLATES = {
	cryptic_servo_skull_order_point = true,
	missile_launcher = true,
	psyker_chain_lightning = true,
	psyker_smite = true,
	psyker_throwing_knives = true,
}

local cached_equipment_subitems
local cached_enemy_catalog
local cached_breed_canonical
local cached_archetypes

local function safe_localize(key, fallback)
	if type(key) ~= "string" or key == "" then
		return fallback or ""
	end

	local ok, text = pcall(Localize, key)

	if ok and type(text) == "string" and text ~= "" and not string.find(text, "^<unlocalized") then
		return text
	end

	return fallback or key
end

local function safe_item_display_name(item, fallback)
	if type(item) ~= "table" then
		return fallback or ""
	end

	local ok, name = pcall(Items.display_name, item)

	if ok and type(name) == "string" and name ~= "" and not string.find(name, "^<unlocalized") then
		return name
	end

	return safe_localize(item.display_name, fallback or item.name or "")
end

attach_weapon_catalog(GameCatalog, {
	safe_localize = safe_localize,
	safe_item_display_name = safe_item_display_name,
})

local function resolve_ability_talent_display_name(ability_name, ability)
	local best_name
	local best_score = -1

	for _, archetype in pairs(Archetypes) do
		local talents = type(archetype) == "table" and archetype.talents
		local base_talents = type(archetype) == "table" and archetype.base_talents

		if type(talents) == "table" then
			for talent_name, talent in pairs(talents) do
				if type(talent) == "table" and type(talent.display_name) == "string" and talent.display_name ~= "" then
					local pa = talent.player_ability
					local linked_ability = type(pa) == "table" and pa.ability or nil
					local name_match = talent_name == ability_name
					local ability_match = type(linked_ability) == "table"
						and (linked_ability == ability or linked_ability.name == ability_name)

					if name_match or ability_match then
						local localized = safe_localize(talent.display_name, "")

						if localized ~= "" then
							local score = 0

							if name_match then
								score = score + 50
							end
							if type(base_talents) == "table" and base_talents[talent_name] then
								score = score + 30
							end
							if talent.is_main_ability == true then
								score = score + 20
							elseif talent.is_main_ability ~= false then
								score = score + 4
							end
							if not (type(pa) == "table" and pa.is_ability_modifier == true) then
								score = score + 10
							end
							if not string.find(ability_name, "_improved") and not string.find(talent_name, "_improved") then
								score = score + 8
							end

							if score > best_score then
								best_score = score
								best_name = localized
							end
						end
					end
				end
			end
		end
	end

	return best_name, best_score
end

local function build_equipment_subitems()
	if cached_equipment_subitems and MasterItems.has_data() then
		return cached_equipment_subitems
	end

	local master_items = MasterItems.has_data() and MasterItems.get_cached() or {}
	local best_by_cat = {
		throwable = {},
		special_blitz = {},
	}

	for ability_name, ability in pairs(PlayerAbilities) do
		local item_path = type(ability) == "table" and ability.inventory_item_name

		if type(item_path) == "string" and item_path ~= "" then
			local master_item = rawget(master_items, item_path)
			local template_name = master_item and (master_item.weapon_progression_template or master_item.weapon_template)
			local wt = template_name and WeaponTemplates[template_name]

			if wt then
				local cat

				if WeaponTemplate.is_grenade(wt) then
					cat = "throwable"
				elseif SPECIAL_BLITZ_TEMPLATES[template_name] or wt.is_grenade_ability_weapon then
					cat = "special_blitz"
				end

				if cat then
					local talent_name, score = resolve_ability_talent_display_name(ability_name, ability)
					local display_name = talent_name or safe_item_display_name(master_item, ability_name)
					local existing = best_by_cat[cat][template_name]
					local better = not existing or score > existing.score
						or (score == existing.score and #ability_name < #existing.ability_name)
						or (score == existing.score and #ability_name == #existing.ability_name and ability_name < existing.ability_name)

					if better then
						best_by_cat[cat][template_name] = {
							ability_name = ability_name,
							display_name = display_name,
							id = template_name,
							score = score,
						}
					end
				end
			end
		end
	end

	local throwables = {}
	local blitzes = {}

	for _, entry in pairs(best_by_cat.throwable) do
		throwables[#throwables + 1] = {
			id = entry.id,
			display_name = entry.display_name,
		}
	end
	for _, entry in pairs(best_by_cat.special_blitz) do
		blitzes[#blitzes + 1] = {
			id = entry.id,
			display_name = entry.display_name,
		}
	end

	table.sort(throwables, function (a, b)
		return a.display_name < b.display_name
	end)
	table.sort(blitzes, function (a, b)
		return a.display_name < b.display_name
	end)

	local result = {
		throwable = throwables,
		special_blitz = blitzes,
	}

	if MasterItems.has_data() then
		cached_equipment_subitems = result
	end

	return result
end

GameCatalog.equipment_subitems = function (category_id)
	local subitems = build_equipment_subitems()

	return subitems[category_id] or {}
end

GameCatalog.classify_breed_category = function (breed)
	if type(breed) ~= "table" then
		return nil
	end

	local tags = breed.tags

	if type(tags) ~= "table" then
		return "minion"
	end
	if tags.monster or tags.captain or tags.cultist_captain or tags.lord then
		return "monster"
	end
	if tags.elite then
		return "elite"
	end
	if tags.special then
		return "special"
	end

	return "minion"
end

local function breed_has_targetable_hitzone(breed)
	local hit_zones = breed and breed.hit_zones

	if type(hit_zones) ~= "table" then
		return false
	end

	for _, hz in pairs(hit_zones) do
		if type(hz) == "table" and type(hz.actors) == "table" and #hz.actors > 0 then
			return true
		end
	end

	return false
end

local function is_valid_enemy_breed(breed)
	if type(breed) ~= "table" or not Breed.is_minion(breed) then
		return false
	end
	if breed.faction_name == "imperium" or breed.is_untargetable == true then
		return false
	end

	return breed_has_targetable_hitzone(breed)
end

local function resolve_breed_display_name(breed, breed_name)
	local raw = breed and breed.display_name

	if type(raw) == "string" and raw ~= "" then
		return safe_localize(raw, breed_name), raw
	end
	if type(raw) == "table" and type(raw[1]) == "string" and raw[1] ~= "" then
		return safe_localize(raw[1], breed_name), raw[1]
	end

	return breed_name, nil
end

local function build_enemy_catalog()
	if cached_enemy_catalog then
		return cached_enemy_catalog, cached_breed_canonical
	end

	local by_category = {
		minion = {},
		elite = {},
		special = {},
		monster = {},
	}
	local by_display_key = {}
	local canonical_map = {}

	local sorted_breed_names = {}

	for breed_name in pairs(Breeds) do
		sorted_breed_names[#sorted_breed_names + 1] = breed_name
	end

	table.sort(sorted_breed_names)

	-- Prefer non-mutator breeds as canonical IDs before aliasing duplicates.
	for i = 1, #sorted_breed_names do
		local breed_name = sorted_breed_names[i]
		local breed = Breeds[breed_name]

		if is_valid_enemy_breed(breed) then
			local is_mutator = type(breed.tags) == "table" and breed.tags.mutator == true
			local cat = GameCatalog.classify_breed_category(breed)
			local display_name, loc_key = resolve_breed_display_name(breed, breed_name)
			local key = cat .. ":" .. (loc_key or breed_name)

			if not is_mutator and not by_display_key[key] then
				by_display_key[key] = breed_name
				canonical_map[breed_name] = breed_name
				by_category[cat][#by_category[cat] + 1] = {
					id = breed_name,
					display_name = display_name,
					category = cat,
				}
			end
		end
	end

	for i = 1, #sorted_breed_names do
		local breed_name = sorted_breed_names[i]
		local breed = Breeds[breed_name]

		if is_valid_enemy_breed(breed) and not canonical_map[breed_name] then
			local cat = GameCatalog.classify_breed_category(breed)
			local display_name, loc_key = resolve_breed_display_name(breed, breed_name)
			local key = loc_key and (cat .. ":" .. loc_key) or nil

			if key and by_display_key[key] then
				canonical_map[breed_name] = by_display_key[key]
			else
				canonical_map[breed_name] = breed_name
				by_display_key[key or (cat .. ":" .. breed_name)] = breed_name
				by_category[cat][#by_category[cat] + 1] = {
					id = breed_name,
					display_name = display_name,
					category = cat,
				}
			end
		end
	end

	for _, list in pairs(by_category) do
		table.sort(list, function (a, b)
			return a.display_name < b.display_name
		end)
	end

	cached_enemy_catalog = by_category
	cached_breed_canonical = canonical_map

	return cached_enemy_catalog, cached_breed_canonical
end

GameCatalog.canonical_breed_id = function (breed_name)
	local _, canonical_map = build_enemy_catalog()

	return breed_name and (canonical_map[breed_name] or breed_name) or nil
end

GameCatalog.enemies_for_types = function (enemy_types)
	local by_category = build_enemy_catalog()
	local order = { "minion", "elite", "special", "monster" }
	local filter

	if type(enemy_types) == "table" and #enemy_types > 0 then
		filter = {}

		for i = 1, #enemy_types do
			filter[enemy_types[i]] = true
		end
	end

	local enemies = {}

	for i = 1, #order do
		local cat = order[i]

		if not filter or filter[cat] then
			local list = by_category[cat] or {}

			for j = 1, #list do
				enemies[#enemies + 1] = list[j]
			end
		end
	end

	return enemies
end

GameCatalog.archetype_options = function ()
	if cached_archetypes then
		return cached_archetypes
	end

	local options = {}

	for _, archetype_name in ipairs(ArchetypeSettings.archetype_ui_selection_order) do
		local archetype = Archetypes[archetype_name]

		if archetype then
			options[#options + 1] = {
				id = archetype_name,
				display_name = safe_localize(archetype.archetype_name, archetype_name),
			}
		end
	end

	cached_archetypes = options

	return options
end

GameCatalog.classify_held_equipment = function (wielded_slot, weapon_template, item)
	if not wielded_slot or wielded_slot == "none" or not weapon_template then
		return nil, nil, nil
	end

	local slot_config = PlayerCharacterConstants.slot_configuration[wielded_slot]
	local slot_type = slot_config and slot_config.slot_type

	if not slot_type or slot_type == "unarmed" then
		return nil, nil, nil
	end

	local template_name = weapon_template.name

	if slot_type == "pocketable" then
		return "pocketable", nil, template_name
	end
	if slot_type == "luggable" then
		return "luggable", nil, template_name
	end
	if slot_type == "device" then
		return "device", nil, template_name
	end
	if slot_type == "weapon" then
		if WeaponTemplate.is_melee(weapon_template) then
			return "melee",
				GameCatalog.family_for_weapon_template(template_name, item),
				template_name
		elseif WeaponTemplate.is_ranged(weapon_template) then
			return "ranged",
				GameCatalog.family_for_weapon_template(template_name, item),
				template_name
		end

		return nil, nil, nil
	end
	if slot_type == "ability" then
		if WeaponTemplate.is_grenade(weapon_template) then
			return "throwable", nil, template_name
		end
		if wielded_slot == "slot_grenade_ability" then
			return "special_blitz", nil, template_name
		end

		return nil, nil, nil
	end

	return nil, nil, nil
end

GameCatalog.current_player_snapshot = function ()
	local snapshot = {
		archetype = nil,
		equipment_category = nil,
		equipment_family = nil,
		equipment_mark = nil,
	}
	local player_manager = Managers and Managers.player
	local player = player_manager and player_manager:local_player(1)

	if not player then
		return snapshot
	end

	if player.archetype_name then
		snapshot.archetype = player:archetype_name()
	end

	local game_mode = Managers.state and Managers.state.game_mode

	if game_mode and game_mode:game_mode_name() == "hub" then
		return snapshot
	end

	local unit = player.player_unit

	if not unit or not Unit.alive(unit) then
		return snapshot
	end

	local unit_data = ScriptUnit.has_extension(unit, "unit_data_system")
	local visual_loadout = ScriptUnit.has_extension(unit, "visual_loadout_system")

	if not unit_data or not visual_loadout then
		return snapshot
	end

	local inventory = unit_data:read_component("inventory")
	local wielded_slot = inventory and inventory.wielded_slot
	local weapon_action = unit_data:read_component("weapon_action")
	local weapon_template = weapon_action and WeaponTemplate.current_weapon_template(weapon_action)
	local item = wielded_slot and wielded_slot ~= "none" and visual_loadout:item_from_slot(wielded_slot)

	local cat, fam, mark = GameCatalog.classify_held_equipment(wielded_slot, weapon_template, item)

	snapshot.equipment_category = cat
	snapshot.equipment_family = fam
	snapshot.equipment_mark = mark

	return snapshot
end

return GameCatalog
