local mod = get_mod("CrosshairGenius")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local ListHeaderPassTemplates = require("scripts/ui/pass_templates/list_header_templates")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local set_style_color = mod.utils.set_style_color

local DELETE_BUTTON_WIDTH = 40
local DELETE_ICON_SIZE = 32
local DELETE_ICON = "content/ui/materials/icons/system/settings/category_interface"
local DELETE_SCROLLBAR_CLEARANCE = 12
local CATEGORY_TEXT_COLOR = { 255, 154, 130, 73 }
local CATEGORY_TEXT_DISABLED_COLOR = { 128, 154, 130, 73 }
local INVALID_TEXT_COLOR = { 255, 194, 72, 72 }
local INVALID_TEXT_HOVER_COLOR = { 255, 255, 112, 96 }
local DELETE_ICON_DEFAULT_COLOR = Color.ui_grey_light(200, true)
local DELETE_ICON_HOVER_COLOR = Color.ui_red_medium(255, true)
local COMPONENT_DEFAULT_COLOR = Color.terminal_text_body(255, true)
local COMPONENT_HOVER_COLOR = Color.terminal_text_header_selected(255, true)

local function add_hierarchy_marker(passes, x_offset)
	local marker_template = ButtonPassTemplates.terminal_list_button

	for i = 1, #marker_template do
		local template_pass = marker_template[i]
		local style_id = template_pass.style_id

		if style_id == "bullet" or style_id == "bullet_active" then
			local pass = table.clone(template_pass)
			local style = pass.style

			style.offset[1] = x_offset + 6 - style.size[1] * 0.5
			style.offset[3] = style.offset[3] + 2
			passes[#passes + 1] = pass
		end
	end
end

local function component_row_passes(size)
	local width = size[1]
	local height = size[2]
	local passes = ListHeaderPassTemplates.list_header(width, height, true, true)

	for i = 1, #passes do
		local pass = passes[i]

		if pass.style_id == "list_header" then
			pass.style.offset[1] = 66
			pass.style.size_addition[1] = -66 - DELETE_BUTTON_WIDTH
		end
	end

	add_hierarchy_marker(passes, 38)

	passes[#passes + 1] = {
		pass_type = "hotspot",
		content_id = "delete_hotspot",
		style_id = "delete_hotspot",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { DELETE_BUTTON_WIDTH, height },
			offset = { 0, 0, 12 },
		},
		visibility_function = function (content)
			local parent = content.parent

			return Managers.ui:using_cursor_navigation() and parent.deletable and parent.hotspot.is_hover
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		value = DELETE_ICON,
		style_id = "delete_icon",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { DELETE_ICON_SIZE, DELETE_ICON_SIZE },
			offset = { -(DELETE_BUTTON_WIDTH - DELETE_ICON_SIZE) * 0.5, 0, 13 },
			color = Color.ui_grey_light(200, true),
		},
		visibility_function = function (content)
			return Managers.ui:using_cursor_navigation() and content.deletable and content.hotspot.is_hover
		end,
		change_function = function (content, style)
			local target = content.delete_hotspot.is_hover and DELETE_ICON_HOVER_COLOR or DELETE_ICON_DEFAULT_COLOR

			set_style_color(style.color, target)
		end,
	}

	return passes
end

local function category_row_passes(size)
	local width = size[1]
	local height = size[2]
	local add_size = 30
	local passes = ListHeaderPassTemplates.list_header(width, height, true, false)

	for i = 1, #passes do
		local pass = passes[i]

		if pass.style_id == "list_header" then
			pass.style.offset[1] = 42
			pass.style.size_addition[1] = -42 - add_size - 16
			pass.style.default_color = table.clone(CATEGORY_TEXT_COLOR)
			pass.style.text_color = table.clone(CATEGORY_TEXT_COLOR)
			pass.style.hover_color = Color.ui_terminal(255, true)
			pass.style.disabled_color = table.clone(CATEGORY_TEXT_DISABLED_COLOR)
		end
	end

	add_hierarchy_marker(passes, 18)

	local add_visible = function ()
		return Managers.ui:using_cursor_navigation()
	end

	passes[#passes + 1] = {
		pass_type = "hotspot",
		content_id = "add_hotspot",
		style_id = "add_hotspot",
		content = {
			on_hover_sound = UISoundEvents.default_mouse_hover,
			on_pressed_sound = UISoundEvents.default_click,
		},
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { add_size, add_size },
			offset = { -10, 0, 12 },
		},
		visibility_function = add_visible,
	}
	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "add_bg",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { add_size, add_size },
			offset = { -10, 0, 10 },
			color = { 255, 62, 86, 68 },
			default_color = { 255, 62, 86, 68 },
			hover_color = { 255, 84, 114, 90 },
		},
		visibility_function = add_visible,
		change_function = function (content, style)
			local target = content.add_hotspot.is_hover and style.hover_color or style.default_color

			set_style_color(style.color, target)
		end,
	}
	passes[#passes + 1] = {
		pass_type = "texture",
		style_id = "add_frame",
		value = "content/ui/materials/frames/frame_tile_2px",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { add_size, add_size },
			offset = { -10, 0, 11 },
			color = Color.terminal_frame(190, true),
		},
		visibility_function = add_visible,
	}
	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "add_plus_h",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { 14, 2 },
			offset = { -18, 0, 13 },
			color = Color.terminal_text_header(255, true),
		},
		visibility_function = add_visible,
	}
	passes[#passes + 1] = {
		pass_type = "rect",
		style_id = "add_plus_v",
		style = {
			horizontal_alignment = "right",
			vertical_alignment = "center",
			size = { 2, 14 },
			offset = { -24, 0, 13 },
			color = Color.terminal_text_header(255, true),
		},
		visibility_function = add_visible,
	}

	return passes
end

return function (component_width, row_height)
	local function init(parent, widget, entry, callback_name)
		local content = widget.content

		content.text = entry.display_name
		content.deletable = entry.deletable
		content.entry = entry
		content.invalid = entry.invalid
		content.hotspot.pressed_callback = function ()
			local delete_hotspot = content.delete_hotspot
			local add_hotspot = content.add_hotspot

			if (not delete_hotspot or not delete_hotspot.is_hover) and (not add_hotspot or not add_hotspot.is_hover) then
				callback(parent, callback_name, widget, entry)()
			end
		end

		if content.add_hotspot then
			content.add_hotspot.pressed_callback = function ()
				if entry.add_callback then
					entry.add_callback()
				end
			end
		end

		if content.delete_hotspot then
			content.delete_hotspot.pressed_callback = function ()
				if entry.delete_callback then
					entry.delete_callback()
				end
			end
		end
	end

	local function update(parent, widget)
		local content = widget.content
		local entry = content.entry

		content.hotspot.is_selected = entry.is_selected()

		if entry.widget_type == "component" then
			local invalid = entry.invalid
			local default_color = invalid and INVALID_TEXT_COLOR or COMPONENT_DEFAULT_COLOR
			local hover_color = invalid and INVALID_TEXT_HOVER_COLOR or COMPONENT_HOVER_COLOR
			local text_style = widget.style.list_header

			set_style_color(text_style.default_color, default_color)
			set_style_color(text_style.hover_color, hover_color)

			for i = 1, 2 do
				local marker_style = widget.style[i == 1 and "bullet" or "bullet_active"]

				set_style_color(marker_style.default_color, default_color)
				set_style_color(marker_style.hover_color, hover_color)
				set_style_color(marker_style.selected_color, hover_color)
			end
		end

		if content.delete_hotspot then
			content.delete_hotspot.force_disabled = content.hotspot.force_disabled

			local grid = parent:grid()
			local scrollbar_visible = grid and grid:can_scroll()
			local clearance = scrollbar_visible and DELETE_SCROLLBAR_CLEARANCE or 0

			widget.style.delete_hotspot.offset[1] = -clearance
			widget.style.delete_icon.offset[1] = -(DELETE_BUTTON_WIDTH - DELETE_ICON_SIZE) * 0.5 - clearance
		end

		if content.add_hotspot then
			content.add_hotspot.force_disabled = content.hotspot.force_disabled

			local grid = parent:grid()
			local scrollbar_visible = grid and grid:can_scroll()
			local clearance = scrollbar_visible and DELETE_SCROLLBAR_CLEARANCE or 0

			widget.style.add_hotspot.offset[1] = -10 - clearance
			widget.style.add_bg.offset[1] = -10 - clearance
			widget.style.add_frame.offset[1] = -10 - clearance
			widget.style.add_plus_h.offset[1] = -18 - clearance
			widget.style.add_plus_v.offset[1] = -24 - clearance
		end
	end

	return {
		category = {
			size = { component_width, row_height },
			pass_template_function = function ()
				return category_row_passes({ component_width, row_height })
			end,
			init = init,
			update = update,
		},
		component = {
			size = { component_width, row_height },
			pass_template_function = function ()
				return component_row_passes({ component_width, row_height })
			end,
			init = init,
			update = update,
		},
	}
end
