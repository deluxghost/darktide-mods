local mod = get_mod("CrosshairGenius")
local InputDevice = require("scripts/managers/input/input_device")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local NativeDropdown = mod.load_module("views/elements/native_dropdown")
local TextInputUtils = mod.load_module("views/elements/text_input_utils")

local function parse_strict_percentage(text)
	if type(text) ~= "string" then
		return nil
	end

	local trimmed = mod.utils.trimmed(text)

	if not string.match(trimmed, "^%d+$") then
		return nil
	end

	local value = tonumber(trimmed)

	if not value or value < 0 or value > 100 then
		return nil
	end

	return value
end

return function (shared, width)
	local MUTED_COLOR = shared.MUTED_COLOR
	local DANGER_TEXT = shared.DANGER_TEXT
	local DELETE_ICON_SIZE = shared.DELETE_ICON_SIZE
	local append_passes = shared.append_passes
	local make_delete_icon_btn = shared.make_delete_icon_btn
	local make_terminal_row_passes = shared.make_terminal_row_passes

	local height = 48
	local row_y = 6
	local ctrl_h = 36
	local del_w = 36
	local del_x = width - del_w - 8
	local gap = 8

	local slot_specs = {
		{ x = 10, w = 236 },
		{ x = 254, w = 216 },
		{ x = 478, w = 260 },
		{ x = 746, w = math.max(200, del_x - 746 - gap) },
	}

	local passes = make_terminal_row_passes()

	passes[#passes + 1] = {
		pass_type = "logic",
		value = function (_pass, _renderer, _style, content)
			local disabled = content.hotspot and content.hotspot.force_disabled

			for s = 1, 4 do
				local h = content["slot_hotspot_" .. s]

				if h then
					h.force_disabled = disabled
				end
			end
			if content.pct_hotspot then
				content.pct_hotspot.force_disabled = disabled
			end
			if content.delete_hotspot then
				content.delete_hotspot.force_disabled = disabled
			end
		end,
	}

	for s = 1, 4 do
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
			local root = content.parent or content

			return root["slot_visible_" .. s] == true
		end

		for i = 1, #dd_passes do
			dd_passes[i].visibility_function = vis_fn
			dd_passes[i].style_id = dd_passes[i].style_id or ("slot_" .. s .. "_p_" .. i)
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

	local num_x = slot_specs[3].x
	local num_w = 100
	local pct_vis = function (content)
		local root = content.parent or content

		return root.has_numeric_pct == true
	end
	local num_passes = TextInputUtils.clone_terminal_input_field()

	for i = 1, #num_passes do
		local pass = num_passes[i]
		local orig_vis = pass.visibility_function
		local sid = pass.style_id

		if pass.pass_type == "hotspot" then
			pass.content_id = "pct_hotspot"
			pass.style_id = "pct_hotspot"
			pass.visibility_function = pct_vis
			pass.style = pass.style or {}
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x, row_y, 8 }
			pass.style.size = { num_w, ctrl_h }
		elseif sid == "focused" then
			pass.visibility_function = function (content)
				local root = content.parent or content

				if root.has_numeric_pct ~= true then
					return false
				end

				local hotspot = root.pct_hotspot

				return root.is_writing == true
					or (hotspot ~= nil and ((hotspot.use_is_focused and hotspot.is_focused) or hotspot.is_selected))
			end
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x - 2, row_y - 2, 1 }
			pass.style.size = { num_w + 4, ctrl_h + 4 }
			pass.style.size_addition = { 0, 0 }
		elseif sid == "background" then
			pass.visibility_function = pct_vis
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x, row_y, 2 }
			pass.style.size = { num_w, ctrl_h }
		elseif sid == "baseline" then
			pass.visibility_function = pct_vis
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x, row_y + ctrl_h - 2, 3 }
			pass.style.size = { num_w, 2 }
		elseif sid == "display_text" or sid == "active_placeholder" then
			pass.visibility_function = function (content, style)
				return pct_vis(content) and (not orig_vis or orig_vis(content, style))
			end
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x + 8, row_y, 5 }
			pass.style.size = { num_w - 16, ctrl_h }
			pass.style.size_addition = { 0, 0 }
		elseif sid == "input_caret" then
			pass.visibility_function = function (content, style)
				return pct_vis(content) and (not orig_vis or orig_vis(content, style))
			end
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x + 8, row_y + 4, 6 }
			pass.style.size = { 2, ctrl_h - 8 }
			pass.style.size_addition = { 0, 0 }
		elseif sid == "selection" then
			pass.visibility_function = function (content, style)
				return pct_vis(content) and (not orig_vis or orig_vis(content, style))
			end
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x + 8, row_y + 4, 4 }
			pass.style.size = { 0, ctrl_h - 8 }
			pass.style.size_addition = { 0, 0 }
		elseif sid == "limit_text" then
			pass.visibility_function = function ()
				return false
			end
		else
			pass.visibility_function = function (content, style)
				return pct_vis(content) and (not orig_vis or orig_vis(content, style))
			end
			pass.style = pass.style or {}
			pass.style.horizontal_alignment = "left"
			pass.style.vertical_alignment = "top"
			pass.style.offset = { num_x, row_y, 3 }
			pass.style.size = { num_w, ctrl_h }
		end
	end

	append_passes(passes, num_passes)

	local pct_unit_style = table.clone(UIFontSettings.body)

	pct_unit_style.horizontal_alignment = "left"
	pct_unit_style.vertical_alignment = "top"
	pct_unit_style.text_vertical_alignment = "center"
	pct_unit_style.offset = { num_x + num_w + 8, row_y, 5 }
	pct_unit_style.size = { 30, ctrl_h }
	pct_unit_style.text_color = table.clone(MUTED_COLOR)

	passes[#passes + 1] = {
		pass_type = "text",
		value = "%",
		style = pct_unit_style,
		visibility_function = pct_vis,
	}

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
			content.has_numeric_pct = entry.numeric_pct ~= nil

			local slots = entry.slots or {}
			local view = parent and parent.parent and parent:parent()
			local renderer = view and view.ui_renderer and view:ui_renderer()

			for s = 1, 4 do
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

			if entry.numeric_pct then
				local val_str = tostring(entry.numeric_pct.value or 0)

				content.input_text = val_str
				content.display_text = val_str
				content.max_length = 3
				content.show_length_limit = false
				content.close_on_backspace = false
				content.is_writing = false
				content.pct_hotspot.disabled = not content.editable
				content.pct_hotspot.use_is_focused = true
				content._pct_was_writing = false
			end

			content.delete_hotspot.pressed_callback = function ()
				if entry.on_delete then
					entry.on_delete()
				end
			end
		end,
		update = function (parent, widget, input_service)
			local content = widget.content
			local entry = content.entry

			if not entry or not entry.numeric_pct or not content.editable then
				return
			end

			local view = parent:parent()
			local gamepad_active = InputDevice.gamepad_active
			local cancelled = false

			if content.is_writing then
				if content.cancel_editing_requested then
					content.cancel_editing_requested = nil
					content.is_writing = false
					cancelled = true
				elseif input_service and not view:has_active_overlay() then
					if input_service:get("back") then
						content.is_writing = false
						cancelled = true
					elseif not gamepad_active
						and (
							input_service:get("confirm_pressed") or (input_service:get("left_pressed") and not content.pct_hotspot.is_hover)
						)
					then
						content.is_writing = false
					end
				end
			end

			if content.is_writing then
				content.pct_hotspot.is_focused = true
				content.pct_hotspot.is_selected = true
			end

			if content._pct_was_writing and not content.is_writing then
				TextInputUtils.restore_selected_text(content)
				TextInputUtils.clear_selection(content)

				local next_val = entry.numeric_pct.value

				if not cancelled then
					local parsed = parse_strict_percentage(content.input_text or "")

					if parsed ~= nil then
						next_val = parsed
					end
				end

				TextInputUtils.reset_input_text(content, tostring(next_val))

				if not cancelled and next_val ~= entry.numeric_pct.value and entry.numeric_pct.on_commit then
					entry.numeric_pct.on_commit(next_val)
				end
			elseif not content.is_writing then
				TextInputUtils.clear_selection(content)
			end

			TextInputUtils.update_validation_style(
				widget.style,
				not content.is_writing or parse_strict_percentage(content.input_text or "") ~= nil
			)

			content._pct_was_writing = content.is_writing
		end,
	}
end
