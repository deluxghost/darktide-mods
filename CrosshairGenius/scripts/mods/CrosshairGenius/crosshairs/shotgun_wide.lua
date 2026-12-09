local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"shotgun_wide",
	mod:localize("crosshair_genius_crosshair_shotgun_wide"),
	{
		Preset.component("shotgun_wide"),
	}
)
