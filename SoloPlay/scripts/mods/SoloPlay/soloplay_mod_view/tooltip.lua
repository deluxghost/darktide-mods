local mod = get_mod("SoloPlay")
local Text = require("scripts/utilities/ui/text")
local UIWidget = require("scripts/managers/ui/ui_widget")

return function (View, defs)
	local nodes = defs.scenegraph_definition

	function View:_draw_tooltip(renderer)
		if self._input_disabled then
			return
		end

		local cursor = self:_using_pointer_navigation()
		local menu = self._selected_setting
		local anchor, key, dy, title, name
		if menu then
			local c = menu.content
			if c.disabled then
				return
			end
			for row = 1, c.num_visible_options do
				local hot = "option_hotspot_" .. row
				local opt = c["row_option_" .. row]
				local hotspot = c[hot]
				if
					not hotspot.disabled
					and (cursor and hotspot.is_hover or not cursor and hotspot.is_selected)
					and opt
					and opt.description
				then
					anchor, key, dy = nodes[menu.name], opt.description, menu.style[hot].offset[2]
					name = opt.display_name
					local style = menu.style["option_text_" .. row]
					if style.dropdown_display_text ~= style.dropdown_full_text then
						title = opt.display_name
					end
					break
				end
			end
		elseif cursor and self._page == "expedition" then
			local c = self._widgets_by_name.exp_auspex.content
			if not c.disabled and not c.hotspot.disabled and c.hotspot.is_hover then
				anchor, key, dy = nodes.exp_auspex, "exp_auspex_tip", 0
			end
		elseif cursor and self._page == "havoc" and self._havoc_conditions_grid then
			local interaction = self._havoc_conditions_grid._widgets_by_name.grid_interaction
			if interaction and interaction.content.hotspot.is_hover then
				local pivot_y = self._havoc_conditions_grid._ui_scenegraph.grid_content_pivot.world_position[2]
				local base_y = self:_scenegraph_world_position("havoc_conditions_preview")[2]
				for _, w in ipairs(self._havoc_conditions_grid:widgets() or {}) do
					local c = w.content
					if c.hotspot and not c.disabled and not c.hotspot.disabled and c.hotspot.is_hover then
						local item_dy = (pivot_y - base_y) + w.offset[2]
						if c.description then
							anchor, key, dy, title, name =
								nodes.havoc_conditions_preview, c.description, item_dy, c.full_name, c.full_name
						elseif c.display_name ~= c.full_name then
							anchor, key, dy = nodes.havoc_conditions_preview, c.full_name, item_dy
						end
						break
					end
				end
			end
		end

		if not anchor then
			return
		end

		local text = key == "exp_auspex_tip" and mod:localize(key) or (key:match("^loc_") and Localize(key) or key)
		if
			not text
			or not text:find("%S")
			or text:find("<unlocalized", 1, true)
			or text:match("^loc_")
			or text == name
		then
			return
		end
		if title then
			text = title .. "\n\n" .. text
		end

		local tip = self._widgets_by_name.option_tooltip
		if tip.content.full_text ~= text then
			tip.content.full_text = text
			-- Measurement needs the padded width; cropping applies size_addition itself.
			text = Text.crop_to_size(renderer, text, tip.style.text, { 420, 956 }, true)
			local height = Text.text_height(renderer, text, tip.style.text, { 384, 1000000 }, true)
			tip.content.text = text
			tip.content.size = { 420, math.min(960, math.ceil(height) + 28) }
		end

		local x, y = anchor.position[1], anchor.position[2]
		local left = x - 16 - 420
		tip.offset[1] = left >= 20 and left or math.min(1480, x + anchor.size[1] + 16)
		tip.offset[2] = math.clamp(y + dy, 20, 980 - tip.content.size[2])
		UIWidget.draw(tip, renderer)
	end
end
