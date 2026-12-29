/* client/screen/demo.d — демо-экран: панель, карточка, кнопки, ListView, картинка. */

module client.screen.demo;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.runtime.image;
import ui = client.ui_kit.ui;
import client.ui_kit.ui : Box, Row, Text, Button, ListView, Rect, Image,
    CENTER, STRETCH, SPACE_BETWEEN, TEXT, TEXT_SOFT, MUTED, SUCCESS,
    PRIMARY, INFO, DANGER, SURFACE, fill, weight;
/* цвета берутся из серверной темы (protocol/theme.h) */

enum int WIDGET_ID_BTN_PAY  = 0;
enum int WIDGET_ID_BTN_REC  = 1;
enum int WIDGET_ID_BTN_CAN  = 2;
enum int WIDGET_ID_LISTVIEW = 100;

static const(char)*[13] demo_items = [
    cast(const(char)*)"Первый пункт меню",
    cast(const(char)*)"Второй пункт",
    cast(const(char)*)"Третий (выбран)",
    cast(const(char)*)"Четвёртый пункт",
    cast(const(char)*)"Пятый пункт",
    cast(const(char)*)"Шестой пункт",
    cast(const(char)*)"Седьмой пункт",
    cast(const(char)*)"Восьмой пункт",
    cast(const(char)*)"Девятый пункт",
    cast(const(char)*)"Десятый пункт",
    cast(const(char)*)"Одиннадцатый пункт",
    cast(const(char)*)"Двенадцатый пункт",
    cast(const(char)*)"Очень длинная строка, которая не влезает по ширине и будет обрезана",
];
enum int DEMO_ITEM_COUNT = cast(int)demo_items.length;

enum float LV_X = 620.0f;
enum float LV_Y = 110.0f;
enum float LV_W = 620.0f;
enum float LV_H = 300.0f;

enum float BTN_PAY_X = 85.0f;
enum float BTN_PAY_Y = 230.0f;
enum float BTN_PAY_W = 220.0f;
enum float BTN_PAY_H = 56.0f;
enum float BTN_REC_X = 335.0f;
enum float BTN_REC_Y = 230.0f;
enum float BTN_REC_W = 220.0f;
enum float BTN_REC_H = 56.0f;
enum float BTN_CAN_X = 85.0f;
enum float BTN_CAN_Y = 310.0f;
enum float BTN_CAN_W = 470.0f;
enum float BTN_CAN_H = 56.0f;

struct DemoScreen {
    Client* cli;
    int selected_index;
    int64_t last_clock;
}

private void render_screen(void* ctx, Client* cli) {
    DemoScreen* st = cast(DemoScreen*)ctx;
    time_t now = time(null);
    tm* t = localtime(&now);
    char[64] clock_str;
    snprintf(clock_str.ptr, clock_str.length, "%02d:%02d:%02d",
             t.tm_hour, t.tm_min, t.tm_sec);

    scene_begin(cli);

    ui.build(cli, ui.column(Box(pad: 16, gap: 12, cross: STRETCH,
                                size: fill),
        /* Шапка: фон + строка с заголовком и часами */
        ui.stack(Box(main: CENTER, cross: CENTER, w: fill, h: 64),
            ui.rect(Rect(style: SURFACE, size: fill)),
            ui.row(Row(main: SPACE_BETWEEN, cross: CENTER,
                       pad_x: 16, gap: 8, w: fill, h: fill),
                ui.text(cast(const(char)*)"ТЕРМИНАЛ САМООБСЛУЖИВАНИЯ",
                        Text(scale: 1.0f, style: TEXT)),
                ui.text(clock_str.ptr,
                        Text(scale: 1.0f, style: SUCCESS)))),

        /* Карточка с поясняющим текстом */
        ui.stack(Box(main: CENTER, cross: CENTER, w: fill),
            ui.rect(Rect(style: SURFACE, radius: 12,
                         w: fill, h: fill)),
            ui.column(Box(pad: 16, gap: 6, w: fill, h: fill),
                ui.text(cast(const(char)*)
                        "Прямоугольники + виджеты на стороне сервера (ES 3.0)",
                        Text(scale: 0.85f, style: TEXT_SOFT)),
                ui.text(cast(const(char)*)
                        "Button и ListView раскладываются в rects + glyphs",
                        Text(scale: 0.80f, style: MUTED)))),

        /* Кнопки */
        ui.column(Box(gap: 12, cross: STRETCH, w: fill),
            ui.row(Row(gap: 12, w: fill),
                ui.button(WIDGET_ID_BTN_PAY,
                          cast(const(char)*)"Оплатить",
                          Button(style: PRIMARY,
                                 w: weight(1), h: 56)),
                ui.button(WIDGET_ID_BTN_REC,
                          cast(const(char)*)"Печать чека",
                          Button(style: INFO,
                                 w: weight(1), h: 56))),
            ui.button(WIDGET_ID_BTN_CAN,
                      cast(const(char)*)"Отмена операции",
                      Button(style: DANGER, w: fill, h: 56))),

        /* Список: занимает оставшуюся высоту */
        ui.listView(WIDGET_ID_LISTVIEW, demo_items[],
                    ListView(selected: st.selected_index,
                             w: fill, h: weight(1), minH: 120)),

        ui.when(cli.img_loaded != 0,
            ui.image(Image(w: fill, h: 200)))));
}

private void on_event(void* ctx, Client* cli, const(GuiEvent)* ev) {
    DemoScreen* st = cast(DemoScreen*)ctx;
    if (ev.type == GuiEventType.MOUSE_CLICK) {
        switch (ev.widget_id) {
            case WIDGET_ID_BTN_PAY:
                fprintf(stderr, "[Demo] Button 'Оплатить' clicked (%.0f,%.0f)\n",
                        ev.x, ev.y);
                break;
            case WIDGET_ID_BTN_REC:
                fprintf(stderr, "[Demo] Button 'Печать чека' clicked (%.0f,%.0f)\n",
                        ev.x, ev.y);
                break;
            case WIDGET_ID_BTN_CAN:
                fprintf(stderr, "[Demo] Button 'Отмена операции' clicked (%.0f,%.0f)\n",
                        ev.x, ev.y);
                break;
            default:
                break;
        }
    } else if (ev.type == GuiEventType.LISTVIEW_CHANGED) {
        if (ev.widget_id == WIDGET_ID_LISTVIEW &&
            ev.selected_index >= 0 && ev.selected_index < DEMO_ITEM_COUNT) {
            st.selected_index = ev.selected_index;
            cli.need_redraw = 1;
        }
    } else if (ev.type == GuiEventType.LIST_ITEM_ACTIVATED) {
        if (ev.widget_id == WIDGET_ID_LISTVIEW &&
            ev.index >= 0 && ev.index < DEMO_ITEM_COUNT) {
            st.selected_index = ev.index;
            cli.need_redraw = 1;
            fprintf(stderr, "[Demo] listview item %d activated: '%s'\n",
                    ev.index, demo_items[ev.index]);
        }
    }
}

private void tick(void* ctx, Client* cli) {
    DemoScreen* st = cast(DemoScreen*)ctx;
    time_t now = time(null);
    if (now != st.last_clock) {
        st.last_clock = now;
        cli.need_redraw = 1;
    }
}

extern(C) int main(int argc, char** argv) {
    Client cli;
    if (client_connect(&cli, "Demo") < 0) return 1;
    if (client_scene_init(&cli, 64, 4096) < 0) {
        client_disconnect(&cli);
        return 1;
    }

    if (argc > 1) {
        if (client_load_png(&cli, argv[1]) < 0) {
            fprintf(stderr, "Не удалось загрузить картинку '%s'\n", argv[1]);
        } else {
            cli.img_x = 620.0f;
            cli.img_y = 420.0f;
            cli.img_w = 300.0f;
            cli.img_h = 300.0f;
            fprintf(stderr, "[Demo] Картинка '%s' загружена -> WIDGET_IMAGE\n",
                    argv[1]);
        }
    }

    DemoScreen st;
    memset(&st, 0, DemoScreen.sizeof);
    st.cli = &cli;
    st.selected_index = 2;
    st.last_clock = -1;

    Screen hooks;
    memset(&hooks, 0, Screen.sizeof);
    hooks.ctx = &st;
    hooks.render = &render_screen;
    hooks.on_event = &on_event;
    hooks.tick = &tick;

    cli.need_redraw = 1;
    int rc = client_run(&cli, &hooks);
    client_disconnect(&cli);
    return rc == 0 ? 0 : 1;
}
