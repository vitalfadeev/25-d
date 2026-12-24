/* cimports.c — единая точка импорта C-заголовков через ImportC.
 *
 * Этот файл компилируется LDC как C-модуль (ImportC), а D-модули проекта
 * импортируют его через `import cimports;`. Так используются объявления
 * системных библиотек (SDL3, OpenGL ES 3.0, libpng, libcsv, POSIX) и
 * заголовки самого проекта без ручного переписывания extern(C)-объявлений.
 */

#undef __SIZEOF_INT128__
/* Не включаем _GNU_SOURCE: он превращает параметры bind/connect/accept4
 * в прозрачные union-ы glibc, которые ImportC не поддерживает. */
#define SDL_HAS_BUILTIN(x) 0
#define __builtin_clz(x) 0
#define __builtin_ctz(x) 0
#define __builtin_popcount(x) 0

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stddef.h>
#include <fcntl.h>
#include <errno.h>
#include <time.h>
#include <poll.h>
#include <signal.h>
#include <strings.h>
#include <unistd.h>
#include <sys/epoll.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <GLES2/gl2.h>
#include <SDL3/SDL.h>
#include <SDL3/SDL_opengles2.h>
#include <png.h>
#include <csv.h>

#include "service/gui_server_protocol.h"
#include "service/socket_poller.h"
#include "service/contact_protocol.h"
#include "contact_client.h"
#include "service/phone_protocol.h"
#include "phone_client.h"
#include "client_common.h"
#include "ui_low.h"
#include "ui_widgets.h"
#include "ui_scene.h"

/* Вспомогательные обёртки для C-макросов/прозрачных union-ов glibc и SDL3,
 * которые ImportC не экспортирует в D напрямую. */
#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif
#ifndef MFD_ALLOW_SEALING
#define MFD_ALLOW_SEALING 0x0002U
#endif

extern int memfd_create(const char *name, unsigned int flags);
extern int accept4(int fd, struct sockaddr *addr, socklen_t *addrlen, int flags);

typedef struct stat c_stat_t;

enum {
    CB_AF_UNIX = AF_UNIX,
    CB_EWOULDBLOCK = EWOULDBLOCK
};

static inline int cb_bind(int fd, struct sockaddr *addr, socklen_t len) {
    return bind(fd, addr, len);
}
static inline int cb_connect(int fd, struct sockaddr *addr, socklen_t len) {
    return connect(fd, addr, len);
}
static inline uint64_t cb_now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000u + (uint64_t)ts.tv_nsec / 1000000u;
}
static inline int cb_accept4(int fd, int flags) {
    return accept4(fd, NULL, NULL, flags);
}
static inline Uint64 cb_SDL_WINDOW_FULLSCREEN(void) {
    return SDL_WINDOW_FULLSCREEN;
}
static inline Uint64 cb_SDL_WINDOW_OPENGL(void) {
    return SDL_WINDOW_OPENGL;
}
static inline Uint64 cb_SDL_WINDOW_RESIZABLE(void) {
    return SDL_WINDOW_RESIZABLE;
}

static inline int cb_SDL_GL_CONTEXT_PROFILE_ES(void) {
    return SDL_GL_CONTEXT_PROFILE_ES;
}

static inline int cb_send_fd_buf(int sock_fd, const void *buf, size_t len, int fd) {
    struct iovec iov;
    iov.iov_base = (void *)buf;
    iov.iov_len = len;
    char cb[CMSG_SPACE(sizeof(int))];
    memset(cb, 0, sizeof(cb));
    struct msghdr hdr;
    memset(&hdr, 0, sizeof(hdr));
    hdr.msg_iov = &iov;
    hdr.msg_iovlen = 1;
    hdr.msg_control = cb;
    hdr.msg_controllen = sizeof(cb);
    struct cmsghdr *c = CMSG_FIRSTHDR(&hdr);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(c), &fd, sizeof(int));
    return sendmsg(sock_fd, &hdr, 0);
}

static inline ssize_t cb_recv_fd_buf(int sock_fd, void *buf, size_t len, int *out_fd) {
    struct iovec iov;
    iov.iov_base = buf;
    iov.iov_len = len;
    char cb[CMSG_SPACE(sizeof(int))];
    memset(cb, 0, sizeof(cb));
    struct msghdr hdr;
    memset(&hdr, 0, sizeof(hdr));
    hdr.msg_iov = &iov;
    hdr.msg_iovlen = 1;
    hdr.msg_control = cb;
    hdr.msg_controllen = sizeof(cb);
    ssize_t n = recvmsg(sock_fd, &hdr, 0);
    if (out_fd) *out_fd = -1;
    if (n <= 0) return n;
    struct cmsghdr *c = CMSG_FIRSTHDR(&hdr);
    if (c && c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
        int fd = -1;
        memcpy(&fd, CMSG_DATA(c), sizeof(int));
        if (out_fd) *out_fd = fd;
        else if (fd >= 0) close(fd);
    }
    return n;
}

/* utf8proc (libutf8proc, Debian 13) — минимальные декларации для ImportC.
 * Заголовок libutf8proc-dev может отсутствовать; символы есть в libutf8proc.so.3. */
#include <sys/types.h>
typedef signed char        utf8proc_int8_t;
typedef unsigned char      utf8proc_uint8_t;
typedef short              utf8proc_int16_t;
typedef unsigned short     utf8proc_uint16_t;
typedef int                utf8proc_int32_t;
typedef unsigned int       utf8proc_uint32_t;
typedef ssize_t            utf8proc_ssize_t;
typedef size_t             utf8proc_size_t;
typedef utf8proc_int16_t   utf8proc_propval_t;

utf8proc_ssize_t utf8proc_iterate(const utf8proc_uint8_t *str, utf8proc_ssize_t strlen, utf8proc_int32_t *codepoint);
utf8proc_ssize_t utf8proc_encode_char(utf8proc_int32_t uc, utf8proc_uint8_t *dst);
