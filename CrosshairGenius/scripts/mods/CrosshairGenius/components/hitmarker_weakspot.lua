local mod = get_mod("CrosshairGenius")
local HitmarkerSegments = mod.load_module("components/shared/hitmarker_segments")

return HitmarkerSegments.create({
	id = "hitmarker_weakspot",
	display_name = mod:localize("crosshair_genius_component_hitmarker_weakspot"),
	material = "content/ui/materials/hud/crosshairs/hit_marker_weakspot",
	element_length = 15,
	element_width = 5,
	center_distance = 12,
})
