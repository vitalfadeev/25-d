/* ui_widget/textline.d — виджет TEXTLINE. */

module ui_widget.textline;

import cimports;
import ui_core.canvas;
import ui_core.text;
import ui_widget.style;
import ui_widget.types;

bool textline_widget_hit(const(Widget)* w, float mx, float my) {
    if (w.size < TextlineWidget.sizeof) return false;
    const(TextlineWidget)* t = cast(const(TextlineWidget)*)w;
    return mx >= t.x && mx < t.x + t.w &&
           my >= t.y && my < t.y + t.h;
}

void textline_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                            const(ubyte)* strings, uint string_used,
                            const(Widget)* w,
                            const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < TextlineWidget.sizeof) return;
    const(TextlineWidget)* t = cast(const(TextlineWidget)*)w;
    if (cast(size_t)t.text_offset + t.text_length > string_used) return;

    uint border_col = t.focused ? t.border_focus : t.border_fg;
    pushRect(c, t.x - TL_BORDER, t.y - TL_BORDER,
             t.w + 2.0f * TL_BORDER, t.h + 2.0f * TL_BORDER,
             border_col, TL_CORNER);
    pushRect(c, t.x, t.y, t.w, t.h, t.bg, TL_CORNER);

    const(char)* text = cast(const(char)*)"";
    if (t.text_length > 0)
        text = cast(const(char)*)(strings + t.text_offset);

    float tx = t.x + TL_TEXT_PAD;
    float line_h = fi.line_height * TL_TEXT_SCALE;
    float ty = t.y + (t.h - line_h) * 0.5f;
    float max_w = t.w - 2.0f * TL_TEXT_PAD;
    if (max_w < 0.0f) max_w = 0.0f;

    char[512] buf;
    ui_truncate_text(fi, text, TL_TEXT_SCALE, max_w, buf.ptr, buf.length);
    if (buf[0])
        pushText(c, fi, buf.ptr, tx, ty, TL_TEXT_SCALE, t.fg);

    if (t.focused) {
        float caret_x = tx + ui_measure_text(fi, buf.ptr, TL_TEXT_SCALE) + 2.0f;
        float limit_x = t.x + t.w - TL_TEXT_PAD;
        if (caret_x > limit_x) caret_x = limit_x;
        pushRect(c, caret_x, ty, 2.0f, line_h, t.fg, 0.0f);
    }
}
