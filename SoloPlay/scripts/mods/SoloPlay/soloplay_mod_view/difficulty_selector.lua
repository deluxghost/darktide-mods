local DangerSettings = require("scripts/settings/difficulty/danger_settings")
local StepperPassTemplates = require("scripts/ui/pass_templates/stepper_pass_templates")
local Text = require("scripts/utilities/ui/text")
local UIWidget = require("scripts/managers/ui/ui_widget")

local DANGER_LEVELS = DangerSettings.danger_levels
local NUM_DIFFICULTIES = #DANGER_LEVELS
local STEPPER_WIDTH = 336
local INDICATOR_PADDING = 56
local PAGE_STEPPERS = {
	normal = "normal_difficulty",
	expedition = "exp_difficulty",
}
local STEPPER_IDS = { "normal_difficulty", "exp_difficulty" }

local DifficultySelector = {}

local function create_indicators(view, stepper_id, current_danger)
	local pivot_id = stepper_id .. "_indicators"
	local step = (STEPPER_WIDTH - INDICATOR_PADDING) / NUM_DIFFICULTIES
	local target_color = DANGER_LEVELS[current_danger].color
	local widgets = {}

	for i = 1, NUM_DIFFICULTIES do
		local level = DANGER_LEVELS[i]
		local content_overrides = {
			icon = level.digital_icon,
			internal_selected_difficulty = i,
			current_selected_difficulty = current_danger,
			is_unlocked = true,
			active = i == current_danger,
			target_color = target_color,
		}
		local def = UIWidget.create_definition(
			StepperPassTemplates.difficulty_stepper_indicator.passes,
			pivot_id,
			content_overrides
		)
		local widget = UIWidget.init(stepper_id .. "_indicator_" .. i, def)
		widget.offset[1] = 28 + (i - 1) * step
		widget.content.hotspot.pressed_callback = function ()
			if not view._selected_setting then
				DifficultySelector.set(view, i)
			end
		end
		widgets[i] = widget
	end

	return widgets
end

function DifficultySelector.setup(view, mod)
	local raw = mod:get("choose_difficulty")
	local valid = type(raw) == "number"
		and raw == raw
		and raw == math.floor(raw)
		and DANGER_LEVELS[raw] ~= nil
	local danger = valid and raw or 3
	if not valid then
		mod:set("choose_difficulty", danger)
	end

	view._current_difficulty = danger
	view._difficulty_indicators = {}

	for _, id in ipairs(STEPPER_IDS) do
		local content = view._widgets_by_name[id].content
		content.show_progress = false
		content.next_page_unlocked = true
		content.override_left_gamepad_input = "navigate_secondary_left_pressed"
		content.override_right_gamepad_input = "navigate_secondary_right_pressed"
		content.left_pressed_callback = function ()
			if not view._selected_setting then
				DifficultySelector.step(view, -1)
			end
		end
		content.right_pressed_callback = function ()
			if not view._selected_setting then
				DifficultySelector.step(view, 1)
			end
		end
		view._difficulty_indicators[id] = create_indicators(view, id, danger)
	end

	DifficultySelector.apply(view, danger)
end

function DifficultySelector.apply(view, danger)
	local level = DANGER_LEVELS[danger]
	local title = Text.localize_to_upper(level.display_name)
	local color = level.color

	for _, id in ipairs(STEPPER_IDS) do
		local widget = view._widgets_by_name[id]
		if widget then
			local content = widget.content
			content.danger = danger
			content.difficulty_text = title
			content.target_color = color
			content.next_page_unlocked = true
		end

		local indicators = view._difficulty_indicators and view._difficulty_indicators[id]
		if indicators then
			for i = 1, #indicators do
				local c = indicators[i].content
				c.current_selected_difficulty = danger
				c.active = i == danger
				c.target_color = color
			end
		end
	end
end

function DifficultySelector.set(view, danger, mod)
	local clamped = math.clamp(danger, 1, NUM_DIFFICULTIES)
	if clamped == view._current_difficulty then
		return
	end
	view._current_difficulty = clamped
	local owner_mod = mod or get_mod("SoloPlay")
	owner_mod:set("choose_difficulty", clamped)
	DifficultySelector.apply(view, clamped)
end

function DifficultySelector.step(view, delta)
	DifficultySelector.set(view, (view._current_difficulty or 3) + delta)
end

function DifficultySelector.set_disabled(view, disabled)
	for _, id in ipairs(STEPPER_IDS) do
		local widget = view._widgets_by_name[id]
		if widget then
			local c = widget.content
			c.disabled = disabled
			c.left_hotspot.disabled = disabled
			c.right_hotspot.disabled = disabled
			c.tooltip_hotspot.disabled = disabled
		end

		local indicators = view._difficulty_indicators and view._difficulty_indicators[id]
		if indicators then
			for i = 1, #indicators do
				indicators[i].content.hotspot.disabled = disabled
			end
		end
	end
end

function DifficultySelector.draw(view, renderer)
	local stepper_id = PAGE_STEPPERS[view._page]
	local indicators = stepper_id and view._difficulty_indicators and view._difficulty_indicators[stepper_id]
	if not indicators then
		return
	end
	for i = 1, #indicators do
		UIWidget.draw(indicators[i], renderer)
	end
end

function DifficultySelector.destroy(view, renderer)
	local all_indicators = view._difficulty_indicators
	if not all_indicators then
		return
	end
	for _, indicators in pairs(all_indicators) do
		for i = 1, #indicators do
			UIWidget.destroy(renderer, indicators[i])
		end
	end
	view._difficulty_indicators = nil
end

function DifficultySelector.has_selector(page)
	return PAGE_STEPPERS[page] ~= nil
end

return DifficultySelector
