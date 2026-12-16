local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local Utils = mod.utils

local RuleActions = {}
local INTERNAL_SOURCE = "CrosshairGenius"
local is_string_array = Utils.is_string_array
local valid_color = Utils.valid_color
local format_summary_multi = Utils.format_summary_multi

local function valid_crosshair_reference(value)
	return type(value) == "table" and type(value.source) == "string" and value.source ~= "" and type(value.id) == "string"
		and value.id ~= ""
end

local function category_options()
	local categories = mod.component_categories.list()
	local options = {}

	for i = 1, #categories do
		options[i] = {
			id = categories[i].id,
			display_name = categories[i].display_name,
		}
	end

	return options
end

local function category_display_name(category_id)
	local category = mod.component_categories.get(category_id)

	return category and category.display_name or tostring(category_id or "")
end

local function metric_options()
	return mod.metrics.metric_options()
end

local function metric_color_options()
	return mod.metrics.binding_options()
end

local function metric_override_source_options()
	return mod.metrics.override_source_options()
end

local function component_options()
	local entries = mod.component_registry and mod.component_registry:list() or {}
	local options = {}

	for i = 1, #entries do
		local entry = entries[i]

		options[i] = {
			id = string.format("%s:%s", entry.source, entry.id),
			display_name = entry.definition.display_name,
		}
	end

	return options
end

local function default_crosshair_reference()
	return {
		source = INTERNAL_SOURCE,
		id = "dot",
	}
end

RuleActions.resolve_crosshair_status = function (catalog, reference)
	if not catalog or not valid_crosshair_reference(reference) then
		return nil, "invalid"
	end

	local document

	if reference.source == "user" then
		document = catalog.get_user_any and catalog:get_user_any(reference.id) or catalog:get_user(reference.id)
	else
		document = catalog:get_registered(reference.source, reference.id)
	end

	if not document then
		return nil, "invalid"
	end
	if document:is_damaged() then
		return document, "damaged"
	end
	if not document:is_valid() then
		return document, "invalid"
	end

	return document, nil
end

RuleActions.error_label = function (error_kind)
	if error_kind == "damaged" then
		return mod:localize("crosshair_genius_status_damaged")
	elseif error_kind == "invalid" then
		return mod:localize("crosshair_genius_status_invalid")
	end

	return nil
end

RuleActions.resolve_components_status = function (components)
	if type(components) ~= "table" or #components == 0 then
		return nil, nil
	end

	local registry = mod.component_registry

	if not registry then
		return nil, nil
	end

	local invalid_keys

	for i = 1, #components do
		local key = components[i]
		local source, id

		if type(key) == "string" then
			source, id = string.match(key, "^([^:]+):(.+)$")
		end

		local found = source and id and registry:get(source, id) ~= nil

		if not found then
			invalid_keys = invalid_keys or {}
			invalid_keys[#invalid_keys + 1] = key
		end
	end

	if invalid_keys then
		return "invalid", invalid_keys
	end

	return nil, nil
end

RuleActions.rule_invalid_reason = function (rule, catalog)
	if type(rule) ~= "table" then
		return nil
	end

	if type(rule.conditions) == "table" then
		for i = 1, #rule.conditions do
			local condition = rule.conditions[i]

			if type(condition) ~= "table" or not condition.type then
				return "invalid"
			end
		end
	end

	if type(rule.actions) ~= "table" then
		return nil
	end

	for i = 1, #rule.actions do
		local action = rule.actions[i]

		if type(action) ~= "table" or not action.type then
			return "invalid"
		elseif action.type == "set_crosshair" then
			local _, err = RuleActions.resolve_crosshair_status(catalog, action.crosshair)

			if err then
				return err
			end
		elseif action.type == "set_color" then
			local err = RuleActions.resolve_components_status(action.components)

			if err then
				return err
			end
		end
	end

	return nil
end

local definitions = {
	{
		id = "set_crosshair",
		display_name_key = "crosshair_genius_rule_action_set_crosshair",
		parameters = {
			{
				id = "crosshair",
				type = "crosshair",
				default_value = default_crosshair_reference,
			},
		},
		apply = function (action, decision, _context, catalog)
			local document, err = RuleActions.resolve_crosshair_status(catalog, action.crosshair)

			if document and not err then
				decision:set_document(document)
				decision:set_passthrough(false)
			end
		end,
		format_summary_token = function (action, catalog)
			local document, err = RuleActions.resolve_crosshair_status(catalog, action.crosshair)
			local prefix = mod:localize("crosshair_genius_rule_action_set_crosshair") .. ": "
			local name = document and document:display_name() or (action.crosshair and action.crosshair.id) or ""

			return {
				prefix = prefix,
				value = name,
				is_error = err ~= nil,
				error_kind = err,
			}
		end,
	},
	{
		id = "set_color",
		display_name_key = "crosshair_genius_rule_action_set_color",
		parameters = {
			{
				id = "category",
				type = "option",
				options = category_options,
				default_value = function ()
					return mod.component_categories.crosshair
				end,
			},
			{
				id = "components",
				type = "component_multi",
				optional = true,
				default_value = function ()
					return {}
				end,
			},
			{
				id = "color",
				type = "color",
				default_value = function ()
					return { 255, 255, 96, 96 }
				end,
			},
		},
		apply = function (action, decision)
			decision:set_color(action.category, action.color, action.components)
		end,
		format_summary_token = function (action)
			local prefix = mod:localize("crosshair_genius_rule_action_set_color") .. ": "
			local value = category_display_name(action.category)
			local err = RuleActions.resolve_components_status(action.components)

			if type(action.components) == "table" and #action.components > 0 then
				value = string.format("%s (%s)", value, format_summary_multi(action.components, component_options()))
			end

			local color = action.color or UIHudSettings.color_tint_main_1

			return {
				prefix = prefix,
				value = value,
				is_error = err ~= nil,
				error_kind = err,
				glyph_color = {
					255,
					color[2] or 255,
					color[3] or 255,
					color[4] or 255,
				},
			}
		end,
	},
	{
		id = "set_metric_color",
		display_name_key = "crosshair_genius_rule_action_set_metric_color",
		parameters = {
			{
				id = "metric",
				type = "option",
				options = metric_color_options,
				default_value = "charge",
			},
			{
				id = "color",
				type = "color",
				default_value = function ()
					return { 255, 255, 96, 96 }
				end,
			},
		},
		apply = function (action, decision)
			decision:set_metric_color(action.metric, action.color)
		end,
		format_summary_token = function (action)
			local color = action.color or UIHudSettings.color_tint_main_1

			return {
				prefix = mod:localize("crosshair_genius_rule_action_set_metric_color") .. ": ",
				value = mod.metrics.display_name(action.metric, "crosshair_genius_metric_unbound"),
				glyph_color = {
					255,
					color[2] or 255,
					color[3] or 255,
					color[4] or 255,
				},
			}
		end,
	},
	{
		id = "show",
		display_name_key = "crosshair_genius_rule_action_show",
		parameters = {
			{
				id = "category",
				type = "option",
				options = category_options,
				default_value = function ()
					return mod.component_categories.special_indicator
				end,
			},
		},
		apply = function (action, decision)
			decision:set_visibility(action.category, true)
		end,
		format_summary_token = function (action)
			return {
				prefix = mod:localize("crosshair_genius_rule_action_show") .. ": ",
				value = category_display_name(action.category),
			}
		end,
	},
	{
		id = "hide",
		display_name_key = "crosshair_genius_rule_action_hide",
		parameters = {
			{
				id = "category",
				type = "option",
				options = category_options,
				default_value = function ()
					return mod.component_categories.crosshair
				end,
			},
		},
		apply = function (action, decision)
			decision:set_visibility(action.category, false)
		end,
		format_summary_token = function (action)
			return {
				prefix = mod:localize("crosshair_genius_rule_action_hide") .. ": ",
				value = category_display_name(action.category),
			}
		end,
	},
	{
		id = "override_metric",
		display_name_key = "crosshair_genius_rule_action_override_metric",
		parameters = {
			{
				id = "metric",
				type = "option",
				options = metric_options,
				default_value = "charge",
			},
			{
				id = "display_as",
				type = "option",
				options = metric_override_source_options,
				default_value = "none",
			},
		},
		apply = function (action, decision)
			decision:set_metric_override(action.metric, action.display_as)
		end,
		format_summary_token = function (action)
			local metric_name = mod.metrics.display_name(action.metric)
			local display_as_name = mod.metrics.display_name(action.display_as, "crosshair_genius_metric_override_none")

			return {
				prefix = mod:localize("crosshair_genius_rule_action_override_metric") .. ": ",
				value = string.format("%s -> %s", metric_name, display_as_name),
			}
		end,
	},
}

local definitions_by_id = {}

for i = 1, #definitions do
	definitions_by_id[definitions[i].id] = definitions[i]
end

local function resolve_default(parameter)
	local value = type(parameter.default_value) == "function" and parameter.default_value() or parameter.default_value

	return type(value) == "table" and table.clone(value) or value
end

RuleActions.list = function ()
	return definitions
end

RuleActions.get = function (action_type)
	return definitions_by_id[action_type]
end

RuleActions.display_name = function (action_type)
	local definition = definitions_by_id[action_type]

	return definition and mod:localize(definition.display_name_key) or tostring(action_type or "")
end

RuleActions.category_options = category_options
RuleActions.metric_options = metric_options
RuleActions.metric_color_options = metric_color_options
RuleActions.metric_override_source_options = metric_override_source_options
RuleActions.component_options = component_options

RuleActions.parameter_options = function (parameter)
	if type(parameter.options) == "function" then
		return parameter.options()
	end

	return parameter.options or {}
end

RuleActions.create_default = function (action_type)
	local definition = definitions_by_id[action_type]

	if not definition then
		return nil
	end

	local action = {
		type = action_type,
	}

	for i = 1, #definition.parameters do
		local parameter = definition.parameters[i]

		action[parameter.id] = resolve_default(parameter)
	end

	return action
end

RuleActions.validate = function (action)
	if type(action) ~= "table" then
		return false, "Action must be a table."
	end

	local definition = definitions_by_id[action.type]

	if not definition then
		return false, string.format("Unknown action type `%s`.", tostring(action.type))
	end

	for i = 1, #definition.parameters do
		local parameter = definition.parameters[i]
		local value = action[parameter.id]

		if parameter.type == "crosshair" then
			if not valid_crosshair_reference(value) then
				return false, string.format("Action `%s` parameter `%s` must be a crosshair reference.", action.type, parameter.id)
			end
		elseif parameter.type == "color" then
			if not valid_color(value) then
				return false, string.format("Action `%s` parameter `%s` must be an ARGB color.", action.type, parameter.id)
			end
		elseif parameter.type == "component_multi" then
			if value ~= nil and not is_string_array(value) then
				return false, string.format("Action `%s` parameter `%s` must be a component key array.", action.type, parameter.id)
			end
		elseif parameter.type == "option" then
			local options = RuleActions.parameter_options(parameter)
			local matched = false

			if type(value) == "string" then
				for j = 1, #options do
					if options[j].id == value then
						matched = true

						break
					end
				end
			end
			if not matched then
				return false, string.format(
					"Action `%s` parameter `%s` has invalid option `%s`.",
					action.type,
					parameter.id,
					tostring(value)
				)
			end
		end
	end

	return true
end

RuleActions.apply = function (action, decision, context, catalog)
	local definition = definitions_by_id[action.type]

	if not definition then
		return
	end

	definition.apply(action, decision, context, catalog)
end

RuleActions.format_summary_token = function (action, catalog)
	local act_type = type(action) == "table" and type(action.type) == "string" and action.type ~= "" and action.type or nil
	local definition = act_type and definitions_by_id[act_type]

	if not definition then
		return {
			prefix = "",
			value = act_type or mod:localize("crosshair_genius_status_invalid"),
			is_error = true,
		}
	end

	return definition.format_summary_token(action, catalog)
end

RuleActions.format_summary = function (action, catalog)
	local token = RuleActions.format_summary_token(action, catalog)

	return (token.prefix or "") .. (token.value or "")
end

return RuleActions
