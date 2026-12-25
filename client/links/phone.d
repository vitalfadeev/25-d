/* client/links/phone.d — одноразовые запросы CALL/ENDCALL к сервису телефона. */

module client.links.phone;

import cimports;
import sys.ipc;
import sys.net;
import sys.paths;

private void set_err(char* err, size_t err_cap, const(char)* text) {
    if (!err || err_cap == 0) return;
    if (!text) { err[0] = '\0'; return; }
    snprintf(err, err_cap, "%s", text);
}

private int phone_request(uint32_t type, const(void)* payload, uint32_t len,
                          char* err, size_t err_cap) {
    int fd = unix_connect(path_phone_sock());
    if (fd < 0) {
        set_err(err, err_cap, cast(const(char)*)"Сервис телефона недоступен");
        return -1;
    }
    if (ipc_send_frame(fd, type, payload, len, -1) < 0) {
        close(fd);
        set_err(err, err_cap, cast(const(char)*)"Ошибка отправки в сервис телефона");
        return -1;
    }

    IpReader!1024 reader;
    reader.reset();
    PhoneResult res;
    int got = 0;

    for (int attempt = 0; attempt < 100 && !got; attempt++) {
        pollfd pfd = pollfd.init;
        pfd.fd = fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 20);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (pr == 0) continue;
        if (reader.read_available(fd) < 0) break;
        for (;;) {
            IpcHeader h;
            const(ubyte)* p;
            int nr = reader.next(h, p);
            if (nr <= 0) break;
            if (h.type == PHONE_MSG_RESULT && h.length >= PhoneResult.sizeof) {
                memcpy(&res, p, PhoneResult.sizeof);
                got = 1;
            }
            reader.consume(h.length);
            if (got) break;
        }
    }
    close(fd);

    if (!got) {
        set_err(err, err_cap, cast(const(char)*)"Сервис телефона не отвечает");
        return -1;
    }
    if (res.status == PHONE_RESULT_OK) return 0;
    if (res.text[0] != '\0')
        set_err(err, err_cap, res.text.ptr);
    else
        set_err(err, err_cap, cast(const(char)*)"Ошибка сервиса телефона");
    return -1;
}

int phone_client_call(const(char)* number, char* err, size_t err_cap) {
    if (!number || number[0] == '\0') {
        set_err(err, err_cap, cast(const(char)*)"Введите номер телефона");
        return -1;
    }
    if (strlen(number) >= PHONE_NUMBER_MAX) {
        set_err(err, err_cap, cast(const(char)*)"Слишком длинный номер телефона");
        return -1;
    }
    PhoneCall msg;
    memset(&msg, 0, PhoneCall.sizeof);
    snprintf(msg.number.ptr, msg.number.length, "%s", number);
    return phone_request(PHONE_MSG_CALL, &msg, PhoneCall.sizeof, err, err_cap);
}

int phone_client_endcall(char* err, size_t err_cap) {
    return phone_request(PHONE_MSG_ENDCALL, null, 0, err, err_cap);
}
