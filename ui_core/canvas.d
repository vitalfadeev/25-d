/* ui_core/canvas.d — независимый от GL слой эмиссии вершин и картинок.
 * Пишет UIVertex/ImageWidget в scratch-буфер; gfx/renderer их загружает. */

module ui_core.canvas;

import cimports;
import ui_core.text;
import ui_core.color;

struct UIVertex {
    float[2] pos;
    float[2] uv;
    ubyte[4] color;
    float[2] rectSize;
    float radius;
    float[4] clip;
}

struct UiCanvas {
    UIVertex* vertices;
    uint vertex_count;
    uint vertex_cap;

    ImageWidget* images;
    uint image_count;
    uint image_cap;

    int clip_enabled;
    float clip_x0, clip_y0, clip_x1, clip_y1;
}

void canvas_init(UiCanvas* u) {
    memset(u, 0, UiCanvas.sizeof);
    u.vertex_cap = 4096;
    u.vertices = cast(UIVertex*)malloc(u.vertex_cap * UIVertex.sizeof);
    u.image_cap = 8;
    u.images = cast(ImageWidget*)malloc(u.image_cap * ImageWidget.sizeof);
}

void canvas_free(UiCanvas* u) {
    if (u.vertices) free(u.vertices);
    if (u.images) free(u.images);
    memset(u, 0, UiCanvas.sizeof);
}

void canvas_reset(UiCanvas* u) {
    u.vertex_count = 0;
    u.image_count = 0;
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

void ui_push_image(UiCanvas* u, const(ImageWidget)* img) {
    if (u.image_count >= u.image_cap) {
        u.image_cap = u.image_cap ? u.image_cap * 2 : 4;
        u.images = cast(ImageWidget*)realloc(u.images,
                                             u.image_cap * ImageWidget.sizeof);
    }
    u.images[u.image_count++] = *img;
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
                         uint32_t color, float rw, float rh, float radius) {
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
    return vert;
}

/* 4 угла -> 2 треугольника. uv=-1..1 для SDF-скругления. */
void pushRect(UiCanvas* u, float x, float y, float w, float h,
              uint32_t color, float radius) {
    UIVertex q0 = mk_vert(u, x,     y,     -1.0f, -1.0f, color, w, h, radius);
    UIVertex q1 = mk_vert(u, x + w, y,      1.0f, -1.0f, color, w, h, radius);
    UIVertex q2 = mk_vert(u, x + w, y + h,  1.0f,  1.0f, color, w, h, radius);
    UIVertex q3 = mk_vert(u, x,     y + h, -1.0f,  1.0f, color, w, h, radius);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

void pushText(UiCanvas* u, const(ServerFontInfo)* fi, const(char)* text,
              float x, float y, float scale, uint32_t color) {
    float cursorX = x;
    const(char)* p = text;
    while (*p) {
        uint cp = ui_next_utf8(&p);
        if (cp == '\n') { cursorX = x; y += fi.line_height * scale; continue; }
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid) {
            const(GlyphMetric)* m = &fi.metrics[cp];
            float x0 = cursorX + m.xoff * scale;
            float y0 = y + m.yoff * scale;
            float x1 = x0 + m.w * scale;
            float y1 = y0 + m.h * scale;
            UIVertex q0 = mk_vert(u, x0, y0, m.u0, m.v0, color, 0.0f, 0.0f, 0.0f);
            UIVertex q1 = mk_vert(u, x1, y0, m.u1, m.v0, color, 0.0f, 0.0f, 0.0f);
            UIVertex q2 = mk_vert(u, x1, y1, m.u1, m.v1, color, 0.0f, 0.0f, 0.0f);
            UIVertex q3 = mk_vert(u, x0, y1, m.u0, m.v1, color, 0.0f, 0.0f, 0.0f);
            push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
            push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
            cursorX += m.xadvance * scale;
        }
    }
}
