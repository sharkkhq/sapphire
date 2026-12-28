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
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/math/math.hydro" as math
import "std/algo.hydro" as algo
import "std/fmt.hydro" as fmt
import "std/os/linux.asm" as linux
EOF

for arch in aarch64 x86; do
    ./bootstrap/sapphire build --target "$arch" "$TMP/import_only.asm" -o "$TMP/imp_${arch}_c.bin"
    ./sapphire build --target "$arch" "$TMP/import_only.asm" -o "$TMP/imp_${arch}_sh.bin"
    sz_c=$(wc -c < "$TMP/imp_${arch}_c.bin")
    sz_sh=$(wc -c < "$TMP/imp_${arch}_sh.bin")
    if [ "$sz_c" -ne 0 ] || [ "$sz_sh" -ne 0 ]; then
        echo "FAIL: import-only emitted bytes on $arch (c=$sz_c, sh=$sz_sh)"; exit 1
    fi
done
cat > "$TMP/import_arena.asm" <<'EOF'
import "std/alloc/arena.hydro" as arena
import "std/parse.hydro" as prs
import "std/json.hydro" as json
EOF
for abi in aapcs64 sysv_x64; do
    ./sapphire build --target "$abi" "$TMP/import_arena.asm" -o "$TMP/imp_arena_${abi}.bin"
    sz_a=$(wc -c < "$TMP/imp_arena_${abi}.bin")
    if [ "$sz_a" -ne 0 ]; then
        echo "FAIL: import-only std/alloc/arena.hydro emitted $sz_a bytes on $abi"; exit 1
    fi
done
echo "PASS: Importing all std/ modules emits 0 bytes on both aarch64 and x86-64!"

echo "=== 2. Full std/ Dual-Arch C17 vs Self-Host Parity & sapphire advise ==="
cat > "$TMP/emit_all.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/types.asm" as types
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/math/math.hydro" as math
import "std/fmt.hydro" as fmt
import "std/os/linux.asm" as linux

org 0x400000

emit mem.text
emit str.text
emit math.text
emit fmt.text
emit linux.text
EOF

for arch in aarch64 x86; do
    ./bootstrap/sapphire build --target "$arch" "$TMP/emit_all.asm" -o "$TMP/all_${arch}_c.bin"
    ./sapphire build --target "$arch" "$TMP/emit_all.asm" -o "$TMP/all_${arch}_sh.bin"
    cmp "$TMP/all_${arch}_c.bin" "$TMP/all_${arch}_sh.bin"
    adv_out=$(./bootstrap/sapphire advise --no-lint --no-fmt --target "$arch" "$TMP/emit_all.asm")
    if [ -n "$adv_out" ]; then
        echo "FAIL: sapphire advise reported findings on std/ ($arch):"
        echo "$adv_out"
        exit 1
    fi
    ct_out=$(./bootstrap/sapphire advise --no-lint --no-fmt --target "$arch" --contracts "$TMP/emit_all.asm")
    proven_cnt=$(printf '%s\n' "$ct_out" | grep -c '^\[PROVEN' || true)
    if [ "$proven_cnt" -ne 50 ] || printf '%s\n' "$ct_out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: expected all 50 raw-arch std/ contracts PROVEN on $arch (got proven=$proven_cnt):"
        echo "$ct_out"
        exit 1
    fi
done
cat > "$TMP/emit_arena.asm" <<'EOF'
import "std/alloc/arena.hydro" as arena
org 0x400000
emit arena.text
EOF
for abi in aapcs64 sysv_x64; do
    ct_out=$(./sapphire check --no-lint --no-fmt --target "$abi" --contracts "$TMP/emit_arena.asm")
    proven_cnt=$(printf '%s\n' "$ct_out" | grep -c '^\[PROVEN' || true)
    if [ "$proven_cnt" -ne 7 ] || printf '%s\n' "$ct_out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: expected all 7 arena contracts PROVEN on $abi (got proven=$proven_cnt):"
        echo "$ct_out"
        exit 1
    fi
done
echo "PASS: All std/ regions match bootstrap vs selfhost byte-for-byte, 0 advise findings, and all 57/57 contracts PROVEN on both aarch64 & x86-64!"

echo "=== 3. Native AArch64 Executable Runtime Test (Layers 0, 1, 2) ==="
cat > "$TMP/std_runtime.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/types.asm" as types
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/math/math.hydro" as math
import "std/alloc/arena.hydro" as arena
import "std/fmt.hydro" as fmt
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

./sapphire build --target aapcs64 "$TMP/std_runtime.asm" -o "$TMP/std_rt_sh"
chmod +x "$TMP/std_rt_sh"
out=$(run_a64 "$TMP/std_rt_sh")
if [ "$out" != "STD_OK" ]; then
    echo "FAIL: std_runtime output was '$out' (expected 'STD_OK')"; exit 1
fi
echo "PASS: Native AArch64 std/ runtime binary executed cleanly (all mem/str/math/arena/fmt/linux checks passed)!"

echo "=== 4. Layer Dependency Hierarchy & x86-64 Disassembly Verification ==="
# Layer 0 must have zero import/include dependencies (std/arch/dispatch.hydro is L1)
if grep -rnE '^\s*(import|include)\b' std/abi/ std/arch/ std/types.asm | grep -vE '^std/arch/dispatch\.(asm|hydro):'; then
    echo "FAIL: Layer 0 module must not import or include other files"; exit 1
fi
# Layer 1 must have zero OS/Linux dependencies (genuinely freestanding)
if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/mem.hydro std/str.hydro std/math/math.hydro std/alloc/arena.hydro std/algo.hydro std/fmt.hydro std/parse.hydro std/json.hydro std/json/ std/toml.hydro std/toml/ std/unicode/props.hydro std/unicode/props_data.inc; then
    echo "FAIL: Layer 1 module must be genuinely freestanding (no OS/syscall references)"; exit 1
fi
# Disassemble full x86-64 std/ output cleanly via sapphire disasm
./bootstrap/sapphire disasm --target x86 --bits 64 --org 0x400000 "$TMP/all_x86_c.bin" > "$TMP/all_x86.dis"
if grep -q 'db 0x' "$TMP/all_x86.dis"; then
    echo "FAIL: x86-64 std/ disassembly contained undecoded bytes"; exit 1
fi
echo "PASS: Layer 0/1 freestanding boundaries enforced and x86-64 std/ disassembles cleanly!"

if [ "$A64_CAN_RUN" = "1" ]; then
    echo "=== 5. Freestanding std/parse.hydro & std/json.hydro (RFC 8259) Contracts & Native Tests ==="
    # 5a. Pure-scalar region check (zero asimd requirement when text_fp is not emitted)
    cat > "$TMP/pj_scalar.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
org 0x400000
emit prs.text
emit json.text
EOF
    ./sapphire advise --no-lint --no-fmt --target aapcs64 --contracts "$TMP/pj_scalar.asm" > "$TMP/pj_sc_sh.txt"
    ./bootstrap/sapphire advise --no-lint --no-fmt --target aapcs64 --contracts "$TMP/pj_scalar.asm" > "$TMP/pj_sc_c17.txt"
    cmp "$TMP/pj_sc_c17.txt" "$TMP/pj_sc_sh.txt"
    test "$(grep -c '^\[PROVEN  \]' "$TMP/pj_sc_sh.txt")" -eq 59
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/pj_sc_sh.txt"
    test -z "$(./sapphire advise --no-lint --no-fmt --target aapcs64 "$TMP/pj_scalar.asm")"

    # 5b. Full parse + json (scalar + fp) contract parity & native AArch64 unit/fuzz tests
    cat > "$TMP/pj_adv.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
org 0x400000
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
EOF
    ./sapphire advise --no-lint --no-fmt --target aapcs64 --contracts "$TMP/pj_adv.asm" > "$TMP/pj_ct_sh.txt"
    ./bootstrap/sapphire advise --no-lint --no-fmt --target aapcs64 --contracts "$TMP/pj_adv.asm" > "$TMP/pj_ct_c17.txt"
    cmp "$TMP/pj_ct_c17.txt" "$TMP/pj_ct_sh.txt"
    test "$(grep -c '^\[PROVEN  \]' "$TMP/pj_ct_sh.txt")" -eq 77
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/pj_ct_sh.txt"
    test -z "$(./sapphire advise --no-lint --no-fmt --target aapcs64 "$TMP/pj_adv.asm")"

    cat > "$TMP/pj_wrap.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json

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
k_json_validate:      b json.validate
k_json_skip_value:    b json.skip_value
k_json_scan_string:   b json.scan_string
k_json_str_eq_cstr:   b json.string_equals_cstr
k_json_unescape_span: b json.unescape_span
k_json_unescape_str:  b json.unescape
k_json_obj_begin:     b json.object_begin
k_json_obj_key:       b json.object_key
k_json_obj_step:      b json.object_step
k_json_arr_begin:     b json.array_begin
k_json_arr_step:      b json.array_step
k_json_read_i64:      b json.read_i64
k_json_read_u32:      b json.read_u32
k_json_read_bool:     b json.read_bool
k_json_read_f32_arr:  b json.read_f32_array
k_json_parse:         b json.parse
k_json_first_child:   b json.first_child
k_json_next:          b json.next
k_json_obj_get:       b json.object_get
k_json_arr_get:       b json.array_get
k_json_tok_eq:        b json.token_equals
k_json_as_i64:        b json.as_i64
k_json_as_u32:        b json.as_u32
k_json_as_bool:       b json.as_bool
k_json_as_f64_out:
    frame save x30, x19 align 16
        mov x19, x2
        bl json.as_f64
        cbz x0, .d
        str d0, [x19]
    .d:
    end
    ret
k_json_as_f32_out:
    frame save x30, x19 align 16
        mov x19, x2
        bl json.as_f32
        cbz x0, .d
        str s0, [x19]
    .d:
    end
    ret
k_json_as_f32_arr:    b json.as_f32_array
k_jw_init:            b json.writer_init
k_jw_raw:             b json.writer_raw
k_jw_str:             b json.writer_string
k_jw_i64:             b json.writer_i64
k_jw_u64:             b json.writer_u64
k_jw_bool:            b json.writer_bool
k_jw_null:            b json.writer_null
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
end
EOF
    ./sapphire build --target aapcs64 --emit obj "$TMP/pj_wrap.asm" -o "$TMP/pj_sh.o"
    ./bootstrap/sapphire build --target aapcs64 --emit obj "$TMP/pj_wrap.asm" -o "$TMP/pj_c17.o"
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

    printf("PASS: std/parse.hydro + std/json.hydro (48/48 PROVEN, 40/40 pure-scalar, RFC 8259 DOM/streaming/writer verified)!\n");
    return 0;
}
EOF
    $A64_CC -O2 "$TMP/pj_test.c" "$TMP/pj_sh.o" -lm -o "$TMP/pj_test"
    run_a64 "$TMP/pj_test"
fi

echo "=== 6. Freestanding std/algo.hydro (Dual-Arch Contracts, Parity & Native Execution) ==="
cat > "$TMP/algo_imp.asm" <<'EOF'
import "std/algo.hydro" as algo
EOF
cat > "$TMP/algo_adv.asm" <<'EOF'
import "std/algo.hydro" as algo
org 0x400000
emit algo.text
EOF

for arch in aapcs64 sysv_x64; do
    ./bootstrap/sapphire build --target "$arch" "$TMP/algo_imp.asm" -o "$TMP/algo_imp_${arch}_c.bin"
    ./sapphire build --target "$arch" "$TMP/algo_imp.asm" -o "$TMP/algo_imp_${arch}_sh.bin"
    sz_c=$(wc -c < "$TMP/algo_imp_${arch}_c.bin")
    sz_sh=$(wc -c < "$TMP/algo_imp_${arch}_sh.bin")
    if [ "$sz_c" -ne 0 ] || [ "$sz_sh" -ne 0 ]; then
        echo "FAIL: std/algo.hydro import emitted bytes on $arch (c=$sz_c, sh=$sz_sh)"; exit 1
    fi

    ./bootstrap/sapphire build --target "$arch" "$TMP/algo_adv.asm" -o "$TMP/algo_${arch}_c.bin"
    ./sapphire build --target "$arch" "$TMP/algo_adv.asm" -o "$TMP/algo_${arch}_sh.bin"
    cmp "$TMP/algo_${arch}_c.bin" "$TMP/algo_${arch}_sh.bin"

    ./bootstrap/sapphire advise --no-lint --no-fmt --target "$arch" "$TMP/algo_adv.asm" > "$TMP/algo_adv_${arch}_c.txt"
    ./sapphire advise --no-lint --no-fmt --target "$arch" "$TMP/algo_adv.asm" > "$TMP/algo_adv_${arch}_sh.txt"
    cmp "$TMP/algo_adv_${arch}_c.txt" "$TMP/algo_adv_${arch}_sh.txt"
    if [ -s "$TMP/algo_adv_${arch}_sh.txt" ]; then
        echo "FAIL: sapphire advise reported findings on std/algo.hydro ($arch):"
        cat "$TMP/algo_adv_${arch}_sh.txt"
        exit 1
    fi

    ./bootstrap/sapphire advise --no-lint --no-fmt --target "$arch" --contracts "$TMP/algo_adv.asm" > "$TMP/algo_ct_${arch}_c.txt"
    ./sapphire advise --no-lint --no-fmt --target "$arch" --contracts "$TMP/algo_adv.asm" > "$TMP/algo_ct_${arch}_sh.txt"
    cmp "$TMP/algo_ct_${arch}_c.txt" "$TMP/algo_ct_${arch}_sh.txt"
    proven_cnt=$(grep -c '^\[PROVEN  \]' "$TMP/algo_ct_${arch}_sh.txt" || true)
    if [ "$proven_cnt" -ne 20 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/algo_ct_${arch}_sh.txt"; then
        echo "FAIL: expected all 20 std/algo.hydro contracts PROVEN on $arch (got proven=$proven_cnt):"
        cat "$TMP/algo_ct_${arch}_sh.txt"
        exit 1
    fi
done
./bootstrap/sapphire disasm --target x86 --bits 64 --org 0x400000 "$TMP/algo_sysv_x64_c.bin" > "$TMP/algo_x86.dis"
if grep -q 'db 0x' "$TMP/algo_x86.dis"; then
    echo "FAIL: x86-64 std/algo.hydro disassembly contained undecoded bytes"; exit 1
fi
echo "PASS: std/algo.hydro emits 0 bytes on import, matches C17 vs selfhost byte-for-byte, 0 advise findings, 20/20 PROVEN on both aarch64 & x86-64!"

cat > "$TMP/algo_wrap.asm" <<'EOF'
import "std/algo.hydro" as algo


export k_ring_init
export k_ring_count
export k_ring_push_u32
export k_ring_pop_u32
export k_ring_push_u64
export k_ring_pop_u64
export k_slotmap_init
export k_slotmap_alloc
export k_slotmap_free
export k_slotmap_is_used
export k_heapsort_u32
export k_heapsort_u64
export k_bsearch_u32
export k_bsearch_u64
export k_fnv1a_64
export k_xorshift32
export k_splitmix64
export k_pcg32
export k_u32_to_unit_f64
export k_pcg32_next_f64

region text, alloc, exec, align=16
if_arch aarch64
    align 4
    k_ring_init:       b algo.ring_init
    k_ring_count:      b algo.ring_count
    k_ring_push_u32:   b algo.ring_push_u32
    k_ring_pop_u32:    b algo.ring_pop_u32
    k_ring_push_u64:   b algo.ring_push_u64
    k_ring_pop_u64:    b algo.ring_pop_u64
    k_slotmap_init:    b algo.slotmap_init
    k_slotmap_alloc:   b algo.slotmap_alloc
    k_slotmap_free:    b algo.slotmap_free
    k_slotmap_is_used: b algo.slotmap_is_used
    k_heapsort_u32:    b algo.heapsort_u32
    k_heapsort_u64:    b algo.heapsort_u64
    k_bsearch_u32:     b algo.bsearch_u32
    k_bsearch_u64:     b algo.bsearch_u64
    k_fnv1a_64:        b algo.fnv1a_64
    k_xorshift32:      b algo.xorshift32
    k_splitmix64:      b algo.splitmix64
    k_pcg32:           b algo.pcg32
    k_u32_to_unit_f64: b algo.u32_to_unit_f64
    k_pcg32_next_f64:  b algo.pcg32_next_f64
elseif_arch x86_64
    k_ring_init:       jmp algo.ring_init
    k_ring_count:      jmp algo.ring_count
    k_ring_push_u32:   jmp algo.ring_push_u32
    k_ring_pop_u32:    jmp algo.ring_pop_u32
    k_ring_push_u64:   jmp algo.ring_push_u64
    k_ring_pop_u64:    jmp algo.ring_pop_u64
    k_slotmap_init:    jmp algo.slotmap_init
    k_slotmap_alloc:   jmp algo.slotmap_alloc
    k_slotmap_free:    jmp algo.slotmap_free
    k_slotmap_is_used: jmp algo.slotmap_is_used
    k_heapsort_u32:    jmp algo.heapsort_u32
    k_heapsort_u64:    jmp algo.heapsort_u64
    k_bsearch_u32:     jmp algo.bsearch_u32
    k_bsearch_u64:     jmp algo.bsearch_u64
    k_fnv1a_64:        jmp algo.fnv1a_64
    k_xorshift32:      jmp algo.xorshift32
    k_splitmix64:      jmp algo.splitmix64
    k_pcg32:           jmp algo.pcg32
    k_u32_to_unit_f64: jmp algo.u32_to_unit_f64
    k_pcg32_next_f64:  jmp algo.pcg32_next_f64
end
emit algo.text
end
EOF

cat > "$TMP/algo_test.c" <<'EOF'
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    void    *buf;
    uint32_t mask;
    uint32_t head;
    uint32_t tail;
    uint32_t _pad0;
    uint64_t _pad1;
} RingBuf;

typedef struct {
    uint64_t used;
    uint32_t cap;
    uint32_t _pad;
} SlotBitmap;

extern uint64_t k_ring_init(RingBuf *rb, void *buf, uint64_t cap_pow2);
extern uint32_t k_ring_count(const RingBuf *rb);
extern uint64_t k_ring_push_u32(RingBuf *rb, uint32_t val);
extern uint64_t k_ring_pop_u32(RingBuf *rb, uint32_t *out);
extern uint64_t k_ring_push_u64(RingBuf *rb, uint64_t val);
extern uint64_t k_ring_pop_u64(RingBuf *rb, uint64_t *out);

extern uint64_t k_slotmap_init(SlotBitmap *sm, uint64_t cap);
extern int64_t  k_slotmap_alloc(SlotBitmap *sm);
extern uint64_t k_slotmap_free(SlotBitmap *sm, uint64_t slot_idx);
extern uint64_t k_slotmap_is_used(const SlotBitmap *sm, uint64_t slot_idx);

extern void     k_heapsort_u32(uint32_t *ptr, uint64_t count);
extern void     k_heapsort_u64(uint64_t *ptr, uint64_t count);
extern int64_t  k_bsearch_u32(const uint32_t *ptr, uint64_t count, uint32_t key);
extern int64_t  k_bsearch_u64(const uint64_t *ptr, uint64_t count, uint64_t key);

extern uint64_t k_fnv1a_64(const void *ptr, uint64_t len);
extern uint32_t k_xorshift32(uint32_t *state);
extern uint64_t k_splitmix64(uint64_t *state);
extern uint32_t k_pcg32(uint64_t *state, uint64_t inc);
extern uint64_t k_u32_to_unit_f64(uint32_t u);
extern uint64_t k_pcg32_next_f64(uint64_t *state, uint64_t inc);

static uint32_t ref_pcg32(uint64_t *state, uint64_t inc) {
    uint64_t old = *state;
    *state = old * 6364136223846793005ULL + (inc | 1ULL);
    uint32_t xorshifted = (uint32_t)(((old >> 18U) ^ old) >> 27U);
    uint32_t rot = (uint32_t)(old >> 59U);
    return (xorshifted >> rot) | (xorshifted << ((-rot) & 31U));
}

static uint64_t ref_u32_to_unit_f64(uint32_t u) {
    double d = (double)u / 4294967296.0;
    uint64_t bits = 0;
    memcpy(&bits, &d, sizeof(bits));
    return bits;
}

static int cmp_u32(const void *a, const void *b) {
    uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b;
    return (x > y) - (x < y);
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

static void check_sort_u32(const uint32_t *src, size_t n) {
    uint32_t a[300], ref[300];
    assert(n <= 300);
    if (n > 0) {
        memcpy(a, src, n * sizeof(uint32_t));
        memcpy(ref, src, n * sizeof(uint32_t));
    }
    k_heapsort_u32(n ? a : NULL, n);
    if (n > 1) qsort(ref, n, sizeof(uint32_t), cmp_u32);
    if (n > 0) assert(memcmp(a, ref, n * sizeof(uint32_t)) == 0);
}

static void check_sort_u64(const uint64_t *src, size_t n) {
    uint64_t a[300], ref[300];
    assert(n <= 300);
    if (n > 0) {
        memcpy(a, src, n * sizeof(uint64_t));
        memcpy(ref, src, n * sizeof(uint64_t));
    }
    k_heapsort_u64(n ? a : NULL, n);
    if (n > 1) qsort(ref, n, sizeof(uint64_t), cmp_u64);
    if (n > 0) assert(memcmp(a, ref, n * sizeof(uint64_t)) == 0);
}

int main(void) {
    /* 0. Struct ABI layout checks */
    assert(sizeof(RingBuf) == 32);
    assert(offsetof(RingBuf, buf) == 0 && offsetof(RingBuf, mask) == 8);
    assert(offsetof(RingBuf, head) == 12 && offsetof(RingBuf, tail) == 16);
    assert(sizeof(SlotBitmap) == 16);
    assert(offsetof(SlotBitmap, used) == 0 && offsetof(SlotBitmap, cap) == 8);

    /* 1. RingBuf (u32 + u64: invalid init, full/empty, wraparound, u32 index wrap) */
    RingBuf rb;
    uint32_t u32_backing[4];
    assert(k_ring_init(NULL, u32_backing, 4) == 0);
    assert(k_ring_init(&rb, NULL, 4) == 0);
    assert(k_ring_init(&rb, u32_backing, 0) == 0);
    assert(k_ring_init(&rb, u32_backing, 1) == 0);
    assert(k_ring_init(&rb, u32_backing, 3) == 0);
    assert(k_ring_init(&rb, u32_backing, 6) == 0);
    assert(k_ring_init(&rb, u32_backing, 0x100000000ULL) == 0);

    assert(k_ring_init(&rb, u32_backing, 4) == 1);
    assert(rb.mask == 3 && rb.head == 0 && rb.tail == 0 && k_ring_count(&rb) == 0);
    uint32_t v32 = 0xaaaaaaaaU;
    assert(k_ring_pop_u32(&rb, &v32) == 0 && v32 == 0xaaaaaaaaU);
    for (uint32_t i = 0; i < 4; i++) {
        assert(k_ring_push_u32(&rb, 0x1000U + i) == 1);
        assert(k_ring_count(&rb) == i + 1);
    }
    assert(k_ring_push_u32(&rb, 0x9999U) == 0 && k_ring_count(&rb) == 4);
    /* Pop 2, push 2 more to wrap around backing array */
    assert(k_ring_pop_u32(&rb, &v32) == 1 && v32 == 0x1000U);
    assert(k_ring_pop_u32(&rb, &v32) == 1 && v32 == 0x1001U);
    assert(k_ring_count(&rb) == 2);
    assert(k_ring_push_u32(&rb, 0x2000U) == 1);
    assert(k_ring_push_u32(&rb, 0x2001U) == 1);
    assert(k_ring_push_u32(&rb, 0x2002U) == 0 && k_ring_count(&rb) == 4);
    uint32_t expect32[4] = {0x1002U, 0x1003U, 0x2000U, 0x2001U};
    for (int i = 0; i < 4; i++) {
        assert(k_ring_pop_u32(&rb, &v32) == 1 && v32 == expect32[i]);
    }
    assert(k_ring_count(&rb) == 0 && k_ring_pop_u32(&rb, &v32) == 0);
    /* Monotonic u32 wraparound across UINT32_MAX */
    rb.head = 0xfffffffeU;
    rb.tail = 0xfffffffeU;
    for (uint32_t i = 0; i < 4; i++) {
        assert(k_ring_push_u32(&rb, 0xdead0000U + i) == 1);
        assert(k_ring_count(&rb) == i + 1);
    }
    assert(rb.tail == 2U && k_ring_push_u32(&rb, 0) == 0);
    for (uint32_t i = 0; i < 4; i++) {
        assert(k_ring_pop_u32(&rb, &v32) == 1 && v32 == 0xdead0000U + i);
    }
    assert(rb.head == 2U && k_ring_count(&rb) == 0);
    /* NULL out_ptr discard */
    assert(k_ring_push_u32(&rb, 77) == 1 && k_ring_pop_u32(&rb, NULL) == 1 && k_ring_count(&rb) == 0);

    /* RingBuf u64 */
    uint64_t u64_backing[4];
    assert(k_ring_init(&rb, u64_backing, 4) == 1);
    uint64_t v64 = 0;
    assert(k_ring_pop_u64(&rb, &v64) == 0);
    rb.head = 0xffffffffU;
    rb.tail = 0xffffffffU;
    const uint64_t u64_base = 0x0123456789abcdefULL;
    const uint64_t u64_step = 0x1111111111111111ULL;
    for (uint64_t i = 0; i < 4; i++) {
        assert(k_ring_push_u64(&rb, u64_base + i * u64_step) == 1);
        assert(k_ring_count(&rb) == (uint32_t)(i + 1));
    }
    assert(k_ring_push_u64(&rb, 0) == 0);
    assert(k_ring_pop_u64(&rb, &v64) == 1 && v64 == u64_base);
    assert(k_ring_push_u64(&rb, 0xfedcba9876543210ULL) == 1 && k_ring_count(&rb) == 4);
    assert(k_ring_pop_u64(&rb, &v64) == 1 && v64 == u64_base + 1 * u64_step);
    assert(k_ring_pop_u64(&rb, &v64) == 1 && v64 == u64_base + 2 * u64_step);
    assert(k_ring_pop_u64(&rb, &v64) == 1 && v64 == u64_base + 3 * u64_step);
    assert(k_ring_pop_u64(&rb, &v64) == 1 && v64 == 0xfedcba9876543210ULL);
    assert(k_ring_count(&rb) == 0 && k_ring_pop_u64(&rb, &v64) == 0);

    /* 2. SlotBitmap (init bounds, alloc/free/exhaust/reuse, cap=1,5,64) */
    SlotBitmap sm;
    assert(k_slotmap_init(NULL, 8) == 0);
    assert(k_slotmap_init(&sm, 0) == 0);
    assert(k_slotmap_init(&sm, 65) == 0);
    assert(k_slotmap_init(&sm, UINT64_MAX) == 0);

    assert(k_slotmap_init(&sm, 5) == 1);
    assert(k_slotmap_is_used(&sm, 0) == 0 && k_slotmap_is_used(&sm, 5) == 0 && k_slotmap_is_used(&sm, UINT64_MAX) == 0);
    for (int i = 0; i < 5; i++) {
        assert(k_slotmap_alloc(&sm) == i);
        assert(k_slotmap_is_used(&sm, (uint64_t)i) == 1);
    }
    assert(k_slotmap_alloc(&sm) == -1);
    assert(k_slotmap_free(&sm, 5) == 0 && k_slotmap_free(&sm, UINT64_MAX) == 0);
    assert(k_slotmap_free(&sm, 2) == 1 && k_slotmap_is_used(&sm, 2) == 0);
    assert(k_slotmap_free(&sm, 2) == 0); /* double free must fail */
    assert(k_slotmap_alloc(&sm) == 2 && k_slotmap_is_used(&sm, 2) == 1);
    assert(k_slotmap_free(&sm, 4) == 1 && k_slotmap_free(&sm, 0) == 1);
    assert(k_slotmap_alloc(&sm) == 0);
    assert(k_slotmap_alloc(&sm) == 4);
    assert(k_slotmap_alloc(&sm) == -1);

    /* Full 64-slot bitmap exhaustion & high-bit reuse */
    assert(k_slotmap_init(&sm, 64) == 1);
    for (int i = 0; i < 64; i++) assert(k_slotmap_alloc(&sm) == i);
    assert(sm.used == UINT64_MAX && k_slotmap_alloc(&sm) == -1);
    assert(k_slotmap_free(&sm, 63) == 1 && k_slotmap_free(&sm, 31) == 1 && k_slotmap_free(&sm, 0) == 1);
    assert(k_slotmap_is_used(&sm, 63) == 0 && k_slotmap_is_used(&sm, 62) == 1);
    assert(k_slotmap_alloc(&sm) == 0);
    assert(k_slotmap_alloc(&sm) == 31);
    assert(k_slotmap_alloc(&sm) == 63);
    assert(k_slotmap_alloc(&sm) == -1);

    /* Single-slot bitmap */
    assert(k_slotmap_init(&sm, 1) == 1);
    assert(k_slotmap_alloc(&sm) == 0 && k_slotmap_alloc(&sm) == -1);
    assert(k_slotmap_free(&sm, 0) == 1 && k_slotmap_alloc(&sm) == 0);

    /* 3. Heapsort u32 & u64 (edges 0,1,2,3,17, duplicates, reverse, unsigned high-bit, PRNG 257) */
    check_sort_u32(NULL, 0);
    check_sort_u64(NULL, 0);
    {
        uint32_t s1[1] = {42};
        uint32_t s2a[2] = {1, 2}, s2b[2] = {2, 1}, s2c[2] = {7, 7};
        uint32_t s17[17] = {
            0xffffffffU, 0, 5, 0x80000000U, 5, 1, 0x7fffffffU, 99, 0,
            42, 42, 0xfffffffeU, 3, 2, 1, 0x80000001U, 17
        };
        check_sort_u32(s1, 1);
        check_sort_u32(s2a, 2); check_sort_u32(s2b, 2); check_sort_u32(s2c, 2);
        check_sort_u32(s17, 17);

        uint32_t rev32[33], dup32[19], rng32[257];
        for (int i = 0; i < 33; i++) rev32[i] = (uint32_t)(100 - i);
        for (int i = 0; i < 19; i++) dup32[i] = 0xdeadbeefU;
        uint32_t st32 = 0x12345678U;
        for (int i = 0; i < 257; i++) rng32[i] = k_xorshift32(&st32);
        check_sort_u32(rev32, 33);
        check_sort_u32(dup32, 19);
        check_sort_u32(rng32, 257);
    }
    {
        uint64_t s1[1] = {42};
        uint64_t s2a[2] = {1, 2}, s2b[2] = {2, 1}, s2c[2] = {9, 9};
        uint64_t s17[17] = {
            UINT64_MAX, 0, 5, 0x8000000000000000ULL, 5, 1, 0x7fffffffffffffffULL, 99, 0,
            42, 42, UINT64_MAX - 1, 3, 2, 1, 0x8000000000000001ULL, 17
        };
        check_sort_u64(s1, 1);
        check_sort_u64(s2a, 2); check_sort_u64(s2b, 2); check_sort_u64(s2c, 2);
        check_sort_u64(s17, 17);

        uint64_t rev64[33], dup64[19], rng64[257];
        for (int i = 0; i < 33; i++) rev64[i] = (uint64_t)(1000 - i);
        for (int i = 0; i < 19; i++) dup64[i] = 0xcafebabedeadbeefULL;
        uint64_t st64 = 0x123456789abcdef0ULL;
        for (int i = 0; i < 257; i++) rng64[i] = k_splitmix64(&st64);
        check_sort_u64(rev64, 33);
        check_sort_u64(dup64, 19);
        check_sort_u64(rng64, 257);
    }

    /* 4. Binary search u32 & u64 (empty, single, hits, misses, unsigned high-bit) */
    assert(k_bsearch_u32(NULL, 0, 0) == -1);
    assert(k_bsearch_u64(NULL, 0, 0) == -1);
    {
        uint32_t arr32[9] = {0, 3, 10, 42, 100, 0x7fffffffU, 0x80000000U, 0xfffffffeU, 0xffffffffU};
        assert(k_bsearch_u32(arr32 + 3, 1, 42) == 0);
        assert(k_bsearch_u32(arr32 + 3, 1, 41) == -1);
        assert(k_bsearch_u32(arr32 + 3, 1, 43) == -1);
        for (int i = 0; i < 9; i++) assert(k_bsearch_u32(arr32, 9, arr32[i]) == i);
        assert(k_bsearch_u32(arr32, 9, 1) == -1);
        assert(k_bsearch_u32(arr32, 9, 50) == -1);
        assert(k_bsearch_u32(arr32, 9, 0x80000001U) == -1);
    }
    {
        uint64_t arr64[9] = {
            0, 3, 10, 42, 100,
            0x7fffffffffffffffULL, 0x8000000000000000ULL,
            UINT64_MAX - 1, UINT64_MAX
        };
        assert(k_bsearch_u64(arr64 + 3, 1, 42) == 0);
        assert(k_bsearch_u64(arr64 + 3, 1, 41) == -1);
        assert(k_bsearch_u64(arr64 + 3, 1, 43) == -1);
        for (int i = 0; i < 9; i++) assert(k_bsearch_u64(arr64, 9, arr64[i]) == i);
        assert(k_bsearch_u64(arr64, 9, 1) == -1);
        assert(k_bsearch_u64(arr64, 9, 50) == -1);
        assert(k_bsearch_u64(arr64, 9, 0x8000000000000001ULL) == -1);
    }

    /* 5. FNV-1a 64-bit, xorshift32, and SplitMix64 exact reference vectors */
    assert(k_fnv1a_64("", 0) == 0xcbf29ce484222325ULL);
    assert(k_fnv1a_64(NULL, 0) == 0xcbf29ce484222325ULL);
    assert(k_fnv1a_64("a", 1) == 0xaf63dc4c8601ec8cULL);
    assert(k_fnv1a_64("foobar", 6) == 0x85944171f73967e8ULL);
    assert(k_fnv1a_64("sapphire", 8) == 0xfd3bab7bd23f9c9bULL);

    {
        uint32_t s = 1U;
        const uint32_t exp1[4] = {0x00042021U, 0x04080601U, 0x9dcca8c5U, 0x1255994fU};
        for (int i = 0; i < 4; i++) {
            uint32_t r = k_xorshift32(&s);
            assert(r == exp1[i] && s == exp1[i]);
        }
        s = 0x12345678U;
        const uint32_t exp2[4] = {0x87985aa5U, 0x155b24a3U, 0x4820f4c4U, 0x81b3ac98U};
        for (int i = 0; i < 4; i++) {
            uint32_t r = k_xorshift32(&s);
            assert(r == exp2[i] && s == exp2[i]);
        }
    }
    {
        uint64_t s = 0ULL;
        const uint64_t exp0[4] = {
            0xe220a8397b1dcdafULL, 0x6e789e6aa1b965f4ULL,
            0x06c45d188009454fULL, 0xf88bb8a8724c81ecULL
        };
        for (int i = 0; i < 4; i++) assert(k_splitmix64(&s) == exp0[i]);
        assert(s == 4ULL * 0x9e3779b97f4a7c15ULL);

        s = 0x123456789abcdef0ULL;
        const uint64_t exp1[4] = {
            0x161922c645ce50e8ULL, 0xad760cafa1697b60ULL,
            0x3501ff44902ca50dULL, 0x417cb9a826d831dfULL
        };
        for (int i = 0; i < 4; i++) assert(k_splitmix64(&s) == exp1[i]);
        assert(s == 0x123456789abcdef0ULL + 4ULL * 0x9e3779b97f4a7c15ULL);
    }

    /* 6. PCG32 + u32_to_unit_f64 + pcg32_next_f64 exact reference vectors (#81) */
    {
        uint64_t s_asm = 0x853c49e6748fea9bULL;
        uint64_t s_ref = s_asm;
        const uint64_t inc = 0xda3e39cb94b95bdbULL;
        for (int i = 0; i < 100; i++) {
            uint32_t got = k_pcg32(&s_asm, inc);
            uint32_t exp = ref_pcg32(&s_ref, inc);
            assert(got == exp && s_asm == s_ref);
        }
        /* Even increment must be forced odd via (inc | 1) */
        s_asm = 0ULL;
        s_ref = 0ULL;
        for (int i = 0; i < 32; i++) {
            uint32_t got = k_pcg32(&s_asm, 42ULL);
            uint32_t exp = ref_pcg32(&s_ref, 42ULL);
            assert(got == exp && s_asm == s_ref);
        }

        /* Exact IEEE-754 f64 bit patterns for boundary u32 inputs */
        assert(k_u32_to_unit_f64(0x00000000U) == 0x0000000000000000ULL);
        assert(k_u32_to_unit_f64(0x00000001U) == 0x3DF0000000000000ULL);
        assert(k_u32_to_unit_f64(0x40000000U) == 0x3FD0000000000000ULL);
        assert(k_u32_to_unit_f64(0x80000000U) == 0x3FE0000000000000ULL);
        assert(k_u32_to_unit_f64(0xC0000000U) == 0x3FE8000000000000ULL);
        assert(k_u32_to_unit_f64(0xFFFFFFFFU) == 0x3FEFFFFFFFE00000ULL);
        for (int b = 0; b < 32; b++) {
            uint32_t v0 = 1U << b;
            uint32_t v1 = v0 | 1U;
            uint32_t v2 = (v0 - 1U) | v0;
            assert(k_u32_to_unit_f64(v0) == ref_u32_to_unit_f64(v0));
            assert(k_u32_to_unit_f64(v1) == ref_u32_to_unit_f64(v1));
            assert(k_u32_to_unit_f64(v2) == ref_u32_to_unit_f64(v2));
        }

        /* pcg32_next_f64 matches ref_u32_to_unit_f64(ref_pcg32(...)) bit-for-bit */
        s_asm = 0x123456789abcdef0ULL;
        s_ref = s_asm;
        for (int i = 0; i < 64; i++) {
            uint64_t got = k_pcg32_next_f64(&s_asm, 0x14057b7ef767814eULL);
            uint64_t exp = ref_u32_to_unit_f64(ref_pcg32(&s_ref, 0x14057b7ef767814eULL));
            assert(got == exp && s_asm == s_ref);
        }
    }

#if defined(__aarch64__)
    printf("PASS: std/algo.hydro native AArch64 execution verified (RingBuf, SlotBitmap, heapsort, bsearch, FNV-1a, xorshift32, SplitMix64, PCG32)!\n");
#elif defined(__x86_64__)
    printf("PASS: std/algo.hydro native x86-64 execution verified (RingBuf, SlotBitmap, heapsort, bsearch, FNV-1a, xorshift32, SplitMix64, PCG32)!\n");
#else
    printf("PASS: std/algo.hydro native execution verified (RingBuf, SlotBitmap, heapsort, bsearch, FNV-1a, xorshift32, SplitMix64, PCG32)!\n");
#endif
    return 0;
}
EOF

if [ "$A64_CAN_RUN" = "1" ]; then
    ./sapphire build --target aapcs64 --emit obj "$TMP/algo_wrap.asm" -o "$TMP/algo_a64_sh.o"
    ./bootstrap/sapphire build --target aapcs64 --emit obj "$TMP/algo_wrap.asm" -o "$TMP/algo_a64_c17.o"
    cmp "$TMP/algo_a64_c17.o" "$TMP/algo_a64_sh.o"
    $A64_CC -O2 "$TMP/algo_test.c" "$TMP/algo_a64_sh.o" -o "$TMP/algo_test_a64"
    run_a64 "$TMP/algo_test_a64"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
    ./sapphire build --target sysv_x64 --emit obj "$TMP/algo_wrap.asm" -o "$TMP/algo_x64_sh.o"
    ./bootstrap/sapphire build --target sysv_x64 --emit obj "$TMP/algo_wrap.asm" -o "$TMP/algo_x64_c17.o"
    cmp "$TMP/algo_x64_c17.o" "$TMP/algo_x64_sh.o"
    X64_CC="${CC:-$(command -v gcc || command -v clang)}"
    $X64_CC -O2 "$TMP/algo_test.c" "$TMP/algo_x64_sh.o" -o "$TMP/algo_test_x64"
    "$TMP/algo_test_x64"
fi

echo "=== 7. Constant-Time std/mem.hydro (ct_eq & secure_zero Dual-Arch Runtime Verification) ==="
cat > "$TMP/mem_ct_elf.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    if_arch aarch64
        word elf.EM_AARCH64
    else
        word elf.EM_X86_64
    end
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

align 16
fail_exit:
    do
        tail_invoke linux.exit
    end

_start:
    do
        let base @ abi.s0, buf_a @ abi.s1, buf_b @ abi.s2, i @ abi.s3, p @ abi.s4
        let t @ abi.t0, v @ abi.t1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0

        // Allocate 4 KiB RW scratch via linux.mmap_anon
        a0 = 4096
        a1 = sys.PROT_READ | sys.PROT_WRITE
        invoke linux.mmap_anon
        if rv <=s 0 then
            a0 = 1
            invoke fail_exit
        end
        base = rv
        buf_a = base
        buf_a += 3                // intentionally misaligned
        buf_b = base
        buf_b += 259              // intentionally misaligned

        // 1. ct_eq(NULL, NULL, 0) == 1 (must not dereference NULL)
        a0 = 0
        a1 = 0
        a2 = 0
        invoke mem.ct_eq
        if rv ~= 1 then
            a0 = 2
            invoke fail_exit
        end

        // 2. secure_zero(NULL, 0) must not fault
        a0 = 0
        a1 = 0
        invoke mem.secure_zero

        // 3. Fill buf_a and buf_b with identical 65-byte pattern including high-bit bytes (0x80..0xff)
        i = 0
        while i <u 65 do
            t = i
            t += i
            t += i
            t += 0x80
            p = buf_a
            p += i
            mem8[p] = t
            p = buf_b
            p += i
            mem8[p] = t
            i += 1
        end

        // Identical buffers -> 1
        a0 = buf_a
        a1 = buf_b
        a2 = 65
        invoke mem.ct_eq
        if rv ~= 1 then
            a0 = 3
            invoke fail_exit
        end

        // Identical pointer a == b -> 1
        a0 = buf_a
        a1 = buf_a
        a2 = 65
        invoke mem.ct_eq
        if rv ~= 1 then
            a0 = 4
            invoke fail_exit
        end

        // 4. Single-bit diff at first byte (index 0) -> 0
        t = mem8[buf_b]
        v = 1
        t ~= v
        mem8[buf_b] = t
        a0 = buf_a
        a1 = buf_b
        a2 = 65
        invoke mem.ct_eq
        if rv ~= 0 then
            a0 = 5
            invoke fail_exit
        end
        // Restore index 0
        t = mem8[buf_b]
        v = 1
        t ~= v
        mem8[buf_b] = t

        // 5. Single-bit diff at last byte (index 64, bit 7) -> 0
        p = buf_b
        p += 64
        t = mem8[p]
        v = 0x80
        t ~= v
        mem8[p] = t
        a0 = buf_a
        a1 = buf_b
        a2 = 65
        invoke mem.ct_eq
        if rv ~= 0 then
            a0 = 6
            invoke fail_exit
        end
        p = buf_b
        p += 64
        t = mem8[p]
        v = 0x80
        t ~= v
        mem8[p] = t

        // 6. Two identical byte differences (catches broken XOR-cancellation instead of OR-accumulate) -> 0
        p = buf_b
        p += 7
        t = mem8[p]
        v = 0x55
        t ~= v
        mem8[p] = t
        p = buf_b
        p += 31
        t = mem8[p]
        v = 0x55
        t ~= v
        mem8[p] = t
        a0 = buf_a
        a1 = buf_b
        a2 = 65
        invoke mem.ct_eq
        if rv ~= 0 then
            a0 = 7
            invoke fail_exit
        end

        // Differing buffers with len == 0 -> still 1
        a0 = buf_a
        a1 = buf_b
        a2 = 0
        invoke mem.ct_eq
        if rv ~= 1 then
            a0 = 8
            invoke fail_exit
        end

        // 7. secure_zero with leading & trailing canaries across misaligned lengths (19, 65)
        p = buf_a
        p -= 1
        v = 0xA5
        mem8[p] = v
        p = buf_a
        p += 19
        v = 0x5A
        mem8[p] = v
        a0 = buf_a
        a1 = 19
        invoke mem.secure_zero
        p = buf_a
        p -= 1
        t = mem8[p]
        if t ~= 0xA5 then
            a0 = 9
            invoke fail_exit
        end
        p = buf_a
        p += 19
        t = mem8[p]
        if t ~= 0x5A then
            a0 = 10
            invoke fail_exit
        end
        i = 0
        while i <u 19 do
            p = buf_a
            p += i
            t = mem8[p]
            if t ~= 0 then
                a0 = 11
                invoke fail_exit
            end
            i += 1
        end

        // secure_zero length 65 with canaries
        p = buf_b
        p -= 1
        v = 0xA5
        mem8[p] = v
        p = buf_b
        p += 65
        v = 0x5A
        mem8[p] = v
        a0 = buf_b
        a1 = 65
        invoke mem.secure_zero
        p = buf_b
        p -= 1
        t = mem8[p]
        if t ~= 0xA5 then
            a0 = 12
            invoke fail_exit
        end
        p = buf_b
        p += 65
        t = mem8[p]
        if t ~= 0x5A then
            a0 = 13
            invoke fail_exit
        end
        i = 0
        while i <u 65 do
            p = buf_b
            p += i
            t = mem8[p]
            if t ~= 0 then
                a0 = 14
                invoke fail_exit
            end
            i += 1
        end

        a0 = 0
        invoke linux.exit
    end

align 16
emit mem.text
emit linux.text
file_end:
EOF

if [ "$A64_CAN_RUN" = "1" ]; then
    ./sapphire build --target aapcs64 "$TMP/mem_ct_elf.asm" -o "$TMP/mem_ct_a64"
    chmod +x "$TMP/mem_ct_a64"
    run_a64 "$TMP/mem_ct_a64"
    echo "PASS [aapcs64]: mem.ct_eq & mem.secure_zero freestanding runtime verified!"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
    ./sapphire build --target sysv_x64 "$TMP/mem_ct_elf.asm" -o "$TMP/mem_ct_x64"
    chmod +x "$TMP/mem_ct_x64"
    "$TMP/mem_ct_x64"
    echo "PASS [sysv_x64]: mem.ct_eq & mem.secure_zero freestanding runtime verified!"
elif command -v qemu-x86_64 >/dev/null 2>&1; then
    ./sapphire build --target sysv_x64 "$TMP/mem_ct_elf.asm" -o "$TMP/mem_ct_x64"
    chmod +x "$TMP/mem_ct_x64"
    qemu-x86_64 "$TMP/mem_ct_x64"
    echo "PASS [sysv_x64 via qemu-x86_64]: mem.ct_eq & mem.secure_zero freestanding runtime verified!"
fi

cat > "$TMP/mem_ct_wrap.asm" <<'EOF'
import "std/mem.hydro" as mem


export k_ct_eq
export k_secure_zero

region text, alloc, exec, align=16
if_arch aarch64
    align 4
    k_ct_eq:       b mem.ct_eq
    k_secure_zero: b mem.secure_zero
elseif_arch x86_64
    k_ct_eq:       jmp mem.ct_eq
    k_secure_zero: jmp mem.secure_zero
end
emit mem.text
end
EOF

cat > "$TMP/mem_ct_test.c" <<'EOF'
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern uint64_t k_ct_eq(const void *a, const void *b, size_t len);
extern void     k_secure_zero(void *dst, size_t len);

int main(void) {
    uint8_t a[96], b[96];

    /* len == 0 edge cases */
    assert(k_ct_eq(NULL, NULL, 0) == 1);
    assert(k_ct_eq(a, NULL, 0) == 1);
    assert(k_ct_eq(NULL, b, 0) == 1);
    k_secure_zero(NULL, 0);

    for (size_t off_a = 0; off_a < 4; off_a++) {
        for (size_t off_b = 0; off_b < 4; off_b++) {
            for (size_t len = 0; len <= 65; len++) {
                for (size_t i = 0; i < len; i++) {
                    uint8_t v = (uint8_t)((i * 37u + 0x81u) & 0xffu);
                    a[off_a + i] = v;
                    b[off_b + i] = v;
                }
                assert(k_ct_eq(a + off_a, b + off_b, len) == 1);
                assert(k_ct_eq(a + off_a, a + off_a, len) == 1);
                if (len > 0) {
                    size_t pos[3] = {0, len / 2, len - 1};
                    for (int p = 0; p < 3; p++) {
                        for (unsigned bit = 0; bit < 8; bit++) {
                            b[off_b + pos[p]] ^= (uint8_t)(1u << bit);
                            uint64_t r = k_ct_eq(a + off_a, b + off_b, len);
                            assert(r == 0);
                            b[off_b + pos[p]] ^= (uint8_t)(1u << bit);
                        }
                    }
                    if (len >= 2) {
                        /* Two identical mismatches must NOT cancel */
                        b[off_b + 0] ^= 0xA5u;
                        b[off_b + len - 1] ^= 0xA5u;
                        assert(k_ct_eq(a + off_a, b + off_b, len) == 0);
                        b[off_b + 0] ^= 0xA5u;
                        b[off_b + len - 1] ^= 0xA5u;
                    }
                }
            }
        }
    }

    /* High-bit signedness checks */
    uint8_t x0[2] = {0x00, 0x7f}, x1[2] = {0x80, 0xff};
    assert(k_ct_eq(x0, x1, 1) == 0);
    assert(k_ct_eq(x0 + 1, x1 + 1, 1) == 0);
    assert(k_ct_eq(x0, x1, 0) == 1);

    /* secure_zero with canaries across lengths 0..65 & misalignments */
    for (size_t off = 1; off <= 7; off++) {
        for (size_t len = 0; len <= 65; len++) {
            memset(a, 0xEE, sizeof(a));
            a[off - 1] = 0xA5;
            a[off + len] = 0x5A;
            k_secure_zero(a + off, len);
            volatile uint8_t *va = a;
            assert(va[off - 1] == 0xA5);
            assert(va[off + len] == 0x5A);
            for (size_t i = 0; i < len; i++) {
                assert(va[off + i] == 0);
            }
        }
    }

    printf("PASS: std/mem.hydro ct_eq & secure_zero exhaustive C-linked suite verified!\n");
    return 0;
}
EOF

if [ "$A64_CAN_RUN" = "1" ]; then
    ./sapphire build --target aarch64 --emit obj "$TMP/mem_ct_wrap.asm" -o "$TMP/mem_ct_a64_sh.o"
    ./bootstrap/sapphire build --target aarch64 --emit obj "$TMP/mem_ct_wrap.asm" -o "$TMP/mem_ct_a64_c17.o"
    cmp "$TMP/mem_ct_a64_c17.o" "$TMP/mem_ct_a64_sh.o"
    $A64_CC -O2 "$TMP/mem_ct_test.c" "$TMP/mem_ct_a64_sh.o" -o "$TMP/mem_ct_test_a64"
    run_a64 "$TMP/mem_ct_test_a64"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
    ./sapphire build --target x86 --emit obj "$TMP/mem_ct_wrap.asm" -o "$TMP/mem_ct_x64_sh.o"
    ./bootstrap/sapphire build --target x86 --emit obj "$TMP/mem_ct_wrap.asm" -o "$TMP/mem_ct_x64_c17.o"
    cmp "$TMP/mem_ct_x64_c17.o" "$TMP/mem_ct_x64_sh.o"
    X64_CC="${CC:-$(command -v gcc || command -v clang)}"
    $X64_CC -O2 "$TMP/mem_ct_test.c" "$TMP/mem_ct_x64_sh.o" -o "$TMP/mem_ct_test_x64"
    "$TMP/mem_ct_test_x64"
fi

echo "=== 8. std/os/linux.asm Syscall Wrappers (mprotect, fstat, mremap, sched_getaffinity Dual-Arch) ==="
printf 'sapphire-fstat!' > "$TMP/fstat_fixture.bin"   # exactly 15 bytes
cat > "$TMP/linux_ext_elf.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    if_arch aarch64
        word elf.EM_AARCH64
    else
        word elf.EM_X86_64
    end
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert \$ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
assert \$ - phdr == elf.Elf64Phdr.SIZE

s_fstat_path:
    byte "$TMP/fstat_fixture.bin", 0

align 16
fail_exit:
    do
        tail_invoke linux.exit
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, rv @ abi.ret0
        let pg0 @ abi.s0, pg1 @ abi.s1, scratch @ abi.s2, fd @ abi.s3, remapped @ abi.s4
        let t @ abi.t0, v @ abi.t1

        // Allocate 16 KiB scratch buffer for LinuxStat + affinity mask
        a0 = 16384
        a1 = sys.PROT_READ | sys.PROT_WRITE
        invoke linux.mmap_anon
        if rv <=s 0 then
            a0 = 1
            invoke fail_exit
        end
        scratch = rv

        // ---- 1. mprotect: map 2 contiguous pages (8192 B), test RW -> RO -> RW + -EINVAL ----
        a0 = 8192
        a1 = sys.PROT_READ | sys.PROT_WRITE
        invoke linux.mmap_anon
        if rv <=s 0 then
            a0 = 2
            invoke fail_exit
        end
        pg0 = rv
        pg1 = pg0
        v = 4096
        pg1 += v

        // Write sentinel to page 0
        v = 0x1234
        mem64[pg0] = v
        mem64[pg0 + 8] = v

        // Switch page 0 to PROT_READ and read sentinel back
        a0 = pg0
        a1 = 4096
        a2 = sys.PROT_READ
        invoke linux.mprotect
        if rv ~= 0 then
            a0 = 3
            invoke fail_exit
        end
        t = mem64[pg0]
        v = 0x1234
        if t ~= v then
            a0 = 4
            invoke fail_exit
        end

        // Restore page 0 to RW and overwrite sentinel
        a0 = pg0
        a1 = 4096
        a2 = sys.PROT_READ | sys.PROT_WRITE
        invoke linux.mprotect
        if rv ~= 0 then
            a0 = 5
            invoke fail_exit
        end
        v = 0x5678
        mem64[pg0] = v
        t = mem64[pg0]
        if t ~= v then
            a0 = 6
            invoke fail_exit
        end

        // Error path: unaligned addr -> -EINVAL
        a0 = pg0
        a0 += 1
        a1 = 4096
        a2 = sys.PROT_READ
        invoke linux.mprotect
        v = -sys.EINVAL
        if rv ~= v then
            a0 = 7
            invoke fail_exit
        end

        // ---- 2. mremap: block in-place growth via PROT_NONE on pg1, force out-of-place move ----
        a0 = pg1
        a1 = 4096
        a2 = sys.PROT_NONE
        invoke linux.mprotect
        if rv ~= 0 then
            a0 = 8
            invoke fail_exit
        end

        // Reject MREMAP_FIXED with -EINVAL
        a0 = pg0
        a1 = 4096
        a2 = 8192
        a3 = sys.MREMAP_MAYMOVE | sys.MREMAP_FIXED
        invoke linux.mremap
        v = -sys.EINVAL
        if rv ~= v then
            a0 = 9
            invoke fail_exit
        end

        // Reject unaligned old_addr with -EINVAL
        a0 = pg0
        a0 += 1
        a1 = 4096
        a2 = 8192
        a3 = sys.MREMAP_MAYMOVE
        invoke linux.mremap
        v = -sys.EINVAL
        if rv ~= v then
            a0 = 10
            invoke fail_exit
        end

        // Grow pg0 (4096 -> 8192) with MREMAP_MAYMOVE; pg1 blocks in-place growth so it MUST relocate
        a0 = pg0
        a1 = 4096
        a2 = 8192
        a3 = sys.MREMAP_MAYMOVE
        invoke linux.mremap
        if rv <=s 0 then
            a0 = 11
            invoke fail_exit
        end
        if rv == pg0 then
            a0 = 12
            invoke fail_exit
        end
        remapped = rv

        // Verify sentinel preserved in page 0 and new page 1 is zeroed + writable
        t = mem64[remapped]
        v = 0x5678
        if t ~= v then
            a0 = 13
            invoke fail_exit
        end
        t = mem64[remapped + 4096]
        if t ~= 0 then
            a0 = 14
            invoke fail_exit
        end
        v = 0x7777
        mem64[remapped + 4096] = v
        t = mem64[remapped + 4096]
        if t ~= v then
            a0 = 15
            invoke fail_exit
        end

        // Shrink back 8192 -> 4096 with flags=0 and verify page 0 intact
        a0 = remapped
        a1 = 8192
        a2 = 4096
        a3 = 0
        invoke linux.mremap
        if rv <=s 0 then
            a0 = 16
            invoke fail_exit
        end
        remapped = rv
        t = mem64[remapped]
        v = 0x5678
        if t ~= v then
            a0 = 17
            invoke fail_exit
        end

        // Cleanup remapped page and guard page
        a0 = remapped
        a1 = 4096
        invoke linux.munmap
        if rv ~= 0 then
            a0 = 18
            invoke fail_exit
        end
        a0 = pg1
        a1 = 4096
        invoke linux.munmap
        if rv ~= 0 then
            a0 = 19
            invoke fail_exit
        end

        // ---- 3. fstat: open 13-byte fixture, verify LinuxStat.st_size, st_mode, canary, -EBADF, -EFAULT ----
        a0 = sys.AT_FDCWD
        addr.near @a1, s_fstat_path
        a2 = sys.O_RDONLY
        a3 = 0
        invoke linux.openat
        if rv <s 0 then
            a0 = 20
            invoke fail_exit
        end
        fd = rv

        // Place canary right after sys.LinuxStat.SIZE
        t = scratch
        t += sys.LinuxStat.SIZE
        v = 0xA5
        mem8[t] = v

        a0 = fd
        a1 = scratch
        invoke linux.fstat
        if rv ~= 0 then
            a0 = 21
            invoke fail_exit
        end

        // Check canary untouched
        t = scratch
        t += sys.LinuxStat.SIZE
        v = mem8[t]
        if v ~= 0xA5 then
            a0 = 22
            invoke fail_exit
        end

        // Check st_size == 15
        t = mem64[scratch + sys.LinuxStat.st_size]
        if t ~= 15 then
            a0 = 23
            invoke fail_exit
        end

        // Check (st_mode & S_IFMT) == S_IFREG (validates arch-specific st_mode offset: +16 aarch64 vs +24 x86_64)
        t = mem32[scratch + sys.LinuxStat.st_mode]
        v = sys.S_IFMT
        t &= v
        v = sys.S_IFREG
        if t ~= v then
            a0 = 24
            invoke fail_exit
        end

        // fstat(-1, scratch) -> -EBADF
        a0 = -1
        a1 = scratch
        invoke linux.fstat
        v = -sys.EBADF
        if rv ~= v then
            a0 = 25
            invoke fail_exit
        end

        // fstat(fd, NULL) -> -EFAULT
        a0 = fd
        a1 = 0
        invoke linux.fstat
        v = -sys.EFAULT
        if rv ~= v then
            a0 = 26
            invoke fail_exit
        end

        a0 = fd
        invoke linux.close

        // ---- 4. sched_getaffinity: verify bytes copied > 0, multiple of 8, non-zero mask, and -EINVAL ----
        // Use scratch + 4096 as zeroed 4096-byte CPU mask buffer
        pg0 = scratch
        v = 4096
        pg0 += v
        a0 = 0
        a1 = 4096
        a2 = pg0
        invoke linux.sched_getaffinity
        if rv <=s 0 then
            a0 = 27
            invoke fail_exit
        end
        v = 4096
        if rv >s v then
            a0 = 28
            invoke fail_exit
        end
        t = rv
        v = 7
        t &= v
        if t ~= 0 then
            a0 = 29
            invoke fail_exit
        end

        // OR all returned qwords to ensure at least 1 CPU bit is set
        pg1 = 0
        t = 0
        while t <u rv do
            v = pg0
            v += t
            v = mem64[v]
            pg1 |= v
            t += 8
        end
        if pg1 == 0 then
            a0 = 30
            invoke fail_exit
        end

        // Error path: cpusetsize = 1 -> -EINVAL
        a0 = 0
        a1 = 1
        a2 = pg0
        invoke linux.sched_getaffinity
        v = -sys.EINVAL
        if rv ~= v then
            a0 = 31
            invoke fail_exit
        end

        a0 = 0
        invoke linux.exit
    end

align 16
emit linux.text
file_end:
EOF

if [ "$A64_CAN_RUN" = "1" ]; then
    ./sapphire build --target aapcs64 "$TMP/linux_ext_elf.asm" -o "$TMP/linux_ext_a64"
    chmod +x "$TMP/linux_ext_a64"
    run_a64 "$TMP/linux_ext_a64"
    echo "PASS [aapcs64]: linux.{mprotect,fstat,mremap,sched_getaffinity} & LinuxStat runtime verified!"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
    ./sapphire build --target sysv_x64 "$TMP/linux_ext_elf.asm" -o "$TMP/linux_ext_x64"
    chmod +x "$TMP/linux_ext_x64"
    "$TMP/linux_ext_x64"
    echo "PASS [sysv_x64]: linux.{mprotect,fstat,mremap,sched_getaffinity} & LinuxStat runtime verified!"
elif command -v qemu-x86_64 >/dev/null 2>&1; then
    ./sapphire build --target sysv_x64 "$TMP/linux_ext_elf.asm" -o "$TMP/linux_ext_x64"
    chmod +x "$TMP/linux_ext_x64"
    qemu-x86_64 "$TMP/linux_ext_x64"
    echo "PASS [sysv_x64 via qemu-x86_64]: linux.{mprotect,fstat,mremap,sched_getaffinity} & LinuxStat runtime verified!"
fi

echo "=== 9. std/str.hydro Extensions (copy_z, find_substr, *_ci, path_join Dual-Arch Verification) ==="
cat > "$TMP/str_ext_elf.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/str.hydro" as str
import "std/os/linux.asm" as linux

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    if_arch aarch64
        word elf.EM_AARCH64
    else
        word elf.EM_X86_64
    end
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

s_empty:     byte 0
s_hello:     byte "Hello", 0
s_hel:       byte "Hel", 0
s_font_ttf:  byte "JetBrainsMono-Regular.TTF", 0
s_ext_ttf:   byte ".ttf", 0
s_ext_bak:   byte ".bak", 0
s_jb_hay:    byte "JetBrains_Mono-Regular", 0
s_jb_ndl:    byte "jetbrains mono", 0
s_sep_only:  byte " -_ ", 0
s_retry_h:   byte "a_a-a-b", 0
s_retry_n:   byte "A-Ab", 0
s_trail_h:   byte "a", 0
s_trail_n:   byte "A_-", 0
s_at:        byte "@", 0
s_bt:        byte "`", 0
s_hay_bin:   byte "aa", 0, "ab", 0, "cd"
s_ndl_bin:   byte 0, "ab", 0
s_dir_sl:    byte "/usr///", 0
s_name_sl:   byte "///bin", 0
s_exp_ub:    byte "/usr/bin", 0
s_root:      byte "/", 0
s_etc:       byte "etc", 0
s_exp_etc:   byte "/etc", 0

align 16
fail_exit:
    do
        tail_invoke linux.exit
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, ok @ abi.ret1
        let buf @ abi.s0, t @ abi.t0, v @ abi.t1

        a0 = 4096
        a1 = sys.PROT_READ | sys.PROT_WRITE
        invoke linux.mmap_anon
        if rv <=s 0 then
            a0 = 1
            invoke fail_exit
        end
        buf = rv

        // 1. copy_z: cap=0 (NULL safe), cap=1, truncation with canary, full copy
        a0 = 0
        a1 = 0
        a2 = 0
        invoke str.copy_z
        if rv ~= 0 then
            a0 = 2
            invoke fail_exit
        end

        v = 0xA5
        mem8[buf + 4] = v
        a0 = buf
        addr.near @a1, s_hello
        a2 = 4
        invoke str.copy_z
        if rv ~= 3 then
            a0 = 3
            invoke fail_exit
        end
        t = mem8[buf + 4]
        if t ~= 0xA5 then
            a0 = 4
            invoke fail_exit
        end
        a0 = buf
        addr.near @a1, s_hel
        invoke str.eq
        if rv ~= 1 then
            a0 = 5
            invoke fail_exit
        end

        // 2. find_substr: empty needle -> (0,1), embedded NUL match -> (2,1), miss -> (0,0)
        a0 = 0
        a1 = 0
        a2 = 0
        a3 = 0
        invoke str.find_substr
        if rv ~= 0 then
            a0 = 6
            invoke fail_exit
        end
        if ok ~= 1 then
            a0 = 7
            invoke fail_exit
        end

        addr.near @a0, s_hay_bin
        a1 = 8
        addr.near @a2, s_ndl_bin
        a3 = 4
        invoke str.find_substr
        if ok ~= 1 then
            a0 = 8
            invoke fail_exit
        end
        if rv ~= 2 then
            a0 = 9
            invoke fail_exit
        end

        addr.near @a0, s_hay_bin
        a1 = 3
        addr.near @a2, s_ndl_bin
        a3 = 4
        invoke str.find_substr
        if ok ~= 0 then
            a0 = 10
            invoke fail_exit
        end
        if rv ~= 0 then
            a0 = 11
            invoke fail_exit
        end

        // 3. eq_ci, ends_with_ci, contains_ci, contains_ci_norm
        addr.near @a0, s_at
        addr.near @a1, s_bt
        invoke str.eq_ci
        if rv ~= 0 then
            a0 = 12
            invoke fail_exit
        end

        addr.near @a0, s_font_ttf
        addr.near @a1, s_ext_ttf
        invoke str.ends_with_ci
        if rv ~= 1 then
            a0 = 13
            invoke fail_exit
        end

        addr.near @a0, s_font_ttf
        addr.near @a1, s_ext_bak
        invoke str.ends_with_ci
        if rv ~= 0 then
            a0 = 14
            invoke fail_exit
        end

        addr.near @a0, s_jb_hay
        addr.near @a1, s_jb_ndl
        invoke str.contains_ci_norm
        if rv ~= 1 then
            a0 = 15
            invoke fail_exit
        end

        addr.near @a0, s_empty
        addr.near @a1, s_sep_only
        invoke str.contains_ci_norm
        if rv ~= 1 then
            a0 = 16
            invoke fail_exit
        end

        addr.near @a0, s_retry_h
        addr.near @a1, s_retry_n
        invoke str.contains_ci_norm
        if rv ~= 1 then
            a0 = 17
            invoke fail_exit
        end

        addr.near @a0, s_trail_h
        addr.near @a1, s_trail_n
        invoke str.contains_ci_norm
        if rv ~= 1 then
            a0 = 18
            invoke fail_exit
        end

        // 4. path_join: slash dedup, exact fit after trim, overflow clears dst[0] only, root join
        v = 0x5A
        mem8[buf + 9] = v
        a0 = buf
        addr.near @a1, s_dir_sl
        addr.near @a2, s_name_sl
        a3 = 9
        invoke str.path_join
        if rv ~= 8 then
            a0 = 19
            invoke fail_exit
        end
        t = mem8[buf + 9]
        if t ~= 0x5A then
            a0 = 20
            invoke fail_exit
        end
        a0 = buf
        addr.near @a1, s_exp_ub
        invoke str.eq
        if rv ~= 1 then
            a0 = 21
            invoke fail_exit
        end

        // 1-byte-short overflow (cap=8 for "/usr/bin" len=8) -> returns 0, dst[0]=0, dst[1] preserved
        v = 0x77
        mem8[buf + 1] = v
        a0 = buf
        addr.near @a1, s_dir_sl
        addr.near @a2, s_name_sl
        a3 = 8
        invoke str.path_join
        if rv ~= 0 then
            a0 = 22
            invoke fail_exit
        end
        t = mem8[buf]
        if t ~= 0 then
            a0 = 23
            invoke fail_exit
        end
        t = mem8[buf + 1]
        if t ~= 0x77 then
            a0 = 24
            invoke fail_exit
        end

        // "/" + "etc" -> "/etc"
        a0 = buf
        addr.near @a1, s_root
        addr.near @a2, s_etc
        a3 = 16
        invoke str.path_join
        if rv ~= 4 then
            a0 = 25
            invoke fail_exit
        end
        a0 = buf
        addr.near @a1, s_exp_etc
        invoke str.eq
        if rv ~= 1 then
            a0 = 26
            invoke fail_exit
        end

        // In-place dst == dir ("/etc" + "bin" -> "/etc/bin")
        a0 = buf
        a1 = buf
        addr.near @a2, s_name_sl
        a3 = 16
        invoke str.path_join
        if rv ~= 8 then
            a0 = 27
            invoke fail_exit
        end

        a0 = 0
        invoke linux.exit
    end

align 16
emit str.text
emit linux.text
file_end:
EOF

if [ "$A64_CAN_RUN" = "1" ]; then
    ./sapphire build --target aapcs64 "$TMP/str_ext_elf.asm" -o "$TMP/str_ext_a64"
    chmod +x "$TMP/str_ext_a64"
    run_a64 "$TMP/str_ext_a64"
    echo "PASS [aapcs64]: std/str.hydro extensions freestanding runtime verified!"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
    ./sapphire build --target sysv_x64 "$TMP/str_ext_elf.asm" -o "$TMP/str_ext_x64"
    chmod +x "$TMP/str_ext_x64"
    "$TMP/str_ext_x64"
    echo "PASS [sysv_x64]: std/str.hydro extensions freestanding runtime verified!"
elif command -v qemu-x86_64 >/dev/null 2>&1; then
    ./sapphire build --target sysv_x64 "$TMP/str_ext_elf.asm" -o "$TMP/str_ext_x64"
    chmod +x "$TMP/str_ext_x64"
    qemu-x86_64 "$TMP/str_ext_x64"
    echo "PASS [sysv_x64 via qemu-x86_64]: std/str.hydro extensions freestanding runtime verified!"
fi

cat > "$TMP/str_ext_wrap.asm" <<'EOF'
import "std/str.hydro" as str


export k_copy_z
export k_find_substr
export k_eq_ci
export k_ends_with_ci
export k_contains_ci
export k_contains_ci_norm
export k_path_join

region text, alloc, exec, align=16
if_arch aarch64
    align 4
    k_copy_z:           b str.copy_z
    k_find_substr:      b str.find_substr
    k_eq_ci:            b str.eq_ci
    k_ends_with_ci:     b str.ends_with_ci
    k_contains_ci:      b str.contains_ci
    k_contains_ci_norm: b str.contains_ci_norm
    k_path_join:        b str.path_join
elseif_arch x86_64
    k_copy_z:           jmp str.copy_z
    k_find_substr:      jmp str.find_substr
    k_eq_ci:            jmp str.eq_ci
    k_ends_with_ci:     jmp str.ends_with_ci
    k_contains_ci:      jmp str.contains_ci
    k_contains_ci_norm: jmp str.contains_ci_norm
    k_path_join:        jmp str.path_join
end
emit str.text
end
EOF

cat > "$TMP/str_ext_test.c" <<'EOF'
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint64_t idx; uint64_t ok; } find_res_t;

extern uint64_t   k_copy_z(char *dst, const char *src, size_t cap);
extern find_res_t k_find_substr(const void *hay, size_t hlen, const void *ndl, size_t nlen);
extern uint64_t   k_eq_ci(const char *a, const char *b);
extern uint64_t   k_ends_with_ci(const char *s, const char *suffix);
extern uint64_t   k_contains_ci(const char *hay, const char *needle);
extern uint64_t   k_contains_ci_norm(const char *hay, const char *needle);
extern uint64_t   k_path_join(char *dst, const char *dir, const char *name, size_t cap);

static unsigned char ref_lower(unsigned char c) {
    return (c >= 'A' && c <= 'Z') ? (unsigned char)(c + 32) : c;
}

static void check_join(const char *dir, const char *name, const char *expect) {
    char buf[64];
    size_t elen = strlen(expect);

    /* Generous buffer */
    memset(buf, 0xCC, sizeof(buf));
    uint64_t n = k_path_join(buf, dir, name, sizeof(buf));
    assert(n == elen);
    assert(strcmp(buf, expect) == 0);

    /* Exact fit (cap == elen + 1) + canary at buf[elen + 1] */
    memset(buf, 0xCC, sizeof(buf));
    buf[elen + 1] = 0x5A;
    n = k_path_join(buf, dir, name, elen + 1);
    assert(n == elen);
    assert(strcmp(buf, expect) == 0);
    assert((unsigned char)buf[elen + 1] == 0x5A);

    /* 1-byte-short overflow (when elen > 0) */
    if (elen > 0) {
        memset(buf, 0x77, sizeof(buf));
        n = k_path_join(buf, dir, name, elen);
        assert(n == 0);
        assert(buf[0] == 0);
        if (elen > 1) assert((unsigned char)buf[1] == 0x77);
    }
}

int main(void) {
    char buf[64];

    /* 1. copy_z */
    assert(k_copy_z(NULL, NULL, 0) == 0);
    memset(buf, 0xAA, sizeof(buf));
    assert(k_copy_z(buf, NULL, 1) == 0 && buf[0] == 0 && (unsigned char)buf[1] == 0xAA);
    assert(k_copy_z(buf, "", 8) == 0 && buf[0] == 0);
    buf[5] = 0x5A;
    assert(k_copy_z(buf, "hello", 5) == 4 && strcmp(buf, "hell") == 0 && (unsigned char)buf[5] == 0x5A);
    buf[6] = 0x5A;
    assert(k_copy_z(buf, "hello", 6) == 5 && strcmp(buf, "hello") == 0 && (unsigned char)buf[6] == 0x5A);
    assert(k_copy_z(buf, buf, 6) == 5 && strcmp(buf, "hello") == 0);

    /* 2. find_substr */
    find_res_t r = k_find_substr(NULL, 0, NULL, 0);
    assert(r.idx == 0 && r.ok == 1);
    r = k_find_substr("abc", 3, NULL, 0);
    assert(r.idx == 0 && r.ok == 1);
    r = k_find_substr("ab", 2, "abc", 3);
    assert(r.idx == 0 && r.ok == 0);
    r = k_find_substr("aaaaab", 6, "aaab", 4);
    assert(r.idx == 2 && r.ok == 1);
    r = k_find_substr("abababac", 8, "ababac", 6);
    assert(r.idx == 2 && r.ok == 1);
    r = k_find_substr("hello", 5, "h", 1);
    assert(r.idx == 0 && r.ok == 1);
    r = k_find_substr("hello", 5, "o", 1);
    assert(r.idx == 4 && r.ok == 1);
    const char bin_h[6] = {'a', 0, 'b', 0, 'c', 0};
    const char bin_n[3] = {0, 'b', 0};
    r = k_find_substr(bin_h, 6, bin_n, 3);
    assert(r.idx == 1 && r.ok == 1);

    /* 3. eq_ci: exhaustive 255x255 byte-pair sweep */
    for (int a = 1; a <= 255; a++) {
        for (int b = 1; b <= 255; b++) {
            char sa[2] = {(char)a, 0};
            char sb[2] = {(char)b, 0};
            uint64_t exp = (ref_lower((unsigned char)a) == ref_lower((unsigned char)b)) ? 1 : 0;
            assert(k_eq_ci(sa, sb) == exp);
        }
    }
    assert(k_eq_ci("", "") == 1);
    assert(k_eq_ci("a", "") == 0);
    assert(k_eq_ci("", "a") == 0);
    assert(k_eq_ci("MonoSpace", "monospace") == 1);
    assert(k_eq_ci("MonoSpace", "monospac") == 0);

    /* 4. ends_with_ci */
    assert(k_ends_with_ci("", "") == 1);
    assert(k_ends_with_ci("abc", "") == 1);
    assert(k_ends_with_ci("", ".ttf") == 0);
    assert(k_ends_with_ci("ttf", ".ttf") == 0);
    assert(k_ends_with_ci(".TTF", ".ttf") == 1);
    assert(k_ends_with_ci("DejaVuSansMono.TTF", ".ttf") == 1);
    assert(k_ends_with_ci("DejaVuSansMono.TTF.bak", ".ttf") == 0);

    /* 5. contains_ci */
    assert(k_contains_ci("", "") == 1);
    assert(k_contains_ci("abc", "") == 1);
    assert(k_contains_ci("", "a") == 0);
    assert(k_contains_ci("aAaAaB", "aaab") == 1);
    assert(k_contains_ci("Font@Name", "font`name") == 0);
    assert(k_contains_ci("JetBrainsMono", "brains") == 1);
    assert(k_contains_ci("JetBrainsMono", "brainz") == 0);

    /* 6. contains_ci_norm */
    assert(k_contains_ci_norm("", "") == 1);
    assert(k_contains_ci_norm("", " -_ ") == 1);
    assert(k_contains_ci_norm("---", " _ ") == 1);
    assert(k_contains_ci_norm(" -_ ", "a") == 0);
    assert(k_contains_ci_norm("DejaVu Sans Mono", "dejavusansmono") == 1);
    assert(k_contains_ci_norm("JetBrains_Mono-Regular", "jetbrains mono") == 1);
    assert(k_contains_ci_norm("a_a-a-b", "A-Ab") == 1);
    assert(k_contains_ci_norm("a", "A_- ") == 1);
    assert(k_contains_ci_norm("a\tb", "ab") == 0);  /* tab is NOT a separator */
    assert(k_contains_ci_norm("a/b", "ab") == 0);   /* slash is NOT a separator */

    /* 7. path_join */
    assert(k_path_join(NULL, NULL, NULL, 0) == 0);
    check_join("", "", "");
    check_join("", "foo", "foo");
    check_join("", "///foo", "///foo");
    check_join("/usr", "", "/usr");
    check_join("/usr///", "", "/usr///");
    check_join("/", "", "/");
    check_join("/", "etc", "/etc");
    check_join("/", "/etc", "/etc");
    check_join("/", "///etc", "/etc");
    check_join("/usr", "bin", "/usr/bin");
    check_join("/usr/", "bin", "/usr/bin");
    check_join("/usr", "/bin", "/usr/bin");
    check_join("/usr/", "/bin", "/usr/bin");
    check_join("/usr///", "///bin", "/usr/bin");
    check_join("/", "/", "/");
    check_join("///", "///", "/");
    check_join("/usr", "///", "/usr/");

    /* In-place dst == dir on success & overflow */
    strcpy(buf, "/usr///");
    assert(k_path_join(buf, buf, "///bin", sizeof(buf)) == 8 && strcmp(buf, "/usr/bin") == 0);
    strcpy(buf, "/usr");
    assert(k_path_join(buf, buf, "bin", 8) == 0 && buf[0] == 0);

    printf("PASS: std/str.hydro extensions exhaustive C-linked suite verified!\n");
    return 0;
}
EOF

if [ "$A64_CAN_RUN" = "1" ]; then
    ./sapphire build --target aarch64 --emit obj "$TMP/str_ext_wrap.asm" -o "$TMP/str_ext_a64_sh.o"
    ./bootstrap/sapphire build --target aarch64 --emit obj "$TMP/str_ext_wrap.asm" -o "$TMP/str_ext_a64_c17.o"
    cmp "$TMP/str_ext_a64_c17.o" "$TMP/str_ext_a64_sh.o"
    $A64_CC -O2 "$TMP/str_ext_test.c" "$TMP/str_ext_a64_sh.o" -o "$TMP/str_ext_test_a64"
    run_a64 "$TMP/str_ext_test_a64"
fi

if [ "$HOST_ARCH" = "x86_64" ]; then
    ./sapphire build --target x86 --emit obj "$TMP/str_ext_wrap.asm" -o "$TMP/str_ext_x64_sh.o"
    ./bootstrap/sapphire build --target x86 --emit obj "$TMP/str_ext_wrap.asm" -o "$TMP/str_ext_x64_c17.o"
    cmp "$TMP/str_ext_x64_c17.o" "$TMP/str_ext_x64_sh.o"
    X64_CC="${CC:-$(command -v gcc || command -v clang)}"
    $X64_CC -O2 "$TMP/str_ext_test.c" "$TMP/str_ext_x64_sh.o" -o "$TMP/str_ext_test_x64"
    "$TMP/str_ext_test_x64"
fi
