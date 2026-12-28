/* ui_widget/rect.d — виджет RECT. */

module ui_widget.rect;

import cimports;
import ui_core.canvas;
import ui_layout.types;
import ui_widget.types;
import server.theme;

bool rect_widget_hit(const(WidgetNode)* w, float mx, float my) {
    if (w.size < RectWidget.sizeof) return false;
    return mx >= w.x && mx < w.x + w.w &&
           my >= w.y && my < w.y + w.h;
}

LayoutSize rect_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w,
                               float avail_w, float avail_h) {
    cast(void)ctx; cast(void)w; cast(void)avail_w; cast(void)avail_h;
    return layout_size(0.0f, 0.0f);
}

void rect_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                        const(ubyte)* strings, uint string_used,
                        const(WidgetNode)* w,
                        const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)fi; cast(void)strings; cast(void)string_used;
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < RectWidget.sizeof) return;
    const(RectWidget)* rw = cast(const(RectWidget)*)w;
    uint col = theme_surface_color(rw.style_role);
    pushRect(c, w.x, w.y, w.w, w.h, col, rw.style.corner_radius);
}
