local mod = get_mod("CrosshairGenius")
local ScrollbarPassTemplates = require("scripts/ui/pass_templates/scrollbar_pass_templates")
local TextInputUtils = mod.load_module("views/elements/text_input_utils")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local create_view_background = ModalHelpers.create_view_background
local create_blueprints = mod.load_module("views/crosshair_genius_editor_view/crosshair_genius_editor_view_blueprints")

local WORKSPACE_WIDTH = 1800
local WORKSPACE_HEIGHT = 940
local NAME_ROW_HEIGHT = 48
local COLUMN_TOP = 56
local COLUMN_HEIGHT = WORKSPACE_HEIGHT - COLUMN_TOP
local SIDE_COLUMN_WIDTH = 610
local CENTER_COLUMN_WIDTH = 560
local COLUMN_GAP = 10
local PANEL_HEADER_HEIGHT = 48
local PREVIEW_HEIGHT = 320
local COMPONENT_GRID_WIDTH = SIDE_COLUMN_WIDTH
local COMPONENT_GRID_HEIGHT = COLUMN_HEIGHT - PANEL_HEADER_HEIGHT
local PROPERTY_GRID_WIDTH = SIDE_COLUMN_WIDTH
local PROPERTY_GRID_HEIGHT = COLUMN_HEIGHT - PANEL_HEADER_HEIGHT
local STATE_GRID_WIDTH = CENTER_COLUMN_WIDTH
local STATE_GRID_HEIGHT = COLUMN_HEIGHT - PREVIEW_HEIGHT - COLUMN_GAP - PANEL_HEADER_HEIGHT
local STATE_VALUE_WIDTH = 210
local PROPERTY_RIGHT_MARGIN = 16
local PROPERTY_CONTENT_WIDTH = PROPERTY_GRID_WIDTH - PROPERTY_RIGHT_MARGIN
local PROPERTY_VALUE_WIDTH = 230
local GRID_ROW_HEIGHT = 44
local GRID_ROW_SPACING = 4
local PREVIEW_BACKGROUND_BUTTON_SIZE = 28
local PREVIEW_BACKGROUND_BUTTON_GAP = 6
local PREVIEW_GRID_SIZE = 10
local DEFAULT_PREVIEW_BACKGROUND_INDEX = 8
local GRID_NATIVE_SCROLLBAR_INSET = 40
local NAME_LABEL_HORIZONTAL_PADDING = 14
local NAME_INPUT_RIGHT_MARGIN = 4

local PANEL_COLOR = {
	255,
	24,
	33,
	29,
}
local HEADER_COLOR = {
	255,
	39,
	58,
	48,
}
local NAME_ROW_COLOR = {
	255,
	48,
	70,
	57,
}
local preview_background_colors = {
	{
		255,
		42,
		45,
		47,
	},
	{
		255,
		153,
		158,
		160,
	},
	{
		255,
		135,
		75,
		76,
	},
	{
		255,
		143,
		100,
		70,
	},
	{
		255,
		137,
		126,
		76,
	},
	{
		255,
		85,
		126,
		96,
	},
	{
		255,
		76,
		125,
		128,
	},
	{
		255,
		75,
		105,
		140,
	},
	{
		255,
		112,
		87,
		134,
	},
}
local preview_grid_on_dark_color = {
	12,
	255,
	255,
	255,
}
local preview_grid_on_light_color = {
	12,
	0,
	0,
	0,
}
local preview_grid_style_ids = {}

local header_text_style = table.clone(UIFontSettings.header_4)

header_text_style.text_color = Color.terminal_text_header(255, true)
header_text_style.text_vertical_alignment = "center"
header_text_style.offset = {
	16,
	0,
	3,
}

local name_label_style = table.clone(UIFontSettings.header_4)

name_label_style.text_color = Color.terminal_text_header(255, true)
name_label_style.text_vertical_alignment = "center"
name_label_style.offset = {
	NAME_LABEL_HORIZONTAL_PADDING,
	0,
	3,
}

local function create_panel_definition(scenegraph_id, color)
	return UIWidget.create_definition({
		{
			pass_type = "rect",
			style_id = "background",
			style = {
				color = color,
			},
		},
	}, scenegraph_id)
end

local function create_header_definition(scenegraph_id, text, dynamic)
	return UIWidget.create_definition({
		{
			pass_type = "rect",
			style = {
				color = HEADER_COLOR,
			},
		},
		{
			pass_type = "text",
			value = text,
			value_id = dynamic and "title" or nil,
			style = table.clone(header_text_style),
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/dividers/divider_line_01",
			style = {
				vertical_alignment = "bottom",
				color = Color.terminal_frame(150, true),
				size = {
					[2] = 2,
				},
				offset = {
					0,
					0,
					2,
				},
			},
		},
	}, scenegraph_id)
end

local function create_preview_definition(scenegraph_id, color)
	local passes = {
		{
			pass_type = "rect",
			style_id = "background",
			style = {
				color = color,
			},
		},
	}
	local vertical_line_count = math.floor((CENTER_COLUMN_WIDTH * 0.5 - 1) / PREVIEW_GRID_SIZE)
	local horizontal_line_count = math.floor((PREVIEW_HEIGHT * 0.5 - 1) / PREVIEW_GRID_SIZE)
	local style_index = 0

	for line = -vertical_line_count, vertical_line_count do
		style_index = style_index + 1

		local style_id = "grid_line_" .. style_index

		preview_grid_style_ids[#preview_grid_style_ids + 1] = style_id
		passes[#passes + 1] = {
			pass_type = "rect",
			style_id = style_id,
			style = {
				size = {
					1,
					PREVIEW_HEIGHT,
				},
				offset = {
					CENTER_COLUMN_WIDTH * 0.5 + line * PREVIEW_GRID_SIZE,
					0,
					1,
				},
				color = table.clone(preview_grid_on_dark_color),
			},
		}
	end

	for line = -horizontal_line_count, horizontal_line_count do
		style_index = style_index + 1

		local style_id = "grid_line_" .. style_index

		preview_grid_style_ids[#preview_grid_style_ids + 1] = style_id
		passes[#passes + 1] = {
			pass_type = "rect",
			style_id = style_id,
			style = {
				size = {
					CENTER_COLUMN_WIDTH,
					1,
				},
				offset = {
					0,
					PREVIEW_HEIGHT * 0.5 + line * PREVIEW_GRID_SIZE,
					1,
				},
				color = table.clone(preview_grid_on_dark_color),
			},
		}
	end

	return UIWidget.create_definition(passes, scenegraph_id)
end

local function create_preview_background_button(scenegraph_id, color)
	return UIWidget.create_definition({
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
			pass_type = "rect",
			style = {
				color = Color.black(255, true),
			},
		},
		{
			pass_type = "rect",
			style = {
				size_addition = {
					-4,
					-4,
				},
				offset = {
					2,
					2,
					2,
				},
				color = Color.white(255, true),
			},
		},
		{
			pass_type = "rect",
			style_id = "color",
			style = {
				size_addition = {
					-8,
					-8,
				},
				offset = {
					4,
					4,
					3,
				},
				color = color,
			},
		},
	}, scenegraph_id)
end

local scenegraph_definition = {
	crosshair_genius_editor_screen = {
		scale = "fit",
		size = {
			1920,
			1080,
		},
		position = {
			0,
			0,
			80,
		},
	},
	crosshair_genius_editor_workspace = {
		parent = "crosshair_genius_editor_screen",
		vertical_alignment = "top",
		horizontal_alignment = "center",
		size = {
			WORKSPACE_WIDTH,
			WORKSPACE_HEIGHT,
		},
		position = {
			0,
			50,
			2,
		},
	},
	crosshair_genius_editor_name_row = {
		parent = "crosshair_genius_editor_workspace",
		size = {
			WORKSPACE_WIDTH,
			NAME_ROW_HEIGHT,
		},
		position = {
			0,
			0,
			1,
		},
	},
	crosshair_genius_editor_name_label = {
		parent = "crosshair_genius_editor_name_row",
		size = {
			0,
			NAME_ROW_HEIGHT,
		},
		position = {
			0,
			0,
			3,
		},
	},
	crosshair_genius_editor_name_input = {
		parent = "crosshair_genius_editor_name_row",
		size = {
			WORKSPACE_WIDTH - NAME_INPUT_RIGHT_MARGIN,
			40,
		},
		position = {
			0,
			4,
			3,
		},
	},
	crosshair_genius_editor_left_panel = {
		parent = "crosshair_genius_editor_workspace",
		size = {
			SIDE_COLUMN_WIDTH,
			COLUMN_HEIGHT,
		},
		position = {
			0,
			COLUMN_TOP,
			1,
		},
	},
	crosshair_genius_editor_left_header = {
		parent = "crosshair_genius_editor_left_panel",
		size = {
			SIDE_COLUMN_WIDTH,
			PANEL_HEADER_HEIGHT,
		},
		position = {
			0,
			0,
			2,
		},
	},
	crosshair_genius_editor_component_grid_pivot = {
		parent = "crosshair_genius_editor_left_panel",
		size = {
			COMPONENT_GRID_WIDTH,
			COMPONENT_GRID_HEIGHT,
		},
		position = {
			0,
			PANEL_HEADER_HEIGHT - 13,
			3,
		},
	},
	crosshair_genius_editor_center_panel = {
		parent = "crosshair_genius_editor_workspace",
		size = {
			CENTER_COLUMN_WIDTH,
			COLUMN_HEIGHT,
		},
		position = {
			SIDE_COLUMN_WIDTH + COLUMN_GAP,
			COLUMN_TOP,
			1,
		},
	},
	crosshair_genius_editor_preview = {
		parent = "crosshair_genius_editor_center_panel",
		size = {
			CENTER_COLUMN_WIDTH,
			PREVIEW_HEIGHT,
		},
		position = {
			0,
			0,
			1,
		},
	},
	crosshair_genius_editor_preview_pivot = {
		parent = "crosshair_genius_editor_preview",
		horizontal_alignment = "center",
		vertical_alignment = "center",
		size = {
			0,
			0,
		},
		position = {
			0,
			0,
			4,
		},
	},
	crosshair_genius_editor_state_panel = {
		parent = "crosshair_genius_editor_center_panel",
		size = {
			CENTER_COLUMN_WIDTH,
			COLUMN_HEIGHT - PREVIEW_HEIGHT - COLUMN_GAP,
		},
		position = {
			0,
			PREVIEW_HEIGHT + COLUMN_GAP,
			1,
		},
	},
	crosshair_genius_editor_state_header = {
		parent = "crosshair_genius_editor_state_panel",
		size = {
			CENTER_COLUMN_WIDTH,
			PANEL_HEADER_HEIGHT,
		},
		position = {
			0,
			0,
			2,
		},
	},
	crosshair_genius_editor_state_grid_pivot = {
		parent = "crosshair_genius_editor_state_panel",
		size = {
			STATE_GRID_WIDTH,
			STATE_GRID_HEIGHT,
		},
		position = {
			0,
			PANEL_HEADER_HEIGHT - 13,
			3,
		},
	},
	crosshair_genius_editor_right_panel = {
		parent = "crosshair_genius_editor_workspace",
		size = {
			SIDE_COLUMN_WIDTH,
			COLUMN_HEIGHT,
		},
		position = {
			SIDE_COLUMN_WIDTH + CENTER_COLUMN_WIDTH + COLUMN_GAP * 2,
			COLUMN_TOP,
			1,
		},
	},
	crosshair_genius_editor_right_header = {
		parent = "crosshair_genius_editor_right_panel",
		size = {
			SIDE_COLUMN_WIDTH,
			PANEL_HEADER_HEIGHT,
		},
		position = {
			0,
			0,
			2,
		},
	},
	crosshair_genius_editor_property_grid_pivot = {
		parent = "crosshair_genius_editor_right_panel",
		size = {
			PROPERTY_GRID_WIDTH,
			PROPERTY_GRID_HEIGHT,
		},
		position = {
			0,
			PANEL_HEADER_HEIGHT - 13,
			3,
		},
	},
}

for i = 1, #preview_background_colors do
	local scenegraph_id = "crosshair_genius_editor_preview_background_" .. i

	scenegraph_definition[scenegraph_id] = {
		parent = "crosshair_genius_editor_preview",
		horizontal_alignment = "right",
		size = {
			PREVIEW_BACKGROUND_BUTTON_SIZE,
			PREVIEW_BACKGROUND_BUTTON_SIZE,
		},
		position = {
			-8 - (i - 1) * (PREVIEW_BACKGROUND_BUTTON_SIZE + PREVIEW_BACKGROUND_BUTTON_GAP),
			8,
			8,
		},
	}
end

local component_grid_settings = {
	scrollbar_pass_templates = ScrollbarPassTemplates.terminal_scrollbar,
	scrollbar_vertical_margin = -GRID_NATIVE_SCROLLBAR_INSET,
	scrollbar_width = 7,
	use_terminal_background = false,
	hide_background = true,
	hide_dividers = true,
	title_height = 0,
	grid_spacing = {
		0,
		GRID_ROW_SPACING,
	},
	grid_size = {
		COMPONENT_GRID_WIDTH,
		COMPONENT_GRID_HEIGHT,
	},
	mask_size = {
		COMPONENT_GRID_WIDTH,
		COMPONENT_GRID_HEIGHT,
	},
	edge_padding = 0,
	top_padding = GRID_ROW_SPACING,
	bottom_chin = GRID_ROW_SPACING,
}
local property_grid_settings = {
	scrollbar_pass_templates = ScrollbarPassTemplates.terminal_scrollbar,
	scrollbar_vertical_margin = -GRID_NATIVE_SCROLLBAR_INSET,
	scrollbar_width = 7,
	use_terminal_background = false,
	hide_background = true,
	hide_dividers = true,
	title_height = 0,
	grid_spacing = {
		0,
		GRID_ROW_SPACING,
	},
	grid_size = {
		PROPERTY_GRID_WIDTH,
		PROPERTY_GRID_HEIGHT,
	},
	mask_size = {
		PROPERTY_GRID_WIDTH,
		PROPERTY_GRID_HEIGHT,
	},
	edge_padding = 0,
	top_padding = GRID_ROW_SPACING,
	bottom_chin = GRID_ROW_SPACING,
}
local state_grid_settings = {
	scrollbar_pass_templates = ScrollbarPassTemplates.terminal_scrollbar,
	scrollbar_vertical_margin = -GRID_NATIVE_SCROLLBAR_INSET,
	scrollbar_width = 7,
	use_terminal_background = false,
	hide_background = true,
	hide_dividers = true,
	title_height = 0,
	grid_spacing = {
		0,
		GRID_ROW_SPACING,
	},
	grid_size = {
		STATE_GRID_WIDTH,
		STATE_GRID_HEIGHT,
	},
	mask_size = {
		STATE_GRID_WIDTH,
		STATE_GRID_HEIGHT,
	},
	edge_padding = 0,
	top_padding = GRID_ROW_SPACING,
	bottom_chin = GRID_ROW_SPACING,
}
local blueprints = create_blueprints({
	component_width = COMPONENT_GRID_WIDTH,
	component_row_height = GRID_ROW_HEIGHT,
	property_width = PROPERTY_GRID_WIDTH,
	property_content_width = PROPERTY_CONTENT_WIDTH,
	property_right_margin = PROPERTY_RIGHT_MARGIN,
	property_value_width = PROPERTY_VALUE_WIDTH,
	property_row_height = GRID_ROW_HEIGHT,
	state_width = STATE_GRID_WIDTH,
	state_right_margin = PROPERTY_RIGHT_MARGIN,
	state_value_width = STATE_VALUE_WIDTH,
	state_row_height = GRID_ROW_HEIGHT,
})

local widget_definitions = {
	crosshair_genius_editor_background = create_view_background("crosshair_genius_editor_screen"),
	crosshair_genius_editor_name_row = create_panel_definition("crosshair_genius_editor_name_row", NAME_ROW_COLOR),
	crosshair_genius_editor_name_label = UIWidget.create_definition({
		{
			pass_type = "text",
			value = mod:localize("crosshair_genius_crosshair_name"),
			value_id = "text",
			style_id = "text",
			style = name_label_style,
		},
	}, "crosshair_genius_editor_name_label"),
	crosshair_genius_editor_name_input = UIWidget.create_definition(
		TextInputUtils.clone_terminal_input_field(),
		"crosshair_genius_editor_name_input",
		{
			input_text = "",
			placeholder_text = mod:localize("crosshair_genius_crosshair_name_placeholder"),
			virtual_keyboard_title = mod:localize("crosshair_genius_crosshair_name"),
		}
	),
	crosshair_genius_editor_left_panel = create_panel_definition("crosshair_genius_editor_left_panel", PANEL_COLOR),
	crosshair_genius_editor_left_header = create_header_definition(
		"crosshair_genius_editor_left_header",
		mod:localize("crosshair_genius_components")
	),
	crosshair_genius_editor_preview = create_preview_definition(
		"crosshair_genius_editor_preview",
		preview_background_colors[DEFAULT_PREVIEW_BACKGROUND_INDEX]
	),
	crosshair_genius_editor_state_panel = create_panel_definition("crosshair_genius_editor_state_panel", PANEL_COLOR),
	crosshair_genius_editor_state_header = create_header_definition(
		"crosshair_genius_editor_state_header",
		mod:localize("crosshair_genius_state")
	),
	crosshair_genius_editor_right_panel = create_panel_definition("crosshair_genius_editor_right_panel", PANEL_COLOR),
	crosshair_genius_editor_right_header = create_header_definition(
		"crosshair_genius_editor_right_header",
		mod:localize("crosshair_genius_properties"),
		true
	),
}

for i = 1, #preview_background_colors do
	local widget_name = "crosshair_genius_editor_preview_background_" .. i

	widget_definitions[widget_name] = create_preview_background_button(widget_name, preview_background_colors[i])
end

local legend_inputs = {
	{
		input_action = "back",
		on_pressed_callback = "_on_back_pressed",
		display_name = "loc_class_selection_button_back",
		alignment = "left_alignment",
		visibility_function = function (parent)
			return not parent:has_active_overlay()
		end,
	},
	{
		input_action = "hotkey_menu_special_1",
		on_pressed_callback = "_on_legend_cycle_preview_bg",
		display_name = "loc_cg_legend_cycle_preview_bg",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_cycle_preview_bg()
		end,
	},
	{
		input_action = "hotkey_item_discard_pressed",
		on_pressed_callback = "_on_legend_delete_component",
		display_name = "loc_cg_legend_delete_component",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_delete_component()
		end,
	},
	{
		input_action = "hotkey_menu_special_2",
		on_pressed_callback = "_on_legend_add_component",
		display_name = "loc_cg_legend_add_component",
		alignment = "right_alignment",
		visibility_function = function (parent)
			return parent:can_legend_add_component()
		end,
	},
}

return {
	component_blueprints = blueprints.component,
	component_grid_settings = component_grid_settings,
	default_preview_background_index = DEFAULT_PREVIEW_BACKGROUND_INDEX,
	legend_inputs = legend_inputs,
	name_layout = {
		horizontal_padding = NAME_LABEL_HORIZONTAL_PADDING,
		input_right_margin = NAME_INPUT_RIGHT_MARGIN,
		workspace_width = WORKSPACE_WIDTH,
	},
	preview_background_colors = preview_background_colors,
	preview_grid_on_dark_color = preview_grid_on_dark_color,
	preview_grid_on_light_color = preview_grid_on_light_color,
	preview_grid_style_ids = preview_grid_style_ids,
	property_blueprints = blueprints.property,
	property_grid_settings = property_grid_settings,
	scenegraph_definition = scenegraph_definition,
	state_blueprints = blueprints.state,
	state_grid_settings = state_grid_settings,
	widget_definitions = widget_definitions,
}
