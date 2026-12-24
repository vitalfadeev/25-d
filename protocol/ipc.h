#ifndef IPC_H
#define IPC_H

#include <stdint.h>

/* Единый кадр для всех Unix-сокетов проекта:
 *   IpcHeader { type, length } + length байт payload.
 * Поток байтов разбирается буфером в sys/ipc.d, без ручного memmove
 * и проверок размера в каждом обработчике. */
#define PROTOCOL_VERSION 2u
#define IPC_MAX_PAYLOAD  32768u

typedef struct {
    uint32_t type;
    uint32_t length;
} IpcHeader;

#endif /* IPC_H */
