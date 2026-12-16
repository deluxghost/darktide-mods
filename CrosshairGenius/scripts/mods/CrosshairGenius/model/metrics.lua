local mod = get_mod("CrosshairGenius")

local Metrics = {}

local NONE = "none"

local DEFINITIONS = {
	{ id = "charge", key = "crosshair_genius_cond_charge" },
	{ id = "peril", key = "crosshair_genius_cond_peril" },
	{ id = "overheat", key = "crosshair_genius_cond_overheat" },
	{ id = "special_charges", key = "crosshair_genius_cond_special_charges" },
	{ id = "ammo_clip", key = "crosshair_genius_cond_ammo_clip" },
	{ id = "ammo_total", key = "crosshair_genius_cond_ammo_total" },
}

local DEFINITIONS_BY_ID = {}

for i = 1, #DEFINITIONS do
	DEFINITIONS_BY_ID[DEFINITIONS[i].id] = DEFINITIONS[i]
end

Metrics.NONE = NONE

Metrics.list = function ()
	return DEFINITIONS
end

Metrics.is_metric = function (metric_id)
	return type(metric_id) == "string" and DEFINITIONS_BY_ID[metric_id] ~= nil
end

Metrics.is_valid = function (metric_id, allow_none)
	if allow_none and metric_id == NONE then
		return true
	end

	return Metrics.is_metric(metric_id)
end

local function build_options(none_key)
	local options = {}

	if none_key then
		options[#options + 1] = {
			id = NONE,
			display_name = mod:localize(none_key),
		}
	end

	for i = 1, #DEFINITIONS do
		local entry = DEFINITIONS[i]

		options[#options + 1] = {
			id = entry.id,
			display_name = mod:localize(entry.key),
		}
	end

	return options
end

Metrics.metric_options = function ()
	return build_options(nil)
end

Metrics.binding_options = function ()
	return build_options("crosshair_genius_metric_unbound")
end

Metrics.override_source_options = function ()
	return build_options("crosshair_genius_metric_override_none")
end

Metrics.display_name = function (metric_id, none_key)
	if metric_id == NONE then
		return mod:localize(none_key or "crosshair_genius_metric_unbound")
	end

	local entry = DEFINITIONS_BY_ID[metric_id]

	return entry and mod:localize(entry.key) or tostring(metric_id or "")
end

return Metrics
