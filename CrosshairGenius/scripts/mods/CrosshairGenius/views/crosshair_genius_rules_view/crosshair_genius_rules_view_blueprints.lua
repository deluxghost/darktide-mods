local mod = get_mod("CrosshairGenius")
local ColorUtilities = require("scripts/utilities/ui/colors")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local condition_row_blueprint = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_condition_blueprint")
local action_row_blueprint = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_action_blueprint")
local copy_color = mod.utils.set_style_color

local MUTED_COLOR = { 255, 165, 178, 168 }
local DANGER_TEXT = { 255, 255, 128, 120 }
local DELETE_ICON = "content/ui/materials/icons/system/settings/category_interface"
local DELETE_ICON_SIZE = 34
local DELETE_HOVER_BG = { 145, 92, 22, 22 }
local DELETE_HOVER_FRAME = { 215, 246, 69, 69 }
local ICON_SHADOW_COLOR = { 210, 0, 0, 0 }
local CARD_DISABLED_BG = { 145, 16, 22, 19 }
local CARD_INVALID_BG = { 215, 48, 22, 22 }
local CARD_INVALID_SEL_BG = { 245, 76, 30, 30 }
local CARD_DRAGGING_BG = { 245, 72, 88, 48 }
local ENABLE_ON_BG = { 255, 52, 118, 76 }
local ENABLE_OFF_BG = { 210, 22, 30, 26 }
local ENABLE_INVALID_ON_BG = { 255, 178, 48, 48 }
local ENABLE_INVALID_OFF_BG = { 200, 96, 36, 36 }
local COND_TAG_BG = { 195, 22, 54, 62 }
local COND_TAG_FRAME = { 205, 86, 178, 192 }
local COND_TAG_TEXT = { 255, 146, 232, 242 }
local ACT_TAG_BG = { 195, 62, 46, 20 }
local ACT_TAG_FRAME = { 210, 212, 162, 76 }
local ACT_TAG_TEXT = { 255, 252, 218, 134 }
local COND_TEXT_COLOR = { 255, 228, 240, 236 }
local COND_TEXT_SELECTED_COLOR = { 255, 255, 255, 252 }
local COND_TEXT_DISABLED_COLOR = { 165, 192, 202, 196 }
local COND_TEXT_DISABLED_SELECTED_COLOR = { 225, 238, 242, 238 }
local ACT_TEXT_COLOR = { 255, 246, 244, 232 }
local ACT_TEXT_SELECTED_COLOR = { 255, 255, 255, 252 }
local ACT_TEXT_DISABLED_COLOR = { 170, 206, 204, 194 }
local ACT_TEXT_DISABLED_SELECTED_COLOR = { 228, 242, 240, 232 }
local COND_MORE_COLOR = { 245, 164, 236, 244 }
local COND_MORE_SELECTED_COLOR = { 255, 236, 252, 255 }
local COND_MORE_DISABLED_COLOR = { 155, 148, 194, 200 }
local COND_MORE_DISABLED_SELECTED_COLOR = { 215, 216, 236, 240 }
local ACT_MORE_COLOR = { 245, 250, 222, 148 }
local ACT_MORE_SELECTED_COLOR = { 255, 255, 248, 224 }
local ACT_MORE_DISABLED_COLOR = { 155, 204, 186, 138 }
local ACT_MORE_DISABLED_SELECTED_COLOR = { 215, 238, 228, 202 }


local function append_passes(dst, src)
	for i = 1, #src do
		dst[#dst + 1] = src[i]
	end
end

local function make_delete_icon_btn(hotspot_id, x, y, hit_w, hit_h, icon_size, vis_fn)
	local icon_x = x + math.floor((hit_w - icon_size) * 0.5)
	local icon_y = y + math.floor((hit_h - icon_size) * 0.5)
	local hover_vis = function (content)
		local root = content.parent or content
		local hotspot = root[hotspot_id]

		return (not vis_fn or vis_fn(content)) and hotspot ~= nil and hotspot.is_hover == true
	end

	return {
		{
			content_id = hotspot_id,
			style_id = hotspot_id,
			pass_type = "hotspot",
			content = {
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { hit_w, hit_h },
				offset = { x, y, 10 },
			},
			visibility_function = vis_fn,
		},
		{
			pass_type = "rect",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { hit_w - 4, hit_h - 4 },
				offset = { x + 2, y + 2, 5 },
				color = table.clone(DELETE_HOVER_BG),
			},
			visibility_function = hover_vis,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { hit_w - 4, hit_h - 4 },
				offset = { x + 2, y + 2, 6 },
				color = table.clone(DELETE_HOVER_FRAME),
			},
			visibility_function = hover_vis,
		},
		{
			pass_type = "texture",
			value = DELETE_ICON,
			style_id = hotspot_id .. "_shadow",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { icon_size, icon_size },
				offset = { icon_x + 1, icon_y + 1, 8 },
				color = table.clone(ICON_SHADOW_COLOR),
			},
			visibility_function = vis_fn,
		},
		{
			pass_type = "texture",
			value = DELETE_ICON,
			style_id = hotspot_id .. "_icon",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { icon_size, icon_size },
				offset = { icon_x, icon_y, 9 },
				color = Color.terminal_text_header(230, true),
				default_color = Color.terminal_text_header(230, true),
				hover_color = Color.ui_hud_red_light(255, true),
			},
			visibility_function = vis_fn,
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local target = hotspot and hotspot.is_hover and style.hover_color or style.default_color

				copy_color(style.color, target)
			end,
		},
	}
end

local function make_terminal_row_passes()
	return {
		{
			content_id = "hotspot",
			pass_type = "hotspot",
			content = {
				use_is_focused = false,
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/backgrounds/default_square",
			style = {
				color = Color.terminal_background(195, true),
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/gradients/gradient_vertical",
			style = {
				color = Color.terminal_background_gradient(55, true),
				offset = { 0, 0, 0 },
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				scale_to_material = true,
				color = Color.terminal_frame(145, true),
				offset = { 0, 0, 2 },
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_corner_2px",
			style = {
				scale_to_material = true,
				color = Color.terminal_corner(165, true),
				offset = { 0, 0, 3 },
			},
		},
	}
end

local function section_divider_blueprint(width)
	local text_style = table.clone(UIFontSettings.body_small)

	text_style.offset = { 10, 0, 4 }
	text_style.size = { width - 20, 28 }
	text_style.text_vertical_alignment = "center"
	text_style.text_color = table.clone(ModalHelpers.GOLD_TEXT_COLOR)

	return {
		size = { width, 28 },
		pass_template = {
			{
				pass_type = "texture",
				value = "content/ui/materials/backgrounds/default_square",
				style = {
					color = Color.terminal_background(165, true),
				},
			},
			{
				pass_type = "texture",
				value = "content/ui/materials/dividers/divider_line_01",
				style = {
					vertical_alignment = "bottom",
					size = { [2] = 2 },
					offset = { 0, 0, 2 },
					color = Color.terminal_frame(145, true),
				},
			},
			{
				pass_type = "text",
				value = "",
				value_id = "title",
				style = text_style,
			},
		},
		init = function (_parent, widget, entry)
			widget.content.title = entry.title or ""
		end,
	}
end

local function rule_card_blueprint(width, card_tag_width)
	local height = 74
	local handle_w = 22
	local status_w = 34
	local actions_w = 40
	local tag_w = card_tag_width or 44
	local tag_h = 22
	local more_w = 36

	local show_mouse_controls = function (content)
		local root = content.parent or content

		return not root.is_builtin and Managers.ui:using_cursor_navigation()
	end
	local show_handle = function (content)
		return show_mouse_controls(content) and not (content.parent or content).entry.filtered
	end
	local show_status_pill = function (content)
		return not (content.parent or content).is_builtin
	end
	local compute_tag_x = function (content)
		if content.is_builtin then
			return 12
		end

		return (show_mouse_controls(content) and handle_w or 6) + status_w + 6
	end

	local status_pill_style = table.clone(UIFontSettings.body_small)

	status_pill_style.horizontal_alignment = "left"
	status_pill_style.vertical_alignment = "center"
	status_pill_style.text_horizontal_alignment = "center"
	status_pill_style.text_vertical_alignment = "center"
	status_pill_style.size = { 22, 22 }
	status_pill_style.offset = { handle_w + 6, 0, 6 }
	status_pill_style.text_color = Color.white(255, true)

	local cond_tag_style = table.clone(UIFontSettings.body_small)

	cond_tag_style.horizontal_alignment = "left"
	cond_tag_style.vertical_alignment = "top"
	cond_tag_style.text_horizontal_alignment = "center"
	cond_tag_style.text_vertical_alignment = "center"
	cond_tag_style.offset = { handle_w + status_w + 6, 11, 6 }
	cond_tag_style.size = { tag_w, tag_h }
	cond_tag_style.font_size = 14
	cond_tag_style.text_color = table.clone(COND_TAG_TEXT)

	local act_tag_style = table.clone(cond_tag_style)

	act_tag_style.offset = { handle_w + status_w + 6, 41, 6 }
	act_tag_style.text_color = table.clone(ACT_TAG_TEXT)

	local summary_x = handle_w + status_w + 6 + tag_w + 8
	local summary_w_mouse = width - summary_x - actions_w - more_w - 14

	local cond_text_style = table.clone(UIFontSettings.body_small)

	cond_text_style.horizontal_alignment = "left"
	cond_text_style.vertical_alignment = "top"
	cond_text_style.text_vertical_alignment = "center"
	cond_text_style.drop_shadow = true
	cond_text_style.offset = { summary_x, 10, 6 }
	cond_text_style.size = { summary_w_mouse, 24 }
	cond_text_style.font_size = 15
	cond_text_style.text_color = table.clone(COND_TEXT_COLOR)

	local act_text_style = table.clone(cond_text_style)

	act_text_style.offset = { summary_x, 40, 6 }
	act_text_style.text_color = table.clone(ACT_TEXT_COLOR)

	local cond_more_style = table.clone(UIFontSettings.body_small)

	cond_more_style.horizontal_alignment = "left"
	cond_more_style.vertical_alignment = "top"
	cond_more_style.text_horizontal_alignment = "right"
	cond_more_style.text_vertical_alignment = "center"
	cond_more_style.drop_shadow = true
	cond_more_style.offset = { summary_x + summary_w_mouse, 10, 6 }
	cond_more_style.size = { more_w, 24 }
	cond_more_style.font_size = 14
	cond_more_style.text_color = table.clone(COND_MORE_COLOR)

	local act_more_style = table.clone(cond_more_style)

	act_more_style.offset = { summary_x + summary_w_mouse, 40, 6 }
	act_more_style.text_color = table.clone(ACT_MORE_COLOR)

	local delete_x = width - 36 - 8
	local delete_btn_passes = make_delete_icon_btn("delete_hotspot", delete_x, 19, 36, 36, DELETE_ICON_SIZE, show_mouse_controls)
	local delete_hotspot_pass = table.remove(delete_btn_passes, 1)

	local passes = {
		{
			pass_type = "logic",
			value = function (_pass, _renderer, _style, content)
				local disabled = content.hotspot and content.hotspot.force_disabled

				if content.drag_hotspot then
					content.drag_hotspot.force_disabled = disabled
				end
				if content.enable_hotspot then
					content.enable_hotspot.force_disabled = disabled
				end
				if content.delete_hotspot then
					content.delete_hotspot.force_disabled = disabled
				end
			end,
		},
		{
			content_id = "drag_hotspot",
			pass_type = "hotspot",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { handle_w, height },
				offset = { 0, 0, 8 },
			},
			visibility_function = show_handle,
		},
		{
			content_id = "enable_hotspot",
			pass_type = "hotspot",
			content = {
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { status_w, height },
				offset = { handle_w, 0, 8 },
			},
			visibility_function = show_status_pill,
		},
		delete_hotspot_pass,
		{
			content_id = "hotspot",
			pass_type = "hotspot",
			content = {
				use_is_focused = true,
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
		},
		{
			pass_type = "texture",
			style_id = "background",
			value = "content/ui/materials/backgrounds/default_square",
			style = {
				color = Color.terminal_background(210, true),
				default_color = Color.terminal_background(210, true),
				selected_color = Color.terminal_background_selected(235, true),
				disabled_color = table.clone(CARD_DISABLED_BG),
				error_color = table.clone(CARD_INVALID_BG),
				error_selected_color = table.clone(CARD_INVALID_SEL_BG),
				dragging_color = table.clone(CARD_DRAGGING_BG),
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target

				if content.is_dragging then
					target = style.dragging_color
				elseif content.is_invalid then
					target = hotspot.is_selected and style.error_selected_color or style.error_color
				elseif not content.is_enabled then
					target = hotspot.is_selected and style.selected_color or style.disabled_color
				else
					target = hotspot.is_selected and style.selected_color or style.default_color
				end

				copy_color(style.color, target)
			end,
		},
		{
			pass_type = "texture",
			style_id = "background_gradient",
			value = "content/ui/materials/gradients/gradient_vertical",
			style = {
				color = Color.terminal_background_gradient(90, true),
				default_color = Color.terminal_background_gradient(255, true),
				selected_color = Color.terminal_frame_selected(255, true),
				error_color = { 255, 196, 56, 56 },
				offset = { 0, 0, 1 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local progress = math.max(
					hotspot.anim_hover_progress or 0,
					hotspot.anim_select_progress or 0,
					hotspot.anim_focus_progress or 0
				)
				local src = content.is_invalid and style.error_color or (hotspot.is_selected or hotspot.is_hover)
						and style.selected_color or style.default_color

				copy_color(style.color, src)
				style.color[1] = (content.is_enabled and 45 or 20) + 145 * progress
			end,
		},
		{
			pass_type = "texture",
			style_id = "frame",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				scale_to_material = true,
				color = Color.terminal_frame(165, true),
				default_color = Color.terminal_frame(165, true),
				selected_color = Color.terminal_frame_selected(255, true),
				offset = { 0, 0, 2 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = content.is_invalid
						and (content.is_enabled and ModalHelpers.INVALID_TEXT_HOVER_COLOR or ModalHelpers.INVALID_TEXT_COLOR)
					or (hotspot.is_selected or hotspot.is_hover) and style.selected_color or style.default_color

				copy_color(style.color, target)
			end,
		},
		{
			pass_type = "texture",
			style_id = "corner",
			value = "content/ui/materials/frames/frame_corner_2px",
			style = {
				scale_to_material = true,
				color = Color.terminal_corner(185, true),
				default_color = Color.terminal_corner(185, true),
				selected_color = Color.terminal_corner_selected(255, true),
				offset = { 0, 0, 3 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = content.is_invalid
						and (content.is_enabled and ModalHelpers.INVALID_TEXT_HOVER_COLOR or ModalHelpers.INVALID_TEXT_COLOR)
					or (hotspot.is_selected or hotspot.is_hover) and style.selected_color or style.default_color

				copy_color(style.color, target)
			end,
		},
	}

	local number_style = table.clone(UIFontSettings.body_small)

	number_style.size = { 40, 18 }
	number_style.horizontal_alignment = "left"
	number_style.text_horizontal_alignment = "left"
	number_style.text_vertical_alignment = "top"
	number_style.vertical_alignment = "top"
	number_style.offset = { 5, 3, 6 }
	number_style.font_size = 14
	number_style.text_color = table.clone(MUTED_COLOR)
	passes[#passes + 1] = {
		pass_type = "text",
		value_id = "number",
		style = number_style,
		visibility_function = show_status_pill,
	}

	local dot_xs = { 7, 14 }
	local dot_ys = { 28, 35, 42 }

	for _, dx in ipairs(dot_xs) do
		for _, dy in ipairs(dot_ys) do
			passes[#passes + 1] = {
				pass_type = "circle",
				style = {
					horizontal_alignment = "left",
					vertical_alignment = "top",
					size = { 4, 4 },
					offset = { dx, dy, 4 },
					color = Color.terminal_text_header(180, true),
					default_color = Color.terminal_text_header(180, true),
					hover_color = Color.terminal_text_header_selected(255, true),
				},
				visibility_function = show_handle,
				change_function = function (content, style)
					local hover = content.drag_hotspot and content.drag_hotspot.is_hover
					local target = (hover or content.is_dragging) and style.hover_color or style.default_color

					copy_color(style.color, target)
				end,
			}
		end
	end

	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "status_pill_bg",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "center",
			size = { 22, 22 },
			offset = { handle_w + 6, 0, 4 },
			color = table.clone(ENABLE_ON_BG),
		},
		visibility_function = show_status_pill,
		change_function = function (content, style)
			local target

			if content.is_invalid then
				target = content.is_enabled and ENABLE_INVALID_ON_BG or ENABLE_INVALID_OFF_BG
			else
				target = content.is_enabled and ENABLE_ON_BG or ENABLE_OFF_BG
			end

			copy_color(style.color, target)
			style.offset[1] = (show_mouse_controls(content) and handle_w or 6) + 6
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "status_pill_frame",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "center",
			size = { 22, 22 },
			offset = { handle_w + 6, 0, 5 },
			color = Color.terminal_frame(195, true),
		},
		visibility_function = show_status_pill,
		change_function = function (content, style)
			style.offset[1] = (show_mouse_controls(content) and handle_w or 6) + 6
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "status_glyph",
		style_id = "status_glyph",
		style = status_pill_style,
		visibility_function = show_status_pill,
		change_function = function (content, style)
			style.offset[1] = (show_mouse_controls(content) and handle_w or 6) + 6
		end,
	}

	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "cond_tag_bg",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { tag_w, tag_h },
			offset = { handle_w + status_w + 6, 11, 4 },
			color = table.clone(COND_TAG_BG),
		},
		change_function = function (content, style)
			style.offset[1] = compute_tag_x(content)
			style.color[1] = content.is_enabled and COND_TAG_BG[1] or 95
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "cond_tag_frame",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { tag_w, tag_h },
			offset = { handle_w + status_w + 6, 11, 5 },
			color = table.clone(COND_TAG_FRAME),
		},
		change_function = function (content, style)
			style.offset[1] = compute_tag_x(content)
			style.color[1] = content.is_enabled and COND_TAG_FRAME[1] or 95
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = mod:localize("crosshair_genius_rule_conditions_header"),
		style_id = "cond_tag",
		style = cond_tag_style,
		change_function = function (content, style)
			style.offset[1] = compute_tag_x(content)
			style.text_color[1] = content.is_enabled and 255 or 125
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "cond_text",
		style_id = "cond_text",
		style = cond_text_style,
		change_function = function (content, style)
			local mouse_ctrl = show_mouse_controls(content)
			local base_x = compute_tag_x(content) + tag_w + 8
			local text_w = width - base_x - (mouse_ctrl and actions_w or 0) - more_w - 14
			local hotspot = content.hotspot
			local highlighted = hotspot and (hotspot.is_selected or hotspot.is_hover)
			local target

			if content.is_enabled then
				target = highlighted and COND_TEXT_SELECTED_COLOR or COND_TEXT_COLOR
			else
				target = highlighted and COND_TEXT_DISABLED_SELECTED_COLOR or COND_TEXT_DISABLED_COLOR
			end

			style.offset[1] = base_x
			style.size[1] = text_w
			copy_color(style.text_color, target)
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "cond_more",
		style_id = "cond_more",
		style = cond_more_style,
		change_function = function (content, style)
			local mouse_ctrl = show_mouse_controls(content)
			local right_edge = width - (mouse_ctrl and actions_w or 0) - 10
			local hotspot = content.hotspot
			local highlighted = hotspot and (hotspot.is_selected or hotspot.is_hover)
			local target

			if content.is_enabled then
				target = highlighted and COND_MORE_SELECTED_COLOR or COND_MORE_COLOR
			else
				target = highlighted and COND_MORE_DISABLED_SELECTED_COLOR or COND_MORE_DISABLED_COLOR
			end

			style.offset[1] = right_edge - more_w
			copy_color(style.text_color, target)
		end,
	}

	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "act_tag_bg",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { tag_w, tag_h },
			offset = { handle_w + status_w + 6, 41, 4 },
			color = table.clone(ACT_TAG_BG),
		},
		change_function = function (content, style)
			style.offset[1] = compute_tag_x(content)
			style.color[1] = content.is_enabled and ACT_TAG_BG[1] or 95
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "act_tag_frame",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = {
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { tag_w, tag_h },
			offset = { handle_w + status_w + 6, 41, 5 },
			color = table.clone(ACT_TAG_FRAME),
		},
		change_function = function (content, style)
			style.offset[1] = compute_tag_x(content)
			style.color[1] = content.is_enabled and ACT_TAG_FRAME[1] or 95
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = mod:localize("crosshair_genius_rule_actions_header"),
		style_id = "act_tag",
		style = act_tag_style,
		change_function = function (content, style)
			style.offset[1] = compute_tag_x(content)
			style.text_color[1] = content.is_enabled and 255 or 125
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "act_text",
		style_id = "act_text",
		style = act_text_style,
		change_function = function (content, style)
			local mouse_ctrl = show_mouse_controls(content)
			local base_x = compute_tag_x(content) + tag_w + 8
			local text_w = width - base_x - (mouse_ctrl and actions_w or 0) - more_w - 14
			local hotspot = content.hotspot
			local highlighted = hotspot and (hotspot.is_selected or hotspot.is_hover)
			local target

			if content.is_enabled then
				target = highlighted and ACT_TEXT_SELECTED_COLOR or ACT_TEXT_COLOR
			else
				target = highlighted and ACT_TEXT_DISABLED_SELECTED_COLOR or ACT_TEXT_DISABLED_COLOR
			end

			style.offset[1] = base_x
			style.size[1] = text_w
			copy_color(style.text_color, target)
		end,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "act_more",
		style_id = "act_more",
		style = act_more_style,
		change_function = function (content, style)
			local mouse_ctrl = show_mouse_controls(content)
			local right_edge = width - (mouse_ctrl and actions_w or 0) - 10
			local hotspot = content.hotspot
			local highlighted = hotspot and (hotspot.is_selected or hotspot.is_hover)
			local target

			if content.is_enabled then
				target = highlighted and ACT_MORE_SELECTED_COLOR or ACT_MORE_COLOR
			else
				target = highlighted and ACT_MORE_DISABLED_SELECTED_COLOR or ACT_MORE_DISABLED_COLOR
			end

			style.offset[1] = right_edge - more_w
			copy_color(style.text_color, target)
		end,
	}

	append_passes(passes, delete_btn_passes)

	return {
		size = { width, height },
		pass_template = passes,
		init = function (parent, widget, entry, callback_name)
			local content = widget.content

			content.entry = entry
			content.is_builtin = entry.is_builtin == true
			content.number = tostring(entry.user_index or "")
			content.is_enabled = entry.enabled == true
			content.is_invalid = entry.invalid_reason ~= nil
			content.status_glyph = content.is_invalid and "!" or (content.is_enabled and ModalHelpers.CHECK_GLYPH or "")
			content.cond_text = entry.cond_text or ""
			content.cond_more = entry.cond_more or ""
			content.act_text = entry.act_text or ""
			content.act_more = entry.act_more or ""
			content.is_dragging = false
			content.hotspot.is_selected = entry.is_selected and entry.is_selected() or false

			content.hotspot.pressed_callback = function ()
				if (content.enable_hotspot and content.enable_hotspot.is_hover) or (content.drag_hotspot and content.drag_hotspot.is_hover)
					or (content.delete_hotspot and content.delete_hotspot.is_hover)
				then
					return
				end

				if callback_name then
					callback(parent, callback_name, widget, entry)()
				end
			end

			content.enable_hotspot.pressed_callback = function ()
				if entry.on_toggle_enabled then
					entry.on_toggle_enabled()
				end
			end
			content.delete_hotspot.pressed_callback = function ()
				if entry.on_delete then
					entry.on_delete()
				end
			end
		end,
		update = function (_parent, widget)
			local content = widget.content
			local entry = content.entry

			if entry then
				if entry.is_selected then
					content.hotspot.is_selected = entry.is_selected()
				end
				if entry.is_dragging then
					content.is_dragging = entry.is_dragging()
				end
			end
		end,
	}
end

local function hint_row_blueprint(width)
	local text_style = table.clone(UIFontSettings.body)

	text_style.offset = { 16, 6, 4 }
	text_style.size = { width - 32, 32 }
	text_style.text_vertical_alignment = "center"
	text_style.text_color = table.clone(MUTED_COLOR)

	return {
		size = { width, 42 },
		pass_template = {
			{
				pass_type = "text",
				value = "",
				value_id = "text",
				style = text_style,
			},
		},
		init = function (_parent, widget, entry)
			widget.content.text = entry.text or ""
		end,
	}
end

return function (settings)
	local left_inner = settings.left_width - 14
	local right_inner = settings.right_width - 14
	local shared = {
		MUTED_COLOR = MUTED_COLOR,
		DANGER_TEXT = DANGER_TEXT,
		DELETE_ICON_SIZE = DELETE_ICON_SIZE,
		append_passes = append_passes,
		make_delete_icon_btn = make_delete_icon_btn,
		make_terminal_row_passes = make_terminal_row_passes,
	}

	return {
		rule_list = {
			section_divider = section_divider_blueprint(left_inner),
			hint = hint_row_blueprint(left_inner),
			rule = rule_card_blueprint(left_inner, settings.card_tag_width),
		},
		conditions = {
			condition = condition_row_blueprint(shared, right_inner),
			hint = hint_row_blueprint(right_inner),
		},
		actions = {
			action = action_row_blueprint(shared, right_inner),
			hint = hint_row_blueprint(right_inner),
		},
	}
end
