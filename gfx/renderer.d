/* gfx/renderer.d — OpenGL ES 2.0 рендерер: шейдеры, VBO, текстуры.
 * Не знает о виджетах и сцене: получает готовый UiCanvas из ui_core.
 */

module gfx.renderer;

import cimports;
import ui_core.canvas;

/* ======================== Шейдеры GLSL ES 1.00 (GLES2) ======================== */
/* Одинаково на Android и на десктопе: OpenGL ES 2.0 / GLSL 100. */
private enum string SHADER_HEADER = "#version 100\nprecision highp float;\n";
private enum string SHADER_HEADER_FS = "#version 100\nprecision mediump float;\n";

private immutable string vs_ui_src = SHADER_HEADER ~ q{
attribute vec2 aPos;
attribute vec2 aUV;
attribute vec4 aColor;
attribute vec2 aRectSize;
attribute float aRadius;
attribute vec4 aClip;
uniform vec2 uScreen;
varying vec2 vUV;
varying vec4 vColor;
varying vec2 vRectSize;
varying float vRadius;
varying vec2 vScreenPos;
varying vec4 vClip;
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
};

private immutable string fs_ui_src = SHADER_HEADER_FS ~ q{
varying vec2 vUV;
varying vec4 vColor;
varying vec2 vRectSize;
varying float vRadius;
varying vec2 vScreenPos;
varying vec4 vClip;
uniform sampler2D uAtlas;
float sd_rounded_box(vec2 p, vec2 hs, float r) {
    vec2 q = abs(p) - hs + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void main() {
    if (vScreenPos.x < vClip.x || vScreenPos.x > vClip.z ||
        vScreenPos.y < vClip.y || vScreenPos.y > vClip.w) {
        discard;
    }
    if (vRectSize.x <= 0.0 && vRectSize.y <= 0.0) {
        float a = texture2D(uAtlas, vUV).a;
        gl_FragColor = vec4(vColor.rgb, vColor.a * a);
        return;
    }
    vec2 hs = vRectSize * 0.5;
    vec2 p = vUV * hs;
    float r = min(vRadius, min(hs.x, hs.y));
    float d = sd_rounded_box(p, hs, r);
    float aa = 1.0;
    float fill = 1.0 - smoothstep(-aa, aa, d);
    gl_FragColor = vec4(vColor.rgb, vColor.a * fill);
}
};

private immutable string vs_img_src = SHADER_HEADER ~ q{
attribute vec2 aQuadPos;
attribute vec4 aRect;
uniform vec2 uScreen;
varying vec2 vUV;
void main() {
    vec2 px = aRect.xy + aQuadPos * aRect.zw;
    vec2 ndc = (px / uScreen) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    vUV = aQuadPos;
}
};

private immutable string fs_img_src = SHADER_HEADER_FS ~ q{
varying vec2 vUV;
uniform sampler2D uImage;
void main() { gl_FragColor = texture2D(uImage, vUV); }
};

__gshared immutable float[] quad_pos = [0.0f,0.0f, 1.0f,0.0f,
                                        0.0f,1.0f, 1.0f,1.0f];

/* ======================== Шейдерные хелперы ======================== */

private struct AttribBinding { const(char)* name; GLint loc; }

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

struct GfxRenderer {
    GLuint prog_ui, prog_img;
    GLint  uUiScreen, uUiAtlas, uImgScreen;

    GLuint vbo_ui;
    size_t ui_cap;
    GLuint tex_atlas;
    GLuint white_tex;
};

void gfx_init(GfxRenderer* g) {
    memset(g, 0, GfxRenderer.sizeof);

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
    g.uImgScreen = glGetUniformLocation(g.prog_img, "uImgScreen");

    glGenBuffers(1, &g.vbo_ui);
    glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
    g.ui_cap = 4096 * UIVertex.sizeof;
    glBufferData(GL_ARRAY_BUFFER, g.ui_cap, null, GL_STATIC_DRAW);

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

    glGenTextures(1, &g.tex_atlas);
    glBindTexture(GL_TEXTURE_2D, g.tex_atlas);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

    ubyte[4] white = [255, 255, 255, 255];
    glGenTextures(1, &g.white_tex);
    glBindTexture(GL_TEXTURE_2D, g.white_tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0,
                 GL_RGBA, GL_UNSIGNED_BYTE, white.ptr);
}

void gfx_free(GfxRenderer* g) {
    if (g.vbo_ui) glDeleteBuffers(1, &g.vbo_ui);
    if (g.tex_atlas) glDeleteTextures(1, &g.tex_atlas);
    if (g.white_tex) glDeleteTextures(1, &g.white_tex);
    memset(g, 0, GfxRenderer.sizeof);
}

void gfx_upload_font(GfxRenderer* g, const(uint8_t)* rgba, uint32_t w, uint32_t h) {
    glBindTexture(GL_TEXTURE_2D, g.tex_atlas);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, cast(GLsizei)w, cast(GLsizei)h, 0,
                 GL_RGBA, GL_UNSIGNED_BYTE, rgba);
}

void gfx_upload(GfxRenderer* g, const(UiCanvas)* c) {
    size_t need_ui = cast(size_t)c.vertex_count * UIVertex.sizeof;
    if (need_ui > g.ui_cap) {
        while (g.ui_cap < need_ui) g.ui_cap *= 2;
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
        glBufferData(GL_ARRAY_BUFFER, g.ui_cap, null, GL_STATIC_DRAW);
    }
    if (need_ui > 0) {
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
        glBufferSubData(GL_ARRAY_BUFFER, 0, need_ui, c.vertices);
    }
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
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
        glDrawArrays(GL_TRIANGLES, 0, cast(GLsizei)c.vertex_count);
    }

    if (c.image_count > 0) {
        glUseProgram(g.prog_img);
        glUniform2f(g.uImgScreen, cast(float)screen_w, cast(float)screen_h);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, img_tex ? img_tex : g.white_tex);
        glUniform1i(g.uImgScreen, 0);
        for (uint i = 0; i < c.image_count; i++) {
            const(ImageWidget)* img = &c.images[i];
            glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 8,
                                   quad_pos.ptr);
            glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, 0,
                                   img);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }
    }

    glDisable(GL_BLEND);
}
