#ifndef UI_WIDGETS_H
#define UI_WIDGETS_H

#include "service/gui_server_protocol.h"
#include "ui_low.h"

/* Развернуть виджет BUTTON в rect + текст, добавить в scratch через ui_low. */
void ui_expand_button(UiLow* u, ServerFontInfo* fi,
                      const uint8_t* arena, const ButtonWidget* b);

/* Развернуть виджет LISTVIEW в контейнер + строки-прямоугольники + текст.
 * visual_index — плавающий индекс строки в центре (для плавного скролла). */
void ui_expand_listview(UiLow* u, ServerFontInfo* fi,
                        const uint8_t* arena, const ListviewWidget* lv,
                        float visual_index);

/* Развернуть виджет TEXTLINE в поле ввода + текст + каретку (в фокусе). */
void ui_expand_textline(UiLow* u, ServerFontInfo* fi,
                        const uint8_t* arena, const TextlineWidget* t);

#endif /* UI_WIDGETS_H */