#ifndef GUI_SERVER_PROTOCOL_H
#define GUI_SERVER_PROTOCOL_H

#include <stdint.h>
#include <stddef.h>

#define SOCK_PATH "/tmp/25-d.service.gui_server.sock"
#define MAX_CODEPOINT 2048

#define MSG_HELLO            1
#define MSG_ATTACH_SHM       2
#define MSG_COMMIT           3
#define MSG_FOCUS            4
#define MSG_ATTACH_IMAGE     5
#define MSG_MOUSE_EVENT      6
#define MSG_LISTVIEW_CHANGED 7   /* сервер изменил selected_index в ListView */
#define MSG_KEY_EVENT        8   /* клавиатурный ввод для Textline */
#define MSG_LIST_ITEM_ACTIVATED 9 /* активация строки ListView (двойной клик / Enter) */

/* Специальные клавиши в KeyEventMsg.key (0 — обычный текстовый ввод) */
#define KEY_NONE       0
#define KEY_BACKSPACE  0x08
#define KEY_TAB        0x09

#define MOUSE_MOVE        0   /* deprecated: server-side only */
#define MOUSE_DOWN        1   /* deprecated: server-side only */
#define MOUSE_UP          2   /* deprecated: server-side only */
#define MOUSE_WHEEL       3   /* deprecated: server-side only */
#define MOUSE_CLICK       4   /* press+release на одном виджете */

/* Универсальный «нет id / не интерактивный виджет» */
#define WIDGET_ID_NONE   (-1)

typedef struct {
    uint8_t cmd;
    uint8_t type;
    uint8_t button;
    uint8_t pad;
    int32_t widget_id;   /* id виджета под курсором (из Widget.widget_id) */
    float   x;
    float   y;
    float   wheel_dy;    /* только для MOUSE_WHEEL (не используется) */
} MouseEventMsg;

typedef struct {
    uint8_t cmd;             /* MSG_LISTVIEW_CHANGED */
    uint8_t pad[3];
    int32_t widget_id;       /* ID виджета ListView */
    int32_t selected_index;  /* Новый выбранный индекс */
} ListviewChangedMsg;

typedef struct {
    uint8_t cmd;             /* MSG_LIST_ITEM_ACTIVATED */
    uint8_t pad[3];
    int32_t widget_id;       /* ID виджета ListView */
    int32_t index;           /* Индекс активированной строки */
} ListItemActivatedMsg;

typedef struct {
    uint8_t  cmd;            /* MSG_KEY_EVENT */
    uint8_t  pad[3];
    uint32_t codepoint;      /* Unicode codepoint для текстового ввода */
    uint32_t key;            /* KEY_* для специальной клавиши, иначе KEY_NONE */
} KeyEventMsg;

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

typedef struct {
    float   x, y, w, h;
    float   u0, v0, u1, v1;
    uint8_t r, g, b, a;
} GlyphInstance;

#define LV_BORDER      2.0f
#define LV_ROW_H       48.0f
#define LV_CORNER      6.0f
#define LV_TEXT_SCALE  0.85f
#define LV_TEXT_PAD    12.0f

#define BTN_BORDER      2.0f
#define BTN_CORNER      10.0f
#define BTN_SHADOW_R    8.0f
#define BTN_SHADOW_OX   0.0f
#define BTN_SHADOW_OY   4.0f
#define BTN_SHADOW_OP   0.5f
#define BTN_TEXT_SCALE  0.95f

#define TL_BORDER      2.0f
#define TL_CORNER      8.0f
#define TL_TEXT_SCALE  0.95f
#define TL_TEXT_PAD    12.0f

#define WIDGET_RECT       1
#define WIDGET_TEXT       2
#define WIDGET_BUTTON     3
#define WIDGET_LISTVIEW   4
#define WIDGET_IMAGE      5
#define WIDGET_TEXTLINE   6

/* Общий заголовок для всех виджетов в сцене.
 * size — полный размер записи виджета в байтах (включая заголовок). */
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
    float    glass_scale;   /* яркость стеклянных бликов: 1.0 — стандарт */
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

/* Геометрия ListView: выбранная строка всегда находится ровно по центру. */
static inline int32_t listview_center_index(const ListviewWidget* lv) {
    if (lv->item_count <= 0) return 0;
    int32_t idx = lv->selected_index;
    if (idx < 0) idx = 0;
    if (idx >= lv->item_count) idx = lv->item_count - 1;
    return idx;
}

/* Верх центральной (выделенной) строки. */
static inline float listview_center_row_top(const ListviewWidget* lv) {
    return lv->y + (lv->h - LV_ROW_H) * 0.5f;
}

/* Верх строки index относительно центральной выбранной строки. */
static inline float listview_row_top(const ListviewWidget* lv, int32_t index) {
    return listview_center_row_top(lv)
         + (float)(index - listview_center_index(lv)) * LV_ROW_H;
}

/* Индекс строки под координатой y (обратное к listview_row_top). */
static inline int32_t listview_row_at_y(const ListviewWidget* lv, float y) {
    float rel = (y - listview_center_row_top(lv)) / LV_ROW_H;
    int32_t delta = (int32_t)rel;
    if ((float)delta > rel) delta--;
    return listview_center_index(lv) + delta;
}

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

static inline Widget* scene_widget_next(const Widget* w) {
    return (Widget*)((const uint8_t*)w + w->size);
}

typedef struct {
    uint32_t bg_color;
    uint32_t widget_capacity;
    uint32_t widget_count;
    uint32_t string_capacity;
    uint32_t string_used;
    uint32_t scene_id;
    uint32_t pad[2];
    uint8_t  data[];
} Scene;

static inline size_t calc_scene_size(uint32_t widget_cap, uint32_t str_cap) {
    /* widget_cap интерпретируется как размер арены виджетов в байтах */
    return sizeof(Scene)
         + (size_t)widget_cap
         + (size_t)str_cap;
}
static inline Widget* scene_widgets(Scene* s) {
    return (Widget*)(s->data);
}
static inline uint8_t* scene_strings(Scene* s) {
    /* widget_capacity хранит размер арены виджетов в байтах */
    return s->data + (size_t)s->widget_capacity;
}
static inline Widget* scene_widget_at(Scene* s, uint32_t off) {
    return (Widget*)(s->data + off);
}

typedef struct {
    uint32_t img_width, img_height;
    uint8_t  pixels[];
} ClientImageBuffer;

static inline size_t calc_image_buffer_size(uint32_t w, uint32_t h) {
    return sizeof(ClientImageBuffer) + (size_t)w * (size_t)h * 4;
}

#endif
