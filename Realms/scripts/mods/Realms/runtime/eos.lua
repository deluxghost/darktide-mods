local mod = get_mod("Realms")
local ffi = Mods.lua.ffi
local Native = mod:io_dofile("Realms/scripts/mods/Realms/runtime/native")
local InviteCode = mod:io_dofile("Realms/scripts/mods/Realms/protocol/invite_code")
local Eos = {}
Eos.STATES = {
	stopped = 0,
	starting = 1,
	logging_in = 2,
	ready = 3,
	failed = 4,
}
Eos.EVENT_TYPES = {
	client_ready = 2,
	password_required = 3,
	client_error = 4,
	host_error = 5,
	login_succeeded = 16,
	login_failed = 17,
	host_code = 18,
	host_code_failed = 19,
	code_resolved = 20,
	code_failed = 21,
	log = 22,
	rooms_found = 23,
	rooms_failed = 24,
}
Eos.CODE_ERRORS = {
	not_found = 1,
}
Eos.CODE_LENGTH = InviteCode.LENGTH
Eos.CODE_ALPHABET = InviteCode.ALPHABET
local ERROR_CAPACITY = 1024

if not pcall(ffi.typeof, "RealmsEos_CDEF") then
	ffi.cdef([[
		typedef struct RealmsEosEvent {
			uint32_t struct_size;
			uint32_t type;
			int32_t code;
			uint32_t local_port;
			char remote[33];
			char text[64];
			char message[256];
		} RealmsEosEvent;
		typedef struct RealmsEosStatus {
			uint32_t struct_size;
			uint32_t state;
			int32_t last_result;
			int32_t nat_type;
			uint32_t hosting;
			uint32_t connections;
			uint32_t client_port;
			int32_t client_network_type;
			uint64_t sent_bytes;
			uint64_t received_bytes;
			uint64_t dropped_datagrams;
			uint64_t fragmented_datagrams;
		} RealmsEosStatus;
		int RealmsRuntime_EosAvailable(char *error, int error_capacity);
		int RealmsRuntime_EosStart(const char *display_name, char *error, int error_capacity);
		void RealmsRuntime_EosStop(int exiting);
		int RealmsRuntime_EosStartHost(int password_required, char *error, int error_capacity);
		void RealmsRuntime_EosStopHost(void);
		void RealmsRuntime_EosSetInvitesOpen(int open);
		void RealmsRuntime_EosSetPasswordRequired(int required);
		int RealmsRuntime_EosResolveCodeRequest(uint32_t request_id, const char *code, char *error, int error_capacity);
		void RealmsRuntime_EosCancelSearch(uint32_t request_id);
		int RealmsRuntime_EosConnect(const char *remote_id, const char *game_peer_id, int password_supplied, char *error, int error_capacity);
		void RealmsRuntime_EosDisconnect(void);
		int RealmsRuntime_EosPollEvent(RealmsEosEvent *event, char *error, int error_capacity);
		int RealmsRuntime_EosStatus(RealmsEosStatus *status, char *error, int error_capacity);
		int RealmsRuntime_EosSetRoomAdvertisement(int publicly_listed, const char* payload, char* error, int error_capacity);
		int RealmsRuntime_EosSearchRoomsWithFilters(uint32_t request_id, uint32_t max_results, int32_t password_required,
			const char* mission_ids, uint32_t mission_ids_len, uint32_t mission_exclude, uint32_t difficulty_mask,
			uint32_t region_mask, char* error, int error_capacity);
		int RealmsRuntime_EosReadRoom(uint32_t request_id, uint32_t index, char* remote, int remote_capacity,
			char* payload, int payload_capacity, char* error, int error_capacity);
		typedef struct { int unused; } RealmsEos_CDEF;
	]])
end

-- REALMS_EOS_ID_CAPACITY and REALMS_EOS_ROOM_PAYLOAD_CAPACITY in darktide_realms.h.
-- 62 advertisement attributes, 64-byte keys, Realms' 900-byte values, TAB/LF, then NUL.
local ROOM_REMOTE_CAPACITY = 33
local ROOM_PAYLOAD_CAPACITY = (64 - 2) * (64 + 900 + 2) + 1
local room_payload = ffi.new("char[?]", ROOM_PAYLOAD_CAPACITY)
local room_remote = ffi.new("char[?]", ROOM_REMOTE_CAPACITY)
local error_buffer = ffi.new("char[?]", ERROR_CAPACITY)
local event_buffer = ffi.new("RealmsEosEvent")
-- Reused because status is read every frame while a disabled host still has EOS players.
local status = ffi.new("RealmsEosStatus")

local function runtime()
	return assert(Native.loaded_runtime(), "EOS runtime has not been loaded")
end

local function command(name, ...)
	local symbol = runtime()[name]

	local arguments = {...}

	arguments[#arguments + 1] = error_buffer
	arguments[#arguments + 1] = ERROR_CAPACITY

	if symbol(unpack(arguments)) == 0 then
		return false, ffi.string(error_buffer)
	end

	return true
end

-- Returns the canonical code for user input in any case and with surrounding whitespace.
function Eos.normalize_code(value)
	if type(value) ~= "string" then
		return nil
	end

	local code = string.upper(string.gsub(value, "%s", ""))

	if #code ~= Eos.CODE_LENGTH or string.find(code, "[^" .. Eos.CODE_ALPHABET .. "]") then
		return nil
	end

	return code
end

function Eos.available()
	local library, load_error = Native.load_runtime()

	if not library then
		return false, load_error
	end

	return command("RealmsRuntime_EosAvailable")
end

function Eos.start(display_name)
	return command("RealmsRuntime_EosStart", display_name or "")
end

function Eos.stop(exiting)
	if Native.loaded_runtime() then
		runtime().RealmsRuntime_EosStop(exiting and 1 or 0)
	end
end

function Eos.start_host(password_required)
	return command("RealmsRuntime_EosStartHost", password_required and 1 or 0)
end

function Eos.stop_host()
	runtime().RealmsRuntime_EosStopHost()
end

function Eos.set_invites_open(open)
	runtime().RealmsRuntime_EosSetInvitesOpen(open and 1 or 0)
end

function Eos.password_changed(required)
	runtime().RealmsRuntime_EosSetPasswordRequired(required and 1 or 0)
end

function Eos.set_room_advertisement(publicly_listed, payload)
	return command("RealmsRuntime_EosSetRoomAdvertisement", publicly_listed and 1 or 0, payload or "")
end

function Eos.search_rooms(request_id, max_results, encoded_filters)
	local mission_ids = encoded_filters.mission_ids

	return command("RealmsRuntime_EosSearchRoomsWithFilters", request_id, max_results,
		encoded_filters.password_required, mission_ids, #mission_ids, encoded_filters.mission_exclude,
		encoded_filters.difficulty_mask, encoded_filters.region_mask)
end

function Eos.read_room(request_id, index)
	local read, read_error = command("RealmsRuntime_EosReadRoom", request_id, index,
		room_remote, ROOM_REMOTE_CAPACITY, room_payload, ROOM_PAYLOAD_CAPACITY)

	if not read then
		return nil, read_error
	end

	return {remote = ffi.string(room_remote), payload = ffi.string(room_payload)}
end

function Eos.resolve_code(request_id, code)
	return command("RealmsRuntime_EosResolveCodeRequest", request_id, code)
end

function Eos.cancel_search(request_id)
	runtime().RealmsRuntime_EosCancelSearch(request_id)
end

function Eos.connect(remote_id, password_submitted)
	return command("RealmsRuntime_EosConnect", remote_id, string.lower(tostring(Network.peer_id())), password_submitted and 1 or 0)
end

function Eos.disconnect()
	if Native.loaded_runtime() then
		runtime().RealmsRuntime_EosDisconnect()
	end
end

function Eos.poll_event()
	event_buffer.struct_size = ffi.sizeof(event_buffer)

	local result = runtime().RealmsRuntime_EosPollEvent(event_buffer, error_buffer, ERROR_CAPACITY)

	if result < 0 then
		return nil, ffi.string(error_buffer)
	end
	if result == 0 then
		return nil
	end

	return {
		type = tonumber(event_buffer.type),
		code = tonumber(event_buffer.code),
		port = tonumber(event_buffer.local_port),
		remote = ffi.string(event_buffer.remote),
		text = ffi.string(event_buffer.text),
		message = ffi.string(event_buffer.message),
	}
end

-- Number of open EOS bridge connections, or 0 when the status cannot be read.
function Eos.connection_count()
	status.struct_size = ffi.sizeof(status)

	return runtime().RealmsRuntime_EosStatus(status, error_buffer, ERROR_CAPACITY) ~= 0 and tonumber(status.connections) or 0
end

function Eos.status()
	status.struct_size = ffi.sizeof(status)

	local success, status_error = command("RealmsRuntime_EosStatus", status)

	if not success then
		return nil, status_error
	end

	return {
		state = tonumber(status.state),
		last_result = tonumber(status.last_result),
		nat_type = tonumber(status.nat_type),
		hosting = status.hosting ~= 0,
		connections = tonumber(status.connections),
		client_port = tonumber(status.client_port),
		client_network_type = tonumber(status.client_network_type),
		sent_bytes = tonumber(status.sent_bytes),
		received_bytes = tonumber(status.received_bytes),
		dropped_datagrams = tonumber(status.dropped_datagrams),
		fragmented_datagrams = tonumber(status.fragmented_datagrams),
	}
end

return Eos
