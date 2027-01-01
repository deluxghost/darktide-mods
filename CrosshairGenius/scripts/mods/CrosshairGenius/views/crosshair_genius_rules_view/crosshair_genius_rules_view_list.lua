local mod = get_mod("CrosshairGenius")
local Filter = mod.load_module("views/crosshair_genius_rules_view/rule_filter")
local Text = require("scripts/utilities/ui/text")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIPasses = require("scripts/managers/ui/ui_passes")
local UIResolution = require("scripts/managers/ui/ui_resolution")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")

local SUMMARY_FONT_STYLE = table.clone(UIFontSettings.body_small)

SUMMARY_FONT_STYLE.font_size = 15

local SUMMARY_SEP = " · "
local DRAG_DEADZONE = 4
local DRAG_SCROLL_EDGE_ZONE = 96
local DRAG_SCROLL_OVERSHOOT_RANGE = 80
local DRAG_SCROLL_MIN_SPEED = 115
local DRAG_SCROLL_EDGE_SPEED = 560
local DRAG_SCROLL_MAX_SPEED = 1050
local DRAG_SCROLL_RAMP_TIME = 0.09
local DRAG_SCROLL_UNLOCK_DELTA = 6

local function measure_text_width(ui_renderer, text)
	if not ui_renderer or not text or text == "" then
		return 0
	end

	local width, _, _, caret = Text.text_size(
		ui_renderer,
		text,
		SUMMARY_FONT_STYLE,
		{ 100000, 1000 },
		true
	)

	return math.ceil(math.max(width or 0, caret and caret[1] or 0))
end

local function token_plain_text(tok)
	if type(tok) == "string" then
		return tok
	end

	return (tok.prefix or "") .. (tok.value or "")
end

local function token_rich_text(tok)
	if type(tok) == "string" then
		return tok
	end

	local value_text = tok.is_error and Text.apply_color_to_text(tok.value or "", ModalHelpers.INVALID_TEXT_HOVER_COLOR)
		or (tok.value or "")
	local base = (tok.prefix or "") .. value_text

	if tok.glyph_color then
		return base .. " " .. Text.apply_color_to_text("■", tok.glyph_color)
	end

	return base
end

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

local function truncate_plain_text(ui_renderer, text, max_w)
	if not ui_renderer or not text or text == "" or max_w <= 0 then
		return text or ""
	end
	if measure_text_width(ui_renderer, text) <= max_w then
		return text
	end

	local ellipsis = "..."

	if measure_text_width(ui_renderer, ellipsis) >= max_w then
		return ellipsis
	end

	local lo = 0
	local hi = utf8_len(text)
	local best = 0

	while lo <= hi do
		local mid = math.floor((lo + hi) * 0.5)
		local candidate = utf8_sub(text, 1, mid) .. ellipsis

		if measure_text_width(ui_renderer, candidate) <= max_w then
			best = mid
			lo = mid + 1
		else
			hi = mid - 1
		end
	end

	local trimmed = mod.utils.trimmed(utf8_sub(text, 1, best))

	return trimmed .. ellipsis
end

local function truncate_token_to_width(ui_renderer, tok, max_w)
	if type(tok) == "string" then
		return truncate_plain_text(ui_renderer, tok, max_w)
	end

	local suffix_w = tok.glyph_color and measure_text_width(ui_renderer, " ■") or 0
	local prefix = tok.prefix or ""
	local prefix_w = measure_text_width(ui_renderer, prefix)
	local value_max_w = max_w - prefix_w - suffix_w

	if value_max_w >= 24 then
		return {
			prefix = prefix,
			value = truncate_plain_text(ui_renderer, tok.value or "", value_max_w),
			is_error = tok.is_error,
			error_kind = tok.error_kind,
			glyph_color = tok.glyph_color,
		}
	end

	local combined = prefix .. (tok.value or "")

	return {
		prefix = "",
		value = truncate_plain_text(ui_renderer, combined, math.max(16, max_w - suffix_w)),
		is_error = tok.is_error,
		error_kind = tok.error_kind,
		glyph_color = tok.glyph_color,
	}
end

local function build_measured_summary(ui_renderer, tokens, empty_text, avail_w)
	if not tokens or #tokens == 0 then
		return Text.apply_color_to_text(empty_text, ModalHelpers.MUTED_TEXT_COLOR),
			""
	end

	local sep_w = measure_text_width(ui_renderer, SUMMARY_SEP)
	local fit_w = math.max(32, avail_w - 4)
	local used_w = 0
	local shown = 0
	local display_tokens = {}

	for i = 1, #tokens do
		local tok = tokens[i]
		local plain = token_plain_text(tok)
		local measure_text = type(tok) == "table" and tok.glyph_color and (plain .. " ■") or plain
		local tok_w = measure_text_width(ui_renderer, measure_text)

		if i == 1 then
			if tok_w > fit_w then
				display_tokens[1] = truncate_token_to_width(ui_renderer, tok, fit_w)
				shown = 1

				break
			end

			display_tokens[1] = tok
			used_w = tok_w
			shown = 1
		elseif used_w + sep_w + tok_w <= fit_w then
			used_w = used_w + sep_w + tok_w
			shown = i
			display_tokens[i] = tok
		else
			break
		end
	end

	local parts = {}

	for i = 1, shown do
		parts[i] = token_rich_text(display_tokens[i])
	end

	local hidden = #tokens - shown
	local more_text = hidden > 0 and string.format("+%d", hidden) or ""

	return table.concat(parts, SUMMARY_SEP), more_text
end

return function (CrosshairGeniusRulesView, definitions)
CrosshairGeniusRulesView._build_rule_card_entry = function (self, rule, user_index, validation)
	local is_builtin = rule.builtin == true
	local using_cursor = Managers.ui:using_cursor_navigation()
	local layout = definitions.layout
	local left_inner = definitions.left_width - layout.grid_inner_inset
	local tag_w = layout.card_tag_width
	local more_w = layout.card_more_width
	local tag_x = is_builtin and 12 or ((using_cursor and layout.card_handle_width or 6) + layout.card_status_width + 6)
	local right_reserve = (not is_builtin and using_cursor) and layout.card_actions_width or 0
	local avail_w = left_inner - (tag_x + tag_w + 8) - right_reserve - more_w - 14

	local cond_tokens = {}

	for i = 1, #rule.conditions do
		cond_tokens[i] = mod.rule_conditions.format_summary(rule.conditions[i])
	end

	local cond_text, cond_more = build_measured_summary(
		self._ui_renderer,
		cond_tokens,
		mod:localize("crosshair_genius_rule_always"),
		avail_w
	)

	local act_tokens = {}

	for i = 1, #rule.actions do
		act_tokens[i] = mod.rule_actions.format_summary_token(rule.actions[i], mod.crosshair_catalog)
	end

	local act_text, act_more = build_measured_summary(
		self._ui_renderer,
		act_tokens,
		mod:localize("crosshair_genius_rule_no_actions"),
		avail_w
	)

	if not is_builtin and validation == nil then
		validation = mod.rule_actions.rule_invalid_reason(rule, mod.crosshair_catalog)
	end

	return {
		widget_type = "rule",
		rule_id = rule.id,
		user_index = user_index,
		filtered = next(self._filters) ~= nil,
		is_builtin = is_builtin,
		enabled = rule.enabled == true,
		invalid_reason = not is_builtin and validation or nil,
		cond_text = cond_text,
		cond_more = cond_more,
		act_text = act_text,
		act_more = act_more,
		is_selected = function ()
			return self._selected_rule_id == rule.id
		end,
		is_dragging = function ()
			return self._drag_state.active and self._drag_state.rule_id == rule.id
		end,
		on_toggle_enabled = not is_builtin and function ()
			mod.rule_store:set_rule_enabled(rule.id, not rule.enabled)
			self:_mark_dirty({
				header = true,
				list_sync = true,
			})
		end,
		on_delete = not is_builtin and function ()
			self:_confirm_delete_rule_by_id(rule.id)
		end,
	}
end

CrosshairGeniusRulesView._sync_rule_list_widgets = function (self)
	local widgets = self._rule_list_grid and self._rule_list_grid:widgets()

	if not widgets then
		return
	end

	local user_rules = mod.rule_store:rules()

	for i = 1, #widgets do
		local content = widgets[i].content
		local entry = content and content.entry

		if entry and entry.widget_type == "rule" and entry.rule_id then
			local user_index = entry.user_index
			local rule = user_index and user_rules[user_index]

			if not rule or rule.id ~= entry.rule_id then
				rule, user_index = self:_get_rule_by_id(entry.rule_id)
			end

			if rule then
				local updated = self:_build_rule_card_entry(rule, user_index)

				content.is_enabled = updated.enabled == true
				content.is_invalid = updated.invalid_reason ~= nil
				content.status_glyph = content.is_invalid and "!" or (content.is_enabled and ModalHelpers.CHECK_GLYPH or "")
				content.cond_text = updated.cond_text or ""
				content.cond_more = updated.cond_more or ""
				content.act_text = updated.act_text or ""
				content.act_more = updated.act_more or ""
			end
		end
	end
end

CrosshairGeniusRulesView._present_rule_list = function (self, reveal_selection)
	local scroll_progress = self._rule_list_grid:scrollbar_progress()
	local user_rules = mod.rule_store:rules()
	local layout, visible = {}, {}
	local active = next(self._filters) ~= nil
	local selected, total = false, 0

	local menu = self._filter_menu
	local function append(rules, section)
		local start = #visible
		local divider

		if self._show_builtin_rules then
			divider = { widget_type = "section_divider", title = mod:localize(section) }
			layout[#layout + 1] = divider
		end

		total = total + #rules
		for i, rule in ipairs(rules) do
			local matches, validation = true
			if active then
				matches, validation = Filter.matches(rule, self._filters)
			end
			if matches then
				visible[#visible + 1] = rule
				selected = selected or self._selected_rule_id == rule.id
				if menu and menu.selection == rule.id then
					self._selected_rule_id = rule.id
					selected = true
				end
				layout[#layout + 1] = self:_build_rule_card_entry(rule, not rule.builtin and i or nil, validation)
			end
		end

		if active and divider then
			divider.title = string.format("%s   %d / %d", divider.title, #visible - start, #rules)
		end
		if active and #visible == start then
			layout[#layout + 1] = { widget_type = "hint", text = mod:localize("crosshair_genius_filter_no_matches") }
		end
	end

	append(user_rules, "crosshair_genius_rule_section_user")
	if self._show_builtin_rules then
		append(mod.builtin_rules or {}, "crosshair_genius_rule_section_builtin")
	end

	self._visible_rules = visible

	local header = mod:localize("crosshair_genius_crosshair_rules")
	local widgets = self._widgets_by_name

	widgets.filter_button.content.active = active
	widgets.left_header.content.title = active and string.format("%s   %d / %d", header, #visible, total) or header

	if not selected then
		self._selected_rule_id = visible[1] and visible[1].id or nil
		scroll_progress = 0
	end

	self._rule_list_grid:present_grid_layout(
		layout,
		definitions.rule_list_blueprints,
		callback(self, "_on_rule_selected"),
		nil,
		nil,
		nil,
		function ()
			self._rule_list_grid:set_handle_grid_navigation(false)

			if reveal_selection then
				self:_scroll_rule_list_to_selected()
			elseif scroll_progress then
				self._rule_list_grid:set_scrollbar_progress(scroll_progress, true)
			end
		end
	)
end

CrosshairGeniusRulesView._cancel_drag = function (self)
	local ds = self._drag_state

	if ds and (ds.pending or ds.active) then
		ds.pending = false
		ds.active = false
		ds.rule_id = nil
		ds.edge_hold_time = 0
		ds.allow_auto_scroll_up = true
		ds.allow_auto_scroll_down = true
		UIPasses.is_dragging_item = false
	end

	if self._widgets_by_name and self._widgets_by_name.drag_indicator then
		self._widgets_by_name.drag_indicator.content.visible = false
	end
end

CrosshairGeniusRulesView._update_drag_auto_scroll = function (self, dt, input_service)
	local ds = self._drag_state

	if not ds or not ds.active then
		return
	end
	if next(self._filters) or not input_service or input_service:is_null_service() or self:has_active_overlay() or not Managers.ui:using_cursor_navigation()
		or not input_service:get("left_hold")
	then
		return
	end

	local grid_element = self._rule_list_grid
	local scroll_length = grid_element and grid_element:scroll_length() or 0

	if scroll_length <= 0 then
		ds.edge_hold_time = 0

		return
	end

	local raw_cursor = input_service:get("cursor")

	if not raw_cursor then
		return
	end

	local cursor = UIResolution.inverse_scale_vector(raw_cursor, 1 / (self._render_scale or 1))
	local panel_pos = self:_scenegraph_world_position("left_panel")
	local layout = definitions.layout
	local top_edge = panel_pos[2] + layout.drag_min_y
	local bottom_edge = panel_pos[2] + layout.drag_max_y
	local cy = cursor[2]
	local dist_top = cy - top_edge
	local dist_bottom = bottom_edge - cy

	if not ds.allow_auto_scroll_up then
		if dist_top >= DRAG_SCROLL_EDGE_ZONE or (ds.start_y and cy <= ds.start_y - DRAG_SCROLL_UNLOCK_DELTA) then
			ds.allow_auto_scroll_up = true
		end
	end
	if not ds.allow_auto_scroll_down then
		if dist_bottom >= DRAG_SCROLL_EDGE_ZONE or (ds.start_y and cy >= ds.start_y + DRAG_SCROLL_UNLOCK_DELTA) then
			ds.allow_auto_scroll_down = true
		end
	end

	local direction = 0
	local dist = 0

	if dist_top < DRAG_SCROLL_EDGE_ZONE and ds.allow_auto_scroll_up then
		direction = -1
		dist = dist_top
	elseif dist_bottom < DRAG_SCROLL_EDGE_ZONE and ds.allow_auto_scroll_down then
		direction = 1
		dist = dist_bottom
	end

	if direction == 0 then
		ds.edge_hold_time = 0

		return
	end

	local clamped_dt = math.min(dt or 0, 0.05)

	if clamped_dt <= 0 then
		return
	end

	ds.edge_hold_time = (ds.edge_hold_time or 0) + clamped_dt

	local ramp = math.clamp(0.4 + 0.6 * (ds.edge_hold_time / DRAG_SCROLL_RAMP_TIME), 0.4, 1)
	local speed

	if dist >= 0 then
		local ratio = 1 - dist / DRAG_SCROLL_EDGE_ZONE

		speed = DRAG_SCROLL_MIN_SPEED + (DRAG_SCROLL_EDGE_SPEED - DRAG_SCROLL_MIN_SPEED) * (ratio * ratio)
	else
		local over = math.clamp(-dist / DRAG_SCROLL_OVERSHOOT_RANGE, 0, 1)

		speed = DRAG_SCROLL_EDGE_SPEED + (DRAG_SCROLL_MAX_SPEED - DRAG_SCROLL_EDGE_SPEED) * over
	end

	local current_progress = grid_element:scrollbar_progress() or 0
	local delta_progress = (direction * speed * ramp * clamped_dt) / scroll_length
	local next_progress = math.clamp(current_progress + delta_progress, 0, 1)

	if next_progress ~= current_progress then
		grid_element:set_scrollbar_progress(next_progress, true)
	end
end

CrosshairGeniusRulesView._update_drag_and_drop = function (self, input_service)
	local ds = self._drag_state
	local indicator = self._widgets_by_name.drag_indicator

	if next(self._filters) or not input_service or input_service:is_null_service() or self:has_active_overlay() or not Managers.ui:using_cursor_navigation() then
		self:_cancel_drag()

		return
	end

	local raw_cursor = input_service:get("cursor")

	if not raw_cursor then
		self:_cancel_drag()

		return
	end

	local widgets = self._rule_list_grid:widgets() or {}
	local cursor = UIResolution.inverse_scale_vector(raw_cursor, 1 / (self._render_scale or 1))

	if not ds.pending and not ds.active then
		for i = 1, #widgets do
			local w = widgets[i]
			local entry = w.content.entry

			if entry and not entry.is_builtin and entry.widget_type == "rule" and w.content.drag_hotspot
				and w.content.drag_hotspot.on_pressed
			then
				ds.pending = true
				ds.active = false
				ds.rule_id = entry.rule_id
				ds.start_y = cursor[2]
				ds.target_index = entry.user_index or 1
				ds.edge_hold_time = 0

				local panel_pos = self:_scenegraph_world_position("left_panel")
				local layout = definitions.layout
				local top_edge = panel_pos[2] + layout.drag_min_y
				local bottom_edge = panel_pos[2] + layout.drag_max_y

				ds.allow_auto_scroll_up = (cursor[2] - top_edge) >= DRAG_SCROLL_EDGE_ZONE
				ds.allow_auto_scroll_down = (bottom_edge - cursor[2]) >= DRAG_SCROLL_EDGE_ZONE

				break
			end
		end

		return
	end

	if not input_service:get("left_hold") then
		local was_active = ds.active
		local rule_id = ds.rule_id
		local target_idx = ds.target_index

		self:_cancel_drag()

		if was_active and rule_id then
			local _, from_idx = mod.rule_store:get(rule_id)

			if from_idx then
				local adjusted = target_idx > from_idx and (target_idx - 1) or target_idx

				if mod.rule_store:reorder_rule(rule_id, adjusted) then
					local selection_changed = self._selected_rule_id ~= rule_id

					self._selected_rule_id = rule_id
					self:_mark_dirty({
						list_rebuild = true,
						header = selection_changed,
						conditions = selection_changed,
						actions = selection_changed,
						reset_detail_scroll = selection_changed,
					})
				end
			end
		end

		return
	end

	if not ds.active then
		if math.abs(cursor[2] - ds.start_y) >= DRAG_DEADZONE then
			ds.active = true
			UIPasses.is_dragging_item = true
		else
			return
		end
	end

	local pivot_pos = self._rule_list_grid:scenegraph_world_position("grid_content_pivot")
	local panel_pos = self:_scenegraph_world_position("left_panel")
	local user_widgets = {}

	for i = 1, #widgets do
		local w = widgets[i]
		local entry = w.content.entry

		if entry and entry.widget_type == "rule" and not entry.is_builtin then
			user_widgets[#user_widgets + 1] = w
		end
	end

	if #user_widgets == 0 then
		indicator.content.visible = false

		return
	end

	local insert_index = #user_widgets + 1
	local indicator_world_y = pivot_pos[2] + (user_widgets[#user_widgets].offset[2] or 0)
		+ (user_widgets[#user_widgets].content.size[2] or 74) + 2

	for i = 1, #user_widgets do
		local w = user_widgets[i]
		local top_y = pivot_pos[2] + (w.offset[2] or 0)
		local h = w.content.size[2] or 74
		local mid_y = top_y + h * 0.5

		if cursor[2] < mid_y then
			insert_index = i
			indicator_world_y = top_y - 3

			break
		end
	end

	ds.target_index = insert_index

	local layout = definitions.layout
	local local_y = math.clamp(indicator_world_y - panel_pos[2], layout.drag_min_y, layout.drag_max_y)

	self:_set_scenegraph_position("drag_indicator", 12, local_y)
	indicator.content.visible = true
end

CrosshairGeniusRulesView._scroll_rule_list_to_selected = function (self)
	local grid = self._rule_list_grid

	if not grid or not grid._grid or not self._selected_rule_id then
		return
	end

	local widgets = grid:widgets() or {}

	for i = 1, #widgets do
		local widget = widgets[i]
		local entry = widget.content and widget.content.entry

		if entry and entry.rule_id == self._selected_rule_id then
			grid:scroll_to_grid_widget(widget, true)

			local inner = grid._grid

			if inner then
				local sb = grid:grid_scrollbar()

				if sb then
					sb.content.scroll_add = nil
					sb.content.scroll_value = sb.content.value
				end

				inner:_update_scroll_progress(true)
				grid:update_grid_widgets_visibility()
			end

			return
		end
	end
end

CrosshairGeniusRulesView._handle_gamepad_list_navigation = function (self, input_service)
	if self:has_active_overlay() or Managers.ui:using_cursor_navigation() then
		return
	end

	local delta = 0

	if input_service:get("navigate_up_continuous") then
		delta = -1
	elseif input_service:get("navigate_down_continuous") then
		delta = 1
	end

	if delta == 0 then
		return
	end

	local all = self._visible_rules

	if #all == 0 then
		return
	end

	local cur = 1

	for i = 1, #all do
		if all[i].id == self._selected_rule_id then
			cur = i

			break
		end
	end

	local next_idx = math.clamp(cur + delta, 1, #all)

	if all[next_idx].id ~= self._selected_rule_id then
		self._selected_rule_id = all[next_idx].id
		self:_scroll_rule_list_to_selected()
		self:_mark_selection_dirty()
	end
end
end
