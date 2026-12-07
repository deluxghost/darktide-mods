-- Isolated RNG streams keyed by (level_seed, module, method[, mutator_name]).
return {
	-- world & pre-placed elements
	["scripts/managers/pacing/roamer_pacing/roamer_pacing"] = {
		"_generate_roamers",
	},
	["scripts/managers/mutator/mutators/mutator_spawner"] = {
		"on_spawn_points_generated",
	},
	["scripts/managers/mutator/mutators/mutator_toxic_gas_volumes"] = {
		"_setup_static_clouds",
		"_update_alternating_clouds",
	},

	-- monster & boss pacing
	["scripts/managers/pacing/monster_pacing/monster_pacing"] = {
		"_generate_spawns",
		"fill_spawns_by_travel_distance",
		"fill_boss_patrols_by_travel_distance",
		"_spawn_boss_patrol",
		"_setup_timer_based_monster_pacing",
		"_fill_spawns_by_timer",
	},

	-- director macro tension & ramp pacing
	["scripts/managers/pacing/pacing_manager"] = {
		"_set_switch_state_condition",
		"_update_ramp_up_frequency",
	},

	-- horde pacing
	["scripts/managers/pacing/horde_pacing/horde_pacing"] = {
		"on_gameplay_post_init",
		"_setup_next_horde",
		"_spawn_horde_wave",
		"add_trickle_horde",
		"_update_trickle_horde_pacing",
		"_spawn_trickle_horde_wave",
		"_init_coordinated_horde_strikes",
		"_evaluate_coordinated_horde_strike",
		"_start_coordinated_horde_strike",
		"_update_coordinated_horde_strike",
	},

	-- specials pacing
	["scripts/managers/pacing/specials_pacing/specials_pacing"] = {
		"_setup",
		"_setup_specials_slot",
		"_spawn_special",
		"_get_timer_reduction_multiplier",
		"_check_disabler_override",
		"_check_monster_override",
		"_start_monster_cooldown",
		"_check_and_activate_coordinated_strike",
		"force_coordinated_strike",
		"_update_rush_prevention",
		"_update_loner_prevention",
		"_update_speed_running_prevention",
	},

	-- terror events
	["scripts/managers/terror_event/terror_event_manager"] = {
		"start_random_event",
		"_start_event",
		"_update_event",
		"start_terror_trickle",
		"_update_terror_trickle",
	},
}
