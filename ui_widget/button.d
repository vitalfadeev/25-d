/* ui_widget/button.d — виджет BUTTON. */

module ui_widget.button;

import cimports;
import ui_core.canvas;
import ui_core.color;
import ui_core.text;
import ui_widget.style;
import ui_layout.types;
import ui_widget.types;
import server.theme;

bool button_widget_hit(const(WidgetNode)* w, float mx, float my) {
    if (w.size < ButtonWidget.sizeof) return false;
    return mx >= w.x && mx < w.x + w.w &&
           my >= w.y && my < w.y + w.h;
}

LayoutSize button_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w,
                                 float avail_w, float avail_h) {
    cast(void)avail_w; cast(void)avail_h;
    if (w.size < ButtonWidget.sizeof) return layout_size(0.0f, 0.0f);
    if (!ctx || !ctx.font || !ctx.scene) return layout_size(0.0f, 0.0f);
    const(ButtonWidget)* b = cast(const(ButtonWidget)*)w;
    const(ubyte)* strings = cast(const(ubyte)*)ctx.scene + Scene.sizeof
                          + ctx.scene.widget_capacity;
    if (cast(size_t)b.text_offset + b.text_length > ctx.scene.string_used)
        return layout_size(0.0f, 0.0f);
    const(char)* text = cast(const(char)*)(strings + b.text_offset);
    float tw = ui_measure_text(ctx.font, text, BTN_TEXT_SCALE);
    float th = ctx.font.line_height * BTN_TEXT_SCALE;
    return layout_size(tw + 2.0f * BTN_PAD_X, th + 2.0f * BTN_PAD_Y);
}

private void button_expand_legacy(UiCanvas* c, const(ButtonWidget)* b,
                                  uint bg, float glass) {
    const(WidgetNode)* w = &b.node;

    /* Радиус = h/2 => слева и справа полукруги */
    float radius = w.h * 0.5f;
    if (radius > w.w * 0.5f) radius = w.w * 0.5f;

    /* Внешняя обводка: на половину темнее фона */
    uint outer = darken_rgba(bg, 1, 2);
    pushRect(c, w.x, w.y, w.w, w.h, outer, radius);

    /* Внутренняя белая обводка 2px */
    float ix = w.x + 2.0f;
    float iy = w.y + 2.0f;
    float iw = w.w - 4.0f;
    float ih = w.h - 4.0f;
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
    pushRect(c, fx, fy, fw, fh, bg, ir2);

    /* Стеклянные блики (яркость задаётся glass_scale) */
    float hl_pad = 2.0f;
    float hl_h = fh * 0.48f;
    float hl_r = ir2 - hl_pad;
    if (hl_r < 0.0f) hl_r = 0.0f;
    pushRect(c, fx + hl_pad, fy + hl_pad, fw - 2.0f * hl_pad, hl_h,
             scale_alpha(0xFFFFFF38u, glass), hl_r);
    float hl2_h = fh * 0.22f;
    pushRect(c, fx + hl_pad, fy + fh - hl2_h - hl_pad, fw - 2.0f * hl_pad, hl2_h,
             scale_alpha(0xFFFFFF14u, glass), hl_r);
}

void button_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                          const(ubyte)* strings, uint string_used,
                          const(WidgetNode)* w,
                          const(ListviewScroll)* scrolls, uint scroll_count) {
    cast(void)scrolls; cast(void)scroll_count;
    if (w.size < ButtonWidget.sizeof) return;
    const(ButtonWidget)* b = cast(const(ButtonWidget)*)w;
    if (cast(size_t)b.text_offset + b.text_length > string_used) return;

    uint fg, bg;
    theme_button_colors(b.style_role, &fg, &bg);

    float glass = b.glass_scale;
    if (glass <= 0.0f) glass = 1.0f;

    ButtonGpu desc;
    desc.x = w.x;
    desc.y = w.y;
    desc.w = w.w;
    desc.h = w.h;
    desc.role = cast(float)theme_button_role_slot(b.style_role);
    desc.gloss_top = cast(float)(scale_alpha(0xFFFFFF38u, glass) & 0xFFu) / 255.0f;
    desc.gloss_bottom = cast(float)(scale_alpha(0xFFFFFF14u, glass) & 0xFFu) / 255.0f;

    int button_index = canvas_add_button(c, &desc);
    if (button_index >= 0) {
        pushButtonPanel(c, w.x, w.y, w.w, w.h, button_index);
    } else {
        button_expand_legacy(c, b, bg, glass);
    }

    /* Текст по центру */
    const(char)* text = cast(const(char)*)(strings + b.text_offset);
    if (text[0]) {
        float tw = ui_measure_text(fi, text, BTN_TEXT_SCALE);
        float th = fi.line_height * BTN_TEXT_SCALE;
        pushText(c, fi, text,
                 w.x + (w.w - tw) * 0.5f,
                 w.y + (w.h - th) * 0.5f,
                 BTN_TEXT_SCALE, fg);
    }
}
