local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local CenterTexture = {}

CenterTexture.create = function (settings)
	local default_size = settings.default_size or 4
	local min_size = settings.min_size or 1
	local max_size = settings.max_size or 32

	return {
		id = settings.id,
		display_name = settings.display_name,
		packages = settings.packages or {
			"packages/ui/hud/crosshair/crosshair",
		},
		property_definitions = {
			{
				id = "size",
				display_name = mod:localize("crosshair_genius_property_size"),
				type = "number",
				default_value = default_size,
				range = { min_size, max_size },
				step_size_value = 1,
				decimals_number = 0,
			},
		},
		pass_template = {
			{
				pass_type = "texture",
				value = settings.material,
				style_id = "center",
				style = {
					horizontal_alignment = "center",
					vertical_alignment = "center",
					offset = { 0, 0, 1 },
					size = { default_size, default_size },
					color = UIHudSettings.color_tint_main_1,
				},
			},
		},
		set_color = function (instance, widget, color)
			set_style_color(widget.style[instance.style_ids.center].color, color)
		end,
		update = function (instance, widget, properties)
			local size = properties.size
			local style_size = widget.style[instance.style_ids.center].size

			style_size[1] = size
			style_size[2] = size
		end,
	}
end

return CenterTexture
