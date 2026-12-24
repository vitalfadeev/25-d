/* server/font_loader.d — загрузка BMFont и PNG-атласа в ServerFontInfo.
 * Возвращает RGBA-пиксели атласа; загрузка в GL выполняется в gfx/renderer. */

module server.font_loader;

import cimports;

struct LoadedFont {
    ubyte* rgba;
    int width;
    int height;
}

private bool load_png_rgba(const(char)* filename, ref ubyte* out_rgba,
                           ref int out_w, ref int out_h) {
    FILE* fp = fopen(filename, "rb");
    if (!fp) { perror(filename); return false; }
    png_structp png = png_create_read_struct(PNG_LIBPNG_VER_STRING.ptr,
                                              null, null, null);
    png_infop info = png_create_info_struct(png);
    if (!png || !info || setjmp(png_jmpbuf(png))) {
        fprintf(stderr, "PNG: %s\n", filename);
        fclose(fp);
        return false;
    }
    png_init_io(png, fp);
    png_read_info(png, info);
    int width  = png_get_image_width(png, info);
    int height = png_get_image_height(png, info);
    png_byte ct = png_get_color_type(png, info);
    png_byte bd = png_get_bit_depth(png, info);
    if (bd == 16) png_set_strip_16(png);
    if (ct == PNG_COLOR_TYPE_PALETTE) png_set_palette_to_rgb(png);
    if (ct == PNG_COLOR_TYPE_GRAY && bd < 8)
        png_set_expand_gray_1_2_4_to_8(png);
    if (png_get_valid(png, info, PNG_INFO_tRNS)) png_set_tRNS_to_alpha(png);
    if (ct == PNG_COLOR_TYPE_RGB || ct == PNG_COLOR_TYPE_GRAY ||
        ct == PNG_COLOR_TYPE_PALETTE)
        png_set_filler(png, 0xFF, PNG_FILLER_AFTER);
    if (ct == PNG_COLOR_TYPE_GRAY || ct == PNG_COLOR_TYPE_GRAY_ALPHA)
        png_set_gray_to_rgb(png);
    png_read_update_info(png, info);

    ubyte* rgba = cast(ubyte*)malloc(cast(size_t)width * height * 4);
    if (!rgba) { fclose(fp); return false; }
    png_bytep* rows = cast(png_bytep*)malloc((png_bytep).sizeof * height);
    if (!rows) { free(rgba); fclose(fp); return false; }
    for (int y = 0; y < height; y++)
        rows[y] = cast(png_bytep)(rgba + cast(size_t)y * width * 4);
    png_read_image(png, rows);
    free(rows);
    fclose(fp);
    png_destroy_read_struct(&png, &info, null);

    /* Атлас шрифта хранится как RGBA: цвет белый, альфа из PNG. */
    size_t count = cast(size_t)width * cast(size_t)height;
    for (size_t i = 0; i < count; i++) {
        ubyte a = rgba[i * 4 + 3];
        rgba[i * 4 + 0] = 0xFF;
        rgba[i * 4 + 1] = 0xFF;
        rgba[i * 4 + 2] = 0xFF;
        rgba[i * 4 + 3] = a;
    }

    out_rgba = rgba;
    out_w = width;
    out_h = height;
    return true;
}

private struct BmfCommon {
    align(1):
    ushort lineHeight, base, scaleW, scaleH, pages;
    ubyte bitField, alphaChnl, redChnl, greenChnl, blueChnl;
}
private struct BmfChar {
    align(1):
    uint id; ushort x, y, width, height;
    short xoffset, yoffset, xadvance;
    ubyte page, chnl;
}
static assert(BmfCommon.sizeof == 15);
static assert(BmfChar.sizeof == 20);

LoadedFont load_bmfont(const(char)* fnt_path, ServerFontInfo* fi) {
    LoadedFont res;
    res.rgba = null;
    res.width = 0;
    res.height = 0;

    FILE* f = fopen(fnt_path, "rb");
    if (!f) { perror(fnt_path); exit(1); }
    ubyte[4] magic;
    if (fread(magic.ptr, 1, 4, f) != 4 || magic[0] != 'B' ||
        magic[1] != 'M' || magic[2] != 'F' || magic[3] != 3) {
        fprintf(stderr, "Bad BMFont: %s\n", fnt_path);
        exit(1);
    }

    float scaleW = 512.0f, scaleH = 512.0f;
    char[256] png_name;
    memset(png_name.ptr, 0, png_name.length);

    while (!feof(f)) {
        ubyte bid;
        uint32_t bsz;
        if (fread(&bid, 1, 1, f) != 1) break;
        if (fread(&bsz, 4, 1, f) != 1) break;
        if (bid == 2) {
            BmfCommon c;
            if (fread(&c, c.sizeof, 1, f) == 1) {
                fi.line_height = cast(float)c.lineHeight;
                scaleW = cast(float)c.scaleW;
                scaleH = cast(float)c.scaleH;
            }
        } else if (bid == 3) {
            size_t tr = cast(size_t)bsz < png_name.length - 1
                      ? cast(size_t)bsz : png_name.length - 1;
            if (fread(png_name.ptr, 1, tr, f) == tr) png_name[tr] = 0;
            if (bsz > tr) fseek(f, cast(long)(bsz - tr), SEEK_CUR);
        } else if (bid == 4) {
            uint32_t cnt = bsz / BmfChar.sizeof;
            for (uint32_t i = 0; i < cnt; i++) {
                BmfChar c;
                if (fread(&c, c.sizeof, 1, f) == 1 &&
                    c.id < MAX_CODEPOINT) {
                    GlyphMetric* m = &fi.metrics[c.id];
                    m.u0 = cast(float)c.x / scaleW;
                    m.v0 = cast(float)c.y / scaleH;
                    m.u1 = cast(float)(c.x + c.width) / scaleW;
                    m.v1 = cast(float)(c.y + c.height) / scaleH;
                    m.w = cast(float)c.width;
                    m.h = cast(float)c.height;
                    m.xoff = cast(float)c.xoffset;
                    m.yoff = cast(float)c.yoffset;
                    m.xadvance = cast(float)c.xadvance;
                    m.valid = 1;
                }
            }
        } else {
            fseek(f, cast(long)bsz, SEEK_CUR);
        }
    }
    fclose(f);

    char[512] full;
    const(char)* sl = strrchr(fnt_path, '/');
    if (sl) {
        size_t dl = cast(size_t)(sl - fnt_path + 1);
        snprintf(full.ptr, full.length, "%.*s%s", cast(int)dl, fnt_path,
                 png_name.ptr);
    } else {
        snprintf(full.ptr, full.length, "%s", png_name.ptr);
    }

    ubyte* rgba = null;
    int tw = 0, th = 0;
    if (!load_png_rgba(full.ptr, rgba, tw, th)) {
        fprintf(stderr, "[GuiServer] Не удалось загрузить атлас %s\n",
                full.ptr);
        exit(1);
    }
    fprintf(stderr, "[GuiServer] BMFont '%s' (%dx%d) RGBA\n",
            full.ptr, tw, th);
    res.rgba = rgba;
    res.width = tw;
    res.height = th;
    return res;
}
