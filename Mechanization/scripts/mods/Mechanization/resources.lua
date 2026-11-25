local mod = get_mod("Mechanization")
local Registry = mod.load_module("vehicles/registry")
local Resources = {}
local REFERENCE_NAME = "Mechanization"
local GRACE_PERIOD = 60
local entries = {}
local callbacks = {}
local persistent = mod:persistent_table("resources")
persistent.frame = persistent.frame or 0
persistent.deferred = persistent.deferred or {}
local released_this_frame = false

local function notify (event, type_id)
	local handler = callbacks[event]
	if handler then
		handler(type_id)
	end
end

local function release_ids (ids)
	for _, id in ipairs(ids) do
		Managers.package:release(id)
	end
end

local function unload_entry (type_id, silent, defer)
	local entry = entries[type_id]
	if not entry then
		return
	end
	local was_ready = entry.state == "ready"
	entries[type_id] = nil
	if defer then
		persistent.deferred[#persistent.deferred + 1] = { ids = entry.ids, frame = persistent.frame }
	else
		release_ids(entry.ids)
	end
	if was_ready and not silent then
		notify("unloaded", type_id)
	end
end

Resources.install = function (handlers)
	callbacks = handlers or {}
end

Resources.is_ready = function (type_id)
	local entry = entries[type_id]
	return entry ~= nil and entry.state == "ready"
end

Resources.ready_types = function ()
	local ready = {}
	for type_id, entry in pairs(entries) do
		if entry.state == "ready" then
			ready[#ready + 1] = type_id
		end
	end
	return ready
end

Resources.request = function (type_id)
	local vehicle_type = assert(Registry.by_id[type_id], "Unknown vehicle type: " .. tostring(type_id))
	local existing = entries[type_id]
	if existing then
		existing.idle_since = nil
		return existing.state == "ready"
	end
	local packages = vehicle_type.packages or {}
	local entry = {
		state = "loading",
		ids = {},
		remaining = #packages,
	}
	entries[type_id] = entry
	if #packages == 0 then
		entry.state = "ready"
		notify("ready", type_id)
		return true
	end
	for _, package_name in ipairs(packages) do
		local id = Managers.package:load(package_name, REFERENCE_NAME, function ()
			if entries[type_id] ~= entry then
				return
			end
			entry.remaining = entry.remaining - 1
			if entry.remaining == 0 then
				entry.state = "ready"
				notify("ready", type_id)
			end
		end, true)
		entry.ids[#entry.ids + 1] = id
	end
	return false
end

Resources.tick = function ()
	persistent.frame = persistent.frame + 1
	released_this_frame = false
	local next_batch = persistent.deferred[1]
	if next_batch and persistent.frame > next_batch.frame then
		table.remove(persistent.deferred, 1)
		release_ids(next_batch.ids)
		released_this_frame = true
	end
end

Resources.update = function (clock, active_types)
	if released_this_frame then
		return
	end
	for type_id, entry in pairs(entries) do
		if active_types[type_id] then
			entry.idle_since = nil
		elseif entry.state == "ready" then
			if not entry.idle_since then
				entry.idle_since = clock
			elseif clock - entry.idle_since >= GRACE_PERIOD then
				unload_entry(type_id, false, false)
				-- Spread package unloads across frames to avoid stacking release work.
				return
			end
		elseif entry.state == "loading" then
			if not entry.idle_since then
				entry.idle_since = clock
			elseif clock - entry.idle_since >= GRACE_PERIOD then
				unload_entry(type_id, true, false)
				return
			end
		end
	end
end

Resources.release_all = function (silent, defer_ready, immediate)
	if immediate then
		for _, batch in ipairs(persistent.deferred) do
			release_ids(batch.ids)
		end
		table.clear(persistent.deferred)
	end
	for type_id, entry in pairs(entries) do
		local defer = not immediate and defer_ready and entry.state == "ready"
		unload_entry(type_id, silent, defer)
	end
end

return Resources
