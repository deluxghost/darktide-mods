local mod = get_mod("CrosshairGenius")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local PickerModalBase = mod.load_module("views/elements/picker_modal_base")

local function create_virtual_document(entry)
	local categories = mod.component_categories
	local data = categories.create_crosshair_data("preview_" .. entry.id, entry.definition.display_name)
	local base_properties = mod.component_properties.default_base_values(categories.crosshair, entry.definition.display_name, entry.definition)
	local properties = mod.component_properties.default_component_values(entry.definition)

	data.categories[categories.crosshair].components[1] = {
		component = {
			source = entry.source,
			id = entry.id,
		},
		base_properties = base_properties,
		properties = properties,
	}

	return {
		category_data = function (_, category_id)
			return data.categories[category_id]
		end,
		category_validation = function ()
			return {
				properties_valid = true,
				valid = true,
			}
		end,
		component_validation = function (_, category_id, index)
			if category_id == categories.crosshair and index == 1 then
				return {
					definition = entry.definition,
					valid = true,
				}
			end

			return nil
		end,
	}
end

local function button_specs_for_mode(mode)
	if mode == "pick" then
		return {
			{
				id = "add_button",
				label = mod:localize("crosshair_genius_add"),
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
			id = "close_button",
			label = mod:localize("crosshair_genius_back"),
			gamepad_action = "back",
		},
	}
end

local ViewElementComponentPicker = class("ViewElementComponentPicker", "ViewElementBase")

PickerModalBase.attach_shared_methods(ViewElementComponentPicker)

ViewElementComponentPicker.init = function (self, parent, draw_layer, start_scale, context)
	self.view_name = parent and parent.view_name
	self._mode = context.mode or "library"
	self._on_selected = context.on_selected
	self._on_close = context.on_close
	self._overlay_render_settings = {}
	self._in_draw = false
	self._pending_close = false
	self._pending_confirm_add = false
	self._skip_first_frame = true

	local overlay_layer = draw_layer or ModalHelpers.OVERLAY_LAYER_PICKER
	local title = self._mode == "pick" and mod:localize("crosshair_genius_picker_add_component")
		or mod:localize("crosshair_genius_component_library")

	ViewElementComponentPicker.super.init(
		self,
		parent,
		draw_layer,
		start_scale,
		PickerModalBase.create_definitions(title, button_specs_for_mode(self._mode))
	)

	PickerModalBase.init_overlay_and_grid(self, "component_picker", "component_picker_grid", overlay_layer, start_scale)

	self._widgets_by_name.close_button.content.hotspot.pressed_callback = callback(self, "_close")

	if self._widgets_by_name.add_button then
		self._widgets_by_name.add_button.content.hotspot.pressed_callback = callback(self, "_confirm_add")
	end

	local entries = mod.component_registry:list()

	self._entries = entries
	self._selected_index = #entries > 0 and 1 or nil
	self._selected_entry = self._selected_index and entries[self._selected_index] or nil

	self._grid_blueprints = {
		component_row = PickerModalBase.create_row_blueprint(self, {
			support_error_style = false,
			resolve_document = function (entry)
				return entry.component_entry and create_virtual_document(entry.component_entry) or nil
			end,
		}),
	}

	self:_present_entries()
end

ViewElementComponentPicker._present_entries = function (self)
	local layout = {}

	for i = 1, #self._entries do
		local entry = self._entries[i]

		layout[#layout + 1] = {
			widget_type = "component_row",
			index = i,
			component_entry = entry,
			name_text = entry.definition.display_name,
			id_text = entry.id,
			source_text = ModalHelpers.format_source_label(entry.source, false),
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

ViewElementComponentPicker._on_grid_presented = function (self)
	if self._closed or not self._grid_element then
		return
	end

	local grid = self._grid_element:grid()

	if not grid then
		return
	end

	if self._selected_index and self._entries[self._selected_index] then
		self._grid_element:select_grid_index(self._selected_index, 0, true)
	end

	self._grid_element:_update_grid_widgets(0, 0, nil)
end

ViewElementComponentPicker._select_index = function (self, index)
	if not index or index < 1 or index > #self._entries then
		return
	end

	self._selected_index = index
	self._selected_entry = self._entries[index]

	if self._grid_element then
		self._grid_element:select_grid_index(index, nil, false)
	end
end

ViewElementComponentPicker._on_entry_left_pressed = function (self, widget, entry)
	local grid = self._grid_element and self._grid_element:grid()
	local index = grid and grid:index_by_widget(widget) or (entry and entry.index)

	self:_select_index(index)
end

ViewElementComponentPicker._on_entry_double_clicked = function (self, widget, entry)
	local grid = self._grid_element and self._grid_element:grid()
	local index = grid and grid:index_by_widget(widget) or (entry and entry.index)

	self:_select_index(index)

	if self._mode == "pick" then
		self:_confirm_add()
	end
end

ViewElementComponentPicker._confirm_add = function (self)
	if self._closed then
		return
	end
	if self._in_draw then
		self._pending_confirm_add = true

		return
	end

	if self._selected_entry and self._on_selected then
		self._on_selected(self._selected_entry)
	end

	self:_close()
end

ViewElementComponentPicker.update = function (self, dt, t, input_service, ui_renderer, render_settings)
	if self._closed then
		return
	end
	if self._pending_close then
		self._pending_close = false
		self:_close()

		return
	end
	if self._pending_confirm_add then
		self._pending_confirm_add = false
		self:_confirm_add()

		return
	end

	ViewElementComponentPicker.super.update(self, dt, t, input_service, ui_renderer, render_settings)

	if self._closed then
		return
	end

	local skip_frame = self._skip_first_frame
	local effective_input = skip_frame and input_service and input_service:null_service() or input_service

	if self._grid_element then
		self._grid_element:update(dt, t, effective_input)

		local grid_index = self._grid_element:selected_grid_index()

		if grid_index and grid_index ~= self._selected_index and self._entries[grid_index] then
			self._selected_index = grid_index
			self._selected_entry = self._entries[grid_index]
		end
	end

	if self._widgets_by_name.add_button then
		self._widgets_by_name.add_button.content.hotspot.disabled = self._selected_entry == nil
	end

	if skip_frame then
		self._skip_first_frame = false

		return
	end

	if input_service then
		if input_service:get("back") then
			self:_close()

			return
		end

		if not Managers.ui:using_cursor_navigation() and self._mode == "pick"
			and input_service:get("confirm_pressed") and self._selected_entry
		then
			self:_confirm_add()

			return
		end
	end
end

return ViewElementComponentPicker
