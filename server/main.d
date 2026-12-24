/* server/main.d — точка входа GUI-сервера, SDL/GLES3 и главный цикл. */

module server.main;

import cimports;
import sys.net;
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
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK,
                        cb_SDL_GL_CONTEXT_PROFILE_ES());
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 0);
    SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE, 8);

    int win_w = 480, win_h = 854;
    SDL_WindowFlags wflags = cast(SDL_WindowFlags)(
        cb_SDL_WINDOW_OPENGL() | cb_SDL_WINDOW_RESIZABLE());
    const(char)* vdrv = SDL_GetCurrentVideoDriver();
    if (vdrv && strcmp(vdrv, "kmsdrm") == 0)
        wflags |= cb_SDL_WINDOW_FULLSCREEN();

    SDL_Window* win = SDL_CreateWindow("ES3 GUI Server (SDL3)",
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

    UiCaps caps;
    memset(&caps, 0, UiCaps.sizeof);
    caps.instancing = 1;
    caps.has_vao = 1;
    caps.pDrawInstanced = cast(PFN_DrawInstanced)
        SDL_GL_GetProcAddress("glDrawArraysInstanced");
    caps.pDivisor = cast(PFN_AttribDivisor)
        SDL_GL_GetProcAddress("glVertexAttribDivisor");
    caps.pGenVAO = cast(PFN_GenVertexArrays)
        SDL_GL_GetProcAddress("glGenVertexArrays");
    caps.pBindVAO = cast(PFN_BindVertexArray)
        SDL_GL_GetProcAddress("glBindVertexArray");
    caps.pDeleteVAO = cast(PFN_DeleteVertexArrays)
        SDL_GL_GetProcAddress("glDeleteVertexArrays");
    fprintf(stderr, "[GuiServer] ES3 core: instancing=%d vaos=%d\n",
            caps.instancing, caps.has_vao);

    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    gfx_init(&s.gfx, &caps);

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

extern(C) int main(int argc, char** argv) {
    const(char)* fnt_path = (argc > 1) ? argv[1]
                                       : cast(const(char)*)"my_font.fnt";

    Server s;
    server_init(&s);

    s.lsock = unix_listen(SOCK_PATH.ptr);
    if (s.lsock < 0) {
        perror("bind/listen");
        return 1;
    }

    s.font_fd = memfd_create("server_font_metrics",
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
        unlink(SOCK_PATH.ptr);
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
    unlink(SOCK_PATH.ptr);
    return 0;
}
