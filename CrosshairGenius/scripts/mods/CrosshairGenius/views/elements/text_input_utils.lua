local InputDevice = require("scripts/managers/input/input_device")
local TextInputPassTemplates = require("scripts/ui/pass_templates/text_input_pass_templates")

local TextInputUtils = {}

local VALID_TEXT_CHANNEL = 255
local INVALID_TEXT_CHANNEL = 70
local TERMINAL_PLACEHOLDER_ALPHA = 200
local TERMINAL_PLACEHOLDER_DISABLED_ALPHA = 100

TextInputUtils.TERMINAL_PLACEHOLDER_ALPHA = TERMINAL_PLACEHOLDER_ALPHA
TextInputUtils.TERMINAL_PLACEHOLDER_DISABLED_ALPHA = TERMINAL_PLACEHOLDER_DISABLED_ALPHA

TextInputUtils.reset_input_text = function (content, text)
	text = text or ""
	content.input_text = text
	content.display_text = text
	content._input_text = nil
	content.caret_position = Utf8.string_length(text) + 1
	content._caret_position = nil
	content._input_text_first_visible_pos = 1
	content.force_caret_update = true
end

TextInputUtils.restore_selected_text = function (content)
	if content.selected_text and content.selected_text ~= "" and (content.input_text == nil or content.input_text == "") then
		content.input_text = content.selected_text
	end
end

TextInputUtils.clear_selection = function (content)
	TextInputUtils.restore_selected_text(content)
	content.selected_text = nil
	content._selection_start = nil
	content._selection_end = nil
	content._selection_changed = nil
	content._is_selecting = nil
	content.last_input = nil
end

local function update_writing_state(hotspot_content)
	if not hotspot_content.on_pressed then
		return
	end

	hotspot_content.double_click_timer = 0

	local content = hotspot_content.parent

	if not content.is_writing then
		content.is_writing = true

		local input_text = content.input_text

		if input_text and Utf8.string_length(input_text) > 0 and not content.selected_text then
			content.input_text = ""
			content.selected_text = input_text
		end
	elseif content.selected_text and content.selected_text ~= "" then
		TextInputUtils.clear_selection(content)
	else
		content.is_writing = false
	end
end

local function clone_with_three_state(template)
	local passes = table.clone(template)

	for i = 1, #passes do
		local pass = passes[i]

		if pass.pass_type == "hotspot" then
			pass.change_function = update_writing_state
		elseif pass.style_id == "focused" then
			pass.visibility_function = function (content)
				local hotspot = content.hotspot

				return hotspot ~= nil and not hotspot.disabled
					and (content.is_writing or (hotspot.use_is_focused and hotspot.is_focused) or hotspot.is_selected)
			end
		end
	end

	return passes
end

TextInputUtils.clone_simple_input_field = function ()
	return clone_with_three_state(TextInputPassTemplates.simple_input_field)
end

TextInputUtils.clone_terminal_input_field = function ()
	local passes = clone_with_three_state(TextInputPassTemplates.terminal_input_field)

	for i = 1, #passes do
		local pass = passes[i]

		if pass.style_id == "active_placeholder" and pass.style then
			pass.style.text_color = Color.terminal_text_header(TERMINAL_PLACEHOLDER_ALPHA, true)

			break
		end
	end

	return passes
end

TextInputUtils.update_validation_style = function (style, is_valid)
	local text_color = style.display_text.text_color

	text_color[2] = VALID_TEXT_CHANNEL
	text_color[3] = is_valid and VALID_TEXT_CHANNEL or INVALID_TEXT_CHANNEL
	text_color[4] = is_valid and VALID_TEXT_CHANNEL or INVALID_TEXT_CHANNEL
end

TextInputUtils.finish_editing = function (content)
	content.is_writing = false
	TextInputUtils.clear_selection(content)
end

TextInputUtils.update_state = function (content, input_service, focused)
	local hotspot = content.hotspot
	local gamepad_active = InputDevice.gamepad_active
	local result

	if content.is_writing then
		local pressed_cancel = input_service and input_service:get("back")
		local pressed_confirm = not gamepad_active and input_service and input_service:get("confirm_pressed")
		local clicked_away = not gamepad_active and input_service and input_service:get("left_pressed") and not hotspot.is_hover

		if pressed_cancel then
			TextInputUtils.finish_editing(content)
			result = "cancelled"
		elseif pressed_confirm or clicked_away then
			TextInputUtils.finish_editing(content)
			result = "confirmed"
		end
	else
		TextInputUtils.clear_selection(content)
	end

	local active_focus = (focused or content.is_writing) == true

	hotspot.is_focused = active_focus
	hotspot.is_selected = active_focus

	return result
end

return TextInputUtils
