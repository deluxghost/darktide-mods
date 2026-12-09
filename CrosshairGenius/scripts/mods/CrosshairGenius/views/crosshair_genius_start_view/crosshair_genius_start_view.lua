local mod = get_mod("CrosshairGenius")
local InputDevice = require("scripts/managers/input/input_device")
local ViewElementInputLegend = require("scripts/ui/view_elements/view_element_input_legend/view_element_input_legend")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local TextInputUtils = mod.load_module("views/elements/text_input_utils")
local ViewElementComponentPicker = mod.load_module("views/elements/component_picker")
local ViewElementCrosshairPicker = mod.load_module("views/elements/crosshair_picker")
local definitions = mod.load_module("views/crosshair_genius_start_view/crosshair_genius_start_view_definitions")
local CROSSHAIR_GENIUS_EDITOR_VIEW_NAME = "crosshair_genius_editor_view"
local CROSSHAIR_GENIUS_RULES_VIEW_NAME = "crosshair_genius_rules_view"

local CrosshairGeniusStartView = class("CrosshairGeniusStartView", "BaseView")

CrosshairGeniusStartView.init = function (self, settings, context)
	CrosshairGeniusStartView.super.init(self, definitions, settings, context)
	self._pass_draw = false
end

CrosshairGeniusStartView.ui_renderer = function (self)
	return self._ui_renderer
end

CrosshairGeniusStartView.on_enter = function (self)
	CrosshairGeniusStartView.super.on_enter(self)

	self:_setup_input_legend()
	self:_setup_button_callbacks()
	self:_setup_name_dialog()
end

CrosshairGeniusStartView.on_exit = function (self)
	self._destroyed = true
	self._pending_reopen_manager_document = nil

	CrosshairGeniusStartView.super.on_exit(self)
end

CrosshairGeniusStartView._setup_input_legend = function (self)
	self._input_legend_element = self:_add_element(ViewElementInputLegend, "crosshair_genius_input_legend", 100)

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

CrosshairGeniusStartView._has_active_modal = function (self)
	return self._name_dialog_visible or self._crosshair_picker ~= nil or self._component_picker ~= nil
end

CrosshairGeniusStartView._set_navigation_buttons_disabled = function (self, disabled)
	for i = 1, #self._navigation_buttons do
		self._navigation_buttons[i].content.hotspot.disabled = disabled
	end
end

CrosshairGeniusStartView._setup_name_dialog = function (self)
	local widgets = self._widgets_by_name

	widgets.crosshair_genius_name_dialog_confirm.content.hotspot.pressed_callback = callback(self, "_confirm_create_crosshair")
	widgets.crosshair_genius_name_dialog_cancel.content.hotspot.pressed_callback = callback(self, "_close_name_dialog")

	self:_set_name_dialog_visible(false)
end

CrosshairGeniusStartView._set_name_dialog_visible = function (self, visible)
	local was_visible = self._name_dialog_visible == true

	self._name_dialog_visible = visible

	for i = 1, #definitions.name_dialog_widget_names do
		self._widgets_by_name[definitions.name_dialog_widget_names[i]].content.visible = visible
	end

	if visible then
		self._pending_reenable_nav = false
		self:_set_navigation_buttons_disabled(true)
	elseif was_visible then
		-- Defer re-enabling until next frame so the dialog button click cannot
		-- fall through to the underlying navigation tiles on the same frame.
		self._pending_reenable_nav = true
		self:_set_navigation_buttons_disabled(true)
	else
		self._pending_reenable_nav = false
		self:_set_navigation_buttons_disabled(false)
	end

	ModalHelpers.set_view_can_exit(self, not visible, not visible)
end

CrosshairGeniusStartView._set_dialog_input_text = function (self, value)
	local content = self._widgets_by_name.crosshair_genius_name_dialog_input.content

	TextInputUtils.reset_input_text(content, value)
	content.is_writing = false
	content.hotspot.use_is_focused = true
end

CrosshairGeniusStartView._set_name_dialog_focus = function (self, index)
	self._name_dialog_focus_index = index

	local widget_names = {
		"crosshair_genius_name_dialog_input",
		"crosshair_genius_name_dialog_confirm",
		"crosshair_genius_name_dialog_cancel",
	}

	for i = 1, #widget_names do
		local hotspot = self._widgets_by_name[widget_names[i]].content.hotspot
		local focused = i == index

		hotspot.is_focused = focused
		hotspot.is_selected = focused
	end
end

CrosshairGeniusStartView._open_name_dialog = function (self)
	local default_name = mod:localize("crosshair_genius_default_crosshair_name")
	local suggested_name = mod.crosshair_catalog:suggest_name(default_name)

	self:_set_dialog_input_text(suggested_name)
	self._name_dialog_pre_edit_text = suggested_name
	self._name_dialog_was_writing = false
	self._name_dialog_ignore_input_frame = true
	self:_set_name_dialog_visible(true)
	self._widgets_by_name.crosshair_genius_name_dialog_input.content.hotspot.disabled = true
	self:_set_name_dialog_focus(self._using_cursor_navigation and nil or 1)
end

CrosshairGeniusStartView._close_name_dialog = function (self)
	if not self._name_dialog_visible then
		return
	end

	local content = self._widgets_by_name.crosshair_genius_name_dialog_input.content

	TextInputUtils.finish_editing(content)
	self._name_dialog_was_writing = false
	self._name_dialog_ignore_input_frame = false
	self:_set_name_dialog_focus(nil)
	self:_set_name_dialog_visible(false)
end

CrosshairGeniusStartView._open_editor_for_document = function (self, document, on_exit)
	if not document then
		return
	end

	if not Managers.ui:view_active(CROSSHAIR_GENIUS_EDITOR_VIEW_NAME) and not Managers.ui:view_instance(CROSSHAIR_GENIUS_EDITOR_VIEW_NAME) then
		Managers.ui:open_view(
			CROSSHAIR_GENIUS_EDITOR_VIEW_NAME,
			nil,
			nil,
			nil,
			nil,
			{
				document = document,
				on_exit = on_exit,
			}
		)
	end
end

CrosshairGeniusStartView._confirm_create_crosshair = function (self)
	local input = self._widgets_by_name.crosshair_genius_name_dialog_input.content

	TextInputUtils.restore_selected_text(input)

	local name = input.input_text or ""
	local trimmed_name = string.gsub(name, "^%s*(.-)%s*$", "%1")

	if trimmed_name == "" then
		return
	end

	local document, create_error = mod.crosshair_catalog:create_user(name)

	if not document then
		mod:error("%s", string.format("Failed to create user crosshair: %s", tostring(create_error)))
		mod:notify(mod:localize("crosshair_genius_save_failed"))

		return
	end

	self:_close_name_dialog()
	self:_open_editor_for_document(document)
end

CrosshairGeniusStartView._open_crosshair_manager = function (self, preferred_document)
	if self:_has_active_modal() then
		return
	end

	self._crosshair_picker = self:_add_element(
		ViewElementCrosshairPicker,
		"crosshair_genius_start_crosshair_picker",
		ModalHelpers.OVERLAY_LAYER_PICKER,
		{
			mode = "manage",
			preferred_document = preferred_document,
			on_edit = callback(self, "_on_manage_edit_crosshair"),
			on_close = callback(self, "_close_crosshair_manager"),
		}
	)
	self:_set_navigation_buttons_disabled(true)
	ModalHelpers.set_view_can_exit(self, false, false)
end

CrosshairGeniusStartView._on_manage_edit_crosshair = function (self, document)
	self:_close_crosshair_manager()
	self:_open_editor_for_document(document, function ()
		if not self._destroyed then
			self._pending_reopen_manager_document = document
		end
	end)
end

CrosshairGeniusStartView._close_crosshair_manager = function (self)
	if not self._crosshair_picker then
		return
	end

	self:_remove_element("crosshair_genius_start_crosshair_picker")
	self._crosshair_picker = nil
	self._pending_reenable_nav = true
	self:set_can_exit(true, true)
end

CrosshairGeniusStartView._open_component_library = function (self)
	if self:_has_active_modal() then
		return
	end

	self._component_picker = self:_add_element(
		ViewElementComponentPicker,
		"crosshair_genius_start_component_picker",
		ModalHelpers.OVERLAY_LAYER_PICKER,
		{
			mode = "library",
			on_close = callback(self, "_close_component_library"),
		}
	)
	self:_set_navigation_buttons_disabled(true)
	ModalHelpers.set_view_can_exit(self, false, false)
end

CrosshairGeniusStartView._close_component_library = function (self)
	if not self._component_picker then
		return
	end

	self:_remove_element("crosshair_genius_start_component_picker")
	self._component_picker = nil
	self._pending_reenable_nav = true
	self:set_can_exit(true, true)
end

CrosshairGeniusStartView._setup_button_callbacks = function (self)
	local widgets_by_name = self._widgets_by_name

	widgets_by_name.crosshair_genius_create_button.content.hotspot.pressed_callback = callback(self, "cb_on_create_crosshair_pressed")
	widgets_by_name.crosshair_genius_manage_button.content.hotspot.pressed_callback = callback(self, "cb_on_manage_crosshairs_pressed")
	widgets_by_name.crosshair_genius_components_button.content.hotspot.pressed_callback = callback(self, "cb_on_component_library_pressed")
	widgets_by_name.crosshair_genius_rules_button.content.hotspot.pressed_callback = callback(self, "cb_on_crosshair_rules_pressed")

	self._navigation_buttons = {
		widgets_by_name.crosshair_genius_create_button,
		widgets_by_name.crosshair_genius_manage_button,
		widgets_by_name.crosshair_genius_components_button,
		widgets_by_name.crosshair_genius_rules_button,
	}
end

CrosshairGeniusStartView._set_selected_button_index = function (self, index)
	self._selected_button_index = index

	for i = 1, #self._navigation_buttons do
		local hotspot = self._navigation_buttons[i].content.hotspot
		local is_selected = i == index

		hotspot.is_selected = is_selected
		hotspot.is_focused = is_selected
	end
end

CrosshairGeniusStartView._move_button_selection = function (self, direction)
	local button_count = #self._navigation_buttons
	local current_index = self._selected_button_index or 1
	local next_index = (current_index - 1 + direction) % button_count + 1

	self:_set_selected_button_index(next_index)
	self:_play_sound(UISoundEvents.default_mouse_hover)
end

CrosshairGeniusStartView._on_navigation_input_changed = function (self)
	CrosshairGeniusStartView.super._on_navigation_input_changed(self)

	if self._name_dialog_visible then
		self:_set_name_dialog_focus(self._using_cursor_navigation and nil or 1)

		return
	end
	if self:_has_active_modal() then
		return
	end

	if self._using_cursor_navigation then
		self:_set_selected_button_index(nil)
	else
		self:_set_selected_button_index(1)
	end
end

CrosshairGeniusStartView._handle_input = function (self, input_service, dt, t)
	CrosshairGeniusStartView.super._handle_input(self, input_service, dt, t)

	if self._name_dialog_visible then
		self:_handle_name_dialog_input(input_service)

		return
	end
	if self:_has_active_modal() or self._using_cursor_navigation then
		return
	end

	if input_service:get("navigate_left_continuous") then
		self:_move_button_selection(-1)
	elseif input_service:get("navigate_right_continuous") then
		self:_move_button_selection(1)
	end
end

CrosshairGeniusStartView._handle_name_dialog_input = function (self, input_service)
	if self._name_dialog_ignore_input_frame then
		self._name_dialog_ignore_input_frame = false
		self._widgets_by_name.crosshair_genius_name_dialog_input.content.hotspot.disabled = false

		return
	end

	local input = self._widgets_by_name.crosshair_genius_name_dialog_input.content

	if input.is_writing then
		if input_service:get("back") then
			TextInputUtils.finish_editing(input)
			TextInputUtils.reset_input_text(input, self._name_dialog_pre_edit_text or "")
		elseif not InputDevice.gamepad_active and input_service:get("confirm_pressed") then
			TextInputUtils.finish_editing(input)
		end

		return
	end

	if input_service:get("back") then
		self:_close_name_dialog()

		return
	end

	if self._using_cursor_navigation then
		if input_service:get("confirm_pressed") then
			local confirm = self._widgets_by_name.crosshair_genius_name_dialog_confirm

			if not confirm.content.hotspot.disabled then
				self:_confirm_create_crosshair()
			end
		end

		return
	end

	local focus_index = self._name_dialog_focus_index or 1

	if input_service:get("navigate_up_continuous") then
		focus_index = 1
	elseif input_service:get("navigate_down_continuous") then
		focus_index = focus_index == 1 and 2 or focus_index
	elseif input_service:get("navigate_left_continuous") and focus_index > 1 then
		focus_index = 2
	elseif input_service:get("navigate_right_continuous") and focus_index > 1 then
		focus_index = 3
	elseif input_service:get("confirm_pressed") then
		if focus_index == 2 then
			local confirm = self._widgets_by_name.crosshair_genius_name_dialog_confirm

			if not confirm.content.hotspot.disabled then
				self:trigger_widget_pressed("crosshair_genius_name_dialog_confirm")
			end
		elseif focus_index == 3 then
			self:trigger_widget_pressed("crosshair_genius_name_dialog_cancel")
		end
	end

	if focus_index ~= self._name_dialog_focus_index then
		self:_set_name_dialog_focus(focus_index)
		self:_play_sound(UISoundEvents.default_mouse_hover)
	end
end

CrosshairGeniusStartView.update = function (self, dt, t, input_service)
	local pass_input, pass_draw = CrosshairGeniusStartView.super.update(self, dt, t, input_service)

	if self._pending_reopen_manager_document and not self:_has_child_view_open() and not self:_has_active_modal() then
		local document = self._pending_reopen_manager_document

		self._pending_reopen_manager_document = nil
		self._pending_reenable_nav = false
		self:_open_crosshair_manager(document)
	end

	if self._pending_reenable_nav and not self:_has_active_modal() and not (input_service and input_service:get("left_pressed")) then
		self._pending_reenable_nav = false
		self:_set_navigation_buttons_disabled(false)
	end

	if self._name_dialog_visible and input_service then
		local input = self._widgets_by_name.crosshair_genius_name_dialog_input.content
		local confirm = self._widgets_by_name.crosshair_genius_name_dialog_confirm.content

		if input.is_writing and not self._name_dialog_was_writing then
			local snapshot = (input.input_text and input.input_text ~= "") and input.input_text or input.selected_text or ""

			self._name_dialog_pre_edit_text = snapshot
		end

		local input_result = TextInputUtils.update_state(
			input,
			input_service,
			not self._using_cursor_navigation and self._name_dialog_focus_index == 1
		)

		if input_result == "cancelled" then
			TextInputUtils.reset_input_text(input, self._name_dialog_pre_edit_text or "")
		end

		self._name_dialog_was_writing = input.is_writing

		local effective_name = (input.input_text and input.input_text ~= "") and input.input_text or input.selected_text or ""

		confirm.hotspot.disabled = mod.utils.trimmed(effective_name) == ""
	end

	return pass_input, pass_draw
end

CrosshairGeniusStartView._has_child_view_open = function (self)
	return Managers.ui:view_active(CROSSHAIR_GENIUS_EDITOR_VIEW_NAME) or Managers.ui:view_instance(CROSSHAIR_GENIUS_EDITOR_VIEW_NAME) ~= nil
		or Managers.ui:view_active(CROSSHAIR_GENIUS_RULES_VIEW_NAME) or Managers.ui:view_instance(CROSSHAIR_GENIUS_RULES_VIEW_NAME) ~= nil
end

CrosshairGeniusStartView.cb_on_create_crosshair_pressed = function (self)
	if self:_has_active_modal() or self._pending_reenable_nav or self:_has_child_view_open() then
		return
	end

	self:_open_name_dialog()
end

CrosshairGeniusStartView.cb_on_manage_crosshairs_pressed = function (self)
	if self:_has_active_modal() or self._pending_reenable_nav or self:_has_child_view_open() then
		return
	end

	self:_open_crosshair_manager()
end

CrosshairGeniusStartView.cb_on_component_library_pressed = function (self)
	if self:_has_active_modal() or self._pending_reenable_nav or self:_has_child_view_open() then
		return
	end

	self:_open_component_library()
end

CrosshairGeniusStartView.cb_on_crosshair_rules_pressed = function (self)
	if self:_has_active_modal() or self._pending_reenable_nav or self:_has_child_view_open() then
		return
	end

	if not Managers.ui:view_instance(CROSSHAIR_GENIUS_RULES_VIEW_NAME) then
		Managers.ui:open_view(
			CROSSHAIR_GENIUS_RULES_VIEW_NAME,
			nil,
			nil,
			nil,
			nil,
			{}
		)
	end
end

CrosshairGeniusStartView._on_back_pressed = function (self)
	if self._crosshair_picker then
		self:_close_crosshair_manager()

		return
	end
	if self._component_picker then
		self:_close_component_library()

		return
	end
	if self._name_dialog_visible then
		self:_close_name_dialog()

		return
	end

	Managers.ui:close_view(self.view_name)
end

return CrosshairGeniusStartView
