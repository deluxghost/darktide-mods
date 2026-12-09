local mod = get_mod("CrosshairGenius")
local ColorUtilities = require("scripts/utilities/ui/colors")
local DropdownPassTemplates = require("scripts/ui/pass_templates/dropdown_pass_templates")
local ListHeaderPassTemplates = require("scripts/ui/pass_templates/list_header_templates")
local Text = require("scripts/utilities/ui/text")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")

local NativeDropdown = {}

local OPTION_DEFAULT_COLOR = Color.terminal_text_body(255, true)
local OPTION_SELECTED_COLOR = Color.terminal_text_header_selected(255, true)
local TRIGGER_OPAQUE_BG = { 255, 18, 25, 22 }
local COMPACT_ARROW_SIZE = { 22, 12 }
local COMPACT_ARROW_MARGIN = 12
local MAX_VISIBLE_OPTIONS = 8
local MIN_STAGE_TOP = 50
local MAX_STAGE_BOTTOM = 1030
local MIN_SCREEN_X = 20
local MAX_SCREEN_X = 1900
local MAX_EXPANDED_WIDTH = 560
local SCROLLBAR_WIDTH = 10

local function utf8_len(text)
	if Utf8 and Utf8.string_length then
		return Utf8.string_length(text)
	end

	return #text
end

local function utf8_sub(text, from, to)
	if to < from then
		return ""
	end
	if Utf8 and Utf8.sub_string then
		return Utf8.sub_string(text, from, to)
	end

	return string.sub(text, from, to)
end

local function measure_single_line_width(ui_renderer, style, text, height)
	local w, _, _, caret = Text.text_size(
		ui_renderer,
		text,
		style,
		{ 100000, height },
		true
	)

	return math.ceil(math.max(w or 0, caret and caret[1] or 0))
end

local function truncate_single_line(ui_renderer, style, text, max_w, height)
	local ellipsis = "..."

	if measure_single_line_width(ui_renderer, style, ellipsis, height) >= max_w then
		return ellipsis
	end

	local lo = 0
	local hi = utf8_len(text)
	local best = 0

	while lo <= hi do
		local mid = math.floor((lo + hi) * 0.5)
		local candidate = utf8_sub(text, 1, mid) .. ellipsis

		if measure_single_line_width(ui_renderer, style, candidate, height) <= max_w then
			best = mid
			lo = mid + 1
		else
			hi = mid - 1
		end
	end

	local trimmed = mod.utils.trimmed(utf8_sub(text, 1, best))

	return trimmed .. ellipsis
end

local function fit_text(ui_renderer, style, text)
	text = text or ""

	if not ui_renderer or not style or not style.size or text == "" then
		return text
	end

	local addition = style.size_addition
	local width = math.max(16, style.size[1] + (addition and addition[1] or 0))
	local height = math.max(16, style.size[2] + (addition and addition[2] or 0))

	if style.dropdown_full_text ~= text or style.dropdown_fit_width ~= width then
		style.dropdown_full_text = text
		style.dropdown_fit_width = width

		local max_w = math.max(16, width - 2)

		if measure_single_line_width(ui_renderer, style, text, height) <= max_w then
			style.dropdown_display_text = text
		else
			local prefix, suffix = string.match(text, "^(.-)%s+({#.-)$")

			if prefix and suffix then
				local suffix_w = measure_single_line_width(ui_renderer, style, "  " .. suffix, height)
				local avail_prefix_w = max_w - suffix_w

				if avail_prefix_w >= 24 then
					style.dropdown_display_text = truncate_single_line(ui_renderer, style, prefix, avail_prefix_w, height) .. "  " .. suffix
				else
					style.dropdown_display_text = suffix
				end
			else
				style.dropdown_display_text = truncate_single_line(ui_renderer, style, text, max_w, height)
			end
		end
	end

	return style.dropdown_display_text
end

local function is_compact(area_width, height)
	return (area_width or 0) < 280 or (height or 0) < 42
end

local function measure_option_text_width(ui_renderer, font_style, text)
	text = text or ""

	if text == "" then
		return 0
	end
	if ui_renderer then
		local w, _, _, caret = Text.text_size(
			ui_renderer,
			text,
			font_style,
			{ 100000, 1000 },
			true
		)

		return math.ceil(math.max(w or 0, caret and caret[1] or 0))
	end

	return Utf8.string_length(text) * (font_style.font_size or 20)
end

local function compute_expanded_panel_layout(ui_renderer, trigger_x, trigger_width, trigger_height, options, multi, has_scrollbar)
	local compact = is_compact(trigger_width, trigger_height)
	local font_style = table.clone(UIFontSettings.list_button)

	if compact then
		font_style.font_size = 18
	end

	local max_text_w = 0

	for i = 1, #options do
		local opt = options[i]
		local label = opt and (opt.display_name or opt.name or tostring(opt.id)) or ""
		local w = measure_option_text_width(ui_renderer, font_style, label)

		if w > max_text_w then
			max_text_w = w
		end
	end

	local left_pad = multi and 34 or 12
	local right_pad = 16 + (has_scrollbar and (SCROLLBAR_WIDTH + 6) or 0)
	local desired_width = max_text_w + left_pad + right_pad
	local screen_cap = MAX_SCREEN_X - MIN_SCREEN_X
	local max_width = math.min(screen_cap, math.max(trigger_width, MAX_EXPANDED_WIDTH))
	local panel_width = math.clamp(desired_width, trigger_width, max_width)
	local panel_x = trigger_x

	if panel_x + panel_width > MAX_SCREEN_X then
		panel_x = trigger_x + trigger_width - panel_width
	end

	panel_x = math.clamp(panel_x, MIN_SCREEN_X, MAX_SCREEN_X - panel_width)

	return panel_width, panel_x - trigger_x
end

local function adjust_compact_metrics(passes, width, height, area_width, visible, multi, panel_width, panel_offset_x)
	local compact = is_compact(area_width, height)
	local header = width - area_width
	local expanded_w = panel_width or area_width
	local expanded_x = panel_offset_x or header
	local arrow_size = compact and COMPACT_ARROW_SIZE or { 38, 20 }
	local arrow_margin = compact and COMPACT_ARROW_MARGIN or 30
	local arrow_clearance = arrow_size[1] + arrow_margin * 2
	local font_size = compact and 18 or nil

	-- Opaque backing under the trigger bar to hide underlying trigger text.
	table.insert(passes, 1, {
		pass_type = "rect",
		style_id = "trigger_opaque_bg",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { area_width, height },
			offset = { header, 0, 0 },
			color = table.clone(TRIGGER_OPAQUE_BG),
		},
	})

	local dropdown_bg_pass

	for i = 1, #passes do
		local pass = passes[i]
		local style = pass.style
		local sid = pass.style_id

		if sid == "background" then
			style.horizontal_alignment = "left"
			style.offset[1] = header
			style.offset[3] = 2
			style.size = { area_width, height }
		elseif pass.pass_type == "rect" and not sid then
			style.horizontal_alignment = "left"
			style.offset[1] = header
			style.offset[3] = 1
			style.size = { area_width, height }
		elseif sid == "fill" or sid == "line" then
			style.size = { arrow_size[1], arrow_size[2] }
			style.offset[1] = -arrow_margin
		elseif sid == "frame" then
			style.size = { area_width, height }
		elseif sid == "dropdown_background" then
			if pass.pass_type == "rect" then
				dropdown_bg_pass = pass
			end
			if style then
				style.horizontal_alignment = "left"
				style.offset[1] = expanded_x
				style.size[1] = expanded_w
			end
		elseif sid == "scrollbar_hotspot" or sid == "scrollbar_track" or sid == "thumb" then
			style.horizontal_alignment = "left"
			style.offset[1] = expanded_x + expanded_w - SCROLLBAR_WIDTH
		elseif sid == "text" and pass.value_id == "value_text" then
			if compact then
				style.font_size = font_size
			end

			style.horizontal_alignment = "left"
			style.text_horizontal_alignment = "left"
			style.offset[1] = header + 12
			style.size = {
				math.max(20, area_width - arrow_clearance + arrow_margin - 12),
				height,
			}
			style.size_addition = { 0, 0 }

			local orig_change = pass.change_function

			pass.change_function = function (content, s)
				if content.value_is_any then
					local target = ModalHelpers.MUTED_TEXT_COLOR

					s.text_color[1] = target[1]
					s.text_color[2] = target[2]
					s.text_color[3] = target[3]
					s.text_color[4] = target[4]
					s.hdr = false
				elseif orig_change then
					orig_change(content, s)
				end
			end
		end
	end

	if dropdown_bg_pass then
		passes[#passes + 1] = {
			pass_type = "hotspot",
			content_id = "panel_bg_hotspot",
			style_id = "panel_bg_hotspot",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { expanded_w, height * visible },
				offset = { expanded_x, height, 1 },
			},
			visibility_function = function (content, style)
				local root = content.parent or content

				return dropdown_bg_pass.visibility_function(root, style)
			end,
			change_function = function (content, style)
				local root = content.parent or content
				local area_h = height * (root.num_visible_options or visible)

				style.size[1] = root.area_width or expanded_w
				style.size[2] = area_h
				style.offset[2] = root.grow_downwards and height or -area_h
			end,
		}
		passes[#passes + 1] = {
			pass_type = "texture",
			style_id = "dropdown_frame",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { expanded_w, height * visible },
				size_addition = { 0, -height * visible },
				offset = { expanded_x, height, 14 },
				color = Color.terminal_frame(195, true),
			},
			visibility_function = dropdown_bg_pass.visibility_function,
			change_function = function (content, style)
				dropdown_bg_pass.change_function(content, style)
				style.color[1] = math.min(style.color[1], 195)
			end,
		}
	end

	for row = 1, visible do
		local text_id = "option_text_" .. row
		local hotspot_id = "option_hotspot_" .. row
		local outline_id = "outline_" .. row

		for i = 1, #passes do
			local pass = passes[i]

			if pass.style_id == hotspot_id then
				pass.style.horizontal_alignment = "left"
				pass.style.offset[1] = expanded_x
				pass.style.size[1] = expanded_w
			elseif pass.style_id == outline_id then
				pass.style.horizontal_alignment = "left"
				pass.style.offset[1] = expanded_x
				pass.style.size[1] = expanded_w

				local orig_outline_change = pass.change_function

				pass.change_function = function (content, s)
					orig_outline_change(content, s)

					local size_addition = (s.size_addition and s.size_addition[1] or 0) * 0.5

					s.offset[1] = expanded_x - size_addition
				end
			elseif pass.style_id == text_id then
				if font_size then
					pass.style.font_size = font_size
				end

				pass.style.horizontal_alignment = "left"
				pass.style.text_horizontal_alignment = "left"

				if multi then
					local check = table.clone(pass)

					check.value_id = "check_" .. row
					check.style_id = "check_" .. row
					check.style.horizontal_alignment = "left"
					check.style.text_horizontal_alignment = "center"
					check.style.size = { 22, height }
					check.style.size_addition = { 0, 0 }
					check.style.offset[1] = expanded_x + 10
					check.style.default_color = Color.terminal_text_header_selected(255, true)
					pass.style.offset[1] = expanded_x + 34
					pass.style.size = { math.max(20, expanded_w - 52), height }
					pass.style.size_addition = { 0, 0 }
					passes[#passes + 1] = check
				else
					pass.style.offset[1] = expanded_x + 12
					pass.style.size = { math.max(20, expanded_w - 28), height }
					pass.style.size_addition = { 0, 0 }
				end

				break
			end
		end
	end

	return passes
end

NativeDropdown.build_overlay_passes = function (width, height, visible, multi, area_width, panel_width, panel_offset_x)
	local area = area_width or width
	local passes = DropdownPassTemplates.settings_dropdown(width, height, area, visible, true)

	for i, pass in ipairs(passes) do
		if pass.content_id == "option_hotspot_1" then
			table.remove(passes, i - 1)

			break
		end
	end

	return adjust_compact_metrics(passes, width, height, area, visible, multi, panel_width, panel_offset_x)
end

NativeDropdown.create_row_trigger_passes = function (content_width, row_height, value_width)
	local full = DropdownPassTemplates.settings_dropdown(content_width, row_height, value_width, 1, true)
	local passes = {}

	for i = 1, #full do
		local pass = full[i]
		local sid = pass.style_id
		local cid = pass.content_id

		local is_excluded = sid == "dropdown_background" or sid == "scrollbar_hotspot" or sid == "scrollbar_track" or sid == "thumb"
			or sid == "icon" or (sid and string.sub(sid, 1, 7) == "option_")
			or (sid and string.sub(sid, 1, 8) == "outline_") or (cid and string.sub(cid, 1, 7) == "option_")
			or cid == "scrollbar_hotspot" or (pass.pass_type == "logic" and sid ~= "hotspot")

		if not is_excluded then
			passes[#passes + 1] = pass
		end
	end

	local compact = is_compact(value_width, row_height)
	local arrow_size = compact and COMPACT_ARROW_SIZE or { 38, 20 }
	local arrow_margin = compact and COMPACT_ARROW_MARGIN or 30
	local arrow_clearance = arrow_size[1] + arrow_margin * 2
	local header_width = content_width - value_width

	for i = 1, #passes do
		local pass = passes[i]
		local sid = pass.style_id

		if sid == "fill" or sid == "line" then
			pass.style.size = { arrow_size[1], arrow_size[2] }
			pass.style.offset[1] = -arrow_margin
		elseif sid == "text" and pass.value_id == "value_text" then
			if compact then
				pass.style.font_size = 18
			end

			pass.style.horizontal_alignment = "left"
			pass.style.text_horizontal_alignment = "left"
			pass.style.offset[1] = header_width + 12
			pass.style.size = {
				math.max(20, value_width - arrow_clearance + arrow_margin - 12),
				row_height,
			}
			pass.style.size_addition = { 0, 0 }
		elseif sid == "frame" then
			pass.change_function = function (content, style)
				local progress = content.highlight_progress or 0

				style.color[1] = 255 * math.easeOutCubic(progress)

				local size_addition = ListHeaderPassTemplates.highlight_size_addition * math.easeInCubic(1 - progress)

				style.size_addition[1] = size_addition * 2
				style.size_addition[2] = size_addition * 2
				style.offset[1] = size_addition
				style.offset[2] = -size_addition
				style.hdr = progress == 1
			end
		end
	end

	return passes
end

NativeDropdown.create_compact_trigger_passes = function (hotspot_id, text_id, x, y, width, height, is_any_flag_id)
	local arrow_size = COMPACT_ARROW_SIZE
	local arrow_margin = COMPACT_ARROW_MARGIN
	local text_width = math.max(20, width - arrow_size[1] - arrow_margin - 18)
	local text_style = table.clone(UIFontSettings.list_button)

	text_style.font_size = 18
	text_style.horizontal_alignment = "left"
	text_style.vertical_alignment = "top"
	text_style.text_horizontal_alignment = "left"
	text_style.text_vertical_alignment = "center"
	text_style.offset = { x + 12, y, 8 }
	text_style.size = { text_width, height }
	text_style.size_addition = { 0, 0 }
	text_style.default_color = Color.terminal_text_header(255, true)
	text_style.hover_color = Color.terminal_text_header_selected(255, true)
	text_style.disabled_color = Color.terminal_text_body_dark(255, true)
	text_style.text_color = Color.terminal_text_header(255, true)

	local arrow_x = x + width - arrow_size[1] - arrow_margin
	local arrow_y = y + math.floor((height - arrow_size[2]) * 0.5)

	return {
		{
			content_id = hotspot_id,
			pass_type = "hotspot",
			style_id = hotspot_id,
			content = {
				use_is_focused = true,
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_dropdown_expand,
			},
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { width, height },
				offset = { x, y, 10 },
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/buttons/background_selected",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { width, height },
				offset = { x, y, 2 },
				color = Color.terminal_corner(255, true),
			},
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local disabled = hotspot and hotspot.disabled

				style.color[1] = disabled and 160 or 255
			end,
		},
		{
			pass_type = "rect",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { width, height },
				offset = { x, y, 1 },
				color = Color.terminal_corner(25.5, true),
			},
			change_function = function (content, style)
				local hotspot = content[hotspot_id]

				style.color[1] = hotspot and hotspot.disabled and 0 or 25.5
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/buttons/dropdown_fill",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { arrow_size[1], arrow_size[2] },
				color = Color.black(255, true),
				offset = { arrow_x, arrow_y, 4 },
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/buttons/dropdown_line",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { arrow_size[1], arrow_size[2] },
				default_color = Color.terminal_icon(255, true),
				disabled_color = Color.terminal_text_body_dark(255, true),
				hover_color = Color.terminal_icon_selected(255, true),
				color = Color.terminal_icon(255, true),
				offset = { arrow_x, arrow_y, 5 },
			},
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local disabled = hotspot and hotspot.disabled
				local default_color = disabled and style.disabled_color or style.default_color
				local hover_color = disabled and style.disabled_color or style.hover_color
				local progress = hotspot
						and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0)
					or 0

				ColorUtilities.color_lerp(default_color, hover_color, progress, style.color)
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/hover",
			style = {
				hdr = true,
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { width, height },
				size_addition = { 0, 0 },
				color = Color.terminal_corner(0, true),
				offset = { x, y, 9 },
			},
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local disabled = hotspot and hotspot.disabled
				local progress = not disabled and hotspot
						and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0)
					or 0

				style.color[1] = 255 * math.easeOutCubic(progress)

				local size_addition = ListHeaderPassTemplates.highlight_size_addition * math.easeInCubic(1 - progress)

				style.size_addition[1] = size_addition * 2
				style.size_addition[2] = size_addition * 2
				style.offset[1] = x - size_addition
				style.offset[2] = y - size_addition
				style.hdr = progress == 1
			end,
		},
		{
			pass_type = "text",
			value = "",
			value_id = text_id,
			style_id = text_id,
			style = text_style,
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local disabled = hotspot and hotspot.disabled
				local is_any = is_any_flag_id and content[is_any_flag_id]
				local default_color = disabled and style.disabled_color or is_any and ModalHelpers.MUTED_TEXT_COLOR or style.default_color
				local hover_color = disabled and style.disabled_color or style.hover_color
				local progress = hotspot
						and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0)
					or 0

				ColorUtilities.color_lerp(default_color, hover_color, progress, style.text_color)
			end,
		},
	}
end

NativeDropdown.fit_text = fit_text
NativeDropdown.compute_expanded_panel_layout = compute_expanded_panel_layout

return NativeDropdown
