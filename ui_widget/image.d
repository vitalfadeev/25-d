/* ui_widget/image.d — виджет IMAGE. */

module ui_widget.image;

import cimports;
import ui_core.canvas;
import ui_layout.types;
import ui_widget.types;

bool image_widget_hit(const(WidgetNode)* w, float mx, float my) {
    if (w.size < ImageWidgetNode.sizeof) return false;
    return mx >= w.x && mx < w.x + w.w &&
           my >= w.y && my < w.y + w.h;
}

LayoutSize image_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w,
                                float avail_w, float avail_h) {
    cast(void)w; cast(void)avail_w; cast(void)avail_h;
    if (ctx && ctx.has_image)
        return layout_size(cast(float)ctx.image_w, cast(float)ctx.image_h);
    return layout_size(0.0f, 0.0f);
}

void image_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                         const(ubyte)* strings, uint string_used,
                         const(WidgetNode)* w,
                         const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)fi; cast(void)strings; cast(void)string_used;
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < ImageWidgetNode.sizeof) return;
    pushImage(c, w.x, w.y, w.w, w.h);
}
