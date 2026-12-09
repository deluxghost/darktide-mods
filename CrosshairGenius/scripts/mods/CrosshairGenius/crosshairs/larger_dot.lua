local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"larger_dot",
	mod:localize("crosshair_genius_crosshair_larger_dot"),
	{
		Preset.component("dot", { size = 8 }, { hide_on_special = true }),
	}
)
