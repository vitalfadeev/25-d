/* client/runtime/image.d — загрузка PNG в SHM и передача fd серверу. */

module client.runtime.image;

import cimports;
import client.runtime.types;
import client.runtime.session;

private ubyte* image_pixels(ClientImageBuffer* ib) {
    return cast(ubyte*)ib + ClientImageBuffer.sizeof;
}

int client_load_png(Client* cli, const(char)* png_path) {
    FILE* fp = fopen(png_path, "rb");
    if (!fp) { perror(png_path); return -1; }
    png_structp png = png_create_read_struct(PNG_LIBPNG_VER_STRING.ptr,
                                              null, null, null);
    png_infop info = png_create_info_struct(png);
    if (!png || !info || setjmp(png_jmpbuf(png))) {
        fprintf(stderr, "PNG: %s\n", png_path); fclose(fp); return -1;
    }
    png_init_io(png, fp); png_read_info(png, info);
    int width  = png_get_image_width(png, info);
    int height = png_get_image_height(png, info);
    png_byte ct = png_get_color_type(png, info);
    png_byte bd = png_get_bit_depth(png, info);
    if (bd == 16) png_set_strip_16(png);
    if (ct == PNG_COLOR_TYPE_PALETTE) png_set_palette_to_rgb(png);
    if (ct == PNG_COLOR_TYPE_GRAY && bd < 8) png_set_expand_gray_1_2_4_to_8(png);
    if (png_get_valid(png, info, PNG_INFO_tRNS)) png_set_tRNS_to_alpha(png);
    if (ct == PNG_COLOR_TYPE_RGB || ct == PNG_COLOR_TYPE_GRAY ||
        ct == PNG_COLOR_TYPE_PALETTE)
        png_set_filler(png, 0xFF, PNG_FILLER_AFTER);
    if (ct == PNG_COLOR_TYPE_GRAY || ct == PNG_COLOR_TYPE_GRAY_ALPHA)
        png_set_gray_to_rgb(png);
    png_read_update_info(png, info);

    size_t shm_size = ClientImageBuffer.sizeof
                    + cast(size_t)width * cast(size_t)height * 4;
    int img_fd = memfd_create("client_image_buffer", MFD_CLOEXEC);
    if (img_fd < 0 || ftruncate(img_fd, cast(off_t)shm_size) < 0) {
        perror("memfd image"); fclose(fp); return -1;
    }
    ClientImageBuffer* ib = cast(ClientImageBuffer*)mmap(null, shm_size,
                                  PROT_READ|PROT_WRITE, MAP_SHARED, img_fd, 0);
    if (cast(void*)ib == MAP_FAILED) {
        perror("mmap image"); close(img_fd); fclose(fp); return -1;
    }
    ib.img_width  = cast(uint32_t)width;
    ib.img_height = cast(uint32_t)height;

    png_bytep* rows = cast(png_bytep*)malloc((png_bytep).sizeof * height);
    for (int y = 0; y < height; y++)
        rows[y] = cast(png_bytep)(image_pixels(ib) + cast(size_t)y * width * 4);
    png_read_image(png, rows);
    free(rows); fclose(fp);
    png_destroy_read_struct(&png, &info, null);

    if (cli.img_buf) {
        munmap(cast(void*)cli.img_buf, cli.img_shm_size);
        close(cli.img_shm_fd);
    }
    cli.img_shm_fd   = img_fd;
    cli.img_shm_size = shm_size;
    cli.img_buf      = ib;

    if (client_attach_image(cli, img_fd) < 0) {
        perror("send GUI_MSG_ATTACH_IMAGE"); return -1;
    }
    cli.img_loaded = 1;
    return 0;
}
