/* service/contact/service.d — микросервис контактов (бинарник contact_service).
 * Единственный владелец contact.csv: ADD/UPDATE/DELETE/LIST + рассылка снимков. */

module service.contact.service;

import cimports;
import sys.paths;
import service.runtime.service_runtime;
import service.contact.store;

__gshared ContactStore g_store;
__gshared ServiceConn[CONTACT_CLIENTS_MAX] g_clients;
__gshared ServiceHooks g_hooks;

/* ======================== Исходящие кадры ======================== */

private void send_result(ServiceConn* c, uint64_t ver, uint32_t index,
                         const(char)* text) {
    ContactResult res;
    memset(&res, 0, ContactResult.sizeof);
    res.ver = ver;
    res.index = index;
    if (text) snprintf(res.text.ptr, res.text.length, "%s", text);
    service_conn_queue(c, CONTACT_MSG_RESULT, &res, ContactResult.sizeof,
                       &g_hooks);
}

private void send_snapshot(ServiceConn* c, uint32_t msg_type) {
    if (!c.active) return;
    ubyte[IPC_MAX_PAYLOAD] payload;
    ContactSnapshotHeader sh;
    sh.ver = g_store.ver;
    sh.count = cast(uint32_t)g_store.count;
    sh.pad = 0;
    memcpy(payload.ptr, &sh, ContactSnapshotHeader.sizeof);

    ContactWire* dst = cast(ContactWire*)(
        payload.ptr + ContactSnapshotHeader.sizeof);
    for (int i = 0; i < g_store.count; i++) {
        memset(&dst[i], 0, ContactWire.sizeof);
        size_t nl = strlen(g_store.entries[i].name.ptr);
        size_t pl = strlen(g_store.entries[i].phone.ptr);
        if (nl >= CONTACT_NAME_MAX) nl = CONTACT_NAME_MAX - 1;
        if (pl >= CONTACT_PHONE_MAX) pl = CONTACT_PHONE_MAX - 1;
        memcpy(dst[i].name.ptr, g_store.entries[i].name.ptr, nl);
        memcpy(dst[i].phone.ptr, g_store.entries[i].phone.ptr, pl);
    }
    uint32_t len = cast(uint32_t)(cast(size_t)ContactSnapshotHeader.sizeof +
                   cast(size_t)g_store.count * ContactWire.sizeof);
    service_conn_queue(c, msg_type, payload.ptr, len, &g_hooks);
}

private void broadcast_changed() {
    for (int i = 0; i < CONTACT_CLIENTS_MAX; i++) {
        ServiceConn* c = &g_clients[i];
        if (c.active && c.subscribed)
            send_snapshot(c, CONTACT_MSG_CHANGED_SNAPSHOT);
    }
}

/* ======================== Валидация и команды ======================== */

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
        snprintf(err, err_cap, "Введите организацию/службу");
        return -1;
    }
    if (nl >= name_cap) {
        snprintf(err, err_cap, "Слишком длинное название организации");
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

private void handle_add(ServiceConn* c, const(ContactAdd)* m) {
    char[CONTACT_TEXT_MAX] err;
    err[0] = '\0';
    if (validate_fields(m.name.ptr, m.name.length, m.phone.ptr,
                        m.phone.length, err.ptr, err.length) < 0) {
        send_result(c, g_store.ver, 0, err.ptr);
        return;
    }
    if (g_store.count >= CONTACT_MAX) {
        send_result(c, g_store.ver, 0, "Слишком много контактов");
        return;
    }

    int idx = g_store.count;
    ContactEntry* e = &g_store.entries[idx];
    memset(e, 0, ContactEntry.sizeof);
    snprintf(e.name.ptr, e.name.length, "%s", m.name.ptr);
    snprintf(e.phone.ptr, e.phone.length, "%s", m.phone.ptr);
    g_store.count++;

    if (contacts_save(&g_store) < 0) {
        g_store.count--;
        memset(e, 0, ContactEntry.sizeof);
        send_result(c, g_store.ver, 0, "Ошибка записи contact.csv");
        return;
    }

    g_store.ver++;
    fprintf(stderr, "[ContactService] Добавлен #%d: '%s' — '%s' (v%lu)\n",
            idx, e.name.ptr, e.phone.ptr, cast(ulong)g_store.ver);
    send_result(c, g_store.ver, cast(uint32_t)idx, null);
    broadcast_changed();
}

private void handle_update(ServiceConn* c, const(ContactUpdate)* m) {
    char[CONTACT_TEXT_MAX] err;
    err[0] = '\0';
    if (m.index >= cast(uint32_t)g_store.count) {
        send_result(c, g_store.ver, m.index, "Контакт не найден");
        return;
    }
    if (validate_fields(m.name.ptr, m.name.length, m.phone.ptr,
                        m.phone.length, err.ptr, err.length) < 0) {
        send_result(c, g_store.ver, m.index, err.ptr);
        return;
    }

    uint32_t idx = m.index;
    ContactEntry backup = g_store.entries[idx];
    ContactEntry* e = &g_store.entries[idx];
    memset(e, 0, ContactEntry.sizeof);
    snprintf(e.name.ptr, e.name.length, "%s", m.name.ptr);
    snprintf(e.phone.ptr, e.phone.length, "%s", m.phone.ptr);

    if (contacts_save(&g_store) < 0) {
        g_store.entries[idx] = backup;
        send_result(c, g_store.ver, idx,
                    "Ошибка записи contact.csv");
        return;
    }

    g_store.ver++;
    fprintf(stderr, "[ContactService] Изменён #%u: '%s' — '%s' (v%lu)\n",
            idx, e.name.ptr, e.phone.ptr, cast(ulong)g_store.ver);
    send_result(c, g_store.ver, idx, null);
    broadcast_changed();
}

private void handle_delete(ServiceConn* c, const(ContactDelete)* m) {
    if (m.index >= cast(uint32_t)g_store.count) {
        send_result(c, g_store.ver, m.index, "Контакт не найден");
        return;
    }

    uint32_t idx = m.index;
    ContactEntry deleted = g_store.entries[idx];
    size_t tail = cast(size_t)(g_store.count - 1 - cast(int)idx) *
                  ContactEntry.sizeof;
    if (tail > 0)
        memmove(&g_store.entries[idx], &g_store.entries[idx + 1], tail);
    g_store.count--;

    if (contacts_save(&g_store) < 0) {
        if (tail > 0)
            memmove(&g_store.entries[idx + 1], &g_store.entries[idx], tail);
        g_store.entries[idx] = deleted;
        g_store.count++;
        send_result(c, g_store.ver, idx,
                    "Ошибка записи contact.csv");
        return;
    }

    g_store.ver++;
    fprintf(stderr, "[ContactService] Удалён #%u (v%lu)\n",
            idx, cast(ulong)g_store.ver);
    send_result(c, g_store.ver, idx, null);
    broadcast_changed();
}

private void on_frame(ServiceConn* c, uint32_t type, const(ubyte)* payload,
                      uint32_t len, void* ctx) {
    cast(void)ctx;
    switch (type) {
        case CONTACT_MSG_ADD:
            if (len < ContactAdd.sizeof) {
                send_result(c, g_store.ver, 0, "Некорректный кадр ADD");
                return;
            }
            c.subscribed = 0;
            ContactAdd msg;
            memcpy(&msg, payload, ContactAdd.sizeof);
            handle_add(c, &msg);
            break;
        case CONTACT_MSG_UPDATE:
            if (len < ContactUpdate.sizeof) {
                send_result(c, g_store.ver, 0,
                            "Некорректный кадр UPDATE");
                return;
            }
            ContactUpdate upd;
            memcpy(&upd, payload, ContactUpdate.sizeof);
            handle_update(c, &upd);
            break;
        case CONTACT_MSG_DELETE:
            if (len < ContactDelete.sizeof) {
                send_result(c, g_store.ver, 0,
                            "Некорректный кадр DELETE");
                return;
            }
            ContactDelete del;
            memcpy(&del, payload, ContactDelete.sizeof);
            handle_delete(c, &del);
            break;
        case CONTACT_MSG_LIST:
            c.subscribed = 1;
            send_snapshot(c, CONTACT_MSG_LIST_SNAPSHOT);
            break;
        default:
            send_result(c, g_store.ver, 0, "Неизвестная команда");
            break;
    }
}

private void on_close(ServiceConn* c, void* ctx) {
    cast(void)c; cast(void)ctx;
    fprintf(stderr, "[ContactService] client disconnected\n");
}

extern(C) int main() {
    signal(SIGPIPE, SIG_IGN);

    if (contacts_load(&g_store) < 0) return 1;
    for (int i = 0; i < CONTACT_CLIENTS_MAX; i++)
        service_conn_init(&g_clients[i]);

    int lsock = service_listen(path_contact_sock());
    if (lsock < 0) {
        fprintf(stderr, "[ContactService] не удалось открыть %s\n",
                path_contact_sock());
        return 1;
    }
    fprintf(stderr, "[ContactService] слушаю %s, v%lu\n",
            path_contact_sock(), cast(ulong)g_store.ver);

    g_hooks.ctx = null;
    g_hooks.on_frame = &on_frame;
    g_hooks.on_close = &on_close;
    service_run(lsock, g_clients.ptr, CONTACT_CLIENTS_MAX, &g_hooks);

    close(lsock);
    unlink(path_contact_sock());
    return 0;
}
