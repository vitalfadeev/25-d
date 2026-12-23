/* contact_client.d — общий клиент микросервиса контактов.
 *
 * Подключается к CONTACT_SOCK_PATH и отправляет запросы ADD/UPDATE/LIST/DELETE.
 * Чтение ответов и push-событий выполняют клиенты (client2, client4).
 */

module contact_client;

import cimports;

private int send_all(int fd, const(void)* data, size_t len) {
    const(uint8_t)* p = cast(const(uint8_t)*)data;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, cast(const(void)*)(p + sent), len - sent,
                         MSG_NOSIGNAL);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) return -1;
        sent += cast(size_t)n;
    }
    return 0;
}

private void copy_field(char* dst, size_t cap, const(char)* src) {
    size_t n = 0;
    if (src) {
        while (n + 1 < cap && src[n] != '\0') n++;
        if (n > 0) memcpy(cast(void*)dst, cast(const(void)*)src, n);
    }
    dst[n] = '\0';
}

extern(C) int contact_client_connect() {
    int fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, CONTACT_SOCK_PATH.ptr);

    if (cb_connect(fd, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

extern(C) int contact_client_send_list(int fd) {
    uint8_t cmd = cast(uint8_t)LIST;
    return send_all(fd, cast(const(void)*)&cmd, 1);
}

extern(C) int contact_client_send_add(int fd, const(char)* name,
                                      const(char)* phone) {
    ContactAddMsg msg = ContactAddMsg.init;
    msg.cmd = cast(uint8_t)ADD;
    copy_field(msg.name.ptr, msg.name.length, name);
    copy_field(msg.phone.ptr, msg.phone.length, phone);
    return send_all(fd, cast(const(void)*)&msg, msg.sizeof);
}

extern(C) int contact_client_send_update(int fd, uint32_t index,
                                         const(char)* name,
                                         const(char)* phone) {
    ContactUpdateMsg msg = ContactUpdateMsg.init;
    msg.cmd = cast(uint8_t)UPDATE;
    msg.index = index;
    copy_field(msg.name.ptr, msg.name.length, name);
    copy_field(msg.phone.ptr, msg.phone.length, phone);
    return send_all(fd, cast(const(void)*)&msg, msg.sizeof);
}

extern(C) int contact_client_send_delete(int fd, uint32_t index) {
    ContactDeleteMsg msg = ContactDeleteMsg.init;
    msg.cmd = cast(uint8_t)DELETE;
    msg.index = index;
    return send_all(fd, cast(const(void)*)&msg, msg.sizeof);
}
