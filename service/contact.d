/* service/contact.d — микросервис контактов.
 *
 * Единственный владелец contact.csv. Слушает Unix-сокет
 * /tmp/25-d.service.contact.sock (CONTACT_SOCK_PATH), принимает команды
 * ADD/UPDATE/LIST/DELETE, атомарно сохраняет CSV и рассылает
 * CONTACT_CHANGED всем подписанным клиентам (тем, кто присылал LIST).
 *
 * Запуск (без параметров): ./service/contact
 */

module contact;

import cimports;

enum size_t CONTACT_LIST_PACKET_MAX =
    ContactListHeader.sizeof + cast(size_t)CONTACT_MAX * ContactWire.sizeof;

enum size_t SERVICE_RX_CAP = 512;

struct ContactEntry {
    char[CONTACT_NAME_MAX] name;
    char[CONTACT_PHONE_MAX] phone;
}

struct ServiceClient {
    int active;
    int subscribed;
    int fd;
    size_t rx_len;
    uint8_t[SERVICE_RX_CAP] rx_buf;
    size_t out_len;
    size_t out_off;
    uint8_t[CONTACT_LIST_PACKET_MAX] out_buf;
}

static ContactEntry[CONTACT_MAX] g_contacts;
static int g_count = 0;
static uint64_t g_version = 1;
static ServiceClient[CONTACT_CLIENTS_MAX] g_clients;

/* ======================== Контакты и CSV ======================== */

struct CsvCtx {
    char[CONTACT_NAME_MAX] cur_name;
    char[CONTACT_PHONE_MAX] cur_phone;
    int col;
    int row_num;
    int overflow;
}

private extern(C) void on_field(void* s, size_t len, void* data) {
    CsvCtx* ctx = cast(CsvCtx*)data;
    const(char)* str = cast(const(char)*)s;

    if (ctx.col == 0) {
        size_t n = len < ctx.cur_name.length - 1 ? len : ctx.cur_name.length - 1;
        if (n > 0) memcpy(ctx.cur_name.ptr, str, n);
        ctx.cur_name[n] = '\0';
    } else if (ctx.col == 1) {
        size_t n = len < ctx.cur_phone.length - 1 ? len : ctx.cur_phone.length - 1;
        if (n > 0) memcpy(ctx.cur_phone.ptr, str, n);
        ctx.cur_phone[n] = '\0';
    }
    ctx.col++;
}

private extern(C) void on_row(int c, void* data) {
    CsvCtx* ctx = cast(CsvCtx*)data;
    ctx.row_num++;

    if (ctx.col > 0 && ctx.cur_name[0] != '\0') {
        int is_header = (ctx.row_num == 1) &&
                        (strcmp(ctx.cur_name.ptr, "Имя") == 0 ||
                         strcmp(ctx.cur_name.ptr, "имя") == 0 ||
                         strcasecmp(ctx.cur_name.ptr, "name") == 0 ||
                         strcmp(ctx.cur_phone.ptr, "Телефон") == 0 ||
                         strcmp(ctx.cur_phone.ptr, "телефон") == 0);
        if (!is_header) {
            if (g_count < CONTACT_MAX) {
                ContactEntry* e = &g_contacts[g_count];
                memset(e, 0, ContactEntry.sizeof);
                snprintf(e.name.ptr, e.name.length, "%s", ctx.cur_name.ptr);
                snprintf(e.phone.ptr, e.phone.length, "%s", ctx.cur_phone.ptr);
                g_count++;
            } else {
                ctx.overflow = 1;
            }
        }
    }

    ctx.col = 0;
    ctx.cur_name[0] = '\0';
    ctx.cur_phone[0] = '\0';
}

private int load_contacts_csv() {
    g_count = 0;
    FILE* fp = fopen(CONTACT_CSV_PATH.ptr, "rb");
    if (!fp) {
        if (errno == ENOENT) {
            fprintf(stderr, "[ContactService] %s не найден — начинаем с пустого списка\n",
                    CONTACT_CSV_PATH.ptr);
            return 0;
        }
        perror(CONTACT_CSV_PATH.ptr);
        return -1;
    }

    csv_parser p;
    if (csv_init(&p, CSV_APPEND_NULL) != 0) {
        fprintf(stderr, "[ContactService] csv_init failed\n");
        fclose(fp);
        return -1;
    }

    char[256] probe;
    if (fgets(probe.ptr, probe.length, fp)) {
        if (strchr(probe.ptr, ';') && !strchr(probe.ptr, ','))
            csv_set_delim(&p, ';');
        rewind(fp);
    }

    CsvCtx ctx = CsvCtx.init;
    ctx.col = 0;
    ctx.row_num = 0;

    char[1024] buf;
    size_t bytes_read;
    while ((bytes_read = fread(buf.ptr, 1, buf.length, fp)) > 0) {
        if (csv_parse(&p, buf.ptr, bytes_read, &on_field, &on_row, &ctx) != bytes_read) {
            fprintf(stderr, "[ContactService] CSV parse error: %s\n",
                    csv_strerror(csv_error(&p)));
            csv_free(&p);
            fclose(fp);
            return -1;
        }
    }

    csv_fini(&p, &on_field, &on_row, &ctx);
    csv_free(&p);
    fclose(fp);

    if (ctx.overflow)
        fprintf(stderr, "[ContactService] В CSV больше %d контактов — лишние пропущены\n",
                CONTACT_MAX);
    fprintf(stderr, "[ContactService] Загружено контактов: %d из %s\n",
            g_count, CONTACT_CSV_PATH.ptr);
    return 0;
}

private int save_contacts_csv() {
    char[512] tmp_path;
    snprintf(tmp_path.ptr, tmp_path.length, "%s.tmp.%d",
             CONTACT_CSV_PATH.ptr, cast(int)getpid());

    FILE* fp = fopen(tmp_path.ptr, "wb");
    if (!fp) {
        perror(tmp_path.ptr);
        return -1;
    }

    int ok = 1;
    if (fprintf(fp, "Имя,Телефон\n") < 0) ok = 0;
    for (int i = 0; ok && i < g_count; i++) {
        if (csv_fwrite(fp, cast(const(void)*)g_contacts[i].name.ptr,
                       strlen(g_contacts[i].name.ptr)) != 0 ||
            fputc(',', fp) == EOF ||
            csv_fwrite(fp, cast(const(void)*)g_contacts[i].phone.ptr,
                       strlen(g_contacts[i].phone.ptr)) != 0 ||
            fputc('\n', fp) == EOF) {
            ok = 0;
        }
    }
    if (ok && fflush(fp) != 0) ok = 0;
    if (ok) {
        int fd = fileno(fp);
        if (fd >= 0 && fsync(fd) != 0) ok = 0;
    }
    if (fclose(fp) != 0) ok = 0;

    if (!ok) {
        unlink(tmp_path.ptr);
        fprintf(stderr, "[ContactService] Ошибка записи %s\n", CONTACT_CSV_PATH.ptr);
        return -1;
    }
    if (rename(tmp_path.ptr, CONTACT_CSV_PATH.ptr) != 0) {
        perror("rename contact.csv");
        unlink(tmp_path.ptr);
        return -1;
    }
    return 0;
}

/* ======================== Клиенты сервиса ======================== */

private void close_client(ServiceClient* c) {
    if (!c.active) return;
    if (c.fd >= 0) close(c.fd);
    c.active = 0;
    c.subscribed = 0;
    c.fd = -1;
    c.rx_len = 0;
    c.out_len = 0;
    c.out_off = 0;
}

private int flush_client(ServiceClient* c) {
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
            close_client(c);
            return -1;
        }
    }
    if (c.active && c.out_off == c.out_len) {
        c.out_len = 0;
        c.out_off = 0;
    }
    return 0;
}

private void send_result(ServiceClient* c, uint8_t code, uint64_t ver,
                         uint32_t index, const(char)* text) {
    if (!c.active) return;
    if (c.out_off < c.out_len) {
        /* Предыдущее сообщение ещё не отправлено — медленный клиент. */
        close_client(c);
        return;
    }
    ContactResultMsg* m = cast(ContactResultMsg*)c.out_buf.ptr;
    memset(m, 0, ContactResultMsg.sizeof);
    m.code = code;
    m.ver = ver;
    m.index = index;
    if (text) snprintf(m.text.ptr, m.text.length, "%s", text);
    c.out_len = ContactResultMsg.sizeof;
    c.out_off = 0;
    flush_client(c);
}

private void send_list(ServiceClient* c, uint8_t code) {
    if (!c.active) return;
    if (c.out_off < c.out_len) {
        close_client(c);
        return;
    }
    size_t need = ContactListHeader.sizeof
                + cast(size_t)g_count * ContactWire.sizeof;
    if (need > c.out_buf.length) {
        close_client(c);
        return;
    }

    memset(c.out_buf.ptr, 0, need);
    ContactListHeader* h = cast(ContactListHeader*)c.out_buf.ptr;
    h.code = code;
    h.ver = g_version;
    h.count = cast(uint32_t)g_count;

    ContactWire* dst = cast(ContactWire*)(c.out_buf.ptr + ContactListHeader.sizeof);
    for (int i = 0; i < g_count; i++) {
        size_t nl = strlen(g_contacts[i].name.ptr);
        size_t pl = strlen(g_contacts[i].phone.ptr);
        if (nl >= CONTACT_NAME_MAX) nl = CONTACT_NAME_MAX - 1;
        if (pl >= CONTACT_PHONE_MAX) pl = CONTACT_PHONE_MAX - 1;
        memcpy(dst[i].name.ptr, g_contacts[i].name.ptr, nl);
        memcpy(dst[i].phone.ptr, g_contacts[i].phone.ptr, pl);
    }

    c.out_len = need;
    c.out_off = 0;
    flush_client(c);
}

private void broadcast_contacts() {
    for (int i = 0; i < CONTACT_CLIENTS_MAX; i++) {
        ServiceClient* c = &g_clients[i];
        if (c.active && c.subscribed)
            send_list(c, cast(uint8_t)CONTACT_CHANGED);
    }
}

/* ======================== Обработка команд ======================== */

private size_t field_len(const(char)* s, size_t cap) {
    size_t n = 0;
    while (n < cap && s[n] != '\0') n++;
    return n;
}

private int validate_fields(const(char)* name, size_t name_cap,
                            const(char)* phone, size_t phone_cap,
                            char* err, size_t err_cap) {
    size_t nl = field_len(name, name_cap);
    if (nl == 0) {
        snprintf(err, err_cap, "Введите имя");
        return -1;
    }
    if (nl >= name_cap) {
        snprintf(err, err_cap, "Слишком длинное имя");
        return -1;
    }
    size_t pl = field_len(phone, phone_cap);
    if (pl == 0) {
        snprintf(err, err_cap, "Введите телефон");
        return -1;
    }
    if (pl >= phone_cap) {
        snprintf(err, err_cap, "Слишком длинный телефон");
        return -1;
    }
    return 0;
}

private void handle_add(ServiceClient* c, ContactAddMsg* m) {
    char[CONTACT_TEXT_MAX] err;
    err[0] = '\0';
    if (validate_fields(m.name.ptr, m.name.length, m.phone.ptr, m.phone.length,
                        err.ptr, err.length) < 0) {
        send_result(c, cast(uint8_t)ERROR, g_version, 0, err.ptr);
        return;
    }
    if (g_count >= CONTACT_MAX) {
        send_result(c, cast(uint8_t)ERROR, g_version, 0, "Слишком много контактов");
        return;
    }

    int idx = g_count;
    ContactEntry* e = &g_contacts[idx];
    memset(e, 0, ContactEntry.sizeof);
    snprintf(e.name.ptr, e.name.length, "%s", m.name.ptr);
    snprintf(e.phone.ptr, e.phone.length, "%s", m.phone.ptr);
    g_count++;

    if (save_contacts_csv() < 0) {
        g_count--;
        memset(e, 0, ContactEntry.sizeof);
        send_result(c, cast(uint8_t)ERROR, g_version, 0,
                    "Ошибка записи contact.csv");
        return;
    }

    g_version++;
    fprintf(stderr, "[ContactService] Добавлен #%d: '%s' — '%s' (v%lu)\n",
            idx, e.name.ptr, e.phone.ptr, cast(ulong)g_version);
    send_result(c, cast(uint8_t)OK, g_version, cast(uint32_t)idx, null);
    broadcast_contacts();
}

private void handle_update(ServiceClient* c, ContactUpdateMsg* m) {
    char[CONTACT_TEXT_MAX] err;
    err[0] = '\0';
    if (m.index >= cast(uint32_t)g_count) {
        send_result(c, cast(uint8_t)ERROR, g_version, m.index,
                    "Контакт не найден");
        return;
    }
    if (validate_fields(m.name.ptr, m.name.length, m.phone.ptr, m.phone.length,
                        err.ptr, err.length) < 0) {
        send_result(c, cast(uint8_t)ERROR, g_version, m.index, err.ptr);
        return;
    }

    uint32_t idx = m.index;
    ContactEntry backup = g_contacts[idx];
    ContactEntry* e = &g_contacts[idx];
    memset(e, 0, ContactEntry.sizeof);
    snprintf(e.name.ptr, e.name.length, "%s", m.name.ptr);
    snprintf(e.phone.ptr, e.phone.length, "%s", m.phone.ptr);

    if (save_contacts_csv() < 0) {
        g_contacts[idx] = backup;
        send_result(c, cast(uint8_t)ERROR, g_version, idx,
                    "Ошибка записи contact.csv");
        return;
    }

    g_version++;
    fprintf(stderr, "[ContactService] Изменён #%u: '%s' — '%s' (v%lu)\n",
            idx, e.name.ptr, e.phone.ptr, cast(ulong)g_version);
    send_result(c, cast(uint8_t)OK, g_version, idx, null);
    broadcast_contacts();
}

private void handle_delete(ServiceClient* c, ContactDeleteMsg* m) {
    if (m.index >= cast(uint32_t)g_count) {
        send_result(c, cast(uint8_t)ERROR, g_version, m.index,
                    "Контакт не найден");
        return;
    }

    uint32_t idx = m.index;
    ContactEntry deleted = g_contacts[idx];
    size_t tail = cast(size_t)(g_count - 1 - cast(int)idx) * ContactEntry.sizeof;
    if (tail > 0)
        memmove(&g_contacts[idx], &g_contacts[idx + 1], tail);
    g_count--;

    if (save_contacts_csv() < 0) {
        if (tail > 0)
            memmove(&g_contacts[idx + 1], &g_contacts[idx], tail);
        g_contacts[idx] = deleted;
        g_count++;
        send_result(c, cast(uint8_t)ERROR, g_version, idx,
                    "Ошибка записи contact.csv");
        return;
    }

    g_version++;
    fprintf(stderr, "[ContactService] Удалён #%u (v%lu)\n",
            idx, cast(ulong)g_version);
    send_result(c, cast(uint8_t)OK, g_version, idx, null);
    broadcast_contacts();
}

private void handle_command(ServiceClient* c, const(uint8_t)* p) {
    uint8_t cmd = p[0];
    if (cmd == ADD) {
        c.subscribed = 0;
        handle_add(c, cast(ContactAddMsg*)p);
    } else if (cmd == UPDATE) {
        handle_update(c, cast(ContactUpdateMsg*)p);
    } else if (cmd == DELETE) {
        handle_delete(c, cast(ContactDeleteMsg*)p);
    } else if (cmd == LIST) {
        c.subscribed = 1;
        send_list(c, cast(uint8_t)OK);
    }
}

private void process_client_messages(ServiceClient* c) {
    while (c.active && c.rx_len > 0) {
        uint8_t cmd = c.rx_buf[0];
        size_t need = 0;
        if (cmd == ADD) need = ContactAddMsg.sizeof;
        else if (cmd == UPDATE) need = ContactUpdateMsg.sizeof;
        else if (cmd == DELETE) need = ContactDeleteMsg.sizeof;
        else if (cmd == LIST) need = 1;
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
    uint8_t[256] tmp;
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
        for (int i = 0; i < CONTACT_CLIENTS_MAX; i++) {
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
        fprintf(stderr, "[ContactService] client connected\n");
    }
}

/* ======================== main ======================== */

extern(C) int main() {
    signal(SIGPIPE, SIG_IGN);

    if (load_contacts_csv() < 0) return 1;

    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, CONTACT_SOCK_PATH.ptr);

    /* Проверяем, не запущен ли уже сервис на этом сокете. */
    int probe = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (probe >= 0) {
        if (cb_connect(probe, cast(sockaddr*)&addr,
                       cast(socklen_t)addr.sizeof) == 0) {
            close(probe);
            fprintf(stderr, "[ContactService] уже запущен на %s\n",
                    CONTACT_SOCK_PATH.ptr);
            return 1;
        }
        close(probe);
    }
    unlink(CONTACT_SOCK_PATH.ptr);

    int lsock = socket(CB_AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0);
    if (lsock < 0) { perror("socket"); return 1; }
    if (cb_bind(lsock, cast(sockaddr*)&addr,
                cast(socklen_t)addr.sizeof) < 0 ||
        listen(lsock, 16) < 0) {
        perror("bind/listen");
        close(lsock);
        return 1;
    }
    chmod(CONTACT_SOCK_PATH.ptr, 0x1B0);
    fprintf(stderr, "[ContactService] слушаю %s, v%lu\n",
            CONTACT_SOCK_PATH.ptr, cast(ulong)g_version);

    for (int i = 0; i < CONTACT_CLIENTS_MAX; i++) {
        memset(&g_clients[i], 0, ServiceClient.sizeof);
        g_clients[i].fd = -1;
    }

    int running = 1;
    while (running) {
        pollfd[CONTACT_CLIENTS_MAX + 1] pfds;
        int[CONTACT_CLIENTS_MAX + 1] map;
        int nfds = 0;

        pfds[nfds] = pollfd.init;
        pfds[nfds].fd = lsock;
        pfds[nfds].events = POLLIN;
        pfds[nfds].revents = 0;
        map[nfds] = -1;
        nfds++;

        for (int i = 0; i < CONTACT_CLIENTS_MAX; i++) {
            ServiceClient* c = &g_clients[i];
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
            if (c.active && (pfds[k].revents & POLLOUT)) flush_client(c);
        }
    }

    close(lsock);
    unlink(CONTACT_SOCK_PATH.ptr);
    return 0;
}
