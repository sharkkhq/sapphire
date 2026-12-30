#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
KY="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/hydro-reg-local.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/reg.hydro" <<'EOF'
struct Pair
    value: u64
end
enum Choice: u64
    ONE = 1
end
region text
noinline function touch(value: u64): u64
    return value + 1
end
export function run(): u64
    local reg: u64 = 42
    reg local pinned: u64
    pinned = 7
    reg local index: u64 = 0
    while index < 8 do
        pinned = touch(pinned)
        index += 1
    end
    if reg ~= 42 then return 1 end
    if pinned ~= 15 then return 2 end
    if index ~= 8 then return 3 end
    if true then
        reg local pointer: *u64 = &reg
        if pointer.* ~= 42 then return 4 end
    end
    if true then
        reg local flag: bool = true
        if not flag then return 5 end
    end
    if true then
        reg local fraction: f64 = 1.5
        if fraction ~= 1.5 then return 6 end
    end
    if true then
        reg local choice: Choice = Choice.ONE
        if choice ~= Choice.ONE then return 7 end
    end
    if true then
        reg local callback: function(u64): u64 = touch
        if callback(8) ~= 9 then return 8 end
    end
    return 42
end
end
EOF

# The test deliberately puts ordinary locals ahead of an explicit local, so a
# score-based allocator cannot accidentally satisfy the register assertion.
cat > "$TMP/priority.hydro" <<'EOF'
region text
export function priority(): u64
    local ordinary: u64 = 1
    reg local pinned: u64 = 2
    local another: u64 = 3
    ordinary += another
    ordinary += another
    return ordinary + pinned
end
end
EOF

cat > "$TMP/driver.asm" <<'EOF'
import "std/host_exe.asm" as host
import "reg.hydro" as mod
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
    do
        tail_invoke mod.run
    end
emit mod.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

cat > "$TMP/generated.asm" <<'EOF'
import "std/host_exe.asm" as host
import "reg.asm" as mod
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
    do
        tail_invoke mod.run
    end
emit mod.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$KY" build -t aapcs64 tools/hydro/hydro.asm -o "$TMP/hydro_a64"
"$KY" build -t sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro_x64"
chmod +x "$TMP/hydro_a64" "$TMP/hydro_x64"
case "$HOST_ARCH" in
    aarch64) run_a64 "$TMP/hydro_a64" compile --reproducible "$TMP/reg.hydro" -o "$TMP/reg.asm"; HYDRO="$TMP/hydro_a64" ;;
    x86_64) run_x64 "$TMP/hydro_x64" compile --reproducible "$TMP/reg.hydro" -o "$TMP/reg.asm"; HYDRO="$TMP/hydro_x64" ;;
    *) echo 'unsupported host'; exit 1 ;;
esac
if [[ "$HOST_ARCH" == aarch64 ]] || [[ -n "$A64_QEMU" ]]; then
    run_a64 "$TMP/hydro_a64" compile --reproducible "$TMP/reg.hydro" -o "$TMP/a64.asm"
    cmp "$TMP/reg.asm" "$TMP/a64.asm"
fi
if [[ "$HOST_ARCH" == x86_64 ]] || [[ -n "$X64_QEMU" ]]; then
    run_x64 "$TMP/hydro_x64" compile --reproducible "$TMP/reg.hydro" -o "$TMP/x64.asm"
    cmp "$TMP/reg.asm" "$TMP/x64.asm"
fi
awk '$1 == "//" && $2 == "@hydro-local" && $4 == "pinned" { if ($8 != 1 || $9 > 4) exit 1; found=1 } END { if (!found) exit 1 }' "$TMP/reg.asm"
awk '$2 == "@hydro-local" && $4 ~ /^(pinned|index|pointer|flag|fraction|choice|callback)$/ { if ($8 != 1 || $9 > 4 || $10 != 0) exit 1; found++ } END { if (found != 7) exit 1 }' "$TMP/reg.asm"
"$HYDRO" compile --reproducible "$TMP/priority.hydro" -o "$TMP/priority.asm"
awk '$1 == "//" && $2 == "@hydro-local" && $4 == "pinned" { if ($8 != 1 || $9 > 4) exit 1; found=1 } END { if (!found) exit 1 }' "$TMP/priority.asm"

negative() {
    local name=$1 message=$2 source=$3
    printf '%s\n' "$source" > "$TMP/$name.hydro"
    if "$HYDRO" check "$TMP/$name.hydro" > "$TMP/$name.log" 2>&1; then echo "unexpected success: $name"; exit 1; fi
    grep -F "$message" "$TMP/$name.log"
    printf 'import "%s.hydro" as bad\n' "$name" > "$TMP/$name.asm"
    for target in aapcs64 sysv_x64; do
        if "$KY" build -t "$target" -I "$TMP" "$TMP/$name.asm" -o "$TMP/$name.out" > "$TMP/$name.direct.log" 2>&1; then echo "unexpected direct success: $name ($target)"; exit 1; fi
        grep -F "$message" "$TMP/$name.direct.log"
    done
}
negative addr 'cannot take address of reg local' $'region text\nfunction bad(): u64\nreg local x: u64 = 1\nlocal p = &x\nreturn 1\nend\nend'
negative struct 'reg local requires a scalar or pointer type' $'struct Pair\nvalue: u64\nend\nregion text\nfunction bad(): u64\nreg local x: Pair\nreturn 1\nend\nend'
negative vector 'reg local requires a scalar or pointer type' $'region text\nfunction bad(): u64\nreg local x: u8x16 = u8x16(0)\nreturn 1\nend\nend'
negative budget 'reg local exceeds available callee-saved register budget' $'region text\nfunction bad(): u64\nreg local a: u64 = 1\nreg local b: u64 = 2\nreg local c: u64 = 3\nreg local d: u64 = 4\nreg local e: u64 = 5\nreg local f: u64 = 6\nreturn a+b+c+d+e+f\nend\nend'
negative uninit 'use of uninitialized local' $'region text\nfunction bad(): u64\nreg local x: u64\nreturn x\nend\nend'
negative pin 'reg local exceeds available callee-saved register budget' $'pin held: u64 @ sysv_x64:rbx, aapcs64:x19\nregion text\nfunction bad(): u64\nreg local a: u64 = 1\nreg local b: u64 = 2\nreg local c: u64 = 3\nreg local d: u64 = 4\nreg local e: u64 = 5\nreturn a+b+c+d+e\nend\nend'
cat > "$TMP/scopes.hydro" <<'EOF'
region text
export function scopes(): u64
    if true then
        reg local a: u64 = 1
        if a ~= 1 then return 1 end
    end
    if true then
        reg local b: u64 = 2
        if b ~= 2 then return 2 end
    end
    if true then
        reg local c: u64 = 3
        if c ~= 3 then return 3 end
    end
    if true then
        reg local d: u64 = 4
        if d ~= 4 then return 4 end
    end
    if true then
        reg local e: u64 = 5
        if e ~= 5 then return 5 end
    end
    if true then
        reg local f: u64 = 6
        if f ~= 6 then return 6 end
    end
    return 42
end
end
EOF
"$HYDRO" compile --reproducible "$TMP/scopes.hydro" -o "$TMP/scopes.asm"
awk '$2 == "@hydro-local" && $4 ~ /^(a|b|c|d|e|f)$/ { if ($8 != 1 || $9 != 0) exit 1; found++ } END { if (found != 6) exit 1 }' "$TMP/scopes.asm"

run_exit() {
    local status=0
    "$@" || status=$?
    if [[ $status != 42 ]]; then echo "unexpected exit $status: $*"; exit 1; fi
}
for target in aapcs64 sysv_x64; do
    "$KY" build -t "$target" -I "$TMP" "$TMP/driver.asm" -o "$TMP/direct-$target"
    "$KY" build -t "$target" -I "$TMP" "$TMP/generated.asm" -o "$TMP/generated-$target"
    chmod +x "$TMP/direct-$target" "$TMP/generated-$target"
    if [[ "$target" == aapcs64 && ( "$HOST_ARCH" == aarch64 || -n "$A64_QEMU" ) ]]; then
        run_exit run_a64 "$TMP/direct-$target"; run_exit run_a64 "$TMP/generated-$target"
    elif [[ "$target" == sysv_x64 && ( "$HOST_ARCH" == x86_64 || -n "$X64_QEMU" ) ]]; then
        run_exit run_x64 "$TMP/direct-$target"; run_exit run_x64 "$TMP/generated-$target"
    fi
done
for target in aapcs64 sysv_x64; do
    "$KY" check -t "$target" --failures-only --contracts src/sapphire.asm
done

echo 'PASS: Hydro reg local (syntax, budget, no spill, calls, loops, direct import, and cross-target emission)'
