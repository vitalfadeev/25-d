/* server/main.d — точка входа GUI-сервера, SDL/GLES2 и главный цикл. */

module server.main;

import cimports;
import sys.net;
import sys.paths;
import gfx.renderer;
import ui_core.canvas;
import ui_widget.types;
import server.server;
import server.client_slots;
import server.client_protocol;
import server.font_loader;
import server.listview_controller;
import server.frame;
import server.scene_layout;

private int setup_window(Server* s, const(char)* fnt_path,
                         SDL_Window** out_win, SDL_GLContext* out_ctx) {
    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_EVENTS)) {
        fprintf(stderr, "SDL_Init: %s\n", SDL_GetError());
        return -1;
    }
    /* Одинаково на Android и на десктопе: OpenGL ES 2.0. */
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, cb_SDL_GL_CONTEXT_PROFILE_ES());
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 2);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 0);
    SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE, 8);

    int win_w = 480, win_h = 854;
    SDL_WindowFlags wflags = cast(SDL_WindowFlags)(
        cb_SDL_WINDOW_OPENGL() | cb_SDL_WINDOW_RESIZABLE());
    version(Android) {
        wflags |= cb_SDL_WINDOW_FULLSCREEN();
    } else {
        const(char)* vdrv = SDL_GetCurrentVideoDriver();
        if (vdrv && strcmp(vdrv, "kmsdrm") == 0)
            wflags |= cb_SDL_WINDOW_FULLSCREEN();
    }

    SDL_Window* win = SDL_CreateWindow("ES2 GUI Server (SDL3)",
                                       win_w, win_h, wflags);
    if (!win) {
        fprintf(stderr, "SDL_CreateWindow: %s\n", SDL_GetError());
        SDL_Quit();
        return -1;
    }
    SDL_GLContext glctx = SDL_GL_CreateContext(win);
    if (!glctx) {
        fprintf(stderr, "SDL_GL_CreateContext: %s\n", SDL_GetError());
        SDL_DestroyWindow(win);
        SDL_Quit();
        return -1;
    }
    SDL_GL_MakeCurrent(win, glctx);
    SDL_StartTextInput(win);
    s.vsync_on = SDL_GL_SetSwapInterval(1) ? 1 : 0;
    if (!s.vsync_on)
        fprintf(stderr, "[GuiServer] vsync недоступен — fallback SDL_Delay(16)\n");

    SDL_GetWindowSizeInPixels(win, &win_w, &win_h);
    SDL_GetWindowSize(win, &s.win_pt_w, &s.win_pt_h);
    s.win_w = win_w;
    s.win_h = win_h;

    fprintf(stderr, "[GuiServer] driver=%s (%dx%d) | %s | %s\n",
            vdrv ? vdrv : cast(const(char)*)"?", win_w, win_h,
            cast(const(char)*)glGetString(GL_VERSION),
            cast(const(char)*)glGetString(GL_RENDERER));

    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    gfx_init(&s.gfx);

    ServerFontInfo* fi = s.font_info;
    memset(fi, 0, ServerFontInfo.sizeof);
    fi.screen_w = cast(uint32_t)win_w;
    fi.screen_h = cast(uint32_t)win_h;
    LoadedFont lf = load_bmfont(fnt_path, fi);
    if (lf.rgba) {
        gfx_upload_font(&s.gfx, lf.rgba, cast(uint32_t)lf.width,
                        cast(uint32_t)lf.height);
        free(lf.rgba);
    }

    *out_win = win;
    *out_ctx = glctx;
    return 0;
}

private __gshared pid_t[8] g_children;
private __gshared int g_child_n;

private void spawn_child(const(char)* path, const(char)* arg0) {
    if (!path || !path[0]) return;
    pid_t pid = fork();
    if (pid == 0) {
        execl(path, arg0, cast(const(char)*)null);
        perror("execl");
        _exit(127);
    }
    if (pid > 0 && g_child_n < cast(int)(g_children.length)) {
        g_children[g_child_n++] = pid;
        fprintf(stderr, "[GuiServer] spawned %s pid=%d\n", path, cast(int)pid);
    } else if (pid < 0) {
        perror("fork");
    }
}

private void stop_children() {
    for (int i = 0; i < g_child_n; i++) {
        if (g_children[i] > 0) kill(g_children[i], SIGTERM);
    }
    for (int i = 0; i < g_child_n; i++) {
        if (g_children[i] > 0) waitpid(g_children[i], null, 0);
    }
    g_child_n = 0;
}

extern(C) int cb_native_lib_dir(char* buf, size_t cap);

private void maybe_autostart() {
    const(char)* auto_ = getenv("APP_AUTOSTART");
    version (Android) {
        if (!auto_ || !auto_[0]) auto_ = "1";
    }
    if (!auto_ || !auto_[0]) return;
    const(char)* bin = getenv("APP_BIN_DIR");
    char[320] bindir;
    bindir[0] = '\0';
    if (bin && bin[0]) {
        strncpy(bindir.ptr, bin, bindir.length - 1);
    } else {
        version (Android) {
            cb_native_lib_dir(bindir.ptr, bindir.length);
        }
    }
    char[320] p;
    const(char)*[3] names = ["contact_service", "phone_service", "app_client2"];
    const(char)*[3] arg0s = ["contact_service", "phone_service", "app_client2"];
    for (int i = 0; i < 3; i++) {
        if (bindir[0]) {
            snprintf(p.ptr, p.length, "%s/%s", bindir.ptr, names[i]);
            if (access(p.ptr, 0) != 0) {
                /* Android extracts executables as lib<name>.so */
                snprintf(p.ptr, p.length, "%s/lib%s.so", bindir.ptr, names[i]);
            }
            spawn_child(p.ptr, arg0s[i]);
        } else {
            spawn_child(names[i], arg0s[i]);
        }
        if (i < 2) usleep(100000);
    }
}

extern(C) int SDL_main(int argc, char** argv) { return gui_main(argc, argv); }
extern(C) int main(int argc, char** argv) { return gui_main(argc, argv); }

private int gui_main(int argc, char** argv) {
    paths_init();
    const(char)* fnt_path = (argc > 1) ? argv[1]
                                       : cast(const(char)*)"my_font.fnt";
    char[320] fnt_buf;
    fnt_buf[0] = '\0';
    const(char)* data = path_data_dir();
    if (argc <= 1 && data && data[0] && !(data[0] == '.' && data[1] == '\0')) {
        size_t i = 0; while (i + 1 < fnt_buf.length && data[i]) { fnt_buf[i] = data[i]; i++; }
        if (i > 0 && i + 1 < fnt_buf.length && fnt_buf[i-1] != '/') fnt_buf[i++] = '/';
        const(char)* leaf = "my_font.fnt"; size_t j = 0;
        while (i + 1 < fnt_buf.length && leaf[j]) { fnt_buf[i++] = leaf[j++]; }
        fnt_buf[i] = '\0';
        if (access(fnt_buf.ptr, 0) == 0) fnt_path = fnt_buf.ptr;
    }
    maybe_autostart();

    Server s;
    server_init(&s);

    s.lsock = unix_listen(path_gui_sock());
    if (s.lsock < 0) {
        perror("bind/listen");
        return 1;
    }

    s.font_fd = cb_memfd_create("server_font_metrics",
                             MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (s.font_fd < 0 ||
        ftruncate(s.font_fd, cast(off_t)ServerFontInfo.sizeof) < 0) {
        perror("memfd font");
        return 1;
    }
    s.font_info = cast(ServerFontInfo*)mmap(
        null, ServerFontInfo.sizeof, PROT_READ | PROT_WRITE,
        MAP_SHARED, s.font_fd, 0);
    if (cast(void*)s.font_info == MAP_FAILED) {
        perror("mmap font");
        return 1;
    }

    SDL_Window* win = null;
    SDL_GLContext glctx = null;
    if (setup_window(&s, fnt_path, &win, &glctx) < 0) {
        munmap(cast(void*)s.font_info, ServerFontInfo.sizeof);
        close(s.font_fd);
        close(s.lsock);
        unlink(path_gui_sock());
        return 1;
    }

    uint32_t gui_event_type = SDL_RegisterEvents(1);
    if (gui_event_type == 0) {
        fprintf(stderr, "[GuiServer] SDL_RegisterEvents failed: %s\n",
                SDL_GetError());
        return 1;
    }

    s.poller = cb_poller_create(gui_event_type, MAX_CLIENTS + 1);
    if (!s.poller || cb_poller_start(s.poller) < 0 ||
        cb_poller_add(s.poller, s.lsock, LISTEN_SLOT, 0) < 0) {
        fprintf(stderr, "[GuiServer] socket poller init failed\n");
        cb_poller_destroy(s.poller);
        return 1;
    }

    int lv_animating = 0;
    uint64_t last_ticks = cb_now_ms();
    while (s.running) {
        SDL_Event ev;
        bool have_ev = lv_animating
                     ? SDL_WaitEventTimeout(&ev, 16)
                     : SDL_WaitEvent(&ev);
        if (have_ev) s.redraw = 1;
        while (have_ev) {
            if (ev.type == SDL_EVENT_WINDOW_RESIZED ||
                ev.type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED) {
                SDL_GetWindowSizeInPixels(win, &s.win_w, &s.win_h);
                SDL_GetWindowSize(win, &s.win_pt_w, &s.win_pt_h);
                s.font_info.screen_w = cast(uint32_t)s.win_w;
                s.font_info.screen_h = cast(uint32_t)s.win_h;
                server_invalidate_layouts(&s);
            } else if (ev.type == SDL_EVENT_DID_ENTER_BACKGROUND) {
                /* При сворачивании просто перестаём крутить активный кадр. */
            } else if (ev.type == SDL_EVENT_WILL_ENTER_FOREGROUND) {
                s.need_upload = 1;
                s.redraw = 1;
            }
            server_handle_sdl_event(&s, &ev, gui_event_type, &lv_animating);
            have_ev = SDL_PollEvent(&ev);
        }

        uint64_t now_ticks = cb_now_ms();
        float dt = last_ticks < now_ticks
                 ? cast(float)(now_ticks - last_ticks) / 1000.0f : 0.0f;
        last_ticks = now_ticks;
        if (dt > 0.05f) dt = 0.05f;

        ListviewScroll[MAX_LV_SCROLL] scrolls;
        uint32_t scroll_count = 0;
        int any_anim = 0;
        if (s.active_slot >= 0 && s.active_slot < MAX_CLIENTS &&
            s.clients[s.active_slot].active) {
            if (server_update_listview_scroll(
                    &s.clients[s.active_slot], dt, scrolls.ptr,
                    MAX_LV_SCROLL, &scroll_count, &any_anim)) {
                s.need_upload = 1;
                s.redraw = 1;
            }
        }
        lv_animating = any_anim;

        if (s.redraw) {
            server_render(&s, scrolls.ptr, scroll_count);
            SDL_GL_SwapWindow(win);
            if (!s.vsync_on) SDL_Delay(16);
            s.redraw = 0;
        }
    }

    cb_poller_destroy(s.poller);
    for (int i = 0; i < MAX_CLIENTS; i++) {
        if (s.clients[i].active) {
            detach_scene(&s.clients[i]);
            detach_image(&s.clients[i]);
            close(s.clients[i].sock_fd);
        }
    }
    gfx_free(&s.gfx);
    canvas_free(&s.canvas);
    munmap(cast(void*)s.font_info, ServerFontInfo.sizeof);
    close(s.font_fd);
    close(s.lsock);
    SDL_GL_DestroyContext(glctx);
    SDL_DestroyWindow(win);
    SDL_Quit();
    unlink(path_gui_sock());
    return 0;
}
