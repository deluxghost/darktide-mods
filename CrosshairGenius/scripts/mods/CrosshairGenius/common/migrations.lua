local mod = get_mod("CrosshairGenius")
local filesystem = mod.load_module("common/filesystem")

local Migrations = {}

local RULES_PATH = "rules.json"

local function migrate_set_charge_progress_action()
	if not filesystem.exists(RULES_PATH) then
		return
	end

	local data, err = filesystem.read_json(RULES_PATH)

	if type(data) ~= "table" or type(data.rules) ~= "table" then
		if err then
			mod:warning("Skipped rules migration due to read error: %s", tostring(err))
		end

		return
	end

	local changed = false
	local rules = data.rules

	for i = 1, #rules do
		local rule = rules[i]
		local actions = type(rule) == "table" and rule.actions

		if type(actions) == "table" then
			for j = 1, #actions do
				local action = actions[j]

				if type(action) == "table" and action.type == "set_charge_progress" then
					local source = type(action.source) == "string" and action.source ~= "" and action.source or mod.metrics.NONE

					action.type = "override_metric"
					action.metric = "charge"
					action.display_as = source
					action.source = nil
					changed = true
				end
			end
		end
	end

	if changed then
		local ok, write_err = pcall(filesystem.write_json, RULES_PATH, data)

		if not ok then
			mod:error("Failed to save migrated rules: %s", tostring(write_err))
		end
	end
end

local MIGRATIONS = {
	migrate_set_charge_progress_action,
}

Migrations.run = function ()
	for i = 1, #MIGRATIONS do
		MIGRATIONS[i]()
	end
end

return Migrations
