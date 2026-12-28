/* server/client_protocol.d — исходящие кадры GUI-сервера и обработка
 * входящих кадров от клиентов. */

module server.client_protocol;

import cimports;
import sys.ipc;
import ui_core.scene;
import server.client_slots;
import server.scene_layout;

int send_hello(int sock_fd, uint32_t cid, uint32_t screen_w,
               uint32_t screen_h) {
    GuiHello msg;
    msg.cid = cid;
    msg.proto_ver = PROTOCOL_VERSION;
    msg.screen_w = screen_w;
    msg.screen_h = screen_h;
    return ipc_send_frame(sock_fd, GUI_MSG_HELLO, &msg, GuiHello.sizeof, -1);
}

int send_font_info(int sock_fd, int font_fd, uint32_t cid) {
    GuiFontInfo info;
    info.cid = cid;
    info.proto_ver = PROTOCOL_VERSION;
    return ipc_send_frame(sock_fd, GUI_MSG_FONT_INFO, &info,
                          GuiFontInfo.sizeof, font_fd);
}

void send_mouse_click(ClientSlot* slot, int32_t widget_id, uint32_t button,
                      float x, float y) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    GuiMouseClick msg;
    memset(&msg, 0, GuiMouseClick.sizeof);
    msg.widget_id = widget_id;
    msg.button = cast(ubyte)button;
    msg.x = x;
    msg.y = y;
    ipc_send_frame(slot.sock_fd, GUI_MSG_MOUSE_CLICK, &msg,
                   GuiMouseClick.sizeof, -1);
}

void send_listview_changed(ClientSlot* slot, int32_t widget_id,
                           int32_t index) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    GuiListviewChanged msg;
    msg.widget_id = widget_id;
    msg.selected_index = index;
    ipc_send_frame(slot.sock_fd, GUI_MSG_LISTVIEW_CHANGED, &msg,
                   GuiListviewChanged.sizeof, -1);
}

void send_list_item_activated(ClientSlot* slot, int32_t widget_id,
                              int32_t index) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    GuiListItemActivated msg;
    msg.widget_id = widget_id;
    msg.index = index;
    ipc_send_frame(slot.sock_fd, GUI_MSG_LIST_ITEM_ACTIVATED, &msg,
                   GuiListItemActivated.sizeof, -1);
}

void send_button_activated(ClientSlot* slot, int32_t widget_id) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    GuiButtonActivated msg;
    msg.widget_id = widget_id;
    ipc_send_frame(slot.sock_fd, GUI_MSG_BUTTON_ACTIVATED, &msg,
                   GuiButtonActivated.sizeof, -1);
}

void send_key_event(ClientSlot* slot, uint32_t codepoint, uint32_t key) {
    if (!slot || !slot.active || slot.sock_fd < 0) return;
    GuiKeyEvent msg;
    msg.codepoint = codepoint;
    msg.key = key;
    ipc_send_frame(slot.sock_fd, GUI_MSG_KEY_EVENT, &msg,
                   GuiKeyEvent.sizeof, -1);
}

private int attach_scene(ClientSlot* slot, int nfd) {
    if (nfd < 0) return -1;
    long fsz = cb_file_size(nfd);
    if (fsz < cast(long)Scene.sizeof) {
        close(nfd);
        return -1;
    }
    void* m = mmap(null, cast(size_t)fsz, PROT_READ | PROT_WRITE,
                   MAP_SHARED, nfd, 0);
    if (cast(void*)m == MAP_FAILED) {
        close(nfd);
        return -1;
    }
    Scene* scene = cast(Scene*)m;
    size_t need = calc_scene_size(scene.widget_capacity, scene.string_capacity);
    if (need < Scene.sizeof || need > cast(size_t)fsz) {
        munmap(m, cast(size_t)fsz);
        close(nfd);
        return -1;
    }
    detach_scene(slot);
    slot.scene_shm_fd = nfd;
    slot.scene_shm_size = cast(size_t)fsz;
    slot.scene = scene;
    return 0;
}

private int attach_image(ClientSlot* slot, int nfd) {
    if (nfd < 0) return -1;
    long fsz = cb_file_size(nfd);
    if (fsz < cast(long)ClientImageBuffer.sizeof) {
        close(nfd);
        return -1;
    }
    void* m = mmap(null, cast(size_t)fsz, PROT_READ, MAP_SHARED,
                   nfd, 0);
    if (cast(void*)m == MAP_FAILED) {
        close(nfd);
        return -1;
    }
    ClientImageBuffer* ib = cast(ClientImageBuffer*)m;
    uint32_t w = ib.img_width;
    uint32_t h = ib.img_height;
    size_t need = ClientImageBuffer.sizeof + cast(size_t)w * h * 4;
    if (w == 0 || h == 0 || w > 8192 || h > 8192 ||
        need > cast(size_t)fsz) {
        munmap(m, cast(size_t)fsz);
        close(nfd);
        return -1;
    }
    detach_image(slot);
    slot.img_shm_fd = nfd;
    slot.img_shm_size = cast(size_t)fsz;
    slot.img_buf = ib;
    slot.img_dirty = 1;
    return 0;
}

/* Разбирает все полные кадры из буфера клиента.
 * Возвращает 1, если соединение живёт, 0 — клиент отключился/ошибка. */
int process_client_frames(ClientSlot* slot, int slot_index,
                          int* active_slot, int* need_upload,
                          int font_fd) {
    int added = slot.reader.read_available(slot.sock_fd);
    if (added < 0) return 0;

    for (;;) {
        IpcHeader h;
        const(ubyte)* payload;
        int nr = slot.reader.next(h, payload);
        if (nr < 0) return 0;
        if (nr == 0) break;

        int nfd = slot.reader.take_fd();
        switch (h.type) {
            case GUI_MSG_ATTACH_SCENE:
                if (attach_scene(slot, nfd) == 0) {
                    nfd = -1;
                    if (slot_index == *active_slot) *need_upload = 1;
                }
                break;
            case GUI_MSG_ATTACH_IMAGE:
                if (attach_image(slot, nfd) == 0) {
                    nfd = -1;
                    slot.layout_dirty = 1;
                    if (slot_index == *active_slot) *need_upload = 1;
                }
                break;
            case GUI_MSG_COMMIT:
                server_snapshot_commit(slot);
                if (slot_index == *active_slot) *need_upload = 1;
                break;
            case GUI_MSG_REQUEST_FONT_INFO:
                if (font_fd >= 0)
                    send_font_info(slot.sock_fd, font_fd, slot.id);
                break;
            case GUI_MSG_FOCUS:
                *active_slot = slot_index;
                *need_upload = 1;
                break;
            default:
                break;
        }
        if (nfd >= 0) close(nfd);
        slot.reader.consume(h.length);
    }
    return 1;
}
