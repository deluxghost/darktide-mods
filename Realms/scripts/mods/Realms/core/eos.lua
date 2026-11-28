local mod = get_mod("Realms")
local NativeEos = mod:io_dofile("Realms/scripts/mods/Realms/runtime/eos")
local StatusFormat = mod:io_dofile("Realms/scripts/mods/Realms/core/status_format")
local Directory = mod:io_dofile("Realms/scripts/mods/Realms/core/room_directory")
local RoomSearch = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_search")
local DisconnectReason = mod:io_dofile("Realms/scripts/mods/Realms/protocol/disconnect_reason")
local EVENT_TYPES = NativeEos.EVENT_TYPES
local STATES = NativeEos.STATES

-- Cross-platform play through Epic Online Services. Opt-in: nothing touches EOS until the
-- crossplay setting is enabled. Invite lookup and public discovery use independent lobby records.
local Eos = {}
local SETTING_ID = "enable_crossplay"
local SEARCH_TIMEOUT = 30
local MAX_SEARCH_RESULTS = 200 -- EOS_LOBBY_MAX_SEARCH_RESULTS; eos_api.h checks against the official SDK.
local MAX_REQUEST_ID = 4294967295
local Session
local running = false
local ready = false
local host_connection
local host_failed
local host_code
local invites_open = false
local pending_resolve
local pending_target
local client_owned = false
local pending_room_search
local search_state = mod:persistent_table("room_search_state")
local lifecycle = mod:persistent_table("eos_lifecycle")
local last_advertisement
local last_publicly_listed
local last_advertisement_error
local advertisement_checked_at = -math.huge

local function next_request_id()
	local last_id = search_state.next_id or 0

	if last_id >= MAX_REQUEST_ID then
		return nil, "Realms EOS search request IDs are exhausted. Restart the game."
	end

	search_state.next_id = last_id + 1

	return search_state.next_id
end

local function take_pending_join()
	local lookup = pending_resolve
	local request = lookup or pending_target

	pending_resolve = nil
	pending_target = nil

	if lookup then
		NativeEos.cancel_search(lookup.id)
	end

	return request
end

local function finish_room_search(rooms, message, cancel)
	local request = pending_room_search
	pending_room_search = nil

	if request then
		if cancel then
			NativeEos.cancel_search(request.id)
		end

		local success, callback_error = pcall(request.callback, rooms, message)

		if not success then
			mod:error("Realms room search callback failed: %s", callback_error)
		end
	end
end

local function client_boot()
	local manager = Managers.multiplayer_session
	local boot = manager and manager._session_boot

	return boot and boot.__class_name == "RealmsClientSessionBoot" and boot or nil
end

local function display_name()
	local player = Managers.player and Managers.player:local_player_safe(1)
	local name = player and player:name()

	return type(name) == "string" and name ~= "" and name or "Realms"
end

-- The caller's report callback shows the failure when it still can. Otherwise it becomes a notification.
local function join_failed(request, message)
	if not (request.report and request.report(message)) then
		mod:notify("%s", message)
	end
end

local function stop_host()
	local had_search = host_connection ~= nil and pending_room_search ~= nil

	if host_connection and not host_failed then
		NativeEos.stop_host()
	end

	host_connection = nil
	host_failed = false
	invites_open = false
	host_code = nil
	last_advertisement = nil
	last_publicly_listed = nil
	last_advertisement_error = nil
	advertisement_checked_at = -math.huge

	if had_search then
		finish_room_search(nil, "Realms host session changed", true)
	end
end

local function start()
	if running then
		return true
	end

	local available, available_error = NativeEos.available()

	if not available then
		return false, available_error
	end

	local started, start_error = NativeEos.start(display_name())

	if not started then
		return false, start_error
	end

	running = true
	-- The runtime can outlive a DMF reload; an idempotent start does not repeat login events.
	local status = NativeEos.status()
	ready = status and status.state == STATES.ready or false

	return true
end

local function stop(is_exiting)
	if not running then
		if is_exiting then
			NativeEos.stop(true)
		end

		return
	end

	running = false
	ready = false
	take_pending_join()
	finish_room_search(nil, "EOS stopped", true)
	stop_host()
	NativeEos.stop(is_exiting)
	client_owned = false
end

function Eos.enabled()
	return mod:get(SETTING_ID) == true
end

function Eos.is_ready()
	return ready
end

-- Invite code of the hosted session, or nil while unavailable.
function Eos.host_code()
	return host_connection and not host_failed and invites_open and host_code or nil
end

-- Starts joining by invite code. Returns false and a localized error when it cannot begin.
-- report(message) is called on failure and returns true when it displayed the message itself.
function Eos.join(code_text, password, report)
	if not Eos.enabled() then
		return false, mod:localize("eos_disabled")
	end
	if not ready then
		return false, mod:localize("eos_not_ready")
	end

	local code = NativeEos.normalize_code(code_text)

	if not code then
		return false, mod:localize("eos_code_invalid")
	end
	if code == Eos.host_code() then
		return false, mod:localize("steam_join_self")
	end
	if pending_resolve or pending_target or Session.is_joining() or mod._steam.is_pending() then
		return false, mod:localize("error_join_already_pending")
	end

	local request_id, id_error = next_request_id()

	if not request_id then
		return false, id_error
	end

	local resolving, resolve_error = NativeEos.resolve_code(request_id, code)

	if not resolving then
		return false, resolve_error
	end

	pending_resolve = {
		id = request_id,
		started_at = Managers.time:time("main"),
		code = code,
		password = password or "",
		report = report,
	}

	return true
end

function Eos.search_rooms(callback, max_results, filters)
	if type(callback) ~= "function" then
		return false, "Realms room search requires a callback"
	end
	if not Eos.enabled() or not ready then
		return false, mod:localize("eos_not_ready")
	end
	if pending_room_search then
		return false, "Realms room search is already pending"
	end

	if max_results == nil then
		max_results = 100
	end

	if type(max_results) ~= "number" or max_results % 1 ~= 0 or max_results < 1 or max_results > MAX_SEARCH_RESULTS then
		return false, "Realms room search limit must be between 1 and 200"
	end

	local encoded, filter_error = RoomSearch.encode(filters)

	if not encoded then
		return false, filter_error
	end

	local request_id, id_error = next_request_id()

	if not request_id then
		return false, id_error
	end

	local started, search_error = NativeEos.search_rooms(request_id, max_results, encoded)

	if not started then
		return false, search_error
	end

	pending_room_search = {id = request_id, callback = callback, started_at = Managers.time:time("main")}

	return true, request_id
end

function Eos.cancel_room_search(request_id)
	if not pending_room_search or pending_room_search.id ~= request_id then
		return false
	end
	pending_room_search = nil
	NativeEos.cancel_search(request_id)
	return true
end

function Eos.join_room(room, password, prefer_steam)
	if not Eos.enabled() or not ready then
		return false, mod:localize("eos_not_ready")
	end
	if type(room) ~= "table" or type(room.remote) ~= "string" then
		return false, "Realms room data is invalid"
	end
	if room.remote == search_state.local_id
		or host_connection and room.room_id == host_connection:host() .. ":" .. tostring(host_connection:session_seed()) then
		return false, mod:localize("steam_join_self")
	end
	if not room.joinable then
		return false, "Realms room is not currently accepting players"
	end
	if pending_resolve or pending_target or Session.is_joining() or mod._steam.is_pending() then
		return false, mod:localize("error_join_already_pending")
	end
	if Directory.protocol_mismatch(room) then
		return false, Localize(DisconnectReason.localization_key(DisconnectReason.PROTOCOL_MISMATCH))
	end
	if prefer_steam ~= false and room.steam_id and mod._steam.available() then
		return mod._steam.join(room.steam_id, password, room.room_id)
	end

	-- A public listing never supplies the room's invite code.
	local started, join_error = Session.start_eos_client(room.remote, password, nil, room.room_id)

	if started then
		client_owned = true
	end

	return started, join_error
end

function Eos.is_resolving()
	return pending_resolve ~= nil or pending_target ~= nil
end

function Eos.cancel_pending_join()
	take_pending_join()
end

local function handle_event(event)
	local kind = event.type

	if kind == EVENT_TYPES.login_succeeded then
		search_state.local_id = event.remote
		ready = true
		mod:info("EOS signed in as %s", event.remote)
	elseif kind == EVENT_TYPES.login_failed then
		ready = false
		mod:warning("EOS sign-in failed code=%d: %s", event.code, event.message)
	elseif kind == EVENT_TYPES.host_code then
		if host_connection and not host_failed and invites_open then
			mod:info("EOS invite lookup is ready")
			host_code = event.text
		end
	elseif kind == EVENT_TYPES.host_code_failed then
		host_code = nil
		mod:warning("EOS invite code could not be published code=%d: %s", event.code, event.message)
	elseif kind == EVENT_TYPES.code_resolved or kind == EVENT_TYPES.code_failed then
		local request = pending_resolve

		if not request or tonumber(event.text) ~= request.id then
			return
		end

		pending_resolve = nil

		if kind == EVENT_TYPES.code_failed then
			if event.code == NativeEos.CODE_ERRORS.not_found then
				join_failed(request, mod:localize("eos_code_not_found"))
			else
				mod:warning("EOS invite code lookup failed: %s", event.message)
				join_failed(request, mod:localize("eos_code_lookup_failed"))
			end

			return
		end
		pending_target = {
			remote = event.remote,
			invite_code = request.code,
			password = request.password,
			report = request.report,
		}
	elseif kind == EVENT_TYPES.rooms_found or kind == EVENT_TYPES.rooms_failed then
		local request = pending_room_search

		if not request or tonumber(event.text) ~= request.id then
			return
		end
		if kind == EVENT_TYPES.rooms_failed then
			finish_room_search(nil, event.message)

			return
		end

		local rooms = {}

		for index = 0, event.code - 1 do
			local result, read_error = NativeEos.read_room(request.id, index)
			local room, decode_error

			if result then
				room, decode_error = Directory.decode(result.remote, result.payload)
			end
			if room then
				rooms[#rooms + 1] = room
			else
				mod:warning("Ignoring invalid Realms room metadata: %s", read_error or decode_error)
			end
		end

		finish_room_search(rooms)
	elseif kind == EVENT_TYPES.host_error then
		mod:warning("EOS host transport error code=%d: %s", event.code, event.message)
	elseif kind == EVENT_TYPES.log then
		mod:info("EOS [%s] %s", event.text, event.message)
	else
		local boot = client_boot()

		if boot then
			boot:transport_event("eos", event)
		elseif kind == EVENT_TYPES.client_error then
			mod:info("EOS client transport closed code=%d: %s", event.code, event.message)
		end
	end
end

local function update_advertisement(force)
	if not host_connection or host_failed then
		return
	end

	local now = Managers.time:time("main")

	if not force and now - advertisement_checked_at < 1 then
		return
	end
	advertisement_checked_at = now

	local publicly_listed = Eos.enabled() and mod._admission.mode() == "public"
	local payload, payload_error = ""

	if publicly_listed then
		payload, payload_error = Directory.snapshot(host_connection)

		if not payload then
			publicly_listed = false
			payload = ""
		end
	end
	if payload_error ~= last_advertisement_error then
		last_advertisement_error = payload_error

		if payload_error then
			mod:warning("Realms public advertisement unavailable: %s", payload_error)
		end
	end
	if payload == last_advertisement and publicly_listed == last_publicly_listed then
		return
	end

	local accepted, advertisement_error = NativeEos.set_room_advertisement(publicly_listed, payload)

	if accepted then
		last_advertisement = payload
		last_publicly_listed = publicly_listed
	else
		mod:warning("Could not update Realms room advertisement: %s", advertisement_error)
	end
end

local function update_host(enabled, force)
	local connection = ready and Session.is_active_host() and Managers.connection._connection_host or nil

	if connection ~= host_connection then
		stop_host()

		if connection and enabled then
			host_connection = connection
			local started, start_error = NativeEos.start_host(connection:password_required())

			if started then
				invites_open = nil -- Apply the current mode before enabling native lobby records.
			else
				host_failed = true
				mod:warning("EOS listener could not start: %s", start_error)
			end
		end
	end
	if not host_connection or host_failed then
		return
	end

	local open = enabled and mod._admission.mode() ~= "locked"

	if invites_open ~= open then
		invites_open = open
		NativeEos.set_invites_open(open)

		if not open then
			host_code = nil
		end
	end

	update_advertisement(force)
end

local function is_eos_client()
	local connection_client = Session.is_active_client() and Managers.connection._connection_client

	return connection_client and connection_client._realms_transport == "eos" or false
end

-- True while the current Realms session still depends on EOS, so stopping it would drop players.
local function in_use()
	if is_eos_client() or client_owned and Session.is_joining() then
		return true
	end
	if host_connection and not host_failed then
		return NativeEos.connection_count() > 0
	end

	return false
end

local function update_client()
	if pending_target and Managers.ui and Managers.multiplayer_session and Managers.connection
		and not Managers.multiplayer_session:is_booting_session() then
		local player = Managers.player and Managers.player:local_player_safe(1)

		if player and player:profile() then
			local target = pending_target

			pending_target = nil

			local started, start_error = Session.start_eos_client(target.remote, target.password, target.invite_code)

			if started then
				client_owned = true
			else
				join_failed(target, start_error)
			end
		end
	end

	if client_owned and not Session.is_joining() and not is_eos_client() then
		NativeEos.disconnect()
		client_owned = false
	end
end

function Eos.update()
	-- Disabled EOS can still be carrying existing peers. Preserve that ownership across reload.
	if not running and lifecycle.running then
		local status = NativeEos.status()
		running = status and status.state ~= STATES.stopped or false
		ready = status and status.state == STATES.ready or false
		host_connection = lifecycle.host_connection
		host_failed = lifecycle.host_failed
		host_code = lifecycle.host_code
		invites_open = lifecycle.invites_open == true
		client_owned = lifecycle.client_owned == true
		lifecycle.running = nil
		lifecycle.host_connection = nil
		lifecycle.host_code = nil
	end

	local enabled = Eos.enabled()

	if enabled and not running then
		local started, start_error = start()

		if not started then
			-- Stay disabled until the setting changes again rather than retrying every frame.
			mod:set(SETTING_ID, false)
			mod:warning("Cross-platform play is unavailable: %s", start_error)

			return
		end
	end
	if not running then
		return
	end
	if not enabled then
		local request = take_pending_join()
		local message = mod:localize("eos_disabled")

		finish_room_search(nil, message, true)

		if request then
			join_failed(request, message)
		end
	elseif pending_resolve and Managers.time:time("main") - pending_resolve.started_at >= SEARCH_TIMEOUT then
		join_failed(take_pending_join(), "Realms invite lookup timed out")
	end

	while true do
		local event, event_error = NativeEos.poll_event()

		if not event then
			if event_error then
				mod:error("EOS event polling failed: %s", event_error)
			end

			break
		end

		handle_event(event)
	end

	if pending_room_search and Managers.time:time("main") - pending_room_search.started_at >= SEARCH_TIMEOUT then
		finish_room_search(nil, "Realms room search timed out", true)
	end

	update_host(enabled)
	update_client()

	if not enabled and not in_use() then
		stop(false)
	end
end

function Eos.settings_changed()
	if running and host_connection and not host_failed then
		NativeEos.password_changed(host_connection:password_required())
		update_host(Eos.enabled(), true)
	end
end

function Eos.shutdown(is_exiting)
	if is_exiting then
		stop(true)
	else
		-- Do not tear down established EOS peers during DMF reload. Retire Lua callbacks first.
		lifecycle.running = running
		lifecycle.host_connection = host_connection
		lifecycle.host_failed = host_failed
		lifecycle.host_code = host_code
		lifecycle.invites_open = invites_open
		lifecycle.client_owned = client_owned
		ready = false
		take_pending_join()
		finish_room_search(nil, "Realms reloaded", true)
	end
end

function Eos.install(session)
	Session = session
end

local NAT_TYPES = {
	[0] = "unknown",
	"open",
	"moderate",
	"strict",
}
local NETWORK_TYPES = {
	[-1] = "none",
	[0] = "none",
	"direct",
	"relay",
}

function Eos.status_lines()
	if not running then
		return {"eos=disabled"}
	end

	local status, status_error = NativeEos.status()

	if not status then
		return {"eos_error=" .. status_error}
	end

	local state_name = "unknown"

	for name, value in pairs(STATES) do
		if value == status.state then
			state_name = name
		end
	end

	-- The invite code is left out because status output may be on stream.
	local path = NETWORK_TYPES[status.client_network_type] or tostring(status.client_network_type)

	return {
		string.format("eos=%s nat=%s invites=%s connections=%d%s sent=%s received=%s drops=%d fragmented=%d", state_name, NAT_TYPES[status.nat_type] or tostring(status.nat_type), status.hosting and "open" or "closed", status.connections, path ~= "none" and " path=" .. path or "", StatusFormat.bytes(status.sent_bytes), StatusFormat.bytes(status.received_bytes), status.dropped_datagrams, status.fragmented_datagrams),
	}
end

return Eos
