local mod = get_mod("CrosshairGenius")
local UIWidget = require("scripts/managers/ui/ui_widget")

local CrosshairRenderer = {}
CrosshairRenderer.__index = CrosshairRenderer

local ZERO_SPREAD = {
	pitch = 0,
	raw_pitch = 0,
	raw_yaw = 0,
	scalar = 1,
	scalar_horizontal = 1,
	scalar_vertical = 1,
	yaw = 0,
}

local function append_passes(destination, source)
	for i = 1, #source do
		destination[#destination + 1] = source[i]
	end
end

local function root_content(content)
	while content.parent do
		content = content.parent
	end

	return content
end

local function combined_visibility(visibility_id, original_visibility)
	return function (content, style)
		if root_content(content)[visibility_id] == false then
			return false
		end

		return not original_visibility or original_visibility(content, style)
	end
end

local function create_component_passes(pass_template, instance_id, visibility_id)
	local passes = table.clone(pass_template)
	local style_ids = {}

	for i = 1, #passes do
		local pass = passes[i]
		local local_style_id = pass.style_id
		local original_visibility = pass.visibility_function

		if local_style_id then
			local style_id = instance_id .. "_" .. local_style_id

			pass.style_id = style_id
			style_ids[local_style_id] = style_id
		end

		pass.visibility_function = combined_visibility(visibility_id, original_visibility)
	end

	return passes, style_ids
end

local function collect_color_targets(passes)
	local targets = {}

	for i = 1, #passes do
		local pass = passes[i]
		local style = pass.style
		local field = style and style.color and "color" or style and style.text_color and "text_color"

		if field and pass.style_id then
			targets[#targets + 1] = {
				base_color = table.clone(style[field]),
				field = field,
				style_id = pass.style_id,
			}
		end
	end

	return targets
end

local function restore_base_colors(instance, widget)
	for i = 1, #instance.color_targets do
		local target = instance.color_targets[i]
		local color = widget.style[target.style_id][target.field]

		for channel = 1, 4 do
			color[channel] = target.base_color[channel]
		end
	end
end

local function same_color(left, right)
	return left and right and left[1] == right[1] and left[2] == right[2] and left[3] == right[3] and left[4] == right[4]
end

local function apply_default_color(instance, widget, color)
	for i = 1, #instance.color_targets do
		local target = instance.color_targets[i]
		local target_color = widget.style[target.style_id][target.field]

		for channel = 1, 4 do
			target_color[channel] = color[channel]
		end
	end
end

local function update_color(instance, widget, color)
	if color == nil then
		if instance.applied_color ~= nil then
			restore_base_colors(instance, widget)

			local resolved_alphas = instance.resolved_alphas

			for i = 1, #instance.color_targets do
				resolved_alphas[i] = instance.color_targets[i].base_color[1]
			end

			instance.applied_color = nil
		end

		return
	end

	if same_color(instance.applied_color, color) then
		return
	end

	restore_base_colors(instance, widget)

	if instance.component.set_color then
		instance.component.set_color(instance, widget, color)
	else
		apply_default_color(instance, widget, color)
	end

	local applied_color = instance.applied_color or {}
	local resolved_alphas = instance.resolved_alphas

	for channel = 1, 4 do
		applied_color[channel] = color[channel]
	end
	for i = 1, #instance.color_targets do
		local target = instance.color_targets[i]

		resolved_alphas[i] = widget.style[target.style_id][target.field][1]
	end

	instance.applied_color = applied_color
end

local function apply_opacity(instance, widget, opacity)
	for i = 1, #instance.color_targets do
		local target = instance.color_targets[i]
		local color = widget.style[target.style_id][target.field]

		color[1] = instance.resolved_alphas[i] * opacity
	end
end

local function visibility(category_id, properties, context, decision, active_hit_tags, has_special_components)
	local categories = mod.component_categories
	local special = context.special_indicator
	local decision_special = decision and decision:visibility(categories.special_indicator)
	local special_visible

	if decision_special == false then
		special_visible = false
	elseif decision_special == true then
		special_visible = true
	else
		special_visible = special and special.draw == true and special.active == true or false
	end

	if category_id == categories.crosshair then
		local decision_crosshair = decision and decision:visibility(categories.crosshair)

		if decision_crosshair == false then
			return false, 1
		end
		if decision_crosshair ~= true and context.crosshair_visible == false then
			return false, 1
		end
		if special_visible and has_special_components and properties.hide_on_special == true then
			return false, 1
		end

		return true, 1
	end

	if category_id == categories.special_indicator then
		return special_visible, 1
	end

	local hit = context.hit_indicator
	local decision_hit = decision and decision:visibility(categories.hit_indicator)

	if decision_hit == false then
		return false, 0
	end

	local draw_hit = decision_hit == true or (hit and hit.draw == true)
	local visible = draw_hit and mod.hit_indicator_presentation.should_show(properties, active_hit_tags) or false
	local opacity = visible and hit and math.ease_sine(hit.progress or 0) or 0

	return visible, opacity
end

CrosshairRenderer.new = function (class, document, error_handler)
	return setmetatable({
		_component_instances = {},
		_document = document,
		_error_handler = error_handler,
		_has_special_components = false,
		_is_built = false,
		_scratch_hit_tags = mod.hit_indicator_presentation.create_tags_table(),
	}, class)
end

CrosshairRenderer._report_error = function (self, message)
	if self._error_handler then
		self._error_handler(message)
	end
end

CrosshairRenderer._build_component = function (self, component_data, category_id, index)
	local validation = self._document:component_validation(category_id, index)

	if not validation or not validation.valid then
		local message = validation and validation.errors[1]
			or string.format("%s component %d has no validation result.", category_id, index)

		self:_report_error(message)

		return nil
	end

	local component = validation.definition
	local instance_id = string.format("%s_component_%d", category_id, index)
	local visibility_id = instance_id .. "_visible"
	local passes, style_ids = create_component_passes(component.pass_template, instance_id, visibility_id)

	local color_targets = collect_color_targets(passes)
	local resolved_alphas = {}

	for i = 1, #color_targets do
		resolved_alphas[i] = color_targets[i].base_color[1]
	end

	local ref = component_data.component
	local component_key = type(ref) == "table" and string.format("%s:%s", tostring(ref.source), tostring(ref.id)) or nil

	return {
		applied_color = nil,
		base_geometry = nil,
		base_properties = component_data.base_properties,
		category_id = category_id,
		category_properties = self._document:category_data(category_id).properties,
		color_targets = color_targets,
		component = component,
		component_data = component_data,
		component_key = component_key,
		last_opacity = 1,
		passes = passes,
		preview_properties = nil,
		properties = component_data.properties,
		resolved_alphas = resolved_alphas,
		style_ids = style_ids,
		visibility_id = visibility_id,
	}
end

CrosshairRenderer._append_category = function (self, passes, category)
	local category_data = self._document:category_data(category.id)
	local validation = self._document:category_validation(category.id)

	if not validation or not validation.properties_valid then
		self:_report_error(string.format("Crosshair category `%s` has invalid properties.", category.id))

		return
	end

	for i = 1, #category_data.components do
		local instance = self:_build_component(category_data.components[i], category.id, i)

		if instance then
			self._component_instances[#self._component_instances + 1] = instance
			append_passes(passes, instance.passes)
		end
	end
end

CrosshairRenderer.build_passes = function (self, optional_inherit_pass_transform)
	local passes = {}
	local categories = mod.component_categories.list()

	self._component_instances = {}
	self._is_built = true

	for i = 1, #categories do
		self:_append_category(passes, categories[i])
	end

	if optional_inherit_pass_transform then
		for i = 1, #passes do
			local pass = passes[i]

			pass.style = pass.style or {}
			pass.style.inherit_pass_transform = optional_inherit_pass_transform
		end
	end

	local initial_visibility = {}
	local are_packages_loaded = mod.are_packages_loaded
	local special_category = mod.component_categories.special_indicator
	local has_special_components = false

	for i = 1, #self._component_instances do
		local instance = self._component_instances[i]

		if instance.category_id == special_category then
			has_special_components = true
		end

		initial_visibility[instance.visibility_id] = not are_packages_loaded or are_packages_loaded(instance.component.packages)
	end

	self._has_special_components = has_special_components

	return passes, initial_visibility
end

CrosshairRenderer.create_widget_definition = function (self, scenegraph_id)
	local passes, initial_visibility = self:build_passes()
	local definition = UIWidget.create_definition(passes, scenegraph_id)

	definition.passes = definition.passes or {}
	definition.content = definition.content or {}
	definition.style = definition.style or {}

	for visibility_id, ready in pairs(initial_visibility) do
		definition.content[visibility_id] = ready
	end

	return definition
end

CrosshairRenderer.preview_component_property = function (self, component_data, property_id, value)
	for i = 1, #self._component_instances do
		local instance = self._component_instances[i]

		if instance.component_data == component_data then
			local properties = instance.preview_properties

			if not properties then
				properties = table.clone(instance.properties)
				instance.preview_properties = properties
			end

			properties[property_id] = value

			return true
		end
	end

	return false
end

CrosshairRenderer.clear_component_property_preview = function (self, component_data)
	for i = 1, #self._component_instances do
		local instance = self._component_instances[i]

		if instance.component_data == component_data then
			instance.preview_properties = nil

			return true
		end
	end

	return false
end

local function ensure_base_geometry(instance, widget)
	if instance.base_geometry then
		return instance.base_geometry
	end

	local base_geometry = {}
	local widget_style = widget.style

	for _, style_id in pairs(instance.style_ids) do
		local pass_style = widget_style[style_id]

		if pass_style then
			base_geometry[style_id] = {
				offset = pass_style.offset and {
					pass_style.offset[1] or 0,
					pass_style.offset[2] or 0,
					pass_style.offset[3] or 0,
				} or nil,
				pivot = pass_style.pivot and pass_style.pivot[1] ~= nil and pass_style.pivot[2] ~= nil
					and {
						pass_style.pivot[1],
						pass_style.pivot[2],
					} or nil,
				size = pass_style.size and {
					pass_style.size[1] or 0,
					pass_style.size[2] or 0,
				} or nil,
			}
		end
	end

	instance.base_geometry = base_geometry

	return base_geometry
end

local function restore_base_geometry(instance, widget)
	local base_geometry = ensure_base_geometry(instance, widget)
	local widget_style = widget.style

	for style_id, geom in pairs(base_geometry) do
		local pass_style = widget_style[style_id]

		if pass_style then
			if geom.size and pass_style.size then
				pass_style.size[1] = geom.size[1]
				pass_style.size[2] = geom.size[2]
			end
			if geom.offset and pass_style.offset then
				pass_style.offset[1] = geom.offset[1]
				pass_style.offset[2] = geom.offset[2]
			end
			if pass_style.pivot then
				if geom.pivot then
					pass_style.pivot[1] = geom.pivot[1]
					pass_style.pivot[2] = geom.pivot[2]
				else
					pass_style.pivot[1] = nil
					pass_style.pivot[2] = nil
				end
			end
		end
	end
end

local function pass_local_bounds(pass_style)
	local size = pass_style.size

	if not size then
		return nil
	end

	local w = size[1] or 0
	local h = size[2] or 0

	if w <= 0 or h <= 0 then
		return nil
	end

	local offset = pass_style.offset
	local ox = offset and offset[1] or 0
	local oy = offset and offset[2] or 0
	local h_align = pass_style.horizontal_alignment or "left"
	local v_align = pass_style.vertical_alignment or "top"
	local left

	if h_align == "center" then
		left = ox - w * 0.5
	elseif h_align == "right" then
		left = ox - w
	else
		left = ox
	end

	local top

	if v_align == "center" then
		top = oy - h * 0.5
	elseif v_align == "bottom" then
		top = oy - h
	else
		top = oy
	end

	local angle = pass_style.angle

	if not angle or angle == 0 then
		return left, top, left + w, top + h
	end

	local pivot = pass_style.pivot
	local px = left + (pivot and pivot[1] or w * 0.5)
	local py = top + (pivot and pivot[2] or h * 0.5)
	local cos_a = math.cos(angle)
	local sin_a = math.sin(angle)
	local corners_x = { left, left + w, left + w, left }
	local corners_y = { top, top, top + h, top + h }
	local min_x, min_y = math.huge, math.huge
	local max_x, max_y = -math.huge, -math.huge

	for i = 1, 4 do
		local dx = corners_x[i] - px
		local dy = corners_y[i] - py
		local rx = px + dx * cos_a - dy * sin_a
		local ry = py + dx * sin_a + dy * cos_a

		if rx < min_x then
			min_x = rx
		end
		if rx > max_x then
			max_x = rx
		end
		if ry < min_y then
			min_y = ry
		end
		if ry > max_y then
			max_y = ry
		end
	end

	return min_x, min_y, max_x, max_y
end

local function apply_fit_bounds(instances, widget, fit_bounds)
	local max_w = (fit_bounds.width or 64) - (fit_bounds.padding or 6) * 2
	local max_h = (fit_bounds.height or 64) - (fit_bounds.padding or 6) * 2

	if max_w <= 0 or max_h <= 0 then
		return
	end

	local widget_style = widget.style
	local min_x, min_y = math.huge, math.huge
	local max_x, max_y = -math.huge, -math.huge
	local found = false

	for i = 1, #instances do
		local instance = instances[i]

		if widget.content[instance.visibility_id] ~= false then
			for _, style_id in pairs(instance.style_ids) do
				local pass_style = widget_style[style_id]

				if pass_style and pass_style.visible ~= false then
					local x1, y1, x2, y2 = pass_local_bounds(pass_style)

					if x1 then
						found = true
						if x1 < min_x then
							min_x = x1
						end
						if y1 < min_y then
							min_y = y1
						end
						if x2 > max_x then
							max_x = x2
						end
						if y2 > max_y then
							max_y = y2
						end
					end
				end
			end
		end
	end

	if not found then
		return
	end

	local half_w = math.max(math.abs(min_x), math.abs(max_x))
	local half_h = math.max(math.abs(min_y), math.abs(max_y))
	local scale_x = half_w > 0 and (max_w * 0.5) / half_w or 1
	local scale_y = half_h > 0 and (max_h * 0.5) / half_h or 1
	local scale = math.min(1, scale_x, scale_y)

	if scale >= 0.999 then
		return
	end

	for i = 1, #instances do
		local instance = instances[i]

		for _, style_id in pairs(instance.style_ids) do
			local pass_style = widget_style[style_id]

			if pass_style then
				if pass_style.size then
					pass_style.size[1] = pass_style.size[1] * scale
					pass_style.size[2] = pass_style.size[2] * scale
				end
				if pass_style.offset then
					pass_style.offset[1] = pass_style.offset[1] * scale
					pass_style.offset[2] = pass_style.offset[2] * scale
				end
				if pass_style.pivot and pass_style.pivot[1] ~= nil and pass_style.pivot[2] ~= nil then
					pass_style.pivot[1] = pass_style.pivot[1] * scale
					pass_style.pivot[2] = pass_style.pivot[2] * scale
				end
			end
		end
	end
end

CrosshairRenderer.are_packages_ready = function (self)
	local are_packages_loaded = mod.are_packages_loaded

	if not are_packages_loaded then
		return true
	end

	for i = 1, #self._component_instances do
		if not are_packages_loaded(self._component_instances[i].component.packages) then
			return false
		end
	end

	return true
end

CrosshairRenderer.update = function (self, widget, context, decision, fit_bounds)
	if not self._is_built or not widget then
		return
	end

	context = context or {}

	local active_hit_tags = context.hit_tags

	if not active_hit_tags then
		active_hit_tags = self._scratch_hit_tags
		mod.hit_indicator_presentation.fill_active_tags(context.hit_indicator, active_hit_tags)
	end

	local has_special_components = self._has_special_components
	local are_packages_loaded = mod.are_packages_loaded
	local crosshair_category = mod.component_categories.crosshair
	local metric_none = mod.metrics.NONE
	local resolve_metric = mod.runtime_context and mod.runtime_context.resolve_metric

	for i = 1, #self._component_instances do
		local instance = self._component_instances[i]

		if fit_bounds then
			restore_base_geometry(instance, widget)
		end

		local properties = instance.preview_properties or instance.properties
		local visible, opacity = visibility(
			instance.category_id,
			instance.base_properties,
			context,
			decision,
			active_hit_tags,
			has_special_components
		)
		local packages_ready = not are_packages_loaded or are_packages_loaded(instance.component.packages)

		widget.content[instance.visibility_id] = visible and packages_ready

		local effective_metric

		if instance.category_id == crosshair_category then
			local configured_metric = instance.base_properties and instance.base_properties.metric or metric_none

			effective_metric = decision and decision:resolve_metric(configured_metric) or configured_metric
		end

		local color = decision and decision:color(instance.category_id, instance.component_key, effective_metric)
			or instance.base_properties and instance.base_properties.color
			or nil

		update_color(instance, widget, color)
		if instance.component.update then
			local disable_spread = instance.category_properties and instance.category_properties.enable_spread == false
			local original_spread = context.spread
			local original_metric = context.metric

			if disable_spread then
				context.spread = ZERO_SPREAD
			end

			context.metric = effective_metric and resolve_metric and resolve_metric(context, effective_metric) or nil

			local ok, err = pcall(instance.component.update, instance, widget, properties, context)

			context.spread = original_spread
			context.metric = original_metric

			if not ok then
				error(err, 0)
			end
		end
		if opacity ~= 1 or instance.last_opacity ~= 1 then
			apply_opacity(instance, widget, opacity)
			instance.last_opacity = opacity
		end
	end

	if fit_bounds then
		apply_fit_bounds(self._component_instances, widget, fit_bounds)
	end
end

return CrosshairRenderer
