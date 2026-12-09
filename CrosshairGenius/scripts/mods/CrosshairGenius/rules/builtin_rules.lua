local mod = get_mod("CrosshairGenius")
local HudElementCrosshairSettings = require("scripts/ui/hud/elements/crosshair/hud_element_crosshair_settings")

local categories = mod.component_categories
local hit_colors = HudElementCrosshairSettings.hit_indicator_colors
local INTERNAL_SOURCE = "CrosshairGenius"

local function clone_color(color)
	return {
		color[1],
		color[2],
		color[3],
		color[4],
	}
end

local VANILLA_TYPES = {
	"dot",
	"cross",
	"assault",
	"flamer",
	"shotgun",
	"shotgun_wide",
	"ironsight",
	"spray_n_pray",
	"projectile_drop",
	"bfg",
	"charge_up",
	"charge_up_ads",
	"none",
}

-- Highest priority first. RuleEvaluator applies this list bottom-to-top.
local builtin_rules = {
	{
		id = "builtin_hit_blocked",
		builtin = true,
		enabled = true,
		conditions = {
			{
				type = "hit",
				values = { "blocked" },
			},
		},
		actions = {
			{
				type = "set_color",
				category = categories.hit_indicator,
				color = clone_color(hit_colors.blocked),
			},
		},
	},
	{
		id = "builtin_hit_kill",
		builtin = true,
		enabled = true,
		conditions = {
			{
				type = "hit",
				values = { "kill" },
			},
		},
		actions = {
			{
				type = "set_color",
				category = categories.hit_indicator,
				color = clone_color(hit_colors.death),
			},
		},
	},
	{
		id = "builtin_hit_critical",
		builtin = true,
		enabled = true,
		conditions = {
			{
				type = "hit",
				values = { "critical" },
			},
		},
		actions = {
			{
				type = "set_color",
				category = categories.hit_indicator,
				color = clone_color(hit_colors.damage_crit),
			},
		},
	},
	{
		id = "builtin_hit_reduced",
		builtin = true,
		enabled = true,
		conditions = {
			{
				type = "hit",
				values = { "reduced" },
			},
		},
		actions = {
			{
				type = "set_color",
				category = categories.hit_indicator,
				color = clone_color(hit_colors.damage_reduced),
			},
		},
	},
	{
		id = "builtin_hit_normal",
		builtin = true,
		enabled = true,
		conditions = {
			{
				type = "hit",
				values = { "normal" },
			},
		},
		actions = {
			{
				type = "set_color",
				category = categories.hit_indicator,
				color = clone_color(hit_colors.damage_normal),
			},
		},
	},
}

for i = 1, #VANILLA_TYPES do
	local crosshair_id = VANILLA_TYPES[i]

	builtin_rules[#builtin_rules + 1] = {
		id = "builtin_map_" .. crosshair_id,
		builtin = true,
		enabled = true,
		conditions = {
			{
				type = "vanilla_crosshair",
				values = { crosshair_id },
			},
		},
		actions = {
			{
				type = "set_crosshair",
				crosshair = {
					source = INTERNAL_SOURCE,
					id = crosshair_id,
				},
			},
		},
	}
end

return builtin_rules
