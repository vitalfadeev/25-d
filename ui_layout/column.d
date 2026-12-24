/* ui_layout/column.d — вертикальный контейнер (Column). */

module ui_layout.column;

import cimports;
import ui_layout.types;

bool column_validate(const(WidgetNode)* n, uint32_t size) {
    cast(void)n;
    return size >= cast(uint32_t)LayoutWidget.sizeof;
}

LayoutSize column_measure(LayoutCtx* ctx, const(WidgetNode)* n,
                          float avail_w, float avail_h) {
    cast(void)avail_h;
    const(LayoutWidget)* lw = cast(const(LayoutWidget)*)n;
    float inner_avail_w = avail_w - lw.h.padding[0] - lw.h.padding[2];
    if (inner_avail_w < 0.0f) inner_avail_w = 0.0f;

    float sum_h = 0.0f, max_w = 0.0f;
    int count = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        LayoutSize cs = ctx.measure_child(ctx, c, inner_avail_w, 0.0f);
        float ch = layout_flexible(c.h_mode) ? c.min_h : cs.h;
        sum_h += ch;
        if (cs.w > max_w) max_w = cs.w;
        count++;
        off = c.next_sibling;
    }
    if (count > 1) sum_h += lw.h.gap * cast(float)(count - 1);
    return layout_size(max_w + lw.h.padding[0] + lw.h.padding[2],
                       sum_h + lw.h.padding[1] + lw.h.padding[3]);
}

void column_arrange(LayoutCtx* ctx, WidgetNode* n,
                    float x, float y, float w, float h) {
    LayoutWidget* lw = cast(LayoutWidget*)n;
    float inner_x = x + lw.h.padding[0];
    float inner_y = y + lw.h.padding[1];
    float inner_w = w - lw.h.padding[0] - lw.h.padding[2];
    float inner_h = h - lw.h.padding[1] - lw.h.padding[3];
    if (inner_w < 0.0f) inner_w = 0.0f;
    if (inner_h < 0.0f) inner_h = 0.0f;

    float fixed_sum = 0.0f;
    float flex_weight = 0.0f;
    int count = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (!layout_hidden(c)) {
            if (layout_flexible(c.h_mode))
                flex_weight += layout_weight(c);
            else
                fixed_sum += c.h;
            count++;
        }
        off = c.next_sibling;
    }

    float gaps = count > 1 ? lw.h.gap * cast(float)(count - 1) : 0.0f;
    float remaining = inner_h - fixed_sum - gaps;
    if (remaining < 0.0f) remaining = 0.0f;

    float start_off = 0.0f, extra_gap = 0.0f;
    if (flex_weight <= 0.0f) {
        switch (lw.h.main_align) {
            case LAYOUT_ALIGN_CENTER: start_off = remaining * 0.5f; break;
            case LAYOUT_ALIGN_END:    start_off = remaining; break;
            case LAYOUT_ALIGN_SPACE_BETWEEN:
                if (count > 1) extra_gap = remaining / cast(float)(count - 1);
                break;
            default: break;
        }
    }

    float cursor = inner_y + start_off;
    int idx = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* cc = layout_node_const(ctx, off);
        if (!cc) break;
        int32_t next = cc.next_sibling;
        if (layout_hidden(cc)) { off = next; continue; }

        float ch;
        if (layout_flexible(cc.h_mode)) {
            float wgt = layout_weight(cc);
            ch = flex_weight > 0.0f ? remaining * wgt / flex_weight : 0.0f;
            ch = layout_clamp(ch, cc.min_h, cc.max_h);
        } else {
            ch = layout_clamp(cc.h, cc.min_h, cc.max_h);
        }

        float cw;
        uint8_t ca = lw.h.cross_align;
        if (cc.w_mode == SIZE_FILL || ca == LAYOUT_ALIGN_STRETCH) {
            cw = layout_clamp(inner_w, cc.min_w, cc.max_w);
        } else {
            cw = layout_clamp(cc.w, cc.min_w, cc.max_w);
        }
        float cx = inner_x;
        if (ca == LAYOUT_ALIGN_CENTER)
            cx = inner_x + layout_align_pos(LAYOUT_ALIGN_CENTER, inner_w, cw);
        else if (ca == LAYOUT_ALIGN_END)
            cx = inner_x + inner_w - cw;
        else if (ca == LAYOUT_ALIGN_STRETCH && cw < inner_w)
            cx = inner_x;

        WidgetNode* child = layout_node(ctx, off);
        ctx.arrange_child(ctx, child, cx, cursor, cw, ch);
        cursor += ch + lw.h.gap + (idx + 1 < count ? extra_gap : 0.0f);
        idx++;
        off = next;
    }
}
