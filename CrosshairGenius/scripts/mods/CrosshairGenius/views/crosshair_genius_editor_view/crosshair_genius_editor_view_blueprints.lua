local mod = get_mod("CrosshairGenius")
local CheckboxPassTemplates = require("scripts/ui/pass_templates/checkbox_pass_templates")
local InputDevice = require("scripts/managers/input/input_device")
local ListHeaderPassTemplates = require("scripts/ui/pass_templates/list_header_templates")
local SliderPassTemplates = require("scripts/ui/pass_templates/slider_pass_templates")
local Text = require("scripts/utilities/ui/text")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local NativeDropdown = mod.load_module("views/elements/native_dropdown")
local NumericInput = mod.load_module("views/elements/numeric_input")
local TextWidget = mod.load_module("views/elements/text_widget")
local component_blueprints = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_component_blueprints")
local set_style_color = mod.utils.set_style_color

local SLIDER_NATIVE_HANDLE_SIZE = 38
local SLIDER_HANDLE_SIZE = 28
local SLIDER_HIGHLIGHT_SIZE = 38
local SLIDER_SIZE_DIFFERENCE = SLIDER_NATIVE_HANDLE_SIZE - SLIDER_HANDLE_SIZE
local LABEL_OFFSET_SCALE = 0.5
local PROPERTY_TEXT_LEFT_PADDING = 8
local GAMEPAD_PROMPT_WIDTH = 40
local GAMEPAD_PROMPT_GAP = 8
local GAMEPAD_PROMPT_MIN_X = 12

local function apply_property_insets(passes, right_margin)
	for i = 1, #passes do
		local pass = passes[i]
		local style = pass.style

		if pass.style_id == "list_header" then
			style.offset[1] = style.offset[1] * LABEL_OFFSET_SCALE

			if style.size_addition and style.size_addition[1] then
				style.size_addition[1] = -24
			end
		elseif style and style.horizontal_alignment == "right" then
			style.offset = style.offset or {
				0,
				0,
				0,
			}
			style.offset[1] = (style.offset[1] or 0) - right_margin

			if pass.value == "content/ui/materials/frames/hover" then
				local change_function = pass.change_function

				pass.change_function = function (content, animated_style, ...)
					change_function(content, animated_style, ...)
					animated_style.offset[1] = animated_style.offset[1] - right_margin
				end
			end
		end
	end

	return passes
end

local function resize_slider_handles(passes, row_height)
	local value_right

	for i = 1, #passes do
		local pass = passes[i]

		if pass.value_id == "value_text" then
			pass.style_id = "value_text"
			value_right = pass.style.offset[1] + pass.style.size[1]
		end
	end

	for i = 1, #passes do
		local pass = passes[i]
		local value = pass.value

		if pass.style_id == "slider_track_background" or pass.style_id == "track_hotspot" then
			pass.style.size[1] = pass.style.size[1] - SLIDER_SIZE_DIFFERENCE
		elseif pass.style_id == "slider_action_gamepad" then
			pass.style.horizontal_alignment = "left"
			pass.style.text_horizontal_alignment = "right"
			pass.style.vertical_alignment = "center"
			pass.style.text_vertical_alignment = "center"
			pass.style.size = {
				GAMEPAD_PROMPT_WIDTH,
				row_height,
			}
			pass.style.offset = {
				math.max(GAMEPAD_PROMPT_MIN_X, (value_right or 0) - GAMEPAD_PROMPT_WIDTH - 24),
				0,
				10,
			}
			pass.visibility_function = function (content)
				local hotspot = content.hotspot
				local is_highlighted = hotspot and (hotspot.is_selected or hotspot.is_focused)

				return content.is_gamepad_active and not content.exclusive_focus and not content.is_writing and is_highlighted
			end
		elseif value == "content/ui/materials/buttons/slider_handle_line" or value == "content/ui/materials/buttons/slider_handle_fill" then
			pass.style.size = {
				SLIDER_HANDLE_SIZE,
				SLIDER_HANDLE_SIZE,
			}
		elseif value == "content/ui/materials/buttons/slider_handle_highlight" then
			pass.change_function = function (content, style)
				content = content.parent or content

				local hotspot = content.track_hotspot
				local active = content.drag_active or content.focused
				local progress = content.disabled and 0 or active and 1 or hotspot.anim_hover_progress or 0
				local size = SLIDER_HIGHLIGHT_SIZE

				style.color[1] = 255 * math.easeOutCubic(progress)
				style.size[1] = size
				style.size[2] = size
				style.offset[1] = (content.slider_horizontal_offset or 0) - (size - SLIDER_HANDLE_SIZE) * 0.5
			end
		end
	end

	return passes
end

local function checkbox_blueprint(property_width, content_width, right_margin, value_width, row_height)
	return {
		size = {
			property_width,
			row_height,
		},
		pass_template_function = function ()
			return apply_property_insets(
				CheckboxPassTemplates.settings_checkbox(content_width, row_height, value_width, 2, true),
				right_margin
			)
		end,
		init = function (parent, widget, entry, callback_name, changed_callback_name)
			local content = widget.content
			local value = entry.get_function()

			content.text = entry.display_name
			content.entry = entry
			content.option_1 = Managers.localization:localize("loc_setting_checkbox_on")
			content.option_2 = Managers.localization:localize("loc_setting_checkbox_off")
			content.option_hotspot_1.is_selected = value == true
			content.option_hotspot_2.is_selected = value ~= true
			entry.changed_callback = function (val)
				callback(parent, changed_callback_name, widget, entry, val)()
			end
		end,
		update = function (parent, widget)
			local content = widget.content
			local entry = content.entry
			local value = entry.get_function()
			local is_disabled = entry.disabled or false

			content.disabled = is_disabled

			if content.hotspot.on_pressed and not is_disabled then
				local new_value = not value

				if entry.on_activated(new_value, entry) then
					entry.changed_callback(new_value)
				end
			end

			content.option_hotspot_1.is_selected = value == true
			content.option_hotspot_2.is_selected = value ~= true
		end,
	}
end

local function initialize_slider(parent, widget, entry, callback_name, changed_callback_name, value_width)
	local content = widget.content
	local value = entry.get_function()
	local value_range = entry.max_value - entry.min_value
	local normalized_value = math.clamp(math.normalize_01(value, entry.min_value, entry.max_value), 0, 1)

	content.text = entry.display_name
	content.entry = entry
	content.is_gamepad_active = InputDevice.gamepad_active
	content.area_length = value_width
	content.step_size = entry.step_size_value / value_range
	content.committed_slider_value = normalized_value
	content.slider_value = content.committed_slider_value
	content.preview_value = value
	content.drag_previously_active = false
	content.focus_previously_active = false
	entry.changed_callback = function (changed_value)
		callback(parent, changed_callback_name, widget, entry, changed_value)()
	end

	NumericInput.init(widget, entry)
end

local function update_slider(parent, widget, input_service)
	local content = widget.content
	local entry = content.entry
	local is_disabled = entry.disabled or false
	local using_gamepad = not Managers.ui:using_cursor_navigation()
	local view = parent:parent()

	content.disabled = is_disabled
	content.is_gamepad_active = InputDevice.gamepad_active

	if content.track_hotspot and content.hotspot then
		content.track_hotspot.force_disabled = content.hotspot.force_disabled
	end

	if NumericInput.update(widget, entry, input_service, using_gamepad, is_disabled) then
		if content.is_writing and view._selected_settings_widget ~= widget then
			view:set_exclusive_focus_on_grid_widget(widget)
		elseif not content.is_writing and view._selected_settings_widget == widget then
			view:set_exclusive_focus_on_grid_widget(nil)
		end

		return false
	end

	local min_value = entry.min_value
	local max_value = entry.max_value
	local value = entry.get_function()
	local normalized_value = math.clamp(math.normalize_01(value, min_value, max_value), 0, 1)
	local drag_active = content.drag_active and not is_disabled
	local focused = content.exclusive_focus and using_gamepad and not is_disabled
	local was_dragging = content.drag_previously_active
	local was_focused = content.focus_previously_active
	local new_normalized_value
	local entered_gamepad_focus = false

	if using_gamepad and not is_disabled and not focused and content.hotspot.on_pressed then
		view:set_exclusive_focus_on_grid_widget(widget)
		focused = true
		entered_gamepad_focus = true
	end

	if drag_active or focused then
		if view._selected_settings_widget ~= widget then
			view:set_exclusive_focus_on_grid_widget(widget)
		end
	elseif was_dragging then
		view:set_exclusive_focus_on_grid_widget(nil)

		if content.committed_slider_value ~= content.slider_value then
			new_normalized_value = content.slider_value
		else
			content.preview_value = value
			if entry.cancel_preview then
				entry.cancel_preview()
			end
		end
	elseif was_focused then
		content.slider_value = content.committed_slider_value
		content.preview_value = value
		content.scroll_add = nil
		if entry.cancel_preview then
			entry.cancel_preview()
		end
	elseif normalized_value ~= content.slider_value then
		content.slider_value = normalized_value
		content.committed_slider_value = normalized_value
		content.scroll_add = nil
	end

	local slider_value_in_use = drag_active or focused or was_dragging
	local preview_value = slider_value_in_use and entry.explode_function(content.slider_value, entry) or value

	content.drag_previously_active = drag_active
	content.focus_previously_active = focused

	content.value_text = entry.format_value_function(preview_value)
	NumericInput.sync(widget, content.value_text)

	local prompt_style = widget.style.slider_action_gamepad
	local value_style = widget.style.value_text
	local renderer = view and view.ui_renderer and view:ui_renderer()

	if prompt_style and value_style and renderer then
		local value_str = tostring(content.value_text or "")

		if content._prompt_measured_text ~= value_str then
			content._prompt_measured_text = value_str

			local value_right = value_style.offset[1] + value_style.size[1]
			local num_w = Text.text_width(renderer, value_str, value_style, value_style.size)

			prompt_style.offset[1] = math.max(
				GAMEPAD_PROMPT_MIN_X,
				value_right - math.ceil(num_w) - GAMEPAD_PROMPT_GAP - GAMEPAD_PROMPT_WIDTH
			)
		end
	end

	if preview_value ~= content.preview_value then
		content.preview_value = preview_value

		if entry.preview_function then
			entry.preview_function(preview_value, entry)
		end
	end

	if focused and not entered_gamepad_focus and content.hotspot.on_pressed then
		new_normalized_value = content.slider_value
		view:set_exclusive_focus_on_grid_widget(nil)
		content.focus_previously_active = false
	end

	if new_normalized_value ~= nil then
		local new_value = entry.explode_function(new_normalized_value, entry)
		local applied_normalized_value = math.clamp(math.normalize_01(new_value, min_value, max_value), 0, 1)

		if entry.on_activated(new_value, entry) then
			entry.changed_callback(new_value)
			content.slider_value = applied_normalized_value
			content.committed_slider_value = applied_normalized_value
		else
			local current_value = entry.get_function()

			content.slider_value = math.clamp(math.normalize_01(current_value, min_value, max_value), 0, 1)
			content.committed_slider_value = content.slider_value
			content.preview_value = current_value
		end

		content.scroll_add = nil
	end

	return true
end

local function numeric_blueprint(property_width, content_width, right_margin, value_width, row_height)
	return {
		size = {
			property_width,
			row_height,
		},
		pass_template_function = function (_parent, entry, ui_renderer)
			local passes = SliderPassTemplates.settings_value_slider(
				content_width + SLIDER_SIZE_DIFFERENCE,
				row_height,
				value_width + SLIDER_SIZE_DIFFERENCE,
				true
			)

			local input_passes = NumericInput.add_passes(ui_renderer, entry, passes, row_height)

			input_passes[#input_passes + 1] = {
				pass_type = "logic",
				value = function (_pass, _renderer, _style, content)
					local slider_entry = content.entry
					local on_live = slider_entry and slider_entry.on_live_slider_value

					if not on_live then
						return
					end

					local slider_value = content.slider_value

					if content.drag_active or content.exclusive_focus then
						if slider_value ~= content._last_live_slider_value then
							content._last_live_slider_value = slider_value

							local live_value = slider_entry.explode_function(slider_value, slider_entry)

							content.value_text = slider_entry.format_value_function(live_value)
							on_live(live_value, slider_entry)
						end
					else
						content._last_live_slider_value = slider_value
					end
				end,
			}

			resize_slider_handles(input_passes, row_height)

			return apply_property_insets(input_passes, right_margin)
		end,
		init = function (parent, widget, entry, callback_name, changed_callback_name)
			initialize_slider(parent, widget, entry, callback_name, changed_callback_name, value_width)
		end,
		update = update_slider,
	}
end

local function color_blueprint(property_width, content_width, right_margin, value_width, row_height)
	local button_width = math.min(value_width, 84)
	local button_height = row_height - 12
	local passes = ListHeaderPassTemplates.list_header(content_width, row_height, true, false)

	for i = 1, #passes do
		local pass = passes[i]

		if pass.style_id == "list_header" then
			pass.style.size_addition[1] = -value_width - 24
		end
	end

	passes[#passes + 1] = {
		content_id = "color_button_hotspot",
		pass_type = "hotspot",
		style_id = "color_button_hotspot",
		content = {
			use_is_focused = true,
		},
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = {
				button_width,
				button_height,
			},
			offset = {
				-12,
				0,
				8,
			},
		},
	}
	passes[#passes + 1] = {
		pass_type = "rect",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = {
				button_width,
				button_height,
			},
			offset = {
				-12,
				0,
				6,
			},
			color = Color.terminal_corner(25.5, true),
		},
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		value = "content/ui/materials/buttons/background_selected",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = {
				button_width,
				button_height,
			},
			offset = {
				-12,
				0,
				7,
			},
			color = Color.terminal_corner(255, true),
		},
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		value = "content/ui/materials/frames/hover",
		style_id = "color_button_hover",
		style = {
			hdr = true,
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = {
				button_width,
				button_height,
			},
			size_addition = {
				0,
				0,
			},
			offset = {
				-12,
				0,
				10,
			},
			color = Color.terminal_corner(0, true),
		},
		change_function = function (content, style)
			local hotspot = content.color_button_hotspot
			local row_hotspot = content.hotspot
			local disabled = content.disabled
			local progress = not disabled
					and math.max(
						hotspot and hotspot.anim_hover_progress or 0,
						hotspot and hotspot.anim_focus_progress or 0,
						row_hotspot and row_hotspot.anim_hover_progress or 0,
						row_hotspot and row_hotspot.anim_focus_progress or 0
					)
				or 0

			style.color[1] = 255 * math.easeOutCubic(progress)

			local size_addition = ListHeaderPassTemplates.highlight_size_addition * math.easeInCubic(1 - progress)

			style.size_addition[1] = size_addition * 2
			style.size_addition[2] = size_addition * 2
			style.offset[1] = -12 + size_addition
			style.hdr = progress == 1
		end,
	}
	local swatch_width = button_width - 12
	local swatch_height = button_height - 12
	local checker_passes = ModalHelpers.create_checkerboard_passes(swatch_width, swatch_height, 6, 2, -18, 0, 6, "right", "center")

	for i = 1, #checker_passes do
		passes[#passes + 1] = checker_passes[i]
	end

	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "preview_color",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = {
				swatch_width,
				swatch_height,
			},
			offset = {
				-18,
				0,
				8,
			},
			color = {
				255,
				255,
				255,
				255,
			},
		},
	}

	apply_property_insets(passes, right_margin)

	return {
		size = {
			property_width,
			row_height,
		},
		pass_template_function = function ()
			return table.clone(passes)
		end,
		init = function (parent, widget, entry, callback_name, changed_callback_name)
			local content = widget.content
			local preview_color = widget.style.preview_color.color

			content.text = entry.display_name
			content.entry = entry
			content.preview_color = preview_color

			local function open_picker()
				if not entry.disabled then
					parent:parent():show_color_picker(entry)
				end
			end

			content.hotspot.pressed_callback = open_picker
			content.color_button_hotspot.pressed_callback = open_picker
			entry.changed_callback = function ()
				callback(parent, changed_callback_name, widget, entry)()
			end

			local color = entry.get_function()

			for i = 1, 4 do
				preview_color[i] = color[i]
			end
		end,
		update = function (parent, widget)
			local content = widget.content
			local entry = content.entry
			local is_disabled = entry.disabled or false
			local preview_color = content.preview_color
			local view = parent:parent()

			content.disabled = is_disabled
			content.hotspot.disabled = is_disabled
			content.color_button_hotspot.disabled = is_disabled
			content.color_button_hotspot.force_disabled = content.hotspot.force_disabled

			if not view:is_color_picker_active_for(entry) then
				set_style_color(preview_color, entry.get_function())
			end

			return true
		end,
	}
end

local function text_blueprint(property_width, content_width, right_margin, value_width, row_height)
	local blueprint = TextWidget.create_blueprint(content_width, value_width, row_height)
	local create_passes = blueprint.pass_template_function

	blueprint.size[1] = property_width
	blueprint.pass_template_function = function (parent, entry)
		local passes = create_passes(parent, entry, {
			content_width,
			row_height,
		})
		local input_offset = content_width - value_width

		for i = 1, #passes do
			local pass = passes[i]
			local style_id = pass.style_id or pass.value_id
			local style = pass.style

			if style_id == "display_text" or style_id == "active_placeholder" then
				style.offset[1] = input_offset + 2 + PROPERTY_TEXT_LEFT_PADDING
				style.size[1] = value_width - 4 - PROPERTY_TEXT_LEFT_PADDING * 2
			end
		end

		return apply_property_insets(passes, right_margin)
	end

	return blueprint
end

local function dropdown_blueprint(property_width, content_width, right_margin, value_width, row_height)
	local trigger_x = content_width - value_width

	return {
		size = {
			property_width,
			row_height,
		},
		pass_template_function = function ()
			local passes = NativeDropdown.create_row_trigger_passes(content_width, row_height, value_width)

			return apply_property_insets(passes, right_margin)
		end,
		init = function (parent, widget, entry, _callback_name, changed_callback_name)
			local content = widget.content

			content.text = entry.display_name
			content.entry = entry
			content.trigger_x = trigger_x
			content.trigger_width = value_width
			content.trigger_height = row_height

			local view = parent and parent.parent and parent:parent()

			local function sync_label()
				local label, is_any = entry.get_display_text()
				local renderer = view and view.ui_renderer and view:ui_renderer()

				content.value_text = NativeDropdown.fit_text(renderer, widget.style.text, label or "")
				content.value_is_any = is_any == true
			end

			sync_label()

			local function open_menu()
				if entry.disabled then
					return
				end

				local view = parent:parent()

				view:open_dropdown_for_grid_widget(
					parent,
					widget,
					entry,
					function ()
						sync_label()

						if changed_callback_name then
							callback(parent, changed_callback_name, widget, entry)()
						end
					end
				)
			end

			content.hotspot.pressed_callback = open_menu
		end,
		update = function (parent, widget)
			local content = widget.content
			local entry = content.entry

			if entry and entry.get_display_text then
				local label, is_any = entry.get_display_text()
				local view = parent and parent.parent and parent:parent()
				local renderer = view and view.ui_renderer and view:ui_renderer()

				content.value_text = NativeDropdown.fit_text(renderer, widget.style.text, label or "")
				content.value_is_any = is_any == true
			end
		end,
	}
end

return function (settings)
	local state_width = settings.state_width or settings.property_width
	local state_right_margin = settings.state_right_margin or settings.property_right_margin
	local state_content_width = state_width - state_right_margin
	local state_value_width = settings.state_value_width or settings.property_value_width
	local state_row_height = settings.state_row_height or settings.property_row_height

	return {
		component = component_blueprints(settings.component_width, settings.component_row_height),
		property = {
			checkbox = checkbox_blueprint(
				settings.property_width,
				settings.property_content_width,
				settings.property_right_margin,
				settings.property_value_width,
				settings.property_row_height
			),
			color = color_blueprint(
				settings.property_width,
				settings.property_content_width,
				settings.property_right_margin,
				settings.property_value_width,
				settings.property_row_height
			),
			dropdown = dropdown_blueprint(
				settings.property_width,
				settings.property_content_width,
				settings.property_right_margin,
				settings.property_value_width,
				settings.property_row_height
			),
			number = numeric_blueprint(
				settings.property_width,
				settings.property_content_width,
				settings.property_right_margin,
				settings.property_value_width,
				settings.property_row_height
			),
			text = text_blueprint(
				settings.property_width,
				settings.property_content_width,
				settings.property_right_margin,
				settings.property_value_width,
				settings.property_row_height
			),
		},
		state = {
			checkbox = checkbox_blueprint(state_width, state_content_width, state_right_margin, state_value_width, state_row_height),
			dropdown = dropdown_blueprint(state_width, state_content_width, state_right_margin, state_value_width, state_row_height),
			number = numeric_blueprint(state_width, state_content_width, state_right_margin, state_value_width, state_row_height),
		},
	}
end
