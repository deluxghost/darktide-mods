-- Auto-generated minimal-dependency allowlists for Mechanization filtered packages.
-- Regenerate with: python native/darktide-mechanization-runtime/tools/generate_allowlists.py
return {
	barber_both = {
		name = "content/levels/ui/barber_character_mindwipe/barber_character_mindwipe",
		-- 324 -> 13 in-manifest items (material:6, particles:1, texture:6)
		-- root particles: content/fx/particles/environment/smoke_cooling_ground_directional_thin
		allowlist = {
			{ "eac0b497876adedf", "501e7185de1d56de" }, -- material
			{ "eac0b497876adedf", "7a878519994efa78" }, -- material
			{ "eac0b497876adedf", "9f9dd2e7f8dae793" }, -- material
			{ "eac0b497876adedf", "ca99a62f80d008a2" }, -- material
			{ "eac0b497876adedf", "e5871b29a338fdb9" }, -- material
			{ "eac0b497876adedf", "f50b28745bc1317d" }, -- material
			{ "a8193123526fad64", "c36c126eb0be4605" }, -- particles: content/fx/particles/environment/smoke_cooling_ground_directional_thin
			{ "cd4238c6a0c69e32", "034dea2433bc2182" }, -- texture
			{ "cd4238c6a0c69e32", "67ca79c3ea4e9029" }, -- texture
			{ "cd4238c6a0c69e32", "88272a932b3b1625" }, -- texture
			{ "cd4238c6a0c69e32", "968a414a4b33bb16" }, -- texture
			{ "cd4238c6a0c69e32", "c62bf3395297600c" }, -- texture
			{ "cd4238c6a0c69e32", "eed16c5aab57cebf" }, -- texture
		},
	},
	camera_goliath = {
		name = "content/levels/cinematics/c_cams/c_cam_no_mans_land/world",
		-- 427 -> 12 in-manifest items (wwise_event:1, wwise_stream:11)
		-- root wwise_event: wwise/events/world/play_tank_mission_engine_loop
		allowlist = {
			{ "aabdd317b58dfc8a", "b5b5fa63ad2bd28f" }, -- wwise_event: wwise/events/world/play_tank_mission_engine_loop
			{ "504b55235d21440e", "12ab11d41d6d259e" }, -- wwise_stream: wwise/156231698
			{ "504b55235d21440e", "165256856c0a0c9f" }, -- wwise_stream: wwise/521835366
			{ "504b55235d21440e", "395dab7ec39524f1" }, -- wwise_stream: wwise/957523287
			{ "504b55235d21440e", "571344acd62af461" }, -- wwise_stream: wwise/761806188
			{ "504b55235d21440e", "7f5ea670561f67b0" }, -- wwise_stream: wwise/959284458
			{ "504b55235d21440e", "963aafaea93001ee" }, -- wwise_stream: wwise/612237937
			{ "504b55235d21440e", "a1aec0087d1b733b" }, -- wwise_stream: wwise/260113092
			{ "504b55235d21440e", "ac562c6ff6d6ace0" }, -- wwise_stream: wwise/5868758
			{ "504b55235d21440e", "d61c72f27530cc1c" }, -- wwise_stream: wwise/251015238
			{ "504b55235d21440e", "e08f156c617be540" }, -- wwise_stream: wwise/612937641
			{ "504b55235d21440e", "feba7106fbe238cd" }, -- wwise_stream: wwise/57358310
		},
	},
	camera_lionheart = {
		name = "content/levels/cinematics/c_cams/c_cam_no_mans_land/world",
		-- 427 -> 116 in-manifest items (animation:4, bones:1, flow:1, ies:1, material:33, particles:3, state_machine:1, texture:46, unit:1, wwise_event:4, wwise_stream:21)
		-- root wwise_event: wwise/events/world/play_tank_mission_engine_loop
		-- root wwise_event: wwise/events/world/play_tank_mission_turret_fire
		-- root wwise_event: wwise/events/world/play_tank_mission_turret_move_start
		-- root wwise_event: wwise/events/world/play_tank_mission_turret_move_stop
		-- root unit: content/environment/artsets/imperial/global/props/machinery/leman_russ_tank/leman_russ_tank_payload_operations
		-- root particles: content/fx/particles/environment/no_mans_land/tank_muzzle_flash
		allowlist = {
			{ "931e336d7646cc26", "0fa147de594fb36d" }, -- animation
			{ "931e336d7646cc26", "5109c050a0e3d802" }, -- animation
			{ "931e336d7646cc26", "9b244d2ed435e74c" }, -- animation
			{ "931e336d7646cc26", "b1fcd0b411b8db04" }, -- animation
			{ "18dead01056b72e9", "2e5f5645eea6d5a9" }, -- bones
			{ "92d3ee038eeb610d", "26b1220f1955ca06" }, -- flow
			{ "8f7d5a2c0f967655", "79610d3a9095550f" }, -- ies
			{ "eac0b497876adedf", "0854a84c2fdb965e" }, -- material
			{ "eac0b497876adedf", "0b2bd42f3c45d788" }, -- material
			{ "eac0b497876adedf", "119f3144b403900d" }, -- material
			{ "eac0b497876adedf", "127a5a261f73880e" }, -- material
			{ "eac0b497876adedf", "265cb4e0bb401c5d" }, -- material
			{ "eac0b497876adedf", "2c407f01b51f058c" }, -- material
			{ "eac0b497876adedf", "2f21740add5b15e3" }, -- material
			{ "eac0b497876adedf", "3184fe3646d4dd94" }, -- material
			{ "eac0b497876adedf", "3bf6580029de2f25" }, -- material
			{ "eac0b497876adedf", "4373ab0363fcb384" }, -- material
			{ "eac0b497876adedf", "4c350f3a186b9098" }, -- material
			{ "eac0b497876adedf", "5b3a87068eef642f" }, -- material
			{ "eac0b497876adedf", "5caad4888b29504d" }, -- material
			{ "eac0b497876adedf", "6338fcbda2d49d0a" }, -- material
			{ "eac0b497876adedf", "697df6fe91f716f8" }, -- material
			{ "eac0b497876adedf", "699f6e8d07891a10" }, -- material
			{ "eac0b497876adedf", "69eeb7e1c5363ec1" }, -- material
			{ "eac0b497876adedf", "76417c9efd8c575f" }, -- material
			{ "eac0b497876adedf", "84820be5be4a7292" }, -- material
			{ "eac0b497876adedf", "9414051ce30329af" }, -- material
			{ "eac0b497876adedf", "9bb5af7e909850bd" }, -- material
			{ "eac0b497876adedf", "a570734470cac8a6" }, -- material
			{ "eac0b497876adedf", "bb8bf67f6b7a17b4" }, -- material
			{ "eac0b497876adedf", "c06d7a5d7ea1d64d" }, -- material
			{ "eac0b497876adedf", "c56ca949883914f8" }, -- material
			{ "eac0b497876adedf", "cfe7f61e8e475a1a" }, -- material
			{ "eac0b497876adedf", "d57e899f2ef26db3" }, -- material
			{ "eac0b497876adedf", "e04dba68a38d1429" }, -- material
			{ "eac0b497876adedf", "eba5d203d733a235" }, -- material
			{ "eac0b497876adedf", "ebd773be991fab5c" }, -- material
			{ "eac0b497876adedf", "f8fe9cd1de4d4430" }, -- material
			{ "eac0b497876adedf", "fca4919a8f02c7c0" }, -- material
			{ "eac0b497876adedf", "ff91486ddc4c9acf" }, -- material
			{ "a8193123526fad64", "6c52dd629700e493" }, -- particles: content/fx/particles/environment/no_mans_land/tank_muzzle_flash
			{ "a8193123526fad64", "9901c73515adba57" }, -- particles: content/environment/artsets/imperial/global/props/machinery/leman_russ_tank/leman_russ_tank_exhaust_smoke
			{ "a8193123526fad64", "c8ea3bd37a3eeda0" }, -- particles: content/fx/particles/environment/no_mans_land/leman_russ_tank_dust_trail
			{ "a486d4045106165c", "2e5f5645eea6d5a9" }, -- state_machine
			{ "cd4238c6a0c69e32", "0226883d73b4aa9a" }, -- texture
			{ "cd4238c6a0c69e32", "032acbeda6d442e0" }, -- texture
			{ "cd4238c6a0c69e32", "034dea2433bc2182" }, -- texture
			{ "cd4238c6a0c69e32", "0ec596f51da53432" }, -- texture
			{ "cd4238c6a0c69e32", "1a5eb09fc0a2d75a" }, -- texture
			{ "cd4238c6a0c69e32", "1c6b1fe1e1d54f55" }, -- texture
			{ "cd4238c6a0c69e32", "27574758732c0ad5" }, -- texture
			{ "cd4238c6a0c69e32", "29682e2c826ac6b2" }, -- texture
			{ "cd4238c6a0c69e32", "2a94e0294cc26ced" }, -- texture
			{ "cd4238c6a0c69e32", "2e4536bf8839fb48" }, -- texture
			{ "cd4238c6a0c69e32", "2ff705504ceae6c5" }, -- texture
			{ "cd4238c6a0c69e32", "33c85f1d0200278d" }, -- texture
			{ "cd4238c6a0c69e32", "3c4347695e4e79fc" }, -- texture
			{ "cd4238c6a0c69e32", "3fc33c31c213fa74" }, -- texture
			{ "cd4238c6a0c69e32", "453dcbca530a5fbb" }, -- texture
			{ "cd4238c6a0c69e32", "458f6fbe91cb4035" }, -- texture
			{ "cd4238c6a0c69e32", "45a7c6d858a65270" }, -- texture
			{ "cd4238c6a0c69e32", "4684789fa8152fcb" }, -- texture
			{ "cd4238c6a0c69e32", "473e9d3eaf42ab06" }, -- texture
			{ "cd4238c6a0c69e32", "4d5d21ee2d8bc6fb" }, -- texture
			{ "cd4238c6a0c69e32", "6b0872521ede0e30" }, -- texture
			{ "cd4238c6a0c69e32", "6c497925d5eaf31e" }, -- texture
			{ "cd4238c6a0c69e32", "758bd83161407ca7" }, -- texture
			{ "cd4238c6a0c69e32", "77d195330cb89a15" }, -- texture
			{ "cd4238c6a0c69e32", "87cdd2a2d21a0906" }, -- texture
			{ "cd4238c6a0c69e32", "909f0d3e2db365e2" }, -- texture
			{ "cd4238c6a0c69e32", "94bfb1d2dba31185" }, -- texture
			{ "cd4238c6a0c69e32", "a361518757b961f3" }, -- texture
			{ "cd4238c6a0c69e32", "a45591a3e734f2a8" }, -- texture
			{ "cd4238c6a0c69e32", "a6072b17ed6de9c1" }, -- texture
			{ "cd4238c6a0c69e32", "a8c34b040dda9dfc" }, -- texture
			{ "cd4238c6a0c69e32", "aa3cb23c14ed3fb0" }, -- texture
			{ "cd4238c6a0c69e32", "af169fc7920304b7" }, -- texture
			{ "cd4238c6a0c69e32", "b274a89be3f5c19e" }, -- texture
			{ "cd4238c6a0c69e32", "b9ab8d9c97650a6d" }, -- texture
			{ "cd4238c6a0c69e32", "bf743e79d8c3feab" }, -- texture
			{ "cd4238c6a0c69e32", "c63b8ad7d7723361" }, -- texture
			{ "cd4238c6a0c69e32", "c8d02e3292ca3b08" }, -- texture
			{ "cd4238c6a0c69e32", "cae4284ab39eaeee" }, -- texture
			{ "cd4238c6a0c69e32", "deca1bae659e1dec" }, -- texture
			{ "cd4238c6a0c69e32", "e26b02839ed504c4" }, -- texture
			{ "cd4238c6a0c69e32", "ec49fc0b5696ec8a" }, -- texture
			{ "cd4238c6a0c69e32", "eecf1a56d249b65d" }, -- texture
			{ "cd4238c6a0c69e32", "eed03eaf0688b876" }, -- texture
			{ "cd4238c6a0c69e32", "f44a470fe351a0f2" }, -- texture
			{ "cd4238c6a0c69e32", "fc3070f1c8f85ab1" }, -- texture
			{ "e0a48d0be9a7453f", "2e5f5645eea6d5a9" }, -- unit: content/environment/artsets/imperial/global/props/machinery/leman_russ_tank/leman_russ_tank_payload_operations
			{ "aabdd317b58dfc8a", "b57fb1d7d0c3f19c" }, -- wwise_event: wwise/events/world/play_tank_mission_turret_move_stop
			{ "aabdd317b58dfc8a", "b5b5fa63ad2bd28f" }, -- wwise_event: wwise/events/world/play_tank_mission_engine_loop
			{ "aabdd317b58dfc8a", "c12fb0aae8503e08" }, -- wwise_event: wwise/events/world/play_tank_mission_turret_fire
			{ "aabdd317b58dfc8a", "efa7a1e2a1e345b2" }, -- wwise_event: wwise/events/world/play_tank_mission_turret_move_start
			{ "504b55235d21440e", "12ab11d41d6d259e" }, -- wwise_stream: wwise/156231698
			{ "504b55235d21440e", "165256856c0a0c9f" }, -- wwise_stream: wwise/521835366
			{ "504b55235d21440e", "25cea72cdc72561e" }, -- wwise_stream: wwise/613142851
			{ "504b55235d21440e", "28ce75472ab8f77e" }, -- wwise_stream: wwise/346331307
			{ "504b55235d21440e", "2de6e333c0825cee" }, -- wwise_stream: wwise/140872143
			{ "504b55235d21440e", "395dab7ec39524f1" }, -- wwise_stream: wwise/957523287
			{ "504b55235d21440e", "56ea42decf293b1c" }, -- wwise_stream: wwise/477192440
			{ "504b55235d21440e", "571344acd62af461" }, -- wwise_stream: wwise/761806188
			{ "504b55235d21440e", "60c5c554172bb02b" }, -- wwise_stream: wwise/164049597
			{ "504b55235d21440e", "7c9a39221bda57a6" }, -- wwise_stream: wwise/208986179
			{ "504b55235d21440e", "7f5ea670561f67b0" }, -- wwise_stream: wwise/959284458
			{ "504b55235d21440e", "848052714257847e" }, -- wwise_stream: wwise/608659758
			{ "504b55235d21440e", "963aafaea93001ee" }, -- wwise_stream: wwise/612237937
			{ "504b55235d21440e", "a1aec0087d1b733b" }, -- wwise_stream: wwise/260113092
			{ "504b55235d21440e", "a4ee17820b5c69ca" }, -- wwise_stream: wwise/45058157
			{ "504b55235d21440e", "ac562c6ff6d6ace0" }, -- wwise_stream: wwise/5868758
			{ "504b55235d21440e", "af5579fdbde7e21e" }, -- wwise_stream: wwise/1037971434
			{ "504b55235d21440e", "ccef48a68a3fb29c" }, -- wwise_stream: wwise/1061670823
			{ "504b55235d21440e", "d61c72f27530cc1c" }, -- wwise_stream: wwise/251015238
			{ "504b55235d21440e", "e08f156c617be540" }, -- wwise_stream: wwise/612937641
			{ "504b55235d21440e", "feba7106fbe238cd" }, -- wwise_stream: wwise/57358310
		},
	},
	wolfquad = {
		name = "content/levels/expeditions/opportunities/wastes/op_48m_power_station_002/world",
		-- 316 -> 30 in-manifest items (material:14, texture:14, unit:2)
		-- root unit: content/environment/artsets/imperial/global/props/machinery/genestealer_quadbike/genestealer_quadbike_01
		-- root unit: content/environment/artsets/imperial/global/props/machinery/genestealer_quadbike/genestealer_tyre_01
		allowlist = {
			{ "eac0b497876adedf", "004f18ea1d0cf327" }, -- material
			{ "eac0b497876adedf", "4c350f3a186b9098" }, -- material
			{ "eac0b497876adedf", "5caad4888b29504d" }, -- material
			{ "eac0b497876adedf", "6338fcbda2d49d0a" }, -- material
			{ "eac0b497876adedf", "6a5244375c7bdfbe" }, -- material
			{ "eac0b497876adedf", "76417c9efd8c575f" }, -- material
			{ "eac0b497876adedf", "8c68752c14f8f100" }, -- material
			{ "eac0b497876adedf", "a148be5da88e953d" }, -- material
			{ "eac0b497876adedf", "a570734470cac8a6" }, -- material
			{ "eac0b497876adedf", "abc404f49d7352b6" }, -- material
			{ "eac0b497876adedf", "c06d7a5d7ea1d64d" }, -- material
			{ "eac0b497876adedf", "c9e8eb80644af7dd" }, -- material
			{ "eac0b497876adedf", "cfe7f61e8e475a1a" }, -- material
			{ "eac0b497876adedf", "fca4919a8f02c7c0" }, -- material
			{ "cd4238c6a0c69e32", "119dcd5d174708e4" }, -- texture
			{ "cd4238c6a0c69e32", "1a5eb09fc0a2d75a" }, -- texture
			{ "cd4238c6a0c69e32", "3aead3513236f59e" }, -- texture
			{ "cd4238c6a0c69e32", "458f6fbe91cb4035" }, -- texture
			{ "cd4238c6a0c69e32", "473e9d3eaf42ab06" }, -- texture
			{ "cd4238c6a0c69e32", "68b2045e543e2260" }, -- texture
			{ "cd4238c6a0c69e32", "755fd9f8112181a1" }, -- texture
			{ "cd4238c6a0c69e32", "76cd8df3b6353a13" }, -- texture
			{ "cd4238c6a0c69e32", "a8c34b040dda9dfc" }, -- texture
			{ "cd4238c6a0c69e32", "b208532c9b4030ed" }, -- texture
			{ "cd4238c6a0c69e32", "b3cbd094ebe20c0d" }, -- texture
			{ "cd4238c6a0c69e32", "d073ec7bc35fe6e2" }, -- texture
			{ "cd4238c6a0c69e32", "d54da86e2b8dc437" }, -- texture
			{ "cd4238c6a0c69e32", "d633858c195ed07a" }, -- texture
			{ "e0a48d0be9a7453f", "516fdbeca9eba110" }, -- unit: content/environment/artsets/imperial/global/props/machinery/genestealer_quadbike/genestealer_quadbike_01
			{ "e0a48d0be9a7453f", "96618c364c77f6c7" }, -- unit: content/environment/artsets/imperial/global/props/machinery/genestealer_quadbike/genestealer_tyre_01
		},
	},
	goliath_truck = {
		name = "content/levels/expeditions/opportunities/wastes/op_32m_aa_turrent_001/world",
		-- 495 -> 43 in-manifest items (material:19, texture:20, unit:4)
		-- root unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/front_01
		-- root unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/backside_01
		-- root unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/door_01
		-- root unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/wheel_01
		allowlist = {
			{ "eac0b497876adedf", "004f18ea1d0cf327" }, -- material
			{ "eac0b497876adedf", "12895e81c0b88e66" }, -- material
			{ "eac0b497876adedf", "143a78eb6b655e23" }, -- material
			{ "eac0b497876adedf", "48ae8437121be38c" }, -- material
			{ "eac0b497876adedf", "4c350f3a186b9098" }, -- material
			{ "eac0b497876adedf", "5caad4888b29504d" }, -- material
			{ "eac0b497876adedf", "6338fcbda2d49d0a" }, -- material
			{ "eac0b497876adedf", "68371dd79827fb64" }, -- material
			{ "eac0b497876adedf", "76417c9efd8c575f" }, -- material
			{ "eac0b497876adedf", "a570734470cac8a6" }, -- material
			{ "eac0b497876adedf", "abc404f49d7352b6" }, -- material
			{ "eac0b497876adedf", "c06d7a5d7ea1d64d" }, -- material
			{ "eac0b497876adedf", "c15c78699b09e74d" }, -- material
			{ "eac0b497876adedf", "c56ca949883914f8" }, -- material
			{ "eac0b497876adedf", "c8d2ecaadf3f01d2" }, -- material
			{ "eac0b497876adedf", "c9e8eb80644af7dd" }, -- material
			{ "eac0b497876adedf", "cfe7f61e8e475a1a" }, -- material
			{ "eac0b497876adedf", "d3128d234948dcff" }, -- material
			{ "eac0b497876adedf", "fca4919a8f02c7c0" }, -- material
			{ "cd4238c6a0c69e32", "0ada15e01430167a" }, -- texture
			{ "cd4238c6a0c69e32", "1a5eb09fc0a2d75a" }, -- texture
			{ "cd4238c6a0c69e32", "277ce2ad0b8814b9" }, -- texture
			{ "cd4238c6a0c69e32", "3fea12344b1a4aac" }, -- texture
			{ "cd4238c6a0c69e32", "458f6fbe91cb4035" }, -- texture
			{ "cd4238c6a0c69e32", "468be6d213b25718" }, -- texture
			{ "cd4238c6a0c69e32", "473e9d3eaf42ab06" }, -- texture
			{ "cd4238c6a0c69e32", "5c2d4a55058a43db" }, -- texture
			{ "cd4238c6a0c69e32", "62b113dc36357f6f" }, -- texture
			{ "cd4238c6a0c69e32", "639196f03bae42c7" }, -- texture
			{ "cd4238c6a0c69e32", "762dcfc1c86427ad" }, -- texture
			{ "cd4238c6a0c69e32", "76cd8df3b6353a13" }, -- texture
			{ "cd4238c6a0c69e32", "76d3fa18bffcd808" }, -- texture
			{ "cd4238c6a0c69e32", "8000f63fbdd3a49b" }, -- texture
			{ "cd4238c6a0c69e32", "8ed98b9206facad8" }, -- texture
			{ "cd4238c6a0c69e32", "a8c34b040dda9dfc" }, -- texture
			{ "cd4238c6a0c69e32", "a9a3deee6977314f" }, -- texture
			{ "cd4238c6a0c69e32", "c0109fa2f0d7871f" }, -- texture
			{ "cd4238c6a0c69e32", "ead576767232f940" }, -- texture
			{ "cd4238c6a0c69e32", "f05b5a88cbb9bb70" }, -- texture
			{ "e0a48d0be9a7453f", "07d177e4252487c5" }, -- unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/front_01
			{ "e0a48d0be9a7453f", "0caaa5a69b3b48e8" }, -- unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/backside_01
			{ "e0a48d0be9a7453f", "5430f268bfafd4b2" }, -- unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/door_01
			{ "e0a48d0be9a7453f", "fef93cb7a4e7cf89" }, -- unit: content/environment/artsets/imperial/global/props/machinery/goliath_truck/wheel_01
		},
	},
}
