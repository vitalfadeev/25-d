/* ui_layout/grid.d — сетка (Grid): фиксированное число колонок или auto-fill. */

module ui_layout.grid;

import cimports;
import ui_layout.types;

bool grid_validate(const(WidgetNode)* n, uint32_t size) {
    if (size < cast(uint32_t)GridLayout.sizeof) return false;
    const(GridLayout)* g = cast(const(GridLayout)*)n;
    return g.p.columns >= 0 && g.p.min_col_width >= 0.0f;
}

private int grid_columns(const(LayoutCtx)* ctx, const(GridLayout)* g,
                             float inner_w, int count) {
    cast(void)ctx;
    if (g.p.columns > 0) return g.p.columns;
    if (count <= 0) return 1;
    if (g.p.min_col_width > 0.0f && inner_w > 0.0f) {
        float gap = g.p.h.gap;
        int cols = cast(int)((inner_w + gap) / (g.p.min_col_width + gap));
        if (cols < 1) cols = 1;
        return cols;
    }
    return 1;
}

LayoutSize grid_measure(LayoutCtx* ctx, const(WidgetNode)* n,
                        float avail_w, float avail_h) {
    cast(void)avail_h;
    const(GridLayout)* g = cast(const(GridLayout)*)n;
    float inner_avail_w = avail_w - g.p.h.padding[0] - g.p.h.padding[2];
    if (inner_avail_w < 0.0f) inner_avail_w = 0.0f;

    int count = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (!layout_hidden(c)) count++;
        off = c.next_sibling;
    }
    int cols = grid_columns(ctx, g, inner_avail_w, count);
    float gap = g.p.h.gap;
    float cell_avail = inner_avail_w > 0.0f
                     ? (inner_avail_w - gap * cast(float)(cols - 1)) / cast(float)cols
                     : 0.0f;
    if (cell_avail < 0.0f) cell_avail = 0.0f;

    float total_h = 0.0f, max_w = 0.0f;
    int col = 0;
    float row_h = 0.0f;
    int rows = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        LayoutSize cs = ctx.measure_child(ctx, c, cell_avail, 0.0f);
        if (cs.w > max_w) max_w = cs.w;
        if (cs.h > row_h) row_h = cs.h;
        col++;
        if (col == cols) {
            total_h += row_h;
            rows++;
            if (rows > 1) total_h += gap;
            col = 0;
            row_h = 0.0f;
        }
        off = c.next_sibling;
    }
    if (col > 0) {
        total_h += row_h;
        rows++;
        if (rows > 1) total_h += gap;
    }

    float width;
    if (avail_w > 0.0f && inner_avail_w > 0.0f)
        width = inner_avail_w;
    else
        width = max_w * cast(float)cols + gap * cast(float)(cols - 1);
    return layout_size(width + g.p.h.padding[0] + g.p.h.padding[2],
                       total_h + g.p.h.padding[1] + g.p.h.padding[3]);
}

void grid_arrange(LayoutCtx* ctx, WidgetNode* n,
                  float x, float y, float w, float h) {
    GridLayout* g = cast(GridLayout*)n;
    float inner_x = x + g.p.h.padding[0];
    float inner_y = y + g.p.h.padding[1];
    float inner_w = w - g.p.h.padding[0] - g.p.h.padding[2];
    float inner_h = h - g.p.h.padding[1] - g.p.h.padding[3];
    if (inner_w < 0.0f) inner_w = 0.0f;
    if (inner_h < 0.0f) inner_h = 0.0f;

    int count = 0;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (!layout_hidden(c)) count++;
        off = c.next_sibling;
    }
    if (count == 0) return;

    int cols = grid_columns(ctx, g, inner_w, count);
    float gap = g.p.h.gap;
    float cell_w = (inner_w - gap * cast(float)(cols - 1)) / cast(float)cols;
    if (cell_w < 0.0f) cell_w = 0.0f;

    float rows_total = 0.0f;
    int row_count = 0;
    int col = 0;
    float row_h = 0.0f;
    for (int32_t off = n.first_child; off >= 0; ) {
        const(WidgetNode)* c = layout_node_const(ctx, off);
        if (!c) break;
        if (layout_hidden(c)) { off = c.next_sibling; continue; }
        float ch = layout_flexible(c.h_mode) ? c.min_h : c.h;
        if (ch > row_h) row_h = ch;
        col++;
        if (col == cols) {
            rows_total += row_h;
            row_count++;
            if (row_count > 1) rows_total += gap;
            col = 0; row_h = 0.0f;
        }
        off = c.next_sibling;
    }
    if (col > 0) {
        rows_total += row_h;
        row_count++;
        if (row_count > 1) rows_total += gap;
    }

    float extra_gap = 0.0f, start_y = inner_y;
    float leftover = inner_h - rows_total;
    if (leftover > 0.0f) {
        switch (g.p.h.main_align) {
            case LAYOUT_ALIGN_CENTER: start_y += leftover * 0.5f; break;
            case LAYOUT_ALIGN_END:    start_y += leftover; break;
            case LAYOUT_ALIGN_SPACE_BETWEEN:
                if (row_count > 1) extra_gap = leftover / cast(float)(row_count - 1);
                break;
            default: break;
        }
    }

    uint8_t ha = layout_align_cross(g.p.h.cross_align);
    uint8_t va = layout_align_cross(g.p.h.main_align);

    float y_cursor = start_y;
    int32_t row_start = n.first_child;
    while (row_start >= 0) {
        float rh = 0.0f;
        int row_visible = 0;
        int32_t cur = row_start;
        while (cur >= 0 && row_visible < cols) {
            const(WidgetNode)* c = layout_node_const(ctx, cur);
            if (!c) break;
            int32_t next = c.next_sibling;
            if (!layout_hidden(c)) {
                float ch = layout_flexible(c.h_mode) ? c.min_h : c.h;
                if (ch > rh) rh = ch;
                row_visible++;
            }
            cur = next;
        }
        if (row_visible == 0) break;

        int cidx = 0;
        cur = row_start;
        while (cur >= 0 && cidx < cols) {
            const(WidgetNode)* cc = layout_node_const(ctx, cur);
            if (!cc) break;
            int32_t next = cc.next_sibling;
            if (!layout_hidden(cc)) {
                float cw;
                if (cc.w_mode == SIZE_FILL ||
                    g.p.h.cross_align == LAYOUT_ALIGN_STRETCH)
                    cw = layout_clamp(cell_w, cc.min_w, cc.max_w);
                else
                    cw = layout_clamp(cc.w, cc.min_w, cc.max_w);
                float ch;
                if (cc.h_mode == SIZE_FILL ||
                    g.p.h.main_align == LAYOUT_ALIGN_STRETCH)
                    ch = layout_clamp(rh, cc.min_h, cc.max_h);
                else
                    ch = layout_clamp(cc.h, cc.min_h, cc.max_h);

                float cell_x = inner_x + cast(float)cidx * (cell_w + gap);
                float cx = cell_x + layout_align_pos(ha, cell_w, cw);
                float cy = y_cursor + layout_align_pos(va, rh, ch);

                WidgetNode* child = layout_node(ctx, cur);
                ctx.arrange_child(ctx, child, cx, cy, cw, ch);
                cidx++;
            }
            cur = next;
        }
        y_cursor += rh + gap + extra_gap;
        row_start = cur;
    }
}
