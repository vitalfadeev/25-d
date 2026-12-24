/* client/screen/call.d — экран активного вызова (app_client3). */

module client.screen.call;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.links.phone;
import client.ui_kit.theme;
import client.ui_kit.layout;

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
    scene_begin(cli.scene);

    float sw = cast(float)cli.font.screen_w;
    float sh = cast(float)cli.font.screen_h;

    float card_w = sw * 0.65f;
    if (card_w < 360.0f) card_w = sw - 40.0f;
    if (card_w > 640.0f) card_w = 640.0f;

    float card_h = sh * 0.65f;
    if (card_h < 320.0f) card_h = sh - 40.0f;
    if (card_h > 460.0f) card_h = 460.0f;

    float card_x = (sw - card_w) * 0.5f;
    float card_y = (sh - card_h) * 0.5f;

    scene_add_rect(cli, WIDGET_ID_NONE,
                   card_x, card_y, card_w, card_h,
                   COL_CARD, COL_CARD_BORDER,
                   2.0f, 16.0f, 16.0f, 0.0f, 8.0f, 0.45f);

    ui_add_centered_text(cli, cast(const(char)*)"Идёт вызов...",
                         card_x, card_w, card_y + card_h * 0.14f,
                         0.85f, COL_SUCCESS);

    ui_add_centered_text(cli, st.contact_name,
                         card_x, card_w, card_y + card_h * 0.34f,
                         1.35f, COL_TEXT);

    ui_add_centered_text(cli, st.contact_phone,
                         card_x, card_w, card_y + card_h * 0.50f,
                         1.05f, COL_TEXT_MUTED);

    float btn_w = card_w * 0.65f;
    if (btn_w > 320.0f) btn_w = 320.0f;
    float btn_h = 56.0f;
    float btn_x = card_x + (card_w - btn_w) * 0.5f;
    float btn_y = card_y + card_h - btn_h - card_h * 0.12f;

    scene_add_button(cli, WIDGET_ID_ENDCALL,
                     btn_x, btn_y, btn_w, btn_h,
                     COL_TEXT, COL_DANGER_BG,
                     cast(const(char)*)"Завершить");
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
