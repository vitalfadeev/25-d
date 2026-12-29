/* server/input.d — обработка мыши и клавиатуры активного клиента. */

module server.input;

import cimports;
import sys.utf8;
import ui_core.scene;
import ui_widget.listview;
import server.server;
import server.client_slots;
import server.client_protocol;
import server.listview_controller;
import server.scene_query;
import server.scene_layout;

private ClientSlot* active_slot(Server* s) {
    if (s.active_slot < 0 || s.active_slot >= MAX_CLIENTS) return null;
    ClientSlot* slot = &s.clients[s.active_slot];
    return slot.active ? slot : null;
}

private void handle_listview_click(Server* s, ClientSlot* slot,
                                   ListviewWidget* lv, float fx, float fy) {
    if (!slot || !lv || lv.item_count <= 0) return;

    int32_t row = listview_row_at_y(lv, fy);
    if (row < 0 || row >= lv.item_count) {
        slot.last_lv_click_valid = 0;
        return;
    }

    uint64_t now = cb_now_ms();
    int is_double = 0;
    if (slot.last_lv_click_valid &&
        slot.last_lv_widget_id == lv.node.widget_id) {
        uint64_t dt = now >= slot.last_lv_click_ms
                    ? now - slot.last_lv_click_ms : 0;
        float dx = fx - slot.last_lv_x;
        if (dx < 0.0f) dx = -dx;
        float dy = fy - slot.last_lv_y;
        if (dy < 0.0f) dy = -dy;
        if (dt <= DOUBLE_CLICK_MS && dx <= DOUBLE_CLICK_DIST &&
            dy <= DOUBLE_CLICK_DIST)
            is_double = 1;
    }

    if (is_double) {
        int32_t index = slot.last_lv_index;
        slot.last_lv_click_valid = 0;
        send_list_item_activated(slot, lv.node.widget_id, index);
        return;
    }

    slot.last_lv_click_valid = 1;
    slot.last_lv_click_ms = now;
    slot.last_lv_widget_id = lv.node.widget_id;
    slot.last_lv_index = row;
    slot.last_lv_x = fx;
    slot.last_lv_y = fy;

    if (row != lv.selected_index) {
        lv.selected_index = row;
        s.need_upload = 1;
        s.redraw = 1;
        send_listview_changed(slot, lv.node.widget_id, row);
    }
}

void server_input_mouse(Server* s, int down, float fx, float fy,
                        uint32_t button) {
    ClientSlot* slot = active_slot(s);
    if (!slot || !slot.snapshot) return;
    server_ensure_layout(s, slot);
    if (!slot.snapshot) return;

    if (down) {
        int wi_off = scene_hit_test(slot.snapshot, fx, fy);
        if (wi_off >= 0)
            slot.press_widget_id =
                scene_widget_at(slot.snapshot, cast(uint32_t)wi_off).widget_id;
        else
            slot.press_widget_id = WIDGET_ID_NONE;
        slot.press_scene_id = slot.snapshot.scene_id;
        slot.press_button = cast(ubyte)button;
        return;
    }

    uint32_t cur_sid = slot.snapshot.scene_id;
    int handled_listview = 0;
    if (slot.press_widget_id != WIDGET_ID_NONE &&
        cur_sid == slot.press_scene_id) {
        int wi_off = scene_hit_test(slot.snapshot, fx, fy);
        if (wi_off >= 0) {
            WidgetNode* hit = scene_widget_at(slot.snapshot,
                                              cast(uint32_t)wi_off);
            int32_t cur_wid = hit.widget_id;
            if (cur_wid == slot.press_widget_id &&
                button == slot.press_button) {
                if (hit.type == WIDGET_LISTVIEW &&
                    hit.size >= ListviewWidget.sizeof) {
                    handle_listview_click(s, slot,
                                          cast(ListviewWidget*)hit, fx, fy);
                    handled_listview = 1;
                } else {
                    send_mouse_click(slot, cur_wid, button, fx, fy);
                }
            }
        }
    }
    if (!handled_listview)
        slot.last_lv_click_valid = 0;
    slot.press_widget_id = WIDGET_ID_NONE;
    slot.press_scene_id = 0;
    slot.press_button = 0;
}

void server_input_key(Server* s, int key) {
    ClientSlot* slot = active_slot(s);
    if (slot && slot.snapshot) server_ensure_layout(s, slot);
    int has_tl = (slot && slot.snapshot)
               ? scene_has_textline(slot.snapshot) : 0;

    if (key == SDLK_ESCAPE) {
        int active_count = 0;
        for (int i = 0; i < MAX_CLIENTS; i++) {
            if (s.clients[i].active) active_count++;
        }
        if (active_count <= 1) s.running = 0;
        else send_key_event(slot, 0, KEY_ESCAPE);
    } else if (key == SDLK_BACKSPACE && has_tl) {
        send_key_event(slot, 0, KEY_BACKSPACE);
    } else if (key == SDLK_TAB && has_tl) {
        send_key_event(slot, 0, KEY_TAB);
    } else if (key == SDLK_TAB || key == SDLK_SPACE) {
        if (!has_tl) {
            for (int step = 1; step <= MAX_CLIENTS; step++) {
                int c = (s.active_slot + step + MAX_CLIENTS) % MAX_CLIENTS;
                if (s.clients[c].active) {
                    s.active_slot = c;
                    s.need_upload = 1;
                    break;
                }
            }
        }
    } else if (key == SDLK_UP || key == SDLK_DOWN ||
               key == SDLK_HOME || key == SDLK_END) {
        if (slot && slot.snapshot) {
            int nav = 0, delta = 0;
            if (key == SDLK_UP) delta = -1;
            else if (key == SDLK_DOWN) delta = 1;
            else if (key == SDLK_HOME) nav = 1;
            else nav = 2;
            int32_t wid = WIDGET_ID_NONE;
            int32_t new_idx = -1;
            if (server_change_listview_selection(slot.snapshot, nav, delta,
                                                 &wid, &new_idx)) {
                s.need_upload = 1;
                if (wid != WIDGET_ID_NONE)
                    send_listview_changed(slot, wid, new_idx);
            }
        }
    } else if (key == SDLK_RETURN || key == SDLK_KP_ENTER) {
        if (slot) server_activate_selected_widget(slot);
    } else if (key == SDLK_INSERT) {
        if (slot) server_activate_button(slot);
    }
}

void server_input_text(Server* s, const(char)* text) {
    ClientSlot* slot = active_slot(s);
    if (!slot || !slot.snapshot || !text) return;
    if (!scene_has_textline(slot.snapshot)) return;
    const(char)* p = text;
    while (*p) {
        uint cp = utf8_next(&p);
        if (cp >= 0x20 && cp != 0x7F && cp != 0xFFFD)
            send_key_event(slot, cp, KEY_NONE);
    }
}
