local mod = get_mod("CrosshairGenius")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local ScrollbarPassTemplates = require("scripts/ui/pass_templates/scrollbar_pass_templates")
local ScriptWorld = require("scripts/foundation/utilities/script_world")
local UIWidget = require("scripts/managers/ui/ui_widget")
local WorldRenderUtils = require("scripts/utilities/world_render")

local ModalHelpers = {}

ModalHelpers.OVERLAY_LAYER_PICKER = 120
ModalHelpers.OVERLAY_LAYER_COLOR_PICKER = 140
ModalHelpers.OVERLAY_LAYER_DROPDOWN = 160

ModalHelpers.PREVIEW_BG_COLOR = { 255, 35, 49, 61 }
ModalHelpers.PREVIEW_DAMAGED_BG_COLOR = { 255, 36, 25, 25 }
ModalHelpers.INVALID_TEXT_COLOR = { 255, 220, 82, 82 }
ModalHelpers.INVALID_TEXT_HOVER_COLOR = { 255, 255, 120, 108 }
ModalHelpers.MUTED_TEXT_COLOR = { 255, 165, 178, 168 }
ModalHelpers.GOLD_TEXT_COLOR = { 255, 232, 210, 148 }
ModalHelpers.CHECK_GLYPH = ""

local overlay_counter = 0

local function popup_blur_shading_callback(world, shading_env)
	local gamma = Application.user_setting("gamma") or 0

	ShadingEnvironment.set_scalar(
		shading_env,
		"exposure_compensation",
		ShadingEnvironment.scalar(shading_env, "exposure_compensation") + gamma
	)

	local blur_value = World.get_data(world, "fullscreen_blur") or 0

	if blur_value > 0 then
		ShadingEnvironment.set_scalar(shading_env, "fullscreen_blur_enabled", 1)
		ShadingEnvironment.set_scalar(shading_env, "fullscreen_blur_amount", math.clamp(blur_value, 0, 1))
	else
		World.set_data(world, "fullscreen_blur", nil)
		ShadingEnvironment.set_scalar(shading_env, "fullscreen_blur_enabled", 0)
	end
end

ModalHelpers.create_overlay_renderer = function (view_name, tag, layer, use_blur)
	overlay_counter = overlay_counter + 1

	local ui_manager = Managers.ui
	local uid = string.format("cg_%s_%d", tag or "overlay", overlay_counter)
	local resolved_layer = layer or ModalHelpers.OVERLAY_LAYER_PICKER
	local resolved_view_name = view_name or "CrosshairGenius"
	local blur_world
	local blur_world_name
	local blur_viewport
	local blur_viewport_name

	if use_blur then
		blur_world_name = uid .. "_blur_world"
		blur_world = ui_manager:create_world(blur_world_name, resolved_layer - 1, "ui", resolved_view_name)
		blur_viewport_name = uid .. "_blur_viewport"
		blur_viewport = ui_manager:create_viewport(
			blur_world,
			blur_viewport_name,
			"overlay",
			1,
			"content/shading_environments/ui/ui_popup_background",
			popup_blur_shading_callback
		)
		WorldRenderUtils.enable_world_fullscreen_blur(blur_world_name, blur_viewport_name, 0.75)
	end

	local world_name = uid .. "_world"
	local world = ui_manager:create_world(world_name, resolved_layer, "ui", resolved_view_name)
	local viewport_name = uid .. "_viewport"
	local viewport = ui_manager:create_viewport(world, viewport_name, "overlay", 1)
	local renderer_name = uid .. "_renderer"
	local renderer = ui_manager:create_renderer(renderer_name, world)

	return {
		blur_viewport = blur_viewport,
		blur_viewport_name = blur_viewport_name,
		blur_world = blur_world,
		blur_world_name = blur_world_name,
		renderer = renderer,
		renderer_name = renderer_name,
		viewport = viewport,
		viewport_name = viewport_name,
		world = world,
		world_name = world_name,
	}
end

ModalHelpers.destroy_overlay_renderer = function (overlay)
	if not overlay then
		return
	end

	local ui_manager = Managers.ui

	if overlay.renderer and overlay.renderer_name then
		ui_manager:destroy_renderer(overlay.renderer_name)
		overlay.renderer = nil
	end

	if overlay.world then
		if overlay.viewport_name then
			ScriptWorld.destroy_viewport(overlay.world, overlay.viewport_name)
			overlay.viewport_name = nil
			overlay.viewport = nil
		end

		ui_manager:destroy_world(overlay.world)
		overlay.world = nil
	end

	if overlay.blur_world then
		if overlay.blur_viewport_name then
			ScriptWorld.destroy_viewport(overlay.blur_world, overlay.blur_viewport_name)
			overlay.blur_viewport_name = nil
			overlay.blur_viewport = nil
		end

		ui_manager:destroy_world(overlay.blur_world)
		overlay.blur_world = nil
	end
end

ModalHelpers.create_checkerboard_passes = function (
	width,
	height,
	columns,
	rows,
	offset_x,
	offset_y,
	layer,
	horizontal_alignment,
	vertical_alignment,
	visibility_function
)
	local h_align = horizontal_alignment or "left"
	local v_align = vertical_alignment or "top"
	local ox = offset_x or 0
	local oy = offset_y or 0
	local base_z = layer or 1
	local passes = {
		{
			pass_type = "rect",
			style = {
				horizontal_alignment = h_align,
				vertical_alignment = v_align,
				color = { 255, 232, 232, 232 },
				offset = { ox, oy, base_z },
				size = { width, height },
			},
			visibility_function = visibility_function,
		},
	}
	local tile_w = width / columns
	local tile_h = height / rows
	local start_x = h_align == "right" and (ox - width) or ox
	local start_y = v_align == "center" and (oy - height * 0.5) or oy

	for row = 0, rows - 1 do
		for col = 0, columns - 1 do
			if (row + col) % 2 == 0 then
				local tile_x = h_align == "right" and (ox - (columns - 1 - col) * tile_w) or (start_x + col * tile_w)
				local tile_y = v_align == "center" and (start_y + (row + 0.5) * tile_h) or (start_y + row * tile_h)

				passes[#passes + 1] = {
					pass_type = "rect",
					style = {
						horizontal_alignment = h_align,
						vertical_alignment = v_align,
						color = { 255, 166, 166, 166 },
						offset = { tile_x, tile_y, base_z + 1 },
						size = { tile_w, tile_h },
					},
					visibility_function = visibility_function,
				}
			end
		end
	end

	return passes
end

ModalHelpers.create_backdrop = function (scenegraph_id)
	return UIWidget.create_definition({
		{
			content_id = "hotspot",
			pass_type = "hotspot",
		},
		{
			pass_type = "rect",
			style = {
				color = Color.black(165, true),
				offset = { 0, 0, 1 },
			},
		},
	}, scenegraph_id)
end

ModalHelpers.create_banner_background = function (scenegraph_id, popup_height)
	local half_h = popup_height * 0.5

	return UIWidget.create_definition({
		{
			pass_type = "rect",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				size = { 1960, popup_height + 24 },
				color = Color.black(215, true),
				offset = { 0, 0, 2 },
			},
		},
		{
			pass_type = "texture_uv",
			value = "content/ui/materials/backgrounds/terminal_basic",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				color = Color.terminal_grid_background(255, true),
				offset = { 0, 0, 3 },
				size = { 1960, popup_height + 26 },
				scale_to_material = true,
			},
		},
		{
			pass_type = "texture_uv",
			value = "content/ui/materials/backgrounds/popups/screen_takeover_01",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				color = Color.terminal_grid_background(55, true),
				offset = { 0, 0, 4 },
				size = { 1822, math.min(popup_height, 430) },
			},
		},
		{
			pass_type = "texture_uv",
			value = "content/ui/materials/dividers/horizontal_dynamic_upper",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				scale_to_material = true,
				size = { 1970, 10 },
				offset = { 0, -half_h, 6 },
				color = Color.terminal_frame(255, true),
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/dividers/skull_rendered_center_01",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				size = { 140, 18 },
				offset = { 0, -half_h, 7 },
			},
		},
		{
			pass_type = "texture_uv",
			value = "content/ui/materials/dividers/horizontal_dynamic_lower",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				scale_to_material = true,
				size = { 1970, 10 },
				offset = { 0, half_h, 6 },
				color = Color.terminal_frame(255, true),
			},
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/dividers/skull_rendered_center_02",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				size = { 306, 48 },
				offset = { 0, half_h + 10, 7 },
			},
		},
	}, scenegraph_id)
end

ModalHelpers.create_banner_button = function (scenegraph_id, label_text, gamepad_action, size)
	local template = table.clone(ButtonPassTemplates.terminal_button)

	return UIWidget.create_definition(template, scenegraph_id, {
		original_text = label_text or "",
		text = label_text or "",
		gamepad_action = gamepad_action,
	}, size)
end

ModalHelpers.create_grid_settings = function (reference_name, width, height, row_spacing, overrides)
	row_spacing = row_spacing or 4

	local settings = {
		reference_name = reference_name,
		scrollbar_pass_templates = ScrollbarPassTemplates.terminal_scrollbar,
		scrollbar_vertical_margin = -40,
		scrollbar_width = 7,
		use_terminal_background = false,
		hide_background = true,
		hide_dividers = true,
		title_height = 0,
		reset_selection_on_navigation_change = false,
		grid_spacing = { 0, row_spacing },
		grid_size = { width, height },
		mask_size = { width, height },
		edge_padding = 0,
		top_padding = row_spacing,
		bottom_chin = row_spacing,
	}

	if overrides then
		for k, v in pairs(overrides) do
			settings[k] = v
		end
	end

	return settings
end

ModalHelpers.format_source_label = mod.utils.format_source_label

ModalHelpers.format_multi_label = function (values, options, empty_text)
	if type(values) ~= "table" or #values == 0 then
		return empty_text or mod:localize("crosshair_genius_multi_any"), true
	end
	if #values == 1 then
		local id = values[1]

		if type(options) == "table" then
			for i = 1, #options do
				if options[i].id == id then
					return options[i].display_name or options[i].name or id, false
				end
			end
		end

		return tostring(id), false
	end

	return mod:localize("crosshair_genius_multi_selected_count", #values), false
end

ModalHelpers.format_summary_multi = mod.utils.format_summary_multi

ModalHelpers.set_view_can_exit = function (view, can_exit, apply_next_frame)
	if not view then
		return
	end

	if not apply_next_frame then
		view._next_frame_can_close = nil
		view._can_close_frame_counter = nil
	end

	view:set_can_exit(can_exit, apply_next_frame)
end

ModalHelpers.show_delete_confirm_popup = function (title_text, description_text, on_confirm, on_popup_id)
	local popup_id
	local context = {
		title_text_unlocalized = title_text,
		description_text_unlocalized = description_text,
		options = {
			{
				text = mod:localize("crosshair_genius_delete"),
				no_localization = true,
				close_on_pressed = true,
				callback = function ()
					if on_popup_id then
						on_popup_id(nil)
					end
					if on_confirm then
						on_confirm()
					end
				end,
			},
			{
				text = mod:localize("crosshair_genius_cancel"),
				no_localization = true,
				close_on_pressed = true,
				hotkey = "back",
				callback = function ()
					if on_popup_id then
						on_popup_id(nil)
					end
				end,
			},
		},
	}

	Managers.event:trigger("event_show_ui_popup", context, function (id)
		popup_id = id
		if on_popup_id then
			on_popup_id(id)
		end
	end)

	return popup_id
end

ModalHelpers.dismiss_popup = function (popup_id)
	if popup_id and Managers and Managers.event then
		Managers.event:trigger("event_remove_ui_popup", popup_id)
	end
end

ModalHelpers.create_view_background = function (scenegraph_id)
	return UIWidget.create_definition({
		{
			pass_type = "texture",
			value = "content/ui/materials/backgrounds/terminal_basic",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				scale_to_material = true,
				size_addition = { 40, 40 },
				offset = { 0, 0, 1 },
				color = Color.terminal_grid_background_gradient(255, true),
			},
		},
		{
			pass_type = "rect",
			style = {
				color = Color.black(255, true),
				offset = { 0, 0, 0 },
			},
		},
	}, scenegraph_id)
end

return ModalHelpers
