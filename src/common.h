#ifndef KYOGRE_COMMON_H
#define KYOGRE_COMMON_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

/* Architecture targets */
typedef enum {
    ARCH_X86 = 0,
    ARCH_AARCH64 = 1,
} Arch;

/* Exact 128-bit signed integer in pure ISO C17 (two's complement) */
typedef struct {
    uint64_t lo;
    int64_t hi;
} I128;

static inline I128 i128_from_i64(int64_t v) {
    I128 r;
    r.lo = (uint64_t)v;
    r.hi = (v < 0) ? -1 : 0;
    return r;
}

static inline I128 i128_from_u64(uint64_t v) {
    I128 r;
    r.lo = v;
    r.hi = 0;
    return r;
}

static inline bool i128_is_neg(I128 a) {
    return a.hi < 0;
}

static inline bool i128_is_zero(I128 a) {
    return a.hi == 0 && a.lo == 0;
}

static inline bool i128_eq(I128 a, I128 b) {
    return a.hi == b.hi && a.lo == b.lo;
}

static inline int i128_cmp(I128 a, I128 b) {
    if (a.hi != b.hi) return (a.hi < b.hi) ? -1 : 1;
    if (a.lo != b.lo) return (a.lo < b.lo) ? -1 : 1;
    return 0;
}

I128 i128_add(I128 a, I128 b);
I128 i128_sub(I128 a, I128 b);
I128 i128_neg(I128 a);
I128 i128_not(I128 a);
I128 i128_and(I128 a, I128 b);
I128 i128_or(I128 a, I128 b);
I128 i128_xor(I128 a, I128 b);
I128 i128_mul(I128 a, I128 b);
I128 i128_shl(I128 a, uint32_t shift);
I128 i128_shr(I128 a, uint32_t shift); /* arithmetic shift right */

bool i128_fits_i64(I128 a);
bool i128_fits_u64(I128 a);
bool i128_fits_signed(I128 a, int bits);   /* [-2^(bits-1), 2^(bits-1)-1] */
bool i128_fits_unsigned(I128 a, int bits); /* [0, 2^bits-1] */
bool i128_fits_data_width(I128 a, int bits); /* [-2^(bits-1), 2^bits-1] */
int64_t i128_to_i64(I128 a);
uint64_t i128_to_u64(I128 a);
void i128_format(I128 a, char *buf, size_t buf_sz);

/* Growable byte buffer */
typedef struct {
    uint8_t *data;
    size_t len;
    size_t cap;
} ByteBuf;

void bytebuf_init(ByteBuf *b);
void bytebuf_free(ByteBuf *b);
void bytebuf_clear(ByteBuf *b);
void bytebuf_push(ByteBuf *b, uint8_t v);
void bytebuf_append(ByteBuf *b, const void *src, size_t n);
void bytebuf_push_u16_le(ByteBuf *b, uint16_t v);
void bytebuf_push_u32_le(ByteBuf *b, uint32_t v);
void bytebuf_push_u64_le(ByteBuf *b, uint64_t v);
void bytebuf_fill(ByteBuf *b, uint8_t val, size_t count);

/* Growable string builder */
typedef struct {
    char *data;
    size_t len;
    size_t cap;
} StrBuf;

void strbuf_init(StrBuf *sb);
void strbuf_free(StrBuf *sb);
void strbuf_clear(StrBuf *sb);
void strbuf_append_n(StrBuf *sb, const char *s, size_t n);
void strbuf_append(StrBuf *sb, const char *s);
void strbuf_printf(StrBuf *sb, const char *fmt, ...);

/* Diagnostics */
typedef struct {
    const char *file;
    int line;
    int col;
} SrcLoc;

typedef struct {
    char *message;
    const char *file;
    int line;
    int col;
} Diagnostic;

typedef struct {
    Diagnostic *items;
    size_t len;
    size_t cap;
} DiagList;

void diag_init(DiagList *dl);
void diag_free(DiagList *dl);
void diag_error(DiagList *dl, SrcLoc loc, const char *fmt, ...);
void diag_print_all(const DiagList *dl, FILE *out);

/* String / memory helpers */
void *xmalloc(size_t n);
void *xcalloc(size_t n, size_t sz);
void *xrealloc(void *p, size_t n);
char *xstrdup(const char *s);
char *xstrndup(const char *s, size_t n);
int ascii_tolower(int c);
int ascii_strcasecmp(const char *a, const char *b);
int ascii_strncasecmp(const char *a, const char *b, size_t n);
bool is_ident_start(int c);
bool is_ident_char(int c);
bool is_valid_ident(const char *s);
char *read_entire_file(const char *path, size_t *out_len);
char *path_dirname(const char *path);
char *path_join(const char *dir, const char *rel);
char *path_module_name(const char *path);
char *path_normalize(const char *path);

#endif /* KYOGRE_COMMON_H */
