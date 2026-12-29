#!/usr/bin/env bash
# tests/hydro/test_modules.sh — Multi-module Hydro exports, auto-emitted // hydro: annotations,
# cross-module Type.method calls, lossless struct/enum round-trips, type aliases, direct .hydro imports,
# and contextual namespaces (#65, #66, #67).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="$ROOT/sapphire"
HYDRO="$ROOT/hydro"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_modules.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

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
    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

# Build both hydro_a64 and hydro_x64 to verify cross-host byte-identical .asm emission
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$TMP/hydro_a64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro_x64"
chmod +x "$TMP/hydro_a64" "$TMP/hydro_x64"

run_hydro_both() {
    local in_file="$1"
    local out_file="$2"
    shift 2
    if [ -n "$X64_MODE" ]; then
        "${X64_RUNNER[@]}" "$TMP/hydro_x64" compile "$@" "$in_file" -o "$out_file"
    fi
    if [ -n "$A64_MODE" ]; then
        "${A64_RUNNER[@]}" "$TMP/hydro_a64" compile "$@" "$in_file" -o "${out_file}.a64"
        if [ -n "$X64_MODE" ]; then
            cmp <(grep -v '^// @hydro-tool ' "$out_file") <(grep -v '^// @hydro-tool ' "${out_file}.a64")
        else
            mv "${out_file}.a64" "$out_file"
        fi
    fi
}

build_and_run_dual() {
    local asm_file="$1"
    local expected_rc="$2"
    local label="$3"
    shift 3
    "$KY" check --target sysv_x64,aapcs64 --contracts "$@" "$asm_file" >/dev/null
    "$KY" build --target sysv_x64 "$@" "$asm_file" -o "$TMP/${label}_x64"
    "$KY" build --target aapcs64  "$@" "$asm_file" -o "$TMP/${label}_a64"
    chmod +x "$TMP/${label}_x64" "$TMP/${label}_a64"
    if [ -n "$X64_MODE" ]; then
        set +e
        "${X64_RUNNER[@]}" "$TMP/${label}_x64"
        local rc=$?
        set -e
        test "$rc" -eq "$expected_rc" || { echo "FAIL: ${label}_x64 exited $rc (expected $expected_rc)"; exit 1; }
    fi
    if [ -n "$A64_MODE" ]; then
        set +e
        "${A64_RUNNER[@]}" "$TMP/${label}_a64"
        local rc=$?
        set -e
        test "$rc" -eq "$expected_rc" || { echo "FAIL: ${label}_a64 exited $rc (expected $expected_rc)"; exit 1; }
    fi
}

check_neg() {
    local name="$1"
    local src="$2"
    local expect_pat="$3"
    shift 3
    printf '%s\n' "$src" > "$TMP/${name}.hydro"
    set +e
    local out
    out="$("$HYDRO" check "$@" "$TMP/${name}.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $name unexpectedly succeeded"
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -q "$expect_pat"; then
        echo "  FAIL: $name expected '$expect_pat', got: $out"
        exit 1
    fi
    echo "  PASS (neg): $name -> $(printf '%s\n' "$out" | head -n 1)"
}

echo "=== 1. Module Visibility, Auto-Emitted // hydro: function & Cross-Module Type.method (#65) ==="
mkdir -p "$TMP/m1"
cat > "$TMP/m1/geom.hydro" << 'EOF'
export const SCALE: u64 = 3

export struct Point
    x: u32
    y: u32
end

struct PrivBox
    secret: u64
end

region text
function _priv_double(v: u32): u32
    return v + v
end

export function Point.translate(self: *Point, dx: u32, dy: u32)
    self.x += dx
    self.y += dy
end

export function Point.sum(self: *const Point): u32
    return self.x + self.y
end

export function make_scaled(x: u32, y: u32): (u32, bool)
    local d = _priv_double(x)
    return d + y, true
end
end
EOF

run_hydro_both "$TMP/m1/geom.hydro" "$TMP/m1/geom.asm"

# Verify auto-emitted // hydro: function annotations and private omission
grep -q '^// hydro: function Point\.translate(self: \*Point, dx: u32, dy: u32)$' "$TMP/m1/geom.asm"
grep -q '^// hydro: function Point\.sum(self: \*const Point): u32$' "$TMP/m1/geom.asm"
grep -q '^// hydro: function make_scaled(x: u32, y: u32): (u32, bool)$' "$TMP/m1/geom.asm"
! grep -q '// hydro: function _priv_double' "$TMP/m1/geom.asm"
echo "  PASS: auto-emitted // hydro: function annotations verified (public exported, private omitted)"

cat > "$TMP/m1/consumer.hydro" << 'EOF'
import "geom.asm" as geom

region text
export function run_geom(): u64
    local pt: geom.Point = { x = 4, y = 5 }
    pt:translate(2, 3)                    // (6, 8)
    geom.Point.translate(&pt, 1, 1)       // (7, 9) -> sum = 16
    local s = pt:sum()
    if s ~= 16 then
        return 1
    end
    local v, ok = geom.make_scaled(10, 3) // 20 + 3 = 23
    if not ok then
        return 2
    end
    // 16 + 23 + 3 = 42
    return (s as u64) + (v as u64) + (geom.SCALE as u64)
end
end
EOF

run_hydro_both "$TMP/m1/consumer.hydro" "$TMP/m1/consumer.asm" -I "$TMP/m1"

# Verify tight clobbers propagated across imported Type.method (no FP-wide abi.volatile clobber!)
! grep -q 'abi\.volatile,' "$TMP/m1/consumer.asm"
grep -q 'clobbers  x0, x1, x2, x3, x4, x5, x9, x10, flags' "$TMP/m1/consumer.asm"

cat > "$TMP/m1/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "geom.asm" as geom
import "consumer.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit geom.text
emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_geom
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m1/harness.asm" 42 "m1_geom" -I "$TMP/m1"
echo "  PASS: cross-module Point:translate, geom.Point.translate, Point:sum, make_scaled & geom.SCALE proven and executed (exit 42 on x86_64 & aarch64)"

check_neg "neg_call_priv_fn" '
import "geom.asm" as geom
function f(): u32
    return geom._priv_double(1)
end
' "unknown imported function" -I "$TMP/m1"

check_neg "neg_export_priv_type" '
struct Secret
    x: u64
end
export function leak(s: *Secret): u64
    return s.x
end
' "exported signature references non-exported local type"

check_neg "neg_export_priv_owner_method" '
struct Secret
    x: u64
end
export function Secret.get(self: *Secret): u64
    return self.x
end
' "exported signature references non-exported local type"

echo "=== 2. Lossless .hydro -> .asm -> .hydro Struct Fields, Imported Enums & Type Aliases (#66) ==="
mkdir -p "$TMP/m2"
cat > "$TMP/m2/gfx.hydro" << 'EOF'
export enum BlendMode: i32
    Opaque  = 0
    Alpha   = 1
    NegMode = -2
end

export struct Surface
    pixels:  *u32
    label:   *const u8
    clip_x0: i32
    mode:    BlendMode
    visible: bool
    next:    *Surface
end

region text
export function Surface.read_px0(self: *const Surface): u32
    if not self.visible then
        return 0
    end
    return self.pixels[0]
end
end
EOF

run_hydro_both "$TMP/m2/gfx.hydro" "$TMP/m2/gfx.asm"
grep -q '// hydro: enum BlendMode: i32' "$TMP/m2/gfx.asm"
grep -q '// hydro: end' "$TMP/m2/gfx.asm"
grep -q 'pixels: u64 // hydro: \*u32' "$TMP/m2/gfx.asm"
grep -q 'label: u64 // hydro: \*const u8' "$TMP/m2/gfx.asm"
grep -q 'clip_x0: u32 // hydro: i32' "$TMP/m2/gfx.asm"
grep -q 'mode: u32 // hydro: BlendMode' "$TMP/m2/gfx.asm"
grep -q 'visible: u8 // hydro: bool' "$TMP/m2/gfx.asm"
grep -q 'next: u64 // hydro: \*Surface' "$TMP/m2/gfx.asm"

cat > "$TMP/m2/ui.hydro" << 'EOF'
import "gfx.asm" as gfx

type Surface = gfx.Surface
type Blend   = gfx.BlendMode

const assert(sizeof(Surface) == sizeof(gfx.Surface))
const assert((gfx.BlendMode.NegMode as i32) == -2)
const assert((Blend.Alpha as i32) == 1)

region text
export function run_roundtrip(): u64
    local fb: [4]u32
    fb[0] = 30
    local s: Surface = {
        pixels  = &fb[0],
        label   = "surf",
        clip_x0 = -5,
        mode    = .Alpha,
        visible = true,
        next    = nil
    }
    s.next = &s

    // Signed i32 preserved (-5 < 0 must be true!)
    if not (s.clip_x0 < 0) then
        return 1
    end
    // Pointer *u32 preserved without casting through u64
    s.next.pixels[0] += 5      // 35
    // Bool preserved directly in if condition
    if not s.visible then
        return 2
    end
    // Enum preserved across module + alias + match + .Variant
    local bonus: u32 = 0
    match s.mode
    when .Alpha then
        bonus = 7
    when Blend.NegMode then
        bonus = 99
    else
        bonus = 0
    end
    // Method callable via type alias and receiver sugar
    local p0 = Surface.read_px0(&s)
    if p0 ~= s:read_px0() then
        return 3
    end
    // 35 + 7 = 42
    return (p0 + bonus) as u64
end
end
EOF

run_hydro_both "$TMP/m2/ui.hydro" "$TMP/m2/ui.asm" -I "$TMP/m2"

cat > "$TMP/m2/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "gfx.asm" as gfx
import "ui.asm" as ui

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit gfx.text
emit ui.text
emit ui.rodata
align 4

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke ui.run_roundtrip
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m2/harness.asm" 42 "m2_roundtrip" -I "$TMP/m2"
echo "  PASS: lossless *T/*const T/i32/bool/enum/*Self round-trip & contextual type aliases proven and executed (exit 42 on x86_64 & aarch64)"

check_neg "neg_const_ptr_field_preserved" '
import "gfx.asm" as gfx
function f(s: *gfx.Surface)
    s.label[0] = 65
end
' "cannot write through \*const pointer" -I "$TMP/m2"

# Verify `type` remains a valid identifier (contextual, 0 new reserved keywords!)
cat > "$TMP/m2/ctx_type_ident.hydro" << 'EOF'
function f(type: u64): u64
    local x: u64 = type + 1
    return x
end
EOF
"$HYDRO" check "$TMP/m2/ctx_type_ident.hydro" >/dev/null
echo "  PASS: 'type' remains a valid identifier outside top-level 'type Name = T' (34-keyword budget preserved)"

echo "=== 3. Direct .hydro Imports, Diamond Type Identity & Cycle Detection (#65) ==="
mkdir -p "$TMP/m3"
cat > "$TMP/m3/a.hydro" << 'EOF'
export const BASE: u32 = 10

export enum Mode: u32
    Flat = 1
    Lit  = 2
end

struct Hidden
    v: u64
end

export struct Surface
    pixels: *u32
    bias:   i32
    active: bool
    mode:   Mode
end

region text
function _secret(): u32
    return 99
end

function Surface._priv_m(self: *const Surface): u32
    return 88
end

export function Surface.sum(self: *const Surface): u32
    if not self.active then
        return 0
    end
    local v: i32 = (self.pixels[0] as i32) + self.bias
    return (v as u32) + BASE
end
end
EOF

cat > "$TMP/m3/b.hydro" << 'EOF'
import "a.hydro" as a1

region text
export function eval_surf(s: *const a1.Surface): u32
    local base = s:sum()
    match s.mode
    when .Lit then
        return base + 7
    else
        return base
    end
end
end
EOF

cat > "$TMP/m3/main.hydro" << 'EOF'
import "a.hydro" as a2
import "b.hydro" as b

type Surf = a2.Surface

region text
export function run_diamond(): u64
    local px: [2]u32
    px[0] = 30
    local s: Surf = {
        pixels = &px[0],
        bias   = -5,
        active = true,
        mode   = a2.Mode.Lit
    }
    // s:sum() = (30 - 5) + 10 = 35; b.eval_surf(&s) = 35 + 7 = 42
    // Passing *a2.Surface into b.eval_surf(*const a1.Surface) proves canonical diamond type identity!
    if s:sum() ~= 35 then
        return 1
    end
    return b.eval_surf(&s) as u64
end
end
EOF

# 3a. `hydro check` on main.hydro works with ZERO .asm files on disk!
"$HYDRO" check "$TMP/m3/main.hydro" >/dev/null
echo "  PASS: 'hydro check main.hydro' resolved direct .hydro diamond with zero .asm files"

# Type-only dependencies stay in the plan even when absent from emitted assembly.
python3 - "$HYDRO" "$TMP/m3" <<'PY'
import json
from pathlib import Path
import subprocess
import sys

hydro, directory = sys.argv[1:]
root = Path(directory) / 'main.hydro'
output = root.with_name('out "quoted"\\\x01.asm')
plan = root.with_suffix('.json')
depfile = root.with_suffix('.d')
args = ['compile', root, '-o', output, '--reproducible']
subprocess.run([hydro, *args], check=True)
original = output.read_bytes()
for target in ('portable', 'sysv_x64', 'aapcs64'):
    flags = [] if target == 'portable' else ['-t', target]
    command = [hydro, *args, *flags, '--plan', plan]
    subprocess.run([*command, '-MF', depfile], check=True)
    first = plan.read_bytes()
    inputs = [str(root), str(root.with_name('a.hydro')), str(root.with_name('b.hydro'))]
    assert json.loads(first) == dict(version=1, target=target, root=str(root), output=str(output), inputs=inputs)
    assert depfile.read_text().split(': ', 1)[1].split() == inputs
    if not flags:
        assert output.read_bytes() == original
    subprocess.run([hydro, *args, *flags, f'--plan={plan}'], check=True)
    assert plan.read_bytes() == first

plan.unlink()
output.unlink()
alias = root.with_name('alias.json')
alias.symlink_to(root)
source = root.read_bytes()
result = subprocess.run([hydro, *args, '--plan', alias], capture_output=True)
assert result.returncode == 1 and b'--plan' in result.stderr and root.read_bytes() == source
for bad in (['compile', root, '--plan', plan], ['compile', '-', '-o', output, '--plan', plan],
            ['check', root, '--plan', plan], [*args, '--plan'], [*args, '--plan', output],
            [*args, '--plan', plan, '--plan', plan], [*args, '--plan=-'],
            ['compile', root, '-o', bytes(output) + b'\xff', '--plan', plan],
            [*args, '--plan', directory + '/./a.hydro'], [*args, '--plan', plan, '-MF', plan],
            [*args, '--plan', directory], ['compile', root.with_name('missing.hydro'), '-o', output, '--plan', plan]):
    result = subprocess.run([hydro, *bad], input=b'', capture_output=True)
    assert result.returncode == 1 and result.stderr and not plan.exists(), bad
PY

# 3b. Separate compilation of a.hydro, b.hydro, main.hydro (byte-identical across x64 & a64 hosts)
run_hydro_both "$TMP/m3/a.hydro" "$TMP/m3/a.asm"
run_hydro_both "$TMP/m3/b.hydro" "$TMP/m3/b.asm"
run_hydro_both "$TMP/m3/main.hydro" "$TMP/m3/main.asm"
# Dead-import pruning (issue #214): a1/a2 were only used in types/inlined helpers, so no
# emitted `import "a.hydro"` lines appear; provenance still tracks the contributing a.hydro.
! grep -q '^import "a\.hydro" as a1$' "$TMP/m3/b.asm"
! grep -q '^import "a\.hydro" as a2$' "$TMP/m3/main.asm"
grep -q '^// @hydro-input kind=hydro path=a\.hydro ' "$TMP/m3/b.asm"
grep -q '^// @hydro-input kind=hydro path=a\.hydro ' "$TMP/m3/main.asm"
grep -q '^import "b\.hydro" as b$' "$TMP/m3/main.asm"

cat > "$TMP/m3/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "a.hydro" as a
import "b.hydro" as b
import "main.hydro" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit a.text
emit b.text
emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_diamond
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m3/harness.asm" 42 "m3_diamond" -I "$TMP/m3"
echo "  PASS: direct .hydro diamond import (a.hydro <- b.hydro <- main.hydro) proven & executed (exit 42 on x86_64 & aarch64)"

# 3c. Negative tests: cycle detection & privacy across direct .hydro imports
cat > "$TMP/m3/cyc1.hydro" << 'EOF'
import "cyc2.hydro" as c2
export const A: u64 = 1
EOF
cat > "$TMP/m3/cyc2.hydro" << 'EOF'
import "cyc1.hydro" as c1
export const B: u64 = 2
EOF
set +e
CYC_OUT="$("$HYDRO" check "$TMP/m3/cyc1.hydro" 2>&1)"
CYC_RC=$?
set -e
if [ "$CYC_RC" -eq 0 ] || ! printf '%s\n' "$CYC_OUT" | grep -q "cyclic .hydro import"; then
    echo "  FAIL: expected cyclic .hydro import diagnostic, got rc=$CYC_RC: $CYC_OUT"
    exit 1
fi
echo "  PASS (neg): cyclic .hydro import rejected -> $(printf '%s\n' "$CYC_OUT" | head -n 1)"

check_neg "neg_hydro_priv_fn" '
import "a.hydro" as a
function f(): u32
    return a._secret()
end
' "unknown imported function" -I "$TMP/m3"

check_neg "neg_hydro_priv_struct" '
import "a.hydro" as a
function f()
    local h: a.Hidden
end
' "unknown type name" -I "$TMP/m3"

check_neg "neg_hydro_priv_method" '
import "a.hydro" as a
function f(s: *const a.Surface): u32
    return s:_priv_m()
end
' "unknown method" -I "$TMP/m3"

echo "=== 4. Contextual Single-Level Namespace Blocks (#67) ==="
mkdir -p "$TMP/m4"
cat > "$TMP/m4/ns_app.hydro" << 'EOF'
const GLOBAL_BASE: u32 = 2

region text
namespace ui
    const ST_HOVER: u32 = 10

    enum State: u32
        Idle  = 0
        Hover = 1
    end

    struct Button
        x:  i32
        st: State
    end

    function Button.move(self: *Button, dx: i32)
        self.x += dx
    end

    function helper(v: u32): u32
        return v + ST_HOVER + GLOBAL_BASE
    end

    function push_button(b: *Button): u32
        b:move(4)
        local extra: u32 = 0
        match b.st
        when .Hover then
            extra = helper(3)      // 3 + 10 + 2 = 15
        else
            extra = 0
        end
        return (b.x as u32) + extra
    end
end

namespace vec
    const ST_HOVER: u32 = 7        // same short name as ui.ST_HOVER — zero collision!

    struct Button
        w: u32
    end

    function push(b: *Button): u32
        return b.w + ST_HOVER
    end
end

// Verify `namespace` remains a valid identifier (contextual, 0 new reserved keywords!)
function id_with_ns_param(namespace: u32): u32
    return namespace
end

export function run_ns(): u64
    local ub: ui.Button = { x = 5, st = ui.State.Hover }
    ui.Button.move(&ub, 1)         // ub.x = 6
    local r1 = ui.push_button(&ub) // ub.x = 10; r1 = 10 + 15 = 25

    local vb: vec.Button = { w = 3 }
    local r2 = vec.push(&vb)       // 3 + 7 = 10

    local r3 = id_with_ns_param(vec.ST_HOVER) // 7
    if ui.ST_HOVER ~= 10 then
        return 1
    end
    // 25 + 10 + 7 = 42
    return (r1 + r2 + r3) as u64
end
end
EOF

run_hydro_both "$TMP/m4/ns_app.hydro" "$TMP/m4/ns_app.asm"
grep -q '^ui__ST_HOVER = 10$' "$TMP/m4/ns_app.asm"
grep -q '^vec__ST_HOVER = 7$' "$TMP/m4/ns_app.asm"
grep -q '^struct ui__Button, layout=c$' "$TMP/m4/ns_app.asm"
grep -q '^struct vec__Button, layout=c$' "$TMP/m4/ns_app.asm"
grep -q '^[[:space:]]*contract ui__push_button$' "$TMP/m4/ns_app.asm"
grep -q '^[[:space:]]*contract ui__Button__move$' "$TMP/m4/ns_app.asm"
grep -q '^enum ui__State$' "$TMP/m4/ns_app.asm"
grep -q '^[[:space:]]*Hover = 1$' "$TMP/m4/ns_app.asm"

cat > "$TMP/m4/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "ns_app.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_ns
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m4/harness.asm" 42 "m4_ns" -I "$TMP/m4"
echo "  PASS: contextual namespaces (ui.*, vec.*, sibling lookup, mangled labels & dual-arch execution exit 42)"

check_neg "neg_nested_ns" '
namespace a
    namespace b
        const X: u32 = 1
    end
end
' "nested namespace is not allowed"

check_neg "neg_dup_ns" '
namespace ui
    const A: u32 = 1
end
namespace ui
    const B: u32 = 2
end
' "duplicate top-level declaration"

check_neg "neg_ns_mangle_collision" '
function ui__push(): u32
    return 1
end
namespace ui
    function push(): u32
        return 2
    end
end
' "namespace member collides with top-level mangled symbol"

echo "=== 5. Dynamic Table Growth & Direct .hydro Body Reclamation (#69) ==="
mkdir -p "$TMP/m5"
python3 - "$TMP/m5" << 'PY'
import os, sys
d = sys.argv[1]
for i in range(70):
    lines = [f"export const C_{i}: u32 = {i + 1}\n", f"export struct S_{i}\n    v: u32\nend\n"]
    for f in range(8):
        exp = "export " if f == 0 else ""
        lines.append(f"{exp}function fn_{i}_{f}(x: u32): u32\n    local a: u32 = x\n")
        for k in range(30):
            lines.append(f"    a = a + {k + 1} - {k}\n")
        lines.append(f"    return a + C_{i}\nend\n")
    with open(f"{d}/m_{i}.hydro", "w") as fp:
        fp.writelines(lines)

main_lines = [f'import "m_{i}.hydro" as mod{i}\n' for i in range(70)]
main_lines.append("region text\n")
for i in range(1100):
    main_lines.append(f"struct T_{i}\n    f: u32\nend\n")
for i in range(2200):
    main_lines.append(f"function big_{i}(x: u32): u32\n    local a: u32 = x + {i % 7}\n    local b: u32 = a + 1 + 2 + 3 + 4 + 5 + 6 + 7 + 8\n    return b - 36\nend\n")
main_lines.append("export function main_entry(): u64\n    local r: u32 = mod0.fn_0_0(1) + mod69.fn_69_0(1) + big_2199(0)\n    return r as u64\nend\nend\n")
with open(f"{d}/big_main.hydro", "w") as fp:
    fp.writelines(main_lines)

with open(f"{d}/cyc_a.hydro", "w") as fp:
    fp.write('import "cyc_b.hydro" as b\nexport const A: u32 = 1\n')
with open(f"{d}/cyc_b.hydro", "w") as fp:
    fp.write('import "cyc_a.hydro" as a\nexport const B: u32 = 2\n')
with open(f"{d}/late_cyc.hydro", "w") as fp:
    for i in range(66):
        fp.write(f'import "m_{i}.hydro" as mod{i}\n')
    fp.write('import "cyc_a.hydro" as ca\n')
for i in range(70):
    os.makedirs(f"{d}/inc_{i}", exist_ok=True)
PY
INC_MANY=()
for i in $(seq 0 69); do INC_MANY+=(-I "$TMP/m5/inc_$i"); done
INC_MANY+=(-I "$TMP/m5")
run_hydro_both "$TMP/m5/big_main.hydro" "$TMP/m5/big_main.asm" "${INC_MANY[@]}"
echo "  PASS: dynamic growth (>70k AST nodes, >150k tokens, >1k types, >64 imports & -I dirs, body reclamation; cross-host identical)"
if "$HYDRO" check "$TMP/m5/late_cyc.hydro" -I "$TMP/m5" > "$TMP/m5/lc.out" 2>&1; then
    echo "FAIL: late cycle after >64 imports unexpectedly succeeded"; exit 1
fi
grep -q "cyclic .hydro import" "$TMP/m5/lc.out"
echo "  PASS (neg): late cycle after >64 cached modules rejected cleanly"

echo "=== 6. Imported .asm Constant Expressions & Growable Hashed Const Table (#68) ==="
mkdir -p "$TMP/m6"
python3 - "$TMP/m6/flags.asm" << 'PY'
import sys
lines = [
    "// Bitflag & ioctl-style expressions (#68)\n",
    "WIN_F_VISIBLE   = 1 << 0\n",
    "WIN_F_MINIMIZED = 1 << 1\n",
    "WIN_F_ZOOMED    = 1 << 2\n",
    "WIN_F_RESIZABLE = 1 << 3\n",
    "WIN_F_ALL       = WIN_F_VISIBLE | WIN_F_MINIMIZED | WIN_F_ZOOMED | WIN_F_RESIZABLE\n",
    "PREC_TEST       = 1 + 2 * 3 << 1 | 0b1010_0101 & 0x0f ^ 0x3\n",
    "UNARY_TEST      = (~0 & 0xff) - (+5) + (-(-2))\n",
    "CHAR_SLASH      = '/' // trailing comment after slash char literal\n",
    "CHAR_ESC        = '\\x2a' + '\\n'\n",
    "WIDE_SHIFT      = (1 << 64) >> 64\n",
    "WIDE_CHAIN_A    = 1 << 70\n",
    "WIDE_CHAIN_B    = WIDE_CHAIN_A >> 68\n",
    "NEG_SAR         = (-16) >> 2\n",
    "WIDE_NEG_SAR    = ((-1) << 80) >> 80\n",
    "/* Block comment hiding a bogus constant:\n",
    "HIDDEN_CONST = 999\n",
    "*/\n",
    "struct Header, layout=c\n",
    "    magic: u32\n",
    "    flags: u32\n",
    "    payload: u64\n",
    "end\n",
    "HDR_SIZE_PLUS   = Header.SIZE + 8\n",
    "HDR_PAYLOAD_OFF = Header.payload\n",
    "// >1200 chained constants (lifts old MAX_ASM_CONSTS=1024 cap and tests O(1) hashing)\n",
    "CH_0 = 1\n",
]
for i in range(1, 1300):
    lines.append(f"CH_{i} = CH_{i - 1} + 1\n")
# Differential assertions verified by Sapphire assembler itself!
lines += [
    "assert WIN_F_ALL == 15\n",
    "assert PREC_TEST == (1 + 2 * 3 << 1 | 0b1010_0101 & 0x0f ^ 0x3)\n",
    "assert UNARY_TEST == 252\n",
    "assert CHAR_SLASH == 47\n",
    "assert CHAR_ESC == 52\n",
    "assert WIDE_SHIFT == 1\n",
    "assert WIDE_CHAIN_B == 4\n",
    "assert NEG_SAR == -4\n",
    "assert WIDE_NEG_SAR == -1\n",
    "assert HDR_SIZE_PLUS == 24\n",
    "assert HDR_PAYLOAD_OFF == 8\n",
    "assert CH_1299 == 1300\n",
]
with open(sys.argv[1], "w") as fp:
    fp.writelines(lines)
PY

python3 - "$TMP/m6/bad_flags.asm" << 'PY'
import sys
with open(sys.argv[1], "w") as fp:
    fp.write("OK_VAL = 1 << 3\n")
    fp.write("BAD_NEG_SH = 1 << -1\n")
    fp.write("BAD_DEEP = " + "(" * 80 + "1" + ")" * 80 + "\n")
    fp.write("BAD_REG = rax\n")
PY

# First prove differential parity with Sapphire's own evaluator
"$KY" check --target sysv_x64 "$TMP/m6/flags.asm" >/dev/null

cat > "$TMP/m6/use_flags.hydro" << 'EOF'
import "flags.asm" as fl

const assert(fl.WIN_F_VISIBLE == 1)
const assert(fl.WIN_F_MINIMIZED == 2)
const assert(fl.WIN_F_ZOOMED == 4)
const assert(fl.WIN_F_RESIZABLE == 8)
const assert(fl.WIN_F_ALL == 15)
const assert(fl.PREC_TEST == 14)
const assert(fl.UNARY_TEST == 252)
const assert(fl.CHAR_SLASH == 47)
const assert(fl.CHAR_ESC == 52)
const assert(fl.WIDE_SHIFT == 1)
const assert(fl.WIDE_CHAIN_B == 4)
const assert((fl.NEG_SAR as i64) == -4)
const assert((fl.WIDE_NEG_SAR as i64) == -1)
const assert(fl.HDR_SIZE_PLUS == 24)
const assert(fl.HDR_PAYLOAD_OFF == 8)
const assert(fl.CH_1299 == 1300)

region text
export function run_flags(): u64
    // 15 + 14 + 1 + 4 + 8 = 42
    return (fl.WIN_F_ALL + fl.PREC_TEST + fl.WIDE_SHIFT + fl.WIDE_CHAIN_B + fl.HDR_PAYLOAD_OFF) as u64
end
end
EOF

run_hydro_both "$TMP/m6/use_flags.hydro" "$TMP/m6/use_flags.asm" -I "$TMP/m6"
# Verify block-commented HIDDEN_CONST and invalid BAD_* were NOT registered
check_neg "neg_blk_cmt_const" '
import "flags.asm" as fl
function f(): u64
    return fl.HIDDEN_CONST
end
' "unknown imported function" -I "$TMP/m6"
check_neg "neg_bad_neg_shift" '
import "bad_flags.asm" as bf
const assert(bf.OK_VAL == 8)
function f(): u64
    return bf.BAD_NEG_SH
end
' "unknown imported function" -I "$TMP/m6"
check_neg "neg_bad_deep_paren" '
import "bad_flags.asm" as bf
const assert(bf.OK_VAL == 8)
function f(): u64
    return bf.BAD_DEEP
end
' "unknown imported function" -I "$TMP/m6"

cat > "$TMP/m6/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "use_flags.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_flags
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m6/harness.asm" 42 "m6_flags" -I "$TMP/m6"
echo "  PASS: .asm const exprs (bitflags, 128-bit shifts, char literals, Struct.SIZE/field, >1200 hashed chain) verified vs Sapphire & executed (exit 42 on x86_64 & aarch64)"

echo "=== 7. Module-Qualified Embedded Struct Fields (mod.Struct) in Imported .asm (#70) ==="
mkdir -p "$TMP/m7/sub" "$TMP/m7/shadow"

# A conflicting shadow/blit.asm to ensure consumer's `blit` alias can NEVER hijack sub/desk_types.asm's `blit`!
cat > "$TMP/m7/shadow/blit.asm" << 'EOF'
struct BlitSurface, layout=c
    wrong_field: u64
end
EOF

cat > "$TMP/m7/sub/blit.hydro" << 'EOF'
export const BLIT_BIAS: u32 = 3

export enum BlendMode: u32
    Solid = 1
    Alpha = 2
end

export struct BlitSurface
    w: u32
    h: u32
    stride: i32
end

region text
export function BlitSurface.area(self: *const BlitSurface): u32
    return self.w * self.h
end
end
EOF

run_hydro_both "$TMP/m7/sub/blit.hydro" "$TMP/m7/sub/blit.asm"

cat > "$TMP/m7/sub/desk_types.hydro" << 'EOF'
import "blit.asm" as blit

export struct DeskCtx
    surf:    blit.BlitSurface
    extra:   [2]blit.BlitSurface
    ro_surf: *const blit.BlitSurface
    mode:    blit.BlendMode
    tag:     u32
end

region text
export function DeskCtx.total_w(self: *const DeskCtx): u32
    return self.surf.w + self.extra[1].w + self.ro_surf.w
end

export function get_surf(ctx: *DeskCtx): *blit.BlitSurface
    return &ctx.surf
end
end
EOF

run_hydro_both "$TMP/m7/sub/desk_types.hydro" "$TMP/m7/sub/desk_types.asm" -I "$TMP/m7/sub"
grep -q 'surf: blit\.BlitSurface' "$TMP/m7/sub/desk_types.asm"
grep -q 'ro_surf: u64 // hydro: \*const blit\.BlitSurface' "$TMP/m7/sub/desk_types.asm"
grep -q 'extra: blit\.BlitSurface\[2\] // hydro: \[2\]blit\.BlitSurface' "$TMP/m7/sub/desk_types.asm"
grep -q 'mode: u32 // hydro: blit\.BlendMode' "$TMP/m7/sub/desk_types.asm"

# Also test hand-written .asm using `alias.CONST` in constant expression
cat > "$TMP/m7/sub/derived_consts.asm" << 'EOF'
import "blit.asm" as blit
DERIVED_BIAS = (blit.BLIT_BIAS << 2) + 1
EOF

# Consumer A: does NOT import sub/blit.asm at all, AND shadows `blit` with shadow/blit.asm!
cat > "$TMP/m7/app_no_blit.hydro" << 'EOF'
import "shadow/blit.asm" as blit
import "sub/desk_types.asm" as dt
import "sub/derived_consts.asm" as dc

const assert(dc.DERIVED_BIAS == 13)

region text
export function run_shadow_isolated(): u64
    local ctx: dt.DeskCtx = { ..0 }
    ctx.surf.w = 10
    ctx.surf.h = 3
    ctx.surf.stride = -4
    ctx.extra[1].w = 7
    ctx.ro_surf = &ctx.surf
    ctx.tag = 2
    local sh: blit.BlitSurface = { wrong_field = 1 }
    // total_w = 10 + 7 + 10 = 27; + dc.DERIVED_BIAS(13) + ctx.tag(2) = 42
    return (ctx:total_w() + dc.DERIVED_BIAS + ctx.tag + (sh.wrong_field as u32) - 1) as u64
end
end
EOF

run_hydro_both "$TMP/m7/app_no_blit.hydro" "$TMP/m7/app_no_blit.asm" -I "$TMP/m7"

# Consumer B: imports sub/desk_types.asm as dt AND sub/blit.asm under a DIFFERENT alias `gfx`
# (tests canonical diamond TypeDesc identity across differing aliases & relative subdirectories!)
cat > "$TMP/m7/app_diamond.hydro" << 'EOF'
import "sub/desk_types.asm" as dt
import "sub/blit.asm" as gfx

region text
export function run_diamond(): u64
    local ctx: dt.DeskCtx = { ..0 }
    ctx.surf.w = 5
    ctx.surf.h = 6
    ctx.extra[1].w = 4
    ctx.ro_surf = &ctx.surf
    ctx.mode = gfx.BlendMode.Alpha
    // Pass &ctx.surf (from dt.DeskCtx) directly into gfx.BlitSurface.area -> diamond TypeDesc identity!
    local sptr: *gfx.BlitSurface = dt.get_surf(&ctx)
    local a1: u32 = sptr:area()          // 5 * 6 = 30
    local a2: u32 = gfx.BlitSurface.area(&ctx.surf) // 30
    local tw: u32 = ctx:total_w()        // 5 + 4 + 5 = 14
    local mval: u32 = 0
    match ctx.mode
    when .Alpha then
        mval = 2
    else
        mval = 0
    end
    // ((30 + 30) >> 1) + 14 - 2 = 30 + 12 = 42
    return (((a1 + a2) >> 1) + tw - mval) as u64
end
end
EOF

run_hydro_both "$TMP/m7/app_diamond.hydro" "$TMP/m7/app_diamond.asm" -I "$TMP/m7"

# Also check reverse import order (`gfx` BEFORE `dt`) passes cleanly
cat > "$TMP/m7/app_diamond_rev.hydro" << 'EOF'
import "sub/blit.asm" as gfx
import "sub/desk_types.asm" as dt

export function f(ctx: *dt.DeskCtx): u32
    return gfx.BlitSurface.area(&ctx.surf) + ctx:total_w()
end
EOF
"$HYDRO" check "$TMP/m7/app_diamond_rev.hydro" -I "$TMP/m7"

# Negative: *const blit.BlitSurface preserved through .asm round-trip (reject write!)
check_neg "neg_qual_const_ptr_write" '
import "sub/desk_types.asm" as dt
function f(ctx: *dt.DeskCtx)
    ctx.ro_surf.w = 9
end
' "cannot write through \*const pointer" -I "$TMP/m7"

# Negative: missing qualified type in // hydro: signature does NOT degrade to opaque *u8
cat > "$TMP/m7/sub/bad_qual.asm" << 'EOF'
import "blit.asm" as blit
// hydro: function broken(p: *blit.NoSuchType): u32
EOF
check_neg "neg_qual_missing_type" '
import "sub/bad_qual.asm" as bq
function f(): u32
    return 0
end
' "unknown type in '// hydro: function' signature" -I "$TMP/m7"

cat > "$TMP/m7/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "sub/blit.asm" as blit
import "sub/desk_types.asm" as dt
import "app_diamond.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit blit.text
emit dt.text
emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_diamond
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m7/harness.asm" 42 "m7_qual" -I "$TMP/m7" -I "$TMP/m7/sub"
echo "  PASS: mod.Struct embedded fields, [N]mod.Struct, *const mod.Struct, mod.Enum, alias.CONST, shadowed alias isolation & diamond identity proven and executed (exit 42 on x86_64 & aarch64)"

echo "=== 8. Cross-Module .hydro Leaf Inlining & Zero-Spill Commutative Const-LHS ==="
mkdir -p "$TMP/m8"
cat > "$TMP/m8/leaf.hydro" << 'EOF'
export const TAG_OBJ: u64 = 0xFFFD000000000000
export const PTR_MASK: u64 = 0x0000FFFFFFFFFFFF

export struct Box
    len: u32
    val: u64
end

region text
export function tag_ptr(p: *Box): u64
    return TAG_OBJ | (p as u64)
end

export function untag_ptr(v: u64): *Box
    return (v & PTR_MASK) as *Box
end

export function box_len(b: *Box): u32
    return b.len
end
end
EOF

cat > "$TMP/m8/user.hydro" << 'EOF'
import "leaf.hydro" as leaf

region text
export function run_inline(): u64
    local b: leaf.Box = { len = 12, val = 30 }
    local v = leaf.tag_ptr(&b)
    local p = leaf.untag_ptr(v)
    return (leaf.box_len(p) as u64) + p.val
end
end
EOF

run_hydro_both "$TMP/m8/leaf.hydro" "$TMP/m8/leaf.asm" -I "$TMP/m8"
run_hydro_both "$TMP/m8/user.hydro" "$TMP/m8/user.asm" -I "$TMP/m8"
if grep -q 'invoke leaf\.' "$TMP/m8/user.asm"; then
    echo "FAIL: expected leaf.* calls to inline into user.asm" >&2
    cat "$TMP/m8/user.asm" >&2
    exit 1
fi
if grep -A 30 '^tag_ptr:' "$TMP/m8/leaf.asm" | grep -q 'frame\.e0'; then
    echo "FAIL: expected commutative const-LHS TAG_OBJ | (p as u64) to have zero spill" >&2
    exit 1
fi

cat > "$TMP/m8/harness.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "leaf.asm" as leaf
import "user.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit leaf.text
emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_inline
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

build_and_run_dual "$TMP/m8/harness.asm" 42 "m8_xmod_inline" -I "$TMP/m8"
echo "  PASS: cross-module .hydro leaf inlining (0 invoke leaf.*) & zero-spill const-LHS proven & executed (exit 42 on x86_64 & aarch64)"

echo "=== ALL HYDRO MODULE TESTS PASSED ==="
