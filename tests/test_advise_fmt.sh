#!/usr/bin/env bash
# Test suite for Sapphire Advisor Formatter & Safe Edit Engine (Milestone A)
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="${TMPDIR:-/tmp/opencode}/sapphire_test_advise_fmt_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok() {
    PASS=$((PASS + 1))
    echo "  PASS: $1"
}

fail() {
    FAIL=$((FAIL + 1))
    echo "  FAIL: $1"
}

echo "=== Sapphire Advisor Formatter & Safe Edit Engine Tests ==="

# ----------------------------------------------------------------------------
# 1. Suggest mode (`advise --fmt`): detects spaces, trailing ws, CRLF; exits 0, no edit
# ----------------------------------------------------------------------------
printf 'region text\r\nfoo:   \r\n    do\r\n        ret   \r\n    end\r\nend\r\n' > "$TMP/suggest.asm"
cp "$TMP/suggest.asm" "$TMP/suggest.orig"

OUT="$("$SAPPHIRE" advise --target sysv_x64 --fmt "$TMP/suggest.asm")"
if echo "$OUT" | grep -q '\[indent-style\]' && echo "$OUT" | grep -q '\[trailing-whitespace\]'; then
    ok "suggest mode reports [indent-style] and [trailing-whitespace]"
else
    fail "suggest mode missing expected findings: $OUT"
fi

if cmp -s "$TMP/suggest.asm" "$TMP/suggest.orig"; then
    ok "suggest mode does not modify file on disk"
else
    fail "suggest mode unexpectedly modified file on disk"
fi

# ----------------------------------------------------------------------------
# 2. Check mode (`check --fmt`): exits non-zero on unformatted, 0 after fix
# ----------------------------------------------------------------------------
set +e
"$SAPPHIRE" check --target sysv_x64 --fmt "$TMP/suggest.asm" >/dev/null 2>&1
RC=$?
set -e
if [ "$RC" -ne 0 ]; then
    ok "check --fmt exits non-zero on unformatted file (rc=$RC)"
else
    fail "check --fmt exited 0 on unformatted file"
fi

# ----------------------------------------------------------------------------
# 3. Preview mode (`advise --fmt --diff`): emits unified diff without modifying disk
# ----------------------------------------------------------------------------
DIFF_OUT="$("$SAPPHIRE" advise --target sysv_x64 --fmt --diff "$TMP/suggest.asm")"
if echo "$DIFF_OUT" | grep -q '^--- ' && echo "$DIFF_OUT" | grep -q '^+++ ' && echo "$DIFF_OUT" | grep -q '^@@ ' && echo "$DIFF_OUT" | grep -q '^-    do' && echo "$DIFF_OUT" | grep -q '^+	do$'; then
    ok "preview mode (--fmt --diff) emits unified diff"
else
    fail "preview mode (--fmt --diff) unexpected output: $DIFF_OUT"
fi

if cmp -s "$TMP/suggest.asm" "$TMP/suggest.orig"; then
    ok "preview mode (--fmt --diff) does not modify file on disk"
else
    fail "preview mode (--fmt --diff) unexpectedly modified file on disk"
fi

# ----------------------------------------------------------------------------
# 4. Actuate mode (`advise --fmt --fix`): comprehensive syntax fixture
# ----------------------------------------------------------------------------
cat > "$TMP/complex.asm" <<'EOF'
// Comprehensive formatting fixture
import "std/abi/linux.asm" as sys

CONST_A   = 1
CONST_BB  = 22


    


struct Pair, layout=c
    first:  u64
    second: u64
end
assert Pair.SIZE == 16

enum Color
    RED
    GREEN
end

contract demo_fn
    inputs    abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.t0, flags
    stack_max 64
    stack_net 0
end

/*
    Multi-line block comment
      with preserved indentation
*/

region rodata, align=8
    dword 0x11223344
    byte "end if while match then", 0
end

region text, align=16

// Routine doc comment at region top
demo_fn:
    do
        let x @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            if x == 0 then
                r0 = 1
            elseif x == 1 then
                r0 = 2
            else
                r0 = 3
            end
            while x >u 10 do
                x -= 1
            end
            repeat
                t0 = x
                x += 1
            until x == 1
            match x
                when 0 goto .done
                when 1, 2 then
                    r0 = 10
                when 3 then
                    r0 = 20
                else goto .done
            end
            match x
                when 4 then
                    r0 = 40
                else
                    r0 = 50
            end
            if_arch x86
                nop
            else
                nop
            end
        .done:
        end
        ret
    end

// Labels named `do:` and `end:` must NOT confuse block depth
raw_labels:
    xor eax, eax
do:
    nop
end:
    ret
end

emit rodata
emit text
EOF

# Add trailing whitespace on a line and verify --fmt --fix cleans it
sed -i 's/CONST_A   = 1/CONST_A   = 1   /' "$TMP/complex.asm"

# Assemble BEFORE formatting
"$SAPPHIRE" build --target sysv_x64 "$TMP/complex.asm" -o "$TMP/complex_before.bin"

FIX_OUT="$("$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/complex.asm")"
if echo "$FIX_OUT" | grep -q "formatted $TMP/complex.asm"; then
    ok "actuate mode (--fmt --fix) reports formatted file"
else
    fail "actuate mode (--fmt --fix) missing confirmation: $FIX_OUT"
fi

# Verify canonical single-tab indentation on key lines
if grep -q $'^\tfirst:  u64$' "$TMP/complex.asm" \
    && grep -q $'^\tRED$' "$TMP/complex.asm" \
    && grep -q $'^\tinputs    abi.arg1$' "$TMP/complex.asm" \
    && grep -q $'^\tdword 0x11223344$' "$TMP/complex.asm" \
    && grep -q $'^\tdo$' "$TMP/complex.asm" \
    && grep -q $'^\t\tframe save abi.lr, align 16$' "$TMP/complex.asm" \
    && grep -q $'^\t\t\t\twhen 0 goto .done$' "$TMP/complex.asm" \
    && grep -q $'^\t\t\t\t\tr0 = 10$' "$TMP/complex.asm" \
    && grep -q $'^\t\t\t\telse goto .done$' "$TMP/complex.asm" \
    && grep -q $'^do:$' "$TMP/complex.asm" \
    && grep -q $'^end:$' "$TMP/complex.asm" \
    && grep -q '^      with preserved indentation$' "$TMP/complex.asm" \
    && grep -q '^CONST_A   = 1$' "$TMP/complex.asm"; then
    ok "canonical single-tab indentation applied across all Sapphire constructs"
else
    fail "canonical indentation mismatch in formatted complex.asm"
    cat -A "$TMP/complex.asm"
fi

# Assemble AFTER formatting and verify 0-byte semantic invariance
"$SAPPHIRE" build --target sysv_x64 "$TMP/complex.asm" -o "$TMP/complex_after.bin"
if cmp -s "$TMP/complex_before.bin" "$TMP/complex_after.bin"; then
    ok "0-byte semantic invariance on complex.asm (sysv_x64)"
else
    fail "complex.asm binary changed after formatting"
fi

# ----------------------------------------------------------------------------
# 5. Idempotency: second --fmt --fix is a no-op and check --fmt exits 0
# ----------------------------------------------------------------------------
cp "$TMP/complex.asm" "$TMP/complex.pass1"
FIX_OUT2="$("$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/complex.asm")"
if cmp -s "$TMP/complex.asm" "$TMP/complex.pass1" && [ -z "$FIX_OUT2" ]; then
    ok "idempotency: second --fmt --fix produces 0 changes"
else
    fail "second --fmt --fix was not a no-op: '$FIX_OUT2'"
fi

if "$SAPPHIRE" check --target sysv_x64 --fmt "$TMP/complex.asm" >/dev/null; then
    ok "check --fmt passes with 0 findings after formatting"
else
    fail "check --fmt failed on already-formatted complex.asm"
fi

# ----------------------------------------------------------------------------
# 6. 0-byte semantic invariance on real std/ modules (qoi.asm & bytebuf.asm)
#    on BOTH sysv_x64 and aapcs64!
# ----------------------------------------------------------------------------
"${HYDRO:-./hydro}" compile --reproducible std/image/qoi.hydro -o "$TMP/qoi.asm"
cp std/ds/bytebuf.asm "$TMP/bytebuf.asm"
# Fix relative imports inside copied bytebuf.asm so it resolves via std/
sed -i 's|"\.\./abi/linux.asm"|"std/abi/linux.asm"|; s|"\.\./fmt_float.hydro"|"std/fmt_float.hydro"|; s|"\.\./os/vm.asm"|"std/os/vm.asm"|' "$TMP/bytebuf.asm"

cat > "$TMP/use_qoi.asm" <<EOF
import "$TMP/qoi.asm" as qoi
emit qoi.text
EOF

cat > "$TMP/use_bb.asm" <<EOF
import "$TMP/bytebuf.asm" as bb
emit bb.text
EOF

for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/use_qoi.asm" -o "$TMP/qoi_${tgt}_before.bin"
    "$SAPPHIRE" build --target "$tgt" "$TMP/use_bb.asm" -o "$TMP/bb_${tgt}_before.bin"
done

"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/qoi.asm" >/dev/null
"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/bytebuf.asm" >/dev/null

# Verify both formatted std/ copies pass check --fmt cleanly (idempotent)
if "$SAPPHIRE" check --target sysv_x64 --fmt "$TMP/qoi.asm" >/dev/null && "$SAPPHIRE" check --target sysv_x64 --fmt "$TMP/bytebuf.asm" >/dev/null; then
    ok "formatted qoi.asm and bytebuf.asm pass check --fmt (idempotent)"
else
    fail "formatted qoi.asm or bytebuf.asm failed check --fmt"
fi

for tgt in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/use_qoi.asm" -o "$TMP/qoi_${tgt}_after.bin"
    "$SAPPHIRE" build --target "$tgt" "$TMP/use_bb.asm" -o "$TMP/bb_${tgt}_after.bin"
    if cmp -s "$TMP/qoi_${tgt}_before.bin" "$TMP/qoi_${tgt}_after.bin"; then
        ok "0-byte semantic invariance on std/image/qoi.hydro ($tgt)"
    else
        fail "qoi.asm binary differed after formatting ($tgt)"
    fi
    if cmp -s "$TMP/bb_${tgt}_before.bin" "$TMP/bb_${tgt}_after.bin"; then
        ok "0-byte semantic invariance on std/ds/bytebuf.asm ($tgt)"
    else
        fail "bytebuf.asm binary differed after formatting ($tgt)"
    fi
done

# ----------------------------------------------------------------------------
# 7. Root-file-only safety & --all-files (never touches std/)
# ----------------------------------------------------------------------------
cat > "$TMP/lib.asm" <<'EOF'
region text
lib_fn:
    do
        ret
    end
end
EOF
cp "$TMP/lib.asm" "$TMP/lib.orig"

cat > "$TMP/app.asm" <<EOF
import "std/abi/linux.asm" as sys
import "$TMP/lib.asm" as lib

region text
main_fn:
    do
        ret
    end
end
emit text
emit lib.text
EOF

# Record std/abi/linux.asm checksum to ensure --all-files never touches std/
STD_SHA_BEFORE="$(sha256sum std/abi/linux.asm)"

"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/app.asm" >/dev/null
if grep -q $'^\tdo$' "$TMP/app.asm" && cmp -s "$TMP/lib.asm" "$TMP/lib.orig"; then
    ok "root-file-only safety: formats app.asm without touching imported lib.asm"
else
    fail "root-file-only safety violated"
fi

# Now pass --all-files: should format lib.asm, must NOT touch std/abi/linux.asm
"$SAPPHIRE" advise --target sysv_x64 --fmt --fix --all-files "$TMP/app.asm" >/dev/null
STD_SHA_AFTER="$(sha256sum std/abi/linux.asm)"
if grep -q $'^\tdo$' "$TMP/lib.asm" && [ "$STD_SHA_BEFORE" = "$STD_SHA_AFTER" ]; then
    ok "--all-files formats imported local lib.asm and never touches std/"
else
    fail "--all-files failed or modified std/"
fi

# ----------------------------------------------------------------------------
# 8. Flag combinations: --no-fmt and --hide indent-style
# ----------------------------------------------------------------------------
cp "$TMP/suggest.orig" "$TMP/no_fmt.asm"
if "$SAPPHIRE" check --target sysv_x64 --fmt --no-fmt "$TMP/no_fmt.asm" >/dev/null; then
    ok "--no-fmt suppresses formatter checks"
else
    fail "--no-fmt did not suppress formatter checks"
fi

HIDE_OUT="$("$SAPPHIRE" advise --target sysv_x64 --fmt --hide indent-style "$TMP/no_fmt.asm")"
if ! echo "$HIDE_OUT" | grep -q '\[indent-style\]' && echo "$HIDE_OUT" | grep -q '\[trailing-whitespace\]'; then
    ok "--hide indent-style suppresses only indent-style"
else
    fail "--hide indent-style unexpected output: $HIDE_OUT"
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
