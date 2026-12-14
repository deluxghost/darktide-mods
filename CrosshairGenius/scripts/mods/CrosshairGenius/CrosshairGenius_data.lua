local mod = get_mod("CrosshairGenius")

return {
	name = mod:localize("mod_name"),
	description = mod:localize("mod_description"),
	is_togglable = true,
	options = {
		widgets = {
			{
				setting_id = "open_workbench",
				type = "button",
				button_text = "open",
				function_name = "open_start_view",
			},
			{
				setting_id = "open_workbench_keybind",
				type = "keybind",
				default_value = {},
				keybind_trigger = "pressed",
				keybind_type = "function_call",
				function_name = "keybind_open_start_view",
			},
		},
	},
}
