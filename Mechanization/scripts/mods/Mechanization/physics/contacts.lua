local mod = get_mod("Mechanization")
local Minions = mod.load_module("physics/minions")
local Armor = require("scripts/utilities/attack/armor")
local AttackingUnitResolver = require("scripts/utilities/attack/attacking_unit_resolver")
local BuffSettings = require("scripts/settings/buff/buff_settings")
local Stagger = require("scripts/utilities/attack/stagger")
local StaggerCalculation = require("scripts/utilities/attack/stagger_calculation")
local Damage = require("scripts/utilities/attack/damage")
local DamageProfileTemplates = require("scripts/settings/damage/damage_profile_templates")
local PowerLevelSettings = require("scripts/settings/damage/power_level_settings")
local ArmorSettings = require("scripts/settings/damage/armor_settings")
local DamageProfile = require("scripts/utilities/attack/damage_profile")
local HitReaction = require("scripts/utilities/attack/hit_reaction")
local MinionState = require("scripts/utilities/minion_state")
local Breed = require("scripts/utilities/breed")
local Contacts = {}
local RAM_TARGET = {}
local RAM_PROFILE = {
	name = "mechanization_ram",
	stagger_category = "explosion",
	power_distribution = { impact = PowerLevelSettings.max_power_level / PowerLevelSettings.stagger_strength_output[ArmorSettings.types.unarmored].max },
	targets = { default_target = RAM_TARGET },
}
local RAM_LERP = DamageProfile.lerp_values(RAM_PROFILE, nil)

local PUSH_CLEARANCE = 0.001
local PUSH_SCALE = { light = 0.55, medium = 0.75, heavy = 0.9, explosion = 1, shield_heavy_block = 0.75, shield_explosion = 1 }
local RESISTED_PUSH_SCALE = 0.25
local MASS_DAMPING = 0.8
local SPEED_POWER_BONUS = 0.5
local MUTANT_BREEDS = {
	cultist_mutant = true,
	cultist_mutant_mutator = true,
}
-- Mutants have boss-grade stagger_resistance (2000) in stock Darktide; evaluate them with Ogryn-class stagger resistance instead.
local MUTANT_STAGGER_OVERRIDE = {
	stagger_resistance = 1,
	stagger_reduction = 5,
	stagger_thresholds = {
		light = 20,
		medium = 60,
		heavy = 120,
		explosion = 180,
	},
}
local NO_BUFFS = {}

local function driver_unit (vehicle)
	for _, occupant in pairs(vehicle.occupants) do
		if occupant.seat.movement then
			return occupant.unit
		end
	end
end

Contacts.begin = function (vehicle, time, dt)
	vehicle.contact_hits = nil
	vehicle.contact_time, vehicle.contact_dt = time, dt
	vehicle.contact_driver = driver_unit(vehicle)
	for unit, ready_at in pairs(vehicle.contact_ticks or NO_BUFFS) do
		if not HEALTH_ALIVE[unit] or time >= ready_at then
			vehicle.contact_ticks[unit] = nil
		end
	end
	for unit, entry in pairs(vehicle.contact_pushes or NO_BUFFS) do
		if not HEALTH_ALIVE[unit] or time > entry.touched_at + vehicle.type.contacts.tick_interval then
			vehicle.contact_pushes[unit] = nil
		else
			entry.time_used = 0
		end
	end
end

Contacts.record = function (vehicle, hit, dt)
	if not vehicle.contact_driver or not dt or dt <= 0 or hit.approach <= 0.000000001 then
		return
	end
	local speed = hit.approach / dt
	hit.carry_speed = speed
	-- Contact always has the configured baseline; actual impact speed only adds to it.
	local strength = 1 + SPEED_POWER_BONUS * math.clamp(speed / vehicle.type.settings.forward_speed, 0, 1)
	local contacts = vehicle.contact_hits or {}
	local previous = contacts[hit.unit]
	if not previous or strength > previous.strength then
		contacts[hit.unit] = { breed = hit.breed, strength = strength, direction = Vector3Box(-hit.normal) }
	end
	vehicle.contact_hits = contacts
end

local function push_gate (unit)
	local blackboard = BLACKBOARDS[unit]
	local component = blackboard and blackboard.stagger
	if not HEALTH_ALIVE[unit] or not component or component.controlled_stagger or not Stagger.can_stagger(unit) then
		return
	end
	local buff = ScriptUnit.has_extension(unit, "buff_system")
	if buff and buff:has_keyword(BuffSettings.keywords.no_stagger) then
		return
	end
	return component, buff
end

local function impact_power (vehicle, carry_speed)
	local base = vehicle.type.contacts.stagger_power
	local forward_speed = vehicle.type.settings.forward_speed
	if not carry_speed or carry_speed <= 0 or not forward_speed or forward_speed <= 0 then
		return base
	end
	return base * (1 + SPEED_POWER_BONUS * math.clamp(carry_speed / forward_speed, 0, 1))
end

local MUTANT_STAGGER_OVERRIDES = {}
local function stagger_breed (breed)
	if not breed or not MUTANT_BREEDS[breed.name] then
		return breed
	end
	local proxy = MUTANT_STAGGER_OVERRIDES[breed]
	if not proxy then
		proxy = setmetatable({
			stagger_resistance = MUTANT_STAGGER_OVERRIDE.stagger_resistance,
			stagger_reduction = MUTANT_STAGGER_OVERRIDE.stagger_reduction,
			stagger_thresholds = MUTANT_STAGGER_OVERRIDE.stagger_thresholds,
		}, { __index = breed })
		MUTANT_STAGGER_OVERRIDES[breed] = proxy
	end
	return proxy
end

local function target_hit_mass (unit, breed)
	local health = ScriptUnit.has_extension(unit, "health_system")
	local mass = health and health.hit_mass and health:hit_mass()
	if not mass then
		mass = breed and breed.hit_mass
		if type(mass) == "table" then
			mass = mass[#mass]
		end
	end
	return mass or 1
end

local function preview (vehicle, unit, breed, component, buff, carry_speed)
	local time = vehicle.contact_time
	vehicle.contact_pushes = vehicle.contact_pushes or {}
	local entry = vehicle.contact_pushes[unit]
	if not entry then
		entry = { time_used = 0 }
		vehicle.contact_pushes[unit] = entry
	end
	entry.touched_at = time
	local power = impact_power(vehicle, carry_speed)
	if entry.preview_at ~= time or (entry.preview_power or 0) < power then
		local _, action = ScriptUnit.extension(unit, "behavior_system"):running_action()
		local reduction = action and (action.stagger_type_reduction and action.stagger_type_reduction[RAM_PROFILE.stagger_category] or action.stagger_reduction)
		local attacker = vehicle.unit
		local owner = AttackingUnitResolver.resolve(attacker)
		local attacker_buff = ScriptUnit.has_extension(attacker, "buff_system") or owner and ScriptUnit.has_extension(owner, "buff_system")
		local mutator = Managers.state.mutator:mutator("mutator_higher_stagger_thresholds")
		local eval_breed = stagger_breed(breed)
		-- Use native impact and target state, without either source of stagger buildup.
		local kind, _, _, strength = StaggerCalculation.calculate(RAM_PROFILE, RAM_TARGET, RAM_LERP,
			power, nil, eval_breed, false, false, false, false, nil, reduction, 0,
			"melee", Armor.armor_type(unit, breed), component.stagger_strength_multiplier, 0,
			buff and buff:stat_buffs() or NO_BUFFS, attacker_buff and attacker_buff:stat_buffs() or NO_BUFFS,
			false, MinionState.is_burning(unit), mutator and mutator:stagger_overrides(), attacker, unit)
		entry.kind, entry.strength = kind, strength
		entry.preview_at = time
		entry.preview_power = power
	end
	return entry
end

Contacts.push_speed = function (vehicle, hit)
	if not vehicle.contact_driver or not vehicle.contact_dt or hit.approach <= 0.000000001 then
		return 0
	end
	local unit = hit.unit
	local component, buff = push_gate(unit)
	if not component then
		return 0
	end
	local entry = preview(vehicle, unit, hit.breed, component, buff, hit.carry_speed)
	local kind = entry.kind
	local shield = ScriptUnit.has_extension(unit, "shield_system")
	if shield then
		local template = shield:template()
		if shield:is_blocking() then
			local minimum = template.attack_type_min_stagger_strength and template.attack_type_min_stagger_strength.melee or 0
			if math.max(minimum, entry.strength or 0) < template.open_up_threshold then
				kind = nil -- Never borrow the native shield's accumulated opening strength; fall back to minimal resisted push.
			else
				kind = template.charge_and_explosion_stagger_type or "shield_heavy_block"
			end
		elseif template.always_override_stagger_type and shield:current_health() > 0 then
			kind = template.always_override_stagger_type
		end
	end
	local scale = kind and PUSH_SCALE[kind] or RESISTED_PUSH_SCALE
	-- Continuous speed retention derived purely from native single-hit stagger tier,
	-- native target hit_mass, and the vehicle's stagger_power (with positive speed bonus).
	local power = entry.preview_power or vehicle.type.contacts.stagger_power
	local mass = target_hit_mass(unit, hit.breed)
	local mass_retention = 1 / (1 + (mass * mass) / (MASS_DAMPING * power))
	return vehicle.type.settings.forward_speed * scale * mass_retention
end

Contacts.push = function (vehicle, hit, required_distance, dt, vehicles)
	if not dt or dt <= 0 or required_distance <= 0 then
		return Vector3.zero()
	end
	local speed = Contacts.push_speed(vehicle, hit)
	if speed <= 0 then
		return Vector3.zero()
	end
	local unit = hit.unit
	local entry = vehicle.contact_pushes[unit]
	local duration = math.min(dt, vehicle.contact_dt - entry.time_used)
	local distance = math.min(required_distance + PUSH_CLEARANCE, speed * duration)
	if distance <= 0 then
		return Vector3.zero()
	end
	local push_dir = Vector3.flat(-hit.normal)
	local push_len = Vector3.length(push_dir)
	push_dir = push_len > 0.0001 and (push_dir / push_len) or -hit.normal
	local movement = Minions.push(unit, push_dir * distance, duration, vehicles, vehicle, hit) or Vector3.zero()
	local moved = Vector3.length(movement)
	-- Consume actual work at this witness's rate; a later faster hit cannot reprice it.
	entry.time_used = math.min(vehicle.contact_dt, entry.time_used + moved / speed)
	return movement
end

Contacts.update = function (vehicle, time)
	local settings = vehicle.type.contacts
	local contacts = vehicle.contact_hits
	vehicle.contact_hits = nil
	if not settings or not contacts then
		return
	end
	vehicle.contact_ticks = vehicle.contact_ticks or {}
	local driver = vehicle.contact_driver
	if not driver then
		return
	end
	for unit, contact in pairs(contacts) do
		if HEALTH_ALIVE[unit] and not vehicle.contact_ticks[unit] then
			local strength, direction = contact.strength, contact.direction:unbox()
			if strength > 0 then
				local component, buff = push_gate(unit)
				if component then
					preview(vehicle, unit, contact.breed, component, buff)
				end
				vehicle.contact_ticks[unit] = time + settings.tick_interval
				local position = Unit.world_position(unit, 1)
				local health = ScriptUnit.extension(unit, "health_system")
				local amount = settings.damage * strength
				local result = health:current_health() <= amount and "died" or "damaged"
				local damage = Damage.deal_damage(
					unit, contact.breed, driver, driver, result, "melee", DamageProfileTemplates.default,
					amount, 0, 0, nil, direction, "torso", nil, false, "physical", position, nil, false, 0, 0, 0
				)
				result = health:health_depleted() and "died" or "damaged"
				Managers.state.attack_report:add_attack_result(
					DamageProfileTemplates.default, unit, driver, direction, position, false, damage, result, "melee", "full", false
				)
				if HEALTH_ALIVE[unit] and not health:health_depleted() and Breed.is_minion(contact.breed) then
					-- Apply native stagger (with its own accumulation, immune_time, and escalation rules).
					HitReaction.apply(RAM_PROFILE, RAM_LERP, nil, stagger_breed(contact.breed), nil, result, unit, vehicle.unit,
						direction, position, RAM_TARGET, settings.stagger_power * strength, nil, false, false, false, false,
						nil, "melee", nil, false, "physical")
				end
			end
		end
	end
end

return Contacts
