#ifndef SCENE_H
#define SCENE_H

#include <stdint.h>
#include <stddef.h>

/* ============================================================
 * ABI разделяемой сцены и метрик шрифта.
 * Клиент пишет декларативное дерево узлов и ограничения;
 * сервер вычисляет размеры/координаты (ui_layout) и раскладывает
 * виджеты в примитивы.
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

/* Типы виджетов. */
#define WIDGET_RECT       1
#define WIDGET_TEXT       2
#define WIDGET_BUTTON     3
#define WIDGET_LISTVIEW   4
#define WIDGET_IMAGE      5
#define WIDGET_TEXTLINE   6
#define WIDGET_LAYOUT     7

/* Способы задания размера узла вдоль оси. */
#define SIZE_FIXED        0
#define SIZE_WRAP         1
#define SIZE_FILL         2
#define SIZE_WEIGHT       3

/* Выравнивание внутри layout-контейнеров. */
#define LAYOUT_ALIGN_START         0
#define LAYOUT_ALIGN_CENTER        1
#define LAYOUT_ALIGN_END           2
#define LAYOUT_ALIGN_STRETCH       3
#define LAYOUT_ALIGN_SPACE_BETWEEN 4

/* Виды layout. 1..63 — встроенные, 64..127 — экспериментальные,
 * 128+ — пользовательские расширения. Новый вид добавляется в
 * таблицу ui_layout/ops.d без изменения движка и рендерера. */
#define LAYOUT_COLUMN     1
#define LAYOUT_ROW        2
#define LAYOUT_STACK      3
#define LAYOUT_GRID       4
#define LAYOUT_FLEX       5
#define LAYOUT_ABSOLUTE   6
#define LAYOUT_EXPERIMENTAL_BASE 64
#define LAYOUT_CUSTOM_BASE       128

/* Флаги узла. */
#define NODE_FLAG_HIDDEN     1u
#define NODE_FLAG_MANUAL_POS 2u

/* Общий заголовок узла дерева сцены.
 * Ссылки parent/first_child/next_sibling — смещения в арене (или -1).
 * x/y/w/h — результат серверного layout. */
typedef struct WidgetNode {
    uint32_t type;
    int32_t  widget_id;
    uint32_t size;          /* полный размер записи, байт */

    int32_t  parent;
    int32_t  first_child;
    int32_t  next_sibling;

    uint8_t  w_mode;
    uint8_t  h_mode;
    uint8_t  flags;
    uint8_t  pad;

    float    x, y, w, h;    /* заполняет сервер */

    float    w_value, h_value;
    float    x_value, y_value; /* позиция для LAYOUT_ABSOLUTE */
    float    weight;
    float    min_w, min_h;
    float    max_w, max_h;  /* 0 = без ограничения */
} WidgetNode;

/* ======================== Параметры layout ======================== */

/* padding: [0]=left, [1]=top, [2]=right, [3]=bottom. */
typedef struct {
    uint16_t kind;
    uint8_t  main_align;
    uint8_t  cross_align;
    float    padding[4];
    float    gap;
} LayoutHeader;

typedef struct {
    LayoutHeader h;
    int32_t columns;        /* 0 = auto_fill по min_col_width */
    float   min_col_width;
} GridParams;

typedef struct {
    LayoutHeader h;
    float line_gap;
} FlexParams;

/* Запись узла-контейнера: после WidgetNode идёт LayoutHeader (или
 * GridParams/FlexParams для соответствующих видов). */
typedef struct {
    WidgetNode node;
    LayoutHeader h;
} LayoutWidget;

typedef struct {
    WidgetNode node;
    GridParams p;
} GridLayout;

typedef struct {
    WidgetNode node;
    FlexParams p;
} FlexLayout;

/* ======================== Payload виджетов ======================== */

typedef struct {
    uint8_t bg_r, bg_g, bg_b, bg_a;
    uint8_t fg_r, fg_g, fg_b, fg_a;
    float   border_width;
    float   corner_radius;
    float   shadow_radius;
    float   shadow_opacity;
    float   shadow_offset_x;
    float   shadow_offset_y;
} RectStyle;

typedef struct {
    WidgetNode node;
    RectStyle  style;
    uint32_t style_role;    /* роль из theme.h; цвет берётся на сервере */
} RectWidget;

/* Режим обработки текста, не влезающего в бокс TEXT. */
#define TEXT_MODE_ELLIPSIS 0    /* одна строка, обрезка с "..." в конце */
#define TEXT_MODE_WRAP     1    /* перенос по строкам */

typedef struct {
    WidgetNode node;
    float    scale;
    uint32_t style_role;    /* роль цвета из theme.h; клиент не передаёт цвет */
    uint8_t  text_align;    /* 0=left, 1=center, 2=right */
    uint8_t  text_mode;     /* TEXT_MODE_ELLIPSIS / TEXT_MODE_WRAP */
    uint8_t  pad[2];
    uint32_t text_offset;
    uint32_t text_length;
} TextWidget;

typedef struct {
    WidgetNode node;
    uint32_t style_role;    /* роль кнопки из theme.h */
    uint32_t reserved;
    uint32_t text_offset;
    uint32_t text_length;
    float    glass_scale;
} ButtonWidget;

typedef struct {
    WidgetNode node;
    uint32_t style_role;    /* роль listview из theme.h */
    uint32_t reserved0;
    uint32_t reserved1;
    uint32_t reserved2;
    int32_t  selected_index;
    int32_t  item_count;
    uint32_t text_offset;
    uint32_t text_length;
} ListviewWidget;

/* ImageWidget — минимальная запись для инстансной отрисовки на gfx-слое. */
typedef struct {
    float x, y, w, h;
} ImageWidget;

/* Узел сцены для картинки (рендерится как ImageWidget). */
typedef struct {
    WidgetNode node;
} ImageWidgetNode;

typedef struct {
    WidgetNode node;
    uint32_t style_role;    /* роль поля ввода из theme.h */
    uint32_t reserved0;
    uint32_t reserved1;
    uint32_t reserved2;
    int32_t  focused;
    uint32_t text_offset;
    uint32_t text_length;
} TextlineWidget;

/* Максимальный размер записи узла (для расчёта арены). */
#define SCENE_WIDGET_MAX_SIZE 192

/* Дерево узлов + буфер строк. first_root/last_root — смещения корневых
 * узлов (цепочка next_sibling) или -1. */
typedef struct {
    uint32_t bg_color;
    uint32_t widget_capacity;  /* размер арены узлов в байтах */
    uint32_t widget_count;     /* использовано байт */
    uint32_t string_capacity;
    uint32_t string_used;
    uint32_t scene_id;
    int32_t  first_root;
    int32_t  last_root;
    uint8_t  data[];
} Scene;

typedef struct {
    uint32_t img_width, img_height;
    uint8_t  pixels[];
} ClientImageBuffer;

#endif /* SCENE_H */
