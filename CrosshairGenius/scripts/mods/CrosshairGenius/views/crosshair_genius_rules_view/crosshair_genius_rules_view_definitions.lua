local mod = get_mod("CrosshairGenius")
local ScrollbarPassTemplates = require("scripts/ui/pass_templates/scrollbar_pass_templates")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local create_view_background = ModalHelpers.create_view_background
local create_blueprints = mod.load_module("views/crosshair_genius_rules_view/crosshair_genius_rules_view_blueprints")
local copy_color = mod.utils.set_style_color

local WORKSPACE_WIDTH = 1800
local WORKSPACE_HEIGHT = 940
local LEFT_WIDTH = 640
local COLUMN_GAP = 10
local RIGHT_WIDTH = WORKSPACE_WIDTH - LEFT_WIDTH - COLUMN_GAP
local HEADER_HEIGHT = 48
local CONDITIONS_PANEL_HEIGHT = 530
local SECTION_GAP = 10
local ACTIONS_PANEL_HEIGHT = WORKSPACE_HEIGHT - CONDITIONS_PANEL_HEIGHT - SECTION_GAP
local LEFT_GRID_HEIGHT = WORKSPACE_HEIGHT - HEADER_HEIGHT - 8
local COND_GRID_HEIGHT = CONDITIONS_PANEL_HEIGHT - HEADER_HEIGHT - 8
local ACT_GRID_HEIGHT = ACTIONS_PANEL_HEIGHT - HEADER_HEIGHT - 8

local PANEL_COLOR = { 255, 24, 33, 29 }
local HEADER_COLOR = { 255, 39, 58, 48 }

local function utf8_len(str)
	if Utf8 and Utf8.string_length then
		return Utf8.string_length(str or "")
	end

	return #(str or "")
end

local CARD_TAG_WIDTH = math.max(
	utf8_len(mod:localize("crosshair_genius_rule_conditions_header")),
	utf8_len(mod:localize("crosshair_genius_rule_actions_header"))
) <= 3 and 44 or 86

local LAYOUT_METRICS = {
	card_height = 74,
	card_handle_width = 22,
	card_status_width = 34,
	card_tag_width = CARD_TAG_WIDTH,
	card_more_width = 36,
	card_actions_width = 40,
	drag_min_y = HEADER_HEIGHT,
	drag_max_y = WORKSPACE_HEIGHT - 4,
	row_y = 6,
	ctrl_height = 36,
	grid_inner_inset = 14,
}

local function create_panel(scenegraph_id)
	return UIWidget.create_definition({
		{
			pass_type = "rect",
			style = {
				color = PANEL_COLOR,
			},
		},
		{
			pass_type = "texture",
			style_id = "frame",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				color = Color.terminal_frame(145, true),
				default_color = Color.terminal_frame(145, true),
				focused_color = Color.terminal_frame_selected(255, true),
				offset = { 0, 0, 2 },
			},
			change_function = function (content, style)
				local target = content.nav_focused and style.focused_color or style.default_color

				copy_color(style.color, target)
			end,
		},
	}, scenegraph_id)
end

local function create_header(scenegraph_id, text, hint_text)
	local text_style = table.clone(UIFontSettings.header_4)

	text_style.text_color = Color.terminal_text_header(255, true)
	text_style.text_vertical_alignment = "center"
	text_style.offset = { 16, 0, 3 }

	local passes = {
		{
			pass_type = "rect",
			style = {
				color = HEADER_COLOR,
			},
		},
		{
			pass_type = "text",
			value = text,
			value_id = "title",
			style = text_style,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/dividers/divider_line_01",
			style = {
				vertical_alignment = "bottom",
				color = Color.terminal_frame(165, true),
				size = { [2] = 2 },
				offset = { 0, 0, 2 },
			},
		},
	}

	if hint_text then
		local hint_style = table.clone(UIFontSettings.body_small)

		hint_style.font_size = 16
		hint_style.horizontal_alignment = "right"
		hint_style.vertical_alignment = "center"
		hint_style.text_horizontal_alignment = "right"
		hint_style.text_vertical_alignment = "center"
		hint_style.offset = { -58, 0, 3 }
		hint_style.size = { RIGHT_WIDTH - 260, HEADER_HEIGHT }
		hint_style.text_color = table.clone(ModalHelpers.MUTED_TEXT_COLOR)

		passes[#passes + 1] = {
			pass_type = "text",
			value = hint_text,
			style = hint_style,
		}
	end

	return UIWidget.create_definition(passes, scenegraph_id)
end

-- Gui.triangle expects vertices immediately after the GUI, without the grid render-pass arguments.
local function draw_funnel_triangle(_pass, renderer, style, _content, position, size)
	UIRenderer.draw_triangle({
		gui = renderer.gui,
		scale = renderer.scale,
		render_settings = renderer.render_settings,
	}, position, size, style)
end

local function create_header_button(scenegraph_id, filter)
	local plus_color = Color.terminal_text_header(255, true)
	local cursor_only = function ()
		return Managers.ui:using_cursor_navigation()
	end

	local passes = {
		{
			content_id = "hotspot",
			pass_type = "hotspot",
			content = {
				use_is_focused = false,
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
			visibility_function = cursor_only,
		},
		{
			pass_type = "rect",
			style = {
				color = { 255, 62, 86, 68 },
				default_color = { 255, 62, 86, 68 },
				hover_color = { 255, 84, 114, 90 },
				disabled_color = { 120, 34, 44, 38 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = hotspot.disabled and style.disabled_color or cursor_only() and hotspot.is_hover and style.hover_color or style.default_color

				copy_color(style.color, target)
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				color = Color.terminal_frame(180, true),
				default_color = Color.terminal_frame(180, true),
				selected_color = Color.terminal_frame_selected(255, true),
				offset = { 0, 0, 2 },
			},
			change_function = function (content, style)
				local hotspot = content.hotspot
				local target = (not hotspot.disabled and cursor_only() and hotspot.is_hover) and style.selected_color or style.default_color

				copy_color(style.color, target)
			end,
		},
	}

	local function shape(pass_type, size, offset, corners)
		passes[#passes + 1] = {
			pass_type = corners and "logic" or pass_type,
			value = corners and draw_funnel_triangle or nil,
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "top",
				size = size,
				offset = offset,
				triangle_corners = corners,
				color = table.clone(plus_color),
			},
		}
	end

	if filter then
		shape("triangle", nil, { 0, 0, 4 }, { { 8, 8 }, { 17, 21 }, { 26, 8 } })
		shape("triangle", nil, { 0, 0, 4 }, { { 15, 23.5 }, { 15, 28.5 }, { 19, 26 } })
		shape("rect", { 4, 13 }, { 15, 13, 4 })
		passes[#passes + 1] = {
			pass_type = "circle",
			style = {
				size = { 7, 7 },
				offset = { 26, 1, 5 },
				color = { 255, 247, 69, 59 },
			},
			visibility_function = function (content)
				return content.active
			end,
		}
	else
		shape("rect", { 16, 2 }, { 9, 16, 4 })
		shape("rect", { 2, 16 }, { 16, 9, 4 })
	end

	return UIWidget.create_definition(passes, scenegraph_id)
end

local scenegraph_definition = {
	rules_screen = {
		scale = "fit",
		size = { 1920, 1080 },
		position = { 0, 0, 80 },
	},
	rules_workspace = {
		parent = "rules_screen",
		vertical_alignment = "top",
		horizontal_alignment = "center",
		size = { WORKSPACE_WIDTH, WORKSPACE_HEIGHT },
		position = { 0, 50, 2 },
	},
	left_panel = {
		parent = "rules_workspace",
		size = { LEFT_WIDTH, WORKSPACE_HEIGHT },
		position = { 0, 0, 1 },
	},
	left_header = {
		parent = "left_panel",
		size = { LEFT_WIDTH, HEADER_HEIGHT },
		position = { 0, 0, 2 },
	},
	filter_button = {
		parent = "left_header",
		size = { 34, 34 },
		position = { LEFT_WIDTH - 86, 7, 4 },
	},
	add_rule_button = {
		parent = "left_header",
		size = { 34, 34 },
		position = { LEFT_WIDTH - 44, 7, 4 },
	},
	rule_list_grid_pivot = {
		parent = "left_panel",
		size = { LEFT_WIDTH, LEFT_GRID_HEIGHT },
		position = { 6, HEADER_HEIGHT - 8, 3 },
	},
	drag_indicator = {
		parent = "left_panel",
		size = { LEFT_WIDTH - 24, 3 },
		position = { 12, HEADER_HEIGHT + 6, 40 },
	},
	conditions_panel = {
		parent = "rules_workspace",
		size = { RIGHT_WIDTH, CONDITIONS_PANEL_HEIGHT },
		position = { LEFT_WIDTH + COLUMN_GAP, 0, 1 },
	},
	conditions_header = {
		parent = "conditions_panel",
		size = { RIGHT_WIDTH, HEADER_HEIGHT },
		position = { 0, 0, 2 },
	},
	add_condition_button = {
		parent = "conditions_header",
		size = { 34, 34 },
		position = { RIGHT_WIDTH - 44, 7, 4 },
	},
	conditions_grid_pivot = {
		parent = "conditions_panel",
		size = { RIGHT_WIDTH, COND_GRID_HEIGHT },
		position = { 6, HEADER_HEIGHT - 8, 3 },
	},
	actions_panel = {
		parent = "rules_workspace",
		size = { RIGHT_WIDTH, ACTIONS_PANEL_HEIGHT },
		position = {
			LEFT_WIDTH + COLUMN_GAP,
			CONDITIONS_PANEL_HEIGHT + SECTION_GAP,
			1,
		},
	},
	actions_header = {
		parent = "actions_panel",
		size = { RIGHT_WIDTH, HEADER_HEIGHT },
		position = { 0, 0, 2 },
	},
	add_action_button = {
		parent = "actions_header",
		size = { 34, 34 },
		position = { RIGHT_WIDTH - 44, 7, 4 },
	},
	actions_grid_pivot = {
		parent = "actions_panel",
		size = { RIGHT_WIDTH, ACT_GRID_HEIGHT },
		position = { 6, HEADER_HEIGHT - 8, 3 },
	},
}

local function make_grid_settings(width, height, spacing)
	return {
		scrollbar_pass_templates = ScrollbarPassTemplates.terminal_scrollbar,
		scrollbar_vertical_margin = -40,
		scrollbar_width = 7,
		use_terminal_background = false,
		hide_background = true,
		hide_dividers = true,
		title_height = 0,
		grid_spacing = { 0, spacing or 6 },
		grid_size = { width, height },
		mask_size = { width, height },
		edge_padding = 0,
		top_padding = 6,
		bottom_chin = 6,
	}
end

local blueprints = create_blueprints({
	left_width = LEFT_WIDTH,
	right_width = RIGHT_WIDTH,
	card_tag_width = CARD_TAG_WIDTH,
})

local widget_definitions = {
	background = create_view_background("rules_screen"),
	left_panel = create_panel("left_panel"),
	left_header = create_header("left_header", mod:localize("crosshair_genius_crosshair_rules")),
	filter_button = create_header_button("filter_button", true),
	add_rule_button = create_header_button("add_rule_button"),
	drag_indicator = UIWidget.create_definition({
		{
			pass_type = "rect",
			style = {
				color = { 255, 240, 206, 122 },
			},
			visibility_function = function (content)
				return content.visible == true
			end,
		},
	}, "drag_indicator", {
		visible = false,
	}),
	conditions_panel = create_panel("conditions_panel"),
	conditions_header = create_header(
		"conditions_header",
		mod:localize("crosshair_genius_rule_conditions_header"),
		mod:localize("crosshair_genius_rule_conditions_all_match")
	),
	add_condition_button = create_header_button("add_condition_button"),
	actions_panel = create_panel("actions_panel"),
	actions_header = create_header("actions_header", mod:localize("crosshair_genius_rule_actions_header")),
	add_action_button = create_header_button("add_action_button"),
}

local legend_inputs = {
	{
		input_action = "navigate_secondary_left_pressed",
		on_pressed_callback = "_open_filter",
		display_name = "loc_cg_legend_filter",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused()
				and not parent:has_active_overlay() and not parent._pending_restore_input
		end,
	},
	{
		input_action = "back",
		on_pressed_callback = "_on_back_pressed",
		display_name = "loc_class_selection_button_back",
		alignment = "left_alignment",
		visibility_function = function (parent)
			return parent._filter_menu ~= nil or not parent:has_active_overlay()
		end,
	},
	{
		input_action = "hotkey_item_sort",
		on_pressed_callback = "_on_toggle_builtin_pressed",
		display_name = "loc_cg_legend_show_builtin_rules",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._show_builtin_rules and not parent:has_active_overlay() and not parent:is_editing_text()
		end,
	},
	{
		input_action = "hotkey_item_sort",
		on_pressed_callback = "_on_toggle_builtin_pressed",
		display_name = "loc_cg_legend_hide_builtin_rules",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent._show_builtin_rules and not parent:has_active_overlay() and not parent:is_editing_text()
		end,
	},
	{
		input_action = "hotkey_item_discard_pressed",
		on_pressed_callback = "_on_delete_selected_rule",
		display_name = "loc_cg_legend_delete_rule",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused() and parent:can_delete_selected_rule()
		end,
	},
	{
		input_action = "navigate_primary_right_pressed",
		on_pressed_callback = "_on_move_selected_down",
		display_name = "loc_cg_legend_move_down",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused() and parent:can_move_selected_rule(1)
		end,
	},
	{
		input_action = "navigate_primary_left_pressed",
		on_pressed_callback = "_on_move_selected_up",
		display_name = "loc_cg_legend_move_up",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused() and parent:can_move_selected_rule(-1)
		end,
	},
	{
		input_action = "hotkey_menu_special_1",
		on_pressed_callback = "_on_toggle_selected_rule",
		display_name = "loc_cg_legend_disable_rule",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused() and parent:can_toggle_selected_rule(true)
		end,
	},
	{
		input_action = "hotkey_menu_special_1",
		on_pressed_callback = "_on_toggle_selected_rule",
		display_name = "loc_cg_legend_enable_rule",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused() and parent:can_toggle_selected_rule(false)
		end,
	},
	{
		input_action = "hotkey_menu_special_2",
		on_pressed_callback = "_on_create_rule_pressed",
		display_name = "loc_cg_legend_new_rule",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and parent:is_left_region_focused() and parent:can_create_rule()
		end,
	},
	{
		input_action = "hotkey_item_discard_pressed",
		on_pressed_callback = "_on_legend_delete_condition",
		display_name = "loc_cg_legend_delete_condition",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_delete_condition()
		end,
	},
	{
		input_action = "hotkey_menu_special_2",
		on_pressed_callback = "_on_add_condition_pressed",
		display_name = "loc_cg_legend_add_condition",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_add_condition()
		end,
	},
	{
		input_action = "hotkey_item_discard_pressed",
		on_pressed_callback = "_on_legend_delete_action",
		display_name = "loc_cg_legend_delete_action",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_delete_action()
		end,
	},
	{
		input_action = "hotkey_menu_special_2",
		on_pressed_callback = "_on_add_action_pressed",
		display_name = "loc_cg_legend_add_action",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_add_action()
		end,
	},
}

return {
	actions_blueprints = blueprints.actions,
	actions_grid_settings = make_grid_settings(RIGHT_WIDTH, ACT_GRID_HEIGHT, 6),
	conditions_blueprints = blueprints.conditions,
	conditions_grid_settings = make_grid_settings(RIGHT_WIDTH, COND_GRID_HEIGHT, 6),
	layout = LAYOUT_METRICS,
	legend_inputs = legend_inputs,
	left_width = LEFT_WIDTH,
	right_width = RIGHT_WIDTH,
	rule_list_blueprints = blueprints.rule_list,
	rule_list_grid_settings = make_grid_settings(LEFT_WIDTH, LEFT_GRID_HEIGHT, 6),
	scenegraph_definition = scenegraph_definition,
	widget_definitions = widget_definitions,
}
