local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"charge_up_ads",
	mod:localize("crosshair_genius_crosshair_charge_up_ads"),
	{
		Preset.component("charge_up", { center_distance = 122 }),
	}
)
