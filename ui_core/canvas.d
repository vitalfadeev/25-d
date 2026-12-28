/* ui_core/canvas.d — независимый от GL слой эмиссии вершин.
 * Пишет UIVertex в scratch-буфер; gfx/renderer их загружает. */

module ui_core.canvas;

import cimports;
import ui_core.text;
import ui_core.color;

enum int MAX_UI_LISTVIEWS = 8;
enum int MAX_UI_BUTTONS = 8;
enum int BUTTON_ROLE_COUNT = 4;

enum int UI_META_TYPE_NONE = 0;
enum int UI_META_TYPE_LISTVIEW = 1;
enum int UI_META_TYPE_BUTTON = 2;
enum int UI_META_TYPE_TEXTLINE = 3;
enum int UI_META_TYPE_IMAGE = 4;

struct UIVertex {
    float[2] pos;
    float[2] uv;
    ubyte[4] color;
    float[2] rectSize;
    float radius;
    float[4] clip;
    /* Shader metadata: type, id, sub, pad. */
    float[4] meta;
}

struct ListViewGpu {
    int32_t widget_id;
    float   x, y, w, h;
    float   visual_index;
    float   base_visual;
    int32_t selected_index;
    int32_t item_count;
    int32_t row_first;
    int32_t row_last;
}

struct ListViewPalette {
    uint32_t bg;
    uint32_t fg;
    uint32_t selected_fg;
    uint32_t row_even;
    uint32_t row_odd;
    uint32_t plate_border;
    uint32_t plate_bg;
    uint32_t gloss_top;
    uint32_t gloss_bottom;
    float    row_h;
    float    corner;
    float    border;
}

struct ButtonGpu {
    float x, y, w, h;
    float role;          /* palette slot 0..3 */
    float gloss_top;     /* normalized alpha */
    float gloss_bottom;  /* normalized alpha */
}

struct ButtonPalette {
    uint32_t[BUTTON_ROLE_COUNT] fg;
    uint32_t[BUTTON_ROLE_COUNT] bg;
    uint32_t[BUTTON_ROLE_COUNT] outer;
}

struct TextlinePalette {
    uint32_t fg;
    uint32_t bg;
    uint32_t border;
    uint32_t border_focus;
    float    border_width;
    float    corner;
}

struct UiCanvas {
    UIVertex* vertices;
    uint vertex_count;
    uint vertex_cap;

    int clip_enabled;
    float clip_x0, clip_y0, clip_x1, clip_y1;

    ListViewGpu[MAX_UI_LISTVIEWS] listviews;
    uint listview_count;
    ListViewPalette listview_palette;

    ButtonGpu[MAX_UI_BUTTONS] buttons;
    uint button_count;
    ButtonPalette button_palette;

    TextlinePalette textline_palette;
}

void canvas_init(UiCanvas* u) {
    memset(u, 0, UiCanvas.sizeof);
    u.vertex_cap = 4096;
    u.vertices = cast(UIVertex*)malloc(u.vertex_cap * UIVertex.sizeof);
}

void canvas_free(UiCanvas* u) {
    if (u.vertices) free(u.vertices);
    memset(u, 0, UiCanvas.sizeof);
}

void canvas_reset(UiCanvas* u) {
    u.vertex_count = 0;
    u.listview_count = 0;
    u.button_count = 0;
}

int canvas_add_listview(UiCanvas* u, const(ListViewGpu)* lv) {
    if (!u || !lv) return -1;
    if (u.listview_count >= MAX_UI_LISTVIEWS) return -1;
    uint idx = u.listview_count++;
    u.listviews[idx] = *lv;
    return cast(int)idx;
}

int canvas_add_button(UiCanvas* u, const(ButtonGpu)* b) {
    if (!u || !b) return -1;
    if (u.button_count >= MAX_UI_BUTTONS) return -1;
    uint idx = u.button_count++;
    u.buttons[idx] = *b;
    return cast(int)idx;
}

void ui_set_clip(UiCanvas* u, float x, float y, float w, float h) {
    if (!u) return;
    if (w <= 0.0f || h <= 0.0f) { u.clip_enabled = 0; return; }
    u.clip_enabled = 1;
    u.clip_x0 = x;
    u.clip_y0 = y;
    u.clip_x1 = x + w;
    u.clip_y1 = y + h;
}

void ui_clear_clip(UiCanvas* u) {
    if (u) u.clip_enabled = 0;
}

private void push_vertex(UiCanvas* u, UIVertex v) {
    if (u.vertex_count >= u.vertex_cap) {
        u.vertex_cap = u.vertex_cap ? u.vertex_cap * 2 : 256;
        u.vertices = cast(UIVertex*)realloc(u.vertices,
                                            u.vertex_cap * UIVertex.sizeof);
    }
    u.vertices[u.vertex_count++] = v;
}

private UIVertex mk_vert(UiCanvas* u, float x, float y, float uu, float v,
                         uint32_t color, float rw, float rh, float radius,
                         int meta_type, int meta_id, int meta_sub) {
    UIVertex vert;
    vert.pos[0] = x; vert.pos[1] = y;
    vert.uv[0] = uu; vert.uv[1] = v;
    ui_pack_rgba(color, &vert.color[0], &vert.color[1], &vert.color[2], &vert.color[3]);
    vert.rectSize[0] = rw; vert.rectSize[1] = rh;
    vert.radius = radius;
    if (u && u.clip_enabled) {
        vert.clip[0] = u.clip_x0; vert.clip[1] = u.clip_y0;
        vert.clip[2] = u.clip_x1; vert.clip[3] = u.clip_y1;
    } else {
        vert.clip[0] = -1.0e9f; vert.clip[1] = -1.0e9f;
        vert.clip[2] =  1.0e9f; vert.clip[3] =  1.0e9f;
    }
    vert.meta[0] = cast(float)meta_type;
    vert.meta[1] = cast(float)meta_id;
    vert.meta[2] = cast(float)meta_sub;
    vert.meta[3] = 0.0f;
    return vert;
}

/* 4 угла -> 2 треугольника. uv=-1..1 для SDF-скругления. */
void pushRect(UiCanvas* u, float x, float y, float w, float h,
              uint32_t color, float radius) {
    UIVertex q0 = mk_vert(u, x,     y,     -1.0f, -1.0f, color, w, h, radius,
                          UI_META_TYPE_NONE, 0, 0);
    UIVertex q1 = mk_vert(u, x + w, y,      1.0f, -1.0f, color, w, h, radius,
                          UI_META_TYPE_NONE, 0, 0);
    UIVertex q2 = mk_vert(u, x + w, y + h,  1.0f,  1.0f, color, w, h, radius,
                          UI_META_TYPE_NONE, 0, 0);
    UIVertex q3 = mk_vert(u, x,     y + h, -1.0f,  1.0f, color, w, h, radius,
                          UI_META_TYPE_NONE, 0, 0);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

/* Один quad фоновой панели ListView (фон, зебра, выделение, блики). */
void pushListViewPanel(UiCanvas* u, float x, float y, float w, float h,
                       int list_index) {
    UIVertex q0 = mk_vert(u, x,     y,     -1.0f, -1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_LISTVIEW, list_index, -1);
    UIVertex q1 = mk_vert(u, x + w, y,      1.0f, -1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_LISTVIEW, list_index, -1);
    UIVertex q2 = mk_vert(u, x + w, y + h,  1.0f,  1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_LISTVIEW, list_index, -1);
    UIVertex q3 = mk_vert(u, x,     y + h, -1.0f,  1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_LISTVIEW, list_index, -1);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

/* Один quad панели Button (обводка, фон, блики). */
void pushButtonPanel(UiCanvas* u, float x, float y, float w, float h,
                     int button_index) {
    UIVertex q0 = mk_vert(u, x,     y,     -1.0f, -1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_BUTTON, button_index, -1);
    UIVertex q1 = mk_vert(u, x + w, y,      1.0f, -1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_BUTTON, button_index, -1);
    UIVertex q2 = mk_vert(u, x + w, y + h,  1.0f,  1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_BUTTON, button_index, -1);
    UIVertex q3 = mk_vert(u, x,     y + h, -1.0f,  1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_BUTTON, button_index, -1);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

/* Один quad панели Textline (внешняя обводка и фон поля).
 * meta.y = focused (0/1), meta.z = -1 (панель, а не текст/каретка). */
void pushTextlinePanel(UiCanvas* u, float x, float y, float w, float h,
                       int focused) {
    UIVertex q0 = mk_vert(u, x,     y,     -1.0f, -1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_TEXTLINE, focused, -1);
    UIVertex q1 = mk_vert(u, x + w, y,      1.0f, -1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_TEXTLINE, focused, -1);
    UIVertex q2 = mk_vert(u, x + w, y + h,  1.0f,  1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_TEXTLINE, focused, -1);
    UIVertex q3 = mk_vert(u, x,     y + h, -1.0f,  1.0f, 0xFFFFFFFFu, w, h, 0.0f,
                          UI_META_TYPE_TEXTLINE, focused, -1);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

/* Quad изображения: тот же prog_ui, отдельный сэмплер uImage. */
void pushImage(UiCanvas* u, float x, float y, float w, float h) {
    UIVertex q0 = mk_vert(u, x,     y,     0.0f, 0.0f, 0xFFFFFFFFu,
                          0.0f, 0.0f, 0.0f, UI_META_TYPE_IMAGE, 0, 0);
    UIVertex q1 = mk_vert(u, x + w, y,     1.0f, 0.0f, 0xFFFFFFFFu,
                          0.0f, 0.0f, 0.0f, UI_META_TYPE_IMAGE, 0, 0);
    UIVertex q2 = mk_vert(u, x + w, y + h, 1.0f, 1.0f, 0xFFFFFFFFu,
                          0.0f, 0.0f, 0.0f, UI_META_TYPE_IMAGE, 0, 0);
    UIVertex q3 = mk_vert(u, x,     y + h, 0.0f, 1.0f, 0xFFFFFFFFu,
                          0.0f, 0.0f, 0.0f, UI_META_TYPE_IMAGE, 0, 0);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

private void push_text_n_impl(UiCanvas* u, const(ServerFontInfo)* fi,
                              const(char)* text, size_t length,
                              float x, float y, float scale,
                              uint32_t color,
                              int meta_type, int meta_id, int meta_sub) {
    float cursorX = x;
    const(char)* p = text;
    const(char)* end = text + length;
    while (p < end && *p) {
        uint cp = ui_next_utf8(&p);
        if (cp == '\n') { cursorX = x; y += fi.line_height * scale; continue; }
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid) {
            const(GlyphMetric)* m = &fi.metrics[cp];
            float x0 = cursorX + m.xoff * scale;
            float y0 = y + m.yoff * scale;
            float x1 = x0 + m.w * scale;
            float y1 = y0 + m.h * scale;
            UIVertex q0 = mk_vert(u, x0, y0, m.u0, m.v0, color, 0.0f, 0.0f, 0.0f,
                                  meta_type, meta_id, meta_sub);
            UIVertex q1 = mk_vert(u, x1, y0, m.u1, m.v0, color, 0.0f, 0.0f, 0.0f,
                                  meta_type, meta_id, meta_sub);
            UIVertex q2 = mk_vert(u, x1, y1, m.u1, m.v1, color, 0.0f, 0.0f, 0.0f,
                                  meta_type, meta_id, meta_sub);
            UIVertex q3 = mk_vert(u, x0, y1, m.u0, m.v1, color, 0.0f, 0.0f, 0.0f,
                                  meta_type, meta_id, meta_sub);
            push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
            push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
            cursorX += m.xadvance * scale;
        }
    }
}

private void push_text_impl(UiCanvas* u, const(ServerFontInfo)* fi,
                            const(char)* text, float x, float y, float scale,
                            uint32_t color,
                            int meta_type, int meta_id, int meta_sub) {
    if (!text) return;
    push_text_n_impl(u, fi, text, strlen(text), x, y, scale, color,
                     meta_type, meta_id, meta_sub);
}

void pushText(UiCanvas* u, const(ServerFontInfo)* fi, const(char)* text,
              float x, float y, float scale, uint32_t color) {
    push_text_impl(u, fi, text, x, y, scale, color,
                   UI_META_TYPE_NONE, 0, 0);
}

void pushTextSpan(UiCanvas* u, const(ServerFontInfo)* fi, const(char)* text,
                  size_t length, float x, float y, float scale, uint32_t color) {
    push_text_n_impl(u, fi, text, length, x, y, scale, color,
                     UI_META_TYPE_NONE, 0, 0);
}

void pushListViewText(UiCanvas* u, const(ServerFontInfo)* fi, const(char)* text,
                      float x, float y, float scale, uint32_t color,
                      int list_index, int row_index) {
    push_text_impl(u, fi, text, x, y, scale, color,
                   UI_META_TYPE_LISTVIEW, list_index, row_index);
}
