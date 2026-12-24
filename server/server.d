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
