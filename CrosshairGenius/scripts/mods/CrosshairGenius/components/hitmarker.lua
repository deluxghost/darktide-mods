local mod = get_mod("CrosshairGenius")
local HitmarkerSegments = mod.load_module("components/shared/hitmarker_segments")

return HitmarkerSegments.create({
	id = "hitmarker",
	display_name = mod:localize("crosshair_genius_component_hitmarker"),
	material = "content/ui/materials/hud/crosshairs/hit_marker",
	element_length = 15,
	element_width = 3,
	center_distance = 12,
})
