local mod = get_mod("CrosshairGenius")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")

local function scroll_grid_widget_into_view(grid, widget, index, total)
	if not grid or not grid._grid or not widget then
		return
	end

	if index == 1 then
		grid:set_scrollbar_progress(0, true)
	elseif total and index == total then
		grid:set_scrollbar_progress(1, true)
	else
		grid:scroll_to_grid_widget(widget, true)
	end

	local inner = grid._grid

	if inner then
		local sb = grid:grid_scrollbar()

		if sb then
			sb.content.scroll_add = nil
			sb.content.scroll_value = sb.content.value
		end

		inner:_update_scroll_progress(true)
		grid:update_grid_widgets_visibility()
	end
end

local function control_center_x(widget, hotspot_id)
	local style = widget and widget.style and widget.style[hotspot_id]

	if not style or not style.offset or not style.size then
		return 0
	end

	return (style.offset[1] or 0) + (style.size[1] or 0) * 0.5
end

local function row_controls(widget, region)
	local content = widget and widget.content

	if not content or not content.editable then
		return {}
	end

	local controls = {}

	if region == "conditions" then
		for s = 1, 4 do
			if content["slot_visible_" .. s] == true then
				local id = "slot_hotspot_" .. s

				controls[#controls + 1] = {
					hotspot_id = id,
					kind = "slot",
					cx = control_center_x(widget, id),
				}
			end
		end

		if content.has_numeric_pct == true then
			controls[#controls + 1] = {
				hotspot_id = "pct_hotspot",
				kind = "pct",
				cx = control_center_x(widget, "pct_hotspot"),
			}
		end
	elseif region == "actions" then
		for s = 1, 4 do
			if content["slot_visible_" .. s] == true then
				local id = "slot_hotspot_" .. s

				controls[#controls + 1] = {
					hotspot_id = id,
					kind = "slot",
					cx = control_center_x(widget, id),
				}
			end
		end

		if content.has_crosshair_btn == true then
			controls[#controls + 1] = {
				hotspot_id = "crosshair_hotspot",
				kind = "crosshair",
				cx = control_center_x(widget, "crosshair_hotspot"),
			}
		end

		if content.has_color_btn == true then
			controls[#controls + 1] = {
				hotspot_id = "color_hotspot",
				kind = "color",
				cx = control_center_x(widget, "color_hotspot"),
			}
		end
	end

	table.sort(controls, function (a, b)
		return a.cx < b.cx
	end)

	return controls
end

local function editable_row_widgets(grid, expected_type)
	local rows = {}
	local widgets = grid and grid:widgets()

	if not widgets then
		return rows
	end

	for i = 1, #widgets do
		local w = widgets[i]
		local entry = w.content and w.content.entry

		if entry and entry.widget_type == expected_type and w.content.editable then
			rows[#rows + 1] = w
		end
	end

	return rows
end

local function nearest_control_index(controls, target_cx)
	if #controls == 0 then
		return 1
	end
	if not target_cx then
		return 1
	end

	local best_idx = 1
	local best_dist = math.abs(controls[1].cx - target_cx)

	for i = 2, #controls do
		local dist = math.abs(controls[i].cx - target_cx)

		if dist < best_dist then
			best_dist = dist
			best_idx = i
		end
	end

	return best_idx
end

local function clear_grid_control_focus(grid, region)
	local widgets = grid and grid:widgets()

	if not widgets then
		return
	end

	for i = 1, #widgets do
		local content = widgets[i].content

		if content then
			for s = 1, 4 do
				local h = content["slot_hotspot_" .. s]

				if h then
					h.is_focused = false
				end
			end

			if region == "conditions" and content.pct_hotspot then
				local writing = content.is_writing == true

				content.pct_hotspot.is_focused = writing
				content.pct_hotspot.is_selected = writing
			end

			if region == "actions" then
				if content.crosshair_hotspot then
					content.crosshair_hotspot.is_focused = false
				end
				if content.color_hotspot then
					content.color_hotspot.is_focused = false
				end
			end
		end
	end
end

return function (CrosshairGeniusRulesView)
	CrosshairGeniusRulesView._init_gamepad_navigation = function (self)
		self._nav_region = "rules"
		self._nav_right_rule_id = nil
		self._nav_right_region = "conditions"
		self._nav_right_row = 1
		self._nav_right_control = 1
		self._nav_right_memory = {
			conditions = { row = 1, control = 1 },
			actions = { row = 1, control = 1 },
		}
	end

	CrosshairGeniusRulesView._reset_right_nav_memory = function (self)
		self._nav_right_rule_id = self._selected_rule_id
		self._nav_right_region = "conditions"
		self._nav_right_row = 1
		self._nav_right_control = 1
		self._nav_right_memory = {
			conditions = { row = 1, control = 1 },
			actions = { row = 1, control = 1 },
		}

		if self._nav_region == "conditions" or self._nav_region == "actions" then
			self._nav_region = "conditions"
		end
	end

	CrosshairGeniusRulesView._ensure_right_nav_memory = function (self)
		if self._nav_right_rule_id ~= self._selected_rule_id then
			self:_reset_right_nav_memory()
		end
	end

	CrosshairGeniusRulesView._save_right_nav_memory = function (self)
		local region = self._nav_region

		if region ~= "conditions" and region ~= "actions" then
			return
		end

		self:_ensure_right_nav_memory()
		self._nav_right_region = region
		self._nav_right_memory[region] = {
			row = self._nav_right_row or 1,
			control = self._nav_right_control or 1,
		}
	end

	CrosshairGeniusRulesView.is_left_region_focused = function (self)
		return (self._nav_region or "rules") == "rules"
	end

	CrosshairGeniusRulesView.can_legend_add_condition = function (self)
		if self._using_cursor_navigation or self._pending_restore_input or self:has_active_overlay() or self:is_editing_text()
			or self._nav_region ~= "conditions"
		then
			return false
		end

		local rule = self:_selected_rule()

		return rule ~= nil and not rule.builtin and mod.rule_store:can_append(rule.conditions)
	end

	CrosshairGeniusRulesView.can_legend_add_action = function (self)
		if self._using_cursor_navigation or self._pending_restore_input or self:has_active_overlay() or self:is_editing_text()
			or self._nav_region ~= "actions"
		then
			return false
		end

		local rule = self:_selected_rule()

		return rule ~= nil and not rule.builtin and mod.rule_store:can_append(rule.actions)
	end

	CrosshairGeniusRulesView._focused_right_row_widget = function (self)
		if self._nav_region == "conditions" then
			local rows = editable_row_widgets(self._conditions_grid, "condition")

			return rows[self._nav_right_row]
		elseif self._nav_region == "actions" then
			local rows = editable_row_widgets(self._actions_grid, "action")

			return rows[self._nav_right_row]
		end

		return nil
	end

	CrosshairGeniusRulesView.can_legend_delete_condition = function (self)
		if self._using_cursor_navigation or self._pending_restore_input or self:has_active_overlay() or self:is_editing_text()
			or self._nav_region ~= "conditions"
		then
			return false
		end

		return self:_focused_right_row_widget() ~= nil
	end

	CrosshairGeniusRulesView.can_legend_delete_action = function (self)
		if self._using_cursor_navigation or self._pending_restore_input or self:has_active_overlay() or self:is_editing_text()
			or self._nav_region ~= "actions"
		then
			return false
		end

		return self:_focused_right_row_widget() ~= nil
	end

	CrosshairGeniusRulesView._on_legend_delete_condition = function (self)
		if not self:can_legend_delete_condition() then
			return
		end

		local widget = self:_focused_right_row_widget()
		local entry = widget and widget.content and widget.content.entry

		if entry and entry.on_delete then
			entry.on_delete()
		end
	end

	CrosshairGeniusRulesView._on_legend_delete_action = function (self)
		if not self:can_legend_delete_action() then
			return
		end

		local widget = self:_focused_right_row_widget()
		local entry = widget and widget.content and widget.content.entry

		if entry and entry.on_delete then
			entry.on_delete()
		end
	end

	CrosshairGeniusRulesView._sync_right_gamepad_focus = function (self, should_scroll)
		local w = self._widgets_by_name

		if w then
			if w.add_condition_button then
				w.add_condition_button.content.hotspot.is_focused = false
			end
			if w.add_action_button then
				w.add_action_button.content.hotspot.is_focused = false
			end
			if w.conditions_panel then
				w.conditions_panel.content.nav_focused = false
			end
			if w.actions_panel then
				w.actions_panel.content.nav_focused = false
			end
		end

		clear_grid_control_focus(self._conditions_grid, "conditions")
		clear_grid_control_focus(self._actions_grid, "actions")

		if self._using_cursor_navigation or self:has_active_overlay() then
			return
		end

		local rule = self:_selected_rule()

		if not rule or rule.builtin then
			self._nav_region = "rules"

			return
		end

		if self._nav_region ~= "conditions" and self._nav_region ~= "actions" then
			return
		end

		self:_ensure_right_nav_memory()

		local region = self._nav_region
		local grid = region == "conditions" and self._conditions_grid or self._actions_grid
		local expected_type = region == "conditions" and "condition" or "action"
		local panel_widget = w and w[region == "conditions" and "conditions_panel" or "actions_panel"]

		if panel_widget then
			panel_widget.content.nav_focused = true
		end

		local rows = editable_row_widgets(grid, expected_type)

		if #rows == 0 then
			self._nav_right_row = 1
			self._nav_right_control = 1
			self:_save_right_nav_memory()

			return
		end

		local row_idx = math.clamp(self._nav_right_row or 1, 1, #rows)
		local row_widget = rows[row_idx]
		local controls = row_controls(row_widget, region)

		if #controls == 0 then
			self._nav_right_row = row_idx
			self._nav_right_control = 1
			self:_save_right_nav_memory()

			return
		end

		local ctrl_idx = math.clamp(self._nav_right_control or 1, 1, #controls)
		local ctrl = controls[ctrl_idx]

		self._nav_right_row = row_idx
		self._nav_right_control = ctrl_idx
		self:_save_right_nav_memory()

		local hotspot = row_widget.content[ctrl.hotspot_id]

		if hotspot then
			hotspot.is_focused = true

			if ctrl.kind == "pct" then
				hotspot.is_selected = true
			end
		end

		if should_scroll then
			scroll_grid_widget_into_view(grid, row_widget, row_idx, #rows)
		end
	end

	CrosshairGeniusRulesView._enter_right_region = function (self)
		local rule = self:_selected_rule()

		if not rule or rule.builtin then
			return
		end

		self:_ensure_right_nav_memory()

		local region = self._nav_right_region or "conditions"
		local mem = self._nav_right_memory and self._nav_right_memory[region] or { row = 1, control = 1 }

		self._nav_region = region
		self._nav_right_row = mem.row or 1
		self._nav_right_control = mem.control or 1

		self:_sync_right_gamepad_focus(true)
		self:_play_sound(UISoundEvents.default_mouse_hover)
	end

	CrosshairGeniusRulesView._current_right_control_cx = function (self)
		local row_widget = self:_focused_right_row_widget()
		local controls = row_controls(row_widget, self._nav_region)
		local ctrl = controls[self._nav_right_control]

		return ctrl and ctrl.cx or nil
	end

	CrosshairGeniusRulesView._handle_right_gamepad_navigation = function (self, input_service)
		local region = self._nav_region
		local grid = region == "conditions" and self._conditions_grid or self._actions_grid
		local expected_type = region == "conditions" and "condition" or "action"
		local rows = editable_row_widgets(grid, expected_type)

		if input_service:get("navigate_left_continuous") then
			if #rows > 0 and (self._nav_right_control or 1) > 1 then
				self._nav_right_control = self._nav_right_control - 1
				self:_sync_right_gamepad_focus(false)
				self:_play_sound(UISoundEvents.default_mouse_hover)
			else
				self:_save_right_nav_memory()
				self._nav_region = "rules"
				self:_sync_right_gamepad_focus(false)
				self:_play_sound(UISoundEvents.default_mouse_hover)
			end

			return
		end

		if input_service:get("navigate_right_continuous") then
			if #rows > 0 then
				local row_widget = rows[self._nav_right_row]
				local controls = row_controls(row_widget, region)

				if (self._nav_right_control or 1) < #controls then
					self._nav_right_control = self._nav_right_control + 1
					self:_sync_right_gamepad_focus(false)
					self:_play_sound(UISoundEvents.default_mouse_hover)
				end
			end

			return
		end

		local current_cx = self:_current_right_control_cx()

		if input_service:get("navigate_up_continuous") then
			if #rows > 0 and (self._nav_right_row or 1) > 1 then
				local next_row = self._nav_right_row - 1
				local next_controls = row_controls(rows[next_row], region)

				self._nav_right_row = next_row
				self._nav_right_control = nearest_control_index(next_controls, current_cx)
				self:_sync_right_gamepad_focus(true)
				self:_play_sound(UISoundEvents.default_mouse_hover)
			elseif region == "actions" then
				local cond_rows = editable_row_widgets(self._conditions_grid, "condition")

				self._nav_region = "conditions"

				if #cond_rows > 0 then
					local last_controls = row_controls(cond_rows[#cond_rows], "conditions")

					self._nav_right_row = #cond_rows
					self._nav_right_control = nearest_control_index(last_controls, current_cx)
				else
					self._nav_right_row = 1
					self._nav_right_control = 1
				end

				self:_sync_right_gamepad_focus(true)
				self:_play_sound(UISoundEvents.default_mouse_hover)
			end

			return
		end

		if input_service:get("navigate_down_continuous") then
			if #rows > 0 and (self._nav_right_row or 1) < #rows then
				local next_row = self._nav_right_row + 1
				local next_controls = row_controls(rows[next_row], region)

				self._nav_right_row = next_row
				self._nav_right_control = nearest_control_index(next_controls, current_cx)
				self:_sync_right_gamepad_focus(true)
				self:_play_sound(UISoundEvents.default_mouse_hover)
			elseif region == "conditions" then
				local act_rows = editable_row_widgets(self._actions_grid, "action")

				self._nav_region = "actions"

				if #act_rows > 0 then
					local first_controls = row_controls(act_rows[1], "actions")

					self._nav_right_row = 1
					self._nav_right_control = nearest_control_index(first_controls, current_cx)
				else
					self._nav_right_row = 1
					self._nav_right_control = 1
				end

				self:_sync_right_gamepad_focus(true)
				self:_play_sound(UISoundEvents.default_mouse_hover)
			end
		end
	end

	CrosshairGeniusRulesView._handle_gamepad_navigation = function (self, input_service)
		if self._pending_restore_input or self:has_active_overlay() or self:is_editing_text() or Managers.ui:using_cursor_navigation() then
			return
		end

		if self._nav_region == "conditions" or self._nav_region == "actions" then
			self:_handle_right_gamepad_navigation(input_service)

			return
		end

		if input_service:get("navigate_right_continuous") then
			self:_enter_right_region()

			return
		end

		self:_handle_gamepad_list_navigation(input_service)
	end
end
