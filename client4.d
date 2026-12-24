/* client4.d — форма добавления контакта
 *
 * Поля «Имя» и «Телефон» (виджет Textline) и кнопка «Сохранить».
 * По нажатию кнопки контакт отправляется микросервису контактов (ADD),
 * сервис сохраняет contact.csv и оповещает всех клиентов.
 *
 * Запуск (без параметров): ./app_client4
 */

module client4;

import cimports;

enum int WIDGET_ID_NAME = 1;
enum int WIDGET_ID_PHONE = 2;
enum int WIDGET_ID_ADD    = 3;

enum int NAME_MAX = 63;
enum int PHONE_MAX = 31;

static char[NAME_MAX + 1] g_name = 0;
static char[PHONE_MAX + 1] g_phone = 0;
static char[128] g_status = 0;
static uint32_t g_status_color = 0x22C55EFFu;
static int g_focus = 0; /* 0 — имя, 1 — телефон */
static int g_need_redraw = 1;

/* Состояние подключения к микросервису контактов */
static int g_contact_fd = -1;
enum size_t CONTACT_RX_CAP = ContactResultMsg.sizeof + 256;
static uint8_t[CONTACT_RX_CAP] g_contact_rx;
static size_t g_contact_rx_len = 0;
static uint64_t g_contact_retry_at = 0;
static int g_add_pending = 0;

/* ======================== UTF-8 helpers (libutf8proc) ======================== */

private size_t utf8_encode(char* dst, uint32_t cp) {
    utf8proc_ssize_t n = utf8proc_encode_char(cast(utf8proc_int32_t)cp,
                                               cast(utf8proc_uint8_t*)dst);
    if (n <= 0) return 0;
    return cast(size_t)n;
}

private void append_codepoint(char* buf, size_t cap, uint32_t cp) {
    char[4] tmp;
    size_t n = utf8_encode(tmp.ptr, cp);
    size_t len = strlen(buf);
    if (len + n >= cap) return;
    memcpy(buf + len, tmp.ptr, n);
    buf[len + n] = '\0';
}

private void backspace_utf8(char* buf) {
    size_t n = strlen(buf);
    if (n == 0) return;
    n--;
    while (n > 0 && ((cast(uint8_t)buf[n]) & 0xC0) == 0x80) n--;
    buf[n] = '\0';
}

private void set_status(const(char)* text, uint32_t color) {
    snprintf(g_status.ptr, g_status.length, "%s", text);
    g_status_color = color;
    g_need_redraw = 1;
}

/* ======================== Связь с микросервисом контактов ======================== */

private void contact_disconnect(uint64_t now) {
    if (g_contact_fd >= 0) close(g_contact_fd);
    g_contact_fd = -1;
    g_contact_rx_len = 0;
    g_contact_retry_at = now + 500;

    if (g_add_pending) {
        g_add_pending = 0;
        set_status(cast(const(char)*)"Сервис контактов недоступен", 0xFB7185FFu);
    }
}

private void contact_try_connect(uint64_t now) {
    if (g_contact_fd >= 0) return;
    if (now < g_contact_retry_at) return;
    g_contact_retry_at = now + 500;

    int fd = contact_client_connect();
    if (fd < 0) return;
    g_contact_fd = fd;
    g_contact_rx_len = 0;
}

private int process_contact_rx() {
    while (g_contact_rx_len > 0) {
        uint8_t code = g_contact_rx[0];
        if (code != cast(uint8_t)OK && code != cast(uint8_t)ERROR)
            return -1;
        if (g_contact_rx_len < ContactResultMsg.sizeof) break;

        ContactResultMsg m;
        memcpy(cast(void*)&m, cast(const(void)*)g_contact_rx.ptr, m.sizeof);

        if (code == cast(uint8_t)OK) {
            g_add_pending = 0;
            fprintf(stderr, "[Client4] Контакт сохранен: '%s' — '%s' -> %s (v%lu)\n",
                    cast(const(char)*)g_name.ptr,
                    cast(const(char)*)g_phone.ptr,
                    CONTACT_CSV_PATH.ptr, cast(ulong)m.ver);
            g_name[0] = '\0';
            g_phone[0] = '\0';
            g_focus = 0;
            set_status(cast(const(char)*)"Контакт сохранен", 0x22C55EFFu);
        } else {
            g_add_pending = 0;
            fprintf(stderr, "[Client4] Ошибка сервиса контактов: %s\n", m.text.ptr);
            set_status(m.text.ptr, 0xFB7185FFu);
        }
        g_need_redraw = 1;

        if (g_contact_rx_len > ContactResultMsg.sizeof)
            memmove(g_contact_rx.ptr, g_contact_rx.ptr + ContactResultMsg.sizeof,
                    g_contact_rx_len - ContactResultMsg.sizeof);
        g_contact_rx_len -= ContactResultMsg.sizeof;
    }
    return 0;
}

private int contact_read_available() {
    for (;;) {
        if (g_contact_rx_len >= g_contact_rx.length) return -1;
        ssize_t r = recv(g_contact_fd,
                         cast(void*)(g_contact_rx.ptr + g_contact_rx_len),
                         g_contact_rx.length - g_contact_rx_len, MSG_DONTWAIT);
        if (r > 0) {
            g_contact_rx_len += cast(size_t)r;
            continue;
        }
        if (r == 0) {
            process_contact_rx();
            return -1;
        }
        if (errno == EINTR) continue;
        if (errno == EAGAIN || errno == CB_EWOULDBLOCK) break;
        return -1;
    }
    return process_contact_rx();
}

private void submit_contact() {
    if (g_add_pending) return;
    if (g_name[0] == '\0' || g_phone[0] == '\0') {
        set_status(cast(const(char)*)"Введите имя и телефон", 0xFB7185FFu);
        return;
    }

    uint64_t now = cb_now_ms();
    if (g_contact_fd < 0) contact_try_connect(now);
    if (g_contact_fd < 0) {
        set_status(cast(const(char)*)"Сервис контактов недоступен", 0xFB7185FFu);
        return;
    }

    if (contact_client_send_add(g_contact_fd, cast(const(char)*)g_name.ptr,
                                cast(const(char)*)g_phone.ptr) < 0) {
        contact_disconnect(now);
        set_status(cast(const(char)*)"Сервис контактов недоступен", 0xFB7185FFu);
        return;
    }
    g_add_pending = 1;
    set_status(cast(const(char)*)"Сохранение...", 0x94A3B8FFu);
}

private void render_scene(KioskClient* cli) {
    cli.scene.bg_color = 0x12161EFFu;
    scene_begin(cli.scene);

    float sw = cast(float)cli.font.screen_w;

    float margin = 24.0f;
    float field_w = sw - 2.0f * margin;
    if (field_w < 80.0f) field_w = sw > 80.0f ? sw - 80.0f : 0.0f;
    float field_h = 56.0f;

    float title_scale = 1.2f;
    const(char)* title = cast(const(char)*)"Новый контакт";
    float title_w = client_measure_text(cli, title, title_scale);
    float title_h = cli.font.line_height * title_scale;
    float y = 40.0f;
    scene_add_text(cli, WIDGET_ID_NONE, title,
                   (sw - title_w) * 0.5f, y,
                   title_scale, 0xFFFFFFFFu);
    y += title_h + 36.0f;

    float label_scale = 0.85f;
    float label_h = cli.font.line_height * label_scale;

    scene_add_text(cli, WIDGET_ID_NONE, cast(const(char)*)"Имя",
                   margin, y, label_scale, 0x94A3B8FFu);
    y += label_h + 8.0f;

    scene_add_textline(cli, WIDGET_ID_NAME,
                       margin, y, field_w, field_h,
                       0xF8FAFCFFu,   /* текст */
                       0x0F172AFFu,   /* фон поля */
                       0x475569FFu,   /* рамка */
                       0x3B82F6FFu,   /* рамка в фокусе */
                       g_focus == 0, g_name.ptr);
    y += field_h + 28.0f;

    scene_add_text(cli, WIDGET_ID_NONE, cast(const(char)*)"Телефон",
                   margin, y, label_scale, 0x94A3B8FFu);
    y += label_h + 8.0f;

    scene_add_textline(cli, WIDGET_ID_PHONE,
                       margin, y, field_w, field_h,
                       0xF8FAFCFFu,
                       0x0F172AFFu,
                       0x475569FFu,
                       0x3B82F6FFu,
                       g_focus == 1, g_phone.ptr);
    y += field_h + 36.0f;

    scene_add_button(cli, WIDGET_ID_ADD,
                     margin, y, field_w, field_h,
                     0xECFDF5FFu,   /* цвет текста */
                     0x059669FFu,   /* зелёный фон */
                     cast(const(char)*)"Сохранить");

    if (g_status[0]) {
        float status_scale = 0.85f;
        scene_add_text(cli, WIDGET_ID_NONE, g_status.ptr,
                       margin, y, status_scale, g_status_color);
    }
}

/* ======================== main ======================== */

extern(C) int main() {
    signal(SIGPIPE, SIG_IGN);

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
        fprintf(stderr, "[Client4] font info failed\n");
        return 1;
    }
    if (client_resize_scene(&cli, 16, 4096) < 0) return 1;

    uint8_t[4096] rx_buf;
    size_t rx_len = 0;

    contact_try_connect(cb_now_ms());

    int running = 1;
    while (running) {
        uint64_t now = cb_now_ms();
        contact_try_connect(now);

        pollfd[2] pfds;
        int nfds = 0;

        pfds[nfds] = pollfd.init;
        pfds[nfds].fd = cli.sock_fd;
        pfds[nfds].events = POLLIN;
        pfds[nfds].revents = 0;
        nfds++;

        int contact_poll_idx = -1;
        if (g_contact_fd >= 0) {
            contact_poll_idx = nfds;
            pfds[nfds] = pollfd.init;
            pfds[nfds].fd = g_contact_fd;
            pfds[nfds].events = POLLIN;
            pfds[nfds].revents = 0;
            nfds++;
        }

        int pr = poll(pfds.ptr, cast(nfds_t)nfds, 16);
        if (pr < 0) {
            if (errno == EINTR) continue;
            perror("poll");
            break;
        }

        if (contact_poll_idx >= 0 && pr > 0 &&
            pfds[contact_poll_idx].revents != 0) {
            uint32_t rev = pfds[contact_poll_idx].revents;
            if (rev & (POLLIN | POLLHUP)) {
                if (contact_read_available() < 0)
                    contact_disconnect(cb_now_ms());
            }
            if (g_contact_fd >= 0 && (rev & (POLLERR | POLLNVAL)))
                contact_disconnect(cb_now_ms());
        }

        if (pr > 0 && (pfds[0].revents & (POLLIN | POLLHUP | POLLERR))) {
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

                if (m.type != MOUSE_CLICK) continue;

                if (m.widget_id == WIDGET_ID_NAME) {
                    if (g_focus != 0) { g_focus = 0; g_need_redraw = 1; }
                } else if (m.widget_id == WIDGET_ID_PHONE) {
                    if (g_focus != 1) { g_focus = 1; g_need_redraw = 1; }
                } else if (m.widget_id == WIDGET_ID_ADD) {
                    submit_contact();
                }
            } else if (cmd == MSG_KEY_EVENT) {
                if (rx_len < KeyEventMsg.sizeof) break;
                KeyEventMsg k;
                memcpy(cast(void*)&k, cast(const(void)*)rx_buf.ptr, k.sizeof);
                memmove(rx_buf.ptr, rx_buf.ptr + k.sizeof, rx_len - k.sizeof);
                rx_len -= k.sizeof;

                char* buf;
                size_t cap;
                if (g_focus == 0) { buf = &g_name[0]; cap = g_name.length; }
                else { buf = &g_phone[0]; cap = g_phone.length; }

                if (k.key == KEY_TAB) {
                    g_focus = (g_focus == 0) ? 1 : 0;
                    g_need_redraw = 1;
                } else if (k.key == KEY_BACKSPACE) {
                    backspace_utf8(buf);
                    g_need_redraw = 1;
                } else if (k.codepoint != 0) {
                    append_codepoint(buf, cap, k.codepoint);
                    g_need_redraw = 1;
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

        if (running && g_need_redraw) {
            render_scene(&cli);
            g_need_redraw = 0;
            uint8_t cmd = MSG_COMMIT;
            if (send(cli.sock_fd, cast(const(void)*)&cmd, 1, MSG_NOSIGNAL) <= 0) break;
        }
    }

    if (g_contact_fd >= 0) close(g_contact_fd);
    munmap(cast(void*)cli.scene, cli.scene_shm_size);
    close(cli.scene_shm_fd);
    munmap(cast(void*)cli.font, ServerFontInfo.sizeof);
    close(cli.sock_fd);
    return 0;
}
