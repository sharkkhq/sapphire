#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_win64_codecs.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Direct Multi-ABI --contracts --lint --fmt --pin-safe Checks ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--no-simd --contracts --lint --fmt --pin-safe std/enc/bitstream.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts --lint --fmt --pin-safe std/parse.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--check-unemitted --contracts --lint --fmt --pin-safe std/enc/codec.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_a64 \
	--contracts --lint --fmt --pin-safe std/compress/gzip.hydro
"$SAPPHIRE" check --target win64_x64 -H alias-clobber \
	--contracts --lint --fmt --pin-safe std/compress/gzip.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_a64 \
	--contracts --lint --fmt --pin-safe std/enc/huffman.hydro
"$SAPPHIRE" check --target win64_x64 -H alias-clobber \
	--contracts --lint --fmt --pin-safe std/enc/huffman.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 \
	--contracts --lint --fmt --pin-safe std/compress/bzip2.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 \
	--contracts --lint --fmt --pin-safe std/audio/vorbis.hydro
echo "PASS: Direct multi-ABI lint/fmt/pin-safe checks passed."

echo "=== 2. Emitted Pin-Safe Contract Proofs Across All 6 ABIs ==="
cat > "$TMP/check_6abi.asm" <<'EOF'
import "std/enc/bitstream.hydro" as bs
import "std/enc/codec.hydro" as codec
import "std/enc/huffman.hydro" as huff
import "std/compress/zstd.hydro" as zstd
import "std/compress/deflate.hydro" as deflate
import "std/hash/crc32.hydro" as crc32
import "std/compress/gzip.hydro" as gzip
import "std/parse.hydro" as prs
import "std/json.hydro" as json
pin rt @ sysv_x64:r15, darwin_x64:r15, win64_x64:r15, aapcs64:x28, darwin_a64:x28, win64_a64:x28
org 0x400000
emit bs.text
emit codec.rodata
emit codec.text
emit huff.text
emit zstd.text
emit deflate.rodata
emit deflate.text
emit crc32.rodata
emit crc32.text
emit gzip.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts "$TMP/check_6abi.asm" > "$TMP/check6.out" 2>&1 || true
if grep -qE '^\[(VIOLATED|UNPROVEN)|error:' "$TMP/check6.out"; then
	cat "$TMP/check6.out"
	echo "FAIL: contract violation or assembly error in 6-ABI check"
	exit 1
fi
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	if ! grep -Fxq "# target: $abi" "$TMP/check6.out"; then
		echo "FAIL: missing target $abi in 6-ABI check"
		exit 1
	fi
done
# Verify 0 violated, 0 unproven across all 6 ABIs
if [ "$(grep -c '0 violated, 0 unproven' "$TMP/check6.out")" -ne 6 ]; then
	grep '^# ' "$TMP/check6.out"
	echo "FAIL: expected 0 violated, 0 unproven on all 6 ABIs"
	exit 1
fi
echo "PASS: bitstream + huffman + zstd + deflate + gzip + parse + json PROVEN (0 violated, 0 unproven) across all 6 ABIs!"

echo "=== 3. Native sysv_x64 -> win64_x64 Machine-Code Trampoline Execution ==="
cat > "$TMP/win64_blob.asm" <<'EOF'
import "std/enc/bitstream.hydro" as bs
import "std/enc/codec.hydro" as codec
import "std/enc/huffman.hydro" as huff
import "std/compress/zstd.hydro" as zstd
import "std/compress/deflate.hydro" as deflate
import "std/hash/crc32.hydro" as crc32
import "std/compress/gzip.hydro" as gzip
import "std/parse.hydro" as prs
import "std/json.hydro" as json

org 0x0

// Fixed jump table of byte offsets from blob base (index 0..36)
qword bs.writer_init         // 0
qword bs.write_msb           // 1
qword bs.flush_msb           // 2
qword bs.reader_init         // 3
qword bs.peek_msb            // 4
qword bs.read_msb            // 5
qword bs.write_lsb           // 6
qword bs.flush_lsb           // 7
qword bs.peek_lsb            // 8
qword bs.read_lsb            // 9
qword bs.skip_msb            // 10
qword bs.skip_lsb            // 11
qword bs.align_byte          // 12
qword bs.bits_remaining      // 13
qword zstd.compress          // 14
qword zstd.decompress        // 15
qword zstd.content_size      // 16
qword prs.skip_ws            // 17
qword prs.tok_eq             // 18
qword prs.scan_u64           // 19
qword prs.scan_i64           // 20
qword prs.scan_hex_u32       // 21
qword prs.scan_f64_bits      // 22
qword json.validate          // 23
qword json.parse             // 24
qword json.object_get        // 25
qword json.as_i64            // 26
qword json.as_f64_bits       // 27
qword json.writer_init       // 28
qword json.writer_string     // 29
qword huff.build_canonical   // 30
qword huff.compress_bytes    // 31
qword huff.decompress_bytes  // 32
qword gzip.compress          // 33
qword gzip.decompress        // 34
qword gzip.compress_scratch  // 35
qword gzip.decompress_scratch // 36
qword codec.hex_encode       // 37
qword codec.hex_decode       // 38
qword codec.base64_encode    // 39
qword codec.base64_decode    // 40
qword codec.utf8_decode_next // 41
qword codec.utf8_validate    // 42

align 16
emit bs.text
align 16
emit codec.rodata
align 16
emit codec.text
align 16
emit huff.text
align 16
emit zstd.text
align 16
emit deflate.rodata
align 16
emit deflate.text
align 16
emit crc32.rodata
align 16
emit crc32.text
align 16
emit gzip.text
align 16
emit prs.text
align 16
emit prs.text_fp
align 16
emit json.text
align 16
emit json.text_fp
EOF

"$SAPPHIRE" build --target win64_x64 "$TMP/win64_blob.asm" -o "$TMP/win64_blob.bin"

cat > "$TMP/trampoline.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <math.h>

typedef struct {
    uint64_t rax;
    uint64_t rdx;
    uint64_t clobber_mask;
} Win64Result;

// Native sysv_x64 -> win64_x64 trampoline.
// Sets distinctive canaries in ALL 8 Win64 callee-saved GP regs:
//   rbx, rbp, rdi, rsi, r12, r13, r14, r15
// Passes (a0..a3) in (rcx, rdx, r8, r9) and a4 at [rsp+32] (with 32-byte Win64 shadow space).
// Verifies every single callee-saved register is bit-for-bit intact on return!
static Win64Result call_win64_raw(
    void *fn,
    uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4, uint64_t a5
) {
    Win64Result out = {0, 0, 0};
    uint64_t args[7] = {(uint64_t)fn, a0, a1, a2, a3, a4, a5};
    uint64_t res_buf[3] = {0, 0, 0};

    __asm__ volatile (
        "push %%rbx\n\t"
        "push %%rbp\n\t"
        "push %%r12\n\t"
        "push %%r13\n\t"
        "push %%r14\n\t"
        "push %%r15\n\t"
        // Save args ptr (rdi) and res_buf ptr (rsi) on stack (aligned to 16B: 6 pushes + 2 pushes = 64B)
        "push %%rdi\n\t"
        "push %%rsi\n\t"
        // Load Win64 args from args[0..6]
        "mov 0(%%rdi), %%rax\n\t"   // fn
        "mov 8(%%rdi), %%rcx\n\t"   // a0
        "mov 16(%%rdi), %%rdx\n\t"  // a1
        "mov 24(%%rdi), %%r8\n\t"   // a2
        "mov 32(%%rdi), %%r9\n\t"   // a3
        "mov 40(%%rdi), %%r10\n\t"  // a4
        "mov 48(%%rdi), %%r11\n\t"  // a5
        // Reserve 48 bytes: [rsp+0..31] = Win64 shadow space, [rsp+32] = arg5, [rsp+40] = arg6, 16-byte aligned!
        "sub $48, %%rsp\n\t"
        "mov %%r10, 32(%%rsp)\n\t"
        "mov %%r11, 40(%%rsp)\n\t"
        // Load Win64 callee-saved canaries
        "movabs $0x1122334455667788, %%rbx\n\t"
        "movabs $0x2233445566778899, %%rbp\n\t"
        "movabs $0x33445566778899aa, %%rdi\n\t"
        "movabs $0x445566778899aabb, %%rsi\n\t"
        "movabs $0x5566778899aabbcc, %%r12\n\t"
        "movabs $0x66778899aabbccdd, %%r13\n\t"
        "movabs $0x778899aabbccddee, %%r14\n\t"
        "movabs $0x8899aabbccddeeff, %%r15\n\t"
        "call *%%rax\n\t"
        "add $48, %%rsp\n\t"
        // Check canaries into r10 bitmask
        "xor %%r10d, %%r10d\n\t"
        "movabs $0x1122334455667788, %%r11\n\t"
        "cmp %%r11, %%rbx\n\t"
        "je 1f\n\t"
        "or $1, %%r10\n\t"
        "1:\n\t"
        "movabs $0x2233445566778899, %%r11\n\t"
        "cmp %%r11, %%rbp\n\t"
        "je 2f\n\t"
        "or $2, %%r10\n\t"
        "2:\n\t"
        "movabs $0x33445566778899aa, %%r11\n\t"
        "cmp %%r11, %%rdi\n\t"
        "je 3f\n\t"
        "or $4, %%r10\n\t"
        "3:\n\t"
        "movabs $0x445566778899aabb, %%r11\n\t"
        "cmp %%r11, %%rsi\n\t"
        "je 4f\n\t"
        "or $8, %%r10\n\t"
        "4:\n\t"
        "movabs $0x5566778899aabbcc, %%r11\n\t"
        "cmp %%r11, %%r12\n\t"
        "je 5f\n\t"
        "or $16, %%r10\n\t"
        "5:\n\t"
        "movabs $0x66778899aabbccdd, %%r11\n\t"
        "cmp %%r11, %%r13\n\t"
        "je 6f\n\t"
        "or $32, %%r10\n\t"
        "6:\n\t"
        "movabs $0x778899aabbccddee, %%r11\n\t"
        "cmp %%r11, %%r14\n\t"
        "je 7f\n\t"
        "or $64, %%r10\n\t"
        "7:\n\t"
        "movabs $0x8899aabbccddeeff, %%r11\n\t"
        "cmp %%r11, %%r15\n\t"
        "je 8f\n\t"
        "or $128, %%r10\n\t"
        "8:\n\t"
        "pop %%rsi\n\t"
        "pop %%rdi\n\t"
        "mov %%rax, 0(%%rsi)\n\t"
        "mov %%rdx, 8(%%rsi)\n\t"
        "mov %%r10, 16(%%rsi)\n\t"
        "pop %%r15\n\t"
        "pop %%r14\n\t"
        "pop %%r13\n\t"
        "pop %%r12\n\t"
        "pop %%rbp\n\t"
        "pop %%rbx\n\t"
        :
        : "D"(args), "S"(res_buf)
        : "rax", "rcx", "rdx", "r8", "r9", "r10", "r11", "memory", "cc"
    );

    out.rax = res_buf[0];
    out.rdx = res_buf[1];
    out.clobber_mask = res_buf[2];
    return out;
}

static uint8_t *g_base = NULL;
static uint64_t *g_tbl = NULL;

static Win64Result call_w64_6(int idx, const char *name,
                              uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4, uint64_t a5) {
    void *fn = g_base + g_tbl[idx];
    Win64Result r = call_win64_raw(fn, a0, a1, a2, a3, a4, a5);
    if (r.clobber_mask != 0) {
        fprintf(stderr, "FAIL: win64_x64 %s clobbered callee-saved mask=0x%llx!\n",
                name, (unsigned long long)r.clobber_mask);
        exit(1);
    }
    return r;
}

static Win64Result call_w64(int idx, const char *name,
                            uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4) {
    return call_w64_6(idx, name, a0, a1, a2, a3, a4, 0);
}

#define CHECK(cond, msg) do { if (!(cond)) { fprintf(stderr, "FAIL: %s\n", msg); exit(1); } } while (0)

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    FILE *f = fopen(argv[1], "rb");
    CHECK(f != NULL, "open blob");
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    g_base = mmap(NULL, (size_t)sz, PROT_READ | PROT_WRITE | PROT_EXEC,
                  MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(g_base != MAP_FAILED, "mmap RWX");
    CHECK((long)fread(g_base, 1, (size_t)sz, f) == sz, "fread blob");
    fclose(f);
    g_tbl = (uint64_t *)g_base;

    // ---- 1. Bitstream MSB + LSB round-trip (exercises ALL 17 cl shift sites!) ----
    {
        uint8_t bw[40], br[40], buf[64];
        const uint32_t vals[] = {0x5, 0x5a, 0x1abc, 0x13, 0x7ffff, 0x1dead, 0xcafebabeu};
        const uint32_t bits[] = {3, 7, 13, 5, 19, 17, 32};
        const int n = 7;

        // MSB round-trip
        call_w64(0, "bs.writer_init", (uint64_t)bw, (uint64_t)buf, sizeof(buf), 0, 0);
        for (int i = 0; i < n; i++) {
            Win64Result r = call_w64(1, "bs.write_msb", (uint64_t)bw, vals[i], bits[i], 0, 0);
            CHECK(r.rax == 1, "bs.write_msb ok");
        }
        Win64Result fl = call_w64(2, "bs.flush_msb", (uint64_t)bw, 0, 0, 0, 0);
        CHECK(fl.rax == 12, "bs.flush_msb 96 bits == 12 bytes");

        call_w64(3, "bs.reader_init", (uint64_t)br, (uint64_t)buf, fl.rax, 0, 0);
        for (int i = 0; i < n; i++) {
            Win64Result pk = call_w64(4, "bs.peek_msb", (uint64_t)br, bits[i], 0, 0, 0);
            CHECK(pk.rdx == 1 && pk.rax == vals[i], "bs.peek_msb match");
            Win64Result rd = call_w64(5, "bs.read_msb", (uint64_t)br, bits[i], 0, 0, 0);
            CHECK(rd.rdx == 1 && rd.rax == vals[i], "bs.read_msb match");
        }
        // skip_msb check
        call_w64(3, "bs.reader_init", (uint64_t)br, (uint64_t)buf, fl.rax, 0, 0);
        Win64Result sk = call_w64(10, "bs.skip_msb", (uint64_t)br, 3 + 7 + 13, 0, 0, 0);
        CHECK(sk.rax == 1, "bs.skip_msb ok");
        Win64Result rd3 = call_w64(5, "bs.read_msb", (uint64_t)br, 5, 0, 0, 0);
        CHECK(rd3.rdx == 1 && rd3.rax == 0x13, "bs.skip_msb landed on val[3]");

        // LSB round-trip
        memset(buf, 0, sizeof(buf));
        call_w64(0, "bs.writer_init", (uint64_t)bw, (uint64_t)buf, sizeof(buf), 0, 0);
        for (int i = 0; i < n; i++) {
            Win64Result r = call_w64(6, "bs.write_lsb", (uint64_t)bw, vals[i], bits[i], 0, 0);
            CHECK(r.rax == 1, "bs.write_lsb ok");
        }
        fl = call_w64(7, "bs.flush_lsb", (uint64_t)bw, 0, 0, 0, 0);
        CHECK(fl.rax == 12, "bs.flush_lsb 96 bits == 12 bytes");

        call_w64(3, "bs.reader_init", (uint64_t)br, (uint64_t)buf, fl.rax, 0, 0);
        for (int i = 0; i < n; i++) {
            Win64Result pk = call_w64(8, "bs.peek_lsb", (uint64_t)br, bits[i], 0, 0, 0);
            CHECK(pk.rdx == 1 && pk.rax == vals[i], "bs.peek_lsb match");
            Win64Result rd = call_w64(9, "bs.read_lsb", (uint64_t)br, bits[i], 0, 0, 0);
            CHECK(rd.rdx == 1 && rd.rax == vals[i], "bs.read_lsb match");
        }
        call_w64(3, "bs.reader_init", (uint64_t)br, (uint64_t)buf, fl.rax, 0, 0);
        sk = call_w64(11, "bs.skip_lsb", (uint64_t)br, 3 + 7 + 13, 0, 0, 0);
        CHECK(sk.rax == 1, "bs.skip_lsb ok");
        rd3 = call_w64(9, "bs.read_lsb", (uint64_t)br, 5, 0, 0, 0);
        CHECK(rd3.rdx == 1 && rd3.rax == 0x13, "bs.skip_lsb landed on val[3]");
        printf("PASS [win64_x64]: bitstream MSB/LSB write/peek/read/skip/flush + callee-saved preservation\n");
    }

    // ---- 2. Zstd compress -> content_size -> decompress round-trip (5th stack arg!) ----
    {
        uint8_t src[2048], comp[4096], out[2048];
        uint8_t *enc_sc = calloc(1, 163840);
        uint8_t *dec_sc = calloc(1, 147456);
        CHECK(enc_sc && dec_sc, "alloc zstd scratch");
        for (int i = 0; i < 2048; i++) {
            src[i] = (uint8_t)((i < 1024) ? ("SapphireWin64ZstdTest! "[i % 23]) : ((i * 37) ^ (i >> 3)));
        }
        Win64Result cr = call_w64(14, "zstd.compress", (uint64_t)src, sizeof(src),
                                  (uint64_t)comp, sizeof(comp), (uint64_t)enc_sc);
        CHECK((int64_t)cr.rdx == 0 && cr.rax > 0 && cr.rax < sizeof(src), "zstd.compress ok & compressed");

        Win64Result cs = call_w64(16, "zstd.content_size", (uint64_t)comp, cr.rax, 0, 0, 0);
        CHECK((int64_t)cs.rdx == 0 && cs.rax == sizeof(src), "zstd.content_size == 2048");

        Win64Result dr = call_w64(15, "zstd.decompress", (uint64_t)comp, cr.rax,
                                  (uint64_t)out, sizeof(out), (uint64_t)dec_sc);
        CHECK((int64_t)dr.rdx == 0 && dr.rax == sizeof(src), "zstd.decompress ok");
        CHECK(memcmp(src, out, sizeof(src)) == 0, "zstd round-trip byte-identical");
        free(enc_sc);
        free(dec_sc);
        printf("PASS [win64_x64]: zstd compress (%lluB -> %lluB) + content_size + decompress + callee-saved preservation\n",
               (unsigned long long)sizeof(src), (unsigned long long)cr.rax);
    }

    // ---- 3. Parse scanners (scalar + SSE2 f64_bits) ----
    {
        const char *s1 = "  \t\nhello";
        Win64Result r = call_w64(17, "prs.skip_ws", (uint64_t)s1, (uint64_t)(s1 + strlen(s1)), 0, 0, 0);
        CHECK((const char *)r.rax == s1 + 4, "prs.skip_ws");

        r = call_w64(18, "prs.tok_eq", (uint64_t)(s1 + 4), (uint64_t)(s1 + 9), (uint64_t)"hello", 0, 0);
        CHECK(r.rax == 1, "prs.tok_eq");

        const char *s_u64 = "18446744073709551615!";
        r = call_w64(19, "prs.scan_u64", (uint64_t)s_u64, (uint64_t)(s_u64 + strlen(s_u64)), 0, 0, 0);
        CHECK((const char *)r.rax == s_u64 + 20 && r.rdx == UINT64_MAX, "prs.scan_u64 UINT64_MAX");

        const char *s_i64 = "-9223372036854775808x";
        r = call_w64(20, "prs.scan_i64", (uint64_t)s_i64, (uint64_t)(s_i64 + strlen(s_i64)), 0, 0, 0);
        CHECK((const char *)r.rax == s_i64 + 20 && (int64_t)r.rdx == INT64_MIN, "prs.scan_i64 INT64_MIN");

        const char *s_hex = "DeAdBeEf;";
        r = call_w64(21, "prs.scan_hex_u32", (uint64_t)s_hex, (uint64_t)(s_hex + strlen(s_hex)), 0, 0, 0);
        CHECK((const char *)r.rax == s_hex + 8 && r.rdx == 0xdeadbeefu, "prs.scan_hex_u32");

        const char *s_fp = "-3.141592653589793";
        r = call_w64(22, "prs.scan_f64_bits", (uint64_t)s_fp, (uint64_t)(s_fp + strlen(s_fp)), 0, 0, 0);
        double dval = 0.0;
        memcpy(&dval, &r.rdx, sizeof(dval));
        CHECK((const char *)r.rax == s_fp + strlen(s_fp) && fabs(dval + 3.141592653589793) < 1e-15, "prs.scan_f64_bits");
        printf("PASS [win64_x64]: parse skip_ws/tok_eq/scan_u64/scan_i64/scan_hex_u32/scan_f64_bits + callee-saved preservation\n");
    }

    // ---- 4. JSON validate, DOM parse (5th stack arg!), object_get, as_i64, as_f64_bits, writer ----
    {
        const char *doc_str = "{\"name\":\"sapphire\",\"year\":2026,\"pi\":-3.5,\"ok\":true}";
        size_t doc_len = strlen(doc_str);
        Win64Result vr = call_w64(23, "json.validate", (uint64_t)doc_str, doc_len, 0, 0, 0);
        CHECK(vr.rax == 1, "json.validate ok");

        uint8_t doc[32];
        uint8_t toks[64 * 24];
        Win64Result pr = call_w64(24, "json.parse", (uint64_t)doc_str, doc_len,
                                  (uint64_t)toks, 64, (uint64_t)doc);
        CHECK(pr.rax > 0, "json.parse ok");

        Win64Result k_yr = call_w64(25, "json.object_get", (uint64_t)doc, 0, (uint64_t)"year", 0, 0);
        CHECK((int64_t)k_yr.rax > 0, "json.object_get year");
        Win64Result v_yr = call_w64(26, "json.as_i64", (uint64_t)doc, k_yr.rax, 0, 0, 0);
        CHECK(v_yr.rax == 1 && (int64_t)v_yr.rdx == 2026, "json.as_i64 == 2026");

        Win64Result k_pi = call_w64(25, "json.object_get", (uint64_t)doc, 0, (uint64_t)"pi", 0, 0);
        CHECK((int64_t)k_pi.rax > 0, "json.object_get pi");
        Win64Result v_pi = call_w64(27, "json.as_f64_bits", (uint64_t)doc, k_pi.rax, 0, 0, 0);
        double pi_val = 0.0;
        memcpy(&pi_val, &v_pi.rax, sizeof(pi_val));
        CHECK(v_pi.rdx == 1 && pi_val == -3.5, "json.as_f64_bits == -3.5");

        uint8_t w[32], wbuf[64];
        call_w64(28, "json.writer_init", (uint64_t)w, (uint64_t)wbuf, sizeof(wbuf), 0, 0);
        Win64Result ws = call_w64(29, "json.writer_string", (uint64_t)w, (uint64_t)"a\"b\nc", 5, 0, 0);
        CHECK(ws.rax == 1, "json.writer_string ok");
        uint64_t wlen = *(uint64_t *)(w + 8);
        CHECK(wlen == 9 && memcmp(wbuf, "\"a\\\"b\\nc\"", 9) == 0, "json.writer_string escaped output");
        printf("PASS [win64_x64]: json validate/parse/object_get/as_i64/as_f64_bits/writer_string + callee-saved preservation\n");
    }

    // ---- 5. Huffman canonical build + compress_bytes (5 args) + decompress_bytes (6 args!) ----
    {
        uint8_t tbl[2160];
        uint8_t lens[256];
        memset(lens, 0, sizeof(lens));
        // Simple valid Kraft-sum-1 canonical code over 4 symbols ('A'=65, 'B'=66, 'C'=67, 'D'=68)
        lens['A'] = 1;
        lens['B'] = 2;
        lens['C'] = 3;
        lens['D'] = 3;
        Win64Result ok = call_w64(30, "huff.build_canonical", (uint64_t)lens, 256, (uint64_t)tbl, 0, 0);
        CHECK(ok.rax == 1, "huff.build_canonical ok");

        const char *msg = "AABACDAABBCDAADABACDAABACDA";
        size_t mlen = strlen(msg);
        uint8_t comp[128], out[128];
        Win64Result cr = call_w64(31, "huff.compress_bytes", (uint64_t)tbl, (uint64_t)msg, mlen,
                                  (uint64_t)comp, sizeof(comp));
        CHECK((int64_t)cr.rax > 0 && (size_t)cr.rax < mlen, "huff.compress_bytes ok & compressed");

        Win64Result dr = call_w64_6(32, "huff.decompress_bytes", (uint64_t)tbl, (uint64_t)comp, cr.rax,
                                    (uint64_t)out, sizeof(out), mlen);
        CHECK((int64_t)dr.rax == (int64_t)mlen && memcmp(msg, out, mlen) == 0, "huff.decompress_bytes round-trip");
        printf("PASS [win64_x64]: huffman build_canonical/compress_bytes/decompress_bytes (%zuB -> %lldB) + callee-saved preservation\n",
               mlen, (long long)cr.rax);
    }

    // ---- 6. Gzip compress + decompress (exercises 8 KiB & 32 KiB 4 KiB guard-page stack probes!) + scratch overloads ----
    {
        uint8_t src[1024], gz[2048], out[1024];
        for (int i = 0; i < 1024; i++) {
            src[i] = (uint8_t)("SapphireWin64GzipStackProbeTest! "[i % 33]);
        }
        Win64Result cr = call_w64(33, "gzip.compress", (uint64_t)src, sizeof(src),
                                  (uint64_t)gz, sizeof(gz), 0);
        CHECK((int64_t)cr.rax > 18 && (size_t)cr.rax < sizeof(src), "gzip.compress ok & compressed");

        Win64Result dr = call_w64(34, "gzip.decompress", (uint64_t)gz, cr.rax,
                                  (uint64_t)out, sizeof(out), 0);
        CHECK((int64_t)dr.rax == (int64_t)sizeof(src) && memcmp(src, out, sizeof(src)) == 0,
              "gzip.decompress stack-probed round-trip");

        // Also test caller-owned 1-arg scratch descriptor overloads on win64_x64!
        struct {
            const void *src; size_t src_len; void *dst; size_t dst_cap; void *scratch; uint8_t os_byte; uint8_t p0; uint16_t p1; uint32_t p2;
        } copts;
        struct {
            const void *src; size_t src_len; void *dst; size_t dst_cap; void *win32k; uint32_t max_ratio; uint32_t pad;
        } dopts;
        uint8_t *enc_sc = calloc(1, 8192);
        uint8_t *win32k = calloc(1, 32768);
        CHECK(enc_sc && win32k, "alloc gzip scratch");
        memset(&copts, 0, sizeof(copts));
        copts.src = src; copts.src_len = sizeof(src); copts.dst = gz; copts.dst_cap = sizeof(gz);
        copts.scratch = enc_sc; copts.os_byte = 3;
        Win64Result csr = call_w64(35, "gzip.compress_scratch", (uint64_t)&copts, 0, 0, 0, 0);
        CHECK((int64_t)csr.rax > 18, "gzip.compress_scratch ok");

        memset(out, 0, sizeof(out));
        memset(&dopts, 0, sizeof(dopts));
        dopts.src = gz; dopts.src_len = csr.rax; dopts.dst = out; dopts.dst_cap = sizeof(out);
        dopts.win32k = win32k; dopts.max_ratio = 100;
        Win64Result dsr = call_w64(36, "gzip.decompress_scratch", (uint64_t)&dopts, 0, 0, 0, 0);
        CHECK((int64_t)dsr.rax == (int64_t)sizeof(src) && memcmp(src, out, sizeof(src)) == 0,
              "gzip.decompress_scratch round-trip");
        free(enc_sc);
        free(win32k);
        printf("PASS [win64_x64]: gzip compress/decompress (8KiB & 32KiB stack-probed, 1024B -> %lldB) + compress_scratch/decompress_scratch + callee-saved preservation\n",
               (long long)cr.rax);
    }

    // ---- 7. std/enc/codec.hydro (hex, base64, utf8 — win64_x64 4-arg ABI + callee-saved preservation) ----
    {
        const uint8_t raw[] = {0xde, 0xad, 0xbe, 0xef, 0x01};
        char hex[32], b64[32];
        uint8_t dec[32];
        Win64Result r = call_w64(37, "codec.hex_encode", (uint64_t)raw, sizeof(raw), (uint64_t)hex, sizeof(hex), 0);
        CHECK(r.rdx == 1 && r.rax == 10 && memcmp(hex, "deadbeef01", 10) == 0, "codec.hex_encode");
        r = call_w64(38, "codec.hex_decode", (uint64_t)hex, 10, (uint64_t)dec, sizeof(dec), 0);
        CHECK(r.rdx == 1 && r.rax == sizeof(raw) && memcmp(dec, raw, sizeof(raw)) == 0, "codec.hex_decode");

        const char *msg = "Sapphire!";
        r = call_w64(39, "codec.base64_encode", (uint64_t)msg, 9, (uint64_t)b64, sizeof(b64), 0);
        CHECK(r.rdx == 1 && r.rax == 12 && memcmp(b64, "U2FwcGhpcmUh", 12) == 0, "codec.base64_encode");
        memset(dec, 0, sizeof(dec));
        r = call_w64(40, "codec.base64_decode", (uint64_t)b64, 12, (uint64_t)dec, sizeof(dec), 0);
        CHECK(r.rdx == 1 && r.rax == 9 && memcmp(dec, msg, 9) == 0, "codec.base64_decode");

        // 1-, 2-, 3-, 4-byte UTF-8 sequence: "A" + U+00E9 + U+20AC + U+1F600
        const uint8_t u8_ok[] = {0x41, 0xC3, 0xA9, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x98, 0x80};
        r = call_w64(42, "codec.utf8_validate", (uint64_t)u8_ok, sizeof(u8_ok), 0, 0, 0);
        CHECK(r.rax == 1, "codec.utf8_validate ok");
        r = call_w64(41, "codec.utf8_decode_next", (uint64_t)(u8_ok + 6), 4, 0, 0, 0);
        CHECK(r.rax == 0x1F600 && r.rdx == 4, "codec.utf8_decode_next 4-byte");
        const uint8_t u8_bad[] = {0xED, 0xA0, 0x80}; // surrogate rejected
        r = call_w64(42, "codec.utf8_validate", (uint64_t)u8_bad, sizeof(u8_bad), 0, 0, 0);
        CHECK(r.rax == 0, "codec.utf8_validate rejects surrogate");
        printf("PASS [win64_x64]: codec hex/base64/utf8 round-trip + surrogate rejection + callee-saved preservation\n");
    }

    printf("ALL WIN64_X64 MACHINE-CODE TRAMPOLINE TESTS PASSED!\n");
    return 0;
}
EOF

cc -O2 -Wall -Wextra "$TMP/trampoline.c" -lm -o "$TMP/trampoline"
"$TMP/trampoline" "$TMP/win64_blob.bin"

echo "=== 4. Gzip Caller-Owned Scratch Descriptor Overload Round-Trip (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_gzip_scratch.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/deflate.hydro" as deflate
import "std/hash/crc32.hydro" as crc32
import "std/compress/gzip.hydro" as gzip

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss_base + 49152)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame locals(copts: u8[48], dopts: u8[48]), align 16
			// Fill GzipCompressOpts
			addr.near @t0, _sample_data
			mem64[stack + frame.copts + gzip.GzipCompressOpts.src] = t0
			t0 = 225
			mem64[stack + frame.copts + gzip.GzipCompressOpts.src_len] = t0
			addr.near @t0, _bss_base
			mem64[stack + frame.copts + gzip.GzipCompressOpts.dst] = t0
			t0 = 4096
			mem64[stack + frame.copts + gzip.GzipCompressOpts.dst_cap] = t0
			addr.near @t0, _bss_base
			movi @t1, 8192
			t0 += t1
			mem64[stack + frame.copts + gzip.GzipCompressOpts.scratch] = t0
			t0 = 3
			mem8[stack + frame.copts + gzip.GzipCompressOpts.os_byte] = t0:32
			addr_stack @a0, frame.copts
			invoke gzip.compress_scratch
			if r0 <=s 0 then
				a0 = 1
				sys_trap sys.SYS_EXIT
			end

			// Fill GzipDecompressOpts
			addr.near @t0, _bss_base
			mem64[stack + frame.dopts + gzip.GzipDecompressOpts.src] = t0
			mem64[stack + frame.dopts + gzip.GzipDecompressOpts.src_len] = r0
			addr.near @t0, _bss_base
			movi @t1, 4096
			t0 += t1
			mem64[stack + frame.dopts + gzip.GzipDecompressOpts.dst] = t0
			t0 = 4096
			mem64[stack + frame.dopts + gzip.GzipDecompressOpts.dst_cap] = t0
			addr.near @t0, _bss_base
			movi @t1, 16384
			t0 += t1
			mem64[stack + frame.dopts + gzip.GzipDecompressOpts.win32k] = t0
			t0 = 100
			mem32[stack + frame.dopts + gzip.GzipDecompressOpts.max_ratio] = t0:32
			addr_stack @a0, frame.dopts
			invoke gzip.decompress_scratch
			t0 = 225
			if r0 ~= t0 then
				a0 = 2
				sys_trap sys.SYS_EXIT
			end

			// Verify byte-for-byte identity
			addr.near @a1, _sample_data
			addr.near @a2, _bss_base
			movi @t1, 4096
			a2 += t1
			t1 = 0
			while t1 <u t0 do
				a0 = mem8[a1 + t1]
				r0 = mem8[a2 + t1]
				if a0 ~= r0 then
					a0 = 3
					sys_trap sys.SYS_EXIT
				end
				t1 += 1
			end
		end
		a0 = 0
		sys_trap sys.SYS_EXIT
	end

_sample_data:
	byte "Sapphire GZIP scratch descriptor overload round-trip verification payload! "
	byte "Sapphire GZIP scratch descriptor overload round-trip verification payload! "
	byte "Sapphire GZIP scratch descriptor overload round-trip verification payload! "
_sample_end:
end

emit text
emit deflate.rodata
emit deflate.text
emit crc32.rodata
emit crc32.text
emit gzip.text
_text_end:
align 4096
_bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_gzip_scratch.asm" -o "$TMP/test_gzip_scratch_x64"
chmod +x "$TMP/test_gzip_scratch_x64"
run_x64 "$TMP/test_gzip_scratch_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_gzip_scratch.asm" -o "$TMP/test_gzip_scratch_a64"
chmod +x "$TMP/test_gzip_scratch_a64"
run_a64 "$TMP/test_gzip_scratch_a64"
echo "PASS: gzip.compress_scratch & gzip.decompress_scratch round-trip verified on sysv_x64 & aapcs64!"

echo "ALL TESTS PASSED: tests/test_std_win64_codecs.sh"
