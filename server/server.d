/* server/server.d — общее состояние GUI-сервера. */

module server.server;

import cimports;
import server.client_slots;
import gfx.renderer;
import ui_core.canvas;

struct Server {
    int lsock;
    int font_fd;
    ServerFontInfo* font_info;
    void* poller;
    uint32_t gui_event_type;

    ClientSlot[MAX_CLIENTS] clients;
    int active_slot;
    int[MAX_CLIENTS] active_order; /* порядок активации: последний — активный */
    int active_order_len;
    uint32_t next_id;
    int need_upload;
    int redraw;

    int running;
    int vsync_on;
    int win_w, win_h;
    int win_pt_w, win_pt_h;

    UiCanvas canvas;
    GfxRenderer gfx;
}

void server_init(Server* s) {
    memset(s, 0, Server.sizeof);
    s.lsock = -1;
    s.font_fd = -1;
    s.active_slot = -1;
    s.next_id = 1;
    s.need_upload = 1;
    s.redraw = 1;
    s.running = 1;
    for (int i = 0; i < MAX_CLIENTS; i++) slot_reset(&s.clients[i]);
    canvas_init(&s.canvas);
}

/* Делает слот активным и кладёт его наверх истории активации. */
void server_activate_slot(Server* s, int slot) {
    if (!s || slot < 0 || slot >= MAX_CLIENTS) return;
    if (!s.clients[slot].active) return;

    int pos = -1;
    for (int i = 0; i < s.active_order_len; i++) {
        if (s.active_order[i] == slot) { pos = i; break; }
    }
    if (pos >= 0) {
        for (int i = pos; i + 1 < s.active_order_len; i++)
            s.active_order[i] = s.active_order[i + 1];
        s.active_order_len--;
    }
    if (s.active_order_len < MAX_CLIENTS)
        s.active_order[s.active_order_len++] = slot;

    s.active_slot = slot;
    s.need_upload = 1;
    s.redraw = 1;
}

/* Закрывает клиентский слот; если он был активным, активным становится
 * предыдущий по истории активации. */
void server_close_slot(Server* s, int slot_index) {
    if (!s || slot_index < 0 || slot_index >= MAX_CLIENTS) return;
    ClientSlot* slot = &s.clients[slot_index];
    if (!slot.active) return;

    int old_fd = slot.sock_fd;
    if (old_fd >= 0) {
        cb_poller_del(s.poller, old_fd, slot_index, slot.generation);
        close(old_fd);
    }
    detach_scene(slot);
    detach_image(slot);
    slot.sock_fd = -1;
    slot.active = 0;
    slot.press_widget_id = WIDGET_ID_NONE;
    slot.press_scene_id = 0;
    slot.press_button = 0;
    slot.last_lv_click_valid = 0;

    for (int i = 0; i < s.active_order_len; i++) {
        if (s.active_order[i] == slot_index) {
            for (int j = i; j + 1 < s.active_order_len; j++)
                s.active_order[j] = s.active_order[j + 1];
            s.active_order_len--;
            break;
        }
    }
    if (s.active_slot == slot_index) {
        s.active_slot = s.active_order_len > 0
                      ? s.active_order[s.active_order_len - 1] : -1;
        s.need_upload = 1;
    }
    s.redraw = 1;
}
