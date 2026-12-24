/* sys/utf8.d — обёртка над utf8proc: единственное место, знающее о libutf8proc. */

module sys.utf8;

import cimports;

uint utf8_next(const(char)** str) {
    const(utf8proc_uint8_t)* s = cast(const(utf8proc_uint8_t)*)(*str);
    if (*s == 0) return 0;
    utf8proc_int32_t cp = 0;
    utf8proc_ssize_t n = utf8proc_iterate(s, -1, &cp);
    if (n <= 0) { *str = *str + 1; return '?'; }
    *str = *str + n;
    return cast(uint)cp;
}

size_t utf8_encode(char* dst, uint32_t cp) {
    utf8proc_ssize_t n = utf8proc_encode_char(cast(utf8proc_int32_t)cp,
                                               cast(utf8proc_uint8_t*)dst);
    if (n <= 0) return 0;
    return cast(size_t)n;
}
