local mod = get_mod("CrosshairGenius")

local CrosshairDecision = {}
CrosshairDecision.__index = CrosshairDecision

local function copy_color(destination, source)
	for i = 1, 4 do
		destination[i] = source[i]
	end
end

local function array_contains(list, value)
	for i = 1, #list do
		if list[i] == value then
			return true
		end
	end

	return false
end

CrosshairDecision.new = function (class)
	local valid_categories = {}
	local category_ids = {}
	local visibilities = {}
	local categories = mod.component_categories.list()

	for i = 1, #categories do
		local id = categories[i].id

		valid_categories[id] = true
		category_ids[i] = id
		visibilities[id] = nil
	end

	return setmetatable({
		_category_ids = category_ids,
		_color_layer_count = 0,
		_color_layers = {},
		_document = nil,
		_metric_overrides = {},
		_passthrough = false,
		_valid_categories = valid_categories,
		_visibilities = visibilities,
	}, class)
end

CrosshairDecision.reset = function (self)
	self._document = nil
	self._passthrough = false
	self._color_layer_count = 0

	table.clear(self._metric_overrides)

	local category_ids = self._category_ids
	local visibilities = self._visibilities

	for i = 1, #category_ids do
		visibilities[category_ids[i]] = nil
	end
end

CrosshairDecision.document = function (self)
	return self._document
end

CrosshairDecision.set_document = function (self, document)
	self._document = document
end

CrosshairDecision.color = function (self, category_id, component_key, effective_metric)
	for i = self._color_layer_count, 1, -1 do
		local layer = self._color_layers[i]

		if layer.category_id == category_id then
			if layer.metric_id ~= nil then
				if effective_metric == layer.metric_id then
					return layer.has_color and layer.color or nil
				end
			else
				local filter_set = layer.component_set

				if filter_set then
					if component_key ~= nil and filter_set[component_key] then
						return layer.has_color and layer.color or nil
					end
				else
					local filter = layer.components

					if not filter or (component_key ~= nil and array_contains(filter, component_key)) then
						return layer.has_color and layer.color or nil
					end
				end
			end
		end
	end

	return nil
end

local function acquire_color_layer(self)
	local next_index = self._color_layer_count + 1
	local layer = self._color_layers[next_index]

	if not layer then
		layer = {
			category_id = nil,
			color = { 0, 0, 0, 0 },
			component_set = nil,
			components = nil,
			has_color = false,
			metric_id = nil,
		}
		self._color_layers[next_index] = layer
	end

	self._color_layer_count = next_index

	return layer
end

CrosshairDecision.set_color = function (self, category_id, color, components, component_set)
	if not self._valid_categories[category_id] then
		error(string.format("Unknown component category `%s`.", tostring(category_id)))
	end

	local layer = acquire_color_layer(self)

	layer.category_id = category_id
	layer.metric_id = nil
	layer.component_set = component_set
	layer.components = not component_set and type(components) == "table" and #components > 0 and components or nil

	if color == nil then
		layer.has_color = false
	else
		copy_color(layer.color, color)
		layer.has_color = true
	end
end

CrosshairDecision.set_metric_color = function (self, metric_id, color)
	local layer = acquire_color_layer(self)

	layer.category_id = mod.component_categories.crosshair
	layer.metric_id = metric_id
	layer.component_set = nil
	layer.components = nil

	if color == nil then
		layer.has_color = false
	else
		copy_color(layer.color, color)
		layer.has_color = true
	end
end

CrosshairDecision.visibility = function (self, category_id)
	return self._visibilities[category_id]
end

CrosshairDecision.set_visibility = function (self, category_id, visible)
	if not self._valid_categories[category_id] then
		error(string.format("Unknown component category `%s`.", tostring(category_id)))
	end

	self._visibilities[category_id] = visible
end

CrosshairDecision.passthrough = function (self)
	return self._passthrough
end

CrosshairDecision.set_passthrough = function (self, passthrough)
	self._passthrough = passthrough == true
end

CrosshairDecision.metric_override = function (self, metric_id)
	return self._metric_overrides[metric_id]
end

CrosshairDecision.set_metric_override = function (self, metric_id, display_as)
	self._metric_overrides[metric_id] = display_as
end

CrosshairDecision.resolve_metric = function (self, configured_metric)
	local none_id = mod.metrics.NONE

	if configured_metric == nil or configured_metric == none_id then
		return none_id
	end

	local override = self._metric_overrides[configured_metric]

	if override ~= nil then
		return override
	end

	return configured_metric
end

return CrosshairDecision
