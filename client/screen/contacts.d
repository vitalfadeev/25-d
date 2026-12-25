/* client/screen/contacts.d — экран списка контактов (app_client2). */

module client.screen.contacts;

import cimports;
import client.runtime.types;
import client.runtime.loop;
import client.runtime.session;
import client.runtime.scene_writer;
import client.links.contact;
import client.links.phone;
import client.ui_kit.theme;
import ui_widget.style;

enum int WIDGET_ID_CONTACTS = 0;
enum int WIDGET_ID_ADD_BTN  = 1;
enum int MAX_CONTACTS       = 256;
__gshared char[320] g_client3_bin;
__gshared char[320] g_client4_bin;
__gshared int g_bins_ready;

private void copy_bin_path(char* dst, size_t cap, const(char)* envname, const(char)* fallback) {
    const(char)* v = getenv(envname);
    if (!v || !v[0]) v = fallback;
    size_t i = 0; while (i + 1 < cap && v[i]) { dst[i] = v[i]; i++; } dst[i] = '\0';
}

private void bins_init() {
    if (g_bins_ready) return;
    copy_bin_path(g_client3_bin.ptr, g_client3_bin.length, "APP_CLIENT3_BIN", "./app_client3");
    copy_bin_path(g_client4_bin.ptr, g_client4_bin.length, "APP_CLIENT4_BIN", "./app_client4");
    g_bins_ready = 1;
}

enum float ADD_BTN_H      = 56.0f;
enum float ADD_BTN_MARGIN = 16.0f;
enum float HEADER_H       = 120.0f;
enum float LV_Y           = HEADER_H;

struct Contact {
    char[64] name;
    char[32] phone;
    char[104] display;
}

struct ContactsScreen {
    Client* cli;
    ContactLink link;
    ContactCallbacks cb;

    Contact[MAX_CONTACTS] contacts;
    const(char)*[MAX_CONTACTS] contact_ptrs;
    int count;
    int selected_index;
}

/* ======================== Действия ======================== */

private void launch_call_screen(const(char)* name, const(char)* phone) {
    char[PHONE_TEXT_MAX] err;
    err[0] = '\0';
    if (phone_client_call(phone, err.ptr, err.length) < 0) {
        fprintf(stderr, "[Contacts] Не удалось позвонить на %s: %s\n",
                phone, err.ptr);
        return;
    }
    pid_t pid = fork();
    if (pid < 0) { perror("[Contacts] fork"); return; }
    if (pid == 0) {
        bins_init();
        execl(g_client3_bin.ptr, "app_client3", name, phone,
              cast(const(char)*)null);
        perror("[Contacts] execl app_client3");
        _exit(127);
    }
    fprintf(stderr, "[Contacts] Запущен %s (PID %d) для '%s' (%s)\n",
            g_client3_bin.ptr, cast(int)pid, name, phone);
}

private void launch_add_contact_screen() {
    pid_t pid = fork();
    if (pid < 0) { perror("[Contacts] fork"); return; }
    if (pid == 0) {
        bins_init();
        execl(g_client4_bin.ptr, "app_client4", cast(const(char)*)null);
        perror("[Contacts] execl app_client4");
        _exit(127);
    }
    fprintf(stderr, "[Contacts] Запущен %s (PID %d)\n",
            g_client4_bin.ptr, cast(int)pid);
}

/* ======================== Форматирование ======================== */

private void format_phone(const(char)* src, char* dst, size_t dst_size) {
    char[32] digits;
    size_t n = 0;
    for (const(char)* p = src; p && *p && n < digits.length - 1; p++) {
        if (*p >= '0' && *p <= '9') digits[n++] = *p;
    }
    digits[n] = '\0';

    if (n == 10 && n < digits.length - 1) {
        for (size_t i = n; i > 0; i--) digits[i] = digits[i - 1];
        digits[0] = '8';
        n++;
        digits[n] = '\0';
    }

    if (n == 11) {
        snprintf(dst, dst_size, "%c-%c%c%c-%c%c%c-%c%c-%c%c",
                 digits[0], digits[1], digits[2], digits[3],
                 digits[4], digits[5], digits[6],
                 digits[7], digits[8], digits[9], digits[10]);
    } else {
        snprintf(dst, dst_size, "%s", digits.ptr);
    }
}

private void format_phone_tail(const(char)* formatted, char* dst, size_t dst_size) {
    char[32] digits;
    size_t n = 0;
    for (const(char)* p = formatted; p && *p && n < digits.length - 1; p++) {
        if (*p >= '0' && *p <= '9') digits[n++] = *p;
    }
    digits[n] = '\0';
    if (n >= 4) {
        snprintf(dst, dst_size, "...%c%c-%c%c",
                 digits[n - 4], digits[n - 3], digits[n - 2], digits[n - 1]);
    } else {
        snprintf(dst, dst_size, "%s", formatted);
    }
}

private size_t bounded_strlen(const(char)* s, size_t cap) {
    size_t n = 0;
    while (n < cap && s[n] != '\0') n++;
    return n;
}

/* ======================== Состояние контактов ======================== */

private void apply_snapshot(ContactsScreen* st, const(ContactWire)* items,
                            int count) {
    if (count < 0) count = 0;
    if (count > MAX_CONTACTS) count = MAX_CONTACTS;
    st.count = count;

    for (int i = 0; i < st.count; i++) {
        Contact* item = &st.contacts[i];
        memset(item, 0, Contact.sizeof);

        size_t nl = bounded_strlen(items[i].name.ptr, items[i].name.length);
        if (nl >= item.name.length) nl = item.name.length - 1;
        if (nl > 0) memcpy(item.name.ptr, items[i].name.ptr, nl);
        item.name[nl] = '\0';

        format_phone(items[i].phone.ptr, item.phone.ptr, item.phone.length);
        if (item.phone[0] != '\0') {
            char[16] tail;
            format_phone_tail(item.phone.ptr, tail.ptr, tail.length);
            snprintf(item.display.ptr, item.display.length, "%s\t%s",
                     item.name.ptr, tail.ptr);
        } else {
            snprintf(item.display.ptr, item.display.length, "%s", item.name.ptr);
        }
        st.contact_ptrs[i] = cast(const(char)*)item.display.ptr;
    }
    if (st.count == 0) st.selected_index = -1;
    else if (st.selected_index < 0) st.selected_index = 0;
    else if (st.selected_index >= st.count) st.selected_index = st.count - 1;
}

private void on_snapshot(void* ctx, uint32_t msg_type, uint64_t ver,
                         const(ContactWire)* items, uint32_t count) {
    ContactsScreen* st = cast(ContactsScreen*)ctx;
    apply_snapshot(st, items, cast(int)count);
    st.cli.need_redraw = 1;
    const(char)* tag = (msg_type == CONTACT_MSG_CHANGED_SNAPSHOT)
                     ? cast(const(char)*)" [change]" : cast(const(char)*)"";
    fprintf(stderr, "[Contacts] Контакты обновлены: %d (v%lu)%s\n",
            st.count, cast(ulong)ver, tag);
}

private void on_result(void* ctx, const(ContactResult)* res) {
    cast(void)ctx;
    if (res.text[0] != '\0')
        fprintf(stderr, "[Contacts] Ошибка сервиса контактов: %s\n", res.text.ptr);
}

private void on_disconnect(void* ctx) {
    cast(void)ctx;
    fprintf(stderr, "[Contacts] Соединение с сервисом контактов потеряно\n");
}

/* ======================== Экран ======================== */

private void render_screen(void* ctx, Client* cli) {
    ContactsScreen* st = cast(ContactsScreen*)ctx;
    cli.scene.bg_color = COL_BG;
    scene_begin(cli);

    WidgetNode* root = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
        0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    scene_node_set_size(root, SIZE_FILL, 0.0f, SIZE_FILL, 0.0f);

    const(char)* header = cast(const(char)*)"Номер телефона";
    if (st.selected_index >= 0 && st.selected_index < st.count &&
        st.contacts[st.selected_index].phone[0] != '\0') {
        header = st.contacts[st.selected_index].phone.ptr;
    }

    WidgetNode* hdr = scene_layout_begin(
        cli, LAYOUT_STACK, LAYOUT_ALIGN_CENTER, LAYOUT_ALIGN_CENTER,
        12.0f, 12.0f, 12.0f, 12.0f, 0.0f);
    scene_node_set_size(hdr, SIZE_FILL, 0.0f, SIZE_FIXED, HEADER_H);
    WidgetNode* htext = scene_add_text_ex(
        cli, WIDGET_ID_NONE, header,
        (2.0f / 1.5f) * 1.25f, COL_TEXT, 1);
    scene_node_set_size(htext, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);
    scene_layout_end(cli);

    WidgetNode* lv = scene_add_listview(
        cli, WIDGET_ID_CONTACTS, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_ACCENT, COL_SURFACE, COL_TEXT, COL_ACCENT,
        st.selected_index, st.contact_ptrs.ptr, st.count);
    scene_node_set_size(lv, SIZE_FILL, 0.0f, SIZE_WEIGHT, 0.0f);
    scene_node_set_weight(lv, 1.0f);
    scene_node_set_limits(lv, 0.0f,
                          LV_ROW_H + 2.0f * LV_BORDER, 0.0f, 0.0f);

    WidgetNode* bottom = scene_layout_begin(
        cli, LAYOUT_ROW, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
        0.0f, ADD_BTN_MARGIN,
        0.0f, ADD_BTN_MARGIN, 0.0f);
    scene_node_set_size(bottom, SIZE_FILL, 0.0f, SIZE_WRAP, 0.0f);
    WidgetNode* btn = scene_add_button_glass(
        cli, WIDGET_ID_ADD_BTN, 0.0f, 0.0f, 0.0f, 0.0f,
        COL_TEXT_ON_ACCENT, COL_BUTTON_BG,
        cast(const(char)*)"Добавить", 0.5f);
    scene_node_set_size(btn, SIZE_FILL, 0.0f, SIZE_FIXED, ADD_BTN_H);
    scene_layout_end(cli);

    scene_layout_end(cli);
}

private void on_event(void* ctx, Client* cli, const(GuiEvent)* ev) {
    ContactsScreen* st = cast(ContactsScreen*)ctx;
    if (ev.kind == GuiEventKind.MOUSE_CLICK &&
        ev.widget_id == WIDGET_ID_ADD_BTN) {
        fprintf(stderr, "[Contacts] Button 'Добавить' clicked (%.0f,%.0f)\n",
                ev.x, ev.y);
        launch_add_contact_screen();
    } else if (ev.kind == GuiEventKind.LISTVIEW_CHANGED) {
        if (ev.widget_id == WIDGET_ID_CONTACTS &&
            ev.selected_index >= 0 && ev.selected_index < st.count) {
            st.selected_index = ev.selected_index;
            cli.need_redraw = 1;
            fprintf(stderr, "[Contacts] Выбрана строка: Имя='%s', Телефон='%s' (row %d)\n",
                    st.contacts[st.selected_index].name.ptr,
                    st.contacts[st.selected_index].phone.ptr,
                    st.selected_index);
        }
    } else if (ev.kind == GuiEventKind.LIST_ITEM_ACTIVATED) {
        if (ev.widget_id == WIDGET_ID_CONTACTS &&
            ev.index >= 0 && ev.index < st.count) {
            st.selected_index = ev.index;
            launch_call_screen(st.contacts[st.selected_index].name.ptr,
                               st.contacts[st.selected_index].phone.ptr);
        }
    }
}

private int extra_fd(void* ctx, Client* cli) {
    cast(void)cli;
    ContactsScreen* st = cast(ContactsScreen*)ctx;
    return contact_link_extra_fd(&st.link);
}

private void tick(void* ctx, Client* cli) {
    cast(void)cli;
    ContactsScreen* st = cast(ContactsScreen*)ctx;
    contact_link_tick(&st.link, &st.cb);
}

private void on_extra(void* ctx, Client* cli) {
    cast(void)cli;
    ContactsScreen* st = cast(ContactsScreen*)ctx;
    contact_link_on_readable(&st.link, &st.cb);
}

extern(C) int main() {
    signal(SIGCHLD, SIG_IGN);
    Client cli;
    if (client_connect(&cli, "Contacts") < 0) return 1;
    if (client_scene_init(&cli, 32, 4096) < 0) {
        client_disconnect(&cli);
        return 1;
    }

    ContactsScreen st;
    memset(&st, 0, ContactsScreen.sizeof);
    st.cli = &cli;
    st.selected_index = -1;
    contact_link_init(&st.link);
    st.link.subscribe = 1;
    st.cb.ctx = &st;
    st.cb.on_snapshot = &on_snapshot;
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
