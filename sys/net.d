/* sys/net.d — обёртки Unix-доменных сокетов. */

module sys.net;

import cimports;

int unix_connect(const(char)* path) {
    int fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strncpy(addr.sun_path.ptr, path, addr.sun_path.length - 1);
    if (cb_connect(fd, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/* Проверяет, слушает ли уже кто-то path. */
int unix_socket_alive(const(char)* path) {
    int fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return 0;
    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strncpy(addr.sun_path.ptr, path, addr.sun_path.length - 1);
    int ok = cb_connect(fd, cast(sockaddr*)&addr,
                        cast(socklen_t)addr.sizeof) == 0;
    close(fd);
    return ok;
}

/* Создаёт неблокирующий слушающий сокет. Возвращает fd или -1. */
int unix_listen(const(char)* path) {
    unlink(path);
    int fd = socket(CB_AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0);
    if (fd < 0) return -1;
    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strncpy(addr.sun_path.ptr, path, addr.sun_path.length - 1);
    if (cb_bind(fd, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0 ||
        listen(fd, 16) < 0) {
        close(fd);
        return -1;
    }
    chmod(path, 0x1B0);
    return fd;
}
