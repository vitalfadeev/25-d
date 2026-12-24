/* ui_core/text.d — текстовые утилиты: UTF-8, измерение, обрезка, ввод. */

module ui_core.text;

import cimports;
import sys.utf8;

uint ui_next_utf8(const(char)** str) {
    return utf8_next(str);
}

float ui_measure_text(const(ServerFontInfo)* fi, const(char)* text, float scale) {
    if (!fi || !text) return 0;
    float w = 0;
    const(char)* p = text;
    while (*p) {
        uint cp = ui_next_utf8(&p);
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid)
            w += fi.metrics[cp].xadvance * scale;
    }
    return w;
}

void ui_truncate_text(const(ServerFontInfo)* fi, const(char)* text, float scale,
                      float max_w, char* buf, size_t buf_size) {
    if (!buf || buf_size == 0) return;
    if (!fi || !text) { buf[0] = '\0'; return; }
    float acc = 0;
    size_t n = 0;
    const(char)* p = text;
    while (*p && n + 4 < buf_size) {
        const(char)* save = p;
        uint cp = ui_next_utf8(&p);
        float adv = 0;
        if (cp < MAX_CODEPOINT && fi.metrics[cp].valid)
            adv = fi.metrics[cp].xadvance * scale;
        if (acc + adv > max_w) {
            buf[n++] = '.'; buf[n++] = '.'; buf[n++] = '.';
            break;
        }
        size_t bytes = cast(size_t)(p - save);
        if (n + bytes >= buf_size - 1) break;
        memcpy(buf + n, save, bytes);
        n += bytes;
        acc += adv;
    }
    buf[n] = '\0';
}

void ui_append_codepoint(char* buf, size_t cap, uint32_t cp) {
    if (!buf || cap == 0) return;
    char[4] tmp;
    size_t n = utf8_encode(tmp.ptr, cp);
    if (n == 0) return;
    size_t len = strlen(buf);
    if (len + n >= cap) return;
    memcpy(buf + len, tmp.ptr, n);
    buf[len + n] = '\0';
}

void ui_backspace_utf8(char* buf) {
    if (!buf) return;
    size_t n = strlen(buf);
    if (n == 0) return;
    n--;
    while (n > 0 && ((cast(ubyte)buf[n]) & 0xC0) == 0x80) n--;
    buf[n] = '\0';
}
