local InputDevice = require("scripts/managers/input/input_device")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")

local NAVIGATION = {
	normal = {
		"normal_mission",
		"normal_side_mission",
		"normal_circumstance",
		"normal_mission_giver",
		"mortis_island",
		"normal_start",
		"mortis_start",
	},
	havoc = {
		"havoc_mission",
		"havoc_faction",
		"havoc_mission_giver",
		"havoc_difficulty_circumstance",
		"havoc_theme_circumstance",
		"havoc_circumstances",
		"havoc_modifier_lock",
		"havoc_difficulty_slider",
		"havoc_randomize",
		"havoc_start",
	},
	expedition = {
		"exp_daytime",
		"exp_env",
		"exp_heretic",
		"exp_intense",
		"exp_zones",
		"exp_pois",
		"exp_final_extract",
		"exp_auspex",
		"exp_drops",
		"exp_timer",
		"exp_time",
		"exp_bonus",
		"exp_store",
		"exp_free",
		"exp_start",
	},
}

local BUTTON_WIDGETS = {
	normal_start = true,
	mortis_start = true,
	havoc_modifier_lock = true,
	havoc_randomize = true,
	havoc_start = true,
	exp_start = true,
}

local WIDGET_COLUMN = {
	normal_mission = 1,
	normal_side_mission = 1,
	normal_circumstance = 1,
	normal_mission_giver = 1,
	normal_start = 1,
	mortis_island = 2,
	mortis_start = 2,
	havoc_mission = 1,
	havoc_faction = 1,
	havoc_mission_giver = 1,
	havoc_difficulty_circumstance = 1,
	havoc_theme_circumstance = 1,
	havoc_circumstances = 1,
	havoc_modifier_lock = 2,
	havoc_difficulty_slider = 3,
	havoc_randomize = 3,
	havoc_start = 3,
	exp_daytime = 1,
	exp_env = 1,
	exp_heretic = 1,
	exp_intense = 1,
	exp_zones = 2,
	exp_pois = 2,
	exp_final_extract = 2,
	exp_auspex = 2,
	exp_drops = 2,
	exp_timer = 3,
	exp_time = 3,
	exp_bonus = 3,
	exp_store = 3,
	exp_free = 3,
}

local function widget_column(widget)
	if not widget then
		return nil
	end
	if widget.solo_grid_index then
		return 2
	end
	return WIDGET_COLUMN[widget.name]
end

local function is_widget_enabled(widget)
	if not widget then
		return false
	end
	local c = widget.content
	return not (c.disabled or (c.hotspot and c.hotspot.disabled))
end

local function apply_focus_state(widget, focused)
	if not widget then
		return
	end
	local c = widget.content
	c.nav_focus = focused
	if c.hotspot then
		c.hotspot.is_focused = focused
		c.hotspot.use_is_focused = true
	end
	if BUTTON_WIDGETS[widget.name] then
		c.gamepad_action = (focused and InputDevice.gamepad_active and not (c.hotspot and c.hotspot.disabled))
				and "confirm_pressed"
			or nil
	end
end

local function is_modifier_grid_widget_visible(view, widget)
	local grid = view._modifier_grid
	if not grid then
		return false
	end
	local pivot = grid:scenegraph_world_position("grid_content_pivot")
	local mask_pos = grid:scenegraph_world_position("grid_mask")
	local _, mask_h = grid:_scenegraph_size("grid_mask")
	if not pivot or not mask_pos or not mask_h then
		return true
	end
	local y = pivot[2] + widget.offset[2]
	local h = widget.content.size and widget.content.size[2] or 60
	local cy = y + h * 0.5
	return cy >= mask_pos[2] and cy <= mask_pos[2] + mask_h
end

local function widget_rect(view, widget)
	if widget.solo_grid_index and view._modifier_grid then
		local pivot = view._modifier_grid:scenegraph_world_position("grid_content_pivot")
		local size = widget.content.size or { 530, 60 }
		local x = pivot[1] + widget.offset[1]
		local y = pivot[2] + widget.offset[2]
		return {
			x = x,
			y = y,
			w = size[1],
			h = size[2],
			cx = x + size[1] * 0.5,
			cy = y + size[2] * 0.5,
		}
	end
	local sg_id = widget.scenegraph_id or widget.name
	if sg_id and view._ui_scenegraph and view._ui_scenegraph[sg_id] then
		local pos = view:_scenegraph_world_position(sg_id)
		local w, h = view:_scenegraph_size(sg_id)
		return {
			x = pos[1],
			y = pos[2],
			w = w,
			h = h,
			cx = pos[1] + w * 0.5,
			cy = pos[2] + h * 0.5,
		}
	end
	return nil
end

local function modifier_entries(view)
	local list = {}
	if not view._modifier_customizable or not view._modifier_grid then
		return list
	end
	for i, w in ipairs(view._modifier_grid._grid_widgets or {}) do
		if w.content.entry and w.content.entry.modifier_name and is_widget_enabled(w) then
			w.solo_grid_index = i
			list[#list + 1] = w
		end
	end
	return list
end

local function scroll_modifier_into_view(view, widget)
	local grid = view._modifier_grid
	if not grid or not widget or not widget.solo_grid_index then
		return
	end
	local mods = modifier_entries(view)
	local pos = table.find(mods, widget)
	if pos == 1 then
		grid:set_scrollbar_progress(0, true)
	elseif pos and pos == #mods then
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
		local blueprints = grid._content_blueprints
		for _, w in ipairs(grid._grid_widgets or {}) do
			local was_visible = w.content.visible
			local visible = inner:is_widget_visible(w, 0)
			w.content.visible = visible
			if visible and not was_visible then
				local tpl = blueprints and blueprints[w.type]
				if tpl and tpl.update then
					tpl.update(grid, w, nil, 0, 0, grid._ui_resource_renderer, tpl)
				end
			end
		end
	end
	grid:update_grid_widgets_visibility()
end

local function pick_in_column(cur_rect, candidates, target_col)
	local best_widget, best_tier, best_score
	for _, item in ipairs(candidates) do
		local r = item.rect
		if r and widget_column(item.widget) == target_col then
			local y_overlap = r.y < cur_rect.y + cur_rect.h and r.y + r.h > cur_rect.y
			local tier = y_overlap and 0 or 1
			local score = math.abs(r.cy - cur_rect.cy)
			if not best_tier or tier < best_tier or (tier == best_tier and score < best_score) then
				best_widget, best_tier, best_score = item.widget, tier, score
			end
		end
	end
	return best_widget
end

local function spatial_pick(cur_rect, candidates, direction)
	local best_widget, best_tier, best_score
	local vertical = direction == "up" or direction == "down"

	for _, item in ipairs(candidates) do
		local r = item.rect
		if r then
			local valid, tier, score
			if vertical then
				local forward = direction == "up" and (cur_rect.y - (r.y + r.h)) or (r.y - (cur_rect.y + cur_rect.h))
				local x_overlap = r.x < cur_rect.x + cur_rect.w and r.x + r.w > cur_rect.x
				if forward >= -8 and x_overlap then
					valid = true
					tier = 0
					score = math.max(0, forward) + math.abs(r.cx - cur_rect.cx) * 0.15
				end
			else
				local forward = direction == "left" and (cur_rect.x - (r.x + r.w)) or (r.x - (cur_rect.x + cur_rect.w))
				if forward >= -12 then
					local y_overlap = r.y < cur_rect.y + cur_rect.h and r.y + r.h > cur_rect.y
					valid = true
					tier = y_overlap and 0 or 1
					score = math.max(0, forward) + math.abs(r.cy - cur_rect.cy) * (y_overlap and 0.5 or 2.5)
				end
			end

			if valid and (not best_tier or tier < best_tier or (tier == best_tier and score < best_score)) then
				best_widget, best_tier, best_score = item.widget, tier, score
			end
		end
	end

	return best_widget
end

return function (View, settings, DifficultySelector)
	function View:_clear_nav_focus()
		if self._nav_widget then
			if self._nav_widget.solo_grid_index and self._modifier_grid then
				self._modifier_grid:focus_grid_index(nil)
			end
			apply_focus_state(self._nav_widget, false)
			self._nav_widget = nil
		end
	end

	function View:_set_nav_widget(widget)
		local prev = self._nav_widget
		if prev and prev ~= widget then
			apply_focus_state(prev, false)
			if prev.solo_grid_index and not (widget and widget.solo_grid_index) and self._modifier_grid then
				self._modifier_grid:focus_grid_index(nil)
			end
		end
		self._nav_widget = widget
		if widget then
			apply_focus_state(widget, true)
			if widget.solo_grid_index and self._modifier_grid then
				self._modifier_grid:focus_grid_index(widget.solo_grid_index, nil, true)
				scroll_modifier_into_view(self, widget)
			end
		end
	end

	function View:_set_editing_slider(widget)
		local prev = self._editing_slider
		if prev == widget then
			return
		end
		if prev then
			prev.content.exclusive_focus = false
			prev.content.focused = false
			prev.content.scroll_add = nil
			if prev.content.hotspot then
				prev.content.hotspot.is_selected = false
			end
		end
		self._editing_slider = widget
		if widget then
			widget.content.exclusive_focus = true
			widget.content.focused = true
			if widget.content.hotspot then
				widget.content.hotspot.is_selected = true
			end
			if widget.solo_grid_index and self._modifier_grid then
				self._modifier_grid:focus_grid_index(widget.solo_grid_index, nil, true)
				scroll_modifier_into_view(self, widget)
			end
		end
		self:_refresh_interaction()
	end

	function View:_on_back_pressed()
		if self:_handle_options_popup_back() then
			return
		end
		if self._editing_slider then
			self:_set_editing_slider(nil)
			return
		end
		if self._selected_setting then
			self:_set_exclusive_focus_on_setting(nil)
			return
		end
		local custom_tab = self._custom_tabs_by_id[self._page]
		if custom_tab and custom_tab.on_back_pressed then
			if custom_tab.on_back_pressed(self, self._custom_tab_contexts[self._page]) then
				return
			end
		end
		Managers.ui:close_view(self.view_name)
	end

	function View:_nav_entries(only_visible_grid)
		local custom_tab = self._custom_tabs_by_id[self._page]
		if custom_tab then
			if custom_tab.nav_entries then
				return custom_tab.nav_entries(self, self._custom_tab_contexts[self._page]) or {}
			end
			return {}
		end

		local entries = {}
		for _, id in ipairs(NAVIGATION[self._page] or {}) do
			local widget = self._widgets_by_name[id]
			if is_widget_enabled(widget) then
				entries[#entries + 1] = widget
			end
			if id == "havoc_modifier_lock" and self._modifier_customizable then
				for _, w in ipairs(modifier_entries(self)) do
					if not only_visible_grid or is_modifier_grid_widget_visible(self, w) then
						entries[#entries + 1] = w
					end
				end
			end
		end
		return entries
	end

	function View:_using_pointer_navigation()
		return Managers.ui:using_cursor_navigation() and not self._keyboard_nav
	end

	function View:_update_navigation_input(input)
		local was_pointer = self:_using_pointer_navigation()
		if Managers.ui:using_cursor_navigation() then
			local cursor = input:get("cursor")
			if cursor then
				if cursor[1] ~= self._cursor_x or cursor[2] ~= self._cursor_y or input:get("left_pressed") then
					self._keyboard_nav = false
				end
				self._cursor_x, self._cursor_y = cursor[1], cursor[2]
			end
			if
				input:get("navigate_up_continuous")
				or input:get("navigate_down_continuous")
				or input:get("confirm_pressed")
				or input:get("navigate_left_continuous")
				or input:get("navigate_right_continuous")
			then
				self._keyboard_nav = true
			end
		end

		if self:_using_pointer_navigation() then
			if self._editing_slider then
				self:_set_editing_slider(nil)
			end
			self:_clear_nav_focus()
		elseif was_pointer and self._nav_widget and self._nav_widget.solo_grid_index and self._modifier_grid then
			scroll_modifier_into_view(self, self._nav_widget)
		end
	end

	function View:_move_nav_focus(direction)
		local cur = self._nav_widget
		if not cur then
			local entries = self:_nav_entries(true)
			if entries[1] then
				self:_set_nav_widget(entries[1])
			end
			return
		end

		local custom_tab = self._custom_tabs_by_id[self._page]
		if custom_tab then
			local entries = self:_nav_entries(false)
			if #entries == 0 then
				return
			end
			local cur_rect = widget_rect(self, cur)
			if cur_rect then
				local candidates = {}
				for _, w in ipairs(entries) do
					if w ~= cur then
						candidates[#candidates + 1] = { widget = w, rect = widget_rect(self, w) }
					end
				end
				local target = spatial_pick(cur_rect, candidates, direction)
				if target then
					self:_set_nav_widget(target)
				end
			else
				local idx = table.find(entries, cur) or 1
				local delta = (direction == "down" or direction == "right") and 1 or -1
				local next_idx = math.clamp(idx + delta, 1, #entries)
				if next_idx ~= idx then
					self:_set_nav_widget(entries[next_idx])
				end
			end
			return
		end

		if cur.solo_grid_index and self._page == "havoc" then
			if direction == "up" or direction == "down" then
				local mods = modifier_entries(self)
				local pos = table.find(mods, cur)
				if pos then
					if direction == "up" then
						if pos > 1 then
							self:_set_nav_widget(mods[pos - 1])
						else
							local lock = self._widgets_by_name.havoc_modifier_lock
							if is_widget_enabled(lock) then
								self:_set_nav_widget(lock)
							end
						end
					elseif pos < #mods then
						self:_set_nav_widget(mods[pos + 1])
					end
				end
				return
			end
		elseif cur.name == "normal_mission_giver" and direction == "right" then
			local target = self._widgets_by_name.mortis_island
			if is_widget_enabled(target) then
				self:_set_nav_widget(target)
			end
			return
		elseif cur.name == "havoc_modifier_lock" and direction == "down" then
			if self._modifier_customizable then
				local mods = modifier_entries(self)
				for _, w in ipairs(mods) do
					if is_modifier_grid_widget_visible(self, w) then
						self:_set_nav_widget(w)
						return
					end
				end
				if mods[1] then
					self:_set_nav_widget(mods[1])
				end
			end
			return
		end

		local cur_rect = widget_rect(self, cur)
		if not cur_rect then
			return
		end
		if cur.solo_grid_index and self._modifier_grid then
			local mask_pos = self._modifier_grid:scenegraph_world_position("grid_mask")
			local _, mask_h = self._modifier_grid:_scenegraph_size("grid_mask")
			if mask_pos and mask_h then
				cur_rect.cy = math.clamp(cur_rect.cy, mask_pos[2], mask_pos[2] + mask_h)
				cur_rect.y = math.clamp(cur_rect.y, mask_pos[2], mask_pos[2] + mask_h - cur_rect.h)
			end
		end

		local entries = self:_nav_entries(true)
		local candidates = {}
		for _, w in ipairs(entries) do
			if w ~= cur and not (cur.solo_grid_index and w.solo_grid_index) then
				candidates[#candidates + 1] = { widget = w, rect = widget_rect(self, w) }
			end
		end

		local target
		if direction == "left" or direction == "right" then
			local cur_col = widget_column(cur)
			local target_col
			if cur_col then
				target_col = cur_col + (direction == "left" and -1 or 1)
			elseif cur.name == "exp_start" then
				target_col = direction == "left" and 2 or 3
			end
			if target_col then
				target = pick_in_column(cur_rect, candidates, target_col)
			else
				target = spatial_pick(cur_rect, candidates, direction)
			end
		else
			target = spatial_pick(cur_rect, candidates, direction)
		end
		if target then
			self:_set_nav_widget(target)
		end
	end

	function View:_handle_slider_edit_input(input)
		local w = self._editing_slider
		if not w or not is_widget_enabled(w) then
			self:_set_editing_slider(nil)
			return
		end

		if input:get("confirm_pressed") then
			self:_play_sound(UISoundEvents.default_click)
			self:_set_editing_slider(nil)
			return
		end

		local left = input:get("navigate_left_continuous_fast")
		local right = input:get("navigate_right_continuous_fast")
		local delta = left and -1 or right and 1 or 0
		if delta ~= 0 then
			local e = w.content.entry
			if e and e.min_value ~= nil then
				local step = e.step_size_value or 1
				local cur_val = e.get_function(e)
				local min_val, max_val = e.min_value, e.max_value
				if e.clamp_bounds_function then
					min_val, max_val = e.clamp_bounds_function(e)
				end
				local next_val = math.clamp(cur_val + delta * step, min_val, max_val)
				if next_val ~= cur_val then
					e.on_activated(next_val, e)
					local norm = math.normalize_01(next_val, e.min_value, e.max_value)
					w.content.slider_value = norm
					w.content.previous_slider_value = norm
				end
			end
		end
	end

	function View:_handle_input(input)
		if not self._nav_index or self._options_popup_open then
			return
		end

		if self._editing_slider then
			self:_handle_slider_edit_input(input)
			return
		end

		if self._selected_setting or self._consumed_menu_input then
			return
		end

		local custom_tab = self._custom_tabs_by_id[self._page]
		if custom_tab and custom_tab.handle_input then
			if custom_tab.handle_input(self, self._custom_tab_contexts[self._page], input) then
				return
			end
		end

		if input:get("navigate_primary_left_pressed") or input:get("navigate_primary_right_pressed") then
			local dir = input:get("navigate_primary_left_pressed") and -1 or 1
			local tabs = self._tabs
			self:_select_page(tabs[((table.find(tabs, self._page) or 1) - 1 + dir) % #tabs + 1])
			return
		end

		if not self:_using_pointer_navigation() and DifficultySelector.has_selector(self._page) then
			if input:get("navigate_secondary_left_pressed") then
				DifficultySelector.step(self, -1)
				return
			elseif input:get("navigate_secondary_right_pressed") then
				DifficultySelector.step(self, 1)
				return
			end
		end

		if self:_using_pointer_navigation() then
			return
		end

		local entries = self:_nav_entries(false)
		if #entries == 0 then
			self:_clear_nav_focus()
			return
		end

		if not self._nav_widget or not table.find(entries, self._nav_widget) then
			local fallback
			if self._nav_widget and self._nav_widget.solo_grid_index and self._page == "havoc" then
				local lock = self._widgets_by_name.havoc_modifier_lock
				if is_widget_enabled(lock) then
					fallback = lock
				end
			end
			self:_set_nav_widget(fallback or entries[1])
		else
			apply_focus_state(self._nav_widget, true)
		end

		local direction = input:get("navigate_up_continuous") and "up"
			or input:get("navigate_down_continuous") and "down"
			or input:get("navigate_left_continuous") and "left"
			or input:get("navigate_right_continuous") and "right"
		if direction then
			self:_move_nav_focus(direction)
			return
		end

		local w = self._nav_widget
		if not w then
			return
		end
		local c = w.content
		if input:get("confirm_pressed") then
			if c.entry and c.entry.min_value ~= nil then
				self:_play_sound(UISoundEvents.default_click)
				self:_set_editing_slider(w)
			elseif settings.exp_toggles[w.name] ~= nil then
				self:_play_sound(UISoundEvents.default_click)
				self:_set_toggle(w.name, not self._current[w.name])
			elseif c.hotspot and c.hotspot.pressed_callback then
				c.hotspot.pressed_callback()
			end
		end
	end
end
