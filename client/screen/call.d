/* client/screen/call.d — экран активного вызова (app_client3). */

module client.screen.call;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.links.phone;
import ui = client.ui_kit.ui;
import client.ui_kit.ui : START, CENTER, STRETCH, TEXT, SUCCESS, DANGER, SURFACE, fill;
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

    ui.build(cli, ui.column(fill, STRETCH,
        ui.stack(fill, 120, CENTER, CENTER, 12,
            ui.text(st.contact_phone, (2.0f / 1.5f) * 1.25f,
                    TEXT, CENTER, fill)),

        ui.stack(fill, 338,
            ui.rect(SURFACE, 16, fill, fill),

            ui.column(fill, fill, START, CENTER, 24, 32, 24, 0,
                ui.text("Идёт вызов...", 0.85f,
                        SUCCESS, CENTER, fill),
                ui.spacer(16),
                ui.text(st.contact_name, 1.35f, TEXT,
                        CENTER, fill, 162, true),
                ui.button(WIDGET_ID_ENDCALL, "Завершить",
                          DANGER, 280, 52)))));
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
