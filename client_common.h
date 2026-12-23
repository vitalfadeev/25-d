#ifndef CLIENT_COMMON_H
#define CLIENT_COMMON_H

#include <stdint.h>
#include <stddef.h>
#include <sys/mman.h>     /* mmap/munmap для SHM-сцены и картинок */
#include "service/gui_server_protocol.h"

typedef struct {
    int sock_fd;
    int scene_shm_fd;
    size_t scene_shm_size;
    Scene* scene;
    ServerFontInfo* font;

    int img_shm_fd;
    size_t img_shm_size;
    ClientImageBuffer* img_buf;
    float img_x, img_y, img_w, img_h;
    int img_loaded;
} KioskClient;

int send_fd_cmd(int sock_fd, uint8_t cmd, int fd);

int         client_resize_scene(KioskClient* cli, uint32_t widget_cap, uint32_t str_cap);
uint32_t    scene_store_string (KioskClient* cli, const char* s);
uint32_t    scene_store_strings(KioskClient* cli, const char* const* items,
                                 int count, uint32_t* out_len);
Widget* scene_add_widget(KioskClient* cli, uint32_t widget_size);
void     scene_begin     (Scene* scene);

/* ВСЕ scene_add_* принимают widget_id (int32_t).
 * Для неинтерактивных виджетов передавайте WIDGET_ID_NONE. */
void scene_add_rect(KioskClient* cli, int32_t widget_id,
                    float x, float y, float w, float h,
                    uint32_t bg, uint32_t fg, float border_w,
                    float corner_radius, float shadow_radius,
                    float shadow_ox, float shadow_oy, float shadow_opacity);

void scene_add_text(KioskClient* cli, int32_t widget_id, const char* str,
                    float x, float y, float scale, uint32_t color);

void scene_add_button(KioskClient* cli, int32_t widget_id,
                      float x, float y, float w, float h,
                      uint32_t fg, uint32_t bg, const char* str);

/* Кнопка с заданной яркостью стеклянных бликов (1.0 — стандарт). */
void scene_add_button_glass(KioskClient* cli, int32_t widget_id,
                            float x, float y, float w, float h,
                            uint32_t fg, uint32_t bg, const char* str,
                            float glass_scale);

void scene_add_listview(KioskClient* cli, int32_t widget_id,
                        float x, float y, float w, float h,
                        uint32_t fg, uint32_t bg,
                        uint32_t selected_fg, uint32_t selected_bg,
                        int selected_index,
                        const char* const* items, int item_count);

void scene_add_image(KioskClient* cli, int32_t widget_id,
                     float x, float y, float w, float h);

void scene_add_textline(KioskClient* cli, int32_t widget_id,
                        float x, float y, float w, float h,
                        uint32_t fg, uint32_t bg,
                        uint32_t border_fg, uint32_t border_focus,
                        int focused, const char* text);

float client_measure_text(KioskClient* cli, const char* text, float scale);
int   recv_font_info     (KioskClient* cli, uint32_t* out_id);
int   hit_rect           (float mx, float my, float x, float y, float w, float h);

#endif /* CLIENT_COMMON_H */