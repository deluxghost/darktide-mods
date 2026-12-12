#include "realms_bridge.h"

#include <MSWSock.h>
#include <ws2tcpip.h>
#include <algorithm>
#include <cstdio>
#include <cstring>

namespace realms {
namespace {

constexpr uint8_t kProtocol = 1;
constexpr uint8_t kDatagram = 0;
constexpr uint8_t kQuery = 1;
constexpr uint8_t kServerInfo = 2;
constexpr uint8_t kFragment = 3;
constexpr size_t kQuerySize = 2 + sizeof(uint64_t);
constexpr size_t kFragmentHeaderSize = 7;
constexpr uint8_t kMaximumFragments = 8;
constexpr uint64_t kFragmentTimeoutMs = 5000;
constexpr size_t kMaximumEvents = 128;
constexpr size_t kReceiveBatch = 32;
constexpr uint64_t kQueryTimeoutMs = 20000;

void disable_udp_connreset_best_effort(SOCKET socket_handle) {
    BOOL enabled = FALSE;
    DWORD bytes_returned = 0;
    WSAIoctl(socket_handle, SIO_UDP_CONNRESET, &enabled, sizeof(enabled), nullptr, 0, &bytes_returned, nullptr, nullptr);
}

std::vector<Bridge *> &registry() {
    static std::vector<Bridge *> bridges;
    return bridges;
}

bool normalize_endpoint(const sockaddr_storage &address, sockaddr_in6 *endpoint) {
    *endpoint = {};
    endpoint->sin6_family = AF_INET6;
    if (address.ss_family == AF_INET) {
        const auto &ipv4 = reinterpret_cast<const sockaddr_in &>(address);
        endpoint->sin6_port = ipv4.sin_port;
        endpoint->sin6_addr.s6_addr[10] = endpoint->sin6_addr.s6_addr[11] = 0xff;
        std::memcpy(endpoint->sin6_addr.s6_addr + 12, &ipv4.sin_addr, sizeof(ipv4.sin_addr));
    } else if (address.ss_family == AF_INET6) {
        const auto &ipv6 = reinterpret_cast<const sockaddr_in6 &>(address);
        endpoint->sin6_port = ipv6.sin6_port;
        endpoint->sin6_addr = ipv6.sin6_addr;
        endpoint->sin6_scope_id = ipv6.sin6_scope_id;
    } else {
        return false;
    }
    if (endpoint->sin6_port == 0 || IN6_IS_ADDR_UNSPECIFIED(&endpoint->sin6_addr) ||
        IN6_IS_ADDR_MULTICAST(&endpoint->sin6_addr))
        return false;
    // Winsock may report an IPv4 socket as mapped IPv6 in the engine's dual-stack route table.
    if (IN6_IS_ADDR_V4MAPPED(&endpoint->sin6_addr)) {
        endpoint->sin6_scope_id = 0;
        uint32_t ipv4 = 0;
        std::memcpy(&ipv4, endpoint->sin6_addr.s6_addr + 12, sizeof(ipv4));
        ipv4 = ntohl(ipv4);
        if (ipv4 == INADDR_ANY || ipv4 == INADDR_BROADCAST || (ipv4 & 0xf0000000u) == 0xe0000000u)
            return false;
    }
    return true;
}

bool socket_endpoint(SOCKET socket, sockaddr_in6 *endpoint) {
    sockaddr_storage address{};
    int size = sizeof(address);
    return getsockname(socket, reinterpret_cast<sockaddr *>(&address), &size) == 0 &&
           ((address.ss_family == AF_INET && size >= static_cast<int>(sizeof(sockaddr_in))) ||
            (address.ss_family == AF_INET6 && size >= static_cast<int>(sizeof(sockaddr_in6)))) &&
           normalize_endpoint(address, endpoint);
}

bool same_endpoint(const sockaddr_in6 &left, const sockaddr_in6 &right) {
    return left.sin6_port == right.sin6_port && left.sin6_scope_id == right.sin6_scope_id &&
           std::memcmp(&left.sin6_addr, &right.sin6_addr, sizeof(in6_addr)) == 0;
}

uint16_t read_u16(const uint8_t *data) { return static_cast<uint16_t>(data[0] | (data[1] << 8)); }

void write_u16(uint8_t *data, uint16_t value) {
    data[0] = static_cast<uint8_t>(value);
    data[1] = static_cast<uint8_t>(value >> 8);
}

} // namespace

Bridge::Bridge(BridgeTransport &transport)
    : transport_(transport), buffer_(kBridgeMaximumDatagram + 1), staged_(kBridgeMaximumDatagram) {
    registry().push_back(this);
}

bool BridgeTransport::peer_origin(const BridgePeer &, RealmsPeerOrigin *, char *error, int error_capacity) const {
    return write_error(error, error_capacity, "The bridge transport cannot verify this peer identity");
}

BridgePeer *Bridge::find(uint64_t link) {
    for (BridgePeer &peer : peers_)
        if (peer.open && peer.link == link)
            return &peer;
    return nullptr;
}

BridgePeer *Bridge::find_remote(const std::string &remote, bool client) {
    for (BridgePeer &peer : peers_)
        if (peer.open && peer.client == client && peer.remote == remote)
            return &peer;
    return nullptr;
}

BridgePeer *Bridge::client_peer() {
    for (BridgePeer &peer : peers_)
        if (peer.open && peer.client)
            return &peer;
    return nullptr;
}

bool Bridge::has_capacity() const {
    return std::count_if(peers_.begin(), peers_.end(), [](const BridgePeer &peer) {
               return peer.open && !peer.client;
           }) < static_cast<ptrdiff_t>(kMaximumRemotePeers);
}

BridgePeer *Bridge::add_incoming(uint64_t link, const std::string &remote) {
    if (remote.empty() || !hosting_ || !has_capacity())
        return nullptr;
    BridgePeer peer{};
    peer.link = link;
    peer.remote = remote;
    peer.started = GetTickCount64();
    peers_.push_back(std::move(peer));
    wake_.notify_one();
    return &peers_.back();
}

BridgePeer *Bridge::add_outgoing(uint64_t link, const std::string &remote, uint64_t game_peer,
                                 bool password_supplied) {
    BridgePeer peer{};
    peer.link = link;
    peer.remote = remote;
    peer.game_peer = game_peer;
    peer.client = true;
    peer.password_supplied = password_supplied;
    peer.started = GetTickCount64();
    peers_.push_back(std::move(peer));
    wake_.notify_one();
    return &peers_.back();
}

void Bridge::connected(BridgePeer &peer) {
    peer.connected = true;
    wake_.notify_one();
}

void Bridge::closed(BridgePeer &peer, const char *message, int code) {
    // Preflight clients close normally while the password is being entered.
    if (peer.client)
        push_event(BridgeEventType::ClientError, peer.remote, message, code);
    close(peer, message);
}

void Bridge::fail(BridgePeer &peer, const char *message, int code) {
    push_event(peer.client ? BridgeEventType::ClientError : BridgeEventType::HostError, peer.remote, message, code);
    close(peer, message);
}

void Bridge::close(BridgePeer &peer, const char *reason) {
    if (!peer.open)
        return;
    if (peer.client && peer.socket != INVALID_SOCKET)
        closesocket(peer.socket);
    transport_.close(peer.link, reason);
    peer.open = false;
    peer.socket = INVALID_SOCKET;
}

bool Bridge::send(BridgePeer &peer, const void *data, uint32_t size, bool reliable) {
    int code = 0;
    switch (transport_.send(peer.link, data, size, reliable, &code)) {
    case BridgeSendResult::Sent:
        stats_.sent_bytes += size;
        return true;
    case BridgeSendResult::Dropped:
        if (!reliable) {
            // Preserve UDP loss semantics under congestion. Engine reliability owns retransmission.
            ++stats_.dropped_datagrams;
            return true;
        }
        break;
    case BridgeSendResult::Failed:
        break;
    }
    char message[128]{};
    std::snprintf(message, sizeof(message), "%s send queue rejected a message", transport_.name());
    fail(peer, message, code);
    return false;
}

bool Bridge::send_datagram(BridgePeer &peer, const uint8_t *data, uint32_t size) {
    const uint32_t limit = transport_.max_message_size();
    if (size + 1 <= limit) {
        buffer_[0] = kDatagram;
        std::memcpy(buffer_.data() + 1, data, size);
        return send(peer, buffer_.data(), size + 1, false);
    }
    const uint32_t chunk = limit - static_cast<uint32_t>(kFragmentHeaderSize);
    const uint32_t count = (size + chunk - 1) / chunk;
    if (limit <= kFragmentHeaderSize || count > kMaximumFragments || size > BridgeReassembly::kCapacity) {
        ++stats_.dropped_datagrams;
        return true;
    }
    ++stats_.fragmented_datagrams;
    const uint16_t sequence = peer.next_fragment_sequence++;
    uint8_t *fragment = buffer_.data();
    for (uint32_t index = 0; index < count; ++index) {
        const uint32_t offset = index * chunk;
        const uint32_t length = (std::min)(chunk, size - offset);
        fragment[0] = kFragment;
        write_u16(fragment + 1, sequence);
        fragment[3] = static_cast<uint8_t>(index);
        fragment[4] = static_cast<uint8_t>(count);
        write_u16(fragment + 5, static_cast<uint16_t>(offset));
        std::memcpy(fragment + kFragmentHeaderSize, data + offset, length);
        if (!send(peer, fragment, static_cast<uint32_t>(kFragmentHeaderSize + length), false))
            return false;
    }
    return true;
}

void Bridge::receive_fragment(BridgePeer &peer, const uint8_t *data, size_t size) {
    if (size <= kFragmentHeaderSize) {
        fail(peer, "Bridge fragment is invalid");
        return;
    }
    const uint16_t sequence = read_u16(data + 1);
    const uint8_t index = data[3];
    const uint8_t count = data[4];
    const size_t offset = read_u16(data + 5);
    const size_t length = size - kFragmentHeaderSize;
    if (count < 2 || count > kMaximumFragments || index >= count || length == 0 ||
        offset + length > BridgeReassembly::kCapacity) {
        fail(peer, "Bridge fragment is invalid");
        return;
    }
    const uint64_t now = GetTickCount64();
    BridgeReassembly *slot = nullptr;
    for (BridgeReassembly &candidate : peer.reassembly) {
        if (candidate.count != 0 && now - candidate.started_tick > kFragmentTimeoutMs) {
            candidate.count = 0;
            ++stats_.dropped_datagrams;
        }
        if (candidate.count != 0 && candidate.sequence == sequence) {
            slot = &candidate;
        }
    }
    if (slot == nullptr) {
        // Unreliable fragments may be lost, so recycle the stalest slot.
        slot = &*std::min_element(peer.reassembly.begin(), peer.reassembly.end(),
                                  [](const BridgeReassembly &a, const BridgeReassembly &b) {
                                      return (a.count == 0 ? 0 : a.age + 1) < (b.count == 0 ? 0 : b.age + 1);
                                  });
        if (slot->count != 0)
            ++stats_.dropped_datagrams;
        slot->sequence = sequence;
        slot->count = count;
        slot->received = 0;
        slot->size = 0;
        slot->started_tick = now;
        slot->parts = {};
    }
    slot->age = ++peer.reassembly_clock;
    const uint8_t bit = static_cast<uint8_t>(1u << index);
    if (slot->count != count || (slot->received & bit) != 0)
        return;
    std::memcpy(slot->data.data() + offset, data + kFragmentHeaderSize, length);
    slot->parts[index] = {static_cast<uint16_t>(offset), static_cast<uint16_t>(length)};
    slot->received |= bit;
    slot->size = (std::max)(slot->size, static_cast<uint32_t>(offset + length));
    if (slot->received != static_cast<uint8_t>((1u << count) - 1))
        return;
    uint32_t expected_offset = 0;
    bool contiguous = true;
    for (uint8_t part = 0; part < count; ++part) {
        if (slot->parts[part].length == 0 || slot->parts[part].offset != expected_offset) {
            contiguous = false;
            break;
        }
        expected_offset += slot->parts[part].length;
    }
    const uint32_t total_size = slot->size;
    slot->count = 0;
    if (!contiguous || expected_offset != total_size || total_size == 0) {
        ++stats_.dropped_datagrams;
        return;
    }
    deliver(peer, slot->data.data(), static_cast<int>(total_size));
}

void Bridge::receive(BridgePeer &peer, const uint8_t *data, size_t size) {
    if (!peer.open)
        return;
    if (size < 1 || size > kBridgeMaximumDatagram + 1) {
        fail(peer, "Bridge message size is invalid");
        return;
    }
    stats_.received_bytes += size;
    if (data[0] == kQuery && !peer.client && !peer.ready && size == kQuerySize && data[1] == kProtocol) {
        uint64_t game_peer = 0;
        for (size_t i = 0; i < sizeof(game_peer); ++i)
            game_peer |= static_cast<uint64_t>(data[2 + i]) << (i * 8);
        if (game_peer == 0) {
            fail(peer, "Bridge engine peer identity is invalid");
            return;
        }
        peer.game_peer = game_peer;
        const uint8_t reply[] = {kServerInfo, kProtocol, static_cast<uint8_t>(password_required_)};
        if (send(peer, reply, sizeof(reply), true))
            peer.ready = true;
        return;
    }
    if (data[0] == kServerInfo && peer.client && !peer.ready && size == 3 && data[1] == kProtocol && data[2] <= 1) {
        if (data[2] != 0 && !peer.password_supplied) {
            push_event(BridgeEventType::PasswordRequired, peer.remote);
            close(peer, "Waiting for password input locally");
            return;
        }
        uint32_t port = 0;
        if (!open_client_socket(peer, &port)) {
            fail(peer, "Could not create the local bridge socket", WSAGetLastError());
            return;
        }
        peer.ready = true;
        push_event(BridgeEventType::ClientReady, peer.remote, "", 0, port);
        return;
    }
    if (!peer.ready || size < 2) {
        fail(peer, "Bridge protocol is invalid");
        return;
    }
    if (data[0] == kDatagram) {
        deliver(peer, data + 1, static_cast<int>(size - 1));
        return;
    }
    if (data[0] == kFragment) {
        receive_fragment(peer, data, size);
        return;
    }
    fail(peer, "Bridge protocol is invalid");
}

void Bridge::deliver(BridgePeer &peer, const uint8_t *data, int size) {
    if (!peer.client && peer.socket == INVALID_SOCKET) {
        for (const BridgePeer &other : peers_)
            if (&other != &peer && other.open && !other.client && other.socket != INVALID_SOCKET &&
                other.game_peer == peer.game_peer) {
                fail(peer, "An engine peer is already connected through this transport");
                return;
            }
        for (const HostRoute &saved : routes_)
            if (saved.game_peer == peer.game_peer) {
                if (saved.remote != peer.remote) {
                    fail(peer, "Engine peer belongs to a different remote identity");
                    return;
                }
                peer.socket = saved.socket;
                break;
            }
        if (peer.socket == INVALID_SOCKET && routes_.size() < kMaximumRemotePeers) {
            peer.socket = create_relay_game_socket(reinterpret_cast<const sockaddr *>(&game_target_),
                                                   game_target_size_, peer.game_peer);
            if (peer.socket != INVALID_SOCKET) {
                sockaddr_in6 endpoint{};
                if (!socket_endpoint(peer.socket, &endpoint)) {
                    closesocket(peer.socket);
                    peer.socket = INVALID_SOCKET;
                    fail(peer, "Could not identify the host bridge socket's local endpoint");
                    return;
                }
                routes_.push_back({peer.game_peer, peer.remote, peer.socket, endpoint});
            }
        }
        if (peer.socket == INVALID_SOCKET) {
            fail(peer, "Could not create the host bridge socket");
            return;
        }
    }
    if (peer.client && !peer.has_client_address)
        return;
    const int sent = peer.client
                         ? sendto(peer.socket, reinterpret_cast<const char *>(data), size, 0,
                                  reinterpret_cast<const sockaddr *>(&peer.client_address), sizeof(peer.client_address))
                         : ::send(peer.socket, reinterpret_cast<const char *>(data), size, 0);
    if (sent == SOCKET_ERROR) {
        const int error = WSAGetLastError();
        if (error == WSAEWOULDBLOCK)
            ++stats_.dropped_datagrams;
        else
            fail(peer, "Could not forward a bridge datagram to the game", error);
    }
}

bool Bridge::open_client_socket(BridgePeer &peer, uint32_t *port) {
    peer.socket = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (peer.socket == INVALID_SOCKET)
        return false;
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    u_long nonblocking = 1;
    int size = sizeof(address);
    if (bind(peer.socket, reinterpret_cast<const sockaddr *>(&address), sizeof(address)) != 0 ||
        ioctlsocket(peer.socket, FIONBIO, &nonblocking) != 0 ||
        getsockname(peer.socket, reinterpret_cast<sockaddr *>(&address), &size) != 0)
        return false;
    disable_udp_connreset_best_effort(peer.socket);
    *port = ntohs(address.sin_port);
    return true;
}

void Bridge::pump_game_socket(BridgePeer &peer) {
    // send_datagram frames into buffer_, so game datagrams are staged separately.
    std::vector<uint8_t> &staged = staged_;
    for (size_t i = 0; i < kReceiveBatch; ++i) {
        sockaddr_in source{};
        int source_size = sizeof(source);
        const int size = peer.client
                             ? recvfrom(peer.socket, reinterpret_cast<char *>(staged.data()),
                                        static_cast<int>(staged.size()), 0, reinterpret_cast<sockaddr *>(&source),
                                        &source_size)
                             : recv(peer.socket, reinterpret_cast<char *>(staged.data()),
                                    static_cast<int>(staged.size()), 0);
        if (size == SOCKET_ERROR) {
            const int error = WSAGetLastError();
            if (error != WSAEWOULDBLOCK)
                fail(peer, "Could not receive a game datagram", error);
            return;
        }
        if (size <= 0) {
            ++stats_.dropped_datagrams;
            continue;
        }
        if (peer.client) {
            if (source.sin_addr.s_addr != htonl(INADDR_LOOPBACK)) {
                fail(peer, "Bridge received a non-local packet");
                return;
            }
            if (peer.has_client_address && source.sin_port != peer.client_address.sin_port)
                continue;
            peer.client_address = source;
            peer.has_client_address = true;
        }
        if (!send_datagram(peer, staged.data(), static_cast<uint32_t>(size)))
            return;
    }
}

void Bridge::pump(const std::function<void(BridgePeer &)> &receive_messages) {
    // Indexes stay valid while transports append peers from callbacks under the same lock.
    for (size_t index = 0; index < peers_.size(); ++index) {
        if (!peers_[index].open)
            continue;
        if (!peers_[index].ready && GetTickCount64() - peers_[index].started > kQueryTimeoutMs) {
            char message[128]{};
            std::snprintf(message, sizeof(message), "%s connection timed out before the engine handshake",
                          transport_.name());
            fail(peers_[index], message);
            continue;
        }
        if (!peers_[index].connected)
            continue;
        if (peers_[index].client && !peers_[index].ready && !peers_[index].query_sent) {
            uint8_t query[kQuerySize] = {kQuery, kProtocol};
            for (size_t i = 0; i < sizeof(uint64_t); ++i)
                query[2 + i] = static_cast<uint8_t>(peers_[index].game_peer >> (i * 8));
            if (!send(peers_[index], query, sizeof(query), true))
                continue;
            peers_[index].query_sent = true;
        }
        if (receive_messages)
            receive_messages(peers_[index]);
        if (peers_[index].open && peers_[index].socket != INVALID_SOCKET)
            pump_game_socket(peers_[index]);
    }
    peers_.erase(std::remove_if(peers_.begin(), peers_.end(), [](const BridgePeer &peer) { return !peer.open; }),
                 peers_.end());
    for (const HostRoute &route : routes_) {
        const bool used = std::any_of(peers_.begin(), peers_.end(),
                                      [&](const BridgePeer &peer) { return peer.socket == route.socket; });
        if (used)
            continue;
        for (size_t i = 0; i < kReceiveBatch; ++i)
            if (recv(route.socket, reinterpret_cast<char *>(buffer_.data()), static_cast<int>(buffer_.size()), 0) ==
                SOCKET_ERROR)
                break;
    }
}

bool Bridge::start_host(bool password_required, char *error, int error_capacity) {
    if (hosting_)
        return true;
    int port = 0;
    if (!get_local_udp_target(&port, &game_target_, &game_target_size_, error, error_capacity))
        return false;
    password_required_ = password_required;
    hosting_ = true;
    return true;
}

void Bridge::retire_host_route(const HostRoute &route) {
    // The engine can retain a source route after the relay socket is gone. Remember it for this peer and host session.
    if (std::none_of(retired_endpoints_.begin(), retired_endpoints_.end(), [&](const RetiredEndpoint &retired) {
            return retired.game_peer == route.game_peer && same_endpoint(retired.endpoint, route.endpoint);
        }))
        retired_endpoints_.push_back({route.game_peer, route.endpoint});
    closesocket(route.socket);
}

void Bridge::close_routes() {
    for (const HostRoute &route : routes_)
        retire_host_route(route);
    routes_.clear();
}

void Bridge::stop_host(const char *reason, bool end_session) {
    for (BridgePeer &peer : peers_)
        if (!peer.client)
            close(peer, reason);
    close_routes();
    // A single transport can stop while the engine host is still active. Only the engine session close clears these.
    if (end_session)
        retired_endpoints_.clear();
    if (hosting_)
        transport_.host_stopped();
    hosting_ = false;
}

void Bridge::disconnect_client(const char *reason) {
    for (BridgePeer &peer : peers_)
        if (peer.client)
            close(peer, reason);
    clear_client_events();
}

void Bridge::release_game_peer(uint64_t game_peer) {
    for (BridgePeer &peer : peers_)
        if (!peer.client && peer.game_peer == game_peer)
            close(peer, "Game peer released");
    routes_.erase(std::remove_if(routes_.begin(), routes_.end(),
                                 [&](const HostRoute &route) {
                                     if (route.game_peer != game_peer)
                                         return false;
                                     retire_host_route(route);
                                     return true;
                                 }),
                  routes_.end());
}

void Bridge::close_all(const char *reason) {
    for (BridgePeer &peer : peers_)
        close(peer, reason);
    peers_.clear();
    close_routes();
    if (hosting_)
        transport_.host_stopped();
    hosting_ = false;
}

void Bridge::push_event(BridgeEventType type, const std::string &remote, const char *message, int code,
                        uint32_t port) {
    if (events_.size() >= kMaximumEvents) {
        event_overflow_ = true;
        return;
    }
    BridgeEvent event{};
    event.type = type;
    event.code = code;
    event.port = port;
    event.remote = remote;
    event.message = message ? message : "";
    push_event(std::move(event));
}

void Bridge::push_event(BridgeEvent event) {
    if (events_.size() >= kMaximumEvents) {
        event_overflow_ = true;
        return;
    }
    events_.push_back(std::move(event));
}

int Bridge::poll_event(BridgeEvent *event) {
    if (event_overflow_) {
        event_overflow_ = false;
        return -1;
    }
    if (events_.empty())
        return 0;
    *event = std::move(events_.front());
    events_.pop_front();
    return 1;
}

void Bridge::clear_client_events() {
    events_.erase(std::remove_if(events_.begin(), events_.end(),
                                 [](const BridgeEvent &event) {
                                     return event.type >= BridgeEventType::ClientReady &&
                                            event.type <= BridgeEventType::ClientError;
                                 }),
                  events_.end());
}

void Bridge::clear_events() {
    events_.clear();
    event_overflow_ = false;
}

uint32_t Bridge::connection_count() const {
    return static_cast<uint32_t>(
        std::count_if(peers_.begin(), peers_.end(), [](const BridgePeer &peer) { return peer.open; }));
}

void Bridge::for_each_connected_link(const std::function<void(uint64_t)> &visitor) const {
    for (const BridgePeer &peer : peers_)
        if (peer.open && peer.connected)
            visitor(peer.link);
}

uint16_t Bridge::client_port() const {
    for (const BridgePeer &peer : peers_)
        if (peer.open && peer.client && peer.socket != INVALID_SOCKET) {
            sockaddr_in address{};
            int size = sizeof(address);
            if (getsockname(peer.socket, reinterpret_cast<sockaddr *>(&address), &size) == 0)
                return ntohs(address.sin_port);
        }
    return 0;
}

bool resolve_bridge_peer_origin(uint64_t game_peer, const sockaddr_storage &route, RealmsPeerOrigin *origin,
                                char *error, int error_capacity) {
    sockaddr_in6 endpoint{};
    if (!normalize_endpoint(route, &endpoint))
        return write_error(error, error_capacity, "The engine UDP route is not a usable peer endpoint");

    const auto &bridges = registry();
    if (bridges.size() != 2)
        return write_error(error, error_capacity, "The Steam/EOS bridge registry is incomplete");
    // Keep route ownership and the SDK link stable until the query finishes.
    std::scoped_lock lock(bridges[0]->mutex(), bridges[1]->mutex());
    const Bridge *owner = nullptr;
    const Bridge::HostRoute *matched = nullptr;
    for (const Bridge *bridge : bridges) {
        for (const Bridge::HostRoute &saved : bridge->routes_) {
            if (!same_endpoint(saved.endpoint, endpoint))
                continue;
            if (matched != nullptr)
                return write_error(error, error_capacity, "Multiple bridge routes match the engine UDP endpoint");
            owner = bridge;
            matched = &saved;
        }
    }
    if (matched == nullptr) {
        // A newly bound bridge socket can legitimately reuse the port, so live routes take precedence.
        for (const Bridge *bridge : bridges)
            for (const Bridge::RetiredEndpoint &retired : bridge->retired_endpoints_)
                if (retired.game_peer == game_peer && same_endpoint(retired.endpoint, endpoint))
                    return write_error(error, error_capacity, "The engine UDP route matches this peer's retired bridge endpoint");
        origin->transport = REALMS_PEER_TRANSPORT_IP;
        return true;
    }
    if (!owner->hosting_ || matched->game_peer != game_peer)
        return write_error(error, error_capacity, "The engine UDP route belongs to a different or inactive bridge peer");

    const BridgePeer *live = nullptr;
    for (const BridgePeer &peer : owner->peers_) {
        if (!peer.open || peer.client || peer.socket != matched->socket)
            continue;
        if (live != nullptr)
            return write_error(error, error_capacity, "Multiple bridge links own the engine UDP endpoint");
        live = &peer;
    }
    sockaddr_in6 current_endpoint{};
    if (live == nullptr || !live->connected || !live->ready || live->link == 0 || live->game_peer != game_peer ||
        live->remote != matched->remote || !socket_endpoint(matched->socket, &current_endpoint) ||
        !same_endpoint(current_endpoint, endpoint))
        return write_error(error, error_capacity, "No live bridge connection matches the engine UDP route");
    return owner->transport_.peer_origin(*live, origin, error, error_capacity);
}

void release_bridge_peer(uint64_t game_peer) {
    for (Bridge *bridge : registry()) {
        std::lock_guard<std::mutex> lock(bridge->mutex());
        bridge->release_game_peer(game_peer);
    }
}

void stop_bridge_hosts() {
    for (Bridge *bridge : registry()) {
        std::lock_guard<std::mutex> lock(bridge->mutex());
        bridge->stop_host("Realms host closed", true);
    }
}

} // namespace realms
