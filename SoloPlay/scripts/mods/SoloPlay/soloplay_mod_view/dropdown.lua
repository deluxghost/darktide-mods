local mod = get_mod("SoloPlay")
local Templates = require("scripts/ui/pass_templates/dropdown_pass_templates")
local Text = require("scripts/utilities/ui/text")

local Dropdown = {}
local OPTION_DEFAULT_COLOR = Color.terminal_text_body(255, true)
local OPTION_SELECTED_COLOR = Color.terminal_text_header_selected(255, true)

function Dropdown.passes(width, height, visible, multi, area_width)
	local area = area_width or width
	local header = width - area
	local passes = Templates.settings_dropdown(width, height, area, visible, true)
	for i, pass in ipairs(passes) do
		if pass.content_id == "option_hotspot_1" then
			-- Navigation mode is supplied by the view, not the native global logic pass.
			table.remove(passes, i - 1)
			break
		end
	end
	if header > 0 then
		for _, pass in ipairs(passes) do
			if pass.value_id == "text" then
				pass.style.offset[1] = 15
				pass.style.size_addition = { -24, 0, 1 }
				break
			end
		end
	end
	if multi then
		for i = 1, visible do
			for _, p in ipairs(passes) do
				if p.style_id == "option_text_" .. i then
					local check = table.clone(p)
					check.value_id, check.style_id = "check_" .. i, "check_" .. i
					check.style.horizontal_alignment = "left"
					check.style.size, check.style.size_addition = { 24, height }, { 0, 0 }
					check.style.offset[1] = header + 18
					check.style.default_color = Color.terminal_text_header_selected(255, true)
					p.style.horizontal_alignment = "left"
					p.style.offset[1] = header + 44
					p.style.size, p.style.size_addition = { area - 44 - 30, height }, { 0, 0 }
					passes[#passes + 1] = check
					break
				end
			end
		end
	end
	return passes
end

local function fit_text(view, style, text)
	if style.dropdown_full_text ~= text then
		style.dropdown_full_text = text
		local addition = style.size_addition
		local width = style.size[1] + (addition and addition[1] or 0)
		local height = style.size[2] + (addition and addition[2] or 0)
		style.dropdown_display_text = Text.text_height(view._ui_renderer, text, style, { width, 1000000 }, true) > height
				and Text.crop_to_size(view._ui_renderer, text, style, style.size, true)
			or text
	end
	return style.dropdown_display_text
end

function Dropdown.update(view, widget, input)
	local c, style = widget.content, widget.style
	local entry, options = c.entry, c.options
	local focused = entry.is_focused and entry.is_focused() or (view._selected_setting == widget)
	local cursor = view:_using_pointer_navigation()
	c.using_cursor_navigation = cursor
	local value = entry.get_function()
	local first = c.options_by_id[entry.multi and value[1] or value]
	if entry.multi then
		c.value_text = #value == 0 and mod:localize("default_text_none")
			or (#value == 1 and (first and first.display_name or "") or mod:localize("selected_count", #value))
	else
		if first then
			c.value_text = first.display_name
		else
			c.value_text = entry.empty_text or ""
		end
		if entry.id == "exp_daytime" and entry.locked then
			c.value_text = c.options_by_id.dark.display_name .. " "
		end
	end
	c.value_text = fit_text(view, style.text, c.value_text)
	local total, visible = #options, c.num_visible_options
	if total == 0 then
		return
	end
	local previous = c.selected_index or 1
	local selected = previous
	if not focused then
		selected = first and first.index or 1
	elseif input:get("navigate_up_continuous") then
		selected = math.max(1, previous - 1)
	elseif input:get("navigate_down_continuous") then
		selected = math.min(total, previous + 1)
	end
	local max_start = math.max(1, total - visible + 1)
	local start = 1 + math.round((c.scroll_percentage or 0) * (max_start - 1))
	if not focused or selected ~= previous then
		start = math.clamp(start, math.max(1, selected - visible + 1), math.min(max_start, selected))
		c.scroll_percentage = max_start > 1 and (start - 1) / (max_start - 1) or 0
		c.scroll_value = c.scroll_percentage
		c.scroll_add = nil
	end
	c.selected_index = selected
	local pick = focused and input:get("confirm_pressed") and options[selected]
	local hovered = false
	for row = 1, visible do
		local index = c.grow_downwards and start + row - 1 or start + visible - row
		local opt = options[index]
		local hot_id, text_id = "option_hotspot_" .. row, "option_text_" .. row
		style["outline_" .. row].size[1] = (c.area_width or c.size[1])
			- (visible < total and style.scrollbar_hotspot.size[1] or 0)
		local hot = c[hot_id]
		hot.disabled = not focused
		hot.is_selected = not cursor and index == selected
		hovered = hovered or hot.is_hover
		if focused and hot.on_pressed and cursor then
			pick = opt
			c.selected_index = index
		end
		local dy = c.size[2] * row * (c.grow_downwards and 1 or -1)
		style[hot_id].offset[2], style[text_id].offset[2] = dy, dy
		c[text_id] = fit_text(view, style[text_id], opt.display_name)
		c["row_option_" .. row] = opt
		if entry.multi then
			local checked = table.find(value, opt.id) ~= nil
			c["check_" .. row] = checked and "" or ""
			style["check_" .. row].offset[2] = dy
			style[text_id].default_color = checked and OPTION_SELECTED_COLOR or OPTION_DEFAULT_COLOR
		end
	end
	local function close_dropdown()
		if entry.on_close then
			entry.on_close()
		else
			view:_set_exclusive_focus_on_setting(nil)
		end
	end
	if pick then
		if entry.multi then
			local selection = table.clone(value)
			local index = table.find(selection, pick.id)
			if index then
				table.remove(selection, index)
			else
				selection[#selection + 1] = pick.id
			end
			entry.on_activated(selection)
		else
			entry.on_activated(pick.id)
			close_dropdown()
		end
	elseif
		focused
		and input:get("left_pressed")
		and not (hovered or c.hotspot.is_hover or c.scrollbar_hotspot.is_hover or c.drag_active)
	then
		close_dropdown()
	end
end

return Dropdown
