local mod = get_mod("Mechanization")
local Registry = mod.load_module("vehicles/registry")
local Native = mod.load_module("runtime/native")
local Resources = {}
local REFERENCE_NAME = "Mechanization"
local GRACE_PERIOD = 60
local entries = {}
local callbacks = {}
local persistent = mod:persistent_table("resources")
persistent.frame = persistent.frame or 0
persistent.deferred = persistent.deferred or {}
persistent.private_draining = persistent.private_draining or {}
local released_this_frame = false

local function notify (event, type_id)
	local handler = callbacks[event]
	if handler then
		handler(type_id)
	end
end

local function release_managed_ids (ids)
	local released_any = false
	for i = #ids, 1, -1 do
		local ok = pcall(Managers.package.release, Managers.package, ids[i])
		if ok then
			table.remove(ids, i)
			released_any = true
		end
	end
	return #ids == 0, released_any
end

local function detach_ticket (lease)
	if lease.ticket and lease.ticket ~= 0 then
		local ok = Native.filter_detach(lease.ticket)
		if ok then
			lease.ticket = nil
		end
		return ok
	end
	return true
end

local function begin_private_unload (lease)
	if not lease.handle then
		detach_ticket(lease)
		return true
	end
	if lease.state ~= "unloading" then
		ResourcePackage.unload(lease.handle)
		lease.state = "unloading"
	end
	return false
end

local function finish_private_unload_sync (lease)
	if lease.handle then
		if lease.state ~= "unloading" then
			ResourcePackage.unload(lease.handle)
			lease.state = "unloading"
		end
		ResourcePackage.flush(lease.handle, false)
		if not detach_ticket(lease) then
			return false
		end
		Application.release_resource_package(lease.handle)
		lease.handle = nil
		lease.state = "released"
		return true
	end
	if detach_ticket(lease) then
		lease.state = "released"
		return true
	end
	return false
end

local function step_single_private_drain (lease)
	if not lease.handle then
		return detach_ticket(lease), false
	elseif lease.state == "defer_unload" then
		if persistent.frame > (lease.defer_frame or 0) then
			ResourcePackage.unload(lease.handle)
			lease.state = "unloading"
			return false, true
		end
		return false, false
	elseif lease.state == "unloading" then
		if ResourcePackage.has_unloaded(lease.handle) then
			ResourcePackage.flush(lease.handle, false)
			if detach_ticket(lease) then
				Application.release_resource_package(lease.handle)
				lease.handle = nil
				lease.state = "released"
				return true, true
			end
		end
		return false, false
	else
		ResourcePackage.unload(lease.handle)
		lease.state = "unloading"
		return false, false
	end
end

local function step_private_draining (list)
	for i = #list, 1, -1 do
		local ok, done, did_release = pcall(step_single_private_drain, list[i])
		if ok then
			if did_release then
				released_this_frame = true
			end
			if done then
				table.remove(list, i)
			end
		end
	end
end

local function enqueue_private_release (leases, defer)
	for _, lease in ipairs(leases) do
		if lease.handle then
			if defer then
				lease.state = "defer_unload"
				lease.defer_frame = persistent.frame
			elseif lease.state ~= "unloading" then
				lease.state = "pending_unload"
			end
			persistent.private_draining[#persistent.private_draining + 1] = lease
		elseif not detach_ticket(lease) then
			persistent.private_draining[#persistent.private_draining + 1] = lease
		end
	end
	if not defer then
		for _, lease in ipairs(leases) do
			if lease.handle and lease.state == "pending_unload" then
				pcall(begin_private_unload, lease)
			end
		end
	end
end

local function unload_entry (type_id, silent, defer)
	local entry = entries[type_id]
	if not entry then
		return
	end
	local was_ready = entry.state == "ready"
	entries[type_id] = nil
	if #entry.private_leases > 0 then
		enqueue_private_release(entry.private_leases, defer)
	end
	if #entry.ids > 0 then
		if defer then
			persistent.deferred[#persistent.deferred + 1] = { ids = entry.ids, frame = persistent.frame }
		else
			local done = release_managed_ids(entry.ids)
			if not done then
				persistent.deferred[#persistent.deferred + 1] = { ids = entry.ids, frame = persistent.frame }
			end
		end
	end
	if was_ready and not silent then
		notify("unloaded", type_id)
	end
end

local function check_entry_ready (type_id, entry)
	if entries[type_id] ~= entry or entry.state ~= "loading" then
		return
	end
	if entry.remaining == 0 then
		entry.state = "ready"
		notify("ready", type_id)
	end
end

local function start_private_lease (package_spec)
	local handle = Application.resource_package(package_spec.name)
	local ok_attach, ticket_or_err, attach_error = pcall(
		Native.filter_attach,
		handle,
		package_spec.name,
		package_spec.allowlist
	)
	if not ok_attach then
		Application.release_resource_package(handle)
		error(ticket_or_err)
	end
	if not ticket_or_err then
		Application.release_resource_package(handle)
		error("Failed to attach package filter for '" .. tostring(package_spec.name) .. "': " .. tostring(attach_error))
	end
	local lease = {
		name = package_spec.name,
		handle = handle,
		ticket = ticket_or_err,
		state = "loading",
	}
	local ok_load, load_err = pcall(ResourcePackage.load, handle)
	if not ok_load then
		-- Never release immediately: load may have queued native work before raising.
		-- Drain through the standard unload -> flush -> detach -> release pipeline.
		lease.state = "pending_unload"
		persistent.private_draining[#persistent.private_draining + 1] = lease
		pcall(begin_private_unload, lease)
		error(load_err)
	end
	return lease
end

local function poll_private_leases ()
	local pending_types = {}
	for type_id, entry in pairs(entries) do
		if entry.state == "loading" and #entry.private_leases > 0 then
			pending_types[#pending_types + 1] = type_id
		end
	end
	for _, type_id in ipairs(pending_types) do
		local entry = entries[type_id]
		if entry and entry.state == "loading" then
			for _, lease in ipairs(entry.private_leases) do
				if lease.state == "loading" then
					local info, poll_error = Native.filter_poll(lease.ticket)
					if not info then
						mod:error("Mechanization package filter poll failed for %s: %s", tostring(lease.name), tostring(poll_error))
						unload_entry(type_id, true, false)
						break
					end
					if info.state == Native.FILTER_STATE.FAILED then
						mod:error("Mechanization package filter failed for %s: %s", tostring(lease.name), tostring(info.error))
						unload_entry(type_id, true, false)
						break
					end
					if ResourcePackage.has_loaded(lease.handle) then
						ResourcePackage.flush(lease.handle, false)
						local final_info, final_error = Native.filter_poll(lease.ticket)
						if not final_info or final_info.state ~= Native.FILTER_STATE.APPLIED then
							mod:error(
								"Mechanization package filter did not apply cleanly for %s (state=%s, err=%s)",
								tostring(lease.name),
								tostring(final_info and final_info.state),
								tostring(final_info and final_info.error or final_error)
							)
							unload_entry(type_id, true, false)
							break
						end
						detach_ticket(lease)
						lease.state = "ready"
						entry.remaining = entry.remaining - 1
						check_entry_ready(type_id, entry)
					end
				end
			end
		end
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
		private_leases = {},
		remaining = #packages,
	}
	entries[type_id] = entry
	if #packages == 0 then
		entry.state = "ready"
		notify("ready", type_id)
		return true
	end
	local ok, err = pcall(function ()
		for _, package_spec in ipairs(packages) do
			if type(package_spec) == "table" then
				local lease = start_private_lease(package_spec)
				entry.private_leases[#entry.private_leases + 1] = lease
			else
				local id = Managers.package:load(package_spec, REFERENCE_NAME, function ()
					if entries[type_id] ~= entry then
						return
					end
					entry.remaining = entry.remaining - 1
					check_entry_ready(type_id, entry)
				end, true)
				entry.ids[#entry.ids + 1] = id
			end
		end
	end)
	if not ok then
		unload_entry(type_id, true, false)
		error(err)
	end
	return false
end

Resources.tick = function ()
	persistent.frame = persistent.frame + 1
	released_this_frame = false
	local next_batch = persistent.deferred[1]
	if next_batch and persistent.frame > next_batch.frame then
		local done, released_any = release_managed_ids(next_batch.ids)
		table.remove(persistent.deferred, 1)
		if not done then
			next_batch.frame = persistent.frame
			persistent.deferred[#persistent.deferred + 1] = next_batch
		end
		if released_any then
			released_this_frame = true
		end
	end
	step_private_draining(persistent.private_draining)
	poll_private_leases()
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
	local pending_types = {}
	for type_id in pairs(entries) do
		pending_types[#pending_types + 1] = type_id
	end
	if immediate then
		local notify_unloaded = {}
		local managed_batches = {}
		for _, type_id in ipairs(pending_types) do
			local entry = entries[type_id]
			if entry then
				entries[type_id] = nil
				if entry.state == "ready" and not silent then
					notify_unloaded[#notify_unloaded + 1] = type_id
				end
				if #entry.private_leases > 0 then
					for _, lease in ipairs(entry.private_leases) do
						persistent.private_draining[#persistent.private_draining + 1] = lease
					end
				end
				if #entry.ids > 0 then
					managed_batches[#managed_batches + 1] = entry.ids
				end
			end
		end
		for i = #persistent.deferred, 1, -1 do
			local batch = persistent.deferred[i]
			local done = release_managed_ids(batch.ids)
			if done then
				table.remove(persistent.deferred, i)
			end
		end
		for _, ids in ipairs(managed_batches) do
			local done = release_managed_ids(ids)
			if not done then
				persistent.deferred[#persistent.deferred + 1] = { ids = ids, frame = persistent.frame }
			end
		end
		for i = #persistent.private_draining, 1, -1 do
			local ok, done = pcall(finish_private_unload_sync, persistent.private_draining[i])
			if ok and done then
				table.remove(persistent.private_draining, i)
			end
		end
		for _, type_id in ipairs(notify_unloaded) do
			notify("unloaded", type_id)
		end
		return
	end
	for _, type_id in ipairs(pending_types) do
		local entry = entries[type_id]
		if entry then
			local defer = defer_ready and entry.state == "ready"
			unload_entry(type_id, silent, defer)
		end
	end
end

return Resources
