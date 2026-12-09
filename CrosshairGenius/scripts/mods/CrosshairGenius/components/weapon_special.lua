local mod = get_mod("CrosshairGenius")
local CenterTexture = mod.load_module("components/shared/center_texture")

return CenterTexture.create({
	id = "weapon_special",
	display_name = mod:localize("crosshair_genius_component_weapon_special"),
	material = "content/ui/materials/hud/crosshairs/center_dot_special",
	default_size = 8,
})
