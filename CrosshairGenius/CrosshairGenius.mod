return {
	run = function()
		fassert(rawget(_G, "new_mod"), "`CrosshairGenius` encountered an error loading the Darktide Mod Framework.")

		new_mod("CrosshairGenius", {
			mod_script       = "CrosshairGenius/scripts/mods/CrosshairGenius/CrosshairGenius",
			mod_data         = "CrosshairGenius/scripts/mods/CrosshairGenius/CrosshairGenius_data",
			mod_localization = "CrosshairGenius/scripts/mods/CrosshairGenius/CrosshairGenius_localization",
		})
	end,
	packages = {},
}
