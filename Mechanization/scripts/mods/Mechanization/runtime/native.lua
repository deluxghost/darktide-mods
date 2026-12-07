local mod = get_mod("Mechanization")
local ffi = Mods.lua.ffi

mod:io_dofile("Mechanization/scripts/mods/Mechanization/runtime/cdef")

local Native = {}

local RUNTIME_PATH = "../mods/Mechanization/bin/darktide-mechanization-runtime.dll"
local EXPECTED_ABI_VERSION = 1
local ERROR_CAPACITY = 512

Native.FILTER_STATE = {
	UNKNOWN = 0,
	ARMED = 1,
	CLAIMED = 2,
	APPLIED = 3,
	FAILED = 4,
	CANCELLED = 5,
}

local state = mod:persistent_table("native")
local error_buffer = ffi.new("char[?]", ERROR_CAPACITY)
local ticket_out = ffi.new("uint64_t[1]")
local info_out = ffi.new("MechRuntime_FilterInfo[1]")
local compiled_cache = setmetatable({}, { __mode = "k" })

local function read_error(buffer)
	local message = ffi.string(buffer)
	return message ~= "" and message or "Mechanization native runtime returned an unspecified error"
end

local function parse_hex_u64(value)
	if type(value) == "cdata" then
		return ffi.cast("uint64_t", value)
	end
	assert(type(value) == "string" and #value == 16, "Expected 16-char hex hash, got: " .. tostring(value))
	local hi = assert(tonumber(string.sub(value, 1, 8), 16), "Invalid hex hash high word: " .. value)
	local lo = assert(tonumber(string.sub(value, 9, 16), 16), "Invalid hex hash low word: " .. value)
	return ffi.cast("uint64_t", hi) * 4294967296ULL + ffi.cast("uint64_t", lo)
end

local function load_runtime()
	if state.runtime then
		return state.runtime
	end
	local loaded, runtime = pcall(ffi.load, RUNTIME_PATH)
	if not loaded then
		return nil, tostring(runtime)
	end
	local abi = tonumber(runtime.MechRuntime_AbiVersion())
	if abi ~= EXPECTED_ABI_VERSION then
		return nil, string.format(
			"Mechanization native runtime ABI mismatch: expected %d, got %s",
			EXPECTED_ABI_VERSION,
			tostring(abi)
		)
	end
	state.runtime = runtime
	return runtime
end

function Native.initialize()
	if state.initialized then
		return true
	end
	local runtime, load_error = load_runtime()
	if not runtime then
		return false, load_error
	end
	error_buffer[0] = 0
	if runtime.MechRuntime_Initialize(error_buffer, ERROR_CAPACITY) ~= 0 then
		return false, read_error(error_buffer)
	end
	state.initialized = true
	return true
end

function Native.compile_allowlist(entries)
	local cached = compiled_cache[entries]
	if cached then
		return cached
	end
	local count = #entries
	assert(count > 0, "Filtered package allowlist must not be empty")
	local keys = ffi.new("MechRuntime_ResourceKey[?]", count)
	for i = 1, count do
		local pair = entries[i]
		keys[i - 1].type_hash = parse_hex_u64(pair[1])
		keys[i - 1].name_hash = parse_hex_u64(pair[2])
	end
	local compiled = {
		keys = keys,
		count = count,
	}
	compiled_cache[entries] = compiled
	return compiled
end

function Native.filter_attach(package_handle, package_name, allowlist_entries)
	local ok, init_error = Native.initialize()
	if not ok then
		return nil, init_error
	end
	local compiled = Native.compile_allowlist(allowlist_entries)
	ticket_out[0] = 0
	error_buffer[0] = 0
	local rc = state.runtime.MechRuntime_FilterAttach(
		ffi.cast("const void *", package_handle),
		package_name,
		compiled.keys,
		compiled.count,
		ticket_out,
		error_buffer,
		ERROR_CAPACITY
	)
	if rc ~= 0 then
		return nil, read_error(error_buffer)
	end
	return ticket_out[0]
end

function Native.filter_poll(ticket)
	if not state.runtime then
		return nil, "Mechanization native runtime is not loaded"
	end
	error_buffer[0] = 0
	local rc = state.runtime.MechRuntime_FilterPoll(ticket, info_out, error_buffer, ERROR_CAPACITY)
	if rc ~= 0 then
		return nil, read_error(error_buffer)
	end
	local err_msg = ffi.string(error_buffer)
	return {
		state = tonumber(info_out[0].state),
		batches = tonumber(info_out[0].batches),
		original_count = tonumber(info_out[0].original_count),
		kept_count = tonumber(info_out[0].kept_count),
		error = err_msg ~= "" and err_msg or nil,
	}
end

function Native.filter_detach(ticket)
	if not state.runtime or not ticket or ticket == 0 then
		return true, nil, 0
	end
	error_buffer[0] = 0
	local rc = state.runtime.MechRuntime_FilterDetach(ticket, error_buffer, ERROR_CAPACITY)
	if rc ~= 0 then
		return false, read_error(error_buffer), rc
	end
	return true, nil, 0
end

local unit_rig_checked
local function check_unit_rig(runtime)
	if unit_rig_checked then return true end
	local available, abi = pcall(function ()
		return tonumber(runtime.MechRuntime_UnitMaterialAbiVersion())
	end)
	if not available or abi ~= 2 then
		return false, "Runtime-derived vehicle materials require an updated Mechanization runtime and a game restart"
	end
	local has_rig, rig_abi = pcall(function ()
		return tonumber(runtime.MechRuntime_UnitRigAbiVersion())
	end)
	if not has_rig or rig_abi ~= 2 then
		return false, "Derived vehicle rigs require an updated Mechanization runtime and a game restart"
	end
	unit_rig_checked = true
	return true
end

function Native.unit_initialize()
	local runtime, load_error = load_runtime()
	if not runtime then return false, load_error end
	local supported, support_error = check_unit_rig(runtime)
	if not supported then return false, support_error end
	if state.unit_initialized then
		return true
	end
	-- Let SimpleAssets install its queue hook first via a read-only state query.
	-- Native validates the chain and pins the previous target.
	local assets = get_mod("SimpleAssets")
	if assets then
		local peer = assets._simple_assets_native_runtime
		if not peer or not peer.resource_state then
			return false, "SimpleAssets resource runtime is unavailable; restart after loading both mods"
		end
		local ok, err = pcall(peer.resource_state, "unit", "mods/Mechanization/__native_probe__.unit")
		if not ok then return false, "SimpleAssets initialization probe failed: " .. tostring(err) end
	end
	local available = pcall(function ()
		assert(runtime.MechRuntime_UnitInitialize and runtime.MechRuntime_UnitBegin
			and runtime.MechRuntime_UnitPoll and runtime.MechRuntime_UnitRelease
			and runtime.MechRuntime_UnitReleaseSync)
	end)
	if not available then
		return false, "Derived vehicle resources require an updated Mechanization runtime and a game restart"
	end
	error_buffer[0] = 0
	if runtime.MechRuntime_UnitInitialize(error_buffer, ERROR_CAPACITY) ~= 0 then
		return false, read_error(error_buffer)
	end
	state.unit_initialized = true
	return true
end

function Native.unit_begin(recipe)
	if type(recipe) ~= "string" or recipe == "" then
		return false, "Derived vehicle recipe name is required"
	end
	local ok, err = Native.unit_initialize()
	if not ok then return false, err end
	error_buffer[0] = 0
	if state.runtime.MechRuntime_UnitBegin(recipe, error_buffer, ERROR_CAPACITY) ~= 0 then
		return false, read_error(error_buffer)
	end
	return true
end

function Native.unit_poll(recipe)
	if type(recipe) ~= "string" or recipe == "" then
		return nil, "Derived vehicle recipe name is required"
	end
	if not state.unit_initialized then return nil, "Derived vehicle resources are not initialized" end
	local supported, support_error = check_unit_rig(state.runtime)
	if not supported then return nil, support_error end
	error_buffer[0] = 0
	local rc = state.runtime.MechRuntime_UnitPoll(recipe, error_buffer, ERROR_CAPACITY)
	if rc < 0 then return nil, read_error(error_buffer) end
	return rc == 1
end

function Native.unit_release(recipe, immediate)
	if type(recipe) ~= "string" or recipe == "" then
		return nil, "Derived vehicle recipe name is required"
	end
	if not state.unit_initialized then return true end
	local supported, support_error = check_unit_rig(state.runtime)
	if not supported then return nil, support_error end
	error_buffer[0] = 0
	local release = immediate and state.runtime.MechRuntime_UnitReleaseSync or state.runtime.MechRuntime_UnitRelease
	local rc = release(recipe, error_buffer, ERROR_CAPACITY)
	if rc < 0 then return nil, read_error(error_buffer) end
	return rc == 0
end

return Native
