/* sys/ipc.d — транспортный слой: единый фрейминг сообщений поверх Unix-сокета.
 *
 * Формат кадра: IpcHeader { uint32 type; uint32 length; } + payload.
 * IpReader — буфер приёма с offset-курсором: не делает memmove на каждый кадр,
 * попутно принимает SCM_RIGHTS fd для кадров attach/font.
 */

module sys.ipc;

import cimports;

enum uint IPC_ERR = 0xFFFFFFFFu;

/* ---------- отправка ---------- */

private int send_all(int fd, const(void)* data, size_t len, int flags) {
    const(ubyte)* p = cast(const(ubyte)*)data;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, cast(const(void)*)(p + sent), len - sent,
                         flags | MSG_NOSIGNAL);
        if (n > 0) {
            sent += cast(size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else if (n < 0 && (errno == EAGAIN || errno == CB_EWOULDBLOCK)) {
            return -1;
        } else {
            return -1;
        }
    }
    return 0;
}

extern(C) int ipc_send_all(int fd, const(void)* data, size_t len) {
    return send_all(fd, data, len, 0);
}

extern(C) int ipc_send_frame(int fd, uint32_t type, const(void)* payload,
                             uint32_t len, int pass_fd) {
    if (len > IPC_MAX_PAYLOAD) return -1;
    ubyte[IPC_MAX_PAYLOAD + IpcHeader.sizeof] tmp;
    IpcHeader h;
    h.type = type;
    h.length = len;
    memcpy(tmp.ptr, &h, IpcHeader.sizeof);
    if (len > 0 && payload)
        memcpy(tmp.ptr + IpcHeader.sizeof, payload, len);
    size_t total = IpcHeader.sizeof + len;

    if (pass_fd >= 0) {
        ssize_t n = cb_send_fd_buf(fd, tmp.ptr, total, pass_fd);
        if (n < 0 && errno == EINTR)
            n = cb_send_fd_buf(fd, tmp.ptr, total, pass_fd);
        if (n < 0) return -1;
        if (cast(size_t)n == total) return 0;
        /* Частичная отправка с fd: остаток досылаем обычным потоком. */
        return send_all(fd, tmp.ptr + n, total - cast(size_t)n, 0);
    }
    return send_all(fd, tmp.ptr, total, 0);
}

/* ---------- приём ---------- */

struct IpReader(size_t N) {
    ubyte[N] buf;
    size_t start;
    size_t end;
    int pending_fd;
    uint64_t stream_start;
    uint64_t stream_end;
    uint64_t pending_fd_pos;

    void reset() {
        start = 0;
        end = 0;
        pending_fd = -1;
        stream_start = 0;
        stream_end = 0;
        pending_fd_pos = 0;
    }

    /* Возвращает fd, привязанный к началу текущего кадра (или -1). */
    int take_fd() {
        if (pending_fd >= 0 && pending_fd_pos == stream_start) {
            int fd = pending_fd;
            pending_fd = -1;
            return fd;
        }
        return -1;
    }

    /* Сдвинуть начало буфера к 0, если он почти пуст или курсор ушёл далеко. */
    void compact() {
        if (start == 0) return;
        if (start == end) { start = 0; end = 0; return; }
        if (start >= N / 2) {
            memmove(buf.ptr, buf.ptr + start, end - start);
            end -= start;
            start = 0;
        }
    }

    /* Читает доступное из сокета. Если пришёл fd (SCM_RIGHTS), чтение
     * останавливается, чтобы не перезаписать pending_fd: вызывающий код
     * сначала разберёт кадр с fd, а затем poll/epoll разбудит нас снова.
     * Возвращает количество добавленных байт; -1 — EOF/ошибка/переполнение. */
    int read_available(int fd) {
        size_t total = 0;
        for (;;) {
            if (end == N) compact();
            if (end == N) return -1;

            int rfd = -1;
            uint64_t recv_pos = stream_end;
            ssize_t n = cb_recv_fd_buf(fd, buf.ptr + end, N - end, &rfd);
            if (rfd >= 0) {
                if (pending_fd >= 0) close(rfd);
                else {
                    pending_fd = rfd;
                    pending_fd_pos = recv_pos;
                }
            }
            if (n > 0) {
                end += cast(size_t)n;
                stream_end += cast(uint64_t)n;
                total += cast(size_t)n;
                if (rfd >= 0) return cast(int)total;
                continue;
            }
            if (n == 0) return -1;
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == CB_EWOULDBLOCK) return cast(int)total;
            return -1;
        }
    }

    /* 1 — есть полный кадр в (hdr, payload), 0 — не хватает байт,
     * -1 — некорректная длина. Payload действителен до consume(). */
    int next(ref IpcHeader hdr, ref const(ubyte)* payload) {
        compact();
        if (end - start < IpcHeader.sizeof) return 0;
        memcpy(&hdr, buf.ptr + start, IpcHeader.sizeof);
        if (hdr.length > IPC_MAX_PAYLOAD || hdr.length > N) return -1;
        if (end - start < IpcHeader.sizeof + hdr.length) return 0;
        payload = cast(const(ubyte)*)(buf.ptr + start + IpcHeader.sizeof);
        return 1;
    }

    void consume(uint32_t length) {
        start += IpcHeader.sizeof + length;
        stream_start += IpcHeader.sizeof + length;
        if (start == end) { start = 0; end = 0; }
    }
}
