/* ui_widget/rect.d — виджет RECT. */

module ui_widget.rect;

import cimports;
import ui_core.canvas;
import ui_widget.types;

bool rect_widget_hit(const(Widget)* w, float mx, float my) {
    if (w.size < RectWidget.sizeof) return false;
    const(RectWidget)* rw = cast(const(RectWidget)*)w;
    return mx >= rw.rect.x && mx < rw.rect.x + rw.rect.w &&
           my >= rw.rect.y && my < rw.rect.y + rw.rect.h;
}

void rect_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                        const(ubyte)* strings, uint string_used,
                        const(Widget)* w,
                        const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)fi; cast(void)strings; cast(void)string_used;
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < RectWidget.sizeof) return;
    const(RectWidget)* rw = cast(const(RectWidget)*)w;
    uint col = (cast(uint)rw.rect.bg_r << 24) |
               (cast(uint)rw.rect.bg_g << 16) |
               (cast(uint)rw.rect.bg_b << 8)  |
               cast(uint)rw.rect.bg_a;
    pushRect(c, rw.rect.x, rw.rect.y, rw.rect.w, rw.rect.h,
             col, rw.rect.corner_radius);
}
