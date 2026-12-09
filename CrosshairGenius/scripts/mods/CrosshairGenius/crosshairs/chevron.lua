local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"chevron",
	mod:localize("crosshair_genius_crosshair_chevron"),
	{
		Preset.component("chevron"),
	}
)
