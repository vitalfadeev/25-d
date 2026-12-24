/* ui_widget/image.d — виджет IMAGE. */

module ui_widget.image;

import cimports;
import ui_core.canvas;
import ui_widget.types;

bool image_widget_hit(const(Widget)* w, float mx, float my) {
    if (w.size < ImageWidget.sizeof) return false;
    const(ImageWidget)* img = cast(const(ImageWidget)*)w;
    return mx >= img.x && mx < img.x + img.w &&
           my >= img.y && my < img.y + img.h;
}

void image_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                         const(ubyte)* strings, uint string_used,
                         const(Widget)* w,
                         const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)fi; cast(void)strings; cast(void)string_used;
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < ImageWidget.sizeof) return;
    const(ImageWidget)* img = cast(const(ImageWidget)*)w;
    ui_push_image(c, img);
}
