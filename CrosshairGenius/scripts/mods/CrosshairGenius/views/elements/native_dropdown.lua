local mod = get_mod("CrosshairGenius")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local NativeDropdownPasses = mod.load_module("views/elements/native_dropdown_passes")

local NativeDropdown = {
	build_overlay_passes = NativeDropdownPasses.build_overlay_passes,
	create_row_trigger_passes = NativeDropdownPasses.create_row_trigger_passes,
	create_compact_trigger_passes = NativeDropdownPasses.create_compact_trigger_passes,
	fit_text = NativeDropdownPasses.fit_text,
}

local OPTION_DEFAULT_COLOR = Color.terminal_text_body(255, true)
local OPTION_SELECTED_COLOR = Color.terminal_text_header_selected(255, true)
local MAX_VISIBLE_OPTIONS = 8
local MIN_STAGE_TOP = 50
local MAX_STAGE_BOTTOM = 1030
local fit_text = NativeDropdownPasses.fit_text
local compute_expanded_panel_layout = NativeDropdownPasses.compute_expanded_panel_layout

local ViewElementNativeDropdown = class("ViewElementNativeDropdown", "ViewElementBase")

ViewElementNativeDropdown.init = function (self, parent, draw_layer, start_scale, context)
	self.view_name = parent and parent.view_name
	self._options = context.options or {}
	self._multi = context.multi == true
	self._on_change = context.on_change
	self._on_close = context.on_close
	self._empty_text = context.empty_text
	self._overlay_render_settings = {}
	self._closed = false
	self._in_draw = false
	self._pending_close = false
	self._skip_first_frame = true

	if self._multi then
		self._values = table.clone(context.values or {})
	else
		self._value = context.value
	end

	local overlay_layer = draw_layer or ModalHelpers.OVERLAY_LAYER_DROPDOWN
	local option_count = #self._options
	local width = math.max(context.width or 180, 120)
	local height = context.trigger_height or 36
	local x = context.x or 100
	local y = context.y or 100
	local desired_visible = math.max(1, math.min(option_count, MAX_VISIBLE_OPTIONS))
	local space_below = math.max(0, MAX_STAGE_BOTTOM - (y + height))
	local space_above = math.max(0, y - MIN_STAGE_TOP)
	local grow_downwards = space_below >= height * desired_visible or space_below >= space_above
	local available_space = grow_downwards and space_below or space_above
	local max_fit = math.max(1, math.floor(available_space / height))
	local num_visible = math.max(1, math.min(desired_visible, max_fit))
	local has_scrollbar = num_visible < option_count
	local measure_renderer = parent and parent.ui_renderer and parent:ui_renderer()
	local panel_width, panel_offset_x = compute_expanded_panel_layout(
		measure_renderer,
		x,
		width,
		height,
		self._options,
		self._multi,
		has_scrollbar
	)

	self._panel_width = panel_width

	local pass_template = NativeDropdown.build_overlay_passes(width, height, num_visible, self._multi, width, panel_width, panel_offset_x)
	local definitions = {
		scenegraph_definition = {
			screen = {
				scale = "fit",
				size = { 1920, 1080 },
				position = { 0, 0, 0 },
			},
			dropdown = {
				parent = "screen",
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { width, height },
				position = { x, y, 2 },
			},
		},
		widget_definitions = {
			dropdown = UIWidget.create_definition(
				pass_template,
				"dropdown",
				nil,
				{ width, height }
			),
		},
	}

	ViewElementNativeDropdown.super.init(self, parent, draw_layer, start_scale, definitions)

	self._overlay = ModalHelpers.create_overlay_renderer(self.view_name, "native_dropdown", overlay_layer)

	local widget = self._widgets_by_name.dropdown
	local content = widget.content
	local options_by_id = {}

	for index = 1, option_count do
		local option = self._options[index]

		options_by_id[option.id] = {
			id = option.id,
			display_name = option.display_name or option.name or tostring(option.id),
			index = index,
			is_error = option.is_error == true,
		}
	end

	local normalized_options = {}

	for index = 1, option_count do
		local option = self._options[index]

		normalized_options[index] = options_by_id[option.id]
	end

	content.text = ""
	content.size = { width, height }
	content.area_width = panel_width
	content.grow_downwards = grow_downwards
	content.num_visible_options = num_visible
	content.options = normalized_options
	content.options_by_id = options_by_id
	content.exclusive_focus = true
	content.anim_exclusive_focus_progress = 0.01
	content.hotspot.is_selected = true
	content.area_length = height * num_visible

	local scroll_length = math.max(height * option_count - content.area_length, 0)

	content.scroll_length = scroll_length
	content.thumb_disabled = scroll_length <= 0
	content.scroll_amount = scroll_length > 0 and height / scroll_length or 0

	local first_id = self._multi and self._values[1] or self._value
	local first_opt = first_id ~= nil and options_by_id[first_id] or nil
	local selected_index = first_opt and first_opt.index or 1

	content.selected_index = selected_index

	local max_start = math.max(1, option_count - num_visible + 1)
	local start = math.clamp(selected_index, 1, max_start)

	content.scroll_percentage = max_start > 1 and (start - 1) / (max_start - 1) or 0
	content.scroll_value = content.scroll_percentage
	content.hotspot.pressed_callback = callback(self, "_close")

	self:_sync_value_text()
end

ViewElementNativeDropdown._sync_value_text = function (self)
	local widget = self._widgets_by_name.dropdown
	local c = widget.content
	local renderer = self._overlay and self._overlay.renderer
	local label
	local is_any = false

	if self._multi then
		label, is_any = ModalHelpers.format_multi_label(self._values, c.options, self._empty_text)
	else
		local opt = self._value ~= nil and c.options_by_id[self._value] or nil

		label = opt and opt.display_name or ""
	end

	c.value_is_any = is_any
	c.value_text = fit_text(renderer, widget.style.text, label)
end

ViewElementNativeDropdown._close = function (self)
	if self._closed then
		return
	end
	if self._in_draw then
		self._pending_close = true

		return
	end

	self._closed = true

	if self._on_close then
		self._on_close()
	end
end

ViewElementNativeDropdown.update = function (self, dt, t, input_service, ui_renderer, render_settings)
	if self._closed then
		return
	end
	if self._pending_close then
		self._pending_close = false
		self:_close()

		return
	end

	ViewElementNativeDropdown.super.update(self, dt, t, input_service, ui_renderer, render_settings)

	if self._closed or not input_service then
		return
	end

	local skip_frame = self._skip_first_frame

	if not skip_frame and input_service:get("back") then
		self:_close()

		return
	end

	local widget = self._widgets_by_name.dropdown
	local c = widget.content
	local style = widget.style
	local renderer = self._overlay and self._overlay.renderer
	local options = c.options
	local total = #options
	local visible = c.num_visible_options
	local cursor = Managers.ui:using_cursor_navigation()

	c.using_cursor_navigation = cursor
	self:_sync_value_text()

	if total == 0 then
		if not self._skip_first_frame and input_service:get("left_pressed") then
			self:_close()
		end

		self._skip_first_frame = false

		return
	end

	local previous = c.selected_index or 1
	local selected = previous

	if not skip_frame then
		if input_service:get("navigate_up_continuous") then
			selected = math.max(1, previous - 1)
		elseif input_service:get("navigate_down_continuous") then
			selected = math.min(total, previous + 1)
		end
	end

	local max_start = math.max(1, total - visible + 1)
	local start = 1 + math.round((c.scroll_percentage or 0) * (max_start - 1))

	if selected ~= previous then
		start = math.clamp(start, math.max(1, selected - visible + 1), math.min(max_start, selected))
		c.scroll_percentage = max_start > 1 and (start - 1) / (max_start - 1) or 0
		c.scroll_value = c.scroll_percentage
		c.scroll_add = nil
	end

	c.selected_index = selected

	local pick = not skip_frame and not cursor and input_service:get("confirm_pressed") and options[selected]
	local hovered = false
	local has_scrollbar = visible < total
	local scrollbar_w = has_scrollbar and style.scrollbar_hotspot.size[1] or 0

	for row = 1, visible do
		local index = c.grow_downwards and (start + row - 1) or (start + visible - row)
		local opt = options[index]
		local hot_id = "option_hotspot_" .. row
		local text_id = "option_text_" .. row
		local outline_style = style["outline_" .. row]

		if outline_style then
			outline_style.size[1] = c.area_width - scrollbar_w
		end

		local hot = c[hot_id]

		hot.disabled = not opt
		hot.is_selected = not cursor and index == selected
		hovered = hovered or hot.is_hover

		if opt and hot.on_pressed and cursor then
			pick = opt
			c.selected_index = index
		end

		local dy = c.size[2] * row * (c.grow_downwards and 1 or -1)

		local text_pad = self._multi and 46 or 24

		style[hot_id].offset[2] = dy
		style[text_id].offset[2] = dy
		style[hot_id].size[1] = c.area_width - scrollbar_w
		style[text_id].size[1] = math.max(20, c.area_width - scrollbar_w - text_pad)
		c[text_id] = opt and fit_text(renderer, style[text_id], opt.display_name) or ""

		if self._multi then
			local checked = opt and table.find(self._values, opt.id) ~= nil
			local check_id = "check_" .. row

			c[check_id] = checked and ModalHelpers.CHECK_GLYPH or ""
			style[check_id].offset[2] = dy
			style[text_id].default_color = opt and opt.is_error and ModalHelpers.INVALID_TEXT_HOVER_COLOR
				or checked and OPTION_SELECTED_COLOR or OPTION_DEFAULT_COLOR
		else
			local is_current = opt and opt.id == self._value

			style[text_id].default_color = opt and opt.is_error and ModalHelpers.INVALID_TEXT_HOVER_COLOR
				or is_current and OPTION_SELECTED_COLOR or OPTION_DEFAULT_COLOR
		end
	end

	if pick then
		if self._multi then
			local selection = table.clone(self._values)
			local existing = table.find(selection, pick.id)

			if existing then
				table.remove(selection, existing)
			else
				selection[#selection + 1] = pick.id
			end

			self._values = selection
			self:_sync_value_text()

			if self._on_change then
				self._on_change(selection)
			end
		else
			self._value = pick.id
			self:_sync_value_text()

			if self._on_change then
				self._on_change(pick.id, pick)
			end

			self:_close()

			return
		end
	elseif not self._skip_first_frame and (input_service:get("left_pressed") or input_service:get("right_pressed"))
		and not (
			hovered or c.hotspot.is_hover or c.scrollbar_hotspot.is_hover or (c.panel_bg_hotspot and c.panel_bg_hotspot.is_hover)
			or c.drag_active
		)
	then
		self:_close()

		return
	end

	self._skip_first_frame = false
end

ViewElementNativeDropdown.draw = function (self, dt, t, _ui_renderer, render_settings, input_service)
	local renderer = self._overlay and self._overlay.renderer

	if not renderer or self._closed then
		return
	end

	local overlay_render_settings = self._overlay_render_settings

	overlay_render_settings.scale = render_settings.scale
	overlay_render_settings.inverse_scale = render_settings.inverse_scale
	overlay_render_settings.alpha_multiplier = render_settings.alpha_multiplier
	overlay_render_settings.color_intensity_multiplier = render_settings.color_intensity_multiplier
	overlay_render_settings.start_layer = 0

	local effective_input = self._skip_first_frame and input_service and input_service:null_service() or input_service

	self._in_draw = true

	UIRenderer.begin_pass(renderer, self._ui_scenegraph, effective_input, dt, overlay_render_settings)
	self:_draw_widgets(dt, t, effective_input, renderer, overlay_render_settings)
	UIRenderer.end_pass(renderer)

	self._in_draw = false
end

ViewElementNativeDropdown.destroy = function (self, _ui_renderer)
	local renderer = self._overlay and self._overlay.renderer

	ViewElementNativeDropdown.super.destroy(self, renderer)
	ModalHelpers.destroy_overlay_renderer(self._overlay)
	self._overlay = nil
end

NativeDropdown.OverlayClass = ViewElementNativeDropdown

return NativeDropdown
