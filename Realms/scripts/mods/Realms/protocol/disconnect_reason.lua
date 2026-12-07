local DisconnectReason = {}

DisconnectReason.CONNECTION_FAILED = "realms_connection_failed"
DisconnectReason.STEAM_CONNECTION_FAILED = "realms_steam_connection_failed"
DisconnectReason.EOS_CONNECTION_FAILED = "realms_eos_connection_failed"
DisconnectReason.CONNECTION_LOST = "realms_connection_lost"
DisconnectReason.SERVER_CLOSED = "realms_server_closed"
DisconnectReason.SERVER_LOCKED = "realms_server_private" -- Retain the protocol's existing wire value.
DisconnectReason.FRIEND_REQUIRED = "realms_friend_required"
DisconnectReason.INVITE_REQUIRED = "realms_invite_required"
DisconnectReason.SERVER_FULL = "realms_server_full"
DisconnectReason.PASSWORD_INCORRECT = "realms_password_incorrect"
DisconnectReason.PROTOCOL_MISMATCH = "realms_protocol_mismatch"
DisconnectReason.SOLOPLAY_VERSION_MISMATCH = "realms_soloplay_version_mismatch"
DisconnectReason.COMPAT_TAGS_MISSING = "realms_compat_tags_missing"
DisconnectReason.GAME_VERSION_MISMATCH = "realms_game_version_mismatch"
DisconnectReason.SERVER_CONTEXT_INVALID = "realms_server_context_invalid"
DisconnectReason.CLIENT_DATA_REJECTED = "realms_client_data_rejected"
DisconnectReason.SERVER_ERROR = "realms_server_error"
DisconnectReason.HOST_BOOT_FAILED = "realms_host_boot_failed"
DisconnectReason.LISTEN_PORT_UNAVAILABLE = "realms_listen_port_unavailable"
DisconnectReason.LISTEN_ENDPOINT_FAILED = "realms_listen_endpoint_failed"
DisconnectReason.KICKED_BY_HOST = "realms_kicked_by_host"

local LOCALIZATION_KEYS = {
	[DisconnectReason.CONNECTION_FAILED] = "loc_realms_connection_failed",
	[DisconnectReason.STEAM_CONNECTION_FAILED] = "loc_realms_steam_connection_failed",
	[DisconnectReason.EOS_CONNECTION_FAILED] = "loc_realms_eos_connection_failed",
	[DisconnectReason.CONNECTION_LOST] = "loc_realms_connection_lost",
	[DisconnectReason.SERVER_CLOSED] = "loc_realms_server_closed",
	[DisconnectReason.SERVER_LOCKED] = "loc_realms_server_locked",
	[DisconnectReason.FRIEND_REQUIRED] = "loc_realms_friend_required",
	[DisconnectReason.INVITE_REQUIRED] = "loc_realms_invite_required",
	[DisconnectReason.SERVER_FULL] = "loc_realms_server_full",
	[DisconnectReason.PASSWORD_INCORRECT] = "loc_realms_password_incorrect",
	[DisconnectReason.PROTOCOL_MISMATCH] = "loc_realms_protocol_mismatch",
	[DisconnectReason.SOLOPLAY_VERSION_MISMATCH] = "loc_realms_soloplay_version_mismatch",
	[DisconnectReason.COMPAT_TAGS_MISSING] = "loc_realms_compat_tags_missing",
	[DisconnectReason.GAME_VERSION_MISMATCH] = "loc_realms_game_version_mismatch",
	[DisconnectReason.SERVER_CONTEXT_INVALID] = "loc_realms_server_context_invalid",
	[DisconnectReason.CLIENT_DATA_REJECTED] = "loc_realms_client_data_rejected",
	[DisconnectReason.SERVER_ERROR] = "loc_realms_server_error",
	[DisconnectReason.HOST_BOOT_FAILED] = "loc_realms_host_boot_failed",
	[DisconnectReason.LISTEN_PORT_UNAVAILABLE] = "loc_realms_listen_port_unavailable",
	[DisconnectReason.LISTEN_ENDPOINT_FAILED] = "loc_realms_listen_endpoint_failed",
	[DisconnectReason.KICKED_BY_HOST] = "loc_realms_kicked_by_host",
}

function DisconnectReason.is_known(reason)
	return LOCALIZATION_KEYS[reason] ~= nil
end

function DisconnectReason.localization_key(reason, has_description_params)
	if reason == DisconnectReason.COMPAT_TAGS_MISSING and not has_description_params then
		return "loc_realms_compat_tags_missing_no_details"
	end
	if reason == DisconnectReason.SOLOPLAY_VERSION_MISMATCH and not has_description_params then
		return "loc_realms_soloplay_version_mismatch_no_details"
	end

	return LOCALIZATION_KEYS[reason]
end

return DisconnectReason
