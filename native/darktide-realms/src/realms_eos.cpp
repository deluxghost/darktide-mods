#include "realms_bridge.h"
#include "eos/eos_api.h"

#include <shlobj.h>
#include <algorithm>
#include <chrono>
#include <deque>
#include <iterator>
#include <cstdio>
#include <cstring>
#include <functional>
#include <map>
#include <memory>
#include <random>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#if __has_include("realms_eos_config.h")
#include "realms_eos_config.h"
#endif
#ifndef REALMS_EOS_PRODUCT_ID
#define REALMS_EOS_PRODUCT_ID ""
#define REALMS_EOS_SANDBOX_ID ""
#define REALMS_EOS_DEPLOYMENT_ID ""
#define REALMS_EOS_CLIENT_ID ""
#define REALMS_EOS_CLIENT_SECRET ""
#endif

namespace realms {
namespace {

// All EOS calls happen on g_worker. Public entry points only queue commands or read snapshots.
// Bridge state, commands and the snapshot share the bridge mutex. EOS callbacks fire during
// EOS_Platform_Tick, which runs without the lock held, so callbacks lock it themselves.

constexpr const wchar_t *kSdkLibrary = L"EOSSDK-Win64-Shipping.dll";
constexpr const char *kSocketName = "realms";
constexpr const char *kLobbyBucket = "realms:1";
constexpr const char *kInviteLobbyPrefix = "realms-invite-1-";
constexpr const char *kCodeAttribute = "CODE";
constexpr const char *kPublicAttribute = "PUBLIC";
constexpr const char *kRoomSchemaAttribute = "ROOM_SCHEMA";
constexpr const char *kRoomSchema = "1";
constexpr const char *kJoinableAttribute = "JOINABLE";
constexpr const char *kPasswordRequiredAttribute = "PASSWORD_REQUIRED";
constexpr const char *kMissionAttribute = "MISSION";
constexpr const char *kDifficultyGroupAttribute = "DIFFICULTY_GROUP";
constexpr const char *kDifficultyGroups[] = {"uprising", "malice", "heresy", "damnation", "auric",
                                            "havoc_1_29", "havoc_30_34", "havoc_35_39", "havoc_40_plus", "nonstandard"};
constexpr uint32_t kDifficultyMask = (uint32_t{1} << std::size(kDifficultyGroups)) - 1;
constexpr const char *kRegionAttribute = "REGION";
// Matches the bit order in protocol/room_region.lua, including failed/unavailable measurements.
constexpr const char *kRegions[] = {"unknown", "afr-south", "ap-central", "ap-north", "ap-south", "eu", "hk",
                                   "mei", "sa", "us-east", "us-west"};
constexpr uint32_t kRegionMask = (uint32_t{1} << std::size(kRegions)) - 1;
constexpr size_t kMissionIdMaxSize = REALMS_EOS_MISSION_ID_MAX_BYTES;
constexpr size_t kRoomMaxAttributes = REALMS_EOS_ROOM_MAX_ATTRIBUTES;
constexpr size_t kRoomMaxKeySize = REALMS_EOS_ROOM_MAX_KEY_BYTES;
constexpr size_t kRoomMaxValueSize = REALMS_EOS_ROOM_MAX_VALUE_BYTES;
constexpr size_t kRoomMaxPacketSize = REALMS_EOS_ROOM_PAYLOAD_CAPACITY - 1;
constexpr uint32_t kRoomMaxResults = eos::kLobbyMaxSearchResults;
static_assert(kRoomMaxAttributes + 2 == eos::kLobbyMaxAttributes); // Keep the packet budget; CODE stays reserved.
static_assert(kRoomMaxKeySize == eos::kLobbyMaxAttributeNameLength);
static_assert(kRoomMaxPacketSize == kRoomMaxAttributes * (kRoomMaxKeySize + kRoomMaxValueSize + 2));
constexpr const char *kCodeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
constexpr size_t kDisplayNameLimit = 32;
constexpr int kReceiveBatch = 256;
constexpr auto kActiveWait = std::chrono::milliseconds(1);
constexpr auto kIdleWait = std::chrono::milliseconds(16);
constexpr uint64_t kStopTimeoutMs = 1500;
constexpr uint64_t kLobbyRetryMs = 5000;
constexpr uint64_t kSignInRetryMs = 30000;

using Command = std::function<void()>;
using RoomAttributes = std::map<std::string, std::string>;

class EosTransport final : public BridgeTransport {
public:
    const char *name() const override { return "EOS"; }
    uint32_t max_message_size() const override { return eos::kP2PMaxPacketSize; }
    BridgeSendResult send(uint64_t link, const void *data, uint32_t size, bool reliable, int *code) override;
    void close(uint64_t link, const char *reason) override;
    void host_stopped() override;
    bool peer_origin(const BridgePeer &peer, RealmsPeerOrigin *origin, char *error, int error_capacity) const override;
};

struct Snapshot {
    uint32_t state = REALMS_EOS_STATE_STOPPED;
    int32_t last_result = 0;
    int32_t nat_type = 0;
    int32_t client_network_type = -1;
    std::string local_id;
};

EosTransport g_transport;
Bridge g_bridge(g_transport);
eos::Api g_api;
HMODULE g_library = nullptr;
bool g_sdk_initialized = false;
std::thread g_worker;
std::atomic<bool> g_running{false};
std::atomic<DWORD> g_worker_thread{0};
bool g_exiting = false;
bool g_winsock = false;

struct EosLink {
    std::string remote;
    eos::ProductUserId handle = nullptr;
};

// Guarded by the bridge mutex. Links are also closed from the game thread.
std::vector<Command> g_commands;
std::unordered_map<uint64_t, EosLink> g_links;
uint64_t g_next_link = 1;
uint64_t g_last_receive_error_tick = 0;
std::vector<std::string> g_pending_closes;
Snapshot g_snapshot;
bool g_accepting = false;
bool g_room_public = false;
RoomAttributes g_room_attributes;
uint64_t g_lobby_generation = 0; // Host lifetime, unaffected by lock or metadata changes.
uint64_t g_lobby_revision = 0;
bool g_lobby_dirty = false;
bool g_lobby_announce_code = false;
std::string g_announced_lobby_id;

struct RoomResult {
    std::string remote;
    std::string payload;
};

uint32_t g_active_room_search = 0;
uint32_t g_active_code_lookup = 0;
uint32_t g_room_event_request = 0;
uint32_t g_code_event_request = 0;
uint32_t g_room_snapshot_request = 0;
std::vector<RoomResult> g_room_snapshot;

// Worker-thread only.
eos::HPlatform g_platform = nullptr;
eos::HConnect g_connect = nullptr;
eos::HP2P g_p2p = nullptr;
eos::HLobby g_lobby = nullptr;
eos::ProductUserId g_local_user = nullptr;
std::string g_display_name;
eos::NotificationId g_auth_expiration = eos::kInvalidNotificationId;
eos::NotificationId g_connection_request = eos::kInvalidNotificationId;
eos::NotificationId g_connection_established = eos::kInvalidNotificationId;
eos::NotificationId g_connection_closed = eos::kInvalidNotificationId;
struct LobbyRecord {
    bool invite = false;
    std::string id;
    uint64_t generation = 0;
    uint64_t attempted_revision = 0;
    uint64_t failed_revision = 0;
    uint64_t publish_retry_at = 0;
    uint64_t destroy_retry_at = 0;
    std::unordered_set<std::string> published_keys;
    std::unordered_set<std::string> pending_keys;
    bool pending = false;
};
LobbyRecord g_invite_lobby{true};
LobbyRecord g_directory_lobby;
std::string g_lobby_code;
uint64_t g_lobby_code_generation = 0;

struct RoomSearchFilters {
    int32_t password_required = -1;
    std::string mission_ids;
    bool mission_exclude = false;
    uint32_t difficulty_mask = 0;
    uint32_t region_mask = 0;
};

struct SearchContext {
    uint32_t request_id;
    uint32_t max_results;
    std::string code; // Empty for public room searches.
    RoomSearchFilters filters; // Every public search has the same fixed admission predicate.
};
std::unordered_map<eos::HLobbySearch, SearchContext> g_searches;
uint64_t g_sign_in_retry_at = 0;
eos::P2PSocketId g_socket{};
std::vector<uint8_t> g_receive_buffer(eos::kP2PMaxPacketSize);

// EOS may log synchronously from inside any SDK call, including calls made under the bridge mutex,
// so log lines use their own queue and are merged into the event stream on poll.
std::mutex g_log_mutex;
std::deque<BridgeEvent> g_log;
constexpr size_t kMaximumLogEvents = 64;

bool pop_log(BridgeEvent *event) {
    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (g_log.empty())
        return false;
    *event = std::move(g_log.front());
    g_log.pop_front();
    return true;
}

bool on_worker() { return GetCurrentThreadId() == g_worker_thread.load(std::memory_order_acquire); }

std::string result_text(eos::Result result) {
    const char *text = g_api.result_to_string ? g_api.result_to_string(result) : nullptr;
    return text ? text : std::to_string(result);
}

std::string user_text(eos::ProductUserId user) {
    char buffer[eos::kProductUserIdMaxLength + 1]{};
    int32_t size = sizeof(buffer);
    if (user == nullptr || g_api.product_user_id_to_string(user, buffer, &size) != eos::kSuccess)
        return {};
    return buffer;
}

bool valid_user_text(const char *text) {
    if (text == nullptr)
        return false;
    const size_t size = std::strlen(text);
    if (size == 0 || size > eos::kProductUserIdMaxLength)
        return false;
    return std::all_of(text, text + size, [](char c) {
        return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
    });
}

bool valid_code(const char *code) {
    if (code == nullptr || std::strlen(code) != REALMS_EOS_CODE_LENGTH)
        return false;
    for (const char *p = code; *p; ++p)
        if (std::strchr(kCodeAlphabet, *p) == nullptr)
            return false;
    return true;
}

std::string generate_code() {
    std::random_device random;
    std::uniform_int_distribution<size_t> pick(0, std::strlen(kCodeAlphabet) - 1);
    std::string code;
    for (int i = 0; i < REALMS_EOS_CODE_LENGTH; ++i)
        code.push_back(kCodeAlphabet[pick(random)]);
    return code;
}

std::string truncate_utf8(const std::string &text, size_t limit) {
    if (text.size() <= limit)
        return text;
    size_t size = limit;
    while (size > 0 && (static_cast<uint8_t>(text[size]) & 0xc0) == 0x80)
        --size;
    return text.substr(0, size);
}

// Requires the bridge mutex.
void event(RealmsEosEventType type, const std::string &remote = {}, const std::string &text = {},
           const std::string &message = {}, int code = 0, uint32_t search_request = 0) {
    BridgeEvent value{};
    value.type = static_cast<BridgeEventType>(type);
    value.code = code;
    value.port = search_request; // Internal tag for queued search events, never exported.
    value.remote = remote;
    value.text = text;
    value.message = message;
    g_bridge.push_event(std::move(value));
}

void locked_event(RealmsEosEventType type, const std::string &remote = {}, const std::string &text = {},
                  const std::string &message = {}, int code = 0) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    event(type, remote, text, message, code);
}

void set_state(RealmsEosState state, eos::Result result = 0) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    g_snapshot.state = state;
    g_snapshot.last_result = result;
}

void login_failed(const char *message, eos::Result result) {
    set_state(REALMS_EOS_STATE_FAILED, result);
    locked_event(REALMS_EOS_EVENT_LOGIN_FAILED, {}, {}, std::string(message) + ": " + result_text(result), result);
}

// Sign-in is retried periodically. A failed refresh keeps the signed-in state, so connected peers and
// the invite lobby stay up while the retry runs.
void sign_in_failed(const char *message, eos::Result result) {
    g_sign_in_retry_at = GetTickCount64() + kSignInRetryMs;
    bool refreshing = false;
    {
        std::lock_guard<std::mutex> lock(g_bridge.mutex());
        refreshing = g_snapshot.state == REALMS_EOS_STATE_READY;
    }
    if (refreshing)
        locked_event(REALMS_EOS_EVENT_LOG, {}, "Realms", std::string(message) + ": " + result_text(result));
    else
        login_failed(message, result);
}

uint64_t link_for(const std::string &remote, bool *inserted = nullptr) {
    for (const auto &[link, value] : g_links)
        if (value.remote == remote) {
            if (inserted != nullptr)
                *inserted = false;
            return link;
        }
    const uint64_t link = g_next_link++;
    g_links.emplace(link, EosLink{remote, nullptr});
    if (inserted != nullptr)
        *inserted = true;
    return link;
}

void invalidate_cached_link_handles() {
    for (auto &[link, value] : g_links)
        value.handle = nullptr;
}

eos::P2PConnectionOptions connection_options(const std::string &remote) {
    eos::P2PConnectionOptions options{};
    options.ApiVersion = eos::P2PConnectionOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    options.RemoteUserId = g_api.product_user_id_from_string(remote.c_str());
    options.SocketId = &g_socket;
    return options;
}

void close_connection(const std::string &remote) {
    if (g_p2p == nullptr || g_local_user == nullptr)
        return;
    const eos::P2PConnectionOptions options = connection_options(remote);
    g_api.p2p_close_connection(g_p2p, &options);
}

BridgeSendResult EosTransport::send(uint64_t link, const void *data, uint32_t size, bool reliable, int *code) {
    const auto found = g_links.find(link);
    if (!on_worker() || found == g_links.end() || g_p2p == nullptr || g_local_user == nullptr) {
        *code = eos::kNoConnection;
        return BridgeSendResult::Failed;
    }
    if (found->second.handle == nullptr) {
        found->second.handle = g_api.product_user_id_from_string(found->second.remote.c_str());
        if (found->second.handle == nullptr) {
            *code = eos::kInvalidUser;
            return BridgeSendResult::Failed;
        }
    }
    eos::P2PSendPacketOptions options{};
    options.ApiVersion = eos::P2PSendPacketOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    options.RemoteUserId = found->second.handle;
    options.SocketId = &g_socket;
    options.Channel = 0;
    options.DataLengthBytes = size;
    options.Data = data;
    // Control messages may wait for the connection to open, while game datagrams keep UDP semantics.
    options.bAllowDelayedDelivery = reliable ? eos::kTrue : eos::kFalse;
    options.Reliability = reliable ? eos::kPacketReliableOrdered : eos::kPacketUnreliableUnordered;
    options.bDisableAutoAcceptConnection = eos::kFalse;
    const eos::Result result = g_api.p2p_send_packet(g_p2p, &options);
    *code = result;
    if (result == eos::kSuccess)
        return BridgeSendResult::Sent;
    return result == eos::kLimitExceeded || result == eos::kNoConnection ? BridgeSendResult::Dropped
                                                                         : BridgeSendResult::Failed;
}

void EosTransport::close(uint64_t link, const char *) {
    const auto found = g_links.find(link);
    if (found == g_links.end())
        return;
    const std::string remote = found->second.remote;
    g_links.erase(found);
    if (on_worker())
        close_connection(remote);
    else
        g_pending_closes.push_back(remote);
}

// Requires the bridge mutex; no EOS SDK calls on the caller's thread.
bool EosTransport::peer_origin(const BridgePeer &peer, RealmsPeerOrigin *origin, char *error,
                               int error_capacity) const {
    const auto link = g_links.find(peer.link);
    if (link == g_links.end() || link->second.remote != peer.remote)
        return write_error(error, error_capacity, "EOS peer transport identity is no longer available");
    origin->transport = REALMS_PEER_TRANSPORT_EOS;
    return true;
}

// Requires the bridge mutex.
void lobby_changed() {
    ++g_lobby_revision;
    g_lobby_dirty = true;
    g_bridge.wake().notify_one();
}

// Requires the bridge mutex. The worker owns any submitted SDK handle until its terminal callback or stop.
void invalidate_room_search() {
    g_active_room_search = 0;
    g_room_event_request = 0;
    g_room_snapshot_request = 0;
    g_room_snapshot.clear();
}

void EosTransport::host_stopped() {
    g_accepting = false;
    g_room_public = false;
    g_room_attributes.clear();
    g_lobby_announce_code = false;
    g_announced_lobby_id.clear();
    ++g_lobby_generation;
    lobby_changed();
    invalidate_room_search();
}

// ---- Lobby advertisement ---------------------------------------------------------------------

bool valid_room_key(std::string_view key) {
    if (key.empty() || key.size() > kRoomMaxKeySize || key.front() < 'A' || key.front() > 'Z')
        return false;
    return std::all_of(key.begin(), key.end(), [](char c) {
        return (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
    });
}

bool valid_room_value(std::string_view value) {
    return value.size() <= kRoomMaxValueSize && value.find_first_of("\t\n\r\0", 0, 4) == std::string_view::npos &&
           (value.empty() || MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                                                 static_cast<int>(value.size()), nullptr, 0) != 0);
}

bool valid_mission_filter(std::string_view missions) {
    if (missions.empty())
        return true;
    std::unordered_set<std::string_view> seen;
    for (;;) {
        const size_t separator = missions.find(';');
        const auto id = missions.substr(0, separator);
        if (id.empty() || id.size() > kMissionIdMaxSize || !valid_room_value(id) || !seen.insert(id).second)
            return false;
        for (size_t i = 0; i < id.size(); ++i) {
            const auto byte = static_cast<unsigned char>(id[i]);
            if (byte < 0x20 || byte == 0x7f)
                return false;
            if (byte == 0xc2 && i + 1 < id.size() && static_cast<unsigned char>(id[i + 1]) <= 0x9f)
                return false; // UTF-8 encoding of C1 controls; validity was checked above.
        }
        if (separator == std::string_view::npos)
            return true;
        missions.remove_prefix(separator + 1);
    }
}

bool has_room_schema(const RoomAttributes &attributes) {
    const auto schema = attributes.find(kRoomSchemaAttribute);
    return schema != attributes.end() && schema->second == kRoomSchema;
}

bool parse_room_packet(std::string_view packet, RoomAttributes &attributes) {
    if (packet.size() > kRoomMaxPacketSize || (!packet.empty() && packet.back() != '\n'))
        return false;
    while (!packet.empty()) {
        const size_t newline = packet.find('\n');
        const auto line = packet.substr(0, newline);
        const size_t tab = line.find('\t');
        if (tab == std::string_view::npos || attributes.size() == kRoomMaxAttributes)
            return false;
        const auto key = line.substr(0, tab);
        const auto value = line.substr(tab + 1);
        if (!valid_room_key(key) || key == kCodeAttribute || key == kPublicAttribute || !valid_room_value(value) ||
            !attributes.emplace(key, value).second)
            return false;
        packet.remove_prefix(newline + 1);
    }
    return true;
}

void add_string_attribute(eos::HLobbyModification modification, const char *key, const std::string &value,
                          eos::Result *result) {
    if (*result != eos::kSuccess)
        return;
    eos::LobbyAttributeData data{};
    data.ApiVersion = eos::LobbyAttributeData::kApiVersion;
    data.Key = key;
    data.Value.AsUtf8 = value.c_str();
    data.ValueType = eos::kAttributeString;
    eos::LobbyModificationAddAttributeOptions options{};
    options.ApiVersion = eos::LobbyModificationAddAttributeOptions::kApiVersion;
    options.Attribute = &data;
    options.Visibility = eos::kLobbyAttributePublic;
    *result = g_api.lobby_modification_add_attribute(modification, &options);
}

bool lobby_missing(eos::Result result) {
    return result == eos::kNotFound || result == eos::kLobbyInvalidSession;
}

void forget_lobby(LobbyRecord &record) {
    record.id.clear();
    record.published_keys.clear();
    record.pending_keys.clear();
    record.destroy_retry_at = 0;
}

void lobby_update_finished(LobbyRecord &record, uint64_t revision, eos::Result result, const char *failure,
                           bool lost_lobby = false) {
    record.pending = false;
    if (lost_lobby)
        forget_lobby(record);
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (lost_lobby && record.invite) {
        g_announced_lobby_id.clear();
        g_lobby_announce_code = g_accepting;
    }
    const uint64_t desired_revision = record.invite ? g_lobby_generation : g_lobby_revision;
    if (!g_running.load(std::memory_order_acquire) || !g_accepting ||
        (!record.invite && !g_room_public) || record.generation != g_lobby_generation || revision != desired_revision)
        return;
    if (result != eos::kSuccess) {
        if (record.failed_revision != revision) {
            const std::string message = std::string(failure) + ": " + result_text(result);
            if (record.invite)
                event(REALMS_EOS_EVENT_HOST_CODE_FAILED, std::to_string(record.generation), {}, message, result);
            else
                event(REALMS_EOS_EVENT_LOG, {}, "Realms", message, result);
        }
        record.failed_revision = revision;
        record.publish_retry_at = GetTickCount64() + kLobbyRetryMs;
        return;
    }
    record.failed_revision = 0;
    if (record.invite && g_lobby_announce_code) {
        g_lobby_announce_code = false;
        g_announced_lobby_id = record.id;
        event(REALMS_EOS_EVENT_HOST_CODE, {}, g_lobby_code, record.id);
    }
}

void publish_directory(uint64_t revision, const RoomAttributes &attributes) {
    auto &record = g_directory_lobby;
    eos::LobbyUpdateLobbyModificationOptions options{};
    options.ApiVersion = eos::LobbyUpdateLobbyModificationOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    options.LobbyId = record.id.c_str();
    eos::HLobbyModification modification = nullptr;
    eos::Result result = g_api.lobby_update_lobby_modification(g_lobby, &options, &modification);
    const bool lost_lobby = lobby_missing(result);
    // Only the directory publishes attributes. Neither record publishes the invite code or its ID.
    for (const auto &key : record.published_keys) {
        if (result != eos::kSuccess)
            break;
        if (attributes.find(key) != attributes.end())
            continue;
        eos::LobbyModificationRemoveAttributeOptions remove{};
        remove.ApiVersion = eos::LobbyModificationRemoveAttributeOptions::kApiVersion;
        remove.Key = key.c_str();
        result = g_api.lobby_modification_remove_attribute(modification, &remove);
    }
    add_string_attribute(modification, kPublicAttribute, "1", &result);
    for (const auto &[key, value] : attributes)
        add_string_attribute(modification, key.c_str(), value, &result);
    if (result != eos::kSuccess) {
        if (modification)
            g_api.lobby_modification_release(modification);
        lobby_update_finished(record, revision, result, "Could not prepare the EOS room directory", lost_lobby);
        return;
    }
    eos::LobbyUpdateLobbyOptions update{};
    update.ApiVersion = eos::LobbyUpdateLobbyOptions::kApiVersion;
    update.LobbyModificationHandle = modification;
    record.pending_keys.clear();
    for (const auto &entry : attributes)
        record.pending_keys.insert(entry.first);
    record.pending = true;
    g_api.lobby_update_lobby(g_lobby, &update, &record, [](const eos::LobbyUpdateLobbyCallbackInfo *info) {
        if (info->ResultCode == eos::kOperationWillRetry)
            return;
        auto &record = *static_cast<LobbyRecord *>(info->ClientData);
        // A superseded revision may still have changed this directory's actual attributes.
        if (info->ResultCode == eos::kSuccess)
            record.published_keys.swap(record.pending_keys);
        record.pending_keys.clear();
        lobby_update_finished(record, record.attempted_revision, info->ResultCode,
                              "Could not publish the EOS room directory", lobby_missing(info->ResultCode));
    });
    g_api.lobby_modification_release(modification);
}

void create_lobby(LobbyRecord &record, uint64_t generation) {
    eos::LobbyCreateLobbyOptions options{};
    options.ApiVersion = eos::LobbyCreateLobbyOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    // Both records only identify the host. Actual game membership stays in Realms.
    options.MaxLobbyMembers = 2;
    options.PermissionLevel = record.invite ? eos::kLobbyPermissionJoinViaPresence : eos::kLobbyPermissionPublicAdvertised;
    options.bPresenceEnabled = eos::kFalse;
    options.bAllowInvites = eos::kFalse;
    options.BucketId = kLobbyBucket;
    options.bDisableHostMigration = eos::kTrue;
    options.bEnableRTCRoom = eos::kFalse;
    options.bEnableJoinById = eos::kFalse;
    options.bRejoinAfterKickRequiresInvite = eos::kFalse;
    options.bCrossplayOptOut = eos::kFalse;
    const std::string invite_id = record.invite ? std::string(kInviteLobbyPrefix) + g_lobby_code : std::string();
    // The directory keeps EOS's random ID, unrelated to the code-derived hidden lookup ID.
    options.LobbyId = record.invite ? invite_id.c_str() : nullptr;
    record.generation = generation;
    record.pending = true;
    g_api.lobby_create_lobby(g_lobby, &options, &record, [](const eos::LobbyCreateLobbyCallbackInfo *info) {
        if (info->ResultCode == eos::kOperationWillRetry)
            return;
        auto &record = *static_cast<LobbyRecord *>(info->ClientData);
        const uint64_t revision = record.attempted_revision;
        if (info->ResultCode != eos::kSuccess || !info->LobbyId || !*info->LobbyId) {
            const auto result = info->ResultCode == eos::kSuccess ? eos::kNotFound : info->ResultCode;
            lobby_update_finished(record, revision, result, record.invite ? "Could not create the EOS invite lookup" :
                                                                          "Could not create the EOS room directory");
            return;
        }
        // Retain even a stale result until this record's reconcile can remove it.
        record.id = info->LobbyId;
        record.published_keys.clear();
        if (!record.invite)
            record.attempted_revision = 0; // Publish directory metadata on the next worker tick.
        lobby_update_finished(record, revision, eos::kSuccess, "");
    });
}

void destroy_lobby(LobbyRecord &record) {
    eos::LobbyDestroyLobbyOptions options{};
    options.ApiVersion = eos::LobbyDestroyLobbyOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    options.LobbyId = record.id.c_str();
    record.pending = true;
    g_api.lobby_destroy_lobby(g_lobby, &options, &record, [](const eos::LobbyDestroyLobbyCallbackInfo *info) {
        if (info->ResultCode == eos::kOperationWillRetry)
            return;
        auto &record = *static_cast<LobbyRecord *>(info->ClientData);
        record.pending = false;
        if (info->ResultCode == eos::kSuccess || lobby_missing(info->ResultCode)) {
            forget_lobby(record);
            record.attempted_revision = 0;
        } else {
            // Keep this record's ID until cleanup succeeds; never clear the other record.
            record.destroy_retry_at = GetTickCount64() + kLobbyRetryMs;
            locked_event(REALMS_EOS_EVENT_LOG, {}, "Realms", std::string("Could not destroy the EOS ") +
                         (record.invite ? "invite lookup: " : "room directory: ") + result_text(info->ResultCode),
                         info->ResultCode);
        }
    });
}

bool lobby_needs_publish(const LobbyRecord &record, uint64_t revision, uint64_t now) {
    return revision != record.attempted_revision ||
           (revision == record.failed_revision && now >= record.publish_retry_at);
}

void reconcile_record(LobbyRecord &record, bool wanted, uint64_t generation, uint64_t revision,
                      const RoomAttributes &attributes, uint64_t now) {
    if (record.pending)
        return;
    if (!record.id.empty() && (!wanted || generation != record.generation)) {
        if (now >= record.destroy_retry_at)
            destroy_lobby(record);
    } else if (wanted && lobby_needs_publish(record, revision, now)) {
        record.attempted_revision = revision;
        if (record.id.empty()) {
            if (record.invite && g_lobby_code_generation != generation) {
                g_lobby_code = generate_code();
                g_lobby_code_generation = generation;
            }
            create_lobby(record, generation);
        } else if (!record.invite) {
            publish_directory(revision, attributes);
        }
    }
}

// Records are independent. Each record serializes its own create/update/destroy callbacks.
void reconcile_lobby() {
    const uint64_t now = GetTickCount64();
    bool accepting = false;
    bool publicly_listed = false;
    uint64_t generation = 0;
    uint64_t revision = 0;
    RoomAttributes attributes;
    {
        std::lock_guard<std::mutex> lock(g_bridge.mutex());
        g_lobby_dirty = false;
        if (!g_lobby || !g_local_user)
            return;
        accepting = g_running.load(std::memory_order_acquire) && g_accepting;
        publicly_listed = accepting && g_room_public;
        generation = g_lobby_generation;
        revision = g_lobby_revision;
        if (publicly_listed && !g_directory_lobby.pending && !g_directory_lobby.id.empty() &&
            generation == g_directory_lobby.generation && lobby_needs_publish(g_directory_lobby, revision, now))
            attributes = g_room_attributes;
    }
    reconcile_record(g_invite_lobby, accepting, generation, generation, {}, now);
    reconcile_record(g_directory_lobby, publicly_listed, generation, revision, attributes, now);
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (accepting && g_lobby_announce_code && !g_invite_lobby.pending && !g_invite_lobby.id.empty() &&
        g_invite_lobby.generation == g_lobby_generation) {
        g_lobby_announce_code = false;
        g_announced_lobby_id = g_invite_lobby.id;
        event(REALMS_EOS_EVENT_HOST_CODE, {}, g_lobby_code, g_invite_lobby.id);
    }
}

// ---- Lobby searches --------------------------------------------------------------------------

std::string lobby_owner(eos::HLobbyDetails details) {
    eos::LobbyDetailsGetLobbyOwnerOptions options{};
    options.ApiVersion = eos::LobbyDetailsGetLobbyOwnerOptions::kApiVersion;
    return user_text(g_api.lobby_details_get_lobby_owner(details, &options));
}

bool read_room(eos::HLobbyDetails details, RoomResult &room) {
    // These APIs enumerate lobby-level attributes, not lobby member attributes.
    eos::LobbyDetailsGetAttributeCountOptions count_options{};
    count_options.ApiVersion = eos::LobbyDetailsGetAttributeCountOptions::kApiVersion;
    const uint32_t count = g_api.lobby_details_get_attribute_count(details, &count_options);
    if (count > eos::kLobbyMaxAttributes)
        return false;

    RoomAttributes attributes;
    bool publicly_listed = false;
    size_t packet_size = 0;
    eos::LobbyDetailsCopyAttributeByIndexOptions copy{};
    copy.ApiVersion = eos::LobbyDetailsCopyAttributeByIndexOptions::kApiVersion;
    for (uint32_t i = 0; i < count; ++i) {
        copy.AttrIndex = i;
        eos::LobbyAttribute *raw = nullptr;
        const auto result = g_api.lobby_details_copy_attribute_by_index(details, &copy, &raw);
        const std::unique_ptr<eos::LobbyAttribute, eos::Api::lobby_attribute_release_function> attribute(
            raw, g_api.lobby_attribute_release);
        if (result != eos::kSuccess || !attribute || !attribute->Data)
            return false;
        const auto &data = *attribute->Data;
        if (attribute->Visibility != eos::kLobbyAttributePublic || data.ValueType != eos::kAttributeString)
            continue;
        if (!data.Key)
            return false;
        std::string key(data.Key, strnlen(data.Key, kRoomMaxKeySize + 1));
        // EOS may canonicalize attribute names; use the wire format's uppercase keys on read.
        for (char &c : key)
            if (c >= 'a' && c <= 'z')
                c = static_cast<char>(c - 'a' + 'A');
        if (!valid_room_key(key))
            return false;
        if (key == kCodeAttribute)
            continue;
        if (!data.Value.AsUtf8)
            return false;
        const std::string_view value(data.Value.AsUtf8, strnlen(data.Value.AsUtf8, kRoomMaxValueSize + 1));
        if (key == kPublicAttribute) {
            if (publicly_listed || value != "1")
                return false;
            publicly_listed = true;
            continue;
        }
        packet_size += key.size() + 2 + value.size(); // TAB and LF.
        if (packet_size > kRoomMaxPacketSize || attributes.size() == kRoomMaxAttributes ||
            !valid_room_value(value) || !attributes.emplace(key, value).second)
            return false;
    }
    if (!publicly_listed || !has_room_schema(attributes))
        return false;
    room.remote = lobby_owner(details);
    if (!valid_user_text(room.remote.c_str()))
        return false;
    room.payload.reserve(packet_size);
    for (const auto &[key, value] : attributes) {
        room.payload.append(key);
        room.payload.push_back('\t');
        room.payload.append(value);
        room.payload.push_back('\n');
    }
    return true;
}

// Requires the bridge mutex.
uint32_t &active_search(const SearchContext &context) {
    return context.code.empty() ? g_active_room_search : g_active_code_lookup;
}

bool search_is_active(const SearchContext &context) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    return g_running.load(std::memory_order_acquire) && active_search(context) == context.request_id;
}

void search_finished(const SearchContext &context, eos::Result result, const std::string &message,
                     const std::string &owner = {}, std::vector<RoomResult> rooms = {}) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    auto &active = active_search(context);
    if (active != context.request_id || !g_running.load(std::memory_order_acquire))
        return;
    active = 0;
    const auto id = context.request_id;
    const std::string request = std::to_string(id);
    if (context.code.empty()) {
        g_room_event_request = id;
        if (result == eos::kSuccess) {
            g_room_snapshot = std::move(rooms);
            g_room_snapshot_request = id;
            event(REALMS_EOS_EVENT_ROOMS_FOUND, {}, request, {}, static_cast<int>(g_room_snapshot.size()), id);
        } else {
            event(REALMS_EOS_EVENT_ROOMS_FAILED, {}, request, message, result, id);
        }
    } else {
        g_code_event_request = id;
        if (result == eos::kSuccess) {
            event(REALMS_EOS_EVENT_CODE_RESOLVED, owner, request, {}, 0, id);
        } else {
            event(REALMS_EOS_EVENT_CODE_FAILED, {}, request, message,
                  result == eos::kNotFound ? REALMS_EOS_CODE_ERROR_NOT_FOUND : REALMS_EOS_CODE_ERROR_SERVICE, id);
        }
    }
}

void found_lobbies(const eos::LobbySearchFindCallbackInfo *info) {
    if (info->ResultCode == eos::kOperationWillRetry)
        return;
    const auto search = static_cast<eos::HLobbySearch>(info->ClientData);
    const auto it = g_searches.find(search);
    if (it == g_searches.end())
        return;
    const SearchContext context = std::move(it->second);
    g_searches.erase(it);
    if (!search_is_active(context)) {
        g_api.lobby_search_release(search);
        return;
    }
    const bool public_search = context.code.empty();
    eos::Result result = info->ResultCode;
    std::string message;
    std::string owner;
    std::vector<RoomResult> rooms;
    if (result == eos::kSuccess) {
        eos::LobbySearchGetSearchResultCountOptions count_options{};
        count_options.ApiVersion = eos::LobbySearchGetSearchResultCountOptions::kApiVersion;
        const uint32_t count = g_api.lobby_search_get_search_result_count(search, &count_options);
        if (!public_search && count > 1) {
            result = eos::kDuplicateNotAllowed;
            message = "Multiple hosts use this EOS invite code (code collision)";
        } else {
            for (uint32_t i = 0; i < (std::min)(count, context.max_results); ++i) {
                eos::LobbySearchCopySearchResultByIndexOptions copy{};
                copy.ApiVersion = eos::LobbySearchCopySearchResultByIndexOptions::kApiVersion;
                copy.LobbyIndex = i;
                eos::HLobbyDetails details = nullptr;
                const auto copied = g_api.lobby_search_copy_search_result_by_index(search, &copy, &details);
                if (copied == eos::kSuccess && details) {
                    if (public_search) {
                        RoomResult room;
                        if (read_room(details, room))
                            rooms.push_back(std::move(room));
                    } else {
                        owner = lobby_owner(details);
                    }
                }
                if (details)
                    g_api.lobby_details_release(details);
                if (!public_search && copied != eos::kSuccess)
                    result = copied;
            }
            if (!public_search && result == eos::kSuccess && owner.empty())
                result = eos::kNotFound;
        }
    }
    g_api.lobby_search_release(search);
    if (result != eos::kSuccess && message.empty()) {
        if (public_search)
            message = "EOS room search failed: " + result_text(result);
        else if (result == eos::kNotFound)
            message = "No host uses this invite code";
        else
            message = "EOS invite search failed: " + result_text(result);
    }
    search_finished(context, result, message, owner, std::move(rooms));
}

void start_search(SearchContext context) {
    if (!search_is_active(context))
        return;
    if (!g_local_user || !g_lobby) {
        search_finished(context, eos::kNoConnection, "EOS is not signed in");
        return;
    }
    const bool public_search = context.code.empty();
    eos::LobbyCreateLobbySearchOptions options{};
    options.ApiVersion = eos::LobbyCreateLobbySearchOptions::kApiVersion;
    options.MaxResults = context.max_results;
    eos::HLobbySearch search = nullptr;
    eos::Result result = g_api.lobby_create_lobby_search(g_lobby, &options, &search);
    auto parameter = [&](const char *key, const char *value, int32_t comparison = eos::kComparisonEqual) {
        if (result != eos::kSuccess)
            return;
        eos::LobbyAttributeData data{};
        data.ApiVersion = eos::LobbyAttributeData::kApiVersion;
        data.Key = key;
        data.Value.AsUtf8 = value;
        data.ValueType = eos::kAttributeString;
        eos::LobbySearchSetParameterOptions parameter_options{};
        parameter_options.ApiVersion = eos::LobbySearchSetParameterOptions::kApiVersion;
        parameter_options.Parameter = &data;
        parameter_options.ComparisonOp = comparison;
        result = g_api.lobby_search_set_parameter(search, &parameter_options);
    };
    auto list_parameter = [&](const char *key, const std::string &values, bool exclude = false) {
        if (values.empty())
            return;
        // Lobby ANYOF and NOTANYOF take one semicolon-delimited string per attribute.
        const auto include_op = values.find(';') == std::string::npos ? eos::kComparisonEqual : eos::kComparisonAnyOf;
        parameter(key, values.c_str(), exclude ? eos::kComparisonNotAnyOf : include_op);
    };
    if (public_search) {
        parameter(eos::kLobbySearchBucketId, kLobbyBucket);
        parameter(kPublicAttribute, "1");
        parameter(kRoomSchemaAttribute, kRoomSchema);
        parameter(kJoinableAttribute, "1");
        const auto &filters = context.filters;
        if (filters.password_required >= 0)
            parameter(kPasswordRequiredAttribute, filters.password_required == 1 ? "1" : "0");
        list_parameter(kMissionAttribute, filters.mission_ids, filters.mission_exclude);
        std::string difficulties;
        for (size_t i = 0; i < std::size(kDifficultyGroups); ++i) {
            if ((filters.difficulty_mask & (uint32_t{1} << i)) == 0)
                continue;
            if (!difficulties.empty())
                difficulties.push_back(';');
            difficulties.append(kDifficultyGroups[i]);
        }
        list_parameter(kDifficultyGroupAttribute, difficulties);
        std::string regions;
        for (size_t i = 0; i < std::size(kRegions); ++i) {
            if ((filters.region_mask & (uint32_t{1} << i)) == 0)
                continue;
            if (!regions.empty())
                regions.push_back(';');
            regions.append(kRegions[i]);
        }
        list_parameter(kRegionAttribute, regions);
    } else if (result == eos::kSuccess) {
        const std::string invite_id = std::string(kInviteLobbyPrefix) + context.code;
        eos::LobbySearchSetLobbyIdOptions exact{};
        exact.ApiVersion = eos::LobbySearchSetLobbyIdOptions::kApiVersion;
        exact.LobbyId = invite_id.c_str();
        result = g_api.lobby_search_set_lobby_id(search, &exact);
    }
    if (result != eos::kSuccess) {
        if (search)
            g_api.lobby_search_release(search);
        // A setup error is a service error even if the SDK returns NotFound.
        search_finished(context, !public_search && result == eos::kNotFound ? eos::kInvalidParameters : result,
                        std::string("Could not prepare the EOS ") + (public_search ? "room" : "invite") +
                            " search: " + result_text(result));
        return;
    }
    if (!search_is_active(context)) {
        g_api.lobby_search_release(search);
        return;
    }
    eos::LobbySearchFindOptions find{};
    find.ApiVersion = eos::LobbySearchFindOptions::kApiVersion;
    find.LocalUserId = g_local_user;
    g_searches.emplace(search, std::move(context));
    g_api.lobby_search_find(search, &find, search, found_lobbies);
}

// ---- P2P -------------------------------------------------------------------------------------

void register_p2p_notifications() {
    eos::P2PAddNotifyOptions options{};
    options.ApiVersion = eos::P2PAddNotifyOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    options.SocketId = &g_socket;
    if (g_connection_request == eos::kInvalidNotificationId)
        g_connection_request = g_api.p2p_add_notify_peer_connection_request(
            g_p2p, &options, nullptr, [](const eos::P2PIncomingConnectionRequestInfo *info) {
                const std::string remote = user_text(info->RemoteUserId);
                std::lock_guard<std::mutex> lock(g_bridge.mutex());
                BridgePeer *peer = remote.empty() ? nullptr : g_bridge.find_remote(remote, false);
                if (peer == nullptr && g_accepting && !remote.empty() && g_bridge.has_capacity()) {
                    bool inserted = false;
                    const uint64_t link = link_for(remote, &inserted);
                    peer = g_bridge.add_incoming(link, remote);
                    if (peer == nullptr && inserted)
                        g_links.erase(link);
                }
                if (peer == nullptr) {
                    if (!remote.empty())
                        close_connection(remote);
                    return;
                }
                const eos::P2PConnectionOptions accept = connection_options(remote);
                const eos::Result result = g_api.p2p_accept_connection(g_p2p, &accept);
                if (result != eos::kSuccess) {
                    g_bridge.fail(*peer, "Could not accept the EOS connection", result);
                    return;
                }
                g_bridge.connected(*peer);
            });
    if (g_connection_established == eos::kInvalidNotificationId)
        g_connection_established = g_api.p2p_add_notify_peer_connection_established(
            g_p2p, &options, nullptr, [](const eos::P2PPeerConnectionEstablishedInfo *info) {
                const std::string remote = user_text(info->RemoteUserId);
                std::lock_guard<std::mutex> lock(g_bridge.mutex());
                if (const BridgePeer *peer = g_bridge.client_peer(); peer && peer->remote == remote)
                    g_snapshot.client_network_type = info->NetworkType;
            });
    if (g_connection_closed == eos::kInvalidNotificationId)
        g_connection_closed = g_api.p2p_add_notify_peer_connection_closed(
            g_p2p, &options, nullptr, [](const eos::P2PRemoteConnectionClosedInfo *info) {
                // A local close is handled by the bridge; its SDK echo may arrive after the peer reconnects.
                if (info->Reason == eos::kP2PClosedByLocalUser)
                    return;
                static constexpr const char *kReasons[] = {
                    "unknown",          "closed locally",    "closed by peer",       "timed out",
                    "too many connections", "invalid message", "invalid data",        "connection failed",
                    "connection closed", "negotiation failed", "unexpected error",   "connection ignored",
                };
                const std::string remote = user_text(info->RemoteUserId);
                const char *reason = info->Reason >= 0 && info->Reason < static_cast<int32_t>(std::size(kReasons))
                                         ? kReasons[info->Reason]
                                         : "unknown";
                const std::string message = std::string("EOS connection ") + reason;
                std::lock_guard<std::mutex> lock(g_bridge.mutex());
                for (bool client : {true, false})
                    if (BridgePeer *peer = g_bridge.find_remote(remote, client)) {
                        g_links.erase(peer->link);
                        g_bridge.closed(*peer, message.c_str(), info->Reason);
                    }
            });
}

void unregister_p2p_notifications() {
    if (g_p2p == nullptr)
        return;
    if (g_connection_request != eos::kInvalidNotificationId)
        g_api.p2p_remove_notify_peer_connection_request(g_p2p, g_connection_request);
    if (g_connection_established != eos::kInvalidNotificationId)
        g_api.p2p_remove_notify_peer_connection_established(g_p2p, g_connection_established);
    if (g_connection_closed != eos::kInvalidNotificationId)
        g_api.p2p_remove_notify_peer_connection_closed(g_p2p, g_connection_closed);
    g_connection_request = g_connection_established = g_connection_closed = eos::kInvalidNotificationId;
}

// Requires the bridge mutex.
void receive_packets() {
    eos::P2PReceivePacketOptions options{};
    options.ApiVersion = eos::P2PReceivePacketOptions::kApiVersion;
    options.LocalUserId = g_local_user;
    options.MaxDataSizeBytes = eos::kP2PMaxPacketSize;
    options.RequestedChannel = nullptr;
    for (int i = 0; i < kReceiveBatch; ++i) {
        eos::ProductUserId sender = nullptr;
        eos::P2PSocketId socket{};
        uint8_t channel = 0;
        uint32_t size = 0;
        const eos::Result result = g_api.p2p_receive_packet(g_p2p, &options, &sender, &socket, &channel,
                                                            g_receive_buffer.data(), &size);
        if (result != eos::kSuccess) {
            if (result != eos::kNotFound) {
                const uint64_t now = GetTickCount64();
                if (now - g_last_receive_error_tick >= 5000) {
                    g_last_receive_error_tick = now;
                    event(REALMS_EOS_EVENT_LOG, {}, "Realms",
                          std::string("EOS packet receive failed: ") + result_text(result), result);
                }
            }
            return;
        }
        if (std::strcmp(socket.SocketName, kSocketName) != 0)
            continue;
        const std::string remote = user_text(sender);
        BridgePeer *peer = g_bridge.client_peer();
        if (peer == nullptr || peer->remote != remote)
            peer = g_bridge.find_remote(remote, false);
        if (peer != nullptr)
            g_bridge.receive(*peer, g_receive_buffer.data(), size);
    }
}

// ---- Login -----------------------------------------------------------------------------------

void logged_in(eos::ProductUserId user) {
    g_local_user = user;
    const std::string id = user_text(user);
    register_p2p_notifications();
    eos::P2PSetRelayControlOptions relay{};
    relay.ApiVersion = eos::P2PSetRelayControlOptions::kApiVersion;
    relay.RelayControl = eos::kRelayAllowRelays;
    g_api.p2p_set_relay_control(g_p2p, &relay);
    eos::P2PQueryNATTypeOptions nat{};
    nat.ApiVersion = eos::P2PQueryNATTypeOptions::kApiVersion;
    g_api.p2p_query_nat_type(g_p2p, &nat, nullptr, [](const eos::P2PQueryNATTypeCompleteInfo *info) {
        if (info->ResultCode != eos::kSuccess)
            return;
        std::lock_guard<std::mutex> lock(g_bridge.mutex());
        g_snapshot.nat_type = info->NATType;
    });
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    invalidate_cached_link_handles();
    const bool refreshed = g_snapshot.state == REALMS_EOS_STATE_READY;
    g_snapshot.state = REALMS_EOS_STATE_READY;
    g_snapshot.last_result = eos::kSuccess;
    g_snapshot.local_id = id;
    if (!refreshed)
        event(REALMS_EOS_EVENT_LOGIN_SUCCEEDED, id);
}

void login() {
    eos::ConnectCredentials credentials{};
    credentials.ApiVersion = eos::ConnectCredentials::kApiVersion;
    credentials.Token = nullptr;
    credentials.Type = eos::kExternalCredentialDeviceIdAccessToken;
    eos::ConnectUserLoginInfo info{};
    info.ApiVersion = eos::ConnectUserLoginInfo::kApiVersion;
    info.DisplayName = g_display_name.c_str();
    eos::ConnectLoginOptions options{};
    options.ApiVersion = eos::ConnectLoginOptions::kApiVersion;
    options.Credentials = &credentials;
    options.UserLoginInfo = &info;
    g_api.connect_login(g_connect, &options, nullptr, [](const eos::ConnectLoginCallbackInfo *result) {
        if (result->ResultCode == eos::kSuccess) {
            logged_in(result->LocalUserId);
            return;
        }
        if (result->ResultCode != eos::kInvalidUser) {
            sign_in_failed("EOS sign-in failed", result->ResultCode);
            return;
        }
        // First sign-in from this device: create the product user bound to the device credential.
        eos::ConnectCreateUserOptions create{};
        create.ApiVersion = eos::ConnectCreateUserOptions::kApiVersion;
        create.ContinuanceToken = result->ContinuanceToken;
        g_api.connect_create_user(g_connect, &create, nullptr, [](const eos::ConnectCreateUserCallbackInfo *created) {
            if (created->ResultCode == eos::kSuccess)
                logged_in(created->LocalUserId);
            else
                sign_in_failed("Could not create the EOS user", created->ResultCode);
        });
    });
}

void begin_login() {
    set_state(REALMS_EOS_STATE_LOGGING_IN);
    eos::ConnectCreateDeviceIdOptions options{};
    options.ApiVersion = eos::ConnectCreateDeviceIdOptions::kApiVersion;
    options.DeviceModel = "PC Windows";
    g_api.connect_create_device_id(g_connect, &options, nullptr,
                                   [](const eos::ConnectCreateDeviceIdCallbackInfo *info) {
                                       if (info->ResultCode == eos::kSuccess ||
                                           info->ResultCode == eos::kDuplicateNotAllowed)
                                           login();
                                       else
                                           sign_in_failed("Could not create the EOS device identity", info->ResultCode);
                                   });
}

// ---- Platform lifecycle ----------------------------------------------------------------------

std::wstring runtime_directory() {
    HMODULE module = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&runtime_directory), &module))
        return {};
    std::wstring path(MAX_PATH, L'\0');
    for (;;) {
        const DWORD size = GetModuleFileNameW(module, path.data(), static_cast<DWORD>(path.size()));
        if (size == 0)
            return {};
        if (size < path.size()) {
            path.resize(size);
            break;
        }
        path.resize(path.size() * 2);
    }
    const size_t slash = path.find_last_of(L"\\/");
    return slash == std::wstring::npos ? std::wstring() : path.substr(0, slash + 1);
}

std::string cache_directory() {
    PWSTR base = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &base)))
        return {};
    std::wstring path = std::wstring(base) + L"\\DarktideRealms\\EOS";
    CoTaskMemFree(base);
    SHCreateDirectoryExW(nullptr, path.c_str(), nullptr);
    const int size = WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, nullptr, 0, nullptr, nullptr);
    std::string utf8(static_cast<size_t>(size > 0 ? size : 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, path.c_str(), -1, utf8.data(), size, nullptr, nullptr);
    utf8.resize(std::strlen(utf8.c_str()));
    return utf8;
}

bool configured() { return std::strlen(REALMS_EOS_PRODUCT_ID) != 0 && std::strlen(REALMS_EOS_CLIENT_ID) != 0; }

bool load_library(char *error, int capacity) {
    if (g_library != nullptr)
        return true;
    const std::wstring directory = runtime_directory();
    if (directory.empty())
        return write_error(error, capacity, "Could not locate the Realms runtime directory");
    HMODULE library = LoadLibraryExW((directory + kSdkLibrary).c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (library == nullptr)
        return write_formatted_error(error, capacity, "EOS SDK library could not be loaded: %lu", GetLastError());
    eos::Api api{};
#define REALMS_EOS_RESOLVE(member, symbol, signature)                                                                  \
    api.member = reinterpret_cast<eos::Api::member##_function>(GetProcAddress(library, #symbol));                     \
    if (api.member == nullptr) {                                                                                       \
        FreeLibrary(library);                                                                                          \
        std::snprintf(error, static_cast<size_t>(capacity), "EOS SDK export is missing: %s", #symbol);                \
        return false;                                                                                                  \
    }
    REALMS_EOS_FUNCTIONS(REALMS_EOS_RESOLVE)
#undef REALMS_EOS_RESOLVE
    g_api = api;
    g_library = library;
    return true;
}

void log_message(const eos::LogMessage *message) {
    if (message == nullptr || message->Level > eos::kLogLevelWarning)
        return;
    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (g_log.size() >= kMaximumLogEvents)
        g_log.pop_front();
    BridgeEvent value{};
    value.type = static_cast<BridgeEventType>(REALMS_EOS_EVENT_LOG);
    value.code = message->Level;
    value.text = message->Category ? message->Category : "";
    value.message = message->Message ? message->Message : "";
    g_log.push_back(std::move(value));
}

bool start_platform() {
    if (!g_sdk_initialized) {
        eos::InitializeOptions options{};
        options.ApiVersion = eos::InitializeOptions::kApiVersion;
        options.ProductName = "Darktide Realms";
        options.ProductVersion = "1";
        const eos::Result result = g_api.initialize(&options);
        if (result != eos::kSuccess && result != eos::kAlreadyConfigured) {
            login_failed("EOS SDK initialization failed", result);
            return false;
        }
        g_sdk_initialized = true;
        g_api.logging_set_callback(log_message);
        g_api.logging_set_log_level(eos::kLogCategoryAll, eos::kLogLevelWarning);
    }
    const std::string cache = cache_directory();
    eos::PlatformOptions options{};
    options.ApiVersion = eos::PlatformOptions::kApiVersion;
    options.ProductId = REALMS_EOS_PRODUCT_ID;
    options.SandboxId = REALMS_EOS_SANDBOX_ID;
    options.DeploymentId = REALMS_EOS_DEPLOYMENT_ID;
    options.ClientCredentials.ClientId = REALMS_EOS_CLIENT_ID;
    options.ClientCredentials.ClientSecret = REALMS_EOS_CLIENT_SECRET;
    options.bIsServer = eos::kFalse;
    // The overlay would hook the game's renderer, and Realms never needs it.
    options.Flags = eos::kPlatformFlagDisableOverlay | eos::kPlatformFlagDisableSocialOverlay;
    options.CacheDirectory = cache.empty() ? nullptr : cache.c_str();
    g_platform = g_api.platform_create(&options);
    if (g_platform == nullptr) {
        login_failed("EOS platform could not be created", eos::kInvalidParameters);
        return false;
    }
    g_api.platform_set_application_status(g_platform, eos::kApplicationForeground);
    g_api.platform_set_network_status(g_platform, eos::kNetworkOnline);
    g_connect = g_api.platform_get_connect_interface(g_platform);
    g_p2p = g_api.platform_get_p2p_interface(g_platform);
    g_lobby = g_api.platform_get_lobby_interface(g_platform);
    eos::ConnectAddNotifyAuthExpirationOptions expiration{};
    expiration.ApiVersion = eos::ConnectAddNotifyAuthExpirationOptions::kApiVersion;
    g_auth_expiration = g_api.connect_add_notify_auth_expiration(
        g_connect, &expiration, nullptr, [](const eos::ConnectAuthExpirationCallbackInfo *) { login(); });
    begin_login();
    return true;
}

void stop_platform() {
    if (g_platform == nullptr)
        return;
    g_invite_lobby.destroy_retry_at = 0;
    g_directory_lobby.destroy_retry_at = 0;
    reconcile_lobby();
    const uint64_t deadline = GetTickCount64() + kStopTimeoutMs;
    while ((g_invite_lobby.pending || g_directory_lobby.pending ||
            (!g_invite_lobby.id.empty() && g_invite_lobby.destroy_retry_at == 0) ||
            (!g_directory_lobby.id.empty() && g_directory_lobby.destroy_retry_at == 0)) &&
           GetTickCount64() < deadline) {
        g_api.platform_tick(g_platform);
        reconcile_lobby();
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    while (!g_searches.empty()) {
        const auto it = g_searches.begin();
        const auto search = it->first;
        g_searches.erase(it);
        g_api.lobby_search_release(search);
    }
    if (g_local_user != nullptr && g_p2p != nullptr) {
        eos::P2PCloseConnectionsOptions close{};
        close.ApiVersion = eos::P2PCloseConnectionsOptions::kApiVersion;
        close.LocalUserId = g_local_user;
        close.SocketId = &g_socket;
        g_api.p2p_close_connections(g_p2p, &close);
    }
    unregister_p2p_notifications();
    if (g_auth_expiration != eos::kInvalidNotificationId)
        g_api.connect_remove_notify_auth_expiration(g_connect, g_auth_expiration);
    g_auth_expiration = eos::kInvalidNotificationId;
    g_api.platform_release(g_platform);
    g_platform = nullptr;
    g_connect = nullptr;
    g_p2p = nullptr;
    g_lobby = nullptr;
    g_local_user = nullptr;
    g_invite_lobby = LobbyRecord{true};
    g_directory_lobby = {};
    g_lobby_code.clear();
    g_lobby_code_generation = 0;
    g_sign_in_retry_at = 0;
}

void worker_main() {
    g_worker_thread.store(GetCurrentThreadId(), std::memory_order_release);
    start_platform();
    while (g_running.load(std::memory_order_acquire)) {
        std::vector<Command> commands;
        std::vector<std::string> closes;
        {
            std::lock_guard<std::mutex> lock(g_bridge.mutex());
            commands.swap(g_commands);
            closes.swap(g_pending_closes);
        }
        for (const std::string &remote : closes)
            close_connection(remote);
        for (const Command &command : commands)
            command();
        reconcile_lobby();
        if (g_platform != nullptr && g_sign_in_retry_at != 0 && GetTickCount64() >= g_sign_in_retry_at) {
            g_sign_in_retry_at = 0;
            bool signed_in = false;
            {
                std::lock_guard<std::mutex> lock(g_bridge.mutex());
                signed_in = g_snapshot.state == REALMS_EOS_STATE_READY;
            }
            if (signed_in)
                login();
            else
                begin_login();
        }
        if (g_platform != nullptr)
            g_api.platform_tick(g_platform);
        std::unique_lock<std::mutex> lock(g_bridge.mutex());
        if (g_local_user != nullptr && g_p2p != nullptr)
            receive_packets();
        g_bridge.pump(nullptr);
        g_bridge.wake().wait_for(lock, g_bridge.has_peers() ? kActiveWait : kIdleWait, [] {
            return !g_running.load(std::memory_order_acquire) || !g_commands.empty() || g_lobby_dirty;
        });
    }
    {
        std::lock_guard<std::mutex> lock(g_bridge.mutex());
        g_bridge.close_all("Realms EOS stopped");
        g_commands.clear();
        g_pending_closes.clear();
        g_links.clear();
    }
    stop_platform();
    if (g_exiting && g_sdk_initialized) {
        g_api.shutdown();
        g_sdk_initialized = false;
    }
    g_worker_thread.store(0, std::memory_order_release);
}

void queue(Command command) {
    g_commands.push_back(std::move(command));
    g_bridge.wake().notify_one();
}

int queue_room_search(SearchContext context, char *error, int error_capacity) {
    if (context.request_id == 0 || context.max_results == 0 || context.max_results > kRoomMaxResults)
        return write_error(error, error_capacity, "EOS room search requires a nonzero request ID and 1-200 results");
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (!g_running.load(std::memory_order_acquire) || g_snapshot.state != REALMS_EOS_STATE_READY)
        return write_error(error, error_capacity, "EOS is not signed in");
    if (g_active_room_search != 0)
        return write_error(error, error_capacity, "An EOS room search is already active (busy)");
    invalidate_room_search();
    g_active_room_search = context.request_id;
    queue([context = std::move(context)]() mutable { start_search(std::move(context)); });
    return 1;
}

} // namespace
} // namespace realms

using namespace realms;

int RealmsRuntime_EosAvailable(char *error, int error_capacity) {
    if (!configured()) {
        write_error(error, error_capacity, "This build has no EOS configuration");
        return 0;
    }
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    return load_library(error, error_capacity) ? 1 : 0;
}

int RealmsRuntime_EosStart(const char *display_name, char *error, int error_capacity) {
    if (!configured()) {
        write_error(error, error_capacity, "This build has no EOS configuration");
        return 0;
    }
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (g_running.load(std::memory_order_acquire))
        return 1;
    if (g_exiting) {
        write_error(error, error_capacity, "EOS has already been shut down");
        return 0;
    }
    if (!load_library(error, error_capacity))
        return 0;
    if (!g_winsock) {
        WSADATA data{};
        const int result = WSAStartup(MAKEWORD(2, 2), &data);
        if (result != 0) {
            write_formatted_error(error, error_capacity, "EOS bridge WSAStartup failed: %lu", result);
            return 0;
        }
        g_winsock = true;
    }
    std::string name = truncate_utf8(display_name ? display_name : "", kDisplayNameLimit);
    g_display_name = name.empty() ? "Realms" : name;
    g_snapshot = {};
    g_snapshot.state = REALMS_EOS_STATE_STARTING;
    g_bridge.clear_events();
    std::snprintf(g_socket.SocketName, sizeof(g_socket.SocketName), "%s", kSocketName);
    g_socket.ApiVersion = eos::P2PSocketId::kApiVersion;
    g_running.store(true, std::memory_order_release);
    try {
        g_worker = std::thread(worker_main);
    } catch (const std::system_error &) {
        g_running.store(false, std::memory_order_release);
        g_snapshot.state = REALMS_EOS_STATE_STOPPED;
        write_error(error, error_capacity, "Could not start the EOS thread");
        return 0;
    }
    return 1;
}

void RealmsRuntime_EosStop(int exiting) {
    {
        std::lock_guard<std::mutex> lock(g_bridge.mutex());
        g_exiting = g_exiting || exiting != 0;
        if (!g_running.load(std::memory_order_acquire) && !g_worker.joinable())
            return;
        g_running.store(false, std::memory_order_release);
        invalidate_room_search();
        g_active_code_lookup = 0;
        g_code_event_request = 0;
        g_bridge.wake().notify_all();
    }
    if (g_worker.joinable())
        g_worker.join();
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    g_snapshot = {};
    g_accepting = false;
    g_room_public = false;
    g_room_attributes.clear();
    g_lobby_dirty = false;
    g_lobby_announce_code = false;
    g_announced_lobby_id.clear();
    g_bridge.clear_events();
    if (g_winsock)
        WSACleanup();
    g_winsock = false;
}

int RealmsRuntime_EosStartHost(int password_required, char *error, int error_capacity) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (!g_running.load(std::memory_order_acquire) || g_snapshot.state != REALMS_EOS_STATE_READY ||
        !g_local_session_active.load(std::memory_order_acquire)) {
        write_error(error, error_capacity, "A Realms host and EOS sign-in must be active first");
        return 0;
    }
    if (g_bridge.hosting()) {
        // Reattach a new Lua owner after DMF reload without dropping existing peers.
        g_bridge.set_password_required(password_required != 0);
        g_lobby_announce_code = true;
        lobby_changed();
        return 1;
    }
    if (!g_bridge.start_host(password_required != 0, error, error_capacity))
        return 0;
    // Lua applies the current admission mode before enabling any lookup/directory records.
    g_accepting = false;
    g_lobby_announce_code = true;
    ++g_lobby_generation;
    lobby_changed();
    return 1;
}

void RealmsRuntime_EosStopHost() {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    g_bridge.stop_host("Realms host closed");
    g_accepting = false;
}

void RealmsRuntime_EosSetInvitesOpen(int open) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    const bool accepting = open != 0;
    if (accepting == g_accepting || !g_bridge.hosting() || g_snapshot.state != REALMS_EOS_STATE_READY)
        return;
    // Only new players are turned away. Peers that already joined keep their connections.
    g_accepting = accepting;
    g_lobby_announce_code = accepting;
    if (!accepting)
        g_announced_lobby_id.clear();
    lobby_changed();
}

int RealmsRuntime_EosSetRoomAdvertisement(int publicly_listed, const char *payload, char *error,
                                          int error_capacity) {
    if (!payload)
        return write_error(error, error_capacity, "EOS room payload is null");
    const bool is_public = publicly_listed != 0;
    const size_t length = strnlen(payload, REALMS_EOS_ROOM_PAYLOAD_CAPACITY);
    if (length > kRoomMaxPacketSize)
        return write_error(error, error_capacity, "EOS room payload exceeds the Realms advertisement budget");
    RoomAttributes attributes;
    if (!parse_room_packet(std::string_view(payload, length), attributes))
        return write_error(error, error_capacity, "EOS room payload is not a valid attribute packet");
    if (is_public && !has_room_schema(attributes)) {
        const std::string message = std::string("Public EOS room payload requires ROOM_SCHEMA=") + kRoomSchema;
        return write_error(error, error_capacity, message.c_str());
    }
    // Private mode has no public directory. The separate invite lookup carries no room metadata.
    if (!is_public)
        attributes.clear();
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (!g_running.load(std::memory_order_acquire) || g_snapshot.state != REALMS_EOS_STATE_READY || !g_bridge.hosting())
        return write_error(error, error_capacity, "An EOS host must be active to advertise a room");
    if (is_public != g_room_public || g_room_attributes != attributes) {
        g_room_public = is_public;
        g_room_attributes = std::move(attributes);
        lobby_changed();
    }
    return 1;
}

int RealmsRuntime_EosSearchRoomsWithFilters(uint32_t request_id, uint32_t max_results, int32_t password_required,
                                            const char *mission_ids, uint32_t mission_ids_len, uint32_t mission_exclude,
                                            uint32_t difficulty_mask, uint32_t region_mask, char *error, int error_capacity) {
    if (password_required < -1 || password_required > 1)
        return write_error(error, error_capacity, "EOS room search password filter must be -1, 0, or 1");
    if (mission_exclude > 1)
        return write_error(error, error_capacity, "EOS room search mission exclusion mode must be 0 or 1");
    if ((difficulty_mask & ~kDifficultyMask) != 0)
        return write_error(error, error_capacity, "EOS room search difficulty filter has unknown groups");
    if ((region_mask & ~kRegionMask) != 0)
        return write_error(error, error_capacity, "EOS room search region filter has unknown regions");
    // ANYOF/NOTANYOF parameters are not advertisement values. Let EOS report its own
    // query limits through search_finished(), rather than imposing the 900-byte ad budget.
    if (mission_ids_len != 0 && !mission_ids)
        return write_error(error, error_capacity, "EOS room search mission filter is null");
    const std::string_view missions = mission_ids_len ? std::string_view(mission_ids, mission_ids_len) : std::string_view{};
    if (!valid_mission_filter(missions))
        return write_error(error, error_capacity, "EOS room search mission filter has an invalid or duplicate ID");
    RoomSearchFilters filters{password_required, std::string(missions), mission_exclude == 1, difficulty_mask, region_mask};
    return queue_room_search({request_id, max_results, {}, std::move(filters)}, error, error_capacity);
}

void RealmsRuntime_EosCancelSearch(uint32_t request_id) {
    if (request_id == 0)
        return;
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (request_id == g_active_room_search || request_id == g_room_event_request || request_id == g_room_snapshot_request)
        invalidate_room_search();
    if (request_id == g_active_code_lookup)
        g_active_code_lookup = 0;
    if (request_id == g_code_event_request)
        g_code_event_request = 0;
}

int RealmsRuntime_EosReadRoom(uint32_t request_id, uint32_t index, char *remote, int remote_capacity, char *payload,
                              int payload_capacity, char *error, int error_capacity) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (request_id == 0 || request_id != g_room_snapshot_request)
        return write_error(error, error_capacity, "EOS room search snapshot is unavailable for this request");
    if (index >= g_room_snapshot.size())
        return write_error(error, error_capacity, "EOS room search result index is out of range");
    const RoomResult &room = g_room_snapshot[index];
    if (!remote || remote_capacity <= 0 || static_cast<size_t>(remote_capacity) <= room.remote.size())
        return write_error(error, error_capacity, "EOS room owner output buffer is too small");
    if (!payload || payload_capacity <= 0 || static_cast<size_t>(payload_capacity) <= room.payload.size())
        return write_error(error, error_capacity, "EOS room payload output buffer is too small");
    std::memcpy(remote, room.remote.c_str(), room.remote.size() + 1);
    std::memcpy(payload, room.payload.c_str(), room.payload.size() + 1);
    return 1;
}

void RealmsRuntime_EosSetPasswordRequired(int required) {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    g_bridge.set_password_required(required != 0);
}

int RealmsRuntime_EosResolveCodeRequest(uint32_t request_id, const char *code, char *error, int error_capacity) {
    if (request_id == 0)
        return write_error(error, error_capacity, "EOS invite lookup requires a nonzero request ID");
    if (!valid_code(code))
        return write_error(error, error_capacity, "EOS invite code is invalid");
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (!g_running.load(std::memory_order_acquire) || g_snapshot.state != REALMS_EOS_STATE_READY)
        return write_error(error, error_capacity, "EOS is not signed in");
    if (g_active_code_lookup != 0)
        return write_error(error, error_capacity, "An EOS invite lookup is already active (busy)");
    g_active_code_lookup = request_id;
    g_code_event_request = 0;
    queue([context = SearchContext{request_id, 2, code}] { start_search(context); });
    return 1;
}

int RealmsRuntime_EosConnect(const char *remote_id, const char *game_peer_id, int password_supplied, char *error,
                             int error_capacity) {
    uint64_t game_peer = 0;
    if (!valid_user_text(remote_id)) {
        write_error(error, error_capacity, "EOS target identity is invalid");
        return 0;
    }
    if (!parse_hex_id(game_peer_id, &game_peer, "EOS bridge engine peer", error, error_capacity))
        return 0;
    if (game_peer == 0) {
        write_error(error, error_capacity, "EOS bridge engine peer identity is invalid");
        return 0;
    }
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    if (g_snapshot.state != REALMS_EOS_STATE_READY) {
        write_error(error, error_capacity, "EOS is not signed in");
        return 0;
    }
    const std::string remote = remote_id;
    if (remote == g_snapshot.local_id) {
        write_error(error, error_capacity, "Cannot connect to the local EOS user");
        return 0;
    }
    if (g_bridge.client_peer() != nullptr) {
        write_error(error, error_capacity, "An EOS client connection is already active");
        return 0;
    }
    g_bridge.clear_client_events();
    g_snapshot.client_network_type = -1;
    BridgePeer *peer = g_bridge.add_outgoing(link_for(remote), remote, game_peer, password_supplied != 0);
    // Reliable control messages queue until EOS opens the connection, so the peer counts as connected.
    g_bridge.connected(*peer);
    queue([remote] {
        if (g_p2p == nullptr || g_local_user == nullptr)
            return;
        const eos::P2PConnectionOptions options = connection_options(remote);
        const eos::Result result = g_api.p2p_accept_connection(g_p2p, &options);
        if (result != eos::kSuccess) {
            std::lock_guard<std::mutex> lock(g_bridge.mutex());
            if (BridgePeer *active = g_bridge.client_peer(); active != nullptr && active->remote == remote) {
                const std::string message = std::string("Could not open the EOS connection: ") + result_text(result);
                g_bridge.fail(*active, message.c_str(), result);
            }
        }
    });
    return 1;
}

void RealmsRuntime_EosDisconnect() {
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    g_bridge.disconnect_client("Realms client closed");
}

int RealmsRuntime_EosPollEvent(RealmsEosEvent *output, char *error, int error_capacity) {
    if (!output || output->struct_size != sizeof(*output)) {
        write_error(error, error_capacity, "EOS event structure size is invalid");
        return -1;
    }
    BridgeEvent event{};
    int result = 0;
    {
        std::lock_guard<std::mutex> lock(g_bridge.mutex());
        for (;;) {
            result = g_bridge.poll_event(&event);
            if (result <= 0)
                break;
            const auto type = static_cast<uint32_t>(event.type);
            if (type == REALMS_EOS_EVENT_HOST_CODE && event.message != g_announced_lobby_id)
                continue;
            if (type == REALMS_EOS_EVENT_HOST_CODE_FAILED &&
                (!g_accepting || event.remote != std::to_string(g_lobby_generation)))
                continue;
            if (type == REALMS_EOS_EVENT_ROOMS_FOUND || type == REALMS_EOS_EVENT_ROOMS_FAILED) {
                if (event.port != g_room_event_request)
                    continue;
                g_room_event_request = 0;
                event.port = 0; // Do not expose the request tag as a network port.
            } else if (type == REALMS_EOS_EVENT_CODE_RESOLVED || type == REALMS_EOS_EVENT_CODE_FAILED) {
                if (event.port != g_code_event_request)
                    continue;
                g_code_event_request = 0;
                event.port = 0;
            }
            break;
        }
    }
    if (result < 0) {
        write_error(error, error_capacity, "EOS event queue overflowed");
        return -1;
    }
    if (result == 0 && !pop_log(&event))
        return 0;
    *output = {};
    output->struct_size = sizeof(*output);
    output->type = static_cast<uint32_t>(event.type);
    output->code = event.code;
    output->local_port = event.port;
    std::snprintf(output->remote, sizeof(output->remote), "%s", event.remote.c_str());
    std::snprintf(output->text, sizeof(output->text), "%s", event.text.c_str());
    std::snprintf(output->message, sizeof(output->message), "%s", event.message.c_str());
    return 1;
}

int RealmsRuntime_EosStatus(RealmsEosStatus *output, char *error, int error_capacity) {
    if (!output || output->struct_size != sizeof(*output)) {
        write_error(error, error_capacity, "EOS status structure size is invalid");
        return 0;
    }
    std::lock_guard<std::mutex> lock(g_bridge.mutex());
    const BridgeStats &stats = g_bridge.stats();
    *output = {};
    output->struct_size = sizeof(*output);
    output->state = g_snapshot.state;
    output->last_result = g_snapshot.last_result;
    output->nat_type = g_snapshot.nat_type;
    output->hosting = g_accepting ? 1 : 0;
    output->connections = g_bridge.connection_count();
    output->client_port = g_bridge.client_port();
    output->client_network_type = g_snapshot.client_network_type;
    output->sent_bytes = stats.sent_bytes;
    output->received_bytes = stats.received_bytes;
    output->dropped_datagrams = stats.dropped_datagrams;
    output->fragmented_datagrams = stats.fragmented_datagrams;
    return 1;
}
