#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp8_sha256.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp8_sapphire_env.asm

# 1. Cross-ABI strict contract verification for all 35 routines in src/debug_info.asm
cat > "$TMP/wp8_contracts.asm" <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire
import "tests/difftest/fixtures/wp8_frames_consts.asm" as frames
import "tests/difftest/fixtures/wp8_elf_consts.asm" as elf64_obj
import "tests/difftest/fixtures/wp8_shdr_consts.asm" as shdr
import "std/gpu/shader_ir.hydro" as shir
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp8_core_stub.asm" as core
include once "src/debug_info.asm" as debug_info
EOF

for abi in sysv_x64 aapcs64; do
    out="$("$KY" check --target "$abi" --contracts -I "$TMP/env" -I "$ROOT" "$TMP/wp8_contracts.asm")"
    cnt="$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] debug_info\.' || true)"
    if [ "$cnt" -ne 49 ] || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: WP8 strict contracts on $abi (got $cnt/49):"
        printf '%s\n' "$out"
        exit 1
    fi
done
echo "  PASS: WP8 strict contracts: 49/49 debug_info.* PROVEN (0 findings) on both sysv_x64 and aapcs64"

# 2. Standalone portable ELF64 driver calling debug_info.sha256_compute on stdin (up to 2 MiB) and writing 32-byte digest to stdout
cat > "$TMP/sha256_driver.asm" <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire
import "tests/difftest/fixtures/wp8_frames_consts.asm" as frames
import "tests/difftest/fixtures/wp8_elf_consts.asm" as elf64_obj
import "tests/difftest/fixtures/wp8_shdr_consts.asm" as shdr
import "std/gpu/shader_ir.hydro" as shir

org 0x400000
ehdr:
    byte 0x7f, "ELF", 2, 1, 1, 0
    fill 8, 0
    word elf.ET_EXEC
    if_arch aarch64
        word elf.EM_AARCH64
    elseif_arch x86
        word elf.EM_X86_64
    end
    dword 1
    qword _start
    qword 64
    qword 0
    dword 0
    word 64
    word 56
    word 1
    word 0
    word 0
    word 0
phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000

align 4
_start:
    // mmap 2 MiB RW buffer for stdin + 32B digest at offset 0x200000 - 64
    if_arch aarch64
        mov x0, 0
        movz x1, 0x20, lsl 16
        mov x2, 3
        mov x3, 0x22
        mov x4, -1
        mov x5, 0
        mov x8, lsys.SYS_MMAP
        svc 0
        mov x19, x0             // buf
        mov x20, 0              // total_len
    .rd_a64:
        mov x0, 0
        add x1, x19, x20
        movz x2, 0x10, lsl 16
        mov x8, lsys.SYS_READ
        svc 0
        cmp x0, 0
        b.le .rd_done_a64
        add x20, x20, x0
        b .rd_a64
    .rd_done_a64:
        mov x0, x19
        mov x1, x20
        movz x2, 0x1f, lsl 16
        add x2, x19, x2         // out32 at buf + 0x1f0000
        mov x21, x2
        bl debug_info.sha256_compute
        mov x0, 1
        mov x1, x21
        mov x2, 32
        mov x8, lsys.SYS_WRITE
        svc 0
        mov x0, 0
        mov x8, lsys.SYS_EXIT
        svc 0
    elseif_arch x86
        and rsp, -16
        mov eax, lsys.SYS_MMAP
        xor edi, edi
        mov esi, 0x200000
        mov edx, 3
        mov r10d, 0x22
        mov r8, -1
        xor r9d, r9d
        syscall
        mov rbx, rax            // buf
        xor r12d, r12d          // total_len
    .rd_x64:
        mov eax, lsys.SYS_READ
        xor edi, edi
        lea rsi, [rbx + r12]
        mov edx, 0x10000
        syscall
        test rax, rax
        jle .rd_done_x64
        add r12, rax
        jmp .rd_x64
    .rd_done_x64:
        mov rdi, rbx
        mov rsi, r12
        lea rdx, [rbx + 0x1f0000]
        mov r13, rdx
        call debug_info.sha256_compute
        mov eax, lsys.SYS_WRITE
        mov edi, 1
        mov rsi, r13
        mov edx, 32
        syscall
        mov eax, lsys.SYS_EXIT
        xor edi, edi
        syscall
    end

align 4
include once "tests/difftest/fixtures/wp8_sys_stub.asm" as sys
align 4
include once "tests/difftest/fixtures/wp8_core_stub.asm" as core
align 4
include once "src/debug_info.asm" as debug_info

align 8
file_end:
EOF

"$KY" build --target sysv_x64 -I "$TMP/env" -I "$ROOT" "$TMP/sha256_driver.asm" -o "$TMP/sha256_x64"
"$KY" build --target aapcs64  -I "$TMP/env" -I "$ROOT" "$TMP/sha256_driver.asm" -o "$TMP/sha256_a64"
chmod +x "$TMP/sha256_x64" "$TMP/sha256_a64"

python3 - "$TMP/sha256_x64" "$TMP/sha256_a64" <<'PYEOF'
import subprocess, sys, hashlib, random

bin_x64, bin_a64 = sys.argv[1], sys.argv[2]
rng = random.Random(20260401)

vectors = [
    ("nist_empty", b""),
    ("nist_abc", b"abc"),
    ("nist_448b", b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    ("nist_896b", b"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"),
    ("nist_1M_a", b"a" * 1000000),
]
for sz in [1, 2, 7, 15, 31, 32, 54, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 129, 255, 512, 1024, 4096, 16384, 65536]:
    vectors.append((f"rand_{sz}", rng.randbytes(sz)))

for name, data in vectors:
    exp = subprocess.run(["sha256sum"], input=data, capture_output=True, check=True).stdout.split()[0].decode()
    assert exp == hashlib.sha256(data).hexdigest()
    got_x64 = subprocess.run([bin_x64], input=data, capture_output=True, check=True).stdout.hex()
    got_a64 = subprocess.run(["qemu-aarch64", bin_a64], input=data, capture_output=True, check=True).stdout.hex()
    if got_x64 != exp:
        raise AssertionError(f"sysv_x64 mismatch on {name}: got {got_x64} != {exp}")
    if got_a64 != exp:
        raise AssertionError(f"aapcs64 mismatch on {name}: got {got_a64} != {exp}")

print(f"  PASS: sha256_compute matched sha256sum on all {len(vectors)} vectors (5 NIST incl. 1M*'a' + 24 random 1B..64KiB) on sysv_x64 NATIVE and aapcs64 EMULATED")
PYEOF
