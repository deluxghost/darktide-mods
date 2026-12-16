local mod = get_mod("CrosshairGenius")
local ColorUtilities = require("scripts/utilities/ui/colors")
local ListHeaderPassTemplates = require("scripts/ui/pass_templates/list_header_templates")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local NativeDropdown = mod.load_module("views/elements/native_dropdown")
local copy_color = mod.utils.set_style_color

return function (shared, width)
	local DANGER_TEXT = shared.DANGER_TEXT
	local DELETE_ICON_SIZE = shared.DELETE_ICON_SIZE
	local append_passes = shared.append_passes
	local make_delete_icon_btn = shared.make_delete_icon_btn
	local make_terminal_row_passes = shared.make_terminal_row_passes

local function make_native_picker_button_passes(hotspot_id, x, y, w, h, vis_fn, error_flag_id, dynamic_x_key)
	local passes = {
		{
			content_id = hotspot_id,
			pass_type = "hotspot",
			style_id = hotspot_id,
			content = {
				use_is_focused = true,
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { w, h },
				offset = { x, y, 10 },
			},
			visibility_function = vis_fn,
		},
		{
			pass_type = "rect",
			style_id = hotspot_id .. "_bg",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { w, h },
				offset = { x, y, 1 },
				color = Color.terminal_corner(25.5, true),
			},
			visibility_function = vis_fn,
			change_function = function (content, style)
				local hotspot = content[hotspot_id]

				style.color[1] = hotspot and hotspot.disabled and 0 or 25.5
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/buttons/background_selected",
			style_id = hotspot_id .. "_frame",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { w, h },
				offset = { x, y, 2 },
				color = Color.terminal_corner(255, true),
			},
			visibility_function = vis_fn,
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local disabled = hotspot and hotspot.disabled

				style.color[1] = disabled and 160 or 255
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/hover",
			style_id = hotspot_id .. "_hover",
			style = {
				hdr = true,
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { w, h },
				size_addition = { 0, 0 },
				color = Color.terminal_corner(0, true),
				offset = { x, y, 9 },
			},
			visibility_function = vis_fn,
			change_function = function (content, style)
				local hotspot = content[hotspot_id]
				local disabled = hotspot and hotspot.disabled
				local progress = not disabled and hotspot
						and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0)
					or 0

				style.color[1] = 255 * math.easeOutCubic(progress)

				local size_addition = ListHeaderPassTemplates.highlight_size_addition * math.easeInCubic(1 - progress)
				local base_x = dynamic_x_key and content[dynamic_x_key] or x

				style.size_addition[1] = size_addition * 2
				style.size_addition[2] = size_addition * 2
				style.offset[1] = base_x - size_addition
				style.offset[2] = y - size_addition
				style.hdr = progress == 1
			end,
		},
	}

	if error_flag_id then
		passes[#passes + 1] = {
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { w, h },
				offset = { x, y, 6 },
				color = table.clone(DANGER_TEXT),
			},
			visibility_function = function (content)
				local root = content.parent or content

				return vis_fn(content) and root[error_flag_id] == true
			end,
		}
	end

	return passes
end

local function action_row_blueprint(width)
	local height = 48
	local row_y = 6
	local ctrl_h = 36
	local del_w = 36
	local del_x = width - del_w - 8
	local slot_specs = {
		{ x = 10, w = 190 },
		{ x = 208, w = 210 },
		{ x = 426, w = 310 },
		{ x = 466, w = 270 },
	}
	local crosshair_x = 208
	local crosshair_w = 400
	local color_x = 744
	local color_w = 280

	local passes = make_terminal_row_passes()

	passes[#passes + 1] = {
		pass_type = "logic",
		value = function (_pass, _renderer, _style, content)
			local disabled = content.hotspot and content.hotspot.force_disabled

			for s = 1, #slot_specs do
				local h = content["slot_hotspot_" .. s]

				if h then
					h.force_disabled = disabled
				end
			end
			if content.crosshair_hotspot then
				content.crosshair_hotspot.force_disabled = disabled
			end
			if content.color_hotspot then
				content.color_hotspot.force_disabled = disabled
			end
			if content.delete_hotspot then
				content.delete_hotspot.force_disabled = disabled
			end
		end,
	}

	for s = 1, #slot_specs do
		local spec = slot_specs[s]
		local dd_passes = NativeDropdown.create_compact_trigger_passes(
			"slot_hotspot_" .. s,
			"slot_text_" .. s,
			spec.x,
			row_y,
			spec.w,
			ctrl_h,
			"slot_is_any_" .. s
		)
		local vis_fn = function (content)
			return (content.parent or content)["slot_visible_" .. s] == true
		end

		for i = 1, #dd_passes do
			dd_passes[i].visibility_function = vis_fn
			dd_passes[i].style_id = dd_passes[i].style_id or ("act_slot_" .. s .. "_p_" .. i)
		end

		append_passes(passes, dd_passes)

		passes[#passes + 1] = {
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style_id = "act_slot_" .. s .. "_error_frame",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { spec.w, ctrl_h },
				offset = { spec.x, row_y, 6 },
				color = table.clone(DANGER_TEXT),
			},
			visibility_function = function (content)
				local root = content.parent or content

				return root["slot_visible_" .. s] == true and root["slot_is_error_" .. s] == true
			end,
		}
	end

	local override_arrow_style = table.clone(UIFontSettings.list_button)

	override_arrow_style.font_size = 18
	override_arrow_style.horizontal_alignment = "left"
	override_arrow_style.vertical_alignment = "top"
	override_arrow_style.text_horizontal_alignment = "center"
	override_arrow_style.text_vertical_alignment = "center"
	override_arrow_style.offset = { 422, row_y, 8 }
	override_arrow_style.size = { 40, ctrl_h }
	override_arrow_style.size_addition = { 0, 0 }
	override_arrow_style.text_color = Color.terminal_text_body_sub_header(255, true)

	passes[#passes + 1] = {
		pass_type = "text",
		value = "->",
		style_id = "override_arrow",
		style = override_arrow_style,
		visibility_function = function (content)
			return (content.parent or content).has_override_arrow == true
		end,
	}

	local ch_vis = function (content)
		return (content.parent or content).has_crosshair_btn == true
	end
	local ch_text_style = table.clone(UIFontSettings.list_button)

	ch_text_style.font_size = 18
	ch_text_style.horizontal_alignment = "left"
	ch_text_style.vertical_alignment = "top"
	ch_text_style.text_horizontal_alignment = "left"
	ch_text_style.text_vertical_alignment = "center"
	ch_text_style.offset = { crosshair_x + 12, row_y, 8 }
	ch_text_style.size = { crosshair_w - 24, ctrl_h }
	ch_text_style.size_addition = { 0, 0 }
	ch_text_style.default_color = Color.terminal_text_header(255, true)
	ch_text_style.hover_color = Color.terminal_text_header_selected(255, true)
	ch_text_style.disabled_color = Color.terminal_text_body_dark(255, true)
	ch_text_style.text_color = Color.terminal_text_header(255, true)

	append_passes(
		passes,
		make_native_picker_button_passes("crosshair_hotspot", crosshair_x, row_y, crosshair_w, ctrl_h, ch_vis, "crosshair_is_error")
	)
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "crosshair_text",
		style_id = "crosshair_text",
		style = ch_text_style,
		visibility_function = ch_vis,
		change_function = function (content, style)
			local hotspot = content.crosshair_hotspot
			local disabled = hotspot and hotspot.disabled
			local default_color = disabled and style.disabled_color or style.default_color
			local hover_color = disabled and style.disabled_color or style.hover_color
			local progress = hotspot
					and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0) or 0

			ColorUtilities.color_lerp(default_color, hover_color, progress, style.text_color)
		end,
	}

	local col_vis = function (content)
		return (content.parent or content).has_color_btn == true
	end
	local col_text_style = table.clone(UIFontSettings.list_button)

	col_text_style.font_size = 18
	col_text_style.horizontal_alignment = "left"
	col_text_style.vertical_alignment = "top"
	col_text_style.text_horizontal_alignment = "left"
	col_text_style.text_vertical_alignment = "center"
	col_text_style.offset = { color_x + 96, row_y, 8 }
	col_text_style.size = { color_w - 106, ctrl_h }
	col_text_style.size_addition = { 0, 0 }
	col_text_style.default_color = Color.terminal_text_header(255, true)
	col_text_style.hover_color = Color.terminal_text_header_selected(255, true)
	col_text_style.disabled_color = Color.terminal_text_body_dark(255, true)
	col_text_style.text_color = Color.terminal_text_header(255, true)

	local col_label_style = table.clone(col_text_style)

	col_label_style.font_size = 16
	col_label_style.text_horizontal_alignment = "left"
	col_label_style.offset = { color_x + 42, row_y, 8 }
	col_label_style.size = { 50, ctrl_h }
	col_label_style.default_color = Color.terminal_text_body_sub_header(255, true)
	col_label_style.hover_color = Color.terminal_text_header(255, true)
	col_label_style.disabled_color = Color.terminal_text_body_dark(255, true)
	col_label_style.text_color = Color.terminal_text_body_sub_header(255, true)

	local color_pass_base_x = {}
	local color_passes = {}
	local color_btn_passes = make_native_picker_button_passes("color_hotspot", color_x, row_y, color_w, ctrl_h, col_vis, nil, "color_x")

	append_passes(color_passes, color_btn_passes)

	local checker_passes = ModalHelpers.create_checkerboard_passes(22, 22, 2, 2, color_x + 10, row_y + 7, 4, "left", "top", col_vis)

	for i = 1, #checker_passes do
		checker_passes[i].style_id = checker_passes[i].style_id or ("color_checker_" .. i)
	end

	append_passes(color_passes, checker_passes)
	append_passes(color_passes, {
		{
			pass_type = "rect",
			style_id = "color_swatch",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { 22, 22 },
				offset = { color_x + 10, row_y + 7, 6 },
				color = { 255, 255, 255, 255 },
			},
			visibility_function = col_vis,
			change_function = function (content, style)
				if content.preview_color then
					copy_color(style.color, content.preview_color)
				end
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style_id = "color_swatch_frame",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { 22, 22 },
				offset = { color_x + 10, row_y + 7, 7 },
				color = Color.white(180, true),
			},
			visibility_function = col_vis,
		},
		{
			pass_type = "text",
			value = "",
			value_id = "color_label_text",
			style_id = "color_label_text",
			style = col_label_style,
			visibility_function = function (content)
				local root = content.parent or content

				return col_vis(content) and root.color_label_text ~= nil and root.color_label_text ~= ""
			end,
			change_function = function (content, style)
				local hotspot = content.color_hotspot
				local disabled = hotspot and hotspot.disabled
				local default_color = disabled and style.disabled_color or style.default_color
				local hover_color = disabled and style.disabled_color or style.hover_color
				local progress = hotspot
						and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0)
					or 0

				ColorUtilities.color_lerp(default_color, hover_color, progress, style.text_color)
			end,
		},
		{
			pass_type = "text",
			value = "",
			value_id = "color_text",
			style_id = "color_text",
			style = col_text_style,
			visibility_function = col_vis,
			change_function = function (content, style)
				local hotspot = content.color_hotspot
				local disabled = hotspot and hotspot.disabled
				local default_color = disabled and style.disabled_color or style.default_color
				local hover_color = disabled and style.disabled_color or style.hover_color
				local progress = hotspot
						and math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0, hotspot.anim_focus_progress or 0)
					or 0

				ColorUtilities.color_lerp(default_color, hover_color, progress, style.text_color)
			end,
		},
	})

	for i = 1, #color_passes do
		local pass = color_passes[i]

		if pass.style_id and pass.style and pass.style.offset then
			color_pass_base_x[pass.style_id] = pass.style.offset[1]
		end
	end

	append_passes(passes, color_passes)

	append_passes(
		passes,
		make_delete_icon_btn(
			"delete_hotspot",
			del_x,
			row_y,
			del_w,
			ctrl_h,
			DELETE_ICON_SIZE,
			function (content)
				return (content.parent or content).editable == true and Managers.ui:using_cursor_navigation()
			end
		)
	)

	return {
		size = { width, height },
		pass_template = passes,
		init = function (parent, widget, entry)
			local content = widget.content

			content.entry = entry
			content.editable = entry.editable == true

			local slots = entry.slots or {}
			local view = parent and parent.parent and parent:parent()
			local renderer = view and view.ui_renderer and view:ui_renderer()

			for s = 1, #slot_specs do
				local slot = slots[s]
				local visible = slot ~= nil
				local text_id = "slot_text_" .. s
				local raw_text = visible and (slot.text or "") or ""

				content["slot_visible_" .. s] = visible
				content[text_id] = visible and NativeDropdown.fit_text(renderer, widget.style[text_id], raw_text) or ""
				content["slot_is_any_" .. s] = visible and slot.is_any == true
				content["slot_is_error_" .. s] = visible and slot.is_error == true
				content["slot_hotspot_" .. s].disabled = not content.editable
				content["slot_hotspot_" .. s].pressed_callback = visible and content.editable
					and function ()
						if slot.on_open then
							slot.on_open(parent, widget, slot_specs[s])
						end
					end
			end

			content.has_override_arrow = entry.has_override_arrow == true

			content.has_crosshair_btn = entry.crosshair_btn ~= nil
			if entry.crosshair_btn then
				content.crosshair_text = NativeDropdown.fit_text(renderer, widget.style.crosshair_text, entry.crosshair_btn.text or "")
				content.crosshair_is_error = entry.crosshair_btn.is_error == true
				content.crosshair_hotspot.disabled = not content.editable
				content.crosshair_hotspot.pressed_callback = content.editable and entry.crosshair_btn.on_click or nil
			end

			content.has_color_btn = entry.color_btn ~= nil
			if entry.color_btn then
				local target_color_x = entry.color_btn.x or color_x
				local dx = target_color_x - color_x

				content.color_x = target_color_x

				for style_id, base_x in pairs(color_pass_base_x) do
					local pass_style = widget.style[style_id]

					if pass_style and pass_style.offset then
						pass_style.offset[1] = base_x + dx
					end
				end

				content.preview_color = entry.color_btn.color and table.clone(entry.color_btn.color) or { 255, 255, 255, 255 }
				content.color_label_text = entry.color_btn.label or ""
				content.color_text = entry.color_btn.text or ""
				content.color_hotspot.disabled = not content.editable
				content.color_hotspot.pressed_callback = content.editable and entry.color_btn.on_click or nil
			end

			content.delete_hotspot.pressed_callback = function ()
				if entry.on_delete then
					entry.on_delete()
				end
			end
		end,
	}
end

	return action_row_blueprint(width)
end
