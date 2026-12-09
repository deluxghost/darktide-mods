local mod = get_mod("CrosshairGenius")
local InputDevice = require("scripts/managers/input/input_device")
local ListHeaderPassTemplates = require("scripts/ui/pass_templates/list_header_templates")
local TextInputUtils = mod.load_module("views/elements/text_input_utils")

local TextWidget = {}

local ENABLED_ALPHA = 255
local DISABLED_ALPHA = 128
local PLACEHOLDER_ENABLED_ALPHA = TextInputUtils.TERMINAL_PLACEHOLDER_ALPHA
local PLACEHOLDER_DISABLED_ALPHA = TextInputUtils.TERMINAL_PLACEHOLDER_DISABLED_ALPHA
local TEXT_VERTICAL_OFFSET = 2

local function create_passes(size, value_width, value_height)
	local x_offset = size[1] - value_width
	local inset = 2
	local inner_x = x_offset + inset
	local inner_y = inset
	local inner_w = value_width - inset * 2
	local inner_h = value_height - inset * 2
	local passes = ListHeaderPassTemplates.list_header(x_offset, value_height, true)
	local input_passes = TextInputUtils.clone_terminal_input_field()

	for i = 1, #input_passes do
		local pass = input_passes[i]
		local style_id = pass.style_id or pass.value_id

		if pass.pass_type == "hotspot" then
			pass.content_id = "input_hotspot"
			pass.style_id = "input_hotspot"
			pass.content = {
				use_is_focused = true,
			}
			style_id = pass.style_id
		end

		if style_id ~= "text" then
			pass.style = pass.style or {}
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.size_addition = { 0, 0 }

			if pass.pass_type == "hotspot" then
				pass.style.offset = { x_offset, 0, 8 }
				pass.style.size = { value_width, value_height }
			elseif style_id == "focused" then
				pass.style.offset = { x_offset, 0, 1 }
				pass.style.size = { value_width, value_height }
				pass.visibility_function = function (content)
					local hotspot = content.input_hotspot

					return not content.disabled and (content.is_writing or hotspot.is_focused or hotspot.is_selected)
				end
			elseif style_id == "background" then
				pass.style.offset = { inner_x, inner_y, 2 }
				pass.style.size = { inner_w, inner_h }
			elseif style_id == "baseline" then
				pass.style.offset = { inner_x, inner_y + inner_h - 2, 3 }
				pass.style.size = { inner_w, 2 }
			elseif style_id == "selection" then
				pass.style.offset = { inner_x + 8, inner_y + 4, 4 }
				pass.style.size = { 0, inner_h - 8 }
			elseif style_id == "input_caret" then
				pass.style.offset = { inner_x + 8, inner_y + 4, 6 }
				pass.style.size = { 2, inner_h - 8 }
			elseif style_id == "limit_text" then
				pass.style.offset = { inner_x + 8, inner_y, 5 }
				pass.style.size = { inner_w - 16, inner_h }
				pass.style.text_vertical_alignment = "center"
				pass.visibility_function = function (content)
					return content.max_length and content.show_length_limit
				end
			elseif pass.pass_type == "text" or pass.pass_type == "text_input" then
				pass.style.offset = {
					inner_x + 8,
					inner_y + TEXT_VERTICAL_OFFSET,
					5,
				}
				pass.style.size = { inner_w - 16, inner_h }
				pass.style.text_vertical_alignment = "center"
				pass.style.text_horizontal_alignment = "left"
			else
				pass.style.offset = { inner_x, inner_y, 3 }
				pass.style.size = { inner_w, inner_h }
			end
		end
	end

	passes[#passes + 1] = {
		pass_type = "logic",
		value = function (pass_, renderer_, style_, content)
			local hotspot = content.hotspot
			local input_hotspot = content.input_hotspot

			input_hotspot.force_disabled = hotspot.force_disabled
			input_hotspot.is_focused = hotspot.is_focused or content.is_writing
			input_hotspot.is_selected = hotspot.is_focused or hotspot.is_selected or content.is_writing
		end,
	}

	table.append(passes, input_passes)

	return passes
end

local function is_text_valid(content, value)
	if content.max_length and Utf8.string_length(value) > content.max_length then
		return false
	end

	return not content.validate or content.validate(value)
end

local function restore_setting_value(content)
	TextInputUtils.reset_input_text(content, content.setting_value)
end

local function cancel_editing(content)
	content.is_writing = false
	content.cancel_editing_requested = nil
	TextInputUtils.clear_selection(content)
	restore_setting_value(content)
end

local function finish_editing(content, entry)
	TextInputUtils.restore_selected_text(content)
	content.is_writing = false
	content.cancel_editing_requested = nil

	local input_text = content.input_text

	if not is_text_valid(content, input_text) then
		restore_setting_value(content)

		return
	end

	if input_text ~= content.setting_value and entry.on_activated(input_text) then
		content.setting_value = input_text
		entry.changed_callback(input_text)
	else
		restore_setting_value(content)
	end
end

local function update_disabled_style(style, is_disabled)
	local alpha = is_disabled and DISABLED_ALPHA or ENABLED_ALPHA

	style.background.color[1] = alpha
	style.baseline.color[1] = alpha
	style.display_text.text_color[1] = alpha
	style.limit_text.text_color[1] = alpha
	style.active_placeholder.text_color[1] = is_disabled and PLACEHOLDER_DISABLED_ALPHA or PLACEHOLDER_ENABLED_ALPHA
end

TextWidget.create_blueprint = function (grid_width, value_width, value_height)
	return {
		size = {
			grid_width,
			value_height,
		},
		pass_template_function = function (parent_, config_, size)
			return create_passes(size, value_width, value_height)
		end,
		init = function (parent, widget, entry, callback_name_, changed_callback_name)
			local content = widget.content
			local current_value = entry.get_function()

			content.input_text = current_value
			content.max_length = entry.max_length
			content.placeholder_text = entry.placeholder_text
			content.setting_value = current_value
			content.show_length_limit = entry.show_length_limit
			content.validate = entry.validate
			content.text = entry.display_name or Managers.localization:localize("loc_settings_option_unavailable")
			content.entry = entry

			entry.changed_callback = function (changed_value)
				callback(parent, changed_callback_name, widget, entry)()
			end
		end,
		update = function (parent, widget, input_service)
			local content = widget.content
			local entry = content.entry
			local hotspot = content.hotspot
			local input_hotspot = content.input_hotspot
			local is_disabled = entry.disabled or false
			local gamepad_active = InputDevice.gamepad_active
			local view = parent:parent()

			content.disabled = is_disabled
			hotspot.disabled = is_disabled
			input_hotspot.disabled = is_disabled

			update_disabled_style(widget.style, is_disabled)

			if is_disabled and content.is_writing then
				finish_editing(content, entry)
			end

			if content.is_writing and content.cancel_editing_requested then
				cancel_editing(content)
				content._was_writing = false
			elseif content.is_writing and input_service then
				local pressed_escape = input_service:get("back")
				local pressed_confirm = not gamepad_active and input_service:get("confirm_pressed")
				local clicked_away = not gamepad_active and input_service:get("left_pressed") and not input_hotspot.is_hover

				if pressed_escape then
					cancel_editing(content)
					content._was_writing = false
				elseif pressed_confirm or clicked_away then
					finish_editing(content, entry)
					content._was_writing = false
				end
			end

			if content._was_writing and not content.is_writing then
				finish_editing(content, entry)
			elseif not content.is_writing then
				local current_value = entry.get_function()

				if content.input_text ~= content.setting_value then
					finish_editing(content, entry)
				elseif content.setting_value ~= current_value then
					TextInputUtils.reset_input_text(content, current_value)
					content.setting_value = current_value
				end

				TextInputUtils.clear_selection(content)
			end

			content._was_writing = content.is_writing

			if content.is_writing and view._selected_settings_widget ~= widget then
				view:set_exclusive_focus_on_grid_widget(widget)
			elseif not content.is_writing and view._selected_settings_widget == widget then
				view:set_exclusive_focus_on_grid_widget(nil)
			end

			TextInputUtils.update_validation_style(widget.style, not content.is_writing or is_text_valid(content, content.input_text))
		end,
	}
end

return TextWidget
