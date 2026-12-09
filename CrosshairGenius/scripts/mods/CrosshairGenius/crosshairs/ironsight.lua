local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"ironsight",
	mod:localize("crosshair_genius_crosshair_ironsight"),
	{},
	{ no_special_indicator = true }
)
