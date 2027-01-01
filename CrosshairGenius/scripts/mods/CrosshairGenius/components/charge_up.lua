local mod = get_mod("CrosshairGenius")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local set_style_color = mod.utils.set_style_color

local DEFAULT_DISTANCE = 32
local WIDTH = 24
local HEIGHT = 56
-- charge_up and charge_up_mask share the same 48x112 arc geometry with the inner margin baked in,
-- so keep a 1:1 height to avoid misalignment.
local MASK_HEIGHT = HEIGHT

local directions = {
	{ id = "top", x = 0, y = -1, mirrored = true },
	{ id = "bottom", x = 0, y = 1 },
	{ id = "left", x = -1, y = 0, mirrored = true },
	{ id = "right", x = 1, y = 0 },
}

local function bar_pass(direction, mask)
	local rotated = direction.y ~= 0
	local mirrored = direction.mirrored
	local height = mask and MASK_HEIGHT or HEIGHT

	return {
		pass_type = rotated and "rotated_texture" or (mask or mirrored) and "texture_uv" or "texture",
		value = mask and "content/ui/materials/hud/crosshairs/charge_up_mask" or "content/ui/materials/hud/crosshairs/charge_up",
		style_id = mask and direction.mask_id or direction.charge_id,
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			visible = not rotated,
			angle = rotated and math.rad(-90) or nil,
			pivot = rotated and { WIDTH * 0.5, height * 0.5 } or nil,
			uvs = {
				{ mirrored and 1 or 0, 0 },
				{ mirrored and 0 or 1, 1 },
			},
			offset = { direction.x * DEFAULT_DISTANCE, direction.y * DEFAULT_DISTANCE, mask and 2 or 1 },
			size = { WIDTH, height },
			color = UIHudSettings.color_tint_main_1,
		},
	}
end

local pass_template = {}
local property_definitions = {}

for i = 1, #directions do
	local direction = directions[i]

	direction.charge_id = "charge_" .. direction.id
	direction.mask_id = "mask_" .. direction.id
	direction.property_id = "show_" .. direction.id

	pass_template[i] = bar_pass(direction, false)
	pass_template[i + #directions] = bar_pass(direction, true)
	property_definitions[i] = {
		id = direction.property_id,
		display_name = mod:localize("crosshair_genius_property_show_" .. direction.id),
		type = "boolean",
		default_value = direction.y == 0,
	}
end

local function distance_property(id, display_name)
	return {
		id = id,
		display_name = display_name,
		type = "number",
		default_value = DEFAULT_DISTANCE,
		range = { 0, 160 },
		step_size_value = 1,
		decimals_number = 0,
	}
end

property_definitions[#property_definitions + 1] = distance_property(
	"center_distance",
	mod:localize("crosshair_genius_property_horizontal_distance")
)
property_definitions[#property_definitions + 1] = distance_property(
	"vertical_distance",
	mod:localize("crosshair_genius_property_vertical_distance")
)

local component = {
	id = "charge_up",
	display_name = mod:localize("crosshair_genius_component_charge_up"),
	packages = {
		"packages/ui/hud/crosshair/crosshair",
	},
	default_base_properties = {
		metric = "charge",
	},
	property_definitions = property_definitions,
	pass_template = pass_template,
}

component.set_color = function (instance, widget, color)
	for _, style_id in pairs(instance.style_ids) do
		set_style_color(widget.style[style_id].color, color)
	end
end

component.update = function (instance, widget, properties, context)
	local style_ids = instance.style_ids
	local style = widget.style
	local horizontal_distance = properties.center_distance
	local vertical_distance = properties.vertical_distance
	local metric = context and context.metric
	local charge_level = 0

	if metric then
		local span = metric.max - metric.min

		if span > 0 then
			charge_level = math.clamp((metric.value - metric.min) / span, 0, 1)
		end
	end

	local height = MASK_HEIGHT * charge_level
	local offset = MASK_HEIGHT * (1 - charge_level) * 0.5

	for i = 1, #directions do
		local direction = directions[i]
		local charge = style[style_ids[direction.charge_id]]
		local mask = style[style_ids[direction.mask_id]]
		local visible = properties[direction.property_id]
		local x = direction.x * horizontal_distance
		local y = direction.y * vertical_distance

		charge.visible = visible
		charge.offset[1] = x
		charge.offset[2] = y
		mask.visible = visible
		mask.size[2] = height
		mask.uvs[1][2] = 1 - charge_level

		if direction.y ~= 0 then
			mask.pivot[2] = height * 0.5
			mask.offset[1] = -offset
			mask.offset[2] = y
		else
			mask.offset[1] = x
			mask.offset[2] = offset
		end
	end
end

return component
