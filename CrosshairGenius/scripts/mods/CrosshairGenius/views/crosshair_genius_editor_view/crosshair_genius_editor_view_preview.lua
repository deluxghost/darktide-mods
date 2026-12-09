local mod = get_mod("CrosshairGenius")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local UIWidget = require("scripts/managers/ui/ui_widget")
local CleanViewGrid = mod.load_module("views/elements/clean_view_grid")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local NumericInput = mod.load_module("views/elements/numeric_input")

local CrosshairRenderer = mod.crosshair_renderer_class

local PREVIEW_HIT_RESULT_OPTIONS = {
	{
		id = "reduced",
		display_name = mod:localize("crosshair_genius_hit_type_reduced"),
	},
	{
		id = "blocked",
		display_name = mod:localize("crosshair_genius_hit_type_blocked"),
	},
	{
		id = "critical",
		display_name = mod:localize("crosshair_genius_hit_type_critical"),
	},
	{
		id = "kill",
		display_name = mod:localize("crosshair_genius_hit_type_kill"),
	},
}

local PREVIEW_HIT_PART_OPTIONS = {
	{
		id = "weakspot",
		display_name = mod:localize("crosshair_genius_hit_type_weakspot"),
	},
	{
		id = "backstab",
		display_name = mod:localize("crosshair_genius_hit_type_backstab"),
	},
}

return function (definitions)
	local Preview = {}

	Preview.setup_preview_backgrounds = function (self)
		for i = 1, #definitions.preview_background_colors do
			local widget = self._widgets_by_name["crosshair_genius_editor_preview_background_" .. i]

			widget.content.hotspot.pressed_callback = callback(self, "_set_preview_background", i)
		end

		self:_set_preview_background(definitions.default_preview_background_index)
	end

	Preview.set_preview_background = function (self, index)
		local color = definitions.preview_background_colors[index]
		local preview_style = self._widgets_by_name.crosshair_genius_editor_preview.style
		local target = preview_style.background.color

		for i = 1, 4 do
			target[i] = color[i]
		end

		local luminance = color[2] * 0.2126 + color[3] * 0.7152 + color[4] * 0.0722
		local grid_color = luminance >= 112 and definitions.preview_grid_on_light_color or definitions.preview_grid_on_dark_color

		for i = 1, #definitions.preview_grid_style_ids do
			local style = preview_style[definitions.preview_grid_style_ids[i]]

			for channel = 1, 4 do
				style.color[channel] = grid_color[channel]
			end
		end

		for i = 1, #definitions.preview_background_colors do
			self._widgets_by_name["crosshair_genius_editor_preview_background_" .. i].content.hotspot.is_selected = i == index
		end

		self._preview_background_index = index
	end

	Preview.cycle_preview_background = function (self)
		local count = #definitions.preview_background_colors
		local current = self._preview_background_index or definitions.default_preview_background_index
		local next_index = current % count + 1

		self:_set_preview_background(next_index)
		self:_play_sound(UISoundEvents.default_click)
	end

	Preview.rebuild_preview = function (self)
		local widget_name = "crosshair_genius_editor_preview_crosshair"
		local old_widget = self._widgets_by_name[widget_name]
		local widget_index

		if old_widget then
			for i = 1, #self._widgets do
				if self._widgets[i] == old_widget then
					widget_index = i

					break
				end
			end

			UIWidget.destroy(self._ui_renderer, old_widget)
		end

		self._preview_renderer = CrosshairRenderer:new(
			self._document,
			function (message)
				mod:error("Invalid editor crosshair: %s", tostring(message))
			end
		)

		local definition = self._preview_renderer:create_widget_definition("crosshair_genius_editor_preview_pivot")
		local widget = self:_create_widget(widget_name, definition)

		if widget_index then
			self._widgets[widget_index] = widget
		else
			self._widgets[#self._widgets + 1] = widget
		end
	end

	Preview.sync_state_slider_widget = function (self, state_key, value)
		local widgets = self._state_grid and self._state_grid:widgets()

		if not widgets then
			return
		end

		for i = 1, #widgets do
			local widget = widgets[i]
			local content = widget and widget.content
			local entry = content and content.entry

			if entry and entry.state_key == state_key then
				local normalized = math.clamp(math.normalize_01(value, entry.min_value, entry.max_value), 0, 1)

				content.slider_value = normalized
				content.committed_slider_value = normalized
				content._last_live_slider_value = normalized
				content.preview_value = value
				content.scroll_add = nil
				content.value_text = entry.format_value_function(value)

				if not content.is_writing then
					NumericInput.sync(widget, content.value_text)
				end

				return
			end
		end
	end

	Preview.set_preview_spread = function (self, axis_key, value)
		local state = self._preview_state

		state[axis_key] = value

		if state.spread_locked then
			local peer_key = axis_key == "spread_yaw" and "spread_pitch" or "spread_yaw"

			state[peer_key] = value
			self:_sync_state_slider_widget(peer_key, value)
		end

		self._preview_hit_indicator_dirty = true
	end

	Preview.create_state_slider = function (self, display_name, min_value, max_value, step_size, num_decimals, get_fn, set_fn, state_key)
		local number_format = string.format("%%.%df", num_decimals)

		return {
			widget_type = "number",
			state_key = state_key,
			default_value = get_fn(),
			display_name = display_name,
			max_value = max_value,
			min_value = min_value,
			num_decimals = num_decimals,
			step_size_value = step_size,
			get_function = get_fn,
			on_live_slider_value = function (value)
				set_fn(value)
				self._preview_hit_indicator_dirty = true
			end,
			preview_function = function (value)
				set_fn(value)
				self._preview_hit_indicator_dirty = true

				return true
			end,
			on_activated = function (value)
				set_fn(value)
				self._preview_hit_indicator_dirty = true

				return true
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

	Preview.present_state_grid = function (self)
		local state = self._preview_state
		local layout = {
			self:_create_state_slider(
				mod:localize("crosshair_genius_state_spread_yaw"),
				0,
				10,
				0.1,
				1,
				function ()
					return state.spread_yaw
				end,
				function (value)
					self:_set_preview_spread("spread_yaw", value)
				end,
				"spread_yaw"
			),
			self:_create_state_slider(
				mod:localize("crosshair_genius_state_spread_pitch"),
				0,
				10,
				0.1,
				1,
				function ()
					return state.spread_pitch
				end,
				function (value)
					self:_set_preview_spread("spread_pitch", value)
				end,
				"spread_pitch"
			),
			{
				widget_type = "checkbox",
				display_name = mod:localize("crosshair_genius_state_lock_spread"),
				get_function = function ()
					return state.spread_locked
				end,
				on_activated = function (value)
					state.spread_locked = value == true

					if state.spread_locked and state.spread_pitch ~= state.spread_yaw then
						state.spread_pitch = state.spread_yaw
						self:_sync_state_slider_widget("spread_pitch", state.spread_yaw)
						self._preview_hit_indicator_dirty = true
					end

					return true
				end,
			},
			self:_create_state_slider(
				mod:localize("crosshair_genius_state_charge_level"),
				0,
				1,
				0.05,
				2,
				function ()
					return state.charge_level
				end,
				function (value)
					state.charge_level = value
				end
			),
			{
				widget_type = "checkbox",
				display_name = mod:localize("crosshair_genius_state_special_active"),
				get_function = function ()
					return state.special_active
				end,
				on_activated = function (value)
					state.special_active = value == true
					self._preview_hit_indicator_dirty = true

					return true
				end,
			},
			{
				widget_type = "checkbox",
				display_name = mod:localize("crosshair_genius_state_hit_active"),
				get_function = function ()
					return state.hit_active
				end,
				on_activated = function (value)
					state.hit_active = value == true
					self._preview_hit_indicator_dirty = true
					self._pending_state_grid_refresh = true

					return true
				end,
			},
		}

		if state.hit_active then
			local normal_text = mod:localize("crosshair_genius_hit_type_normal")

			layout[#layout + 1] = {
				widget_type = "dropdown",
				display_name = mod:localize("crosshair_genius_state_hit_result"),
				multi = true,
				options = PREVIEW_HIT_RESULT_OPTIONS,
				empty_text = normal_text,
				get_values = function ()
					return state.hit_results
				end,
				get_display_text = function ()
					return ModalHelpers.format_multi_label(state.hit_results, PREVIEW_HIT_RESULT_OPTIONS, normal_text)
				end,
				on_activated = function (values)
					state.hit_results = type(values) == "table" and values or {}
					self._preview_hit_indicator_dirty = true

					return true
				end,
			}
			layout[#layout + 1] = {
				widget_type = "dropdown",
				display_name = mod:localize("crosshair_genius_state_hit_part"),
				multi = true,
				options = PREVIEW_HIT_PART_OPTIONS,
				empty_text = normal_text,
				get_values = function ()
					return state.hit_parts
				end,
				get_display_text = function ()
					return ModalHelpers.format_multi_label(state.hit_parts, PREVIEW_HIT_PART_OPTIONS, normal_text)
				end,
				on_activated = function (values)
					state.hit_parts = type(values) == "table" and values or {}
					self._preview_hit_indicator_dirty = true

					return true
				end,
			}
		end

		self:_release_selected_widget_in_grid(self._state_grid)

		local scroll_progress = self._state_grid:scrollbar_progress()

		self._state_grid:present_grid_layout(
			layout,
			definitions.state_blueprints,
			nil,
			callback(self, "_on_state_changed"),
			nil,
			nil,
			function ()
				self._state_grid:set_handle_grid_navigation(false)

				if scroll_progress then
					self._state_grid:set_scrollbar_progress(scroll_progress, true)
				end

				self:_sync_editor_nav_focus()
			end
		)
	end

	Preview.setup_state_grid = function (self)
		self._state_grid = self:_add_element(
			CleanViewGrid,
			"crosshair_genius_editor_state_grid",
			86,
			definitions.state_grid_settings,
			"crosshair_genius_editor_state_grid_pivot"
		)
		self._state_grid:set_visibility(true)
		self:_present_state_grid()
	end

	Preview.on_state_changed = function (self)
		self._preview_hit_indicator_dirty = true
	end

	Preview.refresh_preview_state = function (self)
		mod.runtime_context.apply_preview_state(self._preview_context, self._preview_state)

		self._preview_hit_indicator_dirty = false
	end

	return Preview
end
