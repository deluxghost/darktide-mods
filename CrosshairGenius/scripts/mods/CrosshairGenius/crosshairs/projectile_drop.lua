local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"projectile_drop",
	mod:localize("crosshair_genius_crosshair_projectile_drop"),
	{
		Preset.component("projectile_drop"),
	}
)
