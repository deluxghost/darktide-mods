local mod = get_mod("CrosshairGenius")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local Text = require("scripts/utilities/ui/text")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local PickerModalBase = mod.load_module("views/elements/picker_modal_base")

local function document_reference(document)
	return {
		source = document:is_user() and "user" or document:source(),
		id = document:id(),
	}
end

local function reference_matches(document, reference)
	if not document or not reference then
		return false
	end

	local source = document:is_user() and "user" or document:source()

	return source == reference.source and document:id() == reference.id
end

local function button_specs_for_mode(mode)
	if mode == "select" then
		return {
			{
				id = "primary_button",
				label = mod:localize("crosshair_genius_select"),
				gamepad_action = "confirm_pressed",
			},
			{
				id = "close_button",
				label = mod:localize("crosshair_genius_back"),
				gamepad_action = "back",
			},
		}
	end

	return {
		{
			id = "primary_button",
			label = mod:localize("crosshair_genius_edit"),
			gamepad_action = "confirm_pressed",
		},
		{
			id = "clone_button",
			label = mod:localize("crosshair_genius_clone"),
			gamepad_action = "hotkey_menu_special_1",
		},
		{
			id = "delete_button",
			label = mod:localize("crosshair_genius_delete"),
			is_hold = true,
		},
		{
			id = "close_button",
			label = mod:localize("crosshair_genius_back"),
			gamepad_action = "back",
		},
	}
end

local ViewElementCrosshairPicker = class("ViewElementCrosshairPicker", "ViewElementBase")

PickerModalBase.attach_shared_methods(ViewElementCrosshairPicker)

ViewElementCrosshairPicker.init = function (self, parent, draw_layer, start_scale, context)
	self.view_name = parent and parent.view_name
	self._mode = context.mode or "manage"
	self._current_reference = context.current_reference
	self._preferred_document = context.preferred_document
	self._on_edit = context.on_edit
	self._on_selected = context.on_selected
	self._on_close = context.on_close
	self._overlay_render_settings = {}
	self._documents = {}
	self._in_draw = false
	self._pending_close = false
	self._pending_primary = false
	self._skip_first_frame = true

	local overlay_layer = draw_layer or ModalHelpers.OVERLAY_LAYER_PICKER
	local title = self._mode == "select" and mod:localize("crosshair_genius_picker_select_crosshair")
		or mod:localize("crosshair_genius_manage_crosshairs")

	ViewElementCrosshairPicker.super.init(
		self,
		parent,
		draw_layer,
		start_scale,
		PickerModalBase.create_definitions(title, button_specs_for_mode(self._mode))
	)

	PickerModalBase.init_overlay_and_grid(self, "crosshair_picker", "crosshair_picker_grid", overlay_layer, start_scale)

	self._widgets_by_name.close_button.content.hotspot.pressed_callback = callback(self, "_close")
	self._widgets_by_name.primary_button.content.hotspot.pressed_callback = callback(self, "_on_primary_pressed")

	if self._mode == "manage" then
		self._widgets_by_name.clone_button.content.hotspot.pressed_callback = callback(self, "_on_clone_pressed")

		local delete_widget = self._widgets_by_name.delete_button

		ButtonPassTemplates.terminal_button_hold_small.init(
			self,
			delete_widget,
			self._overlay.renderer,
			{
				text = mod:localize("crosshair_genius_delete"),
				timer = 0.8,
				start_input_action = "hotkey_menu_special_2",
				input_action = "hotkey_menu_special_2_hold",
				complete_function = callback(self, "_on_delete_pressed"),
				on_complete_sound = UISoundEvents.default_click,
			}
		)
	end

	self._grid_blueprints = {
		crosshair_row = PickerModalBase.create_row_blueprint(self, {
			support_error_style = true,
			resolve_document = function (entry)
				return not entry.is_damaged and entry.document or nil
			end,
		}),
	}

	self:_reload_documents(self._preferred_document)
end

ViewElementCrosshairPicker._reset_delete_hold = function (self)
	if self._mode ~= "manage" then
		return
	end

	local delete_widget = self._widgets_by_name.delete_button

	if delete_widget then
		delete_widget.content.current_timer = 0
		delete_widget.content.hold_progress = 0
		delete_widget.content.hold_active = false
	end
end

ViewElementCrosshairPicker._reload_documents = function (self, preferred_document)
	local all_docs = mod.crosshair_catalog:documents()
	local docs = {}

	for i = 1, #all_docs do
		local doc = all_docs[i]

		if self._mode == "manage" or (not doc:is_damaged() and doc:is_valid()) then
			docs[#docs + 1] = doc
		end
	end

	mod.crosshair_catalog:sort_documents(docs)

	self._documents = docs
	self:_reset_delete_hold()

	local target_index = #docs > 0 and 1 or nil

	if preferred_document then
		for i = 1, #docs do
			if docs[i] == preferred_document then
				target_index = i

				break
			end
		end
	elseif self._current_reference then
		for i = 1, #docs do
			if reference_matches(docs[i], self._current_reference) then
				target_index = i

				break
			end
		end
	elseif self._selected_index and #docs > 0 then
		target_index = math.clamp(self._selected_index, 1, #docs)
	end

	self._selected_index = target_index
	self._selected_document = target_index and docs[target_index] or nil
	self._pending_selected_index = target_index

	self:_present_documents()
end

ViewElementCrosshairPicker._present_documents = function (self)
	local layout = {}

	for i = 1, #self._documents do
		local document = self._documents[i]
		local is_damaged = document:is_damaged()
		local is_invalid = not is_damaged and not document:is_valid()
		local display_name = tostring(document:display_name() or "")

		if is_damaged or is_invalid then
			local invalid_tag = is_damaged and mod:localize("crosshair_genius_status_damaged")
				or mod:localize("crosshair_genius_status_invalid")

			display_name = string.format(
				"%s  %s",
				display_name,
				Text.apply_color_to_text("[" .. invalid_tag .. "]", ModalHelpers.INVALID_TEXT_HOVER_COLOR)
			)
		end

		layout[#layout + 1] = {
			widget_type = "crosshair_row",
			index = i,
			document = document,
			is_damaged = is_damaged,
			is_error = is_damaged or is_invalid,
			name_text = display_name,
			id_text = tostring(document:id() or ""),
			source_text = ModalHelpers.format_source_label(document:source(), document:is_user()),
		}
	end

	self._grid_element:present_grid_layout(
		layout,
		self._grid_blueprints,
		callback(self, "_on_entry_left_pressed"),
		nil,
		nil,
		"down",
		callback(self, "_on_grid_presented"),
		callback(self, "_on_entry_double_clicked")
	)
end

ViewElementCrosshairPicker._on_grid_presented = function (self)
	if self._closed or not self._grid_element then
		return
	end

	local grid = self._grid_element:grid()

	if not grid then
		return
	end

	local index = self._pending_selected_index

	self._pending_selected_index = nil

	if index and self._documents[index] then
		local scroll_progress = grid:get_scrollbar_percentage_by_index(index)

		self._grid_element:select_grid_index(index, scroll_progress, true)
		self._selected_index = index
		self._selected_document = self._documents[index]
	end

	self._grid_element:_update_grid_widgets(0, 0, nil)
end

ViewElementCrosshairPicker._select_index = function (self, index, scroll_to_index)
	if not index or index < 1 or index > #self._documents then
		return
	end

	if index ~= self._selected_index then
		self:_reset_delete_hold()
	end

	self._selected_index = index
	self._selected_document = self._documents[index]

	if self._grid_element then
		local scroll_progress

		if scroll_to_index then
			local grid = self._grid_element:grid()

			scroll_progress = grid and grid:get_scrollbar_percentage_by_index(index)
		end

		self._grid_element:select_grid_index(index, scroll_progress, false)
	end
end

ViewElementCrosshairPicker._on_entry_left_pressed = function (self, widget, entry)
	local grid = self._grid_element and self._grid_element:grid()
	local index = grid and grid:index_by_widget(widget) or (entry and entry.index)

	self:_select_index(index, false)
end

ViewElementCrosshairPicker._on_entry_double_clicked = function (self, widget, entry)
	local grid = self._grid_element and self._grid_element:grid()
	local index = grid and grid:index_by_widget(widget) or (entry and entry.index)

	self:_select_index(index, false)
	self:_on_primary_pressed()
end

ViewElementCrosshairPicker._on_primary_pressed = function (self)
	if self._closed then
		return
	end
	if self._in_draw then
		self._pending_primary = true

		return
	end

	local document = self._selected_document

	if not document then
		return
	end

	if self._mode == "select" then
		if document:is_damaged() or not document:is_valid() then
			return
		end
		if self._on_selected then
			self._on_selected(document_reference(document), document)
		end

		self:_close()

		return
	end

	if not document:is_user() or document:is_damaged() then
		return
	end

	self._closed = true

	if self._on_edit then
		self._on_edit(document)
	end
end

ViewElementCrosshairPicker._on_clone_pressed = function (self)
	local document = self._selected_document

	if not document or document:is_damaged() then
		return
	end

	local copy_name = mod.crosshair_catalog:suggest_copy_name(document:display_name())
	local copied, err = mod.crosshair_catalog:copy_user(document, copy_name)

	if not copied then
		mod:error("Failed to clone crosshair: %s", tostring(err))
		mod:notify(mod:localize("crosshair_genius_save_failed"))

		return
	end

	self._pending_reload_document = copied
end

ViewElementCrosshairPicker._on_delete_pressed = function (self)
	local document = self._selected_document

	if not document or not document:is_user() then
		return
	end

	local deleted, err = mod.crosshair_catalog:delete_user(document)

	if not deleted then
		mod:error("Failed to delete crosshair: %s", tostring(err))
		mod:notify(mod:localize("crosshair_genius_delete_failed"))

		return
	end

	self._selected_document = nil
	self:_reset_delete_hold()
	self._pending_reload = true
end

ViewElementCrosshairPicker.update = function (self, dt, t, input_service, ui_renderer, render_settings)
	if self._closed then
		return
	end
	if self._pending_close then
		self._pending_close = false
		self:_close()

		return
	end
	if self._pending_primary then
		self._pending_primary = false
		self:_on_primary_pressed()

		return
	end

	ViewElementCrosshairPicker.super.update(self, dt, t, input_service, ui_renderer, render_settings)

	if self._closed then
		return
	end

	if self._pending_reload_document then
		local doc = self._pending_reload_document

		self._pending_reload_document = nil
		self:_reload_documents(doc)
	elseif self._pending_reload then
		self._pending_reload = false
		self:_reload_documents(nil)
	end

	local skip_frame = self._skip_first_frame
	local effective_input = skip_frame and input_service and input_service:null_service() or input_service

	if self._grid_element then
		self._grid_element:update(dt, t, effective_input)

		local grid_index = self._grid_element:selected_grid_index()

		if grid_index and grid_index ~= self._selected_index and self._documents[grid_index] then
			self:_reset_delete_hold()
			self._selected_index = grid_index
			self._selected_document = self._documents[grid_index]
		end
	end

	local document = self._selected_document
	local primary = self._widgets_by_name.primary_button.content.hotspot
	local primary_disabled

	if self._mode == "select" then
		primary_disabled = not document or document:is_damaged() or not document:is_valid()
	else
		primary_disabled = not document or not document:is_user() or document:is_damaged()
		self._widgets_by_name.clone_button.content.hotspot.disabled = not document or document:is_damaged()

		local delete_widget = self._widgets_by_name.delete_button

		delete_widget.content.hotspot.disabled = not document or not document:is_user()
		ButtonPassTemplates.terminal_button_hold_small.update(
			self,
			delete_widget,
			{ input_service = effective_input },
			dt
		)
	end

	primary.disabled = primary_disabled

	if skip_frame then
		self._skip_first_frame = false

		return
	end

	if input_service then
		if input_service:get("back") then
			self:_close()

			return
		end

		if not Managers.ui:using_cursor_navigation() then
			if input_service:get("confirm_pressed") and not primary.disabled then
				self:_on_primary_pressed()

				return
			elseif self._mode == "manage" and input_service:get("hotkey_menu_special_1")
				and not self._widgets_by_name.clone_button.content.hotspot.disabled
			then
				self:_on_clone_pressed()
			end
		end
	end
end

return ViewElementCrosshairPicker
