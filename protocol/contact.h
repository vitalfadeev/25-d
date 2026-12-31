#ifndef CONTACT_H
#define CONTACT_H

#include <stdint.h>
#include "ipc.h"

#define CONTACT_SOCK_PATH "/tmp/25-d.service.contact.sock"
#define CONTACT_CSV_PATH  "contact.csv"

#define CONTACT_NAME_MAX    192 /* Организация/служба (UTF-8) */
#define CONTACT_PHONE_MAX   32
#define CONTACT_MAX         128
#define CONTACT_TEXT_MAX    128
#define CONTACT_CLIENTS_MAX 32

/* Типы кадров сервиса контактов. */
enum {
    CONTACT_MSG_ADD          = 1,  /* ContactAdd */
    CONTACT_MSG_UPDATE       = 2,  /* ContactUpdate */
    CONTACT_MSG_LIST         = 3,  /* пустой payload: подписка + снимок */
    CONTACT_MSG_DELETE       = 4,  /* ContactDelete */
    CONTACT_MSG_RESULT       = 5,  /* ContactResult */
    CONTACT_MSG_LIST_SNAPSHOT = 6, /* ContactSnapshotHeader + ContactWire[] */
    CONTACT_MSG_CHANGED_SNAPSHOT = 7 /* ContactSnapshotHeader + ContactWire[] */
};

typedef struct {
    char name[CONTACT_NAME_MAX];   /* Организация/служба */
    char phone[CONTACT_PHONE_MAX]; /* Телефон */
} ContactAdd;

typedef struct {
    uint32_t index;
    uint32_t pad;
    char name[CONTACT_NAME_MAX];   /* Организация/служба */
    char phone[CONTACT_PHONE_MAX]; /* Телефон */
} ContactUpdate;

typedef struct {
    uint32_t index;
    uint32_t pad;
} ContactDelete;

typedef struct {
    char name[CONTACT_NAME_MAX];   /* Организация/служба */
    char phone[CONTACT_PHONE_MAX]; /* Телефон */
} ContactWire;

typedef struct {
    uint64_t ver;
    uint32_t count;
    uint32_t pad;
} ContactSnapshotHeader;

typedef struct {
    uint64_t ver;
    uint32_t index;
    uint32_t pad;
    char     text[CONTACT_TEXT_MAX];
} ContactResult;

#endif /* CONTACT_H */
