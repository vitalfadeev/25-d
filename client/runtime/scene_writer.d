/* client/runtime/scene_writer.d — запись декларативного дерева сцены в SHM:
 * контейнеры layout, ограничения размеров, строки и виджеты.
 * Клиент не вычисляет геометрию и ширину текста — это делает сервер. */

module client.runtime.scene_writer;

import cimports;
import sys.ipc;
import ui_core.scene;
import ui_core.text;
import ui_widget.style;
import client.runtime.types;

int scene_resize_bytes(Client* cli, uint32_t widget_bytes, uint32_t str_cap) {
    size_t sz = calc_scene_size(widget_bytes, str_cap);
    int nfd = cb_memfd_create("client_scene_buffer", MFD_CLOEXEC);
    if (nfd < 0 || ftruncate(nfd, cast(off_t)sz) < 0) {
        perror("memfd"); return -1;
    }
    Scene* ns = cast(Scene*)mmap(null, sz, PROT_READ|PROT_WRITE,
                                 MAP_SHARED, nfd, 0);
    if (cast(void*)ns == MAP_FAILED) {
        perror("mmap"); close(nfd); return -1;
    }

    ns.widget_capacity = widget_bytes;
    ns.widget_count    = 0;
    ns.string_capacity = str_cap;
    ns.string_used     = 0;
    ns.scene_id        = 0;
    ns.bg_color        = 0x12161EFFu;
    ns.first_root      = -1;
    ns.last_root       = -1;

    if (cli.scene) {
        ns.bg_color = cli.scene.bg_color;
        ns.scene_id = cli.scene.scene_id;
        ns.first_root = cli.scene.first_root;
        ns.last_root = cli.scene.last_root;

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
    cli.scene_parent = -1;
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

WidgetNode* scene_add_widget(Client* cli, uint32_t widget_size) {
    if (cli.scene.widget_count + widget_size > cli.scene.widget_capacity) {
        uint32_t nc = cli.scene.widget_capacity
                    ? cli.scene.widget_capacity * 2 : 1024;
        while (nc < cli.scene.widget_count + widget_size) nc *= 2;
        if (scene_resize_bytes(cli, nc, cli.scene.string_capacity) < 0)
            return null;
    }
    WidgetNode* w = scene_widget_at(cli.scene, cli.scene.widget_count);
    memset(w, 0, widget_size);
    w.widget_id = WIDGET_ID_NONE;
    w.size = widget_size;
    w.parent = -1;
    w.first_child = -1;
    w.next_sibling = -1;
    cli.scene.widget_count += widget_size;
    return w;
}

private void scene_append_node(Client* cli, WidgetNode* n, uint32_t off) {
    int32_t parent = cli.scene_parent;
    n.parent = parent;
    if (parent >= 0) {
        WidgetNode* p = scene_widget_at(cli.scene, cast(uint32_t)parent);
        if (p.first_child < 0) {
            p.first_child = cast(int32_t)off;
            return;
        }
        int32_t cur = p.first_child;
        for (int guard = 0; guard < 100000 && cur >= 0; guard++) {
            WidgetNode* c = scene_widget_at(cli.scene, cast(uint32_t)cur);
            if (c.next_sibling < 0) {
                c.next_sibling = cast(int32_t)off;
                return;
            }
            cur = c.next_sibling;
        }
    } else {
        if (cli.scene.first_root < 0) {
            cli.scene.first_root = cast(int32_t)off;
            cli.scene.last_root = cast(int32_t)off;
        } else {
            WidgetNode* last = scene_widget_at(
                cli.scene, cast(uint32_t)cli.scene.last_root);
            last.next_sibling = cast(int32_t)off;
            cli.scene.last_root = cast(int32_t)off;
        }
    }
}

private WidgetNode* scene_node_alloc(Client* cli, uint32_t type,
                                     uint32_t size) {
    uint32_t off = cli.scene.widget_count;
    WidgetNode* n = scene_add_widget(cli, size);
    if (!n) return null;
    n.type = type;
    scene_append_node(cli, n, off);
    return n;
}

/* Координаты узла: для корня без контейнера включают ручное
 * позиционирование, внутри LAYOUT_ABSOLUTE используются как смещение. */
private void apply_manual_pos(const(WidgetNode)* n, float x, float y) {
    WidgetNode* m = cast(WidgetNode*)n;
    m.x_value = x;
    m.y_value = y;
    if (n.parent < 0)
        m.flags |= NODE_FLAG_MANUAL_POS;
}

void scene_node_set_pos(WidgetNode* n, float x, float y) {
    if (!n) return;
    n.x_value = x;
    n.y_value = y;
}

void scene_begin(Client* cli) {
    cli.scene_parent = -1;
    cli.scene.widget_count = 0;
    cli.scene.string_used  = 0;
    cli.scene.scene_id++;
    cli.scene.first_root = -1;
    cli.scene.last_root = -1;
}

/* ======================== Layout-контейнеры ======================== */

WidgetNode* scene_layout_begin_raw(Client* cli, const(void)* params,
                                   uint32_t params_len) {
    if (!params || params_len < LayoutHeader.sizeof) return null;
    const(LayoutHeader)* lh = cast(const(LayoutHeader)*)params;
    if (lh.kind == LAYOUT_GRID && params_len < GridParams.sizeof) return null;
    if (lh.kind == LAYOUT_FLEX && params_len < FlexParams.sizeof) return null;
    uint32_t total = cast(uint32_t)(WidgetNode.sizeof + params_len);
    uint32_t off = cli.scene.widget_count;
    WidgetNode* n = scene_node_alloc(cli, WIDGET_LAYOUT, total);
    if (!n) return null;
    memcpy(cast(ubyte*)n + WidgetNode.sizeof, params, params_len);
    n.w_mode = SIZE_WRAP;
    n.h_mode = SIZE_WRAP;
    cli.scene_parent = cast(int32_t)off;
    return n;
}

WidgetNode* scene_layout_begin(Client* cli, uint16_t kind,
                               uint8_t main_align, uint8_t cross_align,
                               float pad_l, float pad_t,
                               float pad_r, float pad_b, float gap) {
    LayoutHeader h;
    memset(&h, 0, LayoutHeader.sizeof);
    h.kind = kind;
    h.main_align = main_align;
    h.cross_align = cross_align;
    h.padding[0] = pad_l;
    h.padding[1] = pad_t;
    h.padding[2] = pad_r;
    h.padding[3] = pad_b;
    h.gap = gap;
    return scene_layout_begin_raw(cli, &h, LayoutHeader.sizeof);
}

WidgetNode* scene_layout_grid_begin(Client* cli,
                                    uint8_t main_align, uint8_t cross_align,
                                    float pad_l, float pad_t,
                                    float pad_r, float pad_b, float gap,
                                    int32_t columns, float min_col_width) {
    GridParams p;
    memset(&p, 0, GridParams.sizeof);
    p.h.kind = LAYOUT_GRID;
    p.h.main_align = main_align;
    p.h.cross_align = cross_align;
    p.h.padding[0] = pad_l;
    p.h.padding[1] = pad_t;
    p.h.padding[2] = pad_r;
    p.h.padding[3] = pad_b;
    p.h.gap = gap;
    p.columns = columns;
    p.min_col_width = min_col_width;
    return scene_layout_begin_raw(cli, &p, GridParams.sizeof);
}

WidgetNode* scene_layout_flex_begin(Client* cli,
                                    uint8_t main_align, uint8_t cross_align,
                                    float pad_l, float pad_t,
                                    float pad_r, float pad_b, float gap,
                                    float line_gap) {
    FlexParams p;
    memset(&p, 0, FlexParams.sizeof);
    p.h.kind = LAYOUT_FLEX;
    p.h.main_align = main_align;
    p.h.cross_align = cross_align;
    p.h.padding[0] = pad_l;
    p.h.padding[1] = pad_t;
    p.h.padding[2] = pad_r;
    p.h.padding[3] = pad_b;
    p.h.gap = gap;
    p.line_gap = line_gap;
    return scene_layout_begin_raw(cli, &p, FlexParams.sizeof);
}

void scene_layout_end(Client* cli) {
    if (!cli || cli.scene_parent < 0) return;
    WidgetNode* n = scene_widget_at(cli.scene,
                                    cast(uint32_t)cli.scene_parent);
    cli.scene_parent = n.parent;
}

/* ======================== Ограничения узлов ======================== */

void scene_node_set_size(WidgetNode* n, uint8_t w_mode, float w_value,
                         uint8_t h_mode, float h_value) {
    if (!n) return;
    n.w_mode = w_mode; n.w_value = w_value;
    n.h_mode = h_mode; n.h_value = h_value;
}

void scene_node_set_weight(WidgetNode* n, float weight) {
    if (n) n.weight = weight;
}

void scene_node_set_limits(WidgetNode* n, float min_w, float min_h,
                           float max_w, float max_h) {
    if (!n) return;
    n.min_w = min_w; n.min_h = min_h;
    n.max_w = max_w; n.max_h = max_h;
}

/* ======================== Виджеты ======================== */

private void set_rgba8(ubyte* r, ubyte* g, ubyte* b, ubyte* a, uint32_t rgba) {
    *r = (rgba >> 24) & 0xFF;
    *g = (rgba >> 16) & 0xFF;
    *b = (rgba >>  8) & 0xFF;
    *a =  rgba        & 0xFF;
}

WidgetNode* scene_add_rect(Client* cli, int32_t widget_id,
                           float x, float y, float w, float h,
                           uint32_t bg, uint32_t fg, float border_w,
                           float corner_radius, float shadow_radius,
                           float shadow_ox, float shadow_oy,
                           float shadow_opacity) {
    RectWidget* rw = cast(RectWidget*)scene_node_alloc(
        cli, WIDGET_RECT, RectWidget.sizeof);
    if (!rw) return null;
    rw.node.widget_id = widget_id;
    rw.node.w_mode = SIZE_FIXED; rw.node.w_value = w;
    rw.node.h_mode = SIZE_FIXED; rw.node.h_value = h;
    apply_manual_pos(&rw.node, x, y);
    RectStyle* r = &rw.style;
    set_rgba8(&r.bg_r, &r.bg_g, &r.bg_b, &r.bg_a, bg);
    set_rgba8(&r.fg_r, &r.fg_g, &r.fg_b, &r.fg_a, fg);
    r.border_width    = border_w;
    r.corner_radius   = corner_radius;
    r.shadow_radius   = shadow_radius;
    r.shadow_opacity  = shadow_opacity;
    r.shadow_offset_x = shadow_ox;
    r.shadow_offset_y = shadow_oy;
    return &rw.node;
}

WidgetNode* scene_add_text_ex(Client* cli, int32_t widget_id,
                              const(char)* str, float scale, uint32_t color,
                              uint8_t text_align) {
    uint32_t off = scene_store_string(cli, str);
    if (off == IPC_ERR) return null;
    TextWidget* t = cast(TextWidget*)scene_node_alloc(
        cli, WIDGET_TEXT, TextWidget.sizeof);
    if (!t) return null;
    t.node.widget_id = widget_id;
    t.node.w_mode = SIZE_WRAP;
    t.node.h_mode = SIZE_WRAP;
    t.scale = scale;
    t.color = color;
    t.text_align = text_align;
    t.text_offset = off;
    t.text_length = cast(uint32_t)(strlen(str) + 1);
    return &t.node;
}

WidgetNode* scene_add_text(Client* cli, int32_t widget_id, const(char)* str,
                           float x, float y, float scale, uint32_t color) {
    WidgetNode* n = scene_add_text_ex(cli, widget_id, str, scale, color, 0);
    if (n) apply_manual_pos(n, x, y);
    return n;
}

float client_measure_text(const(Client)* cli, const(char)* text, float scale) {
    return ui_measure_text(cli ? cli.font : null, text, scale);
}

private WidgetNode* scene_add_button_impl(Client* cli, int32_t widget_id,
                                          float x, float y, float w, float h,
                                          uint32_t fg, uint32_t bg,
                                          const(char)* str,
                                          float glass_scale) {
    uint32_t off = scene_store_string(cli, str);
    if (off == IPC_ERR) return null;
    ButtonWidget* b = cast(ButtonWidget*)scene_node_alloc(
        cli, WIDGET_BUTTON, ButtonWidget.sizeof);
    if (!b) return null;
    b.node.widget_id = widget_id;
    if (w > 0.0f) { b.node.w_mode = SIZE_FIXED; b.node.w_value = w; }
    else b.node.w_mode = SIZE_WRAP;
    if (h > 0.0f) { b.node.h_mode = SIZE_FIXED; b.node.h_value = h; }
    else b.node.h_mode = SIZE_WRAP;
    apply_manual_pos(&b.node, x, y);
    b.fg = fg; b.bg = bg;
    b.text_offset = off;
    b.text_length = cast(uint32_t)(strlen(str) + 1);
    b.glass_scale = glass_scale;
    return &b.node;
}

WidgetNode* scene_add_button(Client* cli, int32_t widget_id,
                             float x, float y, float w, float h,
                             uint32_t fg, uint32_t bg, const(char)* str) {
    return scene_add_button_impl(cli, widget_id, x, y, w, h,
                                 fg, bg, str, 1.0f);
}

WidgetNode* scene_add_button_glass(Client* cli, int32_t widget_id,
                                   float x, float y, float w, float h,
                                   uint32_t fg, uint32_t bg, const(char)* str,
                                   float glass_scale) {
    return scene_add_button_impl(cli, widget_id, x, y, w, h,
                                 fg, bg, str, glass_scale);
}

WidgetNode* scene_add_listview(Client* cli, int32_t widget_id,
                               float x, float y, float w, float h,
                               uint32_t fg, uint32_t bg,
                               uint32_t selected_fg, uint32_t selected_bg,
                               int selected_index,
                               const(char)** items, int item_count) {
    uint32_t total = 0;
    uint32_t off = scene_store_strings(cli, items, item_count, &total);
    if (off == IPC_ERR) return null;
    ListviewWidget* lv = cast(ListviewWidget*)scene_node_alloc(
        cli, WIDGET_LISTVIEW, ListviewWidget.sizeof);
    if (!lv) return null;
    lv.node.widget_id = widget_id;
    if (w > 0.0f) { lv.node.w_mode = SIZE_FIXED; lv.node.w_value = w; }
    else lv.node.w_mode = SIZE_WRAP;
    if (h > 0.0f) { lv.node.h_mode = SIZE_FIXED; lv.node.h_value = h; }
    else lv.node.h_mode = SIZE_WRAP;
    apply_manual_pos(&lv.node, x, y);
    lv.fg = fg; lv.bg = bg;
    lv.selected_fg = selected_fg;
    lv.selected_bg = selected_bg;
    lv.selected_index = selected_index;
    lv.item_count = item_count;
    lv.text_offset = off;
    lv.text_length = total;
    return &lv.node;
}

WidgetNode* scene_add_image(Client* cli, int32_t widget_id,
                            float x, float y, float w, float h) {
    if (!cli.img_buf) return null;
    ImageWidgetNode* img = cast(ImageWidgetNode*)scene_node_alloc(
        cli, WIDGET_IMAGE, ImageWidgetNode.sizeof);
    if (!img) return null;
    img.node.widget_id = widget_id;
    if (w > 0.0f) { img.node.w_mode = SIZE_FIXED; img.node.w_value = w; }
    else img.node.w_mode = SIZE_WRAP;
    if (h > 0.0f) { img.node.h_mode = SIZE_FIXED; img.node.h_value = h; }
    else img.node.h_mode = SIZE_WRAP;
    apply_manual_pos(&img.node, x, y);
    return &img.node;
}

WidgetNode* scene_add_textline(Client* cli, int32_t widget_id,
                               float x, float y, float w, float h,
                               uint32_t fg, uint32_t bg,
                               uint32_t border_fg, uint32_t border_focus,
                               int focused, const(char)* text) {
    const(char)* s = text ? text : "";
    uint32_t off = scene_store_string(cli, s);
    if (off == IPC_ERR) return null;
    TextlineWidget* t = cast(TextlineWidget*)scene_node_alloc(
        cli, WIDGET_TEXTLINE, TextlineWidget.sizeof);
    if (!t) return null;
    t.node.widget_id = widget_id;
    if (w > 0.0f) { t.node.w_mode = SIZE_FIXED; t.node.w_value = w; }
    else t.node.w_mode = SIZE_WRAP;
    if (h > 0.0f) { t.node.h_mode = SIZE_FIXED; t.node.h_value = h; }
    else t.node.h_mode = SIZE_WRAP;
    apply_manual_pos(&t.node, x, y);
    t.fg = fg; t.bg = bg;
    t.border_fg = border_fg;
    t.border_focus = border_focus;
    t.focused = focused;
    t.text_offset = off;
    t.text_length = cast(uint32_t)(strlen(s) + 1);
    return &t.node;
}
