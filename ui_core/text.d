/* ui_core/text.d — текстовые утилиты: UTF-8, измерение, обрезка, ввод. */

module ui_core.text;

import cimports;
import sys.utf8;

uint ui_next_utf8(const(char)** str) {
    return utf8_next(str);
}

private float ui_glyph_advance(const(ServerFontInfo)* fi, uint cp, float scale) {
    if (!fi || cp >= MAX_CODEPOINT || !fi.metrics[cp].valid) return 0.0f;
    return fi.metrics[cp].xadvance * scale;
}

float ui_measure_span(const(ServerFontInfo)* fi, const(char)* text, size_t len,
                      float scale) {
    if (!fi || !text) return 0.0f;
    float w = 0.0f;
    const(char)* p = text;
    const(char)* end = text + len;
    while (p < end && *p) {
        uint cp = ui_next_utf8(&p);
        w += ui_glyph_advance(fi, cp, scale);
    }
    return w;
}

float ui_measure_text(const(ServerFontInfo)* fi, const(char)* text, float scale) {
    if (!fi || !text) return 0;
    float w = 0;
    const(char)* p = text;
    while (*p) {
        uint cp = ui_next_utf8(&p);
        w += ui_glyph_advance(fi, cp, scale);
    }
    return w;
}

/* Одна строка после разбиения текста по ширине и явным '\n'. */
struct UiTextLine {
    const(char)* start;
    size_t       length;   /* байт без завершающего NUL/'\n' */
    float        width;
}

/* Результат подгонки текста под ширину с многоточием. */
struct UiTextEllipsis {
    const(char)* start;        /* начало исходного фрагмента */
    size_t       length;       /* байт префикса без "..." */
    float        width;        /* ширина префикса */
    float        total_width;  /* ширина того, что реально рисуем */
    bool         truncated;    /* добавлять ли "..." */
}

/* Возвращает следующую строку из *cursor, сдвигая курсор.
 * max_w <= 0 отключает перенос по ширине (остаются только '\n'). */
bool ui_text_next_line(const(ServerFontInfo)* fi, float scale, float max_w,
                       const(char)** cursor, UiTextLine* res) {
    if (!fi || !cursor || !res) return false;
    const(char)* start = *cursor;
    if (!start || !*start) return false;

    const(char)* q = start;
    const(char)* break_pos = null;
    float line_w = 0.0f;
    float break_w = 0.0f;
    bool has_glyph = false;

    while (*q && *q != '\n') {
        const(char)* cp_start = q;
        uint cp = ui_next_utf8(&q);
        float adv = ui_glyph_advance(fi, cp, scale);

        if (cp == ' ') {
            break_pos = cp_start;
            break_w = line_w;
            if (max_w > 0.0f && has_glyph && line_w + adv > max_w) {
                const(char)* next = cp_start;
                while (*next == ' ') next++;
                res.start = start;
                res.length = cast(size_t)(cp_start - start);
                res.width = line_w;
                *cursor = next;
                return true;
            }
            line_w += adv;
            has_glyph = true;
            continue;
        }

        if (max_w > 0.0f && line_w + adv > max_w && has_glyph) {
            if (break_pos && break_pos > start) {
                const(char)* next = break_pos;
                while (*next == ' ') next++;
                res.start = start;
                res.length = cast(size_t)(break_pos - start);
                res.width = break_w;
                *cursor = next;
                return true;
            }
            res.start = start;
            res.length = cast(size_t)(cp_start - start);
            res.width = line_w;
            *cursor = cp_start;
            return true;
        }

        line_w += adv;
        has_glyph = true;
    }

    res.start = start;
    res.length = cast(size_t)(q - start);
    res.width = line_w;
    if (*q == '\n') *cursor = q + 1;
    else *cursor = q;
    return true;
}

void ui_text_wrap_metrics(const(ServerFontInfo)* fi, const(char)* text,
                          float scale, float max_w,
                          size_t* out_lines, float* out_max_w) {
    size_t lines = 0;
    float max_line_w = 0.0f;
    const(char)* cur = text;
    UiTextLine line;
    while (ui_text_next_line(fi, scale, max_w, &cur, &line)) {
        if (line.width > max_line_w) max_line_w = line.width;
        lines++;
    }
    if (lines == 0) lines = 1;
    if (out_lines) *out_lines = lines;
    if (out_max_w) *out_max_w = max_line_w;
}

/* Длиннейший префикс фрагмента [text, text+span_len), после которого
 * ещё влезает "...". Результат всегда помечен truncated=true. */
void ui_text_ellipsize_span(const(ServerFontInfo)* fi, const(char)* text,
                            size_t span_len, float scale, float max_w,
                            UiTextEllipsis* res) {
    if (!res) return;
    res.start = text;
    res.length = 0;
    res.width = 0.0f;
    res.total_width = 0.0f;
    res.truncated = true;
    if (!fi || !text) return;

    float dots_w = ui_measure_span(fi, cast(const(char)*)"...", 3, scale);
    if (max_w <= 0.0f) {
        res.total_width = dots_w;
        return;
    }

    float limit = max_w - dots_w;
    const(char)* p = text;
    const(char)* end = text + span_len;
    float acc = 0.0f;
    while (p < end && *p && *p != '\n') {
        const(char)* cp_start = p;
        uint cp = ui_next_utf8(&p);
        float adv = ui_glyph_advance(fi, cp, scale);
        if (acc + adv > limit) {
            p = cp_start;
            break;
        }
        acc += adv;
    }

    size_t taken = cast(size_t)(p - text);
    while (taken > 0 && text[taken - 1] == ' ') taken--;
    float taken_w = ui_measure_span(fi, text, taken, scale);
    res.length = taken;
    res.width = taken_w;
    res.total_width = taken_w + dots_w;
}

/* Подгонка однострочного текста под max_w: без изменений, если
 * помещается, иначе префикс + "...". Явный '\n' обрывает строку. */
void ui_text_fit_ellipsis(const(ServerFontInfo)* fi, const(char)* text,
                          float scale, float max_w, UiTextEllipsis* res) {
    if (!res) return;
    res.start = text;
    res.length = 0;
    res.width = 0.0f;
    res.total_width = 0.0f;
    res.truncated = false;
    if (!fi || !text) return;

    const(char)* p = text;
    float full_w = 0.0f;
    while (*p && *p != '\n') {
        uint cp = ui_next_utf8(&p);
        full_w += ui_glyph_advance(fi, cp, scale);
    }
    bool more_after_nl = (*p == '\n' && p[1] != '\0');
    if (!more_after_nl && full_w <= max_w) {
        res.length = cast(size_t)(p - text);
        res.width = full_w;
        res.total_width = full_w;
        res.truncated = false;
        return;
    }
    ui_text_ellipsize_span(fi, text, cast(size_t)(p - text), scale, max_w, res);
    res.truncated = true;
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
