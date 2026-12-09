local mod = get_mod("CrosshairGenius")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")

local CATEGORY_CROSSHAIR = mod.component_categories.crosshair
local PROPERTY_NAME = mod.component_properties.name_property_id

return function (definitions)
	local ComponentList = {}

	ComponentList.components_for_category = function (self, category_id)
		return self._document:category_data(category_id).components
	end

	ComponentList.root_display_name = function (self, category_id)
		local category = mod.component_categories.get(category_id)

		return category and category.display_name or ""
	end

	ComponentList.component = function (self, component_data)
		local reference = type(component_data) == "table" and component_data.component

		return type(reference) == "table" and mod.component_registry:get(reference.source, reference.id)
	end

	ComponentList.component_display_name = function (self, component_data)
		local component = self:_component(component_data)
		local base_properties = type(component_data) == "table" and component_data.base_properties
		local name = base_properties and base_properties[PROPERTY_NAME]
		local trimmed_name = type(name) == "string" and string.gsub(name, "^%s*(.-)%s*$", "%1") or ""

		if trimmed_name ~= "" then
			return name
		end
		if component then
			return component.display_name
		end

		local reference = type(component_data) == "table" and component_data.component

		if type(reference) == "table" and type(reference.source) == "string" and type(reference.id) == "string" then
			return string.format("%s:%s", reference.source, reference.id)
		end

		return mod:localize("crosshair_genius_invalid_component")
	end

	ComponentList.selection_matches = function (self, kind, category_id, component_data)
		local selection = self._selection

		return selection and selection.kind == kind and selection.category_id == category_id and selection.component_data == component_data
	end

	ComponentList.component_grid_layout = function (self)
		local layout = {}
		local categories = mod.component_categories.list()

		for i = 1, #categories do
			local category_id = categories[i].id

			layout[#layout + 1] = {
				widget_type = "category",
				deletable = false,
				display_name = self:_root_display_name(category_id),
				kind = "root",
				category_id = category_id,
				add_callback = function ()
					self:_open_component_picker(category_id)
				end,
				is_selected = function ()
					return self:_selection_matches("root", category_id)
				end,
			}

			local components = self:_components_for_category(category_id)

			for j = 1, #components do
				local component_data = components[j]
				local validation = self._document:component_validation(category_id, j)
				local invalid = not validation or not validation.valid
				local display_name = self:_component_display_name(component_data)

				if invalid then
					display_name = string.format("%s  [%s]", display_name, mod:localize("crosshair_genius_status_invalid"))
				end

				layout[#layout + 1] = {
					widget_type = "component",
					component_data = component_data,
					deletable = true,
					display_name = display_name,
					invalid = invalid,
					kind = "component",
					category_id = category_id,
					is_selected = function ()
						return self:_selection_matches("component", category_id, component_data)
					end,
				}
				layout[#layout].delete_callback = function ()
					self:_confirm_delete_component(category_id, component_data)
				end
			end
		end

		return layout
	end

	ComponentList.scroll_to_component = function (self, component_data)
		local grid = self._component_grid

		if not grid or not grid._grid then
			return
		end

		local widgets = grid:widgets() or {}

		for i = 1, #widgets do
			local widget = widgets[i]
			local entry = widget.content.entry

			if entry and entry.component_data == component_data then
				grid:scroll_to_grid_widget(widget, true)

				return
			end
		end
	end

	ComponentList.present_component_grid = function (self, component_to_reveal)
		local scroll_progress = self._component_grid:scrollbar_progress()
		local on_present = function ()
			self._component_grid:set_handle_grid_navigation(false)

			if component_to_reveal then
				self:_scroll_to_component(component_to_reveal)
			elseif scroll_progress then
				self._component_grid:set_scrollbar_progress(scroll_progress, true)
			end

			if self._nav_target and self._nav_target.kind == "grid" and self._nav_target.grid_id == "component" then
				local widgets = self._component_grid:widgets() or {}

				for i = 1, #widgets do
					local entry = widgets[i].content and widgets[i].content.entry

					if entry and entry.is_selected and entry.is_selected() then
						self._nav_target.index = i

						break
					end
				end
			end

			self:_sync_editor_nav_focus()
		end

		self._component_grid:present_grid_layout(
			self:_component_grid_layout(),
			definitions.component_blueprints,
			callback(self, "_on_component_grid_pressed"),
			nil,
			nil,
			nil,
			on_present
		)
	end

	ComponentList.on_component_grid_pressed = function (self, widget, entry)
		if entry.kind == "root" then
			self:_select_root(entry.category_id)
		else
			self:_select_component(entry.category_id, entry.component_data)
		end
	end

	ComponentList.select_root = function (self, category_id)
		if self:_selection_matches("root", category_id) then
			return
		end

		self._selection = {
			category_id = category_id,
			kind = "root",
		}

		if self._nav_column_indices then
			self._nav_column_indices.property = 1
		end

		self._pending_properties_refresh = true
	end

	ComponentList.select_component = function (self, category_id, component_data)
		if self:_selection_matches("component", category_id, component_data) then
			return
		end

		self._selection = {
			category_id = category_id,
			kind = "component",
			component_data = component_data,
		}

		if self._nav_column_indices then
			self._nav_column_indices.property = 1
		end

		self._pending_properties_refresh = true
	end

	ComponentList.add_component_entry = function (self, entry, target_category_id)
		if not entry then
			return
		end

		local category_id = target_category_id or (self._selection and self._selection.category_id) or CATEGORY_CROSSHAIR
		local component_data = self._document:add_component(category_id, entry)

		if not component_data then
			return
		end

		self:_select_component(category_id, component_data)
		self:_present_component_grid(component_data)
		self:_rebuild_preview()
	end

	ComponentList.confirm_delete_component = function (self, category_id, component_data)
		local name = self:_component_display_name(component_data)

		ModalHelpers.dismiss_popup(self._delete_popup_id)
		self._delete_popup_id = ModalHelpers.show_delete_confirm_popup(
			mod:localize("crosshair_genius_confirm_delete_component_title"),
			mod:localize("crosshair_genius_confirm_delete_component_desc", name),
			function ()
				if self._destroyed then
					return
				end

				self:_delete_component(category_id, component_data)
			end,
			function (popup_id)
				self._delete_popup_id = popup_id
			end
		)
	end

	ComponentList.delete_component = function (self, category_id, component_data)
		local components = self:_components_for_category(category_id)
		local removed_index

		for i = 1, #components do
			if components[i] == component_data then
				removed_index = i

				break
			end
		end
		if not removed_index or not self._document:remove_component(category_id, component_data) then
			return
		end

		self._pending_component_delete_refresh = {
			removed_index = removed_index,
			category_id = category_id,
		}
	end

	ComponentList.refresh_after_component_delete = function (self, refresh)
		local category_id = refresh.category_id
		local removed_index = refresh.removed_index
		local components = self:_components_for_category(category_id)
		local selected_component

		if #components == 0 then
			self:_select_root(category_id)
		else
			selected_component = components[math.min(removed_index, #components)]
			self:_select_component(category_id, selected_component)
		end

		self:_present_component_grid(selected_component)
		self:_rebuild_preview()
	end

	return ComponentList
end
