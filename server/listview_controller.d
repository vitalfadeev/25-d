/* server/listview_controller.d — навигация, плавный скролл и активация ListView. */

module server.listview_controller;

import cimports;
import sys.ipc;
import ui_core.scene;
import ui_widget.listview;
import ui_widget.types;
import server.client_slots;
import server.client_protocol;

int server_change_listview_selection(Scene* scene, int nav, int delta,
                                     int32_t* out_widget_id,
                                     int32_t* out_selected_index) {
    if (!scene) return 0;
    uint used = scene_widgets_used(scene);
    uint off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* w;
        if (!scene_widget_bounds(scene, off, w)) break;
        if (w.type == WIDGET_LISTVIEW && w.size >= ListviewWidget.sizeof) {
            ListviewWidget* lv = cast(ListviewWidget*)scene_widget_at(scene, off);
            if (lv.item_count <= 0) return 0;
            int32_t next;
            if (nav == 1) next = 0;
            else if (nav == 2) next = lv.item_count - 1;
            else next = lv.selected_index + delta;
            if (next < 0) next = 0;
            if (next >= lv.item_count) next = lv.item_count - 1;
            if (next != lv.selected_index) {
                lv.selected_index = next;
                if (out_widget_id) *out_widget_id = w.widget_id;
                if (out_selected_index) *out_selected_index = next;
                return 1;
            }
            return 0;
        }
        off += w.size;
    }
    return 0;
}

int server_update_listview_scroll(ClientSlot* slot, float dt,
                                  ListviewScroll* out_scrolls,
                                  uint32_t max_out,
                                  uint32_t* out_count,
                                  int* out_animating) {
    if (out_count) *out_count = 0;
    if (out_animating) *out_animating = 0;
    if (!slot || !slot.scene) return 0;

    uint used = scene_widgets_used(slot.scene);
    int changed = 0;
    int any_anim = 0;
    uint out_n = 0;
    ubyte[MAX_LV_SCROLL] seen;
    memset(seen.ptr, 0, MAX_LV_SCROLL);

    uint off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* cw;
        if (!scene_widget_bounds(slot.scene, off, cw)) break;
        if (cw.type == WIDGET_LISTVIEW && cw.size >= ListviewWidget.sizeof) {
            ListviewWidget* lv = cast(ListviewWidget*)scene_widget_at(
                slot.scene, off);

            int si = -1;
            for (int k = 0; k < MAX_LV_SCROLL; k++) {
                if (slot.lv_anim[k].valid &&
                    slot.lv_anim[k].widget_id == cw.widget_id) {
                    si = k;
                    break;
                }
            }

            float target = 0.0f;
            if (lv.item_count > 0) {
                int32_t sel = lv.selected_index;
                if (sel < 0) sel = 0;
                if (sel >= lv.item_count) sel = lv.item_count - 1;
                target = cast(float)sel;
            }

            if (si < 0) {
                for (int k = 0; k < MAX_LV_SCROLL; k++) {
                    if (!slot.lv_anim[k].valid) { si = k; break; }
                }
                if (si < 0) si = 0;
                slot.lv_anim[si].valid = 1;
                slot.lv_anim[si].widget_id = cw.widget_id;
                slot.lv_anim[si].visual_index = target;
                seen[si] = 1;
                changed = 1;
            } else {
                seen[si] = 1;
                float vis = slot.lv_anim[si].visual_index;
                if (lv.item_count <= 0) {
                    if (vis != 0.0f) { vis = 0.0f; changed = 1; }
                } else {
                    float max_v = cast(float)(lv.item_count - 1);
                    if (vis < 0.0f) { vis = 0.0f; changed = 1; }
                    if (vis > max_v) { vis = max_v; changed = 1; }
                    float diff = target - vis;
                    if (diff != 0.0f) {
                        float ad = diff < 0.0f ? -diff : diff;
                        if (ad <= LV_SCROLL_EPS) {
                            vis = target;
                            changed = 1;
                        } else if (dt > 0.0f) {
                            float alpha = dt / (LV_SCROLL_TAU + dt);
                            float step = diff * alpha;
                            float max_step = LV_SCROLL_MAX_SPEED * dt;
                            if (step > max_step) step = max_step;
                            else if (step < -max_step) step = -max_step;
                            vis += step;
                            float rem = target - vis;
                            float arem = rem < 0.0f ? -rem : rem;
                            if (arem <= LV_SCROLL_EPS) vis = target;
                            changed = 1;
                        }
                    }
                    if (vis != target) any_anim = 1;
                }
                slot.lv_anim[si].visual_index = vis;
            }

            if (out_scrolls && out_n < max_out) {
                out_scrolls[out_n].widget_id = cw.widget_id;
                out_scrolls[out_n].visual_index =
                    slot.lv_anim[si].visual_index;
                out_n++;
            }
        }
        off += cw.size;
    }

    for (int k = 0; k < MAX_LV_SCROLL; k++) {
        if (slot.lv_anim[k].valid && !seen[k])
            slot.lv_anim[k].valid = 0;
    }
    if (out_count) *out_count = out_n;
    if (out_animating) *out_animating = any_anim;
    return changed;
}

void server_activate_selected_widget(ClientSlot* slot) {
    if (!slot || !slot.scene) return;
    uint used = scene_widgets_used(slot.scene);

    uint off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* cw;
        if (!scene_widget_bounds(slot.scene, off, cw)) break;
        if (cw.type == WIDGET_LISTVIEW && cw.widget_id != WIDGET_ID_NONE &&
            cw.size >= ListviewWidget.sizeof) {
            ListviewWidget* lv = cast(ListviewWidget*)scene_widget_at(
                slot.scene, off);
            if (lv.selected_index >= 0 && lv.selected_index < lv.item_count) {
                send_list_item_activated(slot, cw.widget_id,
                                         lv.selected_index);
                return;
            }
        }
        off += cw.size;
    }

    off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* cw;
        if (!scene_widget_bounds(slot.scene, off, cw)) break;
        if (cw.type == WIDGET_BUTTON && cw.widget_id != WIDGET_ID_NONE &&
            cw.size >= ButtonWidget.sizeof) {
            const(ButtonWidget)* b = cast(const(ButtonWidget)*)cw;
            send_mouse_click(slot, cw.widget_id, 1,
                             b.x + b.w * 0.5f, b.y + b.h * 0.5f);
            return;
        }
        off += cw.size;
    }
}

int scene_has_textline(const(Scene)* scene) {
    if (!scene) return 0;
    uint used = scene_widgets_used(scene);
    uint off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* w;
        if (!scene_widget_bounds(scene, off, w)) break;
        if (w.type == WIDGET_TEXTLINE && w.size >= TextlineWidget.sizeof)
            return 1;
        off += w.size;
    }
    return 0;
}
