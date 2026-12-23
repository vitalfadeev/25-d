#ifndef CONTACT_CLIENT_H
#define CONTACT_CLIENT_H

#include <stdint.h>
#include "service/contact_protocol.h"

/* Подключение к микросервису контактов. Возвращает fd или -1. */
int contact_client_connect(void);

/* Отправка команд сервису. Возвращают 0 при успехе, -1 при ошибке. */
int contact_client_send_list(int fd);
int contact_client_send_add(int fd, const char* name, const char* phone);
int contact_client_send_update(int fd, uint32_t index,
                               const char* name, const char* phone);
int contact_client_send_delete(int fd, uint32_t index);

#endif /* CONTACT_CLIENT_H */
