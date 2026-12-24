/* ui_widget/text.d — виджет TEXT. */

module ui_widget.text;

import cimports;
import ui_core.canvas;
import ui_widget.types;

bool text_widget_hit(const(Widget)* w, float mx, float my) {
    cast(void)w; cast(void)mx; cast(void)my;
    return false; /* у TEXT нет bounds в payload */
}

void text_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                        const(ubyte)* strings, uint string_used,
                        const(Widget)* w,
                        const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < TextWidget.sizeof) return;
    const(TextWidget)* t = cast(const(TextWidget)*)w;
    if (cast(size_t)t.text_offset + t.text_length > string_used) return;
    const(char)* text = cast(const(char)*)(strings + t.text_offset);
    pushText(c, fi, text, t.x, t.y, t.scale, t.color);
}
