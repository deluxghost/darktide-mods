local UIRenderer = require("scripts/managers/ui/ui_renderer")
local ViewElementGrid = require("scripts/ui/view_elements/view_element_grid/view_element_grid")

local CleanViewGrid = class("CleanViewGrid", "ViewElementGrid")
local RENDER_PADDING = 20
local CURSOR_SCROLL_DISTANCE = 180
local GAMEPAD_BASE_SCROLL_DISTANCE = 100
local WHITE_COLOR = { 255, 255, 255, 255 }

CleanViewGrid.render_padding = RENDER_PADDING

CleanViewGrid.init = function (self, parent, draw_layer, start_scale, optional_menu_settings, optional_definitions)
	local menu_settings = optional_menu_settings and table.clone(optional_menu_settings) or {}

	if menu_settings.use_parent_ui_renderer == nil then
		menu_settings.use_parent_ui_renderer = true
	end

	CleanViewGrid.super.init(self, parent, draw_layer, start_scale, menu_settings, optional_definitions)

	if self._ui_grid_renderer_is_external and not self._no_resource_rendering and self._ui_grid_renderer then
		self._ui_grid_renderer.render_pass_flag = "render_pass"
		self._ui_grid_renderer.base_render_pass = "to_screen"
	end
end

CleanViewGrid._sync_scroll_amount = function (self)
	if not self._grid then
		return
	end

	local scrollbar = self:grid_scrollbar()

	if not scrollbar then
		return
	end

	local length = self:scroll_length() or 0
	local spacing = self._menu_settings and self._menu_settings.grid_spacing and self._menu_settings.grid_spacing[2] or 0
	local distance = self._using_cursor_navigation and CURSOR_SCROLL_DISTANCE or (GAMEPAD_BASE_SCROLL_DISTANCE + spacing)

	scrollbar.content.scroll_amount = length > 0 and (distance / length) or 0
end

CleanViewGrid.set_handle_grid_navigation = function (self, allow)
	self._desired_handle_grid_navigation = allow

	if self._grid then
		self._grid:set_handle_grid_navigation(allow)
	end
end

CleanViewGrid._on_present_grid_layout_changed = function (self, ...)
	CleanViewGrid.super._on_present_grid_layout_changed(self, ...)

	if self._desired_handle_grid_navigation ~= nil and self._grid then
		self._grid:set_handle_grid_navigation(self._desired_handle_grid_navigation)
	end
end

CleanViewGrid.update = function (self, dt, t, input_service)
	self:_sync_scroll_amount()

	local result = CleanViewGrid.super.update(self, dt, t, input_service)

	self:_sync_scroll_amount()

	return result
end

-- Keep the native scroll/input controller while rendering the mask's soft
-- blur edges outside the visible viewport so rows are cleanly clipped.
CleanViewGrid._update_window_size = function (self)
	CleanViewGrid.super._update_window_size(self)

	local width, height = self:_scenegraph_size("grid_mask")
	local mask_width = width + RENDER_PADDING * 2
	local mask_height = height + RENDER_PADDING * 2

	self:_set_scenegraph_size("grid_mask", mask_width, mask_height)
	self:set_grid_interaction_offset(RENDER_PADDING, RENDER_PADDING)
	self._clean_render_viewport_size = { width, height }

	local x = RENDER_PADDING / mask_width
	local y = RENDER_PADDING / mask_height

	self._clean_render_uvs = {
		{ x, y },
		{ 1 - x, 1 - y },
	}
end

CleanViewGrid.set_render_scale = function (self, scale)
	CleanViewGrid.super.set_render_scale(self, scale)

	if self._grid and self._grid.set_render_scale then
		self._grid:set_render_scale(scale)
	end
end

CleanViewGrid.on_resolution_modified = function (self, scale)
	CleanViewGrid.super.on_resolution_modified(self, scale)

	if self._grid and self._grid.on_resolution_modified then
		self._grid:on_resolution_modified(scale)
	end
end

CleanViewGrid._draw_render_target = function (self, render_settings)
	local scale = self._render_scale or 1
	local position = self:scenegraph_world_position("grid_mask")
	local size = self._clean_render_viewport_size
	local layer = (render_settings.start_layer or 0) + self._draw_layer
	local renderer = self._clean_render_target_renderer

	if not renderer then
		renderer = {
			base_render_pass = "to_screen",
			gui = self._ui_grid_renderer.gui,
			render_settings = {
				alpha_multiplier = 1,
				color_intensity_multiplier = 1,
				material_flags = 0,
				start_layer = 0,
			},
			scale = 1,
		}
		self._clean_render_target_renderer = renderer
	end

	renderer.render_settings.alpha_multiplier = render_settings and render_settings.alpha_multiplier or 1
	renderer.render_settings.color_intensity_multiplier = render_settings and render_settings.color_intensity_multiplier or 1

	UIRenderer.script_draw_bitmap_uv(
		renderer,
		self._ui_resource_renderer.render_target_material,
		Vector3((position[1] + RENDER_PADDING) * scale, (position[2] + RENDER_PADDING) * scale, (position[3] or 0) + layer),
		Vector3(size[1] * scale, size[2] * scale, 0),
		self._clean_render_uvs,
		WHITE_COLOR
	)
end

return CleanViewGrid
