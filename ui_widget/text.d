/* ui_widget/text.d — виджет TEXT. */

module ui_widget.text;

import cimports;
import ui_core.canvas;
import ui_core.text;
import ui_layout.types;
import ui_widget.types;
import server.theme;

bool text_widget_hit(const(WidgetNode)* w, float mx, float my) {
    cast(void)w; cast(void)mx; cast(void)my;
    return false;
}

LayoutSize text_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w) {
    if (w.size < TextWidget.sizeof) return layout_size(0.0f, 0.0f);
    const(TextWidget)* t = cast(const(TextWidget)*)w;
    if (!ctx || !ctx.font || !ctx.scene) return layout_size(0.0f, 0.0f);
    const(ubyte)* strings = cast(const(ubyte)*)ctx.scene + Scene.sizeof
                          + ctx.scene.widget_capacity;
    if (cast(size_t)t.text_offset + t.text_length > ctx.scene.string_used)
        return layout_size(0.0f, 0.0f);
    const(char)* s = cast(const(char)*)(strings + t.text_offset);
    float tw = ui_measure_text(ctx.font, s, t.scale);
    return layout_size(tw, ctx.font.line_height * t.scale);
}

void text_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                        const(ubyte)* strings, uint string_used,
                        const(WidgetNode)* w,
                        const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < TextWidget.sizeof) return;
    const(TextWidget)* t = cast(const(TextWidget)*)w;
    if (cast(size_t)t.text_offset + t.text_length > string_used) return;
    const(char)* text = cast(const(char)*)(strings + t.text_offset);
    float tw = ui_measure_text(fi, text, t.scale);
    float x = w.x;
    if (t.text_align == 1) x = w.x + (w.w - tw) * 0.5f;
    else if (t.text_align == 2) x = w.x + w.w - tw;
    uint color = theme_text_color(t.style_role);
    pushText(c, fi, text, x, w.y, t.scale, color);
}
