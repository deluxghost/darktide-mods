local mod = get_mod("CrosshairGenius")
local Text = require("scripts/utilities/ui/text")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")

local EntryBuilders = {}

local function option_display_name(options, value, fallback)
	if type(options) == "table" then
		for i = 1, #options do
			if options[i].id == value then
				return options[i].display_name or options[i].name or value
			end
		end
	end

	return fallback or tostring(value or "")
end

local function filter_valid_ids(ids, valid_options)
	if type(ids) ~= "table" or #ids == 0 then
		return {}
	end

	local valid_set = {}

	for i = 1, #valid_options do
		valid_set[valid_options[i].id] = true
	end

	local filtered = {}

	for i = 1, #ids do
		if valid_set[ids[i]] then
			filtered[#filtered + 1] = ids[i]
		end
	end

	return filtered
end

local function format_color_label_and_values(color)
	color = color or { 255, 255, 255, 255 }

	local a = math.clamp(math.floor((color[1] or 255) + 0.5), 0, 255)
	local r = math.clamp(math.floor((color[2] or 255) + 0.5), 0, 255)
	local g = math.clamp(math.floor((color[3] or 255) + 0.5), 0, 255)
	local b = math.clamp(math.floor((color[4] or 255) + 0.5), 0, 255)

	if a < 255 then
		return "RGBA", string.format("%d, %d, %d, %d", r, g, b, a)
	end

	return "RGB", string.format("%d, %d, %d", r, g, b)
end

local function make_single_slot(view, options, value, on_change)
	return {
		text = option_display_name(options, value),
		on_open = function (grid_el, widget, spec)
			view:_open_slot_dropdown(grid_el, widget, spec, {
				options = options,
				value = value,
				on_change = on_change,
			})
		end,
	}
end

local function make_multi_slot(view, options, values, empty_text, on_change, extra)
	local label, is_any = ModalHelpers.format_multi_label(values, options, empty_text)

	return {
		text = extra and extra.label_override or label,
		is_any = is_any,
		is_error = extra and extra.is_error == true or false,
		on_open = function (grid_el, widget, spec)
			view:_open_slot_dropdown(grid_el, widget, spec, {
				multi = true,
				empty_text = empty_text,
				options = extra and extra.dropdown_options or options,
				values = values or {},
				on_change = on_change,
			})
		end,
	}
end

local function any_field_label(field_key)
	return mod:localize(field_key) .. ": " .. mod:localize("crosshair_genius_multi_any")
end

local function make_condition_multi_slot(view, rule_id, index, options, values, field_name, empty_text)
	return make_multi_slot(
		view,
		options,
		values,
		empty_text,
		function (vals)
			mod.rule_store:update_condition(rule_id, index, {
				[field_name] = vals,
			})
			view:_mark_conditions_dirty()
		end
	)
end

local function build_equipment_slots(view, slots, rule_id, index, cond)
	local rc = mod.rule_conditions

	slots[2] = make_single_slot(
		view,
		rc.equipment_categories(),
		cond.category,
		function (new_cat)
			mod.rule_store:update_condition(rule_id, index, {
				category = new_cat,
				families = {},
				marks = {},
				subitems = {},
			})
			view:_mark_conditions_dirty()
		end
	)

	if cond.category == "melee" or cond.category == "ranged" then
		local fam_opts = mod.game_catalog.weapon_families(cond.category)

		slots[3] = make_multi_slot(
			view,
			fam_opts,
			cond.families,
			any_field_label("crosshair_genius_field_family"),
			function (vals)
				local next_marks = {}

				if #vals > 0 then
					local latest_rule = mod.rule_store:get(rule_id)
					local latest_cond = latest_rule and latest_rule.conditions[index]
					local cur_marks = latest_cond and latest_cond.marks or cond.marks
					local valid_marks = mod.game_catalog.weapon_marks(cond.category, vals)

					next_marks = filter_valid_ids(cur_marks, valid_marks)
				end

				mod.rule_store:update_condition(rule_id, index, {
					families = vals,
					marks = next_marks,
				})
				view:_mark_conditions_dirty()
			end
		)

		if type(cond.families) == "table" and #cond.families > 0 then
			slots[4] = make_condition_multi_slot(
				view,
				rule_id,
				index,
				mod.game_catalog.weapon_marks(cond.category, cond.families),
				cond.marks,
				"marks",
				any_field_label("crosshair_genius_field_mark")
			)
		end
	elseif cond.category == "throwable" or cond.category == "special_blitz" then
		slots[3] = make_condition_multi_slot(
			view,
			rule_id,
			index,
			mod.game_catalog.equipment_subitems(cond.category),
			cond.subitems,
			"subitems",
			any_field_label("crosshair_genius_field_item")
		)
	end
end

local function build_target_slots(view, slots, rule_id, index, cond)
	local rc = mod.rule_conditions

	slots[2] = make_single_slot(
		view,
		rc.target_categories(),
		cond.category,
		function (new_cat)
			mod.rule_store:update_condition(rule_id, index, {
				category = new_cat,
				enemy_types = {},
				enemies = {},
				contents = {},
			})
			view:_mark_conditions_dirty()
		end
	)

	if cond.category == "enemy" then
		slots[3] = make_multi_slot(
			view,
			rc.enemy_type_options(),
			cond.enemy_types,
			any_field_label("crosshair_genius_field_enemy_type"),
			function (vals)
				local next_enemies = {}

				if #vals > 0 then
					local latest_rule = mod.rule_store:get(rule_id)
					local latest_cond = latest_rule and latest_rule.conditions[index]
					local cur_enemies = latest_cond and latest_cond.enemies or cond.enemies
					local valid_enemies = mod.game_catalog.enemies_for_types(vals)

					next_enemies = filter_valid_ids(cur_enemies, valid_enemies)
				end

				mod.rule_store:update_condition(rule_id, index, {
					enemy_types = vals,
					enemies = next_enemies,
				})
				view:_mark_conditions_dirty()
			end
		)

		if type(cond.enemy_types) == "table" and #cond.enemy_types > 0 then
			slots[4] = make_condition_multi_slot(
				view,
				rule_id,
				index,
				mod.game_catalog.enemies_for_types(cond.enemy_types),
				cond.enemies,
				"enemies",
				any_field_label("crosshair_genius_field_enemy")
			)
		end
	elseif cond.category == "explosive" then
		slots[3] = make_condition_multi_slot(
			view,
			rule_id,
			index,
			rc.explosive_content_options(),
			cond.contents,
			"contents",
			any_field_label("crosshair_genius_field_explosive_content")
		)
	end
end

local MULTI_VALUE_CONDITIONS = {
	action = {
		options = function (rc)
			return rc.action_options()
		end,
		field_key = "crosshair_genius_field_action",
	},
	vanilla_crosshair = {
		options = function (rc)
			return rc.vanilla_crosshair_options()
		end,
	},
	aim_part = {
		options = function (rc)
			return rc.aim_part_options()
		end,
		field_key = "crosshair_genius_field_part",
	},
	hit = {
		options = function (rc)
			return rc.hit_type_options()
		end,
		field_key = "crosshair_genius_cond_hit",
	},
	archetype = {
		options = function (rc)
			return rc.archetype_options()
		end,
		field_key = "crosshair_genius_field_archetype",
	},
}

EntryBuilders.build_condition_entry = function (self, rule, index, cond, editable)
	local rc = mod.rule_conditions
	local rule_id = rule.id
	local slots = {}
	local numeric_pct

	slots[1] = {
		text = cond.type and rc.display_name(cond.type) or rc.format_summary(cond),
		is_error = not cond.type,
		on_open = function (grid_el, widget, spec)
			self:_open_slot_dropdown(grid_el, widget, spec, {
				options = rc.type_options(),
				value = cond.type,
				on_change = function (new_type)
					if new_type ~= cond.type then
						local snapshot = mod.game_catalog.current_player_snapshot()
						local replacement = rc.create_default(new_type, snapshot)

						if replacement then
							mod.rule_store:replace_condition(rule_id, index, replacement)
							self:_mark_conditions_dirty()
						end
					end
				end,
			})
		end,
	}

	local multi_spec = MULTI_VALUE_CONDITIONS[cond.type]
	local cond_def = rc.get(cond.type)

	if cond.type == "equipment" then
		build_equipment_slots(self, slots, rule_id, index, cond)
	elseif cond.type == "target" then
		build_target_slots(self, slots, rule_id, index, cond)
	elseif cond.type == "equipment_capability" then
		slots[2] = make_single_slot(
			self,
			rc.capability_modes(),
			cond.mode,
			function (v)
				mod.rule_store:update_condition(rule_id, index, { mode = v })
				self:_mark_conditions_dirty()
			end
		)
		slots[3] = make_single_slot(
			self,
			rc.capability_options(),
			cond.capability,
			function (v)
				mod.rule_store:update_condition(rule_id, index, { capability = v })
				self:_mark_conditions_dirty()
			end
		)
	elseif cond.type == "weapon_special" then
		slots[2] = make_single_slot(
			self,
			rc.special_state_options(),
			cond.value,
			function (v)
				mod.rule_store:update_condition(rule_id, index, { value = v })
				self:_mark_conditions_dirty()
			end
		)
	elseif multi_spec then
		local empty_text = multi_spec.field_key and any_field_label(multi_spec.field_key) or mod:localize("crosshair_genius_multi_any")

		slots[2] = make_condition_multi_slot(self, rule_id, index, multi_spec.options(rc), cond.values, "values", empty_text)
	elseif cond_def and cond_def.is_numeric_pct then
		slots[2] = make_single_slot(
			self,
			rc.compare_op_options(),
			cond.op,
			function (v)
				mod.rule_store:update_condition(rule_id, index, { op = v })
				self:_mark_conditions_dirty()
			end
		)
		numeric_pct = {
			value = cond.value or 0,
			on_commit = function (val)
				mod.rule_store:update_condition(rule_id, index, { value = val })
				self:_mark_conditions_dirty()
			end,
		}
	end

	return {
		widget_type = "condition",
		editable = editable,
		slots = slots,
		numeric_pct = numeric_pct,
		on_delete = editable and function ()
			local summary = rc.format_summary(cond)

			ModalHelpers.dismiss_popup(self._delete_popup_id)
			self._delete_popup_id = ModalHelpers.show_delete_confirm_popup(
				mod:localize("crosshair_genius_confirm_delete_condition_title"),
				mod:localize("crosshair_genius_confirm_delete_condition_desc", summary),
				function ()
					if self._destroyed then
						return
					end

					mod.rule_store:remove_condition(rule_id, index)
					self:_mark_conditions_dirty()
				end,
				function (popup_id)
					self._delete_popup_id = popup_id
				end
			)
		end,
	}
end

EntryBuilders.build_action_entry = function (self, rule, index, act, editable)
	local ra = mod.rule_actions
	local rule_id = rule.id
	local act_defs = ra.list()
	local act_type_opts = {}

	for i = 1, #act_defs do
		act_type_opts[i] = {
			id = act_defs[i].id,
			display_name = ra.display_name(act_defs[i].id),
		}
	end

	local slots = {}

	slots[1] = {
		text = act.type and ra.display_name(act.type) or ra.format_summary(act, mod.crosshair_catalog),
		is_error = not act.type,
		on_open = function (grid_el, widget, spec)
			self:_open_slot_dropdown(grid_el, widget, spec, {
				options = act_type_opts,
				value = act.type,
				on_change = function (new_type)
					if new_type ~= act.type then
						local replacement = ra.create_default(new_type)

						if replacement then
							mod.rule_store:replace_action(rule_id, index, replacement)
							self:_mark_actions_dirty()
						end
					end
				end,
			})
		end,
	}

	local crosshair_btn
	local color_btn
	local has_override_arrow = false

	if act.type == "set_crosshair" then
		local doc, err_kind = ra.resolve_crosshair_status(mod.crosshair_catalog, act.crosshair)
		local name = doc and doc:display_name() or (act.crosshair and act.crosshair.id) or ""
		local text = name

		if err_kind then
			local err_label = ra.error_label(err_kind)

			text = string.format(
				"%s  %s",
				name,
				Text.apply_color_to_text("[" .. tostring(err_label) .. "]", ModalHelpers.INVALID_TEXT_HOVER_COLOR)
			)
		end

		crosshair_btn = {
			text = text,
			is_error = err_kind ~= nil,
			on_click = function ()
				self:_open_crosshair_picker(act.crosshair, function (ref)
					mod.rule_store:update_action(rule_id, index, {
						crosshair = ref,
					})
					self:_mark_actions_dirty()
				end)
			end,
		}
	elseif act.type == "set_color" then
		slots[2] = make_single_slot(
			self,
			ra.category_options(),
			act.category,
			function (v)
				mod.rule_store:update_action(rule_id, index, { category = v })
				self:_mark_actions_dirty()
			end
		)

		local comp_opts = ra.component_options()
		local comp_empty = mod:localize("crosshair_genius_field_component_types") .. ": " .. mod:localize("crosshair_genius_multi_all")
		local comp_err, invalid_keys = ra.resolve_components_status(act.components)
		local comp_label = ModalHelpers.format_multi_label(act.components, comp_opts, comp_empty)
		local dropdown_opts = comp_opts

		if comp_err then
			local err_label = ra.error_label(comp_err)

			comp_label = string.format(
				"%s  %s",
				comp_label,
				Text.apply_color_to_text("[" .. tostring(err_label) .. "]", ModalHelpers.INVALID_TEXT_HOVER_COLOR)
			)

			dropdown_opts = table.clone(comp_opts)

			for m = 1, #(invalid_keys or {}) do
				local key = invalid_keys[m]

				dropdown_opts[#dropdown_opts + 1] = {
					id = key,
					display_name = string.format("%s [%s]", tostring(key), tostring(err_label)),
					is_error = true,
				}
			end
		end

		slots[3] = make_multi_slot(
			self,
			comp_opts,
			act.components,
			comp_empty,
			function (vals)
				mod.rule_store:update_action(rule_id, index, {
					components = vals,
				})
				self:_mark_actions_dirty()
			end,
			{
				label_override = comp_label,
				is_error = comp_err ~= nil,
				dropdown_options = dropdown_opts,
			}
		)

		local color_label, color_values = format_color_label_and_values(act.color)

		color_btn = {
			color = act.color,
			label = color_label,
			text = color_values,
			on_click = function ()
				self:_open_color_picker(
					ra.display_name("set_color"),
					act.color,
					function (color)
						local ok = mod.rule_store:update_action(rule_id, index, {
							color = color,
						})

						if ok then
							self:_mark_actions_dirty()
						end

						return ok
					end
				)
			end,
		}
	elseif act.type == "set_metric_color" then
		slots[2] = make_single_slot(
			self,
			ra.metric_color_options(),
			act.metric,
			function (v)
				mod.rule_store:update_action(rule_id, index, { metric = v })
				self:_mark_actions_dirty()
			end
		)

		local color_label, color_values = format_color_label_and_values(act.color)

		color_btn = {
			x = 426,
			color = act.color,
			label = color_label,
			text = color_values,
			on_click = function ()
				self:_open_color_picker(
					ra.display_name("set_metric_color"),
					act.color,
					function (color)
						local ok = mod.rule_store:update_action(rule_id, index, {
							color = color,
						})

						if ok then
							self:_mark_actions_dirty()
						end

						return ok
					end
				)
			end,
		}
	elseif act.type == "show" or act.type == "hide" then
		slots[2] = make_single_slot(
			self,
			ra.category_options(),
			act.category,
			function (v)
				mod.rule_store:update_action(rule_id, index, { category = v })
				self:_mark_actions_dirty()
			end
		)
	elseif act.type == "override_metric" then
		has_override_arrow = true
		slots[2] = make_single_slot(
			self,
			ra.metric_options(),
			act.metric,
			function (v)
				mod.rule_store:update_action(rule_id, index, { metric = v })
				self:_mark_actions_dirty()
			end
		)

		local override_opts = ra.metric_override_source_options()
		local display_as_name = option_display_name(override_opts, act.display_as)

		slots[4] = {
			text = mod:localize("crosshair_genius_metric_display_as", display_as_name),
			on_open = function (grid_el, widget, spec)
				self:_open_slot_dropdown(grid_el, widget, spec, {
					options = override_opts,
					value = act.display_as,
					on_change = function (v)
						mod.rule_store:update_action(rule_id, index, { display_as = v })
						self:_mark_actions_dirty()
					end,
				})
			end,
		}
	end

	return {
		widget_type = "action",
		editable = editable,
		slots = slots,
		has_override_arrow = has_override_arrow,
		crosshair_btn = crosshair_btn,
		color_btn = color_btn,
		on_delete = editable and function ()
			local summary = ra.format_summary(act, mod.crosshair_catalog)

			ModalHelpers.dismiss_popup(self._delete_popup_id)
			self._delete_popup_id = ModalHelpers.show_delete_confirm_popup(
				mod:localize("crosshair_genius_confirm_delete_action_title"),
				mod:localize("crosshair_genius_confirm_delete_action_desc", summary),
				function ()
					if self._destroyed then
						return
					end

					mod.rule_store:remove_action(rule_id, index)
					self:_mark_actions_dirty()
				end,
				function (popup_id)
					self._delete_popup_id = popup_id
				end
			)
		end,
	}
end

return EntryBuilders
