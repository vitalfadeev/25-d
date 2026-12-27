/* gfx/renderer.d — OpenGL ES 2.0 рендерер: шейдеры, VBO, текстуры.
 * Не знает о виджетах и сцене: получает готовый UiCanvas из ui_core.
 */

module gfx.renderer;

import cimports;
import ui_core.canvas;

/* ======================== Шейдеры GLSL ES 1.00 (GLES2) ======================== */
/* Одинаково на Android и на десктопе: OpenGL ES 2.0 / GLSL 100. */
private enum string SHADER_HEADER = "#version 100\nprecision highp float;\n";
private enum string SHADER_HEADER_FS =
    "#version 100\n" ~
    "#ifdef GL_FRAGMENT_PRECISION_HIGH\n" ~
    "precision highp float;\n" ~
    "#else\n" ~
    "precision mediump float;\n" ~
    "#endif\n";

/* Общая палитра ListView для вершинного и фрагментного шейдеров. */
private enum string SHADER_LV_PALETTE = q{
uniform vec4 uLvBg;
uniform vec4 uLvFg;
uniform vec4 uLvSelectedFg;
uniform vec4 uLvRowEven;
uniform vec4 uLvRowOdd;
uniform vec4 uLvPlateBorder;
uniform vec4 uLvPlateBg;
uniform vec4 uLvGlossTop;
uniform vec4 uLvGlossBottom;
uniform vec4 uLvStyle; /* x=row_h, y=corner, z=border */
};

/* Палитра Button передаётся только в вершинный шейдер. */
private enum string SHADER_BTN_PALETTE = q{
uniform vec4 uBtnBg[4];
uniform vec4 uBtnOuter[4];
};

/* Палитра Textline: цвета выбираются в VS, геометрия рамки — в FS. */
private enum string SHADER_TL_PALETTE = q{
uniform vec4 uTlBg;
uniform vec4 uTlBorder;
uniform vec4 uTlBorderFocus;
uniform vec4 uTlStyle; /* x=border_width, y=corner */
};

private immutable string vs_ui_src = SHADER_HEADER ~ SHADER_LV_PALETTE ~
                                    SHADER_BTN_PALETTE ~
                                    SHADER_TL_PALETTE ~ q{
attribute vec2 aPos;
attribute vec2 aUV;
attribute vec4 aColor;
attribute vec2 aRectSize;
attribute float aRadius;
attribute vec4 aClip;
attribute vec4 aMeta; /* x=type, y=id, z=sub */
uniform vec2 uScreen;
uniform vec4 uLvRect[8];  /* x,y,w,h */
uniform vec4 uLvState[8]; /* visual, base_visual, selected, item_count */
uniform vec4 uBtnRect[8];  /* x,y,w,h */
uniform vec4 uBtnState[8]; /* role, gloss_top, gloss_bottom, unused */
varying vec2 vUV;
varying vec4 vColor;
varying vec2 vRectSize;
varying float vRadius;
varying vec2 vScreenPos;
varying vec4 vClip;
varying float vPanelMode;
varying vec2 vPanelOrigin;
varying vec2 vPanelParam;
varying vec4 vPanelEdge;

vec4 lv_rect(float id) {
    if (id < 0.5) return uLvRect[0];
    if (id < 1.5) return uLvRect[1];
    if (id < 2.5) return uLvRect[2];
    if (id < 3.5) return uLvRect[3];
    if (id < 4.5) return uLvRect[4];
    if (id < 5.5) return uLvRect[5];
    if (id < 6.5) return uLvRect[6];
    return uLvRect[7];
}
vec4 lv_state(float id) {
    if (id < 0.5) return uLvState[0];
    if (id < 1.5) return uLvState[1];
    if (id < 2.5) return uLvState[2];
    if (id < 3.5) return uLvState[3];
    if (id < 4.5) return uLvState[4];
    if (id < 5.5) return uLvState[5];
    if (id < 6.5) return uLvState[6];
    return uLvState[7];
}
vec4 btn_rect(float id) {
    if (id < 0.5) return uBtnRect[0];
    if (id < 1.5) return uBtnRect[1];
    if (id < 2.5) return uBtnRect[2];
    if (id < 3.5) return uBtnRect[3];
    if (id < 4.5) return uBtnRect[4];
    if (id < 5.5) return uBtnRect[5];
    if (id < 6.5) return uBtnRect[6];
    return uBtnRect[7];
}
vec4 btn_state(float id) {
    if (id < 0.5) return uBtnState[0];
    if (id < 1.5) return uBtnState[1];
    if (id < 2.5) return uBtnState[2];
    if (id < 3.5) return uBtnState[3];
    if (id < 4.5) return uBtnState[4];
    if (id < 5.5) return uBtnState[5];
    if (id < 6.5) return uBtnState[6];
    return uBtnState[7];
}
vec4 btn_bg(float role) {
    if (role < 0.5) return uBtnBg[0];
    if (role < 1.5) return uBtnBg[1];
    if (role < 2.5) return uBtnBg[2];
    return uBtnBg[3];
}
vec4 btn_outer(float role) {
    if (role < 0.5) return uBtnOuter[0];
    if (role < 1.5) return uBtnOuter[1];
    if (role < 2.5) return uBtnOuter[2];
    return uBtnOuter[3];
}
void main() {
    vec2 p = aPos;
    vec4 col = aColor;
    vPanelMode = 0.0;
    vPanelOrigin = vec2(0.0);
    vPanelParam = vec2(0.0);
    vPanelEdge = vec4(0.0);
    if (aMeta.x > 3.5) {
        vPanelMode = 4.0;
    } else if (aMeta.x > 2.5) {
        if (aMeta.z < -0.5) {
            vPanelMode = 3.0;
            col = uTlBg;
            vPanelEdge = aMeta.y > 0.5 ? uTlBorderFocus : uTlBorder;
        }
    } else if (aMeta.x > 1.5) {
        if (aMeta.z < -0.5) {
            vec4 rect = btn_rect(aMeta.y);
            vec4 st = btn_state(aMeta.y);
            float role = st.x;
            vPanelMode = 2.0;
            vPanelOrigin = rect.xy;
            vPanelParam = vec2(st.y, st.z);
            col = btn_bg(role);
            vPanelEdge = btn_outer(role);
        }
    } else if (aMeta.x > 0.5) {
        vec4 rect = lv_rect(aMeta.y);
        vec4 st = lv_state(aMeta.y);
        if (aMeta.z >= 0.0) {
            float row_h = uLvStyle.x;
            float visual = st.x;
            float base_visual = st.y;
            p.y += (base_visual - visual) * row_h;
            float center_top = rect.y + (rect.w - row_h) * 0.5;
            float center_y = rect.y + rect.w * 0.5;
            float row_center = center_top + (aMeta.z - visual + 0.5) * row_h;
            float span = rect.w * 0.5;
            float t = span > 0.0 ? abs(row_center - center_y) / span : 0.0;
            t = clamp(t, 0.0, 1.0);
            if (aMeta.z == st.z) {
                col = uLvSelectedFg;
            } else {
                col = vec4(mix(uLvFg.rgb, uLvBg.rgb, t), uLvBg.a);
            }
        } else {
            vPanelMode = 1.0;
            vPanelOrigin = rect.xy;
            vPanelParam = vec2(st.x, st.w);
        }
    }
    vec2 ndc = (p / uScreen) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    vUV = aUV;
    vColor = col;
    vRectSize = aRectSize;
    vRadius = aRadius;
    vScreenPos = p;
    vClip = aClip;
}
};

private immutable string fs_ui_src = SHADER_HEADER_FS ~ SHADER_LV_PALETTE ~
                                     SHADER_TL_PALETTE ~ q{
varying vec2 vUV;
varying vec4 vColor;
varying vec2 vRectSize;
varying float vRadius;
varying vec2 vScreenPos;
varying vec4 vClip;
varying float vPanelMode;
varying vec2 vPanelOrigin;
varying vec2 vPanelParam;
varying vec4 vPanelEdge;
uniform sampler2D uAtlas;
uniform sampler2D uImage;
float sd_rounded_box(vec2 p, vec2 hs, float r) {
    vec2 q = abs(p) - hs + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
float rounded_coverage(vec2 p, vec2 center, vec2 hs, float r) {
    float rr = min(r, min(hs.x, hs.y));
    float d = sd_rounded_box(p - center, hs, rr);
    return 1.0 - smoothstep(-1.0, 1.0, d);
}
vec4 over_premul(vec4 dst, vec4 color, float coverage) {
    float a = color.a * coverage;
    return vec4(color.rgb * a + dst.rgb * (1.0 - a),
                a + dst.a * (1.0 - a));
}
vec4 render_listview_panel() {
    vec2 size = vRectSize;
    vec2 local = vScreenPos - vPanelOrigin;
    vec2 hs = size * 0.5;
    float row_h = uLvStyle.x;
    float border = uLvStyle.z;
    float cov = rounded_coverage(local, hs, hs, uLvStyle.y);
    vec4 acc = over_premul(vec4(0.0), uLvBg, cov);

    bool inside = local.x >= border && local.x <= size.x - border &&
                  local.y >= border && local.y <= size.y - border;
    if (inside) {
        float center_top = (size.y - row_h) * 0.5;
        float visual = vPanelParam.x;
        float item_count = vPanelParam.y;
        float rowf = floor((local.y - center_top) / row_h + visual);
        if (rowf >= 0.0 && rowf < item_count) {
            float parity = mod(rowf, 2.0);
            vec4 stripe = uLvRowEven;
            if (parity < 0.5) stripe = uLvRowOdd;
            acc = over_premul(acc, stripe, 1.0);
        }

        float row_r = max(uLvStyle.y - border, 0.0);
        float plate_w = size.x - 2.0 * border;
        vec2 plate_c = vec2(size.x * 0.5, center_top + row_h * 0.5);
        cov = rounded_coverage(local, plate_c,
                               vec2(plate_w * 0.5, row_h * 0.5), row_r);
        acc = over_premul(acc, uLvPlateBorder, cov);

        float bw = 2.0;
        float bx = border + bw;
        float by = center_top + bw;
        float bwid = plate_w - 2.0 * bw;
        float bhei = row_h - 2.0 * bw;
        float br = max(row_r - bw, 0.0);
        if (bwid > 0.0 && bhei > 0.0) {
            cov = rounded_coverage(local,
                                   vec2(bx + bwid * 0.5, by + bhei * 0.5),
                                   vec2(bwid * 0.5, bhei * 0.5), br);
            acc = over_premul(acc, uLvPlateBg, cov);

            float hl_pad = 2.0;
            float hl_r = max(br - hl_pad, 0.0);
            float hl_w = bwid - 2.0 * hl_pad;
            float hl_h = bhei * 0.48;
            if (hl_w > 0.0 && hl_h > 0.0) {
                cov = rounded_coverage(local,
                                       vec2(bx + hl_pad + hl_w * 0.5,
                                            by + hl_pad + hl_h * 0.5),
                                       vec2(hl_w * 0.5, hl_h * 0.5), hl_r);
                acc = over_premul(acc, uLvGlossTop, cov);
            }
            float hl2_h = bhei * 0.22;
            if (hl_w > 0.0 && hl2_h > 0.0) {
                cov = rounded_coverage(local,
                                       vec2(bx + hl_pad + hl_w * 0.5,
                                            by + bhei - hl2_h - hl_pad + hl2_h * 0.5),
                                       vec2(hl_w * 0.5, hl2_h * 0.5), hl_r);
                acc = over_premul(acc, uLvGlossBottom, cov);
            }
        }
    }
    if (acc.a > 0.0) return vec4(acc.rgb / acc.a, acc.a);
    return vec4(0.0);
}
vec4 render_button_panel() {
    vec2 size = vRectSize;
    vec2 local = vScreenPos - vPanelOrigin;
    vec2 hs = size * 0.5;
    float radius = min(hs.x, hs.y);

    vec4 acc = over_premul(vec4(0.0), vPanelEdge,
                           rounded_coverage(local, hs, hs, radius));

    float ix = 2.0;
    float iy = 2.0;
    float iw = size.x - 4.0;
    float ih = size.y - 4.0;
    float ir1 = max(radius - 2.0, 0.0);
    if (iw > 0.0 && ih > 0.0) {
        float cov = rounded_coverage(local,
                                     vec2(ix + iw * 0.5, iy + ih * 0.5),
                                     vec2(iw * 0.5, ih * 0.5), ir1);
        acc = over_premul(acc, vec4(1.0), cov);

        float bw = 2.0;
        float fx = ix + bw;
        float fy = iy + bw;
        float fw = iw - 2.0 * bw;
        float fh = ih - 2.0 * bw;
        float ir2 = max(ir1 - bw, 0.0);
        if (fw > 0.0 && fh > 0.0) {
            cov = rounded_coverage(local,
                                   vec2(fx + fw * 0.5, fy + fh * 0.5),
                                   vec2(fw * 0.5, fh * 0.5), ir2);
            acc = over_premul(acc, vColor, cov);

            float hl_pad = 2.0;
            float hl_w = fw - 2.0 * hl_pad;
            float hl_r = max(ir2 - hl_pad, 0.0);
            if (hl_w > 0.0) {
                float hl_h = fh * 0.48;
                if (hl_h > 0.0) {
                    cov = rounded_coverage(local,
                                           vec2(fx + hl_pad + hl_w * 0.5,
                                                fy + hl_pad + hl_h * 0.5),
                                           vec2(hl_w * 0.5, hl_h * 0.5), hl_r);
                    acc = over_premul(acc,
                                      vec4(1.0, 1.0, 1.0, vPanelParam.x), cov);
                }
                float hl2_h = fh * 0.22;
                if (hl2_h > 0.0) {
                    cov = rounded_coverage(local,
                                           vec2(fx + hl_pad + hl_w * 0.5,
                                                fy + fh - hl2_h - hl_pad + hl2_h * 0.5),
                                           vec2(hl_w * 0.5, hl2_h * 0.5), hl_r);
                    acc = over_premul(acc,
                                      vec4(1.0, 1.0, 1.0, vPanelParam.y), cov);
                }
            }
        }
    }
    if (acc.a > 0.0) return vec4(acc.rgb / acc.a, acc.a);
    return vec4(0.0);
}
vec4 render_textline_panel() {
    vec2 size = vRectSize;
    vec2 local = (vUV * 0.5 + 0.5) * size;
    vec2 hs = size * 0.5;
    float border = uTlStyle.x;
    float corner = uTlStyle.y;

    vec4 acc = over_premul(vec4(0.0), vPanelEdge,
                           rounded_coverage(local, hs, hs, corner));
    float iw = size.x - 2.0 * border;
    float ih = size.y - 2.0 * border;
    if (iw > 0.0 && ih > 0.0) {
        float cov = rounded_coverage(local,
                                     vec2(border + iw * 0.5, border + ih * 0.5),
                                     vec2(iw * 0.5, ih * 0.5), corner);
        acc = over_premul(acc, vColor, cov);
    }
    if (acc.a > 0.0) return vec4(acc.rgb / acc.a, acc.a);
    return vec4(0.0);
}
void main() {
    if (vScreenPos.x < vClip.x || vScreenPos.x > vClip.z ||
        vScreenPos.y < vClip.y || vScreenPos.y > vClip.w) {
        discard;
    }
    if (vPanelMode > 3.5) {
        gl_FragColor = texture2D(uImage, vUV) * vColor;
        return;
    }
    if (vPanelMode > 2.5) {
        gl_FragColor = render_textline_panel();
        return;
    }
    if (vPanelMode > 1.5) {
        gl_FragColor = render_button_panel();
        return;
    }
    if (vPanelMode > 0.5) {
        gl_FragColor = render_listview_panel();
        return;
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
    GLuint prog_ui;
    GLint  uUiScreen, uUiAtlas, uUiImage;

    GLint uLvRect, uLvState, uLvStyle;
    GLint uLvBg, uLvFg, uLvSelectedFg, uLvRowEven, uLvRowOdd;
    GLint uLvPlateBorder, uLvPlateBg, uLvGlossTop, uLvGlossBottom;
    GLint uBtnRect, uBtnState, uBtnBg, uBtnOuter;
    GLint uTlStyle, uTlBg, uTlBorder, uTlBorderFocus;

    GLuint vbo_ui;
    size_t ui_cap;
    GLuint tex_atlas;
    GLuint white_tex;
};

void gfx_init(GfxRenderer* g) {
    memset(g, 0, GfxRenderer.sizeof);

    AttribBinding[7] b_ui;
    b_ui[0].name = "aPos";      b_ui[0].loc = 0;
    b_ui[1].name = "aUV";       b_ui[1].loc = 1;
    b_ui[2].name = "aColor";    b_ui[2].loc = 2;
    b_ui[3].name = "aRectSize"; b_ui[3].loc = 3;
    b_ui[4].name = "aRadius";   b_ui[4].loc = 4;
    b_ui[5].name = "aClip";     b_ui[5].loc = 5;
    b_ui[6].name = "aMeta";     b_ui[6].loc = 6;
    g.prog_ui = create_program(vs_ui_src.ptr, fs_ui_src.ptr, b_ui.ptr, 7);

    g.uUiScreen  = glGetUniformLocation(g.prog_ui, "uScreen");
    g.uUiAtlas   = glGetUniformLocation(g.prog_ui, "uAtlas");
    g.uUiImage   = glGetUniformLocation(g.prog_ui, "uImage");

    g.uLvRect  = glGetUniformLocation(g.prog_ui, "uLvRect[0]");
    g.uLvState = glGetUniformLocation(g.prog_ui, "uLvState[0]");
    g.uLvStyle = glGetUniformLocation(g.prog_ui, "uLvStyle");
    g.uLvBg = glGetUniformLocation(g.prog_ui, "uLvBg");
    g.uLvFg = glGetUniformLocation(g.prog_ui, "uLvFg");
    g.uLvSelectedFg = glGetUniformLocation(g.prog_ui, "uLvSelectedFg");
    g.uLvRowEven = glGetUniformLocation(g.prog_ui, "uLvRowEven");
    g.uLvRowOdd = glGetUniformLocation(g.prog_ui, "uLvRowOdd");
    g.uLvPlateBorder = glGetUniformLocation(g.prog_ui, "uLvPlateBorder");
    g.uLvPlateBg = glGetUniformLocation(g.prog_ui, "uLvPlateBg");
    g.uLvGlossTop = glGetUniformLocation(g.prog_ui, "uLvGlossTop");
    g.uLvGlossBottom = glGetUniformLocation(g.prog_ui, "uLvGlossBottom");

    g.uBtnRect  = glGetUniformLocation(g.prog_ui, "uBtnRect[0]");
    g.uBtnState = glGetUniformLocation(g.prog_ui, "uBtnState[0]");
    g.uBtnBg    = glGetUniformLocation(g.prog_ui, "uBtnBg[0]");
    g.uBtnOuter = glGetUniformLocation(g.prog_ui, "uBtnOuter[0]");

    g.uTlStyle = glGetUniformLocation(g.prog_ui, "uTlStyle");
    g.uTlBg    = glGetUniformLocation(g.prog_ui, "uTlBg");
    g.uTlBorder = glGetUniformLocation(g.prog_ui, "uTlBorder");
    g.uTlBorderFocus = glGetUniformLocation(g.prog_ui, "uTlBorderFocus");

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
    glEnableVertexAttribArray(6);
    glVertexAttribPointer(6, 4, GL_FLOAT, GL_FALSE, stride, cast(const(void)*)UIVertex.meta.offsetof);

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

private void set_rgba_uniform(GLint loc, uint32_t color) {
    glUniform4f(loc,
                cast(float)((color >> 24) & 0xFF) / 255.0f,
                cast(float)((color >> 16) & 0xFF) / 255.0f,
                cast(float)((color >> 8) & 0xFF) / 255.0f,
                cast(float)(color & 0xFF) / 255.0f);
}

private void upload_listview_uniforms(GfxRenderer* g, const(UiCanvas)* c) {
    if (c.listview_count == 0) return;
    float[MAX_UI_LISTVIEWS * 4] rects;
    float[MAX_UI_LISTVIEWS * 4] states;
    memset(rects.ptr, 0, rects.sizeof);
    memset(states.ptr, 0, states.sizeof);
    uint n = c.listview_count;
    if (n > MAX_UI_LISTVIEWS) n = MAX_UI_LISTVIEWS;
    for (uint i = 0; i < n; i++) {
        const(ListViewGpu)* lv = &c.listviews[i];
        rects[i * 4 + 0] = lv.x;
        rects[i * 4 + 1] = lv.y;
        rects[i * 4 + 2] = lv.w;
        rects[i * 4 + 3] = lv.h;
        states[i * 4 + 0] = lv.visual_index;
        states[i * 4 + 1] = lv.base_visual;
        states[i * 4 + 2] = cast(float)lv.selected_index;
        states[i * 4 + 3] = cast(float)lv.item_count;
    }
    glUniform4fv(g.uLvRect, MAX_UI_LISTVIEWS, rects.ptr);
    glUniform4fv(g.uLvState, MAX_UI_LISTVIEWS, states.ptr);

    const(ListViewPalette)* p = &c.listview_palette;
    glUniform4f(g.uLvStyle, p.row_h, p.corner, p.border, 0.0f);
    set_rgba_uniform(g.uLvBg, p.bg);
    set_rgba_uniform(g.uLvFg, p.fg);
    set_rgba_uniform(g.uLvSelectedFg, p.selected_fg);
    set_rgba_uniform(g.uLvRowEven, p.row_even);
    set_rgba_uniform(g.uLvRowOdd, p.row_odd);
    set_rgba_uniform(g.uLvPlateBorder, p.plate_border);
    set_rgba_uniform(g.uLvPlateBg, p.plate_bg);
    set_rgba_uniform(g.uLvGlossTop, p.gloss_top);
    set_rgba_uniform(g.uLvGlossBottom, p.gloss_bottom);
}

private void upload_button_uniforms(GfxRenderer* g, const(UiCanvas)* c) {
    if (c.button_count == 0) return;
    float[MAX_UI_BUTTONS * 4] rects;
    float[MAX_UI_BUTTONS * 4] states;
    float[BUTTON_ROLE_COUNT * 4] bg;
    float[BUTTON_ROLE_COUNT * 4] outer;
    memset(rects.ptr, 0, rects.sizeof);
    memset(states.ptr, 0, states.sizeof);
    uint n = c.button_count;
    if (n > MAX_UI_BUTTONS) n = MAX_UI_BUTTONS;
    for (uint i = 0; i < n; i++) {
        const(ButtonGpu)* b = &c.buttons[i];
        rects[i * 4 + 0] = b.x;
        rects[i * 4 + 1] = b.y;
        rects[i * 4 + 2] = b.w;
        rects[i * 4 + 3] = b.h;
        states[i * 4 + 0] = b.role;
        states[i * 4 + 1] = b.gloss_top;
        states[i * 4 + 2] = b.gloss_bottom;
        states[i * 4 + 3] = 0.0f;
    }
    glUniform4fv(g.uBtnRect, MAX_UI_BUTTONS, rects.ptr);
    glUniform4fv(g.uBtnState, MAX_UI_BUTTONS, states.ptr);

    const(ButtonPalette)* p = &c.button_palette;
    for (int i = 0; i < BUTTON_ROLE_COUNT; i++) {
        bg[i * 4 + 0] = cast(float)((p.bg[i] >> 24) & 0xFF) / 255.0f;
        bg[i * 4 + 1] = cast(float)((p.bg[i] >> 16) & 0xFF) / 255.0f;
        bg[i * 4 + 2] = cast(float)((p.bg[i] >> 8) & 0xFF) / 255.0f;
        bg[i * 4 + 3] = cast(float)(p.bg[i] & 0xFF) / 255.0f;
        outer[i * 4 + 0] = cast(float)((p.outer[i] >> 24) & 0xFF) / 255.0f;
        outer[i * 4 + 1] = cast(float)((p.outer[i] >> 16) & 0xFF) / 255.0f;
        outer[i * 4 + 2] = cast(float)((p.outer[i] >> 8) & 0xFF) / 255.0f;
        outer[i * 4 + 3] = cast(float)(p.outer[i] & 0xFF) / 255.0f;
    }
    glUniform4fv(g.uBtnBg, BUTTON_ROLE_COUNT, bg.ptr);
    glUniform4fv(g.uBtnOuter, BUTTON_ROLE_COUNT, outer.ptr);
}

private void upload_textline_uniforms(GfxRenderer* g, const(UiCanvas)* c) {
    const(TextlinePalette)* p = &c.textline_palette;
    glUniform4f(g.uTlStyle, p.border_width, p.corner, 0.0f, 0.0f);
    set_rgba_uniform(g.uTlBg, p.bg);
    set_rgba_uniform(g.uTlBorder, p.border);
    set_rgba_uniform(g.uTlBorderFocus, p.border_focus);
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
        glActiveTexture(GL_TEXTURE1);
        glBindTexture(GL_TEXTURE_2D, img_tex ? img_tex : g.white_tex);
        glUniform1i(g.uUiImage, 1);
        glActiveTexture(GL_TEXTURE0);
        upload_listview_uniforms(g, c);
        upload_button_uniforms(g, c);
        upload_textline_uniforms(g, c);
        glBindBuffer(GL_ARRAY_BUFFER, g.vbo_ui);
        glDrawArrays(GL_TRIANGLES, 0, cast(GLsizei)c.vertex_count);
    }

    glDisable(GL_BLEND);
}
