local mod = get_mod("CrosshairGenius")
local Preset = mod.load_module("crosshairs/preset")

return Preset.create(
	"t_shape",
	mod:localize("crosshair_genius_crosshair_t_shape"),
	{
		Preset.component("dot", nil, { hide_on_special = true }),
		Preset.component("cross", { show_top = false }),
	}
)
