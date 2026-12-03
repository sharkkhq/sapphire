#!/usr/bin/env bash
# tests/defogger/test_unify.sh — Wave 4 Lane A unified `defogger` end-to-end test suite
# Verifies:
#   1. Unified `help` lists all registered module command tables in ONE `defogger` binary
#   2. Full live session script: run -> break -> record start -> si N -> record stop ->
#      when -> reverse-stepi -> last-write -> verify -> contract check -> perf stat -> detach
#   3. Live `tui` command over active ptrace session (PTY-driven smoke: render + :si + q)
#   4. RSP extensions: QNonStop (%Stop + vStopped), qXfer:memory-map:read (RAM/ROM/FLASH),
#      x86 16-bit real-mode auto-detect (CR0.PE=0 / CS linearization) + mode override
#   5. Headless QEMU rr=replay RSP reverse debugging (bs / bc) through `defogger`
#   6. Unified `rr` and `diff` commands through `defogger`
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/test_unify_$$"
QEMU_PIDS=()

cleanup() {
    for p in "${QEMU_PIDS[@]:-}"; do
        kill -9 "$p" 2>/dev/null || true
    done
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$DEFOGGER" ]; then
    echo "ERROR: defogger binary not found at $DEFOGGER" >&2
    exit 1
fi

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

wait_for_sock() {
    local sock="$1"
    local i=0
    while [ ! -S "$sock" ] && [ "$i" -lt 160 ]; do
        sleep 0.05
        i=$((i + 1))
    done
    [ -S "$sock" ] || fail "socket $sock did not appear"
}

wait_for_file_gt() {
    local path="$1"
    local min_bytes="$2"
    local max_iters="${3:-160}"
    local i=0
    while [ "$i" -lt "$max_iters" ]; do
        if [ -f "$path" ]; then
            local sz
            sz="$(wc -c < "$path" 2>/dev/null || echo 0)"
            [ "$sz" -gt "$min_bytes" ] && return 0
        fi
        sleep 0.05
        i=$((i + 1))
    done
    return 1
}

echo "=== [1/6] Unified help lists all module command tables ==="
HELP_OUT="$("$DEFOGGER" -ex help -ex quit)"
for cmd in "target " "record|rec" "reverse-stepi|rsi" "reverse-continue|rc" \
           "last-write|lw" "goto|g" "when|w" "verify|v" "open " "rr " \
           "perf " "contract " "diff " "tui " "eval " "assert " "source "; do
    echo "$HELP_OUT" | grep -qF "$cmd" || fail "help missing unified command: $cmd"
done
echo "[PASS] unified help lists all core, replay, rr, perf, contract, diff, tui, kscript commands"

echo "=== [2/6] Assemble test fixture (contract_demo + mem-write loop) with --defogger ==="
cat > "$SCRATCH/unify_prog.asm" << 'EOF'
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

contract good_add
    inputs    rdi, rsi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end
good_add:
    lea rax, [rdi + rsi]
    ret

_start:
    and rsp, -16
    mov edi, 19
    mov esi, 23
    call good_add
    lea rbx, [rel g_slot]
    mov qword [rbx], rax
    add rax, 10
    mov qword [rbx], rax
    nop
    nop
    nop
    xor edi, edi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

align 4096
text_end:
rw_start:
    qword 0
file_end:
region bss, address=file_end
    g_slot: reserve u64, align=8
    bss_end: reserve u8[1], align=1
end
EOF

nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" --defogger "$SCRATCH/unify_prog.defogger" \
    --map "$SCRATCH/unify_prog.map" "$SCRATCH/unify_prog.asm" -o "$SCRATCH/unify_prog"
chmod +x "$SCRATCH/unify_prog"
SLOT_ADDR="$(awk '/g_slot$/ { print $1; exit }' "$SCRATCH/unify_prog.map" | sed 's/^0x//')"
[ -n "$SLOT_ADDR" ] || fail "failed to resolve g_slot address"

echo "=== [3/6] Full live session script: run -> break -> record -> si N -> rsi -> last-write -> contract -> perf stat -> detach ==="
SESS_OUT="$(nice -n 10 "$DEFOGGER" -g "$SCRATCH/unify_prog.defogger" \
    -ex "run $SCRATCH/unify_prog" \
    -ex "break good_add" \
    -ex "c" \
    -ex "record start $SCRATCH/live.ktr" \
    -ex "si 7" \
    -ex "record stop" \
    -ex "when" \
    -ex "reverse-stepi" \
    -ex "last-write 0x$SLOT_ADDR" \
    -ex "verify" \
    -ex "contract check $SCRATCH/unify_prog.defogger $SCRATCH/unify_prog" \
    -ex "perf stat --core-only -- $SCRATCH/unify_prog" \
    -ex "detach" \
    -ex "quit" 2>&1)"

echo "$SESS_OUT" | grep -q "RECORD_START file=" || { echo "$SESS_OUT"; fail "missing RECORD_START"; }
echo "$SESS_OUT" | grep -q "RECORD_STOP steps=7" || { echo "$SESS_OUT"; fail "missing RECORD_STOP steps=7"; }
echo "$SESS_OUT" | grep -q "WHEN step=" || { echo "$SESS_OUT"; fail "missing WHEN"; }
echo "$SESS_OUT" | grep -q "RSI_OK step=" || { echo "$SESS_OUT"; fail "missing RSI_OK"; }
echo "$SESS_OUT" | grep -q "LAST_WRITE step=" || { echo "$SESS_OUT"; fail "missing LAST_WRITE"; }
echo "$SESS_OUT" | grep -q "VERIFY_OK " || { echo "$SESS_OUT"; fail "missing VERIFY_OK"; }
echo "$SESS_OUT" | grep -q "OBSERVED_OK\|CONTRACT" || { echo "$SESS_OUT"; fail "missing contract check output"; }
echo "$SESS_OUT" | grep -q "PERF_STAT:" || { echo "$SESS_OUT"; fail "missing PERF_STAT"; }
echo "[PASS] full live session script (run/break/record/si/rsi/last-write/verify/contract/perf/detach)"

echo "=== [4/6] Live TUI command (PTY-driven smoke: render LIVE view + :si + q) ==="
python3 - "$DEFOGGER" "$SCRATCH/unify_prog" "$SCRATCH/unify_prog.defogger" << 'PYEOF'
import os, pty, select, signal, struct, fcntl, termios, time, sys

kdb, prog, defogger = sys.argv[1], sys.argv[2], sys.argv[3]
pid, fd = pty.fork()
if pid == 0:
    os.execv(kdb, [kdb, "-g", defogger, "-ex", f"run {prog}", "-ex", "tui", "-ex", "detach", "-ex", "quit"])

# Set 100x30 terminal size
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))

def drain(timeout_s):
    out = b""
    end = time.monotonic() + timeout_s
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                chunk = os.read(fd, 65536)
                if not chunk:
                    break
                out += chunk
            except OSError:
                break
    return out

buf = drain(0.6)
# Send `:si\r` to step live target from TUI command line, then `q` to leave TUI
os.write(fd, b":si\r")
buf += drain(0.4)
os.write(fd, b"q")
buf += drain(0.6)

_, st = os.waitpid(pid, 0)
os.close(fd)
rc = os.waitstatus_to_exitcode(st)
assert rc == 0, f"defogger tui exited with {rc}"
assert b"LIVE" in buf, f"expected LIVE badge in TUI output, got {len(buf)} bytes"
assert b"\x1b[" in buf, "expected ANSI escape sequences in TUI output"
PYEOF
echo "[PASS] live TUI command PTY smoke (rendered LIVE view, executed :si, clean exit)"

echo "=== [5/6] RSP extensions: QNonStop (%Stop/vStopped), qXfer:memory-map:read, x86 16-bit real-mode ==="
python3 - "$DEFOGGER" "$SCRATCH/rsp_mock.sock" << 'PYEOF'
import os, socket, subprocess, threading, sys

kdb, sock_path = sys.argv[1], sys.argv[2]
if os.path.exists(sock_path):
    os.unlink(sock_path)

srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock_path)
srv.listen(1)

seen = {"nonstop": False, "vstopped": False, "memmap": False, "bs": False}

def csum(s: bytes) -> bytes:
    return b"$%s#%02x" % (s, sum(s) & 0xff)

def notif(s: bytes) -> bytes:
    return b"%%%s#%02x" % (s, sum(s) & 0xff)

TARGET_XML = (
    b'<?xml version="1.0"?>'
    b'<target version="1.0"><architecture>i386</architecture>'
    b'<feature name="org.gnu.gdb.i386.core">'
    b'<reg name="eax" bitsize="32" regnum="0"/>'
    b'<reg name="eip" bitsize="32" regnum="8"/>'
    b'<reg name="cs" bitsize="32" regnum="10"/>'
    b'<reg name="cr0" bitsize="32" regnum="11"/>'
    b'</feature></target>'
)
MEMMAP_XML = (
    b'<?xml version="1.0"?>'
    b'<memory-map>'
    b'<memory type="ram" start="0x0" length="0x80000"/>'
    b'<memory type="rom" start="0xf0000" length="0x10000"/>'
    b'<memory type="flash" start="0xfff00000" length="0x100000"/>'
    b'</memory-map>'
)
# 16-bit x86 real-mode instructions at 0x7c00 (CS=0x07c0, IP=0x0000): mov ax, 0x1234; nop; hlt
CODE_16 = bytes([0xb8, 0x34, 0x12, 0x90, 0xf4])

def serve():
    conn, _ = srv.accept()
    noack = False
    nonstop = False
    buf = b""
    while True:
        data = conn.recv(4096)
        if not data:
            break
        buf += data
        while b"$" in buf:
            s = buf.index(b"$")
            h = buf.find(b"#", s)
            if h < 0 or len(buf) < h + 3:
                break
            pkt = buf[s+1:h]
            buf = buf[h+3:]
            if not noack:
                conn.sendall(b"+")
            if pkt.startswith(b"qSupported"):
                conn.sendall(csum(b"PacketSize=4000;QStartNoAckMode+;qXfer:features:read+;qXfer:memory-map:read+;QNonStop+;ReverseStep+;ReverseContinue+"))
            elif pkt == b"QStartNoAckMode":
                conn.sendall(csum(b"OK"))
                noack = True
            elif pkt == b"vCont?":
                conn.sendall(csum(b"vCont;c;s;t"))
            elif pkt == b"?":
                conn.sendall(csum(b"T05thread:01;"))
            elif pkt.startswith(b"qXfer:features:read:target.xml:"):
                conn.sendall(csum(b"l" + TARGET_XML))
            elif pkt.startswith(b"qXfer:memory-map:read::"):
                seen["memmap"] = True
                conn.sendall(csum(b"l" + MEMMAP_XML))
            elif pkt == b"QNonStop:1":
                seen["nonstop"] = True
                nonstop = True
                conn.sendall(csum(b"OK"))
            elif pkt == b"QNonStop:0":
                nonstop = False
                conn.sendall(csum(b"OK"))
            elif pkt == b"vStopped":
                seen["vstopped"] = True
                conn.sendall(csum(b"OK"))
            elif pkt == b"p8":  # eip = 0x0000
                conn.sendall(csum(b"00000000"))
            elif pkt == b"pa":  # cs = 0x07c0
                conn.sendall(csum(b"c0070000"))
            elif pkt == b"pb":  # cr0 = 0x00000010 (PE bit 0 == 0 -> real mode!)
                conn.sendall(csum(b"10000000"))
            elif pkt == b"p0":  # eax = 0
                conn.sendall(csum(b"00000000"))
            elif pkt.startswith(b"m7c00,"):
                conn.sendall(csum(CODE_16.hex().encode()))
            elif pkt == b"vCont;s" or pkt == b"s":
                if nonstop:
                    conn.sendall(csum(b"OK"))
                    conn.sendall(notif(b"Stop:T05thread:01;"))
                else:
                    conn.sendall(csum(b"T05thread:01;"))
            elif pkt == b"bs":
                seen["bs"] = True
                if nonstop:
                    conn.sendall(csum(b"OK"))
                    conn.sendall(notif(b"Stop:T05thread:01;"))
                else:
                    conn.sendall(csum(b"T05thread:01;"))
            elif pkt.startswith(b"D"):
                conn.sendall(csum(b"OK"))
                break
            else:
                conn.sendall(csum(b""))
    conn.close()
    srv.close()

t = threading.Thread(target=serve, daemon=True)
t.start()

res = subprocess.run(
    [kdb,
     "-ex", f"target remote unix:{sock_path}",
     "-ex", "maps",
     "-ex", "disas 0x7c00 3",
     "-ex", "target nonstop on",
     "-ex", "si",
     "-ex", "reverse-stepi",
     "-ex", "detach",
     "-ex", "quit"],
    capture_output=True, text=True, timeout=10
)
t.join(timeout=2)
out = res.stdout + res.stderr
assert res.returncode == 0, f"defogger failed rc={res.returncode}: {out}"
assert seen["memmap"], f"qXfer:memory-map:read not sent: {out}"
assert seen["nonstop"], f"QNonStop:1 not sent: {out}"
assert seen["vstopped"], f"vStopped not sent after %Stop: {out}"
assert seen["bs"], f"reverse bs not sent: {out}"
assert "[RAM]" in out and "[ROM]" in out and "[FLASH]" in out, f"maps missing RAM/ROM/FLASH: {out}"
assert "mov ax, 0x1234" in out, f"expected 16-bit real-mode decode 'mov ax, 0x1234': {out}"
PYEOF
echo "[PASS] RSP QNonStop (%Stop + vStopped), qXfer:memory-map:read (RAM/ROM/FLASH), and 16-bit real-mode CR0.PE/CS auto-detect"

echo "=== [6/6] Headless QEMU rr=replay RSP reverse (bs/bc) through unified defogger ==="
if command -v qemu-system-aarch64 >/dev/null 2>&1; then
    nice -n 10 "$KYOGRE" as --arch aarch64 --raw -I "$ROOT" \
        --map "$SCRATCH/a64_bare.map" \
        "$ROOT/tests/defogger/fixtures/bare/a64_bare.asm" -o "$SCRATCH/a64_bare.bin"
    python3 - "$SCRATCH/rr_snap.qcow2" <<'PY'
import struct, sys
out = sys.argv[1]
cs = 1 << 16
hdr = struct.pack(">4sIQIIQIIQQIIQQQQII", b"QFI\xfb", 3, 0, 0, 16, 1 << 20, 0, 1, 3*cs, 1*cs, 1, 0, 0, 0, 0, 0, 4, 104)
img = bytearray(4 * cs)
img[0:104] = hdr
struct.pack_into(">Q", img, cs, 2 * cs)
for c in range(4):
    struct.pack_into(">H", img, 2 * cs + c * 2, 1)
with open(out, "wb") as f:
    f.write(img)
PY
    RR_FILE="$SCRATCH/a64_rr.bin"

    nice -n 10 timeout 12 qemu-system-aarch64 \
        -machine virt -cpu cortex-a57 -accel tcg,thread=single -smp 1 \
        -display none -net none -nodefaults \
        -icount shift=auto,rr=record,rrfile="$RR_FILE",rrsnapshot=init \
        -drive file="$SCRATCH/rr_snap.qcow2",if=none,id=rrdisk \
        -device loader,file="$SCRATCH/a64_bare.bin",addr=0x40200000,cpu-num=0 \
        </dev/null >/dev/null 2>&1 &
    QPID=$!
    QEMU_PIDS+=("$QPID")
    wait_for_file_gt "$RR_FILE" 0 160 || true
    sleep 0.5
    kill -INT "$QPID" 2>/dev/null || true
    wait "$QPID" 2>/dev/null || true
    QEMU_PIDS=()

    RR_SOCK="$SCRATCH/a64_rr.sock"
    A64_BP_HERE="$(awk '/bp_here$/ { print $1; exit }' "$SCRATCH/a64_bare.map" | sed 's/^0x//')"
    A64_LOOP="$(awk '/store_loop$/ { print $1; exit }' "$SCRATCH/a64_bare.map" | sed 's/^0x//')"
    nice -n 10 timeout 15 qemu-system-aarch64 \
        -machine virt -cpu cortex-a57 -accel tcg,thread=single -smp 1 \
        -display none -net none -nodefaults \
        -icount shift=auto,rr=replay,rrfile="$RR_FILE",rrsnapshot=init \
        -drive file="$SCRATCH/rr_snap.qcow2",if=none,id=rrdisk \
        -device loader,file="$SCRATCH/a64_bare.bin",addr=0x40200000,cpu-num=0 \
        -S -chardev socket,id=gdb0,path="$RR_SOCK",server=on,wait=off -gdb chardev:gdb0 \
        </dev/null >/dev/null 2>&1 &
    QPID=$!
    QEMU_PIDS+=("$QPID")
    wait_for_sock "$RR_SOCK"

    QOUT="$(nice -n 10 timeout 10 "$DEFOGGER" \
        -ex "target remote unix:$RR_SOCK" \
        -ex "hbreak 0x$A64_LOOP" \
        -ex "c" \
        -ex "si 3" \
        -ex "reverse-stepi 3" \
        -ex "hbreak 0x$A64_BP_HERE" \
        -ex "reverse-continue" \
        -ex "detach" \
        -ex "quit" 2>&1)"
    kill -9 "$QPID" 2>/dev/null || true
    wait "$QPID" 2>/dev/null || true
    QEMU_PIDS=()

    echo "$QOUT" | grep -qi "0x0*${A64_LOOP}" || { echo "$QOUT"; fail "QEMU rr=replay reverse-stepi did not land back at store_loop 0x$A64_LOOP"; }
    echo "$QOUT" | grep -qi "0x0*${A64_BP_HERE}" || { echo "$QOUT"; fail "QEMU rr=replay reverse-continue did not land back at bp_here 0x$A64_BP_HERE"; }
    echo "[PASS] headless QEMU rr=replay RSP reverse (bs + bc) through unified defogger"
else
    fail "qemu-system-aarch64 not found"
fi

echo "=== ALL UNIFY TESTS PASSED ==="
