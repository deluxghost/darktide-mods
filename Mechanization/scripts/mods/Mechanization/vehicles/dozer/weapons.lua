local mod = get_mod("Mechanization")
local Settings = mod.load_module("vehicles/dozer/settings")
local Arm = mod.load_module("vehicles/dozer/arm")
local Collision = mod.load_module("physics/collision")
local View = mod.load_module("camera")
local Attack = require("scripts/utilities/attack/attack")
local Breed = require("scripts/utilities/breed")
local Health = require("scripts/utilities/health")
local HitScan = require("scripts/utilities/attack/hit_scan")
local HitZone = require("scripts/utilities/attack/hit_zone")
local DamageProfileTemplates = require("scripts/settings/damage/damage_profile_templates")
local ArmorTypes = require("scripts/settings/damage/armor_settings").types
local Weapons = {}

local CLOSE_TIME = 0.20
local HOLD_TIME = 0.04
local OPEN_TIME = 0.16
local CYCLE_TIME = CLOSE_TIME + HOLD_TIME + OPEN_TIME
Weapons.attack_interval = CYCLE_TIME
local AIM_RANGE = 15
local JAW_RADIUS = 0.18
local MELEE_FILTER = "filter_player_character_melee_sweep"
local CLAMP_IMPACT_POWER = 55
local CLAMP_ARMOR = {
	[ArmorTypes.unarmored] = 1,
	[ArmorTypes.armored] = 0.85,
	[ArmorTypes.resistant] = 0.85,
	[ArmorTypes.player] = 0,
	[ArmorTypes.berserker] = 1,
	[ArmorTypes.super_armor] = 0.65,
	[ArmorTypes.disgustingly_resilient] = 0.8,
	[ArmorTypes.void_shield] = 0.5,
}

Weapons.configure = function (v)
	local profile = table.clone(DamageProfileTemplates.ogryn_hammer_heavy_smiter)
	local target = profile.targets[1]
	target.power_distribution = { attack = v.config.clamp_damage, impact = CLAMP_IMPACT_POWER }
	target.power_level_multiplier = nil
	target.armor_damage_modifier.attack = table.clone(CLAMP_ARMOR)
	v.weapon_profiles = { clamp = profile }
	v.next_clamp = 0
end

-- Latch validated press edges so a tap between simulation ticks survives its release.
Weapons.receive_input = function (v, occupant, input)
	if occupant == v.occupants[1] then
		local down = input.actions.clamp == true
		if down and not occupant.clamp_down then
			occupant.clamp_pending = true
		end
		occupant.clamp_down = down
	end
end

Weapons.ready_in = function (v, time)
	return math.max(0, (v.next_clamp or 0) - time)
end

Weapons.cancel = function (v)
	v.clamp_cycle = nil
	local driver = v.occupants and v.occupants[1]
	if driver then
		driver.clamp_pending = nil
	end
end

local function finite (value)
	return type(value) == "number" and value > -math.huge and value < math.huge
end

local function aim_target (v, control)
	if not control or not finite(control.yaw) or not finite(control.pitch) then
		return
	end
	local settings = v.type.camera
	local yaw = (control.yaw + math.pi) % (2 * math.pi) - math.pi
	local pitch = math.clamp(control.pitch, settings.min_pitch, settings.max_pitch)
	local target = View.target(v, yaw, pitch, AIM_RANGE)
	if not finite(target.x) or not finite(target.y) or not finite(target.z) then
		return
	end
	-- Pass the camera target unchanged; the rig resolves reachability.
	return target
end

local function store_segments (segments)
	local stored = {}
	for index, segment in ipairs(segments) do
		stored[index] = { root = Vector3Box(segment.root), tip = Vector3Box(segment.tip) }
	end
	return stored
end

local function sweep_sample (v, physics, from, to)
	if Vector3.length_squared(to - from) < 0.000001 then
		return
	end
	local direction, distance = Vector3.direction_length(to - from)
	local nearest, selected = distance, nil
	for _, hit in ipairs(HitScan.sphere_sweep(physics, from, direction, distance, "both", MELEE_FILTER, nil, JAW_RADIUS) or {}) do
		local actor = hit.actor or hit[4]
		local hit_distance = hit.distance or hit[2]
		local unit = Actor.unit(actor)
		if hit_distance <= nearest and unit ~= v.unit and not Collision.contains_unit(v, unit)
			and not Collision.contains_player(v, unit) and Health.can_actor_collide_with_attack_type(unit, actor, "melee")
		then
			local zone = HitZone.get_name(unit, actor)
			if Breed.is_minion(Breed.unit_breed_or_nil(unit)) then
				if HEALTH_ALIVE[unit] and zone and zone ~= "afro" and hit_distance < nearest then
					nearest = hit_distance
					selected = { unit = unit, zone = zone, actor = actor, position = hit.position or hit[1], direction = direction }
				end
			elseif zone ~= "afro" then
				-- Occluders win distance ties.
				nearest, selected = hit_distance, nil
			end
		end
	end
	return selected, nearest / distance
end

local function sweep_jaws (v, previous, current)
	local physics = World.physics_world(v.world)
	local first, fraction = nil, math.huge
	for index, jaw in ipairs(current) do
		local old_root, old_tip = previous[index].root:unbox(), previous[index].tip:unbox()
		local length = math.max(Vector3.length(old_tip - old_root), Vector3.length(jaw.tip - jaw.root))
		-- Overlap spheres along the full finger so contacts between the tips are covered.
		local steps = math.max(1, math.ceil(length / (1.5 * JAW_RADIUS)))
		for step = 0, steps do
			local along = step / steps
			local from = Vector3.lerp(old_root, old_tip, along)
			local to = Vector3.lerp(jaw.root, jaw.tip, along)
			local hit, travel = sweep_sample(v, physics, from, to)
			if hit and travel < fraction then
				first, fraction = hit, travel
			end
		end
	end
	return first
end

-- Run on the authority after posing the chassis. Clients only interpolate the rig.
Weapons.update = function (v, time)
	local dt = v.clamp_last_time and math.clamp(time - v.clamp_last_time, 0, 0.1) or 0
	v.clamp_last_time = time
	local arm = v.type.controller.arm(v)
	local driver = v.occupants[1]
	local pressed = driver and driver.clamp_pending
	if driver then
		driver.clamp_pending = nil
	end
	local control = v.input.actions.clamp
	if not control or not control.unit or not ALIVE[control.unit] or not driver or control.unit ~= driver.unit then
		driver = nil
	end
	local cycle = v.clamp_cycle
	if not arm or not driver or cycle and (cycle.arm ~= arm or cycle.driver ~= driver) then
		Weapons.cancel(v)
		cycle, pressed = nil, nil
	end
	if not arm then
		return
	end
	if pressed and driver then
		if cycle and time - cycle.started >= CLOSE_TIME then
			-- Buffer one press through recovery.
			cycle.queued = true
		elseif not cycle and time >= v.next_clamp then
			cycle = { started = time, driver = driver, arm = arm }
			v.clamp_cycle = cycle
			v.next_clamp = time + CYCLE_TIME
		end
	end

	local target = aim_target(v, driver and control)
	if not cycle then
		Arm.advance(arm, dt, target, 0)
		Arm.pose(arm)
		return
	end
	local elapsed = time - cycle.started
	local closure = math.clamp(elapsed / CLOSE_TIME, 0, 1)
	local closing = not cycle.closed
	if not closing then
		closure = math.clamp(1 - (elapsed - CLOSE_TIME - HOLD_TIME) / OPEN_TIME, 0, 1)
	end
	Arm.advance(arm, dt, target, closure)
	Arm.pose(arm)
	if closing then
		if not cycle.hit then
			local segments = Arm.jaw_segments(arm)
			local hit = cycle.previous and sweep_jaws(v, cycle.previous, segments)
			if hit then
				cycle.hit = true
				if v.arm_audio and v.arm_audio.wwise and Settings.arm_audio and Settings.arm_audio.impact_event then
					WwiseWorld.trigger_resource_event(v.arm_audio.wwise, Settings.arm_audio.impact_event, hit.position)
				end
				Attack.execute(
					hit.unit, v.weapon_profiles.clamp, "target_index", 1, "target_number", 1,
					"power_level", 500, "charge_level", 1, "attack_type", "melee", "damage_type", "blunt_heavy",
					"attacking_unit", driver.unit, "attack_direction", hit.direction, "hit_actor", hit.actor,
					"hit_zone_name", hit.zone, "hit_world_position", hit.position
				)
			elseif elapsed < CLOSE_TIME then
				cycle.previous = store_segments(segments)
			end
		end
		if elapsed >= CLOSE_TIME then
			cycle.closed, cycle.previous = true, nil
			if elapsed > CLOSE_TIME + HOLD_TIME then
				-- If a frame skips the hold, finish the closing sweep before posing the opening.
				Arm.advance(arm, 0, target, math.clamp(1 - (elapsed - CLOSE_TIME - HOLD_TIME) / OPEN_TIME, 0, 1))
				Arm.pose(arm)
			end
		end
	end
	if elapsed >= CYCLE_TIME then
		local queued = cycle.queued
		Weapons.cancel(v)
		if queued then
			v.clamp_cycle = { started = time, driver = driver, arm = arm, previous = store_segments(Arm.jaw_segments(arm)) }
			v.next_clamp = time + CYCLE_TIME
		end
	end
end

return Weapons
