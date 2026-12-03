#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/test_rsp_$$"
QEMU_PIDS=()

cleanup() {
    for pid in "${QEMU_PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

wait_for_sock() {
    local sock="$1"
    for _ in $(seq 1 80); do
        [ -S "$sock" ] && return 0
        sleep 0.05
    done
    echo "ERROR: timed out waiting for socket $sock" >&2
    return 1
}

wait_for_tcp() {
    local port="$1"
    for _ in $(seq 1 80); do
        if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
            exec 3>&-
            # Note: qemu user-mode -g accepts only the first connection, so don't probe by connecting!
            return 0
        fi
        sleep 0.05
    done
    return 0
}

wait_for_listen() {
    local port_hex
    port_hex="$(printf '%04X' "$1")"
    for _ in $(seq 1 80); do
        if grep -q ":${port_hex} 00000000:0000 0A" /proc/net/tcp 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    echo "ERROR: timed out waiting for TCP listener on port $1" >&2
    return 1
}

echo "==> 1. Checking Kyogre contracts on RSP modules (rspcli + mock_test)..."
for src in "$ROOT/tools/defogger/target/rsp/rspcli.asm" "$ROOT/tools/defogger/target/rsp/mock_test.asm"; do
    ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --contracts -I "$ROOT" "$src" 2>&1)"
    if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[contract-violation\]'; then
        echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[contract-violation\]' >&2
        echo "ERROR: contract violation detected in $src" >&2
        exit 1
    fi
done
echo "[PASS] 0 contract violations"

echo "==> 2. Assembling rspcli deterministically & mock_test..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/target/rsp/rspcli.asm" -o "$SCRATCH/rspcli_1"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/target/rsp/rspcli.asm" -o "$SCRATCH/rspcli_2"
cmp -s "$SCRATCH/rspcli_1" "$SCRATCH/rspcli_2"
chmod +x "$SCRATCH/rspcli_1"
RSPCLI="$SCRATCH/rspcli_1"
echo "[PASS] deterministic assembly (byte-identical ELF64)"

nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/target/rsp/mock_test.asm" -o "$SCRATCH/mock_test"
chmod +x "$SCRATCH/mock_test"

echo "==> 3. Running pure-assembly mock-peer replay & protocol stress tests..."
nice -n 10 "$SCRATCH/mock_test" "$ROOT/tests/defogger/fixtures/protocols/qemu_a64_golden.rsp"

echo "==> 4. Assembling QEMU guest fixtures with kyogre..."
nice -n 10 "$KYOGRE" as --arch x86 --raw --map "$SCRATCH/x86_boot.map" \
    "$ROOT/tests/defogger/fixtures/bare/x86_boot.asm" -o "$SCRATCH/x86_boot.bin"
nice -n 10 "$KYOGRE" as --arch aarch64 --raw --map "$SCRATCH/a64_bare.map" \
    "$ROOT/tests/defogger/fixtures/bare/a64_bare.asm" -o "$SCRATCH/a64_bare.bin"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" --map "$SCRATCH/user_x64.map" \
    "$ROOT/tests/defogger/fixtures/bare/user_x64.asm" -o "$SCRATCH/user_x64"
nice -n 10 "$KYOGRE" as --arch aarch64 -I "$ROOT" --map "$SCRATCH/user_a64.map" \
    "$ROOT/tests/defogger/fixtures/bare/user_a64.asm" -o "$SCRATCH/user_a64"
chmod +x "$SCRATCH/user_x64" "$SCRATCH/user_a64"

sym_addr() {
    awk -v s="$2" '$2 == s { print $1; exit }' "$1"
}

echo "==> 5. Headless qemu-system-x86_64 (16-bit BIOS boot sector)..."
X86_SOCK="$SCRATCH/x86.sock"
X86_BP="$(sym_addr "$SCRATCH/x86_boot.map" x86_boot.bp_here)"
nice -n 10 timeout 20 qemu-system-x86_64 \
    -machine pc -accel tcg -display none -net none -nodefaults \
    -drive format=raw,file="$SCRATCH/x86_boot.bin",if=ide \
    -S -chardev socket,id=gdb0,path="$X86_SOCK",server=on,wait=off -gdb chardev:gdb0 \
    </dev/null >/dev/null 2>&1 &
QPID=$!
QEMU_PIDS+=("$QPID")
wait_for_sock "$X86_SOCK"

OUT="$(nice -n 10 timeout 15 "$RSPCLI" --unix "$X86_SOCK" \
    -ex "describe" \
    -ex "threads" \
    -ex "hbreak $X86_BP 1" \
    -ex "cont" \
    -ex "reg rip" \
    -ex "reg rax" \
    -ex "reg rbx" \
    -ex "reg rcx" \
    -ex "reg rdx" \
    -ex "unhbreak $X86_BP 1" \
    -ex "step" \
    -ex "watch 0x500 2" \
    -ex "cont" \
    -ex "unwatch 0x500 2" \
    -ex "step" \
    -ex "mem 0x500 2" \
    -ex "wmem 0x510 cafebabe" \
    -ex "mem 0x510 4" \
    -ex "detach")"
kdb_assert_grep "$OUT" "arch=i386:x86-64"
kdb_assert_grep "$OUT" "threads:1"
kdb_assert_grep "$OUT" "rip=0x7c18"
kdb_assert_grep "$OUT" "rax=0x1234"
kdb_assert_grep "$OUT" "rbx=0x5678"
kdb_assert_grep "$OUT" "rcx=0x9abc"
kdb_assert_grep "$OUT" "rdx=0xdef0"
kdb_assert_grep "$OUT" "stop kind=watch sig=5 watch=0x500"
kdb_assert_grep "$OUT" "mem 0x500: 3412"
kdb_assert_grep "$OUT" "mem 0x510: cafebabe"
kdb_assert_grep "$OUT" "detached"
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
echo "[PASS] qemu-system-x86_64 (xml, hbreak, regs, step, watchpoint, mem r/w, detach)"

echo "==> 6. Headless qemu-system-aarch64 (-M virt -cpu cortex-a76)..."
A64_SOCK="$SCRATCH/a64.sock"
A64_BP="$(sym_addr "$SCRATCH/a64_bare.map" a64_bare.bp_here)"
nice -n 10 timeout 20 qemu-system-aarch64 \
    -M virt -cpu cortex-a76 -accel tcg -display none -net none -nodefaults \
    -device loader,file="$SCRATCH/a64_bare.bin",addr=0x40200000,cpu-num=0 \
    -S -chardev socket,id=gdb0,path="$A64_SOCK",server=on,wait=off -gdb chardev:gdb0 \
    </dev/null >/dev/null 2>&1 &
QPID=$!
QEMU_PIDS+=("$QPID")
wait_for_sock "$A64_SOCK"

OUT="$(nice -n 10 timeout 15 "$RSPCLI" --unix "$A64_SOCK" \
    -ex "describe" \
    -ex "threads" \
    -ex "break $A64_BP 4" \
    -ex "cont" \
    -ex "reg pc" \
    -ex "reg x0" \
    -ex "reg x1" \
    -ex "reg x2" \
    -ex "unbreak $A64_BP 4" \
    -ex "step" \
    -ex "watch 0x40300000 8" \
    -ex "cont" \
    -ex "unwatch 0x40300000 8" \
    -ex "step" \
    -ex "mem 0x40300000 8" \
    -ex "wmem 0x40300008 deadbeef" \
    -ex "mem 0x40300008 4" \
    -ex "detach")"
kdb_assert_grep "$OUT" "arch=aarch64"
kdb_assert_grep "$OUT" "threads:1"
kdb_assert_grep "$OUT" "pc=0x40200014"
kdb_assert_grep "$OUT" "x0=0x56781234"
kdb_assert_grep "$OUT" "x1=0xdeadbeef"
kdb_assert_grep "$OUT" "x2=0x40300000"
kdb_assert_grep "$OUT" "stop kind=watch sig=5 watch=0x40300000"
kdb_assert_grep "$OUT" "mem 0x40300000: 3412785600000000"
kdb_assert_grep "$OUT" "mem 0x40300008: deadbeef"
kdb_assert_grep "$OUT" "detached"
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
echo "[PASS] qemu-system-aarch64 (xml, swbreak, regs, step, watchpoint, mem r/w, detach)"

echo "==> 7. Headless qemu-x86_64 user-mode (-g TCP loopback)..."
read -r PORT_X64 PORT_A64 <<< "$(kdb_alloc_ports 2)"
UX64_BP="$(sym_addr "$SCRATCH/user_x64.map" user_x64.bp_here)"
nice -n 10 timeout 15 qemu-x86_64 -g "$PORT_X64" "$SCRATCH/user_x64" &
QPID=$!
QEMU_PIDS+=("$QPID")
kdb_wait_for_listen "$PORT_X64" "$QPID"

OUT="$(nice -n 10 timeout 10 "$RSPCLI" --tcp "$PORT_X64" \
    -ex "describe" \
    -ex "break $UX64_BP 1" \
    -ex "cont" \
    -ex "reg rax" \
    -ex "reg rbx" \
    -ex "reg rcx" \
    -ex "unbreak $UX64_BP 1" \
    -ex "step" \
    -ex "detach")"
kdb_assert_grep "$OUT" "arch=i386:x86-64"
kdb_assert_grep "$OUT" "rax=0x1122334455667788"
kdb_assert_grep "$OUT" "rbx=0xdeadbeefcafebabe"
kdb_assert_grep "$OUT" "rcx=0x42"
kdb_assert_grep "$OUT" "detached"
wait "$QPID"
echo "[PASS] qemu-x86_64 user-mode (TCP, xml, break, regs, step, detach, clean exit)"

echo "==> 8. Headless qemu-aarch64 user-mode (-g TCP loopback)..."
UA64_BP="$(sym_addr "$SCRATCH/user_a64.map" user_a64.bp_here)"
nice -n 10 timeout 15 qemu-aarch64 -g "$PORT_A64" "$SCRATCH/user_a64" &
QPID=$!
QEMU_PIDS+=("$QPID")
kdb_wait_for_listen "$PORT_A64" "$QPID"

OUT="$(nice -n 10 timeout 10 "$RSPCLI" --tcp "$PORT_A64" \
    -ex "describe" \
    -ex "break $UA64_BP 4" \
    -ex "cont" \
    -ex "reg x0" \
    -ex "reg x1" \
    -ex "reg x2" \
    -ex "unbreak $UA64_BP 4" \
    -ex "step" \
    -ex "detach")"
kdb_assert_grep "$OUT" "arch=aarch64"
kdb_assert_grep "$OUT" "x0=0x1122334455667788"
kdb_assert_grep "$OUT" "x1=0xdeadbeefcafebabe"
kdb_assert_grep "$OUT" "x2=0x42"
kdb_assert_grep "$OUT" "detached"
wait "$QPID"
echo "[PASS] qemu-aarch64 user-mode (TCP, xml, break, regs, step, detach, clean exit)"

echo "ALL RSP TESTS PASSED"
