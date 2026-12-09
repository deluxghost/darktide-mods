local mod = get_mod("CrosshairGenius")
local RadialSegments = mod.load_module("components/shared/radial_segments")

local function calculate_layout(properties, context)
	local spread = context and context.spread
	local raw_yaw = spread and (spread.raw_yaw or spread.yaw) or 0
	local raw_pitch = spread and (spread.raw_pitch or spread.pitch) or 0
	local scalar_horizontal = spread and spread.scalar_horizontal or 1
	local scalar_vertical = spread and spread.scalar_vertical or 1
	local width = properties.element_width
	local length = properties.element_length
	local minimum_distance = properties.min_spread_distance
	local horizontal_offset = width + math.max(raw_yaw * 25, minimum_distance) * scalar_horizontal
	local vertical_offset = length * 0.5 + math.max(raw_pitch * 25, minimum_distance) * scalar_vertical

	return width, length, horizontal_offset, vertical_offset
end

return RadialSegments.create({
	id = "flamer",
	display_name = mod:localize("crosshair_genius_component_flamer"),
	material = "content/ui/materials/hud/crosshairs/spray_n_pray_spread",
	visible_directions = RadialSegments.HORIZONTAL_ONLY,
	angles = RadialSegments.CARDINAL_ANGLES,
	calculate_layout = calculate_layout,
	standard_properties = {
		element_length = { default = 12, range = { 1, 32 } },
		element_width = { default = 32, range = { 1, 64 } },
		min_spread_distance = { default = 25, range = { 0, 64 } },
	},
})
