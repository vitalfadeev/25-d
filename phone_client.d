/* phone_client.d — общий клиент микросервиса телефона.
 *
 * Открывает соединение с PHONE_SOCK_PATH, отправляет CALL/ENDCALL,
 * читает PhoneResultMsg и закрывает соединение.
 */

module phone_client;

import cimports;

private void set_err(char* err, size_t err_cap, const(char)* text) {
    if (!err || err_cap == 0) return;
    snprintf(err, err_cap, "%s", text ? text : cast(const(char)*)"");
}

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

private int phone_request(const(void)* msg, size_t len,
                          char* err, size_t err_cap) {
    int fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        set_err(err, err_cap, cast(const(char)*)"Сервис телефона недоступен");
        return -1;
    }

    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, PHONE_SOCK_PATH.ptr);

    if (cb_connect(fd, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0) {
        close(fd);
        set_err(err, err_cap, cast(const(char)*)"Сервис телефона недоступен");
        return -1;
    }

    if (send_all(fd, msg, len) < 0) {
        close(fd);
        set_err(err, err_cap, cast(const(char)*)"Ошибка отправки в сервис телефона");
        return -1;
    }

    pollfd pfd = pollfd.init;
    pfd.fd = fd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int pr = poll(&pfd, 1, 1000);
    if (pr <= 0) {
        close(fd);
        set_err(err, err_cap, cast(const(char)*)"Сервис телефона не отвечает");
        return -1;
    }

    uint8_t[PhoneResultMsg.sizeof] buf;
    size_t got = 0;
    while (got < buf.length) {
        ssize_t n = recv(fd, cast(void*)(buf.ptr + got),
                         buf.length - got, 0);
        if (n == 0) break;
        if (n < 0) {
            if (errno == EINTR) continue;
            close(fd);
            set_err(err, err_cap, cast(const(char)*)"Ошибка чтения ответа сервиса телефона");
            return -1;
        }
        got += cast(size_t)n;
    }
    close(fd);

    if (got < buf.length) {
        set_err(err, err_cap, cast(const(char)*)"Сервис телефона закрыл соединение");
        return -1;
    }

    PhoneResultMsg res;
    memcpy(cast(void*)&res, cast(const(void)*)buf.ptr, res.sizeof);
    if (res.code == cast(uint8_t)PHONE_OK)
        return 0;

    if (res.text[0] != '\0')
        set_err(err, err_cap, res.text.ptr);
    else
        set_err(err, err_cap, cast(const(char)*)"Ошибка сервиса телефона");
    return -1;
}

extern(C) int phone_client_call(const(char)* number,
                                char* err, size_t err_cap) {
    if (!number || number[0] == '\0') {
        set_err(err, err_cap, cast(const(char)*)"Введите номер телефона");
        return -1;
    }
    size_t n = strlen(number);
    if (n >= PHONE_NUMBER_MAX) {
        set_err(err, err_cap, cast(const(char)*)"Слишком длинный номер телефона");
        return -1;
    }

    PhoneCallMsg msg = PhoneCallMsg.init;
    msg.cmd = cast(uint8_t)CALL;
    memcpy(msg.number.ptr, cast(const(void)*)number, n);
    msg.number[n] = '\0';
    return phone_request(cast(const(void)*)&msg, msg.sizeof, err, err_cap);
}

extern(C) int phone_client_endcall(char* err, size_t err_cap) {
    PhoneHangupMsg msg = PhoneHangupMsg.init;
    msg.cmd = cast(uint8_t)ENDCALL;
    return phone_request(cast(const(void)*)&msg, msg.sizeof, err, err_cap);
}
