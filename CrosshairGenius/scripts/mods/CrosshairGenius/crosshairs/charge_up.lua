local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"charge_up",
	mod:localize("crosshair_genius_crosshair_charge_up"),
	{
		Preset.component("dot", nil, { hide_on_special = true }),
		Preset.component("charge_up"),
	}
)
