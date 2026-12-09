local mod = get_mod("CrosshairGenius")
local ViewElementInputLegend = require("scripts/ui/view_elements/view_element_input_legend/view_element_input_legend")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local CleanViewGrid = mod.load_module("views/elements/clean_view_grid")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local NativeDropdown = mod.load_module("views/elements/native_dropdown")
local TextInputUtils = mod.load_module("views/elements/text_input_utils")
local ViewElementComponentPicker = mod.load_module("views/elements/component_picker")
local definitions = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_definitions")
local ComponentList = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_component_list")(definitions)
local Preview = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_preview")(definitions)
local Properties = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_properties")(definitions)
local Navigation = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_navigation")()

local CATEGORY_CROSSHAIR = mod.component_categories.crosshair

local CrosshairGeniusEditorView = class("CrosshairGeniusEditorView", "BaseView")

CrosshairGeniusEditorView._components_for_category = ComponentList.components_for_category
CrosshairGeniusEditorView._root_display_name = ComponentList.root_display_name
CrosshairGeniusEditorView._component = ComponentList.component
CrosshairGeniusEditorView._component_display_name = ComponentList.component_display_name
CrosshairGeniusEditorView._selection_matches = ComponentList.selection_matches
CrosshairGeniusEditorView._component_grid_layout = ComponentList.component_grid_layout
CrosshairGeniusEditorView._scroll_to_component = ComponentList.scroll_to_component
CrosshairGeniusEditorView._present_component_grid = ComponentList.present_component_grid
CrosshairGeniusEditorView._on_component_grid_pressed = ComponentList.on_component_grid_pressed
CrosshairGeniusEditorView._select_root = ComponentList.select_root
CrosshairGeniusEditorView._select_component = ComponentList.select_component
CrosshairGeniusEditorView._add_component_entry = ComponentList.add_component_entry
CrosshairGeniusEditorView._delete_component = ComponentList.delete_component
CrosshairGeniusEditorView._confirm_delete_component = ComponentList.confirm_delete_component
CrosshairGeniusEditorView._refresh_after_component_delete = ComponentList.refresh_after_component_delete

CrosshairGeniusEditorView._property_title = Properties.property_title
CrosshairGeniusEditorView._text_property_entry = Properties.text_property_entry
CrosshairGeniusEditorView._boolean_property_entry = Properties.boolean_property_entry
CrosshairGeniusEditorView._number_property_entry = Properties.number_property_entry
CrosshairGeniusEditorView._property_entry = Properties.property_entry
CrosshairGeniusEditorView._category_property_context = Properties.category_property_context
CrosshairGeniusEditorView._component_base_property_context = Properties.component_base_property_context
CrosshairGeniusEditorView._component_property_context = Properties.component_property_context
CrosshairGeniusEditorView._property_grid_layout = Properties.property_grid_layout
CrosshairGeniusEditorView._present_properties = Properties.present_properties
CrosshairGeniusEditorView._on_property_changed = Properties.on_property_changed
CrosshairGeniusEditorView._release_selected_widget_in_grid = Properties._release_selected_widget_in_grid
CrosshairGeniusEditorView.set_exclusive_focus_on_grid_widget = Properties.set_exclusive_focus_on_grid_widget
CrosshairGeniusEditorView.is_color_picker_active_for = Properties.is_color_picker_active_for
CrosshairGeniusEditorView.show_color_picker = Properties.show_color_picker
CrosshairGeniusEditorView.update_color_widget_preview = Properties.update_color_widget_preview
CrosshairGeniusEditorView.close_color_picker = Properties.close_color_picker

CrosshairGeniusEditorView._setup_preview_backgrounds = Preview.setup_preview_backgrounds
CrosshairGeniusEditorView._set_preview_background = Preview.set_preview_background
CrosshairGeniusEditorView._cycle_preview_background = Preview.cycle_preview_background
CrosshairGeniusEditorView._rebuild_preview = Preview.rebuild_preview
CrosshairGeniusEditorView._sync_state_slider_widget = Preview.sync_state_slider_widget
CrosshairGeniusEditorView._set_preview_spread = Preview.set_preview_spread
CrosshairGeniusEditorView._create_state_slider = Preview.create_state_slider
CrosshairGeniusEditorView._present_state_grid = Preview.present_state_grid
CrosshairGeniusEditorView._setup_state_grid = Preview.setup_state_grid
CrosshairGeniusEditorView._on_state_changed = Preview.on_state_changed
CrosshairGeniusEditorView._refresh_preview_state = Preview.refresh_preview_state

CrosshairGeniusEditorView._is_editing_control = Navigation.is_editing_control
CrosshairGeniusEditorView._is_name_input_focused = Navigation.is_name_input_focused
CrosshairGeniusEditorView._init_editor_navigation = Navigation.init_editor_navigation
CrosshairGeniusEditorView._resolve_valid_nav_target = Navigation._resolve_valid_nav_target
CrosshairGeniusEditorView._sync_editor_nav_focus = Navigation.sync_editor_nav_focus
CrosshairGeniusEditorView._set_editor_nav_target = Navigation._set_editor_nav_target
CrosshairGeniusEditorView._remembered_entry_in_grid = Navigation._remembered_entry_in_grid
CrosshairGeniusEditorView._move_editor_nav_focus = Navigation._move_editor_nav_focus
CrosshairGeniusEditorView._handle_editor_navigation_input = Navigation.handle_editor_navigation_input

CrosshairGeniusEditorView.init = function (self, settings, context)
	self._document = context and context.document
	self._on_exit_callback = context and context.on_exit

	if not self._document then
		mod:error("Crosshair editor was opened without a document.")
	end

	CrosshairGeniusEditorView.super.init(self, definitions, settings, context)
	self._ui_renderer.render_pass_flag = "render_pass"
	self._ui_renderer.base_render_pass = "to_screen"
	self._pass_draw = false
end

CrosshairGeniusEditorView.ui_renderer = function (self)
	return self._ui_renderer
end

CrosshairGeniusEditorView.has_active_overlay = function (self)
	return self._component_picker ~= nil or self._color_picker ~= nil or self._dropdown_menu ~= nil
end

CrosshairGeniusEditorView.can_legend_cycle_preview_bg = function (self)
	return not self._using_cursor_navigation and not self._pending_restore_input
		and not self:has_active_overlay() and not self:_is_editing_control()
end

CrosshairGeniusEditorView.can_legend_add_component = function (self)
	return not self._using_cursor_navigation and not self._pending_restore_input
		and not self:has_active_overlay() and not self:_is_editing_control() and self._selection ~= nil
end

CrosshairGeniusEditorView.can_legend_delete_component = function (self)
	return not self._using_cursor_navigation and not self._pending_restore_input
		and not self:has_active_overlay() and not self:_is_editing_control()
		and self._selection ~= nil and self._selection.kind == "component"
end

CrosshairGeniusEditorView.on_enter = function (self)
	CrosshairGeniusEditorView.super.on_enter(self)

	self:_setup_input_legend()
	self:_setup_editor()
end

CrosshairGeniusEditorView._setup_input_legend = function (self)
	self._input_legend_element = self:_add_element(ViewElementInputLegend, "crosshair_genius_editor_input_legend", 100)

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

CrosshairGeniusEditorView._sync_grid_input_states = function (self)
	local overlay_open = self:has_active_overlay()
	local grids = {
		self._component_grid,
		self._state_grid,
		self._property_grid,
	}

	for i = 1, #grids do
		local grid = grids[i]

		if grid then
			grid:disable_input(overlay_open)
			grid:set_handle_grid_navigation(false)
		end
	end

	local name_widget = self._widgets_by_name and self._widgets_by_name.crosshair_genius_editor_name_input

	if name_widget and name_widget.content and name_widget.content.hotspot then
		name_widget.content.hotspot.disabled = overlay_open
	end

	if self._widgets_by_name then
		local bg_disabled = overlay_open or not self._using_cursor_navigation

		for i = 1, #definitions.preview_background_colors do
			local bg_widget = self._widgets_by_name["crosshair_genius_editor_preview_background_" .. i]

			if bg_widget and bg_widget.content and bg_widget.content.hotspot then
				bg_widget.content.hotspot.disabled = bg_disabled
			end
		end
	end

	self:_sync_editor_nav_focus()
end

CrosshairGeniusEditorView._set_grids_input_disabled = function (self, disabled)
	if disabled then
		local grids = {
			self._component_grid,
			self._state_grid,
			self._property_grid,
		}

		for i = 1, #grids do
			if grids[i] then
				grids[i]:disable_input(true)
			end
		end

		local name_widget = self._widgets_by_name and self._widgets_by_name.crosshair_genius_editor_name_input

		if name_widget and name_widget.content then
			if name_widget.content.is_writing then
				TextInputUtils.finish_editing(name_widget.content)
				self:_commit_crosshair_name()
				self._name_was_writing = false
			end
			if name_widget.content.hotspot then
				name_widget.content.hotspot.disabled = true
			end
		end

		if self._widgets_by_name then
			for i = 1, #definitions.preview_background_colors do
				local bg_widget = self._widgets_by_name["crosshair_genius_editor_preview_background_" .. i]

				if bg_widget and bg_widget.content and bg_widget.content.hotspot then
					bg_widget.content.hotspot.disabled = true
				end
			end
		end

		return
	end

	self:_sync_grid_input_states()
end

CrosshairGeniusEditorView._on_navigation_input_changed = function (self)
	CrosshairGeniusEditorView.super._on_navigation_input_changed(self)
	self:_sync_grid_input_states()
end

CrosshairGeniusEditorView._handle_input = function (self, input_service, dt, t)
	CrosshairGeniusEditorView.super._handle_input(self, input_service, dt, t)
	self:_handle_editor_navigation_input(input_service)
end

CrosshairGeniusEditorView._setup_editor = function (self)
	if not self._document then
		return
	end

	local widgets_by_name = self._widgets_by_name
	local name_input = widgets_by_name.crosshair_genius_editor_name_input
	local crosshair_data = self._document:data()

	self:_update_name_layout()
	name_input.content.input_text = crosshair_data.display_name
	name_input.content.display_text = crosshair_data.display_name
	name_input.content.hotspot.use_is_focused = true
	self._committed_crosshair_name = crosshair_data.display_name
	self._name_was_writing = false

	self._preview_state = mod.runtime_context.default_preview_state()

	self:_setup_preview_backgrounds()
	self:_setup_component_grid()
	self:_setup_state_grid()
	self:_setup_property_grid()
	self:_rebuild_preview()
	self._preview_context = mod.runtime_context.create()
	self._preview_hit_indicator_dirty = true
	self:_init_editor_navigation()
	self:_sync_grid_input_states()

	local components = self:_components_for_category(CATEGORY_CROSSHAIR)

	if #components > 0 then
		self:_select_component(CATEGORY_CROSSHAIR, components[1])
	else
		self:_select_root(CATEGORY_CROSSHAIR)
	end
end

CrosshairGeniusEditorView.open_dropdown_for_grid_widget = function (self, grid_element, widget, entry, on_updated)
	if self._component_picker or self._color_picker then
		return
	end
	if self._dropdown_menu then
		self:close_dropdown_menu()
	end

	local pivot_pos = grid_element:scenegraph_world_position("grid_content_pivot")
	local widget_offset = widget.offset or { 0, 0, 0 }
	local content = widget.content
	local x = pivot_pos[1] + widget_offset[1] + (content.trigger_x or 0)
	local y = pivot_pos[2] + widget_offset[2]
	local width = content.trigger_width or 220
	local height = content.trigger_height or 44

	self:_set_grids_input_disabled(true)
	ModalHelpers.set_view_can_exit(self, false, false)

	self._dropdown_menu = self:_add_element(
		NativeDropdown.OverlayClass,
		"crosshair_genius_editor_dropdown",
		ModalHelpers.OVERLAY_LAYER_DROPDOWN,
		{
			x = x,
			y = y,
			width = width,
			trigger_height = height,
			multi = entry.multi == true,
			empty_text = entry.empty_text,
			options = entry.options or {},
			value = entry.get_value and entry.get_value() or nil,
			values = entry.get_values and entry.get_values() or nil,
			on_change = function (val)
				if entry.on_activated then
					entry.on_activated(val)
				end
				if on_updated then
					on_updated(val)
				end

				self._preview_hit_indicator_dirty = true
			end,
			on_close = callback(self, "close_dropdown_menu"),
		}
	)
end

CrosshairGeniusEditorView.close_dropdown_menu = function (self)
	if not self._dropdown_menu then
		return
	end

	self:_remove_element("crosshair_genius_editor_dropdown")
	self._dropdown_menu = nil
	self._pending_restore_input = true
	self:set_can_exit(true, true)
end

CrosshairGeniusEditorView._open_component_picker = function (self, category_id)
	if self:has_active_overlay() then
		return
	end

	self._pending_component_category_id = category_id or (self._selection and self._selection.category_id) or CATEGORY_CROSSHAIR
	self:_set_grids_input_disabled(true)

	self._component_picker = self:_add_element(
		ViewElementComponentPicker,
		"crosshair_genius_editor_component_picker",
		ModalHelpers.OVERLAY_LAYER_PICKER,
		{
			mode = "pick",
			on_selected = callback(self, "_on_component_picked"),
			on_close = callback(self, "_close_component_picker"),
		}
	)
	ModalHelpers.set_view_can_exit(self, false, false)
end

CrosshairGeniusEditorView._on_component_picked = function (self, entry)
	self._pending_add_component_entry = entry
end

CrosshairGeniusEditorView._close_component_picker = function (self)
	if not self._component_picker then
		return
	end

	self:_remove_element("crosshair_genius_editor_component_picker")
	self._component_picker = nil
	self._pending_restore_input = true
	self:set_can_exit(true, true)
end

CrosshairGeniusEditorView._on_legend_cycle_preview_bg = function (self)
	if self:can_legend_cycle_preview_bg() then
		self:_cycle_preview_background()
	end
end

CrosshairGeniusEditorView._on_legend_add_component = function (self)
	if self:can_legend_add_component() then
		self:_open_component_picker(self._selection.category_id)
	end
end

CrosshairGeniusEditorView._on_legend_delete_component = function (self)
	if self:can_legend_delete_component() then
		self:_confirm_delete_component(self._selection.category_id, self._selection.component_data)
	end
end

CrosshairGeniusEditorView._update_name_layout = function (self)
	local label_widget = self._widgets_by_name.crosshair_genius_editor_name_label
	local label_style = label_widget.style.text
	local label_width = UIRenderer.text_size(self._ui_renderer, label_widget.content.text, label_style.font_type, label_style.font_size)
	local layout = definitions.name_layout
	local padded_label_width = math.ceil(label_width + layout.horizontal_padding * 2)
	local input_width = layout.workspace_width - padded_label_width - layout.input_right_margin

	self:_set_scenegraph_size("crosshair_genius_editor_name_label", padded_label_width)
	self:_set_scenegraph_position("crosshair_genius_editor_name_input", padded_label_width)
	self:_set_scenegraph_size("crosshair_genius_editor_name_input", input_width)
end

CrosshairGeniusEditorView._setup_component_grid = function (self)
	self._component_grid = self:_add_element(
		CleanViewGrid,
		"crosshair_genius_editor_component_grid",
		86,
		definitions.component_grid_settings,
		"crosshair_genius_editor_component_grid_pivot"
	)
	self._component_grid:set_visibility(true)
	self:_present_component_grid()
end

CrosshairGeniusEditorView._setup_property_grid = function (self)
	self._property_grid = self:_add_element(
		CleanViewGrid,
		"crosshair_genius_editor_property_grid",
		86,
		definitions.property_grid_settings,
		"crosshair_genius_editor_property_grid_pivot"
	)
	self._property_grid:set_visibility(true)
end

CrosshairGeniusEditorView._set_name_input_text = function (self, value)
	local content = self._widgets_by_name.crosshair_genius_editor_name_input.content

	TextInputUtils.reset_input_text(content, value)
end

CrosshairGeniusEditorView._commit_crosshair_name = function (self)
	local content = self._widgets_by_name.crosshair_genius_editor_name_input.content

	TextInputUtils.restore_selected_text(content)

	local value = content.input_text or ""
	local trimmed_value = mod.utils.trimmed(value)

	if trimmed_value == "" or not self._document:rename_crosshair(value) then
		self:_set_name_input_text(self._committed_crosshair_name)

		return
	end

	self._committed_crosshair_name = value
end

CrosshairGeniusEditorView.update = function (self, dt, t, input_service)
	if self._pending_restore_input then
		self._pending_restore_input = false

		if not self:has_active_overlay() then
			self:_set_grids_input_disabled(false)
		end
	end

	if self._document then
		if self._pending_add_component_entry then
			local entry = self._pending_add_component_entry
			local category_id = self._pending_component_category_id

			self._pending_add_component_entry = nil
			self._pending_component_category_id = nil
			self:_add_component_entry(entry, category_id)
		end

		local pending_component_delete_refresh = self._pending_component_delete_refresh

		if pending_component_delete_refresh then
			self._pending_component_delete_refresh = nil
			self:_refresh_after_component_delete(pending_component_delete_refresh)
		end

		if self._pending_properties_refresh then
			self._pending_properties_refresh = false
			self:_present_properties()
		end

		if self._preview_hit_indicator_dirty then
			self:_refresh_preview_state()
		end

		if self._pending_state_grid_refresh then
			self._pending_state_grid_refresh = false
			self:_present_state_grid()
		end
	end

	local pass_input, pass_draw = CrosshairGeniusEditorView.super.update(self, dt, t, input_service)

	if not self._document then
		return pass_input, pass_draw
	end

	local modal_open = self:has_active_overlay()
	local name_content = self._widgets_by_name.crosshair_genius_editor_name_input.content
	local name_input_result

	if input_service and not modal_open and not self._pending_restore_input then
		name_input_result = TextInputUtils.update_state(name_content, input_service, self:_is_name_input_focused())
	end
	if name_input_result == "cancelled" then
		self:_set_name_input_text(self._committed_crosshair_name)
	elseif self._name_was_writing and not name_content.is_writing then
		self:_commit_crosshair_name()
	end

	self._name_was_writing = name_content.is_writing

	if self._preview_hit_indicator_dirty then
		self:_refresh_preview_state()
	end
	self._preview_renderer:update(self._widgets_by_name.crosshair_genius_editor_preview_crosshair, self._preview_context)

	return pass_input, pass_draw
end

CrosshairGeniusEditorView.draw = function (self, dt, t, input_service, layer)
	if self._ui_renderer then
		UIRenderer.clear_render_pass_queue(self._ui_renderer)
		UIRenderer.add_render_pass(self._ui_renderer, 1, "to_screen", false)
	end

	local draw_input = self._pending_restore_input and input_service and input_service:null_service() or input_service

	CrosshairGeniusEditorView.super.draw(self, dt, t, draw_input, layer)
end

CrosshairGeniusEditorView.on_exit = function (self)
	self._destroyed = true

	ModalHelpers.dismiss_popup(self._delete_popup_id)
	self._delete_popup_id = nil

	if Window and Window.set_clip_cursor then
		Window.set_clip_cursor(false)
	end

	if self._document and self._widgets_by_name then
		local name_widget = self._widgets_by_name.crosshair_genius_editor_name_input

		if name_widget and name_widget.content and name_widget.content.is_writing then
			TextInputUtils.finish_editing(name_widget.content)
			self:_commit_crosshair_name()
			self._name_was_writing = false
		end
	end

	local preview_name = "crosshair_genius_editor_preview_crosshair"
	local preview_widget = self._widgets_by_name and self._widgets_by_name[preview_name]

	if preview_widget then
		if self._widgets then
			for i = 1, #self._widgets do
				if self._widgets[i] == preview_widget then
					table.remove(self._widgets, i)

					break
				end
			end
		end

		self._widgets_by_name[preview_name] = nil

		if self._ui_renderer then
			UIWidget.destroy(self._ui_renderer, preview_widget)
		end
	end

	self._preview_renderer = nil
	self._selected_settings_widget = nil

	CrosshairGeniusEditorView.super.on_exit(self)

	local on_exit = self._on_exit_callback

	self._on_exit_callback = nil

	if on_exit then
		on_exit()
	end
end

CrosshairGeniusEditorView._on_back_pressed = function (self)
	if self._dropdown_menu then
		self:close_dropdown_menu()

		return
	end
	if self._component_picker then
		self:_close_component_picker()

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

	local selected_widget = self._selected_settings_widget

	if selected_widget then
		if selected_widget.content.is_writing then
			selected_widget.content.cancel_editing_requested = true
		else
			self:set_exclusive_focus_on_grid_widget(nil)
		end

		return
	end

	local name_content = self._widgets_by_name.crosshair_genius_editor_name_input.content

	if name_content.is_writing then
		TextInputUtils.finish_editing(name_content)
		self:_set_name_input_text(self._committed_crosshair_name)
		self._name_was_writing = false

		return
	end

	Managers.ui:close_view(self.view_name)
end

return CrosshairGeniusEditorView
