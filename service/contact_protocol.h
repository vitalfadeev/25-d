#ifndef CONTACT_PROTOCOL_H
#define CONTACT_PROTOCOL_H

#include <stdint.h>

/* Микросервис контактов: сокет и хранилище заданы константами. */
#define CONTACT_SOCK_PATH "/tmp/25-d.service.contact.sock"
#define CONTACT_CSV_PATH  "contact.csv"

#define CONTACT_NAME_MAX   64
#define CONTACT_PHONE_MAX  32
#define CONTACT_MAX        256
#define CONTACT_TEXT_MAX   128
#define CONTACT_CLIENTS_MAX 32

/* Команды запросов к сервису */
enum {
    ADD    = 0x01,
    UPDATE = 0x02,
    LIST   = 0x03,
    DELETE = 0x04
};

/* Ответы сервиса */
enum {
    OK              = 0x01,
    CONTACT_CHANGED = 0x02,
    ERROR           = 0x40
};

typedef struct {
    uint8_t cmd;
    uint8_t pad[3];
    char name[CONTACT_NAME_MAX];
    char phone[CONTACT_PHONE_MAX];
} ContactAddMsg;

typedef struct {
    uint8_t cmd;
    uint8_t pad[3];
    uint32_t index;
    char name[CONTACT_NAME_MAX];
    char phone[CONTACT_PHONE_MAX];
} ContactUpdateMsg;

typedef struct {
    uint8_t cmd;
    uint8_t pad[3];
    uint32_t index;
} ContactDeleteMsg;

typedef struct {
    char name[CONTACT_NAME_MAX];
    char phone[CONTACT_PHONE_MAX];
} ContactWire;

/* Начало снимка списка для ответа OK (LIST) и push-события CONTACT_CHANGED. */
typedef struct {
    uint8_t  code;        /* OK или CONTACT_CHANGED */
    uint8_t  pad[3];
    uint64_t ver;
    uint32_t count;
    uint32_t pad2;
} ContactListHeader;

/* Ответ на ADD/UPDATE/DELETE: OK либо ERROR с текстом причины. */
typedef struct {
    uint8_t  code;        /* OK или ERROR */
    uint8_t  pad[3];
    uint64_t ver;
    uint32_t index;
    uint32_t pad2;
    char     text[CONTACT_TEXT_MAX];
} ContactResultMsg;

#endif /* CONTACT_PROTOCOL_H */
