/* ui_layout/flex.d — гибкий поток с переносом по строкам (Flex). */

module ui_layout.flex;

import cimports;
import ui_layout.types;

bool flex_validate(const(WidgetNode)* n, uint32_t size) {
    if (size < cast(uint32_t)FlexLayout.sizeof) return false;
    const(FlexLayout)* f = cast(const(FlexLayout)*)n;
    return f.p.line_gap >= 0.0f;
}

LayoutSize flex_measure(LayoutCtx* ctx, const(WidgetNode)* n,
                        float avail_w, float avail_h) {
    const(FlexLayout)* f = cast(const(FlexLayout)*)n;
    float inner_avail_w = avail_w - f.p.h.padding[0] - f.p.h.padding[2];
    float inner_avail_h = avail_h - f.p.h.padding[1] - f.p.h.padding[3];
    if (inner_avail_w < 0.0f) inner_avail_w = 0.0f;
    if (inner_avail_h < 0.0f) inner_avail_h = 0.0f;

    float total_h = 0.0f, max_line_w = 0.0f;
    float line_w = 0.0f, line_h = 0.0f;
    int line_items = 0, lines = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        LayoutSize cs = ctx.measure_child(ctx, c, inner_avail_w, inner_avail_h);
        float cw = cs.w;
        if (line_items > 0 && inner_avail_w > 0.0f &&
            line_w + f.p.h.gap + cw > inner_avail_w) {
            if (line_w > max_line_w) max_line_w = line_w;
            total_h += line_h + f.p.line_gap;
            lines++;
            line_w = 0.0f; line_h = 0.0f; line_items = 0;
        }
        if (line_items > 0) line_w += f.p.h.gap;
        line_w += cw;
        if (cs.h > line_h) line_h = cs.h;
        line_items++;
        off = c.next_sibling;
    }
    if (line_items > 0) {
        if (line_w > max_line_w) max_line_w = line_w;
        total_h += line_h;
        lines++;
    }
    return layout_size(max_line_w + f.p.h.padding[0] + f.p.h.padding[2],
                       total_h + f.p.h.padding[1] + f.p.h.padding[3]);
}

void flex_arrange(LayoutCtx* ctx, WidgetNode* n,
                  float x, float y, float w, float h) {
    FlexLayout* f = cast(FlexLayout*)n;
    float inner_x = x + f.p.h.padding[0];
    float inner_y = y + f.p.h.padding[1];
    float inner_w = w - f.p.h.padding[0] - f.p.h.padding[2];
    float inner_h = h - f.p.h.padding[1] - f.p.h.padding[3];
    if (inner_w < 0.0f) inner_w = 0.0f;
    if (inner_h < 0.0f) inner_h = 0.0f;

    float gap = f.p.h.gap;
    uint8_t va = layout_align_cross(f.p.h.cross_align);

    float y_cursor = inner_y;
    int32_t line_start = n.first_child;
    while (line_start >= 0) {
        /* Определяем состав строки и её ширину/высоту. */
        float line_w = 0.0f, line_h = 0.0f;
        int line_items = 0;
        int32_t cur = line_start;
        while (cur >= 0) {
            const(WidgetNode)* c = layout_node_const(ctx, cur);
            if (!c) break;
            int32_t next = c.next_sibling;
            if (layout_hidden(c)) { cur = next; continue; }
            float cw = c.w;
            if (line_items > 0 && inner_w > 0.0f &&
                line_w + gap + cw > inner_w) break;
            if (line_items > 0) line_w += gap;
            line_w += cw;
            if (c.h > line_h) line_h = c.h;
            line_items++;
            cur = next;
        }
        if (line_items == 0) break;

        float extra_gap = 0.0f, start_x = inner_x;
        float leftover = inner_w - line_w;
        if (leftover > 0.0f) {
            switch (f.p.h.main_align) {
                case LAYOUT_ALIGN_CENTER: start_x += leftover * 0.5f; break;
                case LAYOUT_ALIGN_END:    start_x += leftover; break;
                case LAYOUT_ALIGN_SPACE_BETWEEN:
                    if (line_items > 1)
                        extra_gap = leftover / cast(float)(line_items - 1);
                    break;
                default: break;
            }
        }

        float x_cursor = start_x;
        int idx = 0;
        int32_t ccur = line_start;
        while (ccur >= 0 && idx < line_items) {
            const(WidgetNode)* cc = layout_node_const(ctx, ccur);
            if (!cc) break;
            int32_t next = cc.next_sibling;
            if (layout_hidden(cc)) { ccur = next; continue; }
            float cw = cc.w;
            float ch;
            if (cc.h_mode == SIZE_FILL ||
                f.p.h.cross_align == LAYOUT_ALIGN_STRETCH)
                ch = layout_clamp(line_h, cc.min_h, cc.max_h);
            else
                ch = layout_clamp(cc.h, cc.min_h, cc.max_h);
            float cy = y_cursor + layout_align_pos(va, line_h, ch);

            WidgetNode* child = layout_node(ctx, ccur);
            ctx.arrange_child(ctx, child, x_cursor, cy, cw, ch);
            x_cursor += cw + gap + (idx + 1 < line_items ? extra_gap : 0.0f);
            idx++;
            ccur = next;
        }
        y_cursor += line_h + f.p.line_gap;
        line_start = cur;
    }
}
