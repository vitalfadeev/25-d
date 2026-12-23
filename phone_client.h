#ifndef PHONE_CLIENT_H
#define PHONE_CLIENT_H

#include <stdint.h>
#include <stddef.h>
#include "service/phone_protocol.h"

/* Одноразовые запросы к микросервису телефона.
 * Возвращают 0 при PHONE_OK, -1 при ошибке (текст причины в err). */
int phone_client_call(const char* number, char* err, size_t err_cap);
int phone_client_endcall(char* err, size_t err_cap);

#endif /* PHONE_CLIENT_H */
