local UIRenderer = require("scripts/managers/ui/ui_renderer")
local ViewElementGrid = require("scripts/ui/view_elements/view_element_grid/view_element_grid")

local RealmsViewGrid = class("RealmsViewGrid", "ViewElementGrid")
local RENDER_PADDING = 20
RealmsViewGrid.render_padding = RENDER_PADDING

-- Keep the native scroll/input controller. Render the mask's soft edges outside
-- the visible viewport, as the preparation view does, rather than fading rows.
RealmsViewGrid._update_window_size = function (self)
	RealmsViewGrid.super._update_window_size(self)
	local width, height = self:_scenegraph_size("grid_mask")
	local mask_width, mask_height = width + RENDER_PADDING * 2, height + RENDER_PADDING * 2
	self:_set_scenegraph_size("grid_mask", mask_width, mask_height)
	self:set_grid_interaction_offset(RENDER_PADDING, RENDER_PADDING)
	self._realms_render_viewport_size = { width, height }
	local x, y = RENDER_PADDING / mask_width, RENDER_PADDING / mask_height
	self._realms_render_uvs = { { x, y }, { 1 - x, 1 - y } }
end

RealmsViewGrid._draw_render_target = function (self, render_settings)
	local scale = self._render_scale or 1
	local position = self:scenegraph_world_position("grid_mask")
	local size = self._realms_render_viewport_size
	local layer = (render_settings.start_layer or 0) + self._draw_layer
	local renderer = self._realms_render_target_renderer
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
		self._realms_render_target_renderer = renderer
	end
	UIRenderer.script_draw_bitmap_uv(
		renderer,
		self._ui_resource_renderer.render_target_material,
		Vector3(
			(position[1] + RENDER_PADDING) * scale,
			(position[2] + RENDER_PADDING) * scale,
			(position[3] or 0) + layer
		),
		Vector3(size[1] * scale, size[2] * scale, 0),
		self._realms_render_uvs,
		Color(255, 255, 255, 255)
	)
end

return RealmsViewGrid
