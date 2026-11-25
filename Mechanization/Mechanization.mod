return {
	run = function ()
		fassert(rawget(_G, "new_mod"), "`Mechanization` encountered an error loading the Darktide Mod Framework.")

		new_mod("Mechanization", {
			mod_script = "Mechanization/scripts/mods/Mechanization/Mechanization",
			mod_data = "Mechanization/scripts/mods/Mechanization/Mechanization_data",
			mod_localization = "Mechanization/scripts/mods/Mechanization/Mechanization_localization",
		})
	end,
	packages = {},
}
