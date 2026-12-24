/* service/gui_server.d — GUI-сервер (OpenGL ES 3.0 + SDL3)
 *
 * Обработка мыши полностью на сервере:
 *   - MOUSE_DOWN: hit-test → запоминаем widget_id + scene_id + кнопку
 *   - MOUSE_UP:   проверяем, что сцена не перестроена и widget_id тот же
 *                 → для обычных виджетов шлём MOUSE_CLICK с widget_id
 *                 → для ListView одиночный клик меняет selected_index
 *                   и шлёт MSG_LISTVIEW_CHANGED, двойной клик шлёт
 *                   MSG_LIST_ITEM_ACTIVATED
 *
 * Навигация клавиатурой по ListView:
 *   - SDLK_UP / SDLK_DOWN: меняем selected_index в SHM, перерисовываем
 *     и отправляем клиенту MSG_LISTVIEW_CHANGED.
 *   - SDLK_HOME / SDLK_END: выбираем первую / последнюю строку ListView.
 *   - SDLK_RETURN / SDLK_KP_ENTER: отправляем MSG_LIST_ITEM_ACTIVATED для
 *     выбранной строки ListView (или MOUSE_CLICK для первой кнопки).
 */

module gui_server;

import cimports;

enum int MAX_CLIENTS = 16;
enum int LISTEN_SLOT = MAX_CLIENTS;
static int g_win_pt_w = 0, g_win_pt_h = 0;

private uint8_t* image_pixels(ClientImageBuffer* ib) {
    return cast(uint8_t*)ib + ClientImageBuffer.sizeof;
}

/* ======================== PNG + BMFont ======================== */

private GLuint load_png_alpha_texture(const(char)* filename, int* out_w, int* out_h) {
    FILE* fp = fopen(filename, "rb");
    if (!fp) { perror(filename); exit(1); }
    png_structp png = png_create_read_struct(PNG_LIBPNG_VER_STRING.ptr, null, null, null);
    png_infop info = png_create_info_struct(png);
    if (!png || !info || setjmp(png_jmpbuf(png))) {
        fprintf(stderr, "PNG: %s\n", filename); fclose(fp); exit(1);
    }
    png_init_io(png, fp); png_read_info(png, info);
    int width = png_get_image_width(png, info), height = png_get_image_height(png, info);
    png_byte ct = png_get_color_type(png, info), bd = png_get_bit_depth(png, info);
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

    uint8_t* rgba = cast(uint8_t*)malloc(cast(size_t)width * height * 4);
    png_bytep* rows = cast(png_bytep*)malloc((png_bytep).sizeof * height);
    for (int y = 0; y < height; y++)
        rows[y] = cast(png_bytep)(rgba + cast(size_t)y * width * 4);
    png_read_image(png, rows);
    fclose(fp); free(rows);
    png_destroy_read_struct(&png, &info, null);

    uint8_t* alpha = cast(uint8_t*)malloc(cast(size_t)width * height);
    for (size_t i = 0; i < cast(size_t)width * height; i++)
        alpha[i] = rgba[i * 4 + 3];
    free(rgba);

    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    GLuint tex; glGenTextures(1, &tex); glBindTexture(GL_TEXTURE_2D, tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_ALPHA, width, height, 0,
                 GL_ALPHA, GL_UNSIGNED_BYTE, cast(const(void)*)alpha);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    free(alpha);
    if (out_w) *out_w = width;
    if (out_h) *out_h = height;
    return tex;
}

private struct BmfCommon {
    align(1):
    ushort lineHeight, base, scaleW, scaleH, pages;
    ubyte bitField, alphaChnl, redChnl, greenChnl, blueChnl;
}
private struct BmfChar {
    align(1):
    uint id; ushort x, y, width, height;
    short xoffset, yoffset, xadvance;
    ubyte page, chnl;
}
static assert(BmfCommon.sizeof == 15);
static assert(BmfChar.sizeof == 20);

private GLuint load_bmfont(const(char)* fnt_path, ServerFontInfo* fi) {
    FILE* f = fopen(fnt_path, "rb");
    if (!f) { perror(fnt_path); exit(1); }
    uint8_t[4] magic;
    if (fread(magic.ptr, 1, 4, f) != 4 || magic[0]!='B' || magic[1]!='M' ||
        magic[2]!='F' || magic[3]!=3) {
        fprintf(stderr, "Bad BMFont: %s\n", fnt_path); exit(1);
    }
    float scaleW = 512.0f, scaleH = 512.0f;
    char[256] png_name;
    while (!feof(f)) {
        uint8_t bid; uint32_t bsz;
        if (fread(&bid, 1, 1, f) != 1) break;
        if (fread(&bsz, 4, 1, f) != 1) break;
        if (bid == 2) {
            BmfCommon c;
            if (fread(&c, c.sizeof, 1, f) == 1) {
                fi.line_height = cast(float)c.lineHeight;
                scaleW = cast(float)c.scaleW; scaleH = cast(float)c.scaleH;
            }
        } else if (bid == 3) {
            size_t tr = cast(size_t)bsz < png_name.length-1
                      ? cast(size_t)bsz : png_name.length-1;
            if (fread(png_name.ptr, 1, tr, f) == tr) png_name[tr] = 0;
            if (bsz > tr) fseek(f, cast(long)(bsz - tr), SEEK_CUR);
        } else if (bid == 4) {
            uint32_t cnt = bsz / BmfChar.sizeof;
            for (uint32_t i = 0; i < cnt; i++) {
                BmfChar c;
                if (fread(&c, c.sizeof, 1, f) == 1 && c.id < MAX_CODEPOINT) {
                    GlyphMetric* m = &fi.metrics[c.id];
                    m.u0 = cast(float)c.x / scaleW; m.v0 = cast(float)c.y / scaleH;
                    m.u1 = cast(float)(c.x + c.width) / scaleW;
                    m.v1 = cast(float)(c.y + c.height) / scaleH;
                    m.w = cast(float)c.width; m.h = cast(float)c.height;
                    m.xoff = cast(float)c.xoffset; m.yoff = cast(float)c.yoffset;
                    m.xadvance = cast(float)c.xadvance; m.valid = 1;
                }
            }
        } else fseek(f, cast(long)bsz, SEEK_CUR);
    }
    fclose(f);

    char[512] full;
    const(char)* sl = strrchr(fnt_path, '/');
    if (sl) {
        size_t dl = cast(size_t)(sl - fnt_path + 1);
        snprintf(full.ptr, full.length, "%.*s%s", cast(int)dl, fnt_path, png_name.ptr);
    } else snprintf(full.ptr, full.length, "%s", png_name.ptr);
    int tw = 0, th = 0;
    GLuint tex = load_png_alpha_texture(full.ptr, &tw, &th);
    fprintf(stderr, "[GuiServer] BMFont '%s' (%dx%d) GL_ALPHA\n", full.ptr, tw, th);
    return tex;
}

/* ======================== Клиентские слоты ======================== */

enum int   MAX_LV_SCROLL           = 8;
enum float LV_SCROLL_TAU           = 0.055f;  /* с */
enum float LV_SCROLL_MAX_SPEED     = 500.0f;  /* строк/с */
enum float LV_SCROLL_EPS           = 0.015f;  /* порог фиксации */
enum ulong DOUBLE_CLICK_MS         = 400;     /* окно двойного клика, мс */
enum float DOUBLE_CLICK_DIST       = 12.0f;   /* допуск по координатам, px */

private struct ListviewAnimState {
    int     valid;
    int32_t widget_id;
    float   visual_index;
}

struct ClientSlot {
    int active;
    int sock_fd;
    uint32_t id;
    uint32_t generation;

    int scene_shm_fd;
    size_t scene_shm_size;
    Scene* scene;

    int img_shm_fd;
    size_t img_shm_size;
    ClientImageBuffer* img_buf;
    GLuint img_tex;
    uint32_t tex_w, tex_h;
    int img_dirty;

    int32_t  press_widget_id;
    uint32_t press_scene_id;
    uint8_t  press_button;

    int      last_lv_click_valid;
    uint64_t last_lv_click_ms;
    int32_t  last_lv_widget_id;
    int32_t  last_lv_index;
    float    last_lv_x;
    float    last_lv_y;

    ListviewAnimState[MAX_LV_SCROLL] lv_anim;
}

private struct FontHelloPayload {
    align(1):
    uint8_t cmd;
    uint32_t cid;
}
static assert(FontHelloPayload.sizeof == 5);

private int send_font_fd(int sock_fd, int font_fd, uint32_t cid) {
    FontHelloPayload payload;
    payload.cmd = MSG_HELLO;
    payload.cid = cid;
    return cb_send_fd_buf(sock_fd, &payload, payload.sizeof, font_fd);
}

private void send_listview_changed(ClientSlot* slot, int32_t widget_id,
                                   int32_t index) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    ListviewChangedMsg msg = ListviewChangedMsg.init;
    msg.cmd            = MSG_LISTVIEW_CHANGED;
    msg.widget_id      = widget_id;
    msg.selected_index = index;
    send(slot.sock_fd, cast(const(void)*)&msg, msg.sizeof, MSG_NOSIGNAL);
}

private void send_list_item_activated(ClientSlot* slot, int32_t widget_id,
                                      int32_t index) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    ListItemActivatedMsg msg = ListItemActivatedMsg.init;
    msg.cmd       = MSG_LIST_ITEM_ACTIVATED;
    msg.widget_id = widget_id;
    msg.index     = index;
    send(slot.sock_fd, cast(const(void)*)&msg, msg.sizeof, MSG_NOSIGNAL);
}

private void detach_scene(ClientSlot* s) {
    if (s.scene && cast(void*)s.scene != MAP_FAILED)
        munmap(cast(void*)s.scene, s.scene_shm_size);
    if (s.scene_shm_fd >= 0) close(s.scene_shm_fd);
    s.scene = null; s.scene_shm_fd = -1; s.scene_shm_size = 0;
    memset(s.lv_anim.ptr, 0, ListviewAnimState.sizeof * MAX_LV_SCROLL);
}

private void detach_image(ClientSlot* s) {
    if (s.img_buf && cast(void*)s.img_buf != MAP_FAILED)
        munmap(cast(void*)s.img_buf, s.img_shm_size);
    if (s.img_shm_fd >= 0) close(s.img_shm_fd);
    if (s.img_tex) glDeleteTextures(1, &s.img_tex);
    s.img_buf = null; s.img_shm_fd = -1; s.img_tex = 0;
    s.img_shm_size = 0; s.tex_w = s.tex_h = 0; s.img_dirty = 0;
}

/* Навигация по ListView активной сцены:
 * nav=0 — сдвиг на delta, nav=1 — Home (первая), nav=2 — End (последняя). */
private int server_change_listview_selection(Scene* scene, int nav, int delta,
                                             int32_t* out_widget_id,
                                             int32_t* out_selected_index) {
    if (!scene) return 0;

    uint32_t used = scene.widget_count;
    uint32_t cap  = scene.widget_capacity;
    if (used > cap) used = cap;

    uint32_t off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;

        if (w.type == WIDGET_LISTVIEW && total >= ListviewWidget.sizeof) {
            ListviewWidget* lv = cast(ListviewWidget*)w;
            if (lv.item_count <= 0) return 0;

            int32_t next;
            if (nav == 1)      next = 0;
            else if (nav == 2) next = lv.item_count - 1;
            else               next = lv.selected_index + delta;
            if (next < 0) next = 0;
            if (next >= lv.item_count) next = lv.item_count - 1;

            if (next != lv.selected_index) {
                lv.selected_index = next;
                if (out_widget_id)      *out_widget_id = w.widget_id;
                if (out_selected_index) *out_selected_index = next;
                return 1;
            }
            return 0;
        }
        off += total;
    }
    return 0;
}

/* Плавный скролл ListView: visual_index догоняет selected_index.
 * Возвращает 1, если визуальная позиция изменилась (нужен upload/redraw).
 * out_scrolls заполняется текущими визуальными позициями для scene_expand_widgets. */
private int server_update_listview_scroll(ClientSlot* slot, float dt,
                                          ListviewScroll* out_scrolls,
                                          uint32_t max_out,
                                          uint32_t* out_count,
                                          int* out_animating) {
    if (out_count) *out_count = 0;
    if (out_animating) *out_animating = 0;
    if (!slot || !slot.scene) return 0;

    uint32_t used = slot.scene.widget_count;
    uint32_t cap  = slot.scene.widget_capacity;
    if (used > cap) used = cap;

    int changed = 0;
    int any_anim = 0;
    uint32_t out_n = 0;
    uint8_t[MAX_LV_SCROLL] seen;
    memset(seen.ptr, 0, MAX_LV_SCROLL);

    uint32_t off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(slot.scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;

        if (w.type == WIDGET_LISTVIEW && total >= ListviewWidget.sizeof) {
            ListviewWidget* lv = cast(ListviewWidget*)w;

            int si = -1;
            for (int k = 0; k < MAX_LV_SCROLL; k++) {
                if (slot.lv_anim[k].valid &&
                    slot.lv_anim[k].widget_id == w.widget_id) {
                    si = k;
                    break;
                }
            }

            float target = 0.0f;
            if (lv.item_count > 0) {
                int32_t sel = lv.selected_index;
                if (sel < 0) sel = 0;
                if (sel >= lv.item_count) sel = lv.item_count - 1;
                target = cast(float)sel;
            }

            if (si < 0) {
                for (int k = 0; k < MAX_LV_SCROLL; k++) {
                    if (!slot.lv_anim[k].valid) { si = k; break; }
                }
                if (si < 0) si = 0;
                slot.lv_anim[si].valid = 1;
                slot.lv_anim[si].widget_id = w.widget_id;
                slot.lv_anim[si].visual_index = target;
                seen[si] = 1;
                changed = 1;
            } else {
                seen[si] = 1;
                float vis = slot.lv_anim[si].visual_index;

                if (lv.item_count <= 0) {
                    if (vis != 0.0f) { vis = 0.0f; changed = 1; }
                } else {
                    float max_v = cast(float)(lv.item_count - 1);
                    if (vis < 0.0f) { vis = 0.0f; changed = 1; }
                    if (vis > max_v) { vis = max_v; changed = 1; }

                    float diff = target - vis;
                    if (diff != 0.0f) {
                        float ad = diff < 0.0f ? -diff : diff;
                        if (ad <= LV_SCROLL_EPS) {
                            vis = target;
                            changed = 1;
                        } else if (dt > 0.0f) {
                            /* Экспоненциальное сглаживание, независимое от FPS. */
                            float alpha = dt / (LV_SCROLL_TAU + dt);
                            float step = diff * alpha;
                            float max_step = LV_SCROLL_MAX_SPEED * dt;
                            if (step > max_step) step = max_step;
                            else if (step < -max_step) step = -max_step;
                            vis += step;
                            float rem = target - vis;
                            float arem = rem < 0.0f ? -rem : rem;
                            if (arem <= LV_SCROLL_EPS) vis = target;
                            changed = 1;
                        }
                    }
                    if (vis != target) any_anim = 1;
                }
                slot.lv_anim[si].visual_index = vis;
            }

            if (out_scrolls && out_n < max_out) {
                out_scrolls[out_n].widget_id = w.widget_id;
                out_scrolls[out_n].visual_index =
                    slot.lv_anim[si].visual_index;
                out_n++;
            }
        }
        off += total;
    }

    for (int k = 0; k < MAX_LV_SCROLL; k++) {
        if (slot.lv_anim[k].valid && !seen[k])
            slot.lv_anim[k].valid = 0;
    }

    if (out_count) *out_count = out_n;
    if (out_animating) *out_animating = any_anim;
    return changed;
}

/* Активация по Enter: шлёт клиенту MOUSE_CLICK по центру выбранной строки ListView
 * (или по первой кнопке, если ListView в сцене нет — например, в client3) */
private void server_activate_selected_widget(ClientSlot* slot) {
    if (!slot || !slot.scene) return;

    uint32_t used = slot.scene.widget_count;
    uint32_t cap  = slot.scene.widget_capacity;
    if (used > cap) used = cap;

    /* Сначала ищем ListView */
    uint32_t off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(slot.scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;
        if (w.type == WIDGET_LISTVIEW && w.widget_id != WIDGET_ID_NONE &&
            total >= ListviewWidget.sizeof) {
            ListviewWidget* lv = cast(ListviewWidget*)w;
            if (lv.selected_index >= 0 && lv.selected_index < lv.item_count) {
                send_list_item_activated(slot, w.widget_id, lv.selected_index);
                return;
            }
        }
        off += total;
    }

    /* Иначе первая кнопка */
    off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(slot.scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;
        if (w.type == WIDGET_BUTTON && w.widget_id != WIDGET_ID_NONE &&
            total >= ButtonWidget.sizeof) {
            ButtonWidget* b = cast(ButtonWidget*)w;
            MouseEventMsg cm = MouseEventMsg.init;
            cm.cmd       = MSG_MOUSE_EVENT;
            cm.type      = MOUSE_CLICK;
            cm.button    = 1;
            cm.widget_id = w.widget_id;
            cm.x         = b.x + b.w * 0.5f;
            cm.y         = b.y + b.h * 0.5f;
            send(slot.sock_fd, cast(const(void)*)&cm, cm.sizeof, MSG_NOSIGNAL);
            return;
        }
        off += total;
    }
}

/* Одиночный клик по строке ListView: выделяет её и при изменении шлёт
 * MSG_LISTVIEW_CHANGED. Второй клик по тому же месту в пределах окна
 * двойного клика отправляет MSG_LIST_ITEM_ACTIVATED. */
private void handle_listview_click(ClientSlot* slot, ListviewWidget* lv,
                                   float fx, float fy,
                                   int* need_upload, int* redraw) {
    if (!slot || !lv || lv.item_count <= 0) return;

    int32_t row = listview_row_at_y(lv, fy);
    if (row < 0 || row >= lv.item_count) {
        slot.last_lv_click_valid = 0;
        return;
    }

    uint64_t now = SDL_GetTicks();
    int is_double = 0;
    if (slot.last_lv_click_valid &&
        slot.last_lv_widget_id == lv.widget.widget_id) {
        uint64_t dt = now >= slot.last_lv_click_ms
                    ? now - slot.last_lv_click_ms : 0;
        float dx = fx - slot.last_lv_x;
        if (dx < 0.0f) dx = -dx;
        float dy = fy - slot.last_lv_y;
        if (dy < 0.0f) dy = -dy;
        if (dt <= DOUBLE_CLICK_MS && dx <= DOUBLE_CLICK_DIST &&
            dy <= DOUBLE_CLICK_DIST)
            is_double = 1;
    }

    if (is_double) {
        int32_t index = slot.last_lv_index;
        slot.last_lv_click_valid = 0;
        send_list_item_activated(slot, lv.widget.widget_id, index);
        return;
    }

    slot.last_lv_click_valid = 1;
    slot.last_lv_click_ms = now;
    slot.last_lv_widget_id = lv.widget.widget_id;
    slot.last_lv_index = row;
    slot.last_lv_x = fx;
    slot.last_lv_y = fy;

    if (row != lv.selected_index) {
        lv.selected_index = row;
        if (need_upload) *need_upload = 1;
        if (redraw) *redraw = 1;
        send_listview_changed(slot, lv.widget.widget_id, row);
    }
}

/* Есть ли в сцене хотя один Textline (для маршрутизации ввода) */
private int scene_has_textline(Scene* scene) {
    if (!scene) return 0;
    uint32_t used = scene.widget_count;
    uint32_t cap  = scene.widget_capacity;
    if (used > cap) used = cap;

    uint32_t off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;
        if (w.type == WIDGET_TEXTLINE && total >= TextlineWidget.sizeof)
            return 1;
        off += total;
    }
    return 0;
}

private void send_key_event(ClientSlot* slot, uint32_t codepoint, uint32_t key) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    KeyEventMsg km = KeyEventMsg.init;
    km.cmd = MSG_KEY_EVENT;
    km.codepoint = codepoint;
    km.key = key;
    send(slot.sock_fd, cast(const(void)*)&km, km.sizeof, MSG_NOSIGNAL);
}

private uint32_t decode_utf8_cp(ref const(uint8_t)* str) {
    if (*str == 0) return 0;
    utf8proc_int32_t cp = 0;
    utf8proc_ssize_t n = utf8proc_iterate(cast(const(utf8proc_uint8_t)*)str, -1, &cp);
    if (n <= 0) { str = str + 1; return 0xFFFD; }
    str = str + n;
    return cast(uint32_t)cp;
}

/* ======================== Обработка сообщений ======================== */

/* Читает все доступные сообщения клиента. Возвращает 1, если клиент
 * остаётся подключён (тогда fd нужно вернуть в epoll), и 0 после закрытия. */
private int handle_client_message(ClientSlot* slot, ClientSlot* clients,
                                   int* active_slot, int i, int* need_upload,
                                   void* poller) {
    for (;;) {
        uint8_t cmd = 0;
        int nfd = -1;
        ssize_t n = cb_recv_fd_buf(slot.sock_fd, &cmd, 1, &nfd);

        if (n > 0) {
            if (cmd == MSG_ATTACH_SHM) {
                c_stat_t st;
                if (nfd >= 0 && fstat(nfd, &st) == 0 &&
                    cast(size_t)st.st_size >= Scene.sizeof) {
                    detach_scene(slot);
                    void* m = mmap(null, cast(size_t)st.st_size, PROT_READ | PROT_WRITE,
                                   MAP_SHARED, nfd, 0);
                    if (cast(void*)m != MAP_FAILED) {
                        slot.scene_shm_fd = nfd;
                        slot.scene_shm_size = cast(size_t)st.st_size;
                        slot.scene = cast(Scene*)m;
                        if (i == *active_slot) *need_upload = 1;
                    } else close(nfd);
                } else if (nfd >= 0) close(nfd);
            } else if (cmd == MSG_ATTACH_IMAGE) {
                c_stat_t st;
                if (nfd >= 0 && fstat(nfd, &st) == 0 &&
                    cast(size_t)st.st_size >= ClientImageBuffer.sizeof) {
                    void* m = mmap(null, cast(size_t)st.st_size, PROT_READ,
                                   MAP_SHARED, nfd, 0);
                    if (cast(void*)m != MAP_FAILED) {
                        ClientImageBuffer* ib = cast(ClientImageBuffer*)m;
                        size_t need = calc_image_buffer_size(ib.img_width,
                                                              ib.img_height);
                        if (cast(size_t)st.st_size >= need &&
                            ib.img_width > 0 && ib.img_height > 0) {
                            detach_image(slot);
                            slot.img_shm_fd = nfd;
                            slot.img_shm_size = cast(size_t)st.st_size;
                            slot.img_buf = ib;
                            slot.img_dirty = 1;
                        } else { munmap(m, cast(size_t)st.st_size); close(nfd); }
                    } else close(nfd);
                } else if (nfd >= 0) close(nfd);
            } else if (cmd == MSG_FOCUS) {
                if (nfd >= 0) close(nfd);
                *active_slot = i; *need_upload = 1;
            } else if (cmd == MSG_COMMIT) {
                if (nfd >= 0) close(nfd);
                if (i == *active_slot) *need_upload = 1;
            } else if (nfd >= 0) close(nfd);
            continue;
        }

        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && (errno == EAGAIN || errno == CB_EWOULDBLOCK)) return 1;

        fprintf(stderr, "[GuiServer] client #%u disconnected\n", slot.id);
        int old_fd = slot.sock_fd;
        uint32_t gen = slot.generation;
        cb_poller_del(poller, old_fd, i, gen);
        detach_scene(slot);
        detach_image(slot);
        close(old_fd);
        slot.sock_fd = -1;
        slot.active = 0;
        slot.press_widget_id = WIDGET_ID_NONE;
        slot.press_scene_id  = 0;
        slot.press_button    = 0;
        if (*active_slot == i) {
            *active_slot = -1;
            for (int j = 0; j < MAX_CLIENTS; j++)
                if (clients[j].active) { *active_slot = j; *need_upload = 1; break; }
        }
        return 0;
    }
}

/* Принимает все ожидающие подключения и регистрирует клиентские fd
 * в фоновом epoll-потоке. */
private void accept_new_clients(int lsock, int font_fd, ClientSlot* clients,
                                int* active_slot, uint32_t* next_id,
                                int* need_upload, int* redraw, void* poller) {
    for (;;) {
        int cfd = cb_accept4(lsock, SOCK_NONBLOCK);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            if (errno != EAGAIN && errno != CB_EWOULDBLOCK)
                perror("accept4");
            break;
        }

        *redraw = 1;
        int sl = -1;
        for (int i = 0; i < MAX_CLIENTS; i++) {
            if (!clients[i].active) { sl = i; break; }
        }
        if (sl < 0) {
            close(cfd);
            continue;
        }

        uint32_t gen = clients[sl].generation + 1;
        if (gen == 0) gen = 1;
        memset(&clients[sl], 0, ClientSlot.sizeof);
        clients[sl].active = 1;
        clients[sl].sock_fd = cfd;
        clients[sl].id = (*next_id)++;
        clients[sl].generation = gen;
        clients[sl].scene_shm_fd = -1;
        clients[sl].img_shm_fd = -1;
        clients[sl].press_widget_id = WIDGET_ID_NONE;

        if (send_font_fd(cfd, font_fd, clients[sl].id) < 0) {
            perror("send hello");
            close(cfd);
            clients[sl].active = 0;
            clients[sl].sock_fd = -1;
            continue;
        }
        if (cb_poller_add(poller, cfd, sl, gen) < 0) {
            fprintf(stderr, "[GuiServer] poller add failed fd=%d slot=%d\n",
                    cfd, sl);
            close(cfd);
            clients[sl].active = 0;
            clients[sl].sock_fd = -1;
            continue;
        }

        *active_slot = sl;
        fprintf(stderr, "[GuiServer] client #%u connected\n", clients[sl].id);
    }

    cb_poller_rearm(poller, lsock, LISTEN_SLOT, 0);
}

/* ======================== main ======================== */

extern(C) int main(int argc, char** argv) {
    const(char)* fnt_path = (argc > 1) ? argv[1] : cast(const(char)*)"my_font.fnt";

    unlink(SOCK_PATH.ptr);
    int lsock = socket(CB_AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0);
    sockaddr_un addr;
    memset(&addr, 0, cast(socklen_t)addr.sizeof);
    addr.sun_family = CB_AF_UNIX;
    strcpy(addr.sun_path.ptr, SOCK_PATH.ptr);
    if (cb_bind(lsock, cast(sockaddr*)&addr, cast(socklen_t)addr.sizeof) < 0 ||
        listen(lsock, 16) < 0) {
        perror("bind/listen"); return 1;
    }

    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_EVENTS)) {
        fprintf(stderr, "SDL_Init: %s\n", SDL_GetError()); return 1;
    }
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, cb_SDL_GL_CONTEXT_PROFILE_ES());
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 0);
    SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE, 8);

    int win_w = 480, win_h = 854;
    SDL_WindowFlags wflags = cast(SDL_WindowFlags)(cb_SDL_WINDOW_OPENGL() | cb_SDL_WINDOW_RESIZABLE());
    const(char)* vdrv = SDL_GetCurrentVideoDriver();
    if (vdrv && strcmp(vdrv, "kmsdrm") == 0) wflags |= cb_SDL_WINDOW_FULLSCREEN();

    SDL_Window* win = SDL_CreateWindow("ES3 GUI Server (SDL3)",
                                       win_w, win_h, wflags);
    if (!win) { fprintf(stderr, "SDL_CreateWindow: %s\n", SDL_GetError());
                SDL_Quit(); return 1; }

    SDL_GLContext glctx = SDL_GL_CreateContext(win);
    if (!glctx) { fprintf(stderr, "SDL_GL_CreateContext: %s\n", SDL_GetError());
                  SDL_DestroyWindow(win); SDL_Quit(); return 1; }
    SDL_GL_MakeCurrent(win, glctx);
    SDL_StartTextInput(win);
    int vsync_on = SDL_GL_SetSwapInterval(1) ? 1 : 0;
    if (!vsync_on) {
        fprintf(stderr, "[GuiServer] vsync недоступен — fallback SDL_Delay(16)\n");
    }

    SDL_GetWindowSizeInPixels(win, &win_w, &win_h);
    SDL_GetWindowSize(win, &g_win_pt_w, &g_win_pt_h);

    fprintf(stderr, "[GuiServer] driver=%s (%dx%d) | %s | %s\n",
            vdrv ? vdrv : cast(const(char)*)"?", win_w, win_h,
            cast(const(char)*)glGetString(GL_VERSION),
            cast(const(char)*)glGetString(GL_RENDERER));

    /* OpenGL ES 3.0 Core: instancing и VAO — часть ядра, поэтому не ищем
     * расширения. Берём функции ядра напрямую. */
    UiCaps caps = UiCaps.init;
    caps.instancing = 1;
    caps.has_vao    = 1;
    caps.pDrawInstanced = cast(PFN_DrawInstanced)SDL_GL_GetProcAddress("glDrawArraysInstanced");
    caps.pDivisor       = cast(PFN_AttribDivisor)SDL_GL_GetProcAddress("glVertexAttribDivisor");
    caps.pGenVAO    = cast(PFN_GenVertexArrays)SDL_GL_GetProcAddress("glGenVertexArrays");
    caps.pBindVAO   = cast(PFN_BindVertexArray)SDL_GL_GetProcAddress("glBindVertexArray");
    caps.pDeleteVAO = cast(PFN_DeleteVertexArrays)SDL_GL_GetProcAddress("glDeleteVertexArrays");
    fprintf(stderr, "[GuiServer] ES3 core: instancing=%d vaos=%d\n",
            caps.instancing, caps.has_vao);

    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    UiLow ui;
    ui_low_init(&ui, &caps);

    int font_fd = memfd_create("server_font_metrics",
                               MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (font_fd < 0 || ftruncate(font_fd, cast(off_t)ServerFontInfo.sizeof) < 0) {
        perror("memfd font"); return 1;
    }
    ServerFontInfo* font_info = cast(ServerFontInfo*)mmap(null, ServerFontInfo.sizeof,
                                     PROT_READ | PROT_WRITE,
                                     MAP_SHARED, font_fd, 0);
    memset(font_info, 0, ServerFontInfo.sizeof);
    font_info.screen_w = cast(uint32_t)win_w;
    font_info.screen_h = cast(uint32_t)win_h;
    GLuint font_atlas = load_bmfont(fnt_path, font_info);
    /* использовать атлас, загруженный load_bmfont, в ui_low */
    if (ui.tex_atlas) glDeleteTextures(1, &ui.tex_atlas);
    ui.tex_atlas = font_atlas;

    uint32_t gui_event_type = SDL_RegisterEvents(1);
    if (gui_event_type == 0) {
        fprintf(stderr, "[GuiServer] SDL_RegisterEvents failed: %s\n",
                SDL_GetError());
        return 1;
    }

    void* poller = cb_poller_create(gui_event_type, MAX_CLIENTS + 1);
    if (!poller || cb_poller_start(poller) < 0 ||
        cb_poller_add(poller, lsock, LISTEN_SLOT, 0) < 0) {
        fprintf(stderr, "[GuiServer] socket poller init failed\n");
        cb_poller_destroy(poller);
        return 1;
    }

    ClientSlot[MAX_CLIENTS] clients;
    for (int i = 0; i < MAX_CLIENTS; i++) {
        memset(&clients[i], 0, ClientSlot.sizeof);
        clients[i].sock_fd = -1;
        clients[i].scene_shm_fd = -1;
        clients[i].img_shm_fd = -1;
        clients[i].press_widget_id = WIDGET_ID_NONE;
    }
    int active_slot = -1;
    uint32_t next_id = 1;
    int need_upload = 0;

    int running = 1;
    int redraw = 1;
    int lv_animating = 0;
    uint64_t last_ticks = SDL_GetTicks();
    while (running) {
        /* Без анимации ждём событие SDL блокирующе; фоновый epoll-поток
           будит нас через SDL_PushEvent(). Во время анимации просыпаемся
           каждые 16 мс, чтобы обновлять кадр. */
        SDL_Event ev;
        bool have_ev = lv_animating
                     ? SDL_WaitEventTimeout(&ev, 16)
                     : SDL_WaitEvent(&ev);
        if (have_ev) redraw = 1;
        while (have_ev) {
            if (ev.type == gui_event_type) {
                int si = cast(int)cast(size_t)ev.user.data1;
                uint32_t sgen = cast(uint32_t)cast(size_t)ev.user.data2;
                if (si == LISTEN_SLOT) {
                    accept_new_clients(lsock, font_fd, clients.ptr,
                                       &active_slot, &next_id, &need_upload,
                                       &redraw, poller);
                    redraw = 1;
                } else if (si >= 0 && si < MAX_CLIENTS &&
                           clients[si].active &&
                           clients[si].generation == sgen) {
                    redraw = 1;
                    if (handle_client_message(&clients[si], clients.ptr,
                                              &active_slot, si, &need_upload,
                                              poller)) {
                        cb_poller_rearm(poller, clients[si].sock_fd, si, sgen);
                    }
                }
            } else if (ev.type == SDL_EVENT_QUIT) running = 0;
            else if (ev.type == SDL_EVENT_WINDOW_RESIZED ||
                     ev.type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED) {
                SDL_GetWindowSizeInPixels(win, &win_w, &win_h);
                SDL_GetWindowSize(win, &g_win_pt_w, &g_win_pt_h);
                font_info.screen_w = cast(uint32_t)win_w;
                font_info.screen_h = cast(uint32_t)win_h;
            } else if (ev.type == SDL_EVENT_KEY_DOWN) {
                ClientSlot* active = null;
                if (active_slot >= 0 && clients[active_slot].active)
                    active = &clients[active_slot];
                bool has_tl = false;
                if (active) has_tl = (scene_has_textline(active.scene) != 0);

                if (ev.key.key == SDLK_ESCAPE) running = 0;
                else if (ev.key.key == SDLK_BACKSPACE && has_tl) {
                    send_key_event(active, 0, KEY_BACKSPACE);
                } else if (ev.key.key == SDLK_TAB && has_tl) {
                    send_key_event(active, 0, KEY_TAB);
                } else if (ev.key.key == SDLK_TAB || ev.key.key == SDLK_SPACE) {
                    if (!has_tl) {
                        for (int s = 1; s <= MAX_CLIENTS; s++) {
                            int c = (active_slot + s) % MAX_CLIENTS;
                            if (clients[c].active) { active_slot = c; need_upload = 1; break; }
                        }
                    }
                } else if (ev.key.key == SDLK_UP || ev.key.key == SDLK_DOWN ||
                           ev.key.key == SDLK_HOME || ev.key.key == SDLK_END) {
                    if (active_slot >= 0 && clients[active_slot].active) {
                        ClientSlot* slot = &clients[active_slot];
                        int nav = 0;
                        int delta = 0;
                        if (ev.key.key == SDLK_UP) delta = -1;
                        else if (ev.key.key == SDLK_DOWN) delta = 1;
                        else if (ev.key.key == SDLK_HOME) nav = 1;
                        else nav = 2;
                        int32_t wid = WIDGET_ID_NONE;
                        int32_t new_idx = -1;

                        if (server_change_listview_selection(slot.scene, nav, delta,
                                                             &wid, &new_idx)) {
                            need_upload = 1;

                            if (wid != WIDGET_ID_NONE)
                                send_listview_changed(slot, wid, new_idx);
                        }
                    }
                } else if (ev.key.key == SDLK_RETURN || ev.key.key == SDLK_KP_ENTER) {
                    if (active_slot >= 0 && clients[active_slot].active) {
                        server_activate_selected_widget(&clients[active_slot]);
                    }
                }
            } else if (ev.type == SDL_EVENT_TEXT_INPUT) {
                if (active_slot >= 0 && clients[active_slot].active) {
                    ClientSlot* slot = &clients[active_slot];
                    if (scene_has_textline(slot.scene) && ev.text.text) {
                        const(uint8_t)* p = cast(const(uint8_t)*)ev.text.text;
                        while (*p) {
                            uint32_t cp = decode_utf8_cp(p);
                            if (cp >= 0x20 && cp != 0x7F && cp != 0xFFFD)
                                send_key_event(slot, cp, KEY_NONE);
                        }
                    }
                }
            } else if (ev.type == SDL_EVENT_MOUSE_BUTTON_DOWN ||
                       ev.type == SDL_EVENT_MOUSE_BUTTON_UP) {
                if (active_slot >= 0 && clients[active_slot].active) {
                    ClientSlot* slot = &clients[active_slot];
                    float mx = ev.button.x;
                    float my = ev.button.y;
                    float sx = g_win_pt_w > 0
                             ? cast(float)win_w / cast(float)g_win_pt_w : 1.0f;
                    float sy = g_win_pt_h > 0
                             ? cast(float)win_h / cast(float)g_win_pt_h : 1.0f;
                    float fx = mx * sx, fy = my * sy;

                    if (ev.type == SDL_EVENT_MOUSE_BUTTON_DOWN) {
                        int wi_off = scene_hit_test(slot.scene, fx, fy);
                        if (wi_off >= 0)
                            slot.press_widget_id = scene_widget_at(slot.scene, cast(uint32_t)wi_off).widget_id;
                        else
                            slot.press_widget_id = WIDGET_ID_NONE;
                        slot.press_scene_id = slot.scene ? slot.scene.scene_id : 0;
                        slot.press_button   = ev.button.button;
                    } else { /* MOUSE_BUTTON_UP */
                        uint32_t cur_sid = slot.scene ? slot.scene.scene_id : 0;
                        int handled_listview = 0;
                        if (slot.press_widget_id != WIDGET_ID_NONE &&
                            cur_sid == slot.press_scene_id) {
                            int wi_off = scene_hit_test(slot.scene, fx, fy);
                            if (wi_off >= 0) {
                                Widget* hit = scene_widget_at(slot.scene, cast(uint32_t)wi_off);
                                int32_t cur_wid = hit.widget_id;
                                if (cur_wid == slot.press_widget_id &&
                                    ev.button.button == slot.press_button) {
                                    if (hit.type == WIDGET_LISTVIEW &&
                                        hit.size >= ListviewWidget.sizeof) {
                                        handle_listview_click(slot,
                                            cast(ListviewWidget*)hit,
                                            fx, fy, &need_upload, &redraw);
                                        handled_listview = 1;
                                    } else {
                                        MouseEventMsg cm = MouseEventMsg.init;
                                        cm.cmd       = MSG_MOUSE_EVENT;
                                        cm.type      = MOUSE_CLICK;
                                        cm.button    = ev.button.button;
                                        cm.widget_id = cur_wid;
                                        cm.x         = fx;
                                        cm.y         = fy;
                                        send(slot.sock_fd, cast(const(void)*)&cm, cm.sizeof, MSG_NOSIGNAL);
                                    }
                                }
                            }
                        }
                        if (!handled_listview)
                            slot.last_lv_click_valid = 0;
                        slot.press_widget_id = WIDGET_ID_NONE;
                        slot.press_scene_id  = 0;
                        slot.press_button    = 0;
                    }
                }
            }
            have_ev = SDL_PollEvent(&ev);
        }

        /* Плавный скролл ListView: обновляем visual_index каждый кадр. */
        uint64_t now_ticks = SDL_GetTicks();
        float dt = last_ticks < now_ticks
                 ? cast(float)(now_ticks - last_ticks) / 1000.0f : 0.0f;
        last_ticks = now_ticks;
        if (dt > 0.05f) dt = 0.05f;

        ListviewScroll[MAX_LV_SCROLL] scrolls;
        uint32_t scroll_count = 0;
        int any_anim = 0;
        if (active_slot >= 0 && clients[active_slot].active) {
            if (server_update_listview_scroll(&clients[active_slot], dt,
                                              scrolls.ptr, MAX_LV_SCROLL,
                                              &scroll_count, &any_anim)) {
                need_upload = 1;
                redraw = 1;
            }
        }
        lv_animating = any_anim;

        if (redraw) {
        glViewport(0, 0, win_w, win_h);
        if (active_slot >= 0 && clients[active_slot].active) {
            ClientSlot* slot = &clients[active_slot];
            uint32_t bg = slot.scene ? slot.scene.bg_color : 0x181C24FFu;
            glClearColor(cast(float)((bg>>24)&0xFF)/255.0f,
                         cast(float)((bg>>16)&0xFF)/255.0f,
                         cast(float)((bg>>8)&0xFF)/255.0f, 1.0f);
            glClear(GL_COLOR_BUFFER_BIT);

            if (slot.img_buf && slot.img_dirty) {
                if (!slot.img_tex) glGenTextures(1, &slot.img_tex);
                glBindTexture(GL_TEXTURE_2D, slot.img_tex);
                glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
                if (slot.tex_w != slot.img_buf.img_width ||
                    slot.tex_h != slot.img_buf.img_height) {
                    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA,
                                 cast(GLsizei)slot.img_buf.img_width,
                                 cast(GLsizei)slot.img_buf.img_height, 0,
                                 GL_RGBA, GL_UNSIGNED_BYTE,
                                 cast(const(void)*)image_pixels(slot.img_buf));
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
                    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
                    slot.tex_w = slot.img_buf.img_width;
                    slot.tex_h = slot.img_buf.img_height;
                } else {
                    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0,
                                    cast(GLsizei)slot.img_buf.img_width,
                                    cast(GLsizei)slot.img_buf.img_height,
                                    GL_RGBA, GL_UNSIGNED_BYTE,
                                    cast(const(void)*)image_pixels(slot.img_buf));
                }
                slot.img_dirty = 0;
            }

            Scene* scene = slot.scene;
            if (need_upload) {
                ui_scratch_reset(&ui);
                if (scene) {
                    size_t need_min = calc_scene_size(scene.widget_capacity,
                                                       scene.string_capacity);
                    if (slot.scene_shm_size >= need_min) {
                        scene_expand_widgets(&ui, font_info, scene,
                                             scrolls.ptr, scroll_count);
                    }
                }
                ui_low_upload(&ui);
                need_upload = 0;
            }

            ui.screen_w = cast(uint)win_w;
            ui.screen_h = cast(uint)win_h;
            ui_low_draw(&ui, cast(uint)win_w, cast(uint)win_h, slot.img_tex);
        } else {
            glClearColor(0.08f, 0.09f, 0.11f, 1.0f);
            glClear(GL_COLOR_BUFFER_BIT);
        }

        SDL_GL_SwapWindow(win);
        if (!vsync_on) SDL_Delay(16);
        redraw = 0;
        }
    }

    /* Останавливаем фоновый поток до закрытия сокетов и SDL_Quit:
       после этого никто не вызовет SDL_PushEvent(). */
    cb_poller_destroy(poller);

    for (int i = 0; i < MAX_CLIENTS; i++) {
        if (clients[i].active) {
            detach_scene(&clients[i]);
            detach_image(&clients[i]);
            close(clients[i].sock_fd);
        }
    }
    ui_low_free(&ui);
    munmap(cast(void*)font_info, ServerFontInfo.sizeof);
    close(font_fd);
    close(lsock);

    SDL_GL_DestroyContext(glctx);
    SDL_DestroyWindow(win);
    SDL_Quit();
    unlink(SOCK_PATH.ptr);
    return 0;
}
