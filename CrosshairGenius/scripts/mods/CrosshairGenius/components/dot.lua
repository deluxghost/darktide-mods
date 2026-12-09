local mod = get_mod("CrosshairGenius")
local CenterTexture = mod.load_module("components/shared/center_texture")

return CenterTexture.create({
	id = "dot",
	display_name = mod:localize("crosshair_genius_component_dot"),
	material = "content/ui/materials/hud/crosshairs/center_dot",
	default_size = 4,
})
