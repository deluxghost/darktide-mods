local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"cross",
	mod:localize("crosshair_genius_crosshair_cross"),
	{
		Preset.component("dot", nil, { hide_on_special = true }),
		Preset.component("cross"),
	}
)
