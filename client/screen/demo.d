/* client/screen/demo.d — демо-экран: панель, карточка, кнопки, ListView, картинка. */

module client.screen.demo;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.runtime.image;
import client.ui_kit.theme;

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

    cli.scene.bg_color = COL_BG;
    scene_begin(cli);

    WidgetNode* root = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
        16.0f, 16.0f, 16.0f, 16.0f, 12.0f);
    scene_node_set_size(root, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);

    /* Шапка: фон + строка с заголовком и часами */
    WidgetNode* header = scene_layout_begin(
        cli, LAYOUT_STACK, LAYOUT_ALIGN_CENTER, LAYOUT_ALIGN_CENTER,
        0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(header, SIZE_FILL, 0.0f, SIZE_FIXED, 64.0f);
    WidgetNode* hbg = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        0x1E2634FFu, 0x3B82F6FFu, 2.0f, 0.0f, 6.0f, 0.0f, 3.0f, 0.35f);
    scene_node_set_size(hbg, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);
    WidgetNode* hrow = scene_layout_begin(
        cli, LAYOUT_ROW, LAYOUT_ALIGN_SPACE_BETWEEN, LAYOUT_ALIGN_CENTER,
        16.0f, 0.0f, 16.0f, 0.0f, 8.0f);
    scene_node_set_size(hrow, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);
    scene_add_text_ex(cli, WIDGET_ID_NONE,
                      cast(const(char)*)"ТЕРМИНАЛ САМООБСЛУЖИВАНИЯ",
                      1.0f, COL_TEXT, 0);
    scene_add_text_ex(cli, WIDGET_ID_NONE, clock_str.ptr,
                      1.0f, 0x00FF88FFu, 0);
    scene_layout_end(cli);
    scene_layout_end(cli);

    /* Карточка с поясняющим текстом */
    WidgetNode* card = scene_layout_begin(
        cli, LAYOUT_STACK, LAYOUT_ALIGN_CENTER, LAYOUT_ALIGN_CENTER,
        0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(card, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);
    WidgetNode* cbg = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        0x1C222DFFu, 0x475569FFu, 2.0f, 12.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(cbg, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);
    WidgetNode* ccol = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
        16.0f, 16.0f, 16.0f, 16.0f, 6.0f);
    scene_node_set_size(ccol, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);
    scene_add_text_ex(cli, WIDGET_ID_NONE,
                      cast(const(char)*)"Прямоугольники + виджеты на стороне сервера (ES 3.0)",
                      0.85f, 0xE2E8F0FFu, 0);
    scene_add_text_ex(cli, WIDGET_ID_NONE,
                      cast(const(char)*)"Button и ListView раскладываются в rects + glyphs",
                      0.80f, COL_TEXT_MUTED, 0);
    scene_layout_end(cli);
    scene_layout_end(cli);

    /* Кнопки */
    WidgetNode* btns = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
        0.0f, 0.0f, 0.0f, 0.0f, 12.0f);
    scene_node_set_size(btns, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);
    WidgetNode* brow = scene_layout_begin(
        cli, LAYOUT_ROW, LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
        0.0f, 0.0f, 0.0f, 0.0f, 12.0f);
    scene_node_set_size(brow, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);
    WidgetNode* bpay = scene_add_button(
        cli, WIDGET_ID_BTN_PAY, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_TEXT_ON_ACCENT, COL_SUCCESS_BG,
        cast(const(char)*)"Оплатить");
    scene_node_set_size(bpay, SIZE_WEIGHT, 0.0f, SIZE_FIXED, 56.0f);
    scene_node_set_weight(bpay, 1.0f);
    WidgetNode* brec = scene_add_button(
        cli, WIDGET_ID_BTN_REC, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_TEXT, 0x2563EBFFu, cast(const(char)*)"Печать чека");
    scene_node_set_size(brec, SIZE_WEIGHT, 0.0f, SIZE_FIXED, 56.0f);
    scene_node_set_weight(brec, 1.0f);
    scene_layout_end(cli);
    WidgetNode* bcan = scene_add_button(
        cli, WIDGET_ID_BTN_CAN, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_ERROR, 0x331820FFu, cast(const(char)*)"Отмена операции");
    scene_node_set_size(bcan, SIZE_FILL, 0.0f, SIZE_FIXED, 56.0f);
    scene_layout_end(cli);

    /* Список: занимает оставшуюся высоту */
    WidgetNode* lv = scene_add_listview(
        cli, WIDGET_ID_LISTVIEW, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_ACCENT, COL_SURFACE, COL_TEXT, COL_ACCENT,
        st.selected_index, demo_items.ptr, DEMO_ITEM_COUNT);
    scene_node_set_size(lv, SIZE_FILL, 0.0f, SIZE_WEIGHT, 0.0f);
    scene_node_set_weight(lv, 1.0f);
    scene_node_set_limits(lv, 0.0f, 120.0f, 0.0f, 0.0f);

    if (cli.img_loaded) {
        WidgetNode* img = scene_add_image(
            cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f);
        scene_node_set_size(img, SIZE_FILL, 0.0f, SIZE_FIXED, 200.0f);
    }

    scene_layout_end(cli);
}

private void on_event(void* ctx, Client* cli, const(GuiEvent)* ev) {
    DemoScreen* st = cast(DemoScreen*)ctx;
    if (ev.kind == GuiEventKind.MOUSE_CLICK) {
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
    } else if (ev.kind == GuiEventKind.LISTVIEW_CHANGED) {
        if (ev.widget_id == WIDGET_ID_LISTVIEW &&
            ev.selected_index >= 0 && ev.selected_index < DEMO_ITEM_COUNT) {
            st.selected_index = ev.selected_index;
            cli.need_redraw = 1;
        }
    } else if (ev.kind == GuiEventKind.LIST_ITEM_ACTIVATED) {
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
