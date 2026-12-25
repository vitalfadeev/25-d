/* service/phone/service.d — микросервис телефона (бинарник phone_service). */

module service.phone.service;

import cimports;
import sys.paths;
import service.runtime.service_runtime;
import service.phone.state;

__gshared PhoneState g_phone;
__gshared ServiceConn[PHONE_CLIENTS_MAX] g_clients;
__gshared ServiceHooks g_hooks;

private void send_result(ServiceConn* c, uint32_t status, const(char)* text) {
    PhoneResult res;
    memset(&res, 0, PhoneResult.sizeof);
    res.status = status;
    if (text) snprintf(res.text.ptr, res.text.length, "%s", text);
    service_conn_queue(c, PHONE_MSG_RESULT, &res, PhoneResult.sizeof,
                       &g_hooks);
}

private size_t field_len(const(char)* s, size_t cap) {
    size_t n = 0;
    while (n < cap && s[n] != '\0') n++;
    return n;
}

private void handle_call(ServiceConn* c, const(PhoneCall)* m) {
    size_t n = field_len(m.number.ptr, m.number.length);
    if (n == 0) {
        send_result(c, PHONE_RESULT_ERROR, "Введите номер телефона");
        return;
    }
    if (n >= m.number.length) {
        send_result(c, PHONE_RESULT_ERROR, "Слишком длинный номер телефона");
        return;
    }
    if (g_phone.call_active) {
        send_result(c, PHONE_RESULT_ERROR, "Звонок уже идёт");
        return;
    }
    phone_backend_call(&g_phone, m.number.ptr);
    send_result(c, PHONE_RESULT_OK, null);
}

private void handle_endcall(ServiceConn* c) {
    phone_backend_hangup(&g_phone);
    send_result(c, PHONE_RESULT_OK, null);
}

private void on_frame(ServiceConn* c, uint32_t type, const(ubyte)* payload,
                      uint32_t len, void* ctx) {
    cast(void)ctx;
    switch (type) {
        case PHONE_MSG_CALL:
            if (len < PhoneCall.sizeof) {
                send_result(c, PHONE_RESULT_ERROR, "Некорректный кадр CALL");
                return;
            }
            PhoneCall call;
            memcpy(&call, payload, PhoneCall.sizeof);
            handle_call(c, &call);
            break;
        case PHONE_MSG_ENDCALL:
            handle_endcall(c);
            break;
        default:
            send_result(c, PHONE_RESULT_ERROR, "Неизвестная команда");
            break;
    }
}

extern(C) int main() {
    signal(SIGPIPE, SIG_IGN);

    phone_state_init(&g_phone);
    for (int i = 0; i < PHONE_CLIENTS_MAX; i++)
        service_conn_init(&g_clients[i]);

    int lsock = service_listen(path_phone_sock());
    if (lsock < 0) {
        fprintf(stderr, "[PhoneService] не удалось открыть %s\n",
                path_phone_sock());
        return 1;
    }
    fprintf(stderr, "[PhoneService] слушаю %s\n", path_phone_sock());

    g_hooks.ctx = null;
    g_hooks.on_frame = &on_frame;
    g_hooks.on_close = null;
    service_run(lsock, g_clients.ptr, PHONE_CLIENTS_MAX, &g_hooks);

    close(lsock);
    unlink(path_phone_sock());
    return 0;
}
