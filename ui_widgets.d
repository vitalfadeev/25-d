/* ui_widgets.d — раскладка виджетов в примитивы (Button, Listview, Textline)
 * Работает поверх ui_low (UIVertex). */

module ui_widgets;

import cimports;

private uint32_t darken_rgba(uint32_t c, uint32_t num, uint32_t den) {
    uint32_t r = ((c >> 24) & 0xFF) * num / den;
    uint32_t g = ((c >> 16) & 0xFF) * num / den;
    uint32_t b = ((c >>  8) & 0xFF) * num / den;
    uint32_t a =  (c        & 0xFF);
    return (r << 24) | (g << 16) | (b << 8) | a;
}

private uint32_t scale_alpha(uint32_t c, float scale) {
    if (scale < 0.0f) scale = 0.0f;
    uint32_t a = cast(uint32_t)(cast(float)(c & 0xFF) * scale + 0.5f);
    if (a > 255) a = 255;
    return (c & 0xFFFFFF00u) | a;
}

private uint32_t mix_rgb(uint32_t fg, uint32_t bg, float t) {
    if (t < 0.0f) t = 0.0f;
    if (t > 1.0f) t = 1.0f;
    float inv = 1.0f - t;
    uint32_t r = cast(uint32_t)(cast(float)((fg >> 24) & 0xFF) * inv
              + cast(float)((bg >> 24) & 0xFF) * t + 0.5f);
    uint32_t g = cast(uint32_t)(cast(float)((fg >> 16) & 0xFF) * inv
              + cast(float)((bg >> 16) & 0xFF) * t + 0.5f);
    uint32_t b = cast(uint32_t)(cast(float)((fg >>  8) & 0xFF) * inv
              + cast(float)((bg >>  8) & 0xFF) * t + 0.5f);
    uint32_t a =  (bg        & 0xFF);
    return (r << 24) | (g << 16) | (b << 8) | a;
}

extern(C) void ui_expand_button(UiLow* u, ServerFontInfo* fi,
                                const(uint8_t)* arena, ButtonWidget* b) {
    /* Радиус = h/2 => слева и справа полукруги */
    float radius = b.h * 0.5f;
    if (radius > b.w * 0.5f) radius = b.w * 0.5f;

    /* Тень */
    pushRect(u, b.x + BTN_SHADOW_OX, b.y + BTN_SHADOW_OY,
             b.w, b.h, 0x00000040u, radius);

    /* Внешняя обводка: размер точно как у кнопки, толщина 2px, цвет на половину темнее фона */
    uint32_t outer = darken_rgba(b.bg, 1, 2);
    pushRect(u, b.x, b.y, b.w, b.h, outer, radius);

    /* Внутренняя обводка: на 2px меньше кнопки, толщина 2px, белая */
    float ix = b.x + 2.0f;
    float iy = b.y + 2.0f;
    float iw = b.w - 4.0f;
    float ih = b.h - 4.0f;
    float ir1 = radius - 2.0f;
    if (ir1 < 0.0f) ir1 = 0.0f;
    pushRect(u, ix, iy, iw, ih, 0xFFFFFFFFu, ir1);

    /* Фон кнопки (внутри внутренней обводки 2px) */
    float bw = 2.0f;
    float ir2 = ir1 - bw;
    if (ir2 < 0.0f) ir2 = 0.0f;
    float fx = ix + bw;
    float fy = iy + bw;
    float fw = iw - 2.0f * bw;
    float fh = ih - 2.0f * bw;
    pushRect(u, fx, fy, fw, fh, b.bg, ir2);

    /* Стеклянные блики (яркость задаётся glass_scale) */
    float glass = b.glass_scale;
    if (glass <= 0.0f) glass = 1.0f;
    float hl_pad = 2.0f;
    float hl_h = fh * 0.48f;
    float hl_r = ir2 - hl_pad;
    if (hl_r < 0.0f) hl_r = 0.0f;
    pushRect(u, fx + hl_pad, fy + hl_pad, fw - 2.0f * hl_pad, hl_h,
             scale_alpha(0xFFFFFF38u, glass), hl_r);
    /* нижний мягкий блик */
    float hl2_h = fh * 0.22f;
    pushRect(u, fx + hl_pad, fy + fh - hl2_h - hl_pad, fw - 2.0f * hl_pad, hl2_h,
             scale_alpha(0xFFFFFF14u, glass), hl_r);

    /* Текст по центру */
    const(char)* text = cast(const(char)*)(arena + b.text_offset);
    if (text[0]) {
        float th = fi.line_height * BTN_TEXT_SCALE;
        pushText(u, fi, text,
                 b.x + (b.w - b.text_width) * 0.5f,
                 b.y + (b.h - th) * 0.5f,
                 BTN_TEXT_SCALE, b.fg);
    }
}

extern(C) void ui_expand_listview(UiLow* u, ServerFontInfo* fi,
                                  const(uint8_t)* arena, ListviewWidget* lv,
                                  float visual_index) {
    /* Контейнер (фон) */
    pushRect(u, lv.x, lv.y, lv.w, lv.h, lv.bg, LV_CORNER);

    float ix = lv.x + LV_BORDER;
    float iy = lv.y + LV_BORDER;
    float iw = lv.w - 2.0f * LV_BORDER;
    float ih = lv.h - 2.0f * LV_BORDER;
    if (iw <= 0 || ih <= 0) return;

    if (lv.item_count <= 0) visual_index = 0.0f;
    else {
        if (visual_index < 0.0f) visual_index = 0.0f;
        float max_v = cast(float)(lv.item_count - 1);
        if (visual_index > max_v) visual_index = max_v;
    }

    float listview_top = iy;
    float listview_bottom = iy + ih;
    float center_top = listview_center_row_top(lv);
    float center_y = lv.y + lv.h * 0.5f;
    const(char)* text_start = cast(const(char)*)(arena + lv.text_offset);

    /* Строки двигаются плавно: всё, что выходит за внутреннюю область
     * контейнера, обрезается шейдером. */
    ui_set_clip(u, ix, iy, iw, ih);

    /* 1) Фоны строк (чередование) со смещением относительно visual_index. */
    const(char)* p = text_start;
    for (int i = 0; i < lv.item_count; i++) {
        while (*p) p++;
        p++;

        float ry = center_top + (cast(float)i - visual_index) * LV_ROW_H;
        if (ry >= listview_bottom || ry + LV_ROW_H <= listview_top)
            continue;

        uint32_t row_bg = (i & 1) ? 0x1A2330FFu : 0x151B25FFu;
        pushRect(u, ix, ry, iw, LV_ROW_H, row_bg, 0.0f);
    }

    /* 2) Неподвижная плашка выделения ровно по центру ListView. */
    {
        float row_r = LV_CORNER - LV_BORDER;
        float bw = 2.0f;
        /* Обводка выделенной строки (в 1.5 раза приглушённая). */
        pushRect(u, ix, center_top, iw, LV_ROW_H,
                 darken_rgba(lv.fg, 2, 3), row_r);

        float bx = ix + bw;
        float by = center_top + bw;
        float bwid = iw - 2.0f * bw;
        float bhei = LV_ROW_H - 2.0f * bw;
        float br = row_r - bw;
        if (br < 0.0f) br = 0.0f;
        if (bwid > 0.0f && bhei > 0.0f) {
            pushRect(u, bx, by, bwid, bhei,
                     darken_rgba(lv.selected_bg, 4, 9), br);

            /* Стеклянные блики как у Button — только на выделенной строке. */
            float hl_pad = 2.0f;
            float hl_r = br - hl_pad;
            if (hl_r < 0.0f) hl_r = 0.0f;

            float hl_h = bhei * 0.48f;
            pushRect(u, bx + hl_pad, by + hl_pad,
                     bwid - 2.0f * hl_pad, hl_h,
                     0xFFFFFF19u, hl_r);

            float hl2_h = bhei * 0.22f;
            pushRect(u, bx + hl_pad, by + bhei - hl2_h - hl_pad,
                     bwid - 2.0f * hl_pad, hl2_h,
                     0xFFFFFF09u, hl_r);
        }
    }

    /* 3) Текст строк поверх фонов и плашки. */
    p = text_start;
    for (int i = 0; i < lv.item_count; i++) {
        const(char)* item_str = p;
        while (*p) p++;
        p++;

        float ry = center_top + (cast(float)i - visual_index) * LV_ROW_H;
        if (ry >= listview_bottom || ry + LV_ROW_H <= listview_top)
            continue;

        uint32_t row_fg;
        if (i == lv.selected_index) {
            row_fg = lv.selected_fg; /* ярко-белый в центре */
        } else {
            /* Плавный переход белого к цвету фона: от центра вверх до
             * верхнего края ListView и от центра вниз до нижнего края. */
            row_fg = 0xFFFFFFFFu;
            float row_center = ry + LV_ROW_H * 0.5f;
            float t;
            if (row_center < center_y) {
                float span = center_y - lv.y;
                t = span > 0.0f ? (center_y - row_center) / span : 1.0f;
            } else {
                float span = (lv.y + lv.h) - center_y;
                t = span > 0.0f ? (row_center - center_y) / span : 1.0f;
            }
            row_fg = mix_rgb(row_fg, lv.bg, t);
        }

        /* Если в строке есть '\t', часть после него выводится справа. */
        const(char)* left_str = item_str;
        const(char)* right_str = null;
        char[256] left_buf;
        for (const(char)* q = item_str; *q; q++) {
            if (*q == '\t') {
                size_t len = cast(size_t)(q - item_str);
                if (len >= left_buf.length) len = left_buf.length - 1;
                memcpy(left_buf.ptr, item_str, len);
                left_buf[len] = '\0';
                left_str = left_buf.ptr;
                right_str = q + 1;
                break;
            }
        }

        float line_h = fi.line_height * LV_TEXT_SCALE;
        float ty = ry + (LV_ROW_H - line_h) * 0.5f;

        char[64] right_buf;
        const(char)* draw_right = null;
        float right_w = 0.0f;
        if (right_str && right_str[0]) {
            ui_truncate_text(fi, right_str, LV_TEXT_SCALE,
                             iw - 2.0f * LV_TEXT_PAD,
                             right_buf.ptr, right_buf.length);
            if (right_buf[0]) {
                draw_right = right_buf.ptr;
                right_w = ui_measure_text(fi, draw_right, LV_TEXT_SCALE);
            }
        }

        float left_max_w = iw - 2.0f * LV_TEXT_PAD;
        if (draw_right) {
            left_max_w -= right_w + LV_TEXT_PAD;
            if (left_max_w < 0.0f) left_max_w = 0.0f;
        }

        char[256] buf;
        ui_truncate_text(fi, left_str, LV_TEXT_SCALE,
                         left_max_w, buf.ptr, buf.length);
        pushText(u, fi, buf.ptr,
                 ix + LV_TEXT_PAD,
                 ty,
                 LV_TEXT_SCALE, row_fg);

        if (draw_right) {
            pushText(u, fi, draw_right,
                     ix + iw - LV_TEXT_PAD - right_w,
                     ty,
                     LV_TEXT_SCALE, row_fg);
        }
    }

    ui_clear_clip(u);
}

extern(C) void ui_expand_textline(UiLow* u, ServerFontInfo* fi,
                                  const(uint8_t)* arena, TextlineWidget* t) {
    uint32_t border_col = t.focused ? t.border_focus : t.border_fg;
    /* рамка (рисуем чуть большим прямоугольником сзади) */
    pushRect(u, t.x - TL_BORDER, t.y - TL_BORDER,
             t.w + 2.0f * TL_BORDER, t.h + 2.0f * TL_BORDER,
             border_col, TL_CORNER);
    /* фон поля */
    pushRect(u, t.x, t.y, t.w, t.h, t.bg, TL_CORNER);

    const(char)* text = cast(const(char)*)"";
    if (t.text_length > 0)
        text = cast(const(char)*)(arena + t.text_offset);

    float tx = t.x + TL_TEXT_PAD;
    float line_h = fi.line_height * TL_TEXT_SCALE;
    float ty = t.y + (t.h - line_h) * 0.5f;
    float max_w = t.w - 2.0f * TL_TEXT_PAD;
    if (max_w < 0.0f) max_w = 0.0f;

    char[512] buf;
    ui_truncate_text(fi, text, TL_TEXT_SCALE, max_w, buf.ptr, buf.length);
    if (buf[0])
        pushText(u, fi, buf.ptr, tx, ty, TL_TEXT_SCALE, t.fg);

    if (t.focused) {
        float caret_x = tx + ui_measure_text(fi, buf.ptr, TL_TEXT_SCALE) + 2.0f;
        float limit_x = t.x + t.w - TL_TEXT_PAD;
        if (caret_x > limit_x) caret_x = limit_x;
        pushRect(u, caret_x, ty, 2.0f, line_h, t.fg, 0.0f);
    }
}
