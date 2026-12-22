#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
KY="${KY:-./sapphire}"
TMP="_tmp_test_imports_$$"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

echo "=== 1. Same alias, different targets in different modules ==="
mkdir -p "$TMP/s1/dx" "$TMP/s1/dy" "$TMP/s1/dz"
cat > "$TMP/s1/dx/types.asm" <<'EOF'
VAL = 0x11
struct Rec
    a: u64
end
region text
fn:
    mov x0, VAL
    ret
dead_x:
    mov x0, 0x99
    ret
end
EOF
cat > "$TMP/s1/dy/types.asm" <<'EOF'
VAL = 0x22
struct Rec
    a: u64
    b: u64
end
region text
fn:
    mov x0, VAL
    ret
dead_y:
    mov x0, 0x88
    ret
end
EOF
cat > "$TMP/s1/dz/types.asm" <<'EOF'
VAL = 0x33
region text
fn:
    mov x0, VAL
    ret
end
EOF
cat > "$TMP/s1/mod_a.asm" <<'EOF'
import "dx/types.asm" as t
import "dz/types.asm" as S
struct WrapA
    r: t.Rec
end
assert WrapA.SIZE == 8
alias pub_fn = t.fn
region text
call_a:
    mov x0, t.VAL
    b t.fn
end
EOF
cat > "$TMP/s1/mod_b.asm" <<'EOF'
import "dy/types.asm" as t
// Must NOT collide with mod_a's private alias `S`!
struct S
    x: u32
    y: u32
end
assert S.SIZE == 8
struct WrapB
    r: t.Rec
end
assert WrapB.SIZE == 16
alias pub_fn = t.fn
region text
call_b:
    mov x0, t.VAL + S.SIZE
    b t.fn
end
EOF
cat > "$TMP/s1/mod_c.asm" <<'EOF'
import "dz/types.asm" as t
region text
call_c:
    mov x0, t.VAL
    b t.fn
end
EOF
cat > "$TMP/s1/main.asm" <<'EOF'
import "mod_a.asm" as ma
import "mod_b.asm" as mb
import "mod_c.asm" as mc
import "dx/types.asm" as tx
import "dy/types.asm" as ty
import "dz/types.asm" as tz
_start:
    bl ma.call_a
    bl mb.call_b
    bl mc.call_c
    bl ma.pub_fn
    bl mb.pub_fn
    ret
emit ma.text
emit mb.text
emit mc.text
emit tx.text
emit ty.text
emit tz.text
EOF

"$KY" build --target aarch64 --map "$TMP/s1_a.map" --list "$TMP/s1_a.lst" --defogger "$TMP/s1_a.defogger" "$TMP/s1/main.asm" -o "$TMP/s1_a.bin"
"$KY" build --target aarch64 --map "$TMP/s1_b.map" --list "$TMP/s1_b.lst" --defogger "$TMP/s1_b.defogger" "$TMP/s1/main.asm" -o "$TMP/s1_b.bin"
cmp "$TMP/s1_a.bin" "$TMP/s1_b.bin"
cmp "$TMP/s1_a.map" "$TMP/s1_b.map"
cmp "$TMP/s1_a.lst" "$TMP/s1_b.lst"
cmp "$TMP/s1_a.defogger" "$TMP/s1_b.defogger"

# Verify --map module names and qualified symbol names are all unique (no collisions across dx/dy/dz)
python3 - "$TMP/s1_a.map" "$TMP/s1_a.defogger" <<'PY'
import sys, re, struct

map_text = open(sys.argv[1]).read()
mods = re.findall(r'^module (\S+)\s+', map_text, re.M)
assert len(mods) == len(set(mods)), f"Duplicate module names in --map: {mods}"
assert len(mods) >= 7, f"Expected >=7 modules in --map, got {mods}"

syms = re.findall(r'^0x[0-9a-fA-F]+\s+(\S+)$', map_text, re.M)
assert len(syms) == len(set(syms)), f"Duplicate qualified symbols in --map: {syms}"

# Verify --defogger header magic and non-empty deterministic output
dfg = open(sys.argv[2], "rb").read()
assert dfg[:4] == b"DFGR", f"Bad Defogger magic: {dfg[:4]!r}"
PY

# Verify --prune works across colliding lexical aliases and prunes dead_x / dead_y
"$KY" build --target aarch64 --prune --map "$TMP/s1_gc.map" "$TMP/s1/main.asm" -o "$TMP/s1_gc.bin"
if grep -q 'dead_x\|dead_y' "$TMP/s1_gc.map"; then
    echo "FAIL: --prune failed to prune dead_x/dead_y across colliding aliases"
    cat "$TMP/s1_gc.map"
    exit 1
fi
echo "PASS: same alias different targets + alias directive + structs + --prune + deterministic --map/--list/--defogger"

echo "=== 2. Same module imported under different aliases (cross-file and same-file) ==="
mkdir -p "$TMP/s2"
cat > "$TMP/s2/shared.asm" <<'EOF'
MAGIC = 0x55
region text
helper:
    mov x0, MAGIC
    ret
end
EOF
cat > "$TMP/s2/u1.asm" <<'EOF'
import "shared.asm" as sh_one
region text
f1:
    b sh_one.helper
end
EOF
cat > "$TMP/s2/u2.asm" <<'EOF'
import "shared.asm" as sh_two
region text
f2:
    b sh_two.helper
end
EOF
cat > "$TMP/s2/main.asm" <<'EOF'
import "shared.asm" as a
import "shared.asm" as b
import "u1.asm" as u1
import "u2.asm" as u2
assert a.MAGIC == b.MAGIC
assert a.helper == b.helper
_start:
    bl a.helper
    bl b.helper
    bl u1.f1
    bl u2.f2
    ret
emit a.text
emit u1.text
emit u2.text
EOF
"$KY" build --target aarch64 --map "$TMP/s2.map" "$TMP/s2/main.asm" -o "$TMP/s2.bin"
# shared.asm must appear only ONCE in --map
test "$(grep -c 'shared\.asm' "$TMP/s2.map")" -eq 1 || { echo "FAIL: shared.asm emitted/loaded more than once"; cat "$TMP/s2.map"; exit 1; }
echo "PASS: same module under different aliases de-duplicated cleanly"

echo "=== 3. Diamond imports ==="
mkdir -p "$TMP/s3"
cat > "$TMP/s3/base.asm" <<'EOF'
BASE_K = 42
region text
base_fn:
    mov x0, BASE_K
    ret
end
EOF
cat > "$TMP/s3/left.asm" <<'EOF'
import "base.asm" as b
LEFT_K = b.BASE_K + 1
region text
left_fn:
    b b.base_fn
end
EOF
cat > "$TMP/s3/right.asm" <<'EOF'
import "base.asm" as b_alt
RIGHT_K = b_alt.BASE_K + 2
region text
right_fn:
    b b_alt.base_fn
end
EOF
cat > "$TMP/s3/main.asm" <<'EOF'
import "left.asm" as L
import "right.asm" as R
import "base.asm" as B
assert L.LEFT_K == 43
assert R.RIGHT_K == 44
_start:
    bl L.left_fn
    bl R.right_fn
    ret
emit L.text
emit R.text
emit B.text
EOF
"$KY" build --target aarch64 --map "$TMP/s3.map" "$TMP/s3/main.asm" -o "$TMP/s3.bin"
test "$(grep -c 'base\.asm' "$TMP/s3.map")" -eq 1 || { echo "FAIL: diamond base.asm loaded more than once"; cat "$TMP/s3.map"; exit 1; }
echo "PASS: diamond imports verified"

echo "=== 4. Nested imports reusing same alias name ==="
mkdir -p "$TMP/s4"
cat > "$TMP/s4/l3.asm" <<'EOF'
V = 3
EOF
cat > "$TMP/s4/l2.asm" <<'EOF'
import "l3.asm" as x
V = x.V + 20
EOF
cat > "$TMP/s4/l1.asm" <<'EOF'
import "l2.asm" as x
V = x.V + 100
EOF
cat > "$TMP/s4/main.asm" <<'EOF'
import "l1.asm" as x
assert x.V == 123
    mov x0, x.V
    ret
EOF
"$KY" build --target aarch64 "$TMP/s4/main.asm" -o "$TMP/s4.bin"
echo "PASS: nested imports reusing same alias verified"

echo "=== 5. Negative checks: true ambiguity in one file & no lexical leakage ==="
mkdir -p "$TMP/s5/d1" "$TMP/s5/d2"
printf 'A = 1\n' > "$TMP/s5/d1/same.asm"
printf 'A = 2\n' > "$TMP/s5/d2/same.asm"

# 5a. Same explicit alias for two distinct files in one file -> MUST fail
cat > "$TMP/s5/ambig_alias.asm" <<'EOF'
import "d1/same.asm" as t
import "d2/same.asm" as t
    ret
EOF
if "$KY" build --target aarch64 "$TMP/s5/ambig_alias.asm" -o "$TMP/s5/out.bin" 2>"$TMP/s5/err"; then
    echo "FAIL: expected error on duplicate alias in one file"
    exit 1
fi

# 5b. Same implicit basename for two distinct files in one file -> MUST fail
cat > "$TMP/s5/ambig_bare.asm" <<'EOF'
import "d1/same.asm"
import "d2/same.asm"
    ret
EOF
if "$KY" build --target aarch64 "$TMP/s5/ambig_bare.asm" -o "$TMP/s5/out.bin" 2>"$TMP/s5/err"; then
    echo "FAIL: expected error on duplicate bare module name in one file"
    exit 1
fi

# 5c. Lexical non-leakage: main cannot use mod_a's private alias `t`
cat > "$TMP/s5/leak_child.asm" <<'EOF'
import "d1/same.asm" as priv
V = priv.A
EOF
cat > "$TMP/s5/leak_main.asm" <<'EOF'
import "leak_child.asm" as c
    mov x0, priv.A
    ret
EOF
if "$KY" build --target aarch64 "$TMP/s5/leak_main.asm" -o "$TMP/s5/out.bin" 2>"$TMP/s5/err"; then
    echo "FAIL: child's private alias leaked into parent module"
    exit 1
fi
echo "PASS: all negative ambiguity and lexical-scoping checks passed"

echo "=== 6. --deps Makefile dependency generation (import, include, incbin, dedup, byte-identity) ==="
mkdir -p "$TMP/s6/sub"
printf '\xde\xad\xbe\xef' > "$TMP/s6/sub/blob.bin"
cat > "$TMP/s6/sub/leaf.asm" <<'EOF'
LEAF_K = 7
EOF
cat > "$TMP/s6/inc_hdr.asm" <<'EOF'
INC_K = 11
EOF
cat > "$TMP/s6/mid.asm" <<'EOF'
import "sub/../sub/leaf.asm" as lf2
MID_K = lf2.LEAF_K + 1
EOF
cat > "$TMP/s6/main.asm" <<'EOF'
import "sub/leaf.asm" as lf
import "mid.asm" as md
include "inc_hdr.asm"
    mov x0, lf.LEAF_K + md.MID_K + inc_hdr.INC_K
    ret
    incbin "sub/blob.bin"
EOF
"$KY" build --target aarch64 "$TMP/s6/main.asm" -o "$TMP/s6/out_nodep.bin"
"$KY" build --target aarch64 --deps "$TMP/s6/out.d" "$TMP/s6/main.asm" -o "$TMP/s6/out.bin"
cmp -s "$TMP/s6/out_nodep.bin" "$TMP/s6/out.bin" || { echo "FAIL: --deps changed output bytes"; exit 1; }
DEP_LINE="$(head -n 1 "$TMP/s6/out.d")"
for expect in "$TMP/s6/out.bin:" "$TMP/s6/main.asm" "$TMP/s6/sub/leaf.asm" "$TMP/s6/inc_hdr.asm" "$TMP/s6/sub/blob.bin"; do
    echo "$DEP_LINE" | grep -qF "$expect" || { echo "FAIL: depfile missing $expect: $DEP_LINE"; exit 1; }
done
# Deduplication: sub/leaf.asm imported twice (once via sub/../sub/leaf.asm) must appear only once in dep line
test "$(echo "$DEP_LINE" | grep -o 'sub/leaf\.asm' | wc -l)" -eq 1 || { echo "FAIL: duplicate dep in $DEP_LINE"; exit 1; }
# Phony target lines (-MP style) must exist for each dep
grep -qxF "$TMP/s6/sub/blob.bin:" "$TMP/s6/out.d" || { echo "FAIL: missing phony target for incbin dep"; exit 1; }
echo "PASS: --deps verified (import, include, incbin, dedup, -MP phony targets, byte-identity)"
echo '=== 7. Module growth, lexical branch resolution and repeated imports ==='
python3 - "$KY" "$TMP" <<'PY'
import pathlib, subprocess, sys
compiler, work = sys.argv[1:]
d = pathlib.Path(work)/'growth'
d.mkdir()
# Cross two growth boundaries while a parent module is still being parsed.
for i in range(520):
    (d/f'leaf{i}.asm').write_text(f'region data\n\tdword {i}\nend\n')
(d/'tree.asm').write_text(''.join(f'import "leaf{i}.asm" as part{i}\n' for i in range(520)) +
                          'region all_data\n' + ''.join(f'\temit part{i}.data\n' for i in reversed(range(520))) + 'end\n')
(d/'root.asm').write_text('import "tree.asm" as tree\nimport "leaf0.asm" as first\nemit tree.all_data\n')
expected = b''.join(i.to_bytes(4, 'little') for i in reversed(range(520)))
for abi in ('sysv_x64', 'aapcs64'):
    subprocess.run([compiler,'build','--debug','-t',abi,d/'root.asm','-o',d/'out'],check=True)
    assert (d/'out').read_bytes() == expected

# Both leaves import a module named io. Proof must follow the branch in its
# declaring module, even when the other io was registered first.
for i in (1,2):
    (d/f'io{i}.asm').write_text(f'''contract send{i}
    inputs none
    outputs none
    stack_max 0
    stack_net 0
end
region text
send{i}:
    ret
end
''')
    (d/f'caller{i}.asm').write_text(f'''import "io{i}.asm" as io
contract forward
    inputs none
    outputs none
    stack_max 0
    stack_net 0
end
region text
    emit io.text
forward:
    jmp io.send{i}
end
''')
for order in ((1,2),(2,1)):
    (d/'root.asm').write_text(''.join(f'import "caller{i}.asm" as unit{i}\nemit unit{i}.text\n' for i in order))
    out = subprocess.check_output([compiler,'check','--contracts','-t','sysv_x64',d/'root.asm'],text=True)
    assert '4 proven, 0 violated, 0 unproven, 0 findings' in out, out
PY
echo '=== 8. Build-time feature selection with optional -D names ==='
cat > "$TMP/features.asm" <<'ASM'
if_const cli_defined(WITH_OPTION)
    byte 11
elseif_const cli_defined(OTHER)
    byte 12
else
    byte 13
end
ASM
for flag in '' '-DWITH_OPTION' '-DWITH_OPTION=0' '-DOTHER'; do
    expected=11
    if [[ -z $flag ]]; then expected=13; elif [[ $flag == -DOTHER ]]; then expected=12; fi
    "$KY" build --target sysv_x64 ${flag:+"$flag"} "$TMP/features.asm" -o "$TMP/features.bin"
    [[ $(od -An -tu1 "$TMP/features.bin" | tr -d ' ') == "$expected" ]]
done
printf 'if_const cli_defined(123)\nbyte 1\nend\n' > "$TMP/bad-feature.asm"
if "$KY" build -t sysv_x64 "$TMP/bad-feature.asm" -o "$TMP/bad-feature.bin" 2>/dev/null; then
    echo 'FAIL: cli_defined accepted a non-identifier' >&2
    exit 1
fi
echo "ALL IMPORT ALIAS TESTS PASSED!"
