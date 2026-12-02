#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp18a_a64_dis.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# 1. Cross-ABI strict contract verification for all 14 routines in src/a64_dis.asm
#    (11 contracted directly in src/a64_dis.asm + 3 deferred contracts verified against stubs)
cat > "$TMP/wp18a_contracts.asm" <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp18a_kyogre_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd
contract disasm_dp_imm
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 352
    stack_net 0
end
contract disasm_one
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end
contract disasm_buffer
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
EOF
cat src/a64_dis.asm >> "$TMP/wp18a_contracts.asm"

for abi in sysv_x64 aapcs64; do
    out="$("$KY" advise --abi "$abi" --contracts --strict -I "$ROOT" "$TMP/wp18a_contracts.asm")"
    cnt="$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] wp18a_contracts\.' || true)"
    if [ "$cnt" -ne 14 ] || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: WP18a strict contracts on $abi (got $cnt/14):"
        printf '%s\n' "$out"
        exit 1
    fi
done
echo "  PASS: WP18a strict contracts: 14/14 a64_dis routines (11 in src/ + 3 deferred) PROVEN (0 findings) on both sysv_x64 and aapcs64"

# 2. Cross-host stream identity: portable sysv_x64 NATIVE vs portable aapcs64 EMULATED vs ref a64_dis_a64.asm
#    Build a minimal ELF64 driver that reads stdin (up to 64 KiB) and calls disasm_buffer(in, len), writing output to stdout.
make_driver() {
    local dis_src="$1"
    local out_asm="$2"
    cat > "$out_asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "tests/difftest/fixtures/wp18a_kyogre_env.asm" as kyogre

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
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let inbuf @ abi.s0, inlen @ abi.s1, outbuf @ abi.s2, cur @ abi.s3
        if_arch x86
            and rsp, -16
        end
        // mmap 4 MiB RW buffer: [0..104) State, [4096..69632) inbuf, [131072..4194304) outbuf
        if_arch aarch64
            mov x0, 0
            movz x1, 0x40, lsl 16
            mov x2, 3
            mov x3, 0x22
            mov x4, -1
            mov x5, 0
            mov x8, lsys.SYS_MMAP
            svc 0
            mov @state, x0
        elseif_arch x86
            mov eax, lsys.SYS_MMAP
            xor edi, edi
            mov esi, 0x400000
            mov edx, 3
            mov r10d, 0x22
            mov r8, -1
            xor r9d, r9d
            syscall
            mov @state, rax
        end
        inbuf = state
        movi @a0, 4096
        inbuf += a0
        outbuf = state
        movi @a0, 131072
        outbuf += a0
        mem64[state + kyogre.ST_OUT_BUF] = outbuf
        a0 = 0
        mem64[state + kyogre.ST_OUT_LEN] = a0
        movi @a0, 3932160
        mem64[state + kyogre.ST_OUT_CAP] = a0
        a0 = 0x1000
        mem64[state + kyogre.ST_ORG] = a0
        a0 = 0
        mem64[state + kyogre.ST_DIS_SRC] = a0

        // Read stdin loop
        inlen = 0
        repeat
            cur = inbuf
            cur += inlen
            movi @a2, 65536
            a2 -= inlen
            if a2 <=s 0 then
                break
            end
            if_arch aarch64
                mov x0, 0
                mov x1, @cur
                mov x2, @a2
                mov x8, lsys.SYS_READ
                svc 0
            elseif_arch x86
                mov eax, lsys.SYS_READ
                xor edi, edi
                mov rsi, @cur
                mov rdx, @a2
                syscall
            end
            if r0 <=s 0 then
                break
            end
            inlen += r0
        until a2 == 0

        a0 = inbuf
        a1 = inlen
        invoke a64_dis.disasm_buffer

        // Write stdout
        a1 = mem64[state + kyogre.ST_OUT_BUF]
        a2 = mem64[state + kyogre.ST_OUT_LEN]
        if_arch aarch64
            mov x0, 1
            mov x8, lsys.SYS_WRITE
            svc 0
            mov x0, 0
            mov x8, lsys.SYS_EXIT
            svc 0
        elseif_arch x86
            mov eax, lsys.SYS_WRITE
            mov edi, 1
            mov rsi, @a1
            mov rdx, @a2
            syscall
            mov eax, lsys.SYS_EXIT
            xor edi, edi
            syscall
        end
    end

include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd
include once "$dis_src" as a64_dis
file_end:
EOF
}

make_driver "src/a64_dis.asm" "$TMP/drv_port.asm"
make_driver "tests/difftest/ref/a64_dis_a64.asm" "$TMP/drv_ref.asm"

"$KY" as --abi sysv_x64 -I "$ROOT" "$TMP/drv_port.asm" -o "$TMP/drv_x64"
"$KY" as --abi aapcs64  -I "$ROOT" "$TMP/drv_port.asm" -o "$TMP/drv_a64"
"$KY" as --abi aapcs64  -I "$ROOT" "$TMP/drv_ref.asm"  -o "$TMP/drv_ref"
chmod +x "$TMP/drv_x64" "$TMP/drv_a64" "$TMP/drv_ref"

python3 -c '
import random
rng = random.Random(0x18A02026)
open("'"$TMP/in_16k.bin"'", "wb").write(rng.randbytes(16384))
'

"$TMP/drv_x64" < "$TMP/in_16k.bin" > "$TMP/out_x64.txt"
"$TMP/drv_a64" < "$TMP/in_16k.bin" > "$TMP/out_a64.txt"
"$TMP/drv_ref" < "$TMP/in_16k.bin" > "$TMP/out_ref.txt"

cmp "$TMP/out_x64.txt" "$TMP/out_a64.txt"
cmp "$TMP/out_x64.txt" "$TMP/out_ref.txt"
OUT_SZ="$(wc -c < "$TMP/out_x64.txt")"
echo "  PASS: WP18a cross-host stream identity (4,096 random A64 words -> ${OUT_SZ} B): sysv_x64 NATIVE == aapcs64 EMULATED == ref a64_dis_a64.asm"
