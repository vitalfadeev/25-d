#ifndef GUI_H
#define GUI_H

#include <stdint.h>
#include "ipc.h"

#define SOCK_PATH "/tmp/25-d.service.gui_server.sock"

/* Типы кадров клиент <-> GUI-сервер. */
enum {
    GUI_MSG_ATTACH_SCENE    = 1,  /* client -> server, payload пустой, fd в SCM_RIGHTS */
    GUI_MSG_ATTACH_IMAGE    = 2,  /* client -> server, payload пустой, fd в SCM_RIGHTS */
    GUI_MSG_COMMIT          = 3,  /* client -> server */
    GUI_MSG_FOCUS           = 4,  /* client -> server */
    GUI_MSG_FONT_INFO       = 5,  /* server -> client, GuiFontInfo + fd метрик */
    GUI_MSG_MOUSE_CLICK     = 6,  /* server -> client, GuiMouseClick */
    GUI_MSG_LISTVIEW_CHANGED = 7, /* server -> client, GuiListviewChanged */
    GUI_MSG_LIST_ITEM_ACTIVATED = 8, /* server -> client, GuiListItemActivated */
    GUI_MSG_KEY_EVENT       = 9,  /* server -> client, GuiKeyEvent */
    GUI_MSG_HELLO           = 10, /* server -> client, GuiHello (без fd) */
    GUI_MSG_REQUEST_FONT_INFO = 11, /* client -> server, запрос метрик + fd */
    GUI_MSG_BUTTON_ACTIVATED = 12  /* server -> client, GuiButtonActivated */
};

/* Специальные клавиши в GuiKeyEvent.key (0 — обычный текстовый ввод). */
#define KEY_NONE       0
#define KEY_BACKSPACE  0x08
#define KEY_TAB        0x09
#define KEY_ESCAPE     0x1B

/* Универсальный «нет id / не интерактивный виджет». */
#define WIDGET_ID_NONE (-1)

typedef struct {
    uint32_t cid;
    uint32_t proto_ver;
    uint32_t screen_w;
    uint32_t screen_h;
} GuiHello;

typedef struct {
    uint32_t cid;
    uint32_t proto_ver;
} GuiFontInfo;

typedef struct {
    int32_t  widget_id;
    uint8_t  button;
    uint8_t  pad[3];
    float    x;
    float    y;
} GuiMouseClick;

typedef struct {
    int32_t widget_id;
    int32_t selected_index;
} GuiListviewChanged;

typedef struct {
    int32_t widget_id;
    int32_t index;
} GuiListItemActivated;

typedef struct {
    int32_t widget_id;
} GuiButtonActivated;

typedef struct {
    uint32_t codepoint;
    uint32_t key;
} GuiKeyEvent;

#endif /* GUI_H */
