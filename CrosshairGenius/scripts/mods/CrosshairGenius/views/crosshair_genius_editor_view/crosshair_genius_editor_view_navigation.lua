local UISoundEvents = require("scripts/settings/ui/ui_sound_events")

local GRID_IDS = {
	"component",
	"state",
	"property",
}

local function grid_for_id(view, grid_id)
	if grid_id == "component" then
		return view._component_grid
	elseif grid_id == "state" then
		return view._state_grid
	elseif grid_id == "property" then
		return view._property_grid
	end

	return nil
end

local function is_widget_focusable(widget)
	if not widget or not widget.content then
		return false
	end

	local c = widget.content

	if c.disabled or (c.hotspot and c.hotspot.disabled) then
		return false
	end

	return c.hotspot ~= nil
end

local function grid_focusable_entries(grid)
	local entries = {}
	local widgets = grid and grid:widgets()

	if not widgets then
		return entries
	end

	for i = 1, #widgets do
		local widget = widgets[i]

		if is_widget_focusable(widget) then
			entries[#entries + 1] = {
				index = i,
				widget = widget,
			}
		end
	end

	return entries
end

local function scroll_grid_widget_into_view(grid, widget, pos_in_list, total_count)
	if not grid or not grid._grid or not widget then
		return
	end

	if pos_in_list == 1 then
		grid:set_scrollbar_progress(0, true)
	elseif total_count and pos_in_list == total_count then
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

local function grid_column_index(grid_id)
	for i = 1, #GRID_IDS do
		if GRID_IDS[i] == grid_id then
			return i
		end
	end

	return nil
end

local function selected_component_entry(view, entries)
	for i = 1, #entries do
		local entry = entries[i].widget.content and entries[i].widget.content.entry

		if entry and entry.is_selected and entry.is_selected() then
			return entries[i]
		end
	end

	return nil
end

local function clear_all_grid_focus(view)
	for g = 1, #GRID_IDS do
		local grid = grid_for_id(view, GRID_IDS[g])
		local widgets = grid and grid:widgets()

		if widgets then
			for i = 1, #widgets do
				local hotspot = widgets[i].content and widgets[i].content.hotspot

				if hotspot then
					hotspot.is_focused = false
				end
			end
		end
	end
end

return function ()
	local Navigation = {}

	Navigation.is_editing_control = function (self)
		local name_widget = self._widgets_by_name and self._widgets_by_name.crosshair_genius_editor_name_input

		if name_widget and name_widget.content and name_widget.content.is_writing then
			return true
		end

		return self._selected_settings_widget ~= nil
	end

	Navigation.is_name_input_focused = function (self)
		return not self._using_cursor_navigation and not self:has_active_overlay()
			and self._nav_target ~= nil and self._nav_target.kind == "name_input"
	end

	Navigation.init_editor_navigation = function (self)
		self._nav_target = { kind = "name_input" }
		self._last_nav_grid_id = "component"
		self._nav_column_indices = {
			component = 1,
			state = 1,
			property = 1,
		}
		self:_sync_editor_nav_focus()
	end

	Navigation._remembered_entry_in_grid = function (self, grid_id)
		local grid = grid_for_id(self, grid_id)
		local entries = grid_focusable_entries(grid)

		if #entries == 0 then
			return nil
		end

		if grid_id == "component" then
			local selected = selected_component_entry(self, entries)

			if selected then
				return selected
			end
		end

		local saved_index = self._nav_column_indices and self._nav_column_indices[grid_id]

		if saved_index then
			for i = 1, #entries do
				if entries[i].index == saved_index then
					return entries[i]
				end
			end

			return entries[math.clamp(saved_index, 1, #entries)]
		end

		return entries[1]
	end

	Navigation._resolve_valid_nav_target = function (self)
		local target = self._nav_target

		if not target or target.kind == "name_input" then
			return { kind = "name_input" }
		end

		local grid = grid_for_id(self, target.grid_id)
		local entries = grid_focusable_entries(grid)

		if #entries == 0 then
			return { kind = "name_input" }
		end

		for i = 1, #entries do
			if entries[i].index == target.index then
				return target, entries[i], i, #entries
			end
		end

		local pos = math.clamp(target.index or 1, 1, #entries)
		local clamped = entries[pos]

		return {
			kind = "grid",
			grid_id = target.grid_id,
			index = clamped.index,
		}, clamped, pos, #entries
	end

	Navigation.sync_editor_nav_focus = function (self, should_scroll)
		clear_all_grid_focus(self)

		if self._using_cursor_navigation or self:has_active_overlay() then
			return
		end

		local target, entry, pos_in_list, total_count = self:_resolve_valid_nav_target()

		self._nav_target = target

		if target.kind == "grid" and entry then
			local grid = grid_for_id(self, target.grid_id)

			if self._nav_column_indices then
				self._nav_column_indices[target.grid_id] = target.index
			end

			entry.widget.content.hotspot.is_focused = true

			if should_scroll then
				scroll_grid_widget_into_view(grid, entry.widget, pos_in_list, total_count)
			end
		end
	end

	Navigation._set_editor_nav_target = function (self, target, play_sound)
		self._nav_target = target

		if target and target.kind == "grid" then
			self._last_nav_grid_id = target.grid_id

			if self._nav_column_indices then
				self._nav_column_indices[target.grid_id] = target.index
			end

			if target.grid_id == "component" then
				local widgets = self._component_grid and self._component_grid:widgets()
				local widget = widgets and widgets[target.index]
				local entry = widget and widget.content and widget.content.entry

				if entry and not (entry.is_selected and entry.is_selected()) then
					self:_on_component_grid_pressed(widget, entry)
				end
			end
		end

		self:_sync_editor_nav_focus(true)

		if play_sound then
			self:_play_sound(UISoundEvents.default_mouse_hover)
		end
	end

	Navigation._move_editor_nav_focus = function (self, direction)
		local target, _current_entry, pos_in_list, total_count = self:_resolve_valid_nav_target()

		self._nav_target = target

		if target.kind == "name_input" then
			if direction ~= "down" then
				return
			end

			local order = {
				self._last_nav_grid_id or "component",
				"component",
				"state",
				"property",
			}

			for i = 1, #order do
				local grid_id = order[i]
				local entries = grid_focusable_entries(grid_for_id(self, grid_id))
				local entry = entries[1]

				if entry then
					self:_set_editor_nav_target({
						kind = "grid",
						grid_id = grid_id,
						index = entry.index,
					}, true)

					return
				end
			end

			return
		end

		local grid_id = target.grid_id
		local grid = grid_for_id(self, grid_id)

		if direction == "up" or direction == "down" then
			local entries = grid_focusable_entries(grid)

			if not pos_in_list then
				return
			end

			if direction == "up" then
				if pos_in_list > 1 then
					self:_set_editor_nav_target({
						kind = "grid",
						grid_id = grid_id,
						index = entries[pos_in_list - 1].index,
					}, true)
				else
					self._last_nav_grid_id = grid_id
					self:_set_editor_nav_target({ kind = "name_input" }, true)
				end
			elseif pos_in_list < total_count then
				self:_set_editor_nav_target({
					kind = "grid",
					grid_id = grid_id,
					index = entries[pos_in_list + 1].index,
				}, true)
			end

			return
		end

		local cur_col = grid_column_index(grid_id)

		if not cur_col then
			return
		end

		local step = direction == "left" and -1 or 1
		local target_col = cur_col + step

		if target_col < 1 or target_col > #GRID_IDS then
			return
		end

		local other_id = GRID_IDS[target_col]
		local picked = self:_remembered_entry_in_grid(other_id)

		if picked then
			if self._nav_column_indices then
				self._nav_column_indices[grid_id] = target.index
			end

			self:_set_editor_nav_target({
				kind = "grid",
				grid_id = other_id,
				index = picked.index,
			}, true)
		end
	end

	Navigation.handle_editor_navigation_input = function (self, input_service)
		if self._using_cursor_navigation or self._pending_restore_input or self:has_active_overlay() or self:_is_editing_control() then
			return
		end

		local direction = input_service:get("navigate_up_continuous") and "up" or input_service:get("navigate_down_continuous") and "down"
			or input_service:get("navigate_left_continuous") and "left" or input_service:get("navigate_right_continuous") and "right"

		if direction then
			self:_move_editor_nav_focus(direction)
		end
	end

	return Navigation
end
