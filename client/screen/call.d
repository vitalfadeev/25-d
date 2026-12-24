/* client/screen/call.d — экран активного вызова (app_client3). */

module client.screen.call;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.links.phone;
import client.ui_kit.theme;

enum int WIDGET_ID_ENDCALL = 1;

struct CallScreen {
    Client* cli;
    const(char)* contact_name;
    const(char)* contact_phone;
    int hangup_sent;
}

private void render_screen(void* ctx, Client* cli) {
    CallScreen* st = cast(CallScreen*)ctx;
    cli.scene.bg_color = COL_BG;
    scene_begin(cli);

    /* Корень: колонка, как в contacts.d. */
    WidgetNode* root = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
        0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(root, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);

    /* Header: номер телефона (точно как в contacts.d). */
    WidgetNode* hdr = scene_layout_begin(
        cli, LAYOUT_STACK, LAYOUT_ALIGN_CENTER, LAYOUT_ALIGN_CENTER,
        12.0f, 12.0f, 12.0f, 12.0f, 0.0f);
    scene_node_set_size(hdr, SIZE_FILL, 0.0f, SIZE_FIXED, 120.0f);
    WidgetNode* htext = scene_add_text_ex(
        cli, WIDGET_ID_NONE, st.contact_phone,
        (2.0f / 1.5f) * 1.25f, COL_TEXT, 1);
    scene_node_set_size(htext, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);
    scene_layout_end(cli);

    /* Карточка: фиксированная высота, во всю ширину. */
    WidgetNode* card = scene_layout_begin(
        cli, LAYOUT_STACK, LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
        0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(card, SIZE_FILL, 0.0f, SIZE_FIXED, 458.0f);

    WidgetNode* cbg = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_CARD, COL_CARD_BORDER,
        2.0f, 16.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(cbg, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);

    /* Контент карточки: сверху статус/имя/номер, снизу кнопка. */
    WidgetNode* col = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_CENTER,
        24.0f, 70.0f, 24.0f, 164.0f, 0.0f);
    scene_node_set_size(col, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);

    WidgetNode* t1 = scene_add_text_ex(
        cli, WIDGET_ID_NONE, cast(const(char)*)"Идёт вызов...",
        0.85f, COL_SUCCESS, 1);
    scene_node_set_size(t1, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);

    WidgetNode* gap1 = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        0x00000000u, 0x00000000u, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(gap1, SIZE_FILL, 0.0f, SIZE_FIXED, 22.0f);

    WidgetNode* t2 = scene_add_text_ex(
        cli, WIDGET_ID_NONE, st.contact_name, 1.35f, COL_TEXT, 1);
    scene_node_set_size(t2, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);

    WidgetNode* gap2 = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        0x00000000u, 0x00000000u, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(gap2, SIZE_FILL, 0.0f, SIZE_FIXED, 14.0f);

    /* Гибкий промежуток до кнопки. */
    WidgetNode* spacer = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        0x00000000u, 0x00000000u, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(spacer, SIZE_FILL, 0.0f, SIZE_WEIGHT, 0.0f);
    scene_node_set_weight(spacer, 1.0f);

    WidgetNode* btn = scene_add_button(
        cli, WIDGET_ID_ENDCALL, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_TEXT, COL_DANGER_BG, cast(const(char)*)"Завершить");
    scene_node_set_size(btn, SIZE_FIXED, 280.0f, SIZE_FIXED, 52.0f);

    scene_layout_end(cli);
    scene_layout_end(cli);
    scene_layout_end(cli);
}

private void end_call(CallScreen* st) {
    if (st.hangup_sent) return;
    char[PHONE_TEXT_MAX] err;
    err[0] = '\0';
    if (phone_client_endcall(err.ptr, err.length) < 0)
        fprintf(stderr, "[Call] Не удалось завершить звонок: %s\n", err.ptr);
    st.hangup_sent = 1;
}

private void on_event(void* ctx, Client* cli, const(GuiEvent)* ev) {
    CallScreen* st = cast(CallScreen*)ctx;
    if (ev.kind == GuiEventKind.MOUSE_CLICK &&
        ev.widget_id == WIDGET_ID_ENDCALL) {
        end_call(st);
        fprintf(stderr, "[Call] Вызов завершён (%s, %s)\n",
                st.contact_name, st.contact_phone);
        cli.running = 0;
    }
}

extern(C) int main(int argc, char** argv) {
    const(char)* contact_name = (argc > 1) ? argv[1]
                                           : cast(const(char)*)"Иван Петров";
    const(char)* contact_phone = (argc > 2) ? argv[2]
                                            : cast(const(char)*)"+7 (999) 111-22-33";

    Client cli;
    if (client_connect(&cli, "Call") < 0) return 1;
    if (client_scene_init(&cli, 16, 1024) < 0) {
        client_disconnect(&cli);
        return 1;
    }

    CallScreen st;
    memset(&st, 0, CallScreen.sizeof);
    st.cli = &cli;
    st.contact_name = contact_name;
    st.contact_phone = contact_phone;

    Screen hooks;
    memset(&hooks, 0, Screen.sizeof);
    hooks.ctx = &st;
    hooks.render = &render_screen;
    hooks.on_event = &on_event;

    cli.need_redraw = 1;
    client_run(&cli, &hooks);

    if (!st.hangup_sent) end_call(&st);
    client_disconnect(&cli);
    return 0;
}
