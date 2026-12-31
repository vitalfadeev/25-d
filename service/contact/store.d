/* service/contact/store.d — хранилище контактов и атомарное сохранение CSV. */

module service.contact.store;

import cimports;
import sys.paths;

struct ContactEntry {
    char[CONTACT_NAME_MAX] name;   /* Организация/служба */
    char[CONTACT_PHONE_MAX] phone; /* Телефон */
}

struct ContactStore {
    ContactEntry[CONTACT_MAX] entries;
    int count;
    uint64_t ver;
}

private enum int CSV_MAX_HEADER_COLS = 16;
private enum int CSV_HEADER_FIELD_MAX = 256;

private struct CsvCtx {
    char[CONTACT_NAME_MAX] cur_name;
    char[CONTACT_PHONE_MAX] cur_phone;
    char[CSV_HEADER_FIELD_MAX][CSV_MAX_HEADER_COLS] first_fields;
    int col;
    int row_num;
    int org_col;
    int phone_col;
    int overflow;
}

private const(char)* skip_bom(const(char)* s) {
    const(ubyte)* u = cast(const(ubyte)*)s;
    if (u[0] == 0xEF && u[1] == 0xBB && u[2] == 0xBF)
        return s + 3;
    return s;
}

private bool header_eq(const(char)* s, const(char)* name) {
    const(char)* p = skip_bom(s);
    while (*p == ' ' || *p == '\t') p++;
    size_t len = strlen(p);
    while (len > 0 && (p[len - 1] == ' ' || p[len - 1] == '\t')) len--;
    size_t nlen = strlen(name);
    if (len != nlen) return false;
    for (size_t i = 0; i < len; i++) {
        char a = p[i];
        char b = name[i];
        if (a >= 'A' && a <= 'Z') a = cast(char)(a - 'A' + 'a');
        if (b >= 'A' && b <= 'Z') b = cast(char)(b - 'A' + 'a');
        if (a != b) return false;
    }
    return true;
}

private bool is_org_header(const(char)* s) {
    return header_eq(s, "Организация/служба") ||
           header_eq(s, "организация/служба") ||
           header_eq(s, "Организация") ||
           header_eq(s, "организация") ||
           header_eq(s, "Имя") ||
           header_eq(s, "имя") ||
           header_eq(s, "Name") ||
           header_eq(s, "Название");
}

private bool is_phone_header(const(char)* s) {
    return header_eq(s, "Телефон") ||
           header_eq(s, "телефон") ||
           header_eq(s, "Phone");
}

private void copy_field(char* dst, size_t cap, const(char)* src, size_t len) {
    size_t n = len < cap - 1 ? len : cap - 1;
    if (n > 0) memcpy(dst, src, n);
    dst[n] = '\0';
}

private extern(C) void on_field(void* s, size_t len, void* data) {
    CsvCtx* ctx = cast(CsvCtx*)data;
    const(char)* str = cast(const(char)*)s;
    if (ctx.row_num == 0) {
        if (ctx.col < CSV_MAX_HEADER_COLS)
            copy_field(ctx.first_fields[ctx.col].ptr,
                       ctx.first_fields[ctx.col].length, str, len);
    } else if (ctx.col == ctx.org_col) {
        copy_field(ctx.cur_name.ptr, ctx.cur_name.length, str, len);
    } else if (ctx.col == ctx.phone_col) {
        copy_field(ctx.cur_phone.ptr, ctx.cur_phone.length, str, len);
    }
    ctx.col++;
}

private __gshared ContactStore* g_store;

private void append_contact(CsvCtx* ctx, const(char)* name,
                            const(char)* phone) {
    if (g_store.count >= CONTACT_MAX) {
        ctx.overflow = 1;
        return;
    }
    ContactEntry* e = &g_store.entries[g_store.count];
    memset(e, 0, ContactEntry.sizeof);
    snprintf(e.name.ptr, e.name.length, "%s", name);
    snprintf(e.phone.ptr, e.phone.length, "%s", phone);
    g_store.count++;
}

private extern(C) void on_row(int c, void* data) {
    cast(void)c;
    CsvCtx* ctx = cast(CsvCtx*)data;
    if (ctx.col > 0) {
        ctx.row_num++;
        if (ctx.row_num == 1) {
            /* Первая непустая строка: определяем колонки по заголовку,
             * либо считаем её данными (старый CSV без заголовка). */
            int org = -1;
            int phone = -1;
            int cols = ctx.col < CSV_MAX_HEADER_COLS
                     ? ctx.col : CSV_MAX_HEADER_COLS;
            for (int i = 0; i < cols; i++) {
                const(char)* f = cast(const(char)*)ctx.first_fields[i].ptr;
                if (org < 0 && is_org_header(f)) org = i;
                else if (phone < 0 && is_phone_header(f)) phone = i;
            }
            if (org >= 0 || phone >= 0) {
                ctx.org_col = org >= 0 ? org : 0;
                ctx.phone_col = phone >= 0 ? phone : 1;
            } else {
                ctx.org_col = 0;
                ctx.phone_col = 1;
                const(char)* name = cast(const(char)*)ctx.first_fields[0].ptr;
                const(char)* ph = cols > 1
                                ? cast(const(char)*)ctx.first_fields[1].ptr
                                : "";
                if (name[0] != '\0')
                    append_contact(ctx, name, ph);
            }
        } else if (ctx.cur_name[0] != '\0') {
            append_contact(ctx, ctx.cur_name.ptr, ctx.cur_phone.ptr);
        }
    }
    ctx.col = 0;
    ctx.cur_name[0] = '\0';
    ctx.cur_phone[0] = '\0';
}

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
    ctx.org_col = 0;
    ctx.phone_col = 1;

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
    if (fprintf(fp, "Организация/служба,Телефон\n") < 0) ok = 0;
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
