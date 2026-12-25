#ifndef THEME_H
#define THEME_H

#include <stdint.h>

/* Цветовая тема хранится на сервере. Клиент не передаёт цвета,
 * а указывает семантическую роль виджета (style_role). */

#define THEME_ROLE_DEFAULT        0
#define THEME_ROLE_TEXT           1
#define THEME_ROLE_TEXT_SOFT      2
#define THEME_ROLE_TEXT_MUTED     3
#define THEME_ROLE_TEXT_ON_ACCENT 4
#define THEME_ROLE_BUTTON_PRIMARY 5  /* зелёная action-кнопка */
#define THEME_ROLE_BUTTON_DANGER  6
#define THEME_ROLE_BUTTON_NEUTRAL 7
#define THEME_ROLE_BUTTON_INFO    8
#define THEME_ROLE_INPUT          9
#define THEME_ROLE_LISTVIEW       10
#define THEME_ROLE_SURFACE        11
#define THEME_ROLE_SUCCESS        12
#define THEME_ROLE_DANGER         13

typedef struct {
    uint32_t bg;

    uint32_t text;
    uint32_t text_soft;
    uint32_t text_muted;
    uint32_t text_on_accent;
    uint32_t accent;

    uint32_t surface;
    uint32_t card;
    uint32_t border;
    uint32_t focus;

    uint32_t button_primary_bg;
    uint32_t button_primary_fg;
    uint32_t button_danger_bg;
    uint32_t button_danger_fg;
    uint32_t button_neutral_bg;
    uint32_t button_neutral_fg;
    uint32_t button_info_bg;
    uint32_t button_info_fg;

    uint32_t input_bg;
    uint32_t input_fg;
    uint32_t input_border;
    uint32_t input_border_focus;

    uint32_t list_bg;
    uint32_t list_fg;
    uint32_t list_selected_bg;
    uint32_t list_selected_fg;
    uint32_t list_row_even;
    uint32_t list_row_odd;

    uint32_t success;
    uint32_t danger;
} ColorTheme;

#endif /* THEME_H */
