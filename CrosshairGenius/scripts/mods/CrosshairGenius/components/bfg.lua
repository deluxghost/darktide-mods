local mod = get_mod("CrosshairGenius")
local RadialSegments = mod.load_module("components/shared/radial_segments")

return RadialSegments.create({
	id = "bfg",
	display_name = mod:localize("crosshair_genius_component_bfg"),
	material = "content/ui/materials/hud/crosshairs/arrow_top",
	visible_directions = RadialSegments.ALL_DIRECTIONS,
	angles = RadialSegments.CARDINAL_ANGLES,
	calculate_layout = RadialSegments.make_line_layout(10, true),
	standard_properties = {
		element_length = { default = 10, range = { 1, 32 } },
		element_width = { default = 8, range = { 1, 32 } },
		min_spread_distance = { default = 1, range = { 0, 32 } },
	},
})
