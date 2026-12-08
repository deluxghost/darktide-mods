local mod = get_mod("SoloPlay")
local InputDevice = require("scripts/managers/input/input_device")
local Text = require("scripts/utilities/ui/text")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local SliderPassTemplates = require("scripts/ui/pass_templates/slider_pass_templates")
local view_settings = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view_settings")

local SLIDER_ENDPLATE_WIDTH = 4
local SLIDER_THUMB_SIZE = 38
local MODIFIER_PROMPT_WIDTH = 40
local MODIFIER_VALUE_RIGHT = view_settings.slider_size[1] - view_settings.slider_setting_width - 6

local function clamp_normalized_slider_value(entry, slider_value)
	if not entry or not entry.clamp_bounds_function or slider_value == nil then
		return slider_value
	end
	local min_value, max_value = entry.min_value, entry.max_value
	if min_value == nil or max_value == nil or max_value <= min_value then
		return slider_value
	end
	local allowed_min, allowed_max = entry.clamp_bounds_function(entry)
	local norm_min = math.normalize_01(allowed_min or min_value, min_value, max_value)
	local norm_max = math.normalize_01(allowed_max or max_value, min_value, max_value)
	return math.clamp(slider_value, norm_min, norm_max)
end

local modifier_slider_template = table.clone(
	SliderPassTemplates.settings_value_slider(
		view_settings.slider_size[1],
		view_settings.slider_size[2],
		view_settings.slider_setting_width,
		true
	)
)
local track_hotspot_index
for index, pass in ipairs(modifier_slider_template) do
	if pass.value_id == "text" then
		pass.style.font_size = 18
		pass.style.offset[1] = 15
		pass.style.size[1] = 285
	elseif pass.value_id == "value_text" then
		pass.style_id = "value_text"
	elseif pass.style_id == "slider_action_gamepad" then
		pass.style.horizontal_alignment = "left"
		pass.style.text_horizontal_alignment = "right"
		pass.style.size = { MODIFIER_PROMPT_WIDTH, view_settings.slider_size[2] }
		pass.style.offset = { MODIFIER_VALUE_RIGHT - MODIFIER_PROMPT_WIDTH - 24, 0, 10 }
	elseif pass.style_id == "track_hotspot" then
		track_hotspot_index = index
	end
end
if track_hotspot_index then
	-- Clamp before track_hotspot computes thumb offset so the handle stops cleanly at bounds without 1-frame overshoot.
	table.insert(modifier_slider_template, track_hotspot_index, {
		pass_type = "logic",
		value = function (pass, renderer, style, content, position, size)
			local entry = content.entry
			if entry and entry.clamp_bounds_function and content.slider_value ~= nil then
				content.slider_value = clamp_normalized_slider_value(entry, content.slider_value)
			end
		end,
	})
end
modifier_slider_template[#modifier_slider_template + 1] = {
	style_id = "setting_indicator",
	pass_type = "rect",
	style = {
		vertical_alignment = "center",
		color = Color.terminal_corner_hover(255, true),
		size = { 2, 45 },
		offset = { 8, 0, 0 },
	},
}

local function update_slider_position(widget)
	-- Disabled native sliders skip the thumb-position callback.
	local slider_area_width = widget.style.track_hotspot.size[1] - (SLIDER_ENDPLATE_WIDTH * 2 + SLIDER_THUMB_SIZE)
	local slider_horizontal_offset = widget.style.slider_track_endplate_left.offset[1] + SLIDER_ENDPLATE_WIDTH
	widget.content.slider_horizontal_offset = slider_horizontal_offset + widget.content.slider_value * slider_area_width
end

local slider_init_function = function (parent, widget, entry)
	local view = parent
	if parent.__class_name == "ViewElementGrid" then
		view = parent._parent
	end
	local content = widget.content

	content.entry = entry
	content.step_size = entry.normalized_step_size

	if not entry.normalized_step_size and entry.step_size_value then
		local value_range = entry.max_value - entry.min_value
		content.step_size = entry.step_size_value / value_range
	end

	content.apply_on_drag = entry.apply_on_drag and true

	local get_function = entry.get_function
	local value = get_function(entry)

	content.text = entry.display_name or "n/a"
	if entry.modifier_name then
		content.text = view:_get_modifier_display_name(entry.modifier_name, value)
	end
	if entry.format_value_function then
		content.value_text = entry.format_value_function(value)
	end
	content.is_gamepad_active = InputDevice.gamepad_active

	content.slider_value = math.normalize_01(value, entry.min_value, entry.max_value)
	content.previous_slider_value = content.slider_value
	update_slider_position(widget)

	entry.pressed_callback = function ()
		local is_disabled = entry.is_disabled
		if is_disabled then
			return
		end
		callback(view, "cb_on_slider_pressed", widget, entry)()
	end
end

local slider_update_function = function (parent, widget, input_service, dt, t)
	local view = parent
	if parent.__class_name == "ViewElementGrid" then
		view = parent._parent
	end
	local content = widget.content
	local entry = content.entry
	local is_disabled = entry.disabled or false
	content.disabled = is_disabled
	content.is_gamepad_active = InputDevice.gamepad_active

	local using_gamepad = not Managers.ui:using_cursor_navigation()
	local min_value = entry.min_value
	local max_value = entry.max_value
	local get_function = entry.get_function
	local explode_function = entry.explode_function
	local value = get_function(entry)
	local normalized_value = math.normalize_01(value, min_value, max_value)
	local on_drag_value = entry.on_drag_value
	local on_activated = entry.on_activated
	local format_value_function = entry.format_value_function
	local drag_value, new_normalized_value
	local apply_on_drag = content.apply_on_drag and not is_disabled
	local drag_active = content.drag_active and not is_disabled
	local drag_previously_active = content.drag_previously_active and not is_disabled
	local focused = content.exclusive_focus and using_gamepad and not is_disabled

	if is_disabled then
		if content.drag_active and IS_WINDOWS then
			Window.set_clip_cursor(false)
		end
		content.drag_active = nil
		content.input_offset = nil
		content.scroll_add = nil
	end

	if entry.clamp_bounds_function and content.slider_value ~= nil then
		content.slider_value = clamp_normalized_slider_value(entry, content.slider_value)
	end

	if drag_active or focused then
		local slider_value = content.slider_value

		drag_value = slider_value and explode_function(slider_value, entry) or get_function(entry)
	elseif not focused or drag_previously_active then
		local previous_slider_value = content.previous_slider_value
		local slider_value = content.slider_value

		if drag_previously_active then
			if previous_slider_value ~= slider_value then
				new_normalized_value = slider_value
				drag_value = slider_value and explode_function(slider_value, entry) or get_function(entry)
			end
		elseif normalized_value ~= slider_value then
			content.slider_value = normalized_value
			content.previous_slider_value = normalized_value
			content.scroll_add = nil
		end

		content.previous_slider_value = slider_value
	end

	content.drag_previously_active = drag_active

	local display_value = format_value_function(drag_value or value)

	if display_value then
		content.value_text = display_value
		if entry.modifier_name then
			if view._get_modifier_display_name then
				content.text = view:_get_modifier_display_name(entry.modifier_name, drag_value or value)
			end
			local prompt_style = widget.style.slider_action_gamepad
			local value_style = widget.style.value_text
			if prompt_style and value_style and view._ui_renderer then
				local value_str = tostring(display_value)
				if content._prompt_measured_text ~= value_str then
					content._prompt_measured_text = value_str
					local num_w = Text.text_width(
						view._ui_renderer,
						value_str,
						value_style,
						{ 80, view_settings.slider_size[2] }
					)
					prompt_style.offset[1] = math.max(
						15,
						MODIFIER_VALUE_RIGHT - math.ceil(num_w) - 8 - MODIFIER_PROMPT_WIDTH
					)
				end
			end
		end
		if on_drag_value then
			on_drag_value(drag_value or value, entry)
		end
	end

	local hotspot = content.hotspot

	if hotspot.on_pressed and not is_disabled then
		if focused then
			new_normalized_value = content.slider_value
		elseif using_gamepad and entry.pressed_callback then
			entry.pressed_callback()
		end
	end

	if
		apply_on_drag
		and drag_value
		and not new_normalized_value
		and content.slider_value ~= content.previous_slider_value
	then
		new_normalized_value = content.slider_value
	end

	if new_normalized_value then
		local new_value = explode_function(new_normalized_value, entry)

		on_activated(new_value, entry)

		content.slider_value = new_normalized_value
		content.previous_slider_value = new_normalized_value
		content.scroll_add = nil
	end

	update_slider_position(widget)
end

local havoc_badge_pass_function = function (rank)
	local rank_badges = view_settings.havoc_rank_badges
	local letter_size = {
		40.95,
		40.95,
	}
	local letter_margin = 8.57
	local current_rank = rank
	local current_rank_badge = rank_badges[#rank_badges]

	for i = 1, #rank_badges do
		local rank_badge = rank_badges[i]
		local level = rank_badge.level
		if current_rank and current_rank < level then
			current_rank_badge = rank_badges[i - 1]
			break
		end
	end

	local pass_templates = {}

	pass_templates[#pass_templates + 1] = {
		value_id = "current_havoc_rank_badge",
		style_id = "current_havoc_rank_badge",
		pass_type = "texture",
		value = "content/ui/materials/base/ui_default_base",
		style = {
			horizontal_alignment = "center",
			color = Color.white(255, true),
			offset = {
				0,
				0,
				10,
			},
			size = view_settings.havoc_badge_size,
			material_values = {
				texture_map = current_rank_badge.texture,
			},
		},
	}

	local current_rank_to_string = tostring(current_rank)
	local current_rank_width = (letter_size[1] - letter_margin * 2) * #current_rank_to_string
	local start_next_offset = (view_settings.havoc_badge_size[1] - current_rank_width) * 0.5 - letter_margin

	for i = 1, #current_rank_to_string do
		local rank_number = tonumber(string.sub(current_rank_to_string, i, i))
		local x_offset = start_next_offset + (letter_size[1] - letter_margin * 2) * (i - 1)

		pass_templates[#pass_templates + 1] = {
			pass_type = "texture",
			value = "content/ui/materials/frames/havoc_numbers",
			value_id = "current_havoc_rank_value_" .. i,
			style_id = "current_havoc_rank_value_" .. i,
			style = {
				horizontal_alignment = "left",
				start_offset_y = 48,
				size = {
					letter_size[1],
					letter_size[2],
				},
				color = Color.white(255, true),
				offset = {
					x_offset,
					48,
					6,
				},
				material_values = {
					number = rank_number,
				},
			},
		}
	end
	return pass_templates
end

local condition_item_size = view_settings.havoc_condition_item_size
local condition_item_w, condition_item_h = condition_item_size[1], condition_item_size[2]
local condition_text_default_color = Color.terminal_text_header(255, true)
local condition_text_hover_color = Color.terminal_text_header_selected(255, true)
local condition_bar_default_color = Color.golden_rod(235, true)
local condition_bar_hover_color = Color.terminal_corner_selected(255, true)

local havoc_condition_item_template = {
	{
		pass_type = "hotspot",
		content_id = "hotspot",
		content = {
			on_hover_sound = UISoundEvents.default_mouse_hover,
		},
	},
	{
		pass_type = "rect",
		style = {
			color = { 42, 22, 28, 22 },
			offset = { 0, 0, 0 },
		},
	},
	{
		pass_type = "rect",
		style = {
			color = Color.terminal_background_gradient_selected(105, true),
			offset = { 0, 0, 1 },
		},
		visibility_function = function (c)
			return c.hotspot.is_hover and not c.hotspot.disabled
		end,
	},
	{
		pass_type = "rect",
		style_id = "accent_bar",
		style = {
			color = Color.golden_rod(235, true),
			size = { 3, condition_item_h },
			offset = { 0, 0, 2 },
		},
		change_function = function (c, style)
			local src = (c.hotspot.is_hover and not c.hotspot.disabled) and condition_bar_hover_color
				or condition_bar_default_color
			style.color[1] = src[1]
			style.color[2] = src[2]
			style.color[3] = src[3]
			style.color[4] = src[4]
		end,
	},
	{
		pass_type = "texture",
		value_id = "icon",
		style_id = "icon",
		value = "content/ui/materials/icons/generic/danger",
		style = {
			color = Color.golden_rod(255, true),
			size = { 24, 24 },
			offset = { 12, math.floor((condition_item_h - 24) * 0.5), 3 },
		},
	},
	{
		pass_type = "text",
		value_id = "display_name",
		style_id = "display_name",
		value = "",
		style = table.merge_recursive(table.clone(UIFontSettings.body), {
			font_type = "proxima_nova_bold",
			font_size = 18,
			text_horizontal_alignment = "left",
			text_vertical_alignment = "center",
			size = { condition_item_w - 56, condition_item_h },
			offset = { 46, 0, 3 },
			text_color = Color.terminal_text_header(255, true),
		}),
		change_function = function (c, style)
			local src = (c.hotspot.is_hover and not c.hotspot.disabled) and condition_text_hover_color
				or condition_text_default_color
			style.text_color[1] = src[1]
			style.text_color[2] = src[2]
			style.text_color[3] = src[3]
			style.text_color[4] = src[4]
		end,
	},
}

local blueprints = {
	spacing_vertical = {
		size = {
			view_settings.grid_settings.grid_size[1],
			10,
		},
	},
	condition_spacing = {
		size = {
			condition_item_w,
			8,
		},
	},
	havoc_condition_item = {
		size = condition_item_size,
		pass_template = havoc_condition_item_template,
		init = function (parent, widget, entry)
			local c = widget.content
			c.condition_id = entry.condition_id
			c.icon = entry.icon
			c.full_name = entry.full_name
			c.display_name = entry.display_name
			c.description = entry.description
		end,
	},
	modifier_slider = {
		size = view_settings.slider_size,
		pass_template = modifier_slider_template,
		init = slider_init_function,
		update = slider_update_function,
	},
	havoc_difficulty_slider = {
		size = view_settings.difficulty_slider_size,
		pass_template = SliderPassTemplates.value_slider(
			view_settings.difficulty_slider_size[1],
			view_settings.difficulty_slider_size[2],
			0,
			true
		),
		init = slider_init_function,
		update = slider_update_function,
	},
	havoc_badge = {
		pass_template_function = havoc_badge_pass_function,
	},
}

return blueprints
