#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_imports_structs.XXXXXX")"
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

echo "=== 1. Build hydro_a64 & hydro_x64 into <tmp>/prefix/bin (testing <exe_dir>/../std auto-discovery) ==="
mkdir -p "$TMP/prefix/bin" "$TMP/out_of_repo"
ln -s "$ROOT/std" "$TMP/prefix/std"

HYDRO_A64="$TMP/prefix/bin/hydro_a64"
HYDRO_X64="$TMP/prefix/bin/hydro_x64"
"$KY" build --target aapcs64 "$ROOT/tools/hydro/hydro.asm" -o "$HYDRO_A64"
"$KY" build --target sysv_x64 "$ROOT/tools/hydro/hydro.asm" -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Out-of-Repo Compilation (ZERO -I flags!) Importing std/tui/vt.hydro & std/tui/ansi.hydro ==="
cat > "$TMP/out_of_repo/vt_app.hydro" << 'EOF'
import "std/tui/vt.hydro" as vt
import "std/tui/ansi.hydro" as ansi

const assert(sizeof(vt.VtSgrOp) == 16)
const assert(alignof(vt.VtSgrOp) == 4)
const assert(sizeof(vt.VtEvent) == 64)
const assert(alignof(vt.VtEvent) == 8)
const assert(offsetof(vt.VtEvent, kind) == 0)
const assert(offsetof(vt.VtEvent, final_byte) == 2)
const assert(offsetof(vt.VtEvent, nparams) == 6)
const assert(offsetof(vt.VtEvent, cp_or_len) == 8)
const assert(offsetof(vt.VtEvent, osc_ptr) == 16)
const assert(offsetof(vt.VtEvent, params) == 24)
const assert(offsetof(vt.VtEvent, omit_mask) == 56)
const assert(sizeof(vt.VtParser) == 320)
const assert(alignof(vt.VtParser) == 4)
const assert(offsetof(vt.VtParser, state) == 0)
const assert(offsetof(vt.VtParser, params) == 32)
const assert(offsetof(vt.VtParser, osc_buf) == 64)

struct TermBox
    parser: vt.VtParser
    ev:     vt.VtEvent
end

const assert(sizeof(TermBox) == 384)
const assert(offsetof(TermBox, parser) == 0)
const assert(offsetof(TermBox, ev) == 320)

region text
    function run_vt_test(): u64
        local p: vt.VtParser
        local ev: vt.VtEvent
        local buf: [32]u8

        // Test pointer cast `as *vt.VtParser` and `as *const vt.VtEvent`
        local raw: *u8 = (&p) as *u8
        local q: *vt.VtParser = raw as *vt.VtParser
        vt.init(q)

        if q.state ~= 0 then
            return 1
        end

        // Format ESC[7;35H into buf via cursor_to
        local n: isize = ansi.cursor_to(&buf[0], 32 as usize, 7 as u32, 35 as u32)
        if n <= 0 then
            return 2
        end

        // Feed into next using strongly-typed *vt.VtParser and *vt.VtEvent
        local consumed: usize = vt.next(&p, &buf[0] as *const u8, n as usize, &ev)
        if consumed ~= (n as usize) then
            return 3
        end

        local cev: *const vt.VtEvent = (&ev) as *const vt.VtEvent
        // VT_EV_CSI == 4, final_byte == 'H' (72), nparams == 2, params[0] == 7, params[1] == 35
        if cev.kind ~= 4 then
            return 4
        end
        if cev.final_byte ~= 72 then
            return 5
        end
        if cev.nparams ~= 2 then
            return 6
        end
        return (ev.params[0] as u64) + (ev.params[1] as u64)
    end
end
EOF

# Run from /tmp/opencode/... (OUTSIDE the Sapphire repo, ZERO -I flags!)
(
    cd "$TMP/out_of_repo"
    run_a64 "$HYDRO_A64" compile "$TMP/out_of_repo/vt_app.hydro" -o "$TMP/out_of_repo/vt_app_a64.asm"
    run_x64 "$HYDRO_X64" compile "$TMP/out_of_repo/vt_app.hydro" -o "$TMP/out_of_repo/vt_app_x64.asm"
)
cmp <(grep -v '^// @hydro-tool ' "$TMP/out_of_repo/vt_app_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/out_of_repo/vt_app_x64.asm")
echo "  PASS: out-of-repo hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) auto-resolved std/ and emitted byte-identical vt_app.asm"

# Also verify repo-root ./hydro binary (testing <exe_dir>/std) from outside the repo!
if [ -x "$ROOT/hydro" ]; then
    (
        cd "$TMP/out_of_repo"
        "$ROOT/hydro" compile "$TMP/out_of_repo/vt_app.hydro" -o "$TMP/out_of_repo/vt_app_root.asm"
    )
    cmp <(grep -v '^// @hydro-tool ' "$TMP/out_of_repo/vt_app_x64.asm") <(grep -v '^// @hydro-tool ' "$TMP/out_of_repo/vt_app_root.asm")
    echo "  PASS: repo-root ./hydro auto-resolved <exe_dir>/std from outside repo with 0 -I flags"
fi

# Verify emitted struct TermBox uses qualified vt.VtParser and vt.VtEvent
grep -q 'parser: vt.VtParser' "$TMP/out_of_repo/vt_app_x64.asm"
grep -q 'ev: vt.VtEvent' "$TMP/out_of_repo/vt_app_x64.asm"
echo "  PASS: emitted struct TermBox preserves qualified field types (vt.VtParser, vt.VtEvent)"

echo "=== 3. Strict Contract Proofs & Dual-Arch Execution (vt_app_harness.asm) ==="
cp "$TMP/out_of_repo/vt_app_x64.asm" "$TMP/out_of_repo/vt_app.asm"
cat > "$TMP/out_of_repo/vt_app_harness.asm" << 'EOF'
if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/tui/vt.hydro" as vt
import "std/tui/ansi.hydro" as ansi
import "vt_app.asm" as app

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
if_arch aarch64
    bl app.run_vt_test
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    call app.run_vt_test
    mov rdi, rax
    mov eax, lsys.SYS_EXIT
    syscall
end

emit vt.text
emit ansi.text
emit app.text

file_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP/out_of_repo" "$TMP/out_of_repo/vt_app_harness.asm"
"$KY" build --target aapcs64 -I "$TMP/out_of_repo" "$TMP/out_of_repo/vt_app_harness.asm" -o "$TMP/vt_a64"
"$KY" build --target sysv_x64 -I "$TMP/out_of_repo" "$TMP/out_of_repo/vt_app_harness.asm" -o "$TMP/vt_x64"
chmod +x "$TMP/vt_a64" "$TMP/vt_x64"

set +e
run_a64 "$TMP/vt_a64"
rc_a64=$?
run_x64 "$TMP/vt_x64"
rc_x64=$?
set -e

if [ "$rc_a64" -ne 42 ] || [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: vt_app_harness exit codes: aapcs64=$rc_a64, sysv_x64=$rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: vt_app_harness proven & exited 42 on both aapcs64 ($A64_MODE) and sysv_x64 ($X64_MODE)"

echo "=== 4. Test -I / --include (order precedence, const array lengths, nested structs) ==="
mkdir -p "$TMP/inc1" "$TMP/inc2"

cat > "$TMP/inc1/my_mod.asm" << 'EOF'
MY_CAP = 12

struct Inner, layout=c
    tag: u8
    val: u32
end

struct Outer, layout=c
    hdr: Inner
    buf: u8[MY_CAP]
    nxt: *const Inner
end

// hydro: function get_magic(o: *Outer): u64
EOF

# inc2 has a conflicting my_mod.asm with different MY_CAP (must lose to inc1 when -I inc1 -I inc2)
cat > "$TMP/inc2/my_mod.asm" << 'EOF'
MY_CAP = 99
struct Inner, layout=c
    tag: u8
    val: u32
end
struct Outer, layout=c
    hdr: Inner
    buf: u8[MY_CAP]
    nxt: *const Inner
end
EOF

cat > "$TMP/inc2/second_mod.asm" << 'EOF'
SEC_LEN = 0x10
struct Packet, layout=c
    data: u16[SEC_LEN]
end
EOF

cat > "$TMP/out_of_repo/inc_test.hydro" << 'EOF'
import "my_mod.asm" as m1
import "second_mod.asm" as m2

// Inner: tag@0 (u8), pad 3, val@4 (u32) -> size 8, align 4
const assert(sizeof(m1.Inner) == 8)
const assert(alignof(m1.Inner) == 4)
const assert(offsetof(m1.Inner, val) == 4)

// Outer: hdr@0 (8B), buf@8 (12B), pad 4, nxt@24 (8B) -> size 32, align 8
const assert(sizeof(m1.Outer) == 32)
const assert(alignof(m1.Outer) == 8)
const assert(offsetof(m1.Outer, buf) == 8)
const assert(offsetof(m1.Outer, nxt) == 24)

// Packet: u16[16] -> size 32, align 2
const assert(sizeof(m2.Packet) == 32)
const assert(alignof(m2.Packet) == 2)

function check_outer(o: *m1.Outer): u64
    return (o.hdr.val as u64) + (o.buf[0] as u64)
end
EOF

(
    cd "$TMP/out_of_repo"
    "$HYDRO_HOST" check -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/out_of_repo/inc_test.hydro" >/dev/null
    "$HYDRO_HOST" check "-I$TMP/inc1" "--include=$TMP/inc2" "$TMP/out_of_repo/inc_test.hydro" >/dev/null
    "$HYDRO_HOST" check --include "$TMP/inc1" --include "$TMP/inc2" "$TMP/out_of_repo/inc_test.hydro" >/dev/null
)
echo "  PASS: -I <dir>, -I<dir>, --include <dir>, --include=<dir> and CLI precedence verified"

echo "=== 5. Test -S / --std Override ==="
mkdir -p "$TMP/custom_std"
cat > "$TMP/custom_std/override_mod.asm" << 'EOF'
struct CustomRec, layout=c
    a: u64
    b: u64
end
EOF

cat > "$TMP/out_of_repo/std_override.hydro" << 'EOF'
import "std/override_mod.asm" as cm
const assert(sizeof(cm.CustomRec) == 16)
const assert(offsetof(cm.CustomRec, b) == 8)
EOF

(
    cd "$TMP/out_of_repo"
    "$HYDRO_HOST" check -S "$TMP/custom_std" "$TMP/out_of_repo/std_override.hydro" >/dev/null
    "$HYDRO_HOST" check "--std=$TMP/custom_std" "$TMP/out_of_repo/std_override.hydro" >/dev/null
)
echo "  PASS: -S <dir> and --std=<dir> override verified"

echo "=== 6. Negative Diagnostics ==="
check_neg() {
    local name="$1"
    local src="$2"
    shift 2
    printf '%s\n' "$src" > "$TMP/out_of_repo/$name.hydro"
    set +e
    local out
    out="$(cd "$TMP/out_of_repo" && "$HYDRO_HOST" check "$@" "$TMP/out_of_repo/$name.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $name unexpectedly succeeded!"
        exit 1
    fi
    if [[ $out != *'error:'* ]]; then
        echo "  FAIL: $name exited $rc without 'error:' diagnostic: $out"
        exit 1
    fi
    echo "  PASS: $name rejected (exit=$rc): $(printf '%s\n' "$out" | head -n 1)"
}

check_neg "neg_missing_struct" '
import "std/tui/vt.hydro" as vt
function f()
    local x: vt.MissingStruct
end
'

check_neg "neg_non_module_qual" '
const X: u64 = 1
function f()
    local y: X.Foo
end
'

check_neg "neg_call_struct" '
import "std/tui/vt.hydro" as vt
function f()
    vt.VtParser()
end
'

# Even if a file exists at <custom_std>/../secret.asm, std/../secret.asm must be rejected!
cat > "$TMP/secret.asm" << 'EOF'
// hydro: function leak(): u64
EOF
check_neg "neg_std_traversal" '
import "std/../secret.asm" as sec
' -S "$TMP/custom_std"

check_neg "neg_wrong_struct_ptr" '
import "std/tui/vt.hydro" as vt
function f()
    local ev: vt.VtEvent
    vt.init(&ev)
end
'

echo "=== 7. Imported .asm Constants as mod.CONST (Issue #66) ==="
mkdir -p "$TMP/inc_a"
cat > "$TMP/inc_a/proto_hdr.asm" << 'EOF'
PROTO_MAGIC = 0x55aa
PROTO_SHIFT = 3
PROTO_BUFSZ = 16
PROTO_ERR   = -7

struct ProtoMsg, layout=c
    kind: u32
    pad:  u32
    data: u8[PROTO_BUFSZ]
end

region text
dummy_fn:
    do
        let a0 @ abi.arg0
        a0 = 999
        ret
    end
end
EOF

cat > "$TMP/out_of_repo/mod_const_app.hydro" << 'EOF'
import "proto_hdr.asm" as proto
import "std/tui/vt.hydro" as vt

const assert(proto.PROTO_MAGIC == 0x55aa)
const assert(proto.PROTO_BUFSZ == 16)
const assert(proto.PROTO_ERR == -7)
const assert(sizeof(proto.ProtoMsg) == 24)
const assert(vt.VT_EV_PRINT == 1)

const LOCAL_PLUS: u64 = proto.PROTO_BUFSZ + 4

function test_consts(x: u64): u64
    local buf: [proto.PROTO_BUFSZ]u8
    buf[0] = 5
    local shifted: u64 = x << proto.PROTO_SHIFT
    local tag: u64 = 0
    match x
    when proto.PROTO_SHIFT then
        tag = 10
    else
        tag = 1
    end
    local neg: i64 = proto.PROTO_ERR
    if neg ~= -7 then
        return 1
    end
    return shifted + tag + (buf[0] as u64) + LOCAL_PLUS + (vt.VT_EV_PRINT as u64)
end

export "c" function run_const_test(): u64
    // x = 3 -> shifted = 24, tag = 10, buf[0] = 5, LOCAL_PLUS = 20, VT_EV_CHAR = 1 -> 60
    if test_consts(3) ~= 60 then
        return 1
    end
    if proto.PROTO_MAGIC ~= 0x55aa then
        return 2
    end
    return 42
end
EOF

(
    cd "$TMP/out_of_repo"
    "${X64_RUNNER[@]}" "$HYDRO_X64" compile -I "$TMP/inc_a" "$TMP/out_of_repo/mod_const_app.hydro" -o "$TMP/out_of_repo/mod_const_app.asm"
    "${A64_RUNNER[@]}" "$HYDRO_A64" compile -I "$TMP/inc_a" "$TMP/out_of_repo/mod_const_app.hydro" -o "$TMP/out_of_repo/mod_const_app_a64.asm"
    cmp <(grep -v '^// @hydro-tool ' "$TMP/out_of_repo/mod_const_app.asm") <(grep -v '^// @hydro-tool ' "$TMP/out_of_repo/mod_const_app_a64.asm")
)
"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP/inc_a" "$TMP/out_of_repo/mod_const_app.asm" >/dev/null
echo "  PASS: mod.CONST verified in expressions, shifts, array bounds, const assert, match/when (byte-identical & contract-proven)"

check_neg "neg_asm_local_reg_no_leak" '
import "proto_hdr.asm" as proto
function f(): u64
    return proto.a0
end
' -I "$TMP/inc_a"

check_neg "neg_assign_mod_const" '
import "proto_hdr.asm" as proto
function f()
    proto.PROTO_MAGIC = 1
end
' -I "$TMP/inc_a"

echo "=== ALL HYDRO IMPORTS & STRUCTS TESTS PASSED ==="
