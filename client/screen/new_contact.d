/* client/screen/new_contact.d — форма добавления контакта (new_contact). */

module client.screen.new_contact;

import cimports;
import sys.paths;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.links.contact;
import ui = client.ui_kit.ui;
import client.ui_kit.ui : Box,
    START, CENTER, STRETCH, TEXT, MUTED, INPUT, PRIMARY, fill;
/* цвета берутся из серверной темы (protocol/theme.h) */
import ui_core.text;

enum int WIDGET_ID_NAME  = 1;
enum int WIDGET_ID_PHONE = 2;
enum int WIDGET_ID_ADD   = 3;

enum int NAME_MAX  = CONTACT_NAME_MAX - 1;
enum int PHONE_MAX = 31;

struct NewContactScreen {
    Client* cli;
    ContactLink link;
    ContactCallbacks cb;

    char[NAME_MAX + 1] name;
    char[PHONE_MAX + 1] phone;
    char[128] status;
    uint32_t status_role;
    int focus;       /* 0 — имя, 1 — телефон */
    int add_pending;
}

private void set_status(NewContactScreen* st, const(char)* text, uint32_t role) {
    snprintf(st.status.ptr, st.status.length, "%s", text);
    st.status_role = role;
    st.cli.need_redraw = 1;
}

private void on_result(void* ctx, const(ContactResult)* res) {
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    st.add_pending = 0;
    /* OK приходит без текста; ERROR всегда несёт текст причины. */
    if (res.text[0] == '\0') {
        fprintf(stderr, "[NewContact] Контакт сохранен: '%s' — '%s' -> %s (v%lu)\n",
                st.name.ptr, st.phone.ptr, path_contact_csv(),
                cast(ulong)res.ver);
        st.name[0] = '\0';
        st.phone[0] = '\0';
        st.focus = 0;
        set_status(st, cast(const(char)*)"Контакт сохранен", THEME_ROLE_SUCCESS);
    } else {
        fprintf(stderr, "[NewContact] Ошибка сервиса контактов: %s\n",
                res.text.ptr);
        set_status(st, res.text.ptr, THEME_ROLE_DANGER);
    }
    st.cli.need_redraw = 1;
}

private void on_disconnect(void* ctx) {
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    if (st.add_pending) {
        st.add_pending = 0;
        set_status(st, cast(const(char)*)"Сервис контактов недоступен", THEME_ROLE_DANGER);
    }
}

/* ======================== Отправка ======================== */

private void submit_contact(NewContactScreen* st) {
    if (st.add_pending) return;
    if (st.name[0] == '\0' || st.phone[0] == '\0') {
        set_status(st, cast(const(char)*)"Введите организацию/службу и телефон", THEME_ROLE_DANGER);
        return;
    }

    contact_link_tick(&st.link, &st.cb);
    if (st.link.fd < 0) {
        set_status(st, cast(const(char)*)"Сервис контактов недоступен", THEME_ROLE_DANGER);
        return;
    }

    if (contact_link_send_add(&st.link,
                              cast(const(char)*)st.name.ptr,
                              cast(const(char)*)st.phone.ptr) < 0) {
        contact_link_disconnect(&st.link, &st.cb, cb_now_ms());
        set_status(st, cast(const(char)*)"Сервис контактов недоступен", THEME_ROLE_DANGER);
        return;
    }
    st.add_pending = 1;
    set_status(st, cast(const(char)*)"Сохранение...", THEME_ROLE_TEXT_MUTED);
}

/* ======================== Вёрстка ======================== */

private void render_screen(void* ctx, Client* cli) {
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    scene_begin(cli);

    /* Компоновка по макету: поля формы с фиксированными отступами. */
    ui.build(cli, ui.column(fill, fill, START, STRETCH, 24, 50, 24, 24,
        ui.text("Новый контакт", 1.2f, TEXT, CENTER, fill),
        ui.spacer(54),
        ui.text("Организация/служба", 0.85f, MUTED),
        ui.spacer(14),
        ui.textline(WIDGET_ID_NAME, st.name.ptr,
                    INPUT, st.focus == 0, fill, 58),
        ui.spacer(32),
        ui.text("Телефон", 0.85f, MUTED),
        ui.spacer(10),
        ui.textline(WIDGET_ID_PHONE, st.phone.ptr,
                    INPUT, st.focus == 1, fill, 58),
        ui.spacer(36),
        ui.button(WIDGET_ID_ADD, "Сохранить", PRIMARY, fill, 54),
        ui.when(st.status[0] != '\0',
            ui.spacer(12),
            ui.text(st.status.ptr, 0.85f, st.status_role, START, fill))));
}

/* ======================== События ======================== */

private void on_event(void* ctx, Client* cli, const(GuiEvent)* ev) {
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    if (ev.type == GuiEventType.MOUSE_CLICK) {
        if (ev.widget_id == WIDGET_ID_NAME) {
            if (st.focus != 0) { st.focus = 0; cli.need_redraw = 1; }
        } else if (ev.widget_id == WIDGET_ID_PHONE) {
            if (st.focus != 1) { st.focus = 1; cli.need_redraw = 1; }
        } else if (ev.widget_id == WIDGET_ID_ADD) {
            submit_contact(st);
        }
    } else if (ev.type == GuiEventType.KEY_EVENT) {
        char* buf;
        size_t cap;
        if (st.focus == 0) { buf = st.name.ptr; cap = st.name.length; }
        else { buf = st.phone.ptr; cap = st.phone.length; }

        if (ev.key == KEY_TAB) {
            st.focus = (st.focus == 0) ? 1 : 0;
            cli.need_redraw = 1;
        } else if (ev.key == KEY_BACKSPACE) {
            ui_backspace_utf8(buf);
            cli.need_redraw = 1;
        } else if (ev.codepoint != 0) {
            ui_append_codepoint(buf, cap, ev.codepoint);
            cli.need_redraw = 1;
        }
    }
}

private void tick(void* ctx, Client* cli) {
    cast(void)cli;
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    contact_link_tick(&st.link, &st.cb);
}

private int extra_fd(void* ctx, Client* cli) {
    cast(void)cli;
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    return contact_link_extra_fd(&st.link);
}

private void on_extra(void* ctx, Client* cli) {
    cast(void)cli;
    NewContactScreen* st = cast(NewContactScreen*)ctx;
    contact_link_on_readable(&st.link, &st.cb);
}

extern(C) int main() {
    signal(SIGPIPE, SIG_IGN);

    Client cli;
    if (client_connect(&cli, "NewContact") < 0) return 1;
    if (client_scene_init(&cli, 16, 4096) < 0) {
        client_disconnect(&cli);
        return 1;
    }

    NewContactScreen st;
    memset(&st, 0, NewContactScreen.sizeof);
    st.cli = &cli;
    st.status_role = THEME_ROLE_SUCCESS;
    contact_link_init(&st.link);
    st.link.subscribe = 0;
    st.cb.ctx = &st;
    st.cb.on_result = &on_result;
    st.cb.on_disconnect = &on_disconnect;

    Screen hooks;
    memset(&hooks, 0, Screen.sizeof);
    hooks.ctx = &st;
    hooks.render = &render_screen;
    hooks.on_event = &on_event;
    hooks.tick = &tick;
    hooks.extra_fd = &extra_fd;
    hooks.on_extra = &on_extra;

    cli.need_redraw = 1;
    int rc = client_run(&cli, &hooks);
    if (st.link.fd >= 0) close(st.link.fd);
    client_disconnect(&cli);
    return rc == 0 ? 0 : 1;
}
