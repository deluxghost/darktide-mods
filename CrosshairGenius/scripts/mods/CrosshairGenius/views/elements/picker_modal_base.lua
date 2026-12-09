local mod = get_mod("CrosshairGenius")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local UIWidget = require("scripts/managers/ui/ui_widget")
local CleanViewGrid = mod.load_module("views/elements/clean_view_grid")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local set_style_color = mod.utils.set_style_color

local CrosshairRenderer = mod.crosshair_renderer_class

local PickerModalBase = {}

local POPUP_HEIGHT = 680
local TABLE_WIDTH = 960
local HEADER_HEIGHT = 36
local ROW_HEIGHT = 80
local ROW_GAP = 6
local LIST_HEIGHT = 5 * (ROW_HEIGHT + ROW_GAP) - ROW_GAP
local SCROLLBAR_CLEARANCE = 16
local ROW_WIDTH = TABLE_WIDTH - SCROLLBAR_CLEARANCE
local GRID_BACKGROUND_PIVOT_Y = 13
local PREVIEW_W = 64
local PREVIEW_H = 64
local PREVIEW_X = 12
local PREVIEW_Y = math.floor((ROW_HEIGHT - PREVIEW_H) * 0.5)
local PREVIEW_FIT_BOUNDS = {
	width = PREVIEW_W,
	height = PREVIEW_H,
	padding = 6,
}
local SOURCE_COL_W = 180
local NAME_COL_X = PREVIEW_X + PREVIEW_W + 18
local NAME_COL_W = ROW_WIDTH - NAME_COL_X - SOURCE_COL_W - 20
local BUTTON_W = 210
local BUTTON_H = 48
local BUTTON_GAP = 18

PickerModalBase.LAYOUT = {
	POPUP_HEIGHT = POPUP_HEIGHT,
	TABLE_WIDTH = TABLE_WIDTH,
	HEADER_HEIGHT = HEADER_HEIGHT,
	ROW_HEIGHT = ROW_HEIGHT,
	ROW_GAP = ROW_GAP,
	LIST_HEIGHT = LIST_HEIGHT,
	SCROLLBAR_CLEARANCE = SCROLLBAR_CLEARANCE,
	ROW_WIDTH = ROW_WIDTH,
	GRID_BACKGROUND_PIVOT_Y = GRID_BACKGROUND_PIVOT_Y,
	PREVIEW_FIT_BOUNDS = PREVIEW_FIT_BOUNDS,
	BUTTON_W = BUTTON_W,
	BUTTON_H = BUTTON_H,
}

PickerModalBase.build_row_passes = function (entry, options)
	local support_error_style = options and options.support_error_style == true
	local resolve_document = options and options.resolve_document
	local name_style = table.clone(UIFontSettings.header_4)

	name_style.font_size = 22
	name_style.horizontal_alignment = "left"
	name_style.vertical_alignment = "top"
	name_style.text_horizontal_alignment = "left"
	name_style.text_vertical_alignment = "bottom"
	name_style.offset = { NAME_COL_X, 12, 6 }
	name_style.size = { NAME_COL_W, 28 }
	name_style.text_color = Color.terminal_text_header(255, true)

	local id_style = table.clone(UIFontSettings.body_small)

	id_style.font_size = 15
	id_style.horizontal_alignment = "left"
	id_style.vertical_alignment = "top"
	id_style.text_horizontal_alignment = "left"
	id_style.text_vertical_alignment = "top"
	id_style.offset = { NAME_COL_X, 44, 6 }
	id_style.size = { NAME_COL_W, 24 }
	id_style.text_color = table.clone(ModalHelpers.MUTED_TEXT_COLOR)

	local source_style = table.clone(UIFontSettings.body)

	source_style.font_size = 18
	source_style.horizontal_alignment = "right"
	source_style.vertical_alignment = "center"
	source_style.text_horizontal_alignment = "right"
	source_style.text_vertical_alignment = "center"
	source_style.offset = { -16, 0, 6 }
	source_style.size = { SOURCE_COL_W, ROW_HEIGHT }
	source_style.text_color = Color.terminal_text_body(255, true)

	local bg_style = {
		color = Color.terminal_background(210, true),
		default_color = Color.terminal_background(210, true),
		selected_color = Color.terminal_background_selected(235, true),
	}
	local frame_style = {
		scale_to_material = true,
		color = Color.terminal_frame(165, true),
		default_color = Color.terminal_frame(165, true),
		selected_color = Color.terminal_frame_selected(255, true),
		offset = { 0, 0, 4 },
	}

	if support_error_style then
		bg_style.error_color = { 215, 48, 22, 22 }
		bg_style.error_selected_color = { 245, 76, 30, 30 }
		frame_style.error_color = table.clone(ModalHelpers.INVALID_TEXT_COLOR)
	end

	local passes = {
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
			style = bg_style,
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target

				if support_error_style and content.is_error then
					target = hotspot.is_selected and style.error_selected_color or style.error_color
				else
					target = (hotspot.is_selected or hotspot.is_focused) and style.selected_color or style.default_color
				end

				set_style_color(style.color, target)
			end,
		},
		{
			pass_type = "texture",
			style_id = "background_gradient",
			value = "content/ui/materials/gradients/gradient_vertical",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				default_color = Color.terminal_background_gradient(nil, true),
				selected_color = Color.terminal_frame_selected(nil, true),
				color = Color.terminal_background_gradient(120, true),
				offset = { 0, 0, 1 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = (hotspot.is_selected or hotspot.is_focused) and style.selected_color or style.default_color

				set_style_color(style.color, target)

				local anim_hover = hotspot.anim_hover_progress or 0
				local anim_select = hotspot.anim_select_progress or 0

				style.color[1] = math.clamp(100 + anim_select * 95 + anim_hover * 80, 0, 255)
			end,
		},
		{
			pass_type = "texture",
			style_id = "frame",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = frame_style,
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = (support_error_style and content.is_error) and style.error_color
					or (hotspot.is_selected or hotspot.is_hover) and style.selected_color or style.default_color

				set_style_color(style.color, target)
			end,
		},
		{
			pass_type = "texture",
			style_id = "corner",
			value = "content/ui/materials/frames/frame_corner_2px",
			style = {
				scale_to_material = true,
				color = Color.terminal_corner(200, true),
				default_color = Color.terminal_corner(200, true),
				selected_color = Color.terminal_corner_selected(255, true),
				offset = { 0, 0, 5 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = (hotspot.is_selected or hotspot.is_hover) and style.selected_color or style.default_color

				set_style_color(style.color, target)
			end,
		},
		{
			pass_type = "rect",
			style_id = "preview_bg",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { PREVIEW_W, PREVIEW_H },
				offset = { PREVIEW_X, PREVIEW_Y, 3 },
				color = table.clone(ModalHelpers.PREVIEW_BG_COLOR),
			},
			change_function = support_error_style and function (content, style)
				local target = content.is_damaged and ModalHelpers.PREVIEW_DAMAGED_BG_COLOR or ModalHelpers.PREVIEW_BG_COLOR

				set_style_color(style.color, target)
			end or nil,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { PREVIEW_W, PREVIEW_H },
				offset = { PREVIEW_X, PREVIEW_Y, 4 },
				color = Color.terminal_frame(175, true),
			},
		},
		{
			pass_type = "rect",
			style_id = "preview_pivot",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = { 0, 0 },
				offset = {
					PREVIEW_X + PREVIEW_W * 0.5,
					ROW_HEIGHT * 0.5,
					6,
				},
				color = { 0, 0, 0, 0 },
			},
		},
	}

	local preview_doc = entry and resolve_document and resolve_document(entry)

	if preview_doc then
		local preview_renderer = CrosshairRenderer:new(
			preview_doc,
			function () end
		)
		local preview_passes, initial_visibility = preview_renderer:build_passes("preview_pivot")

		entry.preview_renderer = preview_renderer
		entry.initial_visibility = initial_visibility

		for i = 1, #preview_passes do
			passes[#passes + 1] = preview_passes[i]
		end
	end

	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "name_text",
		style = name_style,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "id_text",
		style = id_style,
	}
	passes[#passes + 1] = {
		pass_type = "text",
		value = "",
		value_id = "source_text",
		style = source_style,
	}

	return passes
end

PickerModalBase.create_row_blueprint = function (picker, options)
	return {
		size = { ROW_WIDTH, ROW_HEIGHT },
		pass_template_function = function (_grid_element, entry)
			return PickerModalBase.build_row_passes(entry, options)
		end,
		init = function (grid_element, widget, entry, callback_name, _secondary_callback_name, _ui_renderer, double_click_callback_name)
			local content = widget.content
			local hotspot = content.hotspot

			hotspot.pressed_callback = callback(grid_element, callback_name, widget, entry)
			if double_click_callback_name then
				hotspot.double_click_callback = callback(grid_element, double_click_callback_name, widget, entry)
			end

			content.element = entry
			content.is_damaged = entry.is_damaged
			content.is_error = entry.is_error
			content.name_text = entry.name_text
			content.id_text = entry.id_text
			content.source_text = entry.source_text
			content._preview_settled = false

			if entry.initial_visibility then
				for visibility_id, ready in pairs(entry.initial_visibility) do
					content[visibility_id] = ready
				end
			end
			if entry.preview_renderer then
				entry.preview_renderer:update(widget, picker._preview_context, nil, PREVIEW_FIT_BOUNDS)
				content._preview_settled = entry.preview_renderer:are_packages_ready()
			end
		end,
		update = function (_grid_element, widget)
			local content = widget.content
			local entry = content.element

			if not content._preview_settled and entry and entry.preview_renderer then
				entry.preview_renderer:update(widget, picker._preview_context, nil, PREVIEW_FIT_BOUNDS)
				content._preview_settled = entry.preview_renderer:are_packages_ready()
			end
		end,
	}
end

PickerModalBase.create_definitions = function (title, button_specs)
	local top_y = -POPUP_HEIGHT * 0.5
	local scenegraph_definition = {
		screen = {
			scale = "fit",
			size = { 1920, 1080 },
			position = { 0, 0, 0 },
		},
		center_pivot = {
			parent = "screen",
			horizontal_alignment = "center",
			vertical_alignment = "center",
			size = { 0, 0 },
			position = { 0, 0, 10 },
		},
		title = {
			parent = "center_pivot",
			horizontal_alignment = "center",
			vertical_alignment = "top",
			size = { TABLE_WIDTH, 44 },
			position = { 0, top_y + 22, 2 },
		},
		table_header = {
			parent = "center_pivot",
			horizontal_alignment = "center",
			vertical_alignment = "top",
			size = { TABLE_WIDTH, HEADER_HEIGHT },
			position = { 0, top_y + 74, 2 },
		},
		list_body = {
			parent = "center_pivot",
			horizontal_alignment = "center",
			vertical_alignment = "top",
			size = { TABLE_WIDTH, LIST_HEIGHT },
			position = { 0, top_y + 74 + HEADER_HEIGHT + 6, 2 },
		},
	}

	local total_btn_w = #button_specs * BUTTON_W + (#button_specs - 1) * BUTTON_GAP
	local btn_start_x = -total_btn_w * 0.5
	local btn_y = POPUP_HEIGHT * 0.5 - BUTTON_H - 26

	for i = 1, #button_specs do
		local spec = button_specs[i]

		scenegraph_definition[spec.id] = {
			parent = "center_pivot",
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { BUTTON_W, BUTTON_H },
			position = {
				btn_start_x + (i - 1) * (BUTTON_W + BUTTON_GAP),
				btn_y,
				4,
			},
		}
	end

	local title_style = table.clone(UIFontSettings.header_2)

	title_style.text_horizontal_alignment = "center"
	title_style.text_vertical_alignment = "center"
	title_style.text_color = Color.terminal_text_header(255, true)

	local col_name_style = table.clone(UIFontSettings.body_small)

	col_name_style.text_horizontal_alignment = "left"
	col_name_style.text_vertical_alignment = "center"
	col_name_style.offset = { NAME_COL_X, 0, 3 }
	col_name_style.size = { NAME_COL_W, HEADER_HEIGHT }
	col_name_style.text_color = table.clone(ModalHelpers.MUTED_TEXT_COLOR)

	local col_source_style = table.clone(UIFontSettings.body_small)

	col_source_style.text_horizontal_alignment = "right"
	col_source_style.text_vertical_alignment = "center"
	col_source_style.offset = { -(SCROLLBAR_CLEARANCE + 16), 0, 3 }
	col_source_style.size = { TABLE_WIDTH, HEADER_HEIGHT }
	col_source_style.text_color = table.clone(ModalHelpers.MUTED_TEXT_COLOR)

	local widget_definitions = {
		backdrop = ModalHelpers.create_backdrop("screen"),
		banner_bg = ModalHelpers.create_banner_background("screen", POPUP_HEIGHT),
		title = UIWidget.create_definition({
			{
				pass_type = "text",
				value = title or "",
				value_id = "text",
				style = title_style,
			},
		}, "title"),
		table_header = UIWidget.create_definition({
			{
				pass_type = "rect",
				style = {
					color = { 215, 22, 32, 27 },
				},
			},
			{
				pass_type = "texture",
				value = "content/ui/materials/dividers/divider_line_01",
				style = {
					vertical_alignment = "bottom",
					color = Color.terminal_frame(190, true),
					size = { [2] = 2 },
					offset = { 0, 0, 2 },
				},
			},
			{
				pass_type = "text",
				value = mod:localize("crosshair_genius_col_name"),
				style = col_name_style,
			},
			{
				pass_type = "text",
				value = mod:localize("crosshair_genius_col_source"),
				style = col_source_style,
			},
		}, "table_header"),
	}

	for i = 1, #button_specs do
		local spec = button_specs[i]

		if spec.is_hold then
			widget_definitions[spec.id] = UIWidget.create_definition(
				table.clone(ButtonPassTemplates.terminal_button_hold_small),
				spec.id,
				{
					original_text = spec.label,
					text = spec.label,
				},
				{ BUTTON_W, BUTTON_H }
			)
		else
			widget_definitions[spec.id] = ModalHelpers.create_banner_button(
				spec.id,
				spec.label,
				spec.gamepad_action,
				{ BUTTON_W, BUTTON_H }
			)
		end
	end

	return {
		scenegraph_definition = scenegraph_definition,
		widget_definitions = widget_definitions,
	}
end

PickerModalBase.init_overlay_and_grid = function (self, tag, grid_reference_name, overlay_layer, start_scale)
	self._overlay = ModalHelpers.create_overlay_renderer(self.view_name, tag, overlay_layer or ModalHelpers.OVERLAY_LAYER_PICKER, true)
	self._overlay.renderer.render_pass_flag = "render_pass"
	self._overlay.renderer.base_render_pass = "to_screen"

	self._preview_context = mod.runtime_context.create()
	mod.runtime_context.apply_preview_state(self._preview_context, mod.runtime_context.default_preview_state())

	local grid_settings = ModalHelpers.create_grid_settings(
		grid_reference_name,
		TABLE_WIDTH,
		LIST_HEIGHT,
		ROW_GAP,
		{
			top_padding = 0,
			bottom_chin = 0,
		}
	)

	self._grid_element = CleanViewGrid:new(self, 15, start_scale, grid_settings)
	self._grid_element:set_visibility(true)
	PickerModalBase.sync_grid_position(self)
end

PickerModalBase.sync_grid_position = function (self)
	if not self._grid_element then
		return
	end

	self:_force_update_scenegraph()

	local pos = self:scenegraph_world_position("list_body")

	self._grid_element:set_pivot_offset(pos[1], pos[2] - GRID_BACKGROUND_PIVOT_Y)
	self._grid_element:_force_update_scenegraph()
end

PickerModalBase.attach_shared_methods = function (cls)
	cls.ui_renderer = function (self)
		return self._overlay and self._overlay.renderer
	end

	cls._sync_grid_position = PickerModalBase.sync_grid_position

	cls.set_render_scale = function (self, scale)
		cls.super.set_render_scale(self, scale)

		if self._grid_element then
			self._grid_element:set_render_scale(scale)
		end
	end

	cls.on_resolution_modified = function (self, scale)
		cls.super.on_resolution_modified(self, scale)

		if self._grid_element then
			self._grid_element:on_resolution_modified(scale)
			self:_sync_grid_position()
		end
	end

	cls._close = function (self)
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

	cls.draw = function (self, dt, t, _ui_renderer, render_settings, input_service)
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

		UIRenderer.clear_render_pass_queue(renderer)
		UIRenderer.add_render_pass(renderer, 1, "to_screen", false)
		UIRenderer.begin_pass(renderer, self._ui_scenegraph, effective_input, dt, overlay_render_settings)
		self:_draw_widgets(dt, t, effective_input, renderer, overlay_render_settings)
		UIRenderer.end_pass(renderer)

		if self._grid_element and not self._closed then
			self._grid_element:draw(dt, t, renderer, overlay_render_settings, effective_input)
		end

		self._in_draw = false
	end

	cls.destroy = function (self, _ui_renderer)
		local renderer = self._overlay and self._overlay.renderer

		if self._grid_element then
			self._grid_element:destroy(renderer)
			self._grid_element = nil
		end

		cls.super.destroy(self, renderer)
		ModalHelpers.destroy_overlay_renderer(self._overlay)
		self._overlay = nil
	end
end

return PickerModalBase
