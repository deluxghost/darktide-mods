local UIWidget = require("scripts/managers/ui/ui_widget")

local BUILTIN_TABS = {
	normal = true,
	havoc = true,
	expedition = true,
}

local BUILTIN_ELEMENTS = {
	modifier_grid = true,
	havoc_conditions_grid = true,
	input_legend = true,
}

local registry = {}
local next_seq = 0

local custom_tabs = {}

function custom_tabs.register(spec)
	if type(spec) ~= "table" or type(spec.id) ~= "string" or spec.id == "" or BUILTIN_TABS[spec.id] then
		return false
	end
	local existing = registry[spec.id]
	local seq = existing and existing.seq or (next_seq + 1)
	if not existing then
		next_seq = seq
	end
	local copy = {}
	for k, v in pairs(spec) do
		copy[k] = v
	end
	registry[spec.id] = {
		spec = copy,
		seq = seq,
	}
	return true
end

function custom_tabs.unregister(id)
	if type(id) ~= "string" or not registry[id] then
		return false
	end
	registry[id] = nil
	return true
end

function custom_tabs.get_all()
	local list = {}
	for _, entry in pairs(registry) do
		list[#list + 1] = entry
	end
	table.sort(list, function (a, b)
		local order_a = type(a.spec.order) == "number" and a.spec.order or 0
		local order_b = type(b.spec.order) == "number" and b.spec.order or 0
		if order_a ~= order_b then
			return order_a < order_b
		end
		return a.seq < b.seq
	end)
	local result = {}
	for i, entry in ipairs(list) do
		result[i] = entry.spec
	end
	return result
end

function custom_tabs.build_definitions(base_defs, view)
	local base_nodes = base_defs.scenegraph_definition
	local nodes = {}
	for k, v in pairs(base_nodes) do
		nodes[k] = v
	end
	local widgets = {}
	for k, v in pairs(base_defs.widget_definitions) do
		widgets[k] = v
	end
	local tabs = {}
	for i, id in ipairs(base_defs.tabs) do
		tabs[i] = id
	end

	local registered = custom_tabs.get_all()
	local by_id = {}

	for _, tab in ipairs(registered) do
		local id = tab.id
		local page_node = "page_" .. id
		local tab_node = "tab_" .. id
		tabs[#tabs + 1] = id
		by_id[id] = tab

		nodes[page_node] = {
			parent = "canvas",
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { 1920, 1080 },
			position = { 0, 0, 0 },
		}
		nodes[tab_node] = {
			parent = "canvas",
			horizontal_alignment = "left",
			vertical_alignment = "top",
			size = { 250, 52 },
			position = { 136, 120, 0 },
		}

		local title = type(tab.title) == "function" and tab.title(view) or tab.title or id
		widgets[tab_node] = UIWidget.create_definition(base_defs.tab_passes, tab_node, { text = tostring(title) })

		local custom_nodes = type(tab.scenegraph_definition) == "function"
				and tab.scenegraph_definition(view, page_node)
			or tab.scenegraph_definition
		if type(custom_nodes) == "table" then
			for node_name, def in pairs(custom_nodes) do
				if not base_nodes[node_name] and node_name ~= page_node and node_name ~= tab_node then
					local cloned = table.clone(def)
					if cloned.parent == nil then
						cloned.parent = page_node
					end
					if cloned.horizontal_alignment == nil then
						cloned.horizontal_alignment = "left"
					end
					if cloned.vertical_alignment == nil then
						cloned.vertical_alignment = "top"
					end
					if cloned.position == nil then
						cloned.position = { 0, 0, 0 }
					end
					nodes[node_name] = cloned
				end
			end
		end
	end

	local instance_defs = {
		scenegraph_definition = nodes,
		widget_definitions = widgets,
		pages = base_defs.pages,
		tabs = tabs,
		tab_passes = base_defs.tab_passes,
		legend_inputs = base_defs.legend_inputs,
	}

	return instance_defs, tabs, registered, by_id
end

function custom_tabs.create_context(view, tab)
	local id = tab.id
	local page_node = "page_" .. id
	local ctx = {
		id = id,
		view = view,
		page_node = page_node,
		widgets = {},
		widgets_by_name = {},
		elements = {},
		elements_by_name = {},
	}

	function ctx:set_title(title)
		local widget = view._widgets_by_name["tab_" .. id]
		if widget then
			widget.content.text = tostring(title)
			view:_layout_tabs()
		end
	end

	function ctx:create_widget(name, definition)
		local def = definition
		if def.scenegraph_id == nil then
			def = {}
			for k, v in pairs(definition) do
				def[k] = v
			end
			def.scenegraph_id = page_node
		end
		local widget = UIWidget.init(name, def)
		local existing = self.widgets_by_name[name]
		if existing then
			if view._ui_renderer then
				UIWidget.destroy(view._ui_renderer, existing)
			end
			for i, w in ipairs(self.widgets) do
				if w == existing then
					self.widgets[i] = widget
					break
				end
			end
		else
			self.widgets[#self.widgets + 1] = widget
		end
		self.widgets_by_name[name] = widget
		return widget
	end

	function ctx:destroy_widget(name)
		local existing = self.widgets_by_name[name]
		if not existing then
			return
		end
		if view._ui_renderer then
			UIWidget.destroy(view._ui_renderer, existing)
		end
		self.widgets_by_name[name] = nil
		for i, w in ipairs(self.widgets) do
			if w == existing then
				table.remove(self.widgets, i)
				break
			end
		end
	end

	function ctx:add_element(element_class, name, layer, context, reference_name)
		if BUILTIN_ELEMENTS[name] then
			return nil
		end
		local existing = self.elements_by_name[name]
		local element = view:_add_element(element_class, name, layer, context, reference_name)
		if existing then
			for i, el in ipairs(self.elements) do
				if el == existing then
					self.elements[i] = element
					break
				end
			end
		else
			self.elements[#self.elements + 1] = element
		end
		self.elements_by_name[name] = element
		local active = view._page == id
		if element.set_visibility then
			element:set_visibility(active)
		end
		if element.disable_input then
			element:disable_input(not active)
		end
		return element
	end

	return ctx
end

return custom_tabs
