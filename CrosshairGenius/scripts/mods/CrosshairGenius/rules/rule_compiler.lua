local mod = get_mod("CrosshairGenius")

local RuleCompiler = {}

local COMPARE_EPSILON = 1e-4
local CHUNK_RULE_LIMIT = 64

local DYNAMIC_COST = {
	vanilla_crosshair = 1,
	weapon_special = 1,
	hit = 2,
	action = 3,
	peril = 4,
	overheat = 4,
	special_charges = 4,
	ammo_clip = 4,
	ammo_total = 4,
	charge = 5,
	target = 8,
	aim_part = 9,
}

local STATIC_TYPES = {
	archetype = true,
	equipment = true,
	equipment_capability = true,
}

local function get_loadstring()
	if Mods and Mods.lua and Mods.lua.loadstring then
		return Mods.lua.loadstring
	end

	return loadstring
end

local function list_to_set(list)
	if type(list) ~= "table" or #list == 0 then
		return nil
	end

	local set = {}

	for i = 1, #list do
		set[list[i]] = true
	end

	return set
end

local function clone_array(list)
	local out = {}

	for i = 1, #list do
		out[i] = list[i]
	end

	return out
end

local function prepare_static_condition(cond)
	local t = cond.type

	if t == "equipment" then
		return {
			type = "equipment",
			category = cond.category,
			families_set = list_to_set(cond.families),
			marks_set = list_to_set(cond.marks),
			subitems_set = list_to_set(cond.subitems),
		}
	elseif t == "equipment_capability" then
		return {
			type = "equipment_capability",
			mode = cond.mode,
			capability = cond.capability,
		}
	elseif t == "archetype" then
		return {
			type = "archetype",
			values_set = list_to_set(cond.values),
		}
	end

	return nil
end

local function prepare_dynamic_condition(cond)
	local t = cond.type

	if t == "vanilla_crosshair" or t == "action" then
		local values = type(cond.values) == "table" and cond.values or {}

		if #values == 0 then
			return nil
		end

		return {
			type = t,
			cost = DYNAMIC_COST[t],
			single = #values == 1 and values[1] or nil,
			set = #values > 1 and list_to_set(values) or nil,
		}
	elseif t == "weapon_special" then
		return {
			type = t,
			cost = DYNAMIC_COST[t],
			active = cond.value == "active",
		}
	elseif t == "hit" or t == "aim_part" then
		local values = type(cond.values) == "table" and cond.values or {}

		return {
			type = t,
			cost = DYNAMIC_COST[t],
			values = clone_array(values),
		}
	elseif t == "charge" or t == "peril" or t == "overheat" or t == "special_charges" or t == "ammo_clip" or t == "ammo_total" then
		return {
			type = t,
			cost = DYNAMIC_COST[t],
			op = cond.op,
			value = cond.value,
		}
	elseif t == "target" then
		local enemy_types = type(cond.enemy_types) == "table" and cond.enemy_types or {}
		local enemies = type(cond.enemies) == "table" and cond.enemies or {}
		local contents = type(cond.contents) == "table" and cond.contents or {}

		return {
			type = t,
			cost = DYNAMIC_COST[t],
			category = cond.category,
			enemy_type_single = #enemy_types == 1 and enemy_types[1] or nil,
			enemy_types_set = #enemy_types > 1 and list_to_set(enemy_types) or nil,
			enemy_single = #enemy_types > 0 and #enemies == 1 and enemies[1] or nil,
			enemies_set = #enemy_types > 0 and #enemies > 1 and list_to_set(enemies) or nil,
			content_single = #contents == 1 and contents[1] or nil,
			contents_set = #contents > 1 and list_to_set(contents) or nil,
		}
	end

	return {
		type = "fallback",
		cost = 10,
		raw = cond,
	}
end

local function prepare_action(action, catalog, rule_actions)
	local t = action.type

	if t == "set_crosshair" then
		local doc, err = rule_actions.resolve_crosshair_status(catalog, action.crosshair)

		if not doc or err then
			return nil
		end

		return {
			type = "set_crosshair",
			document = doc,
		}
	elseif t == "set_color" then
		local comp_set = list_to_set(action.components)

		return {
			type = "set_color",
			category = action.category,
			color = action.color,
			component_set = comp_set,
		}
	elseif t == "set_metric_color" then
		return {
			type = "set_metric_color",
			metric = action.metric,
			color = action.color,
		}
	elseif t == "show" then
		return {
			type = "visibility",
			category = action.category,
			visible = true,
		}
	elseif t == "hide" then
		return {
			type = "visibility",
			category = action.category,
			visible = false,
		}
	elseif t == "override_metric" then
		return {
			type = "override_metric",
			metric = action.metric,
			display_as = action.display_as,
		}
	end

	return {
		type = "fallback",
		raw = action,
	}
end

RuleCompiler.prepare_rule = function (rule, catalog, rule_actions)
	local static_conds = {}
	local dynamic_conds = {}
	local conditions = rule.conditions or {}
	local needs_target = false

	for i = 1, #conditions do
		local cond = conditions[i]
		local ctype = cond.type

		if ctype == "target" or ctype == "aim_part" then
			needs_target = true
		end

		if STATIC_TYPES[ctype] then
			static_conds[#static_conds + 1] = prepare_static_condition(cond)
		else
			local prepared = prepare_dynamic_condition(cond)

			if prepared then
				dynamic_conds[#dynamic_conds + 1] = prepared
			end
		end
	end

	if #dynamic_conds > 1 then
		table.sort(dynamic_conds, function (a, b)
			return a.cost < b.cost
		end)
	end

	local actions = {}
	local raw_actions = rule.actions or {}

	for i = 1, #raw_actions do
		local prepared = prepare_action(raw_actions[i], catalog, rule_actions)

		if not prepared then
			return nil
		end

		actions[i] = prepared
	end

	return {
		static_conds = static_conds,
		dynamic_conds = dynamic_conds,
		actions = actions,
		needs_target = needs_target,
	}
end

RuleCompiler.matches_static = function (prepared_rule, context)
	local static_conds = prepared_rule.static_conds

	if #static_conds == 0 then
		return true
	end

	local eq = context and context.equipment
	local archetype = context and context.archetype

	for i = 1, #static_conds do
		local cond = static_conds[i]
		local t = cond.type

		if t == "equipment" then
			if not eq or eq.category ~= cond.category then
				return false
			end
			if cond.category == "melee" or cond.category == "ranged" then
				if cond.families_set then
					if not eq.family or not cond.families_set[eq.family] then
						return false
					end
					if cond.marks_set and (not eq.mark or not cond.marks_set[eq.mark]) then
						return false
					end
				end
			elseif cond.category == "throwable" or cond.category == "special_blitz" then
				if cond.subitems_set and (not eq.mark or not cond.subitems_set[eq.mark]) then
					return false
				end
			end
		elseif t == "equipment_capability" then
			if not eq or not eq.template then
				return false
			end

			local supported = cond.capability == "charge" and eq.supports_charge == true
				or cond.capability == "overheat" and eq.supports_overheat == true
				or cond.capability == "special_charges" and eq.supports_special_charges == true
				or cond.capability == "special_state" and eq.supports_special_state == true
				or false

			if cond.mode == "supported" then
				if not supported then
					return false
				end
			elseif supported then
				return false
			end
		elseif t == "archetype" then
			if cond.values_set and (not archetype or not cond.values_set[archetype]) then
				return false
			end
		end
	end

	return true
end

local function compare_number_value(actual, op, expected)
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
		return actual >= expected - COMPARE_EPSILON and actual <= expected + COMPARE_EPSILON
	elseif op == "ne" then
		return actual < expected - COMPARE_EPSILON or actual > expected + COMPARE_EPSILON
	end

	return false
end

local function emit_numeric_check(op, expected)
	if type(expected) ~= "number" then
		return "false"
	end
	if op == "gte" then
		return string.format("v ~= nil and v >= %.10g", expected - COMPARE_EPSILON)
	elseif op == "lte" then
		return string.format("v ~= nil and v <= %.10g", expected + COMPARE_EPSILON)
	elseif op == "gt" then
		return string.format("v ~= nil and v > %.10g", expected + COMPARE_EPSILON)
	elseif op == "lt" then
		return string.format("v ~= nil and v < %.10g", expected - COMPARE_EPSILON)
	elseif op == "eq" then
		return string.format("v ~= nil and v >= %.10g and v <= %.10g", expected - COMPARE_EPSILON, expected + COMPARE_EPSILON)
	elseif op == "ne" then
		return string.format("v ~= nil and (v < %.10g or v > %.10g)", expected - COMPARE_EPSILON, expected + COMPARE_EPSILON)
	end

	return "false"
end

local function add_const(pool, value)
	local idx = #pool + 1

	pool[idx] = value

	return idx
end

local function emit_action(lines, action, consts)
	local t = action.type

	if t == "set_crosshair" then
		local idx = add_const(consts.docs, action.document)

		lines[#lines + 1] = string.format("dec:set_document(D[%d]); dec:set_passthrough(false)", idx)
	elseif t == "set_color" then
		if type(action.category) ~= "string" or not action.color then
			return
		end

		local c_idx = add_const(consts.colors, action.color)

		if action.component_set then
			local cs_idx = add_const(consts.comp_sets, action.component_set)

			lines[#lines + 1] = string.format("dec:set_color(%q, C[%d], nil, CS[%d])", action.category, c_idx, cs_idx)
		else
			lines[#lines + 1] = string.format("dec:set_color(%q, C[%d])", action.category, c_idx)
		end
	elseif t == "set_metric_color" then
		if type(action.metric) ~= "string" or not action.color then
			return
		end

		local c_idx = add_const(consts.colors, action.color)

		lines[#lines + 1] = string.format("dec:set_metric_color(%q, C[%d])", action.metric, c_idx)
	elseif t == "visibility" then
		if type(action.category) ~= "string" then
			return
		end

		lines[#lines + 1] = string.format("dec:set_visibility(%q, %s)", action.category, action.visible and "true" or "false")
	elseif t == "override_metric" then
		if type(action.metric) ~= "string" or type(action.display_as) ~= "string" then
			return
		end

		lines[#lines + 1] = string.format("dec:set_metric_override(%q, %q)", action.metric, action.display_as)
	elseif t == "fallback" then
		local a_idx = add_const(consts.raw_actions, action.raw)

		lines[#lines + 1] = string.format("RA.apply(FA[%d], dec, ctx, CAT)", a_idx)
	end
end

local function emit_dynamic_condition_open(lines, cond, consts)
	local t = cond.type

	if t == "vanilla_crosshair" then
		if cond.single then
			lines[#lines + 1] = string.format("if nv == %q then", cond.single)
		else
			local idx = add_const(consts.sets, cond.set)

			lines[#lines + 1] = string.format("if nv ~= nil and S[%d][nv] then", idx)
		end

		return 1
	elseif t == "weapon_special" then
		lines[#lines + 1] = cond.active and "if sp then" or "if not sp then"

		return 1
	elseif t == "hit" then
		local values = cond.values

		if #values == 0 then
			lines[#lines + 1] = "if has_ht then"
		else
			local parts = {}

			for i = 1, #values do
				parts[i] = string.format("ht[%q]", values[i])
			end

			lines[#lines + 1] = string.format("if has_ht and (%s) then", table.concat(parts, " or "))
		end

		return 1
	elseif t == "action" then
		lines[#lines + 1] = "if not h_act then h_act = true; c_act = ensure_action(ctx) end"

		if cond.single then
			lines[#lines + 1] = string.format("if c_act == %q then", cond.single)
		else
			local idx = add_const(consts.sets, cond.set)

			lines[#lines + 1] = string.format("if c_act ~= nil and S[%d][c_act] then", idx)
		end

		return 1
	elseif t == "charge" then
		lines[#lines + 1] = "if not h_chg then h_chg = true; c_chg = ensure_charge(ctx) end"
		lines[#lines + 1] = "v = c_chg"
		lines[#lines + 1] = "if " .. emit_numeric_check(cond.op, cond.value) .. " then"

		return 1
	elseif t == "peril" then
		lines[#lines + 1] = "if not h_prl then h_prl = true; c_prl = ensure_peril(ctx) end"
		lines[#lines + 1] = "v = c_prl"
		lines[#lines + 1] = "if " .. emit_numeric_check(cond.op, cond.value) .. " then"

		return 1
	elseif t == "overheat" then
		lines[#lines + 1] = "if not h_ovh then h_ovh = true; c_ovh = ensure_overheat(ctx) end"
		lines[#lines + 1] = "v = c_ovh"
		lines[#lines + 1] = "if " .. emit_numeric_check(cond.op, cond.value) .. " then"

		return 1
	elseif t == "special_charges" then
		lines[#lines + 1] = "if not h_spc then h_spc = true; c_spc = ensure_special_charges(ctx) end"
		lines[#lines + 1] = "v = c_spc"
		lines[#lines + 1] = "if " .. emit_numeric_check(cond.op, cond.value) .. " then"

		return 1
	elseif t == "ammo_clip" then
		lines[#lines + 1] = "if not c_ammo then c_ammo = ensure_ammo(ctx) end"
		lines[#lines + 1] = "v = c_ammo.ammo_clip_pct"
		lines[#lines + 1] = "if " .. emit_numeric_check(cond.op, cond.value) .. " then"

		return 1
	elseif t == "ammo_total" then
		lines[#lines + 1] = "if not c_ammo then c_ammo = ensure_ammo(ctx) end"
		lines[#lines + 1] = "v = c_ammo.ammo_total_pct"
		lines[#lines + 1] = "if " .. emit_numeric_check(cond.op, cond.value) .. " then"

		return 1
	elseif t == "target" then
		if type(cond.category) ~= "string" then
			lines[#lines + 1] = "if false then"

			return 1
		end

		lines[#lines + 1] = "if not c_tgt then c_tgt = ensure_target(ctx) end"

		local exprs = {
			string.format("c_tgt ~= nil and c_tgt.category == %q", cond.category),
		}

		if cond.category == "enemy" then
			if cond.enemy_type_single then
				exprs[#exprs + 1] = string.format("c_tgt.enemy_type == %q", cond.enemy_type_single)
			elseif cond.enemy_types_set then
				local idx = add_const(consts.sets, cond.enemy_types_set)

				exprs[#exprs + 1] = string.format("c_tgt.enemy_type ~= nil and S[%d][c_tgt.enemy_type]", idx)
			end

			if cond.enemy_single then
				exprs[#exprs + 1] = string.format("c_tgt.enemy_id == %q", cond.enemy_single)
			elseif cond.enemies_set then
				local idx = add_const(consts.sets, cond.enemies_set)

				exprs[#exprs + 1] = string.format("c_tgt.enemy_id ~= nil and S[%d][c_tgt.enemy_id]", idx)
			end
		elseif cond.category == "explosive" then
			if cond.content_single then
				exprs[#exprs + 1] = string.format("c_tgt.explosive_content == %q", cond.content_single)
			elseif cond.contents_set then
				local idx = add_const(consts.sets, cond.contents_set)

				exprs[#exprs + 1] = string.format("c_tgt.explosive_content ~= nil and S[%d][c_tgt.explosive_content]", idx)
			end
		end

		lines[#lines + 1] = "if " .. table.concat(exprs, " and ") .. " then"

		return 1
	elseif t == "aim_part" then
		lines[#lines + 1] = "if not c_aim then c_aim = ensure_aim_parts(ctx); c_tgt = c_aim end"

		local values = cond.values

		if #values == 0 then
			lines[#lines + 1] = "if c_aim ~= nil and c_aim.category == \"enemy\" then"
		else
			local parts = {}

			for i = 1, #values do
				parts[i] = string.format("p[%q]", values[i])
			end

			lines[#lines + 1] = "p = c_aim ~= nil and c_aim.category == \"enemy\" and c_aim.aim_parts"
			lines[#lines + 1] = string.format("if p and (%s) then", table.concat(parts, " or "))
		end

		return 1
	elseif t == "fallback" then
		local idx = add_const(consts.raw_conds, cond.raw)

		lines[#lines + 1] = string.format("if RC.evaluate(FC[%d], ctx) then", idx)

		return 1
	end

	return 0
end

local function emit_rule(lines, rule, consts)
	local depth = 0
	local conds = rule.dynamic_conds

	for i = 1, #conds do
		depth = depth + emit_dynamic_condition_open(lines, conds[i], consts)
	end

	local actions = rule.actions

	for i = 1, #actions do
		emit_action(lines, actions[i], consts)
	end

	for _ = 1, depth do
		lines[#lines + 1] = "end"
	end
end

local function compile_chunk(rules_slice, env)
	local loader = get_loadstring()

	if not loader then
		return nil
	end

	local consts = {
		colors = {},
		comp_sets = {},
		docs = {},
		raw_actions = {},
		raw_conds = {},
		sets = {},
	}
	local lines = {
		"local ensure_action, ensure_charge, ensure_peril, ensure_overheat, ensure_special_charges, ensure_ammo, ensure_target, ensure_aim_parts, D, S, C, CS, FC, FA, RC, RA, CAT = ...",
		"return function(ctx, dec, nv, sp, ht, has_ht)",
		"local v, p, h_act, c_act, h_chg, c_chg, h_prl, c_prl, h_ovh, c_ovh, h_spc, c_spc, c_ammo, c_tgt, c_aim",
	}

	for i = 1, #rules_slice do
		emit_rule(lines, rules_slice[i], consts)
	end

	lines[#lines + 1] = "end"

	local source = table.concat(lines, "\n")
	local factory, err = loader(source)

	if not factory then
		return nil, err
	end

	local rc = env.runtime_context

	return factory(
		rc.ensure_action_role,
		rc.ensure_charge,
		rc.ensure_peril,
		rc.ensure_overheat,
		rc.ensure_special_charges,
		rc.ensure_ammo,
		rc.ensure_target,
		rc.ensure_aim_parts,
		consts.docs,
		consts.sets,
		consts.colors,
		consts.comp_sets,
		consts.raw_conds,
		consts.raw_actions,
		env.rule_conditions,
		env.rule_actions,
		env.catalog
	)
end

local function eval_dynamic_condition_interpreted(cond, ctx, nv, sp, ht, has_ht, env)
	local t = cond.type
	local rc = env.runtime_context

	if t == "vanilla_crosshair" then
		if cond.single then
			return nv == cond.single
		end

		return nv ~= nil and cond.set[nv] == true
	elseif t == "weapon_special" then
		return cond.active and sp or not cond.active and not sp
	elseif t == "hit" then
		if not has_ht then
			return false
		end

		local values = cond.values

		if #values == 0 then
			return true
		end

		for i = 1, #values do
			if ht[values[i]] then
				return true
			end
		end

		return false
	elseif t == "action" then
		local role = rc.ensure_action_role(ctx)

		if cond.single then
			return role == cond.single
		end

		return role ~= nil and cond.set[role] == true
	elseif t == "charge" then
		return compare_number_value(rc.ensure_charge(ctx), cond.op, cond.value)
	elseif t == "peril" then
		return compare_number_value(rc.ensure_peril(ctx), cond.op, cond.value)
	elseif t == "overheat" then
		return compare_number_value(rc.ensure_overheat(ctx), cond.op, cond.value)
	elseif t == "special_charges" then
		return compare_number_value(rc.ensure_special_charges(ctx), cond.op, cond.value)
	elseif t == "ammo_clip" then
		return compare_number_value(rc.ensure_ammo(ctx).ammo_clip_pct, cond.op, cond.value)
	elseif t == "ammo_total" then
		return compare_number_value(rc.ensure_ammo(ctx).ammo_total_pct, cond.op, cond.value)
	elseif t == "target" then
		local target = rc.ensure_target(ctx)

		if not target or target.category ~= cond.category then
			return false
		end
		if cond.category == "enemy" then
			if cond.enemy_type_single then
				if target.enemy_type ~= cond.enemy_type_single then
					return false
				end
			elseif cond.enemy_types_set then
				if not target.enemy_type or not cond.enemy_types_set[target.enemy_type] then
					return false
				end
			end

			if cond.enemy_single then
				if target.enemy_id ~= cond.enemy_single then
					return false
				end
			elseif cond.enemies_set then
				if not target.enemy_id or not cond.enemies_set[target.enemy_id] then
					return false
				end
			end
		elseif cond.category == "explosive" then
			if cond.content_single then
				if target.explosive_content ~= cond.content_single then
					return false
				end
			elseif cond.contents_set then
				if not target.explosive_content or not cond.contents_set[target.explosive_content] then
					return false
				end
			end
		end

		return true
	elseif t == "aim_part" then
		local target = rc.ensure_aim_parts(ctx)

		if not target or target.category ~= "enemy" then
			return false
		end

		local values = cond.values

		if #values == 0 then
			return true
		end

		local parts = target.aim_parts

		if not parts then
			return false
		end

		for i = 1, #values do
			if parts[values[i]] then
				return true
			end
		end

		return false
	elseif t == "fallback" then
		return env.rule_conditions.evaluate(cond.raw, ctx)
	end

	return false
end

local function apply_prepared_action_interpreted(action, dec, ctx, env)
	local t = action.type

	if t == "set_crosshair" then
		dec:set_document(action.document)
		dec:set_passthrough(false)
	elseif t == "set_color" then
		dec:set_color(action.category, action.color, nil, action.component_set)
	elseif t == "set_metric_color" then
		dec:set_metric_color(action.metric, action.color)
	elseif t == "visibility" then
		dec:set_visibility(action.category, action.visible)
	elseif t == "override_metric" then
		dec:set_metric_override(action.metric, action.display_as)
	elseif t == "fallback" then
		env.rule_actions.apply(action.raw, dec, ctx, env.catalog)
	end
end

local function build_interpreted_runner(rules_bottom_up, env)
	return function (ctx, dec, nv, sp, ht, has_ht)
		for i = 1, #rules_bottom_up do
			local rule = rules_bottom_up[i]
			local conds = rule.dynamic_conds
			local matched = true

			for j = 1, #conds do
				if not eval_dynamic_condition_interpreted(conds[j], ctx, nv, sp, ht, has_ht, env) then
					matched = false

					break
				end
			end

			if matched then
				local actions = rule.actions

				for j = 1, #actions do
					apply_prepared_action_interpreted(actions[j], dec, ctx, env)
				end
			end
		end
	end
end

RuleCompiler.compile_rules = function (rules_bottom_up, env)
	local count = #rules_bottom_up

	if count == 0 then
		return nil
	end

	if count <= CHUNK_RULE_LIMIT then
		local fn = compile_chunk(rules_bottom_up, env)

		if fn then
			return fn
		end

		return build_interpreted_runner(rules_bottom_up, env)
	end

	local chunks = {}
	local start_idx = 1

	while start_idx <= count do
		local stop_idx = math.min(count, start_idx + CHUNK_RULE_LIMIT - 1)
		local slice = {}

		for i = start_idx, stop_idx do
			slice[#slice + 1] = rules_bottom_up[i]
		end

		local chunk_fn = compile_chunk(slice, env)

		if not chunk_fn then
			return build_interpreted_runner(rules_bottom_up, env)
		end

		chunks[#chunks + 1] = chunk_fn
		start_idx = stop_idx + 1
	end

	local chunk_count = #chunks
	local loader = get_loadstring()

	if loader and chunk_count <= 32 then
		local lines = {
			"local chunks = ...",
			"return function(ctx, dec, nv, sp, ht, has_ht)",
		}

		for i = 1, chunk_count do
			lines[#lines + 1] = string.format("chunks[%d](ctx, dec, nv, sp, ht, has_ht)", i)
		end

		lines[#lines + 1] = "end"

		local factory = loader(table.concat(lines, "\n"))

		if factory then
			return factory(chunks)
		end
	end

	return function (ctx, dec, nv, sp, ht, has_ht)
		for i = 1, chunk_count do
			chunks[i](ctx, dec, nv, sp, ht, has_ht)
		end
	end
end

return RuleCompiler
