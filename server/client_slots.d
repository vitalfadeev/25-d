/* server/client_slots.d — клиентские слоты GUI-сервера и их ресурсы. */

module server.client_slots;

import cimports;
import sys.ipc;

enum int MAX_CLIENTS = 16;
enum int LISTEN_SLOT = MAX_CLIENTS;
enum int MAX_LV_SCROLL = 8;
enum float LV_SCROLL_TAU = 0.055f;
enum float LV_SCROLL_MAX_SPEED = 500.0f;
enum float LV_SCROLL_EPS = 0.015f;
enum ulong DOUBLE_CLICK_MS = 400;
enum float DOUBLE_CLICK_DIST = 12.0f;

struct ListviewAnimState {
    int     valid;
    int32_t widget_id;
    float   visual_index;
}

struct ClientSlot {
    int active;
    int sock_fd;
    uint32_t id;
    uint32_t generation;

    int scene_shm_fd;
    size_t scene_shm_size;
    Scene* scene;              /* mmap SHM клиента (источник) */
    Scene* snapshot;           /* серверный валидный снимок для layout/рендера */
    size_t snapshot_size;
    int layout_dirty;

    int img_shm_fd;
    size_t img_shm_size;
    ClientImageBuffer* img_buf;
    GLuint img_tex;
    uint32_t tex_w, tex_h;
    int img_dirty;

    int32_t  press_widget_id;
    uint32_t press_scene_id;
    uint8_t  press_button;

    int      last_lv_click_valid;
    uint64_t last_lv_click_ms;
    int32_t  last_lv_widget_id;
    int32_t  last_lv_index;
    float    last_lv_x;
    float    last_lv_y;

    ListviewAnimState[MAX_LV_SCROLL] lv_anim;
    IpReader!4096 reader;
}

void slot_reset(ClientSlot* s) {
    memset(s, 0, ClientSlot.sizeof);
    s.sock_fd = -1;
    s.scene_shm_fd = -1;
    s.img_shm_fd = -1;
    s.press_widget_id = WIDGET_ID_NONE;
    s.reader.reset();
}

void detach_scene(ClientSlot* s) {
    if (s.scene && cast(void*)s.scene != MAP_FAILED)
        munmap(cast(void*)s.scene, s.scene_shm_size);
    if (s.scene_shm_fd >= 0) close(s.scene_shm_fd);
    if (s.snapshot) free(s.snapshot);
    s.scene = null; s.scene_shm_fd = -1; s.scene_shm_size = 0;
    s.snapshot = null; s.snapshot_size = 0; s.layout_dirty = 0;
    memset(s.lv_anim.ptr, 0, ListviewAnimState.sizeof * MAX_LV_SCROLL);
}

void detach_image(ClientSlot* s) {
    if (s.img_buf && cast(void*)s.img_buf != MAP_FAILED)
        munmap(cast(void*)s.img_buf, s.img_shm_size);
    if (s.img_shm_fd >= 0) close(s.img_shm_fd);
    if (s.img_tex) glDeleteTextures(1, &s.img_tex);
    s.img_buf = null; s.img_shm_fd = -1; s.img_tex = 0;
    s.img_shm_size = 0; s.tex_w = s.tex_h = 0; s.img_dirty = 0;
}
