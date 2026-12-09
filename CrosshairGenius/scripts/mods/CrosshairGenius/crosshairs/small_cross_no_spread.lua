local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")
local categories = mod.component_categories

return Preset.create(
	"small_cross_no_spread",
	mod:localize("crosshair_genius_crosshair_small_cross_no_spread"),
	{
		Preset.component("cross", {
			element_length = 10,
			min_spread_distance = 2,
		}),
	},
	{
		category_properties = {
			[categories.crosshair] = {
				enable_spread = false,
			},
		},
	}
)
