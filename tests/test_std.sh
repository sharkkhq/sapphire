#!/usr/bin/env bash
set -euo pipefail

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
    // ioctl on invalid fd (-1) must return -EBADF
    mov x0, -1
    mov x1, 0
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
out=$("$TMP/std_rt_sh")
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
if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/mem.asm std/str.asm std/math.asm std/arena.asm std/fmt.asm; then
    echo "FAIL: Layer 1 module must be genuinely freestanding (no OS/syscall references)"; exit 1
fi
# Disassemble full x86-64 std/ output cleanly via kyogre dis
./bootstrap/kyogre dis --arch x86 --bits 64 --org 0x400000 "$TMP/all_x86_c.bin" > "$TMP/all_x86.dis"
if grep -q 'db 0x' "$TMP/all_x86.dis"; then
    echo "FAIL: x86-64 std/ disassembly contained undecoded bytes"; exit 1
fi
echo "PASS: Layer 0/1 freestanding boundaries enforced and x86-64 std/ disassembles cleanly!"
