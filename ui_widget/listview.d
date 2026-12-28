/* ui_widget/listview.d — виджет LISTVIEW: геометрия и раскладка. */

module ui_widget.listview;

import cimports;
import ui_core.canvas;
import ui_core.color;
import ui_core.text;
import ui_widget.style;
import ui_layout.types;
import ui_widget.types;
import server.theme;

/* Запас строк сверх видимых, чтобы шейдерный скролл не пересобирал VBO каждый кадр. */
enum int LV_WINDOW_MARGIN = 4;

/* Геометрия ListView: выбранная строка всегда находится ровно по центру. */
int32_t listview_center_index(const(ListviewWidget)* lv) {
    if (lv.item_count <= 0) return 0;
    int32_t idx = lv.selected_index;
    if (idx < 0) idx = 0;
    if (idx >= lv.item_count) idx = lv.item_count - 1;
    return idx;
}

float listview_center_row_top(const(ListviewWidget)* lv) {
    return lv.node.y + (lv.node.h - LV_ROW_H) * 0.5f;
}

float listview_row_top(const(ListviewWidget)* lv, int32_t index) {
    return listview_center_row_top(lv)
         + (cast(float)index - cast(float)listview_center_index(lv)) * LV_ROW_H;
}

int32_t listview_row_at_y(const(ListviewWidget)* lv, float y) {
    float rel = (y - listview_center_row_top(lv)) / LV_ROW_H;
    int32_t delta = cast(int32_t)rel;
    if (cast(float)delta > rel) delta--;
    return listview_center_index(lv) + delta;
}

LayoutSize listview_widget_measure(LayoutCtx* ctx, const(WidgetNode)* w,
                                   float avail_w, float avail_h) {
    cast(void)avail_w; cast(void)avail_h;
    if (w.size < ListviewWidget.sizeof) return layout_size(0.0f, 0.0f);
    const(ListviewWidget)* lv = cast(const(ListviewWidget)*)w;
    int items = lv.item_count > 0 ? lv.item_count : 0;
    float h = cast(float)items * LV_ROW_H + 2.0f * LV_BORDER;
    float max_w = 0.0f;
    if (ctx && ctx.font && ctx.scene) {
        const(ubyte)* strings = cast(const(ubyte)*)ctx.scene + Scene.sizeof
                              + ctx.scene.widget_capacity;
        if (cast(size_t)lv.text_offset + lv.text_length <= ctx.scene.string_used) {
            const(char)* p = cast(const(char)*)(strings + lv.text_offset);
            const(char)* end = p + lv.text_length;
            for (int i = 0; i < items && p < end; i++) {
                float tw = ui_measure_text(ctx.font, p, LV_TEXT_SCALE);
                if (tw > max_w) max_w = tw;
                while (p < end && *p) p++;
                if (p < end) p++;
            }
        }
    }
    if (items <= 0) h = LV_ROW_H + 2.0f * LV_BORDER;
    return layout_size(max_w + 2.0f * LV_TEXT_PAD + 2.0f * LV_BORDER, h);
}

bool listview_widget_hit(const(WidgetNode)* w, float mx, float my) {
    if (w.size < ListviewWidget.sizeof) return false;
    const(ListviewWidget)* lv = cast(const(ListviewWidget)*)w;
    return mx >= lv.node.x && mx < lv.node.x + lv.node.w &&
           my >= lv.node.y && my < lv.node.y + lv.node.h;
}

void listview_widget_expand(UiCanvas* c, const(ServerFontInfo)* fi,
                            const(ubyte)* strings, uint string_used,
                            const(WidgetNode)* w,
                            const(ListviewScroll)* scrolls, uint scroll_count) {
    if (w.size < ListviewWidget.sizeof) return;
    ListviewWidget lv = *cast(const(ListviewWidget)*)w;
    size_t end = cast(size_t)lv.text_offset + lv.text_length;
    if (end > string_used) return;

    /* Кап item_count по числу NUL'ов в срезе строк. */
    const(ubyte)* p0 = strings + lv.text_offset;
    int nuls = 0;
    for (size_t k = 0; k < lv.text_length; k++)
        if (p0[k] == 0) nuls++;
    if (lv.item_count > nuls) lv.item_count = nuls;

    float visual = cast(float)listview_center_index(&lv);
    if (scrolls) {
        for (uint s = 0; s < scroll_count; s++) {
            if (scrolls[s].widget_id == lv.node.widget_id) {
                visual = scrolls[s].visual_index;
                break;
            }
        }
    }
    if (visual < 0.0f) visual = 0.0f;
    if (lv.item_count > 0 && visual > cast(float)(lv.item_count - 1))
        visual = cast(float)(lv.item_count - 1);

    listview_expand_visual(c, fi, strings, &lv, visual);
}

private void listview_expand_visual(UiCanvas* c, const(ServerFontInfo)* fi,
                                    const(ubyte)* strings,
                                    const(ListviewWidget)* lv,
                                    float visual_index) {
    if (lv.item_count <= 0) visual_index = 0.0f;
    else {
        if (visual_index < 0.0f) visual_index = 0.0f;
        float max_v = cast(float)(lv.item_count - 1);
        if (visual_index > max_v) visual_index = max_v;
    }

    float ix = lv.node.x + LV_BORDER;
    float iy = lv.node.y + LV_BORDER;
    float iw = lv.node.w - 2.0f * LV_BORDER;
    float ih = lv.node.h - 2.0f * LV_BORDER;
    float listview_top = iy;
    float listview_bottom = iy + ih;
    float center_top = listview_center_row_top(lv);

    int emit_first = lv.item_count;
    int emit_last = -1;
    if (iw > 0.0f && ih > 0.0f && lv.item_count > 0) {
        float expanded_top = listview_top - cast(float)LV_WINDOW_MARGIN * LV_ROW_H;
        float expanded_bottom = listview_bottom + cast(float)LV_WINDOW_MARGIN * LV_ROW_H;
        for (int i = 0; i < lv.item_count; i++) {
            float ry = center_top + (cast(float)i - visual_index) * LV_ROW_H;
            if (ry < expanded_bottom && ry + LV_ROW_H > expanded_top) {
                if (emit_first > i) emit_first = i;
                emit_last = i;
            }
        }
    }

    ListViewGpu desc;
    desc.widget_id = lv.node.widget_id;
    desc.x = lv.node.x;
    desc.y = lv.node.y;
    desc.w = lv.node.w;
    desc.h = lv.node.h;
    desc.visual_index = visual_index;
    desc.base_visual = visual_index;
    desc.selected_index = lv.selected_index;
    desc.item_count = lv.item_count;
    desc.row_first = emit_first;
    desc.row_last = emit_last;
    int list_idx = canvas_add_listview(c, &desc);
    if (list_idx < 0) {
        listview_expand_visual_legacy(c, fi, strings, lv, visual_index);
        return;
    }

    pushListViewPanel(c, lv.node.x, lv.node.y, lv.node.w, lv.node.h, list_idx);
    if (iw <= 0.0f || ih <= 0.0f) return;

    const(char)* text_start = cast(const(char)*)(strings + lv.text_offset);
    ui_set_clip(c, ix, iy, iw, ih);

    /* Текст строк: цвет/затухание/выделение считает вершинный шейдер. */
    const(char)* p = text_start;
    for (int i = 0; i < lv.item_count; i++) {
        const(char)* item_str = p;
        while (*p) p++;
        p++;

        if (i < emit_first || i > emit_last) continue;

        float ry = center_top + (cast(float)i - visual_index) * LV_ROW_H;

        const(char)* left_str = item_str;
        const(char)* right_str = null;
        char[256] left_buf;
        for (const(char)* q = item_str; *q; q++) {
            if (*q == '\t') {
                size_t len = cast(size_t)(q - item_str);
                if (len >= left_buf.length) len = left_buf.length - 1;
                memcpy(left_buf.ptr, item_str, len);
                left_buf[len] = '\0';
                left_str = left_buf.ptr;
                right_str = q + 1;
                break;
            }
        }

        float line_h = fi.line_height * LV_TEXT_SCALE;
        float ty = ry + (LV_ROW_H - line_h) * 0.5f;

        char[64] right_buf;
        const(char)* draw_right = null;
        float right_w = 0.0f;
        if (right_str && right_str[0]) {
            ui_truncate_text(fi, right_str, LV_TEXT_SCALE,
                             iw - 2.0f * LV_TEXT_PAD,
                             right_buf.ptr, right_buf.length);
            if (right_buf[0]) {
                draw_right = right_buf.ptr;
                right_w = ui_measure_text(fi, draw_right, LV_TEXT_SCALE);
            }
        }

        float left_max_w = iw - 2.0f * LV_TEXT_PAD;
        if (draw_right) {
            left_max_w -= right_w + LV_TEXT_PAD;
            if (left_max_w < 0.0f) left_max_w = 0.0f;
        }

        char[256] buf;
        ui_truncate_text(fi, left_str, LV_TEXT_SCALE,
                         left_max_w, buf.ptr, buf.length);
        pushListViewText(c, fi, buf.ptr,
                         ix + LV_TEXT_PAD,
                         ty,
                         LV_TEXT_SCALE, 0xFFFFFFFFu, list_idx, i);

        if (draw_right) {
            pushListViewText(c, fi, draw_right,
                             ix + iw - LV_TEXT_PAD - right_w,
                             ty,
                             LV_TEXT_SCALE, 0xFFFFFFFFu, list_idx, i);
        }
    }

    ui_clear_clip(c);
}

/* Запасной путь для списков сверх MAX_UI_LISTVIEWS: старая CPU-отрисовка. */
private void listview_expand_visual_legacy(UiCanvas* c, const(ServerFontInfo)* fi,
                                           const(ubyte)* strings,
                                           const(ListviewWidget)* lv,
                                           float visual_index) {
    uint fg, bg, selected_fg, selected_bg, row_even, row_odd;
    theme_listview_colors(lv.style_role, &fg, &bg, &selected_fg, &selected_bg, &row_even, &row_odd);

    pushRect(c, lv.node.x, lv.node.y, lv.node.w, lv.node.h, bg, LV_CORNER);

    float ix = lv.node.x + LV_BORDER;
    float iy = lv.node.y + LV_BORDER;
    float iw = lv.node.w - 2.0f * LV_BORDER;
    float ih = lv.node.h - 2.0f * LV_BORDER;
    if (iw <= 0 || ih <= 0) return;

    if (lv.item_count <= 0) visual_index = 0.0f;
    else {
        if (visual_index < 0.0f) visual_index = 0.0f;
        float max_v = cast(float)(lv.item_count - 1);
        if (visual_index > max_v) visual_index = max_v;
    }

    float listview_top = iy;
    float listview_bottom = iy + ih;
    float center_top = listview_center_row_top(lv);
    float center_y = lv.node.y + lv.node.h * 0.5f;
    const(char)* text_start = cast(const(char)*)(strings + lv.text_offset);

    ui_set_clip(c, ix, iy, iw, ih);

    const(char)* p = text_start;
    for (int i = 0; i < lv.item_count; i++) {
        while (*p) p++;
        p++;

        float ry = center_top + (cast(float)i - visual_index) * LV_ROW_H;
        if (ry >= listview_bottom || ry + LV_ROW_H <= listview_top)
            continue;

        uint row_bg = (i & 1) ? row_even : row_odd;
        pushRect(c, ix, ry, iw, LV_ROW_H, row_bg, 0.0f);
    }

    {
        float row_r = LV_CORNER - LV_BORDER;
        float bw = 2.0f;
        pushRect(c, ix, center_top, iw, LV_ROW_H,
                 darken_rgba(fg, 2, 3), row_r);

        float bx = ix + bw;
        float by = center_top + bw;
        float bwid = iw - 2.0f * bw;
        float bhei = LV_ROW_H - 2.0f * bw;
        float br = row_r - bw;
        if (br < 0.0f) br = 0.0f;
        if (bwid > 0.0f && bhei > 0.0f) {
            pushRect(c, bx, by, bwid, bhei,
                     darken_rgba(selected_bg, 4, 9), br);

            float hl_pad = 2.0f;
            float hl_r = br - hl_pad;
            if (hl_r < 0.0f) hl_r = 0.0f;

            float hl_h = bhei * 0.48f;
            pushRect(c, bx + hl_pad, by + hl_pad,
                     bwid - 2.0f * hl_pad, hl_h,
                     0xFFFFFF19u, hl_r);

            float hl2_h = bhei * 0.22f;
            pushRect(c, bx + hl_pad, by + bhei - hl2_h - hl_pad,
                     bwid - 2.0f * hl_pad, hl2_h,
                     0xFFFFFF09u, hl_r);
        }
    }

    p = text_start;
    for (int i = 0; i < lv.item_count; i++) {
        const(char)* item_str = p;
        while (*p) p++;
        p++;

        float ry = center_top + (cast(float)i - visual_index) * LV_ROW_H;
        if (ry >= listview_bottom || ry + LV_ROW_H <= listview_top)
            continue;

        uint row_fg;
        if (i == lv.selected_index) {
            row_fg = selected_fg;
        } else {
            row_fg = fg;
            float row_center = ry + LV_ROW_H * 0.5f;
            float t;
            if (row_center < center_y) {
                float span = center_y - lv.node.y;
                t = span > 0.0f ? (center_y - row_center) / span : 1.0f;
            } else {
                float span = (lv.node.y + lv.node.h) - center_y;
                t = span > 0.0f ? (row_center - center_y) / span : 1.0f;
            }
            row_fg = mix_rgb(row_fg, bg, t);
        }

        const(char)* left_str = item_str;
        const(char)* right_str = null;
        char[256] left_buf;
        for (const(char)* q = item_str; *q; q++) {
            if (*q == '\t') {
                size_t len = cast(size_t)(q - item_str);
                if (len >= left_buf.length) len = left_buf.length - 1;
                memcpy(left_buf.ptr, item_str, len);
                left_buf[len] = '\0';
                left_str = left_buf.ptr;
                right_str = q + 1;
                break;
            }
        }

        float line_h = fi.line_height * LV_TEXT_SCALE;
        float ty = ry + (LV_ROW_H - line_h) * 0.5f;

        char[64] right_buf;
        const(char)* draw_right = null;
        float right_w = 0.0f;
        if (right_str && right_str[0]) {
            ui_truncate_text(fi, right_str, LV_TEXT_SCALE,
                             iw - 2.0f * LV_TEXT_PAD,
                             right_buf.ptr, right_buf.length);
            if (right_buf[0]) {
                draw_right = right_buf.ptr;
                right_w = ui_measure_text(fi, draw_right, LV_TEXT_SCALE);
            }
        }

        float left_max_w = iw - 2.0f * LV_TEXT_PAD;
        if (draw_right) {
            left_max_w -= right_w + LV_TEXT_PAD;
            if (left_max_w < 0.0f) left_max_w = 0.0f;
        }

        char[256] buf;
        ui_truncate_text(fi, left_str, LV_TEXT_SCALE,
                         left_max_w, buf.ptr, buf.length);
        pushText(c, fi, buf.ptr,
                 ix + LV_TEXT_PAD,
                 ty,
                 LV_TEXT_SCALE, row_fg);

        if (draw_right) {
            pushText(c, fi, draw_right,
                     ix + iw - LV_TEXT_PAD - right_w,
                     ty,
                     LV_TEXT_SCALE, row_fg);
        }
    }

    ui_clear_clip(c);
}
