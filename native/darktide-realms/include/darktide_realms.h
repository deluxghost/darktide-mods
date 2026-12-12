#ifndef DARKTIDE_REALMS_H
#define DARKTIDE_REALMS_H

#include <stdint.h>

#if defined(DARKTIDE_REALMS_BUILD)
#define REALMS_RUNTIME_API __declspec(dllexport)
#else
#define REALMS_RUNTIME_API __declspec(dllimport)
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define REALMS_RUNTIME_EVENT_MESSAGE_CAPACITY 160
#define REALMS_RUNTIME_PEER_ID_CAPACITY 17
#define REALMS_RUNTIME_ADDRESS_CAPACITY 46
#define REALMS_RUNTIME_MAX_RESOLVED_ADDRESSES 8

typedef enum RealmsRuntimeEventType {
    REALMS_RUNTIME_EVENT_ERROR = 1,
    REALMS_RUNTIME_EVENT_PEER_DISCOVERED = 2,
    REALMS_RUNTIME_EVENT_PEER_JOINED = 3,
    REALMS_RUNTIME_EVENT_PEER_REJECTED = 4
} RealmsRuntimeEventType;

typedef enum RealmsRuntimeEventCode {
    REALMS_RUNTIME_EVENT_CODE_NONE = 0,
    REALMS_RUNTIME_ERROR_INVALID_CALLBACK_STATE = 1001,
    REALMS_RUNTIME_ERROR_PACKET_DECODE = 1002,
    REALMS_RUNTIME_ERROR_MEMBER_ADD = 1003,
    REALMS_RUNTIME_ERROR_CHANNEL_ACCEPT = 1004,
    REALMS_RUNTIME_ERROR_LISTENER_REGISTRATION = 1005,
    REALMS_RUNTIME_ERROR_SEND = 1006,
    REALMS_RUNTIME_ERROR_PEER_CAPACITY = 1007,
    REALMS_RUNTIME_ERROR_EVENT_OVERFLOW = 1008,
    REALMS_RUNTIME_ERROR_RELAY = 1009,
    REALMS_RUNTIME_ERROR_RELAY_FATAL = 1010,
    REALMS_RUNTIME_REJECT_CAPACITY = 2002,
    REALMS_RUNTIME_REJECT_LOBBY = 2003
} RealmsRuntimeEventCode;

typedef enum RealmsRuntimeStartError {
    REALMS_RUNTIME_START_ERROR_NONE = 0,
    REALMS_RUNTIME_START_ERROR_LISTEN_PORT_UNAVAILABLE = 1
} RealmsRuntimeStartError;

typedef struct RealmsRuntimeEvent {
    uint32_t struct_size;
    uint32_t type;
    char peer_id[REALMS_RUNTIME_PEER_ID_CAPACITY];
    uint32_t channel_id;
    int32_t code;
    char message[REALMS_RUNTIME_EVENT_MESSAGE_CAPACITY];
} RealmsRuntimeEvent;

typedef struct RealmsResolvedAddresses {
    uint32_t struct_size;
    uint32_t count;
    char addresses[REALMS_RUNTIME_MAX_RESOLVED_ADDRESSES][REALMS_RUNTIME_ADDRESS_CAPACITY];
} RealmsResolvedAddresses;

typedef enum RealmsPeerTransport {
    REALMS_PEER_TRANSPORT_UNKNOWN = 0,
    REALMS_PEER_TRANSPORT_IP = 1,
    REALMS_PEER_TRANSPORT_STEAM = 2,
    REALMS_PEER_TRANSPORT_EOS = 3
} RealmsPeerTransport;

typedef struct RealmsPeerOrigin {
    uint32_t struct_size;
    uint32_t transport;
    uint32_t steam_friend;
} RealmsPeerOrigin;

// Reads the current engine route, not a client-provided transport label. Game thread only.
REALMS_RUNTIME_API int RealmsRuntime_GetPeerOrigin(const char *peer_id, RealmsPeerOrigin *origin,
                                                   char *error, int error_capacity);

typedef enum RealmsSteamEventType {
    REALMS_STEAM_EVENT_JOIN_REQUESTED = 1,
    REALMS_STEAM_EVENT_CLIENT_READY = 2,
    REALMS_STEAM_EVENT_PASSWORD_REQUIRED = 3,
    REALMS_STEAM_EVENT_CLIENT_ERROR = 4,
    REALMS_STEAM_EVENT_HOST_ERROR = 5,
    REALMS_STEAM_EVENT_PRESENCE_UPDATED = 6
} RealmsSteamEventType;

typedef struct RealmsSteamEvent {
    uint32_t struct_size;
    uint32_t type;
    int32_t code;
    uint32_t local_port;
    char steam_id[21];
    char message[256];
} RealmsSteamEvent;

typedef struct RealmsSteamStatus {
    uint32_t struct_size;
    int32_t authentication;
    int32_t relay;
    uint32_t listening;
    uint32_t connections;
    uint32_t client_port;
    uint64_t sent_bytes;
    uint64_t received_bytes;
    int32_t client_state;
    uint64_t dropped_datagrams;
    uint32_t realtime_connections;
    int32_t max_ping_ms;
    float min_local_quality;
    float min_remote_quality;
    uint64_t pending_unreliable_bytes;
    uint64_t pending_reliable_bytes;
    int64_t max_queue_time_us;
    uint32_t min_send_rate_bytes;
} RealmsSteamStatus;

// Steam uses the game's existing SDK context. These calls never initialize or shut down Steam itself.
REALMS_RUNTIME_API int RealmsRuntime_SteamInitialize(char *steam_id, int capacity, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_SteamStartHost(int password_required, char *error, int error_capacity);
REALMS_RUNTIME_API void RealmsRuntime_SteamStopHost(void);
REALMS_RUNTIME_API void RealmsRuntime_SteamSetPasswordRequired(int required);
REALMS_RUNTIME_API int RealmsRuntime_SteamConnect(const char *steam_id, const char *game_peer_id, int password_supplied, char *error, int error_capacity);
REALMS_RUNTIME_API void RealmsRuntime_SteamDisconnect(void);
REALMS_RUNTIME_API int RealmsRuntime_SteamPollEvent(RealmsSteamEvent *event, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_SteamStatus(RealmsSteamStatus *status, char *error, int error_capacity);
REALMS_RUNTIME_API void RealmsRuntime_SteamUpdate(void);
REALMS_RUNTIME_API int RealmsRuntime_SteamPublishTarget(const char *host_steam_id, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_SteamFriendTarget(const char *steam_id, char *host_steam_id, int capacity, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_SteamInvite(const char *steam_id, const char *host_steam_id, char *error, int error_capacity);
REALMS_RUNTIME_API void RealmsRuntime_SteamShutdown(void);

#define REALMS_EOS_ID_CAPACITY 33
#define REALMS_EOS_TEXT_CAPACITY 64
#define REALMS_EOS_CODE_LENGTH 6
// Realms advertisement budget (not SDK string-value limits); CODE and PUBLIC reserve two attributes.
// Keep in sync with protocol/room_metadata.lua and runtime/eos.lua.
#define REALMS_EOS_ROOM_MAX_ATTRIBUTES (64 - 2)
#define REALMS_EOS_ROOM_MAX_KEY_BYTES 64
#define REALMS_EOS_ROOM_MAX_VALUE_BYTES 900
#define REALMS_EOS_MISSION_ID_MAX_BYTES 256
#define REALMS_EOS_ROOM_PAYLOAD_CAPACITY \
    (REALMS_EOS_ROOM_MAX_ATTRIBUTES * (REALMS_EOS_ROOM_MAX_KEY_BYTES + REALMS_EOS_ROOM_MAX_VALUE_BYTES + 2) + 1)

typedef enum RealmsEosState {
    REALMS_EOS_STATE_STOPPED = 0,
    REALMS_EOS_STATE_STARTING = 1,
    REALMS_EOS_STATE_LOGGING_IN = 2,
    REALMS_EOS_STATE_READY = 3,
    REALMS_EOS_STATE_FAILED = 4
} RealmsEosState;

// Values 2 to 5 match RealmsSteamEventType because both come from the shared transport bridge.
typedef enum RealmsEosEventType {
    REALMS_EOS_EVENT_CLIENT_READY = 2,
    REALMS_EOS_EVENT_PASSWORD_REQUIRED = 3,
    REALMS_EOS_EVENT_CLIENT_ERROR = 4,
    REALMS_EOS_EVENT_HOST_ERROR = 5,
    REALMS_EOS_EVENT_LOGIN_SUCCEEDED = 16,
    REALMS_EOS_EVENT_LOGIN_FAILED = 17,
    REALMS_EOS_EVENT_HOST_CODE = 18,
    REALMS_EOS_EVENT_HOST_CODE_FAILED = 19,
    REALMS_EOS_EVENT_CODE_RESOLVED = 20,
    REALMS_EOS_EVENT_CODE_FAILED = 21,
    REALMS_EOS_EVENT_LOG = 22,
    REALMS_EOS_EVENT_ROOMS_FOUND = 23,
    REALMS_EOS_EVENT_ROOMS_FAILED = 24
} RealmsEosEventType;

typedef enum RealmsEosCodeError {
    REALMS_EOS_CODE_ERROR_NONE = 0,
    REALMS_EOS_CODE_ERROR_NOT_FOUND = 1,
    REALMS_EOS_CODE_ERROR_SERVICE = 2
} RealmsEosCodeError;

// remote: product user id of the peer (or the local user for LOGIN_SUCCEEDED).
// The text field holds the invite code for HOST_CODE, CODE_RESOLVED and CODE_FAILED, and the log
// category for LOG. CODE_FAILED reports a RealmsEosCodeError in code.
typedef struct RealmsEosEvent {
    uint32_t struct_size;
    uint32_t type;
    int32_t code;
    uint32_t local_port;
    char remote[REALMS_EOS_ID_CAPACITY];
    char text[REALMS_EOS_TEXT_CAPACITY];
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

// EOS runs entirely on a runtime-owned thread. Every call below only queues work or reads a snapshot.
// Returns 0 when the build has no EOS configuration or the SDK DLL is missing next to the runtime.
REALMS_RUNTIME_API int RealmsRuntime_EosAvailable(char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_EosStart(const char *display_name, char *error, int error_capacity);
// exiting=1 also shuts the SDK down, after which EOS cannot be initialized again in this process.
REALMS_RUNTIME_API void RealmsRuntime_EosStop(int exiting);
REALMS_RUNTIME_API int RealmsRuntime_EosStartHost(int password_required, char *error, int error_capacity);
REALMS_RUNTIME_API void RealmsRuntime_EosStopHost(void);
// Opens or closes the invite code of the running host without touching connected peers.
REALMS_RUNTIME_API void RealmsRuntime_EosSetInvitesOpen(int open);
REALMS_RUNTIME_API void RealmsRuntime_EosSetPasswordRequired(int required);
// Invite lookup completion events carry request_id as decimal text. One invite lookup runs at a time.
REALMS_RUNTIME_API int RealmsRuntime_EosResolveCodeRequest(uint32_t request_id, const char *code,
                                                           char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_EosConnect(const char *remote_id, const char *game_peer_id, int password_supplied, char *error, int error_capacity);
REALMS_RUNTIME_API void RealmsRuntime_EosDisconnect(void);
REALMS_RUNTIME_API int RealmsRuntime_EosPollEvent(RealmsEosEvent *event, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_EosStatus(RealmsEosStatus *status, char *error, int error_capacity);
// Schema-1 payload is KEY<TAB>VALUE<LF> attributes, copied by the call. CTX and COMPAT each hold one JSON value, not fragments.
// Uses the REALMS_EOS_ROOM_* application budgets above; packet capacity includes a trailing NUL. CODE/PUBLIC are runtime-owned.
REALMS_RUNTIME_API int RealmsRuntime_EosSetRoomAdvertisement(int publicly_listed, const char *payload,
                                                             char *error, int error_capacity);
// Completion events carry request_id in text and the result count in code. One public search runs at a time.
// Searches joinable public rooms. Password: -1 (any), 0 (none), 1 (required).
// mission_ids is a semicolon-separated UTF-8 list (1..REALMS_EOS_MISSION_ID_MAX_BYTES per ID), copied by the call.
// No advertisement-value budget is applied to the complete query; EOS parameter/find failures report through the search event.
// mission_ids_len excludes the NUL terminator; 0 omits the mission filter. mission_exclude is 0 (include) or 1 (exclude).
// A 0 difficulty_mask omits its filter. Bits 0-9: uprising, malice, heresy, damnation, auric,
// havoc_1_29, havoc_30_34, havoc_35_39, havoc_40_plus, nonstandard.
// A 0 region_mask omits its filter. Bits 0-10: unknown, afr-south, ap-central,
// ap-north, ap-south, eu, hk, mei, sa, us-east, us-west. Matches protocol/room_region.lua.
REALMS_RUNTIME_API int RealmsRuntime_EosSearchRoomsWithFilters(uint32_t request_id, uint32_t max_results,
                                                              int32_t password_required, const char *mission_ids,
                                                              uint32_t mission_ids_len, uint32_t mission_exclude,
                                                              uint32_t difficulty_mask, uint32_t region_mask, char *error, int error_capacity);
// Both search types share nonzero caller-assigned IDs; do not reuse an ID while an old request can still complete.
// Retires a request without a completion event and invalidates its public snapshot, if any.
REALMS_RUNTIME_API void RealmsRuntime_EosCancelSearch(uint32_t request_id);
// Copies an immutable result (zero-based index); insufficient buffers fail without truncation.
// Snapshot expires on cancellation, the next accepted public search, host stop, or EOS stop.
REALMS_RUNTIME_API int RealmsRuntime_EosReadRoom(uint32_t request_id, uint32_t index, char *remote,
                                                int remote_capacity, char *payload, int payload_capacity,
                                                char *error, int error_capacity);

typedef struct RealmsBinaryMessage {
    uint32_t struct_size;
    uint32_t channel_id;
    uint32_t message_type;
    uint32_t message_id;
    uint32_t reliable;
    uint32_t payload_size;
    char sender_peer_id[REALMS_RUNTIME_PEER_ID_CAPACITY];
    char recipient_peer_id[REALMS_RUNTIME_PEER_ID_CAPACITY];
} RealmsBinaryMessage;

typedef struct RealmsBinaryStats {
    uint32_t struct_size;
    uint32_t queued_messages;
    uint64_t queued_bytes;
    uint64_t sent_messages;
    uint64_t received_messages;
    uint64_t expired_messages;
} RealmsBinaryStats;

#define REALMS_VOICE_MAX_PACKET_SIZE 960

typedef struct RealmsVoiceConfig {
    uint32_t struct_size;
    uint32_t frame_ms;
    uint32_t bitrate;
    uint32_t device_period_ms;
    uint32_t playback_device_id;
    uint32_t echo_cancellation;
    uint32_t noise_suppression;
} RealmsVoiceConfig;

typedef struct RealmsVoicePacket {
    uint32_t struct_size;
    uint32_t sequence;
    uint32_t payload_size;
    uint32_t age_ms;
    uint32_t speaking;
    uint32_t stream;
} RealmsVoicePacket;

typedef struct RealmsVoiceStats {
    uint32_t struct_size;
    uint32_t capture_enabled;
    uint32_t maximum_packet_bytes;
    uint32_t codec_lookahead_frames;
    uint32_t capture_pending_frames;
    uint32_t playback_pending_frames;
    uint32_t capture_device_buffer_us;
    uint32_t playback_device_buffer_us;
    uint64_t encoded_frames;
    uint64_t encoded_bytes;
    uint64_t decoded_frames;
    uint64_t expired_packets;
    uint64_t dropped_packets;
    uint64_t dropped_capture_frames;
    uint64_t dropped_playback_frames;
    uint64_t playback_underrun_frames;
    uint64_t encode_time_us;
    uint64_t maximum_encode_time_us;
    uint64_t decode_time_us;
    uint64_t maximum_decode_time_us;
    uint32_t echo_cancellation;
    uint32_t noise_suppression;
    uint32_t reference_enabled;
    uint64_t processed_frames;
    uint64_t processing_time_us;
    uint64_t maximum_processing_time_us;
    uint64_t dropped_reference_frames;
} RealmsVoiceStats;

// All functions except native callbacks must be called from the game thread.
// Command functions return 1 on success and 0 on failure.
REALMS_RUNTIME_API int RealmsRuntime_Initialize(char *error, int error_capacity);

// Returns the native host capacity, including the host. Does not initialize or patch the engine.
REALMS_RUNTIME_API uint32_t RealmsRuntime_MaximumHostMembers(void);

// Resolves a host name or numeric address through the Windows system resolver.
// Writes unique numeric IPv4 and IPv6 candidates in Windows resolver order.
REALMS_RUNTIME_API int RealmsRuntime_ResolveAddresses(const char *address, RealmsResolvedAddresses *resolved,
                                                      char *error, int error_capacity);

// Extends Darktide's LAN lobby member-list validation for a Realms client session.
// The installed call-site patch is behavior-neutral while disabled.
REALMS_RUNTIME_API int RealmsRuntime_SetClientIpv6MemberAddressSupport(int enabled, char *error,
                                                                       int error_capacity);

// Starts native listening for the one officially constructed local-session lobby.
// requested_listen_port is 0 to expose Darktide's existing random port directly.
// A non-zero value starts the fixed-port relay and returns that public UDP port.
REALMS_RUNTIME_API int RealmsRuntime_StartLocalSession(const char *local_account_id, const char *local_peer_id,
                                                       int requested_listen_port, int *listen_udp_port,
                                                       int *start_error_code, char *error, int error_capacity);

REALMS_RUNTIME_API int RealmsRuntime_IsPeerConnected(const char *peer_id, int *connected, char *error,
                                                     int error_capacity);

// Ends RemoteConnection ownership without interrupting the reusable engine connection.
// Higher layers remain responsible for closing channels and removing lobby/session members.
REALMS_RUNTIME_API int RealmsRuntime_ReleasePeerTransportState(const char *peer_id, char *error, int error_capacity);

// Marks a handshake peer slot as owned by the higher-level RemoteConnection lifecycle.
REALMS_RUNTIME_API int RealmsRuntime_AdoptPeerTransportState(const char *peer_id, char *error, int error_capacity);

// Reaps released peers once disconnected, and unadopted peers after disconnection and the idle timeout.
REALMS_RUNTIME_API int RealmsRuntime_ReapAbandonedPeerTransportState(uint32_t idle_timeout_ms, int *reaped_count,
                                                                    char *error, int error_capacity);

// Returns 1 when an event was written, 0 when the queue is empty, and -1 on API failure.
// The caller must initialize event->struct_size to sizeof(RealmsRuntimeEvent).
// Non-null output buffers are inspected only when an event is available. API failure does not consume the event.
REALMS_RUNTIME_API int RealmsRuntime_PollEvent(RealmsRuntimeEvent *event, char *error, int error_capacity);

// Binary frame protocol version used on the wire, not the local DLL ABI version.
REALMS_RUNTIME_API uint32_t RealmsRuntime_BinaryWireVersion(void);

// Private Realms transport. Attach only channels admitted by the Realms session handshake.
REALMS_RUNTIME_API int RealmsRuntime_AttachBinaryChannel(uint32_t channel_id, const char *peer_id, int is_host,
                                                        char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_DetachBinaryChannel(uint32_t channel_id, char *error, int error_capacity);

// Copies payload before returning. Success means accepted locally, not acknowledged by the recipient.
// Type 0 is reserved for reliable JSON control. Recipient 0 means the host and UINT64_MAX means others.
// Control enters the engine reliable queue synchronously. Other types use the rate-limited local queue.
// lifetime_ms applies only to the local unreliable send queue. Reliable messages use 0.
REALMS_RUNTIME_API int RealmsRuntime_SendBinary(uint32_t channel_id, const char *sender_peer_id,
                                               const char *recipient_peer_id, uint32_t message_type, int reliable,
                                               const void *payload, uint32_t payload_size, uint32_t lifetime_ms,
                                               uint32_t *message_id, char *error, int error_capacity);

// Advances all attached channels. On failure, identifies the channel that must be closed.
REALMS_RUNTIME_API int RealmsRuntime_UpdateBinary(uint32_t *failed_channel, char *error, int error_capacity);

// Returns 1 for a message, 0 when empty, -1 on failure and -2 for an undersized buffer without consuming it.
// In that case message->payload_size reports the required size. The caller owns the output buffer.
// Pass 0 and 0 for ordinary data. Control requires the channel and ID from its ordered Lua RPC wakeup.
REALMS_RUNTIME_API int RealmsRuntime_PollBinary(uint32_t control_channel, uint32_t message_id, RealmsBinaryMessage *message, void *payload, uint32_t capacity,
                                               char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_BinaryStats(uint32_t channel_id, RealmsBinaryStats *stats,
                                                char *error, int error_capacity);

// Private audio module, independent of engine initialization and networking.
// Audio is 48 kHz mono float PCM internally. frame_ms is 10 or 20 and device_period_ms is 5 to 20.
// Start opens playback only. Capture must be explicitly enabled and disabling it closes the microphone.
// Playback uses the game's Wwise device ID (0 = system default).
// Capture uses a UTF-8 Windows endpoint ID borrowed during the call (null = system default).
REALMS_RUNTIME_API int RealmsRuntime_StartVoice(const RealmsVoiceConfig *config, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_StopVoice(char *error, int error_capacity);
// Polls default-device changes and rebuilds affected devices on the game thread. Failure stops voice.
REALMS_RUNTIME_API int RealmsRuntime_UpdateVoice(char *error, int error_capacity);
// Linear playback gain: 0 = muted, 1 = normal, 2 = 200%. Preserved across device changes.
REALMS_RUNTIME_API int RealmsRuntime_SetVoiceVolume(float volume, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_SetVoiceCapture(int enabled, const char *device_id, char *error, int error_capacity);
// Gates capture-to-packet transmission without reopening the microphone. Disabling clears pending speech.
REALMS_RUNTIME_API int RealmsRuntime_SetVoiceTransmission(int enabled, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_SetVoiceProcessing(int echo_cancellation, int noise_suppression, char *error, int error_capacity);
// Reopens playback without resetting codec streams. A failed switch stops voice and closes capture.
REALMS_RUNTIME_API int RealmsRuntime_SetVoicePlaybackDevice(uint32_t device_id, char *error, int error_capacity);

// Same poll return convention as PollBinary. Frames older than 100 ms are discarded and counted.
REALMS_RUNTIME_API int RealmsRuntime_PollVoicePacket(RealmsVoicePacket *packet, void *payload, uint32_t capacity,
                                                    char *error, int error_capacity);
// Copies an ordered Opus packet for a nonzero local speaker ID. Zero bytes requests loss concealment.
// Congestion drops audio and increments dropped_packets, while speaker removals remain ordered.
// Does not create connections, write recordings, or call Lua.
REALMS_RUNTIME_API int RealmsRuntime_SubmitVoicePacket(uint32_t speaker_id, const void *payload, uint32_t size,
                                                      char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_RemoveVoiceSpeaker(uint32_t speaker_id, char *error, int error_capacity);
REALMS_RUNTIME_API int RealmsRuntime_VoiceStats(RealmsVoiceStats *stats, char *error, int error_capacity);

// Must run before Darktide destroys the Connection and local-session lobby objects.
REALMS_RUNTIME_API int RealmsRuntime_CloseLocalSession(char *error, int error_capacity);

#ifdef __cplusplus
}
#endif

#endif
