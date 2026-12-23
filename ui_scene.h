#ifndef UI_SCENE_H
#define UI_SCENE_H

#include "service/gui_server_protocol.h"
#include "ui_low.h"

/* ============================================================
 * Серверная работа со сценой (Scene из SHM)
 * ============================================================
 * Клиент наполняет сцену виджетами (Widget-записи переменного размера). Сервер:
 *   - scene_hit_test: находит topmost виджет под курсором (для кликов)
 *   - scene_expand_widgets: разворачивает все виджеты в примитивы ui_low
 *     (RectInstance / GlyphInstance / ImageInstance), которые ui_low_draw
 *     затем рисует за 3 instanced draw call'а (images -> rects -> glyphs).
 */

/* Hit-test по сцене. Возвращает байтовое смещение topmost виджета под курсором
 * (mx, my) в арене виджетов сцены, или -1 если под курсором нет виджета.
 *
 * Учитываются виджеты с прямоугольными границами: RECT, BUTTON, LISTVIEW,
 * IMAGE. WIDGET_TEXT пропускается (у него нет bounds в payload). */
int scene_hit_test(Scene* scene, float mx, float my);

/* Визуальная позиция центральной строки ListView для плавного скролла. */
typedef struct {
    int32_t widget_id;
    float   visual_index;
} ListviewScroll;

/* Развернуть все виджеты сцены в примитивы через ui_low.
 * Заполняет ui->scratch (rects / glyphs / images), который потом
 * ui_low_upload зальёт в VBO. Сама сцена при этом не изменяется.
 * scrolls/scroll_count задают визуальные индексы ListView (может быть null/0). */
void scene_expand_widgets(UiLow* ui, ServerFontInfo* fi, Scene* scene,
                          const ListviewScroll* scrolls, uint32_t scroll_count);

#endif /* UI_SCENE_H */