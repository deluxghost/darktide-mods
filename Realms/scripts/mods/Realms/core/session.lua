local mod = get_mod("Realms")
local MissionTemplates = require("scripts/settings/mission/mission_templates")
local MultiplayerSession = require("scripts/managers/multiplayer/multiplayer_session")
local StateLoading = require("scripts/game_states/game/state_loading")
local ClientSessionBoot = mod:io_dofile("Realms/scripts/mods/Realms/session/client_session_boot")
local DisconnectReason = mod:io_dofile("Realms/scripts/mods/Realms/protocol/disconnect_reason")
local HostSessionBoot = mod:io_dofile("Realms/scripts/mods/Realms/session/host_session_boot")
local MechanismContext = mod:io_dofile("Realms/scripts/mods/Realms/protocol/mechanism_context")
local Native = mod:io_dofile("Realms/scripts/mods/Realms/runtime/native")
local RealmsConnectionError = mod:io_dofile("Realms/scripts/mods/Realms/errors/realms_connection_error")
local Preparation = mod._preparation
local GameplayControl = mod._gameplay_control
local ReusedHostSessionBoot = mod:io_dofile("Realms/scripts/mods/Realms/session/reused_host_session_boot")
local SessionControl = mod._session_control
local PreparationState = mod:io_dofile("Realms/scripts/mods/Realms/game_states/realms_preparation_state")
local SessionTicket = mod:io_dofile("Realms/scripts/mods/Realms/protocol/session_ticket")

local Session = {}
local state = mod:persistent_table("session_state")
local applying_deferred_mechanism_change = false
local pending_client_boot_options
local HUB_AND_SHOOTING_RANGE_GAME_MODES = {
	hub = true,
	hub_singleplay = true,
	prologue_hub = true,
	shooting_range = true,
}

-- Local mission launchers call reset and boot separately. Keep the host alive only when boot follows before the next update.
local pending_host_reset
local pending_local_boot
local reused_host_boot_pending_change = false
local reused_host_session_boot
local applying_explicit_session_reset = false

local function waiting_for_local_mission(session_boot)
	return pending_local_boot and pending_local_boot.session_boot == session_boot
end

local function current_connection()
	local connection_manager = Managers.connection

	return connection_manager and (connection_manager._connection_host or connection_manager._connection_client)
end

local function client_boot_in_progress()
	local multiplayer_session_manager = Managers.multiplayer_session
	local session_boot = multiplayer_session_manager and multiplayer_session_manager._session_boot

	return session_boot and session_boot.__class_name == "RealmsClientSessionBoot" or false
end

local function set_client_native_support(enabled)
	if state.client_native_support == enabled then
		return true
	end

	local changed, change_error = Native.set_client_ipv6_member_address_support(enabled)

	if not changed then
		return false, change_error
	end

	state.client_native_support = enabled

	return true
end

local function update_client_native_support()
	local needed = pending_client_boot_options ~= nil or client_boot_in_progress() or Session.is_active_client()
	local changed, change_error = set_client_native_support(needed)

	if not changed then
		mod:error("Failed updating native client support: %s", change_error)
	end
end

local function clear_client_join()
	pending_client_boot_options = nil
	state.client_join_in_progress = false
	state.client_mechanism_context = nil
	state.client_context_activated = false
end

local function accepted_client_context()
	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_client

	return connection and connection._realms_mechanism_context or state.client_mechanism_context
end

local function release_reused_host_session_boot()
	local session_boot = reused_host_session_boot

	if not session_boot then
		return
	end

	reused_host_session_boot = nil

	local manager = Managers.multiplayer_session

	if manager and manager._session_boot == session_boot then
		session_boot:delete()
		manager._session_boot = nil
	end
end

local function clear_transition_state()
	pending_local_boot = nil
	release_reused_host_session_boot()
	reused_host_boot_pending_change = false
	state.deferred_mission_transition = nil
	state.deferred_host_mechanism_change = nil
	state.queued_mission_transition = nil
	state.main_menu_transition = nil
	state.preparation_loading_requested = false
	state.host_preparation_loading = false
	state.host_preparation_no_level_ready = false
end

local function apply_pending_host_reset()
	local pending_reset = pending_host_reset

	if not pending_reset then
		return
	end

	pending_host_reset = nil
	pending_reset.original_reset(pending_reset.manager, pending_reset.reason)
end

local function reset_current_session(multiplayer_session_manager)
	pending_host_reset = nil
	applying_explicit_session_reset = true
	multiplayer_session_manager:reset("realms_switch_session")
	applying_explicit_session_reset = false
end

local function begin_client_boot(options)
	local multiplayer_session_manager = Managers.multiplayer_session
	local connection_manager = Managers.connection

	if not multiplayer_session_manager or not connection_manager or not connection_manager:client() then
		return false, mod:localize("error_multiplayer_unavailable")
	end
	if multiplayer_session_manager:is_booting_session() then
		return false, mod:localize("error_join_already_pending")
	end
	if current_connection() or multiplayer_session_manager:has_session() then
		return false, "The previous multiplayer session is still active"
	end

	clear_transition_state()
	state.client_join_in_progress = true
	state.client_context_activated = false

	local new_session = MultiplayerSession:new()

	multiplayer_session_manager._session_boot = ClientSessionBoot:new(new_session, {
		password = options.password,
		server_addresses = options.server_addresses,
		server_port = options.server_port,
		transport = options.transport,
		remote = options.remote,
		invite_code = options.invite_code,
		expected_room_id = options.expected_room_id,
		on_failed = function ()
			clear_client_join()
		end,
		on_cancelled = function ()
			clear_client_join()
		end,
	})
	state.client_mechanism_context = nil
	state.main_menu_transition = options.transition_to_loading and "realms_client" or nil

	return true
end

local function update_client_join()
	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_client
	local context = accepted_client_context()

	if connection
		and connection._realms_protocol == SessionTicket.PROTOCOL_VERSION
		and context
		and context.channel_id == connection:host_channel()
		and not state.client_context_activated
	then
		Preparation.client_boot_started()

		if not Preparation.client_context_received(context.mission_name, context.preparation_phase) then
			mod:error("Failed activating accepted preparation context")
			clear_client_join()
			Managers.multiplayer_session:leave("realms_invalid_preparation_context")

			return
		end

		state.client_context_activated = true
	end

	local multiplayer_session_manager = Managers.multiplayer_session
	local multiplayer_session = multiplayer_session_manager and multiplayer_session_manager._session

	if not state.client_join_in_progress
		or not state.client_context_activated
		or not multiplayer_session
		or multiplayer_session._realms_protocol ~= SessionTicket.PROTOCOL_VERSION
		or not multiplayer_session:has_joined_host()
	then
		return
	end

	state.client_join_in_progress = false
end

function Session.is_active()
	local connection = current_connection()

	return connection and connection._realms_protocol == SessionTicket.PROTOCOL_VERSION or false
end

function Session.is_active_host()
	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_host

	return connection and connection._realms_protocol == SessionTicket.PROTOCOL_VERSION or false
end

function Session.is_active_client()
	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_client

	return connection and connection._realms_protocol == SessionTicket.PROTOCOL_VERSION or false
end

function Session.max_members()
	local connection = current_connection()

	if Session.is_active_client() and state.remote_max_members then
		return state.remote_max_members
	end

	return connection and connection:max_members() or nil
end

function Session.configured_loadout_changes_allowed()
	if Session.is_active_host() then
		return mod:get("allow_in_mission_loadout_changes") == true
	end
	if Session.is_active_client() then
		return state.remote_loadout_changes_allowed == true
	end

	return false
end

function Session.is_hub_or_shooting_range()
	local game_mode = Managers.state and Managers.state.game_mode
	local game_mode_name = game_mode and game_mode:game_mode_name()

	return HUB_AND_SHOOTING_RANGE_GAME_MODES[game_mode_name] == true
end

function Session.loadout_changes_allowed()
	if not Session.is_active() then
		return false
	end

	return Session.is_hub_or_shooting_range() or Session.configured_loadout_changes_allowed()
end

function Session.room_visibility()
	if Session.is_active_client() then
		return state.remote_room_visibility or "locked"
	end

	return mod._admission.mode()
end

function Session.apply_remote_server_settings(max_members, loadout_changes_allowed, room_visibility)
	if not Session.is_active_client() then
		return false, "Realms server settings arrived without an active client session"
	end
	if type(max_members) ~= "number" or max_members % 1 ~= 0 or max_members < 2
		or max_members > assert(Native.maximum_host_members()) then
		return false, "Realms server sent an invalid player limit"
	end
	if type(loadout_changes_allowed) ~= "boolean" then
		return false, "Realms server sent an invalid loadout-change policy"
	end

	if room_visibility ~= "public" and room_visibility ~= "private" and room_visibility ~= "locked" then
		return false, "Realms server sent an invalid visibility policy"
	end

	state.remote_max_members = max_members
	state.remote_loadout_changes_allowed = loadout_changes_allowed
	state.remote_room_visibility = room_visibility

	return true
end

function Session.is_host_channel(channel_id)
	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_host

	return connection and connection._realms_protocol == SessionTicket.PROTOCOL_VERSION and connection:is_realms_channel(channel_id) or false
end

local function active_host_peer(peer_id)
	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_host

	if not peer_id or not connection or connection._realms_protocol ~= SessionTicket.PROTOCOL_VERSION then
		return
	end

	local channel_id = connection_manager:peer_to_channel(peer_id)

	if not channel_id or not connection:is_realms_channel(channel_id) or connection:connected_peers()[channel_id] ~= peer_id then
		return
	end

	return connection_manager
end

function Session.can_kick_peer(peer_id)
	return active_host_peer(peer_id) ~= nil
end

function Session.kick_peer(peer_id)
	local connection_manager = active_host_peer(peer_id)

	if not connection_manager then
		return false, "Player is no longer connected to this Realms session"
	end

	connection_manager:kick(peer_id, DisconnectReason.KICKED_BY_HOST)

	return true
end

local function clear_host_party_tracking()
	state.pending_official_party_id = nil
	state.official_party_session = nil
end

local function reset_host_party_tracking()
	clear_host_party_tracking()
end

local function update_official_party_transition()
	if not Session.is_active_host() then
		clear_host_party_tracking()

		return
	end

	if state.official_party_session then
		if state.official_party_session:is_dead() then
			state.official_party_session = nil
			mod:error(mod:localize("official_session_transition_failed"))
		end

		return
	end

	local session_manager = Managers.multiplayer_session

	if not session_manager or session_manager:is_leaving() or session_manager:is_booting_session() then
		return
	end

	local party_manager = Managers.party_immaterium
	local pending_party_id = state.pending_official_party_id

	if not pending_party_id or not party_manager or not party_manager:have_recieved_game_state() then
		return
	end

	local party_id = party_manager:party_id()

	if party_id ~= pending_party_id then
		return
	end

	state.pending_official_party_id = nil

	if not Managers.state.game_session then
		mod:info("Host is joining official party %s from preparation", party_id)
		local next_state = session_manager:find_available_session()

		if next_state ~= StateLoading then
			mod:error(mod:localize("official_session_transition_failed"))
		end

		return
	end

	if party_manager:game_session_in_progress() then
		mod:info("Host is joining the official game session for party %s", party_id)
		state.official_party_session = party_manager:join_game_session()
	else
		mod:info("Host is leaving for official party %s", party_id)
		session_manager:leave("leave_mission_stay_in_party")
	end
end

function Session.official_party_join_started(party_manager, join_parameter, is_reconnect)
	if not Session.is_active_host() or is_reconnect then
		return
	end

	if type(join_parameter) == "string" then
		join_parameter = party_manager:_parse_join_parameter_string(join_parameter)
	end

	local party_id = join_parameter and join_parameter.party_id

	if type(party_id) ~= "string" or party_id == "" or party_id == party_manager:party_id() then
		return
	end

	state.pending_official_party_id = party_id
	mod:info("Host requested official party %s", party_id)
end

local function should_host_local_mission(mission_name)
	if not mod:get("enable_server") then
		return false
	end

	local mission_template = MissionTemplates[mission_name]
	local game_mode_name = mission_template and mission_template.game_mode_name

	if game_mode_name == "training_grounds" then
		return false
	end
	if game_mode_name == "shooting_range" then
		return mod:get("enable_shooting_range_server")
	end
	if (mission_template and mission_template.is_hub) or HUB_AND_SHOOTING_RANGE_GAME_MODES[game_mode_name] then
		return mod:get("enable_hub_server")
	end

	return true
end

local function start_host_boot(manager, new_session, mission_name)
	local leaving_game_session = manager._session_boot.leaving_game_session

	Preparation.host_boot_started(mission_name)
	manager._session_boot:delete()
	manager._session_boot = HostSessionBoot:new(new_session, {
		accept_new_connections = mod._admission.mode() ~= "locked",
		listen_port = mod:get("listen_port") or "",
		max_members = mod:get("max_players"),
		mission_name = mission_name,
		on_fatal_error = Session.host_transport_failed,
		on_installed = Session.host_connection_installed,
		on_remote_connected = SessionControl.remote_connected,
		on_remote_disconnected = SessionControl.remote_disconnected,
		password = mod:get("server_password") or "",
	})
	manager._session_boot.leaving_game_session = leaving_game_session
end

function Session.replace_singleplayer_boot(manager, original_boot)
	local mission_name = state.pending_host_mission_name
	local reuse_host = Session.is_active_host() and manager._session ~= nil

	state.pending_host_mission_name = nil
	if not mod:get("enable_server") or (not reuse_host and not should_host_local_mission(mission_name)) then
		apply_pending_host_reset()

		reset_host_party_tracking()
		clear_transition_state()
		Preparation.stop()
		mod:echo(mod:localize("host_disabled"))

		return original_boot(manager)
	end

	local game_session_active = Managers.state and Managers.state.game_session ~= nil
	local defer_takeover = not mission_name

	if reuse_host then
		pending_host_reset = nil
		release_reused_host_session_boot()

		local leaving_game_session = Managers.state and Managers.state.game_session ~= nil
		local session_boot = ReusedHostSessionBoot:new(manager._session, leaving_game_session)

		manager._session_boot = session_boot
		reused_host_session_boot = session_boot
		reused_host_boot_pending_change = true
		if defer_takeover or not should_host_local_mission(mission_name) then
			pending_local_boot = {
				manager = manager,
				original_boot = original_boot,
				session_boot = session_boot,
				reuse_host = true,
			}
		end
		mod:info("Reusing the active Realms host for the next local mission")

		return manager._session
	end

	apply_pending_host_reset()
	local new_session = original_boot(manager)

	reset_host_party_tracking()
	clear_transition_state()

	if defer_takeover then
		-- Local launchers can supply the target mission before the original boot is installed.
		pending_local_boot = {
			manager = manager,
			session = new_session,
			session_boot = manager._session_boot,
			wait_for_target = game_session_active,
		}
	else
		start_host_boot(manager, new_session, mission_name)
	end

	return new_session
end

function Session.singleplayer_boot_state(session_boot, boot_state)
	-- An outgoing gameplay session must exit before a deferred target is installed.
	if boot_state == "ready" and waiting_for_local_mission(session_boot)
		and pending_local_boot.wait_for_target
		and (not Managers.state or not Managers.state.game_session) then
		return "waiting"
	end

	return boot_state
end

local function configure_local_mission(context)
	local pending = pending_local_boot
	local mission_name = context and context.mission_name

	if not pending or not mission_name then
		return
	end

	pending_local_boot = nil
	local manager = pending.manager

	if manager._session_boot ~= pending.session_boot then
		return
	end

	if should_host_local_mission(mission_name) then
		if not pending.reuse_host then
			start_host_boot(manager, pending.session, mission_name)
		end

		return
	end
	if not pending.reuse_host then
		Preparation.stop()

		return
	end
	if Managers.state and Managers.state.game_session then
		release_reused_host_session_boot()
		reused_host_boot_pending_change = false
		local queued, queue_error = Session.queue_mission_transition(mod, context)

		if queued then
			state.queued_mission_transition.singleplayer_boot = pending.original_boot
		else
			mod:error("Failed queueing the next local mission: %s", queue_error)
		end

		return true
	end

	reset_current_session(manager)
	reset_host_party_tracking()
	clear_transition_state()
	Preparation.stop()
	pending.original_boot(manager)
end

function Session.local_loading_started(params)
	local mission_name = params and params.mission_name

	if not mission_name then
		local mechanism = Managers.mechanism
		local mechanism_data = mechanism and mechanism:current_mechanism() and mechanism:mechanism_data()

		mission_name = mechanism_data and mechanism_data.mission_name
	end

	local manager = Managers.multiplayer_session

	if not mission_name or not manager then
		return
	end

	if pending_local_boot and manager._session_boot == pending_local_boot.session_boot then
		configure_local_mission({ mission_name = mission_name })

		return
	end
	if not should_host_local_mission(mission_name) then
		return
	end

	local connection = Managers.connection and Managers.connection._connection_host

	if not connection or connection.__class_name ~= "ConnectionSingleplayer"
		or manager:is_booting_session() or not manager:has_session()
		or (Managers.state and Managers.state.game_session) then
		return
	end

	mod:info("Promoting confirmed local loading for %s", mission_name)
	reset_current_session(manager)
	Session.prepare_local_mission(mission_name)
	manager:boot_singleplayer_session()
end

function Session.intercept_host_reset(manager, original_reset, reason)
	if not mod:get("enable_server") or applying_explicit_session_reset or not Session.is_active_host() or not manager._session then
		return false
	end
	if pending_host_reset then
		apply_pending_host_reset()

		return false
	end

	pending_host_reset = {
		manager = manager,
		original_reset = original_reset,
		reason = reason,
	}

	return true
end

function Session.flush_host_reset()
	apply_pending_host_reset()
end

function Session.prepare_local_mission(mission_name)
	state.pending_host_mission_name = mission_name
end

local function owner_name(owner_mod)
	if type(owner_mod) ~= "table"
		or type(owner_mod.get_name) ~= "function"
		or type(owner_mod.is_enabled) ~= "function"
		or type(owner_mod.pcall) ~= "function"
	then
		return nil, "Mission transition owner must be a DMF mod"
	end

	local name = owner_mod:get_name()

	if type(name) ~= "string" or name == "" then
		return nil, "Mission transition owner name is invalid"
	end

	return name
end

function Session.queue_mission_transition(owner_mod, mission_context)
	local mod_name, owner_error = owner_name(owner_mod)

	if not mod_name then
		return false, owner_error
	end
	if type(mission_context) ~= "table" then
		return false, "Mission transition context must be a table"
	end

	local mission_name = mission_context.mission_name
	local mission_template = type(mission_name) == "string" and MissionTemplates[mission_name]

	if not mission_template or type(mission_template.mechanism_name) ~= "string" then
		return false, "Mission transition context has an invalid mission name"
	end
	if not Session.is_active_host() then
		return false, "Mission transitions require an active Realms host"
	end

	local session_manager = Managers.multiplayer_session
	local mechanism_manager = Managers.mechanism
	local game_session = Managers.state and Managers.state.game_session
	local current_mechanism = mechanism_manager and mechanism_manager._mechanism

	if not session_manager or session_manager:is_leaving() or session_manager:is_booting_session() then
		return false, "The Realms session is already changing"
	end
	if not game_session or not current_mechanism or type(current_mechanism.client_exit_gameplay) ~= "function" then
		return false, "Mission transitions require an active gameplay session"
	end
	if state.queued_mission_transition or state.deferred_host_mechanism_change or state.main_menu_transition then
		return false, "A Realms mission transition is already pending"
	end

	state.queued_mission_transition = {
		context = table.clone(mission_context),
		mechanism_name = mission_template.mechanism_name,
		mission_name = mission_name,
	}
	mod:info("%s queued mission transition to %s", mod_name, mission_name)
	mechanism_manager:trigger_event("client_exit_gameplay")

	return true
end

function Session.intercept_host_mechanism_change(mechanism_name, context)
	if applying_deferred_mechanism_change then
		return false
	end
	if configure_local_mission(context) then
		return true
	end
	if not Session.is_active_host() then
		return false
	end
	if reused_host_boot_pending_change then
		release_reused_host_session_boot()
		reused_host_boot_pending_change = false
		state.pending_host_mission_name = nil

		local mission_name = type(context) == "table" and context.mission_name

		if not Managers.state or not Managers.state.game_session then
			clear_transition_state()
			Preparation.host_transition_started(mission_name)

			return false
		end

		local queued, queue_error = Session.queue_mission_transition(mod, context)

		if not queued then
			mod:error("Failed queueing the next local mission: %s", queue_error)
		end

		return true
	end
	if not Managers.state or not Managers.state.game_session then
		return false
	end
	if state.queued_mission_transition then
		return true
	end

	state.deferred_host_mechanism_change = {
		context = context,
		mechanism_name = mechanism_name,
	}
	mod:info("Deferred the host mechanism change until the current gameplay session exits")

	return true
end

function Session.intercept_host_all_players_ready()
	if state.queued_mission_transition then
		return true
	end

	local deferred_change = state.deferred_host_mechanism_change

	if not deferred_change then
		return false
	end

	deferred_change.all_players_ready = true

	return true
end

local function apply_deferred_host_mechanism_change()
	local deferred_change = state.deferred_host_mechanism_change

	if not deferred_change then
		return false
	end

	state.deferred_host_mechanism_change = nil
	applying_deferred_mechanism_change = true
	Managers.mechanism:change_mechanism(deferred_change.mechanism_name, deferred_change.context)
	applying_deferred_mechanism_change = false

	if deferred_change.all_players_ready then
		Managers.mechanism:trigger_event("all_players_ready")
	end

	return true
end

function Session.host_transport_failed(details)
	if not Session.is_active_host() then
		return
	end

	local connection = Managers.connection._connection_host

	connection:close_all_channels(DisconnectReason.SERVER_CLOSED)
	Managers.error:report_error(RealmsConnectionError:new("native", DisconnectReason.LISTEN_ENDPOINT_FAILED, details))
end

local function configure_host_preparation(mission_name)
	if Preparation.host_mechanism_configured(mission_name) and not state.preparation_loading_requested then
		state.main_menu_transition = "realms_host"
	end
end

local function apply_queued_mission_transition()
	local transition = state.queued_mission_transition

	if not transition then
		return false
	end

	state.queued_mission_transition = nil
	state.deferred_mission_transition = nil
	state.deferred_host_mechanism_change = nil
	state.main_menu_transition = nil
	state.preparation_loading_requested = false
	state.host_preparation_loading = false
	state.host_preparation_no_level_ready = false
	if transition.singleplayer_boot then
		local manager = Managers.multiplayer_session

		reset_current_session(manager)
		reset_host_party_tracking()
		clear_transition_state()
		Preparation.stop()
		transition.singleplayer_boot(manager)
	else
		Preparation.host_transition_started(transition.mission_name)
		configure_host_preparation(transition.mission_name)
	end
	applying_deferred_mechanism_change = true
	Managers.mechanism:change_mechanism(transition.mechanism_name, transition.context)
	applying_deferred_mechanism_change = false
	Managers.mechanism:trigger_event("all_players_ready")
	mod:info("Applied queued mission transition to %s", transition.mission_name)

	return true
end

local function host_preparation_loading_transition()
	state.preparation_loading_requested = true
	state.host_preparation_loading = true
	state.host_preparation_no_level_ready = false

	return StateLoading, {
		next_state = PreparationState,
	}
end

local function start_client(options)
	local password = options.password
	if pending_client_boot_options or client_boot_in_progress() then
		return false, mod:localize("error_join_already_pending")
	end

	local valid_password, password_error = SessionTicket.validate_password(password)

	if not valid_password then
		return false, mod:localize(password_error)
	end

	local multiplayer_session_manager = Managers.multiplayer_session
	local connection_manager = Managers.connection

	if not multiplayer_session_manager or not connection_manager then
		return false, mod:localize("error_multiplayer_unavailable")
	end
	if not connection_manager:client() then
		return false, mod:localize("error_connection_client_unavailable")
	end
	if multiplayer_session_manager:is_booting_session() then
		return false, mod:localize("error_join_already_pending")
	end

	if not options.transport then
		local resolved, resolve_error = Native.resolve_addresses(options.server_address)

		if not resolved then
			mod:info("Failed resolving server address %q: %s", options.server_address, resolve_error)

			return false, mod:localize("error_server_address_unresolved")
		end

		options.server_addresses = resolved
	end

	local game_session_active = Managers.state and Managers.state.game_session ~= nil

	options.transition_to_loading = not game_session_active
	state.remote_max_members = nil
	state.remote_room_visibility = nil
	state.remote_loadout_changes_allowed = nil
	local native_ready, native_error = set_client_native_support(true)

	if not native_ready then
		mod:error("Failed enabling native client support: %s", native_error)

		return false, mod:localize("client_boot_failed")
	end

	if game_session_active or current_connection() or multiplayer_session_manager:has_session() then
		pending_client_boot_options = options

		if game_session_active then
			Managers.mechanism:trigger_event("client_exit_gameplay")
		end

		return true
	end

	local started, start_error = begin_client_boot(options)

	if not started then
		set_client_native_support(false)

		return false, start_error
	end

	return true
end

function Session.start_client(server_address, server_port_text, password)
	if mod._eos.is_resolving() or mod._steam.is_pending() then
		return false, mod:localize("error_join_already_pending")
	end
	if type(server_address) ~= "string" or server_address == "" then
		return false, mod:localize("error_server_address_required")
	end

	local server_port = tonumber(server_port_text)

	if not server_port or server_port % 1 ~= 0 or server_port < 1 or server_port > 65535 then
		return false, mod:localize("error_server_port_invalid")
	end

	local options = {password = password, server_address = server_address, server_port = server_port}
	local started, start_error = start_client(options)

	return started, start_error, started and options.server_addresses[1] or nil
end

function Session.start_steam_client(steam_id, password, expected_room_id)
	return start_client({transport = "steam", remote = steam_id, password = password or "", expected_room_id = expected_room_id})
end

function Session.start_eos_client(remote_id, password, invite_code, expected_room_id)
	return start_client({transport = "eos", remote = remote_id, password = password or "", invite_code = invite_code, expected_room_id = expected_room_id})
end

function Session.is_joining()
	return pending_client_boot_options ~= nil or client_boot_in_progress()
end

function Session.update()
	apply_pending_host_reset()
	if pending_local_boot and pending_local_boot.manager._session_boot ~= pending_local_boot.session_boot then
		pending_local_boot = nil
	end
	if pending_client_boot_options and (not Managers.state or not Managers.state.game_session) then
		local multiplayer_session_manager = Managers.multiplayer_session

		if current_connection() or multiplayer_session_manager:has_session() then
			reset_current_session(multiplayer_session_manager)
		elseif not multiplayer_session_manager:is_booting_session() then
			local options = pending_client_boot_options

			pending_client_boot_options = nil

			local started, start_error = begin_client_boot(options)

			if not started then
				clear_client_join()
				set_client_native_support(false)
				mod:error("Failed starting deferred Realms client boot: %s", start_error)
			end
		end
	end

	if reused_host_session_boot and not waiting_for_local_mission(reused_host_session_boot)
		and (not Managers.state or not Managers.state.game_session) then
		release_reused_host_session_boot()
	end

	Preparation.update()

	update_official_party_transition()
	update_client_join()
	update_client_native_support()
end

function Session.client_mechanism_context(channel_id, mechanism_name)
	if not Session.is_active_client() and not client_boot_in_progress() then
		return nil
	end

	local saved = accepted_client_context()

	if saved and saved.channel_id ~= channel_id then
		return nil
	end
	if not saved then
		if mechanism_name == "onboarding" then
			return false, "Realms host did not provide onboarding mission context"
		end

		return nil
	end

	if saved.mechanism_name ~= mechanism_name then
		return false, "Realms host mechanism context does not match rpc_set_mechanism"
	end

	local mission_name = saved.mission_name
	local mission_settings = MissionTemplates[mission_name]

	if not mission_settings or mission_settings.mechanism_name ~= mechanism_name then
		return false, "Realms mission does not match the host mechanism"
	end

	if mechanism_name ~= "onboarding" then
		return nil
	end

	return {
		mission_name = mission_name,
		server_channel = channel_id,
	}
end

function Session.capture_mechanism_reply(channel_id, mechanism_matched, reply_data)
	if not Session.is_active_client() and not client_boot_in_progress() then
		return true
	end

	local multiplayer_session_manager = Managers.multiplayer_session
	local session_boot = multiplayer_session_manager and multiplayer_session_manager._session_boot

	if not session_boot or session_boot.__class_name ~= "RealmsClientSessionBoot" then
		return false, "Realms client received session context outside client boot"
	end

	local context, context_error = MechanismContext.decode_reply(mechanism_matched, reply_data)

	if context == false then
		session_boot:admission_rejected(context_error, DisconnectReason.SERVER_CONTEXT_INVALID)

		return false, context_error
	end

	context.channel_id = channel_id
	local accepted, admission_error = session_boot:admission_accepted(context)
	if not accepted then
		return false, admission_error
	end
	state.client_mechanism_context = context

	return true
end

function Session.route_mechanism_transition(next_state, state_context)
	local game_session = Managers.state and Managers.state.game_session
	if pending_client_boot_options and game_session then
		return StateLoading, {}
	end

	if state.queued_mission_transition then
		if game_session then
			return next_state or StateLoading, state_context or {}
		end

		apply_queued_mission_transition()

		if state.main_menu_transition == "realms_host" then
			state.main_menu_transition = nil

			return host_preparation_loading_transition()
		end
	end

	if state.deferred_host_mechanism_change then
		if game_session then
			return next_state or StateLoading, state_context or {}
		end

		apply_deferred_host_mechanism_change()

		if state.main_menu_transition == "realms_host" then
			state.main_menu_transition = nil

			return host_preparation_loading_transition()
		end
	end

	if state.main_menu_transition == "realms_host" and Preparation.is_waiting() and not state.preparation_loading_requested then
		state.main_menu_transition = nil

		return host_preparation_loading_transition()
	end

	if not next_state or not Preparation.is_waiting() or state.preparation_loading_requested then
		return next_state, state_context
	end
	if next_state ~= StateLoading then
		mod:error("Expected the prepared mission transition to enter StateLoading, got %s", tostring(next_state))
		Managers.multiplayer_session:leave("realms_invalid_preparation_transition")

		return nil
	end
	-- Leaving existing gameplay emits an empty StateLoading before the new mission transition.
	if type(state_context) ~= "table" or not state_context.mission_name then
		return next_state, state_context
	end

	if state.main_menu_transition == "realms_host" then
		state.main_menu_transition = nil
	end

	state.deferred_mission_transition = {
		next_state = next_state,
		state_context = state_context,
	}
	state.preparation_loading_requested = true

	state.host_preparation_loading = Preparation.role() == "host"
	state.host_preparation_no_level_ready = false
	mod:info("Routing the prepared mission through RealmsPreparationState")

	return StateLoading, {
		next_state = PreparationState,
	}
end

function Session.client_mission_transition_started(mission_name)
	state.deferred_mission_transition = nil
	state.main_menu_transition = nil
	state.preparation_loading_requested = false
	state.host_preparation_loading = false
	state.host_preparation_no_level_ready = false

	local mission_template = MissionTemplates[mission_name]
	local context = accepted_client_context()

	if mission_template and context then
		context.mechanism_name = mission_template.mechanism_name
		context.mission_name = mission_name
	end
end

function Session.official_session_boot_started()
	mod._eos.cancel_pending_join()
	mod._steam.cancel_pending_join()
	pending_client_boot_options = nil

	if not Preparation.is_waiting() or Managers.state.game_session then
		return
	end

	state.main_menu_transition = "official"
end

function Session.poll_main_menu_transition()
	apply_deferred_host_mechanism_change()

	if not state.main_menu_transition then
		return nil
	end

	local transition = state.main_menu_transition

	state.main_menu_transition = nil
	mod:info("%s is entering StateLoading", transition == "realms_client" and "Client" or transition == "realms_host" and "Host" or "Official session")

	if transition == "realms_host" then
		return host_preparation_loading_transition()
	end

	return StateLoading, {}
end

function Session.preparation_no_level_started()
	if not state.host_preparation_loading or not Managers.loading:is_host() then
		return false
	end

	state.host_preparation_no_level_ready = true

	return true
end

function Session.preparation_load_finished()
	return state.host_preparation_loading and state.host_preparation_no_level_ready
end

function Session.preparation_state_entered()
	state.host_preparation_loading = false
	state.host_preparation_no_level_ready = false
end

function Session.poll_preparation_transition()
	if state.main_menu_transition then
		return Session.poll_main_menu_transition()
	end

	if Preparation.phase() == "waiting" then
		return nil
	end

	local next_state, state_context = Managers.mechanism:wanted_transition()

	if next_state then
		state.deferred_mission_transition = nil

		return next_state, state_context
	end
	if Preparation.is_started() and state.deferred_mission_transition then
		local transition = state.deferred_mission_transition

		state.deferred_mission_transition = nil

		return transition.next_state, transition.state_context
	end

	return nil
end

local function host_mechanism_data()
	local mechanism_manager = Managers.mechanism

	if not mechanism_manager or type(mechanism_manager:mechanism_name()) ~= "string" then
		return nil
	end

	return mechanism_manager:mechanism_data()
end

local function sync_host_mechanism(mechanism_data)
	if not Session.is_active_host() then
		return
	end

	local connection = Managers.connection._connection_host
	local context, context_error = MechanismContext.host_context()

	if not context then
		mod:info("%s", context_error)

		return
	end

	connection:set_mission_name(mechanism_data and mechanism_data.mission_name)
end

function Session.host_connection_installed()
	if state.deferred_host_mechanism_change or Preparation.phase() == "host_booting" then
		return
	end

	sync_host_mechanism(host_mechanism_data())
end

function Session.host_mechanism_changed()
	if state.deferred_host_mechanism_change then
		return
	end

	local mechanism_data = host_mechanism_data()

	configure_host_preparation(mechanism_data and mechanism_data.mission_name)
	sync_host_mechanism(mechanism_data)
end

function Session.apply_settings()
	local password = mod:get("server_password") or ""
	local valid_password, password_error = SessionTicket.validate_password(password)

	if not valid_password then
		return false, mod:localize(password_error)
	end

	local connection_manager = Managers.connection
	local connection = connection_manager and connection_manager._connection_host

	if not connection or connection._realms_protocol ~= SessionTicket.PROTOCOL_VERSION then
		return true
	end

	local applied, apply_error = connection:set_admission_policy(mod._admission.mode() ~= "locked", mod:get("max_players"), password)

	if not applied then
		return false, apply_error
	end

	Preparation.server_settings_changed()
	GameplayControl.broadcast_server_settings()

	return true
end

function Session.leave()
	if not Session.is_active() then
		return false
	end

	local connection = current_connection()

	if Session.is_active_host() and connection and connection.close_all_channels then
		connection:close_all_channels(DisconnectReason.SERVER_CLOSED)
	end

	clear_client_join()
	pending_host_reset = nil
	clear_transition_state()
	state.remote_max_members = nil
	state.remote_room_visibility = nil
	state.remote_loadout_changes_allowed = nil
	Managers.multiplayer_session:leave("realms_disconnect")

	return true
end

local function append_lines(lines, extra)
	for i = 1, #extra do
		lines[#lines + 1] = extra[i]
	end
end

function Session.status_lines(latency)
	local lines = {"Realms status"}
	local connection = current_connection()

	if Session.is_active_host() then
		lines[2] = string.format("role=host mission=%s udp=%d max_players=%d visibility=%s", connection:mission_name() or "none", connection:local_port(), connection:max_members(), mod._admission.mode())
	elseif Session.is_active_client() then
		lines[2] = string.format("role=client transport=%s host_channel=%s", connection._realms_transport or "ip", tostring(connection:host_channel()))
	else
		lines[2] = "role=none"
	end

	append_lines(lines, mod._steam.status_lines())
	append_lines(lines, mod._eos.status_lines())

	if Session.is_active() then
		append_lines(lines, latency.status_lines(connection))
	end
	if Session.is_active_host() then
		append_lines(lines, connection:status_lines())
	end

	return lines
end

return Session
