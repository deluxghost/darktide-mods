local mod = get_mod("CrosshairGenius")
local ViewInputFilters = require("scripts/settings/input/default_view_input_filters")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local Text = require("scripts/utilities/ui/text")
local Helpers = mod.load_module("views/elements/modal_helpers")
local Filter = mod.load_module("views/crosshair_genius_rules_view/rule_filter")

local Menu = {}
local ROW, TOP, MAIN_WIDTH, SUB_WIDTH = 40, 58, 446, 480
local MAX_VISIBLE = 14
local BAR_WIDTH = 10
local STAGE_RIGHT, STAGE_BOTTOM = 1912, 1050
local GROUP_HEIGHT = 32
local MAIN_VISIBLE = math.floor((STAGE_BOTTOM - 8 - TOP - 8 - 2 * GROUP_HEIGHT) / ROW)
local SWITCH_DELAY = 0.12
local TEXT = Color.terminal_text_header(255, true)
local SELECTED = Helpers.GOLD_TEXT_COLOR
local MUTED = Helpers.MUTED_TEXT_COLOR
local LINE = { 255, 108, 124, 97 }
local style = table.clone(UIFontSettings.body_small)

style.font_size = 19
style.text_vertical_alignment = "center"
style.horizontal_alignment = "left"
style.vertical_alignment = "top"

Menu.clear_hover = function (menu, box)
	menu.hover, menu.sub_hover, menu.hover_time = nil, nil, nil
	if box == menu.main then
		menu.hover = false
	end
	if menu.drag then
		menu.drag.box.drag_y = nil
		menu.drag = nil
	end
end

local function position(view, menu, switching)
	menu.scale = view._render_scale
	local anchor = view:_scenegraph_world_position("filter_button")
	local screen = view:_scenegraph_world_position("rules_screen")
	local main = menu.main
	local y = TOP

	main.count = math.min(#menu.rows, MAIN_VISIBLE)
	main.scroll = math.min(main.scroll or 0, #menu.rows - main.count)
	for i = main.scroll + 1, main.scroll + main.count do
		local row = menu.rows[i]
		if row.key == "equipment" or row.key == "crosshair" then
			y = y + GROUP_HEIGHT
		end

		row.y = y
		y = y + ROW
	end

	main.h = #menu.rows > main.count and TOP + main.count * ROW + 2 * GROUP_HEIGHT + 8 or y + 8
	main.x = math.clamp(anchor[1] - screen[1], 8, STAGE_RIGHT - MAIN_WIDTH)
	main.y = math.clamp(anchor[2] - screen[2] + 36, 8, STAGE_BOTTOM - main.h)

	local row = menu.rows[main.index]

	if menu.sub and row then
		local sub = menu.sub
		local old_x, old_y = sub.x, sub.y

		sub.count = math.min(#row.options, MAX_VISIBLE)
		sub.h = TOP + sub.count * ROW + 8
		sub.x = main.x + MAIN_WIDTH
		if sub.x + SUB_WIDTH > STAGE_RIGHT then
			sub.x = main.x - SUB_WIDTH
		end
		sub.y = math.clamp(main.y + row.y, 8, STAGE_BOTTOM - sub.h)
		if old_x ~= sub.x or old_y ~= sub.y then
			menu.sub_hover = nil
		end
	end

	if not switching then
		menu.main_widget = nil
	end
	menu.widget = row and row.widget
end

local function reposition(view, menu)
	for _, row in ipairs(menu.rows) do
		row.widget = nil
	end
	position(view, menu)
end

local function refresh_rows(view, menu)
	menu.rows = Filter.rows(view._filters, menu.crosshairs)
	position(view, menu)
end

local function scrollbar(box, total)
	local length = box.h - TOP - 8
	local thumb = length * math.max(box.count / total, 0.4)
	local travel = length - thumb

	return length, thumb, travel, travel * box.scroll / (total - box.count)
end

local function panel_widget(view, menu, submenu)
	local passes = {}

	local function surface(x, y, w, h, color, layer, material, change)
		passes[#passes + 1] = {
			pass_type = material and "texture" or "rect",
			value = material,
			change_function = change,
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { w, h },
				offset = { x, y, layer or 3 },
				color = color,
			},
		}
	end

	local function text(value, x, y, width, color, right, size)
		local s = table.clone(style)

		s.font_size = size or style.font_size
		s.text_horizontal_alignment = right and "right" or "left"
		s.text_color = color
		s.offset = { x, y, 6 }
		s.size = { width, ROW }

		-- The native crop helper appends its suffix after measuring the truncated string.
		local cropped = Text.crop_text_width(view._ui_renderer, value, s, width - 4)

		if cropped ~= value then
			cropped = Text.crop_text_width(view._ui_renderer, value, s, math.max(1, width - 28))
		end

		passes[#passes + 1] = {
			pass_type = "text",
			style = s,
			value = cropped,
		}
	end

	local function highlight(box, width, enabled, overflow)
		local function move(_content, pass_style)
			local current = submenu and menu.sub or box
			local index = current.index

			if Managers.ui:using_cursor_navigation() then
				if submenu then
					index = menu.sub_hover
				elseif menu.hover ~= nil or not menu.sub then
					index = menu.hover
				end
			end
			if not index or index == 0 and not enabled then
				pass_style.color[1] = 0
				return
			end

			local offset = index == 0 and 6 or box == menu.main and menu.rows[index].y
				or TOP + (index - current.scroll - 1) * ROW

			pass_style.offset[2] = box.y + offset
			pass_style.color[1] = 255
		end

		surface(box.x + 6, box.y, width - 12 - (overflow and BAR_WIDTH or 0), ROW, { 255, 54, 76, 58 }, 4, nil, move)
	end

	local function panel(box, width, command, enabled, total)
		local x, y = box.x, box.y

		surface(x, y, width, box.h, LINE, 2)
		surface(x + 1, y + 1, width - 2, box.h - 2, { 255, 17, 26, 22 })
		highlight(box, width, enabled, total > box.count)
		text(mod:localize(command), x + 20, y + 6, width - 40, enabled and TEXT or MUTED)
		surface(x + 16, y + 51, width - 32, 1, LINE, 5)

		if total > box.count then
			local length, thumb, _, offset = scrollbar(box, total)
			local left = x + width - BAR_WIDTH - 4

			surface(left, y + TOP, BAR_WIDTH, length, Color.terminal_frame(255, true), 8,
				"content/ui/materials/scrollbars/scrollbar_frame_default")
			surface(left, y + TOP + offset, BAR_WIDTH, thumb, Color.terminal_text_body(255, true), 7,
				"content/ui/materials/scrollbars/scrollbar_thumb_default", function (_, thumb_style)
					local current = submenu and menu.sub or menu.main

					thumb_style.offset[2] = current.y + TOP + (current.drag_y or offset)
				end)
		end
	end

	local main = menu.main
	local x = main.x

	if not submenu then
		panel(main, MAIN_WIDTH, "crosshair_genius_filter_clear_all", next(view._filters) ~= nil, #menu.rows)

		for i = main.scroll + 1, main.scroll + main.count do
			local row = menu.rows[i]
			local y = main.y + row.y
			local indent = row.child and 40 or 20

			if row.key == "equipment" or row.key == "crosshair" then
				local group = row.key == "equipment" and "condition_group" or "action_group"
				local title = mod:localize("crosshair_genius_filter_" .. group)
				local width = math.min(MAIN_WIDTH - 72, math.ceil(Text.text_size(view._ui_renderer, title, style, { 500, ROW }, true)) + 10)
				local group_y = y - GROUP_HEIGHT / 2

				surface(x + 16, group_y, 18, 1, LINE)
				text(title, x + 42, group_y - ROW / 2, width, SELECTED, false, 17)
				surface(x + 42 + width, group_y, MAIN_WIDTH - 58 - width, 1, LINE)
			end

			text(row.title, x + indent, y, 232 - indent, TEXT)
			text(row.summary, x + 240, y, MAIN_WIDTH - 286, view._filters[row.key] and SELECTED or MUTED, true, 17)
			surface(x + MAIN_WIDTH - (#menu.rows > main.count and 36 or 30), y + 10, 20, 20, TEXT, 6, "content/ui/materials/buttons/arrow_01")
		end

		return UIWidget.init("rule_filter", UIWidget.create_definition(passes, "rules_screen"))
	end

	local sub = menu.sub

	if sub then
		local row = menu.rows[main.index]
		local selected = view._filters[row.key]

		x = sub.x
		panel(sub, SUB_WIDTH, "crosshair_genius_filter_clear", selected ~= nil, #row.options)

		for i = 1, sub.count do
			local index = sub.scroll + i
			local option = row.options[index]
			local y = sub.y + TOP + (i - 1) * ROW
			local checked = selected and table.contains(selected, option.id)

			if checked then
				text(Helpers.CHECK_GLYPH, x + 16, y, 25, SELECTED)
			end
			if option.source then
				text(option.source, x + SUB_WIDTH - 152, y, 128, MUTED, true, 16)
			end
			text(option.display_name or option.name, x + 44, y, SUB_WIDTH - (option.source and 204 or 68), checked and SELECTED or TEXT)
		end
	end

	return UIWidget.init("rule_filter_options", UIWidget.create_definition(passes, "rules_screen"))
end

Menu.open = function (view)
	if view:has_active_overlay() or view:is_editing_text() or view._pending_restore_input then
		return
	end

	local menu = {
		crosshairs = Filter.crosshair_options(),
		main = { index = 1 },
		overlay = Helpers.create_overlay_renderer(view.view_name, "rule_filter", Helpers.OVERLAY_LAYER_DROPDOWN),
		selection = view._selected_rule_id,
		initial = table.clone(view._filters),
		progress = view._rule_list_grid:scrollbar_progress(),
	}

	view._filter_menu = menu
	view:_cancel_drag()
	view:_set_grids_input_disabled(true)
	Helpers.set_view_can_exit(view, false, false)
	refresh_rows(view, menu)
end

Menu.close = function (view)
	local menu = view._filter_menu

	if not menu then
		return
	end

	Helpers.destroy_overlay_renderer(menu.overlay)
	view._filter_menu = nil
	if not view._destroyed then
		view._pending_restore_input = true
		view:set_can_exit(true, true)
		if menu.selection == view._selected_rule_id and menu.progress and table.equals(menu.initial, view._filters) then
			view._rule_list_grid:set_scrollbar_progress(menu.progress, true)
		elseif menu.changed then
			view:_scroll_rule_list_to_selected()
		end
	end
end

Menu.back = function (view)
	local menu = view._filter_menu

	if menu.sub then
		Menu.clear_hover(menu)
		menu.sub = nil
		menu.widget = nil
	else
		Menu.close(view)
	end
end

local function choose(view, menu, index)
	local row = menu.rows[menu.main.index]

	if not row then
		if not next(view._filters) then
			return
		end
		table.clear(view._filters)
	elseif index == 0 then
		if not view._filters[row.key] then
			return
		end
		view._filters[row.key] = nil
	else
		local id = row.options[index].id
		local values = view._filters[row.key] or {}
		local found = table.find(values, id)

		if found then
			table.remove(values, found)
		elseif row.single then
			values = { id }
		else
			values[#values + 1] = id
		end
		view._filters[row.key] = values
	end

	menu.changed = true
	refresh_rows(view, menu)
	view:_mark_dirty({ list_rebuild = true })
end

local function enter(view, menu, index)
	local row = menu.rows[index]

	menu.main.index = index
	menu.sub = row and { index = #row.options > 0 and 1 or 0, scroll = 0 } or nil
	position(view, menu, true)
end

local function inside(box, width, x, y)
	return box and x >= box.x and x < box.x + width and y >= box.y and y < box.y + box.h
end

local function scroll_to(view, menu, box, scroll)
	if box.scroll == scroll then
		return
	end

	local previous = box.index

	box.scroll = scroll
	if box.index > 0 then
		box.index = math.clamp(box.index, scroll + 1, scroll + box.count)
	end
	if box == menu.main then
		if menu.sub and box.index ~= previous then
			menu.sub = nil
		end
		reposition(view, menu)
	else
		menu.widget = nil
	end
end

local function update_wheel(view, menu, box, wheel, dt)
	local remaining = (box.scroll_add or 0) - wheel
	if remaining == 0 then
		box.scroll_add = nil
		return
	end

	local total = box == menu.main and #menu.rows or #menu.rows[menu.main.index].options
	local step = math.abs(remaining) <= 1 / 500 and remaining or remaining * math.min(dt * 10 * 1.5, 1)
	box.scroll_add = step ~= remaining and remaining - step or nil
	box.scroll_value = math.clamp((box.scroll_value or box.scroll) + step, 0, total - box.count)
	scroll_to(view, menu, box, math.floor(box.scroll_value + 0.5))
end

local function scroll_input(view, menu, box, input, x, y, click)
	local main = box == menu.main
	local total = main and #menu.rows or #menu.rows[menu.main.index].options

	if total <= box.count then
		return false
	end

	local width = main and MAIN_WIDTH or SUB_WIDTH
	local along = y - box.y - TOP
	local limit = total - box.count

	local length, thumb, travel, offset = scrollbar(box, total)

	if menu.drag then
		if not input:get("left_hold") then
			menu.drag, box.drag_y = nil, nil
		else
			box.drag_y = math.clamp(along - menu.drag.grab, 0, travel)
			scroll_to(view, menu, box, math.floor(box.drag_y / travel * limit + 0.5))
		end
		return true
	end

	if x >= box.x + width - BAR_WIDTH - 4 and along >= 0 and along < length then
		Menu.clear_hover(menu, box)
		if click and along >= offset and along < offset + thumb then
			box.scroll_add, box.scroll_value = nil, nil
			menu.drag = { box = box, grab = along - offset }
		end
		return true
	end

	return false
end

local function hit_index(view, menu, box, x, y)
	local main = box == menu.main
	local width = main and MAIN_WIDTH or SUB_WIDTH
	local offset = y - box.y

	if x < box.x + 6 or x >= box.x + width - 6 or offset < 6 then
		return nil
	elseif offset < 6 + ROW then
		if main then
			return next(view._filters) and 0 or nil
		end
		return view._filters[menu.rows[menu.main.index].key] and 0 or nil
	elseif offset < TOP then
		return nil
	end

	if main then
		for i = box.scroll + 1, box.scroll + box.count do
			local row = menu.rows[i]
			if offset >= row.y and offset < row.y + ROW then
				return i
			end
		end
	else
		local index = math.floor((offset - TOP) / ROW) + 1
		return index <= box.count and index + box.scroll or nil
	end
end

local function mouse(view, menu, dt, input)
	local cursor = input:get("cursor")

	if not cursor then
		Menu.clear_hover(menu)
		return
	end

	local screen = view:_scenegraph_world_position("rules_screen")
	local x = cursor[1] / view._render_scale - screen[1]
	local y = cursor[2] / view._render_scale - screen[2]
	local click = input:get("left_pressed")
	local main, sub = menu.main, menu.sub

	local box = menu.drag and menu.drag.box
		or inside(sub, SUB_WIDTH, x, y) and sub
		or inside(main, MAIN_WIDTH, x, y) and main

	if click and not menu.drag then
		main.scroll_add, main.scroll_value = nil, nil
		if sub then
			sub.scroll_add, sub.scroll_value = nil, nil
		end
	elseif not menu.drag then
		local wheel = box and input:get("scroll_axis")[2] or 0
		local scrolling = wheel ~= 0 and (box == main and #menu.rows > main.count
			or box == sub and #menu.rows[main.index].options > sub.count)

		if main.scroll_add or (scrolling and box == main) then
			update_wheel(view, menu, main, box == main and wheel or 0, dt)
			sub = menu.sub
			box = inside(sub, SUB_WIDTH, x, y) and sub or inside(main, MAIN_WIDTH, x, y) and main
		end
		if sub and (sub.scroll_add or (scrolling and box == sub)) then
			update_wheel(view, menu, sub, box == sub and wheel or 0, dt)
		end
	end

	if box and scroll_input(view, menu, box, input, x, y, click) then
		return
	end

	local index = box and hit_index(view, menu, box, x, y)
	if not index then
		Menu.clear_hover(menu, box)
		if not box and (click or input:get("right_pressed")) then
			Menu.close(view)
		end
		return
	end

	if box == sub then
		Menu.clear_hover(menu)
		menu.sub_hover = index
		sub.index = index
		if click then
			choose(view, menu, index)
		end
	else
		menu.sub_hover = nil
		if index ~= menu.hover then
			menu.hover, menu.hover_time = index, 0
		else
			menu.hover_time = menu.hover_time + dt
		end
		if main.index ~= index or not sub and index > 0 then
			if click or menu.hover_time >= SWITCH_DELAY then
				enter(view, menu, index)
			end
		end
		if click and index == 0 then
			choose(view, menu, 0)
		end
	end
end

local function navigation(menu, input)
	local axis = input:get("navigate_controller")
	local x, y = axis and axis[1] or 0, axis and axis[2] or 0
	local left = input:get("navigate_left_continuous")
	local right = input:get("navigate_right_continuous")
	local up = input:get("navigate_up_continuous")
	local down = input:get("navigate_down_continuous")
	local horizontal = math.abs(x) > math.abs(y) and math.abs(x) >= ViewInputFilters.navigate_left_continuous.threshold
	local direction = horizontal and (x < 0 and -1 or 1) or 0
	if menu.stick_direction ~= direction then
		menu.stick_direction = nil
	end

	if input:get("navigate_left_pressed") then
		menu.stick_direction = direction
		return -1, 0
	elseif input:get("navigate_right_pressed") then
		menu.stick_direction = direction
		return 1, 0
	elseif horizontal then
		if not menu.stick_direction and (x < 0 and left or x > 0 and right) then
			menu.stick_direction = direction
			return direction, 0
		end
		return 0, 0
	end

	return 0, up and -1 or down and 1 or 0
end

Menu.refresh_catalog = function (view)
	local menu = view._filter_menu
	local sub = menu.sub

	menu.crosshairs = Filter.crosshair_options()
	Menu.clear_hover(menu)
	refresh_rows(view, menu)
	if sub and menu.rows[menu.main.index].key == "crosshair" then
		local count = #menu.crosshairs
		sub.scroll = math.min(sub.scroll, count - sub.count)
		sub.index = math.min(sub.index, count)
		sub.scroll_add, sub.scroll_value = nil, nil
	end
end

Menu.update = function (view, dt, input)
	local menu = view._filter_menu
	local main, sub = menu.main, menu.sub

	local cursor = Managers.ui:using_cursor_navigation()
	local box = sub or main
	local first = 0
	local horizontal, delta = 0, 0

	if cursor then
		menu.stick_direction = nil
	else
		box.scroll_add, box.scroll_value = nil, nil
		horizontal, delta = navigation(menu, input)
		Menu.clear_hover(menu)
		if sub then
			first = (sub.count == 0 or view._filters[menu.rows[main.index].key]) and 0 or 1
		else
			first = next(view._filters) and 0 or 1
		end
		if box.index < first then
			box.index = (box.scroll or 0) + first
		end
	end
	if input:get("back") or horizontal < 0 then
		Menu.back(view)
	elseif cursor then
		mouse(view, menu, dt, input)
	elseif input:get("confirm_pressed") or (not sub and horizontal > 0) then
		if sub then
			choose(view, menu, sub.index)
		elseif main.index > 0 then
			enter(view, menu, main.index)
		elseif input:get("confirm_pressed") then
			choose(view, menu, 0)
		end
	elseif delta ~= 0 then
		local count = sub and #menu.rows[main.index].options or #menu.rows

		box.index = math.clamp(box.index + delta, first, count)
		local scroll = math.clamp(box.scroll, math.max(0, box.index - box.count), math.max(0, box.index - 1))

		scroll_to(view, menu, box, scroll)
	end
end

Menu.draw = function (view, dt, input)
	local menu = view._filter_menu
	local renderer = menu.overlay.renderer
	local scale = view._render_scale

	if scale ~= menu.scale then
		reposition(view, menu)
	end
	menu.main_widget = menu.main_widget or panel_widget(view, menu, false)
	if menu.sub and not menu.widget then
		menu.widget = panel_widget(view, menu, true)
		if menu.sub.scroll == 0 then
			menu.rows[menu.main.index].widget = menu.widget
		end
	end
	UIRenderer.begin_pass(renderer, view._ui_scenegraph, input, dt, { scale = scale, inverse_scale = 1 / scale, start_layer = 0 })
	UIWidget.draw(menu.main_widget, renderer)
	if menu.sub then
		UIWidget.draw(menu.widget, renderer)
	end
	UIRenderer.end_pass(renderer)
end

return Menu
