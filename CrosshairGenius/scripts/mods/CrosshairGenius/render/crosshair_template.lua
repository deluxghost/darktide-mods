local mod = get_mod("CrosshairGenius")
local UIWidget = require("scripts/managers/ui/ui_widget")

local CrosshairRenderer = mod.crosshair_renderer_class
local RuntimeContext = mod.runtime_context

local crosshair_template = {
	name = "crosshair_genius",
}

local function build_cached_entry(document)
	local renderer = CrosshairRenderer:new(
		document,
		function (message)
			mod:error("Invalid HUD crosshair: %s", tostring(message))
		end
	)
	local definition = renderer:create_widget_definition("pivot")
	local widget = UIWidget.init(crosshair_template.name, definition)

	return {
		document = document,
		renderer = renderer,
		revision = document:revision(),
		widget = widget,
	}
end

local function prune_deleted_cached_widgets(parent, ui_renderer)
	local cache = parent._crosshair_genius_widget_cache
	local catalog = mod.crosshair_catalog

	if not cache or not catalog then
		return
	end

	local catalog_gen = catalog:generation()

	if parent._crosshair_genius_cache_generation == catalog_gen then
		return
	end

	parent._crosshair_genius_cache_generation = catalog_gen

	local to_remove

	for document, entry in pairs(cache) do
		if not catalog:has_document(document) then
			to_remove = to_remove or {}
			to_remove[#to_remove + 1] = document

			if parent._widget == entry.widget then
				parent._widget = nil
			end
			if parent._widgets_by_name and parent._widgets_by_name[crosshair_template.name] == entry.widget then
				parent._widgets_by_name[crosshair_template.name] = nil
			end
			if ui_renderer and entry.widget then
				UIWidget.destroy(ui_renderer, entry.widget)
			end
		end
	end

	if to_remove then
		for i = 1, #to_remove do
			cache[to_remove[i]] = nil
		end
	end
end

local function acquire_cached_widget(parent, ui_renderer, document)
	local cache = parent._crosshair_genius_widget_cache

	if not cache then
		cache = {}
		parent._crosshair_genius_widget_cache = cache
		parent._crosshair_genius_cache_generation = mod.crosshair_catalog and mod.crosshair_catalog:generation() or 0
	else
		prune_deleted_cached_widgets(parent, ui_renderer)
	end

	local entry = cache[document]
	local current_revision = document:revision()
	local destroyed_widget

	if entry and entry.revision ~= current_revision then
		if parent._widget == entry.widget then
			parent._widget = nil
		end
		if parent._widgets_by_name and parent._widgets_by_name[crosshair_template.name] == entry.widget then
			parent._widgets_by_name[crosshair_template.name] = nil
		end
		if ui_renderer and entry.widget then
			UIWidget.destroy(ui_renderer, entry.widget)
			destroyed_widget = entry.widget
		end

		entry = nil
		cache[document] = nil
	end

	if not entry then
		entry = build_cached_entry(document)
		cache[document] = entry
	end

	return entry, destroyed_widget
end

crosshair_template.destroy_cached_widgets = function (parent, ui_renderer)
	local cache = parent._crosshair_genius_widget_cache

	if not cache then
		return
	end

	for _, entry in pairs(cache) do
		if parent._widget == entry.widget then
			parent._widget = nil
		end
		if parent._widgets_by_name and parent._widgets_by_name[crosshair_template.name] == entry.widget then
			parent._widgets_by_name[crosshair_template.name] = nil
		end
		if ui_renderer and entry.widget then
			UIWidget.destroy(ui_renderer, entry.widget)
		end
	end

	table.clear(cache)
	parent._crosshair_genius_widget_cache = nil
	parent._crosshair_genius_cache_generation = nil
end

crosshair_template.create_widget_defintion = function (_self, scenegraph_id, document)
	if document then
		local renderer = CrosshairRenderer:new(
			document,
			function (message)
				mod:error("Invalid HUD crosshair: %s", tostring(message))
			end
		)

		return renderer:create_widget_definition(scenegraph_id)
	end

	-- Empty placeholder. Real document widgets are acquired from cache in update_function.
	local definition = UIWidget.create_definition({}, scenegraph_id)

	definition.passes = definition.passes or {}
	definition.content = definition.content or {}
	definition.style = definition.style or {}

	return definition
end

crosshair_template.update_function = function (
	parent,
	ui_renderer,
	widget,
	native_crosshair,
	crosshair_settings,
	dt,
	t,
	draw_hit_indicator,
	show_dot_special_crosshair
)
	parent._crosshair_genius_ui_renderer = ui_renderer

	local decision = parent._crosshair_genius_decision
	local context = parent._crosshair_genius_context

	if not decision then
		decision = mod.crosshair_decision_class:new()
		parent._crosshair_genius_decision = decision
	end
	if not context then
		context = RuntimeContext.create()
		parent._crosshair_genius_context = context
	end

	local document = decision:document()

	if not document then
		return
	end

	local yaw, pitch = parent:_spread_yaw_pitch(dt)
	local spread_scalar = crosshair_settings and crosshair_settings.spread_scalar or 1
	local horizontal_spread_scalar = crosshair_settings and crosshair_settings.spread_scalar_horizontal or 1
	local vertical_spread_scalar = crosshair_settings and crosshair_settings.spread_scalar_vertical or 1
	local hit_progress, _, hit_weakspot = parent:hit_indicator()
	local hit_report = parent:hit_report_array()
	local hit_indicator = context.hit_indicator
	local special_indicator = context.special_indicator
	local spread = context.spread

	context.charge_level = RuntimeContext.resolve_charge_progress(context, decision:charge_source())
	hit_indicator.progress = hit_progress or 0
	hit_indicator.draw = draw_hit_indicator == true
	hit_indicator.weakspot = hit_weakspot == true
	hit_indicator.attack_result = hit_report and hit_report[3] or nil
	hit_indicator.did_damage = hit_report and hit_report[4] or false
	hit_indicator.damage_efficiency = hit_report and hit_report[5] or nil
	hit_indicator.critical = hit_report and hit_report[7] == true or false
	context.has_hit_tags = mod.hit_indicator_presentation.fill_active_tags(hit_indicator, context.hit_tags)

	if show_dot_special_crosshair ~= nil then
		local allowed = show_dot_special_crosshair == true and not special_indicator.suppressed

		special_indicator.draw = allowed
		if allowed then
			special_indicator.active = true
		end
	end

	spread.raw_yaw = yaw
	spread.raw_pitch = pitch
	spread.scalar = spread_scalar
	spread.scalar_horizontal = horizontal_spread_scalar
	spread.scalar_vertical = vertical_spread_scalar
	spread.yaw = yaw and yaw * spread_scalar
	spread.pitch = pitch and pitch * spread_scalar

	local entry, destroyed_widget = acquire_cached_widget(parent, ui_renderer, document)

	if widget and widget ~= entry.widget and widget ~= destroyed_widget then
		local is_cached = false
		local cache = parent._crosshair_genius_widget_cache

		if cache then
			for _, cached_entry in pairs(cache) do
				if cached_entry.widget == widget then
					is_cached = true

					break
				end
			end
		end

		if not is_cached and ui_renderer then
			UIWidget.destroy(ui_renderer, widget)
		end
	end

	parent._widget = entry.widget
	parent._widgets_by_name[crosshair_template.name] = entry.widget
	entry.renderer:update(entry.widget, context, decision)
end

return crosshair_template
