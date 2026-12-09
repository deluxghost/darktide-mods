local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"dot",
	mod:localize("crosshair_genius_crosshair_dot"),
	{
		Preset.component("dot", nil, { hide_on_special = true }),
	}
)
