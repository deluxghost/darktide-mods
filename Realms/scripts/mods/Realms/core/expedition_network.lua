local mod = get_mod("Realms")
local ScriptCJson = require("scripts/foundation/utilities/script_cjson")
local DisconnectReason = mod:io_dofile("Realms/scripts/mods/Realms/protocol/disconnect_reason")
local RealmsConnectionError = mod:io_dofile("Realms/scripts/mods/Realms/errors/realms_connection_error")

local Protocol = { NAME = "realms-expedition" }
local pending = {}
local sequence = 0
local ExpeditionNetwork = {}
local SessionControl

function Protocol.encode(kind, data)
	local ok, payload = pcall(ScriptCJson.encode_lua_to_json_for_lua, {
		protocol = Protocol.NAME,
		version = 1,
		type = kind,
		data = data,
	})
	if ok then
		return payload
	end
	return nil, tostring(payload)
end

function Protocol.decode(payload)
	local ok, message = pcall(cjson.decode, payload)
	if ok and type(message) == "table" and message.protocol == Protocol.NAME and message.version == 1 then
		local data = message.data
		if
			type(data) == "table"
			and type(data.id) == "number"
			and data.id > 0
			and data.id % 1 == 0
			and (message.type == "snapshot" and type(data.options) == "table" or message.type == "applied")
		then
			return message
		end
	end
	return nil, "Invalid expedition synchronization message"
end

function ExpeditionNetwork.install(session, control, runtime)
	SessionControl = control
	control.register_protocol(Protocol)
	control.register_client_handler(Protocol.NAME, "snapshot", function (channel_id, _, data)
		local mechanism = Managers.mechanism:current_mechanism()
		if not mechanism or not mechanism._context or mechanism._context.server_channel ~= channel_id then
			return false, "Expedition snapshot does not match the active mechanism"
		end
		local applied, reason, details = runtime.apply_client_snapshot(mechanism, data.options)
		if not applied then
			if details and details.mismatch then
				local params
				if details.host_version then
					params = {
						host_version = details.host_version,
						local_version = details.local_version or mod:localize("expedition_soloplay_unavailable"),
					}
				end
				Managers.error:report_error(
					RealmsConnectionError:new("realms", DisconnectReason.SOLOPLAY_VERSION_MISMATCH, details, params)
				)
				Managers.multiplayer_session:leave(DisconnectReason.SOLOPLAY_VERSION_MISMATCH)
				return true
			end
			return false, reason
		end
		return control.send_to_host(Protocol.NAME, "applied", { id = data.id })
	end)
	control.register_host_handler(Protocol.NAME, "applied", function (channel_id, _, data)
		local entry = pending[channel_id]
		if
			entry
			and entry.sent
			and entry.id == data.id
			and entry.mechanism == Managers.mechanism:current_mechanism()
		then
			pending[channel_id] = nil
			entry.sync(entry.mechanism, channel_id)
		end
	end)
	control.register_disconnect_handler("expedition", function (_, channel_id)
		pending[channel_id] = nil
	end)

	mod:hook("MechanismExpedition", "sync_data", function (func, self, channel_id)
		local options = session.is_active_host() and runtime.client_snapshot(self)
		if not options then
			return func(self, channel_id)
		end

		-- add_client can run before the connection hands its channel to session-control.
		sequence = sequence + 1
		pending[channel_id] = {
			mechanism = self,
			sync = func,
			options = options,
			id = sequence,
			deadline = Managers.time:time("main") + 20,
		}
	end)
end

function ExpeditionNetwork.update()
	for channel_id, entry in pairs(pending) do
		if entry.mechanism ~= Managers.mechanism:current_mechanism() then
			pending[channel_id] = nil
		elseif Managers.time:time("main") >= entry.deadline then
			pending[channel_id] = nil
			SessionControl.reject_channel(channel_id, "Expedition synchronization timed out")
		elseif not entry.sent and SessionControl.peer_for_channel(channel_id) then
			local sent, reason = SessionControl.send_to_client(channel_id, Protocol.NAME, "snapshot", {
				id = entry.id,
				options = entry.options,
			})
			if sent then
				entry.sent = true
			else
				pending[channel_id] = nil
				SessionControl.reject_channel(channel_id, reason)
			end
		end
	end
end

return ExpeditionNetwork
