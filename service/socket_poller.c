/* service/socket_poller.c — фоновый epoll-поток для сокетов gui_server.
 *
 * Поток не читает и не принимает сокеты: он только ждёт готовность fd
 * в epoll (EPOLLONESHOT) и отправляет в SDL пользовательское событие.
 * Главный поток после обработки сокета возвращает fd в ожидание
 * командой cb_poller_rearm().
 */

#define _GNU_SOURCE
#include "socket_poller.h"

#include <SDL3/SDL.h>
#include <errno.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <time.h>
#include <unistd.h>

#define CB_POLLER_CTL_DATA UINT64_MAX

enum CbPollerOp {
    CB_POLLER_OP_ADD = 1,
    CB_POLLER_OP_REARM,
    CB_POLLER_OP_DEL
};

typedef struct {
    int op;
    int fd;
    int slot;
    uint32_t generation;
} CbPollerCmd;

typedef struct {
    int fd;
    uint32_t generation;
    int used;
} CbPollerSource;

typedef struct {
    uint32_t sdl_event_type;
    int max_sources;
    int epfd;
    int ctlfd;
    int started;

    pthread_t thread;
    pthread_mutex_t lock;
    pthread_cond_t not_full;
    atomic_int shutdown;

    CbPollerCmd *cmds;
    int cmd_capacity;
    int cmd_head;
    int cmd_tail;
    int cmd_count;

    CbPollerSource *sources;
} CbPoller;

static uint64_t pack_slot(int slot, uint32_t generation) {
    return ((uint64_t)generation << 32) | (uint32_t)slot;
}

static void wake_poller(CbPoller *p) {
    uint64_t one = 1;
    ssize_t n;
    do {
        n = write(p->ctlfd, &one, sizeof(one));
    } while (n < 0 && errno == EINTR);
    /* EAGAIN означает, что счётчик уже ненулевой и пробуждение уже есть. */
}

static int poller_submit(CbPoller *p, int op, int fd, int slot,
                         uint32_t generation) {
    pthread_mutex_lock(&p->lock);
    while (p->cmd_count == p->cmd_capacity &&
           !atomic_load_explicit(&p->shutdown, memory_order_acquire)) {
        pthread_cond_wait(&p->not_full, &p->lock);
    }
    if (atomic_load_explicit(&p->shutdown, memory_order_acquire)) {
        pthread_mutex_unlock(&p->lock);
        return -1;
    }
    CbPollerCmd *c = &p->cmds[p->cmd_tail];
    c->op = op;
    c->fd = fd;
    c->slot = slot;
    c->generation = generation;
    p->cmd_tail = (p->cmd_tail + 1) % p->cmd_capacity;
    p->cmd_count++;
    pthread_mutex_unlock(&p->lock);

    wake_poller(p);
    return 0;
}

static void apply_command(CbPoller *p, const CbPollerCmd *c) {
    if (c->slot < 0 || c->slot >= p->max_sources) {
        fprintf(stderr, "[SocketPoller] invalid slot %d\n", c->slot);
        return;
    }

    CbPollerSource *s = &p->sources[c->slot];

    if (c->op == CB_POLLER_OP_ADD) {
        if (s->used) {
            epoll_ctl(p->epfd, EPOLL_CTL_DEL, s->fd, NULL);
            s->used = 0;
        }

        struct epoll_event eev;
        memset(&eev, 0, sizeof(eev));
        eev.events = EPOLLIN | EPOLLRDHUP | EPOLLONESHOT;
        eev.data.u64 = pack_slot(c->slot, c->generation);

        if (epoll_ctl(p->epfd, EPOLL_CTL_ADD, c->fd, &eev) < 0) {
            fprintf(stderr, "[SocketPoller] ADD fd=%d slot=%d: %s\n",
                    c->fd, c->slot, strerror(errno));
            return;
        }

        s->fd = c->fd;
        s->generation = c->generation;
        s->used = 1;
        return;
    }

    if (!s->used || s->fd != c->fd || s->generation != c->generation)
        return;

    if (c->op == CB_POLLER_OP_REARM) {
        struct epoll_event eev;
        memset(&eev, 0, sizeof(eev));
        eev.events = EPOLLIN | EPOLLRDHUP | EPOLLONESHOT;
        eev.data.u64 = pack_slot(c->slot, c->generation);
        if (epoll_ctl(p->epfd, EPOLL_CTL_MOD, c->fd, &eev) < 0 &&
            errno != ENOENT && errno != EBADF) {
            fprintf(stderr, "[SocketPoller] MOD fd=%d slot=%d: %s\n",
                    c->fd, c->slot, strerror(errno));
        }
    } else if (c->op == CB_POLLER_OP_DEL) {
        if (epoll_ctl(p->epfd, EPOLL_CTL_DEL, c->fd, NULL) < 0 &&
            errno != ENOENT && errno != EBADF) {
            fprintf(stderr, "[SocketPoller] DEL fd=%d slot=%d: %s\n",
                    c->fd, c->slot, strerror(errno));
        }
        s->used = 0;
        s->fd = -1;
        s->generation = 0;
    }
}

static void drain_commands(CbPoller *p) {
    for (;;) {
        CbPollerCmd c;
        pthread_mutex_lock(&p->lock);
        if (p->cmd_count == 0) {
            pthread_mutex_unlock(&p->lock);
            break;
        }
        c = p->cmds[p->cmd_head];
        p->cmd_head = (p->cmd_head + 1) % p->cmd_capacity;
        p->cmd_count--;
        pthread_cond_signal(&p->not_full);
        pthread_mutex_unlock(&p->lock);

        apply_command(p, &c);
    }
}

static int push_ready_event(CbPoller *p, int slot, uint32_t generation) {
    for (;;) {
        SDL_Event ev;
        SDL_zero(ev);
        ev.type = p->sdl_event_type;
        ev.user.code = 0;
        ev.user.data1 = (void *)(uintptr_t)(uint32_t)slot;
        ev.user.data2 = (void *)(uintptr_t)generation;

        if (SDL_PushEvent(&ev))
            return 0;
        if (atomic_load_explicit(&p->shutdown, memory_order_acquire))
            return -1;

        struct timespec ts;
        ts.tv_sec = 0;
        ts.tv_nsec = 1000000L;
        nanosleep(&ts, NULL);
    }
}

static void *poller_thread(void *arg) {
    CbPoller *p = (CbPoller *)arg;
    const int max_events = p->max_sources + 1;
    struct epoll_event *events =
        (struct epoll_event *)malloc((size_t)max_events * sizeof(*events));
    if (!events) {
        fprintf(stderr, "[SocketPoller] out of memory\n");
        return NULL;
    }

    while (!atomic_load_explicit(&p->shutdown, memory_order_acquire)) {
        int n = epoll_wait(p->epfd, events, max_events, -1);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            fprintf(stderr, "[SocketPoller] epoll_wait: %s\n", strerror(errno));
            break;
        }

        for (int k = 0; k < n; k++) {
            uint64_t data = events[k].data.u64;
            if (data == CB_POLLER_CTL_DATA) {
                uint64_t value;
                while (read(p->ctlfd, &value, sizeof(value)) > 0) {
                }
                drain_commands(p);
                continue;
            }

            int slot = (int)(uint32_t)data;
            uint32_t generation = (uint32_t)(data >> 32);
            if (slot < 0 || slot >= p->max_sources)
                continue;

            CbPollerSource *s = &p->sources[slot];
            if (!s->used || s->generation != generation)
                continue;

            if (push_ready_event(p, slot, generation) < 0)
                break;
        }
    }

    free(events);
    return NULL;
}

void *cb_poller_create(uint32_t sdl_event_type, int max_sources) {
    if (max_sources <= 0)
        return NULL;

    CbPoller *p = (CbPoller *)calloc(1, sizeof(*p));
    if (!p)
        return NULL;

    p->sdl_event_type = sdl_event_type;
    p->max_sources = max_sources;
    p->epfd = -1;
    p->ctlfd = -1;
    atomic_init(&p->shutdown, 0);

    p->epfd = epoll_create1(EPOLL_CLOEXEC);
    if (p->epfd < 0) {
        perror("epoll_create1");
        goto fail;
    }

    p->ctlfd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (p->ctlfd < 0) {
        perror("eventfd");
        goto fail;
    }

    struct epoll_event ctl_ev;
    memset(&ctl_ev, 0, sizeof(ctl_ev));
    ctl_ev.events = EPOLLIN;
    ctl_ev.data.u64 = CB_POLLER_CTL_DATA;
    if (epoll_ctl(p->epfd, EPOLL_CTL_ADD, p->ctlfd, &ctl_ev) < 0) {
        perror("epoll_ctl ctl");
        goto fail;
    }

    p->cmd_capacity = max_sources * 4 + 64;
    while (p->cmd_capacity < 128)
        p->cmd_capacity += 128;

    p->cmds = (CbPollerCmd *)calloc((size_t)p->cmd_capacity, sizeof(*p->cmds));
    p->sources = (CbPollerSource *)calloc((size_t)max_sources,
                                          sizeof(*p->sources));
    if (!p->cmds || !p->sources) {
        fprintf(stderr, "[SocketPoller] out of memory\n");
        goto fail;
    }

    for (int i = 0; i < max_sources; i++) {
        p->sources[i].fd = -1;
    }

    if (pthread_mutex_init(&p->lock, NULL) != 0) {
        fprintf(stderr, "[SocketPoller] pthread_mutex_init failed\n");
        goto fail;
    }
    if (pthread_cond_init(&p->not_full, NULL) != 0) {
        fprintf(stderr, "[SocketPoller] pthread_cond_init failed\n");
        pthread_mutex_destroy(&p->lock);
        goto fail;
    }

    return p;

fail:
    if (p->ctlfd >= 0)
        close(p->ctlfd);
    if (p->epfd >= 0)
        close(p->epfd);
    free(p->cmds);
    free(p->sources);
    free(p);
    return NULL;
}

int cb_poller_start(void *poller) {
    CbPoller *p = (CbPoller *)poller;
    if (!p || p->started)
        return -1;

    int rc = pthread_create(&p->thread, NULL, poller_thread, p);
    if (rc != 0) {
        fprintf(stderr, "[SocketPoller] pthread_create: %s\n", strerror(rc));
        return -1;
    }
    p->started = 1;
    return 0;
}

int cb_poller_add(void *poller, int fd, int slot, uint32_t generation) {
    return poller_submit((CbPoller *)poller, CB_POLLER_OP_ADD, fd, slot,
                         generation);
}

int cb_poller_rearm(void *poller, int fd, int slot, uint32_t generation) {
    return poller_submit((CbPoller *)poller, CB_POLLER_OP_REARM, fd, slot,
                         generation);
}

int cb_poller_del(void *poller, int fd, int slot, uint32_t generation) {
    return poller_submit((CbPoller *)poller, CB_POLLER_OP_DEL, fd, slot,
                         generation);
}

void cb_poller_destroy(void *poller) {
    CbPoller *p = (CbPoller *)poller;
    if (!p)
        return;

    if (p->started) {
        atomic_store_explicit(&p->shutdown, 1, memory_order_release);
        wake_poller(p);
        pthread_join(p->thread, NULL);
        p->started = 0;
    }

    if (p->ctlfd >= 0)
        close(p->ctlfd);
    if (p->epfd >= 0)
        close(p->epfd);
    pthread_cond_destroy(&p->not_full);
    pthread_mutex_destroy(&p->lock);
    free(p->cmds);
    free(p->sources);
    free(p);
}
