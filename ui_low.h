#ifndef UI_LOW_H
#define UI_LOW_H

#include <stdint.h>
#include <stddef.h>
#include <GLES2/gl2.h>
#include "service/gui_server_protocol.h"

/* ImageInstance — алиас для ImageWidget (payload WIDGET_IMAGE в сцене). */
typedef ImageWidget ImageInstance;

/* UIVertex — унифицированная вершина для rect/glyph.
 * pos — абсолютные экранные координаты.
 * uv  — для rect: нормализованные локальные coords (-1..1) для SDF;
 *       для glyph: UV в атласе шрифта.
 * color — RGBA8 (упакованный).
 * rectSize — (w,h) для rect; (0,0) для glyph (сигнал шейдеру).
 * radius — corner radius для rect; 0 для glyph. */
typedef struct {
    float    pos[2];
    float    uv[2];
    uint8_t  color[4]; /* RGBA */
    float    rectSize[2];
    float    radius;
    float    clip[4];  /* x0,y0,x1,y1 — прямоугольник обрезки в экранных координатах */
} UIVertex;

typedef struct {
    UIVertex*      vertices; uint32_t vertex_count, vertex_cap;
    ImageInstance* images;   uint32_t image_count,  image_cap;
} UiScratch;

typedef void (*PFN_DrawInstanced)(GLenum, GLint, GLsizei, GLsizei);
typedef void (*PFN_AttribDivisor)(GLuint, GLuint);
typedef void (*PFN_GenVertexArrays)(GLsizei, GLuint*);
typedef void (*PFN_BindVertexArray)(GLuint);
typedef void (*PFN_DeleteVertexArrays)(GLsizei, const GLuint*);

typedef struct {
    PFN_DrawInstanced       pDrawInstanced;
    PFN_AttribDivisor       pDivisor;
    PFN_GenVertexArrays     pGenVAO;
    PFN_BindVertexArray     pBindVAO;
    PFN_DeleteVertexArrays  pDeleteVAO;
    int                     instancing;
    int                     has_vao;
} UiCaps;

typedef struct {
    UiScratch scratch;

    GLuint prog_ui, prog_img;
    GLint  uUiScreen, uUiAtlas, uImgScreen;

    GLuint vbo_ui, vbo_img;
    GLuint vao_ui, vao_img;
    GLuint quad_vbo;
    GLuint tex_atlas;
    size_t ui_cap, img_cap;
    GLuint white_tex;
    uint32_t screen_w, screen_h;

    PFN_DrawInstanced       pDrawInstanced;
    PFN_AttribDivisor       pDivisor;
    PFN_GenVertexArrays     pGenVAO;
    PFN_BindVertexArray     pBindVAO;
    PFN_DeleteVertexArrays  pDeleteVAO;
    int                     instancing;
    int                     has_vao;

    int    clip_enabled;
    float  clip_x0, clip_y0, clip_x1, clip_y1;
} UiLow;

void ui_low_init(UiLow* u, const UiCaps* caps);
void ui_low_free(UiLow* u);
void ui_low_upload_font(UiLow* u, const uint8_t* rgba, uint32_t w, uint32_t h);

void ui_scratch_reset(UiLow* u);
void ui_set_clip(UiLow* u, float x, float y, float w, float h);
void ui_clear_clip(UiLow* u);
void pushRect(UiLow* u, float x, float y, float w, float h, uint32_t color, float radius);
void pushText(UiLow* u, ServerFontInfo* fi, const char* text, float x, float y, float scale, uint32_t color);
void ui_push_image(UiLow* u, const ImageInstance* img);

void ui_low_upload(UiLow* u);
void ui_low_draw(UiLow* u, uint32_t screen_w, uint32_t screen_h, GLuint img_tex);

uint32_t ui_next_utf8(const char** str);
float ui_measure_text(ServerFontInfo* fi, const char* text, float scale);
void  ui_truncate_text(ServerFontInfo* fi, const char* text, float scale,
                       float max_w, char* buf, size_t buf_size);
void  ui_pack_rgba(uint32_t c, uint8_t* r, uint8_t* g, uint8_t* b, uint8_t* a);

#endif
