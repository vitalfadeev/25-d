/* client/links/contact.d — связь с микросервисом контактов:
 * подключение, переподключение, фрейминг запросов и ответов. */

module client.links.contact;

import cimports;
import sys.ipc;
import sys.net;
import sys.paths;

alias ContactSnapshotFn = void function(void* ctx, uint32_t msg_type,
                                        uint64_t ver,
                                        const(ContactWire)* items,
                                        uint32_t count);
alias ContactResultFn = void function(void* ctx, const(ContactResult)* res);
alias ContactDisconnectFn = void function(void* ctx);

struct ContactCallbacks {
    void* ctx;
    ContactSnapshotFn on_snapshot;
    ContactResultFn on_result;
    ContactDisconnectFn on_disconnect;
}

struct ContactLink {
    int fd;
    IpReader!32768 reader;
    uint64_t retry_at;
    int subscribe;
}

void contact_link_init(ContactLink* l) {
    memset(l, 0, ContactLink.sizeof);
    l.fd = -1;
    l.reader.reset();
}

void contact_link_disconnect(ContactLink* l, ContactCallbacks* cb,
                             uint64_t now) {
    if (l.fd >= 0) close(l.fd);
    l.fd = -1;
    l.reader.reset();
    l.retry_at = now + 500;
    if (cb && cb.on_disconnect) cb.on_disconnect(cb.ctx);
}

int contact_link_send_list(ContactLink* l) {
    if (l.fd < 0) return -1;
    return ipc_send_frame(l.fd, CONTACT_MSG_LIST, null, 0, -1);
}

int contact_link_send_add(ContactLink* l, const(char)* name,
                          const(char)* phone) {
    ContactAdd msg;
    memset(&msg, 0, ContactAdd.sizeof);
    snprintf(msg.name.ptr, msg.name.length, "%s", name ? name : "");
    snprintf(msg.phone.ptr, msg.phone.length, "%s", phone ? phone : "");
    return ipc_send_frame(l.fd, CONTACT_MSG_ADD, &msg, ContactAdd.sizeof, -1);
}

int contact_link_send_update(ContactLink* l, uint32_t index,
                             const(char)* name, const(char)* phone) {
    ContactUpdate msg;
    memset(&msg, 0, ContactUpdate.sizeof);
    msg.index = index;
    snprintf(msg.name.ptr, msg.name.length, "%s", name ? name : "");
    snprintf(msg.phone.ptr, msg.phone.length, "%s", phone ? phone : "");
    return ipc_send_frame(l.fd, CONTACT_MSG_UPDATE, &msg,
                          ContactUpdate.sizeof, -1);
}

int contact_link_send_delete(ContactLink* l, uint32_t index) {
    ContactDelete msg;
    memset(&msg, 0, ContactDelete.sizeof);
    msg.index = index;
    return ipc_send_frame(l.fd, CONTACT_MSG_DELETE, &msg,
                          ContactDelete.sizeof, -1);
}

void contact_link_tick(ContactLink* l, ContactCallbacks* cb) {
    if (l.fd >= 0) return;
    uint64_t now = cb_now_ms();
    if (now < l.retry_at) return;
    l.retry_at = now + 500;

    int fd = unix_connect(path_contact_sock());
    if (fd < 0) return;
    l.fd = fd;
    l.reader.reset();
    if (l.subscribe) contact_link_send_list(l);
}

int contact_link_extra_fd(ContactLink* l) {
    return l.fd;
}

void contact_link_on_readable(ContactLink* l, ContactCallbacks* cb) {
    if (l.fd < 0) return;
    if (l.reader.read_available(l.fd) < 0) {
        contact_link_disconnect(l, cb, cb_now_ms());
        return;
    }
    for (;;) {
        IpcHeader h;
        const(ubyte)* payload;
        int nr = l.reader.next(h, payload);
        if (nr < 0) {
            contact_link_disconnect(l, cb, cb_now_ms());
            return;
        }
        if (nr == 0) break;

        if (h.type == CONTACT_MSG_RESULT && h.length >= ContactResult.sizeof) {
            ContactResult res;
            memcpy(&res, payload, ContactResult.sizeof);
            l.reader.consume(h.length);
            if (cb && cb.on_result) cb.on_result(cb.ctx, &res);
            continue;
        }
        if (h.type == CONTACT_MSG_LIST_SNAPSHOT ||
            h.type == CONTACT_MSG_CHANGED_SNAPSHOT) {
            if (h.length < ContactSnapshotHeader.sizeof) {
                l.reader.consume(h.length);
                continue;
            }
            ContactSnapshotHeader sh;
            memcpy(&sh, payload, ContactSnapshotHeader.sizeof);
            size_t need = ContactSnapshotHeader.sizeof
                        + cast(size_t)sh.count * ContactWire.sizeof;
            if (need > h.length || sh.count > CONTACT_MAX) {
                l.reader.consume(h.length);
                continue;
            }
            const(ContactWire)* items = cast(const(ContactWire)*)(
                payload + ContactSnapshotHeader.sizeof);
            l.reader.consume(h.length);
            if (cb && cb.on_snapshot)
                cb.on_snapshot(cb.ctx, h.type, sh.ver, items, sh.count);
            continue;
        }
        l.reader.consume(h.length);
    }
}
