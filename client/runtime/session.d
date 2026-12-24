/* client/runtime/session.d — подключение к GUI-серверу, handshake, commit, cleanup. */

module client.runtime.session;

import cimports;
import sys.ipc;
import client.runtime.types;

int client_connect(Client* cli, const(char)* tag) {
    memset(cli, 0, Client.sizeof);
    cli.sock_fd = -1;
    cli.scene_shm_fd = -1;
    cli.img_shm_fd = -1;
    cli.tag = tag;
    cli.running = 1;

    cli.sock_fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (cli.sock_fd < 0) { perror("socket"); return -1; }

    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, SOCK_PATH.ptr);
    if (cb_connect(cli.sock_fd, cast(sockaddr*)&addr,
                   cast(socklen_t)addr.sizeof) < 0) {
        perror("connect");
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }

    IpReader!4096 reader;
    reader.reset();
    int font_fd = -1;
    GuiFontInfo info;
    int got_font = 0;

    for (int attempt = 0; attempt < 200 && !got_font; attempt++) {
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
            if (h.type == GUI_MSG_FONT_INFO && h.length >= GuiFontInfo.sizeof) {
                memcpy(&info, payload, GuiFontInfo.sizeof);
                font_fd = reader.take_fd();
                got_font = 1;
            }
            reader.consume(h.length);
            if (got_font) break;
        }
    }

    if (!got_font || font_fd < 0) {
        fprintf(stderr, "[%s] font info failed\n", tag);
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }
    if (info.proto_ver != PROTOCOL_VERSION) {
        fprintf(stderr, "[%s] protocol version mismatch: server=%u client=%u\n",
                tag, info.proto_ver, cast(uint)PROTOCOL_VERSION);
        close(font_fd);
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }

    cli.font = cast(ServerFontInfo*)mmap(null, ServerFontInfo.sizeof,
                                         PROT_READ, MAP_SHARED, font_fd, 0);
    close(font_fd);
    if (cast(void*)cli.font == MAP_FAILED) {
        cli.font = null;
        close(cli.sock_fd);
        cli.sock_fd = -1;
        return -1;
    }
    return 0;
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
}
