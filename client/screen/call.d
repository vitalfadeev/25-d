/* client/screen/call.d — экран активного вызова (app_client3). */

module client.screen.call;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.links.phone;
import ui = client.ui_kit.ui;
import client.ui_kit.ui : Box, Text, Button, Rect, Spacer,
    START, CENTER, STRETCH, TEXT, SUCCESS, DANGER, SURFACE, fill;
/* цвета берутся из серверной темы (protocol/theme.h) */

enum int WIDGET_ID_ENDCALL = 1;

struct CallScreen {
    Client* cli;
    const(char)* contact_name;
    const(char)* contact_phone;
    int hangup_sent;
}

private void render_screen(void* ctx, Client* cli) {
    CallScreen* st = cast(CallScreen*)ctx;
    scene_begin(cli);

    ui.build(cli, ui.column(Box(size: fill, cross: STRETCH),
        ui.stack(Box(pad: 12, main: CENTER, cross: CENTER,
                     w: fill, h: 120),
            ui.text(st.contact_phone,
                    Text(scale: (2.0f / 1.5f) * 1.25f,
                         style: TEXT, textAlign: CENTER, w: fill))),

        ui.stack(Box(w: fill, h: 338),
            ui.rect(Rect(style: SURFACE, radius: 16,
                         w: fill, h: fill)),

            ui.column(Box(main: START, cross: CENTER,
                          pad_l: 24, pad_t: 32,
                          pad_r: 24, pad_b: 0,
                          w: fill, h: fill),
                ui.text(cast(const(char)*)"Идёт вызов...",
                        Text(scale: 0.85f, style: SUCCESS,
                             textAlign: CENTER, w: fill)),
                ui.spacer(Spacer(h: 16)),
                ui.text(st.contact_name,
                        Text(scale: 1.35f, style: TEXT,
                             textAlign: CENTER, w: fill, h: 162,
                             wrap: true)),
                ui.button(WIDGET_ID_ENDCALL,
                          cast(const(char)*)"Завершить",
                          Button(style: DANGER, w: 280, h: 52))))));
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
    if (ev.type == GuiEventType.MOUSE_CLICK &&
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
