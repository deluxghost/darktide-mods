local mod = get_mod("Realms")
local MutatorTemplates = require("scripts/settings/mutator/mutator_templates")
local HOST_TYPES = require("scripts/settings/network/matchmaking_constants").HOST_TYPES

local config = {}

local function soloplay_version()
	local soloplay = get_mod("SoloPlay")
	if not soloplay or type(soloplay.get_metadata) ~= "function" then
		return nil
	end
	local version = soloplay:get_metadata("version")
	return type(version) == "string" and version ~= "" and version or nil
end

local function soloplay_expedition()
	local soloplay = get_mod("SoloPlay")
	local expedition = soloplay and soloplay.expedition_config
	if
		type(expedition) == "table"
		and type(expedition.SCHEMA_VERSION) == "number"
		and type(expedition.apply_shared_layout) == "function"
	then
		return expedition
	end
end

local function non_empty_string(value)
	return type(value) == "string" and value ~= "" and value or nil
end

local function client_options(mechanism)
	if
		mechanism
		and mechanism._realms_expedition_client_options
		and mechanism._mechanism_data.mission_name == "exp_wastes"
	then
		return mechanism._realms_expedition_client_options
	end
end

function config.client_snapshot(mechanism)
	local context = mechanism._context
	if context.mission_name ~= "exp_wastes" then
		return nil
	end
	local options = context.soloplay_expedition_options
	local expedition = soloplay_expedition()
	if not options or not expedition then
		return nil
	end
	local snapshot = {}
	for _, key in ipairs({ "zones", "pois", "final_extract", "auspex", "inventory", "free", "theme", "events", "timer" }) do
		snapshot[key] = options[key]
	end
	snapshot.version = expedition.SCHEMA_VERSION
	snapshot.soloplay_version = soloplay_version()
	snapshot.extra_mutators = options.extra_mutators
	return table.clone_instance(snapshot)
end

local function valid_integer(value, low)
	return type(value) == "number" and value == value and value < math.huge and value == math.floor(value) and value >= low
end

function config.apply_client_snapshot(mechanism, snapshot)
	local context = mechanism and mechanism._context
	local connection = Managers.connection
	if
		not context
		or not context.server_channel
		or mechanism._is_owner
		or mechanism.name ~= "expedition"
		or not mechanism._is_syncing
		or not connection
		or connection:host_type() ~= HOST_TYPES.player
		or connection:is_host()
	then
		return false, "not a Realms expedition client"
	end
	if type(snapshot) ~= "table" or not valid_integer(snapshot.version, 1) then
		return false, "invalid expedition runtime snapshot"
	end
	local expedition = soloplay_expedition()
	if not expedition or snapshot.version ~= expedition.SCHEMA_VERSION then
		return false, "SoloPlay expedition schema mismatch", {
			mismatch = true,
			host_version = non_empty_string(snapshot.soloplay_version),
			local_version = soloplay_version(),
			host_schema = snapshot.version,
			local_schema = expedition and expedition.SCHEMA_VERSION or nil,
		}
	end
	if
		not valid_integer(snapshot.zones, 1)
		or not valid_integer(snapshot.pois, 0)
		or (snapshot.theme ~= nil and type(snapshot.theme) ~= "string")
		or (snapshot.events ~= nil and type(snapshot.events) ~= "table")
		or (snapshot.extra_mutators ~= nil and type(snapshot.extra_mutators) ~= "table")
		or (snapshot.inventory ~= nil and type(snapshot.inventory) ~= "table")
	then
		return false, "invalid expedition runtime snapshot"
	end
	local options = table.clone_instance(snapshot)
	options.final_extract = options.final_extract == true
	options.free = options.free == true
	options.timer = options.timer == true
	if options.auspex ~= nil then
		options.auspex = options.auspex == true
	end
	options.theme = non_empty_string(options.theme) or "default"
	options.events = options.events or {}
	options.extra_mutators = options.extra_mutators or {}
	mechanism._realms_expedition_client_options = options
	return true
end

mod:hook("MechanismExpedition", "_setup_levels_spawner", function (func, self, template, seed, layout, circumstance, ...)
	local options = client_options(self)
	local expedition = options and soloplay_expedition()
	if not options or not expedition then
		return func(self, template, seed, layout, circumstance, ...)
	end
	local assembled = table.clone_instance(template)
	assembled.timer_settings = options.timer and { total_time = 0 } or {}
	expedition.apply_shared_layout(assembled, options)
	self._expedition_template = assembled
	return func(self, assembled, seed, nil, "default", ...)
end)

mod:hook("MutatorManager", "_load_mutators", function (func, self, circumstance, ...)
	local mechanism = Managers.mechanism and Managers.mechanism:current_mechanism()
	local options = not self._is_server and client_options(mechanism)
	if not options then
		return func(self, circumstance, ...)
	end
	func(self, circumstance, ...)
	for _, name in ipairs(options.extra_mutators) do
		local spec = MutatorTemplates[name]
		if spec and not self._mutators[name] then
			local class = require(spec.class)
			local instance =
				class:new(false, self._network_event_delegate, spec, self._nav_world, self._world, self._level_seed)
			self._mutators[name] = instance
		end
	end
end)

return config
