local mod = get_mod("CrosshairGenius")
local Filter = {}

local function label(key)
	return mod:localize("crosshair_genius_filter_" .. key)
end

local function reference_id(ref)
	return ref and ref.source and ref.id and ref.source .. "\0" .. ref.id
end

Filter.crosshair_options = function ()
	local catalog = mod.crosshair_catalog
	local docs, options = {}, {}

	for _, doc in ipairs(catalog:documents()) do
		if not doc:is_damaged() and doc:is_valid() then
			docs[#docs + 1] = doc
		end
	end

	catalog:sort_documents(docs)

	for i, doc in ipairs(docs) do
		local source = doc:is_user() and "user" or doc:source()

		options[i] = {
			id = reference_id({ source = source, id = doc:id() }),
			display_name = doc:display_name(),
			source = mod.utils.format_source_label(source, doc:is_user()),
		}
	end

	return options
end

local function type_options()
	local conditions = mod.rule_conditions.type_options()
	local actions = { { id = "empty", display_name = label("no_actions") } }

	table.insert(conditions, 1, { id = "empty", display_name = label("no_conditions") })

	for _, def in ipairs(mod.rule_actions.list()) do
		actions[#actions + 1] = { id = def.id, display_name = mod.rule_actions.display_name(def.id) }
	end

	return conditions, actions
end

Filter.rows = function (selected, crosshairs)
	local rc, catalog = mod.rule_conditions, mod.game_catalog
	local rows, visible = {}, {}

	local function add(key, options, title, single, child)
		local values = {}
		local name

		for _, option in ipairs(options) do
			if selected[key] and table.contains(selected[key], option.id) then
				values[#values + 1] = option.id
				name = option.display_name or option.name
			end
		end

		visible[key] = true
		selected[key] = #values > 0 and values or nil
		rows[#rows + 1] = {
			key = key,
			title = title or label(key),
			options = options,
			single = single,
			child = child,
			summary = #values > 1 and mod:localize("crosshair_genius_multi_selected_count", #values)
				or name or label("unset"),
		}

		return values
	end

	local conditions, actions = type_options()

	add("status", {
		{ id = "enabled", display_name = label("enabled") },
		{ id = "disabled", display_name = label("disabled") },
		{ id = "invalid", display_name = label("invalid") },
	})
	add("conditions", conditions)
	add("actions", actions)

	local equipment = add("equipment", rc.equipment_categories(), rc.display_name("equipment"), true)[1]

	if equipment == "melee" or equipment == "ranged" then
		local families = add("families", catalog.weapon_families(equipment), mod:localize("crosshair_genius_field_family"), false, true)

		if #families > 0 then
			add("marks", catalog.weapon_marks(equipment, families), mod:localize("crosshair_genius_field_mark"), false, true)
		end
	elseif equipment == "throwable" or equipment == "special_blitz" then
		add("subitems", catalog.equipment_subitems(equipment), mod:localize("crosshair_genius_field_item"), false, true)
	end

	add("archetype", rc.archetype_options(), rc.display_name("archetype"))
	add("action", rc.action_options(), rc.display_name("action"))

	local target = add("target", rc.target_categories(), rc.display_name("target"), true)[1]

	if target == "enemy" then
		local types = add("enemy_types", rc.enemy_type_options(), mod:localize("crosshair_genius_field_enemy_type"), false, true)

		if #types > 0 then
			add("enemies", catalog.enemies_for_types(types), mod:localize("crosshair_genius_field_enemy"), false, true)
		end
	elseif target == "explosive" then
		add("contents", rc.explosive_content_options(), mod:localize("crosshair_genius_field_explosive_content"), false, true)
	end

	add("hit", rc.hit_type_options(), label("hit"))
	add("vanilla_crosshair", rc.vanilla_crosshair_options(), rc.display_name("vanilla_crosshair"))
	add("crosshair", crosshairs or Filter.crosshair_options())
	add("category", mod.rule_actions.category_options())

	for key in pairs(selected) do
		if not visible[key] then
			selected[key] = nil
		end
	end

	return rows
end

local function overlaps(values, wanted)
	if not wanted then
		return true
	end

	for _, value in ipairs(values or {}) do
		if table.contains(wanted, value) then
			return true
		end
	end

	return false
end

local function matches_entry(key, wanted, entry, selected)
	local kind = entry.type

	if key == "conditions" or key == "actions" then
		return table.contains(wanted, kind)
	elseif key == "crosshair" then
		return kind == "set_crosshair" and table.contains(wanted, reference_id(entry.crosshair))
	elseif key == "category" then
		return (kind == "set_color" or kind == "show" or kind == "hide") and table.contains(wanted, entry.category)
	elseif key ~= kind then
		return false
	elseif key == "equipment" then
		return entry.category == wanted[1] and overlaps(entry.families, selected.families)
			and overlaps(entry.marks, selected.marks) and overlaps(entry.subitems, selected.subitems)
	elseif key == "target" then
		return entry.category == wanted[1] and overlaps(entry.enemy_types, selected.enemy_types)
			and overlaps(entry.enemies, selected.enemies) and overlaps(entry.contents, selected.contents)
	end

	return overlaps(entry.values, wanted)
end

local function matches_dimension(selected, key, entries)
	local wanted = selected[key]

	if not wanted then
		return true
	end
	if #entries == 0 then
		return (key == "conditions" or key == "actions") and table.contains(wanted, "empty")
	end

	for _, entry in ipairs(entries) do
		if matches_entry(key, wanted, entry, selected) then
			return true
		end
	end

	return false
end

local condition_keys = { "conditions", "equipment", "archetype", "action", "target", "hit", "vanilla_crosshair" }
local action_keys = { "actions", "crosshair", "category" }

Filter.matches = function (rule, selected)
	local invalid

	if selected.status then
		invalid = mod.rule_actions.rule_invalid_reason(rule, mod.crosshair_catalog) or false
		local status = invalid and "invalid" or rule.enabled and "enabled" or "disabled"

		if not table.contains(selected.status, status) then
			return false
		end
	end

	for _, key in ipairs(condition_keys) do
		if not matches_dimension(selected, key, rule.conditions) then
			return false
		end
	end
	for _, key in ipairs(action_keys) do
		if not matches_dimension(selected, key, rule.actions) then
			return false
		end
	end

	return true, invalid
end

return Filter
