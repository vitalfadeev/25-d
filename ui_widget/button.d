/* ui_widget/button.d — виджет BUTTON. */

module ui_widget.button;

import cimports;
import ui_core.canvas;
import ui_core.color;
import ui_core.text;
import ui_widget.style;
import ui_widget.types;

bool button_widget_hit(const(Widget)* w, float mx, float my) {
    if (w.size < ButtonWidget.sizeof) return false;
    const(ButtonWidget)* b = cast(const(ButtonWidget)*)w;
    return mx >= b.x && mx < b.x + b.w &&
           my >= b.y && my < b.y + b.h;
}

void button_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                          const(ubyte)* strings, uint string_used,
                          const(Widget)* w,
                          const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < ButtonWidget.sizeof) return;
    const(ButtonWidget)* b = cast(const(ButtonWidget)*)w;
    if (cast(size_t)b.text_offset + b.text_length > string_used) return;

    /* Радиус = h/2 => слева и справа полукруги */
    float radius = b.h * 0.5f;
    if (radius > b.w * 0.5f) radius = b.w * 0.5f;

    /* Тень */
    pushRect(c, b.x + 0.0f, b.y + 4.0f,
             b.w, b.h, 0x00000040u, radius);

    /* Внешняя обводка: на половину темнее фона */
    uint outer = darken_rgba(b.bg, 1, 2);
    pushRect(c, b.x, b.y, b.w, b.h, outer, radius);

    /* Внутренняя белая обводка 2px */
    float ix = b.x + 2.0f;
    float iy = b.y + 2.0f;
    float iw = b.w - 4.0f;
    float ih = b.h - 4.0f;
    float ir1 = radius - 2.0f;
    if (ir1 < 0.0f) ir1 = 0.0f;
    pushRect(c, ix, iy, iw, ih, 0xFFFFFFFFu, ir1);

    /* Фон кнопки */
    float bw = 2.0f;
    float ir2 = ir1 - bw;
    if (ir2 < 0.0f) ir2 = 0.0f;
    float fx = ix + bw;
    float fy = iy + bw;
    float fw = iw - 2.0f * bw;
    float fh = ih - 2.0f * bw;
    pushRect(c, fx, fy, fw, fh, b.bg, ir2);

    /* Стеклянные блики (яркость задаётся glass_scale) */
    float glass = b.glass_scale;
    if (glass <= 0.0f) glass = 1.0f;
    float hl_pad = 2.0f;
    float hl_h = fh * 0.48f;
    float hl_r = ir2 - hl_pad;
    if (hl_r < 0.0f) hl_r = 0.0f;
    pushRect(c, fx + hl_pad, fy + hl_pad, fw - 2.0f * hl_pad, hl_h,
             scale_alpha(0xFFFFFF38u, glass), hl_r);
    float hl2_h = fh * 0.22f;
    pushRect(c, fx + hl_pad, fy + fh - hl2_h - hl_pad, fw - 2.0f * hl_pad, hl2_h,
             scale_alpha(0xFFFFFF14u, glass), hl_r);

    /* Текст по центру */
    const(char)* text = cast(const(char)*)(strings + b.text_offset);
    if (text[0]) {
        float th = fi.line_height * BTN_TEXT_SCALE;
        pushText(c, fi, text,
                 b.x + (b.w - b.text_width) * 0.5f,
                 b.y + (b.h - th) * 0.5f,
                 BTN_TEXT_SCALE, b.fg);
    }
}
