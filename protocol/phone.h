#ifndef PHONE_H
#define PHONE_H

#include <stdint.h>
#include "ipc.h"

#define PHONE_SOCK_PATH "/tmp/25-d.service.phone.sock"
#define PHONE_NUMBER_MAX 32
#define PHONE_TEXT_MAX   128
#define PHONE_CLIENTS_MAX 32

/* Типы кадров сервиса телефона. */
enum {
    PHONE_MSG_CALL    = 1,  /* PhoneCall */
    PHONE_MSG_ENDCALL = 2,  /* пустой payload */
    PHONE_MSG_RESULT  = 3   /* PhoneResult */
};

#define PHONE_RESULT_OK    1
#define PHONE_RESULT_ERROR 2

typedef struct {
    char number[PHONE_NUMBER_MAX];
} PhoneCall;

typedef struct {
    uint32_t status;
    char     text[PHONE_TEXT_MAX];
} PhoneResult;

#endif /* PHONE_H */
