local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"circle",
	mod:localize("crosshair_genius_crosshair_circle"),
	{
		Preset.component("weapon_special", { size = 16 }),
	}
)
