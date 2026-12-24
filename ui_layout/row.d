/* ui_layout/row.d — горизонтальный контейнер (Row). */

module ui_layout.row;

import cimports;
import ui_layout.types;

bool row_validate(const(WidgetNode)* n, uint32_t size) {
    cast(void)n;
    return size >= cast(uint32_t)LayoutWidget.sizeof;
}

LayoutSize row_measure(LayoutCtx* ctx, const(WidgetNode)* n,
                       float avail_w, float avail_h) {
    cast(void)avail_w;
    const(LayoutWidget)* lw = cast(const(LayoutWidget)*)n;
    float inner_avail_h = avail_h - lw.h.padding[1] - lw.h.padding[3];
    if (inner_avail_h < 0.0f) inner_avail_h = 0.0f;

    float sum_w = 0.0f, max_h = 0.0f;
    int count = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        LayoutSize cs = ctx.measure_child(ctx, c, 0.0f, inner_avail_h);
        float cw = layout_flexible(c.w_mode) ? c.min_w : cs.w;
        sum_w += cw;
        if (cs.h > max_h) max_h = cs.h;
        count++;
        off = c.next_sibling;
    }
    if (count > 1) sum_w += lw.h.gap * cast(float)(count - 1);
    return layout_size(sum_w + lw.h.padding[0] + lw.h.padding[2],
                       max_h + lw.h.padding[1] + lw.h.padding[3]);
}

void row_arrange(LayoutCtx* ctx, WidgetNode* n,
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
            if (layout_flexible(c.w_mode))
                flex_weight += layout_weight(c);
            else
                fixed_sum += c.w;
            count++;
        }
        off = c.next_sibling;
    }

    float gaps = count > 1 ? lw.h.gap * cast(float)(count - 1) : 0.0f;
    float remaining = inner_w - fixed_sum - gaps;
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

    float cursor = inner_x + start_off;
    int idx = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* cc = layout_node_const(ctx, off);
        if (!cc) break;
        int32_t next = cc.next_sibling;
        if (layout_hidden(cc)) { off = next; continue; }

        float cw;
        if (layout_flexible(cc.w_mode)) {
            float wgt = layout_weight(cc);
            cw = flex_weight > 0.0f ? remaining * wgt / flex_weight : 0.0f;
            cw = layout_clamp(cw, cc.min_w, cc.max_w);
        } else {
            cw = layout_clamp(cc.w, cc.min_w, cc.max_w);
        }

        float ch;
        uint8_t ca = lw.h.cross_align;
        if (cc.h_mode == SIZE_FILL || ca == LAYOUT_ALIGN_STRETCH) {
            ch = layout_clamp(inner_h, cc.min_h, cc.max_h);
        } else {
            ch = layout_clamp(cc.h, cc.min_h, cc.max_h);
        }
        float cy = inner_y;
        if (ca == LAYOUT_ALIGN_CENTER)
            cy = inner_y + layout_align_pos(LAYOUT_ALIGN_CENTER, inner_h, ch);
        else if (ca == LAYOUT_ALIGN_END)
            cy = inner_y + inner_h - ch;

        WidgetNode* child = layout_node(ctx, off);
        ctx.arrange_child(ctx, child, cursor, cy, cw, ch);
        cursor += cw + lw.h.gap + (idx + 1 < count ? extra_gap : 0.0f);
        idx++;
        off = next;
    }
}
