local mod = get_mod("CrosshairGenius")
local RadialSegments = mod.load_module("components/shared/radial_segments")

return RadialSegments.create({
	id = "shotgun",
	display_name = mod:localize("crosshair_genius_component_shotgun"),
	material = "content/ui/materials/hud/crosshairs/shotgun_spread_2",
	visible_directions = RadialSegments.ALL_DIRECTIONS,
	angles = RadialSegments.CARDINAL_ANGLES,
	calculate_layout = RadialSegments.make_line_layout(10, true),
	standard_properties = {
		element_length = { default = 8, range = { 1, 32 } },
		element_width = { default = 24, range = { 1, 64 } },
		min_spread_distance = { default = 12, range = { 0, 64 } },
	},
})
