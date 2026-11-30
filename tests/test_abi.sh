#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

KY="./kyogre"

echo "=== 1. --abi Profiles, if_abi/elseif_abi, Arch Implication & Conflict Checks ==="
cat > "$TMP/cond.asm" <<'EOF'
if_abi sysv_x64
    byte 1
elseif_abi win64_x64
    byte 2
elseif_abi aapcs64
    byte 3
elseif_abi win64_a64
    byte 4
elseif_abi darwin_a64
    byte 5
elseif_abi darwin_x64
    byte 6
else
    byte 0
end

if_abi lp64
    byte 0x10
elseif_abi llp64
    byte 0x20
else
    byte 0x00
end

if_abi windows
    byte 0xA0
elseif_abi linux
    byte 0xB0
elseif_abi darwin
    byte 0xC0
else
    byte 0x00
end
EOF

check_hex() {
    local got expected label
    got=$(od -An -tx1 "$1" | tr -d ' \n')
    expected="$2"
    label="$3"
    if [ "$got" != "$expected" ]; then
        echo "FAIL ($label): got '$got', expected '$expected'"
        exit 1
    fi
}

for pair in \
    "sysv_x64:0110b0:sysv_x64" \
    "linux_x86_64:0110b0:sysv_x64" \
    "win64_x64:0220a0:win64_x64" \
    "windows_x86_64:0220a0:win64_x64" \
    "aapcs64:0310b0:aapcs64" \
    "linux_aarch64:0310b0:aapcs64" \
    "win64_a64:0420a0:win64_a64" \
    "win_arm64:0420a0:win64_a64" \
    "darwin_a64:0510c0:darwin_a64" \
    "macos_aarch64:0510c0:darwin_a64" \
    "darwin_x64:0610c0:darwin_x64" \
    "macos_x86_64:0610c0:darwin_x64"
do
    IFS=':' read -r abi exp canon <<< "$pair"
    "$KY" as --abi "$abi" --map "$TMP/m.txt" "$TMP/cond.asm" -o "$TMP/out.bin"
    check_hex "$TMP/out.bin" "$exp" "--abi $abi"
    grep -q "^abi:        $canon\$" "$TMP/m.txt" || { echo "FAIL: map missing canonical abi $canon"; cat "$TMP/m.txt"; exit 1; }
done

# Order-independent shorthand --arch + --abi
"$KY" as --arch aarch64 --abi win64 "$TMP/cond.asm" -o "$TMP/out.bin"
check_hex "$TMP/out.bin" "0420a0" "--arch aarch64 --abi win64"
"$KY" as --abi win64 --arch aarch64 "$TMP/cond.asm" -o "$TMP/out.bin"
check_hex "$TMP/out.bin" "0420a0" "--abi win64 --arch aarch64"

# No --abi preserves legacy behavior & --map format
"$KY" as --arch x86 --map "$TMP/m0.txt" "$TMP/cond.asm" -o "$TMP/out.bin"
check_hex "$TMP/out.bin" "000000" "no --abi"
! grep -q "^abi:" "$TMP/m0.txt"

# Conflicting --arch/--abi and unknown ABI must fail
for bad in \
    "--arch x86 --abi aapcs64" \
    "--arch aarch64 --abi sysv_x64" \
    "--arch x86 --abi darwin_a64" \
    "--arch aarch64 --abi win64_x64" \
    "--abi nonexistent_abi"
do
    if "$KY" as $bad "$TMP/cond.asm" -o "$TMP/out.bin" 2>"$TMP/err"; then
        echo "FAIL: expected failure for $bad"
        exit 1
    fi
done
echo "PASS: --abi profiles, if_abi/elseif_abi, implication & conflicts verified"

echo "=== 2. *_abixyz.asm Unit Selection, Logical Module Names, -I Precedence & Escape ==="
mkdir -p "$TMP/unit" "$TMP/inc1" "$TMP/inc2"

# Logical unit `worker`: ABI-specific implementations + generic fallback
cat > "$TMP/unit/worker.asm" <<'EOF'
region text
tag:
    byte 0x00
end
EOF

cat > "$TMP/unit/worker_abisysv_x64.asm" <<'EOF'
bits 64
contract ret_id
    inputs    rdi
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
tag:
    byte 0x11
ret_id:
    mov rax, rdi
    ret
end
EOF

cat > "$TMP/unit/worker_abiwin64_x64.asm" <<'EOF'
bits 64
contract ret_id
    inputs    rcx
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
tag:
    byte 0x22
ret_id:
    mov rax, rcx
    ret
end
EOF

cat > "$TMP/unit/worker_abiaapcs64.asm" <<'EOF'
contract ret_id
    inputs    x0
    outputs   x0
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
tag:
    byte 0x33
ret_id:
    ret
end
EOF

# Consumer imports logical "worker.asm" WITHOUT `as` — must keep module name `worker`!
cat > "$TMP/unit/app.asm" <<'EOF'
import "worker.asm"
emit worker.text
EOF

# Without --abi: selects literal worker.asm (0x00)
"$KY" as --arch x86 "$TMP/unit/app.asm" -o "$TMP/app_raw.bin"
check_hex "$TMP/app_raw.bin" "00" "no --abi selects literal worker.asm"

# --abi sysv_x64: selects worker_abisysv_x64.asm (logical module name `worker`)
"$KY" as --abi sysv_x64 --map "$TMP/app_sysv.map" "$TMP/unit/app.asm" -o "$TMP/app_sysv.bin"
test "$(od -An -tx1 -N1 "$TMP/app_sysv.bin" | tr -d ' \n')" = "11"
grep -q "module worker .*worker_abisysv_x64.asm" "$TMP/app_sysv.map"

# --abi win64_x64: selects worker_abiwin64_x64.asm
"$KY" as --abi win64_x64 --map "$TMP/app_win.map" "$TMP/unit/app.asm" -o "$TMP/app_win.bin"
test "$(od -An -tx1 -N1 "$TMP/app_win.bin" | tr -d ' \n')" = "22"
grep -q "module worker .*worker_abiwin64_x64.asm" "$TMP/app_win.map"

# --abi aapcs64: selects worker_abiaapcs64.asm + advise verifies its contract
"$KY" as --abi aapcs64 --map "$TMP/app_a64.map" "$TMP/unit/app.asm" -o "$TMP/app_a64.bin"
test "$(od -An -tx1 -N1 "$TMP/app_a64.bin" | tr -d ' \n')" = "33"
grep -q "module worker .*worker_abiaapcs64.asm" "$TMP/app_a64.map"
"$KY" advise --abi aapcs64 --contracts "$TMP/unit/app.asm" | grep -q '\[PROVEN  \] worker.ret_id'

# --abi darwin_x64: no darwin_x64 variant exists -> falls back cleanly to generic worker.asm
"$KY" as --abi darwin_x64 "$TMP/unit/app.asm" -o "$TMP/app_dar.bin"
check_hex "$TMP/app_dar.bin" "00" "darwin_x64 fallback to generic worker.asm"

# Explicit suffixed path escape: literal worker_abisysv_x64.asm under --abi win64_x64
cat > "$TMP/unit/escape.asm" <<'EOF'
import "worker_abisysv_x64.asm" as w
emit w.text
EOF
"$KY" as --abi win64_x64 --map "$TMP/esc.map" "$TMP/unit/escape.asm" -o "$TMP/esc.bin"
test "$(od -An -tx1 -N1 "$TMP/esc.bin" | tr -d ' \n')" = "11"
grep -q "module w .*worker_abisysv_x64.asm" "$TMP/esc.map"

# -I precedence: inc1 has generic + ABI variant; inc2 has ABI variant.
# Case A: inc1 has generic only, inc2 has ABI variant -> inc1 (earlier dir) wins over inc2?
# Wait: per directory, check ABI variant then generic: inc1 generic hits before searching inc2.
printf 'region text\nbyte 0xA1\nend\n' > "$TMP/inc1/modx.asm"
printf 'region text\nbyte 0xB2\nend\n' > "$TMP/inc2/modx_abisysv_x64.asm"
cat > "$TMP/inc_test.asm" <<'EOF'
import "modx.asm"
emit modx.text
EOF
"$KY" as --abi sysv_x64 -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/inc_test.asm" -o "$TMP/inc_a.bin"
check_hex "$TMP/inc_a.bin" "a1" "-I dir1 generic beats -I dir2 variant"
# Case B: once dir1 ALSO has the ABI variant, dir1 ABI variant beats dir1 generic!
printf 'region text\nbyte 0xA9\nend\n' > "$TMP/inc1/modx_abisysv_x64.asm"
"$KY" as --abi sysv_x64 -I "$TMP/inc1" -I "$TMP/inc2" "$TMP/inc_test.asm" -o "$TMP/inc_b.bin"
check_hex "$TMP/inc_b.bin" "a9" "-I dir1 ABI variant beats dir1 generic"

echo "PASS: *_abixyz.asm resolution, logical module naming, escape & -I precedence verified"
