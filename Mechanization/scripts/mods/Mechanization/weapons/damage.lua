local Damage = {}

Damage.profile = function (template, power, armor)
	local profile = table.clone(template)
	if profile.power_distribution then
		profile.power_distribution.attack = power
	else
		local default_target = profile.targets and profile.targets.default_target
		local impact = default_target and default_target.power_distribution and default_target.power_distribution.impact or 1
		profile.power_distribution = { attack = power, impact = impact }
	end
	if profile.armor_damage_modifier_ranged then
		for _, range in pairs(profile.armor_damage_modifier_ranged) do
			range.attack = table.clone(armor)
		end
	end
	-- Target overrides otherwise retain the source template's original armor multipliers and attack power.
	if profile.targets then
		for _, target in pairs(profile.targets) do
			target.armor_damage_modifier_ranged = nil
			if target.power_distribution then
				target.power_distribution.attack = power
			end
		end
	end
	return profile
end

return Damage
