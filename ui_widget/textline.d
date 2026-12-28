/* ui_widget/textline.d — виджет TEXTLINE. */

module ui_widget.textline;

import cimports;
import ui_core.canvas;
import ui_core.text;
import ui_widget.style;
import ui_layout.types;
import ui_widget.types;
import server.theme;

bool textline_widget_hit(const(WidgetNode)* w, float mx, float my) {
    if (w.size < TextlineWidget.sizeof) return false;
    return mx >= w.x && mx < w.x + w.w &&
           my >= w.y && my < w.y + w.h;
}

LayoutSize textline_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w,
                                   float avail_w, float avail_h) {
    cast(void)avail_w; cast(void)avail_h;
    if (w.size < TextlineWidget.sizeof) return layout_size(0.0f, 0.0f);
    if (!ctx || !ctx.font) return layout_size(0.0f, 0.0f);
    const(TextlineWidget)* t = cast(const(TextlineWidget)*)w;
    float line_h = ctx.font.line_height * TL_TEXT_SCALE;
    float tw = 0.0f;
    if (ctx.scene) {
        const(ubyte)* strings = cast(const(ubyte)*)ctx.scene + Scene.sizeof
                              + ctx.scene.widget_capacity;
        if (cast(size_t)t.text_offset + t.text_length <= ctx.scene.string_used) {
            const(char)* text = cast(const(char)*)(strings + t.text_offset);
            tw = ui_measure_text(ctx.font, text, TL_TEXT_SCALE);
        }
    }
    return layout_size(tw + 2.0f * TL_TEXT_PAD + 4.0f,
                       line_h + 2.0f * TL_PAD_Y);
}

void textline_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                            const(ubyte)* strings, uint string_used,
                            const(WidgetNode)* w,
                            const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < TextlineWidget.sizeof) return;
    const(TextlineWidget)* t = cast(const(TextlineWidget)*)w;
    if (cast(size_t)t.text_offset + t.text_length > string_used) return;

    uint fg, bg, border, border_focus;
    theme_input_colors(t.style_role, &fg, &bg, &border, &border_focus);
    cast(void)bg; cast(void)border; cast(void)border_focus;

    float ox = w.x - TL_BORDER;
    float oy = w.y - TL_BORDER;
    float ow = w.w + 2.0f * TL_BORDER;
    float oh = w.h + 2.0f * TL_BORDER;
    pushTextlinePanel(c, ox, oy, ow, oh, t.focused ? 1 : 0);

    const(char)* text = cast(const(char)*)"";
    if (t.text_length > 0)
        text = cast(const(char)*)(strings + t.text_offset);

    float tx = w.x + TL_TEXT_PAD;
    float line_h = fi.line_height * TL_TEXT_SCALE;
    float ty = w.y + (w.h - line_h) * 0.5f;
    float max_w = w.w - 2.0f * TL_TEXT_PAD;
    if (max_w < 0.0f) max_w = 0.0f;

    char[512] buf;
    ui_truncate_text(fi, text, TL_TEXT_SCALE, max_w, buf.ptr, buf.length);
    if (buf[0])
        pushText(c, fi, buf.ptr, tx, ty, TL_TEXT_SCALE, fg);

    if (t.focused) {
        float caret_x = tx + ui_measure_text(fi, buf.ptr, TL_TEXT_SCALE) + 2.0f;
        float limit_x = w.x + w.w - TL_TEXT_PAD;
        if (caret_x > limit_x) caret_x = limit_x;
        pushRect(c, caret_x, ty, 2.0f, line_h, fg, 0.0f);
    }
}
