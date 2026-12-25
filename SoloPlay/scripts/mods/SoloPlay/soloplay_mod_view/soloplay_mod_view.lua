local mod = get_mod("SoloPlay")
local Promise = require("scripts/foundation/utilities/promise")
local HavocModifierConfig = require("scripts/settings/havoc/havoc_modifier_config")
local CircumstanceTemplates = require("scripts/settings/circumstance/circumstance_templates")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local Text = require("scripts/utilities/ui/text")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local ViewElementInputLegend = require("scripts/ui/view_elements/view_element_input_legend/view_element_input_legend")
local ViewElementGrid = require("scripts/ui/view_elements/view_element_grid/view_element_grid")
local Dropdown = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/dropdown")
local DifficultySelector = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/difficulty_selector")
local SoloPlaySettings = mod.settings
local make_options = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/make_options")
local definitions = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view_definitions")
local blueprints = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view_blueprints")
local view_settings = mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/soloplay_mod_view_settings")

SoloPlayModView = class("SoloPlayModView", "BaseView")

SoloPlayModView.init = function (self, settings, context)
	self._selected_setting = nil
	self._page = nil
	self._initial_page = context and context.page or nil

	self._modifier_grid = nil
	self._havoc_conditions_grid = nil
	self._dropdown_widgets = {}
	self._havoc_difficulty_slider_widget = nil
	self._havoc_difficulty_badge_widget = nil

	self._modifier_customizable = false
	self._current = {}
	self._current_modifier = {}
	self._current_havoc_difficulty = 1
	self._options = {}
	for _, id in ipairs(view_settings.dropdown_all_ids) do
		self._options[id] = {}
	end
	for modifier_name in pairs(SoloPlaySettings.lookup.havoc_modifiers_max_level) do
		self._current_modifier[modifier_name] = 0
	end

	local instance_defs, tabs, registered, by_id = mod._custom_tabs.build_definitions(definitions, self)
	self._tabs = tabs
	self._custom_tabs = registered
	self._custom_tabs_by_id = by_id
	self._custom_tab_contexts = {}

	SoloPlayModView.super.init(self, instance_defs, settings, context)
	self._pass_draw = false
end

SoloPlayModView._build_dropdown_definition = function (self, id)
	local related_ids = view_settings.dropdown_related_ids[id] or {}
	local empty_text
	if id == "campaign_name" or id == "campaign_mission" then
		empty_text = mod:localize("loading")
	end
	return {
		id = id,
		pivot = id,
		display_name = id == "exp_store" and mod:localize("exp_store") or "",
		area_width = id == "exp_store" and 340 or nil,
		widget_type = "dropdown",
		multi = view_settings.multi[id],
		empty_text = empty_text,
		on_activated = function (value, entry)
			self._current[id] = value
			mod:set(view_settings.dropdown_setting_keys[id], value)
			for _, related_id in ipairs(related_ids) do
				self:_recreate_dropdown(related_id)
			end
			if id == "havoc_circumstances" then
				self:_refresh_havoc_conditions_preview()
			end
			self:_refresh_interaction()
		end,
		get_function = function (entry)
			return self._current[id]
		end,
		options_function = function (...)
			return self._options[id]
		end,
	}
end

SoloPlayModView.on_enter = function (self)
	SoloPlaySettings.refresh()
	SoloPlayModView.super.on_enter(self)

	self:_setup_input_legend()
	self:_setup_normal_difficulty()
	self:_setup_havoc_difficulty()
	self:_setup_havoc_conditions_grid()

	for _, id in ipairs(view_settings.dropdown_all_ids) do
		self:_recreate_dropdown(id)
	end

	for modifier_name in pairs(SoloPlaySettings.lookup.havoc_modifiers_max_level) do
		self._current_modifier[modifier_name] = self:_load_modifier_selection(modifier_name)
	end
	if
		self._current_modifier.grudge_marks_min ~= nil
		and self._current_modifier.grudge_marks_max ~= nil
		and self._current_modifier.grudge_marks_min > self._current_modifier.grudge_marks_max
	then
		self._current_modifier.grudge_marks_min = self._current_modifier.grudge_marks_max
		mod:set("havoc_modifier_grudge_marks_min", self._current_modifier.grudge_marks_min)
	end
	self:_setup_modifier_grid()

	self._widgets_by_name.havoc_modifier_lock.content.hotspot.pressed_callback =
		callback(self, "cb_on_havoc_modifier_lock")
	self._widgets_by_name.havoc_randomize.content.hotspot.pressed_callback = callback(self, "cb_on_havoc_randomize")

	self._modifier_customizable = mod:get("havoc_modifiers_customizable") == true
	self:_update_modifiers_lock()
	self:_setup_pages()
end

SoloPlayModView._refresh_campaign_options = function (self)
	local selected = self._selected_setting
	if selected then
		local name = selected.name
		if name == "normal_circumstance" or name == "campaign_name" or name == "campaign_mission" then
			self:_set_exclusive_focus_on_setting(nil)
		end
	end
	self:_recreate_dropdown("normal_circumstance")
	self:_recreate_dropdown("campaign_name")
	self:_recreate_dropdown("campaign_mission")
	self:_refresh_interaction()
end

SoloPlayModView._recreate_dropdown = function (self, id)
	self._options[id] = make_options[id](self._current)
	if (id == "campaign_name" or id == "campaign_mission") and #self._options[id] == 0 then
		self._current[id] = mod:get(view_settings.dropdown_setting_keys[id])
	else
		self._current[id] = self:_load_dropdown_selection(
			view_settings.dropdown_setting_keys[id],
			self._options[id],
			view_settings.dropdown_setting_default[id],
			view_settings.multi[id]
		)
	end
	mod:set(view_settings.dropdown_setting_keys[id], self._current[id])
	self._dropdown_widgets[id] = self:_setup_dropdown(self:_build_dropdown_definition(id))
	if id == "havoc_circumstances" then
		self:_refresh_havoc_conditions_preview()
	end
end

SoloPlayModView._load_dropdown_selection = function (self, setting_name, lookup, default, multi)
	local value = mod:get(setting_name)
	if multi then
		if setting_name == "havoc_circumstances" and value == nil then
			value = {
				SoloPlaySettings.order.havoc_circumstances[1],
				SoloPlaySettings.order.havoc_circumstances[2],
			}
		end
		local result, allowed, seen = {}, {}, {}
		for _, opt in ipairs(lookup) do
			allowed[opt.id] = true
			if setting_name == "exp_store" and value == nil then
				result[#result + 1] = opt.id
			end
		end
		if type(value) == "table" then
			for _, id in ipairs(value) do
				if allowed[id] and not seen[id] then
					result[#result + 1] = id
					seen[id] = true
				end
			end
		end
		return result
	end
	if value == nil then
		value = default
	end
	for _, opt in ipairs(lookup) do
		if opt.id == value then
			return value
		end
	end
	if default ~= nil and default ~= value then
		for _, opt in ipairs(lookup) do
			if opt.id == default then
				return default
			end
		end
	end
	return lookup[1] and lookup[1].id
end

SoloPlayModView._load_modifier_selection = function (self, modifier_name)
	local key = "havoc_modifier_" .. modifier_name
	local raw = mod:get(key)
	local max = SoloPlaySettings.lookup.havoc_modifiers_max_level[modifier_name]
	local value = raw
	if type(value) ~= "number" or value ~= value or value < 0 or value >= math.huge or value ~= math.floor(value) then
		if modifier_name == "grudge_marks_min" or modifier_name == "grudge_marks_max" then
			local default_min, default_max = SoloPlaySettings.default_grudge_marks_for_rank(self._current_havoc_difficulty)
			value = modifier_name == "grudge_marks_min" and default_min or default_max
		else
			value = 0
		end
	elseif value > max then
		value = max
	end
	if value ~= raw then
		mod:set(key, value)
	end
	return value
end

SoloPlayModView._setup_normal_difficulty = function (self)
	DifficultySelector.setup(self, mod)
end

SoloPlayModView._setup_havoc_difficulty = function (self)
	local previous_havoc_diffculty = mod:get("havoc_difficulty")
	local valid = type(previous_havoc_diffculty) == "number"
		and previous_havoc_diffculty == previous_havoc_diffculty
		and previous_havoc_diffculty >= 1
		and previous_havoc_diffculty < math.huge
		and previous_havoc_diffculty == math.floor(previous_havoc_diffculty)
	self._current_havoc_difficulty = valid and previous_havoc_diffculty or 16
	if not valid then
		mod:set("havoc_difficulty", self._current_havoc_difficulty)
	end
	if previous_havoc_diffculty == nil then
		self:_apply_rank_modifiers(self._current_havoc_difficulty, true)
	end

	local widget_definition = UIWidget.create_definition(
		blueprints.havoc_difficulty_slider.pass_template,
		"havoc_difficulty",
		nil,
		view_settings.difficulty_slider_size
	)
	local widget = self:_create_widget("havoc_difficulty_slider", widget_definition)
	local entry = {
		widget_type = "value_slider",
		display_name = "",
		step_size_value = 1,
		min_value = 1,
		max_value = view_settings.havoc_max_level,
		default_value = 1,
		explode_function = function (normalized_value)
			local step_size, min_value, max_value = 1, 1, view_settings.havoc_max_level
			local value_range = max_value - min_value
			local exploded_value = min_value + normalized_value * value_range
			exploded_value = math.round(exploded_value / step_size) * step_size
			return exploded_value
		end,
		format_value_function = function (value)
			return value
		end,
		on_drag_value = function (value, entry)
			if self._badge_rank ~= value then
				self:_setup_havoc_badge(value)
				if not self._modifier_customizable then
					self:_apply_rank_modifiers(value, false)
				end
			end
		end,
		on_activated = function (value, entry)
			self._current_havoc_difficulty = value
			mod:set("havoc_difficulty", value)
			self:_setup_havoc_badge(value)
			self:_refresh_modifiers()
		end,
		get_function = function (entry)
			return self._current_havoc_difficulty
		end,
	}
	blueprints.havoc_difficulty_slider.init(self, widget, entry)
	self._havoc_difficulty_slider_widget = widget
	self:_setup_havoc_badge(self._current_havoc_difficulty)
end

SoloPlayModView._destroy_overlay_havoc_badge = function (self)
	if self._overlay_havoc_badge_widget then
		local renderer = self._modifier_grid and self._modifier_grid._ui_grid_renderer
		if renderer then
			UIWidget.destroy(renderer, self._overlay_havoc_badge_widget)
		end
		self._overlay_havoc_badge_widget = nil
	end
end

SoloPlayModView._ensure_overlay_havoc_badge = function (self)
	if not self._overlay_havoc_badge_widget and self._badge_rank then
		local widget_definition = UIWidget.create_definition(
			blueprints.havoc_badge.pass_template_function(self._badge_rank),
			"havoc_difficulty_badge",
			nil,
			view_settings.havoc_badge_size
		)
		self._overlay_havoc_badge_widget = UIWidget.init("havoc_difficulty_badge_overlay", widget_definition)
	end
	return self._overlay_havoc_badge_widget
end

SoloPlayModView._setup_havoc_badge = function (self, rank)
	if self._badge_rank == rank then
		return
	end
	self._badge_rank = rank
	if self._havoc_difficulty_badge_widget and self._ui_renderer then
		UIWidget.destroy(self._ui_renderer, self._havoc_difficulty_badge_widget)
		self._havoc_difficulty_badge_widget = nil
	end
	self:_destroy_overlay_havoc_badge()
	local widget_definition = UIWidget.create_definition(
		blueprints.havoc_badge.pass_template_function(rank),
		"havoc_difficulty_badge",
		nil,
		view_settings.havoc_badge_size
	)
	local widget = self:_create_widget("havoc_difficulty_badge", widget_definition)
	self._havoc_difficulty_badge_widget = widget
end

SoloPlayModView._setup_dropdown = function (self, entry)
	local node = definitions.scenegraph_definition[entry.id]
	local size = node.size
	local options = entry.options or entry.options_function and entry.options_function()
	local num_options = #options
	local num_visible_options = math.min(num_options, entry.multi and 5 or view_settings.dropdown_max_visible_options)
	local area_width = entry.area_width or size[1]
	local pass_templates = Dropdown.passes(size[1], size[2], math.max(1, num_visible_options), entry.multi, area_width)

	local widget_definition = UIWidget.create_definition(pass_templates, entry.pivot, nil, size)
	local widget = self:_create_widget(entry.id, widget_definition)
	local content = widget.content

	content.text = entry.display_name
	content.entry = entry
	content.size = table.clone(size)
	content.area_width = area_width
	content.grow_downwards = node.position[2] + size[2] * (num_visible_options + 1) <= 1060
	content.num_visible_options = num_visible_options

	local options_by_id = {}

	for index, option in pairs(options) do
		options_by_id[option.id] = option
		option.index = index
	end

	content.options_by_id = options_by_id
	content.options = options
	content.hotspot.pressed_callback = callback(self, "cb_on_dropdown_pressed", widget, entry)

	content.area_length = size[2] * num_visible_options
	local scroll_length = math.max(size[2] * num_options - content.area_length, 0)
	content.scroll_length = scroll_length
	content.thumb_disabled = scroll_length <= 0

	local spacing = 0
	local scroll_amount = scroll_length > 0 and (size[2] + spacing) / scroll_length or 0
	content.scroll_amount = scroll_amount

	return widget
end

SoloPlayModView._setup_modifier_grid = function (self)
	self._modifier_grid =
		self:_add_element(ViewElementGrid, "modifier_grid", 80, view_settings.grid_settings, "havoc_modifiers_grid")
	self._modifier_grid:set_visibility(true)
	self._modifier_grid:present_grid_layout({}, {})
	local layout = {}

	for _, modifier_name in ipairs(SoloPlaySettings.order.havoc_modifiers) do
		local max_level = SoloPlaySettings.lookup.havoc_modifiers_max_level[modifier_name] or 5
		local clamp_bounds_function
		if modifier_name == "grudge_marks_min" then
			clamp_bounds_function = function ()
				return 0, self._current_modifier.grudge_marks_max or max_level
			end
		elseif modifier_name == "grudge_marks_max" then
			clamp_bounds_function = function ()
				return self._current_modifier.grudge_marks_min or 0, max_level
			end
		end
		layout[#layout + 1] = {
			widget_type = "modifier_slider",
			modifier_name = modifier_name,
			display_name = "",
			step_size_value = 1,
			min_value = 0,
			max_value = max_level,
			default_value = 1,
			clamp_bounds_function = clamp_bounds_function,
			explode_function = function (normalized_value)
				local step_size, min_value, max_value = 1, 0, max_level
				local value_range = max_value - min_value
				local exploded_value = min_value + normalized_value * value_range
				exploded_value = math.round(exploded_value / step_size) * step_size
				if clamp_bounds_function then
					local allowed_min, allowed_max = clamp_bounds_function()
					exploded_value = math.clamp(exploded_value, allowed_min, allowed_max)
				end
				return exploded_value
			end,
			format_value_function = function (value)
				return value
			end,
			on_activated = function (value, entry)
				if clamp_bounds_function then
					local allowed_min, allowed_max = clamp_bounds_function()
					value = math.clamp(value, allowed_min, allowed_max)
				end
				self._current_modifier[modifier_name] = value
				mod:set("havoc_modifier_" .. modifier_name, value)
			end,
			get_function = function (entry)
				return self._current_modifier[modifier_name]
			end,
		}
	end

	local spacing_entry = {
		widget_type = "spacing_vertical",
	}

	table.insert(layout, 1, spacing_entry)
	table.insert(layout, #layout + 1, spacing_entry)

	local on_pressed_callback = callback(self, "cb_on_slider_pressed")
	self._modifier_grid:present_grid_layout(layout, blueprints, on_pressed_callback)
end

SoloPlayModView._setup_input_legend = function (self)
	self._input_legend_element = self:_add_element(ViewElementInputLegend, "input_legend", 130)
	local legend_inputs = self._definitions.legend_inputs

	for i = 1, #legend_inputs do
		local legend_input = legend_inputs[i]
		local on_pressed_callback = legend_input.on_pressed_callback
			and callback(self, legend_input.on_pressed_callback)

		self._input_legend_element:add_entry(
			legend_input.display_name,
			legend_input.input_action,
			legend_input.visibility_function,
			on_pressed_callback,
			legend_input.alignment
		)
	end
end

SoloPlayModView.ui_renderer = function (self)
	return self._ui_renderer
end

SoloPlayModView._get_modifier_display_name = function (self, name, level)
	local level_loc = SoloPlaySettings.loc.havoc_modifiers[name] or {}
	return level_loc[level] or "n/a"
end

SoloPlayModView._set_exclusive_focus_on_setting = function (self, widget_name)
	local selected = self._dropdown_widgets[widget_name]
	self._selected_setting = selected
	for _, widget in pairs(self._dropdown_widgets) do
		local focused = widget == selected
		widget.content.exclusive_focus = focused
		widget.content.hotspot.is_selected = focused
		widget.offset[3] = focused and 100 or 0
	end
	self:_refresh_interaction()
end

SoloPlayModView._update_modifiers_lock = function (self)
	local disabled = not self._modifier_customizable
	for _, widget in ipairs(self._modifier_grid._grid_widgets) do
		local c = widget.content
		c.disabled = disabled
		if c.hotspot then
			c.hotspot.disabled = disabled
		end
		if c.track_hotspot then
			c.track_hotspot.disabled = disabled
		end
		if c.entry then
			c.entry.disabled = disabled
		end
	end

	local button_icon = " "
	if self._modifier_customizable then
		button_icon = " "
	end
	self._widgets_by_name.havoc_modifier_lock.content.original_text = mod:localize("button_modifier_customizable")
		.. button_icon
end

SoloPlayModView._setup_havoc_conditions_grid = function (self)
	self._havoc_conditions_grid = self:_add_element(
		ViewElementGrid,
		"havoc_conditions_grid",
		20,
		view_settings.havoc_conditions_grid_settings,
		"havoc_conditions_grid"
	)
	self._havoc_conditions_grid:set_visibility(false)
	self._havoc_conditions_grid:present_grid_layout({}, {})
end

SoloPlayModView._refresh_havoc_conditions_preview = function (self)
	local selected = self._current.havoc_circumstances or {}
	local count = #selected
	local preview = self._widgets_by_name.havoc_conditions_preview
	local header = self._widgets_by_name.havoc_conditions_preview_header
	if preview then
		preview.content.is_empty = count == 0
	end
	if header then
		header.content.count_text = count > 0 and tostring(count) or ""
	end
	if not self._havoc_conditions_grid then
		return
	end

	local layout = {}
	if count > 0 then
		local item_w, item_h = view_settings.havoc_condition_item_size[1], view_settings.havoc_condition_item_size[2]
		local text_w = item_w - 56
		local name_style = table.merge_recursive(table.clone(UIFontSettings.body), {
			font_type = "proxima_nova_bold",
			font_size = 18,
		})
		local single_line_h = math.ceil(18 * 1.5)
		local spacing_entry = { widget_type = "condition_spacing" }

		layout[#layout + 1] = spacing_entry
		for i = 1, count do
			local id = selected[i]
			local template = CircumstanceTemplates[id]
			local ui = template and template.ui
			local icon = ui and ui.icon or "content/ui/materials/icons/generic/danger"
			local full_name = SoloPlaySettings.loc.havoc_circumstances[id]
				or SoloPlaySettings.loc.circumstances[id]
				or id
			local description = SoloPlaySettings.description.havoc_circumstances[id]
				or SoloPlaySettings.description.circumstances[id]
			local display_name = self._ui_renderer
					and Text.crop_to_size(self._ui_renderer, full_name, name_style, { text_w, single_line_h }, true)
				or full_name

			layout[#layout + 1] = {
				widget_type = "havoc_condition_item",
				condition_id = id,
				icon = icon,
				full_name = full_name,
				display_name = display_name,
				description = description,
			}
		end
		layout[#layout + 1] = spacing_entry
	end
	self._havoc_conditions_grid:present_grid_layout(layout, blueprints)
end

SoloPlayModView._apply_rank_modifiers = function (self, rank, persist)
	local clamped = math.clamp(rank, 1, #HavocModifierConfig)
	local rank_modifiers = HavocModifierConfig[clamped] or {}
	local default_min, default_max = SoloPlaySettings.default_grudge_marks_for_rank(rank)
	for modifier_name in pairs(SoloPlaySettings.lookup.havoc_modifiers_max_level) do
		local level
		if modifier_name == "grudge_marks_min" then
			level = default_min
		elseif modifier_name == "grudge_marks_max" then
			level = default_max
		else
			level = rank_modifiers[modifier_name] or 0
		end
		self._current_modifier[modifier_name] = level
		if persist then
			mod:set("havoc_modifier_" .. modifier_name, level)
		end
	end
end

SoloPlayModView._refresh_modifiers = function (self)
	if not self._modifier_customizable then
		self:_apply_rank_modifiers(self._current_havoc_difficulty, true)
	end
end

SoloPlayModView._apply_modifiers = function (self, modifier_data)
	modifier_data = modifier_data or {}
	local data_map = {}
	for _, data in ipairs(modifier_data) do
		data_map[data.name] = data.level
	end
	if data_map.grudge_marks_min == nil or data_map.grudge_marks_max == nil then
		local default_min, default_max = SoloPlaySettings.default_grudge_marks_for_rank(self._current_havoc_difficulty)
		if data_map.grudge_marks_max == nil then
			data_map.grudge_marks_max = default_max
		end
		if data_map.grudge_marks_min == nil then
			data_map.grudge_marks_min = math.min(default_min, data_map.grudge_marks_max)
		end
	end
	for modifier_name in pairs(SoloPlaySettings.lookup.havoc_modifiers_max_level) do
		local level = data_map[modifier_name] or 0
		self._current_modifier[modifier_name] = level
		mod:set("havoc_modifier_" .. modifier_name, level)
	end
end

SoloPlayModView._regen_havoc = function (self)
	local havoc = mod.gen_havoc_data(self._current_havoc_difficulty)
	for _, setting in ipairs(view_settings.regen_havoc_settings) do
		mod:set(view_settings.dropdown_setting_keys[setting.id], havoc[setting.data])
		self:_recreate_dropdown(setting.id)
	end
	self:_recreate_dropdown("havoc_mission_giver")
	self:_apply_modifiers(havoc.modifiers)
end

SoloPlayModView.cb_on_dropdown_pressed = function (self, widget, entry)
	local pressed_function = entry.pressed_function
	if self._selected_setting == widget then
		self:_set_exclusive_focus_on_setting(nil)
		return
	end
	self:_set_exclusive_focus_on_setting(entry.id)
	if pressed_function then
		pressed_function(self, widget, entry)
	end
end

SoloPlayModView.cb_on_slider_pressed = function (self, widget, entry)
	local pressed_function = entry.pressed_function
	if pressed_function then
		pressed_function(self, widget, entry)
	end
end

SoloPlayModView.cb_on_havoc_modifier_lock = function (self, widget, entry)
	self._modifier_customizable = not self._modifier_customizable
	mod:set("havoc_modifiers_customizable", self._modifier_customizable)
	self:_refresh_modifiers()
	self:_update_modifiers_lock()
end

SoloPlayModView._start_game = function (self, mode)
	if not mod.can_start_game() then
		return
	end
	self:_play_sound(UISoundEvents.mission_board_start_mission)
	Managers.ui:close_view(self.view_name)

	Promise.until_true(function ()
		return not Managers.ui:view_active(self.view_name)
	end):next(function ()
		mod.start_game(mode)
	end)
end

SoloPlayModView.cb_on_havoc_randomize = function (self, widget, entry)
	self:_regen_havoc()
end

mod:io_dofile("SoloPlay/scripts/mods/SoloPlay/soloplay_mod_view/pages")(
	SoloPlayModView,
	definitions,
	view_settings,
	blueprints,
	Dropdown,
	DifficultySelector
)

return SoloPlayModView
