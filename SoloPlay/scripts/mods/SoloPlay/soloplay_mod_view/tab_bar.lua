local InputDevice = require("scripts/managers/input/input_device")
local ScriptWorld = require("scripts/foundation/utilities/script_world")
local Text = require("scripts/utilities/ui/text")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIResolution = require("scripts/managers/ui/ui_resolution")
local UIWidget = require("scripts/managers/ui/ui_widget")

local TAB_BAR_X = 136
local TAB_BAR_Y = 120
local TAB_BAR_W = 1648
local TAB_BAR_H = 52
local TAB_GAP = 8
local TAB_SCROLL_STEP = 200
local TAB_EDGE_PAD = 56
local TAB_MASK_OVERHANG = 48

return function (View)
	function View:_setup_tab_bar()
		local widgets = self._widgets_by_name
		self._tab_widget_names = {
			tab_edge_left = true,
			tab_edge_right = true,
		}
		widgets.tab_edge_left.content.hotspot.pressed_callback = function ()
			self._tab_scroll_target = math.clamp(
				self._tab_scroll_target - TAB_SCROLL_STEP * 2,
				0,
				self._tab_max_scroll
			)
		end
		widgets.tab_edge_right.content.hotspot.pressed_callback = function ()
			self._tab_scroll_target = math.clamp(
				self._tab_scroll_target + TAB_SCROLL_STEP * 2,
				0,
				self._tab_max_scroll
			)
		end
		for _, id in ipairs(self._tabs) do
			local name = "tab_" .. id
			self._tab_widget_names[name] = true
			widgets[name].content.hotspot.pressed_callback = function ()
				self:_select_page(id)
			end
		end

		self._tab_scroll = 0
		self._tab_scroll_target = 0
		self._tab_max_scroll = 0
		self._tab_bar_gamepad = InputDevice.gamepad_active
		self._tab_widths = {}
		self._tab_starts = {}
		self._tab_ends = {}

		local ui_manager = Managers.ui
		local tab_uid = "soloplay_tab_bar_" .. string.gsub(tostring(self), "table: ", "")
		self._tab_world_name = tab_uid .. "_world"
		self._tab_world = ui_manager:create_world(self._tab_world_name, 120, "ui", self.view_name)
		self._tab_viewport_name = tab_uid .. "_viewport"
		self._tab_viewport = ui_manager:create_viewport(self._tab_world, self._tab_viewport_name, "overlay", 1)
		self._tab_gui_renderer_name = tab_uid .. "_gui_renderer"
		self._tab_gui_renderer = ui_manager:create_renderer(self._tab_gui_renderer_name, self._tab_world)
		self._tab_resource_renderer_name = tab_uid
		self._tab_resource_renderer = ui_manager:create_renderer(
			self._tab_resource_renderer_name,
			self._tab_world,
			true,
			self._tab_gui_renderer.gui,
			self._tab_gui_renderer.gui_retained,
			"content/ui/materials/render_target_masks/ui_render_target_straight_blur"
		)
	end

	function View:_destroy_tab_bar()
		if self._tab_resource_renderer then
			Managers.ui:destroy_renderer(self._tab_resource_renderer_name)
			self._tab_resource_renderer = nil
		end
		if self._tab_gui_renderer then
			Managers.ui:destroy_renderer(self._tab_gui_renderer_name)
			self._tab_gui_renderer = nil
		end
		if self._tab_world then
			if self._tab_viewport_name then
				ScriptWorld.destroy_viewport(self._tab_world, self._tab_viewport_name)
				self._tab_viewport_name = nil
				self._tab_viewport = nil
			end
			Managers.ui:destroy_world(self._tab_world)
			self._tab_world = nil
		end
	end

	function View:_apply_tab_positions()
		local tabs = self._tabs
		local scroll = self._tab_scroll or 0
		local max_scroll = self._tab_max_scroll or 0
		for i, id in ipairs(tabs) do
			local name = "tab_" .. id
			local w = self._tab_widths[i]
			local x = TAB_BAR_X + self._tab_starts[i] - scroll
			local visible = (x + w > TAB_BAR_X - 2) and (x < TAB_BAR_X + TAB_BAR_W + 2)
			local widget = self._widgets_by_name[name]
			widget.visible = visible
			if visible then
				self:_set_scenegraph_size(name, w, TAB_BAR_H)
				self:_set_scenegraph_position(name, x, TAB_BAR_Y)
			else
				widget.content.hotspot.is_hover = false
			end
		end

		local gamepad = InputDevice.gamepad_active
		local has_multi = #tabs > 1
		local can_left = max_scroll > 0 and scroll > 1
		local can_right = max_scroll > 0 and scroll < max_scroll - 1
		local edge_left = self._widgets_by_name.tab_edge_left
		local edge_right = self._widgets_by_name.tab_edge_right
		edge_left.visible = gamepad and has_multi or can_left
		edge_right.visible = gamepad and has_multi or can_right
		if not edge_left.visible or gamepad then
			edge_left.content.hotspot.is_hover = false
		end
		if not edge_right.visible or gamepad then
			edge_right.content.hotspot.is_hover = false
		end

		local mask_left = can_left and TAB_BAR_X or (TAB_BAR_X - TAB_MASK_OVERHANG)
		local mask_right = can_right and (TAB_BAR_X + TAB_BAR_W) or (TAB_BAR_X + TAB_BAR_W + TAB_MASK_OVERHANG)
		self:_set_scenegraph_position("tab_mask", mask_left, 100)
		self:_set_scenegraph_size("tab_mask", mask_right - mask_left, 92)
	end

	function View:_layout_tabs(ensure_visible_index, snap)
		local tabs = self._tabs
		local widths, starts_x, ends_x = {}, {}, {}
		local x = 0
		for i, id in ipairs(tabs) do
			local widget = self._widgets_by_name["tab_" .. id]
			local w = math.min(
				TAB_BAR_W,
				math.ceil(Text.text_width(self._ui_renderer, widget.content.text, widget.style.text, { 1920, TAB_BAR_H }))
					+ 56
			)
			widths[i] = w
			starts_x[i] = x
			ends_x[i] = x + w
			x = x + w + TAB_GAP
		end

		local total = #tabs > 0 and (x - TAB_GAP) or 0
		local max_scroll = math.max(0, total - TAB_BAR_W)
		self._tab_widths = widths
		self._tab_starts = starts_x
		self._tab_ends = ends_x
		self._tab_max_scroll = max_scroll

		local target = math.clamp(self._tab_scroll_target or 0, 0, max_scroll)
		if ensure_visible_index and tabs[ensure_visible_index] then
			if max_scroll == 0 or ensure_visible_index == 1 then
				target = 0
			elseif ensure_visible_index == #tabs then
				target = max_scroll
			else
				local left, right = starts_x[ensure_visible_index], ends_x[ensure_visible_index]
				if left - TAB_EDGE_PAD < target then
					target = math.max(0, left - TAB_EDGE_PAD)
				elseif right + TAB_EDGE_PAD > target + TAB_BAR_W then
					target = math.min(max_scroll, right + TAB_EDGE_PAD - TAB_BAR_W)
				end
			end
		end

		self._tab_scroll_target = math.clamp(target, 0, max_scroll)
		if snap then
			self._tab_scroll = self._tab_scroll_target
		else
			self._tab_scroll = math.clamp(self._tab_scroll or 0, 0, max_scroll)
		end
		self:_apply_tab_positions()
	end

	function View:_is_cursor_in_tab_bar(input, node_name)
		if not self:_using_pointer_navigation() then
			return false
		end
		local cursor = input:get("cursor")
		if not cursor then
			return false
		end
		local inverse_scale = self._render_settings and self._render_settings.inverse_scale
			or RESOLUTION_LOOKUP.inverse_scale
		local cursor_pos = (IS_XBS or IS_PLAYSTATION) and cursor
			or UIResolution.inverse_scale_vector(cursor, inverse_scale)
		local target = node_name or "tab_bar"
		local pos = self:_scenegraph_world_position(target)
		local w, h = self:_scenegraph_size(target)
		return math.point_is_inside_2d_box(cursor_pos, pos, { w, h })
	end

	function View:_update_tab_bar_scroll(dt, input)
		local gamepad = InputDevice.gamepad_active
		if self._tab_bar_gamepad ~= gamepad then
			self._tab_bar_gamepad = gamepad
			self:_apply_tab_positions()
		end
		if
			self._tab_max_scroll > 0
			and not self._selected_setting
			and not self._editing_slider
			and self:_is_cursor_in_tab_bar(input, "tab_scroll_area")
		then
			local scroll_axis = input:get("scroll_axis")
			local delta = scroll_axis and (scroll_axis[2] ~= 0 and -scroll_axis[2] or scroll_axis[1]) or 0
			if delta ~= 0 then
				self._tab_scroll_target =
					math.clamp(self._tab_scroll_target + delta * TAB_SCROLL_STEP, 0, self._tab_max_scroll)
			end
		end
		if self._tab_scroll ~= self._tab_scroll_target then
			local diff = self._tab_scroll_target - self._tab_scroll
			if math.abs(diff) < 0.5 then
				self._tab_scroll = self._tab_scroll_target
			else
				self._tab_scroll = self._tab_scroll + diff * math.min(1, dt * 14)
			end
			self:_apply_tab_positions()
		end
	end

	function View:_draw_tab_bar(dt, t, input)
		local gui_renderer = self._tab_gui_renderer
		local tab_renderer = self._tab_resource_renderer
		if not gui_renderer or not tab_renderer or not self._tabs then
			return
		end
		local in_bar = not self._eat_click
			and not self._input_disabled
			and not self._options_popup_open
			and not self._selected_setting
			and not self._editing_slider
			and self:_is_cursor_in_tab_bar(input)
		local tab_input = in_bar and input or input:null_service()

		UIRenderer.clear_render_pass_queue(gui_renderer)
		UIRenderer.add_render_pass(gui_renderer, 0, tab_renderer.base_render_pass, true, tab_renderer.render_target)
		UIRenderer.add_render_pass(gui_renderer, 1, "to_screen", false)

		UIRenderer.begin_pass(tab_renderer, self._ui_scenegraph, tab_input, dt, self._render_settings)
		for _, id in ipairs(self._tabs) do
			local widget = self._widgets_by_name["tab_" .. id]
			if widget and widget.visible then
				UIWidget.draw(widget, tab_renderer)
			end
		end
		UIRenderer.end_pass(tab_renderer)

		local scale = self._render_scale or RESOLUTION_LOOKUP.scale or 1
		local mask_pos = self:_scenegraph_world_position("tab_mask")
		local mask_w, mask_h = self:_scenegraph_size("tab_mask")
		local start_layer = self._render_settings and self._render_settings.start_layer or 0
		Gui.bitmap(
			gui_renderer.gui,
			tab_renderer.render_target_material,
			"render_pass",
			"to_screen",
			Vector3(mask_pos[1] * scale, mask_pos[2] * scale, (mask_pos[3] or 0) + start_layer),
			Vector3(mask_w * scale, mask_h * scale, 0),
			Color(255, 255, 255, 255)
		)

		local edge_left = self._widgets_by_name.tab_edge_left
		local edge_right = self._widgets_by_name.tab_edge_right
		if (edge_left and edge_left.visible) or (edge_right and edge_right.visible) then
			local arrow_input = (
				not self._eat_click
				and not self._input_disabled
				and not self._options_popup_open
				and not self._selected_setting
				and not self._editing_slider
				and self:_using_pointer_navigation()
			)
					and input
				or input:null_service()
			UIRenderer.begin_pass(gui_renderer, self._ui_scenegraph, arrow_input, dt, self._render_settings)
			if edge_left and edge_left.visible then
				UIWidget.draw(edge_left, gui_renderer)
			end
			if edge_right and edge_right.visible then
				UIWidget.draw(edge_right, gui_renderer)
			end
			UIRenderer.end_pass(gui_renderer)
		end
	end
end
