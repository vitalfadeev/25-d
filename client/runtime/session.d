/* client/runtime/session.d — подключение к GUI-серверу, handshake, commit, cleanup. */

module client.runtime.session;

import cimports;
import sys.ipc;
import sys.paths;
import client.runtime.types;

int client_connect(Client* cli, const(char)* tag) {
    memset(cli, 0, Client.sizeof);
    cli.sock_fd = -1;
    cli.scene_shm_fd = -1;
    cli.img_shm_fd = -1;
    cli.scene_parent = -1;
    cli.tag = tag;
    cli.running = 1;

    cli.sock_fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (cli.sock_fd < 0) { perror("socket"); return -1; }

    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    const(char)* sp = path_gui_sock();
    strncpy(addr.sun_path.ptr, sp, addr.sun_path.length - 1);
    if (cb_connect(cli.sock_fd, cast(sockaddr*)&addr,
                   cast(socklen_t)addr.sizeof) < 0) {
        perror("connect");
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }

    IpReader!4096 reader;
    reader.reset();
    GuiHello hello;
    int got_hello = 0;

    for (int attempt = 0; attempt < 200 && !got_hello; attempt++) {
        pollfd pfd = pollfd.init;
        pfd.fd = cli.sock_fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 50);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (pr == 0) continue;
        if (reader.read_available(cli.sock_fd) < 0) break;

        for (;;) {
            IpcHeader h;
            const(ubyte)* payload;
            int nr = reader.next(h, payload);
            if (nr <= 0) break;
            if (h.type == GUI_MSG_HELLO && h.length >= GuiHello.sizeof) {
                memcpy(&hello, payload, GuiHello.sizeof);
                got_hello = 1;
            }
            reader.consume(h.length);
            if (got_hello) break;
        }
    }

    if (!got_hello) {
        fprintf(stderr, "[%s] hello failed\n", tag);
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }
    if (hello.proto_ver != PROTOCOL_VERSION) {
        fprintf(stderr, "[%s] protocol version mismatch: server=%u client=%u\n",
                tag, hello.proto_ver, cast(uint)PROTOCOL_VERSION);
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }

    cli.cid = hello.cid;
    cli.screen_w = hello.screen_w;
    cli.screen_h = hello.screen_h;
    return 0;
}

/* Применяет полученные метрики шрифта (fd из SCM_RIGHTS). */
int client_apply_font_info(Client* cli, const(GuiFontInfo)* info, int font_fd) {
    if (!cli || !info) {
        if (font_fd >= 0) close(font_fd);
        return -1;
    }
    if (info.proto_ver != PROTOCOL_VERSION) {
        fprintf(stderr, "[%s] font info protocol mismatch: server=%u client=%u\n",
                cli.tag ? cli.tag : "Client", info.proto_ver,
                cast(uint)PROTOCOL_VERSION);
        if (font_fd >= 0) close(font_fd);
        return -1;
    }
    if (font_fd < 0) return -1;
    if (cli.font && cast(void*)cli.font != MAP_FAILED)
        munmap(cast(void*)cli.font, ServerFontInfo.sizeof);
    ServerFontInfo* fi = cast(ServerFontInfo*)mmap(
        null, ServerFontInfo.sizeof, PROT_READ, MAP_SHARED, font_fd, 0);
    close(font_fd);
    if (cast(void*)fi == MAP_FAILED) {
        cli.font = null;
        return -1;
    }
    cli.font = fi;
    return 0;
}

int client_request_font_metrics(Client* cli) {
    if (!cli || cli.sock_fd < 0) return -1;
    return ipc_send_frame(cli.sock_fd, GUI_MSG_REQUEST_FONT_INFO,
                          null, 0, -1);
}

/* Ожидает ответ GUI_MSG_FONT_INFO (если запрос уже отправлен). */
int client_wait_font_metrics(Client* cli, int timeout_ms) {
    if (!cli || cli.sock_fd < 0) return -1;
    if (timeout_ms <= 0) timeout_ms = 2000;
    uint64_t deadline = cb_now_ms() + cast(uint64_t)timeout_ms;

    IpReader!4096 reader;
    reader.reset();
    while (cb_now_ms() < deadline) {
        int remain = cast(int)(deadline - cb_now_ms());
        if (remain <= 0) break;
        int wait = remain < 50 ? remain : 50;
        pollfd pfd = pollfd.init;
        pfd.fd = cli.sock_fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, wait);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (pr == 0) continue;
        if (reader.read_available(cli.sock_fd) < 0) break;
        for (;;) {
            IpcHeader h;
            const(ubyte)* payload;
            int nr = reader.next(h, payload);
            if (nr < 0) return -1;
            if (nr == 0) break;
            if (h.type == GUI_MSG_FONT_INFO) {
                int fd = reader.take_fd();
                GuiFontInfo info;
                int ok = 0;
                if (h.length >= GuiFontInfo.sizeof) {
                    memcpy(&info, payload, GuiFontInfo.sizeof);
                    ok = 1;
                }
                reader.consume(h.length);
                if (!ok) {
                    if (fd >= 0) close(fd);
                    return -1;
                }
                return client_apply_font_info(cli, &info, fd);
            }
            reader.consume(h.length);
        }
    }
    return -1;
}

/* Явный запрос метрик шрифта: отправить запрос и дождаться ответа. */
int client_load_font_metrics(Client* cli, int timeout_ms) {
    if (!cli) return -1;
    if (cli.font && cast(void*)cli.font != MAP_FAILED) return 0;
    if (client_request_font_metrics(cli) < 0) return -1;
    return client_wait_font_metrics(cli, timeout_ms);
}

int client_commit(Client* cli) {
    return ipc_send_frame(cli.sock_fd, GUI_MSG_COMMIT, null, 0, -1);
}

int client_send_focus(Client* cli) {
    return ipc_send_frame(cli.sock_fd, GUI_MSG_FOCUS, null, 0, -1);
}

int client_attach_image(Client* cli, int img_fd) {
    return ipc_send_frame(cli.sock_fd, GUI_MSG_ATTACH_IMAGE, null, 0, img_fd);
}

void client_disconnect(Client* cli) {
    if (cli.img_buf && cast(void*)cli.img_buf != MAP_FAILED)
        munmap(cast(void*)cli.img_buf, cli.img_shm_size);
    if (cli.img_shm_fd >= 0) close(cli.img_shm_fd);
    if (cli.scene && cast(void*)cli.scene != MAP_FAILED)
        munmap(cast(void*)cli.scene, cli.scene_shm_size);
    if (cli.scene_shm_fd >= 0) close(cli.scene_shm_fd);
    if (cli.font && cast(void*)cli.font != MAP_FAILED)
        munmap(cast(void*)cli.font, ServerFontInfo.sizeof);
    if (cli.sock_fd >= 0) close(cli.sock_fd);
    memset(cli, 0, Client.sizeof);
    cli.sock_fd = -1;
    cli.scene_shm_fd = -1;
    cli.img_shm_fd = -1;
    cli.scene_parent = -1;
}
