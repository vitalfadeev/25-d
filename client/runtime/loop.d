/* client/runtime/loop.d — единый цикл клиента: poll, декодирование событий,
 * вызов колбэков Screen, перерисовка и commit. */

module client.runtime.loop;

import cimports;
import sys.ipc;
import client.runtime.types;
import client.runtime.session;

private bool decode_gui_event(const(IpcHeader)* h, const(ubyte)* payload,
                              ref GuiEvent ev) {
    memset(&ev, 0, GuiEvent.sizeof);
    switch (h.type) {
        case GUI_MSG_MOUSE_CLICK: {
            if (h.length < GuiMouseClick.sizeof) return false;
            GuiMouseClick m;
            memcpy(&m, payload, GuiMouseClick.sizeof);
            ev.type = GuiEventType.MOUSE_CLICK;
            ev.widget_id = m.widget_id;
            ev.button = m.button;
            ev.x = m.x; ev.y = m.y;
            return true;
        }
        case GUI_MSG_LISTVIEW_CHANGED: {
            if (h.length < GuiListviewChanged.sizeof) return false;
            GuiListviewChanged m;
            memcpy(&m, payload, GuiListviewChanged.sizeof);
            ev.type = GuiEventType.LISTVIEW_CHANGED;
            ev.widget_id = m.widget_id;
            ev.selected_index = m.selected_index;
            return true;
        }
        case GUI_MSG_LIST_ITEM_ACTIVATED: {
            if (h.length < GuiListItemActivated.sizeof) return false;
            GuiListItemActivated m;
            memcpy(&m, payload, GuiListItemActivated.sizeof);
            ev.type = GuiEventType.LIST_ITEM_ACTIVATED;
            ev.widget_id = m.widget_id;
            ev.index = m.index;
            return true;
        }
        case GUI_MSG_KEY_EVENT: {
            if (h.length < GuiKeyEvent.sizeof) return false;
            GuiKeyEvent m;
            memcpy(&m, payload, GuiKeyEvent.sizeof);
            ev.type = GuiEventType.KEY_EVENT;
            ev.codepoint = m.codepoint;
            ev.key = m.key;
            return true;
        }
        case GUI_MSG_BUTTON_ACTIVATED: {
            if (h.length < GuiButtonActivated.sizeof) return false;
            GuiButtonActivated m;
            memcpy(&m, payload, GuiButtonActivated.sizeof);
            ev.type = GuiEventType.BUTTON_ACTIVATED;
            ev.widget_id = m.widget_id;
            return true;
        }
        default:
            return false;
    }
}

int client_run(Client* cli, Screen* screen) {
    IpReader!4096 reader;
    reader.reset();
    int rc = 0;

    while (cli.running) {
        if (screen.tick) screen.tick(screen.ctx, cli);
        if (!cli.running) break;

        int extra = -1;
        if (screen.extra_fd) extra = screen.extra_fd(screen.ctx, cli);

        pollfd[2] pfds;
        int nfds = 0;
        pfds[0] = pollfd.init;
        pfds[0].fd = cli.sock_fd;
        pfds[0].events = POLLIN;
        nfds = 1;

        int extra_idx = -1;
        if (extra >= 0) {
            extra_idx = nfds;
            pfds[nfds] = pollfd.init;
            pfds[nfds].fd = extra;
            pfds[nfds].events = POLLIN;
            nfds++;
        }

        int pr = poll(pfds.ptr, cast(nfds_t)nfds, 16);
        if (pr < 0) {
            if (errno == EINTR) continue;
            perror("poll");
            rc = -1;
            break;
        }

        if (pr > 0 && extra_idx >= 0 && pfds[extra_idx].revents != 0) {
            if (screen.on_extra) screen.on_extra(screen.ctx, cli);
        }

        if (pr > 0 && (pfds[0].revents & (POLLIN | POLLHUP | POLLERR))) {
            if (reader.read_available(cli.sock_fd) < 0) {
                cli.running = 0;
                break;
            }
        }

        for (;;) {
            IpcHeader h;
            const(ubyte)* payload;
            int nr = reader.next(h, payload);
            if (nr < 0) { cli.running = 0; rc = -1; break; }
            if (nr == 0) break;
            if (h.type == GUI_MSG_FONT_INFO) {
                int fd = reader.take_fd();
                GuiFontInfo info;
                int ok = 0;
                if (h.length >= GuiFontInfo.sizeof) {
                    memcpy(&info, payload, GuiFontInfo.sizeof);
                    ok = 1;
                }
                reader.consume(h.length);
                if (ok) client_apply_font_info(cli, &info, fd);
                else if (fd >= 0) close(fd);
                continue;
            }
            GuiEvent ev;
            bool ok = decode_gui_event(&h, payload, ev);
            reader.consume(h.length);
            if (ok && screen.on_event)
                screen.on_event(screen.ctx, cli, &ev);
            if (!cli.running) break;
        }
        if (!cli.running) break;

        if (cli.need_redraw) {
            if (screen.render) screen.render(screen.ctx, cli);
            cli.need_redraw = 0;
            if (client_commit(cli) < 0) {
                rc = -1;
                break;
            }
        }
    }
    return rc;
}
