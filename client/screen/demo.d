/* client/screen/demo.d — демо-экран: панель, карточка, кнопки, ListView, картинка. */

module client.screen.demo;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.runtime.image;
import ui = client.ui_kit.ui;
import client.ui_kit.ui : CENTER, STRETCH, SPACE_BETWEEN, TEXT, TEXT_SOFT,
    MUTED, SUCCESS, PRIMARY, INFO, DANGER, SURFACE, fill, weight;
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

    ui.build(cli, ui.column(fill, STRETCH, 16, 12,
        /* Шапка: фон + строка с заголовком и часами */
        ui.stack(fill, 64, CENTER, CENTER,
            ui.rect(SURFACE, 0, fill, fill),
            ui.row(fill, fill, SPACE_BETWEEN, CENTER, 16, 8,
                ui.text("ТЕРМИНАЛ САМООБСЛУЖИВАНИЯ", 1.0f, TEXT),
                ui.text(clock_str.ptr, 1.0f, SUCCESS))),

        /* Карточка с поясняющим текстом */
        ui.stack(fill, CENTER, CENTER,
            ui.rect(SURFACE, 12, fill, fill),
            ui.column(fill, fill, 16, 6,
                ui.text("Прямоугольники + виджеты на стороне сервера (ES 3.0)",
                        0.85f, TEXT_SOFT),
                ui.text("Button и ListView раскладываются в rects + glyphs",
                        0.80f, MUTED))),

        /* Кнопки */
        ui.column(fill, 12, STRETCH,
            ui.row(fill, 12,
                ui.button(WIDGET_ID_BTN_PAY, "Оплатить",
                          PRIMARY, weight(1), 56),
                ui.button(WIDGET_ID_BTN_REC, "Печать чека",
                          INFO, weight(1), 56)),
            ui.button(WIDGET_ID_BTN_CAN, "Отмена операции",
                      DANGER, fill, 56)),

        /* Список: занимает оставшуюся высоту */
        ui.listView(WIDGET_ID_LISTVIEW, demo_items[],
                    st.selected_index, fill, weight(1), 120),

        ui.when(cli.img_loaded != 0,
            ui.image(fill, 200))));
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
