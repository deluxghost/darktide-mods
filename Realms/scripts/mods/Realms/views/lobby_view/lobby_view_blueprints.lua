local mod = get_mod("Realms")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local DropdownPassTemplates = require("scripts/ui/pass_templates/dropdown_pass_templates")
local Text = require("scripts/utilities/ui/text")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local Zones = require("scripts/settings/zones/zones")
local DangerSettings = require("scripts/settings/difficulty/danger_settings")
local CircumstanceTemplates = require("scripts/settings/circumstance/circumstance_templates")
local MissionObjectiveTemplates =
	require("scripts/settings/mission_objective/mission_objective_templates")
local MissionDetailsBlueprints =
	require("scripts/ui/views/mission_voting_view/mission_voting_view_blueprints")
local Style = mod:io_dofile("Realms/scripts/mods/Realms/views/realms_view_style")
local Layout = mod:io_dofile("Realms/scripts/mods/Realms/views/lobby_view/lobby_view_layout")
local RoomRegion = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_region")
local RoomName = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_name")
local Columns = Layout.columns_by_id

local Blueprints = {}
local WHITE = { 255, 255, 255, 255 }
local GOLD = Color.golden_rod(255, true)
local FRAME = "content/ui/materials/frames/frame_tile_2px"
local IMAGE = "content/ui/materials/mission_board/texture_with_grid_effect"
Blueprints.icons = { locked = "", unlocked = "", players = "", region = "" }

local function localize (key, fallback)
	return key and Managers.localization:exists(key) and Localize(key) or fallback or ""
end

function Blueprints.text_style (font_size, color)
	local style = table.clone(UIFontSettings.body)
	style.font_size = font_size
	style.text_color = color or Style.color("body_text")
	style.text_horizontal_alignment = "left"
	style.text_vertical_alignment = "center"
	style.horizontal_alignment = "left"
	style.vertical_alignment = "top"
	return style
end

function Blueprints.text_pass (id, x, y, width, height, size, color)
	local style = Blueprints.text_style(size, color)
	style.offset, style.size = { x, y, 3 }, { width, height }
	return { pass_type = "text", value = "", value_id = id, style_id = id, style = style }
end

local function texture_pass (id, material, x, y, width, height, color)
	return {
		pass_type = "texture",
		value = material,
		value_id = id,
		style_id = id,
		style = {
			offset = { x, y, 2 },
			size = { width, height },
			color = color or table.clone(WHITE),
			scale_to_material = material == FRAME
				or material == "content/ui/materials/frames/hover",
		},
	}
end

local function hotspot_pass (id, x, y, width, height)
	return {
		pass_type = "hotspot",
		content_id = id,
		content = id == "hotspot" and table.clone(ButtonPassTemplates.terminal_button[1].content)
			or nil,
		style_id = id,
		style = { offset = { x, y, 8 }, size = { width, height } },
	}
end

function Blueprints.text_width (ui_renderer, text, style)
	local width, _, _, caret = Text.text_size(ui_renderer, text, style, { 100000, 1000 }, true)
	return math.ceil(math.max(width, caret and caret[1] or 0))
end

function Blueprints.crop (ui_renderer, text, style, width)
	-- Measure the complete, suffixed result in the same logical box used to draw it.
	local height = math.ceil(Text.text_height(ui_renderer, text, style, { 100000, 1000 }, true))
	return Text.crop_to_size(ui_renderer, text, style, { width, height }, true)
end

-- COMPAT previews may contain arbitrary bytes. Preserve printable UTF-8 and escape
-- unsafe bytes rather than passing malformed UTF-8/control characters to the renderer.
function Blueprints.tag_text (value)
	local parts, i = {}, 1
	while i <= #value do
		local byte = string.byte(value, i)
		local size = byte < 128 and 1
			or byte >= 194 and byte <= 223 and 2
			or byte >= 224 and byte <= 239 and 3
			or byte >= 240 and byte <= 244 and 4
			or 0
		local valid = size > 0 and i + size - 1 <= #value
		for j = 1, size - 1 do
			local next_byte = string.byte(value, i + j)
			if not next_byte or next_byte < 128 or next_byte > 191 then
				valid = false
			end
		end
		local second = string.byte(value, i + 1)
		if
			size > 1
			and valid
			and (
				byte == 224 and second < 160
				or byte == 237 and second > 159
				or byte == 240 and second < 144
				or byte == 244 and second > 143
				or byte == 194 and second < 160
			)
		then
			valid = false
		end
		if valid and not (size == 1 and (byte < 32 or byte == 127)) then
			parts[#parts + 1] = string.sub(value, i, i + size - 1)
			i = i + size
		else
			parts[#parts + 1] = string.format("\\x%02X", byte)
			i = i + 1
		end
	end
	return table.concat(parts)
end

function Blueprints.mission (room)
	local mission = MissionTemplates[room.mission_name]
	local zone = mission and Zones[mission.zone_id]
	return {
		title = mission and localize(mission.mission_name, room.mission_name) or room.mission_name,
		zone = zone and localize(zone.name) or "",
		texture = mission and mission.texture_small,
	}
end

function Blueprints.room_subtitle (room, show_names)
	return show_names and RoomName.normalize(room.room_name) or Blueprints.mission(room).zone
end

local function positive_integer (value)
	return type(value) == "number" and value >= 1 and value < math.huge and value % 1 == 0
end

function Blueprints.difficulty (room)
	if positive_integer(room.havoc_rank) then
		return {
			text = tostring(room.havoc_rank),
			icon = "content/ui/materials/icons/generic/havoc",
			color = GOLD,
			havoc = true,
		}
	end
	local group = room.difficulty_group
	local level = group and DangerSettings.danger_levels_by_name[group]
	if level then
		return { text = localize(level.display_name, group), icon = level.icon, color = level.color }
	end
	local text = positive_integer(room.challenge)
			and positive_integer(room.resistance)
			and ("C" .. tostring(room.challenge) .. "R" .. tostring(room.resistance))
		or "—"
	if group and string.sub(group, 1, 6) == "havoc_" then
		text = mod:localize("lobby_difficulty_" .. group)
	end
	return { text = text, icon = DangerSettings.danger_levels_by_name.uprising.icon, color = WHITE }
end

function Blueprints.circumstances (room)
	local entries = {}
	local function append (id)
		if not id or id == "default" then
			return
		end
		local settings = CircumstanceTemplates[id]
		local ui = settings and settings.ui
		entries[#entries + 1] = {
			id = id,
			known = ui ~= nil and ui.display_name ~= nil and Managers.localization:exists(
				ui.display_name
			),
			title = ui and localize(ui.display_name, id) or id,
			icon = ui and ui.icon,
			description = ui and localize(ui.description) or "",
			color = GOLD,
		}
	end
	append(room.circumstance_name)
	for _, id in ipairs(room.havoc_circumstances or {}) do
		append(id)
	end
	return entries
end

function Blueprints.detail_rows (room)
	local rows = {}
	local side = room.side_mission
	local objective = side and MissionObjectiveTemplates.side_mission.objectives[side]
	if side and side ~= "default" then
		rows[#rows + 1] = objective
				and { widget_type = "side_mission", widget_data = { side_mission = side } }
			or { widget_type = "detail", title = side, small_icon = true }
	end
	for _, entry in ipairs(Blueprints.circumstances(room)) do
		if entry.known then
			rows[#rows + 1] =
				{ widget_type = "circumstance", widget_data = { circumstance = entry.id } }
		else
			entry.widget_type = "detail"
			rows[#rows + 1] = entry
		end
	end
	return rows
end

local row_passes = {
	{
		pass_type = "rect",
		style_id = "background",
		style = { color = Style.color("row_background") },
	},
	texture_pass("frame", FRAME, 0, 0, 1044, 88, Style.color("row_frame")),
	{
		pass_type = "rect",
		style_id = "selection",
		style = { color = { 90, 90, 163, 204 }, offset = { 0, 0, 1 } },
		visibility_function = function (content)
			return content.selected or content.hotspot.is_hover or content.hotspot.is_focused
		end,
	},
	hotspot_pass("hotspot", 0, 0, 1044, 88),
	texture_pass("map", IMAGE, 10, 6, 68, 77),
	Blueprints.text_pass("title", 96, 9, Layout.mission_text_width, 34, 24),
	Blueprints.text_pass(
		"zone",
		96,
		45,
		Layout.mission_text_width,
		30,
		18,
		Style.color("secondary_text")
	),
	texture_pass("difficulty_icon", "", Columns.difficulty.x, 10, 32, 32),
	Blueprints.text_pass(
		"difficulty",
		Columns.difficulty.x + 42,
		6,
		Columns.difficulty.width - 42,
		40,
		20
	),
	Blueprints.text_pass("lock", Columns.password.x, 18, Columns.password.width, 50, 24),
	Blueprints.text_pass("players", Columns.players.x, 18, Columns.players.width, 50, 20),
	Blueprints.text_pass("region", Columns.region.x, 18, Columns.region.width, 50, 20),
}
row_passes[5].style.material_values = { texture_map = "content/ui/textures/missions/quickplay" }
local focus_frame =
	texture_pass("focus_frame", FRAME, 0, 0, 1044, 88, Style.color("control_frame_hover"))
focus_frame.style.offset[3] = 4
focus_frame.visibility_function = function (content)
	return content.hotspot.is_focused or content.hotspot.is_hover
end
row_passes[#row_passes + 1] = focus_frame
for i = 1, Layout.circumstance_capacity do
	local x = Columns.difficulty.x + (i - 1) * 40
	local icon = texture_pass("circ_icon_" .. i, "", x + 4, 52, 26, 26, GOLD)
	icon.visibility_function = function (content)
		return content["circ_icon_" .. i] ~= nil
	end
	row_passes[#row_passes + 1] = icon
	local symbol = Blueprints.text_pass("circ_text_" .. i, x + 4, 52, 26, 26, 22, GOLD)
	symbol.style.text_horizontal_alignment = "center"
	row_passes[#row_passes + 1] = symbol
	row_passes[#row_passes + 1] = hotspot_pass("circ_hotspot_" .. i, x, 46, 36, 36)
end

Blueprints.room = {
	size = Layout.row_size,
	pass_template = row_passes,
	init = function (grid, widget, entry, callback_name, _, ui_renderer)
		local room = entry.room
		local content, style = widget.content, widget.style
		content.element = entry
		content.hotspot.pressed_callback = callback(grid, callback_name, widget, entry)
		local mission, difficulty = Blueprints.mission(room), Blueprints.difficulty(room)
		content.title =
			Blueprints.crop(ui_renderer, mission.title, style.title, Layout.mission_text_width)
		content.zone = Blueprints.crop(
			ui_renderer,
			Blueprints.room_subtitle(room, mod:get("show_room_names") == true),
			style.zone,
			Layout.mission_text_width
		)
		style.map.material_values.texture_map = mission.texture
			or "content/ui/textures/missions/quickplay"
		content.difficulty_icon, style.difficulty_icon.color =
			difficulty.icon, table.clone(difficulty.color)
		local icon_size = 32
		style.difficulty_icon.size = { icon_size, icon_size }
		style.difficulty_icon.offset =
			{ Columns.difficulty.x + (36 - icon_size) * 0.5, 8 + (36 - icon_size) * 0.5, 2 }
		style.difficulty.text_color = table.clone(difficulty.color)
		style.difficulty.font_size = difficulty.havoc and 28 or 20
		content.difficulty = Blueprints.crop(
			ui_renderer,
			difficulty.text,
			style.difficulty,
			Columns.difficulty.width - 42
		)
		content.region = RoomRegion.short_name(room.region)
		style.region.text_horizontal_alignment = "right"
		content.players = tostring(room.players) .. "/" .. tostring(room.max_players)
		style.players.text_horizontal_alignment = "right"
		style.lock.text_horizontal_alignment = "center"
		style.lock.text_color = Style.password_color(room.password_required)
		content.lock = room.password_required and Blueprints.icons.locked
			or Blueprints.icons.unlocked
		content.circumstances = Blueprints.circumstances(room)
		for i = 1, Layout.circumstance_capacity do
			content["circ_icon_" .. i], content["circ_text_" .. i] = nil, ""
			content["circ_hotspot_" .. i].visible = i <= #content.circumstances
		end
		for i = 1, math.min(Layout.circumstance_capacity, #content.circumstances) do
			local more = i == Layout.circumstance_capacity
				and #content.circumstances > Layout.circumstance_capacity
			local circumstance = content.circumstances[i]
			content["circ_icon_" .. i] = not more and circumstance.icon or nil
			content["circ_text_" .. i] = more and "…" or not circumstance.icon and "?" or ""
			style["circ_text_" .. i].text_color = more and Style.color("header_text")
				or table.clone(circumstance.color or GOLD)
		end
	end,
}

local detail_passes = {
	texture_pass("icon", "", 0, 4, 50, 50, GOLD),
	Blueprints.text_pass("title", 60, 4, 496, 50, 28),
	Blueprints.text_pass("unknown_icon", 0, 4, 50, 50, 28, GOLD),
}
detail_passes[3].style.text_horizontal_alignment = "center"
detail_passes[1].visibility_function = function (content)
	return content.icon ~= nil
end
Blueprints.detail = {
	size = { 564, 58 },
	pass_template = detail_passes,
	init = function (_, widget, entry, _, _, ui_renderer)
		widget.content.icon = entry.icon
		widget.content.unknown_icon = entry.icon and "" or "?"
		widget.style.icon.color = table.clone(entry.color or GOLD)
		if entry.small_icon then
			widget.style.icon.size = { 42, 42 }
			widget.style.icon.offset[2] = 8
		end
		if entry.havoc then
			widget.style.title.font_size = 40
			widget.style.title.text_color = table.clone(GOLD)
		end
		widget.content.title = entry.title
		local title_style = widget.style.title
		title_style.text_vertical_alignment = "top"
		local height = Text.text_height(ui_renderer, entry.title, title_style, { 496, 1000 }, true)
		title_style.size[2] = height
		widget.content.size[2] = math.max(58, height + 8)
		widget.style.unknown_icon.text_color = table.clone(entry.color or GOLD)
		widget.style.unknown_icon.font_size = title_style.font_size
		widget.style.unknown_icon.text_vertical_alignment = "top"
		widget.content.element = entry
	end,
}

local option_passes = {
	{
		pass_type = "logic",
		value = function (_, _, _, content)
			content.using_cursor_navigation = Managers.ui:using_cursor_navigation()
		end,
	},
}
for _, native in ipairs(DropdownPassTemplates.settings_dropdown(380, 48, 380, 1, true)) do
	if native.style_id == "option_hotspot_1" then
		local pass = table.clone(native)
		pass.content_id, pass.style_id = "hotspot", "hotspot"
		pass.style.horizontal_alignment = "left"
		pass.style.offset = { 0, 0, 8 }
		pass.visibility_function = nil
		option_passes[#option_passes + 1] = pass
	elseif native.style_id == "outline_1" then
		local pass = table.clone(native)
		local change = pass.change_function
		pass.style_id = "hover"
		pass.change_function = function (content, style)
			change(content, style)
			style.offset[2] = style.offset[2] - 48
		end
		option_passes[#option_passes + 1] = pass
	elseif native.style_id == "option_text_1" then
		local pass = table.clone(native)
		pass.style_id, pass.value_id = "text", "text"
		pass.style = Blueprints.text_style(20)
		pass.style.default_color = Color.terminal_text_body(255, true)
		pass.style.hover_color = Color.terminal_text_header_selected(255, true)
		pass.style.offset, pass.style.size = { 44, 0, 3 }, { 320, 48 }
		option_passes[#option_passes + 1] = pass
	end
end
option_passes[#option_passes + 1] = Blueprints.text_pass("check", 18, 0, 24, 48, 20)

function Blueprints.update_option_checked (widget, checked)
	widget.content.check = checked and "" or ""
	widget.style.text.default_color = checked and Color.terminal_text_header_selected(255, true)
		or Color.terminal_text_body(255, true)
	widget.style.text.text_color = table.clone(widget.style.text.default_color)
	widget.style.check.text_color = Color.terminal_text_header_selected(255, true)
end

Blueprints.option = {
	size_function = function (_, entry)
		return { entry.width, 48 }
	end,
	pass_template = option_passes,
	init = function (grid, widget, entry, callback_name, _, ui_renderer)
		widget.content.element = entry
		widget.content.anim_exclusive_focus_progress = 1
		widget.content.grow_downwards = true
		widget.content.option_hotspot_1 = widget.content.hotspot
		widget.style.option_text_1 = widget.style.text
		widget.content.hotspot.pressed_callback = callback(grid, callback_name, widget, entry)
		widget.style.hotspot.size = { entry.width, 48 }
		widget.style.hover.size[1] = entry.width
		widget.style.text.size[1] = entry.width - 52
		widget.content.text =
			Blueprints.crop(ui_renderer, entry.label, widget.style.text, entry.width - 52)
		Blueprints.update_option_checked(widget, entry.checked)
	end,
}

function Blueprints.header (scenegraph_id)
	local passes = {
		Blueprints.text_pass("title", 0, 0, 454, 42, 30),
		Blueprints.text_pass("zone", 0, 40, 454, 26, 18, Style.color("secondary_text")),
		Blueprints.text_pass("facts", 34, 70, 420, 30, 20),
		texture_pass("difficulty_icon", "", 0, 74, 26, 26),
		texture_pass("map", IMAGE, 484, 0, 96, 108),
	}
	passes[5].style.material_values = { texture_map = "content/ui/textures/missions/quickplay" }
	return UIWidget.create_definition(passes, scenegraph_id)
end

function Blueprints.tags (scenegraph_id)
	local title = Blueprints.text_pass("title", 0, 0, 580, 22, 16, Style.color("header_text"))
	title.visibility_function = function (content)
		return content.visible
	end
	local passes = { title }
	for i = 1, Layout.tag_capacity do
		passes[#passes + 1] = hotspot_pass("tag_hotspot_" .. i, 0, 26, 0, 32)
		local frame =
			texture_pass("tag_frame_" .. i, FRAME, 0, 26, 0, 32, Style.color("control_frame"))
		frame.visibility_function = function (content)
			return content["tag_text_" .. i] ~= ""
		end
		frame.change_function = function (content, style)
			local hotspot = content["tag_hotspot_" .. i]
			style.color = Style.color(
				(hotspot.is_hover or hotspot.is_focused) and "control_frame_hover"
					or "control_frame"
			)
		end
		passes[#passes + 1] = frame
		passes[#passes + 1] = Blueprints.text_pass("tag_text_" .. i, 10, 26, 0, 32, 15)
	end
	passes[#passes + 1] = Blueprints.text_pass("more", 0, 62, 580, 26, 16, { 255, 169, 191, 153 })
	passes[#passes + 1] = hotspot_pass("more_hotspot", 0, 62, 0, 26)
	local more_frame =
		texture_pass("more_frame", FRAME, -6, 60, 0, 30, Style.color("control_frame_hover"))
	more_frame.visibility_function = function (content)
		return content.more_hotspot.visible
			and (content.more_hotspot.is_hover or content.more_hotspot.is_focused)
	end
	passes[#passes + 1] = more_frame
	return UIWidget.create_definition(
		passes,
		scenegraph_id,
		{ title = mod:localize("lobby_compat_tags") }
	)
end

-- Same native mission-detail blueprints as the preparation view. Their init owns
-- localized descriptions, text measurement and the resulting entry height.
local function mission_detail_blueprint (name)
	local template = MissionDetailsBlueprints.templates[name]
	return {
		pass_template = template.pass_template,
		size = { 564, template.size[2] },
		style_function = function ()
			return table.clone(template.style)
		end,
		init = function (_, widget, entry, _, _, ui_renderer)
			widget.content.element = entry
			template.init(widget, entry.widget_data, ui_renderer)
			if name == "circumstance" then
				local ui = CircumstanceTemplates[entry.widget_data.circumstance].ui
				if not ui.description or not Managers.localization:exists(ui.description) then
					-- The native blueprint falls back to "n/a"; this browser only shows verified descriptions.
					widget.content.body_text = ""
					local title_style = widget.style.circumstance_title
					local title_height = Text.text_height(
						ui_renderer,
						widget.content.circumstance_title,
						title_style,
						{ title_style.size[1], 1000 }
					)
					widget.content.size[2] = math.max(50, title_height)
				end
			end
		end,
	}
end
Blueprints.circumstance = mission_detail_blueprint("circumstance")
Blueprints.side_mission = mission_detail_blueprint("side_mission")

function Blueprints.tooltip (ui_renderer, entries, width, columns, count, remaining)
	local passes, offsets = {}, {}
	local padding, gap = 10, 12
	local texts, natural_column_width = {}, 0
	local text_style = Blueprints.text_style(18)
	for index = 1, count do
		local entry = entries[index]
		local text = entry.title or ""
		if entry.description and entry.description ~= "" then
			text = text .. "\n" .. entry.description
		end
		texts[index] = text
		local inset = (entry.icon or entry.icon_text) and 34 or 0
		natural_column_width = math.max(
			natural_column_width,
			Blueprints.text_width(ui_renderer, text, text_style) + inset
		)
	end
	local natural_width = padding * 2 + natural_column_width * columns + gap * (columns - 1)
	local remaining_text = remaining
		and remaining > 0
		and mod:localize("lobby_more_count", remaining)
	if remaining_text then
		natural_width = math.max(
			natural_width,
			padding * 2
				+ Blueprints.text_width(ui_renderer, remaining_text, Blueprints.text_style(16))
		)
	end
	width = math.min(width, natural_width)
	local column_width = (width - padding * 2 - gap * (columns - 1)) / columns
	local rows_per_column = math.max(1, math.ceil(count / columns))
	local height = padding
	for index = 1, count do
		local entry = entries[index]
		local column = math.floor((index - 1) / rows_per_column)
		local y = offsets[column] or padding
		local x = padding + column * (column_width + gap)
		local has_icon = entry.icon or entry.icon_text
		local inset = has_icon and 34 or 0
		local text = texts[index]
		local pass = Blueprints.text_pass(
			"line_" .. index,
			x + inset,
			y,
			column_width - inset,
			28,
			18,
			entry.text_color
		)
		pass.style.text_vertical_alignment = "top"
		local text_height =
			Text.text_height(ui_renderer, text, pass.style, { column_width - inset, 1000 }, true)
		local row_height = math.max(26, math.ceil(text_height))
		pass.value, pass.style.size[2] = text, row_height
		passes[#passes + 1] = pass
		if entry.icon then
			passes[#passes + 1] = {
				pass_type = "texture",
				value = entry.icon,
				style = {
					offset = { x, y, 3 },
					size = { 26, 26 },
					color = table.clone(entry.color or GOLD),
				},
			}
		elseif entry.icon_text then
			local symbol =
				Blueprints.text_pass("symbol_" .. index, x, y, 26, 26, 22, entry.color or GOLD)
			symbol.style.text_horizontal_alignment = "center"
			symbol.value = entry.icon_text
			passes[#passes + 1] = symbol
		end
		offsets[column] = y + row_height + 6
		height = math.max(height, y + row_height)
	end
	if remaining and remaining > 0 then
		local footer_gap = count > 0 and 6 or 0
		local footer = Blueprints.text_pass(
			"remaining",
			padding,
			height + footer_gap,
			width - padding * 2,
			26,
			16,
			Style.color("secondary_text")
		)
		footer.value = remaining_text
		passes[#passes + 1] = footer
		height = height + footer_gap + 26
	end
	height = height + padding
	table.insert(passes, 1, {
		pass_type = "texture",
		value = FRAME,
		style = {
			scale_to_material = true,
			size = { width, height },
			offset = { 0, 0, 1 },
			color = Style.color("control_frame_hover"),
		},
	})
	table.insert(
		passes,
		1,
		{ pass_type = "rect", style = { size = { width, height }, color = { 250, 13, 24, 33 } } }
	)
	return UIWidget.create_definition(passes, "tooltip"), height, width
end

return Blueprints
