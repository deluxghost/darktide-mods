local Exhaust = {}
local EFFECT = "content/fx/particles/environment/smoke_cooling_ground_directional_thin"
local SCALE = 0.7
local EMISSION = 2

Exhaust.create = function (world, unit, emitters, owned)
	local exhaust = owned or {}
	exhaust.world = world
	exhaust.particles = {}
	exhaust.group = assert(World.create_particle_group(world), "Failed to create exhaust particle group")
	local scale = Vector3(SCALE, SCALE, SCALE)
	for _, emitter in ipairs(emitters) do
		local offset = Vector3(unpack(emitter.offset))
		local rotation = Unit.world_rotation(unit, emitter.node)
		local position = Unit.world_position(unit, emitter.node) + Quaternion.rotate(rotation, offset)
		local local_rotation = Quaternion.inverse(rotation)
		local world_rotation = Quaternion.identity()
		if emitter.direction then
			local up = Vector3.normalize(Vector3(unpack(emitter.direction)))
			local reference = math.abs(up.x) > 0.95 and Vector3(0, 1, 0) or Vector3.right()
			local forward = Vector3.normalize(Vector3.cross(up, reference))
			local_rotation = Quaternion.look(forward, up)
			world_rotation = Quaternion.multiply(rotation, local_rotation)
		end
		local effect = assert(World.create_particles(world, EFFECT, position, world_rotation, scale, exhaust.group), "Failed to create exhaust particles")
		exhaust.particles[#exhaust.particles + 1] = effect
		World.set_particles_emit_rate_multiplier(world, effect, EMISSION)
		local pose = Matrix4x4.from_quaternion_position(local_rotation, offset)
		Matrix4x4.set_scale(pose, scale)
		World.link_particles(world, effect, unit, emitter.node, pose, "destroy")
	end
	return exhaust
end

Exhaust.destroy = function (exhaust)
	for i = #exhaust.particles, 1, -1 do
		World.destroy_particles(exhaust.world, exhaust.particles[i])
		exhaust.particles[i] = nil
	end
	if exhaust.group then
		World.destroy_particle_group(exhaust.world, exhaust.group)
		exhaust.group = nil
	end
end

return Exhaust
