#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 0 & Import-Only Zero-Byte Guarantee (AArch64 + x86-64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/arch/x86_64.asm" as ax64
import "std/arch/aarch64.asm" as aa64
import "std/types.asm" as types
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/math.asm" as math
import "std/arena.asm" as arena
import "std/fmt.asm" as fmt
import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/os/linux.asm" as linux
EOF

for arch in aarch64 x86; do
    ./bootstrap/kyogre as --arch "$arch" -I . "$TMP/import_only.asm" -o "$TMP/imp_${arch}_c.bin"
    ./kyogre as --arch "$arch" -I . "$TMP/import_only.asm" -o "$TMP/imp_${arch}_sh.bin"
    sz_c=$(wc -c < "$TMP/imp_${arch}_c.bin")
    sz_sh=$(wc -c < "$TMP/imp_${arch}_sh.bin")
    if [ "$sz_c" -ne 0 ] || [ "$sz_sh" -ne 0 ]; then
        echo "FAIL: import-only emitted bytes on $arch (c=$sz_c, sh=$sz_sh)"; exit 1
    fi
done
echo "PASS: Importing all std/ modules emits 0 bytes on both aarch64 and x86-64!"

echo "=== 2. Full std/ Dual-Arch C17 vs Self-Host Parity & kyogre advise ==="
cat > "$TMP/emit_all.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/types.asm" as types
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/math.asm" as math
import "std/arena.asm" as arena
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux

if_arch x86
    bits 64
end
org 0x400000

emit mem.text
emit str.text
emit math.text
emit arena.text
emit fmt.text
emit linux.text
EOF

for arch in aarch64 x86; do
    ./bootstrap/kyogre as --arch "$arch" -I . "$TMP/emit_all.asm" -o "$TMP/all_${arch}_c.bin"
    ./kyogre as --arch "$arch" -I . "$TMP/emit_all.asm" -o "$TMP/all_${arch}_sh.bin"
    cmp "$TMP/all_${arch}_c.bin" "$TMP/all_${arch}_sh.bin"
    adv_out=$(./bootstrap/kyogre advise --arch "$arch" -I . "$TMP/emit_all.asm")
    if [ -n "$adv_out" ]; then
        echo "FAIL: kyogre advise reported findings on std/ ($arch):"
        echo "$adv_out"
        exit 1
    fi
    ct_out=$(./bootstrap/kyogre advise --arch "$arch" --contracts -I . "$TMP/emit_all.asm")
    proven_cnt=$(printf '%s\n' "$ct_out" | grep -c '^\[PROVEN' || true)
    if [ "$proven_cnt" -ne 37 ] || printf '%s\n' "$ct_out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: expected all 37 std/ contracts PROVEN on $arch (got proven=$proven_cnt):"
        echo "$ct_out"
        exit 1
    fi
done
echo "PASS: All std/ regions match C17 vs selfhost byte-for-byte, 0 advise findings, and all 37/37 contracts PROVEN on both aarch64 & x86-64!"

echo "=== 3. Native AArch64 Executable Runtime Test (Layers 0, 1, 2) ==="
cat > "$TMP/std_runtime.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/types.asm" as types
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/math.asm" as math
import "std/arena.asm" as arena
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux

bits 64
org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_AARCH64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

align 4
fail_exit:
    // x0 = failure code (1..99)
    b linux.exit

_start:
    // Allocate 64 KiB RW scratch via linux.mmap_anon
    mov x0, 65536
    mov x1, sys.PROT_READ | sys.PROT_WRITE
    bl linux.mmap_anon
    cmp x0, 0
    b.gt .mmap_ok
    mov x0, 1
    b fail_exit
.mmap_ok:
    mov x19, x0                 // base scratch buffer

    // ---- Test std/mem ----
    // mem.set + mem.copy + mem.eq + mem.cmp + mem.zero
    mov x0, x19
    mov x1, 'A'
    mov x2, 19
    bl mem.set
    cmp x0, x19
    b.eq .m1
    mov x0, 2
    b fail_exit
.m1:
    add x20, x19, 64            // dst2
    mov x0, x20
    mov x1, x19
    mov x2, 19
    bl mem.copy
    mov x0, x19
    mov x1, x20
    mov x2, 19
    bl mem.eq
    cmp x0, 1
    b.eq .m2
    mov x0, 3
    b fail_exit
.m2:
    mov w1, 'B'
    strb w1, [x20, 18]
    mov x0, x19
    mov x1, x20
    mov x2, 19
    bl mem.cmp
    cmn x0, 1
    b.eq .m3
    mov x0, 4
    b fail_exit
.m3:
    mov x0, x20
    mov x1, 19
    bl mem.zero
    ldrb w1, [x20, 18]
    cbz w1, .m4
    mov x0, 5
    b fail_exit
.m4:

    // ---- Test std/str ----
    adr x0, s_hello
    bl str.len
    cmp x0, 5
    b.eq .s1
    mov x0, 10
    b fail_exit
.s1:
    adr x0, s_hello
    adr x1, s_hello2
    bl str.eq
    cmp x0, 1
    b.eq .s2
    mov x0, 11
    b fail_exit
.s2:
    adr x0, s_hello
    adr x1, s_world
    bl str.cmp
    cmp x0, 0
    b.lt .s3
    mov x0, 12
    b fail_exit
.s3:
    adr x0, s_hello
    mov x1, 5
    mov x2, 'l'
    bl str.find_byte
    cmp x1, 1
    b.ne .s4_fail
    cmp x0, 2
    b.eq .s4
.s4_fail:
    mov x0, 13
    b fail_exit
.s4:
    adr x0, s_hello
    mov x1, 5
    mov x2, 'z'
    bl str.find_byte
    cbnz x1, .s5_fail
    cbz x0, .s5
.s5_fail:
    mov x0, 14
    b fail_exit
.s5:
    adr x0, s_hello
    mov x1, 5
    adr x2, s_hello2
    mov x3, 5
    bl str.span_eq
    cmp x0, 1
    b.eq .s6
    mov x0, 15
    b fail_exit
.s6:

    // ---- Test std/math ----
    mov x0, 0
    bl math.is_pow2
    cbz x0, .mt1
    mov x0, 20
    b fail_exit
.mt1:
    mov x0, 64
    bl math.is_pow2
    cmp x0, 1
    b.eq .mt2
    mov x0, 21
    b fail_exit
.mt2:
    mov x0, 0
    bl math.clz_u64
    cmp x0, 64
    b.eq .mt3
    mov x0, 22
    b fail_exit
.mt3:
    mov x0, 8
    bl math.ctz_u64
    cmp x0, 3
    b.eq .mt4
    mov x0, 23
    b fail_exit
.mt4:
    mov x0, 17
    mov x1, 16
    bl math.align_up
    cmp x1, 1
    b.ne .mt5_fail
    cmp x0, 32
    b.eq .mt5
.mt5_fail:
    mov x0, 24
    b fail_exit
.mt5:
    // align_up overflow must fail cleanly with (0, 0)
    mov x0, -1
    mov x1, 16
    bl math.align_up
    cbnz x1, .mt6_fail
    cbz x0, .mt6
.mt6_fail:
    mov x0, 25
    b fail_exit
.mt6:
    mov x0, 17
    mov x1, 3
    bl math.align_down
    cbnz x1, .mt7_fail
    cbz x0, .mt7
.mt7_fail:
    mov x0, 26
    b fail_exit
.mt7:

    // ---- Test std/arena ----
    add x21, x19, 256           // Arena header
    add x22, x19, 512           // Arena backing (128 bytes)
    mov x0, x21
    mov x1, x22
    mov x2, 128
    bl arena.init
    mov x0, x21
    bl arena.remaining
    cmp x0, 128
    b.eq .ar1
    mov x0, 30
    b fail_exit
.ar1:
    mov x0, x21
    mov x1, 13
    mov x2, 16
    bl arena.alloc
    cmp x1, 1
    b.ne .ar2_fail
    cmp x0, x22
    b.eq .ar2
.ar2_fail:
    mov x0, 31
    b fail_exit
.ar2:
    // Second alloc with align 16 must start at base + 16
    mov x0, x21
    mov x1, 32
    mov x2, 16
    bl arena.alloc
    cmp x1, 1
    b.ne .ar3_fail
    add x2, x22, 16
    cmp x0, x2
    b.eq .ar3
.ar3_fail:
    mov x0, 32
    b fail_exit
.ar3:
    // OOM alloc must return (0, 0) and preserve cursor
    mov x0, x21
    mov x1, 200
    mov x2, 8
    bl arena.alloc
    cbnz x1, .ar4_fail
    cbnz x0, .ar4_fail
    mov x0, x21
    bl arena.remaining
    cmp x0, 80                  // 128 - (16 + 32)
    b.eq .ar4
.ar4_fail:
    mov x0, 33
    b fail_exit
.ar4:
    mov x0, x21
    bl arena.reset
    mov x0, x21
    bl arena.remaining
    cmp x0, 128
    b.eq .ar5
    mov x0, 34
    b fail_exit
.ar5:

    // ---- Test std/fmt ----
    add x23, x19, 1024          // fmt buffer
    // u64_dec(0) -> "0"
    mov x0, x23
    mov x1, 32
    mov x2, 0
    bl fmt.u64_dec
    cmp x1, 1
    b.ne .f1_fail
    cmp x0, 1
    b.ne .f1_fail
    ldrb w2, [x23]
    cmp w2, '0'
    b.eq .f1
.f1_fail:
    mov x0, 40
    b fail_exit
.f1:
    // i64_dec(INT64_MIN) -> "-9223372036854775808" (20 bytes)
    mov x0, x23
    mov x1, 32
    mov x2, 0x8000000000000000
    bl fmt.i64_dec
    cmp x1, 1
    b.ne .f2_fail
    cmp x0, 20
    b.ne .f2_fail
    mov x0, x23
    mov x1, 20
    adr x2, s_i64min
    mov x3, 20
    bl str.span_eq
    cmp x0, 1
    b.eq .f2
.f2_fail:
    mov x0, 41
    b fail_exit
.f2:
    // parse_i64("-9223372036854775808") -> INT64_MIN, ok=1
    adr x0, s_i64min
    mov x1, 20
    bl fmt.parse_i64
    cmp x1, 1
    b.ne .f3_fail
    mov x2, 0x8000000000000000
    cmp x0, x2
    b.eq .f3
.f3_fail:
    mov x0, 42
    b fail_exit
.f3:
    // parse_i64("-9223372036854775809") -> (0, 0) overflow!
    adr x0, s_i64min_ovf
    mov x1, 20
    bl fmt.parse_i64
    cbnz x1, .f4_fail
    cbz x0, .f4
.f4_fail:
    mov x0, 43
    b fail_exit
.f4:
    // parse_u64("18446744073709551615") -> UINT64_MAX, ok=1
    adr x0, s_u64max
    mov x1, 20
    bl fmt.parse_u64
    cmp x1, 1
    b.ne .f5_fail
    cmn x0, 1
    b.eq .f5
.f5_fail:
    mov x0, 44
    b fail_exit
.f5:
    // parse_u64("18446744073709551616") -> (0, 0) overflow!
    adr x0, s_u64ovf
    mov x1, 20
    bl fmt.parse_u64
    cbnz x1, .f6_fail
    cbz x0, .f6
.f6_fail:
    mov x0, 45
    b fail_exit
.f6:
    // u64_hex(0xdeadbeef) -> "deadbeef"
    mov x0, x23
    mov x1, 32
    movz x2, 0xbeef
    movk x2, 0xdead, lsl 16
    bl fmt.u64_hex
    cmp x1, 1
    b.ne .f7_fail
    cmp x0, 8
    b.ne .f7_fail
    mov x0, x23
    mov x1, 8
    adr x2, s_hex
    mov x3, 8
    bl str.span_eq
    cmp x0, 1
    b.eq .f7
.f7_fail:
    mov x0, 46
    b fail_exit
.f7:
    // u64_dec buffer too small -> (0, 0)
    mov x0, x23
    mov x1, 2
    mov x2, 100
    bl fmt.u64_dec
    cbnz x1, .f8_fail
    cbz x0, .f8
.f8_fail:
    mov x0, 47
    b fail_exit
.f8:

    // ---- Test std/os/linux ----
    bl linux.getpid
    cmp x0, 0
    b.gt .os1
    mov x0, 50
    b fail_exit
.os1:
    // ioctl on invalid fd (-1) with TCGETS (0x5401) must return -EBADF
    // (Use a known Linux ioctl number so qemu-aarch64 user-mode forwards it to the kernel.)
    mov x0, -1
    mov x1, 0x5401
    mov x2, 0
    bl linux.ioctl
    cmn x0, sys.EBADF
    b.eq .os1b
    mov x0, 53
    b fail_exit
.os1b:
    // full 6-arg mmap (anonymous) + munmap
    mov x0, 0
    mov x1, 4096
    mov x2, sys.PROT_READ | sys.PROT_WRITE
    mov x3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
    mov x4, -1
    mov x5, 0
    bl linux.mmap
    cmp x0, 0
    b.gt .os1c
    mov x0, 54
    b fail_exit
.os1c:
    mov x1, 4096
    bl linux.munmap
    cbz x0, .os1d
    mov x0, 55
    b fail_exit
.os1d:
    mov x0, x19
    mov x1, 65536
    bl linux.munmap
    cbz x0, .os2
    mov x0, 51
    b fail_exit
.os2:
    mov x0, sys.STDOUT
    adr x1, s_ok
    mov x2, 7
    bl linux.write_all
    cmp x0, 7
    b.eq .os3
    mov x0, 52
    b fail_exit
.os3:
    mov x0, 0
    b linux.exit

emit mem.text
emit str.text
emit math.text
emit arena.text
emit fmt.text
emit linux.text

s_hello:      byte "hello", 0
s_hello2:     byte "hello", 0
s_world:      byte "world", 0
s_i64min:     byte "-9223372036854775808"
s_i64min_ovf: byte "-9223372036854775809"
s_u64max:     byte "18446744073709551615"
s_u64ovf:     byte "18446744073709551616"
s_hex:        byte "deadbeef"
s_ok:         byte "STD_OK\n"

file_end:
EOF

./bootstrap/kyogre as --arch aarch64 -I . "$TMP/std_runtime.asm" -o "$TMP/std_rt_c"
./kyogre as --arch aarch64 -I . "$TMP/std_runtime.asm" -o "$TMP/std_rt_sh"
cmp "$TMP/std_rt_c" "$TMP/std_rt_sh"
chmod +x "$TMP/std_rt_sh"
out=$(run_a64 "$TMP/std_rt_sh")
if [ "$out" != "STD_OK" ]; then
    echo "FAIL: std_runtime output was '$out' (expected 'STD_OK')"; exit 1
fi
echo "PASS: Native AArch64 std/ runtime binary executed cleanly (all mem/str/math/arena/fmt/linux checks passed)!"

echo "=== 4. Layer Dependency Hierarchy & x86-64 Disassembly Verification ==="
# Layer 0 must have zero import/include dependencies
if grep -rnE '^\s*(import|include)\b' std/abi/ std/arch/ std/types.asm; then
    echo "FAIL: Layer 0 module must not import or include other files"; exit 1
fi
# Layer 1 must have zero OS/Linux dependencies (genuinely freestanding)
if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/mem.asm std/str.asm std/math.asm std/arena.asm std/fmt.asm std/parse.asm std/json.asm; then
    echo "FAIL: Layer 1 module must be genuinely freestanding (no OS/syscall references)"; exit 1
fi
# Disassemble full x86-64 std/ output cleanly via kyogre dis
./bootstrap/kyogre dis --arch x86 --bits 64 --org 0x400000 "$TMP/all_x86_c.bin" > "$TMP/all_x86.dis"
if grep -q 'db 0x' "$TMP/all_x86.dis"; then
    echo "FAIL: x86-64 std/ disassembly contained undecoded bytes"; exit 1
fi
echo "PASS: Layer 0/1 freestanding boundaries enforced and x86-64 std/ disassembles cleanly!"

if [ "$A64_CAN_RUN" = "1" ]; then
    echo "=== 5. Freestanding std/parse.asm & std/json.asm (RFC 8259) Contracts & Native Tests ==="
    # 5a. Pure-scalar region check (zero asimd requirement when text_fp is not emitted)
    cat > "$TMP/pj_scalar.asm" <<'EOF'
import "std/parse.asm" as prs
import "std/json.asm" as json
org 0x400000
emit prs.text
emit json.text
EOF
    ./kyogre advise --arch aarch64 --contracts -I . "$TMP/pj_scalar.asm" > "$TMP/pj_sc_sh.txt"
    ./bootstrap/kyogre advise --arch aarch64 --contracts -I . "$TMP/pj_scalar.asm" > "$TMP/pj_sc_c17.txt"
    cmp "$TMP/pj_sc_c17.txt" "$TMP/pj_sc_sh.txt"
    test "$(grep -c '^\[PROVEN  \]' "$TMP/pj_sc_sh.txt")" -eq 40
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/pj_sc_sh.txt"
    test -z "$(./kyogre advise --arch aarch64 -I . "$TMP/pj_scalar.asm")"

    # 5b. Full parse + json (scalar + fp) contract parity & native AArch64 unit/fuzz tests
    cat > "$TMP/pj_adv.asm" <<'EOF'
import "std/parse.asm" as prs
import "std/json.asm" as json
org 0x400000
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
EOF
    ./kyogre advise --arch aarch64 --contracts -I . "$TMP/pj_adv.asm" > "$TMP/pj_ct_sh.txt"
    ./bootstrap/kyogre advise --arch aarch64 --contracts -I . "$TMP/pj_adv.asm" > "$TMP/pj_ct_c17.txt"
    cmp "$TMP/pj_ct_c17.txt" "$TMP/pj_ct_sh.txt"
    test "$(grep -c '^\[PROVEN  \]' "$TMP/pj_ct_sh.txt")" -eq 48
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/pj_ct_sh.txt"
    test -z "$(./kyogre advise --arch aarch64 -I . "$TMP/pj_adv.asm")"

    cat > "$TMP/pj_wrap.asm" <<'EOF'
import "std/parse.asm" as prs
import "std/json.asm" as json

export k_skip_ws
export k_skip_hws_req
export k_tok_eq
export k_scan_u32
export k_scan_u64
export k_scan_i64
export k_scan_hex_u32
export k_scan_f64
export k_scan_f32

export k_json_validate
export k_json_skip_value
export k_json_scan_string
export k_json_str_eq_cstr
export k_json_unescape_span
export k_json_unescape_str
export k_json_obj_begin
export k_json_obj_key
export k_json_obj_step
export k_json_arr_begin
export k_json_arr_step
export k_json_read_i64
export k_json_read_u32
export k_json_read_bool
export k_json_read_f32_arr
export k_json_parse
export k_json_first_child
export k_json_next
export k_json_obj_get
export k_json_arr_get
export k_json_tok_eq
export k_json_as_i64
export k_json_as_u32
export k_json_as_bool
export k_json_as_f64_out
export k_json_as_f32_out
export k_json_as_f32_arr
export k_jw_init
export k_jw_raw
export k_jw_str
export k_jw_i64
export k_jw_u64
export k_jw_bool
export k_jw_null

region text, requires=asimd, alloc, exec, align=16
k_skip_ws:            b prs.skip_ws
k_skip_hws_req:       b prs.skip_hws_req
k_tok_eq:             b prs.tok_eq
k_scan_u32:           b prs.scan_u32
k_scan_u64:           b prs.scan_u64
k_scan_i64:           b prs.scan_i64
k_scan_hex_u32:       b prs.scan_hex_u32
k_scan_f64:           b prs.scan_f64
k_scan_f32:           b prs.scan_f32
k_json_validate:      b json.json_validate
k_json_skip_value:    b json.json_skip_value
k_json_scan_string:   b json.json_scan_string
k_json_str_eq_cstr:   b json.json_str_eq_cstr
k_json_unescape_span: b json.json_unescape_span
k_json_unescape_str:  b json.json_unescape_str
k_json_obj_begin:     b json.json_obj_begin
k_json_obj_key:       b json.json_obj_key
k_json_obj_step:      b json.json_obj_step
k_json_arr_begin:     b json.json_arr_begin
k_json_arr_step:      b json.json_arr_step
k_json_read_i64:      b json.json_read_i64
k_json_read_u32:      b json.json_read_u32
k_json_read_bool:     b json.json_read_bool
k_json_read_f32_arr:  b json.json_read_f32_array
k_json_parse:         b json.json_parse
k_json_first_child:   b json.json_first_child
k_json_next:          b json.json_next
k_json_obj_get:       b json.json_obj_get
k_json_arr_get:       b json.json_arr_get
k_json_tok_eq:        b json.json_tok_str_eq
k_json_as_i64:        b json.json_as_i64
k_json_as_u32:        b json.json_as_u32
k_json_as_bool:       b json.json_as_bool
k_json_as_f64_out:
    frame save x30, x19 align 16
        mov x19, x2
        bl json.json_as_f64
        cbz x0, .d
        str d0, [x19]
    .d:
    end
    ret
k_json_as_f32_out:
    frame save x30, x19 align 16
        mov x19, x2
        bl json.json_as_f32
        cbz x0, .d
        str s0, [x19]
    .d:
    end
    ret
k_json_as_f32_arr:    b json.json_as_f32_array
k_jw_init:            b json.json_w_init
k_jw_raw:             b json.json_w_raw
k_jw_str:             b json.json_w_string
k_jw_i64:             b json.json_w_i64
k_jw_u64:             b json.json_w_u64
k_jw_bool:            b json.json_w_bool
k_jw_null:            b json.json_w_null
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
end
EOF
    ./kyogre as --arch aarch64 --format elf64-obj -I . "$TMP/pj_wrap.asm" -o "$TMP/pj_sh.o"
    ./bootstrap/kyogre as --arch aarch64 --format elf64-obj -I . "$TMP/pj_wrap.asm" -o "$TMP/pj_c17.o"
    cmp "$TMP/pj_c17.o" "$TMP/pj_sh.o"

    cat > "$TMP/pj_test.c" <<'EOF'
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { const char *next; uint64_t val; } scan_u64_t;
typedef struct { const char *next; int64_t  val; } scan_i64_t;
typedef struct { const char *next; uint32_t val; } scan_u32_t;
typedef struct { uint64_t ok; uint64_t val; } ok_u64_t;
typedef struct { uint64_t ok; int64_t  val; } ok_i64_t;
typedef struct { uint64_t ok; uint32_t val; } ok_u32_t;
typedef struct { uint8_t kind, flags; uint16_t pad0; int32_t parent; uint32_t start, end_off, size; int32_t next_sib; } JsonToken;
typedef struct { const char *src; uint64_t len; JsonToken *tokens; uint32_t count, cap; } JsonDoc;
typedef struct { uint8_t *buf; uint64_t len, cap; uint32_t err, pad0; } JsonWriter;

extern scan_u32_t k_scan_u32(const char*, const char*);
extern scan_u64_t k_scan_u64(const char*, const char*);
extern scan_i64_t k_scan_i64(const char*, const char*);
extern scan_u32_t k_scan_hex_u32(const char*, const char*, uint64_t);
extern uint64_t   k_json_validate(const char*, uint64_t);
extern int64_t    k_json_unescape_span(const char*, const char*, uint8_t*, uint64_t);
extern int64_t    k_json_unescape_str(const JsonDoc*, uint32_t, uint8_t*, uint64_t);
extern uint64_t   k_json_parse(const char*, uint64_t, JsonToken*, uint64_t, JsonDoc*);
extern int64_t    k_json_first_child(const JsonDoc*, uint32_t);
extern int64_t    k_json_next(const JsonDoc*, uint32_t);
extern int64_t    k_json_obj_get(const JsonDoc*, uint32_t, const char*);
extern int64_t    k_json_arr_get(const JsonDoc*, uint32_t, uint32_t);
extern uint64_t   k_json_tok_eq(const JsonDoc*, uint32_t, const char*);
extern ok_i64_t   k_json_as_i64(const JsonDoc*, uint32_t);
extern ok_u32_t   k_json_as_u32(const JsonDoc*, uint32_t);
extern ok_u32_t   k_json_as_bool(const JsonDoc*, uint32_t);
extern uint64_t   k_json_as_f64_out(const JsonDoc*, uint32_t, double*);
extern uint64_t   k_json_as_f32_out(const JsonDoc*, uint32_t, float*);
extern int64_t    k_json_as_f32_arr(const JsonDoc*, uint32_t, float*, uint64_t, uint64_t);
extern void       k_jw_init(JsonWriter*, void*, uint64_t);
extern uint64_t   k_jw_raw(JsonWriter*, const char*, uint64_t);
extern uint64_t   k_jw_str(JsonWriter*, const char*, uint64_t);
extern uint64_t   k_jw_i64(JsonWriter*, int64_t);
extern uint64_t   k_jw_u64(JsonWriter*, uint64_t);
extern uint64_t   k_jw_bool(JsonWriter*, uint64_t);
extern uint64_t   k_jw_null(JsonWriter*);

int main(void) {
    /* 1. std/parse integer & hex scanning */
    const char *s1 = "4294967295";
    scan_u32_t r32 = k_scan_u32(s1, s1 + strlen(s1));
    assert(r32.next == s1 + 10 && r32.val == 4294967295U);
    const char *s1_ov = "4294967296";
    assert(k_scan_u32(s1_ov, s1_ov + strlen(s1_ov)).next == NULL);

    const char *s_u64 = "18446744073709551615";
    scan_u64_t r64 = k_scan_u64(s_u64, s_u64 + 20);
    assert(r64.next == s_u64 + 20 && r64.val == UINT64_MAX);
    const char *s_u64_ov = "18446744073709551616";
    assert(k_scan_u64(s_u64_ov, s_u64_ov + 20).next == NULL);

    const char *s_imin = "-9223372036854775808";
    scan_i64_t ri = k_scan_i64(s_imin, s_imin + 20);
    assert(ri.next == s_imin + 20 && ri.val == INT64_MIN);
    const char *s_imin_ov = "-9223372036854775809";
    assert(k_scan_i64(s_imin_ov, s_imin_ov + 20).next == NULL);

    const char *s_hex = "dEaD";
    scan_u32_t rh = k_scan_hex_u32(s_hex, s_hex + 4, 4);
    assert(rh.next == s_hex + 4 && rh.val == 0xdeadU);

    /* 2. RFC 8259 strict validation (accept + reject malformed inputs) */
    const char *good_cases[] = {
        "null", "true", "false", "0", "-0", "123.456e-7", "1E+20",
        "\"\"", "\"hello\\n\\t\\u0041\"", "[]", "{}", "[1,true,false,null,{},[]]",
        " \t\r\n{\"a\":[1,2,3],\"b\":{\"c\":\"ok\"}} \n"
    };
    for (size_t i = 0; i < sizeof(good_cases)/sizeof(good_cases[0]); i++) {
        assert(k_json_validate(good_cases[i], strlen(good_cases[i])) == 1);
    }
    const char *bad_cases[] = {
        "", "   ", "01", "-01", "+1", ".5", "1.", "1e", "1e+", "-",
        "[1,]", "{\"a\":1,}", "{\"a\":1} trailing", "'single'",
        "\"unterminated", "\"bad\\a\"", "\"bad\\u123g\"",
        "\"raw\x01""ctrl\"",
        "\"\x80\"", "\"\xc0\x80\"", "\"\xed\xa0\x80\"", "\"\xf4\x90\x80\x80\"",
        "[1 2]", "{1:2}", "tru", "fals", "nul", "NaN", "Infinity"
    };
    for (size_t i = 0; i < sizeof(bad_cases)/sizeof(bad_cases[0]); i++) {
        assert(k_json_validate(bad_cases[i], strlen(bad_cases[i])) == 0);
    }
    /* Depth > 64 rejection */
    char deep[140];
    memset(deep, '[', 65); memset(deep + 65, ']', 65); deep[130] = 0;
    assert(k_json_validate(deep, 130) == 0);
    memset(deep, '[', 64); memset(deep + 64, ']', 64); deep[128] = 0;
    assert(k_json_validate(deep, 128) == 1);

    /* 3. Token-tape DOM, O(1) sibling skip, f64 subnormals, escaped keys, UTF-16 surrogates */
    const char *doc_src =
        "{\"ver\":2,\"neg\":-9223372036854775808,\"flag\":true,"
        "\"sub\":5e-324,\"big\":1e308,\"arr\":[1.25,-2.5,3.75],"
        "\"esc\\u004bey\":\"caf\\u00e9 \\u20ac \\ud83d\\ude00\","
        "\"nested\":{\"skip\":[1,{\"x\":2}],\"hit\":42}}";
    JsonToken toks[64];
    JsonDoc doc;
    /* Token capacity overflow must fail cleanly */
    assert(k_json_parse(doc_src, strlen(doc_src), toks, 4, &doc) == 0);
    assert(k_json_parse(doc_src, strlen(doc_src), toks, 64, &doc) == 1 && doc.count > 10);

    int64_t idx;
    double f64v = 0; float f32v = 0; float arr3[3];
    idx = k_json_obj_get(&doc, 0, "ver");
    assert(idx > 0 && k_json_as_u32(&doc, (uint32_t)idx).ok == 1 && k_json_as_u32(&doc, (uint32_t)idx).val == 2);
    idx = k_json_obj_get(&doc, 0, "neg");
    assert(idx > 0 && k_json_as_i64(&doc, (uint32_t)idx).ok == 1 && k_json_as_i64(&doc, (uint32_t)idx).val == INT64_MIN);
    idx = k_json_obj_get(&doc, 0, "flag");
    assert(idx > 0 && k_json_as_bool(&doc, (uint32_t)idx).ok == 1 && k_json_as_bool(&doc, (uint32_t)idx).val == 1);
    idx = k_json_obj_get(&doc, 0, "sub");
    assert(idx > 0 && k_json_as_f64_out(&doc, (uint32_t)idx, &f64v) == 1 && f64v > 0.0 && f64v <= 1e-323);
    idx = k_json_obj_get(&doc, 0, "big");
    assert(idx > 0 && k_json_as_f64_out(&doc, (uint32_t)idx, &f64v) == 1 && fabs(f64v - 1e308) / 1e308 < 1e-12);
    assert(k_json_as_f32_out(&doc, (uint32_t)idx, &f32v) == 0); /* 1e308 overflows f32 */
    idx = k_json_obj_get(&doc, 0, "arr");
    assert(idx > 0 && k_json_as_f32_arr(&doc, (uint32_t)idx, arr3, 3, 3) == 3);
    assert(fabsf(arr3[0] - 1.25f) < 1e-6f && fabsf(arr3[1] + 2.5f) < 1e-6f && fabsf(arr3[2] - 3.75f) < 1e-6f);
    assert(k_json_arr_get(&doc, (uint32_t)idx, 2) > 0 && k_json_arr_get(&doc, (uint32_t)idx, 3) == -1);

    /* Escaped key lookup + UTF-16 surrogate pair unescape -> UTF-8 */
    idx = k_json_obj_get(&doc, 0, "escKey");
    assert(idx > 0);
    uint8_t ubuf[64];
    int64_t ulen = k_json_unescape_str(&doc, (uint32_t)idx, ubuf, sizeof(ubuf));
    const uint8_t expect_utf8[14] = {'c','a','f',0xc3,0xa9,' ',0xe2,0x82,0xac,' ',0xf0,0x9f,0x98,0x80};
    assert(ulen == 14 && memcmp(ubuf, expect_utf8, 14) == 0);
    /* Unpaired high & low surrogates must fail unescape */
    const char *bad_hi = "\\ud83d", *bad_lo = "\\ude00", *bad_hx = "\\ud83dX";
    assert(k_json_unescape_span(bad_hi, bad_hi + 6, ubuf, sizeof(ubuf)) == -1);
    assert(k_json_unescape_span(bad_lo, bad_lo + 6, ubuf, sizeof(ubuf)) == -1);
    assert(k_json_unescape_span(bad_hx, bad_hx + 7, ubuf, sizeof(ubuf)) == -1);

    /* Nested object + O(1) sibling skip */
    int64_t nested = k_json_obj_get(&doc, 0, "nested");
    assert(nested > 0);
    int64_t hit = k_json_obj_get(&doc, (uint32_t)nested, "hit");
    assert(hit > 0 && k_json_as_u32(&doc, (uint32_t)hit).val == 42);

    /* 4. JsonWriter serialization + round-trip parse + atomic overflow latch */
    uint8_t wbuf[256];
    JsonWriter jw;
    k_jw_init(&jw, wbuf, sizeof(wbuf));
    assert(k_jw_raw(&jw, "{\"msg\":", 7) == 1);
    assert(k_jw_str(&jw, "a\"b\\c\n\x01", 7) == 1);
    assert(k_jw_raw(&jw, ",\"nums\":[", 9) == 1);
    assert(k_jw_i64(&jw, INT64_MIN) == 1 && k_jw_raw(&jw, ",", 1) == 1);
    assert(k_jw_u64(&jw, 42) == 1 && k_jw_raw(&jw, ",", 1) == 1);
    assert(k_jw_bool(&jw, 0) == 1 && k_jw_raw(&jw, ",", 1) == 1);
    assert(k_jw_null(&jw) == 1 && k_jw_raw(&jw, "]}", 2) == 1 && jw.err == 0);
    assert(k_json_validate((const char*)wbuf, jw.len) == 1);
    assert(k_json_parse((const char*)wbuf, jw.len, toks, 64, &doc) == 1);
    idx = k_json_obj_get(&doc, 0, "msg");
    ulen = k_json_unescape_str(&doc, (uint32_t)idx, ubuf, sizeof(ubuf));
    assert(ulen == 7 && memcmp(ubuf, "a\"b\\c\n\x01", 7) == 0);

    /* Atomic overflow rollback on tiny JsonWriter buffer + null-buffer & cap>INT32_MAX safety */
    uint8_t tiny[4];
    k_jw_init(&jw, tiny, sizeof(tiny));
    assert(k_jw_raw(&jw, "{", 1) == 1 && k_jw_str(&jw, "longkey", 7) == 0 && jw.err == 1 && jw.len == 1);
    k_jw_init(&jw, NULL, 16);
    assert(k_jw_raw(&jw, "a", 1) == 0 && jw.err == 1);
    assert(k_json_parse("{}", 2, toks, 0x80000000ULL, &doc) == 0);

    printf("PASS: std/parse.asm + std/json.asm (48/48 PROVEN, 40/40 pure-scalar, RFC 8259 DOM/streaming/writer verified)!\n");
    return 0;
}
EOF
    $A64_CC -O2 "$TMP/pj_test.c" "$TMP/pj_sh.o" -lm -o "$TMP/pj_test"
    run_a64 "$TMP/pj_test"
fi
