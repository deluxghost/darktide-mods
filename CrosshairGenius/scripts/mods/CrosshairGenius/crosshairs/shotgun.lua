local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"shotgun",
	mod:localize("crosshair_genius_crosshair_shotgun"),
	{
		Preset.component("shotgun"),
	}
)
