/* ui_layout/stack.d — наложение детей друг на друга (Stack). */

module ui_layout.stack;

import cimports;
import ui_layout.types;

bool stack_validate(const(WidgetNode)* n, uint32_t size) {
    cast(void)n;
    return size >= cast(uint32_t)LayoutWidget.sizeof;
}

LayoutSize stack_measure(LayoutCtx* ctx, const(WidgetNode)* n,
                         float avail_w, float avail_h) {
    const(LayoutWidget)* lw = cast(const(LayoutWidget)*)n;
    float inner_avail_w = avail_w - lw.h.padding[0] - lw.h.padding[2];
    float inner_avail_h = avail_h - lw.h.padding[1] - lw.h.padding[3];
    if (inner_avail_w < 0.0f) inner_avail_w = 0.0f;
    if (inner_avail_h < 0.0f) inner_avail_h = 0.0f;

    float max_w = 0.0f, max_h = 0.0f;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        LayoutSize cs = ctx.measure_child(ctx, c, inner_avail_w, inner_avail_h);
        if (cs.w > max_w) max_w = cs.w;
        if (cs.h > max_h) max_h = cs.h;
        off = c.next_sibling;
    }
    return layout_size(max_w + lw.h.padding[0] + lw.h.padding[2],
                       max_h + lw.h.padding[1] + lw.h.padding[3]);
}

void stack_arrange(LayoutCtx* ctx, WidgetNode* n,
                   float x, float y, float w, float h) {
    LayoutWidget* lw = cast(LayoutWidget*)n;
    float inner_x = x + lw.h.padding[0];
    float inner_y = y + lw.h.padding[1];
    float inner_w = w - lw.h.padding[0] - lw.h.padding[2];
    float inner_h = h - lw.h.padding[1] - lw.h.padding[3];
    if (inner_w < 0.0f) inner_w = 0.0f;
    if (inner_h < 0.0f) inner_h = 0.0f;

    uint8_t ha = layout_align_cross(lw.h.cross_align);
    uint8_t va = layout_align_cross(lw.h.main_align);

    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* cc = layout_node_const(ctx, off);
        if (!cc) break;
        int32_t next = cc.next_sibling;
        if (layout_hidden(cc)) { off = next; continue; }

        float cw;
        if (cc.w_mode == SIZE_FILL || lw.h.cross_align == LAYOUT_ALIGN_STRETCH)
            cw = layout_clamp(inner_w, cc.min_w, cc.max_w);
        else
            cw = layout_clamp(cc.w, cc.min_w, cc.max_w);
        float ch;
        if (cc.h_mode == SIZE_FILL || lw.h.main_align == LAYOUT_ALIGN_STRETCH)
            ch = layout_clamp(inner_h, cc.min_h, cc.max_h);
        else
            ch = layout_clamp(cc.h, cc.min_h, cc.max_h);

        float cx = inner_x + layout_align_pos(ha, inner_w, cw);
        float cy = inner_y + layout_align_pos(va, inner_h, ch);

        WidgetNode* child = layout_node(ctx, off);
        ctx.arrange_child(ctx, child, cx, cy, cw, ch);
        off = next;
    }
}
