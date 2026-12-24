/* gfx/renderer.d — GLES 3.0: шейдеры, буферы, текстуры, upload/draw.
 * Не знает о виджетах и сцене: получает готовый UiCanvas из ui_core. */

module gfx.renderer;

import cimports;
import ui_core.canvas;

/* ======================== Шейдеры GLSL ES 3.00 ======================== */

private immutable string vs_ui_src = `#version 300 es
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

private immutable string fs_ui_src = `#version 300 es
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
    if (vRectSize.x <= 0.0 && vRectSize.y <= 0.0) {
        float a = texture(uAtlas, vUV).a;
        fragColor = vec4(vColor.rgb, vColor.a * a);
        return;
    }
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

private immutable string vs_img_src = `#version 300 es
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

private immutable string fs_img_src = `#version 300 es
precision mediump float;
in vec2 vUV;
uniform sampler2D uImage;
layout(location = 0) out vec4 fragColor;
void main() { fragColor = texture(uImage, vUV); }
`;

/* ======================== Шейдерные хелперы ======================== */

private struct AttribBinding { const(char)* name; GLuint loc; }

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
        fprintf(stderr, "[gfx] Shader error: %s\n", log.ptr);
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
        fprintf(stderr, "[gfx] Link error: %s\n", log.ptr);
        exit(1);
    }
    glDeleteShader(s1);
    glDeleteShader(s2);
    return p;
}

/* ======================== Renderer ======================== */

alias PFN_DrawInstanced = void function(GLenum, GLint, GLsizei, GLsizei);
alias PFN_AttribDivisor = void function(GLuint, GLuint);
alias PFN_GenVertexArrays = void function(GLsizei, GLuint*);
alias PFN_BindVertexArray = void function(GLuint);
alias PFN_DeleteVertexArrays = void function(GLsizei, const(GLuint)*);

struct UiCaps {
    PFN_DrawInstanced      pDrawInstanced;
    PFN_AttribDivisor      pDivisor;
    PFN_GenVertexArrays    pGenVAO;
    PFN_BindVertexArray    pBindVAO;
    PFN_DeleteVertexArrays pDeleteVAO;
    int instancing;
    int has_vao;
}

struct GfxRenderer {
    GLuint prog_ui, prog_img;
    GLint  uUiScreen, uUiAtlas, uImgScreen;

    GLuint vbo_ui, vbo_img;
    GLuint vao_ui, vao_img;
    GLuint quad_vbo;
    GLuint tex_atlas;
    size_t ui_cap, img_cap;
    GLuint white_tex;

    PFN_DrawInstanced      pDrawInstanced;
    PFN_AttribDivisor      pDivisor;
    PFN_GenVertexArrays    pGenVAO;
    PFN_BindVertexArray    pBindVAO;
    PFN_DeleteVertexArrays pDeleteVAO;
    int instancing;
    int has_vao;
}

void gfx_init(GfxRenderer* g, const(UiCaps)* caps) {
    memset(g, 0, GfxRenderer.sizeof);
    g.pDrawInstanced = caps.pDrawInstanced;
    g.pDivisor       = caps.pDivisor;
    g.pGenVAO        = caps.pGenVAO;
    g.pBindVAO       = caps.pBindVAO;
    g.pDeleteVAO     = caps.pDeleteVAO;
    g.instancing     = caps.instancing;
    g.has_vao        = caps.has_vao;

    AttribBinding[6] b_ui;
    b_ui[0].name = "aPos";      b_ui[0].loc = 0;
    b_ui[1].name = "aUV";       b_ui[1].loc = 1;
    b_ui[2].name = "aColor";    b_ui[2].loc = 2;
    b_ui[3].name = "aRectSize"; b_ui[3].loc = 3;
    b_ui[4].name = "aRadius";   b_ui[4].loc = 4;
    b_ui[5].name = "aClip";     b_ui[5].loc = 5;
    g.prog_ui = create_program(vs_ui_src.ptr, fs_ui_src.ptr, b_ui.ptr, 6);

    AttribBinding[2] b_img;
    b_img[0].name = "aQuadPos"; b_img[0].loc = 0;
    b_img[1].name = "aRect";    b_img[1].loc = 1;
    g.prog_img = create_program(vs_img_src.ptr, fs_img_src.ptr, b_img.ptr, 2);

    g.uUiScreen  = glGetUniformLocation(g.prog_ui, "uScreen");
    g.uUiAtlas   = glGetUniformLocation(g.prog_ui, "uAtlas");
    g.uImgScreen = glGetUniformLocation(g.prog_img, "uScreen");

    static immutable float[8] quad = [0.0f,0.0f, 1.0f,0.0f, 0.0f,1.0f, 1.0f,1.0f];
    glGenBuffers(1, &g.quad_vbo);
    glBindBuffer(GL_ARRAY_BUFFER, g.quad_vbo);
    glBufferData(GL_ARRAY_BUFFER, quad.sizeof, quad.ptr, GL_STATIC_DRAW);

    glGenBuffers(1, &g.vbo_ui);
    glGenBuffers(1, &g.vbo_img);

    g.ui_cap = 4096 * UIVertex.sizeof;
    glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
    glBufferData(GL_ARRAY_BUFFER, g.ui_cap, null, GL_STREAM_DRAW);

    g.img_cap = 8 * ImageWidget.sizeof;
    glBindBuffer(GL_ARRAY_BUFFER, g.vbo_img);
    glBufferData(GL_ARRAY_BUFFER, g.img_cap, null, GL_STREAM_DRAW);

    if (g.has_vao) {
        g.pGenVAO(1, &g.vao_ui);
        g.pBindVAO(g.vao_ui);
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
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

        g.pGenVAO(1, &g.vao_img);
        g.pBindVAO(g.vao_img);
        glBindBuffer(GL_ARRAY_BUFFER, g.quad_vbo);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * float.sizeof, cast(const(void)*)0);
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_img);
        glEnableVertexAttribArray(1);
        glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, cast(GLsizei)ImageWidget.sizeof, cast(const(void)*)0);
        if (g.instancing) g.pDivisor(1, 1);
        g.pBindVAO(0);
    }

    glGenTextures(1, &g.tex_atlas);
    glBindTexture(GL_TEXTURE_2D, g.tex_atlas);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    ubyte[4] white = [255, 255, 255, 255];
    glGenTextures(1, &g.white_tex);
    glBindTexture(GL_TEXTURE_2D, g.white_tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, white.ptr);
}

void gfx_free(GfxRenderer* g) {
    if (g.vbo_ui) glDeleteBuffers(1, &g.vbo_ui);
    if (g.vbo_img) glDeleteBuffers(1, &g.vbo_img);
    if (g.quad_vbo) glDeleteBuffers(1, &g.quad_vbo);
    if (g.tex_atlas) glDeleteTextures(1, &g.tex_atlas);
    if (g.white_tex) glDeleteTextures(1, &g.white_tex);
    if (g.has_vao) {
        if (g.vao_ui) g.pDeleteVAO(1, &g.vao_ui);
        if (g.vao_img) g.pDeleteVAO(1, &g.vao_img);
    }
    memset(g, 0, GfxRenderer.sizeof);
}

void gfx_upload_font(GfxRenderer* g, const(uint8_t)* rgba, uint32_t w, uint32_t h) {
    glBindTexture(GL_TEXTURE_2D, g.tex_atlas);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, cast(GLsizei)w, cast(GLsizei)h, 0,
                 GL_RGBA, GL_UNSIGNED_BYTE, cast(const(void)*)rgba);
}

void gfx_upload(GfxRenderer* g, const(UiCanvas)* c) {
    size_t need_ui = cast(size_t)c.vertex_count * UIVertex.sizeof;
    if (need_ui > g.ui_cap) {
        while (g.ui_cap < need_ui) g.ui_cap *= 2;
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
        glBufferData(GL_ARRAY_BUFFER, g.ui_cap, null, GL_STREAM_DRAW);
    }
    if (need_ui > 0) {
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
        glBufferSubData(GL_ARRAY_BUFFER, 0, need_ui, cast(const(void)*)c.vertices);
    }

    size_t need_img = cast(size_t)c.image_count * ImageWidget.sizeof;
    if (need_img > g.img_cap) {
        while (g.img_cap < need_img) g.img_cap *= 2;
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_img);
        glBufferData(GL_ARRAY_BUFFER, g.img_cap, null, GL_STREAM_DRAW);
    }
    if (need_img > 0) {
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_img);
        glBufferSubData(GL_ARRAY_BUFFER, 0, need_img, cast(const(void)*)c.images);
    }
}

private void setup_ui_attrs(GfxRenderer* g) {
    glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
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

void gfx_draw(GfxRenderer* g, const(UiCanvas)* c,
              uint32_t screen_w, uint32_t screen_h, GLuint img_tex) {
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    if (c.vertex_count > 0) {
        glUseProgram(g.prog_ui);
        glUniform2f(g.uUiScreen, cast(float)screen_w, cast(float)screen_h);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, g.tex_atlas);
        glUniform1i(g.uUiAtlas, 0);
        if (g.has_vao) g.pBindVAO(g.vao_ui);
        else setup_ui_attrs(g);
        glDrawArrays(GL_TRIANGLES, 0, cast(GLsizei)c.vertex_count);
    }

    if (c.image_count > 0 && g.instancing) {
        glUseProgram(g.prog_img);
        glUniform2f(g.uImgScreen, cast(float)screen_w, cast(float)screen_h);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, img_tex ? img_tex : g.white_tex);
        if (g.has_vao) g.pBindVAO(g.vao_img);
        else {
            glBindBuffer(GL_ARRAY_BUFFER, g.quad_vbo);
            glEnableVertexAttribArray(0);
            glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * float.sizeof, cast(const(void)*)0);
            glBindBuffer(GL_ARRAY_BUFFER, g.vbo_img);
            glEnableVertexAttribArray(1);
            glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, cast(GLsizei)ImageWidget.sizeof, cast(const(void)*)0);
            g.pDivisor(1, 1);
        }
        g.pDrawInstanced(GL_TRIANGLE_STRIP, 0, 4, cast(GLsizei)c.image_count);
        if (g.instancing) g.pDivisor(1, 0);
    }

    if (g.has_vao) g.pBindVAO(0);
    glDisable(GL_BLEND);
}
