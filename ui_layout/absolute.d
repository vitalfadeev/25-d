/* ui_layout/absolute.d — абсолютное позиционирование детей (Absolute).
 * Координаты берутся из node.x_value / node.y_value относительно
 * внутренней области контейнера (с учётом padding). */

module ui_layout.absolute;

import cimports;
import ui_layout.types;

bool absolute_validate(const(WidgetNode)* n, uint32_t size) {
    cast(void)n;
    return size >= cast(uint32_t)LayoutWidget.sizeof;
}

LayoutSize absolute_measure(LayoutCtx* ctx, const(WidgetNode)* n,
                            float avail_w, float avail_h) {
    const(LayoutWidget)* lw = cast(const(LayoutWidget)*)n;
    float inner_avail_w = avail_w - lw.h.padding[0] - lw.h.padding[2];
    float inner_avail_h = avail_h - lw.h.padding[1] - lw.h.padding[3];
    if (inner_avail_w < 0.0f) inner_avail_w = 0.0f;
    if (inner_avail_h < 0.0f) inner_avail_h = 0.0f;

    float max_x = 0.0f, max_y = 0.0f;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        LayoutSize cs = ctx.measure_child(ctx, c, inner_avail_w, inner_avail_h);
        float r = c.x_value + cs.w;
        float b = c.y_value + cs.h;
        if (r > max_x) max_x = r;
        if (b > max_y) max_y = b;
        off = c.next_sibling;
    }
    return layout_size(max_x + lw.h.padding[0] + lw.h.padding[2],
                       max_y + lw.h.padding[1] + lw.h.padding[3]);
}

void absolute_arrange(LayoutCtx* ctx, WidgetNode* n,
                      float x, float y, float w, float h) {
    LayoutWidget* lw = cast(LayoutWidget*)n;
    float inner_x = x + lw.h.padding[0];
    float inner_y = y + lw.h.padding[1];
    float inner_w = w - lw.h.padding[0] - lw.h.padding[2];
    float inner_h = h - lw.h.padding[1] - lw.h.padding[3];
    if (inner_w < 0.0f) inner_w = 0.0f;
    if (inner_h < 0.0f) inner_h = 0.0f;

    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* cc = layout_node_const(ctx, off);
        if (!cc) break;
        int32_t next = cc.next_sibling;
        if (layout_hidden(cc)) { off = next; continue; }

        float cw = cc.w_mode == SIZE_FILL
                 ? layout_clamp(inner_w, cc.min_w, cc.max_w)
                 : layout_clamp(cc.w, cc.min_w, cc.max_w);
        float ch = cc.h_mode == SIZE_FILL
                 ? layout_clamp(inner_h, cc.min_h, cc.max_h)
                 : layout_clamp(cc.h, cc.min_h, cc.max_h);
        float cx = inner_x + cc.x_value;
        float cy = inner_y + cc.y_value;

        WidgetNode* child = layout_node(ctx, off);
        ctx.arrange_child(ctx, child, cx, cy, cw, ch);
        off = next;
    }
}
