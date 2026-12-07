local mod = get_mod("SoloPlay")
local dmf = get_mod("DMF")
local ScriptWorld = require("scripts/foundation/utilities/script_world")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIResolution = require("scripts/managers/ui/ui_resolution")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local TextInputUtils = dmf:io_dofile("dmf/scripts/mods/dmf/modules/ui/options/text_input_utils")

local POPUP_HEIGHT = 800
local OVERLAY_Z = 200
local FOCUS_ITEMS = { "seed_input", "close_button" }

local function finish_editing(content)
	content.is_writing = false
	TextInputUtils.clear_selection(content)
end

local function restore_selected_text(content)
	if content.selected_text and content.selected_text ~= "" and (content.input_text or "") == "" then
		content.input_text = content.selected_text
	end
end

local function set_input_value(content, value)
	content.input_text = value
	content.display_text = value
	content._input_text = nil
	content.caret_position = Utf8.string_length(value) + 1
	content._caret_position = nil
	content._input_text_first_visible_pos = 1
	content.force_caret_update = true
end

local function create_input_passes()
	local passes = TextInputUtils.clone_simple_input_field()
	for i = 1, #passes do
		local pass = passes[i]
		local style = pass.style
		if style then
			if pass.style_id == "focused" then
				style.color = Color.terminal_frame_hover(255, true)
				pass.visibility_function = function (content)
					local hotspot = content.hotspot
					return not hotspot.disabled
						and (hotspot.is_hover or hotspot.is_focused or hotspot.is_selected or content.is_writing)
				end
			elseif pass.style_id == "background" then
				style.color = Color.terminal_background(255, true)
			elseif pass.style_id == "baseline" then
				style.color = Color.terminal_frame(255, true)
			elseif pass.style_id == "display_text" then
				style.text_color = Color.terminal_text_body(255, true)
			elseif pass.style_id == "input_caret" then
				style.color = Color.terminal_text_header(255, true)
			elseif pass.style_id == "selection" then
				style.color = Color.terminal_background_selected(180, true)
			elseif pass.style_id == "active_placeholder" or pass.style_id == "limit_text" then
				style.text_color = Color.terminal_text_body_dark(255, true)
			end
		end
	end
	return passes
end

local function build_popup_widgets(view)
	local half_h = POPUP_HEIGHT * 0.5
	local title_style = table.clone(UIFontSettings.header_1)
	title_style.text_horizontal_alignment = "center"
	title_style.text_vertical_alignment = "center"
	title_style.offset = { 0, 0, OVERLAY_Z + 5 }

	local label_style = table.clone(UIFontSettings.header_3)
	label_style.text_color = Color.terminal_text_body(255, true)
	label_style.text_horizontal_alignment = "left"
	label_style.text_vertical_alignment = "center"
	label_style.offset = { 0, 0, OVERLAY_Z + 5 }

	local desc_style = table.clone(UIFontSettings.body)
	desc_style.text_horizontal_alignment = "left"
	desc_style.text_vertical_alignment = "top"
	desc_style.horizontal_alignment = "left"
	desc_style.vertical_alignment = "center"
	desc_style.text_color = Color.white(255, true)
	desc_style.offset = { 0, 0, OVERLAY_Z + 5 }

	local screen_dim = UIWidget.init(
		"options_popup_screen_dim",
		UIWidget.create_definition({
			{
				pass_type = "rect",
				style = {
					color = Color.black(120, true),
					offset = { 0, 0, OVERLAY_Z },
				},
			},
		}, "screen")
	)

	local popup_background = UIWidget.init(
		"options_popup_background",
		UIWidget.create_definition({
			{
				pass_type = "rect",
				style_id = "background",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					size = { nil, POPUP_HEIGHT + 26 },
					size_addition = { 0, -26 },
					offset = { 0, 0, OVERLAY_Z + 1 },
					color = Color.black(190, true),
				},
			},
			{
				pass_type = "texture_uv",
				style_id = "terminal",
				value = "content/ui/materials/backgrounds/terminal_basic",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					scale_to_material = true,
					size = { nil, 0 },
					size_addition = { 40, POPUP_HEIGHT + 26 },
					offset = { 0, 0, OVERLAY_Z + 2 },
					uvs = {
						{ 0, 0 },
						{ 1, 1 },
					},
					color = Color.terminal_grid_background(255, true),
				},
			},
			{
				pass_type = "texture_uv",
				style_id = "texture",
				value = "content/ui/materials/backgrounds/popups/screen_takeover_01",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					size = { 1822, 430 },
					size_addition = { 0, 0 },
					offset = { 0, 0, OVERLAY_Z + 3 },
					uvs = {
						{ 0, 0 },
						{ 1, 1 },
					},
					color = Color.terminal_grid_background(50, true),
				},
			},
		}, "screen")
	)

	local edge_top = UIWidget.init(
		"options_popup_edge_top",
		UIWidget.create_definition({
			{
				pass_type = "texture_uv",
				style_id = "texture",
				value = "content/ui/materials/dividers/horizontal_dynamic_upper",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					scale_to_material = true,
					size = { nil, 10 },
					size_addition = { 50, 0 },
					offset = { 0, 0, OVERLAY_Z + 4 },
				},
			},
			{
				pass_type = "texture",
				style_id = "texture_center",
				value = "content/ui/materials/dividers/skull_rendered_center_01",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					scale_to_material = true,
					size = { 140, 18 },
					size_addition = { 0, 0 },
					offset = { 0, 0, OVERLAY_Z + 5 },
				},
			},
		}, "screen")
	)
	edge_top.offset[2] = -half_h

	local edge_bottom = UIWidget.init(
		"options_popup_edge_bottom",
		UIWidget.create_definition({
			{
				pass_type = "texture_uv",
				style_id = "texture",
				value = "content/ui/materials/dividers/horizontal_dynamic_lower",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					scale_to_material = true,
					size = { nil, 10 },
					size_addition = { 50, 0 },
					offset = { 0, 0, OVERLAY_Z + 4 },
				},
			},
			{
				pass_type = "texture",
				style_id = "texture_center",
				value = "content/ui/materials/dividers/skull_rendered_center_02",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					scale_to_material = true,
					size = { 306, 48 },
					size_addition = { 0, 0 },
					offset = { 0, 10, OVERLAY_Z + 5 },
				},
			},
		}, "screen")
	)
	edge_bottom.offset[2] = half_h

	local title = UIWidget.init(
		"options_popup_title",
		UIWidget.create_definition({
			{
				pass_type = "text",
				style_id = "text",
				value_id = "text",
				value = Localize("loc_soloplay_mission_options"),
				style = title_style,
			},
		}, "options_popup_title")
	)

	local seed_label = UIWidget.init(
		"options_popup_seed_label",
		UIWidget.create_definition({
			{
				pass_type = "text",
				style_id = "text",
				value_id = "text",
				value = mod:localize("mission_seed"),
				style = label_style,
			},
		}, "options_popup_seed_label")
	)

	local max_length = mod.mission_seed and mod.mission_seed.MAX_LENGTH or 24
	local seed_input = UIWidget.init(
		"options_popup_seed_input",
		UIWidget.create_definition(create_input_passes(), "options_popup_seed_input", {
			input_text = "",
			display_text = "",
			placeholder_text = "",
			virtual_keyboard_title = mod:localize("mission_seed"),
			max_length = max_length,
			is_writing = false,
		})
	)
	seed_input.offset[3] = OVERLAY_Z + 6
	seed_input.content.hotspot.use_is_focused = true

	local close_button = UIWidget.init(
		"options_popup_close_button",
		UIWidget.create_definition(ButtonPassTemplates.terminal_button, "options_popup_close_button", {
			gamepad_action = "back",
			original_text = Localize("loc_popup_button_close"),
			hotspot = {
				use_is_focused = true,
			},
		})
	)
	close_button.offset[3] = OVERLAY_Z + 6
	close_button.content.hotspot.pressed_callback = function ()
		view:_close_options_popup()
	end

	local description = UIWidget.init(
		"options_popup_description",
		UIWidget.create_definition({
			{
				pass_type = "rect",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					offset = { 0, 0, OVERLAY_Z + 4 },
					color = Color.black(120, true),
					size_addition = { 50, 50 },
				},
			},
			{
				pass_type = "text",
				style_id = "text",
				value_id = "text",
				value = mod:localize("mission_seed_description"),
				style = desc_style,
			},
		}, "options_popup_description", {
			visible = false,
		})
	)

	return {
		screen_dim = screen_dim,
		popup_background = popup_background,
		edge_top = edge_top,
		edge_bottom = edge_bottom,
		title = title,
		seed_label = seed_label,
		seed_input = seed_input,
		close_button = close_button,
		description = description,
	}
end

local function cursor_in_node(view, input, node_name)
	local cursor = input:get("cursor")
	if not cursor then
		return false
	end
	local inverse_scale = view._render_settings and view._render_settings.inverse_scale
		or RESOLUTION_LOOKUP.inverse_scale
	local cursor_pos = (IS_XBS or IS_PLAYSTATION) and cursor
		or UIResolution.inverse_scale_vector(cursor, inverse_scale)
	local pos = view:_scenegraph_world_position(node_name)
	local w, h = view:_scenegraph_size(node_name)
	return math.point_is_inside_2d_box(cursor_pos, pos, { w, h })
end

local function cursor_in_band(view, input)
	local cursor = input:get("cursor")
	if not cursor then
		return false
	end
	local inverse_scale = view._render_settings and view._render_settings.inverse_scale
		or RESOLUTION_LOOKUP.inverse_scale
	local cursor_pos = (IS_XBS or IS_PLAYSTATION) and cursor
		or UIResolution.inverse_scale_vector(cursor, inverse_scale)
	local band_top = (1080 - POPUP_HEIGHT) * 0.5
	return cursor_pos[2] >= band_top and cursor_pos[2] <= band_top + POPUP_HEIGHT
end

return function (View, defs)
	local nodes = defs.scenegraph_definition
	nodes.options_popup_area = {
		parent = "canvas",
		horizontal_alignment = "center",
		vertical_alignment = "center",
		size = { 1400, 600 },
		position = { 0, 0, 0 },
	}
	nodes.options_popup_title = {
		parent = "options_popup_area",
		horizontal_alignment = "center",
		vertical_alignment = "top",
		size = { 1400, 60 },
		position = { 0, -70, 0 },
	}
	nodes.options_popup_seed_row = {
		parent = "options_popup_area",
		horizontal_alignment = "left",
		vertical_alignment = "top",
		size = { 790, 52 },
		position = { 40, 40, 0 },
	}
	nodes.options_popup_seed_label = {
		parent = "options_popup_area",
		horizontal_alignment = "left",
		vertical_alignment = "top",
		size = { 360, 52 },
		position = { 40, 40, 0 },
	}
	nodes.options_popup_seed_input = {
		parent = "options_popup_area",
		horizontal_alignment = "left",
		vertical_alignment = "top",
		size = { 420, 52 },
		position = { 410, 40, 0 },
	}
	nodes.options_popup_description = {
		parent = "options_popup_area",
		horizontal_alignment = "right",
		vertical_alignment = "top",
		size = { 400, 520 },
		position = { 0, 40, 0 },
	}
	nodes.options_popup_close_button = {
		parent = "canvas",
		horizontal_alignment = "center",
		vertical_alignment = "center",
		size = ButtonPassTemplates.terminal_button.size,
		position = { 0, 330, 0 },
	}

	function View:_setup_options_popup()
		self._options_popup_open = false
		self._options_popup_focus_index = 1
		self._options_popup_widgets = build_popup_widgets(self)
		self._saved_mission_seed = mod:get("mission_seed") or ""

		local ui_manager = Managers.ui
		local uid = "soloplay_options_popup_" .. string.gsub(tostring(self), "table: ", "")
		self._options_popup_world_name = uid .. "_world"
		self._options_popup_world = ui_manager:create_world(self._options_popup_world_name, 200, "ui", self.view_name)
		self._options_popup_viewport_name = uid .. "_viewport"
		self._options_popup_viewport =
			ui_manager:create_viewport(self._options_popup_world, self._options_popup_viewport_name, "overlay", 1)
		self._options_popup_renderer_name = uid .. "_renderer"
		self._options_popup_renderer =
			ui_manager:create_renderer(self._options_popup_renderer_name, self._options_popup_world)
	end

	function View:_destroy_options_popup()
		local widgets = self._options_popup_widgets
		if widgets and self._options_popup_renderer then
			for _, widget in pairs(widgets) do
				UIWidget.destroy(self._options_popup_renderer, widget)
			end
		end
		self._options_popup_widgets = nil
		self._options_popup_open = false

		if self._options_popup_renderer then
			Managers.ui:destroy_renderer(self._options_popup_renderer_name)
			self._options_popup_renderer = nil
		end
		if self._options_popup_world then
			if self._options_popup_viewport_name then
				ScriptWorld.destroy_viewport(self._options_popup_world, self._options_popup_viewport_name)
				self._options_popup_viewport_name = nil
				self._options_popup_viewport = nil
			end
			Managers.ui:destroy_world(self._options_popup_world)
			self._options_popup_world = nil
		end
	end

	function View:_save_options_popup_seed()
		local widgets = self._options_popup_widgets
		if not widgets then
			return
		end
		local content = widgets.seed_input.content
		local raw = content.input_text or ""
		if raw == "" and content.selected_text and content.selected_text ~= "" then
			raw = content.selected_text
		end
		if raw ~= self._saved_mission_seed then
			self._saved_mission_seed = raw
			mod:set("mission_seed", raw)
		end
	end

	function View:_open_options_popup()
		if self._options_popup_open or not self._options_popup_widgets then
			return
		end
		self:_set_editing_slider(nil)
		self:_set_exclusive_focus_on_setting(nil)
		self:_finish_page_drags(self._page)
		self:_clear_nav_focus()

		local value = mod:get("mission_seed") or ""
		if type(value) ~= "string" then
			value = ""
		end
		self._saved_mission_seed = value
		self._options_popup_focus_index = 1
		local content = self._options_popup_widgets.seed_input.content
		finish_editing(content)
		set_input_value(content, value)
		self._options_popup_open = true
		self:_play_sound(UISoundEvents.default_click)
		self:_refresh_interaction()
	end

	function View:_close_options_popup()
		if not self._options_popup_open then
			return
		end
		local widgets = self._options_popup_widgets
		local content = widgets.seed_input.content
		restore_selected_text(content)
		finish_editing(content)
		self:_save_options_popup_seed()
		for _, key in ipairs(FOCUS_ITEMS) do
			local hot = widgets[key].content.hotspot
			hot.is_focused = false
			hot.is_selected = false
			hot.is_hover = false
		end
		self._options_popup_open = false
		self._eat_click = true
		self:_refresh_interaction()
	end

	function View:cb_on_open_options_popup()
		self:_open_options_popup()
	end

	function View:_handle_options_popup_back()
		if not self._options_popup_open then
			return false
		end
		local content = self._options_popup_widgets.seed_input.content
		if content.is_writing then
			restore_selected_text(content)
			finish_editing(content)
			self:_save_options_popup_seed()
			return true
		end
		self:_close_options_popup()
		return true
	end

	function View:_update_options_popup(input)
		if not self._options_popup_open or not self._options_popup_widgets then
			return false
		end

		local widgets = self._options_popup_widgets
		local content = widgets.seed_input.content
		local input_hot = content.hotspot
		local close_hot = widgets.close_button.content.hotspot
		local pointer = self:_using_pointer_navigation()

		if content.is_writing then
			if pointer and input:get("left_pressed") and not input_hot.is_hover then
				restore_selected_text(content)
				finish_editing(content)
				self:_save_options_popup_seed()
			end
		else
			TextInputUtils.clear_selection(content)
			if pointer then
				if input:get("left_pressed") and not cursor_in_band(self, input) then
					self:_close_options_popup()
					return true
				end
			else
				if input:get("navigate_up_continuous") then
					self._options_popup_focus_index = math.max(1, self._options_popup_focus_index - 1)
				elseif input:get("navigate_down_continuous") then
					self._options_popup_focus_index = math.min(#FOCUS_ITEMS, self._options_popup_focus_index + 1)
				end
			end
		end

		local input_focused = not pointer and FOCUS_ITEMS[self._options_popup_focus_index] == "seed_input"
		local close_focused = not pointer and FOCUS_ITEMS[self._options_popup_focus_index] == "close_button"
		input_hot.is_focused = input_focused
		input_hot.is_selected = input_focused or content.is_writing
		close_hot.is_focused = close_focused
		close_hot.is_selected = close_focused

		local show_desc = input_focused
			or content.is_writing
			or (pointer and (input_hot.is_hover or cursor_in_node(self, input, "options_popup_seed_row")))
		widgets.description.content.visible = show_desc

		self:_save_options_popup_seed()
		return true
	end

	function View:_draw_options_popup(dt, t, input)
		if not self._options_popup_open or not self._options_popup_widgets then
			return
		end
		local renderer = self._options_popup_renderer
		if not renderer then
			return
		end
		local widgets = self._options_popup_widgets
		local popup_input = self._input_disabled and input:null_service() or input
		UIRenderer.begin_pass(renderer, self._ui_scenegraph, popup_input, dt, self._render_settings)
		UIWidget.draw(widgets.screen_dim, renderer)
		UIWidget.draw(widgets.popup_background, renderer)
		UIWidget.draw(widgets.edge_top, renderer)
		UIWidget.draw(widgets.edge_bottom, renderer)
		UIWidget.draw(widgets.title, renderer)
		UIWidget.draw(widgets.seed_label, renderer)
		UIWidget.draw(widgets.seed_input, renderer)
		UIWidget.draw(widgets.close_button, renderer)
		if widgets.description.content.visible then
			UIWidget.draw(widgets.description, renderer)
		end
		UIRenderer.end_pass(renderer)
	end
end
