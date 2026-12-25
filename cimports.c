/* cimports.c — C-мост ImportC: системные заголовки и ABI-протоколы.

 * Домены, виджеты и экраны работают через D-модули (sys/, gfx/, ui_core/,
 * client/runtime/) и не должны тянуть системные API напрямую.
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
#include <strings.h>
#include <unistd.h>
#include <sys/epoll.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
/* signal/wait: избегаем тяжёлых заголовков для ImportC на Android NDK. */
#if defined(__ANDROID__) && defined(__IMPORTC__)
#ifndef SIGCHLD
#define SIGCHLD 17
#endif
#ifndef SIGTERM
#define SIGTERM 15
#endif
#ifndef SIG_IGN
#define SIG_IGN ((void (*)(int))1)
#endif
int kill(int pid, int sig);
int waitpid(int pid, int *status, int options);
#else
#include <signal.h>
#include <sys/wait.h>
#endif
#include <GLES2/gl2.h>
#include <SDL3/SDL.h>
#include <SDL3/SDL_opengles2.h>
#include <png.h>
#include <csv.h>

#include "protocol/ipc.h"
#include "protocol/theme.h"
#include "protocol/scene.h"
#include "protocol/gui.h"
#include "protocol/contact.h"
#include "protocol/phone.h"
#include "server/socket_poller.h"

#ifdef __ANDROID__
#include <dlfcn.h>
__attribute__((weak)) const char* SDL_GetAndroidInternalStoragePath(void);
#endif

int* cb_errno_ptr(void) { return &errno; }
long cb_file_size(int fd) {
    struct stat st;
    if (fstat(fd, &st) != 0) return -1;
    return (long)st.st_size;
}

const char* cb_android_storage_path(void) {
#ifdef __ANDROID__
    if (SDL_GetAndroidInternalStoragePath)
        return SDL_GetAndroidInternalStoragePath();
    const char* p = getenv("APP_DATA_DIR");
    if (p && p[0]) return p;
    p = getenv("TMPDIR");
    if (p && p[0]) return p;
    return "/data/local/tmp";
#else
    return NULL;
#endif
}


int cb_native_lib_dir(char* out, size_t cap) {
#ifdef __ANDROID__
    Dl_info info;
    if (dladdr((void*)cb_native_lib_dir, &info) && info.dli_fname) {
        size_t n = strlen(info.dli_fname);
        if (n >= cap) n = cap - 1;
        memcpy(out, info.dli_fname, n);
        out[n] = '\0';
        char* slash = strrchr(out, '/');
        if (slash) { *slash = '\0'; return 0; }
    }
    return -1;
#else
    (void)out; (void)cap; return -1;
#endif
}



/* Вспомогательные обёртки для C-макросов/прозрачных union-ов glibc и SDL3,
 * которые ImportC не экспортирует в D напрямую. */
#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif
#ifndef MFD_ALLOW_SEALING
#define MFD_ALLOW_SEALING 0x0002U
#endif

extern int accept4(int fd, struct sockaddr *addr, socklen_t *addrlen, int flags);

#if defined(__ANDROID__)
#include <sys/syscall.h>
#include <linux/memfd.h>
int cb_memfd_create(const char *name, unsigned int flags) {
#ifdef SYS_memfd_create
    int fd = (int)syscall(SYS_memfd_create, name, flags);
    if (fd >= 0) return fd;
#endif
    char path[256];
    const char *base = getenv("APP_RUN_DIR");
    if (!base || !base[0]) base = getenv("TMPDIR");
    if (!base || !base[0]) base = "/data/local/tmp";
    snprintf(path, sizeof(path), "%s/%s-XXXXXX", base, name ? name : "mfd");
    int tfd = mkstemp(path);
    if (tfd < 0) return -1;
    unlink(path);
    (void)flags;
    return tfd;
}
#else
extern int memfd_create(const char *name, unsigned int flags);
int cb_memfd_create(const char *name, unsigned int flags) {
    return memfd_create(name, flags);
}
#endif


typedef struct stat c_stat_t;

enum {
    CB_AF_UNIX = AF_UNIX,
    CB_EWOULDBLOCK = EWOULDBLOCK
};

int cb_bind(int fd, struct sockaddr *addr, socklen_t len) {
    return bind(fd, addr, len);
}
int cb_connect(int fd, struct sockaddr *addr, socklen_t len) {
    return connect(fd, addr, len);
}
uint64_t cb_now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000u + (uint64_t)ts.tv_nsec / 1000000u;
}
int cb_accept4(int fd, int flags) {
    return accept4(fd, NULL, NULL, flags);
}
Uint64 cb_SDL_WINDOW_FULLSCREEN(void) {
    return SDL_WINDOW_FULLSCREEN;
}
Uint64 cb_SDL_WINDOW_OPENGL(void) {
    return SDL_WINDOW_OPENGL;
}
Uint64 cb_SDL_WINDOW_RESIZABLE(void) {
    return SDL_WINDOW_RESIZABLE;
}
int cb_SDL_GL_CONTEXT_PROFILE_ES(void) {
    return SDL_GL_CONTEXT_PROFILE_ES;
}

int cb_send_fd_buf(int sock_fd, const void *buf, size_t len, int fd) {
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
    return sendmsg(sock_fd, &hdr, MSG_NOSIGNAL);
}

/* Неблокирующее чтение: вызывающий код читает по готовности poll/epoll,
 * а цикл чтения завершается на EAGAIN. */
ssize_t cb_recv_fd_buf(int sock_fd, void *buf, size_t len, int *out_fd) {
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
    ssize_t n = recvmsg(sock_fd, &hdr, MSG_DONTWAIT);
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

/* utf8proc (libutf8proc) — минимальные декларации для ImportC. */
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
