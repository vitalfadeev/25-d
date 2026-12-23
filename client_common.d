/* client_common.d — общие функции обоих клиентов (client.d, client2.d) */

module client_common;

import cimports;

extern(C) int send_fd_cmd(int sock_fd, uint8_t cmd, int fd) {
    return cb_send_fd_buf(sock_fd, &cmd, 1, fd);
}

extern(C) int client_resize_scene(KioskClient* cli,
                                  uint32_t widget_cap, uint32_t str_cap) {
    /* widget_cap — количество виджетов (слотов). Переводим в байты арены. */
    uint32_t widget_bytes = widget_cap * cast(uint32_t)SCENE_WIDGET_MAX_SIZE;
    size_t sz = calc_scene_size(widget_bytes, str_cap);
    int nfd = memfd_create("client_scene_buffer", MFD_CLOEXEC);
    if (nfd < 0 || ftruncate(nfd, cast(off_t)sz) < 0) { perror("memfd"); return -1; }
    Scene* ns = cast(Scene*)mmap(null, sz, PROT_READ|PROT_WRITE, MAP_SHARED, nfd, 0);
    if (cast(void*)ns == MAP_FAILED) { perror("mmap"); close(nfd); return -1; }

    ns.widget_capacity = widget_bytes; /* bytes */
    ns.widget_count    = 0;          /* bytes used */
    ns.string_capacity = str_cap;
    ns.string_used     = 0;
    ns.scene_id        = 0;
    ns.bg_color        = 0x12161EFFu;

    if (cli.scene) {
        ns.bg_color = cli.scene.bg_color;
        ns.scene_id = cli.scene.scene_id;

        uint32_t used = cli.scene.widget_count;
        if (used > widget_bytes) used = widget_bytes;
        if (used > 0)
            memcpy(cast(void*)scene_widgets(ns),
                   cast(const(void)*)scene_widgets(cli.scene), used);
        ns.widget_count = used;

        uint32_t su = cli.scene.string_used;
        if (su > str_cap) su = str_cap;
        if (su > 0)
            memcpy(cast(void*)scene_strings(ns),
                   cast(const(void)*)scene_strings(cli.scene), su);
        ns.string_used = su;

        munmap(cli.scene, cli.scene_shm_size);
        close(cli.scene_shm_fd);
    }
    cli.scene_shm_fd   = nfd;
    cli.scene_shm_size = sz;
    cli.scene          = ns;
    return send_fd_cmd(cli.sock_fd, MSG_ATTACH_SHM, nfd);
}

extern(C) uint32_t scene_store_string(KioskClient* cli, const(char)* s) {
    size_t len = strlen(s) + 1;
    if (cli.scene.string_used + len > cli.scene.string_capacity) {
        uint32_t nc = cli.scene.string_capacity
                    ? cli.scene.string_capacity * 2 : 4096;
        while (nc < cli.scene.string_used + len) nc *= 2;
        if (client_resize_scene(cli, cli.scene.widget_capacity, nc) < 0)
            return 0xFFFFFFFFu;
    }
    uint32_t off = cli.scene.string_used;
    memcpy(cast(void*)(scene_strings(cli.scene) + off),
           cast(const(void)*)s, len);
    cli.scene.string_used += cast(uint32_t)len;
    return off;
}

extern(C) uint32_t scene_store_strings(KioskClient* cli,
                                       const(char*)* items,
                                       int count, uint32_t* out_len) {
    uint32_t start = cli.scene.string_used;
    for (int i = 0; i < count; i++) {
        size_t len = strlen(items[i]) + 1;
        if (cli.scene.string_used + len > cli.scene.string_capacity) {
            uint32_t nc = cli.scene.string_capacity
                        ? cli.scene.string_capacity * 2 : 4096;
            while (nc < cli.scene.string_used + len) nc *= 2;
            if (client_resize_scene(cli, cli.scene.widget_capacity, nc) < 0)
                return 0xFFFFFFFFu;
        }
        uint32_t off = cli.scene.string_used;
        memcpy(cast(void*)(scene_strings(cli.scene) + off),
               cast(const(void)*)items[i], len);
        cli.scene.string_used += cast(uint32_t)len;
    }
    *out_len = cli.scene.string_used - start;
    return start;
}

extern(C) Widget* scene_add_widget(KioskClient* cli, uint32_t widget_size) {
    if (cli.scene.widget_count + widget_size > cli.scene.widget_capacity) {
        uint32_t nc = cli.scene.widget_capacity
                    ? cli.scene.widget_capacity * 2 : 1024;
        while (nc < cli.scene.widget_count + widget_size) nc *= 2;
        /* resize ожидает "cap" в слотах-виджетах; передадим пересчитанный минимум */
        uint32_t slot_cap = (nc + SCENE_WIDGET_MAX_SIZE - 1) / SCENE_WIDGET_MAX_SIZE;
        if (client_resize_scene(cli, slot_cap, cli.scene.string_capacity) < 0)
            return null;
    }
    Widget* w = scene_widget_at(cli.scene, cli.scene.widget_count);
    memset(w, 0, widget_size);
    w.widget_id = WIDGET_ID_NONE;   /* defensive default */
    w.size = widget_size;
    cli.scene.widget_count += widget_size;  /* bytes used */
    return w;
}

extern(C) void scene_begin(Scene* scene) {
    scene.widget_count = 0;
    scene.string_used  = 0;
    scene.scene_id++;
}

private void set_rgba8(uint8_t* r, uint8_t* g, uint8_t* b, uint8_t* a,
                       uint32_t rgba) {
    *r = (rgba >> 24) & 0xFF;
    *g = (rgba >> 16) & 0xFF;
    *b = (rgba >>  8) & 0xFF;
    *a =  rgba        & 0xFF;
}

extern(C) void scene_add_rect(KioskClient* cli, int32_t widget_id,
                              float x, float y, float w, float h,
                              uint32_t bg, uint32_t fg, float border_w,
                              float corner_radius, float shadow_radius,
                              float shadow_ox, float shadow_oy,
                              float shadow_opacity) {
    RectWidget* rw = cast(RectWidget*)scene_add_widget(cli, RectWidget.sizeof);
    if (!rw) return;
    rw.widget.type = WIDGET_RECT;
    rw.widget.widget_id = widget_id;
    RectInstance* r = &rw.rect;
    r.x = x; r.y = y; r.w = w; r.h = h;
    set_rgba8(&r.bg_r, &r.bg_g, &r.bg_b, &r.bg_a, bg);
    set_rgba8(&r.fg_r, &r.fg_g, &r.fg_b, &r.fg_a, fg);
    r.border_width    = border_w;
    r.corner_radius   = corner_radius;
    r.shadow_radius   = shadow_radius;
    r.shadow_opacity  = shadow_opacity;
    r.shadow_offset_x = shadow_ox;
    r.shadow_offset_y = shadow_oy;
}

extern(C) void scene_add_text(KioskClient* cli, int32_t widget_id, const(char)* str,
                              float x, float y, float scale, uint32_t color) {
    uint32_t off = scene_store_string(cli, str);
    if (off == 0xFFFFFFFFu) return;
    TextWidget* t = cast(TextWidget*)scene_add_widget(cli, TextWidget.sizeof);
    if (!t) return;
    t.widget.type = WIDGET_TEXT;
    t.widget.widget_id = widget_id;
    t.x = x; t.y = y;
    t.scale = scale;
    t.color = color;
    t.text_offset = off;
    t.text_length = cast(uint32_t)(strlen(str) + 1);
}

private void scene_add_button_impl(KioskClient* cli, int32_t widget_id,
                                   float x, float y, float w, float h,
                                   uint32_t fg, uint32_t bg, const(char)* str,
                                   float glass_scale) {
    uint32_t off = scene_store_string(cli, str);
    if (off == 0xFFFFFFFFu) return;
    ButtonWidget* b = cast(ButtonWidget*)scene_add_widget(cli, ButtonWidget.sizeof);
    if (!b) return;
    b.widget.type = WIDGET_BUTTON;
    b.widget.widget_id = widget_id;
    b.x = x; b.y = y; b.w = w; b.h = h;
    b.fg = fg; b.bg = bg;
    b.text_width  = client_measure_text(cli, str, BTN_TEXT_SCALE);
    b.text_offset = off;
    b.text_length = cast(uint32_t)(strlen(str) + 1);
    b.glass_scale = glass_scale;
}

extern(C) void scene_add_button(KioskClient* cli, int32_t widget_id,
                                float x, float y, float w, float h,
                                uint32_t fg, uint32_t bg, const(char)* str) {
    scene_add_button_impl(cli, widget_id, x, y, w, h, fg, bg, str, 1.0f);
}

extern(C) void scene_add_button_glass(KioskClient* cli, int32_t widget_id,
                                      float x, float y, float w, float h,
                                      uint32_t fg, uint32_t bg, const(char)* str,
                                      float glass_scale) {
    scene_add_button_impl(cli, widget_id, x, y, w, h, fg, bg, str, glass_scale);
}

extern(C) void scene_add_listview(KioskClient* cli, int32_t widget_id,
                                  float x, float y, float w, float h,
                                  uint32_t fg, uint32_t bg,
                                  uint32_t selected_fg, uint32_t selected_bg,
                                  int selected_index,
                                  const(char*)* items, int item_count) {
    uint32_t total = 0;
    uint32_t off = scene_store_strings(cli, items, item_count, &total);
    if (off == 0xFFFFFFFFu) return;
    ListviewWidget* lv = cast(ListviewWidget*)scene_add_widget(cli, ListviewWidget.sizeof);
    if (!lv) return;
    lv.widget.type = WIDGET_LISTVIEW;
    lv.widget.widget_id = widget_id;
    lv.x = x; lv.y = y; lv.w = w; lv.h = h;
    lv.fg = fg; lv.bg = bg;
    lv.selected_fg = selected_fg;
    lv.selected_bg = selected_bg;
    lv.selected_index = selected_index;
    lv.item_count = item_count;
    lv.text_offset = off;
    lv.text_length = total;
}

extern(C) void scene_add_image(KioskClient* cli, int32_t widget_id,
                               float x, float y, float w, float h) {
    if (!cli.img_buf) return;
    ImageWidget* img = cast(ImageWidget*)scene_add_widget(cli, ImageWidget.sizeof);
    if (!img) return;
    img.widget.type = WIDGET_IMAGE;
    img.widget.widget_id = widget_id;
    img.x = x; img.y = y; img.w = w; img.h = h;
}

extern(C) void scene_add_textline(KioskClient* cli, int32_t widget_id,
                                  float x, float y, float w, float h,
                                  uint32_t fg, uint32_t bg,
                                  uint32_t border_fg, uint32_t border_focus,
                                  int focused, const(char)* text) {
    uint32_t off = scene_store_string(cli, text ? text : "");
    if (off == 0xFFFFFFFFu) return;
    TextlineWidget* t = cast(TextlineWidget*)scene_add_widget(cli, TextlineWidget.sizeof);
    if (!t) return;
    t.widget.type = WIDGET_TEXTLINE;
    t.widget.widget_id = widget_id;
    t.x = x; t.y = y; t.w = w; t.h = h;
    t.fg = fg; t.bg = bg;
    t.border_fg = border_fg;
    t.border_focus = border_focus;
    t.focused = focused;
    t.text_offset = off;
    t.text_length = cast(uint32_t)(strlen(text ? text : "") + 1);
}

extern(C) float client_measure_text(KioskClient* cli, const(char)* text, float scale) {
    float w = 0;
    const(uint8_t)* p = cast(const(uint8_t)*)text;
    while (*p) {
        uint32_t cp;
        if (*p < 0x80) { cp = *p; p += 1; }
        else if ((*p & 0xE0) == 0xC0 && p[1]) {
            cp = ((p[0] & 0x1F) << 6) | (p[1] & 0x3F); p += 2;
        } else if ((*p & 0xF0) == 0xE0 && p[1] && p[2]) {
            cp = ((p[0] & 0x0F) << 12)
               | ((p[1] & 0x3F) << 6)
               |  (p[2] & 0x3F);
            p += 3;
        } else { cp = '?'; p += 1; }
        if (cp < MAX_CODEPOINT && cli.font.metrics[cp].valid)
            w += cli.font.metrics[cp].xadvance * scale;
    }
    return w;
}

struct FontPayload {
    align(1):
    uint8_t cmd;
    uint32_t cid;
}
static assert(FontPayload.sizeof == 5);

extern(C) int recv_font_info(KioskClient* cli, uint32_t* out_id) {
    FontPayload payload;
    memset(&payload, 0, payload.sizeof);
    int ffd = -1;
    if (cb_recv_fd_buf(cli.sock_fd, &payload, payload.sizeof, &ffd) <= 0) return -1;
    if (ffd < 0) return -1;
    cli.font = cast(ServerFontInfo*)mmap(null, ServerFontInfo.sizeof, PROT_READ, MAP_SHARED, ffd, 0);
    close(ffd);
    if (cast(void*)cli.font == MAP_FAILED) return -1;
    *out_id = payload.cid;
    return 0;
}

extern(C) int hit_rect(float mx, float my, float x, float y, float w, float h) {
    return mx >= x && mx < x + w && my >= y && my < y + h;
}
