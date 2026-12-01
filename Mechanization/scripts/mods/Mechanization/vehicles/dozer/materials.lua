local mod = get_mod("Mechanization")
local Recipe = mod.load_module("vehicles/dozer/material_recipe")
local Materials = {}

-- Apply only after native preparation publishes the private materials.
-- Slot aliases address the original 32-bit IDs without changing shared resources.
Materials.apply = function (unit, source_path)
	local entries = assert(Recipe[source_path], "Unknown Dozer material source: " .. tostring(source_path))
	for _, entry in ipairs(entries) do
		local current = Unit.get_material_resource_id(unit, entry.slot_alias)
		assert(current == entry.original or current == entry.private_id,
			"Unexpected Dozer material for slot " .. entry.slot_alias .. ": " .. tostring(current))
		if current ~= entry.private_id then
			Unit.set_material_from_id(unit, entry.slot_alias, entry.private_id)
			assert(Unit.get_material_resource_id(unit, entry.slot_alias) == entry.private_id,
				"Private Dozer material binding failed for slot " .. entry.slot_alias)
		end
	end
end

return Materials
