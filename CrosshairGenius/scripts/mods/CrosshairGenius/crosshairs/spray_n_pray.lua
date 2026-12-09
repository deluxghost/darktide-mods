local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"spray_n_pray",
	mod:localize("crosshair_genius_crosshair_spray_n_pray"),
	{
		Preset.component("spray_n_pray"),
	}
)
