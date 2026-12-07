local mod = get_mod("Mechanization")
local Registry = mod.load_module("vehicles/registry")
local Native = mod.load_module("runtime/native")
local Resources = {}
local REFERENCE_NAME = "Mechanization"
local GRACE_PERIOD = 60
-- Defer package unloads past render-thread particle group destruction (command 4).
local UNLOAD_DEFER_FRAMES = 2
-- Vanilla FxSystem also attaches these tiny impact FX to player particle groups;
-- keep them loaded for the level world so mid-mission idle unloads cannot race them.
local SESSION_RETAINED_PACKAGES = {
	["content/fx/particles/impacts/weapons/lasgun/lasgun_impact_surface_bfg_player"] = true,
}
local entries = {}
local callbacks = {}
local persistent = mod:persistent_table("resources")
persistent.frame = persistent.frame or 0
persistent.deferred = persistent.deferred or {}
persistent.private_draining = persistent.private_draining or {}
persistent.derived_draining = persistent.derived_draining or {}
persistent.session_packages = persistent.session_packages or {}
local released_this_frame = false

local function is_live_level_world (world)
	return world ~= nil
		and Managers.world ~= nil
		and Managers.world:has_world("level_world")
		and Managers.world:world("level_world") == world
end

local function destroy_entry_particle_group (entry)
	if not entry.particle_group then
		return false
	end
	local world = entry.particle_world
	local group = entry.particle_group
	entry.particle_world = nil
	entry.particle_group = nil
	if is_live_level_world(world) then
		World.destroy_particle_group(world, group)
		return true
	end
	return false
end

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

local function enqueue_private_release (leases, defer_until)
	for _, lease in ipairs(leases) do
		if lease.handle then
			if defer_until then
				lease.state = "defer_unload"
				lease.defer_frame = defer_until
			elseif lease.state ~= "unloading" then
				lease.state = "pending_unload"
			end
			persistent.private_draining[#persistent.private_draining + 1] = lease
		elseif not detach_ticket(lease) then
			persistent.private_draining[#persistent.private_draining + 1] = lease
		end
	end
	if not defer_until then
		for _, lease in ipairs(leases) do
			if lease.handle and lease.state == "pending_unload" then
				pcall(begin_private_unload, lease)
			end
		end
	end
end

local function release_entry_packages (entry, defer_until)
	if #entry.private_leases > 0 then
		enqueue_private_release(entry.private_leases, defer_until)
	end
	if #entry.ids > 0 then
		if defer_until then
			persistent.deferred[#persistent.deferred + 1] = { ids = entry.ids, frame = defer_until }
		else
			local done = release_managed_ids(entry.ids)
			if not done then
				persistent.deferred[#persistent.deferred + 1] = { ids = entry.ids, frame = persistent.frame }
			end
		end
	end
end

local function release_session_packages (immediate)
	if not next(persistent.session_packages) then
		persistent.session_world = nil
		return
	end
	if not immediate and (next(entries) or is_live_level_world(persistent.session_world)) then
		return
	end
	local ids = {}
	for package_name, shared in pairs(persistent.session_packages) do
		if shared.id then
			ids[#ids + 1] = shared.id
		end
		persistent.session_packages[package_name] = nil
	end
	persistent.session_world = nil
	if #ids > 0 then
		local done, released_any = release_managed_ids(ids)
		if released_any then
			released_this_frame = true
		end
		if not done then
			persistent.deferred[#persistent.deferred + 1] = { ids = ids, frame = persistent.frame }
		end
	end
end

local function unload_entry (type_id, silent, defer)
	local entry = entries[type_id]
	if not entry then return end
	local was_ready = entry.state == "ready"
	local destroyed_particles = destroy_entry_particle_group(entry)
	local defer_until = destroyed_particles and (persistent.frame + UNLOAD_DEFER_FRAMES)
		or (defer and persistent.frame)
		or nil
	entries[type_id] = nil
	if entry.derived then
		-- Persist dependency leases until the derived unit and loader callbacks finish.
		entry.defer_frame = defer_until or -1
		persistent.derived_draining[#persistent.derived_draining + 1] = entry
	else
		release_entry_packages(entry, defer_until)
	end
	if was_ready and not silent then notify("unloaded", type_id) end
end

local function fail_entry (type_id)
	unload_entry(type_id, true, false)
	notify("failed", type_id)
end

local function step_derived_drain (entry, immediate)
	if entry.derived_started then
		local done, err = Native.unit_release(entry.derived.recipe, immediate)
		if not done then return false, err end
		entry.derived_started = nil
	end
	-- Block the next generation of this derived recipe until all dependency leases drain.
	for i = #entry.private_leases, 1, -1 do
		local lease = entry.private_leases[i]
		if immediate then
			finish_private_unload_sync(lease)
		else
			local _, did_release = step_single_private_drain(lease)
			if did_release then released_this_frame = true end
		end
		if not lease.handle and not lease.ticket then
			table.remove(entry.private_leases, i)
		end
	end
	local ids_done, did_release = release_managed_ids(entry.ids)
	if did_release then released_this_frame = true end
	return ids_done and #entry.private_leases == 0
end

local function step_derived_draining (immediate)
	for i = #persistent.derived_draining, 1, -1 do
		local entry = persistent.derived_draining[i]
		if immediate or persistent.frame > entry.defer_frame then
			local ok, done, err = pcall(step_derived_drain, entry, immediate)
			if ok and done then
				table.remove(persistent.derived_draining, i)
			elseif (not ok or err or immediate) and not entry.release_error then
				entry.release_error = true
				local recipe = entry.derived and entry.derived.recipe or "unknown"
				mod:error("Derived vehicle (%s) resource drain delayed: %s", tostring(recipe), tostring((ok and err) or (not ok and done) or "dependency release incomplete"))
			end
		end
	end
end

local function has_draining_recipe (recipe)
	for _, draining in ipairs(persistent.derived_draining) do
		if draining.derived and draining.derived.recipe == recipe then
			return true
		end
	end
	return false
end

local function check_entry_ready (type_id, entry)
	if entries[type_id] ~= entry or entry.state ~= "loading" then
		return
	end
	if entry.remaining == 0 then
		if entry.derived then
			local recipe = entry.derived.recipe
			if has_draining_recipe(recipe) then return end
			if not entry.derived_started then
				local ok, err = Native.unit_begin(recipe)
				if not ok then
					mod:error("Derived vehicle (%s) resource preparation failed: %s", tostring(recipe), tostring(err))
					fail_entry(type_id)
					return
				end
				entry.derived_started = true
			end
			local ready, err = Native.unit_poll(recipe)
			if ready == nil then
				mod:error("Derived vehicle (%s) resource loading failed: %s", tostring(recipe), tostring(err))
				fail_entry(type_id)
				return
			end
			if not ready then return end
		end
		entry.state = "ready"
		notify("ready", type_id)
	end
end

local function start_private_lease (package_spec, derived_entry)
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
		if derived_entry then
			derived_entry.private_leases[#derived_entry.private_leases + 1] = lease
		else
			persistent.private_draining[#persistent.private_draining + 1] = lease
			pcall(begin_private_unload, lease)
		end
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
						fail_entry(type_id)
						break
					end
					if info.state == Native.FILTER_STATE.FAILED then
						mod:error("Mechanization package filter failed for %s: %s", tostring(lease.name), tostring(info.error))
						fail_entry(type_id)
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
							fail_entry(type_id)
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
	-- Install before the stock prop loads. Native hooks and captured bytes survive Lua reloads.
	local ok, err = Native.unit_initialize()
	if not ok then mod:error("Derived vehicle source capture unavailable: %s", tostring(err)) end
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

Resources.particle_group = function (type_id, world)
	local entry = entries[type_id]
	if not entry or not is_live_level_world(world) then
		return nil
	end
	if entry.particle_group and entry.particle_world == world then
		return entry.particle_group
	end
	destroy_entry_particle_group(entry)
	entry.particle_group = World.create_particle_group(world)
	entry.particle_world = world
	return entry.particle_group
end

local function start_entry_load (type_id, entry)
	local packages = Registry.by_id[type_id].packages or {}
	entry.state = "loading"
	entry.remaining = #packages
	if #packages == 0 then
		check_entry_ready(type_id, entry)
		return entry.state == "ready"
	end
	local ok, err = pcall(function ()
		for _, package_spec in ipairs(packages) do
			if type(package_spec) == "table" then
				local lease = start_private_lease(package_spec, entry.derived and entry or nil)
				entry.private_leases[#entry.private_leases + 1] = lease
			elseif SESSION_RETAINED_PACKAGES[package_spec] then
				if Managers.world and Managers.world:has_world("level_world") then
					persistent.session_world = Managers.world:world("level_world")
				end
				local shared = persistent.session_packages[package_spec]
				if shared then
					if shared.loaded then
						entry.remaining = entry.remaining - 1
					else
						shared.waiters[#shared.waiters + 1] = { type_id = type_id, entry = entry }
					end
				else
					shared = { loaded = false, waiters = { { type_id = type_id, entry = entry } } }
					persistent.session_packages[package_spec] = shared
					local ok_load, id_or_err = pcall(Managers.package.load, Managers.package, package_spec, REFERENCE_NAME, function ()
						if persistent.session_packages[package_spec] ~= shared then
							return
						end
						shared.loaded = true
						local waiters = shared.waiters
						shared.waiters = nil
						if waiters then
							for _, waiter in ipairs(waiters) do
								if entries[waiter.type_id] == waiter.entry then
									waiter.entry.remaining = waiter.entry.remaining - 1
									check_entry_ready(waiter.type_id, waiter.entry)
								end
							end
						end
					end, true)
					if not ok_load then
						if persistent.session_packages[package_spec] == shared then
							persistent.session_packages[package_spec] = nil
						end
						error(id_or_err)
					end
					shared.id = id_or_err
				end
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
		fail_entry(type_id)
		error(err)
	end
	check_entry_ready(type_id, entry)
	return entry.state == "ready"
end

Resources.request = function (type_id)
	local vehicle_type = assert(Registry.by_id[type_id], "Unknown vehicle type: " .. tostring(type_id))
	local existing = entries[type_id]
	if existing then
		existing.idle_since = nil
		return existing.state == "ready"
	end
	local entry = {
		state = "waiting",
		ids = {},
		private_leases = {},
		derived = vehicle_type.derived,
	}
	entries[type_id] = entry
	if entry.derived and has_draining_recipe(entry.derived.recipe) then
		return false
	end
	return start_entry_load(type_id, entry)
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
	step_derived_draining(false)
	step_private_draining(persistent.private_draining)
	release_session_packages(false)
	for type_id, entry in pairs(entries) do
		if entry.state == "waiting" and not (entry.derived and has_draining_recipe(entry.derived.recipe)) then
			local ok, err = pcall(start_entry_load, type_id, entry)
			if not ok then
				if entries[type_id] then
					fail_entry(type_id)
				end
				mod:error("Derived vehicle (%s) dependency loading failed: %s", tostring(type_id), tostring(err))
			end
			break
		end
	end
	poll_private_leases()
	local prepared_types = {}
	for type_id, entry in pairs(entries) do
		if entry.derived and entry.state == "loading" and entry.remaining == 0 then
			prepared_types[#prepared_types + 1] = type_id
		end
	end
	for _, type_id in ipairs(prepared_types) do
		local entry = entries[type_id]
		if entry then check_entry_ready(type_id, entry) end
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
		elseif entry.state == "loading" or entry.state == "waiting" then
			if not entry.idle_since then
				entry.idle_since = clock
			elseif clock - entry.idle_since >= GRACE_PERIOD then
				unload_entry(type_id, true, false)
				return
			end
		end
	end
end

Resources.release_all = function (defer_ready, immediate)
	local pending_types = {}
	for type_id in pairs(entries) do
		pending_types[#pending_types + 1] = type_id
	end
	if immediate then
		local managed_batches = {}
		for _, type_id in ipairs(pending_types) do
			local entry = entries[type_id]
			if entry then
				destroy_entry_particle_group(entry)
				entries[type_id] = nil
				if entry.derived then
					entry.defer_frame = -1
					persistent.derived_draining[#persistent.derived_draining + 1] = entry
				else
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
		end
		step_derived_draining(true)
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
		release_session_packages(true)
		return
	end
	for _, type_id in ipairs(pending_types) do
		local entry = entries[type_id]
		if entry then
			local defer = defer_ready and entry.state == "ready"
			unload_entry(type_id, true, defer)
		end
	end
	release_session_packages(false)
end

return Resources
