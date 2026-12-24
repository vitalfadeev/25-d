/* client/runtime/scene_writer.d — запись сцены в SHM: строки, виджеты, измерения. */

module client.runtime.scene_writer;

import cimports;
import sys.ipc;
import ui_core.scene;
import ui_core.text;
import ui_widget.style;
import client.runtime.types;

int scene_resize_bytes(Client* cli, uint32_t widget_bytes, uint32_t str_cap) {
    size_t sz = calc_scene_size(widget_bytes, str_cap);
    int nfd = memfd_create("client_scene_buffer", MFD_CLOEXEC);
    if (nfd < 0 || ftruncate(nfd, cast(off_t)sz) < 0) { perror("memfd"); return -1; }
    Scene* ns = cast(Scene*)mmap(null, sz, PROT_READ|PROT_WRITE, MAP_SHARED, nfd, 0);
    if (cast(void*)ns == MAP_FAILED) { perror("mmap"); close(nfd); return -1; }

    ns.widget_capacity = widget_bytes;
    ns.widget_count    = 0;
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
    return ipc_send_frame(cli.sock_fd, GUI_MSG_ATTACH_SCENE, null, 0, nfd);
}

int client_scene_init(Client* cli, uint32_t widget_cap, uint32_t str_cap) {
    uint32_t widget_bytes = widget_cap * cast(uint32_t)SCENE_WIDGET_MAX_SIZE;
    return scene_resize_bytes(cli, widget_bytes, str_cap);
}

uint32_t scene_store_string(Client* cli, const(char)* s) {
    size_t len = strlen(s) + 1;
    if (cli.scene.string_used + len > cli.scene.string_capacity) {
        uint32_t nc = cli.scene.string_capacity
                    ? cli.scene.string_capacity * 2 : 4096;
        while (nc < cli.scene.string_used + len) nc *= 2;
        if (scene_resize_bytes(cli, cli.scene.widget_capacity, nc) < 0)
            return IPC_ERR;
    }
    uint32_t off = cli.scene.string_used;
    memcpy(cast(void*)(scene_strings(cli.scene) + off),
           cast(const(void)*)s, len);
    cli.scene.string_used += cast(uint32_t)len;
    return off;
}

uint32_t scene_store_strings(Client* cli, const(char)** items,
                             int count, uint32_t* out_len) {
    uint32_t start = cli.scene.string_used;
    for (int i = 0; i < count; i++) {
        size_t len = strlen(items[i]) + 1;
        if (cli.scene.string_used + len > cli.scene.string_capacity) {
            uint32_t nc = cli.scene.string_capacity
                        ? cli.scene.string_capacity * 2 : 4096;
            while (nc < cli.scene.string_used + len) nc *= 2;
            if (scene_resize_bytes(cli, cli.scene.widget_capacity, nc) < 0)
                return IPC_ERR;
        }
        uint32_t off = cli.scene.string_used;
        memcpy(cast(void*)(scene_strings(cli.scene) + off),
               cast(const(void)*)items[i], len);
        cli.scene.string_used += cast(uint32_t)len;
    }
    *out_len = cli.scene.string_used - start;
    return start;
}

Widget* scene_add_widget(Client* cli, uint32_t widget_size) {
    if (cli.scene.widget_count + widget_size > cli.scene.widget_capacity) {
        uint32_t nc = cli.scene.widget_capacity
                    ? cli.scene.widget_capacity * 2 : 1024;
        while (nc < cli.scene.widget_count + widget_size) nc *= 2;
        if (scene_resize_bytes(cli, nc, cli.scene.string_capacity) < 0)
            return null;
    }
    Widget* w = scene_widget_at(cli.scene, cli.scene.widget_count);
    memset(w, 0, widget_size);
    w.widget_id = WIDGET_ID_NONE;
    w.size = widget_size;
    cli.scene.widget_count += widget_size;
    return w;
}

void scene_begin(Scene* scene) {
    scene.widget_count = 0;
    scene.string_used  = 0;
    scene.scene_id++;
}

private void set_rgba8(ubyte* r, ubyte* g, ubyte* b, ubyte* a, uint32_t rgba) {
    *r = (rgba >> 24) & 0xFF;
    *g = (rgba >> 16) & 0xFF;
    *b = (rgba >>  8) & 0xFF;
    *a =  rgba        & 0xFF;
}

void scene_add_rect(Client* cli, int32_t widget_id,
                    float x, float y, float w, float h,
                    uint32_t bg, uint32_t fg, float border_w,
                    float corner_radius, float shadow_radius,
                    float shadow_ox, float shadow_oy, float shadow_opacity) {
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

void scene_add_text(Client* cli, int32_t widget_id, const(char)* str,
                    float x, float y, float scale, uint32_t color) {
    uint32_t off = scene_store_string(cli, str);
    if (off == IPC_ERR) return;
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

float client_measure_text(const(Client)* cli, const(char)* text, float scale) {
    return ui_measure_text(cli.font, text, scale);
}

private void scene_add_button_impl(Client* cli, int32_t widget_id,
                                   float x, float y, float w, float h,
                                   uint32_t fg, uint32_t bg, const(char)* str,
                                   float glass_scale) {
    uint32_t off = scene_store_string(cli, str);
    if (off == IPC_ERR) return;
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

void scene_add_button(Client* cli, int32_t widget_id,
                      float x, float y, float w, float h,
                      uint32_t fg, uint32_t bg, const(char)* str) {
    scene_add_button_impl(cli, widget_id, x, y, w, h, fg, bg, str, 1.0f);
}

void scene_add_button_glass(Client* cli, int32_t widget_id,
                            float x, float y, float w, float h,
                            uint32_t fg, uint32_t bg, const(char)* str,
                            float glass_scale) {
    scene_add_button_impl(cli, widget_id, x, y, w, h, fg, bg, str, glass_scale);
}

void scene_add_listview(Client* cli, int32_t widget_id,
                        float x, float y, float w, float h,
                        uint32_t fg, uint32_t bg,
                        uint32_t selected_fg, uint32_t selected_bg,
                        int selected_index,
                        const(char)** items, int item_count) {
    uint32_t total = 0;
    uint32_t off = scene_store_strings(cli, items, item_count, &total);
    if (off == IPC_ERR) return;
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

void scene_add_image(Client* cli, int32_t widget_id,
                     float x, float y, float w, float h) {
    if (!cli.img_buf) return;
    ImageWidget* img = cast(ImageWidget*)scene_add_widget(cli, ImageWidget.sizeof);
    if (!img) return;
    img.widget.type = WIDGET_IMAGE;
    img.widget.widget_id = widget_id;
    img.x = x; img.y = y; img.w = w; img.h = h;
}

void scene_add_textline(Client* cli, int32_t widget_id,
                        float x, float y, float w, float h,
                        uint32_t fg, uint32_t bg,
                        uint32_t border_fg, uint32_t border_focus,
                        int focused, const(char)* text) {
    const(char)* s = text ? text : "";
    uint32_t off = scene_store_string(cli, s);
    if (off == IPC_ERR) return;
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
    t.text_length = cast(uint32_t)(strlen(s) + 1);
}
