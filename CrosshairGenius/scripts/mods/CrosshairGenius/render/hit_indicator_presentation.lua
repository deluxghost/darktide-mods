local AttackSettings = require("scripts/settings/damage/attack_settings")

local HitIndicatorPresentation = {}
local attack_results = AttackSettings.attack_results
local damage_efficiencies = AttackSettings.damage_efficiencies
local EMPTY_TAGS = {}

HitIndicatorPresentation.events = {
	{
		id = "normal",
		localization_key = "crosshair_genius_hit_type_normal",
	},
	{
		id = "reduced",
		localization_key = "crosshair_genius_hit_type_reduced",
	},
	{
		id = "blocked",
		localization_key = "crosshair_genius_hit_type_blocked",
	},
	{
		id = "weakspot",
		localization_key = "crosshair_genius_hit_type_weakspot",
	},
	{
		id = "critical",
		localization_key = "crosshair_genius_hit_type_critical",
	},
	{
		id = "backstab",
		localization_key = "crosshair_genius_hit_type_backstab",
	},
	{
		id = "kill",
		localization_key = "crosshair_genius_hit_type_kill",
	},
}

HitIndicatorPresentation.create_tags_table = function ()
	local tags = {
		normal = false,
		reduced = false,
		blocked = false,
		weakspot = false,
		critical = false,
		backstab = false,
		kill = false,
	}

	tags.normal = nil
	tags.reduced = nil
	tags.blocked = nil
	tags.weakspot = nil
	tags.critical = nil
	tags.backstab = nil
	tags.kill = nil

	return tags
end

HitIndicatorPresentation.fill_active_tags = function (hit, tags)
	tags.normal = nil
	tags.reduced = nil
	tags.blocked = nil
	tags.weakspot = nil
	tags.critical = nil
	tags.backstab = nil
	tags.kill = nil

	if not hit or not hit.progress or hit.progress <= 0 then
		return false
	end

	local attack_result = hit.attack_result
	local did_damage = hit.did_damage
	local damage_efficiency = hit.damage_efficiency
	local is_blocked = attack_result == attack_results.blocked or attack_result == attack_results.shield_blocked
		or not did_damage or damage_efficiency == damage_efficiencies.negated

	if is_blocked then
		tags.blocked = true
	else
		local is_kill = attack_result == attack_results.died
		local is_critical = hit.critical == true
		local is_reduced = damage_efficiency == damage_efficiencies.reduced

		if is_kill then
			tags.kill = true
		end
		if is_critical then
			tags.critical = true
		end
		if is_reduced then
			tags.reduced = true
		end
		if not is_kill and not is_critical and not is_reduced then
			tags.normal = true
		end
	end

	if hit.weakspot == true then
		tags.weakspot = true
	end
	if hit.backstab == true then
		tags.backstab = true
	end

	return true
end

HitIndicatorPresentation.active_tags = function (hit)
	if not hit or not hit.progress or hit.progress <= 0 then
		return EMPTY_TAGS
	end

	local tags = {}

	HitIndicatorPresentation.fill_active_tags(hit, tags)

	return tags
end

HitIndicatorPresentation.has_any_tag = function (tags)
	return type(tags) == "table" and next(tags) ~= nil
end

HitIndicatorPresentation.should_show = function (properties, active_tags)
	if not HitIndicatorPresentation.has_any_tag(active_tags) then
		return false
	end

	local mode = properties and properties.hit_display_mode or "any"

	if mode == "any" then
		return true
	end

	local match_types = properties and properties.hit_match_types
	local matched = false

	if type(match_types) == "table" then
		for i = 1, #match_types do
			if active_tags[match_types[i]] then
				matched = true

				break
			end
		end
	end

	if mode == "show_matching" then
		return matched
	elseif mode == "hide_matching" then
		return not matched
	end

	return true
end

local function list_contains(list, id)
	if type(list) ~= "table" then
		return false
	end

	for i = 1, #list do
		if list[i] == id then
			return true
		end
	end

	return false
end

HitIndicatorPresentation.preview_context = function (state)
	local results = state and state.hit_results
	local parts = state and state.hit_parts
	local is_blocked = list_contains(results, "blocked")
	local is_kill = list_contains(results, "kill")
	local is_critical = list_contains(results, "critical")
	local is_reduced = list_contains(results, "reduced")

	return {
		progress = 1,
		draw = true,
		weakspot = list_contains(parts, "weakspot"),
		backstab = list_contains(parts, "backstab"),
		attack_result = is_blocked and attack_results.blocked or (is_kill and attack_results.died or attack_results.damaged),
		did_damage = not is_blocked,
		damage_efficiency = is_reduced and damage_efficiencies.reduced or damage_efficiencies.full,
		critical = is_critical,
	}
end

return HitIndicatorPresentation
