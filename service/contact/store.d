/* service/contact/store.d — хранилище контактов и атомарное сохранение CSV. */

module service.contact.store;

import cimports;
import sys.paths;

struct ContactEntry {
    char[CONTACT_NAME_MAX] name;
    char[CONTACT_PHONE_MAX] phone;
}

struct ContactStore {
    ContactEntry[CONTACT_MAX] entries;
    int count;
    uint64_t ver;
}

private struct CsvCtx {
    char[CONTACT_NAME_MAX] cur_name;
    char[CONTACT_PHONE_MAX] cur_phone;
    int col;
    int row_num;
    int overflow;
}

private extern(C) void on_field(void* s, size_t len, void* data) {
    CsvCtx* ctx = cast(CsvCtx*)data;
    const(char)* str = cast(const(char)*)s;
    if (ctx.col == 0) {
        size_t n = len < ctx.cur_name.length - 1
                 ? len : ctx.cur_name.length - 1;
        if (n > 0) memcpy(ctx.cur_name.ptr, str, n);
        ctx.cur_name[n] = '\0';
    } else if (ctx.col == 1) {
        size_t n = len < ctx.cur_phone.length - 1
                 ? len : ctx.cur_phone.length - 1;
        if (n > 0) memcpy(ctx.cur_phone.ptr, str, n);
        ctx.cur_phone[n] = '\0';
    }
    ctx.col++;
}

private extern(C) void on_row(int c, void* data) {
    CsvCtx* ctx = cast(CsvCtx*)data;
    ctx.row_num++;
    if (ctx.col > 0 && ctx.cur_name[0] != '\0') {
        int is_header = (ctx.row_num == 1) &&
            (strcmp(ctx.cur_name.ptr, "Имя") == 0 ||
             strcmp(ctx.cur_name.ptr, "имя") == 0 ||
             strcasecmp(ctx.cur_name.ptr, "name") == 0 ||
             strcmp(ctx.cur_phone.ptr, "Телефон") == 0 ||
             strcmp(ctx.cur_phone.ptr, "телефон") == 0);
        if (!is_header) {
            if (g_store.count < CONTACT_MAX) {
                ContactEntry* e = &g_store.entries[g_store.count];
                memset(e, 0, ContactEntry.sizeof);
                snprintf(e.name.ptr, e.name.length, "%s", ctx.cur_name.ptr);
                snprintf(e.phone.ptr, e.phone.length, "%s", ctx.cur_phone.ptr);
                g_store.count++;
            } else {
                ctx.overflow = 1;
            }
        }
    }
    ctx.col = 0;
    ctx.cur_name[0] = '\0';
    ctx.cur_phone[0] = '\0';
}

private __gshared ContactStore* g_store;

int contacts_load(ContactStore* store) {
    g_store = store;
    store.count = 0;
    store.ver = 1;

    FILE* fp = fopen(path_contact_csv(), "rb");
    if (!fp) {
        if (errno == ENOENT) {
            fprintf(stderr, "[ContactService] %s не найден — пустой список\n",
                    path_contact_csv());
            return 0;
        }
        perror(path_contact_csv());
        return -1;
    }

    csv_parser p;
    if (csv_init(&p, CSV_APPEND_NULL) != 0) {
        fprintf(stderr, "[ContactService] csv_init failed\n");
        fclose(fp);
        return -1;
    }

    char[256] probe;
    if (fgets(probe.ptr, probe.length, fp)) {
        if (strchr(probe.ptr, ';') && !strchr(probe.ptr, ','))
            csv_set_delim(&p, ';');
        rewind(fp);
    }

    CsvCtx ctx;
    memset(&ctx, 0, CsvCtx.sizeof);

    char[1024] buf;
    size_t bytes_read;
    while ((bytes_read = fread(buf.ptr, 1, buf.length, fp)) > 0) {
        if (csv_parse(&p, buf.ptr, bytes_read, &on_field, &on_row, &ctx)
            != bytes_read) {
            fprintf(stderr, "[ContactService] CSV parse error: %s\n",
                    csv_strerror(csv_error(&p)));
            csv_free(&p);
            fclose(fp);
            return -1;
        }
    }
    csv_fini(&p, &on_field, &on_row, &ctx);
    csv_free(&p);
    fclose(fp);

    if (ctx.overflow)
        fprintf(stderr, "[ContactService] В CSV больше %d контактов\n",
                CONTACT_MAX);
    fprintf(stderr, "[ContactService] Загружено контактов: %d из %s\n",
            store.count, path_contact_csv());
    return 0;
}

int contacts_save(const ContactStore* store) {
    char[512] tmp_path;
    snprintf(tmp_path.ptr, tmp_path.length, "%s.tmp.%d",
             path_contact_csv(), cast(int)getpid());

    FILE* fp = fopen(tmp_path.ptr, "wb");
    if (!fp) {
        perror(tmp_path.ptr);
        return -1;
    }
    int ok = 1;
    if (fprintf(fp, "Имя,Телефон\n") < 0) ok = 0;
    for (int i = 0; ok && i < store.count; i++) {
        if (csv_fwrite(fp, cast(const(void)*)store.entries[i].name.ptr,
                       strlen(store.entries[i].name.ptr)) != 0 ||
            fputc(',', fp) == EOF ||
            csv_fwrite(fp, cast(const(void)*)store.entries[i].phone.ptr,
                       strlen(store.entries[i].phone.ptr)) != 0 ||
            fputc('\n', fp) == EOF) {
            ok = 0;
        }
    }
    if (ok && fflush(fp) != 0) ok = 0;
    if (ok) {
        int fd = fileno(fp);
        if (fd >= 0 && fsync(fd) != 0) ok = 0;
    }
    if (fclose(fp) != 0) ok = 0;
    if (!ok) {
        unlink(tmp_path.ptr);
        fprintf(stderr, "[ContactService] Ошибка записи %s\n",
                path_contact_csv());
        return -1;
    }
    if (rename(tmp_path.ptr, path_contact_csv()) != 0) {
        perror("rename contact.csv");
        unlink(tmp_path.ptr);
        return -1;
    }
    return 0;
}
