local mod = get_mod("CrosshairGenius")
local RadialSegments = mod.load_module("components/shared/radial_segments")

return RadialSegments.create({
	id = "assault",
	display_name = mod:localize("crosshair_genius_component_assault"),
	material = "content/ui/materials/hud/crosshairs/default_spread",
	visible_directions = RadialSegments.ALL_DIRECTIONS,
	angles = {
		top = math.rad(90),
		bottom = math.rad(-90),
		left = math.rad(0),
		right = math.rad(180),
	},
	calculate_layout = RadialSegments.make_line_layout(15, false),
	standard_properties = {
		element_length = { default = 8, range = { 1, 32 } },
		element_width = { default = 4, range = { 1, 16 } },
		min_spread_distance = { default = 2, range = { 0, 32 } },
	},
})
