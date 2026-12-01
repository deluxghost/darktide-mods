local mod = get_mod("Mechanization")
local Lighting = {}

local BEAM_UNIT = "core/units/light"
local LENS_MATERIAL = "content/environment/artsets/imperial/materials/emissives/basic_il_white_01"

-- Record ownership before configuration so rollback can destroy the beam.
local function create_beam (world, parent, profile, owned)
	assert(not owned.unit, "Vehicle headlight already owns a unit")
	if not Application.can_get_resource("unit", BEAM_UNIT) then
		mod:warning("Vehicle headlight unavailable: %s is not loaded", BEAM_UNIT)
		return false
	end

	local parent_node = profile.parent_node or 1
	local unit = assert(World.spawn_unit_ex(world, BEAM_UNIT, nil, Unit.world_pose(parent, parent_node), nil, false), "Failed to spawn vehicle headlight")
	owned.unit = unit
	for i = 1, Unit.num_meshes(unit) do
		Unit.set_mesh_visibility(unit, i, false, VisibilityContexts.DEFAULT_CONTEXT)
		Unit.set_mesh_visibility(unit, i, false, VisibilityContexts.SHADOW_CASTER_CONTEXT)
	end

	local light = assert(Unit.num_lights(unit) == 1 and Unit.light(unit, 1), "Unexpected stock headlight shape")
	Light.set_type(light, "spot")
	Light.set_color_filter(light, Vector3(unpack(profile.color)))
	if profile.temperature then
		Light.set_correlated_color_temperature(light, profile.temperature)
	end
	Light.set_intensity(light, profile.intensity)
	Light.set_falloff_end(light, profile.range)
	Light.set_spot_angle_start(light, profile.inner_angle)
	Light.set_spot_angle_end(light, profile.outer_angle)
	Light.set_casts_shadows(light, false)
	Light.set_dynamic(light, true)
	Light.set_force_static(light, false)
	Light.set_volumetric_intensity(light, profile.volumetric_intensity or 1)

	World.link_unit(world, unit, 1, parent, parent_node)
	owned.linked = true
	Unit.set_local_position(unit, 1, Vector3(unpack(profile.offset)))
	Unit.set_local_rotation(unit, 1, profile.rotation or Quaternion.identity())
	Light.set_enabled(light, true)
	return true
end

local function destroy_beam (world, owned)
	local unit = owned.unit
	if unit and Unit.alive(unit) then
		if owned.linked then
			World.unlink_unit(world, unit)
			owned.linked = nil
		end
		World.destroy_unit(world, unit)
		assert(not Unit.alive(unit), "Vehicle headlight remains alive")
	end
	owned.linked = nil
	owned.unit = nil
end

-- The caller must isolate the lens faces in their own slot.
local function configure_lens (unit, profile)
	if not Application.can_get_resource("material", LENS_MATERIAL) then
		mod:warning("Vehicle lens unavailable: %s is not loaded", LENS_MATERIAL)
		return false
	end

	local slot = profile.slot
	Unit.set_material(unit, slot, LENS_MATERIAL)
	Unit.set_vector3_for_material(unit, slot, "emissive_color", Vector3(unpack(profile.color)))
	if profile.emissive_multiplier ~= nil then
		Unit.set_scalar_for_material(unit, slot, "emissive_multiplier", profile.emissive_multiplier)
	end
	Unit.set_scalar_for_material(unit, slot, "emissive_intensity_lumen", profile.intensity)
	return true
end

-- Main lamp profile based on the stock tank.
Lighting.wide_main = {
	color = { 1, 0.84, 0.66 }, intensity = 450, range = 22,
	inner_angle = math.rad(20), outer_angle = math.rad(45),
}

Lighting.create_groups = function (world, parent, groups, owned)
	local ok, failure = pcall(function ()
		for _, group in ipairs(groups) do
			for _, offset in ipairs(group.offsets) do
				local beam = {}
				owned[#owned + 1] = beam
				local profile = setmetatable({ offset = offset }, { __index = group.profile })
				if not create_beam(world, parent, profile, beam) then
					return
				end
			end
		end
		World.update_unit_and_children(world, parent)
	end)
	if not ok then
		Lighting.destroy_groups(world, owned)
		mod:warning("Vehicle headlights unavailable: %s", tostring(failure))
	end
end

Lighting.destroy_groups = function (world, owned)
	for i = #owned, 1, -1 do
		destroy_beam(world, owned[i])
		owned[i] = nil
	end
end

Lighting.try_configure_lens = function (unit, profile)
	local ok, result = pcall(configure_lens, unit, profile)
	if not ok then
		mod:warning("Vehicle lens unavailable: %s", tostring(result))
		return false
	end
	return result
end

return Lighting
