local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"assault",
	mod:localize("crosshair_genius_crosshair_assault"),
	{
		Preset.component("assault"),
	}
)
