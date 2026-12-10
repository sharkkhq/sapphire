#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
FIX="$SCRIPT_DIR/fixtures"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_phase1b.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Detect native / qemu runners for both architectures
A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_MODE="NATIVE"
else
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
        A64_MODE="EMULATED"
    fi
fi

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64=""
    if [ -x /usr/local/bin/qemu-x86_64 ]; then
        QEMU_X64="/usr/local/bin/qemu-x86_64"
    else
        QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    fi
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

run_x64() {
    if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
        "${X64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

echo "=== 1. Build hydro_a64 & hydro_x64 and Compile phase1b.hydro (Byte-Identical Check) ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

run_a64 "$HYDRO_A64" compile "$FIX/phase1b.hydro" -o "$TMP/phase1b_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/phase1b.hydro" -o "$TMP/phase1b_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/phase1b_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/phase1b_x64.asm")
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical phase1b.asm"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Verify Idiomatic Symbols, Inline Zero-Init, and const if Pruning ==="
grep -q '^Counter__add:$' "$TMP/phase1b_a64.asm"
grep -q '^Counter__get:$' "$TMP/phase1b_a64.asm"
grep -q '^TokKind__weight:$' "$TMP/phase1b_a64.asm"
if grep -q 'pruned_dead_fn\|pruned_dead_else\|PRUNED_DEAD_STRING_LITERAL\|memset' "$TMP/phase1b_a64.asm"; then
    echo "  FAIL: pruned const if code or hidden memset appeared in phase1b.asm!"
    exit 1
fi
echo "  PASS: idiomatic Type__method symbols emitted; pruned const if arms emitted 0 bytes; zero hidden memset"

echo "=== 3. Strict Contract Proofs & Dual-Arch ELF64 Execution ==="
cp "$TMP/phase1b_a64.asm" "$TMP/prog.asm"
cat > "$TMP/harness.asm" << 'EOF'
if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys

org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
if_arch aarch64
    word elf.EM_AARCH64
elseif_arch x86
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
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

align 4
_start:
if_arch aarch64
    bl prog.phase1b_main
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    call prog.phase1b_main
    mov rdi, rax
    mov eax, lsys.SYS_EXIT
    syscall
end

include once "prog.asm" as prog

file_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm"
echo "  PASS: phase1b.asm strict contracts proven on sysv_x64 and aapcs64"

BIN_A64="$TMP/phase1b_a64"
BIN_X64="$TMP/phase1b_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_A64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$BIN_X64"
chmod +x "$BIN_A64" "$BIN_X64"

set +e
run_a64 "$BIN_A64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 42 ]; then
    echo "  FAIL: phase1b_a64 ($A64_MODE) exited with $rc_a64 (expected 42)"
    exit 1
fi
echo "  PASS: phase1b_a64 ($A64_MODE) exited with 42"

set +e
run_x64 "$BIN_X64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: phase1b_x64 ($X64_MODE) exited with $rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: phase1b_x64 ($X64_MODE) exited with 42"

echo "=== 4. Negative Diagnostics (dup when, enum-int mismatch, ambiguous .V, missing field, redundant ..0, unknown method, non-addr recv) ==="
check_neg() {
    local name="$1"
    local src="$2"
    printf '%s\n' "$src" > "$TMP/$name.hydro"
    set +e
    local out
    out="$("$HYDRO_HOST" check "$TMP/$name.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $name unexpectedly succeeded!"
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -q "error:"; then
        echo "  FAIL: $name exited $rc without 'error:' diagnostic: $out"
        exit 1
    fi
    echo "  PASS: $name rejected (exit=$rc): $(printf '%s\n' "$out" | head -n 1)"
}

check_neg "neg_dup_when" '
enum E: u32
    A = 1
    B = 2
end
function f(x: E): u64
    match x
    when .A, .B then
        return 1
    when .B then
        return 2
    end
    return 0
end
'

check_neg "neg_enum_int_mismatch" '
enum E: u32
    A = 1
end
function f(): u32
    local x: u32 = E.A
    return x
end
'

check_neg "neg_ambig_dot" '
enum E: u32
    A = 1
    B = 2
end
function f(): bool
    return .A == .B
end
'

check_neg "neg_missing_field" '
struct P
    x: u64
    y: u64
end
function f(): u64
    local p: P = { x = 1 }
    return p.x
end
'

check_neg "neg_redundant_zero" '
struct P
    x: u64
    y: u64
end
function f(): u64
    local p: P = { x = 1, y = 2, ..0 }
    return p.x
end
'

check_neg "neg_unknown_method" '
struct P
    x: u64
end
function f(): u64
    local p: P = { x = 1 }
    return p:nope()
end
'

check_neg "neg_non_addr_recv" '
enum E: u32
    A = 1
end
function E.mut_me(self: *E)
    self.* = .A
end
function make_e(): E
    return .A
end
function f()
    make_e():mut_me()
end
'

echo "=== ALL HYDRO PHASE 1B TESTS PASSED ==="
