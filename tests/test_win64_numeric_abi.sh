#!/usr/bin/env bash
# Runtime differential for issue #278: execute numeric, parsing, TOML read/write
# code compiled for SysV and Win64 on the same Linux x86-64 process.
set -euo pipefail

if [[ $(uname -s)-$(uname -m) != Linux-x86_64 ]]; then
    echo 'SKIP: SysV/Win64 differential requires an x86-64 Linux host'
    exit 0
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_win64_numeric_abi.XXXXXX 2>/dev/null || mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"

cat > "$TMP/abi_blob.asm" <<'EOF'
import "std/scan.hydro" as scan
import "std/fmt.hydro" as fmt
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs
import "std/toml.hydro" as toml
import "std/toml_writer.hydro" as tw

org 0
qword ff.write_f64_fixed
qword ff.write_f64_shortest
qword prs.scan_u64
qword prs.scan_i64
qword prs.scan_hex_u32
qword prs.scan_f64_bits
qword toml.init
qword toml.next
qword toml.validate
qword toml.parse_doc
qword toml.table_get
qword toml.as_i64
qword toml.as_f64_bits
qword tw.writer_init
qword tw.writer_set_stack
qword tw.writer_len
qword tw.writer_kv_i64
qword tw.writer_kv_f64_bits
qword tw.writer_f64_bits

align 16
emit scan.rodata
align 16
emit scan.text
align 16
emit fmt.text
align 16
emit ff.text
align 16
emit prs.text
align 16
emit prs.text_fp
align 16
emit toml.text
align 16
emit toml.text_doc
align 16
emit tw.text
EOF

"$SAPPHIRE" build -S "$ROOT/std" --target sysv_x64 "$TMP/abi_blob.asm" -o "$TMP/sysv.bin"
"$SAPPHIRE" build -S "$ROOT/std" --target win64_x64 "$TMP/abi_blob.asm" -o "$TMP/win64.bin"

cat > "$TMP/runtime.c" <<'EOF'
#define _GNU_SOURCE
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

typedef struct { uint64_t x0, x1; } Result;
typedef struct { uint8_t *base; size_t size; uint64_t *table; } Blob;

static void die(const char *what) {
    fprintf(stderr, "FAIL: %s (%s)\n", what, strerror(errno));
    exit(1);
}

static Blob load_blob(const char *path) {
    Blob b = {0};
    FILE *f = fopen(path, "rb");
    if (!f) die("open blob");
    if (fseek(f, 0, SEEK_END) != 0) die("seek blob");
    long n = ftell(f);
    if (n <= 0 || fseek(f, 0, SEEK_SET) != 0) die("blob size");
    b.base = mmap(NULL, (size_t)n, PROT_READ | PROT_WRITE,
                  MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (b.base == MAP_FAILED) die("mmap blob");
    b.size = (size_t)n;
    if (fread(b.base, 1, b.size, f) != b.size) die("read blob");
    fclose(f);
    if (mprotect(b.base, b.size, PROT_READ | PROT_EXEC)) die("protect blob");
    b.table = (uint64_t *)(void *)b.base;
    return b;
}

// Both entrypoints receive five integer arguments. Sapphire uses RDX:RAX
// for a result pair even on Win64, where an ordinary C struct would use sret.
// The assembly shim provides 32 bytes of shadow space and a fifth stack arg.
typedef Result (*SysV)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);
extern Result win64_call(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);
__asm__(".text\n"
        "win64_call:\n"
        "sub $40, %rsp\n"
        "mov %r9, 32(%rsp)\n"
        "mov %r8, %r9\n"
        "mov %rcx, %r8\n"
        "mov %rsi, %rcx\n"
        "call *%rdi\n"
        "add $40, %rsp\n"
        "ret\n");

static Result call_blob(const Blob *b, int win64, unsigned idx,
                        uint64_t a0, uint64_t a1, uint64_t a2,
                        uint64_t a3, uint64_t a4) {
    void *fn = b->base + b->table[idx];
    return win64 ? win64_call(fn, a0, a1, a2, a3, a4)
                 : ((SysV)fn)(a0, a1, a2, a3, a4);
}

static void check_result(Result a, Result b, const char *name) {
    if (a.x0 != b.x0 || a.x1 != b.x1) {
        fprintf(stderr, "FAIL: %s SysV=(%#llx,%#llx) Win64=(%#llx,%#llx)\n", name,
                (unsigned long long)a.x0, (unsigned long long)a.x1,
                (unsigned long long)b.x0, (unsigned long long)b.x1);
        exit(1);
    }
}

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    Blob s = load_blob(argv[1]);
    Blob w = load_blob(argv[2]);
    static const uint64_t f64[] = {
        UINT64_C(0x0000000000000000), UINT64_C(0x8000000000000000),
        UINT64_C(0x0000000000000001), UINT64_C(0x3ff0000000000000),
        UINT64_C(0xbff0000000000000), UINT64_C(0x3ff4000000000000),
        UINT64_C(0x400921fb54442d18), UINT64_C(0xc00921fb54442d18),
        UINT64_C(0x3eb0c6f7a0b5ed8d), UINT64_C(0x4340000000000000),
        UINT64_C(0x44b52d02c7e14af5), UINT64_C(0x0010000000000000),
        UINT64_C(0x7fefffffffffffff), UINT64_C(0x7ff0000000000000),
        UINT64_C(0xfff0000000000000), UINT64_C(0x7ff8000000000001)
    };
    unsigned char sb[512], wb[512];

    for (size_t i = 0; i < sizeof(f64) / sizeof(f64[0]); ++i) {
        memset(sb, 0xa5, sizeof(sb)); memset(wb, 0xa5, sizeof(wb));
        Result a = call_blob(&s, 0, 0, f64[i], (uint64_t)sb, sizeof(sb), 9, 0);
        Result b = call_blob(&w, 1, 0, f64[i], (uint64_t)wb, sizeof(wb), 9, 0);
        check_result(a, b, "fmt_float.write_f64_fixed");
        if (a.x1 != 1 || a.x0 > sizeof(sb) || memcmp(sb, wb, (size_t)a.x0) != 0)
            return fprintf(stderr, "FAIL: fmt output mismatch\n"), 1;
        memset(sb, 0x5a, sizeof(sb)); memset(wb, 0x5a, sizeof(wb));
        a = call_blob(&s, 0, 1, f64[i], (uint64_t)sb, sizeof(sb), 0, 0);
        b = call_blob(&w, 1, 1, f64[i], (uint64_t)wb, sizeof(wb), 0, 0);
        check_result(a, b, "fmt_float.write_f64_shortest");
        if (a.x1 != 1 || a.x0 > sizeof(sb) || memcmp(sb, wb, (size_t)a.x0) != 0)
            return fprintf(stderr, "FAIL: shortest output mismatch\n"), 1;
    }

    static const char *const nums[] = {
        "18446744073709551615!", "9223372036854775807x",
        "-9223372036854775808;", "0xDeAdBeEf;", "-3.141592653589793e+0",
        "5e-324", "1.234567890123456e300", "0.0000001"
    };
    static const unsigned scan_fn[] = {2, 2, 3, 4, 5, 5, 5, 5};
    for (size_t i = 0; i < sizeof(nums) / sizeof(nums[0]); ++i) {
        size_t n = strlen(nums[i]);
        Result a = call_blob(&s, 0, scan_fn[i], (uint64_t)nums[i], (uint64_t)(nums[i] + n), 0, 0, 0);
        Result b = call_blob(&w, 1, scan_fn[i], (uint64_t)nums[i], (uint64_t)(nums[i] + n), 0, 0, 0);
        check_result(a, b, "parse scanner (RCX/RDX + return pair)");
        if (a.x0 == 0) return fprintf(stderr, "FAIL: parse rejected %s\n", nums[i]), 1;
        if ((const char *)a.x0 - nums[i] < 1)
            return fprintf(stderr, "FAIL: scanner consumed no input for %s\n", nums[i]), 1;
    }

    static const char doc_text[] =
        "integer = -9223372036854775808\n"
        "float = -3.141592653589793\n"
        "tiny = 5e-324\n"
        "big = 1.234567890123456e300\n";
    _Alignas(16) unsigned char st[256 * 32], wt[256 * 32];
    _Alignas(16) unsigned char sd[32], wd[32];
    Result a = call_blob(&s, 0, 9, (uint64_t)doc_text, sizeof(doc_text)-1,
                         (uint64_t)st, 256, (uint64_t)sd);
    Result b = call_blob(&w, 1, 9, (uint64_t)doc_text, sizeof(doc_text)-1,
                         (uint64_t)wt, 256, (uint64_t)wd);
    if (a.x0 != b.x0) check_result((Result){a.x0, 0}, (Result){b.x0, 0}, "toml.parse_doc");
    if (a.x0 != 1)
        return fprintf(stderr, "FAIL: TOML parse failed\n"), 1;
    if (memcmp(sd + 8, wd + 8, 8) != 0) {
        fprintf(stderr, "FAIL: TOML document length mismatch SysV=%llu Win64=%llu\n",
                (unsigned long long)*(uint64_t *)(void *)(sd + 8),
                (unsigned long long)*(uint64_t *)(void *)(wd + 8));
        return 1;
    }

    const char *keys[] = {"integer", "float", "tiny", "big"};
    for (size_t i = 0; i < 4; ++i) {
        Result is = call_blob(&s, 0, 10, (uint64_t)sd, UINT64_MAX,
                              (uint64_t)keys[i], strlen(keys[i]), 0);
        Result iw = call_blob(&w, 1, 10, (uint64_t)wd, UINT64_MAX,
                              (uint64_t)keys[i], strlen(keys[i]), 0);
        if (is.x0 != iw.x0)
            check_result((Result){is.x0, 0}, (Result){iw.x0, 0}, "toml.table_get (4 GP args)");
        unsigned fn = i == 0 ? 11 : 12;
        Result vs = call_blob(&s, 0, fn, (uint64_t)sd, is.x0, 0, 0, 0);
        Result vw = call_blob(&w, 1, fn, (uint64_t)wd, iw.x0, 0, 0, 0);
        check_result(vs, vw, "toml numeric accessor (RCX/RDX)");
        if (vs.x1 != 1) return fprintf(stderr, "FAIL: TOML accessor %s\n", keys[i]), 1;
    }

    _Alignas(16) unsigned char sw[64], ww[64], so[1024], wo[1024], ss[256], ws[256];
    memset(so, 0xcd, sizeof(so)); memset(wo, 0xcd, sizeof(wo));
    call_blob(&s, 0, 13, (uint64_t)sw, (uint64_t)so, sizeof(so), 0, 0);
    call_blob(&w, 1, 13, (uint64_t)ww, (uint64_t)wo, sizeof(wo), 0, 0);
    call_blob(&s, 0, 14, (uint64_t)sw, (uint64_t)ss, sizeof(ss), 0, 0);
    call_blob(&w, 1, 14, (uint64_t)ww, (uint64_t)ws, sizeof(ws), 0, 0);
    for (size_t i = 0; i < 8; ++i) {
        a = call_blob(&s, 0, 17, (uint64_t)sw, (uint64_t)keys[i & 3],
                      strlen(keys[i & 3]), f64[i], 0);
        b = call_blob(&w, 1, 17, (uint64_t)ww, (uint64_t)keys[i & 3],
                      strlen(keys[i & 3]), f64[i], 0);
        check_result(a, b, "toml_writer.writer_kv_f64_bits");
        if (a.x0 != 1) return fprintf(stderr, "FAIL: TOML float write %zu\n", i), 1;
    }
    a = call_blob(&s, 0, 15, (uint64_t)sw, 0, 0, 0, 0);
    b = call_blob(&w, 1, 15, (uint64_t)ww, 0, 0, 0, 0);
    if (a.x0 != b.x0)
        check_result((Result){a.x0, 0}, (Result){b.x0, 0}, "toml_writer.writer_len");
    if (a.x0 == 0 || a.x0 > sizeof(so) || memcmp(so, wo, (size_t)a.x0) != 0)
        return fprintf(stderr, "FAIL: TOML writer bytes mismatch\n"), 1;

    Result validate_s = call_blob(&s, 0, 8, (uint64_t)so, a.x0, 0, 0, 0);
    Result validate_w = call_blob(&w, 1, 8, (uint64_t)wo, b.x0, 0, 0, 0);
    if (validate_s.x0 != 1 || validate_w.x0 != 1) return fprintf(stderr, "FAIL: written TOML invalid\n"), 1;

    // Force the reader and validator through both container types, across
    // the boundary between packed stack bytes (depth 7 -> 8).
    static const char nested[] = "array = [[[[[[[[[{k = [1,2]}]]]]]]]]]\n";
    uint64_t sp[4] = {0}, wp[4] = {0}, se[7], we[7];
    call_blob(&s, 0, 6, (uintptr_t)sp, (uintptr_t)nested, sizeof(nested)-1, 0, 0);
    call_blob(&w, 1, 6, (uintptr_t)wp, (uintptr_t)nested, sizeof(nested)-1, 0, 0);
    int saw_array = 0, saw_table = 0;
    do {
        memset(se, 0, sizeof(se)); memset(we, 0, sizeof(we));
        a = call_blob(&s, 0, 7, (uintptr_t)sp, (uintptr_t)se, 0, 0, 0);
        b = call_blob(&w, 1, 7, (uintptr_t)wp, (uintptr_t)we, 0, 0, 0);
        if (a.x0 != b.x0 || a.x0 == UINT64_MAX || memcmp(sp, wp, sizeof(sp)) ||
            memcmp(se, we, sizeof(se))) return fprintf(stderr, "FAIL: TOML events\n"), 1;
        saw_array |= a.x0 == 6;
        saw_table |= a.x0 == 8;
    } while (a.x0 != 0);
    if (!saw_array || !saw_table) return fprintf(stderr, "FAIL: missing container\n"), 1;
    a = call_blob(&s, 0, 8, (uintptr_t)nested, sizeof(nested)-1, 0, 0, 0);
    b = call_blob(&w, 1, 8, (uintptr_t)nested, sizeof(nested)-1, 0, 0, 0);
    if (a.x0 != 1 || b.x0 != 1) return fprintf(stderr, "FAIL: nested validation\n"), 1;
    puts("PASS: SysV and Win64 numeric/parse/TOML runtime results are identical");
    return 0;
}
EOF

CC="${CC:-gcc}"
"$CC" -O2 -fno-pie -no-pie -Wall -Wextra -Werror "$TMP/runtime.c" -o "$TMP/runtime"
"$TMP/runtime" "$TMP/sysv.bin" "$TMP/win64.bin"
