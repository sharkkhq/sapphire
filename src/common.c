#include "common.h"

#include <ctype.h>
#include <limits.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

/* ---- Memory helpers ---- */

void *xmalloc(size_t n) {
    void *p = malloc(n ? n : 1);
    if (!p) {
        fprintf(stderr, "fatal: out of memory\n");
        exit(2);
    }
    return p;
}

void *xcalloc(size_t n, size_t sz) {
    void *p = calloc(n ? n : 1, sz ? sz : 1);
    if (!p) {
        fprintf(stderr, "fatal: out of memory\n");
        exit(2);
    }
    return p;
}

void *xrealloc(void *p, size_t n) {
    void *q = realloc(p, n ? n : 1);
    if (!q) {
        fprintf(stderr, "fatal: out of memory\n");
        exit(2);
    }
    return q;
}

char *xstrdup(const char *s) {
    size_t n = strlen(s);
    char *r = xmalloc(n + 1);
    memcpy(r, s, n + 1);
    return r;
}

char *xstrndup(const char *s, size_t n) {
    char *r = xmalloc(n + 1);
    memcpy(r, s, n);
    r[n] = '\0';
    return r;
}

/* ---- Exact 128-bit arithmetic ---- */

I128 i128_add(I128 a, I128 b) {
    I128 r;
    r.lo = a.lo + b.lo;
    uint64_t carry = (r.lo < a.lo) ? 1u : 0u;
    r.hi = (int64_t)((uint64_t)a.hi + (uint64_t)b.hi + carry);
    return r;
}

I128 i128_sub(I128 a, I128 b) {
    I128 r;
    uint64_t borrow = (a.lo < b.lo) ? 1u : 0u;
    r.lo = a.lo - b.lo;
    r.hi = (int64_t)((uint64_t)a.hi - (uint64_t)b.hi - borrow);
    return r;
}

I128 i128_neg(I128 a) {
    return i128_sub(i128_from_i64(0), a);
}

I128 i128_not(I128 a) {
    I128 r;
    r.lo = ~a.lo;
    r.hi = (int64_t)(~(uint64_t)a.hi);
    return r;
}

I128 i128_and(I128 a, I128 b) {
    I128 r;
    r.lo = a.lo & b.lo;
    r.hi = (int64_t)((uint64_t)a.hi & (uint64_t)b.hi);
    return r;
}

I128 i128_or(I128 a, I128 b) {
    I128 r;
    r.lo = a.lo | b.lo;
    r.hi = (int64_t)((uint64_t)a.hi | (uint64_t)b.hi);
    return r;
}

I128 i128_xor(I128 a, I128 b) {
    I128 r;
    r.lo = a.lo ^ b.lo;
    r.hi = (int64_t)((uint64_t)a.hi ^ (uint64_t)b.hi);
    return r;
}

static void mul_u64_u64(uint64_t a, uint64_t b, uint64_t *hi, uint64_t *lo) {
    uint64_t a0 = a & 0xffffffffu;
    uint64_t a1 = a >> 32;
    uint64_t b0 = b & 0xffffffffu;
    uint64_t b1 = b >> 32;

    uint64_t p00 = a0 * b0;
    uint64_t p01 = a0 * b1;
    uint64_t p10 = a1 * b0;
    uint64_t p11 = a1 * b1;

    uint64_t mid = (p00 >> 32) + (p01 & 0xffffffffu) + (p10 & 0xffffffffu);
    *lo = (p00 & 0xffffffffu) | (mid << 32);
    *hi = p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);
}

I128 i128_mul(I128 a, I128 b) {
    uint64_t lo, hi;
    mul_u64_u64(a.lo, b.lo, &hi, &lo);
    hi += (uint64_t)a.hi * b.lo + a.lo * (uint64_t)b.hi;
    I128 r;
    r.lo = lo;
    r.hi = (int64_t)hi;
    return r;
}

I128 i128_shl(I128 a, uint32_t shift) {
    if (shift == 0) return a;
    if (shift >= 128) return i128_from_i64(0);
    I128 r;
    if (shift >= 64) {
        r.lo = 0;
        r.hi = (int64_t)(a.lo << (shift - 64));
    } else {
        r.lo = a.lo << shift;
        r.hi = (int64_t)(((uint64_t)a.hi << shift) | (a.lo >> (64 - shift)));
    }
    return r;
}

I128 i128_shr(I128 a, uint32_t shift) {
    if (shift == 0) return a;
    bool neg = a.hi < 0;
    if (shift >= 128) return i128_from_i64(neg ? -1 : 0);
    I128 r;
    uint64_t uhi = (uint64_t)a.hi;
    if (shift >= 64) {
        uint32_t s = shift - 64;
        uint64_t fill = neg ? (~0ULL << (64 - s)) : 0ULL;
        if (s == 0) {
            r.lo = uhi;
        } else {
            r.lo = (uhi >> s) | fill;
        }
        r.hi = neg ? -1 : 0;
    } else {
        uint64_t fill = neg ? (~0ULL << (64 - shift)) : 0ULL;
        r.lo = (a.lo >> shift) | (uhi << (64 - shift));
        r.hi = (int64_t)((uhi >> shift) | fill);
    }
    return r;
}

bool i128_fits_i64(I128 a) {
    if (a.hi == 0) return (a.lo <= (uint64_t)INT64_MAX);
    if (a.hi == -1) return (a.lo >= (uint64_t)INT64_MIN);
    return false;
}

bool i128_fits_u64(I128 a) {
    return a.hi == 0;
}

bool i128_fits_signed(I128 a, int bits) {
    if (bits <= 0 || bits > 64) return false;
    if (bits == 64) return i128_fits_i64(a);
    int64_t minv = -(INT64_C(1) << (bits - 1));
    int64_t maxv = (INT64_C(1) << (bits - 1)) - 1;
    return i128_cmp(a, i128_from_i64(minv)) >= 0 && i128_cmp(a, i128_from_i64(maxv)) <= 0;
}

bool i128_fits_unsigned(I128 a, int bits) {
    if (bits <= 0 || bits > 64) return false;
    if (a.hi != 0) return false;
    if (bits == 64) return true;
    uint64_t maxv = (UINT64_C(1) << bits) - 1;
    return a.lo <= maxv;
}

bool i128_fits_data_width(I128 a, int bits) {
    /* Accepts [-2^(W-1), 2^W - 1] */
    if (bits <= 0 || bits > 64) return false;
    if (bits == 64) {
        /* [-2^63, 2^64 - 1] */
        if (a.hi == 0) return true;
        if (a.hi == -1 && a.lo >= (uint64_t)INT64_MIN) return true;
        return false;
    }
    int64_t minv = -(INT64_C(1) << (bits - 1));
    uint64_t maxv = (UINT64_C(1) << bits) - 1;
    return i128_cmp(a, i128_from_i64(minv)) >= 0 && i128_cmp(a, i128_from_u64(maxv)) <= 0;
}

int64_t i128_to_i64(I128 a) {
    return (int64_t)a.lo;
}

uint64_t i128_to_u64(I128 a) {
    return a.lo;
}

void i128_format(I128 a, char *buf, size_t buf_sz) {
    if (i128_fits_i64(a)) {
        snprintf(buf, buf_sz, "%lld", (long long)i128_to_i64(a));
        return;
    }
    if (i128_fits_u64(a)) {
        snprintf(buf, buf_sz, "%llu", (unsigned long long)a.lo);
        return;
    }
    bool neg = i128_is_neg(a);
    I128 mag = neg ? i128_neg(a) : a;
    if (neg) {
        snprintf(buf, buf_sz, "-0x%llx%016llx",
                 (unsigned long long)(uint64_t)mag.hi,
                 (unsigned long long)mag.lo);
    } else {
        snprintf(buf, buf_sz, "0x%llx%016llx",
                 (unsigned long long)(uint64_t)mag.hi,
                 (unsigned long long)mag.lo);
    }
}

/* ---- ByteBuf ---- */

void bytebuf_init(ByteBuf *b) {
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

void bytebuf_free(ByteBuf *b) {
    free(b->data);
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

void bytebuf_clear(ByteBuf *b) {
    b->len = 0;
}

static void bytebuf_reserve(ByteBuf *b, size_t extra) {
    if (b->len + extra <= b->cap) return;
    size_t ncap = b->cap ? b->cap * 2 : 64;
    while (ncap < b->len + extra) ncap *= 2;
    b->data = xrealloc(b->data, ncap);
    b->cap = ncap;
}

void bytebuf_push(ByteBuf *b, uint8_t v) {
    bytebuf_reserve(b, 1);
    b->data[b->len++] = v;
}

void bytebuf_append(ByteBuf *b, const void *src, size_t n) {
    if (n == 0) return;
    bytebuf_reserve(b, n);
    memcpy(b->data + b->len, src, n);
    b->len += n;
}

void bytebuf_push_u16_le(ByteBuf *b, uint16_t v) {
    uint8_t tmp[2] = { (uint8_t)(v & 0xffu), (uint8_t)((v >> 8) & 0xffu) };
    bytebuf_append(b, tmp, 2);
}

void bytebuf_push_u32_le(ByteBuf *b, uint32_t v) {
    uint8_t tmp[4] = {
        (uint8_t)(v & 0xffu),
        (uint8_t)((v >> 8) & 0xffu),
        (uint8_t)((v >> 16) & 0xffu),
        (uint8_t)((v >> 24) & 0xffu),
    };
    bytebuf_append(b, tmp, 4);
}

void bytebuf_push_u64_le(ByteBuf *b, uint64_t v) {
    uint8_t tmp[8];
    for (int i = 0; i < 8; i++) tmp[i] = (uint8_t)((v >> (i * 8)) & 0xffu);
    bytebuf_append(b, tmp, 8);
}

void bytebuf_fill(ByteBuf *b, uint8_t val, size_t count) {
    if (count == 0) return;
    bytebuf_reserve(b, count);
    memset(b->data + b->len, val, count);
    b->len += count;
}

/* ---- StrBuf ---- */

void strbuf_init(StrBuf *sb) {
    sb->data = NULL;
    sb->len = 0;
    sb->cap = 0;
}

void strbuf_free(StrBuf *sb) {
    free(sb->data);
    sb->data = NULL;
    sb->len = 0;
    sb->cap = 0;
}

void strbuf_clear(StrBuf *sb) {
    sb->len = 0;
    if (sb->data) sb->data[0] = '\0';
}

static void strbuf_reserve(StrBuf *sb, size_t extra) {
    if (sb->len + extra + 1 <= sb->cap) return;
    size_t ncap = sb->cap ? sb->cap * 2 : 64;
    while (ncap < sb->len + extra + 1) ncap *= 2;
    sb->data = xrealloc(sb->data, ncap);
    sb->cap = ncap;
}

void strbuf_append_n(StrBuf *sb, const char *s, size_t n) {
    strbuf_reserve(sb, n);
    memcpy(sb->data + sb->len, s, n);
    sb->len += n;
    sb->data[sb->len] = '\0';
}

void strbuf_append(StrBuf *sb, const char *s) {
    strbuf_append_n(sb, s, strlen(s));
}

void strbuf_printf(StrBuf *sb, const char *fmt, ...) {
    if (!fmt) return;
    va_list ap, ap2;
    va_start(ap, fmt);
    va_copy(ap2, ap);
    int needed = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    if (needed > 0) {
        strbuf_reserve(sb, (size_t)needed);
        vsnprintf(sb->data + sb->len, (size_t)needed + 1, fmt, ap2);
        sb->len += (size_t)needed;
    }
    va_end(ap2);
}

/* ---- Diagnostics ---- */

void diag_init(DiagList *dl) {
    dl->items = NULL;
    dl->len = 0;
    dl->cap = 0;
}

void diag_free(DiagList *dl) {
    for (size_t i = 0; i < dl->len; i++) {
        free(dl->items[i].message);
    }
    free(dl->items);
    dl->items = NULL;
    dl->len = 0;
    dl->cap = 0;
}

void diag_error(DiagList *dl, SrcLoc loc, const char *fmt, ...) {
    if (!fmt) return;
    va_list ap, ap2;
    va_start(ap, fmt);
    va_copy(ap2, ap);
    int needed = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);

    char *msg = xmalloc((size_t)(needed > 0 ? needed : 0) + 1);
    vsnprintf(msg, (size_t)(needed > 0 ? needed : 0) + 1, fmt, ap2);
    va_end(ap2);

    if (dl->len == dl->cap) {
        dl->cap = dl->cap ? dl->cap * 2 : 16;
        dl->items = xrealloc(dl->items, dl->cap * sizeof(Diagnostic));
    }
    dl->items[dl->len++] = (Diagnostic){
        .message = msg,
        .file = loc.file,
        .line = loc.line,
        .col = loc.col,
    };
}

void diag_print_all(const DiagList *dl, FILE *out) {
    for (size_t i = 0; i < dl->len; i++) {
        const Diagnostic *d = &dl->items[i];
        if (d->file) {
            if (d->col > 0) {
                fprintf(out, "%s:%d:%d: error: %s\n", d->file, d->line, d->col, d->message);
            } else {
                fprintf(out, "%s:%d: error: %s\n", d->file, d->line, d->message);
            }
        } else {
            fprintf(out, "error: %s\n", d->message);
        }
    }
}

/* ---- ASCII & path helpers ---- */

int ascii_tolower(int c) {
    if (c >= 'A' && c <= 'Z') return c - 'A' + 'a';
    return c;
}

int ascii_strcasecmp(const char *a, const char *b) {
    while (*a && *b) {
        int ca = ascii_tolower((unsigned char)*a);
        int cb = ascii_tolower((unsigned char)*b);
        if (ca != cb) return ca - cb;
        a++;
        b++;
    }
    return ascii_tolower((unsigned char)*a) - ascii_tolower((unsigned char)*b);
}

int ascii_strncasecmp(const char *a, const char *b, size_t n) {
    for (size_t i = 0; i < n; i++) {
        int ca = ascii_tolower((unsigned char)a[i]);
        int cb = ascii_tolower((unsigned char)b[i]);
        if (ca != cb || ca == 0) return ca - cb;
    }
    return 0;
}

bool is_ident_start(int c) {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_';
}

bool is_ident_char(int c) {
    return is_ident_start(c) || (c >= '0' && c <= '9');
}

bool is_valid_ident(const char *s) {
    if (!s || !is_ident_start((unsigned char)s[0])) return false;
    for (size_t i = 1; s[i]; i++) {
        if (!is_ident_char((unsigned char)s[i])) return false;
    }
    return true;
}

char *read_entire_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    if (fseek(f, 0, SEEK_END) != 0) {
        fclose(f);
        return NULL;
    }
    long sz = ftell(f);
    if (sz < 0) {
        fclose(f);
        return NULL;
    }
    if (fseek(f, 0, SEEK_SET) != 0) {
        fclose(f);
        return NULL;
    }
    char *buf = xmalloc((size_t)sz + 1);
    size_t n = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[n] = '\0';
    if (out_len) *out_len = n;
    return buf;
}

char *path_dirname(const char *path) {
    const char *slash = strrchr(path, '/');
    if (!slash) return xstrdup(".");
    if (slash == path) return xstrdup("/");
    return xstrndup(path, (size_t)(slash - path));
}

char *path_join(const char *dir, const char *rel) {
    if (!rel || !rel[0]) return xstrdup(dir);
    if (rel[0] == '/') return xstrdup(rel);
    if (!dir || strcmp(dir, ".") == 0) return xstrdup(rel);
    size_t dl = strlen(dir);
    size_t rl = strlen(rel);
    bool need_slash = (dl > 0 && dir[dl - 1] != '/');
    char *out = xmalloc(dl + (need_slash ? 1 : 0) + rl + 1);
    memcpy(out, dir, dl);
    size_t pos = dl;
    if (need_slash) out[pos++] = '/';
    memcpy(out + pos, rel, rl + 1);
    return out;
}

char *path_module_name(const char *path) {
    const char *slash = strrchr(path, '/');
    const char *base = slash ? slash + 1 : path;
    const char *dot = strrchr(base, '.');
    if (dot && dot != base) {
        return xstrndup(base, (size_t)(dot - base));
    }
    return xstrdup(base);
}

char *path_normalize(const char *path) {
    /* Simple lexical path normalization for duplicate/cycle detection */
    bool abs = (path[0] == '/');
    char *copy = xstrdup(path);
    char **parts = NULL;
    size_t nparts = 0, cap = 0;

    char *p = copy;
    while (*p) {
        while (*p == '/') p++;
        if (!*p) break;
        char *start = p;
        while (*p && *p != '/') p++;
        if (*p) *p++ = '\0';

        if (strcmp(start, ".") == 0) {
            continue;
        } else if (strcmp(start, "..") == 0) {
            if (nparts > 0 && strcmp(parts[nparts - 1], "..") != 0) {
                nparts--;
            } else if (!abs) {
                if (nparts == cap) {
                    cap = cap ? cap * 2 : 8;
                    parts = xrealloc(parts, cap * sizeof(char *));
                }
                parts[nparts++] = start;
            }
        } else {
            if (nparts == cap) {
                cap = cap ? cap * 2 : 8;
                parts = xrealloc(parts, cap * sizeof(char *));
            }
            parts[nparts++] = start;
        }
    }

    StrBuf sb;
    strbuf_init(&sb);
    if (abs) strbuf_append(&sb, "/");
    for (size_t i = 0; i < nparts; i++) {
        if (i > 0) strbuf_append(&sb, "/");
        strbuf_append(&sb, parts[i]);
    }
    if (sb.len == 0) strbuf_append(&sb, abs ? "/" : ".");

    free(parts);
    free(copy);
    return sb.data;
}
