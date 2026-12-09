local mod = get_mod("CrosshairGenius")
local filesystem = mod.load_module("common/filesystem")
local Utils = mod.utils

local RuleStore = {}
RuleStore.__index = RuleStore

local RULES_PATH = "rules.json"
local RULES_VERSION = 2

local function is_valid_array(value)
	return Utils.array_length(value) ~= nil
end

-- Invalid entries have no type: the editor can replace or delete them without
-- passing malformed parameters to a type-specific widget or the compiler.
local function load_entries(raw, validate)
	if not is_valid_array(raw) then
		return { { raw = raw, invalid_list = true } }
	end

	local entries = {}

	for i = 1, #raw do
		local entry = raw[i]

		entries[i] = validate(entry) and entry or { raw = entry }
	end

	return entries
end

local function stored_entries(entries)
	if #entries == 1 and not entries[1].type and entries[1].invalid_list then
		return entries[1].raw
	end

	local stored = {}

	for i = 1, #entries do
		local entry = entries[i]

		stored[i] = entry.type and entry or entry.raw
	end

	return stored
end

local function write_rules(rules)
	local stored = {}

	for i = 1, #rules do
		local rule = rules[i]

		stored[i] = {
			id = rule.id,
			enabled = rule.enabled,
			conditions = stored_entries(rule.conditions),
			actions = stored_entries(rule.actions),
		}
	end

	local ok, err = pcall(filesystem.write_json, RULES_PATH, {
		version = RULES_VERSION,
		rules = stored,
	})

	if not ok then
		return false, tostring(err)
	end

	return true
end

local function sanitize_rule(raw_rule, rule_conditions, rule_actions, index)
	if type(raw_rule) ~= "table" then
		return nil, string.format("Rule %d must be a table.", index)
	end

	local id = type(raw_rule.id) == "string" and raw_rule.id ~= "" and raw_rule.id
		or ("rule_" .. string.gsub(tostring(math.uuid()), "[^%w_-]", ""))

	return {
		id = id,
		enabled = raw_rule.enabled ~= false,
		conditions = load_entries(raw_rule.conditions, rule_conditions.validate),
		actions = load_entries(raw_rule.actions, rule_actions.validate),
	}
end

RuleStore.new = function (class, rule_conditions, rule_actions)
	return setmetatable({
		_needs_target_scan = false,
		_revision = 1,
		_rule_actions = rule_actions,
		_rule_conditions = rule_conditions,
		_rules = {},
	}, class)
end

RuleStore._refresh_metadata = function (self)
	local needs_target_scan = false

	for i = 1, #self._rules do
		local rule = self._rules[i]

		if rule.enabled then
			for j = 1, #rule.conditions do
				if self._rule_conditions.requires_target_scan(rule.conditions[j]) then
					needs_target_scan = true

					break
				end
			end
		end

		if needs_target_scan then
			break
		end
	end

	self._needs_target_scan = needs_target_scan
	self._revision = self._revision + 1
end

RuleStore.rules = function (self)
	return self._rules
end

RuleStore.revision = function (self)
	return self._revision
end

RuleStore.needs_target_scan = function (self)
	return self._needs_target_scan
end

RuleStore.get = function (self, rule_id)
	for i = 1, #self._rules do
		if self._rules[i].id == rule_id then
			return self._rules[i], i
		end
	end

	return nil, nil
end

local function read_rules(self)
	if not filesystem.exists(RULES_PATH) then
		return {}
	end

	local data, err = filesystem.read_json(RULES_PATH)

	if not data or not is_valid_array(data.rules) then
		return nil, err or "Missing rules array."
	end
	if data.version ~= RULES_VERSION then
		return nil, string.format("Unsupported rules version: %s", tostring(data.version))
	end

	local rules = {}
	local seen = {}

	for i = 1, #data.rules do
		local rule, rule_error = sanitize_rule(data.rules[i], self._rule_conditions, self._rule_actions, i)

		if not rule then
			return nil, rule_error
		end
		if seen[rule.id] then
			return nil, string.format("Duplicate rule id: %s", rule.id)
		end

		seen[rule.id] = true
		rules[i] = rule
	end

	return rules
end

RuleStore.is_damaged = function (self)
	return self._damaged == true
end

RuleStore.load = function (self)
	local ok, rules, err = pcall(read_rules, self)

	self._damaged = not ok or rules == nil
	self._rules = not self._damaged and rules or {}
	self:_refresh_metadata()

	if self._damaged then
		local resolved, directory = pcall(filesystem.get_data_directory)
		local path = resolved and (directory .. "/" .. RULES_PATH) or RULES_PATH

		mod:info("Failed to load rules `%s`: %s", path, tostring(ok and err or rules))
		mod:error("%s", mod:localize("crosshair_genius_rules_damaged"))
	end

	return not self._damaged
end

RuleStore._save = function (self)
	if self._damaged then
		return false
	end

	local saved, err = write_rules(self._rules)

	if not saved then
		mod:error("%s", string.format("Failed to save rules: %s", tostring(err)))
		mod:notify(mod:localize("crosshair_genius_rules_save_failed"))

		return false
	end

	self:_refresh_metadata()

	return true
end

RuleStore._next_rule_id = function (self)
	repeat
		local id = "rule_" .. string.gsub(tostring(math.uuid()), "[^%w_-]", "")

		if not self:get(id) then
			return id
		end
	until false
end

RuleStore.create_rule = function (self, initial_conditions, initial_actions)
	if self._damaged then
		return nil
	end

	local conditions = {}
	local actions = {}

	if type(initial_conditions) == "table" then
		for i = 1, #initial_conditions do
			if self._rule_conditions.validate(initial_conditions[i]) then
				conditions[#conditions + 1] = table.clone(initial_conditions[i])
			end
		end
	end

	if type(initial_actions) == "table" then
		for i = 1, #initial_actions do
			if self._rule_actions.validate(initial_actions[i]) then
				actions[#actions + 1] = table.clone(initial_actions[i])
			end
		end
	end

	local rule = {
		id = self:_next_rule_id(),
		enabled = true,
		conditions = conditions,
		actions = actions,
	}

	table.insert(self._rules, 1, rule)

	if self:_save() then
		return rule
	end

	table.remove(self._rules, 1)

	return nil
end

RuleStore.delete_rule = function (self, rule_id)
	local rule, index = self:get(rule_id)

	if not rule then
		return false
	end

	table.remove(self._rules, index)

	if self:_save() then
		return true
	end

	table.insert(self._rules, index, rule)

	return false
end

RuleStore.move_rule = function (self, rule_id, delta)
	local rule, index = self:get(rule_id)

	if not rule then
		return false
	end

	local target_index = index + delta

	if target_index < 1 or target_index > #self._rules then
		return false
	end

	self._rules[index], self._rules[target_index] = self._rules[target_index], self._rules[index]

	if self:_save() then
		return true
	end

	self._rules[index], self._rules[target_index] = self._rules[target_index], self._rules[index]

	return false
end

RuleStore.reorder_rule = function (self, rule_id, target_index)
	local rule, from_index = self:get(rule_id)

	if not rule then
		return false
	end

	local count = #self._rules

	target_index = math.clamp(target_index, 1, count)

	if from_index == target_index then
		return true
	end

	table.remove(self._rules, from_index)
	table.insert(self._rules, target_index, rule)

	if self:_save() then
		return true
	end

	table.remove(self._rules, target_index)
	table.insert(self._rules, from_index, rule)

	return false
end

RuleStore.set_rule_enabled = function (self, rule_id, enabled)
	local rule = self:get(rule_id)

	if not rule then
		return false
	end

	local next_value = enabled == true
	local previous = rule.enabled

	if previous == next_value then
		return true
	end

	rule.enabled = next_value

	if self:_save() then
		return true
	end

	rule.enabled = previous

	return false
end

-- A malformed list must be repaired as a whole before appending to it.
RuleStore.can_append = function (self, entries)
	local first = type(entries) == "table" and entries[1]

	return not self._damaged and not (first and not first.type and first.invalid_list)
end

RuleStore.add_condition = function (self, rule_id, condition_type, live_context)
	local rule = self:get(rule_id)

	if not rule or not self:can_append(rule.conditions) then
		return nil
	end

	local condition = self._rule_conditions.create_default(condition_type, live_context)

	if not condition then
		return nil
	end

	rule.conditions[#rule.conditions + 1] = condition

	if self:_save() then
		return condition, #rule.conditions
	end

	rule.conditions[#rule.conditions] = nil

	return nil
end

RuleStore.replace_condition = function (self, rule_id, index, new_condition)
	local rule = self:get(rule_id)
	local current = rule and rule.conditions[index]

	if not current or type(new_condition) ~= "table" then
		return false
	end

	local candidate = table.clone(new_condition)
	local valid, err = self._rule_conditions.validate(candidate)

	if not valid then
		mod:error("%s", tostring(err))

		return false
	end

	rule.conditions[index] = candidate

	if self:_save() then
		return true
	end

	rule.conditions[index] = current

	return false
end

RuleStore.update_condition = function (self, rule_id, index, patch)
	local rule = self:get(rule_id)
	local current = rule and rule.conditions[index]

	if not current or type(patch) ~= "table" then
		return false
	end

	local candidate = table.clone(current)

	for key, value in pairs(patch) do
		candidate[key] = type(value) == "table" and table.clone(value) or value
	end

	return self:replace_condition(rule_id, index, candidate)
end

RuleStore.remove_condition = function (self, rule_id, index)
	local rule = self:get(rule_id)
	local removed = rule and rule.conditions[index]

	if not removed then
		return false
	end

	table.remove(rule.conditions, index)

	if self:_save() then
		return true
	end

	table.insert(rule.conditions, index, removed)

	return false
end

RuleStore.add_action = function (self, rule_id, action_type)
	local rule = self:get(rule_id)

	if not rule or not self:can_append(rule.actions) then
		return nil
	end

	local action = self._rule_actions.create_default(action_type)

	if not action then
		return nil
	end

	rule.actions[#rule.actions + 1] = action

	if self:_save() then
		return action, #rule.actions
	end

	rule.actions[#rule.actions] = nil

	return nil
end

RuleStore.replace_action = function (self, rule_id, index, new_action)
	local rule = self:get(rule_id)
	local current = rule and rule.actions[index]

	if not current or type(new_action) ~= "table" then
		return false
	end

	local candidate = table.clone(new_action)
	local valid, err = self._rule_actions.validate(candidate)

	if not valid then
		mod:error("%s", tostring(err))

		return false
	end

	rule.actions[index] = candidate

	if self:_save() then
		return true
	end

	rule.actions[index] = current

	return false
end

RuleStore.update_action = function (self, rule_id, index, patch)
	local rule = self:get(rule_id)
	local current = rule and rule.actions[index]

	if not current or type(patch) ~= "table" then
		return false
	end

	local candidate = table.clone(current)

	for key, value in pairs(patch) do
		candidate[key] = type(value) == "table" and table.clone(value) or value
	end

	return self:replace_action(rule_id, index, candidate)
end

RuleStore.remove_action = function (self, rule_id, index)
	local rule = self:get(rule_id)
	local removed = rule and rule.actions[index]

	if not removed then
		return false
	end

	table.remove(rule.actions, index)

	if self:_save() then
		return true
	end

	table.insert(rule.actions, index, removed)

	return false
end

return RuleStore
