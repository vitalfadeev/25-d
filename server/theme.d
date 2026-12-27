/* server/theme.d — серверная цветовая тема (источник истины для цветов). */

module server.theme;

import cimports;
import ui_core.canvas;
import ui_core.color;
import ui_widget.style;

/* Глобальная тема сервера. Клиенты не передают цвета, только роли. */
__gshared ColorTheme g_theme = {
    bg: 0x12161EFFu,

    text: 0xFFFFFFFFu,
    text_soft: 0xF8FAFCFFu,
    text_muted: 0x94A3B8FFu,
    text_on_accent: 0xECFDF5FFu,
    accent: 0xF97316FFu,

    surface: 0x1A222EFFu,
    card: 0x1A222EFFu,
    border: 0x475569FFu,
    focus: 0x3B82F6FFu,

    button_primary_bg: 0x059669FFu,
    button_primary_fg: 0xECFDF5FFu,
    button_danger_bg: 0xDC2626FFu,
    button_danger_fg: 0xFFFFFFFFu,
    button_neutral_bg: 0x1A2330FFu,
    button_neutral_fg: 0xECFDF5FFu,
    button_info_bg: 0x2563EBFFu,
    button_info_fg: 0xFFFFFFFFu,

    input_bg: 0x0F172AFFu,
    input_fg: 0xF8FAFCFFu,
    input_border: 0x475569FFu,
    input_border_focus: 0x3B82F6FFu,

    list_bg: 0x1A2330FFu,
    list_fg: 0xFFFFFFFFu,
    list_selected_bg: 0xF97316FFu,
    list_selected_fg: 0xECFDF5FFu,
    list_row_even: 0x1A2330FFu,
    list_row_odd: 0x151B25FFu,

    success: 0x22C55EFFu,
    danger: 0xFB7185FFu,
};

const(ColorTheme)* theme_current() {
    return &g_theme;
}

uint theme_text_color(uint role) {
    const(ColorTheme)* t = &g_theme;
    switch (role) {
        case THEME_ROLE_TEXT_SOFT:      return t.text_soft;
        case THEME_ROLE_TEXT_MUTED:     return t.text_muted;
        case THEME_ROLE_TEXT_ON_ACCENT: return t.text_on_accent;
        case THEME_ROLE_SUCCESS:        return t.success;
        case THEME_ROLE_DANGER:         return t.danger;
        case THEME_ROLE_TEXT:
        case THEME_ROLE_DEFAULT:
        default:                        return t.text;
    }
}

void theme_button_colors(uint role, uint* fg, uint* bg) {
    const(ColorTheme)* t = &g_theme;
    switch (role) {
        case THEME_ROLE_BUTTON_DANGER:
            *fg = t.button_danger_fg; *bg = t.button_danger_bg; break;
        case THEME_ROLE_BUTTON_NEUTRAL:
            *fg = t.button_neutral_fg; *bg = t.button_neutral_bg; break;
        case THEME_ROLE_BUTTON_INFO:
            *fg = t.button_info_fg; *bg = t.button_info_bg; break;
        case THEME_ROLE_BUTTON_PRIMARY:
        case THEME_ROLE_DEFAULT:
        default:
            *fg = t.button_primary_fg; *bg = t.button_primary_bg; break;
    }
}

int theme_button_role_slot(uint role) {
    switch (role) {
        case THEME_ROLE_BUTTON_DANGER:  return 1;
        case THEME_ROLE_BUTTON_NEUTRAL: return 2;
        case THEME_ROLE_BUTTON_INFO:    return 3;
        case THEME_ROLE_BUTTON_PRIMARY:
        case THEME_ROLE_DEFAULT:
        default:                        return 0;
    }
}

void theme_button_palette(ButtonPalette* p) {
    if (!p) return;
    const(ColorTheme)* t = &g_theme;
    p.fg[0] = t.button_primary_fg; p.bg[0] = t.button_primary_bg;
    p.fg[1] = t.button_danger_fg;  p.bg[1] = t.button_danger_bg;
    p.fg[2] = t.button_neutral_fg; p.bg[2] = t.button_neutral_bg;
    p.fg[3] = t.button_info_fg;    p.bg[3] = t.button_info_bg;
    for (int i = 0; i < BUTTON_ROLE_COUNT; i++)
        p.outer[i] = darken_rgba(p.bg[i], 1, 2);
}

void theme_input_colors(uint role, uint* fg, uint* bg, uint* border, uint* border_focus) {
    cast(void)role;
    const(ColorTheme)* t = &g_theme;
    *fg = t.input_fg;
    *bg = t.input_bg;
    *border = t.input_border;
    *border_focus = t.input_border_focus;
}

void theme_textline_palette(TextlinePalette* p) {
    if (!p) return;
    uint fg, bg, border, border_focus;
    theme_input_colors(THEME_ROLE_INPUT, &fg, &bg, &border, &border_focus);
    p.fg = fg;
    p.bg = bg;
    p.border = border;
    p.border_focus = border_focus;
    p.border_width = TL_BORDER;
    p.corner = TL_CORNER;
}

void theme_listview_colors(uint role, uint* fg, uint* bg,
                           uint* selected_fg, uint* selected_bg,
                           uint* row_even, uint* row_odd) {
    cast(void)role;
    const(ColorTheme)* t = &g_theme;
    *fg = t.list_fg;
    *bg = t.list_bg;
    *selected_fg = t.list_selected_fg;
    *selected_bg = t.list_selected_bg;
    *row_even = t.list_row_even;
    *row_odd = t.list_row_odd;
}

void theme_listview_palette(ListViewPalette* p) {
    if (!p) return;
    const(ColorTheme)* t = &g_theme;
    p.bg = t.list_bg;
    p.fg = t.list_fg;
    p.selected_fg = t.list_selected_fg;
    p.row_even = t.list_row_even;
    p.row_odd = t.list_row_odd;
    p.plate_border = darken_rgba(t.list_fg, 2, 3);
    p.plate_bg = darken_rgba(t.list_selected_bg, 4, 9);
    p.gloss_top = 0xFFFFFF19u;
    p.gloss_bottom = 0xFFFFFF09u;
    p.row_h = LV_ROW_H;
    p.corner = LV_CORNER;
    p.border = LV_BORDER;
}

uint theme_surface_color(uint role) {
    const(ColorTheme)* t = &g_theme;
    switch (role) {
        case THEME_ROLE_SURFACE: return t.surface;
        default: return t.card;
    }
}
