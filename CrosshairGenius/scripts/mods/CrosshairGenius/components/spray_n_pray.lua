local mod = get_mod("CrosshairGenius")
local RadialSegments = mod.load_module("components/shared/radial_segments")

return RadialSegments.create({
	id = "spray_n_pray",
	display_name = mod:localize("crosshair_genius_component_spray_n_pray"),
	material = "content/ui/materials/hud/crosshairs/spray_n_pray_spread_2",
	visible_directions = RadialSegments.ALL_DIRECTIONS,
	angles = RadialSegments.CARDINAL_ANGLES,
	calculate_layout = RadialSegments.make_line_layout(10, true),
	standard_properties = {
		element_length = { default = 12, range = { 1, 32 } },
		element_width = { default = 18, range = { 1, 48 } },
		min_spread_distance = { default = 8, range = { 0, 48 } },
	},
})
