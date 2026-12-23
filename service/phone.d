/* service/phone.d — микросервис телефона (имитация с логом).
 *
 * Слушает Unix-сокет /tmp/25-d.service.phone.sock (PHONE_SOCK_PATH),
 * принимает команды CALL/ENDCALL. Реальный звонок имитируется записью в лог
 * и состоянием активного вызова; backend_call/backend_hangup можно заменить
 * на драйвер модема без изменения протокола и клиентов.
 *
 * Запуск (без параметров): ./service/phone
 */

module phone;

import cimports;

enum size_t PHONE_RX_CAP = 256;

struct ServiceClient {
    int active;
    int fd;
    size_t rx_len;
    uint8_t[PHONE_RX_CAP] rx_buf;
}

static ServiceClient[PHONE_CLIENTS_MAX] g_clients;
static int g_call_active = 0;
static char[PHONE_NUMBER_MAX] g_active_number;

/* ======================== Backend телефонии (имитация) ======================== */

private void backend_call(const(char)* number) {
    snprintf(g_active_number.ptr, g_active_number.length, "%s", number);
    g_call_active = 1;
    fprintf(stderr, "[PhoneService] CALL %s\n", g_active_number.ptr);
}

private void backend_hangup() {
    if (g_call_active) {
        fprintf(stderr, "[PhoneService] ENDCALL\n");
        g_call_active = 0;
        g_active_number[0] = '\0';
    } else {
        fprintf(stderr, "[PhoneService] ENDCALL (звонок не активен)\n");
    }
}

/* ======================== Клиенты сервиса ======================== */

private void close_client(ServiceClient* c) {
    if (!c.active) return;
    if (c.fd >= 0) close(c.fd);
    c.active = 0;
    c.fd = -1;
    c.rx_len = 0;
}

private void send_result(ServiceClient* c, uint8_t code, const(char)* text) {
    if (!c.active) return;
    PhoneResultMsg res = PhoneResultMsg.init;
    res.code = code;
    if (text) snprintf(res.text.ptr, res.text.length, "%s", text);

    const(uint8_t)* p = cast(const(uint8_t)*)&res;
    size_t sent = 0;
    while (sent < res.sizeof) {
        ssize_t n = send(c.fd, cast(const(void)*)(p + sent),
                         res.sizeof - sent, MSG_DONTWAIT | MSG_NOSIGNAL);
        if (n > 0) {
            sent += cast(size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            close_client(c);
            return;
        }
    }
}

/* ======================== Обработка команд ======================== */

private size_t field_len(const(char)* s, size_t cap) {
    size_t n = 0;
    while (n < cap && s[n] != '\0') n++;
    return n;
}

private void handle_call(ServiceClient* c, PhoneCallMsg* m) {
    char[PHONE_TEXT_MAX] err;
    err[0] = '\0';

    size_t n = field_len(m.number.ptr, m.number.length);
    if (n == 0) {
        send_result(c, cast(uint8_t)PHONE_ERROR, "Введите номер телефона");
        return;
    }
    if (n >= m.number.length) {
        send_result(c, cast(uint8_t)PHONE_ERROR, "Слишком длинный номер телефона");
        return;
    }
    if (g_call_active) {
        send_result(c, cast(uint8_t)PHONE_ERROR, "Звонок уже идёт");
        return;
    }

    backend_call(m.number.ptr);
    send_result(c, cast(uint8_t)PHONE_OK, null);
}

private void handle_hangup(ServiceClient* c) {
    backend_hangup();
    send_result(c, cast(uint8_t)PHONE_OK, null);
}

private void handle_command(ServiceClient* c, const(uint8_t)* p) {
    uint8_t cmd = p[0];
    if (cmd == CALL)
        handle_call(c, cast(PhoneCallMsg*)p);
    else if (cmd == ENDCALL)
        handle_hangup(c);
}

private void process_client_messages(ServiceClient* c) {
    while (c.active && c.rx_len > 0) {
        uint8_t cmd = c.rx_buf[0];
        size_t need = 0;
        if (cmd == CALL) need = PhoneCallMsg.sizeof;
        else if (cmd == ENDCALL) need = PhoneHangupMsg.sizeof;
        else {
            close_client(c);
            return;
        }

        if (c.rx_len < need) break;
        handle_command(c, c.rx_buf.ptr);

        if (!c.active) return;
        if (c.rx_len > need)
            memmove(c.rx_buf.ptr, c.rx_buf.ptr + need, c.rx_len - need);
        c.rx_len -= need;
    }
}

private void read_client(ServiceClient* c) {
    uint8_t[128] tmp;
    for (;;) {
        ssize_t n = recv(c.fd, cast(void*)tmp.ptr, tmp.length, MSG_DONTWAIT);
        if (n > 0) {
            size_t un = cast(size_t)n;
            if (c.rx_len + un > c.rx_buf.length) {
                close_client(c);
                return;
            }
            memcpy(c.rx_buf.ptr + c.rx_len, tmp.ptr, un);
            c.rx_len += un;
            process_client_messages(c);
            if (!c.active) return;
        } else if (n == 0) {
            close_client(c);
            return;
        } else {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == CB_EWOULDBLOCK) break;
            close_client(c);
            return;
        }
    }
}

private void accept_clients(int lsock) {
    for (;;) {
        int cfd = cb_accept4(lsock, SOCK_NONBLOCK);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == CB_EWOULDBLOCK) break;
            perror("accept4");
            break;
        }
        int slot = -1;
        for (int i = 0; i < PHONE_CLIENTS_MAX; i++) {
            if (!g_clients[i].active) { slot = i; break; }
        }
        if (slot < 0) {
            close(cfd);
            continue;
        }
        ServiceClient* c = &g_clients[slot];
        memset(c, 0, ServiceClient.sizeof);
        c.active = 1;
        c.fd = cfd;
    }
}

/* ======================== main ======================== */

extern(C) int main() {
    signal(SIGPIPE, SIG_IGN);

    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, PHONE_SOCK_PATH.ptr);

    /* Проверяем, не запущен ли уже сервис на этом сокете. */
    int probe = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (probe >= 0) {
        if (cb_connect(probe, cast(sockaddr*)&addr,
                       cast(socklen_t)addr.sizeof) == 0) {
            close(probe);
            fprintf(stderr, "[PhoneService] уже запущен на %s\n",
                    PHONE_SOCK_PATH.ptr);
            return 1;
        }
        close(probe);
    }
    unlink(PHONE_SOCK_PATH.ptr);

    int lsock = socket(CB_AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0);
    if (lsock < 0) { perror("socket"); return 1; }
    if (cb_bind(lsock, cast(sockaddr*)&addr,
                cast(socklen_t)addr.sizeof) < 0 ||
        listen(lsock, 16) < 0) {
        perror("bind/listen");
        close(lsock);
        return 1;
    }
    chmod(PHONE_SOCK_PATH.ptr, 0x1B0);
    fprintf(stderr, "[PhoneService] слушаю %s\n", PHONE_SOCK_PATH.ptr);

    for (int i = 0; i < PHONE_CLIENTS_MAX; i++) {
        memset(&g_clients[i], 0, ServiceClient.sizeof);
        g_clients[i].fd = -1;
    }

    int running = 1;
    while (running) {
        pollfd[PHONE_CLIENTS_MAX + 1] pfds;
        int[PHONE_CLIENTS_MAX + 1] map;
        int nfds = 0;

        pfds[nfds] = pollfd.init;
        pfds[nfds].fd = lsock;
        pfds[nfds].events = POLLIN;
        pfds[nfds].revents = 0;
        map[nfds] = -1;
        nfds++;

        for (int i = 0; i < PHONE_CLIENTS_MAX; i++) {
            ServiceClient* c = &g_clients[i];
            if (!c.active) continue;
            pfds[nfds] = pollfd.init;
            pfds[nfds].fd = c.fd;
            pfds[nfds].events = POLLIN;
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
                if (pfds[k].revents & POLLIN) accept_clients(lsock);
                continue;
            }
            ServiceClient* c = &g_clients[map[k]];
            if (!c.active) continue;
            if (pfds[k].revents & (POLLERR | POLLHUP | POLLNVAL)) {
                close_client(c);
                continue;
            }
            if (pfds[k].revents & POLLIN) read_client(c);
        }
    }

    close(lsock);
    unlink(PHONE_SOCK_PATH.ptr);
    return 0;
}
