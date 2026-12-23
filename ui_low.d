/* ui_low.d — уровень примитивов: unified UIVertex (rect+glyph) + image (ES 3.0)
 * Rect/glyph: per-vertex UIVertex, SDF скругления в фрагментном шейдере.
 * rectSize==(0,0) => glyph (sample atlas по uv). */

module ui_low;

import cimports;

/* ======================== Шейдеры GLSL ES 3.00 ======================== */

static immutable string vs_ui_src = `#version 300 es
precision highp float;
in vec2  aPos;
in vec2  aUV;
in vec4  aColor;
in vec2  aRectSize;
in float aRadius;
in vec4  aClip;
uniform vec2 uScreen;
out vec2  vUV;
out vec4  vColor;
out vec2  vRectSize;
out float vRadius;
out vec2  vScreenPos;
out vec4  vClip;
void main() {
    vec2 ndc = (aPos / uScreen) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    vUV = aUV;
    vColor = aColor;
    vRectSize = aRectSize;
    vRadius = aRadius;
    vScreenPos = aPos;
    vClip = aClip;
}
`;

static immutable string fs_ui_src = `#version 300 es
precision mediump float;
in vec2  vUV;
in vec4  vColor;
in vec2  vRectSize;
in float vRadius;
in vec2  vScreenPos;
in vec4  vClip;
uniform sampler2D uAtlas;
layout(location = 0) out vec4 fragColor;
float sd_rounded_box(vec2 p, vec2 hs, float r) {
    vec2 q = abs(p) - hs + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void main() {
    if (vScreenPos.x < vClip.x || vScreenPos.x > vClip.z ||
        vScreenPos.y < vClip.y || vScreenPos.y > vClip.w)
        discard;
    /* glyph: rectSize == (0,0) => sample texture */
    if (vRectSize.x <= 0.0 && vRectSize.y <= 0.0) {
        float a = texture(uAtlas, vUV).a;
        fragColor = vec4(vColor.rgb, vColor.a * a);
        return;
    }
    /* rect: vUV в диапазоне [-1..1] — локальные нормализованные координаты */
    vec2 hs = vRectSize * 0.5;
    vec2 p = vUV * hs;
    float r = min(vRadius, min(hs.x, hs.y));
    float d = sd_rounded_box(p, hs, r);
    float aa = fwidth(d);
    if (aa < 1e-4) aa = 1.0;
    float fill = 1.0 - smoothstep(-aa, aa, d);
    fragColor = vec4(vColor.rgb, vColor.a * fill);
}
`;

/* Image (оставлен отдельным путём) */
static immutable string vs_img_src = `#version 300 es
precision highp float;
in vec2 aQuadPos;
in vec4 aRect;
uniform vec2 uScreen;
out vec2 vUV;
void main() {
    vec2 px = aRect.xy + aQuadPos * aRect.zw;
    vec2 ndc = (px / uScreen) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    vUV = aQuadPos;
}
`;

static immutable string fs_img_src = `#version 300 es
precision mediump float;
in vec2 vUV;
uniform sampler2D uImage;
layout(location = 0) out vec4 fragColor;
void main() { fragColor = texture(uImage, vUV); }
`;

/* ======================== Шейдерные хелперы ======================== */

struct AttribBinding { const(char)* name; GLuint loc; }

private GLuint compile_shader(GLenum type, const(char)* src) {
    GLuint s = glCreateShader(type);
    const(char)* src_ptr = src;
    glShaderSource(s, 1, &src_ptr, null);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char[512] log;
        glGetShaderInfoLog(s, log.length, null, log.ptr);
        fprintf(stderr, "[ui_low] Shader error: %s\n", log.ptr);
        exit(1);
    }
    return s;
}

private GLuint create_program(const(char)* vs, const(char)* fs,
                              const(AttribBinding)* b, int nb) {
    GLuint p = glCreateProgram();
    GLuint s1 = compile_shader(GL_VERTEX_SHADER, vs);
    GLuint s2 = compile_shader(GL_FRAGMENT_SHADER, fs);
    glAttachShader(p, s1);
    glAttachShader(p, s2);
    for (int i = 0; i < nb; i++)
        glBindAttribLocation(p, b[i].loc, b[i].name);
    glLinkProgram(p);
    GLint ok = 0;
    glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) {
        char[512] log;
        glGetProgramInfoLog(p, log.length, null, log.ptr);
        fprintf(stderr, "[ui_low] Link error: %s\n", log.ptr);
        exit(1);
    }
    glDeleteShader(s1);
    glDeleteShader(s2);
    return p;
}

/* ======================== Scratch ======================== */

extern(C) void ui_scratch_reset(UiLow* u) {
    u.scratch.vertex_count = 0;
    u.scratch.image_count  = 0;
}

extern(C) void ui_set_clip(UiLow* u, float x, float y, float w, float h) {
    if (!u) return;
    if (w <= 0.0f || h <= 0.0f) { u.clip_enabled = 0; return; }
    u.clip_enabled = 1;
    u.clip_x0 = x;
    u.clip_y0 = y;
    u.clip_x1 = x + w;
    u.clip_y1 = y + h;
}

extern(C) void ui_clear_clip(UiLow* u) {
    if (u) u.clip_enabled = 0;
}

extern(C) void ui_push_image(UiLow* u, const(ImageInstance)* img) {
    UiScratch* s = &u.scratch;
    if (s.image_count >= s.image_cap) {
        s.image_cap = s.image_cap ? s.image_cap * 2 : 4;
        s.images = cast(ImageInstance*)realloc(s.images,
                                               s.image_cap * ImageInstance.sizeof);
    }
    s.images[s.image_count++] = *img;
}

private void push_vertex(UiLow* u, UIVertex v) {
    UiScratch* s = &u.scratch;
    if (s.vertex_count >= s.vertex_cap) {
        s.vertex_cap = s.vertex_cap ? s.vertex_cap * 2 : 256;
        s.vertices = cast(UIVertex*)realloc(s.vertices,
                                            s.vertex_cap * UIVertex.sizeof);
    }
    s.vertices[s.vertex_count++] = v;
}

private void unpack_rgba(uint32_t c, ubyte* r, ubyte* g, ubyte* b, ubyte* a) {
    *r = cast(ubyte)((c >> 24) & 0xFF);
    *g = cast(ubyte)((c >> 16) & 0xFF);
    *b = cast(ubyte)((c >>  8) & 0xFF);
    *a = cast(ubyte)( c        & 0xFF);
}

private UIVertex mk_vert(UiLow* u, float x, float y, float uu, float v,
                         uint32_t color, float rw, float rh, float radius) {
    UIVertex vert;
    vert.pos[0] = x; vert.pos[1] = y;
    vert.uv[0] = uu; vert.uv[1] = v;
    unpack_rgba(color, &vert.color[0], &vert.color[1], &vert.color[2], &vert.color[3]);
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

/* 4 угла rect: (x,y),(x+w,y),(x+w,y+h),(x,y+h) -> 2 треугольника (6 вершин) */
extern(C) void pushRect(UiLow* u, float x, float y, float w, float h,
                        uint32_t color, float radius) {
    UIVertex q0 = mk_vert(u, x,     y,     -1.0f, -1.0f, color, w, h, radius);
    UIVertex q1 = mk_vert(u, x + w, y,      1.0f, -1.0f, color, w, h, radius);
    UIVertex q2 = mk_vert(u, x + w, y + h,  1.0f,  1.0f, color, w, h, radius);
    UIVertex q3 = mk_vert(u, x,     y + h, -1.0f,  1.0f, color, w, h, radius);
    push_vertex(u, q0); push_vertex(u, q1); push_vertex(u, q2);
    push_vertex(u, q0); push_vertex(u, q2); push_vertex(u, q3);
}

extern(C) void pushText(UiLow* u, ServerFontInfo* fi, const(char)* text,
                        float x, float y, float scale, uint32_t color) {
    float cursorX = x;
    const(char)* p = text;
    while (*p) {
        uint32_t cp = ui_next_utf8(&p);
        if (cp == '\n') { cursorX = x; y += fi.line_height * scale; continue; }
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid) {
            GlyphMetric* m = &fi.metrics[cp];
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

/* ======================== Текстовые утилиты ======================== */

extern(C) uint32_t ui_next_utf8(const(char)** str) {
    const(utf8proc_uint8_t)* s = cast(const(utf8proc_uint8_t)*)(*str);
    if (*s == 0) return 0;
    utf8proc_int32_t cp = 0;
    utf8proc_ssize_t n = utf8proc_iterate(s, -1, &cp);
    if (n <= 0) { *str = *str + 1; return '?'; }
    *str = *str + n;
    return cast(uint32_t)cp;
}

extern(C) float ui_measure_text(ServerFontInfo* fi, const(char)* text, float scale) {
    float w = 0;
    const(char)* p = text;
    while (*p) {
        uint32_t cp = ui_next_utf8(&p);
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid)
            w += fi.metrics[cp].xadvance * scale;
    }
    return w;
}

extern(C) void ui_truncate_text(ServerFontInfo* fi, const(char)* text, float scale,
                                float max_w, char* buf, size_t buf_size) {
    float acc = 0;
    size_t n = 0;
    const(char)* p = text;
    while (*p && n < buf_size - 4) {
        const(char)* save = p;
        uint32_t cp = ui_next_utf8(&p);
        float adv = 0;
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid)
            adv = fi.metrics[cp].xadvance * scale;
        if (acc + adv > max_w) {
            buf[n++] = '.'; buf[n++] = '.'; buf[n++] = '.';
            break;
        }
        size_t bytes = cast(size_t)(p - save);
        if (n + bytes >= buf_size - 1) break;
        memcpy(buf + n, save, bytes);
        n += bytes;
        acc += adv;
    }
    buf[n] = 0;
}

extern(C) void ui_pack_rgba(uint32_t c, uint8_t* r, uint8_t* g,
                            uint8_t* b, uint8_t* a) {
    *r = (c >> 24) & 0xFF;
    *g = (c >> 16) & 0xFF;
    *b = (c >>  8) & 0xFF;
    *a =  c        & 0xFF;
}

/* ======================== Init / Free ======================== */

extern(C) void ui_low_init(UiLow* u, const(UiCaps)* caps) {
    memset(u, 0, UiLow.sizeof);
    u.pDrawInstanced = caps.pDrawInstanced;
    u.pDivisor       = caps.pDivisor;
    u.pGenVAO        = caps.pGenVAO;
    u.pBindVAO       = caps.pBindVAO;
    u.pDeleteVAO     = caps.pDeleteVAO;
    u.instancing     = caps.instancing;
    u.has_vao        = caps.has_vao;

    AttribBinding[6] b_ui;
    b_ui[0].name = "aPos";      b_ui[0].loc = 0;
    b_ui[1].name = "aUV";       b_ui[1].loc = 1;
    b_ui[2].name = "aColor";    b_ui[2].loc = 2;
    b_ui[3].name = "aRectSize"; b_ui[3].loc = 3;
    b_ui[4].name = "aRadius";   b_ui[4].loc = 4;
    b_ui[5].name = "aClip";     b_ui[5].loc = 5;
    u.prog_ui = create_program(vs_ui_src.ptr, fs_ui_src.ptr, b_ui.ptr, 6);

    AttribBinding[2] b_img;
    b_img[0].name = "aQuadPos"; b_img[0].loc = 0;
    b_img[1].name = "aRect";    b_img[1].loc = 1;
    u.prog_img = create_program(vs_img_src.ptr, fs_img_src.ptr, b_img.ptr, 2);

    u.uUiScreen = glGetUniformLocation(u.prog_ui, "uScreen");
    u.uUiAtlas  = glGetUniformLocation(u.prog_ui, "uAtlas");
    u.uImgScreen = glGetUniformLocation(u.prog_img, "uScreen");

    static immutable float[8] quad = [0.0f,0.0f, 1.0f,0.0f, 0.0f,1.0f, 1.0f,1.0f];
    glGenBuffers(1, &u.quad_vbo);
    glBindBuffer(GL_ARRAY_BUFFER, u.quad_vbo);
    glBufferData(GL_ARRAY_BUFFER, quad.sizeof, quad.ptr, GL_STATIC_DRAW);

    glGenBuffers(1, &u.vbo_ui);
    glGenBuffers(1, &u.vbo_img);

    u.scratch.vertex_cap   = 4096;
    u.scratch.vertex_count = 0;
    u.scratch.vertices     = cast(UIVertex*)malloc(u.scratch.vertex_cap * UIVertex.sizeof);

    u.scratch.image_cap   = 8;
    u.scratch.image_count = 0;
    u.scratch.images      = cast(ImageInstance*)malloc(u.scratch.image_cap * ImageInstance.sizeof);

    u.ui_cap = u.scratch.vertex_cap * UIVertex.sizeof;
    glBindBuffer(GL_ARRAY_BUFFER, u.vbo_ui);
    glBufferData(GL_ARRAY_BUFFER, u.ui_cap, null, GL_STREAM_DRAW);

    u.img_cap = u.scratch.image_cap * ImageInstance.sizeof;
    glBindBuffer(GL_ARRAY_BUFFER, u.vbo_img);
    glBufferData(GL_ARRAY_BUFFER, u.img_cap, null, GL_STREAM_DRAW);

    /* VAO для UI (один VBO с interleaved UIVertex) */
    if (u.has_vao) {
        u.pGenVAO(1, &u.vao_ui);
        u.pBindVAO(u.vao_ui);
        glBindBuffer(GL_ARRAY_BUFFER, u.vbo_ui);
        GLsizei stride = cast(GLsizei)UIVertex.sizeof;
        glEnableVertexAttribArray(0); /* aPos */
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.pos.offsetof);
        glEnableVertexAttribArray(1); /* aUV */
        glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.uv.offsetof);
        glEnableVertexAttribArray(2); /* aColor (RGBA8 normalized) */
        glVertexAttribPointer(2, 4, GL_UNSIGNED_BYTE, GL_TRUE, stride, cast(const(void)*)UIVertex.color.offsetof);
        glEnableVertexAttribArray(3); /* aRectSize */
        glVertexAttribPointer(3, 2, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.rectSize.offsetof);
        glEnableVertexAttribArray(4); /* aRadius */
        glVertexAttribPointer(4, 1, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.radius.offsetof);
        glEnableVertexAttribArray(5); /* aClip */
        glVertexAttribPointer(5, 4, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.clip.offsetof);

        /* VAO для image (instanced quad) */
        u.pGenVAO(1, &u.vao_img);
        u.pBindVAO(u.vao_img);
        glBindBuffer(GL_ARRAY_BUFFER, u.quad_vbo);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * float.sizeof, cast(const(void)*)0);
        glBindBuffer(GL_ARRAY_BUFFER, u.vbo_img);
        glEnableVertexAttribArray(1);
        glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, cast(GLsizei)ImageInstance.sizeof, cast(const(void)*)0);
        if (u.instancing) u.pDivisor(1, 1);

        u.pBindVAO(0);
    }

    glGenTextures(1, &u.tex_atlas);
    glBindTexture(GL_TEXTURE_2D, u.tex_atlas);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    ubyte[4] white = [255, 255, 255, 255];
    glGenTextures(1, &u.white_tex);
    glBindTexture(GL_TEXTURE_2D, u.white_tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, white.ptr);
}

extern(C) void ui_low_free(UiLow* u) {
    if (u.vbo_ui) glDeleteBuffers(1, &u.vbo_ui);
    if (u.vbo_img) glDeleteBuffers(1, &u.vbo_img);
    if (u.quad_vbo) glDeleteBuffers(1, &u.quad_vbo);
    if (u.tex_atlas) glDeleteTextures(1, &u.tex_atlas);
    if (u.white_tex) glDeleteTextures(1, &u.white_tex);
    if (u.has_vao) {
        if (u.vao_ui) u.pDeleteVAO(1, &u.vao_ui);
        if (u.vao_img) u.pDeleteVAO(1, &u.vao_img);
    }
    if (u.scratch.vertices) free(u.scratch.vertices);
    if (u.scratch.images)   free(u.scratch.images);
    memset(u, 0, UiLow.sizeof);
}

extern(C) void ui_low_upload_font(UiLow* u, const(uint8_t)* rgba, uint32_t w, uint32_t h) {
    glBindTexture(GL_TEXTURE_2D, u.tex_atlas);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, cast(GLsizei)w, cast(GLsizei)h, 0,
                 GL_RGBA, GL_UNSIGNED_BYTE, cast(const(void)*)rgba);
}

extern(C) void ui_low_upload(UiLow* u) {
    size_t need_ui = cast(size_t)u.scratch.vertex_count * UIVertex.sizeof;
    if (need_ui > u.ui_cap) {
        while (u.ui_cap < need_ui) u.ui_cap *= 2;
        glBindBuffer(GL_ARRAY_BUFFER, u.vbo_ui);
        glBufferData(GL_ARRAY_BUFFER, u.ui_cap, null, GL_STREAM_DRAW);
    }
    if (need_ui > 0) {
        glBindBuffer(GL_ARRAY_BUFFER, u.vbo_ui);
        glBufferSubData(GL_ARRAY_BUFFER, 0, need_ui, cast(const(void)*)u.scratch.vertices);
    }

    size_t need_img = cast(size_t)u.scratch.image_count * ImageInstance.sizeof;
    if (need_img > u.img_cap) {
        while (u.img_cap < need_img) u.img_cap *= 2;
        glBindBuffer(GL_ARRAY_BUFFER, u.vbo_img);
        glBufferData(GL_ARRAY_BUFFER, u.img_cap, null, GL_STREAM_DRAW);
    }
    if (need_img > 0) {
        glBindBuffer(GL_ARRAY_BUFFER, u.vbo_img);
        glBufferSubData(GL_ARRAY_BUFFER, 0, need_img, cast(const(void)*)u.scratch.images);
    }
}

private void setup_ui_attrs(UiLow* u) {
    glBindBuffer(GL_ARRAY_BUFFER, u.vbo_ui);
    GLsizei stride = cast(GLsizei)UIVertex.sizeof;
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.pos.offsetof);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.uv.offsetof);
    glEnableVertexAttribArray(2);
    glVertexAttribPointer(2, 4, GL_UNSIGNED_BYTE, GL_TRUE, stride, cast(const(void)*)UIVertex.color.offsetof);
    glEnableVertexAttribArray(3);
    glVertexAttribPointer(3, 2, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.rectSize.offsetof);
    glEnableVertexAttribArray(4);
    glVertexAttribPointer(4, 1, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.radius.offsetof);
    glEnableVertexAttribArray(5);
    glVertexAttribPointer(5, 4, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.clip.offsetof);
}

extern(C) void ui_low_draw(UiLow* u, uint32_t screen_w, uint32_t screen_h, GLuint img_tex) {
    u.screen_w = screen_w;
    u.screen_h = screen_h;
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    /* Unified rect + glyph */
    if (u.scratch.vertex_count > 0) {
        glUseProgram(u.prog_ui);
        glUniform2f(u.uUiScreen, cast(float)u.screen_w, cast(float)u.screen_h);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, u.tex_atlas);
        glUniform1i(u.uUiAtlas, 0);
        if (u.has_vao) u.pBindVAO(u.vao_ui);
        else setup_ui_attrs(u);
        glDrawArrays(GL_TRIANGLES, 0, cast(GLsizei)u.scratch.vertex_count);
    }

    /* Images */
    if (u.scratch.image_count > 0 && u.instancing) {
        glUseProgram(u.prog_img);
        glUniform2f(u.uImgScreen, cast(float)u.screen_w, cast(float)u.screen_h);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, img_tex ? img_tex : u.white_tex);
        if (u.has_vao) u.pBindVAO(u.vao_img);
        else {
            glBindBuffer(GL_ARRAY_BUFFER, u.quad_vbo);
            glEnableVertexAttribArray(0);
            glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * float.sizeof, cast(const(void)*)0);
            glBindBuffer(GL_ARRAY_BUFFER, u.vbo_img);
            glEnableVertexAttribArray(1);
            glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, cast(GLsizei)ImageInstance.sizeof, cast(const(void)*)0);
            u.pDivisor(1, 1);
        }
        u.pDrawInstanced(GL_TRIANGLE_STRIP, 0, 4, cast(GLsizei)u.scratch.image_count);
        if (u.instancing) u.pDivisor(1, 0);
    }

    if (u.has_vao) u.pBindVAO(0);
    glDisable(GL_BLEND);
}
