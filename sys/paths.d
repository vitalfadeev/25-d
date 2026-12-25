/* sys/paths.d — пути к сокетам/данным: env-переопределение для Android. */

module sys.paths;

import cimports;

__gshared char[256] g_run_dir;
__gshared char[256] g_data_dir;
__gshared char[320] g_gui_sock;
__gshared char[320] g_contact_sock;
__gshared char[320] g_phone_sock;
__gshared char[320] g_contact_csv;
__gshared int g_paths_ready;

private void copy_cstr(char* dst, size_t cap, const(char)* src) {
    if (!dst || cap == 0) return;
    size_t i = 0;
    if (src) {
        while (i + 1 < cap && src[i]) { dst[i] = src[i]; i++; }
    }
    dst[i] = '\0';
}

private void join_path(char* dst, size_t cap, const(char)* dir, const(char)* leaf) {
    if (!dst || cap == 0) return;
    size_t i = 0;
    if (dir) {
        while (i + 1 < cap && dir[i]) { dst[i] = dir[i]; i++; }
    }
    if (i > 0 && i + 1 < cap && dst[i - 1] != '/') dst[i++] = '/';
    size_t j = 0;
    if (leaf) {
        while (i + 1 < cap && leaf[j]) { dst[i++] = leaf[j++]; }
    }
    dst[i] = '\0';
}

extern(C) const(char)* cb_android_storage_path();

void paths_init() {
    if (g_paths_ready) return;
    const(char)* run = getenv("APP_RUN_DIR");
    if (!run || !run[0]) run = getenv("TMPDIR");
    version (Android) {
        if (!run || !run[0]) run = cb_android_storage_path();
    }
    if (!run || !run[0]) run = "/tmp";
    const(char)* data = getenv("APP_DATA_DIR");
    if (!data || !data[0]) data = getenv("APP_RUN_DIR");
    version (Android) {
        if (!data || !data[0]) data = cb_android_storage_path();
    }
    if (!data || !data[0]) data = ".";

    copy_cstr(g_run_dir.ptr, g_run_dir.length, run);
    copy_cstr(g_data_dir.ptr, g_data_dir.length, data);
    join_path(g_gui_sock.ptr, g_gui_sock.length, g_run_dir.ptr, "25-d.service.gui_server.sock");
    join_path(g_contact_sock.ptr, g_contact_sock.length, g_run_dir.ptr, "25-d.service.contact.sock");
    join_path(g_phone_sock.ptr, g_phone_sock.length, g_run_dir.ptr, "25-d.service.phone.sock");
    join_path(g_contact_csv.ptr, g_contact_csv.length, g_data_dir.ptr, "contact.csv");
    g_paths_ready = 1;
}

const(char)* path_run_dir() { paths_init(); return g_run_dir.ptr; }
const(char)* path_data_dir() { paths_init(); return g_data_dir.ptr; }
const(char)* path_gui_sock() { paths_init(); return g_gui_sock.ptr; }
const(char)* path_contact_sock() { paths_init(); return g_contact_sock.ptr; }
const(char)* path_phone_sock() { paths_init(); return g_phone_sock.ptr; }
const(char)* path_contact_csv() { paths_init(); return g_contact_csv.ptr; }
