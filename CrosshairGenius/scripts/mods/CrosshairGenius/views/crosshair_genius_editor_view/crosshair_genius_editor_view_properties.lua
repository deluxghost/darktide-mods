local mod = get_mod("CrosshairGenius")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local ViewElementColorPicker = mod.load_module("views/elements/color_picker/color_picker")

local PROPERTY_NAME = mod.component_properties.name_property_id

return function (definitions)
	local Properties = {}

	Properties.property_title = function (self)
		local selection = self._selection

		if not selection then
			return mod:localize("crosshair_genius_properties")
		end
		if selection.kind == "root" then
			return self:_root_display_name(selection.category_id)
		end

		local component_data = selection.component_data
		local component = self:_component(component_data)

		if component then
			return component.display_name
		end

		local reference = type(component_data) == "table" and component_data.component

		if type(reference) == "table" and type(reference.source) == "string" and type(reference.id) == "string" then
			return string.format("%s:%s", reference.source, reference.id)
		end

		return mod:localize("crosshair_genius_invalid_component")
	end

	Properties.text_property_entry = function (self, property_context, property)
		local is_instance_name = property_context.is_base_property == true and property.id == PROPERTY_NAME

		return {
			widget_type = "text",
			is_base_property = property_context.is_base_property == true,
			property_id = property.id,
			display_name = property.display_name,
			show_length_limit = false,
			placeholder_text = is_instance_name and mod:localize("crosshair_genius_property_unnamed_placeholder") or property.display_name,
			get_function = function ()
				return property_context.values[property.id]
			end,
			on_activated = function (value)
				return property_context.set(property.id, value)
			end,
		}
	end

	Properties.boolean_property_entry = function (self, property_context, property)
		return {
			widget_type = "checkbox",
			property_id = property.id,
			display_name = property.display_name,
			get_function = function ()
				return property_context.values[property.id]
			end,
			on_activated = function (value)
				return property_context.set(property.id, value)
			end,
		}
	end

	Properties.number_property_entry = function (self, property_context, property)
		local min_value = property.range[1]
		local max_value = property.range[2]
		local step_size = property.step_size_value
		local num_decimals = property.decimals_number
		local number_format = string.format("%%.%df", num_decimals)

		return {
			widget_type = "number",
			property_id = property.id,
			default_value = property.default_value,
			display_name = property.display_name,
			max_value = max_value,
			min_value = min_value,
			num_decimals = num_decimals,
			step_size_value = step_size,
			get_function = function ()
				return property_context.values[property.id]
			end,
			preview_function = function (value)
				return not property_context.preview or property_context.preview(property.id, value)
			end,
			cancel_preview = property_context.clear_preview,
			on_activated = function (value)
				local applied = property_context.set(property.id, value)

				if property_context.clear_preview then
					property_context.clear_preview()
				end

				return applied
			end,
			explode_function = function (normalized_value)
				local value = min_value + math.clamp(normalized_value, 0, 1) * (max_value - min_value)
				local steps = math.round((value - min_value) / step_size)

				return math.clamp(min_value + steps * step_size, min_value, max_value)
			end,
			format_value_function = function (value)
				return string.format(number_format, value)
			end,
		}
	end

	Properties.property_entry = function (self, property_context, property)
		if property.type == "string" then
			return self:_text_property_entry(property_context, property)
		elseif property.type == "boolean" then
			return self:_boolean_property_entry(property_context, property)
		elseif property.type == "number" then
			return self:_number_property_entry(property_context, property)
		elseif property.type == "option" then
			return {
				widget_type = "dropdown",
				property_id = property.id,
				display_name = property.display_name,
				multi = false,
				options = property.options,
				get_value = function ()
					return property_context.values[property.id]
				end,
				get_display_text = function ()
					local current = property_context.values[property.id]
					local opts = property.options or {}

					for i = 1, #opts do
						if opts[i].id == current then
							return opts[i].display_name, false
						end
					end

					return tostring(current or ""), false
				end,
				on_activated = function (value)
					return property_context.set(property.id, value)
				end,
			}
		elseif property.type == "multi_option" then
			return {
				widget_type = "dropdown",
				property_id = property.id,
				display_name = property.display_name,
				multi = true,
				options = property.options,
				empty_text = property.empty_text,
				get_values = function ()
					return property_context.values[property.id] or {}
				end,
				get_display_text = function ()
					return ModalHelpers.format_multi_label(property_context.values[property.id], property.options, property.empty_text)
				end,
				on_activated = function (values)
					return property_context.set(property.id, values)
				end,
			}
		elseif property.type == "color" then
			local default_value = mod.component_properties.resolve_default_value(property, property_context.default_overrides)

			return {
				widget_type = "color",
				property_id = property.id,
				default_value = default_value,
				display_name = property.display_name,
				has_alpha = property.has_alpha ~= false,
				get_function = function ()
					return property_context.values[property.id]
				end,
				on_activated = function (value)
					return property_context.set(property.id, value)
				end,
			}
		end
	end

	Properties.category_property_context = function (self, category_id)
		local properties = self._document:category_data(category_id).properties

		return {
			values = properties,
			set = function (property_id, value)
				return self._document:set_category_property(category_id, property_id, value)
			end,
		}
	end

	Properties.component_base_property_context = function (self, category_id, component_data, component)
		return {
			is_base_property = true,
			default_overrides = component and component.default_base_properties or nil,
			values = component_data.base_properties,
			set = function (property_id, value)
				return self._document:set_component_base_property(category_id, component_data, property_id, value)
			end,
		}
	end

	Properties.component_property_context = function (self, category_id, component_data)
		return {
			is_base_property = false,
			values = component_data.properties,
			set = function (property_id, value)
				return self._document:set_component_property(category_id, component_data, property_id, value)
			end,
			preview = function (property_id, value)
				return self._preview_renderer:preview_component_property(component_data, property_id, value)
			end,
			clear_preview = function ()
				return self._preview_renderer:clear_component_property_preview(component_data)
			end,
		}
	end

	local function append_properties(self, layout, context, properties)
		local visibility = {}

		for i = 1, #properties do
			local property = properties[i]
			local visible = not property.visibility_function or not not property.visibility_function(context.values)

			if property.visibility_function then
				visibility[property] = visible
			end
			if visible then
				layout[#layout + 1] = self:_property_entry(context, property)
			end
		end

		if next(visibility) then
			local set = context.set

			context.set = function (id, value)
				if not set(id, value) then
					return false
				end

				for property, was_visible in pairs(visibility) do
					if (not not property.visibility_function(context.values)) ~= was_visible then
						self._pending_properties_refresh = true
						break
					end
				end

				return true
			end
		end
	end

	Properties.property_grid_layout = function (self)
		local selection = self._selection

		if selection.kind == "root" then
			local validation = self._document:category_validation(selection.category_id)

			if not validation or not validation.properties_valid then
				return {}
			end

			local property_definitions = mod.component_properties.category_property_definitions(selection.category_id)
			local layout = {}
			local property_context = self:_category_property_context(selection.category_id)

			append_properties(self, layout, property_context, property_definitions)

			return layout
		end

		local component_data = selection.component_data
		local validation = self._document:component_validation(selection.category_id, component_data)
		local component = self:_component(component_data)
		local layout = {}

		if not validation or not validation.valid or not component then
			return layout
		end

		local base_definitions = mod.component_properties.base_property_definitions(selection.category_id)
		local base_context = self:_component_base_property_context(selection.category_id, component_data, component)

		append_properties(self, layout, base_context, base_definitions)

		local property_definitions = mod.component_properties.component_property_definitions(component)
		local property_context = self:_component_property_context(selection.category_id, component_data)

		append_properties(self, layout, property_context, property_definitions)

		return layout
	end

	Properties.present_properties = function (self)
		self:_release_selected_widget_in_grid(self._property_grid)
		self._widgets_by_name.crosshair_genius_editor_right_header.content.title = self:_property_title()

		self._property_grid:present_grid_layout(
			self:_property_grid_layout(),
			definitions.property_blueprints,
			nil,
			callback(self, "_on_property_changed"),
			nil,
			nil,
			function ()
				self._property_grid:set_handle_grid_navigation(false)
				self:_sync_editor_nav_focus()
			end
		)
	end

	Properties.on_property_changed = function (self, widget, entry)
		self._preview_hit_indicator_dirty = true

		if entry.is_base_property and entry.property_id == PROPERTY_NAME then
			self:_present_component_grid()
		end
	end

	Properties._release_selected_widget_in_grid = function (self, grid)
		local selected = self._selected_settings_widget

		if not selected or not grid then
			return
		end

		local widgets = grid:widgets() or {}

		for i = 1, #widgets do
			if widgets[i] == selected then
				if selected.content and selected.content.drag_active and Window and Window.set_clip_cursor then
					Window.set_clip_cursor(false)
				end

				self:set_exclusive_focus_on_grid_widget(nil)

				return
			end
		end
	end

	Properties.set_exclusive_focus_on_grid_widget = function (self, target_widget)
		local selected_widget
		local grids = {
			self._property_grid,
			self._state_grid,
		}

		for g = 1, #grids do
			local grid = grids[g]
			local widgets = grid and grid:widgets() or {}

			for i = 1, #widgets do
				local widget = widgets[i]
				local selected = target_widget ~= nil and (widget == target_widget or widget.name == target_widget)

				widget.content.exclusive_focus = selected
				widget.content.focused = selected

				if selected then
					selected_widget = widget
				end
			end
		end

		self._selected_settings_widget = selected_widget

		if not self:has_active_overlay() then
			ModalHelpers.set_view_can_exit(self, selected_widget == nil, selected_widget == nil)
		end

		return selected_widget
	end

	Properties.is_color_picker_active_for = function (self, entry)
		return self._color_picker ~= nil and self._color_picker_entry == entry
	end

	Properties.show_color_picker = function (self, entry)
		if self:has_active_overlay() then
			return
		end

		self:_set_grids_input_disabled(true)
		self._color_picker_entry = entry
		self._color_picker = self:_add_element(
			ViewElementColorPicker,
			"crosshair_genius_editor_color_picker",
			ModalHelpers.OVERLAY_LAYER_COLOR_PICKER,
			{
				color = entry.get_function(),
				entry = entry,
				on_preview_change = function (color)
					self:update_color_widget_preview(entry, color)
				end,
				on_close = callback(self, "close_color_picker"),
			}
		)
		ModalHelpers.set_view_can_exit(self, false, false)
	end

	Properties.update_color_widget_preview = function (self, entry, color)
		local widgets = self._property_grid:widgets() or {}

		for i = 1, #widgets do
			local content = widgets[i].content

			if content.entry == entry and content.preview_color then
				mod.utils.set_style_color(content.preview_color, color)

				return
			end
		end
	end

	Properties.close_color_picker = function (self)
		if not self._color_picker then
			return
		end

		self:_remove_element("crosshair_genius_editor_color_picker")
		self._color_picker = nil
		self._color_picker_entry = nil
		self._pending_restore_input = true
		self:set_can_exit(true, true)
	end

	return Properties
end
