/* ui_core/color.d — операции над RGBA8, упакованным в uint32 (0xRRGGBBAA). */

module ui_core.color;

import cimports;

uint darken_rgba(uint32_t c, uint num, uint den) {
    uint r = ((c >> 24) & 0xFF) * num / den;
    uint g = ((c >> 16) & 0xFF) * num / den;
    uint b = ((c >>  8) & 0xFF) * num / den;
    uint a =  (c        & 0xFF);
    return (r << 24) | (g << 16) | (b << 8) | a;
}

uint scale_alpha(uint32_t c, float scale) {
    if (scale < 0.0f) scale = 0.0f;
    uint a = cast(uint)(cast(float)(c & 0xFF) * scale + 0.5f);
    if (a > 255) a = 255;
    return (c & 0xFFFFFF00u) | a;
}

uint mix_rgb(uint32_t fg, uint32_t bg, float t) {
    if (t < 0.0f) t = 0.0f;
    if (t > 1.0f) t = 1.0f;
    float inv = 1.0f - t;
    uint r = cast(uint)(cast(float)((fg >> 24) & 0xFF) * inv
              + cast(float)((bg >> 24) & 0xFF) * t + 0.5f);
    uint g = cast(uint)(cast(float)((fg >> 16) & 0xFF) * inv
              + cast(float)((bg >> 16) & 0xFF) * t + 0.5f);
    uint b = cast(uint)(cast(float)((fg >>  8) & 0xFF) * inv
              + cast(float)((bg >>  8) & 0xFF) * t + 0.5f);
    uint a =  (bg        & 0xFF);
    return (r << 24) | (g << 16) | (b << 8) | a;
}

void ui_pack_rgba(uint32_t c, uint8_t* r, uint8_t* g, uint8_t* b, uint8_t* a) {
    *r = (c >> 24) & 0xFF;
    *g = (c >> 16) & 0xFF;
    *b = (c >>  8) & 0xFF;
    *a =  c        & 0xFF;
}
