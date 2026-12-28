/* client/runtime/types.d — состояние клиента, события GUI и контракт Screen. */

module client.runtime.types;

import cimports;

struct Client {
    int sock_fd;
    int scene_shm_fd;
    size_t scene_shm_size;
    Scene* scene;
    ServerFontInfo* font;      /* null по умолчанию; только по явному запросу */

    uint32_t cid;
    uint32_t screen_w, screen_h;
    int32_t scene_parent;      /* текущий открытый layout-контейнер (смещение) */

    int img_shm_fd;
    size_t img_shm_size;
    ClientImageBuffer* img_buf;
    float img_x, img_y, img_w, img_h;
    int img_loaded;

    int need_redraw;
    int running;
    const(char)* tag;
}

enum GuiEventType {
    MOUSE_CLICK,
    LISTVIEW_CHANGED,
    LIST_ITEM_ACTIVATED,
    KEY_EVENT,
    BUTTON_ACTIVATED
}

struct GuiEvent {
    GuiEventType type;
    int32_t widget_id;
    int32_t index;
    int32_t selected_index;
    int32_t button;
    float   x, y;
    uint32_t codepoint;
    uint32_t key;
}

/* Контракт экрана. Все колбэки необязательны (null). */
struct Screen {
    void* ctx;

    void function(void* ctx, Client* c) render;

    void function(void* ctx, Client* c, const(GuiEvent)* ev) on_event;

    /* Вызывается каждый тик цикла: таймеры, reconnect, обновление состояния. */
    void function(void* ctx, Client* c) tick;

    /* Дополнительный fd для poll (например, связь с микросервисом), или -1. */
    int function(void* ctx, Client* c) extra_fd;

    /* Сработал extra_fd (POLLIN/POLLHUP/POLLERR). */
    void function(void* ctx, Client* c) on_extra;
}
