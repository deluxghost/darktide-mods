local mod = get_mod("CrosshairGenius")
local RuleCompiler = mod.load_module("rules/rule_compiler")

local RuleEvaluator = {}
RuleEvaluator.__index = RuleEvaluator

local MAX_BUCKETS = 64

local function reset_to_defaults(decision)
	decision:reset()
	decision:set_passthrough(true)
end

local function make_bucket_key(context)
	local eq = context.equipment

	return string.format(
		"%s|%s|%s|%s|%s|%s|%s|%s|%s|%s",
		tostring(context.archetype or ""),
		tostring(eq and eq.category or ""),
		tostring(eq and eq.family or ""),
		tostring(eq and eq.mark or ""),
		tostring(eq and eq.template ~= nil),
		tostring(eq and eq.supports_charge == true),
		tostring(eq and eq.supports_overheat == true),
		tostring(eq and eq.supports_special_charges == true),
		tostring(eq and eq.supports_special_state == true),
		tostring(eq and eq.slot or "")
	)
end

local function is_simple_vanilla_map_rule(rule)
	local conds = rule.conditions
	local actions = rule.actions

	if type(conds) ~= "table" or #conds ~= 1 or type(actions) ~= "table" or #actions ~= 1 then
		return nil, nil
	end

	local cond = conds[1]
	local action = actions[1]

	if cond.type == "vanilla_crosshair" and type(cond.values) == "table" and #cond.values == 1 and action.type == "set_crosshair" then
		return cond.values[1], action.crosshair
	end

	return nil, nil
end

local function is_simple_hit_color_rule(rule, hit_category)
	local conds = rule.conditions
	local actions = rule.actions

	if type(conds) ~= "table" or #conds ~= 1 or type(actions) ~= "table" or #actions ~= 1 then
		return nil, nil
	end

	local cond = conds[1]
	local action = actions[1]

	if cond.type == "hit" and type(cond.values) == "table" and #cond.values == 1 and action.type == "set_color"
		and action.category == hit_category and (action.components == nil or #action.components == 0)
	then
		return cond.values[1], action.color
	end

	return nil, nil
end

RuleEvaluator.new = function (class, catalog, rule_conditions, rule_actions, builtin_rules, rule_store)
	return setmetatable({
		_bucket_cache = {},
		_bucket_count = 0,
		_builtin_hit_entries = {},
		_builtin_other_fn = nil,
		_builtin_rules = builtin_rules,
		_builtin_vanilla_docs = {},
		_cached_catalog_gen = -1,
		_cached_needs_target_scan = false,
		_cached_registry_rev = -1,
		_cached_store_rev = -1,
		_catalog = catalog,
		_compiler_env = {
			catalog = catalog,
			rule_actions = rule_actions,
			rule_conditions = rule_conditions,
			runtime_context = mod.runtime_context,
		},
		_last_bucket_fn = nil,
		_last_context = nil,
		_last_equip_rev = nil,
		_prepared_user_rules = {},
		_rule_actions = rule_actions,
		_rule_conditions = rule_conditions,
		_rule_store = rule_store,
		_scratch_hit_tags = mod.hit_indicator_presentation.create_tags_table(),
	}, class)
end

RuleEvaluator._rebuild_builtins = function (self)
	local vanilla_docs = {}
	local hit_entries = {}
	local other_prepared = {}
	local hit_category = mod.component_categories.hit_indicator
	local builtins = self._builtin_rules or {}

	-- Build vanilla map bottom-to-top so higher priority entries win.
	for i = #builtins, 1, -1 do
		local rule = builtins[i]

		if rule.enabled then
			local vanilla_id, crosshair_ref = is_simple_vanilla_map_rule(rule)

			if vanilla_id then
				local doc, err = self._rule_actions.resolve_crosshair_status(self._catalog, crosshair_ref)

				if doc and not err then
					vanilla_docs[vanilla_id] = doc
				end
			else
				local hit_tag = is_simple_hit_color_rule(rule, hit_category)

				if not hit_tag then
					local prepared = RuleCompiler.prepare_rule(rule, self._catalog, self._rule_actions)

					if prepared then
						other_prepared[#other_prepared + 1] = prepared
					end
				end
			end
		end
	end

	-- Collect hit color rules top-to-bottom so the first matching tag wins.
	for i = 1, #builtins do
		local rule = builtins[i]

		if rule.enabled then
			local hit_tag, color = is_simple_hit_color_rule(rule, hit_category)

			if hit_tag and color then
				hit_entries[#hit_entries + 1] = {
					category = hit_category,
					color = color,
					tag = hit_tag,
				}
			end
		end
	end

	self._builtin_vanilla_docs = vanilla_docs
	self._builtin_hit_entries = hit_entries
	self._builtin_other_fn = RuleCompiler.compile_rules(other_prepared, self._compiler_env)
end

RuleEvaluator._ensure_cache = function (self)
	local store_rev = self._rule_store and self._rule_store:revision() or 0
	local catalog_gen = self._catalog and self._catalog:generation() or 0
	local registry_rev = mod.component_registry and mod.component_registry:revision() or 0

	if store_rev == self._cached_store_rev and catalog_gen == self._cached_catalog_gen and registry_rev == self._cached_registry_rev then
		return
	end

	self._cached_store_rev = store_rev
	self._cached_catalog_gen = catalog_gen
	self._cached_registry_rev = registry_rev
	self._compiler_env.runtime_context = mod.runtime_context

	self:_rebuild_builtins()

	local prepared_rules = {}
	local needs_target_scan = false
	local user_rules = self._rule_store and self._rule_store:rules() or nil

	if user_rules then
		-- Store bottom-to-top so compiled runners execute low-to-high priority.
		for i = #user_rules, 1, -1 do
			local rule = user_rules[i]

			if rule.enabled and not self._rule_actions.rule_invalid_reason(rule, self._catalog) then
				local prepared = RuleCompiler.prepare_rule(rule, self._catalog, self._rule_actions)

				if prepared then
					prepared_rules[#prepared_rules + 1] = prepared

					if prepared.needs_target then
						needs_target_scan = true
					end
				end
			end
		end
	end

	self._prepared_user_rules = prepared_rules
	self._cached_needs_target_scan = needs_target_scan
	self._bucket_cache = {}
	self._bucket_count = 0
	self._last_context = nil
	self._last_equip_rev = nil
	self._last_bucket_fn = nil
end

RuleEvaluator._resolve_bucket_runner = function (self, context)
	local prepared_rules = self._prepared_user_rules

	if #prepared_rules == 0 then
		return nil
	end

	if context._lazy_active and context == self._last_context and context._equip_revision == self._last_equip_rev then
		return self._last_bucket_fn
	end

	local key = make_bucket_key(context)
	local entry = self._bucket_cache[key]

	if not entry then
		if self._bucket_count >= MAX_BUCKETS then
			self._bucket_cache = {}
			self._bucket_count = 0
		end

		local matched = {}

		for i = 1, #prepared_rules do
			local rule = prepared_rules[i]

			if RuleCompiler.matches_static(rule, context) then
				matched[#matched + 1] = rule
			end
		end

		entry = {
			fn = RuleCompiler.compile_rules(matched, self._compiler_env),
		}
		self._bucket_cache[key] = entry
		self._bucket_count = self._bucket_count + 1
	end

	if context._lazy_active then
		self._last_context = context
		self._last_equip_rev = context._equip_revision
		self._last_bucket_fn = entry.fn
	end

	return entry.fn
end

RuleEvaluator.evaluate = function (self, context, decision)
	reset_to_defaults(decision)

	if not context or context.in_hub then
		return decision
	end

	self:_ensure_cache()

	local nv = context.native_crosshair_type
	local builtin_doc = nv and self._builtin_vanilla_docs[nv]

	if builtin_doc then
		decision:set_document(builtin_doc)
		decision:set_passthrough(false)
	end

	local ht = context.hit_tags
	local has_ht

	if ht ~= nil then
		has_ht = context.has_hit_tags == true
	else
		ht = self._scratch_hit_tags
		has_ht = mod.hit_indicator_presentation.fill_active_tags(context.hit_indicator, ht)
	end

	if has_ht then
		local hit_entries = self._builtin_hit_entries

		for i = 1, #hit_entries do
			local entry = hit_entries[i]

			if ht[entry.tag] then
				decision:set_color(entry.category, entry.color)

				break
			end
		end
	end

	local sp = context.special_indicator and context.special_indicator.weapon_special_active == true or false

	if self._builtin_other_fn then
		self._builtin_other_fn(context, decision, nv, sp, ht, has_ht)
	end

	local user_fn = self:_resolve_bucket_runner(context)

	if user_fn then
		user_fn(context, decision, nv, sp, ht, has_ht)
	end

	return decision
end

RuleEvaluator.needs_target_scan = function (self)
	self:_ensure_cache()

	return self._cached_needs_target_scan
end

return RuleEvaluator
