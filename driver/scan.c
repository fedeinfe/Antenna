// SPDX-License-Identifier: GPL-2.0-only
#include "scan.h"
#define LIMIT 128
typedef struct {
    int used, last;
    u8 data[4096];
} Section;
typedef struct {
    int id, pid, video, audio, encrypted, type;
    char name[514];
    Section section;
} Service;
static struct {
    Section pat, nit, sdt;
    int count, ts;
    bool numbered;
    Service services[LIMIT];
    int lcn[65536], mux[65536];
} db;
static unsigned word(const u8 *p) { return 256 * p[0] + p[1]; }
static int length(const u8 *p) { return word(p) & 4095; }
void scan_init(void) { memset(&db, 0, sizeof db); }
static Service *service(int id) {
    for (int i = 0; i < db.count; i++)
        if (db.services[i].id == id)
            return db.services + i;
    if (db.count >= LIMIT)
        return NULL;
    Service *s = db.services + db.count++;
    s->id = id;
    return s;
}
static void name(char *out, const u8 *p, int n) {
    int utf = n && *p == 0x15;
    if (n && *p < 32) {
        int skip = *p == 16 ? 3 : 1;
        if (skip >= n)
            return;
        p += skip;
        n -= skip;
    }
    while (n--) {
        unsigned c = *p++;
        if (c < 32 || c == 127)
            continue;
        if (!utf && c >= 128) {
            if (c < 160)
                continue;
            *out++ = 192 + (c >> 6);
            c = 128 + (c & 63);
        }
        *out++ = c;
    }
    *out = 0;
}
static void table(const u8 *p, int n, int pid) {
    if (n < 12 || !(p[5] & 1))
        return;
    u32 crc = ~0u;
    for (int i = 0; i < n; i++) {
        crc ^= (u32)p[i] << 24;
        for (int b = 0; b < 8; b++)
            crc = (crc << 1) ^ ((crc >> 31) * 0x04c11db7u);
    }
    if (crc)
        return;
    int end = n - 4, id = word(p + 3);
    if (pid == 0 && p[0] == 0) {
        db.ts = id;
        for (int k = 8; k + 4 <= end; k += 4)
            if (word(p + k)) {
                Service *s = service(word(p + k));
                if (s)
                    s->pid = word(p + k + 2) & 8191;
            }
    } else if (pid == 17 && p[0] == 0x42 && (!db.ts || db.ts == id)) {
        for (int k = 11; k + 5 <= end;) {
            Service *s = service(word(p + k));
            int next = k + 5 + length(p + k + 3);
            if (next > end || !s)
                return;
            s->encrypted |= p[k + 3] & 16;
            for (int q = k + 5; q + 2 <= next; q += 2 + p[q + 1]) {
                int size = p[q + 1];
                if (q + 2 + size > next)
                    return;
                if (p[q] == 0x48 && size >= 3) {
                    s->type = p[q + 2];
                    int j = q + 4 + p[q + 3];
                    if (j < q + 2 + size && j + 1 + p[j] <= q + 2 + size)
                        name(s->name, p + j + 1, p[j]);
                }
            }
            k = next;
        }
    } else if (pid == 16 && p[0] == 0x40 && end >= 12) {
        for (int k = 12 + length(p + 8); k + 6 <= end;) {
            int next = k + 6 + length(p + k + 4);
            if (next > end)
                return;
            int ts = word(p + k);
            if (!db.ts || db.ts == ts)
                for (int q = k + 6; q + 2 <= next; q += 2 + p[q + 1]) {
                    int limit = q + 2 + p[q + 1];
                    if (limit > next)
                        return;
                    if (p[q] == 0x83)
                        for (int j = q + 2; j + 4 <= limit; j += 4) {
                            int sid = word(p + j);
                            db.lcn[sid] = word(p + j + 2) & 1023;
                            db.mux[sid] = ts;
                            db.numbered = true;
                        }
                }
            k = next;
        }
    } else if (p[0] == 2 && pid > 17 && end >= 12) {
        Service *s = service(id);
        if (!s || s->pid != pid)
            return;
        for (int k = 12 + length(p + 10); k + 5 <= end;) {
            int next = k + 5 + length(p + k + 3);
            if (next > end)
                return;
            switch (p[k]) {
            case 1:
            case 2:
            case 0x10:
            case 0x1b:
            case 0x24:
                s->video = 1;
                break;
            case 3:
            case 4:
            case 0xf:
            case 0x11:
            case 0x81:
                s->audio = 1;
                break;
            }
            for (int q = k + 5; q + 2 <= next; q += 2 + p[q + 1])
                if (p[q] == 0x6a || p[q] == 0x7a)
                    s->audio = 1;
            k = next;
        }
    }
}
static void append(Section *s, const u8 *p, int n, int pid) {
    while (n > 0) {
        if (!s->used && *p == 255)
            return;
        if (s->used < 3) {
            s->data[s->used++] = *p++;
            n--;
            continue;
        }
        int size = 3 + length(s->data + 1);
        if (size > sizeof s->data || size < 8) {
            s->used = 0;
            return;
        }
        int copy = size - s->used;
        if (copy > n)
            copy = n;
        memcpy(s->data + s->used, p, copy);
        s->used += copy;
        p += copy;
        n -= copy;
        if (s->used == size) {
            table(s->data, size, pid);
            s->used = 0;
        }
    }
}
void scan_packet(const u8 *p) {
    if (p[0] != 71 || (p[1] & 128) || !(p[3] & 16))
        return;
    int pid = word(p + 1) & 8191;
    Section *s = pid == 0 ? &db.pat : pid == 16 ? &db.nit : pid == 17 ? &db.sdt : NULL;
    if (!s)
        for (int i = 0; i < db.count; i++)
            if (db.services[i].pid == pid) {
                s = &db.services[i].section;
                break;
            }
    if (!s)
        return;
    int i = (p[3] & 32) ? 5 + p[4] : 4;
    if (i >= 188)
        return;
    int cc = p[3] & 15;
    if (cc != ((s->last + 1) & 15))
        s->used = 0;
    s->last = cc;
    if (p[1] & 64) {
        int pointer = p[i++];
        if (i + pointer > 188)
            return;
        if (s->used)
            append(s, p + i, pointer, pid);
        i += pointer;
        s->used = 0;
    } else if (!s->used)
        return;
    append(s, p + i, 188 - i, pid);
}
void scan_print(int khz) {
    for (int i = 0; i < db.count; i++) {
        Service *s = db.services + i;
        if (!s->pid || (!s->audio && !s->video) || s->encrypted || !s->name[0])
            continue;
        int lcn = db.mux[s->id] == db.ts ? db.lcn[s->id] : 0;
        fprintf(stderr, "CH\t%d\t%d\t%d\t%d\t%s\n", khz, s->id, lcn, s->video, s->name);
    }
}
bool scan_ready(void) {
    if (!db.numbered || !db.count)
        return false;
    for (int i = 0; i < db.count; i++)
        if (db.services[i].pid && !db.services[i].name[0])
            return false;
    return true;
}
