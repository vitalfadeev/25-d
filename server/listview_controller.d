/* server/listview_controller.d — навигация, плавный скролл и активация ListView. */

module server.listview_controller;

import cimports;
import sys.ipc;
import ui_core.scene;
import ui_widget.listview;
import ui_widget.types;
import server.client_slots;
import server.client_protocol;

private struct SelectCtx {
    int nav;
    int delta;
    int32_t* out_widget_id;
    int32_t* out_selected_index;
    int changed;
    int handled;
}

private bool select_cb(void* ctx, Scene* scene, uint32_t off, WidgetNode* n) {
    cast(void)scene; cast(void)off;
    SelectCtx* sc = cast(SelectCtx*)ctx;
    if (n.type != WIDGET_LISTVIEW || n.size < ListviewWidget.sizeof)
        return false;
    ListviewWidget* lv = cast(ListviewWidget*)n;
    if (lv.item_count <= 0) { sc.handled = 1; return true; }
    int32_t next;
    if (sc.nav == 1) next = 0;
    else if (sc.nav == 2) next = lv.item_count - 1;
    else next = lv.selected_index + sc.delta;
    if (next < 0) next = 0;
    if (next >= lv.item_count) next = lv.item_count - 1;
    if (next != lv.selected_index) {
        lv.selected_index = next;
        if (sc.out_widget_id) *sc.out_widget_id = n.widget_id;
        if (sc.out_selected_index) *sc.out_selected_index = next;
        sc.changed = 1;
    }
    sc.handled = 1;
    return true;
}

int server_change_listview_selection(Scene* scene, int nav, int delta,
                                     int32_t* out_widget_id,
                                     int32_t* out_selected_index) {
    if (!scene) return 0;
    SelectCtx sc;
    memset(&sc, 0, SelectCtx.sizeof);
    sc.nav = nav;
    sc.delta = delta;
    sc.out_widget_id = out_widget_id;
    sc.out_selected_index = out_selected_index;
    scene_walk_nodes(scene, &select_cb, &sc);
    return sc.changed;
}

private struct ScrollCtx {
    ClientSlot* slot;
    float dt;
    ListviewScroll* out_scrolls;
    uint32_t max_out;
    uint32_t* out_count;
    int* out_animating;
    int changed;
    int any_anim;
    uint out_n;
    ubyte[MAX_LV_SCROLL] seen;
}

private bool scroll_cb(void* ctx, Scene* scene, uint32_t off, WidgetNode* n) {
    cast(void)scene; cast(void)off;
    ScrollCtx* sc = cast(ScrollCtx*)ctx;
    if (n.type != WIDGET_LISTVIEW || n.size < ListviewWidget.sizeof)
        return false;
    ClientSlot* slot = sc.slot;
    ListviewWidget* lv = cast(ListviewWidget*)n;

    int si = -1;
    for (int k = 0; k < MAX_LV_SCROLL; k++) {
        if (slot.lv_anim[k].valid &&
            slot.lv_anim[k].widget_id == n.widget_id) {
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
        slot.lv_anim[si].widget_id = n.widget_id;
        slot.lv_anim[si].visual_index = target;
        sc.seen[si] = 1;
        sc.changed = 1;
    } else {
        sc.seen[si] = 1;
        float vis = slot.lv_anim[si].visual_index;
        if (lv.item_count <= 0) {
            if (vis != 0.0f) { vis = 0.0f; sc.changed = 1; }
        } else {
            float max_v = cast(float)(lv.item_count - 1);
            if (vis < 0.0f) { vis = 0.0f; sc.changed = 1; }
            if (vis > max_v) { vis = max_v; sc.changed = 1; }
            float diff = target - vis;
            if (diff != 0.0f) {
                float ad = diff < 0.0f ? -diff : diff;
                if (ad <= LV_SCROLL_EPS) {
                    vis = target;
                    sc.changed = 1;
                } else if (sc.dt > 0.0f) {
                    float alpha = sc.dt / (LV_SCROLL_TAU + sc.dt);
                    float step = diff * alpha;
                    float max_step = LV_SCROLL_MAX_SPEED * sc.dt;
                    if (step > max_step) step = max_step;
                    else if (step < -max_step) step = -max_step;
                    vis += step;
                    float rem = target - vis;
                    float arem = rem < 0.0f ? -rem : rem;
                    if (arem <= LV_SCROLL_EPS) vis = target;
                    sc.changed = 1;
                }
            }
            if (vis != target) sc.any_anim = 1;
        }
        slot.lv_anim[si].visual_index = vis;
    }

    if (sc.out_scrolls && sc.out_n < sc.max_out) {
        sc.out_scrolls[sc.out_n].widget_id = n.widget_id;
        sc.out_scrolls[sc.out_n].visual_index =
            slot.lv_anim[si].visual_index;
        sc.out_n++;
    }
    return false;
}

int server_update_listview_scroll(ClientSlot* slot, float dt,
                                  ListviewScroll* out_scrolls,
                                  uint32_t max_out,
                                  uint32_t* out_count,
                                  int* out_animating) {
    if (out_count) *out_count = 0;
    if (out_animating) *out_animating = 0;
    if (!slot || !slot.snapshot) return 0;

    ScrollCtx sc;
    memset(&sc, 0, ScrollCtx.sizeof);
    sc.slot = slot;
    sc.out_scrolls = out_scrolls;
    sc.max_out = max_out;
    sc.out_count = out_count;
    sc.out_animating = out_animating;
    sc.dt = dt;
    scene_walk_nodes(slot.snapshot, &scroll_cb, &sc);

    for (int k = 0; k < MAX_LV_SCROLL; k++) {
        if (slot.lv_anim[k].valid && !sc.seen[k])
            slot.lv_anim[k].valid = 0;
    }
    if (out_count) *out_count = sc.out_n;
    if (out_animating) *out_animating = sc.any_anim;
    return sc.changed;
}

private struct ActivateCtx {
    ClientSlot* slot;
    int mode; /* 0 = listview, 1 = button */
    int done;
}

private bool activate_cb(void* ctx, Scene* scene, uint32_t off, WidgetNode* n) {
    cast(void)scene; cast(void)off;
    ActivateCtx* ac = cast(ActivateCtx*)ctx;
    if (ac.mode == 0) {
        if (n.type == WIDGET_LISTVIEW && n.widget_id != WIDGET_ID_NONE &&
            n.size >= ListviewWidget.sizeof) {
            const(ListviewWidget)* lv = cast(const(ListviewWidget)*)n;
            if (lv.selected_index >= 0 && lv.selected_index < lv.item_count) {
                send_list_item_activated(ac.slot, n.widget_id,
                                         lv.selected_index);
                ac.done = 1;
                return true;
            }
        }
    } else {
        if (n.type == WIDGET_BUTTON && n.widget_id != WIDGET_ID_NONE &&
            n.size >= ButtonWidget.sizeof) {
            send_mouse_click(ac.slot, n.widget_id, 1,
                             n.x + n.w * 0.5f, n.y + n.h * 0.5f);
            ac.done = 1;
            return true;
        }
    }
    return false;
}

void server_activate_selected_widget(ClientSlot* slot) {
    if (!slot || !slot.snapshot) return;
    ActivateCtx ac;
    memset(&ac, 0, ActivateCtx.sizeof);
    ac.slot = slot;
    ac.mode = 0;
    scene_walk_nodes(slot.snapshot, &activate_cb, &ac);
    if (ac.done) return;
    ac.mode = 1;
    ac.done = 0;
    scene_walk_nodes(slot.snapshot, &activate_cb, &ac);
}

private struct ButtonActivateCtx {
    ClientSlot* slot;
};

private bool button_activate_cb(void* ctx, Scene* scene, uint32_t off,
                                WidgetNode* n) {
    cast(void)scene; cast(void)off;
    ButtonActivateCtx* bc = cast(ButtonActivateCtx*)ctx;
    if (n.type == WIDGET_BUTTON && n.widget_id != WIDGET_ID_NONE &&
        n.size >= ButtonWidget.sizeof) {
        send_button_activated(bc.slot, n.widget_id);
        return true;
    }
    return false;
}

void server_activate_button(ClientSlot* slot) {
    if (!slot || !slot.snapshot) return;
    ButtonActivateCtx bc;
    memset(&bc, 0, ButtonActivateCtx.sizeof);
    bc.slot = slot;
    scene_walk_nodes(slot.snapshot, &button_activate_cb, &bc);
}

private bool textline_cb(void* ctx, Scene* scene, uint32_t off, WidgetNode* n) {
    cast(void)scene; cast(void)off;
    if (n.type == WIDGET_TEXTLINE && n.size >= TextlineWidget.sizeof) {
        *cast(int*)ctx = 1;
        return true;
    }
    return false;
}

int scene_has_textline(Scene* scene) {
    if (!scene) return 0;
    int found = 0;
    scene_walk_nodes(scene, &textline_cb, &found);
    return found;
}
