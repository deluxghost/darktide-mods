local mod = get_mod("SoloPlay")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local attach_tab_bar = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/tab_bar")
local attach_navigation = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/navigation")
local attach_tooltip = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/tooltip")
local attach_options_popup = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/options_popup")

local STARTS = {
	normal_start = "normal",
	mortis_start = "mortis",
	campaign_start = "campaign",
	havoc_start = "havoc",
	exp_start = "expedition",
}

local function set_custom_tab_elements_active(ctx, active)
	for _, element in ipairs(ctx.elements) do
		if element.set_visibility then
			element:set_visibility(active)
		end
		if element.disable_input then
			element:disable_input(not active)
		end
		if not active and element.set_handle_grid_navigation then
			element:set_handle_grid_navigation(false)
		end
	end
end

local function finish_drag(widget)
	local c = widget.content
	local entry = c.entry
	local slider = entry and entry.min_value ~= nil
	if not slider and not c.scrollbar_hotspot then
		return
	end
	local active = c.drag_active or c.drag_previously_active
	if slider and c.drag_active and IS_WINDOWS then
		Window.set_clip_cursor(false)
	end
	c.drag_active = nil
	c.drag_previously_active = nil
	c.input_offset = nil
	c.scroll_add = nil
	for _, key in ipairs({ "hotspot", "track_hotspot", "scrollbar_hotspot" }) do
		local hot = c[key]
		if hot then
			hot.on_pressed = false
			hot.on_released = false
			hot.is_held = false
			hot._input_pressed = false
		end
	end
	if slider and active and not entry.disabled and c.slider_value ~= c.previous_slider_value then
		entry.on_activated(entry.explode_function(c.slider_value, entry), entry)
		c.previous_slider_value = c.slider_value
	end
end

local function disable_setting(c, disabled)
	c.disabled = not not disabled
	if c.entry then
		c.entry.disabled = c.disabled
	end
	c.hotspot.disabled = c.disabled
	if c.track_hotspot then
		c.track_hotspot.disabled = c.disabled
	end
	if c.disabled then
		c.nav_focus = false
		c.exclusive_focus = false
		c.highlight_progress = 0
		for _, hot in ipairs({ c.hotspot, c.track_hotspot }) do
			hot.is_focused = false
			hot.is_selected = false
			hot.is_hover = false
			hot.on_pressed = false
			hot.anim_focus_progress = 0
			hot.anim_select_progress = 0
			hot.anim_hover_progress = 0
		end
	end
end

return function (View, defs, settings, blueprints, Dropdown, DifficultySelector)
	local pages = defs.pages

	attach_tab_bar(View)
	attach_navigation(View, settings, DifficultySelector)
	attach_tooltip(View, defs)
	attach_options_popup(View, defs, Dropdown)

	function View:_setup_pages()
		local widgets = self._widgets_by_name
		for id, mode in pairs(STARTS) do
			widgets[id].content.hotspot.pressed_callback = function ()
				self:_start_game(mode)
			end
		end

		self:_setup_tab_bar()
		self:_setup_options_popup()

		for id, default in pairs(settings.exp_toggles) do
			local value = mod:get(id)
			if type(value) ~= "boolean" then
				value = default
				mod:set(id, value)
			end
			self._current[id] = value
			local c = widgets[id].content
			c.checked = value
			c.hotspot.pressed_callback = function ()
				self:_set_toggle(id, not self._current[id])
			end
		end

		for id, spec in pairs(settings.exp_sliders) do
			local min, max = spec[1], spec[2]
			local value, valid = mod.expedition_config.sanitize_slider(id, mod:get(id))
			self._current[id] = value
			if not valid then
				mod:set(id, value)
			end
			local widget = widgets[id]
			local minutes = id == "exp_time" or id == "exp_bonus"
			local entry = {
				display_name = widget.content.text,
				step_size_value = 1,
				min_value = min,
				max_value = max,
				apply_on_drag = true,
				get_function = function ()
					return self._current[id]
				end,
				explode_function = function (n)
					return math.round(min + n * (max - min))
				end,
				format_value_function = minutes and function (n)
					return mod:localize("exp_minutes_value", n)
				end or tostring,
				on_activated = function (n)
					self._current[id] = n
					mod:set(id, n)
					self:_refresh_interaction()
				end,
			}
			blueprints.havoc_difficulty_slider.init(self, widget, entry)
		end

		for _, tab in ipairs(self._custom_tabs) do
			local ctx = mod._custom_tabs.create_context(self, tab)
			self._custom_tab_contexts[tab.id] = ctx
			local widget_defs = type(tab.widget_definitions) == "function"
					and tab.widget_definitions(self, ctx)
				or tab.widget_definitions
			if type(widget_defs) == "table" then
				for name, def in pairs(widget_defs) do
					ctx:create_widget(name, def)
				end
			end
			if tab.on_enter then
				tab.on_enter(self, ctx)
			end
			set_custom_tab_elements_active(ctx, false)
		end

		local initial = self:_resolve_initial_page()
		self:_select_page(initial)
	end

	function View:_set_toggle(id, value)
		if self._widgets_by_name[id].content.disabled then
			return
		end
		self._current[id] = value
		mod:set(id, value)
		self:_refresh_interaction()
	end

	function View:_finish_page_drags(page)
		for name, widget in pairs(self._widgets_by_name) do
			if
				not page
				or pages[name] == page
				or page == "havoc" and widget == self._havoc_difficulty_slider_widget
			then
				finish_drag(widget)
			end
		end
		if self._modifier_grid and (not page or page == "havoc") then
			for _, widget in ipairs(self._modifier_grid._grid_widgets) do
				finish_drag(widget)
			end
		end
		if self._havoc_conditions_grid and (not page or page == "havoc") then
			local scrollbar = self._havoc_conditions_grid._widgets_by_name.grid_scrollbar
			if scrollbar then
				finish_drag(scrollbar)
			end
		end
		for id, ctx in pairs(self._custom_tab_contexts) do
			if not page or page == id then
				for _, widget in ipairs(ctx.widgets) do
					finish_drag(widget)
				end
			end
		end
	end

	function View:on_exit()
		self:_close_options_popup()
		self:_set_editing_slider(nil)
		self:_finish_page_drags()
		local active_custom = self._custom_tabs_by_id[self._page]
		local active_ctx = self._custom_tab_contexts[self._page]
		if active_custom and active_ctx and active_custom.on_deselect then
			active_custom.on_deselect(self, active_ctx)
		end
		for _, tab in ipairs(self._custom_tabs) do
			local ctx = self._custom_tab_contexts[tab.id]
			if ctx and tab.on_exit then
				tab.on_exit(self, ctx)
			end
		end
		return View.super.on_exit(self)
	end

	function View:destroy()
		self:_destroy_overlay_havoc_badge()
		if self._havoc_difficulty_badge_widget and self._ui_renderer then
			UIWidget.destroy(self._ui_renderer, self._havoc_difficulty_badge_widget)
			self._havoc_difficulty_badge_widget = nil
		end
		DifficultySelector.destroy(self, self._ui_renderer)
		self:_destroy_options_popup()
		self:_destroy_tab_bar()
		return View.super.destroy(self)
	end

	function View:_can_scroll_havoc_conditions()
		if
			self._page ~= "havoc"
			or self._options_popup_open
			or self._selected_setting ~= nil
			or self._editing_slider ~= nil
			or self:_using_pointer_navigation()
		then
			return false
		end
		return self._havoc_conditions_grid ~= nil and (self._havoc_conditions_grid:scroll_length() or 0) > 0
	end

	function View:_select_page(id)
		local prev_id = self._page
		self:_set_editing_slider(nil)
		self:_finish_page_drags(prev_id)
		self:_clear_nav_focus()
		if prev_id ~= id then
			local prev_custom = self._custom_tabs_by_id[prev_id]
			if prev_custom then
				local prev_ctx = self._custom_tab_contexts[prev_id]
				if prev_ctx then
					set_custom_tab_elements_active(prev_ctx, false)
					if prev_custom.on_deselect then
						prev_custom.on_deselect(self, prev_ctx)
					end
				end
			end
		end

		self._page = id
		mod:set("last_opened_tab", id)
		self:_set_exclusive_focus_on_setting(nil)
		self._nav_index = 1

		local selected_index
		for i, name in ipairs(self._tabs) do
			local tab = self._widgets_by_name["tab_" .. name]
			local is_selected = name == id
			tab.content.hotspot.is_selected = is_selected
			if is_selected then
				selected_index = i
			end
		end
		self:_layout_tabs(selected_index, prev_id == nil)

		self._modifier_grid:set_visibility(id == "havoc")
		self._modifier_grid:set_handle_grid_navigation(false)
		if self._havoc_conditions_grid then
			self._havoc_conditions_grid:set_visibility(id == "havoc")
			self._havoc_conditions_grid:set_handle_grid_navigation(false)
		end

		local next_custom = self._custom_tabs_by_id[id]
		local rect = settings.unavailable_rects[id]
			or (next_custom and next_custom.unavailable_rect)
			or { 786, 942, 347, 54 }
		self:_set_scenegraph_position("unavailable", rect[1], rect[2])
		self:_set_scenegraph_size("unavailable", rect[3], rect[4])

		if next_custom then
			local next_ctx = self._custom_tab_contexts[id]
			if next_ctx then
				set_custom_tab_elements_active(next_ctx, true)
				if prev_id ~= id and next_custom.on_select then
					next_custom.on_select(self, next_ctx)
				end
			end
		end
		self:_refresh_interaction()
	end

	function View:_refresh_interaction()
		local widgets, sel, editing = self._widgets_by_name, self._selected_setting, self._editing_slider
		local modal = sel ~= nil or editing ~= nil or self._options_popup_open == true
		local single, timer = self._current.exp_zones == 1, self._current.exp_timer
		local env = self._current.exp_env or {}
		local locked = {
			exp_daytime = table.find(env, "storm") ~= nil,
			exp_store = single,
			exp_free = single,
			exp_final_extract = single,
			exp_time = not timer,
			exp_bonus = single or not timer,
		}

		for id, widget in pairs(self._dropdown_widgets) do
			local c = widget.content
			c.entry.locked = locked[id]
			disable_setting(c, locked[id] or #c.options == 0 or (sel ~= nil and sel ~= widget) or editing ~= nil)
		end
		for id in pairs(settings.exp_sliders) do
			local widget = widgets[id]
			disable_setting(widget.content, locked[id] or (modal and editing ~= widget))
		end
		for id in pairs(settings.exp_toggles) do
			local c = widgets[id].content
			c.checked = self._current[id] == true
			disable_setting(c, locked[id] or modal)
		end

		DifficultySelector.set_disabled(self, modal)

		for _, id in ipairs({ "havoc_modifier_lock", "havoc_randomize", "havoc_difficulty_slider" }) do
			local widget = widgets[id]
			disable_setting(widget.content, modal and editing ~= widget)
		end
		self._modifier_grid:disable_input(self._page ~= "havoc" or modal)
		if self._havoc_conditions_grid then
			self._havoc_conditions_grid:disable_input(self._page ~= "havoc" or modal)
		end
	end

	function View:update(dt, t, input)
		local effective_input = self._input_disabled and input:null_service() or input
		self:_update_navigation_input(effective_input)
		if self._nav_index then
			if self:_update_options_popup(effective_input) then
				return View.super.update(self, dt, t, input)
			end
			self:_update_tab_bar_scroll(dt, effective_input)

			local before = self._selected_setting
			for id, w in pairs(self._dropdown_widgets) do
				if pages[id] == self._page then
					Dropdown.update(self, w, effective_input)
				end
			end
			self._consumed_menu_input = before ~= nil
			self._eat_click = before ~= nil and self._selected_setting == nil

			if self._page == "expedition" then
				for id in pairs(settings.exp_sliders) do
					blueprints.havoc_difficulty_slider.update(self, self._widgets_by_name[id], effective_input, dt, t)
				end
			elseif self._page == "havoc" then
				blueprints.havoc_difficulty_slider.update(
					self,
					self._havoc_difficulty_slider_widget,
					effective_input,
					dt,
					t
				)
			end

			local custom_tab = self._custom_tabs_by_id[self._page]
			if custom_tab and custom_tab.update then
				custom_tab.update(self, self._custom_tab_contexts[self._page], dt, t, effective_input)
			end

			local unavailable = not mod.can_start_game()
			local modal = self._selected_setting ~= nil or self._editing_slider ~= nil
			self._widgets_by_name.unavailable.visible = unavailable
				and (not custom_tab or not not custom_tab.show_unavailable)
			for id in pairs(STARTS) do
				local missing_campaign = id == "campaign_start"
					and not mod.settings.campaigns.get_chapter(self._current.campaign_name, self._current.campaign_mission)
				self._widgets_by_name[id].content.hotspot.disabled = unavailable or modal or not not missing_campaign
			end

			local pointer_nav = self:_using_pointer_navigation()
			local can_cond_rs = self:_can_scroll_havoc_conditions()
			if self._modifier_grid then
				local mod_sb = self._modifier_grid:grid_scrollbar()
				if mod_sb then
					mod_sb.content.enable_gamepad_scrolling = false
					mod_sb.content.selected = false
					local scroll_length = self._modifier_grid:scroll_length()
					mod_sb.content.scroll_amount = scroll_length > 0 and 120 / scroll_length or 0
				end
			end
			if self._havoc_conditions_grid then
				local cond_sb = self._havoc_conditions_grid:grid_scrollbar()
				if cond_sb then
					cond_sb.content.enable_gamepad_scrolling = can_cond_rs
					cond_sb.content.gamepad_axis_name = "navigate_controller_right"
					cond_sb.content.selected = can_cond_rs
					local scroll_length = self._havoc_conditions_grid:scroll_length()
					local step = pointer_nav and 120 or 80
					cond_sb.content.scroll_amount = scroll_length > 0 and step / scroll_length or 0
				end
			end
		end
		return View.super.update(self, dt, t, input)
	end

	function View:_draw_widgets(dt, t, input, renderer)
		local actual_input = renderer.input_service
		if self._eat_click or self._options_popup_open or not self:_using_pointer_navigation() then
			renderer.input_service = input:null_service()
		end
		local tab_widgets = self._tab_widget_names or {}
		local editing = self._editing_slider
		for _, w in ipairs(self._widgets) do
			if
				w.name ~= "option_tooltip"
				and w.name ~= "slider_overlay"
				and w ~= editing
				and not tab_widgets[w.name]
				and (not pages[w.name] or pages[w.name] == self._page)
			then
				UIWidget.draw(w, renderer)
			end
		end
		DifficultySelector.draw(self, renderer)
		if self._page == "havoc" and self._havoc_difficulty_badge_widget then
			if editing ~= self._havoc_difficulty_slider_widget then
				UIWidget.draw(self._havoc_difficulty_badge_widget, renderer)
				UIWidget.draw(self._havoc_difficulty_slider_widget, renderer)
			end
		end
		local custom_tab = self._custom_tabs_by_id[self._page]
		if custom_tab then
			local ctx = self._custom_tab_contexts[self._page]
			if ctx then
				for _, w in ipairs(ctx.widgets) do
					UIWidget.draw(w, renderer)
				end
				if custom_tab.draw then
					custom_tab.draw(self, ctx, dt, t, renderer.input_service, renderer)
				end
			end
		end
		renderer.input_service = actual_input
	end

	function View:_draw_slider_overlay(dt, t, input)
		local editing = self._editing_slider
		if not editing then
			return
		end
		local gui_renderer = self._page == "havoc" and self._modifier_grid and self._modifier_grid._ui_grid_renderer
			or self._tab_gui_renderer
		if not gui_renderer then
			return
		end

		local null_input = input:null_service()
		UIRenderer.begin_pass(gui_renderer, self._ui_scenegraph, null_input, dt, self._render_settings)
		UIWidget.draw(self._widgets_by_name.slider_overlay, gui_renderer)

		if editing.solo_grid_index and self._modifier_grid then
			UIRenderer.end_pass(gui_renderer)
			UIRenderer.begin_pass(
				gui_renderer,
				self._modifier_grid._ui_scenegraph,
				null_input,
				dt,
				self._render_settings
			)
			local prev_z = editing.offset[3]
			editing.offset[3] = 160
			UIWidget.draw(editing, gui_renderer)
			editing.offset[3] = prev_z
			UIRenderer.end_pass(gui_renderer)
		else
			if editing == self._havoc_difficulty_slider_widget and self._havoc_difficulty_badge_widget then
				local badge = self:_ensure_overlay_havoc_badge()
				if badge then
					local badge_z = badge.offset[3]
					badge.offset[3] = 80
					UIWidget.draw(badge, gui_renderer)
					badge.offset[3] = badge_z
				end
			end
			local prev_z = editing.offset[3]
			editing.offset[3] = 80
			UIWidget.draw(editing, gui_renderer)
			editing.offset[3] = prev_z
			UIRenderer.end_pass(gui_renderer)
		end
	end

	function View:draw(dt, t, input, layer)
		View.super.draw(self, dt, t, input, layer)
		self:_draw_tab_bar(dt, t, input)
		self:_draw_slider_overlay(dt, t, input)
		-- Use the grid renderer on Havoc so menus and tooltips draw above its masked entries.
		local renderer = self._page == "havoc" and self._modifier_grid and self._modifier_grid._ui_grid_renderer
			or self._ui_renderer
		if not renderer then
			return
		end
		local widget_input = (
			self._eat_click
			or self._input_disabled
			or self._options_popup_open
			or not self:_using_pointer_navigation()
		)
				and input:null_service()
			or input
		UIRenderer.begin_pass(renderer, self._ui_scenegraph, widget_input, dt, self._render_settings)
		for _, id in ipairs(settings.dropdown_all_ids) do
			if pages[id] == self._page then
				UIWidget.draw(self._dropdown_widgets[id], renderer)
			end
		end
		if not self._options_popup_open then
			self:_draw_tooltip(renderer)
		end
		UIRenderer.end_pass(renderer)
		self:_draw_options_popup(dt, t, input)
	end
end
