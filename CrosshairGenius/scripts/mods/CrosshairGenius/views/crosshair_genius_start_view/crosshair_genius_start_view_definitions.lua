local mod = get_mod("CrosshairGenius")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local TextInputUtils = mod.load_module("views/elements/text_input_utils")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ModalHelpers = mod.load_module("views/elements/modal_helpers")
local create_view_background = ModalHelpers.create_view_background

local BUTTON_WIDTH = 210
local BUTTON_HEIGHT = 200
local BUTTON_SPACING = 30
local BUTTON_ROW_WIDTH = BUTTON_WIDTH * 4 + BUTTON_SPACING * 3
local ICON_LAYER = 6
local DIALOG_WIDTH = 660
local DIALOG_HEIGHT = 300
local button_size = {
	BUTTON_WIDTH,
	BUTTON_HEIGHT,
}

local icon_default_color = Color.terminal_text_header(255, true)
local icon_selected_color = Color.terminal_text_header_selected(255, true)
local icon_disabled_color = Color.ui_grey_medium(255, true)
local button_label_style = table.clone(UIFontSettings.button_primary)

button_label_style.horizontal_alignment = "center"
button_label_style.vertical_alignment = "bottom"
button_label_style.text_horizontal_alignment = "center"
button_label_style.text_vertical_alignment = "center"
button_label_style.size = {
	BUTTON_WIDTH - 24,
	48,
}
button_label_style.offset = {
	0,
	-12,
	ICON_LAYER,
}
button_label_style.text_color = table.clone(icon_default_color)
button_label_style.default_color = icon_default_color
button_label_style.hover_color = icon_selected_color
button_label_style.selected_color = icon_selected_color
button_label_style.disabled_color = icon_disabled_color

local function icon_shape(style_id, definition)
	local offset = definition.offset or {
		definition[3],
		definition[4],
	}
	local style = {
		horizontal_alignment = "center",
		vertical_alignment = "center",
		offset = {
			offset[1],
			offset[2],
			ICON_LAYER,
		},
		color = table.clone(icon_default_color),
		default_color = icon_default_color,
		hover_color = icon_selected_color,
		selected_color = icon_selected_color,
		disabled_color = icon_disabled_color,
	}
	local size = definition.size or definition[1] and {
		definition[1],
		definition[2],
	}

	if size then
		style.size = size
	end

	if definition.triangle_corners then
		local center_x = BUTTON_WIDTH * 0.5 + offset[1]
		local center_y = BUTTON_HEIGHT * 0.5 + offset[2]
		local triangle_corners = {}

		style.horizontal_alignment = "left"
		style.vertical_alignment = "top"
		style.offset = {
			0,
			0,
			ICON_LAYER,
		}

		for i = 1, #definition.triangle_corners do
			local corner = definition.triangle_corners[i]

			triangle_corners[i] = {
				center_x + corner[1],
				center_y + corner[2],
			}
		end

		style.triangle_corners = triangle_corners
	end

	return {
		pass_type = definition.pass_type or "rect",
		style_id = style_id,
		style = style,
		change_function = ButtonPassTemplates.terminal_button_change_function,
	}
end

local icon_shapes = {
	create_crosshair = {
		{
			58,
			10,
			0,
			-30,
		},
		{
			10,
			58,
			0,
			-30,
		},
	},
	manage_crosshairs = {
		{
			30,
			8,
			-19,
			-52,
		},
		{
			68,
			40,
			0,
			-24,
		},
	},
	component_library = {
		{
			size = {
				20,
				20,
			},
			offset = {
				-18,
				-17,
			},
		},
		{
			pass_type = "circle",
			size = {
				22,
				22,
			},
			offset = {
				18,
				-17,
			},
		},
		{
			pass_type = "triangle",
			offset = {
				0,
				-48,
			},
			triangle_corners = {
				{
					0,
					-14,
				},
				{
					-11,
					7,
				},
				{
					11,
					7,
				},
			},
		},
	},
	crosshair_rules = {
		{
			8,
			8,
			-32,
			-47,
		},
		{
			52,
			7,
			7,
			-47,
		},
		{
			8,
			8,
			-32,
			-29,
		},
		{
			60,
			7,
			11,
			-29,
		},
		{
			8,
			8,
			-32,
			-11,
		},
		{
			48,
			7,
			5,
			-11,
		},
	},
}

local function create_button_definition(scenegraph_id, label, icon_definition)
	local pass_template = table.clone(ButtonPassTemplates.terminal_button)
	local text_pass_index

	for i = 1, #pass_template do
		if pass_template[i].style_id == "text" then
			text_pass_index = i

			break
		end
	end
	if not text_pass_index then
		error("Terminal button template has no text pass")
	end

	table.remove(pass_template, text_pass_index)

	for i = 1, #icon_definition do
		pass_template[#pass_template + 1] = icon_shape("icon_" .. i, icon_definition[i])
	end

	pass_template[#pass_template + 1] = {
		pass_type = "text",
		style_id = "label",
		value = label,
		style = table.clone(button_label_style),
		change_function = ButtonPassTemplates.terminal_button_change_function,
	}

	return UIWidget.create_definition(pass_template, scenegraph_id)
end

local function root_content(content)
	while content.parent do
		content = content.parent
	end

	return content
end

local function dialog_visibility(original_visibility)
	return function (content, style)
		return root_content(content).visible and (not original_visibility or original_visibility(content, style))
	end
end

local function create_dialog_definition(pass_template, scenegraph_id, content_overrides)
	local passes = table.clone(pass_template)

	for i = 1, #passes do
		passes[i].visibility_function = dialog_visibility(passes[i].visibility_function)
	end

	content_overrides = content_overrides or {}
	content_overrides.visible = false

	return UIWidget.create_definition(passes, scenegraph_id, content_overrides)
end

local scenegraph_definition = {
	crosshair_genius_screen = {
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
	crosshair_genius_title_divider = {
		parent = "crosshair_genius_screen",
		vertical_alignment = "top",
		horizontal_alignment = "left",
		size = {
			335,
			18,
		},
		position = {
			80,
			110,
			2,
		},
	},
	crosshair_genius_title = {
		parent = "crosshair_genius_title_divider",
		vertical_alignment = "bottom",
		horizontal_alignment = "left",
		size = {
			700,
			50,
		},
		position = {
			0,
			-35,
			2,
		},
	},
	crosshair_genius_button_row = {
		parent = "crosshair_genius_screen",
		vertical_alignment = "center",
		horizontal_alignment = "center",
		size = {
			BUTTON_ROW_WIDTH,
			BUTTON_HEIGHT,
		},
		position = {
			0,
			20,
			2,
		},
	},
	crosshair_genius_create_button = {
		parent = "crosshair_genius_button_row",
		vertical_alignment = "top",
		horizontal_alignment = "left",
		size = button_size,
		position = {
			0,
			0,
			2,
		},
	},
	crosshair_genius_manage_button = {
		parent = "crosshair_genius_button_row",
		vertical_alignment = "top",
		horizontal_alignment = "left",
		size = button_size,
		position = {
			BUTTON_WIDTH + BUTTON_SPACING,
			0,
			2,
		},
	},
	crosshair_genius_components_button = {
		parent = "crosshair_genius_button_row",
		vertical_alignment = "top",
		horizontal_alignment = "left",
		size = button_size,
		position = {
			(BUTTON_WIDTH + BUTTON_SPACING) * 2,
			0,
			2,
		},
	},
	crosshair_genius_rules_button = {
		parent = "crosshair_genius_button_row",
		vertical_alignment = "top",
		horizontal_alignment = "left",
		size = button_size,
		position = {
			(BUTTON_WIDTH + BUTTON_SPACING) * 3,
			0,
			2,
		},
	},
	crosshair_genius_name_dialog_overlay = {
		scale = "fit",
		size = {
			1920,
			1080,
		},
		position = {
			0,
			0,
			130,
		},
	},
	crosshair_genius_name_dialog_panel = {
		parent = "crosshair_genius_name_dialog_overlay",
		horizontal_alignment = "center",
		vertical_alignment = "center",
		size = {
			DIALOG_WIDTH,
			DIALOG_HEIGHT,
		},
		position = {
			0,
			0,
			2,
		},
	},
	crosshair_genius_name_dialog_title = {
		parent = "crosshair_genius_name_dialog_panel",
		size = {
			DIALOG_WIDTH,
			48,
		},
		position = {
			0,
			24,
			6,
		},
	},
	crosshair_genius_name_dialog_input = {
		parent = "crosshair_genius_name_dialog_panel",
		size = {
			DIALOG_WIDTH - 40,
			48,
		},
		position = {
			20,
			104,
			6,
		},
	},
	crosshair_genius_name_dialog_confirm = {
		parent = "crosshair_genius_name_dialog_panel",
		size = {
			240,
			52,
		},
		position = {
			70,
			208,
			6,
		},
	},
	crosshair_genius_name_dialog_cancel = {
		parent = "crosshair_genius_name_dialog_panel",
		size = {
			240,
			52,
		},
		position = {
			350,
			208,
			6,
		},
	},
}

local widget_definitions = {
	crosshair_genius_background = create_view_background("crosshair_genius_screen"),
	crosshair_genius_title_divider = UIWidget.create_definition({
		{
			pass_type = "texture",
			value = "content/ui/materials/dividers/skull_rendered_left_01",
		},
	}, "crosshair_genius_title_divider"),
	crosshair_genius_title = UIWidget.create_definition({
		{
			pass_type = "text",
			value = mod:localize("mod_name"),
			style = table.clone(UIFontSettings.header_1),
		},
	}, "crosshair_genius_title"),
	crosshair_genius_create_button = create_button_definition(
		"crosshair_genius_create_button",
		mod:localize("crosshair_genius_create_crosshair"),
		icon_shapes.create_crosshair
	),
	crosshair_genius_manage_button = create_button_definition(
		"crosshair_genius_manage_button",
		mod:localize("crosshair_genius_manage_crosshairs"),
		icon_shapes.manage_crosshairs
	),
	crosshair_genius_components_button = create_button_definition(
		"crosshair_genius_components_button",
		mod:localize("crosshair_genius_component_library"),
		icon_shapes.component_library
	),
	crosshair_genius_rules_button = create_button_definition(
		"crosshair_genius_rules_button",
		mod:localize("crosshair_genius_crosshair_rules"),
		icon_shapes.crosshair_rules
	),
	crosshair_genius_name_dialog_overlay = create_dialog_definition({
		{
			content_id = "hotspot",
			pass_type = "hotspot",
		},
		{
			pass_type = "rect",
			style = {
				color = Color.black(210, true),
			},
		},
	}, "crosshair_genius_name_dialog_overlay"),
	crosshair_genius_name_dialog_panel = create_dialog_definition({
		{
			pass_type = "rect",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				size = { 1960, DIALOG_HEIGHT + 24 },
				color = Color.black(215, true),
				offset = { 0, 0, 1 },
			},
		},
		{
			pass_type = "texture_uv",
			value = "content/ui/materials/backgrounds/terminal_basic",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				color = Color.terminal_grid_background(255, true),
				size = { 1960, DIALOG_HEIGHT + 26 },
				offset = { 0, 0, 2 },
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
				size = { 1822, DIALOG_HEIGHT },
				offset = { 0, 0, 3 },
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
				offset = { 0, -DIALOG_HEIGHT * 0.5, 4 },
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
				offset = { 0, -DIALOG_HEIGHT * 0.5, 5 },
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
				offset = { 0, DIALOG_HEIGHT * 0.5, 4 },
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
				offset = { 0, DIALOG_HEIGHT * 0.5 + 10, 5 },
			},
		},
	}, "crosshair_genius_name_dialog_panel"),
	crosshair_genius_name_dialog_title = create_dialog_definition({
		{
			pass_type = "text",
			value = mod:localize("crosshair_genius_create_crosshair"),
			style = table.merge(table.clone(UIFontSettings.header_2), {
				text_horizontal_alignment = "center",
				text_vertical_alignment = "center",
			}),
		},
	}, "crosshair_genius_name_dialog_title"),
	crosshair_genius_name_dialog_input = create_dialog_definition(
		TextInputUtils.clone_terminal_input_field(),
		"crosshair_genius_name_dialog_input",
		{
			input_text = "",
			placeholder_text = mod:localize("crosshair_genius_crosshair_name_placeholder"),
			virtual_keyboard_title = mod:localize("crosshair_genius_crosshair_name"),
		}
	),
	crosshair_genius_name_dialog_confirm = create_dialog_definition(
		ButtonPassTemplates.terminal_button,
		"crosshair_genius_name_dialog_confirm",
		{
			original_text = Utf8.upper(mod:localize("crosshair_genius_confirm")),
		}
	),
	crosshair_genius_name_dialog_cancel = create_dialog_definition(
		ButtonPassTemplates.terminal_button,
		"crosshair_genius_name_dialog_cancel",
		{
			original_text = Utf8.upper(mod:localize("crosshair_genius_cancel")),
		}
	),
}

local name_dialog_widget_names = {
	"crosshair_genius_name_dialog_overlay",
	"crosshair_genius_name_dialog_panel",
	"crosshair_genius_name_dialog_title",
	"crosshair_genius_name_dialog_input",
	"crosshair_genius_name_dialog_confirm",
	"crosshair_genius_name_dialog_cancel",
}

local legend_inputs = {
	{
		input_action = "back",
		on_pressed_callback = "_on_back_pressed",
		display_name = "loc_class_selection_button_back",
		alignment = "left_alignment",
		visibility_function = function (parent)
			return not parent:_has_active_modal()
		end,
	},
	{
		input_action = "confirm_pressed",
		display_name = "loc_select",
		alignment = "left_alignment",
		visibility_function = function (parent)
			return not parent._using_cursor_navigation and not parent:_has_active_modal()
		end,
	},
}

return {
	legend_inputs = legend_inputs,
	name_dialog_widget_names = name_dialog_widget_names,
	scenegraph_definition = scenegraph_definition,
	widget_definitions = widget_definitions,
}
