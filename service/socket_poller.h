#ifndef SERVICE_SOCKET_POLLER_H
#define SERVICE_SOCKET_POLLER_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Фоновый epoll-поток для сокетов GUI-сервера.
 * Поток только сообщает о готовности fd через SDL_PushEvent(),
 * а accept/recv/close и всё состояние остаются в главном потоке. */

void *cb_poller_create(uint32_t sdl_event_type, int max_sources);
int cb_poller_start(void *poller);
int cb_poller_add(void *poller, int fd, int slot, uint32_t generation);
int cb_poller_rearm(void *poller, int fd, int slot, uint32_t generation);
int cb_poller_del(void *poller, int fd, int slot, uint32_t generation);
void cb_poller_destroy(void *poller);

#ifdef __cplusplus
}
#endif

#endif /* SERVICE_SOCKET_POLLER_H */
