local mod = get_mod("CrosshairGenius")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local ViewElementInputLegend = require("scripts/ui/view_elements/view_element_input_legend/view_element_input_legend")
local CleanViewGrid = mod.load_module("views/elements/clean_view_grid")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local NativeDropdown = mod.load_module("views/elements/native_dropdown")
local ViewElementColorPicker = mod.load_module("views/elements/color_picker/color_picker")
local ViewElementCrosshairPicker = mod.load_module("views/elements/crosshair_picker")
local Filter = mod.load_module("views/crosshair_genius_rules_view/rule_filter")
local FilterMenu = mod.load_module("views/crosshair_genius_rules_view/rule_filter_menu")
local definitions = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_definitions")
local EntryBuilders = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_entry_builders")
local attach_list_methods = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_list")
local attach_navigation_methods = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_navigation")

local CrosshairGeniusRulesView = class("CrosshairGeniusRulesView", "BaseView")

CrosshairGeniusRulesView.init = function (self, settings, context)
	CrosshairGeniusRulesView.super.init(self, definitions, settings, context)
	self._ui_renderer.render_pass_flag = "render_pass"
	self._ui_renderer.base_render_pass = "to_screen"
	self._pass_draw = false
end

CrosshairGeniusRulesView.ui_renderer = function (self)
	return self._ui_renderer
end

CrosshairGeniusRulesView.has_active_overlay = function (self)
	return self._filter_menu ~= nil or self._dropdown_menu ~= nil or self._crosshair_picker ~= nil or self._color_picker ~= nil
end

CrosshairGeniusRulesView.is_editing_text = function (self)
	local cond_widgets = self._conditions_grid and self._conditions_grid:widgets()

	if cond_widgets then
		for i = 1, #cond_widgets do
			local c = cond_widgets[i].content

			if c and c.is_writing then
				return true
			end
		end
	end

	return false
end

CrosshairGeniusRulesView._reset_dirty = function (self)
	self._dirty = {
		actions = false,
		conditions = false,
		header = false,
		list_rebuild = false,
		list_sync = false,
		list_layout = false,
		reset_detail_scroll = false,
	}
end

CrosshairGeniusRulesView._mark_dirty = function (self, flags)
	local d = self._dirty

	if not d then
		return
	end

	for key, val in pairs(flags) do
		if val then
			d[key] = true
		end
	end
end

CrosshairGeniusRulesView._mark_conditions_dirty = function (self)
	self:_mark_dirty({
		conditions = true,
		list_sync = true,
	})
end

CrosshairGeniusRulesView._mark_actions_dirty = function (self)
	self:_mark_dirty({
		actions = true,
		list_sync = true,
	})
end

CrosshairGeniusRulesView._mark_selection_dirty = function (self)
	self:_reset_right_nav_memory()
	self:_mark_dirty({
		actions = true,
		conditions = true,
		header = true,
		reset_detail_scroll = true,
	})
end

CrosshairGeniusRulesView.on_enter = function (self)
	CrosshairGeniusRulesView.super.on_enter(self)

	self._show_builtin_rules = false
	self._filters = {}
	self._catalog_generation = mod.crosshair_catalog:generation()
	self:_reset_dirty()
	self:_init_gamepad_navigation()
	self._drag_state = {
		active = false,
		pending = false,
		rule_id = nil,
		start_y = 0,
		target_index = 1,
	}

	self:_setup_input_legend()
	self:_setup_controls()
	self:_setup_grids()

	local rules = mod.rule_store:rules()

	self._selected_rule_id = rules[1] and rules[1].id or nil
	self:_refresh_all()

	if mod.rule_store:is_damaged() then
		mod:error("%s", mod:localize("crosshair_genius_rules_damaged"))
	end
end

CrosshairGeniusRulesView.on_exit = function (self)
	self._destroyed = true
	FilterMenu.close(self)
	ModalHelpers.dismiss_popup(self._delete_popup_id)
	self._delete_popup_id = nil
	self:_cancel_drag()
	CrosshairGeniusRulesView.super.on_exit(self)
end

CrosshairGeniusRulesView._on_navigation_input_changed = function (self)
	CrosshairGeniusRulesView.super._on_navigation_input_changed(self)
	self:_sync_header_buttons()
	self:_sync_right_gamepad_focus(false)
	self:_mark_dirty({ list_layout = true })
end

CrosshairGeniusRulesView._setup_input_legend = function (self)
	self._input_legend_element = self:_add_element(ViewElementInputLegend, "crosshair_genius_rules_input_legend", 100)

	for i = 1, #definitions.legend_inputs do
		local entry = definitions.legend_inputs[i]
		local pressed_callback = entry.on_pressed_callback and callback(self, entry.on_pressed_callback)

		self._input_legend_element:add_entry(
			entry.display_name,
			entry.input_action,
			entry.visibility_function,
			pressed_callback,
			entry.alignment
		)
	end
end

CrosshairGeniusRulesView._setup_controls = function (self)
	local w = self._widgets_by_name

	w.filter_button.content.hotspot.pressed_callback = callback(self, "_open_filter")
	w.add_rule_button.content.hotspot.pressed_callback = callback(self, "_on_create_rule_pressed")
	w.add_condition_button.content.hotspot.pressed_callback = callback(self, "_on_add_condition_pressed")
	w.add_action_button.content.hotspot.pressed_callback = callback(self, "_on_add_action_pressed")
end

CrosshairGeniusRulesView._setup_grids = function (self)
	self._rule_list_grid = self:_add_element(
		CleanViewGrid,
		"crosshair_genius_rules_list_grid",
		86,
		definitions.rule_list_grid_settings,
		"rule_list_grid_pivot"
	)
	self._rule_list_grid:set_visibility(true)

	self._conditions_grid = self:_add_element(
		CleanViewGrid,
		"crosshair_genius_rules_conditions_grid",
		86,
		definitions.conditions_grid_settings,
		"conditions_grid_pivot"
	)
	self._conditions_grid:set_visibility(true)

	self._actions_grid = self:_add_element(
		CleanViewGrid,
		"crosshair_genius_rules_actions_grid",
		86,
		definitions.actions_grid_settings,
		"actions_grid_pivot"
	)
	self._actions_grid:set_visibility(true)
end

CrosshairGeniusRulesView._set_grids_input_disabled = function (self, disabled)
	if self._rule_list_grid then
		self._rule_list_grid:disable_input(disabled)
		self._rule_list_grid:set_handle_grid_navigation(false)
	end
	if self._conditions_grid then
		self._conditions_grid:disable_input(disabled)
		self._conditions_grid:set_handle_grid_navigation(false)
	end
	if self._actions_grid then
		self._actions_grid:disable_input(disabled)
		self._actions_grid:set_handle_grid_navigation(false)
	end

	local w = self._widgets_by_name

	if w then
		w.filter_button.content.hotspot.disabled = disabled
		if disabled then
			if w.add_rule_button then
				w.add_rule_button.content.hotspot.disabled = true
			end
			if w.add_condition_button then
				w.add_condition_button.content.hotspot.disabled = true
			end
			if w.add_action_button then
				w.add_action_button.content.hotspot.disabled = true
			end
		else
			self:_sync_header_buttons()
		end
	end

	self:_sync_right_gamepad_focus(false)
end

CrosshairGeniusRulesView._get_rule_by_id = function (self, rule_id)
	if not rule_id then
		return nil, nil
	end

	local user_rule, user_index = mod.rule_store:get(rule_id)

	if user_rule then
		return user_rule, user_index
	end

	local builtins = mod.builtin_rules or {}

	for i = 1, #builtins do
		if builtins[i].id == rule_id then
			return builtins[i], nil
		end
	end

	return nil, nil
end

CrosshairGeniusRulesView._selected_rule = function (self)
	return self:_get_rule_by_id(self._selected_rule_id)
end

CrosshairGeniusRulesView.can_toggle_selected_rule = function (self, expected_enabled)
	if self:has_active_overlay() then
		return false
	end

	local rule = self:_selected_rule()

	return rule ~= nil and not rule.builtin and (rule.enabled == true) == expected_enabled
end

CrosshairGeniusRulesView.can_move_selected_rule = function (self, delta)
	if next(self._filters) or self:has_active_overlay() then
		return false
	end

	local rule, index = self:_selected_rule()

	if not rule or rule.builtin or not index then
		return false
	end

	local target = index + delta

	return target >= 1 and target <= #mod.rule_store:rules()
end

CrosshairGeniusRulesView.can_delete_selected_rule = function (self)
	if self:has_active_overlay() then
		return false
	end

	local rule = self:_selected_rule()

	return rule ~= nil and not rule.builtin
end

CrosshairGeniusRulesView._sync_header_buttons = function (self)
	local w = self._widgets_by_name
	local rule = self:_selected_rule()
	local editable = rule ~= nil and not rule.builtin

	if w.add_rule_button then
		w.add_rule_button.content.hotspot.disabled = mod.rule_store:is_damaged()
	end

	w.add_condition_button.content.hotspot.disabled = not editable or not mod.rule_store:can_append(rule.conditions)
	w.add_action_button.content.hotspot.disabled = not editable or not mod.rule_store:can_append(rule.actions)
end

CrosshairGeniusRulesView._open_slot_dropdown = function (self, grid_element, widget, slot_spec, config)
	if self._crosshair_picker or self._color_picker then
		return
	end
	if self._dropdown_menu then
		self:close_dropdown_menu()
	end

	local layout = definitions.layout
	local pivot_pos = grid_element:scenegraph_world_position("grid_content_pivot")
	local widget_offset = widget.offset or { 0, 0, 0 }
	local x = pivot_pos[1] + widget_offset[1] + slot_spec.x
	local y = pivot_pos[2] + widget_offset[2] + layout.row_y

	self:_set_grids_input_disabled(true)
	ModalHelpers.set_view_can_exit(self, false, false)

	self._dropdown_menu = self:_add_element(
		NativeDropdown.OverlayClass,
		"crosshair_genius_rules_dropdown",
		ModalHelpers.OVERLAY_LAYER_DROPDOWN,
		{
			x = x,
			y = y,
			width = slot_spec.w,
			trigger_height = layout.ctrl_height,
			multi = config.multi == true,
			empty_text = config.empty_text,
			options = config.options or {},
			value = config.value,
			values = config.values,
			on_change = config.on_change,
			on_close = callback(self, "close_dropdown_menu"),
		}
	)
end

CrosshairGeniusRulesView.close_dropdown_menu = function (self)
	if not self._dropdown_menu then
		return
	end

	self:_remove_element("crosshair_genius_rules_dropdown")
	self._dropdown_menu = nil
	self._pending_restore_input = true
	self:set_can_exit(true, true)
end

CrosshairGeniusRulesView._build_condition_entry = EntryBuilders.build_condition_entry
CrosshairGeniusRulesView._build_action_entry = EntryBuilders.build_action_entry

CrosshairGeniusRulesView._present_conditions_grid = function (self, preserve_scroll)
	local scroll_progress = preserve_scroll ~= false and self._conditions_grid:scrollbar_progress() or nil
	local rule = self:_selected_rule()
	local editable = rule ~= nil and not rule.builtin
	local cond_layout = {}

	if not rule then
		cond_layout[1] = {
			widget_type = "hint",
			text = mod:localize("crosshair_genius_rule_no_selection"),
		}
	elseif #rule.conditions == 0 then
		cond_layout[1] = {
			widget_type = "hint",
			text = mod:localize("crosshair_genius_rule_always"),
		}
	else
		for i = 1, #rule.conditions do
			cond_layout[#cond_layout + 1] = self:_build_condition_entry(rule, i, rule.conditions[i], editable)
		end
	end

	self._conditions_grid:present_grid_layout(
		cond_layout,
		definitions.conditions_blueprints,
		nil,
		nil,
		nil,
		nil,
		function ()
			self._conditions_grid:set_handle_grid_navigation(false)

			if scroll_progress then
				self._conditions_grid:set_scrollbar_progress(scroll_progress, true)
			end

			local should_scroll = false

			if self._pending_focus_after_conditions == "last" then
				self._pending_focus_after_conditions = nil

				if not self._using_cursor_navigation then
					local widgets = self._conditions_grid:widgets() or {}

					self._nav_region = "conditions"
					self._nav_right_row = math.max(1, #widgets)
					self._nav_right_control = 1
					should_scroll = true
				end
			end

			self:_sync_right_gamepad_focus(should_scroll)
		end
	)
end

CrosshairGeniusRulesView._present_actions_grid = function (self, preserve_scroll)
	local scroll_progress = preserve_scroll ~= false and self._actions_grid:scrollbar_progress() or nil
	local rule = self:_selected_rule()
	local editable = rule ~= nil and not rule.builtin
	local act_layout = {}

	if not rule then
		act_layout[1] = {
			widget_type = "hint",
			text = mod:localize("crosshair_genius_rule_no_selection"),
		}
	elseif #rule.actions == 0 then
		act_layout[1] = {
			widget_type = "hint",
			text = mod:localize("crosshair_genius_rule_no_actions"),
		}
	else
		for i = 1, #rule.actions do
			act_layout[#act_layout + 1] = self:_build_action_entry(rule, i, rule.actions[i], editable)
		end
	end

	self._actions_grid:present_grid_layout(
		act_layout,
		definitions.actions_blueprints,
		nil,
		nil,
		nil,
		nil,
		function ()
			self._actions_grid:set_handle_grid_navigation(false)

			if scroll_progress then
				self._actions_grid:set_scrollbar_progress(scroll_progress, true)
			end

			local should_scroll = false

			if self._pending_focus_after_actions == "last" then
				self._pending_focus_after_actions = nil

				if not self._using_cursor_navigation then
					local widgets = self._actions_grid:widgets() or {}

					self._nav_region = "actions"
					self._nav_right_row = math.max(1, #widgets)
					self._nav_right_control = 1
					should_scroll = true
				end
			end

			self:_sync_right_gamepad_focus(should_scroll)
		end
	)
end

CrosshairGeniusRulesView._refresh_all = function (self)
	self:_present_rule_list()
	self:_sync_header_buttons()
	self:_present_conditions_grid(false)
	self:_present_actions_grid(false)
end

CrosshairGeniusRulesView._flush_dirty = function (self)
	local d = self._dirty

	if not d then
		return
	end

	local list_rebuild = d.list_rebuild
	local list_sync = d.list_sync
	local conditions = d.conditions
	local actions = d.actions
	local header = d.header
	local reset_detail_scroll = d.reset_detail_scroll

	if not (list_rebuild or list_sync or d.list_layout or conditions or actions or header) then
		return
	end

	self:_reset_dirty()

	if list_rebuild or (list_sync and next(self._filters)) then
		local previous = self._selected_rule_id

		self:_present_rule_list(d.reveal_selection)
		if previous ~= self._selected_rule_id then
			self:close_dropdown_menu()
			self._pending_focus_after_conditions = nil
			self._pending_focus_after_actions = nil
			self._nav_region = "rules"
			self:_reset_right_nav_memory()
			header = true
			conditions = true
			actions = true
			reset_detail_scroll = true
		end
	elseif list_sync or d.list_layout then
		self:_sync_rule_list_widgets()
	end

	local preserve_detail_scroll = not reset_detail_scroll

	if header or conditions or actions then
		self:_sync_header_buttons()
	end
	if conditions then
		self:_present_conditions_grid(preserve_detail_scroll)
	end
	if actions then
		self:_present_actions_grid(preserve_detail_scroll)
	end
end

CrosshairGeniusRulesView._open_crosshair_picker = function (self, current_reference, on_selected)
	if self:has_active_overlay() then
		return
	end

	self:_set_grids_input_disabled(true)
	self._crosshair_picker = self:_add_element(
		ViewElementCrosshairPicker,
		"crosshair_genius_rules_crosshair_picker",
		ModalHelpers.OVERLAY_LAYER_PICKER,
		{
			mode = "select",
			current_reference = current_reference,
			on_selected = on_selected,
			on_close = callback(self, "_close_crosshair_picker"),
		}
	)
	ModalHelpers.set_view_can_exit(self, false, false)
end

CrosshairGeniusRulesView._close_crosshair_picker = function (self)
	if not self._crosshair_picker then
		return
	end

	self:_remove_element("crosshair_genius_rules_crosshair_picker")
	self._crosshair_picker = nil
	self._pending_restore_input = true
	self:set_can_exit(true, true)
end

CrosshairGeniusRulesView._open_color_picker = function (self, display_name, color, on_activated)
	if self:has_active_overlay() then
		return
	end

	local entry = {
		display_name = display_name,
		has_alpha = true,
		on_activated = on_activated,
	}

	self:_set_grids_input_disabled(true)
	self._color_picker = self:_add_element(
		ViewElementColorPicker,
		"crosshair_genius_rules_color_picker",
		ModalHelpers.OVERLAY_LAYER_COLOR_PICKER,
		{
			color = color,
			entry = entry,
			on_close = callback(self, "close_color_picker"),
		}
	)
	ModalHelpers.set_view_can_exit(self, false, false)
end

CrosshairGeniusRulesView.close_color_picker = function (self)
	if not self._color_picker then
		return
	end

	self:_remove_element("crosshair_genius_rules_color_picker")
	self._color_picker = nil
	self._pending_restore_input = true
	self:set_can_exit(true, true)
end

CrosshairGeniusRulesView._on_rule_selected = function (self, _widget, entry)
	if entry and entry.rule_id and not self._drag_state.active then
		if entry.rule_id == self._selected_rule_id then
			return
		end

		self._selected_rule_id = entry.rule_id
		self:_mark_selection_dirty()
	end
end

CrosshairGeniusRulesView._on_toggle_builtin_pressed = function (self)
	if self:has_active_overlay() or self:is_editing_text() then
		return
	end

	self._show_builtin_rules = not self._show_builtin_rules

	local prev_selected = self._selected_rule_id

	if not self._show_builtin_rules then
		local rule = self:_selected_rule()

		if rule and rule.builtin then
			local rules = mod.rule_store:rules()

			self._selected_rule_id = rules[1] and rules[1].id or nil
		end
	end

	local selection_changed = self._selected_rule_id ~= prev_selected

	if selection_changed then
		self:_reset_right_nav_memory()
	end

	self:_mark_dirty({
		list_rebuild = true,
		header = selection_changed,
		conditions = selection_changed,
		actions = selection_changed,
		reset_detail_scroll = selection_changed,
	})
end

CrosshairGeniusRulesView.can_create_rule = function (self)
	return not mod.rule_store:is_damaged() and not self:has_active_overlay()
end

CrosshairGeniusRulesView._on_create_rule_pressed = function (self)
	if not self:can_create_rule() then
		return
	end

	local snapshot = mod.game_catalog.current_player_snapshot()
	local default_cond = mod.rule_conditions.create_default("equipment", snapshot)
	local default_act = mod.rule_actions.create_default("set_color")
	local rule = mod.rule_store:create_rule(
		default_cond and { default_cond } or {},
		default_act and { default_act } or {}
	)

	if rule then
		if next(self._filters) and not Filter.matches(rule, self._filters) then
			table.clear(self._filters)
		end
		self._selected_rule_id = rule.id
		self:_reset_right_nav_memory()
		self:_mark_dirty({
			list_rebuild = true,
			reveal_selection = true,
			header = true,
			conditions = true,
			actions = true,
			reset_detail_scroll = true,
		})
	end
end

CrosshairGeniusRulesView._on_toggle_selected_rule = function (self)
	local rule = self:_selected_rule()

	if rule and not rule.builtin and not self:has_active_overlay() then
		mod.rule_store:set_rule_enabled(rule.id, not rule.enabled)
		self:_mark_dirty({
			header = true,
			list_sync = true,
		})
	end
end

CrosshairGeniusRulesView._on_move_selected_up = function (self)
	local rule = self:_selected_rule()

	if self:can_move_selected_rule(-1) and mod.rule_store:move_rule(rule.id, -1) then
		self:_mark_dirty({ list_rebuild = true })
	end
end

CrosshairGeniusRulesView._on_move_selected_down = function (self)
	local rule = self:_selected_rule()

	if self:can_move_selected_rule(1) and mod.rule_store:move_rule(rule.id, 1) then
		self:_mark_dirty({ list_rebuild = true })
	end
end

CrosshairGeniusRulesView._delete_rule_by_id = function (self, rule_id)
	local selection_changed = self._selected_rule_id == rule_id
	local neighbor

	if selection_changed then
		local visible = self._visible_rules
		for i, rule in ipairs(visible) do
			if rule.id == rule_id then
				local adjacent = visible[i + 1] or visible[i - 1]
				neighbor = adjacent and adjacent.id
				break
			end
		end
	end

	if mod.rule_store:delete_rule(rule_id) then
		if selection_changed then
			self._selected_rule_id = neighbor
			self:_reset_right_nav_memory()
		end

		self:_mark_dirty({
			list_rebuild = true,
			header = selection_changed,
			conditions = selection_changed,
			actions = selection_changed,
			reset_detail_scroll = selection_changed,
		})
	end
end

CrosshairGeniusRulesView._confirm_delete_rule_by_id = function (self, rule_id)
	local _, idx = mod.rule_store:get(rule_id)

	if not idx then
		return
	end

	ModalHelpers.dismiss_popup(self._delete_popup_id)
	self._delete_popup_id = ModalHelpers.show_delete_confirm_popup(
		mod:localize("crosshair_genius_confirm_delete_rule_title"),
		mod:localize("crosshair_genius_confirm_delete_rule_desc"),
		function ()
			if self._destroyed then
				return
			end

			self:_delete_rule_by_id(rule_id)
		end,
		function (popup_id)
			self._delete_popup_id = popup_id
		end
	)
end

CrosshairGeniusRulesView._on_delete_selected_rule = function (self)
	local rule = self:_selected_rule()

	if rule and not rule.builtin then
		self:_confirm_delete_rule_by_id(rule.id)
	end
end

CrosshairGeniusRulesView._on_add_condition_pressed = function (self)
	local rule = self:_selected_rule()

	if not rule or rule.builtin or self:has_active_overlay() then
		return
	end

	local snapshot = mod.game_catalog.current_player_snapshot()

	mod.rule_store:add_condition(rule.id, "equipment", snapshot)

	if not self._using_cursor_navigation then
		self._pending_focus_after_conditions = "last"
	end

	self:_mark_conditions_dirty()
end

CrosshairGeniusRulesView._on_add_action_pressed = function (self)
	local rule = self:_selected_rule()

	if not rule or rule.builtin or self:has_active_overlay() then
		return
	end

	mod.rule_store:add_action(rule.id, "set_color")

	if not self._using_cursor_navigation then
		self._pending_focus_after_actions = "last"
	end

	self:_mark_actions_dirty()
end

CrosshairGeniusRulesView._open_filter = FilterMenu.open

CrosshairGeniusRulesView.update = function (self, dt, t, input_service)
	local generation = mod.crosshair_catalog:generation()
	if self._catalog_generation ~= generation then
		self._catalog_generation = generation
		if self._filter_menu then
			FilterMenu.refresh_catalog(self)
			self._filter_menu.changed = true
		elseif self._filters.crosshair then
			Filter.rows(self._filters)
		end
		self:_mark_dirty({ actions = true, list_rebuild = true })
	end

	if self._pending_restore_input then
		self._pending_restore_input = false

		if not self:has_active_overlay() then
			self:_set_grids_input_disabled(false)
		end
	end

	if self._filter_menu and input_service and not input_service:is_null_service() then
		FilterMenu.update(self, dt, input_service)
		input_service = input_service:null_service()
	elseif self._filter_menu then
		FilterMenu.clear_hover(self._filter_menu)
	end

	self:_flush_dirty()
	self:_update_drag_auto_scroll(dt, input_service)

	local pass_input, pass_draw = CrosshairGeniusRulesView.super.update(self, dt, t, input_service)

	self:_update_drag_and_drop(input_service)

	if input_service then
		self:_handle_gamepad_navigation(input_service)
	end

	return pass_input, pass_draw
end

CrosshairGeniusRulesView.draw = function (self, dt, t, input_service, layer)
	if self._ui_renderer then
		UIRenderer.clear_render_pass_queue(self._ui_renderer)
		UIRenderer.add_render_pass(self._ui_renderer, 1, "to_screen", false)
	end

	local draw_input = (self._filter_menu or self._pending_restore_input) and input_service and input_service:null_service() or input_service

	CrosshairGeniusRulesView.super.draw(self, dt, t, draw_input, layer)
	if self._filter_menu then
		FilterMenu.draw(self, dt, draw_input)
	end
end

CrosshairGeniusRulesView._on_back_pressed = function (self)
	if self._filter_menu then
		FilterMenu.back(self)

		return
	end
	if self._dropdown_menu then
		self:close_dropdown_menu()

		return
	end
	if self._crosshair_picker then
		self:_close_crosshair_picker()

		return
	end
	if self._color_picker then
		if self._color_picker.close then
			self._color_picker:close()
		else
			self:close_color_picker()
		end

		return
	end

	local cond_widgets = self._conditions_grid and self._conditions_grid:widgets()

	if cond_widgets then
		local stopped_writing = false

		for i = 1, #cond_widgets do
			local c = cond_widgets[i].content

			if c and c.is_writing then
				c.cancel_editing_requested = true
				stopped_writing = true
			end
		end

		if stopped_writing then
			return
		end
	end

	Managers.ui:close_view(self.view_name)
end

attach_list_methods(CrosshairGeniusRulesView, definitions)
attach_navigation_methods(CrosshairGeniusRulesView)

return CrosshairGeniusRulesView
