/* ui_widget/text.d — виджет TEXT. */

module ui_widget.text;

import cimports;
import ui_core.canvas;
import ui_core.text;
import ui_layout.types;
import ui_widget.types;
import server.theme;

private const(char)* TEXT_ELLIPSIS = cast(const(char)*)"...";
private enum size_t TEXT_ELLIPSIS_LEN = 3;

bool text_widget_hit(const(WidgetNode)* w, float mx, float my) {
    cast(void)w; cast(void)mx; cast(void)my;
    return false;
}

LayoutSize text_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w,
                               float avail_w, float avail_h) {
    cast(void)avail_h;
    if (w.size < TextWidget.sizeof) return layout_size(0.0f, 0.0f);
    const(TextWidget)* t = cast(const(TextWidget)*)w;
    if (!ctx || !ctx.font || !ctx.scene) return layout_size(0.0f, 0.0f);
    const(ubyte)* strings = cast(const(ubyte)*)ctx.scene + Scene.sizeof
                          + ctx.scene.widget_capacity;
    if (cast(size_t)t.text_offset + t.text_length > ctx.scene.string_used)
        return layout_size(0.0f, 0.0f);
    const(char)* s = cast(const(char)*)(strings + t.text_offset);

    float line_h = ctx.font.line_height * t.scale;
    if (t.text_mode != TEXT_MODE_WRAP) {
        float tw = ui_measure_text(ctx.font, s, t.scale);
        return layout_size(tw, line_h);
    }

    float natural = ui_measure_text(ctx.font, s, t.scale);
    float box_w;
    if (w.w_mode == SIZE_FIXED) {
        box_w = w.w_value;
    } else if (w.w_mode == SIZE_FILL || w.w_mode == SIZE_WEIGHT) {
        box_w = avail_w > 0.0f ? avail_w : natural;
    } else {
        box_w = natural;
        if (avail_w > 0.0f && box_w > avail_w) box_w = avail_w;
    }
    box_w = layout_clamp(box_w, w.min_w, w.max_w);
    if (box_w < 0.0f) box_w = 0.0f;

    size_t lines = 0;
    float max_line_w = 0.0f;
    ui_text_wrap_metrics(ctx.font, s, t.scale, box_w, &lines, &max_line_w);
    float out_w = max_line_w;
    if (box_w > 0.0f && out_w > box_w) out_w = box_w;
    return layout_size(out_w, cast(float)lines * line_h);
}

private float text_line_x(const(TextWidget)* t, float box_x, float box_w,
                          float line_w) {
    if (t.text_align == 1) return box_x + (box_w - line_w) * 0.5f;
    if (t.text_align == 2) return box_x + box_w - line_w;
    return box_x;
}

private void text_draw_ellipsis(UiCanvas* c, const(ServerFontInfo)* fi,
                                const(TextWidget)* t, const(UiTextEllipsis)* fit,
                                float box_x, float box_w, float y, uint color) {
    float x = text_line_x(t, box_x, box_w, fit.total_width);
    if (fit.length > 0 && fit.start)
        pushTextSpan(c, fi, fit.start, fit.length, x, y, t.scale, color);
    if (fit.truncated)
        pushTextSpan(c, fi, TEXT_ELLIPSIS, TEXT_ELLIPSIS_LEN,
                     x + fit.width, y, t.scale, color);
}

void text_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                        const(ubyte)* strings, uint string_used,
                        const(WidgetNode)* w,
                        const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < TextWidget.sizeof) return;
    const(TextWidget)* t = cast(const(TextWidget)*)w;
    if (cast(size_t)t.text_offset + t.text_length > string_used) return;
    if (w.w <= 0.0f || w.h <= 0.0f) return;
    const(char)* text = cast(const(char)*)(strings + t.text_offset);
    uint color = theme_text_color(t.style_role);
    float line_h = fi.line_height * t.scale;

    int old_clip = c.clip_enabled;
    float old_x0 = c.clip_x0;
    float old_y0 = c.clip_y0;
    float old_x1 = c.clip_x1;
    float old_y1 = c.clip_y1;
    ui_set_clip(c, w.x, w.y, w.w, w.h);

    if (t.text_mode != TEXT_MODE_WRAP) {
        UiTextEllipsis fit;
        ui_text_fit_ellipsis(fi, text, t.scale, w.w, &fit);
        text_draw_ellipsis(c, fi, t, &fit, w.x, w.w, w.y, color);
    } else if (line_h > 0.0f) {
        int max_lines = cast(int)((w.h / line_h) + 0.0001f);
        if (max_lines < 1) max_lines = 1;
        const(char)* cur = text;
        UiTextLine line;
        int drawn = 0;
        while (drawn < max_lines) {
            if (!ui_text_next_line(fi, t.scale, w.w, &cur, &line)) break;
            bool more = (*cur != '\0');
            float y = w.y + cast(float)drawn * line_h;
            if (drawn == max_lines - 1 && more) {
                UiTextEllipsis fit;
                ui_text_ellipsize_span(fi, line.start, line.length,
                                       t.scale, w.w, &fit);
                text_draw_ellipsis(c, fi, t, &fit, w.x, w.w, y, color);
            } else {
                float x = text_line_x(t, w.x, w.w, line.width);
                if (line.length > 0)
                    pushTextSpan(c, fi, line.start, line.length,
                                 x, y, t.scale, color);
            }
            drawn++;
        }
    }

    if (old_clip) {
        c.clip_enabled = 1;
        c.clip_x0 = old_x0; c.clip_y0 = old_y0;
        c.clip_x1 = old_x1; c.clip_y1 = old_y1;
    } else {
        ui_clear_clip(c);
    }
}
