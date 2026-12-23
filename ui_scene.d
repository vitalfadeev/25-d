/* ui_scene.d — серверная работа со сценой: hit-test + разворачивание */

module ui_scene;

import cimports;

/* ============================================================
 * Hit-test по сцене
 * ============================================================
 * Возвращает смещение (offset в байтах от начала арены виджетов) topmost
 * виджета под курсором, или -1 если ничего не найдено. */
extern(C) int scene_hit_test(Scene* scene, float mx, float my) {
    if (!scene) return -1;
    uint32_t used = scene.widget_count;
    uint32_t cap  = scene.widget_capacity;
    if (used > cap) used = cap;

    int found = -1;
    uint32_t off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;

        float x, y, ww, hh;
        bool has_bounds = true;
        switch (w.type) {
            case WIDGET_RECT: {
                if (total < RectWidget.sizeof) { off += total; continue; }
                RectWidget* rw = cast(RectWidget*)w;
                x = rw.rect.x; y = rw.rect.y; ww = rw.rect.w; hh = rw.rect.h;
                break;
            }
            case WIDGET_BUTTON: {
                if (total < ButtonWidget.sizeof) { off += total; continue; }
                ButtonWidget* b = cast(ButtonWidget*)w;
                x = b.x; y = b.y; ww = b.w; hh = b.h;
                break;
            }
            case WIDGET_LISTVIEW: {
                if (total < ListviewWidget.sizeof) { off += total; continue; }
                ListviewWidget* lv = cast(ListviewWidget*)w;
                x = lv.x; y = lv.y; ww = lv.w; hh = lv.h;
                break;
            }
            case WIDGET_IMAGE: {
                if (total < ImageWidget.sizeof) { off += total; continue; }
                ImageWidget* img = cast(ImageWidget*)w;
                x = img.x; y = img.y; ww = img.w; hh = img.h;
                break;
            }
            case WIDGET_TEXTLINE: {
                if (total < TextlineWidget.sizeof) { off += total; continue; }
                TextlineWidget* t = cast(TextlineWidget*)w;
                x = t.x; y = t.y; ww = t.w; hh = t.h;
                break;
            }
            default:
                has_bounds = false;
                break;
        }
        if (has_bounds && mx >= x && mx < x + ww && my >= y && my < y + hh)
            found = cast(int)off; /* последний (верхний) победит */
        off += total;
    }
    return found;
}

/* ============================================================
 * Разворачивание одного виджета в примитивы
 * ============================================================ */
private void scene_expand_widget(UiLow* ui, ServerFontInfo* fi,
                                 const(uint8_t)* strings,
                                 uint32_t string_used,
                                 const(Widget)* w,
                                 const(ListviewScroll)* scrolls,
                                 uint32_t scroll_count) {
    switch (w.type) {
        case WIDGET_RECT: {
            if (w.size < RectWidget.sizeof) break;
            const(RectWidget)* rw = cast(const(RectWidget)*)w;
            /* RectInstance -> UIVertex rect (bg + corner radius) */
            uint32_t col = (cast(uint32_t)rw.rect.bg_r << 24) | (cast(uint32_t)rw.rect.bg_g << 16) |
                           (cast(uint32_t)rw.rect.bg_b << 8)  | cast(uint32_t)rw.rect.bg_a;
            pushRect(ui, rw.rect.x, rw.rect.y, rw.rect.w, rw.rect.h, col, rw.rect.corner_radius);
            break;
        }
        case WIDGET_TEXT: {
            if (w.size < TextWidget.sizeof) break;
            const(TextWidget)* t = cast(const(TextWidget)*)w;
            if (cast(size_t)t.text_offset + t.text_length <= string_used) {
                const(char)* text = cast(const(char)*)(strings + t.text_offset);
                pushText(ui, fi, text, t.x, t.y, t.scale, t.color);
            }
            break;
        }
        case WIDGET_BUTTON: {
            if (w.size < ButtonWidget.sizeof) break;
            const(ButtonWidget)* b = cast(const(ButtonWidget)*)w;
            if (cast(size_t)b.text_offset + b.text_length <= string_used) {
                ui_expand_button(ui, fi, strings, cast(ButtonWidget*)b);
            }
            break;
        }
        case WIDGET_LISTVIEW: {
            if (w.size < ListviewWidget.sizeof) break;
            ListviewWidget lv = *cast(const(ListviewWidget)*)w;
            size_t end = cast(size_t)lv.text_offset + lv.text_length;
            if (end > string_used) break;
            /* кап item_count по числу NUL'ов в срезе */
            const(uint8_t)* p = strings + lv.text_offset;
            int nuls = 0;
            for (size_t k = 0; k < lv.text_length; k++)
                if (p[k] == 0) nuls++;
            if (lv.item_count > nuls) lv.item_count = nuls;
            float visual = cast(float)listview_center_index(&lv);
            if (scrolls) {
                for (uint32_t s = 0; s < scroll_count; s++) {
                    if (scrolls[s].widget_id == lv.widget.widget_id) {
                        visual = scrolls[s].visual_index;
                        break;
                    }
                }
            }
            if (visual < 0.0f) visual = 0.0f;
            if (lv.item_count > 0 && visual > cast(float)(lv.item_count - 1))
                visual = cast(float)(lv.item_count - 1);
            ui_expand_listview(ui, fi, strings, &lv, visual);
            break;
        }
        case WIDGET_IMAGE: {
            if (w.size < ImageWidget.sizeof) break;
            const(ImageWidget)* img = cast(const(ImageWidget)*)w;
            ImageInstance inst = ImageInstance.init;
            inst.x = img.x;
            inst.y = img.y;
            inst.w = img.w;
            inst.h = img.h;
            ui_push_image(ui, &inst);
            break;
        }
        case WIDGET_TEXTLINE: {
            if (w.size < TextlineWidget.sizeof) break;
            const(TextlineWidget)* t = cast(const(TextlineWidget)*)w;
            if (cast(size_t)t.text_offset + t.text_length <= string_used) {
                ui_expand_textline(ui, fi, strings, cast(TextlineWidget*)t);
            }
            break;
        }
        default:
            break;
    }
}

/* ============================================================
 * Разворачивание всей сцены
 * ============================================================ */
extern(C) void scene_expand_widgets(UiLow* ui, ServerFontInfo* fi, Scene* scene,
                                    const(ListviewScroll)* scrolls,
                                    uint32_t scroll_count) {
    if (!ui || !fi || !scene) return;
    const(uint8_t)* strings = cast(const(uint8_t)*)scene_strings(scene);
    uint32_t used = scene.widget_count;      /* bytes used */
    uint32_t cap  = scene.widget_capacity;   /* bytes capacity */
    if (used > cap) used = cap;
    uint32_t su = scene.string_used;

    uint32_t off = 0;
    while (off + Widget.sizeof <= used) {
        Widget* w = scene_widget_at(scene, off);
        uint32_t total = w.size;
        if (total < Widget.sizeof || off + total > used) break;
        scene_expand_widget(ui, fi, strings, su, w, scrolls, scroll_count);
        off += total;
    }
}
