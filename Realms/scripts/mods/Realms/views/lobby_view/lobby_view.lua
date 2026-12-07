local mod = get_mod("Realms")
local ScriptWorld = require("scripts/foundation/utilities/script_world")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIScenegraph = require("scripts/managers/ui/ui_scenegraph")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UIResolution = require("scripts/managers/ui/ui_resolution")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local Text = require("scripts/utilities/ui/text")
local ScrollbarPassTemplates = require("scripts/ui/pass_templates/scrollbar_pass_templates")
local ViewElementGrid = mod:io_dofile("Realms/scripts/mods/Realms/views/realms_view_grid")
local ViewElementInputLegend =
	require("scripts/ui/view_elements/view_element_input_legend/view_element_input_legend")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local MissionTypes = require("scripts/settings/mission/mission_types")
local DangerSettings = require("scripts/settings/difficulty/danger_settings")
local RegionLocalizations = require("scripts/settings/backend/region_localization")
local RoomRegion = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_region")
local RegionCache = mod:io_dofile("Realms/scripts/mods/Realms/core/room_region")
local Style = mod:io_dofile("Realms/scripts/mods/Realms/views/realms_view_style")
local Layout = mod:io_dofile("Realms/scripts/mods/Realms/views/lobby_view/lobby_view_layout")
local Blueprints =
	mod:io_dofile("Realms/scripts/mods/Realms/views/lobby_view/lobby_view_blueprints")
local definitions =
	mod:io_dofile("Realms/scripts/mods/Realms/views/lobby_view/lobby_view_definitions")
-- Process-local DMF state survives closing the view and mod reloads, not game restarts.
local filter_state = mod:persistent_table("lobby_filters")

local DIFFICULTY_GROUPS = {
	"uprising",
	"malice",
	"heresy",
	"damnation",
	"auric",
	"havoc_1_29",
	"havoc_30_34",
	"havoc_35_39",
	"havoc_40_plus",
	"nonstandard",
}
local FOCUS_ORDER = {
	"mission_button",
	"difficulty_button",
	"password_button",
	"region_button",
	"search_button",
	"room_grid",
	"join_button",
	"manual_button",
	"enable_button",
	"detail_tags",
}

local FOCUS_INDEX = {}
for index, name in ipairs(FOCUS_ORDER) do
	FOCUS_INDEX[name] = index
end

RealmsLobbyView = class("RealmsLobbyView", "BaseView")

RealmsLobbyView.init = function (self, settings, context)
	self._rooms = {}
	self._selected_filters = { mission = {}, difficulty = {}, password = {}, region = {} }
	self._committed_filters = {}
	self._focus_index = 1
	self._search_generation = 0
	self._alive = false
	local name = self.__class_name .. "_ui_world"
	self._ui_world = Managers.ui:create_world(name, 10, "ui", settings.name)
	self._ui_viewport_name = name .. "_viewport"
	Managers.ui:create_viewport(self._ui_world, self._ui_viewport_name, "overlay", 1)
	local renderer =
		Managers.ui:create_renderer(self.__class_name .. "_ui_renderer", self._ui_world)
	RealmsLobbyView.super.init(self, definitions, settings, { ui_renderer = renderer })
	local tooltip_name = self.__class_name .. "_tooltip"
	self._tooltip_world =
		Managers.ui:create_world(tooltip_name .. "_world", 13, "ui", settings.name)
	self._tooltip_viewport_name = tooltip_name .. "_viewport"
	Managers.ui:create_viewport(self._tooltip_world, self._tooltip_viewport_name, "overlay", 1)
	self._tooltip_renderer =
		Managers.ui:create_renderer(tooltip_name .. "_renderer", self._tooltip_world)
	self._pass_draw = false
end

RealmsLobbyView.ui_renderer = function (self)
	return self._ui_renderer
end

RealmsLobbyView._setup_grid = function (self, name, size, layer, spacing, background)
	local settings = {
		grid_size = table.clone(size),
		mask_size = table.clone(size),
		grid_spacing = { 0, spacing or 0 },
		edge_padding = 0,
		top_padding = 0,
		bottom_chin = name == "detail_grid" and 20 or 0,
		background_passes = background and {
			{ pass_type = "rect", style = { color = Color.black(255, true) } },
		} or nil,
		title_height = 0,
		hide_background = not background,
		hide_dividers = true,
		use_terminal_background = false,
		resource_renderer_background = background or false,
		scrollbar_pass_templates = ScrollbarPassTemplates.terminal_scrollbar,
		scrollbar_width = 8,
		scrollbar_vertical_margin = 0, -- Native grid updates already inset the rail by 20 at each end.
		enable_gamepad_scrolling = name == "detail_grid",
		use_is_focused_for_navigation = false,
		use_select_on_focused = false,
	}
	local grid = self:_add_element(ViewElementGrid, name, layer, settings, name)
	Managers.ui._view_handler:register_view_world(
		self.view_name,
		Managers.world:world_name(grid._world),
		name == "dropdown" and 12 or 11
	)
	grid:update_grid_height(size[2], size[2])
	self:_update_element_position(name, grid)
	grid:set_empty_message("")
	return grid
end

-- Anchor the visible content, not the padded native render target.
RealmsLobbyView._update_element_position = function (self, name, element, use_local_position)
	RealmsLobbyView.super._update_element_position(self, name, element, use_local_position)
	if element.render_padding then
		local position = self:_scenegraph_world_position(name)
		local background_y = element._ui_scenegraph.grid_background_pivot.position[2]
		element:set_pivot_offset(position[1], position[2] - background_y)
	end
end

RealmsLobbyView.on_enter = function (self)
	RealmsLobbyView.super.on_enter(self)
	self._alive = true
	self._room_grid = self:_setup_grid("room_grid", Layout.list_grid_size, 10, Layout.row_spacing)
	self._detail_grid = self:_setup_grid(
		"detail_grid",
		{ 580, Layout.detail_bottom - Layout.detail_more_content_top },
		10,
		Layout.row_spacing
	)
	self._dropdown_grid = self:_setup_grid("dropdown", { 380, 240 }, 30, 0, true)
	self._dropdown_grid:set_visibility(false)
	self:_present_grid(self._room_grid, {})
	self:_present_grid(self._detail_grid, {})
	self:_present_grid(self._dropdown_grid, {})
	self:_setup_filter_options()
	self:_restore_filters()
	local header = self._widgets_by_name.list_header
	for name, style in pairs(header.style) do
		header.content[name] =
			Blueprints.crop(self._ui_renderer, header.content[name], style, style.size[1])
	end
	for _, name in ipairs(Layout.filter_names) do
		self._widgets_by_name[name .. "_button"].content.hotspot.pressed_callback =
			callback(self, "cb_on_filter_pressed", name)
	end
	self._widgets_by_name.search_button.content.hotspot.pressed_callback =
		callback(self, "cb_on_search_pressed")
	self._widgets_by_name.manual_button.content.hotspot.pressed_callback =
		callback(self, "cb_on_manual_pressed")
	self._widgets_by_name.join_button.content.hotspot.pressed_callback =
		callback(self, "cb_on_join_pressed")
	self._widgets_by_name.enable_button.content.hotspot.pressed_callback =
		callback(self, "cb_on_enable_pressed")
	self._input_legend_element = self:_add_element(ViewElementInputLegend, "input_legend", 100)
	self._input_legend_element:add_entry(
		"loc_class_selection_button_back",
		"back",
		nil,
		callback(self, "_on_back_pressed"),
		"left_alignment"
	)
	self._input_legend_element:add_entry(
		"loc_realms_scroll_details",
		"navigate_controller_right",
		function ()
			return not self._using_cursor_navigation
				and not self._dropdown
				and self._selected_index ~= nil
				and self._detail_grid ~= nil
				and (self._detail_grid:scroll_length() or 0) > 0
		end,
		nil,
		"right_alignment"
	)
	self._wait_for_ready = true
	self:_clear_results()
	self:_update_filter_labels()
	self:_update_controls()
end

RealmsLobbyView._present_grid = function (self, grid, rows, pressed)
	grid:present_grid_layout(rows, definitions.blueprints, pressed, nil, nil, nil, function ()
		grid:set_handle_grid_navigation(false)
	end)
end

local function region_options ()
	local options = {}
	for _, region in ipairs(RegionCache.ordered_regions()) do
		local key = RegionLocalizations[region.id]
		options[#options + 1] = {
			id = region.id,
			label = region.id == RoomRegion.UNKNOWN and mod:localize("lobby_region_unknown")
				or key and Managers.localization:exists(key) and Localize(key)
				or region.short,
		}
	end
	return options
end

RealmsLobbyView._setup_filter_options = function (self)
	local missions = {}
	-- The displayed universe comes from actual adventure mission templates. Hub and
	-- onboarding templates are not silently included in Other's exclusion set.
	for id, mission in pairs(MissionTemplates) do
		if
			mission.mechanism_name == "adventure"
			and MissionTypes[mission.mission_type]
			and mission.mission_name
		then
			local label = Managers.localization:exists(mission.mission_name)
					and Localize(mission.mission_name)
				or id
			missions[#missions + 1] = { id = id, label = label }
		end
	end
	table.sort(missions, function (a, b)
		return a.label == b.label and a.id < b.id or a.label < b.label
	end)
	missions[#missions + 1] =
		{ id = "__other", other = true, label = mod:localize("lobby_other_missions") }
	local difficulty = {}
	for _, group in ipairs(DIFFICULTY_GROUPS) do
		local level = DangerSettings.danger_levels_by_name[group]
		difficulty[#difficulty + 1] = {
			id = group,
			label = level and Localize(level.display_name)
				or mod:localize("lobby_difficulty_" .. group),
		}
	end
	self._filter_options = {
		region = region_options(),
		mission = missions,
		difficulty = difficulty,
		password = {
			{ id = "no", label = mod:localize("lobby_no_password") },
			{ id = "yes", label = mod:localize("lobby_has_password") },
		},
	}
end

RealmsLobbyView._restore_filters = function (self)
	local saved = filter_state.selected_filters
	for _, name in ipairs(Layout.filter_names) do
		local values = type(saved) == "table" and saved[name]
		local selected = {}
		self._selected_filters[name] = selected
		if type(values) == "table" then
			for _, option in ipairs(self._filter_options[name]) do
				if values[option.id] == true then
					selected[option.id] = true
				end
			end
		end
	end
	-- Rebuild against today's mission universe, not a saved exclusion list.
	self._committed_filters = self:_search_filters()
end

RealmsLobbyView._search_filters = function (self)
	local selected = self._selected_filters
	local filters =
		{ mission_ids = {}, known_mission_ids = {}, difficulty_groups = {}, regions = {} }
	for _, option in ipairs(self._filter_options.mission) do
		if option.other then
			filters.include_other_missions = selected.mission[option.id] == true
		else
			filters.known_mission_ids[#filters.known_mission_ids + 1] = option.id
			if selected.mission[option.id] then
				filters.mission_ids[#filters.mission_ids + 1] = option.id
			end
		end
	end
	for _, option in ipairs(self._filter_options.difficulty) do
		if selected.difficulty[option.id] then
			filters.difficulty_groups[#filters.difficulty_groups + 1] = option.id
		end
	end
	for _, option in ipairs(self._filter_options.region) do
		if selected.region[option.id] then
			filters.regions[#filters.regions + 1] = option.id
		end
	end
	local yes, no = selected.password.yes, selected.password.no
	if yes and not no then
		filters.password_required = true
	elseif no and not yes then
		filters.password_required = false
	end
	return filters
end

RealmsLobbyView._update_filter_labels = function (self)
	for _, name in ipairs(Layout.filter_names) do
		local count, single = 0
		for _, option in ipairs(self._filter_options[name]) do
			if self._selected_filters[name][option.id] then
				count, single = count + 1, option.label
			end
		end
		local label = count == 0 and mod:localize("lobby_any")
			or count == 1 and single
			or mod:localize("lobby_selected_count", count)
		local widget = self._widgets_by_name[name .. "_button"]
		widget.content.original_text = Blueprints.crop(
			self._ui_renderer,
			label,
			widget.style.text,
			Layout.filters[name].width - 72
		)
	end
end

RealmsLobbyView.cb_on_filter_pressed = function (self, name)
	if not mod._eos.enabled() or self._search_pending then
		return
	end
	if self._dropdown == name then
		self:_close_dropdown()
		return
	end
	self._requested_dropdown = name
end

RealmsLobbyView._open_dropdown = function (self, name)
	if name == "region" then
		self._filter_options.region = region_options()
	end
	self._dropdown, self._option_index = name, 1
	self._detail_grid:set_scrollbar_progress(self._detail_grid:scrollbar_progress(), true)
	local spec = Layout.filters[name]
	local height = math.min(5, #self._filter_options[name]) * Layout.option_height
	self:_set_scenegraph_position("dropdown", spec.x, Layout.filter_bottom)
	self:_set_scenegraph_size("dropdown", spec.width, height)
	Managers.ui:play_2d_sound(UISoundEvents.default_dropdown_expand)
	self._dropdown_grid._menu_settings.grid_size[1] = spec.width
	self._dropdown_grid._menu_settings.mask_size[1] = spec.width
	self._dropdown_grid:update_grid_height(height, height)
	self:_update_element_position("dropdown", self._dropdown_grid)
	self._dropdown_grid:set_visibility(true)
	self:_present_options()
end

RealmsLobbyView._present_options = function (self)
	local rows = {}
	local name = self._dropdown
	for _, option in ipairs(self._filter_options[name]) do
		rows[#rows + 1] = {
			widget_type = "option",
			id = option.id,
			label = option.label,
			checked = self._selected_filters[name][option.id] == true,
			width = Layout.filters[name].width - (#self._filter_options[name] > 5 and 16 or 0),
		}
	end
	self:_present_grid(self._dropdown_grid, rows, callback(self, "cb_on_option_pressed"))
end

RealmsLobbyView.cb_on_option_pressed = function (self, widget, entry)
	local selected = self._selected_filters[self._dropdown]
	selected[entry.id] = not selected[entry.id] or nil
	entry.checked = selected[entry.id] == true
	Blueprints.update_option_checked(widget, entry.checked)
	self:_update_filter_labels()
end

RealmsLobbyView._close_dropdown = function (self)
	if self._dropdown then
		Managers.ui:play_2d_sound(UISoundEvents.default_dropdown_minimize)
	end
	self._dropdown, self._requested_dropdown = nil, nil
	self._dropdown_grid:set_visibility(false)
end

RealmsLobbyView._clear_results = function (self)
	self._rooms, self._selected_index = {}, nil
	self._requested_room_index, self._focused_tag = nil, nil
	self:_present_grid(self._room_grid, {})
	self:_present_grid(self._detail_grid, {})
	self._widgets_by_name.detail_header.content.visible = false
	self._widgets_by_name.detail_tags.content.visible = false
	self._widgets_by_name.join_status.content.visible = false
	self._widgets_by_name.join_button.visible = false
	self._detail_grid:set_visibility(false)
	self._widgets_by_name.list_footer.content.text = ""
	self:_clear_tooltip()
end

RealmsLobbyView.cb_on_search_pressed = function (self)
	if self._search_pending or not mod._eos.enabled() then
		return
	end
	self._committed_filters = self:_search_filters()
	local selected = {}
	for _, name in ipairs(Layout.filter_names) do
		selected[name] = table.clone(self._selected_filters[name])
	end
	filter_state.selected_filters = selected
	self:_search_rooms()
end

RealmsLobbyView._cancel_room_search = function (self)
	local request_id = self._search_request_id
	self._search_request_id = nil
	if request_id then
		mod._eos.cancel_room_search(request_id)
	end
end

RealmsLobbyView._search_rooms = function (self)
	if self._search_pending or not mod._eos.enabled() then
		return
	end
	self:_close_dropdown()
	self._wait_for_ready = false
	self:_clear_results()
	self._search_pending = true
	self._room_grid:set_loading_state(true)
	self._search_generation = self._search_generation + 1
	local generation = self._search_generation
	local started, request_or_error = mod._eos.search_rooms(function (rooms, message)
		if not self._alive or self._search_generation ~= generation then
			return
		end
		self._search_request_id = nil
		self._search_pending = false
		self._room_grid:set_loading_state(false)
		if not rooms then
			self:_notify_search_failure(message)
			return
		end
		self._rooms = rooms
		local rows = {}
		for index, room in ipairs(rooms) do
			rows[index] = { widget_type = "room", room = room, index = index }
		end
		self:_present_grid(self._room_grid, rows, callback(self, "cb_on_room_pressed"))
		self._widgets_by_name.list_footer.content.text = mod:localize("lobby_found_count", #rooms)
		if #rooms > 0 then
			self._focus_index = FOCUS_INDEX.room_grid
			self:_select_room(1)
		end
	end, 100, self._committed_filters)
	if not started then
		self._search_pending = false
		self._room_grid:set_loading_state(false)
		self:_notify_search_failure(request_or_error)
	else
		self._search_request_id = request_or_error
	end
	self:_update_controls()
end

RealmsLobbyView._notify_search_failure = function (self, message)
	mod:notify("%s", mod:localize("lobby_search_failed") .. (message and (" " .. message) or ""))
end

RealmsLobbyView.cb_on_room_pressed = function (self, widget, entry)
	self._focus_index = self._using_cursor_navigation and FOCUS_INDEX.room_grid
		or FOCUS_INDEX.join_button
	self:_select_room(entry.index)
end

RealmsLobbyView._select_room = function (self, index)
	if self._rooms[index] then
		self._selected_index = index
		self._requested_room_index = index
	end
end

RealmsLobbyView._present_room_details = function (self, index)
	local room = self._rooms[index]
	if not room then
		return
	end
	self._selected_index = index
	self:_clear_tooltip()
	local mission = Blueprints.mission(room)
	local header = self._widgets_by_name.detail_header
	header.content.visible = true
	header.content.title =
		Blueprints.crop(self._ui_renderer, mission.title, header.style.title, 454)
	header.content.zone = Blueprints.crop(self._ui_renderer, mission.zone, header.style.zone, 454)
	local difficulty = Blueprints.difficulty(room)
	header.content.difficulty_icon = difficulty.icon
	header.style.difficulty_icon.color = table.clone(difficulty.color)
	local password_text = (
		room.password_required and Blueprints.icons.locked or Blueprints.icons.unlocked
	)
		.. " "
		.. mod:localize(room.password_required and "lobby_has_password" or "lobby_no_password")
	header.content.facts = difficulty.text
		.. "    "
		.. Blueprints.icons.players
		.. " "
		.. tostring(room.players)
		.. "/"
		.. tostring(room.max_players)
		.. "    "
		.. Text.apply_color_to_text(password_text, Style.password_color(room.password_required))
	header.style.map.material_values.texture_map = mission.texture
		or "content/ui/textures/missions/quickplay"
	self:_layout_tags(room)
	self:_present_grid(self._detail_grid, Blueprints.detail_rows(room))
	self:_update_controls()
end

RealmsLobbyView._layout_tags = function (self, room)
	local widget = self._widgets_by_name.detail_tags
	local content, style = widget.content, widget.style
	local compat = room.compat or {}
	local tags = compat.tags or {}
	local x, shown = 0, 0
	content.full_tags = {}
	for index, tag in ipairs(tags) do
		content.full_tags[index] = Blueprints.tag_text(tag)
	end
	for i = 1, Layout.tag_capacity do
		local id = "tag_text_" .. i
		content[id] = ""
		content["tag_hotspot_" .. i].visible = false
	end
	for index, tag in ipairs(content.full_tags) do
		if index > Layout.tag_capacity then
			break
		end
		local id = "tag_text_" .. index
		local natural = Blueprints.text_width(self._ui_renderer, tag, style[id]) + 24
		local remaining = 580 - x
		local width = math.min(natural, 286)
		if width > remaining then
			if remaining < 120 then
				break
			end
			width = remaining
		end
		shown = index
		content[id] = Blueprints.crop(self._ui_renderer, tag, style[id], width - 24)
		style[id].offset[1], style[id].size[1] = x + 12, width - 24
		local frame, hotspot = style["tag_frame_" .. index], style["tag_hotspot_" .. index]
		frame.offset[1], frame.size[1] = x, width
		hotspot.offset[1], hotspot.size[1] = x, width
		content["tag_hotspot_" .. index].visible = true
		x = x + width + 8
	end
	local total = type(compat.count) == "number" and math.max(compat.count, #tags) or #tags
	local more = math.max(0, total - shown)
	content.shown = shown
	content.more = more > 0 and mod:localize("lobby_more_count", more) or ""
	content.unreceived = math.max(0, total - #tags)
	style.more_hotspot.size[1] = more > 0
			and Blueprints.text_width(self._ui_renderer, content.more, style.more)
		or 0
	style.more_frame.size[1] = style.more_hotspot.size[1] + 12
	content.more_hotspot.visible = more > 0
	content.visible = shown > 0 or more > 0
	local top = content.visible
			and (more > 0 and Layout.detail_more_content_top or Layout.detail_tags_content_top)
		or Layout.detail_content_top
	local bottom = (room.protocol_mismatch or not room.joinable) and Layout.detail_status_y - 8
		or Layout.detail_bottom
	self:_set_scenegraph_position("detail_grid", 1242, top)
	self:_force_update_scenegraph()
	self._detail_grid:update_grid_height(bottom - top, bottom - top)
	self:_update_element_position("detail_grid", self._detail_grid)
end

RealmsLobbyView.cb_on_enable_pressed = function (self)
	mod:set("enable_crossplay", true, true)
	self._wait_for_ready = true
	self:_update_controls()
end

RealmsLobbyView.cb_on_manual_pressed = function (self)
	self:_close_dropdown()
	mod.open_join_view()
end

local function join_room (view_name, room, password)
	local accepted, why = mod._eos.join_room(room, password)
	if not accepted then
		return false, why
	end
	if Managers.ui:view_active(view_name) and not Managers.ui:is_view_closing(view_name) then
		Managers.ui:close_view(view_name)
	end
	return true
end

RealmsLobbyView.cb_on_join_pressed = function (self)
	local room = self._selected_index and self._rooms[self._selected_index]
	if not room or not room.joinable or room.protocol_mismatch then
		return
	end
	local view_name = self.view_name
	if room.password_required then
		mod.open_join_view({
			submit = function (password)
				return join_room(view_name, room, password)
			end,
			cancel = function () end,
		})
	else
		local accepted, why = join_room(view_name, room, "")
		if not accepted then
			mod:notify("%s", why)
		end
	end
end

local NAVIGATION = {
	mission_button = { right = "difficulty_button", down = "room_grid" },
	difficulty_button = {
		left = "mission_button",
		right = "password_button",
		down = "room_grid",
	},
	password_button = {
		left = "difficulty_button",
		right = "region_button",
		down = "join_button",
	},
	region_button = {
		left = "password_button",
		right = "search_button",
		up = "manual_button",
		down = "join_button",
	},
	search_button = { left = "region_button", up = "manual_button", down = "join_button" },
	manual_button = { down = "search_button", left = "region_button" },
	join_button = { left = "room_grid", up = "region_button" },
	room_grid = { right = "join_button", up = "mission_button" },
}

RealmsLobbyView._tag_targets = function (self)
	local widget = self._widgets_by_name.detail_tags
	local content, targets = widget.content, {}
	if not content.visible then
		return targets
	end
	local position = self:_scenegraph_world_position("detail_tags")
	for index = 1, Layout.tag_capacity + 1 do
		local id = index <= Layout.tag_capacity and "tag_hotspot_" .. index or "more_hotspot"
		local style = widget.style[id]
		if content[id].visible then
			targets[#targets + 1] = {
				index = index,
				x = position[1] + style.offset[1] + style.size[1] / 2,
				y = position[2] + style.offset[2] + style.size[2] / 2,
			}
		end
	end
	return targets
end

RealmsLobbyView._nearest_tag = function (self, x, y)
	local nearest, distance
	for _, target in ipairs(self:_tag_targets()) do
		local candidate = (target.x - x) ^ 2 + (target.y - y) ^ 2
		if not distance or candidate < distance then
			nearest, distance = target, candidate
		end
	end
	return nearest, distance
end

RealmsLobbyView._navigate_tag = function (self, direction)
	local targets = self:_tag_targets()
	local current
	for _, target in ipairs(targets) do
		if target.index == self._focused_tag then
			current = target
		end
	end
	if not current then
		return
	end
	local nearest, distance
	for _, target in ipairs(targets) do
		local dx, dy = target.x - current.x, target.y - current.y
		local horizontal = direction == "left" or direction == "right"
		local forward = direction == "left" and -dx
			or direction == "right" and dx
			or direction == "up" and -dy
			or dy
		if forward > 0 and (not horizontal or math.abs(dy) < 1) then
			local candidate = forward + math.abs(horizontal and dy or dx) * 2
			if not distance or candidate < distance then
				nearest, distance = target, candidate
			end
		end
	end
	if nearest then
		self._focused_tag = nearest.index
	elseif direction == "left" then
		self._focus_index = FOCUS_INDEX.room_grid
		self._room_grid:scroll_to_grid_index(self._selected_index, true)
	elseif direction == "down" then
		self._focus_index = FOCUS_INDEX.join_button
	elseif direction == "up" then
		local name, delta
		for index = 1, 5 do
			local button = FOCUS_ORDER[index]
			local position = self:_scenegraph_world_position(button)
			local width = self._ui_scenegraph[button].size[1]
			local candidate = math.abs(position[1] + width / 2 - current.x)
			if not delta or candidate < delta then
				name, delta = button, candidate
			end
		end
		self._focus_index = FOCUS_INDEX[name]
	end
end

RealmsLobbyView._can_focus = function (self, name)
	if name == "manual_button" then
		return true
	elseif name == "enable_button" then
		return not mod._eos.enabled()
	elseif not mod._eos.enabled() then
		return false
	elseif name == "search_button" then
		return true
	elseif self._search_pending then
		return false
	elseif name == "room_grid" then
		return #self._rooms > 0
	elseif name == "join_button" then
		return self._selected_index and self._rooms[self._selected_index] ~= nil
	elseif name == "detail_tags" then
		return self._selected_index
			and self._rooms[self._selected_index] ~= nil
			and self._widgets_by_name.detail_tags.content.visible == true
	end
	return FOCUS_INDEX[name] ~= nil
end

RealmsLobbyView._navigate_focus = function (self, direction)
	local focus = FOCUS_ORDER[self._focus_index]
	local target
	if not mod._eos.enabled() then
		if focus == "manual_button" and direction == "left" then
			target = "enable_button"
		elseif focus == "enable_button" and direction == "right" then
			target = "manual_button"
		end
	elseif focus == "detail_tags" then
		self:_navigate_tag(direction)
		return
	elseif focus == "room_grid" and (direction == "up" or direction == "down") then
		local index = (self._selected_index or 1) + (direction == "up" and -1 or 1)
		if index < 1 then
			target = "mission_button"
		elseif index <= #self._rooms then
			self:_select_room(index)
			self._room_grid:focus_grid_index(self._selected_index, nil, true)
			self._room_grid:scroll_to_grid_index(self._selected_index, true)
		end
	else
		target = NAVIGATION[focus] and NAVIGATION[focus][direction]
	end
	if self:_can_focus("detail_tags") then
		local tag
		if
			focus == "join_button" and direction == "up"
			or target == "join_button" and direction == "down"
		then
			local position = self:_scenegraph_world_position(focus)
			local size = self._ui_scenegraph[focus].size
			tag = self:_nearest_tag(position[1] + size[1] / 2, position[2] + size[2] / 2)
		elseif focus == "room_grid" and direction == "right" then
			local row = self._room_grid:widgets()[self._selected_index]
			local pivot = self._room_grid:scenegraph_world_position("grid_content_pivot")
			local x, y =
				pivot[1] + Layout.row_size[1], pivot[2] + row.offset[2] + Layout.row_size[2] / 2
			local distance
			tag, distance = self:_nearest_tag(x, y)
			local position = self:_scenegraph_world_position("join_button")
			local size = self._ui_scenegraph.join_button.size
			if
				tag
				and distance
					> (position[1] + size[1] / 2 - x) ^ 2 + (position[2] + size[2] / 2 - y) ^ 2
			then
				tag = nil
			end
		end
		if tag then
			target, self._focused_tag = "detail_tags", tag.index
		end
	end
	if target and self:_can_focus(target) then
		self._focus_index = FOCUS_INDEX[target]
		if target == "room_grid" then
			self._room_grid:scroll_to_grid_index(self._selected_index, true)
		end
	end
end

RealmsLobbyView._update_controls = function (self)
	local enabled = mod._eos.enabled()
	if
		not enabled
		and (
			self._browser_enabled
			or self._selected_index
			or #self._rooms > 0
			or self._search_pending
			or self._dropdown
		)
	then
		self._search_generation = self._search_generation + 1
		self:_cancel_room_search()
		self._search_pending = false
		self._wait_for_ready = true
		self._room_grid:set_loading_state(false)
		self:_close_dropdown()
		self:_clear_results()
	end
	self._browser_enabled = enabled
	local modal = self._dropdown ~= nil
	local room = enabled and self._selected_index and self._rooms[self._selected_index]
	self._widgets_by_name.detail_header.visible = not not room
	self._widgets_by_name.detail_tags.visible = not not room
	self._widgets_by_name.join_button.visible = not not room
	self._detail_grid:set_visibility(not not room)
	local status
	if room then
		if room.protocol_mismatch then
			status = Localize("loc_realms_protocol_mismatch")
		elseif not room.joinable then
			status = room.players >= room.max_players and Localize("loc_realms_server_full")
				or mod:localize("lobby_not_accepting_joins")
		end
	end
	self._widgets_by_name.join_status.content.visible = status ~= nil
	self._widgets_by_name.join_status.content.text = status or ""
	self._widgets_by_name.disabled_panel.content.visible = not enabled
	self._widgets_by_name.list_header.content.visible = enabled
	self._widgets_by_name.disabled_text.content.visible = not enabled
	self._widgets_by_name.enable_button.content.visible = not enabled
	self._widgets_by_name.enable_button.content.hotspot.disabled = enabled or modal
	self._widgets_by_name.search_button.content.hotspot.disabled = not enabled
		or self._search_pending
		or modal
	self._widgets_by_name.join_button.content.hotspot.disabled = not enabled
		or self._search_pending
		or modal
		or not room
		or not room.joinable
		or room.protocol_mismatch == true
	self._widgets_by_name.manual_button.content.hotspot.disabled = modal
	self._widgets_by_name.manual_button.content.original_text =
		mod:localize(enabled and "lobby_manual_join" or "lobby_manual_join_direct")
	for _, name in ipairs(Layout.filter_names) do
		self._widgets_by_name[name .. "_button"].content.hotspot.disabled = not enabled
			or self._search_pending
			or modal and self._dropdown ~= name
	end
	self._room_grid:set_visibility(enabled)
	local controller = not self._using_cursor_navigation
	local focus = FOCUS_ORDER[self._focus_index]
	if not self:_can_focus(focus) then
		focus = not enabled and "enable_button"
			or self._search_pending and "search_button"
			or room and "room_grid"
			or "mission_button"
		self._focus_index = FOCUS_INDEX[focus]
	end
	for _, name in ipairs({
		"mission_button",
		"difficulty_button",
		"password_button",
		"region_button",
		"search_button",
		"join_button",
		"manual_button",
		"enable_button",
	}) do
		Style.focus_button(self._widgets_by_name[name], controller and not modal and focus == name)
	end
	for _, name in ipairs(Layout.filter_names) do
		self._widgets_by_name[name .. "_button"].content.gamepad_action = nil
	end
	for index, widget in ipairs(self._room_grid:widgets() or {}) do
		widget.content.selected = index == self._selected_index
		widget.content.hotspot.is_focused = controller
			and not modal
			and focus == "room_grid"
			and index == self._selected_index
		widget.content.hotspot.use_is_focused = true
	end
	for index, widget in ipairs(self._dropdown_grid:widgets() or {}) do
		widget.content.hotspot.is_focused = controller and modal and index == self._option_index
		widget.content.hotspot.is_selected = widget.content.hotspot.is_focused
		widget.content.hotspot.use_is_focused = true
	end
	local tags = self._widgets_by_name.detail_tags.content
	if focus == "detail_tags" then
		local id = self._focused_tag
			and (
				self._focused_tag <= Layout.tag_capacity and "tag_hotspot_" .. self._focused_tag
				or "more_hotspot"
			)
		if not id or not tags[id].visible then
			local target = self:_tag_targets()[1]
			self._focused_tag = target and target.index
		end
	end
	for index = 1, Layout.tag_capacity + 1 do
		local id = index <= Layout.tag_capacity and "tag_hotspot_" .. index or "more_hotspot"
		local hotspot = tags[id]
		hotspot.is_focused = controller
			and not modal
			and focus == "detail_tags"
			and self._focused_tag == index
		hotspot.use_is_focused = true
	end
end

RealmsLobbyView._on_navigation_input_changed = function (self)
	RealmsLobbyView.super._on_navigation_input_changed(self)
	if not self._using_cursor_navigation then
		self._focus_index = not mod._eos.enabled() and FOCUS_INDEX.enable_button
			or self._selected_index and FOCUS_INDEX.room_grid
			or FOCUS_INDEX.mission_button
		if self._dropdown then
			self._dropdown_grid:focus_grid_index(self._option_index, nil, true)
			self._dropdown_grid:scroll_to_grid_index(self._option_index, true)
		end
	end
end

RealmsLobbyView._handle_input = function (self, input_service, dt, t)
	RealmsLobbyView.super._handle_input(self, input_service, dt, t)
	if self._dropdown then
		if input_service:get("left_pressed") then
			local cursor = UIResolution.inverse_scale_vector(
				input_service:get("cursor"),
				1 / self._render_scale
			)
			local position = self:_scenegraph_world_position("dropdown")
			local size =
				Vector3(Layout.filters[self._dropdown].width, self._dropdown_grid:grid_height(), 0)
			if not math.point_is_inside_2d_box(cursor, position, size) then
				self:_close_dropdown()
				self._dismissed_dropdown = true
				return
			end
		end
		if self._using_cursor_navigation then
			return
		end
		local change = input_service:get("navigate_up_continuous") and -1
			or input_service:get("navigate_down_continuous") and 1
		if change then
			self._option_index =
				math.clamp(self._option_index + change, 1, #self._filter_options[self._dropdown])
			self._dropdown_grid:focus_grid_index(self._option_index, nil, true)
			self._dropdown_grid:scroll_to_grid_index(self._option_index, true)
		end
		return
	end
	if self._using_cursor_navigation then
		return
	end
	local direction = input_service:get("navigate_left_continuous") and "left"
		or input_service:get("navigate_right_continuous") and "right"
		or input_service:get("navigate_up_continuous") and "up"
		or input_service:get("navigate_down_continuous") and "down"
	if direction then
		self:_navigate_focus(direction)
	end
end

RealmsLobbyView._on_back_pressed = function (self)
	if self._dropdown then
		self:_close_dropdown()
		return
	end
	Managers.ui:close_view(self.view_name)
end

RealmsLobbyView.update = function (self, dt, t, input_service)
	if self._requested_dropdown then
		local name = self._requested_dropdown
		self._requested_dropdown = nil
		if mod._eos.enabled() then
			self:_open_dropdown(name)
		end
	end
	-- Hotspot callbacks run while drawing. Resize the detail grid on the next
	-- update, before BaseView updates scenegraphs/elements, not inside a GUI pass.
	if self._requested_room_index then
		local index = self._requested_room_index
		self._requested_room_index = nil
		self:_present_room_details(index)
	end
	local enabled = mod._eos.enabled()
	local focus = FOCUS_ORDER[self._focus_index]
	self._room_grid:disable_input(not enabled
		or self._dropdown ~= nil
		or not self._using_cursor_navigation and focus ~= "room_grid")
	self._detail_grid:disable_input(not enabled
		or not self._selected_index
		or self._dropdown ~= nil)
	self._detail_grid:grid_scrollbar().content.selected = enabled
		and self._selected_index ~= nil
		and self._dropdown == nil
		and not self._using_cursor_navigation
	self._dropdown_grid:disable_input(self._dropdown == nil)
	local pass_input, pass_draw = RealmsLobbyView.super.update(self, dt, t, input_service)
	if self._alive and self._wait_for_ready and enabled and mod._eos.is_ready() then
		self:_search_rooms()
	end
	self:_update_controls()
	local show_names = mod:get("show_room_names") == true
	if self._show_room_names ~= show_names then
		self._show_room_names = show_names
		for _, widget in ipairs(self._room_grid:widgets()) do
			local subtitle = Blueprints.room_subtitle(widget.content.element.room, show_names)
			widget.content.zone = Blueprints.crop(
				self._ui_renderer,
				subtitle,
				widget.style.zone,
				Layout.mission_text_width
			)
		end
	end
	for _, grid in ipairs({ self._room_grid, self._detail_grid }) do
		local length = grid:scroll_length()
		local distance = self._using_cursor_navigation and 180 or 100 + Layout.row_spacing
		grid:grid_scrollbar().content.scroll_amount = length > 0 and distance / length or 0
	end
	return pass_input, pass_draw
end

RealmsLobbyView._show_tooltip = function (self, key, entries, anchor, list_tooltip, unreceived)
	unreceived = unreceived or 0
	local pending_scenegraph_update = self._update_scenegraph
	key = key .. ":" .. math.floor(anchor.y)
	if self._tooltip_key == key then
		return
	end
	self:_clear_tooltip()
	local margin, gap = 16, 8
	local anchor_height = anchor.height or 26
	local screen_height = Layout.screen_size[2]
	local above = anchor.y - gap - margin
	local below = screen_height - margin - anchor.y - anchor_height - gap
	local available = list_tooltip and math.max(above, below) or screen_height - margin * 2
	local max_width = 460
	local width, height, definition
	if list_tooltip then
		for columns = 1, 4 do
			max_width = columns == 1 and 280 or columns * 280 + (columns - 1) * 12
			definition, height, width =
				Blueprints.tooltip(self._ui_renderer, entries, max_width, columns, #entries)
			if height <= available then
				break
			end
		end
		if height > available then
			local count = math.min(#entries, 4 * math.max(1, math.floor((available - 52) / 32)))
			repeat
				definition, height, width = Blueprints.tooltip(
					self._ui_renderer,
					entries,
					max_width,
					4,
					count,
					#entries - count
				)
				if height <= available or count == 0 then
					break
				end
				count = count - 1
			until false
		end
	else
		definition, height, width =
			Blueprints.tooltip(self._ui_renderer, entries, max_width, 1, #entries, unreceived)
		if height > available then
			max_width = 900
			definition, height, width =
				Blueprints.tooltip(self._ui_renderer, entries, max_width, 1, #entries, unreceived)
		end
		if height > available then
			local count = math.min(#entries, math.max(1, math.floor((available - 52) / 32)))
			repeat
				definition, height, width = Blueprints.tooltip(
					self._ui_renderer,
					entries,
					max_width,
					1,
					count,
					#entries - count + unreceived
				)
				if height <= available or count == 0 then
					break
				end
				count = count - 1
			until false
		end
	end
	local x = list_tooltip and math.max(margin, math.min(anchor.x, 1208 - width)) or 1208 - width
	local y
	if list_tooltip then
		y = below >= above and anchor.y + anchor_height + gap or anchor.y - height - gap
	else
		-- Tags open beside the detail panel, so they can span both sides of the trigger.
		y = anchor.y + anchor_height / 2 - height / 2
	end
	self:_set_scenegraph_position(
		"tooltip",
		x,
		math.clamp(y, margin, screen_height - margin - height)
	)
	self:_set_scenegraph_size("tooltip", width, height)
	UIScenegraph.update_scenegraph(self._ui_scenegraph, self._render_scale)
	-- Moving a widget-only tooltip does not resize any child renderer.
	self._update_scenegraph = pending_scenegraph_update
	self._tooltip_widget = UIWidget.init("realms_lobby_tooltip", definition)
	self._tooltip_key = key
end

RealmsLobbyView._update_tooltip = function (self, input_service)
	if self._dropdown or self._input_disabled or input_service:is_null_service() then
		self:_clear_tooltip()
		return
	end
	local tags_widget = self._widgets_by_name.detail_tags
	if tags_widget.visible ~= false and tags_widget.content.visible then
		local content = tags_widget.content
		if content.more_hotspot.is_hover or content.more_hotspot.is_focused then
			local entries = {}
			for index = content.shown + 1, #content.full_tags do
				entries[#entries + 1] = { title = content.full_tags[index] }
			end
			local position = self:_scenegraph_world_position("detail_tags")
			self:_show_tooltip(
				"tags:" .. tostring(self._selected_index),
				entries,
				{ x = position[1], y = position[2] + 62, height = 26 },
				false,
				content.unreceived
			)
			return
		end
		for index, tag in ipairs(content.full_tags) do
			if index > Layout.tag_capacity then
				break
			end
			local hotspot = content["tag_hotspot_" .. index]
			if hotspot.visible and (hotspot.is_hover or hotspot.is_focused) then
				local position = self:_scenegraph_world_position("detail_tags")
				self:_show_tooltip(
					"tag:" .. tostring(self._selected_index) .. ":" .. index,
					{ { title = tag } },
					{ x = position[1], y = position[2] + 26, height = 32 }
				)
				return
			end
		end
	end
	for _, widget in ipairs(self._room_grid:widgets() or {}) do
		if widget.content.visible then
			for index = 1, Layout.circumstance_capacity do
				local hotspot = widget.content["circ_hotspot_" .. index]
				local circumstances = widget.content.circumstances
				if hotspot.visible and hotspot.is_hover then
					local entries = {}
					if
						index == Layout.circumstance_capacity
						and #circumstances > Layout.circumstance_capacity
					then
						for item_index = Layout.circumstance_capacity, #circumstances do
							local item = circumstances[item_index]
							entries[#entries + 1] = {
								title = item.title,
								icon = item.icon,
								icon_text = not item.icon and "?" or nil,
								color = item.color,
							}
						end
					else
						entries[1] = { title = circumstances[index].title }
					end
					local pivot = self._room_grid:scenegraph_world_position("grid_content_pivot")
					local offset = widget.style["circ_icon_" .. index].offset
					local anchor = {
						x = pivot[1] + widget.offset[1] + offset[1],
						y = pivot[2] + widget.offset[2] + offset[2],
						height = 26,
					}
					if
						anchor.y >= Layout.room_grid_top
						and anchor.y <= Layout.room_grid_top + Layout.list_grid_size[2]
					then
						self:_show_tooltip(
							"circ:" .. widget.content.element.index .. ":" .. index,
							entries,
							anchor,
							true
						)
						return
					end
				end
			end
		end
	end
	self:_clear_tooltip()
end

RealmsLobbyView.draw = function (self, dt, t, input_service, layer)
	if self._dismissed_dropdown then
		input_service = input_service:null_service()
		self._dismissed_dropdown = false
	end
	-- This view owns its UI world; keep depths local rather than adding the
	-- shared view-stack offset to its render-target composition passes.
	RealmsLobbyView.super.draw(self, dt, t, input_service, 0)
	if not self._alive then
		return
	end
	self:_update_tooltip(input_service)
	if self._tooltip_widget then
		UIRenderer.begin_pass(
			self._tooltip_renderer,
			self._ui_scenegraph,
			input_service,
			dt,
			self._render_settings
		)
		UIWidget.draw(self._tooltip_widget, self._tooltip_renderer)
		UIRenderer.end_pass(self._tooltip_renderer)
	end
end

RealmsLobbyView._clear_tooltip = function (self)
	if self._tooltip_widget then
		UIWidget.destroy(self._tooltip_renderer, self._tooltip_widget)
	end
	self._tooltip_widget, self._tooltip_key = nil, nil
end

RealmsLobbyView.on_exit = function (self)
	self._alive = false
	self._search_generation = self._search_generation + 1
	self:_cancel_room_search()
	self:_clear_tooltip()
	RealmsLobbyView.super.on_exit(self)
end

RealmsLobbyView.destroy = function (self)
	self._alive = false
	self:_cancel_room_search()
	self:_clear_tooltip()
	RealmsLobbyView.super.destroy(self)
	Managers.ui:destroy_renderer(self.__class_name .. "_tooltip_renderer")
	ScriptWorld.destroy_viewport(self._tooltip_world, self._tooltip_viewport_name)
	Managers.ui:destroy_world(self._tooltip_world)
	Managers.ui:destroy_renderer(self.__class_name .. "_ui_renderer")
	ScriptWorld.destroy_viewport(self._ui_world, self._ui_viewport_name)
	Managers.ui:destroy_world(self._ui_world)
end

return RealmsLobbyView
