/* service/runtime/service_runtime.d — общий каркас Unix-микросервисов:
 * неблокирующие соединения, приём кадров IpcHeader, очередь отправки,
 * poll-цикл и accept. */

module service.runtime.service_runtime;

import cimports;
import sys.ipc;
import sys.net;

enum int SERVICE_MAX_CLIENTS = 32;

struct ServiceConn {
    int active;
    int subscribed;
    int fd;
    IpReader!4096 reader;
    ubyte[IPC_MAX_PAYLOAD + IpcHeader.sizeof] out_buf;
    size_t out_len;
    size_t out_off;
}

alias ServiceFrameFn = void function(ServiceConn* c, uint32_t type,
                                     const(ubyte)* payload, uint32_t len,
                                     void* ctx);
alias ServiceCloseFn = void function(ServiceConn* c, void* ctx);

struct ServiceHooks {
    void* ctx;
    ServiceFrameFn on_frame;
    ServiceCloseFn on_close;
}

void service_conn_init(ServiceConn* c) {
    memset(c, 0, ServiceConn.sizeof);
    c.fd = -1;
    c.reader.reset();
}

void service_conn_close(ServiceConn* c, ServiceHooks* hooks) {
    if (!c.active) return;
    if (c.fd >= 0) close(c.fd);
    c.active = 0;
    c.subscribed = 0;
    c.fd = -1;
    c.out_len = 0;
    c.out_off = 0;
    c.reader.reset();
    if (hooks && hooks.on_close) hooks.on_close(c, hooks.ctx);
}

int service_conn_flush(ServiceConn* c, ServiceHooks* hooks) {
    while (c.active && c.out_off < c.out_len) {
        ssize_t n = send(c.fd,
                         cast(const(void)*)(c.out_buf.ptr + c.out_off),
                         c.out_len - c.out_off,
                         MSG_DONTWAIT | MSG_NOSIGNAL);
        if (n > 0) {
            c.out_off += cast(size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else if (n < 0 && (errno == EAGAIN || errno == CB_EWOULDBLOCK)) {
            break;
        } else {
            service_conn_close(c, hooks);
            return -1;
        }
    }
    if (c.active && c.out_off == c.out_len) {
        c.out_len = 0;
        c.out_off = 0;
    }
    return 0;
}

/* Ставит кадр в очередь отправки и пытается отправить его неблокирующе. */
int service_conn_queue(ServiceConn* c, uint32_t type, const(void)* payload,
                       uint32_t len, ServiceHooks* hooks) {
    if (!c.active) return -1;
    if (len > IPC_MAX_PAYLOAD) return -1;

    if (c.out_off > 0 && c.out_off == c.out_len) {
        c.out_off = 0;
        c.out_len = 0;
    }
    size_t frame_len = IpcHeader.sizeof + len;
    if (c.out_len + frame_len > c.out_buf.length) {
        /* Медленный клиент не успевает читать — закрываем. */
        service_conn_close(c, hooks);
        return -1;
    }

    IpcHeader h;
    h.type = type;
    h.length = len;
    memcpy(c.out_buf.ptr + c.out_len, &h, IpcHeader.sizeof);
    if (len > 0 && payload)
        memcpy(c.out_buf.ptr + c.out_len + IpcHeader.sizeof, payload, len);
    c.out_len += frame_len;
    service_conn_flush(c, hooks);
    return c.active ? 0 : -1;
}

private void read_client(ServiceConn* c, ServiceHooks* hooks) {
    int added = c.reader.read_available(c.fd);
    if (added < 0) {
        service_conn_close(c, hooks);
        return;
    }
    for (;;) {
        if (!c.active) return;
        IpcHeader h;
        const(ubyte)* payload;
        int nr = c.reader.next(h, payload);
        if (nr < 0) {
            service_conn_close(c, hooks);
            return;
        }
        if (nr == 0) break;
        if (hooks.on_frame)
            hooks.on_frame(c, h.type, payload, h.length, hooks.ctx);
        if (!c.active) return;
        c.reader.consume(h.length);
    }
}

private void accept_clients(int lsock, ServiceConn* clients, int max_clients,
                            ServiceHooks* hooks) {
    for (;;) {
        int cfd = cb_accept4(lsock, SOCK_NONBLOCK);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == CB_EWOULDBLOCK) break;
            perror("accept4");
            break;
        }
        int slot = -1;
        for (int i = 0; i < max_clients; i++) {
            if (!clients[i].active) { slot = i; break; }
        }
        if (slot < 0) {
            close(cfd);
            continue;
        }
        service_conn_init(&clients[slot]);
        clients[slot].active = 1;
        clients[slot].fd = cfd;
        cast(void)hooks;
    }
}

void service_run(int lsock, ServiceConn* clients, int max_clients,
                 ServiceHooks* hooks) {
    while (1) {
        pollfd[SERVICE_MAX_CLIENTS + 1] pfds;
        int[SERVICE_MAX_CLIENTS + 1] map;
        int nfds = 0;

        pfds[nfds] = pollfd.init;
        pfds[nfds].fd = lsock;
        pfds[nfds].events = POLLIN;
        pfds[nfds].revents = 0;
        map[nfds] = -1;
        nfds++;

        for (int i = 0; i < max_clients; i++) {
            ServiceConn* c = &clients[i];
            if (!c.active) continue;
            pfds[nfds] = pollfd.init;
            pfds[nfds].fd = c.fd;
            pfds[nfds].events = POLLIN;
            if (c.out_off < c.out_len)
                pfds[nfds].events |= POLLOUT;
            pfds[nfds].revents = 0;
            map[nfds] = i;
            nfds++;
        }

        int pr = poll(pfds.ptr, cast(nfds_t)nfds, 1000);
        if (pr < 0) {
            if (errno == EINTR) continue;
            perror("poll");
            break;
        }
        if (pr == 0) continue;

        for (int k = 0; k < nfds; k++) {
            if (pfds[k].revents == 0) continue;
            if (map[k] < 0) {
                if (pfds[k].revents & POLLIN)
                    accept_clients(lsock, clients, max_clients, hooks);
                continue;
            }
            ServiceConn* c = &clients[map[k]];
            if (!c.active) continue;
            if (pfds[k].revents & (POLLERR | POLLHUP | POLLNVAL)) {
                service_conn_close(c, hooks);
                continue;
            }
            if (pfds[k].revents & POLLIN) read_client(c, hooks);
            if (c.active && (pfds[k].revents & POLLOUT))
                service_conn_flush(c, hooks);
        }
    }
}

int service_listen(const(char)* path) {
    int probe = unix_socket_alive(path);
    if (probe) return -1;
    return unix_listen(path);
}
