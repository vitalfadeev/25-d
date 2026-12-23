#ifndef PHONE_PROTOCOL_H
#define PHONE_PROTOCOL_H

#include <stdint.h>

/* Микросервис телефона: сокет задан константой. */
#define PHONE_SOCK_PATH "/tmp/25-d.service.phone.sock"
#define PHONE_NUMBER_MAX 32
#define PHONE_TEXT_MAX   128
#define PHONE_CLIENTS_MAX 32

/* Команды запросов к сервису */
enum {
    CALL   = 0x01,
    ENDCALL = 0x02
};

/* Ответы сервиса (имена не конфликтуют с OK/ERROR сервиса контактов) */
enum {
    PHONE_OK    = 0x01,
    PHONE_ERROR = 0x40
};

typedef struct {
    uint8_t cmd;
    uint8_t pad[3];
    char number[PHONE_NUMBER_MAX];
} PhoneCallMsg;

typedef struct {
    uint8_t cmd;
    uint8_t pad[3];
} PhoneHangupMsg;

typedef struct {
    uint8_t code;
    uint8_t pad[3];
    char text[PHONE_TEXT_MAX];
} PhoneResultMsg;

#endif /* PHONE_PROTOCOL_H */
