local mod = get_mod("SoloPlay")
local UIWidget = require("scripts/managers/ui/ui_widget")
local Fonts = require("scripts/managers/ui/ui_font_settings")
local InputDevice = require("scripts/managers/input/input_device")
local InputUtils = require("scripts/managers/input/input_utils")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ColorUtilities = require("scripts/utilities/ui/colors")
local Buttons = require("scripts/ui/pass_templates/button_pass_templates")
local Sliders = require("scripts/ui/pass_templates/slider_pass_templates")
local ListHeader = require("scripts/ui/pass_templates/list_header_templates")
local StepperPassTemplates = require("scripts/ui/pass_templates/stepper_pass_templates")
local view_settings = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view_settings")

local nodes = {
	screen = {
		scale = "fit",
		size = { 1920, 1080 },
		position = { 0, 0, 80 },
	},
}
local widgets, pages = {}, {}
local page

local function node(id, x, y, w, h, z)
	nodes[id] = {
		parent = page and "page_" .. page or "canvas",
		horizontal_alignment = "left",
		vertical_alignment = "top",
		size = { w, h },
		position = { x, y, z or 0 },
	}
	pages[id] = page
end

nodes.canvas = {
	parent = "screen",
	horizontal_alignment = "center",
	vertical_alignment = "center",
	size = { 1920, 1080 },
	position = { 0, 0, 2 },
}

local function text(value, font, overrides)
	return {
		pass_type = "text",
		style_id = "text",
		value_id = "text",
		value = value,
		style = table.merge_recursive(table.clone(Fonts[font]), overrides or {}),
	}
end

local function label(id, x, y, w, value, title)
	node(id, x, y, w, 50)
	widgets[id] = UIWidget.create_definition(
		{ text(value, title and "header_2" or "header_3", title and { text_color = view_settings.sub_title_color }) },
		id
	)
end

local function button(id, x, y, label_key, small)
	local size = small and { 210, 40 } or Buttons.default_button.size
	node(id, x, y, size[1], size[2])
	widgets[id] = UIWidget.create_definition(
		small and Buttons.terminal_button or Buttons.default_button,
		id,
		{ original_text = mod:localize(label_key) }
	)
end

local function dropdown(id, x, y, w, title, height)
	if title then
		label(id .. "_label", x, y - 50, w, title)
	end
	node(id, x, y, w, height or 60)
end

local function difficulty(id, x, y)
	node(id, x, y, 336, 94)
	local indicators_id = id .. "_indicators"
	nodes[indicators_id] = {
		parent = id,
		horizontal_alignment = "center",
		vertical_alignment = "top",
		size = { 280, 0 },
		position = { 0, 0, 40 },
	}
	pages[indicators_id] = page
	widgets[id] = UIWidget.create_definition(StepperPassTemplates.mission_board_stepper, id)
end

local function line(id, x, y, w, h)
	node(id, x, y, w, h)
	widgets[id] =
		UIWidget.create_definition({ { pass_type = "rect", style = { color = Color.terminal_frame(255, true) } } }, id)
end

widgets.background = UIWidget.create_definition({
	{ pass_type = "rect", style = { color = Color.black(255, true) } },
	{
		pass_type = "texture",
		value = "content/ui/materials/backgrounds/terminal_basic",
		style = { color = Color.terminal_grid_background_gradient(255, true), offset = { 0, 0, 1 } },
	},
}, "screen")

node("title_text", 80, 50, 650, 60)
widgets.title_text = UIWidget.create_definition({ text(mod:localize("solo_view_title"), "header_1") }, "title_text")

node("offline_tip_text", 800, 28, 1040, 86)
widgets.offline_tip_text = UIWidget.create_definition({
	text(mod:localize("tip_solo_offline"), "header_5", {
		text_horizontal_alignment = "right",
		text_vertical_alignment = "top",
		text_color = Color.ui_grey_medium(255, true),
	}),
}, "offline_tip_text")

widgets.slider_overlay = UIWidget.create_definition({
	{
		pass_type = "rect",
		style = {
			color = { 160, 0, 0, 0 },
			offset = { 0, 0, 40 },
		},
	},
}, "screen")

node("unavailable", 786, 942, 347, 54)
widgets.unavailable = UIWidget.create_definition({
	{
		pass_type = "rect",
		style_id = "background",
		style = {
			color = { 150, 58, 15, 15 },
		},
	},
	{
		pass_type = "texture",
		style_id = "frame",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = {
			scale_to_material = true,
			color = Color.ui_interaction_critical(255, true),
			offset = { 0, 0, 1 },
		},
	},
	{
		pass_type = "text",
		style_id = "text",
		value_id = "text",
		value = mod:localize("msg_not_available"),
		style = {
			font_size = 18,
			font_type = "proxima_nova_bold",
			text_horizontal_alignment = "center",
			text_vertical_alignment = "center",
			text_color = Color.ui_interaction_critical(255, true),
			offset = { 0, 0, 2 },
			size_addition = { -10, 0 },
		},
	},
}, "unavailable")
node("tab_line", 80, 172, 1760, 2)
widgets.tab_line = UIWidget.create_definition(
	{ { pass_type = "rect", style = { color = Color.terminal_frame(165, true) } } },
	"tab_line"
)
node("tab_bar", 136, 114, 1648, 64)
node("tab_scroll_area", 80, 114, 1760, 64)
node("tab_mask", 136, 100, 1648, 92, 4)
local tabs = { "normal", "havoc", "expedition" }
local titles = {
	normal = mod:localize("tab_normal") .. " / " .. Localize("loc_horde_title") .. " / " .. mod:localize("tab_campaign"),
	havoc = Localize("loc_havoc_name"),
	expedition = Localize("loc_zone_expeditions"),
}
local tab_text_style = table.merge_recursive(table.clone(Fonts.button_primary), {
	font_type = "proxima_nova_bold",
	font_size = 22,
	text_horizontal_alignment = "center",
	text_vertical_alignment = "center",
	default_color = Color.terminal_text_body(190, true),
	hover_color = Color.terminal_text_header_selected(235, true),
	selected_color = Color.terminal_text_header_selected(255, true),
	text_color = Color.terminal_text_body(190, true),
	offset = { 0, 0, 4 },
})
local tab_passes = {
	{
		content_id = "hotspot",
		pass_type = "hotspot",
		style_id = "hotspot",
		content = {
			on_hover_sound = UISoundEvents.default_mouse_hover,
			on_pressed_sound = UISoundEvents.default_click,
		},
		style = {
			anim_hover_speed = 10,
			anim_select_speed = 10,
		},
	},
	{
		pass_type = "texture",
		style_id = "hover_wash",
		value = "content/ui/materials/gradients/gradient_vertical",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "bottom",
			size_addition = { 0, -16 },
			color = { 0, 135, 168, 128 },
			offset = { 0, 0, 1 },
		},
		change_function = function (c, style)
			style.color[1] = math.floor(38 * (c.hotspot.anim_hover_progress or 0))
		end,
		visibility_function = function (c)
			return not c.hotspot.is_selected and (c.hotspot.anim_hover_progress or 0) > 0
		end,
	},
	{
		pass_type = "texture",
		style_id = "selected_wash",
		value = "content/ui/materials/gradients/gradient_vertical",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "bottom",
			size_addition = { 0, -10 },
			color = { 0, 215, 185, 105 },
			offset = { 0, 0, 1 },
		},
		change_function = function (c, style)
			style.color[1] = math.floor(44 * (c.hotspot.anim_select_progress or 0))
		end,
		visibility_function = function (c)
			return (c.hotspot.anim_select_progress or 0) > 0
		end,
	},
	{
		pass_type = "rect",
		style_id = "hover_bar",
		style = {
			vertical_alignment = "bottom",
			size = { nil, 2 },
			color = Color.terminal_text_body(0, true),
			offset = { 0, 2, 4 },
		},
		change_function = function (c, style)
			style.color[1] = math.floor(130 * (c.hotspot.anim_hover_progress or 0))
		end,
		visibility_function = function (c)
			return not c.hotspot.is_selected and (c.hotspot.anim_hover_progress or 0) > 0
		end,
	},
	{
		pass_type = "rect",
		style_id = "selected_bar",
		style = {
			vertical_alignment = "bottom",
			size = { nil, 3 },
			color = Color.terminal_corner_selected(0, true),
			offset = { 0, 2, 5 },
		},
		change_function = function (c, style)
			style.color[1] = math.floor(255 * (c.hotspot.anim_select_progress or 0))
		end,
		visibility_function = function (c)
			return (c.hotspot.anim_select_progress or 0) > 0
		end,
	},
	{
		pass_type = "text",
		style_id = "text",
		value_id = "text",
		style = tab_text_style,
		change_function = function (c, style)
			local hot = c.hotspot
			local sel = hot.anim_select_progress or 0
			local hov = hot.anim_hover_progress or 0
			if sel > 0 then
				ColorUtilities.color_lerp(style.default_color, style.selected_color, math.max(sel, hov * 0.8), style.text_color)
			else
				ColorUtilities.color_lerp(style.default_color, style.hover_color, hov, style.text_color)
			end
		end,
	},
}
for _, id in ipairs(tabs) do
	node("page_" .. id, 0, 0, 1920, 1080)
	node("tab_" .. id, 136, 120, 250, 52)
	widgets["tab_" .. id] = UIWidget.create_definition(tab_passes, "tab_" .. id, { text = titles[id] })
end
local tab_arrow_default_color = Color.terminal_text_body(185, true)
local tab_arrow_hover_color = Color.terminal_text_header_selected(255, true)

local function tab_arrow_passes(flipped, input_action)
	local arrow_pass = {
		pass_type = flipped and "texture_uv" or "texture",
		style_id = "arrow",
		value = "content/ui/materials/buttons/arrow_01",
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			size = { 22, 22 },
			color = table.clone(tab_arrow_default_color),
			offset = { 0, 0, 2 },
		},
		change_function = function (c, style)
			local hov = c.hotspot.anim_hover_progress or 0
			ColorUtilities.color_lerp(tab_arrow_default_color, tab_arrow_hover_color, hov, style.color)
		end,
		visibility_function = function ()
			return not InputDevice.gamepad_active
		end,
	}
	if flipped then
		arrow_pass.style.uvs = { { 1, 0 }, { 0, 1 } }
	end
	return {
		{
			content_id = "hotspot",
			pass_type = "hotspot",
			style_id = "hotspot",
			content = {
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
			style = {
				anim_hover_speed = 10,
			},
			visibility_function = function ()
				return not InputDevice.gamepad_active
			end,
		},
		arrow_pass,
		{
			pass_type = "text",
			style_id = "gamepad_prompt",
			value_id = "gamepad_prompt",
			value = "",
			style = table.merge_recursive(table.clone(Fonts.body), {
				font_size = 24,
				text_horizontal_alignment = "center",
				text_vertical_alignment = "center",
				text_color = Color.ui_input_color(255, true),
				offset = { 0, 0, 3 },
			}),
			change_function = function (c)
				local alias = Managers.ui:get_input_alias_key(input_action, "View")
				c.gamepad_prompt = alias and InputUtils.input_text_for_current_input_device("View", alias) or ""
			end,
			visibility_function = function ()
				return InputDevice.gamepad_active
			end,
		},
	}
end
node("tab_edge_left", 80, 120, 52, 52, 8)
widgets.tab_edge_left = UIWidget.create_definition(tab_arrow_passes(true, "navigate_primary_left_pressed"), "tab_edge_left")
node("tab_edge_right", 1788, 120, 52, 52, 8)
widgets.tab_edge_right = UIWidget.create_definition(tab_arrow_passes(false, "navigate_primary_right_pressed"), "tab_edge_right")
node("option_tooltip", 0, 0, 420, 80, 210)
widgets.option_tooltip = UIWidget.create_definition({
	{ pass_type = "rect", style = { color = { 250, 8, 11, 8 } } },
	{
		pass_type = "texture",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = { color = Color.terminal_frame_selected(255, true), offset = { 0, 0, 1 } },
	},
	text("", "header_5", {
		offset = { 18, 12, 2 },
		size_addition = { -36, -24 },
		text_vertical_alignment = "top",
		text_color = Color.terminal_text_body(255, true),
	}),
}, "option_tooltip")

page = "normal"
label("normal_title", 299, 186, 550, mod:localize("title_normal_mode"), true)
label("mortis_title", 1071, 186, 550, Localize("loc_horde_title"), true)
line("normal_divider", 959, 196, 2, 526)
for i, id in ipairs({ "mission", "side_mission", "circumstance", "mission_giver" }) do
	dropdown("normal_" .. id, 299, 286 + (i - 1) * 120, 550, mod:localize("label_" .. id))
end
dropdown("mortis_island", 1071, 286, 550, mod:localize("mortis_island"))
label("campaign_title", 1071, 426, 550, mod:localize("title_campaign_mode"), true)
dropdown("campaign_name", 1071, 526, 550, mod:localize("label_campaign"))
dropdown("campaign_mission", 1071, 646, 550, mod:localize("label_mission"))
local footer_button_y = 840
local footer_difficulty_y = footer_button_y - 9
button("normal_start", 361, footer_button_y, "button_start_normal")
local right_button_offset = (Buttons.default_button.size[2] + 12) / 2
button("mortis_start", 1212, footer_button_y - right_button_offset, "button_start_mortis")
button("campaign_start", 1212, footer_button_y + right_button_offset, "button_start_campaign")
difficulty("normal_difficulty", 792, footer_difficulty_y)

page = "havoc"
label("havoc_title", 125, 186, 550, mod:localize("title_havoc_mode"), true)
local havoc_labels = {
	mission = "label_mission",
	faction = "label_faction",
	mission_giver = "label_mission_giver",
	difficulty_circumstance = "label_difficulty_modifier",
	theme_circumstance = "label_theme_modifier",
	circumstances = "label_havoc_conditions",
}
for i, id in ipairs({
	"mission",
	"faction",
	"mission_giver",
	"difficulty_circumstance",
	"theme_circumstance",
	"circumstances",
}) do
	dropdown("havoc_" .. id, 125, 286 + (i - 1) * 116, 550, mod:localize(havoc_labels[id]))
end
label("havoc_modifier_label", 785, 236, 320, mod:localize("label_mutator"))
button("havoc_modifier_lock", 1125, 241, "button_modifier_customizable", true)
node("havoc_modifiers_grid", 785, 274, 544, 645)
node("havoc_difficulty_badge", 1520, 192, 200, 160)
node("havoc_difficulty", 1445, 364, 350, 64)
node("havoc_conditions_preview_header", 1445, 444, 350, 36)
widgets.havoc_conditions_preview_header = UIWidget.create_definition({
	text(mod:localize("label_havoc_conditions"), "header_3", {
		text_horizontal_alignment = "left",
		text_vertical_alignment = "center",
	}),
	{
		pass_type = "text",
		style_id = "count_text",
		value_id = "count_text",
		value = "",
		style = table.merge_recursive(table.clone(Fonts.header_3), {
			text_horizontal_alignment = "right",
			text_vertical_alignment = "center",
			text_color = Color.golden_rod(255, true),
		}),
	},
}, "havoc_conditions_preview_header")
node("havoc_conditions_preview", 1445, 484, 350, 262)
node("havoc_conditions_grid", 1445, 471, 350, 262, 2)
widgets.havoc_conditions_preview = UIWidget.create_definition({
	{ pass_type = "rect", style = { color = { 180, 12, 16, 12 } } },
	{
		pass_type = "texture",
		value = "content/ui/materials/backgrounds/terminal_basic",
		style = { color = Color.terminal_grid_background_gradient(255, true), offset = { 0, 0, 1 } },
	},
	{
		pass_type = "texture",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = { color = Color.terminal_frame(255, true), offset = { 0, 0, 2 } },
	},
	{
		pass_type = "text",
		style_id = "empty_text",
		value_id = "empty_text",
		value = mod:localize("default_text_none"),
		style = table.merge_recursive(table.clone(Fonts.body), {
			text_horizontal_alignment = "center",
			text_vertical_alignment = "center",
			text_color = Color.ui_grey_medium(255, true),
			offset = { 0, 0, 3 },
		}),
		visibility_function = function (c)
			return c.is_empty
		end,
	},
}, "havoc_conditions_preview")
button("havoc_randomize", 1447, 762, "button_randomize")
button("havoc_start", 1447, 848, "button_start_havoc")

page = "expedition"
label("exp_title", 110, 186, 520, titles.expedition, true)
dropdown("exp_daytime", 110, 286, 520, mod:localize("exp_daytime"))
dropdown("exp_env", 110, 406, 520, Localize("loc_expedition_map_enviromental_intel"))
dropdown("exp_heretic", 110, 526, 520, Localize("loc_expedition_map_heretic_intel"))
label("exp_operation_title", 700, 236, 520, mod:localize("exp_operation"))
label("exp_timing_title", 1290, 236, 520, mod:localize("exp_timing"))

local function checkbox_passes(width, height)
	local header_width = width - height
	local passes = ListHeader.list_header(header_width, height, true)
	for _, pass in ipairs(passes) do
		if pass.value_id == "text" then
			pass.style.offset[1] = 15
			pass.style.size = { header_width, height }
			pass.style.size_addition = { -24, 0, 1 }
			break
		end
	end
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "checkbox_outer",
		value = "content/ui/materials/buttons/background_selected",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { height, height },
			offset = { 0, 0, 1 },
			color = Color.terminal_corner_hover(225, true),
		},
		change_function = function (c, style)
			if c.disabled then
				style.color[1] = 115
			else
				local p = c.highlight_progress or 0
				style.color[1] = math.floor(225 + 30 * p)
			end
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "checkbox_inner",
		value = "content/ui/materials/buttons/background_selected",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { height - 8, height - 8 },
			offset = { -4, 0, 2 },
			color = { 255, 22, 28, 22 },
		},
		change_function = function (c, style)
			style.color[1] = c.disabled and 215 or 255
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "checkbox_hover",
		value = "content/ui/materials/frames/hover",
		style = {
			hdr = true,
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { height, height },
			color = Color.terminal_corner_hover(0, true),
			size_addition = { 0, 0 },
			offset = { 0, 0, 11 },
		},
		change_function = function (c, style)
			local hot = c.hotspot
			local progress = math.max(hot.anim_hover_progress or 0, hot.anim_focus_progress or 0)
			style.color[1] = 255 * math.easeOutCubic(progress)
			local add = ListHeader.highlight_size_addition * math.easeInCubic(1 - progress)
			style.size_addition[1] = add * 2
			style.size_addition[2] = add * 2
			style.offset[1] = add
			style.offset[2] = 0
			style.hdr = progress == 1
		end,
		visibility_function = ListHeader.list_item_highight_focused_visibility_function,
	}
	local check_checked_color = Color.terminal_corner_selected(255, true)
	local check_disabled_color = Color.terminal_text_body_dark(255, true)
	passes[#passes + 1] = {
		pass_type = "text",
		style_id = "checkmark",
		value_id = "checkmark",
		value = "",
		style = {
			drop_shadow = true,
			font_size = 28,
			font_type = "proxima_nova_bold",
			horizontal_alignment = "right",
			vertical_alignment = "center",
			text_horizontal_alignment = "center",
			text_vertical_alignment = "center",
			size = { height, height },
			offset = { 0, 0, 5 },
			text_color = Color.terminal_corner_selected(255, true),
		},
		change_function = function (c, style)
			local src = c.disabled and check_disabled_color or check_checked_color
			style.text_color[1] = src[1]
			style.text_color[2] = src[2]
			style.text_color[3] = src[3]
			style.text_color[4] = src[4]
		end,
		visibility_function = function (c)
			return c.checked == true
		end,
	}
	return passes
end

local function setting(id, x, y, title)
	node(id, x, y, 520, 60)
	local slider = view_settings.exp_sliders[id]
	local passes = slider and Sliders.settings_value_slider(520, 60, 205, true) or checkbox_passes(520, 60)
	if slider then
		for _, pass in ipairs(passes) do
			if pass.value_id == "text" then
				pass.style.offset[1] = 15
				pass.style.size[1] = 184
				pass.style.size_addition[1] = 0
			elseif pass.value_id == "value_text" then
				pass.style.font_size = 22
				pass.style.size[1] = 100
				pass.style.offset[1] = 209
			end
		end
	end
	widgets[id] = UIWidget.create_definition(passes, id, {
		text = title or mod:localize(id),
		checked = false,
	})
end

setting("exp_intense", 110, 606, Localize("loc_expeditions_circumstance_more_resistance_title"))
setting(
	"exp_zones",
	700,
	286,
	mod:localize("exp_zones", Localize("loc_game_mode_expedition_objective_header_location"))
)
setting("exp_pois", 700, 352)
setting("exp_final_extract", 700, 418)
setting("exp_auspex", 700, 484)
setting("exp_drops", 700, 550)
setting("exp_timer", 1290, 286)
setting("exp_time", 1290, 352)
setting("exp_bonus", 1290, 418)
label("exp_sanctuary_title", 1290, 494, 520, Localize("loc_expeditions_onboarding_06_title"))
dropdown("exp_store", 1290, 544, 520)
setting("exp_free", 1290, 610)
node("exp_offline_note", 460, 720, 1000, 36)
widgets.exp_offline_note = UIWidget.create_definition({
	text(mod:localize("exp_offline_note"), "header_5", {
		text_horizontal_alignment = "center",
		text_vertical_alignment = "center",
		text_color = Color.ui_grey_medium(255, true),
	}),
}, "exp_offline_note")
difficulty("exp_difficulty", 574, footer_difficulty_y)
button("exp_start", 1057, footer_button_y, "button_start_expedition")

return {
	scenegraph_definition = nodes,
	widget_definitions = widgets,
	pages = pages,
	tabs = tabs,
	tab_passes = tab_passes,
	legend_inputs = {
		{
			input_action = "back",
			on_pressed_callback = "_on_back_pressed",
			display_name = "loc_class_selection_button_back",
			alignment = "left_alignment",
		},
		{
			input_action = "navigate_controller_right",
			display_name = "loc_soloplay_scroll_conditions",
			alignment = "right_alignment",
			visibility_function = function (parent)
				return InputDevice.gamepad_active and parent:_can_scroll_havoc_conditions()
			end,
		},
		{
			input_action = "hotkey_menu_special_1",
			on_pressed_callback = "cb_on_open_options_popup",
			display_name = "loc_soloplay_options",
			alignment = "right_alignment",
			visibility_function = function (parent)
				return not parent._options_popup_open
					and not parent._selected_setting
					and not parent._editing_slider
			end,
		},
	},
}
