/* client3.d — третий клиент: экран активного вызова (имитация телефона)
 *
 * Отображает карточку контакта:
 *   - статус вызова («Идёт вызов...»)
 *   - имя контакта (крупным шрифтом по центру)
 *   - номер телефона контакта
 *   - красную кнопку «Завершить»: закрывает экран вызова с первого
 *     нажатия, после чего сервер автоматически возвращает фокус на список
 *     контактов (client2).
 *
 * Запуск:
 *   ./app_client3 ["Имя контакта"] ["Телефон"]
 *
 * Сборка:
 *   ldc2 -betterC -Os ... client3.d cimports.c -o app_client3 -lrt
 */

module client3;

import cimports;

enum int WIDGET_ID_ENDCALL = 1;

private void render_scene(KioskClient* cli,
                          const(char)* contact_name,
                          const(char)* contact_phone) {
    cli.scene.bg_color = 0x12161EFFu;
    scene_begin(cli.scene);

    float sw = cast(float)cli.font.screen_w;
    float sh = cast(float)cli.font.screen_h;

    /* Центральная карточка вызова */
    float card_w = sw * 0.65f;
    if (card_w < 360.0f) card_w = sw - 40.0f;
    if (card_w > 640.0f) card_w = 640.0f;

    float card_h = sh * 0.65f;
    if (card_h < 320.0f) card_h = sh - 40.0f;
    if (card_h > 460.0f) card_h = 460.0f;

    float card_x = (sw - card_w) * 0.5f;
    float card_y = (sh - card_h) * 0.5f;

    scene_add_rect(cli, WIDGET_ID_NONE,
                   card_x, card_y, card_w, card_h,
                   0x1A222EFFu,  /* фон карточки */
                   0x334155FFu,  /* рамка карточки */
                   2.0f,         /* толщина рамки */
                   16.0f,        /* скругление углов */
                   16.0f,        /* радиус тени */
                   0.0f, 8.0f, 0.45f);

    /* Статус вызова сверху карточки */
    const(char)* status_str = cast(const(char)*)"Идёт вызов...";
    float status_scale     = 0.85f;
    float status_w         = client_measure_text(cli, status_str, status_scale);
    scene_add_text(cli, WIDGET_ID_NONE, status_str,
                   card_x + (card_w - status_w) * 0.5f,
                   card_y + card_h * 0.14f,
                   status_scale, 0x22C55EFFu);

    /* Имя контакта (крупно) */
    float name_scale = 1.35f;
    float name_w     = client_measure_text(cli, contact_name, name_scale);
    scene_add_text(cli, WIDGET_ID_NONE, contact_name,
                   card_x + (card_w - name_w) * 0.5f,
                   card_y + card_h * 0.34f,
                   name_scale, 0xFFFFFFFFu);

    /* Номер телефона контакта */
    float phone_scale = 1.05f;
    float phone_w     = client_measure_text(cli, contact_phone, phone_scale);
    scene_add_text(cli, WIDGET_ID_NONE, contact_phone,
                   card_x + (card_w - phone_w) * 0.5f,
                   card_y + card_h * 0.50f,
                   phone_scale, 0x94A3B8FFu);

    /* Красная кнопка завершения вызова */
    float btn_w = card_w * 0.65f;
    if (btn_w > 320.0f) btn_w = 320.0f;
    float btn_h = 56.0f;
    float btn_x = card_x + (card_w - btn_w) * 0.5f;
    float btn_y = card_y + card_h - btn_h - card_h * 0.12f;

    scene_add_button(cli, WIDGET_ID_ENDCALL,
                     btn_x, btn_y, btn_w, btn_h,
                     0xFFFFFFFFu,  /* белый текст и рамка */
                     0xDC2626FFu,  /* красный фон */
                     cast(const(char)*)"Завершить");
}

extern(C) int main(int argc, char** argv) {
    const(char)* contact_name  = (argc > 1) ? argv[1] : cast(const(char)*)"Иван Петров";
    const(char)* contact_phone = (argc > 2) ? argv[2] : cast(const(char)*)"+7 (999) 111-22-33";

    KioskClient cli;
    memset(&cli, 0, cli.sizeof);
    cli.sock_fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, SOCK_PATH.ptr);
    if (cb_connect(cli.sock_fd, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0) {
        perror("connect");
        return 1;
    }

    uint32_t cid = 0;
    if (recv_font_info(&cli, &cid) < 0) {
        fprintf(stderr, "[Client3] font info failed\n");
        return 1;
    }
    if (client_resize_scene(&cli, 16, 1024) < 0) return 1;

    int need_redraw = 1;

    uint8_t[4096] rx_buf;
    size_t rx_len = 0;

    int running = 1;
    int hangup_sent = 0;
    while (running) {
        pollfd pfd = pollfd.init;
        pfd.fd = cli.sock_fd; pfd.events = POLLIN; pfd.revents = 0;
        int pr = poll(&pfd, 1, 16);
        if (pr < 0) { perror("poll"); break; }

        if (pr > 0 && (pfd.revents & (POLLIN | POLLHUP | POLLERR))) {
            while (rx_len < rx_buf.length) {
                ssize_t r = recv(cli.sock_fd, cast(void*)(rx_buf.ptr + rx_len),
                                 rx_buf.length - rx_len, MSG_DONTWAIT);
                if (r == 0) { running = 0; break; }
                if (r < 0) {
                    if (errno == EAGAIN || errno == CB_EWOULDBLOCK) break;
                    perror("recv"); running = 0; break;
                }
                rx_len += cast(size_t)r;
            }
            if (!running) break;
        }

        while (rx_len > 0) {
            uint8_t cmd = rx_buf[0];

            if (cmd == MSG_MOUSE_EVENT) {
                if (rx_len < MouseEventMsg.sizeof) break;
                MouseEventMsg m;
                memcpy(cast(void*)&m, cast(const(void)*)rx_buf.ptr, m.sizeof);
                memmove(rx_buf.ptr, rx_buf.ptr + m.sizeof, rx_len - m.sizeof);
                rx_len -= m.sizeof;

                if (m.type == MOUSE_CLICK && m.widget_id == WIDGET_ID_ENDCALL) {
                    char[PHONE_TEXT_MAX] err;
                    err[0] = '\0';
                    if (phone_client_endcall(err.ptr, err.length) < 0)
                        fprintf(stderr, "[Client3] Не удалось завершить звонок: %s\n",
                                err.ptr);
                    hangup_sent = 1;
                    fprintf(stderr, "[Client3] Вызов завершён (%s, %s)\n",
                            contact_name, contact_phone);
                    running = 0;
                    break;
                }
            } else if (cmd == MSG_LISTVIEW_CHANGED) {
                if (rx_len < ListviewChangedMsg.sizeof) break;
                memmove(rx_buf.ptr, rx_buf.ptr + ListviewChangedMsg.sizeof,
                        rx_len - ListviewChangedMsg.sizeof);
                rx_len -= ListviewChangedMsg.sizeof;
            } else if (cmd == MSG_LIST_ITEM_ACTIVATED) {
                if (rx_len < ListItemActivatedMsg.sizeof) break;
                memmove(rx_buf.ptr, rx_buf.ptr + ListItemActivatedMsg.sizeof,
                        rx_len - ListItemActivatedMsg.sizeof);
                rx_len -= ListItemActivatedMsg.sizeof;
            } else {
                memmove(rx_buf.ptr, rx_buf.ptr + 1, rx_len - 1);
                rx_len--;
            }
        }

        if (running && need_redraw) {
            render_scene(&cli, contact_name, contact_phone);
            need_redraw = 0;
            uint8_t cmd = MSG_COMMIT;
            if (send(cli.sock_fd, cast(const(void)*)&cmd, 1, MSG_NOSIGNAL) <= 0) break;
        }
    }

    if (!hangup_sent) {
        char[PHONE_TEXT_MAX] err;
        err[0] = '\0';
        if (phone_client_endcall(err.ptr, err.length) < 0)
            fprintf(stderr, "[Client3] Не удалось завершить звонок: %s\n", err.ptr);
    }

    munmap(cast(void*)cli.scene, cli.scene_shm_size);
    close(cli.scene_shm_fd);
    munmap(cast(void*)cli.font, ServerFontInfo.sizeof);
    close(cli.sock_fd);
    return 0;
}
