/* client2.d — клиент: ListView со списком контактов из микросервиса contact
 *
 * Подключается к CONTACT_SOCK_PATH, получает снимок контактов (LIST) и
 * слушает push-события CONTACT_CHANGED. При изменении списка перестраивает
 * ListView без прямого чтения contact.csv.
 *
 * При клике по кнопке «Добавить» запускает ./app_client4 (через fork + execl).
 */

module client2;

import cimports;

enum int WIDGET_ID_CONTACTS = 0;
enum int WIDGET_ID_ADD_BTN  = 1;
enum int MAX_CONTACTS       = 256;
static immutable char[14] CLIENT3_BIN_PATH = "./app_client3";
static immutable char[14] CLIENT4_BIN_PATH = "./app_client4";

enum float ADD_BTN_H    = 56.0f;
enum float ADD_BTN_MARGIN = 16.0f;
enum float HEADER_H     = 120.0f;
enum float LV_Y         = HEADER_H;

enum size_t CONTACT_RX_CAP =
    ContactListHeader.sizeof + cast(size_t)CONTACT_MAX * ContactWire.sizeof + 1024;

struct Contact {
    char[64] name;
    char[32] phone;
    char[104] display;
}

static Contact[MAX_CONTACTS] g_contacts;
static const(char)*[MAX_CONTACTS] g_contact_ptrs;
static int g_contact_count = 0;

/* Состояние подключения к микросервису контактов */
static int g_contact_fd = -1;
static uint8_t[CONTACT_RX_CAP] g_contact_rx;
static size_t g_contact_rx_len = 0;
static uint64_t g_contact_version = 0;
static uint64_t g_contact_retry_at = 0;

/* Запуск экрана вызова (client3) с передачей имени и телефона */
private void launch_call_screen(const(char)* name, const(char)* phone) {
    /* Сначала просим микросервис телефона инициировать звонок. */
    char[PHONE_TEXT_MAX] err;
    err[0] = '\0';
    if (phone_client_call(phone, err.ptr, err.length) < 0) {
        fprintf(stderr, "[Client2] Не удалось позвонить на %s: %s\n",
                phone, err.ptr);
        return;
    }

    pid_t pid = fork();
    if (pid < 0) {
        perror("[Client2] fork");
        return;
    }
    if (pid == 0) {
        /* Дочерний процесс: подменяем образ на app_client3 */
        execl(CLIENT3_BIN_PATH.ptr, "app_client3", name, phone, cast(const(char)*)null);
        perror("[Client2] execl app_client3");
        _exit(127);
    }
    fprintf(stderr, "[Client2] Запущен %s (PID %d) для '%s' (%s)\n",
            CLIENT3_BIN_PATH.ptr, cast(int)pid, name, phone);
}

/* Запуск формы добавления контакта (client4) */
private void launch_add_contact_screen() {
    pid_t pid = fork();
    if (pid < 0) {
        perror("[Client2] fork");
        return;
    }
    if (pid == 0) {
        execl(CLIENT4_BIN_PATH.ptr, "app_client4", cast(const(char)*)null);
        perror("[Client2] execl app_client4");
        _exit(127);
    }
    fprintf(stderr, "[Client2] Запущен %s (PID %d)\n",
            CLIENT4_BIN_PATH.ptr, cast(int)pid);
}

/* Удалить из номера всё, кроме цифр, и отформатировать как N-NNN-NNN-NN-NN.
 * Префикс сохраняется как есть (в частности, +7 остаётся 7).
 * 10-значный номер дополняется восьмёркой. */
private void format_phone(const(char)* src, char* dst, size_t dst_size) {
    char[32] digits;
    size_t n = 0;
    for (const(char)* p = src; p && *p && n < digits.length - 1; p++) {
        if (*p >= '0' && *p <= '9')
            digits[n++] = *p;
    }
    digits[n] = '\0';

    if (n == 10 && n < digits.length - 1) {
        for (size_t i = n; i > 0; i--)
            digits[i] = digits[i - 1];
        digits[0] = '8';
        n++;
        digits[n] = '\0';
    }

    if (n == 11) {
        snprintf(dst, dst_size, "%c-%c%c%c-%c%c%c-%c%c-%c%c",
                 digits[0], digits[1], digits[2], digits[3],
                 digits[4], digits[5], digits[6],
                 digits[7], digits[8], digits[9], digits[10]);
    } else {
        snprintf(dst, dst_size, "%s", digits.ptr);
    }
}

/* Сокращённый вид номера для строки ListView: только 4 последние цифры. */
private void format_phone_tail(const(char)* formatted, char* dst, size_t dst_size) {
    char[32] digits;
    size_t n = 0;
    for (const(char)* p = formatted; p && *p && n < digits.length - 1; p++) {
        if (*p >= '0' && *p <= '9')
            digits[n++] = *p;
    }
    digits[n] = '\0';

    if (n >= 4) {
        snprintf(dst, dst_size, "...%c%c-%c%c",
                 digits[n - 4], digits[n - 3], digits[n - 2], digits[n - 1]);
    } else {
        snprintf(dst, dst_size, "%s", formatted);
    }
}

private size_t bounded_strlen(const(char)* s, size_t cap) {
    size_t n = 0;
    while (n < cap && s[n] != '\0') n++;
    return n;
}

/* Применить снимок списка контактов, полученный от микросервиса. */
private void apply_contact_snapshot(const ContactWire* items, int count) {
    if (count < 0) count = 0;
    if (count > MAX_CONTACTS) count = MAX_CONTACTS;
    g_contact_count = count;

    for (int i = 0; i < g_contact_count; i++) {
        Contact* item = &g_contacts[i];
        memset(item, 0, Contact.sizeof);

        size_t nl = bounded_strlen(items[i].name.ptr, items[i].name.length);
        if (nl >= item.name.length) nl = item.name.length - 1;
        if (nl > 0) memcpy(item.name.ptr, items[i].name.ptr, nl);
        item.name[nl] = '\0';

        format_phone(items[i].phone.ptr, item.phone.ptr, item.phone.length);
        if (item.phone[0] != '\0') {
            char[16] tail;
            format_phone_tail(item.phone.ptr, tail.ptr, tail.length);
            snprintf(item.display.ptr, item.display.length, "%s\t%s",
                     item.name.ptr, tail.ptr);
        } else {
            snprintf(item.display.ptr, item.display.length, "%s", item.name.ptr);
        }
        g_contact_ptrs[i] = cast(const(char)*)item.display.ptr;
    }
}

/* Разобрать буфер ответов/событий микросервиса контактов.
 * Возвращает 0 при успехе, -1 при нарушении протокола. */
private int process_contact_rx(int* selected_index, int* need_redraw) {
    while (g_contact_rx_len > 0) {
        uint8_t code = g_contact_rx[0];

        if (code == cast(uint8_t)OK || code == cast(uint8_t)CONTACT_CHANGED) {
            if (g_contact_rx_len < ContactListHeader.sizeof) break;

            ContactListHeader h;
            memcpy(cast(void*)&h, cast(const(void)*)g_contact_rx.ptr, h.sizeof);
            if (h.count > CONTACT_MAX) return -1;

            size_t need = ContactListHeader.sizeof
                        + cast(size_t)h.count * ContactWire.sizeof;
            if (g_contact_rx_len < need) break;

            const ContactWire* items = cast(const ContactWire*)(
                g_contact_rx.ptr + ContactListHeader.sizeof);
            apply_contact_snapshot(items, cast(int)h.count);

            if (g_contact_count == 0) {
                *selected_index = -1;
            } else {
                if (*selected_index < 0) *selected_index = 0;
                else if (*selected_index >= g_contact_count)
                    *selected_index = g_contact_count - 1;
            }
            g_contact_version = h.ver;
            *need_redraw = 1;

            const(char)* tag =
                (code == cast(uint8_t)CONTACT_CHANGED)
                ? cast(const(char)*)" [change]" : cast(const(char)*)"";
            fprintf(stderr, "[Client2] Контакты обновлены: %d (v%lu)%s\n",
                    g_contact_count, cast(ulong)g_contact_version, tag);

            if (g_contact_rx_len > need)
                memmove(g_contact_rx.ptr, g_contact_rx.ptr + need,
                        g_contact_rx_len - need);
            g_contact_rx_len -= need;
        } else if (code == cast(uint8_t)ERROR) {
            if (g_contact_rx_len < ContactResultMsg.sizeof) break;
            ContactResultMsg m;
            memcpy(cast(void*)&m, cast(const(void)*)g_contact_rx.ptr, m.sizeof);
            fprintf(stderr, "[Client2] Ошибка сервиса контактов: %s\n", m.text.ptr);
            if (g_contact_rx_len > ContactResultMsg.sizeof)
                memmove(g_contact_rx.ptr, g_contact_rx.ptr + ContactResultMsg.sizeof,
                        g_contact_rx_len - ContactResultMsg.sizeof);
            g_contact_rx_len -= ContactResultMsg.sizeof;
        } else {
            return -1;
        }
    }
    return 0;
}

private int contact_read_available(int* selected_index, int* need_redraw) {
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
            process_contact_rx(selected_index, need_redraw);
            return -1;
        }
        if (errno == EINTR) continue;
        if (errno == EAGAIN || errno == CB_EWOULDBLOCK) break;
        return -1;
    }
    return process_contact_rx(selected_index, need_redraw);
}

private void contact_disconnect(uint64_t now) {
    if (g_contact_fd >= 0) close(g_contact_fd);
    g_contact_fd = -1;
    g_contact_rx_len = 0;
    g_contact_retry_at = now + 500;
}

private void contact_try_connect(uint64_t now) {
    if (g_contact_fd >= 0) return;
    if (now < g_contact_retry_at) return;
    g_contact_retry_at = now + 500;

    int fd = contact_client_connect();
    if (fd < 0) return;
    if (contact_client_send_list(fd) < 0) {
        close(fd);
        return;
    }
    g_contact_fd = fd;
    g_contact_rx_len = 0;
    fprintf(stderr, "[Client2] Подключён к сервису контактов\n");
}

private float contact_listview_height(KioskClient* cli) {
    float sh = cast(float)cli.font.screen_h;
    float btn_y = sh - ADD_BTN_H - ADD_BTN_MARGIN;
    float lv_h  = btn_y - ADD_BTN_MARGIN - LV_Y;
    if (lv_h < LV_ROW_H + 2.0f * LV_BORDER) lv_h = LV_ROW_H + 2.0f * LV_BORDER;
    return lv_h;
}

private void render_scene(KioskClient* cli, int selected_index) {
    cli.scene.bg_color = 0x12161EFFu;
    scene_begin(cli.scene);

    float sw = cast(float)cli.font.screen_w;
    float sh = cast(float)cli.font.screen_h;
    float btn_y = sh - ADD_BTN_H - ADD_BTN_MARGIN;
    float lv_h  = contact_listview_height(cli);

    /* Номер телефона выбранного контакта над списком */
    const(char)* header = cast(const(char)*)"Номер телефона";
    if (selected_index >= 0 && selected_index < g_contact_count &&
        g_contacts[selected_index].phone[0] != '\0') {
        header = g_contacts[selected_index].phone.ptr;
    }
    float header_scale = (2.0f / 1.5f) * 1.25f;
    float header_w = client_measure_text(cli, header, header_scale);
    float header_h = cli.font.line_height * header_scale;
    scene_add_text(cli, WIDGET_ID_NONE, header,
                   (sw - header_w) * 0.5f,
                   (HEADER_H - header_h) * 0.5f,
                   header_scale, 0xFFFFFFFFu);

    scene_add_listview(cli, WIDGET_ID_CONTACTS,
                       0.0f, LV_Y, sw, lv_h,
                       0xF97316FFu,   /* обводка выделенной строки (оранжевая) */
                       0x1A222EFFu,   /* фон контейнера */
                       0xFFFFFFFFu,   /* текст выделенной строки */
                       0xF97316FFu,   /* фон выделенной строки (оранжевый) */
                       selected_index,
                       g_contact_ptrs.ptr, g_contact_count);

    /* Кнопка «Добавить»: яркость стекла в 2 раза слабее стандарта */
    scene_add_button_glass(cli, WIDGET_ID_ADD_BTN,
                     0.0f, btn_y,
                     sw, ADD_BTN_H,
                     0xECFDF5FFu,   /* цвет текста */
                     0x1A2330FFu,   /* фон = светлая строка зебры ListView */
                     cast(const(char)*)"Добавить",
                     0.5f);
}

extern(C) int main(int argc, char** argv) {
    cast(void)argc;
    cast(void)argv;

    /* Чтобы завершённые процессы app_client3 не оставались зомби */
    signal(SIGCHLD, SIG_IGN);

    KioskClient cli;
    memset(&cli, 0, cli.sizeof);
    cli.sock_fd = socket(CB_AF_UNIX, SOCK_STREAM, 0);
    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, SOCK_PATH.ptr);
    if (cb_connect(cli.sock_fd, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0) {
        perror("connect"); return 1;
    }
    uint32_t cid = 0;
    if (recv_font_info(&cli, &cid) < 0) {
        fprintf(stderr, "[Client2] font info failed\n"); return 1;
    }
    if (client_resize_scene(&cli, 16, 4096) < 0) return 1;

    int selected_index = (g_contact_count > 0) ? 0 : -1;
    int need_redraw = 1;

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
                if (contact_read_available(&selected_index, &need_redraw) < 0)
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

                if (m.type == MOUSE_CLICK && m.widget_id == WIDGET_ID_CONTACTS) {
                    ListviewWidget lv_geom = ListviewWidget.init;
                    lv_geom.y = LV_Y;
                    lv_geom.h = contact_listview_height(&cli);
                    lv_geom.selected_index = selected_index;
                    lv_geom.item_count = g_contact_count;
                    int row = listview_row_at_y(&lv_geom, m.y);
                    if (row >= 0 && row < g_contact_count && row != selected_index) {
                        selected_index = row;
                        need_redraw = 1;
                    }
                } else if (m.type == MOUSE_ACTIVATE &&
                           m.widget_id == WIDGET_ID_CONTACTS) {
                    if (selected_index >= 0 && selected_index < g_contact_count) {
                        launch_call_screen(g_contacts[selected_index].name.ptr,
                                           g_contacts[selected_index].phone.ptr);
                    }
                } else if (m.type == MOUSE_CLICK &&
                           m.widget_id == WIDGET_ID_ADD_BTN) {
                    fprintf(stderr, "[Client2] Button 'Добавить' clicked (%.0f,%.0f)\n",
                            m.x, m.y);
                    launch_add_contact_screen();
                }
            } else if (cmd == MSG_LISTVIEW_CHANGED) {
                if (rx_len < ListviewChangedMsg.sizeof) break;
                ListviewChangedMsg lvm;
                memcpy(cast(void*)&lvm, cast(const(void)*)rx_buf.ptr, lvm.sizeof);
                memmove(rx_buf.ptr, rx_buf.ptr + lvm.sizeof, rx_len - lvm.sizeof);
                rx_len -= lvm.sizeof;

                if (lvm.widget_id == WIDGET_ID_CONTACTS &&
                    lvm.selected_index >= 0 && lvm.selected_index < g_contact_count) {
                    selected_index = lvm.selected_index;
                    need_redraw = 1;
                    fprintf(stderr, "[Client2] Стрелки: Имя='%s', Телефон='%s' (row %d)\n",
                            g_contacts[selected_index].name.ptr,
                            g_contacts[selected_index].phone.ptr,
                            selected_index);
                }
            } else {
                memmove(rx_buf.ptr, rx_buf.ptr + 1, rx_len - 1);
                rx_len--;
            }
        }

        if (need_redraw) {
            render_scene(&cli, selected_index);
            need_redraw = 0;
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
