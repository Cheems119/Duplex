/* Windows server transport for ESnet iperf3 3.21. */
#include "iperf_config.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#include "iperf.h"
#include "iperf_api.h"
#include "iperf_udp_windows.h"
#include "net.h"

struct udp_peer {
    struct sockaddr_storage remote;
    struct sockaddr_in inbox;
    int stream_fd;
};

struct iperf_udp_windows {
    int relay;
    struct sockaddr_in relay_address;
    size_t count;
    struct udp_peer peers[2 * MAX_STREAMS];
};

static socklen_t
address_length(const struct sockaddr_storage *addr)
{
    return addr->ss_family == AF_INET ? sizeof(struct sockaddr_in)
                                     : sizeof(struct sockaddr_in6);
}

static int
same_host(const struct sockaddr_storage *a, const struct sockaddr_storage *b)
{
    if (a->ss_family != b->ss_family)
        return 0;
    if (a->ss_family == AF_INET) {
        const struct sockaddr_in *a4 = (const void *) a;
        const struct sockaddr_in *b4 = (const void *) b;
        return a4->sin_addr.s_addr == b4->sin_addr.s_addr;
    }
    if (a->ss_family == AF_INET6) {
        const struct sockaddr_in6 *a6 = (const void *) a;
        const struct sockaddr_in6 *b6 = (const void *) b;
        return a6->sin6_scope_id == b6->sin6_scope_id &&
               memcmp(&a6->sin6_addr, &b6->sin6_addr, sizeof(a6->sin6_addr)) == 0;
    }
    return 0;
}

static uint16_t
peer_port(const struct sockaddr_storage *addr)
{
    if (addr->ss_family == AF_INET) {
        const struct sockaddr_in *ipv4 = (const void *) addr;
        return ipv4->sin_port;
    }
    const struct sockaddr_in6 *ipv6 = (const void *) addr;
    return ipv6->sin6_port;
}

static struct udp_peer *
find_peer(struct iperf_udp_windows *router, const struct sockaddr_storage *remote)
{
    for (size_t i = 0; i < router->count; ++i) {
        struct udp_peer *peer = &router->peers[i];
        if (peer_port(&peer->remote) == peer_port(remote) &&
            same_host(&peer->remote, remote))
            return peer;
    }
    return NULL;
}

static int
loopback_socket(struct sockaddr_in *address)
{
    int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (fd < 0)
        return -1;
    *address = (struct sockaddr_in) {
        .sin_family = AF_INET,
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK),
    };
    socklen_t len = sizeof(*address);
    if (bind(fd, (struct sockaddr *) address, len) < 0 ||
        getsockname(fd, (struct sockaddr *) address, &len) < 0) {
        int error = errno;
        close(fd);
        errno = error;
        return -1;
    }
    return fd;
}

static int
nonblocking(int fd)
{
    int flags = fcntl(fd, F_GETFL);
    return flags < 0 ? -1 : fcntl(fd, F_SETFL, flags | O_NONBLOCK);
}

static struct iperf_udp_windows *
open_router(struct iperf_test *test)
{
    struct iperf_udp_windows *router = calloc(1, sizeof(*router));
    if (!router)
        return NULL;
    /* With one shared socket, the usual 64 KiB Windows default can hold
       only one loopback-sized datagram from all streams combined. */
    if (test->settings->socket_bufsize == 0) {
        int shared_receive_buffer = 2 * 1024 * 1024;
        (void) setsockopt(test->prot_listener, SOL_SOCKET, SO_RCVBUF,
                          &shared_receive_buffer, sizeof(shared_receive_buffer));
    }
    router->relay = loopback_socket(&router->relay_address);
    if (router->relay < 0 || nonblocking(router->relay) < 0 ||
        nonblocking(test->prot_listener) < 0) {
        int error = errno;
        if (router->relay >= 0)
            close(router->relay);
        free(router);
        errno = error;
        return NULL;
    }
    return router;
}

static int
reply(int fd, const struct sockaddr_storage *remote)
{
    uint32_t response = UDP_CONNECT_REPLY;
    if (sendto(fd, &response, sizeof(response), 0, (const struct sockaddr *) remote,
               address_length(remote)) != sizeof(response)) {
        i_errno = IESTREAMWRITE;
        return -1;
    }
    return 0;
}

int
iperf_udp_windows_accept(struct iperf_test *test)
{
    unsigned char packet[sizeof(uint32_t) + 1];
    struct sockaddr_storage remote = {0}, control = {0};
    socklen_t len = sizeof(remote);
    ssize_t size = recvfrom(test->prot_listener, packet, sizeof(packet), 0,
                            (struct sockaddr *) &remote, &len);
    if (size < 0) {
        if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK || errno == EMSGSIZE)
            return IPERF_UDP_IGNORED;
        i_errno = IESTREAMACCEPT;
        return -1;
    }
    uint32_t hello;
    if (size != sizeof(hello))
        return IPERF_UDP_IGNORED;
    memcpy(&hello, packet, sizeof(hello));
    if (hello != UDP_CONNECT_MSG && hello != 123456789 && hello != htonl(123456789))
        return IPERF_UDP_IGNORED;

    len = sizeof(control);
    if (getpeername(test->ctrl_sck, (struct sockaddr *) &control, &len) < 0) {
        i_errno = IESTREAMACCEPT;
        return -1;
    }
    if (!same_host(&remote, &control))
        return IPERF_UDP_IGNORED;

    struct iperf_udp_windows *router = test->udp_windows;
    if (!router) {
        router = open_router(test);
        if (!router) {
            i_errno = IESTREAMACCEPT;
            return -1;
        }
        test->udp_windows = router;
    }
    if (find_peer(router, &remote))
        return reply(test->prot_listener, &remote) == 0 ? IPERF_UDP_IGNORED : -1;
    if (router->count == 2 * MAX_STREAMS) {
        i_errno = IESTREAMACCEPT;
        errno = ENOSPC;
        return -1;
    }

    /* Keep a pollable inbox per stream so iperf's receive workers and
       sequence, jitter and loss accounting stay independent. */
    struct udp_peer *peer = &router->peers[router->count];
    int fd = loopback_socket(&peer->inbox);
    if (fd < 0) {
        i_errno = IESTREAMACCEPT;
        return -1;
    }
    int buffer_size = test->settings->socket_bufsize;
    if (buffer_size == 0)
        buffer_size = 256 * 1024;
    if (connect(fd, (struct sockaddr *) &router->relay_address,
                sizeof(router->relay_address)) < 0 ||
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &buffer_size, sizeof(buffer_size)) < 0) {
        int error = errno;
        close(fd);
        errno = error;
        i_errno = IESTREAMACCEPT;
        return -1;
    }
    if (reply(test->prot_listener, &remote) < 0) {
        int error = errno;
        close(fd);
        errno = error;
        return -1;
    }
    peer->remote = remote;
    peer->stream_fd = fd;
    ++router->count;
    return fd;
}

void
iperf_udp_windows_addresses(struct iperf_stream *sp)
{
    struct iperf_test *test = sp->test;
    struct iperf_udp_windows *router = test->udp_windows;
    socklen_t len = sizeof(sp->local_addr);
    /* The accepted control socket gives the interface address even when
       the server listens on a wildcard. TCP and UDP use the same port. */
    getsockname(test->ctrl_sck, (struct sockaddr *) &sp->local_addr, &len);
    for (size_t i = 0; i < router->count; ++i) {
        if (router->peers[i].stream_fd == sp->socket) {
            sp->remote_addr = router->peers[i].remote;
            break;
        }
    }
}

int
iperf_udp_windows_send(struct iperf_stream *sp, int size)
{
    ssize_t sent = sendto(sp->test->prot_listener, sp->buffer, size, 0,
                          (struct sockaddr *) &sp->remote_addr,
                          address_length(&sp->remote_addr));
    if (sent >= 0)
        return (int) sent;
    if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK || errno == ENOBUFS)
        return NET_SOFTERROR;
    return NET_HARDERROR;
}

void
iperf_udp_windows_receive(struct iperf_test *test)
{
    struct iperf_udp_windows *router = test->udp_windows;
    unsigned char packet[65536];
    /* Bound the work in one select() iteration to service control and timers. */
    for (unsigned int i = 0; i < 64; ++i) {
        struct sockaddr_storage remote;
        socklen_t len = sizeof(remote);
        ssize_t size = recvfrom(test->prot_listener, packet, sizeof(packet), 0,
                                (struct sockaddr *) &remote, &len);
        if (size < 0)
            break;
        if (size < 12)
            continue;
        struct udp_peer *peer = find_peer(router, &remote);
        if (peer)
            sendto(router->relay, packet, size, 0, (struct sockaddr *) &peer->inbox,
                   sizeof(peer->inbox));
    }
}

void
iperf_udp_windows_close(struct iperf_test *test)
{
    if (test->udp_windows) {
        close(test->udp_windows->relay);
        free(test->udp_windows);
        test->udp_windows = NULL;
    }
}
