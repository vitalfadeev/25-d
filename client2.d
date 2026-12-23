/* client2.d — клиент: ListView со списком контактов из contacts.csv через libcsv
 *
 * При клике по строке контакта:
 *   - выделяет строку
 *   - запускает ./app_client3 с выбранным именем и телефоном (через fork + execl)
 *
 * Зависимости (Debian 13):
 *   sudo apt install libcsv-dev
 *
 * Сборка:
 *   ldc2 -betterC -Os ... client2.d cimports.c -o app_client2 -lcsv -lrt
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

struct Contact {
    char[64] name;
    char[32] phone;
    char[104] display;
}

struct CsvParseCtx {
    Contact* list;
    int      count;
    int      max_count;
    int      col;
    int      row_num;
    char[64] cur_name;
    char[32] cur_phone;
}

static Contact[MAX_CONTACTS] g_contacts;
static const(char)*[MAX_CONTACTS] g_contact_ptrs;
static int g_contact_count = 0;

/* Запуск экрана вызова (client3) с передачей имени и телефона */
private void launch_call_screen(const(char)* name, const(char)* phone) {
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
private void launch_add_contact_screen(const(char)* csv_path) {
    pid_t pid = fork();
    if (pid < 0) {
        perror("[Client2] fork");
        return;
    }
    if (pid == 0) {
        execl(CLIENT4_BIN_PATH.ptr, "app_client4", csv_path, cast(const(char)*)null);
        perror("[Client2] execl app_client4");
        _exit(127);
    }
    fprintf(stderr, "[Client2] Запущен %s (PID %d)\n",
            CLIENT4_BIN_PATH.ptr, cast(int)pid);
}

/* Коллбэк libcsv: вызывается при завершении чтения одного поля */
private extern(C) void on_field(void* s, size_t len, void* data) {
    CsvParseCtx* ctx = cast(CsvParseCtx*)data;
    const(char)* str = cast(const(char)*)s;

    if (ctx.col == 0) {
        size_t n = len < ctx.cur_name.length - 1 ? len : ctx.cur_name.length - 1;
        memcpy(ctx.cur_name.ptr, str, n);
        ctx.cur_name[n] = '\0';
    } else if (ctx.col == 1) {
        size_t n = len < ctx.cur_phone.length - 1 ? len : ctx.cur_phone.length - 1;
        memcpy(ctx.cur_phone.ptr, str, n);
        ctx.cur_phone[n] = '\0';
    }
    ctx.col++;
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

/* Коллбэк libcsv: вызывается при завершении строки */
private extern(C) void on_row(int c, void* data) {
    CsvParseCtx* ctx = cast(CsvParseCtx*)data;
    ctx.row_num++;

    if (ctx.col > 0 && ctx.count < ctx.max_count) {
        int is_header = (ctx.row_num == 1) &&
                        (strcasecmp(ctx.cur_name.ptr, "имя") == 0 ||
                         strcasecmp(ctx.cur_name.ptr, "name") == 0);

        if (!is_header && ctx.cur_name[0] != '\0') {
            Contact* item = &ctx.list[ctx.count];
            snprintf(item.name.ptr, item.name.length, "%s", ctx.cur_name.ptr);
            format_phone(ctx.cur_phone.ptr, item.phone.ptr, item.phone.length);

            if (item.phone[0] != '\0') {
                char[16] tail;
                format_phone_tail(item.phone.ptr, tail.ptr, tail.length);
                snprintf(item.display.ptr, item.display.length, "%s\t%s",
                         item.name.ptr, tail.ptr);
            } else {
                snprintf(item.display.ptr, item.display.length, "%s", item.name.ptr);
            }
            ctx.count++;
        }
    }

    ctx.col = 0;
    ctx.cur_name[0] = '\0';
    ctx.cur_phone[0] = '\0';
}

private int load_contacts_libcsv(const(char)* path) {
    FILE* fp = fopen(path, "rb");
    if (!fp) {
        perror(path);
        return -1;
    }

    csv_parser p;
    if (csv_init(&p, CSV_APPEND_NULL) != 0) {
        fprintf(stderr, "[Client2] csv_init failed\n");
        fclose(fp);
        return -1;
    }

    char[256] probe;
    if (fgets(probe.ptr, probe.length, fp)) {
        if (strchr(probe.ptr, ';') && !strchr(probe.ptr, ',')) {
            csv_set_delim(&p, ';');
        }
        rewind(fp);
    }

    CsvParseCtx ctx = CsvParseCtx.init;
    ctx.list = g_contacts.ptr;
    ctx.count = 0;
    ctx.max_count = MAX_CONTACTS;
    ctx.col = 0;
    ctx.row_num = 0;

    char[1024] buf;
    size_t bytes_read;
    while ((bytes_read = fread(buf.ptr, 1, buf.length, fp)) > 0) {
        if (csv_parse(&p, buf.ptr, bytes_read, &on_field, &on_row, &ctx) != bytes_read) {
            fprintf(stderr, "[Client2] CSV parse error: %s\n",
                    csv_strerror(csv_error(&p)));
            csv_free(&p);
            fclose(fp);
            return -1;
        }
    }

    csv_fini(&p, &on_field, &on_row, &ctx);
    csv_free(&p);
    fclose(fp);

    g_contact_count = ctx.count;
    for (int i = 0; i < g_contact_count; i++) {
        g_contact_ptrs[i] = cast(const(char)*)g_contacts[i].display.ptr;
    }
    return g_contact_count;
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
    /* Чтобы завершённые процессы app_client3 не оставались зомби */
    signal(SIGCHLD, SIG_IGN);

    const(char)* csv_path = (argc > 1) ? argv[1] : cast(const(char)*)"contacts.csv";

    if (load_contacts_libcsv(csv_path) < 0) {
        return 1;
    }
    fprintf(stderr, "[Client2] Загружено контактов: %d из %s\n", g_contact_count, csv_path);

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

    int running = 1;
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
                    launch_add_contact_screen(csv_path);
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

    munmap(cast(void*)cli.scene, cli.scene_shm_size);
    close(cli.scene_shm_fd);
    munmap(cast(void*)cli.font, ServerFontInfo.sizeof);
    close(cli.sock_fd);
    return 0;
}
