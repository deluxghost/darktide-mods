local Attachments = {}

Attachments.spawn = function (world, parent, specs, children)
	for _, spec in ipairs(specs) do
		assert(Unit.has_node(parent, spec.node), "Missing Dozer attachment node: " .. spec.node)
		local node = Unit.node(parent, spec.node)
		local pose = Matrix4x4.identity()
		Matrix4x4.set_scale(pose, Vector3(unpack(spec.scale)))
		local full_pose = Matrix4x4.multiply(pose, Unit.world_pose(parent, node))
		local path = spec.spawnPath or spec.sourcePath
		local unit
		if spec.spawnPath then
			unit = World.spawn_unit_ex(world, path, nil, full_pose, nil, false)
		else
			unit = World.spawn_unit_ex(world, path, nil, full_pose)
		end
		assert(unit, "Failed to spawn Dozer attachment: " .. path)
		local child = { unit = unit, sourcePath = spec.sourcePath, node = spec.node }
		children[#children + 1] = child
		for index = Unit.num_actors(unit), 1, -1 do
			if Unit.actor(unit, index) then
				Unit.destroy_actor(unit, index)
			end
			assert(not Unit.actor(unit, index), "Dozer attachment actor remains instantiated")
		end
		World.link_unit(world, unit, 1, parent, node)
		child.linked = true
		Unit.set_local_scale(unit, 1, Vector3(unpack(spec.scale)))
	end
end

Attachments.mount_skull = function (world, child, arm_unit, shoulder_node)
	local skull = child.unit
	local inverse = Quaternion.inverse(Unit.world_rotation(arm_unit, shoulder_node))
	local offset = Unit.world_position(skull, 1) - Unit.world_position(arm_unit, shoulder_node)
	local position = Quaternion.rotate(inverse, offset)
	local rotation = Quaternion.multiply(inverse, Unit.world_rotation(skull, 1))
	local scale = Unit.local_scale(skull, 1)
	World.unlink_unit(world, skull)
	child.linked = false
	World.link_unit(world, skull, 1, arm_unit, shoulder_node)
	child.linked = true
	Unit.set_local_position(skull, 1, position)
	Unit.set_local_rotation(skull, 1, rotation)
	Unit.set_local_scale(skull, 1, scale)
end

Attachments.destroy = function (world, children)
	for index = #children, 1, -1 do
		local child = children[index]
		if Unit.alive(child.unit) then
			if child.linked then
				World.unlink_unit(world, child.unit)
				child.linked = false
			end
			World.destroy_unit(world, child.unit)
			assert(not Unit.alive(child.unit), "Dozer attachment remains alive")
		end
		children[index] = nil
	end
end

return Attachments
