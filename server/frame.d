/* server/frame.d — приём подключений, обработка событий SDL и отрисовка кадра. */

module server.frame;

import cimports;
import ui_core.scene;
import ui_core.canvas;
import ui_widget.style;
import ui_widget.types;
import gfx.renderer;
import server.server;
import server.client_slots;
import server.client_protocol;
import server.listview_controller;
import server.scene_query;
import server.input;
import server.scene_layout;
import server.theme;

private ubyte* image_pixels(ClientImageBuffer* ib) {
    return cast(ubyte*)ib + ClientImageBuffer.sizeof;
}

void server_accept_clients(Server* s) {
    for (;;) {
        int cfd = cb_accept4(s.lsock, SOCK_NONBLOCK);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            if (errno != EAGAIN && errno != CB_EWOULDBLOCK)
                perror("accept4");
            break;
        }
        s.redraw = 1;
        int sl = -1;
        for (int i = 0; i < MAX_CLIENTS; i++) {
            if (!s.clients[i].active) { sl = i; break; }
        }
        if (sl < 0) {
            close(cfd);
            continue;
        }

        uint32_t gen = s.clients[sl].generation + 1;
        if (gen == 0) gen = 1;
        slot_reset(&s.clients[sl]);
        s.clients[sl].active = 1;
        s.clients[sl].sock_fd = cfd;
        s.clients[sl].id = s.next_id++;
        s.clients[sl].generation = gen;

        if (send_hello(cfd, s.clients[sl].id,
                       cast(uint32_t)s.win_w,
                       cast(uint32_t)s.win_h) < 0) {
            perror("send hello");
            close(cfd);
            s.clients[sl].active = 0;
            s.clients[sl].sock_fd = -1;
            continue;
        }
        if (cb_poller_add(s.poller, cfd, sl, gen) < 0) {
            fprintf(stderr, "[GuiServer] poller add failed fd=%d slot=%d\n",
                    cfd, sl);
            close(cfd);
            s.clients[sl].active = 0;
            s.clients[sl].sock_fd = -1;
            continue;
        }
        s.active_slot = sl;
        fprintf(stderr, "[GuiServer] client #%u connected\n",
                s.clients[sl].id);
    }
    cb_poller_rearm(s.poller, s.lsock, LISTEN_SLOT, 0);
}

int server_process_socket(Server* s, int slot_index, uint32_t generation) {
    if (slot_index < 0 || slot_index >= MAX_CLIENTS) return 0;
    ClientSlot* slot = &s.clients[slot_index];
    if (!slot.active || slot.generation != generation) return 0;
    s.redraw = 1;

    if (process_client_frames(slot, slot_index, &s.active_slot,
                              &s.need_upload, s.font_fd) > 0)
        return 1;

    fprintf(stderr, "[GuiServer] client #%u disconnected\n", slot.id);
    int old_fd = slot.sock_fd;
    cb_poller_del(s.poller, old_fd, slot_index, slot.generation);
    detach_scene(slot);
    detach_image(slot);
    close(old_fd);
    slot.sock_fd = -1;
    slot.active = 0;
    slot.press_widget_id = WIDGET_ID_NONE;
    slot.press_scene_id = 0;
    slot.press_button = 0;
    if (s.active_slot == slot_index) {
        s.active_slot = -1;
        for (int j = 0; j < MAX_CLIENTS; j++) {
            if (s.clients[j].active) {
                s.active_slot = j;
                s.need_upload = 1;
                break;
            }
        }
    }
    return 0;
}

void server_handle_sdl_event(Server* s, SDL_Event* ev, uint32_t gui_event_type,
                             int* lv_animating) {
    if (ev.type == gui_event_type) {
        int si = cast(int)cast(size_t)ev.user.data1;
        uint32_t sgen = cast(uint32_t)cast(size_t)ev.user.data2;
        if (si == LISTEN_SLOT) {
            server_accept_clients(s);
            s.redraw = 1;
        } else if (si >= 0 && si < MAX_CLIENTS &&
                   s.clients[si].active &&
                   s.clients[si].generation == sgen) {
            if (server_process_socket(s, si, sgen)) {
                cb_poller_rearm(s.poller, s.clients[si].sock_fd, si, sgen);
            }
        }
        return;
    }

    if (ev.type == SDL_EVENT_QUIT) {
        s.running = 0;
    } else if (ev.type == SDL_EVENT_WINDOW_RESIZED ||
               ev.type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED) {
        /* Размер обновляется в main после события. */
    } else if (ev.type == SDL_EVENT_KEY_DOWN) {
        server_input_key(s, ev.key.key);
    } else if (ev.type == SDL_EVENT_TEXT_INPUT) {
        if (ev.text.text) server_input_text(s, ev.text.text);
    } else if (ev.type == SDL_EVENT_MOUSE_BUTTON_DOWN ||
               ev.type == SDL_EVENT_MOUSE_BUTTON_UP) {
        if (s.active_slot >= 0 && s.active_slot < MAX_CLIENTS &&
            s.clients[s.active_slot].active) {
            float sx = s.win_pt_w > 0
                     ? cast(float)s.win_w / cast(float)s.win_pt_w : 1.0f;
            float sy = s.win_pt_h > 0
                     ? cast(float)s.win_h / cast(float)s.win_pt_h : 1.0f;
            float fx = ev.button.x * sx;
            float fy = ev.button.y * sy;
            int down = ev.type == SDL_EVENT_MOUSE_BUTTON_DOWN;
            server_input_mouse(s, down, fx, fy, ev.button.button);
        }
    } else if (ev.type == SDL_EVENT_FINGER_DOWN ||
               ev.type == SDL_EVENT_FINGER_UP ||
               ev.type == SDL_EVENT_FINGER_MOTION) {
        if (s.active_slot >= 0 && s.active_slot < MAX_CLIENTS &&
            s.clients[s.active_slot].active) {
            float fx = ev.tfinger.x * cast(float)s.win_w;
            float fy = ev.tfinger.y * cast(float)s.win_h;
            if (ev.type == SDL_EVENT_FINGER_DOWN)
                server_input_mouse(s, 1, fx, fy, SDL_BUTTON_LEFT);
            else if (ev.type == SDL_EVENT_FINGER_UP)
                server_input_mouse(s, 0, fx, fy, SDL_BUTTON_LEFT);
        }
    }
    cast(void)lv_animating;
}

static void upload_image_texture(ClientSlot* slot) {
    if (!slot.img_buf || !slot.img_dirty) return;
    if (!slot.img_tex) glGenTextures(1, &slot.img_tex);
    glBindTexture(GL_TEXTURE_2D, slot.img_tex);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    if (slot.tex_w != slot.img_buf.img_width ||
        slot.tex_h != slot.img_buf.img_height) {
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA,
                     cast(GLsizei)slot.img_buf.img_width,
                     cast(GLsizei)slot.img_buf.img_height, 0,
                     GL_RGBA, GL_UNSIGNED_BYTE,
                     cast(const(void)*)image_pixels(slot.img_buf));
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        slot.tex_w = slot.img_buf.img_width;
        slot.tex_h = slot.img_buf.img_height;
    } else {
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0,
                        cast(GLsizei)slot.img_buf.img_width,
                        cast(GLsizei)slot.img_buf.img_height,
                        GL_RGBA, GL_UNSIGNED_BYTE,
                        cast(const(void)*)image_pixels(slot.img_buf));
    }
    slot.img_dirty = 0;
}

private int floor_f(float v) {
    int i = cast(int)v;
    if (cast(float)i > v) i--;
    return i;
}

private int ceil_f(float v) {
    int i = cast(int)v;
    if (cast(float)i < v) i++;
    return i;
}

/* Проверяет, что заранее выпукленное окно строк покрывает видимую область
 * при текущем visual_index. Иначе нужна пересборка канваса. */
private bool listview_window_covers(const(ListViewGpu)* lv) {
    if (lv.item_count <= 0) return true;
    float top = lv.y + LV_BORDER;
    float bottom = lv.y + lv.h - LV_BORDER;
    if (bottom <= top) return true;
    float center_top = lv.y + (lv.h - LV_ROW_H) * 0.5f;
    float min_v = lv.visual_index + (top - center_top) / LV_ROW_H - 1.0f;
    float max_v = lv.visual_index + (bottom - center_top) / LV_ROW_H;
    int min_i = floor_f(min_v) + 1;
    int max_i = ceil_f(max_v) - 1;
    if (min_i < 0) min_i = 0;
    if (max_i >= lv.item_count) max_i = lv.item_count - 1;
    if (min_i > max_i) return true;
    return lv.row_first <= min_i && lv.row_last >= max_i;
}

private void sync_listview_scroll(Server* s, const(ListviewScroll)* scrolls,
                                  uint32_t scroll_count, int* out_rebuild) {
    for (uint i = 0; i < s.canvas.listview_count; i++) {
        ListViewGpu* lv = &s.canvas.listviews[i];
        if (scrolls) {
            for (uint j = 0; j < scroll_count; j++) {
                if (scrolls[j].widget_id == lv.widget_id) {
                    lv.visual_index = scrolls[j].visual_index;
                    break;
                }
            }
        }
        if (out_rebuild && !listview_window_covers(lv))
            *out_rebuild = 1;
    }
}

void server_render(Server* s, const(ListviewScroll)* scrolls,
                   uint32_t scroll_count) {
    glViewport(0, 0, s.win_w, s.win_h);
    ClientSlot* slot = null;
    if (s.active_slot >= 0 && s.active_slot < MAX_CLIENTS &&
        s.clients[s.active_slot].active)
        slot = &s.clients[s.active_slot];

    if (!slot) {
        glClearColor(0.08f, 0.09f, 0.11f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        return;
    }

    server_ensure_layout(s, slot);
    Scene* snap = slot.snapshot;
    /* Цвет фона берётся из серверной темы, а не от клиента. */
    uint32_t bg = snap ? theme_current().bg : theme_current().bg;
    glClearColor(cast(float)((bg >> 24) & 0xFF) / 255.0f,
                 cast(float)((bg >> 16) & 0xFF) / 255.0f,
                 cast(float)((bg >> 8) & 0xFF) / 255.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);

    upload_image_texture(slot);

    int need_rebuild = 0;
    if (!s.need_upload)
        sync_listview_scroll(s, scrolls, scroll_count, &need_rebuild);

    if (s.need_upload || need_rebuild) {
        canvas_reset(&s.canvas);
        if (snap) {
            size_t need_min = calc_scene_size(snap.widget_capacity,
                                               snap.string_capacity);
            if (slot.snapshot_size >= need_min)
                scene_expand_widgets(&s.canvas, s.font_info, snap,
                                     scrolls, scroll_count);
        }
        gfx_upload(&s.gfx, &s.canvas);
        s.need_upload = 0;
    }

    theme_listview_palette(&s.canvas.listview_palette);
    theme_button_palette(&s.canvas.button_palette);
    theme_textline_palette(&s.canvas.textline_palette);
    gfx_draw(&s.gfx, &s.canvas, cast(uint32_t)s.win_w,
             cast(uint32_t)s.win_h, slot.img_tex);
}
