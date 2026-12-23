/* client.d — полный клиент: панель, карточка, кнопки, ListView, картинка */

module client;

import cimports;

/* ---------- id виджетов (стабильные, между кадрами не меняются) ---------- */
enum int WIDGET_ID_BTN_PAY  = 0;
enum int WIDGET_ID_BTN_REC  = 1;
enum int WIDGET_ID_BTN_CAN  = 2;
enum int WIDGET_ID_LISTVIEW = 100;

private uint8_t* image_pixels(ClientImageBuffer* ib) {
    return cast(uint8_t*)ib + ClientImageBuffer.sizeof;
}

private int client_load_png(KioskClient* cli, const(char)* png_path) {
    FILE* fp = fopen(png_path, "rb");
    if (!fp) { perror(png_path); return -1; }
    png_structp png = png_create_read_struct(PNG_LIBPNG_VER_STRING.ptr,
                                              null, null, null);
    png_infop info = png_create_info_struct(png);
    if (!png || !info || setjmp(png_jmpbuf(png))) {
        fprintf(stderr, "PNG: %s\n", png_path); fclose(fp); return -1;
    }
    png_init_io(png, fp); png_read_info(png, info);
    int width  = png_get_image_width(png, info);
    int height = png_get_image_height(png, info);
    png_byte ct = png_get_color_type(png, info);
    png_byte bd = png_get_bit_depth(png, info);
    if (bd == 16) png_set_strip_16(png);
    if (ct == PNG_COLOR_TYPE_PALETTE) png_set_palette_to_rgb(png);
    if (ct == PNG_COLOR_TYPE_GRAY && bd < 8) png_set_expand_gray_1_2_4_to_8(png);
    if (png_get_valid(png, info, PNG_INFO_tRNS)) png_set_tRNS_to_alpha(png);
    if (ct == PNG_COLOR_TYPE_RGB || ct == PNG_COLOR_TYPE_GRAY ||
        ct == PNG_COLOR_TYPE_PALETTE)
        png_set_filler(png, 0xFF, PNG_FILLER_AFTER);
    if (ct == PNG_COLOR_TYPE_GRAY || ct == PNG_COLOR_TYPE_GRAY_ALPHA)
        png_set_gray_to_rgb(png);
    png_read_update_info(png, info);

    size_t shm_size = calc_image_buffer_size(cast(uint32_t)width,
                                             cast(uint32_t)height);
    int img_fd = memfd_create("client_image_buffer", MFD_CLOEXEC);
    if (img_fd < 0 || ftruncate(img_fd, cast(off_t)shm_size) < 0) {
        perror("memfd image"); fclose(fp); return -1;
    }
    ClientImageBuffer* ib = cast(ClientImageBuffer*)mmap(null, shm_size,
                                  PROT_READ|PROT_WRITE, MAP_SHARED, img_fd, 0);
    if (cast(void*)ib == MAP_FAILED) {
        perror("mmap image"); close(img_fd); fclose(fp); return -1;
    }
    ib.img_width  = cast(uint32_t)width;
    ib.img_height = cast(uint32_t)height;

    png_bytep* rows = cast(png_bytep*)malloc((png_bytep).sizeof * height);
    for (int y = 0; y < height; y++)
        rows[y] = cast(png_bytep)(image_pixels(ib) + cast(size_t)y * width * 4);
    png_read_image(png, rows);
    free(rows); fclose(fp);
    png_destroy_read_struct(&png, &info, null);

    if (cli.img_buf) {
        munmap(cast(void*)cli.img_buf, cli.img_shm_size);
        close(cli.img_shm_fd);
    }
    cli.img_shm_fd   = img_fd;
    cli.img_shm_size = shm_size;
    cli.img_buf      = ib;

    if (send_fd_cmd(cli.sock_fd, MSG_ATTACH_IMAGE, img_fd) < 0) {
        perror("send MSG_ATTACH_IMAGE"); return -1;
    }
    cli.img_loaded = 1;
    return 0;
}

/* ======================= ДЕМО ======================= */
static const(char)*[13] demo_items = [
    cast(const(char)*)"Первый пункт меню",
    cast(const(char)*)"Второй пункт",
    cast(const(char)*)"Третий (выбран)",
    cast(const(char)*)"Четвёртый пункт",
    cast(const(char)*)"Пятый пункт",
    cast(const(char)*)"Шестой пункт",
    cast(const(char)*)"Седьмой пункт",
    cast(const(char)*)"Восьмой пункт",
    cast(const(char)*)"Девятый пункт",
    cast(const(char)*)"Десятый пункт",
    cast(const(char)*)"Одиннадцатый пункт",
    cast(const(char)*)"Двенадцатый пункт",
    cast(const(char)*)"Очень длинная строка, которая не влезает по ширине и будет обрезана",
];
enum int DEMO_ITEM_COUNT = cast(int)demo_items.length;

enum float LV_X = 620.0f;
enum float LV_Y = 110.0f;
enum float LV_W = 620.0f;
enum float LV_H = 300.0f;

enum float BTN_PAY_X = 85.0f;
enum float BTN_PAY_Y = 230.0f;
enum float BTN_PAY_W = 220.0f;
enum float BTN_PAY_H = 56.0f;
enum float BTN_REC_X = 335.0f;
enum float BTN_REC_Y = 230.0f;
enum float BTN_REC_W = 220.0f;
enum float BTN_REC_H = 56.0f;
enum float BTN_CAN_X = 85.0f;
enum float BTN_CAN_Y = 310.0f;
enum float BTN_CAN_W = 470.0f;
enum float BTN_CAN_H = 56.0f;

private void render_scene(KioskClient* cli, int selected_index) {
    time_t now = time(null);
    tm* t = localtime(&now);
    char[64] clock_str;
    snprintf(clock_str.ptr, clock_str.length, "%02d:%02d:%02d",
             t.tm_hour, t.tm_min, t.tm_sec);

    cli.scene.bg_color = 0x12161EFFu;
    scene_begin(cli.scene);

    /* Верхняя панель — не интерактивна */
    scene_add_rect(cli, WIDGET_ID_NONE,
                   0.0f, 0.0f, cast(float)cli.font.screen_w, 70.0f,
                   0x1E2634FFu, 0x3B82F6FFu, 2.0f, 0.0f, 6.0f, 0.0f, 3.0f, 0.35f);
    scene_add_text(cli, WIDGET_ID_NONE,
                   cast(const(char)*)"ТЕРМИНАЛ САМООБСЛУЖИВАНИЯ",
                   30.0f, 20.0f, 1.0f, 0xFFFFFFFFu);
    scene_add_text(cli, WIDGET_ID_NONE, clock_str.ptr,
                   cast(float)cli.font.screen_w - 150.0f, 20.0f,
                   1.0f, 0x00FF88FFu);

    /* Карточка */
    scene_add_rect(cli, WIDGET_ID_NONE,
                   60.0f, 110.0f, 540.0f, 300.0f,
                   0x1C222DFFu, 0x475569FFu, 2.0f, 12.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_add_text(cli, WIDGET_ID_NONE,
                   cast(const(char)*)"Прямоугольники + виджеты на стороне сервера (ES 3.0)",
                   85.0f, 135.0f, 0.85f, 0xE2E8F0FFu);
    scene_add_text(cli, WIDGET_ID_NONE,
                   cast(const(char)*)"Button и ListView раскладываются в rects + glyphs",
                   85.0f, 170.0f, 0.80f, 0x94A3B8FFu);

    /* Картинка */
    if (cli.img_loaded) {
        scene_add_image(cli, WIDGET_ID_NONE,
                        cli.img_x, cli.img_y, cli.img_w, cli.img_h);
    }

    /* Кнопки — со своими id */
    scene_add_button(cli, WIDGET_ID_BTN_PAY,
                     BTN_PAY_X, BTN_PAY_Y, BTN_PAY_W, BTN_PAY_H,
                     0xECFDF5FFu, 0x059669FFu, cast(const(char)*)"Оплатить");
    scene_add_button(cli, WIDGET_ID_BTN_REC,
                     BTN_REC_X, BTN_REC_Y, BTN_REC_W, BTN_REC_H,
                     0xFFFFFFFFu, 0x2563EBFFu, cast(const(char)*)"Печать чека");
    scene_add_button(cli, WIDGET_ID_BTN_CAN,
                     BTN_CAN_X, BTN_CAN_Y, BTN_CAN_W, BTN_CAN_H,
                     0xFB7185FFu, 0x331820FFu, cast(const(char)*)"Отмена операции");

    /* ListView */
    scene_add_listview(cli, WIDGET_ID_LISTVIEW,
                       LV_X, LV_Y, LV_W, LV_H,
                       0xF97316FFu, 0x1A222EFFu, 0xFFFFFFFFu, 0xF97316FFu,
                       selected_index, demo_items.ptr, DEMO_ITEM_COUNT);
}

extern(C) int main(int argc, char** argv) {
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
        fprintf(stderr, "font info\n"); return 1;
    }
    if (client_resize_scene(&cli, 64, 4096) < 0) return 1;

    if (argc > 1) {
        if (client_load_png(&cli, argv[1]) < 0) {
            fprintf(stderr, "Не удалось загрузить картинку '%s'\n", argv[1]);
        } else {
            cli.img_x = 620.0f;
            cli.img_y = 420.0f;
            cli.img_w = 300.0f;
            cli.img_h = 300.0f;
            fprintf(stderr, "[Client] Картинка '%s' загружена -> WIDGET_IMAGE\n",
                    argv[1]);
        }
    }

    int selected_index = 2;
    int need_redraw = 1;
    time_t last_clock = 0;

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

                if (m.type != MOUSE_CLICK) continue;

                /* Диспатч по widget_id — от сервера пришёл id виджета под курсором.
                 * Локальный hit_rect для кнопок больше не нужен. */
                switch (m.widget_id) {
                    case WIDGET_ID_BTN_PAY:
                        fprintf(stderr, "[Client] Button 'Оплатить' clicked (%.0f,%.0f)\n",
                                m.x, m.y);
                        break;
                    case WIDGET_ID_BTN_REC:
                        fprintf(stderr, "[Client] Button 'Печать чека' clicked (%.0f,%.0f)\n",
                                m.x, m.y);
                        break;
                    case WIDGET_ID_BTN_CAN:
                        fprintf(stderr, "[Client] Button 'Отмена операции' clicked (%.0f,%.0f)\n",
                                m.x, m.y);
                        break;
                    case WIDGET_ID_LISTVIEW: {
                        ListviewWidget lv_geom = ListviewWidget.init;
                        lv_geom.y = LV_Y;
                        lv_geom.h = LV_H;
                        lv_geom.selected_index = selected_index;
                        lv_geom.item_count = DEMO_ITEM_COUNT;
                        int row = listview_row_at_y(&lv_geom, m.y);
                        if (row >= 0 && row < DEMO_ITEM_COUNT && row != selected_index) {
                            selected_index = row;
                            fprintf(stderr, "[Client] listview row %d '%s'\n",
                                    row, demo_items[row]);
                            need_redraw = 1;
                        }
                        break;
                    }
                    default:
                        break;
                }
            } else if (cmd == MSG_LISTVIEW_CHANGED) {
                if (rx_len < ListviewChangedMsg.sizeof) break;
                ListviewChangedMsg lvm;
                memcpy(cast(void*)&lvm, cast(const(void)*)rx_buf.ptr, lvm.sizeof);
                memmove(rx_buf.ptr, rx_buf.ptr + lvm.sizeof, rx_len - lvm.sizeof);
                rx_len -= lvm.sizeof;

                if (lvm.widget_id == WIDGET_ID_LISTVIEW &&
                    lvm.selected_index >= 0 && lvm.selected_index < DEMO_ITEM_COUNT) {
                    selected_index = lvm.selected_index;
                    need_redraw = 1;
                }
            } else {
                memmove(rx_buf.ptr, rx_buf.ptr + 1, rx_len - 1);
                rx_len--;
            }
        }

        time_t now = time(null);
        if (now != last_clock) { last_clock = now; need_redraw = 1; }

        if (need_redraw) {
            render_scene(&cli, selected_index);
            need_redraw = 0;
            uint8_t cmd = MSG_COMMIT;
            if (send(cli.sock_fd, cast(const(void)*)&cmd, 1, MSG_NOSIGNAL) <= 0) break;
        }
    }

    if (cli.img_buf) { munmap(cast(void*)cli.img_buf, cli.img_shm_size); close(cli.img_shm_fd); }
    munmap(cast(void*)cli.scene, cli.scene_shm_size);
    close(cli.scene_shm_fd);
    munmap(cast(void*)cli.font, ServerFontInfo.sizeof);
    close(cli.sock_fd);
    return 0;
}
