#ifndef SCENE_H
#define SCENE_H

#include <stdint.h>
#include <stddef.h>

/* ============================================================
 * ABI разделяемой сцены и метрик шрифта.
 * Только данные и размеры; геометрия и поведение — в D-модулях.
 * ============================================================ */

#define MAX_CODEPOINT 2048

typedef struct {
    float u0, v0, u1, v1;
    float w, h;
    float xoff, yoff;
    float xadvance;
    uint8_t valid;
} GlyphMetric;

typedef struct {
    uint32_t screen_w;
    uint32_t screen_h;
    float line_height;
    GlyphMetric metrics[MAX_CODEPOINT];
} ServerFontInfo;

typedef struct {
    float   x, y, w, h;
    uint8_t bg_r, bg_g, bg_b, bg_a;
    uint8_t fg_r, fg_g, fg_b, fg_a;
    float   border_width;
    float   corner_radius;
    float   shadow_radius;
    float   shadow_opacity;
    float   shadow_offset_x;
    float   shadow_offset_y;
} RectInstance;

#define WIDGET_RECT       1
#define WIDGET_TEXT       2
#define WIDGET_BUTTON     3
#define WIDGET_LISTVIEW   4
#define WIDGET_IMAGE      5
#define WIDGET_TEXTLINE   6

/* Общий заголовок записи виджета в арене сцены.
 * size — полный размер записи в байтах (включая заголовок). */
typedef struct Widget {
    uint32_t type;
    int32_t  widget_id;
    uint32_t size;
} Widget;

typedef struct {
    Widget widget;
    RectInstance rect;
} RectWidget;

typedef struct {
    Widget widget;
    float x, y;
    float scale;
    uint32_t color;
    uint32_t text_offset;
    uint32_t text_length;
} TextWidget;

typedef struct {
    Widget widget;
    float x, y, w, h;
    uint32_t fg, bg;
    float    text_width;
    uint32_t text_offset;
    uint32_t text_length;
    float    glass_scale;
} ButtonWidget;

typedef struct {
    Widget widget;
    float x, y, w, h;
    uint32_t fg, bg;
    uint32_t selected_fg, selected_bg;
    int32_t  selected_index;
    int32_t  item_count;
    uint32_t text_offset;
    uint32_t text_length;
} ListviewWidget;

typedef struct {
    Widget widget;
    float x, y, w, h;
} ImageWidget;

typedef struct {
    Widget widget;
    float x, y, w, h;
    uint32_t fg, bg;
    uint32_t border_fg;
    uint32_t border_focus;
    int32_t  focused;
    uint32_t text_offset;
    uint32_t text_length;
} TextlineWidget;

/* Максимальный размер записи виджета (для расчёта арены). */
#define SCENE_WIDGET_MAX_SIZE 128

typedef struct {
    uint32_t bg_color;
    uint32_t widget_capacity;  /* размер арены виджетов в байтах */
    uint32_t widget_count;     /* использовано байт */
    uint32_t string_capacity;
    uint32_t string_used;
    uint32_t scene_id;
    uint32_t pad[2];
    uint8_t  data[];
} Scene;

typedef struct {
    uint32_t img_width, img_height;
    uint8_t  pixels[];
} ClientImageBuffer;

#endif /* SCENE_H */
