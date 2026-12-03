#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/test_record_$$"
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
    for _ in $(seq 1 160); do
        [ -S "$sock" ] && return 0
        sleep 0.05
    done
    echo "ERROR: timed out waiting for socket $sock" >&2
    return 1
}

wait_for_file_gt() {
    local path="$1"
    local min_bytes="$2"
    local max_iters="${3:-160}"
    for _ in $(seq 1 "$max_iters"); do
        if [ -f "$path" ]; then
            local sz
            sz="$(wc -c < "$path" 2>/dev/null || echo 0)"
            [ "$sz" -gt "$min_bytes" ] && return 0
        fi
        sleep 0.05
    done
    return 1
}

sym_addr() {
    awk -v s="$2" '$2 == s { gsub(/^0x0*/, "", $1); print $1; exit }' "$1"
}

# Create a minimal valid empty qcow2 v3 image (64 KiB clusters, 1 MiB virtual size)
# so QEMU -icount rrsnapshot=init works without requiring qemu-img.
make_empty_qcow2() {
    python3 - "$1" <<'PY'
import struct, sys
out = sys.argv[1]
cluster_bits = 16
cluster_size = 1 << cluster_bits  # 65536
virtual_size = 1 << 20            # 1 MiB
# Cluster 0: header (104B)
# Cluster 1: refcount table (entry 0 -> cluster 2)
# Cluster 2: refcount block (clusters 0,1,2,3 marked refcount=1)
# Cluster 3: L1 table (1 entry, 0 = unallocated)
hdr = struct.pack(
    ">4sIIQIIQIIQQIIQQQQII",
    b"QFI\xfb",     # magic
    3,              # version 3
    0,              # backing_file_offset
    0,              # backing_file_size (u32) -> wait, use exact format below
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
) if False else (
    struct.pack(
        ">4sI Q I I Q I I Q Q I Q Q Q I I",
        b"QFI\xfb",         # +0  magic (4)
        3,                  # +4  version (4)
        0,                  # +8  backing_file_offset (8)
        0,                  # +16 backing_file_size (4)
        cluster_bits,       # +20 cluster_bits (4)
        virtual_size,       # +24 size (8)
        0,                  # +32 crypt_method (4)
        1,                  # +36 l1_size (4)
        3 * cluster_size,   # +40 l1_table_offset (8)
        1 * cluster_size,   # +48 refcount_table_offset (8)
        1,                  # +56 refcount_table_clusters (4)
        0,                  # +60 nb_snapshots (4)
        0,                  # +64 snapshots_offset (8)
        0,                  # +72 incompatible_features (8)
        0,                  # +80 compatible_features (8)
        0,                  # +88 autoclear_features (8) -> wait: refcount_order(4) + header_length(4)
    )
)
# Pack exact 104-byte qcow2 v3 header
hdr = struct.pack(
    ">4sIQIIQIIQQIIQQQQII",
    b"QFI\xfb",         # magic (4)
    3,                  # version (4)
    0,                  # backing_file_offset (8)
    0,                  # backing_file_size (4)
    cluster_bits,       # cluster_bits (4)
    virtual_size,       # size (8)
    0,                  # crypt_method (4)
    1,                  # l1_size (4)
    3 * cluster_size,   # l1_table_offset (8)
    1 * cluster_size,   # refcount_table_offset (8)
    1,                  # refcount_table_clusters (4)
    0,                  # nb_snapshots (4)
    0,                  # snapshots_offset (8)
    0,                  # incompatible_features (8)
    0,                  # compatible_features (8)
    0,                  # autoclear_features (8)
    4,                  # refcount_order (4 => 16-bit refcounts)
    104,                # header_length (4)
)
assert len(hdr) == 104
img = bytearray(4 * cluster_size)
img[0:104] = hdr
# Cluster 1: refcount table entry 0 -> cluster 2
struct.pack_into(">Q", img, 1 * cluster_size, 2 * cluster_size)
# Cluster 2: refcount block: mark clusters 0,1,2,3 as refcount=1
for c in range(4):
    struct.pack_into(">H", img, 2 * cluster_size + c * 2, 1)
with open(out, "wb") as f:
    f.write(img)
PY
}

echo "==> 1. Checking Kyogre contracts on unified defogger-rec (0 violations, 0 UNPROVEN)..."
ADV_REC="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --contracts -I "$ROOT" "$ROOT/tools/defogger/replay/rec_driver.asm" 2>&1)"
if echo "$ADV_REC" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]'; then
    echo "$ADV_REC" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]' >&2
    echo "ERROR: contract violation/UNPROVEN in rec_driver.asm" >&2
    exit 1
fi
echo "[PASS] 0 contract violations, 0 UNPROVEN in unified defogger-rec"

echo "==> 2. Building unified defogger-rec and pure-asm QEMU TCG plugin (libkdb_tcg.so)..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/replay/rec_driver.asm" -o "$SCRATCH/defogger-rec_1"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/replay/rec_driver.asm" -o "$SCRATCH/defogger-rec_2"
cmp -s "$SCRATCH/defogger-rec_1" "$SCRATCH/defogger-rec_2"
chmod +x "$SCRATCH/defogger-rec_1"
DEFOGGER_REC="$SCRATCH/defogger-rec_1"

nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --format elf64-obj -I "$ROOT" \
    "$ROOT/tools/defogger/adapters/qemu/plugin.asm" -o "$SCRATCH/libkdb_tcg.o"
ld -shared "$SCRATCH/libkdb_tcg.o" -o "$SCRATCH/libkdb_tcg.so"
TCG_DYNSYMS="$(readelf --dyn-syms -W "$SCRATCH/libkdb_tcg.so")"
kdb_assert_grep "$TCG_DYNSYMS" "OBJECT.*qemu_plugin_version" "libkdb_tcg.so qemu_plugin_version"
kdb_assert_grep "$TCG_DYNSYMS" "FUNC.*qemu_plugin_install" "libkdb_tcg.so qemu_plugin_install"
if ldd "$SCRATCH/libkdb_tcg.so" 2>&1 | grep -qE 'libc\.so|libglib'; then
    echo "ERROR: libkdb_tcg.so linked against libc or glib!" >&2
    exit 1
fi
echo "[PASS] deterministic unified defogger-rec (with qemu-ctl) + zero-libc libkdb_tcg.so"

echo "==> 3. Assembling Tier A record fixtures..."
for name in stores_loop pipe_mmap fault_demo; do
    nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
        --map "$SCRATCH/${name}.map" \
        "$ROOT/tests/defogger/fixtures/record/${name}.asm" -o "$SCRATCH/${name}"
    chmod +x "$SCRATCH/${name}"
done

echo "==> 4. Tier A audit record + forward/backward oracle verify on stores_loop..."
REC_STORES="$(nice -n 10 "$DEFOGGER_REC" record --keyframe 16 -o "$SCRATCH/stores.ktr" -- "$SCRATCH/stores_loop" | grep '^RECORD_OK')"
echo "    $REC_STORES"
kdb_assert_grep "$REC_STORES" "exit=0 fault_sig=0"

TARGET_SLOT="$(sym_addr "$SCRATCH/stores_loop.map" stores_loop.target_slot)"
STORE_TARGET_PC="$(sym_addr "$SCRATCH/stores_loop.map" stores_loop.store_target_pc)"
STORE_FINAL_PC="$(sym_addr "$SCRATCH/stores_loop.map" stores_loop.store_final_pc)"
SIMD_OUT="$(sym_addr "$SCRATCH/stores_loop.map" stores_loop.simd_out)"
STEPS_STORES="$(echo "$REC_STORES" | sed -n 's/.*steps=\([0-9]*\).*/\1/p')"

REP_STORES="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/stores.ktr" \
    -ex "verify" \
    -ex "goto $STEPS_STORES" \
    -ex "when" \
    -ex "mem 0x$TARGET_SLOT 8" \
    -ex "mem 0x$SIMD_OUT 16" \
    -ex "xstate" \
    -ex "last-write 0x$TARGET_SLOT" \
    -ex "watch 0x$TARGET_SLOT 8" \
    -ex "rc" \
    -ex "mem 0x$TARGET_SLOT 8" \
    -ex "rc" \
    -ex "mem 0x$TARGET_SLOT 8" \
    -ex "rsi" \
    -ex "si")"
kdb_assert_grep "$REP_STORES" "^VERIFY_OK checked_steps="
# Final target_slot = 0x11110008 + 0x100 = 0x11110108 (LE: 0801111100000000)
kdb_assert_grep "$REP_STORES" "0801111100000000"
# SIMD result: (0x0000000100000002 + 0x0000001000000020) = 0x0000001100000022
kdb_assert_grep "$REP_STORES" "xmm0_lo=0x1100000022"
kdb_assert_grep "$REP_STORES" "xmm0_hi=0x3300000044"
# last-write via KIDX found final store at STORE_FINAL_PC with val=0x11110108
kdb_assert_grep "$REP_STORES" "^LAST_WRITE .*val=0x11110108"
# rc #1 hit store_final_pc (before store_final, target_slot was 0x11110008 -> 0800111100000000)
kdb_assert_grep "$REP_STORES" "0800111100000000"
# rc #2 hit 8th loop store (before 8th store, target_slot was 0x11110007 -> 0700111100000000)
kdb_assert_grep "$REP_STORES" "0700111100000000"
echo "[PASS] stores_loop: verify 100% bit-exact, SIMD xstate, KIDX last-write, rc watchpoints"

echo "==> 5. Tier A audit record + verify on pipe_mmap (SYS_PIPE, SYS_WRITE, SYS_READ, SYS_MMAP)..."
REC_PIPE="$(nice -n 10 "$DEFOGGER_REC" record --keyframe 8 -o "$SCRATCH/pipe.ktr" -- "$SCRATCH/pipe_mmap" | grep '^RECORD_OK')"
echo "    $REC_PIPE"
kdb_assert_grep "$REC_PIPE" "exit=0 fault_sig=0 unknown_regions=0"
PIPE_BUF="$(sym_addr "$SCRATCH/pipe_mmap.map" pipe_mmap.pipe_buf)"
STEPS_PIPE="$(echo "$REC_PIPE" | sed -n 's/.*steps=\([0-9]*\).*/\1/p')"

REP_PIPE="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/pipe.ktr" \
    -ex "verify" \
    -ex "goto $STEPS_PIPE" \
    -ex "mem 0x$PIPE_BUF 8" \
    -ex "last-write 0x$PIPE_BUF")"
kdb_assert_grep "$REP_PIPE" "^VERIFY_OK checked_steps="
# "KDBREC42" in hex = 4b44425245433432
kdb_assert_grep "$REP_PIPE" "4b44425245433432"
kdb_assert_grep "$REP_PIPE" "^LAST_WRITE .*val=0x323443455242444b"
echo "[PASS] pipe_mmap: verify 100% bit-exact, kernel SYS_READ + SYS_MMAP captured"

echo "==> 6. Tier A audit record + reverse-from-first-fault on fault_demo (attempted != retired)..."
REC_FAULT="$(nice -n 10 "$DEFOGGER_REC" record --keyframe 4 -o "$SCRATCH/fault.ktr" -- "$SCRATCH/fault_demo" | grep '^RECORD_OK')"
echo "    $REC_FAULT"
kdb_assert_grep "$REC_FAULT" "fault_sig=11"
FAULT_SLOT="$(sym_addr "$SCRATCH/fault_demo.map" fault_demo.fault_slot)"
STEPS_FAULT="$(echo "$REC_FAULT" | sed -n 's/.*steps=\([0-9]*\).*/\1/p')"

REP_FAULT="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/fault.ktr" \
    -ex "verify" \
    -ex "goto $STEPS_FAULT" \
    -ex "rc" \
    -ex "mem 0x$FAULT_SLOT 8" \
    -ex "watch 0x$FAULT_SLOT 8" \
    -ex "rc" \
    -ex "mem 0x$FAULT_SLOT 8" \
    -ex "rc" \
    -ex "mem 0x$FAULT_SLOT 8")"
kdb_assert_grep "$REP_FAULT" "^VERIFY_OK checked_steps="
# First rc hits fault (reason=3) where fault_slot == 0xbbbbbbbb22222222 (22222222bbbbbbbb)
kdb_assert_grep "$REP_FAULT" "^RC_OK .*reason=3"
kdb_assert_grep "$REP_FAULT" "22222222bbbbbbbb"
# Second rc hits store2 where fault_slot was 0xaaaaaaaa11111111 (11111111aaaaaaaa)
kdb_assert_grep "$REP_FAULT" "11111111aaaaaaaa"
# Third rc hits store1 where fault_slot was 0 (0000000000000000)
kdb_assert_grep "$REP_FAULT" "0000000000000000"
echo "[PASS] fault_demo: SIGSEGV captured as attempted!=retired, rc back to fault and every store"

echo "==> 7. Exactness refusal: corrupt 1 byte OR drop 1 delta chunk => MUST refuse..."
# 7a. Flip 1 byte in a delta chunk -> CRC mismatch => EXACTNESS_REFUSED
cp "$SCRATCH/stores.ktr" "$SCRATCH/corrupt_byte.ktr"
python3 - "$SCRATCH/corrupt_byte.ktr" <<'PY'
import sys
p = sys.argv[1]
data = bytearray(open(p, "rb").read())
# Flip a byte in the middle of the trace
pos = len(data) // 2
data[pos] ^= 0xFF
open(p, "wb").write(data)
PY
set +e
OUT_CORR="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/corrupt_byte.ktr" -ex "when" 2>&1)"
RC_CORR=$?
set -e
[ "$RC_CORR" -eq 2 ] || { echo "ERROR: expected exit 2 on corrupt byte, got $RC_CORR: $OUT_CORR" >&2; exit 1; }
kdb_assert_grep "$OUT_CORR" "^EXACTNESS_REFUSED"

# 7b. Surgically drop one valid KTR_CHUNK_BLOB (kind=8) while keeping KTR framing intact!
python3 - "$SCRATCH/stores.ktr" "$SCRATCH/dropped_delta.ktr" <<'PY'
import struct, sys
src = open(sys.argv[1], "rb").read()
out = bytearray(src[:128])
off = 128
dropped = False
while off + 96 <= len(src):
    magic, hbytes, kind = struct.unpack_from("<IHH", src, off)
    stored = struct.unpack_from("<Q", src, off + 64)[0]
    aligned = (stored + 7) & ~7
    total = 96 + aligned + 24
    if kind == 8 and not dropped:
        dropped = True
    else:
        out.extend(src[off:off+total])
    off += total
assert dropped, "no KTR_CHUNK_BLOB found to drop"
open(sys.argv[2], "wb").write(out)
PY
set +e
OUT_DROP="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/dropped_delta.ktr" -ex "when" 2>&1)"
RC_DROP=$?
set -e
[ "$RC_DROP" -eq 2 ] || { echo "ERROR: expected exit 2 on dropped delta, got $RC_DROP: $OUT_DROP" >&2; exit 1; }
kdb_assert_grep "$OUT_DROP" "^EXACTNESS_REFUSED"
echo "[PASS] exactness refusal verified on both 1-byte corruption and dropped delta chunk"

echo "==> 8. QEMU TCG plugin (pure Kyogre asm .so) on x86-64 and AArch64 bare-metal fixtures..."
nice -n 10 "$KYOGRE" as --arch x86 --raw --map "$SCRATCH/x86_boot.map" \
    "$ROOT/tests/defogger/fixtures/bare/x86_boot.asm" -o "$SCRATCH/x86_boot.bin"
nice -n 10 "$KYOGRE" as --arch aarch64 --raw --map "$SCRATCH/a64_bare.map" \
    "$ROOT/tests/defogger/fixtures/bare/a64_bare.asm" -o "$SCRATCH/a64_bare.bin"

# 8a. x86-64 bare-metal guest with TCG plugin
nice -n 10 timeout 12 qemu-system-x86_64 \
    -machine pc -accel tcg,thread=single -smp 1 -display none -net none -nodefaults \
    -drive format=raw,file="$SCRATCH/x86_boot.bin",if=ide \
    -plugin "$SCRATCH/libkdb_tcg.so,out=$SCRATCH/x86_tcg.bin,max=512" \
    </dev/null >/dev/null 2>&1 &
QPID=$!
QEMU_PIDS+=("$QPID")
wait_for_file_gt "$SCRATCH/x86_tcg.bin" 128 160 || true
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
QEMU_PIDS=()

ING_X86="$(nice -n 10 "$DEFOGGER_REC" qemu-ingest "$SCRATCH/x86_tcg.bin" "$SCRATCH/x86_tcg.ktr")"
echo "    x86-64 TCG: $ING_X86"
kdb_assert_grep "$ING_X86" "^QEMU_INGEST_OK total="
X86_INSN="$(echo "$ING_X86" | sed -n 's/.*insn=\([0-9]*\).*/\1/p')"
X86_MEM="$(echo "$ING_X86" | sed -n 's/.*mem=\([0-9]*\).*/\1/p')"
[ "$X86_INSN" -gt 0 ] || { echo "ERROR: x86 TCG captured 0 insn events" >&2; exit 1; }
[ "$X86_MEM" -gt 0 ] || { echo "ERROR: x86 TCG captured 0 mem events" >&2; exit 1; }

# 8b. AArch64 bare-metal guest with TCG plugin
nice -n 10 timeout 12 qemu-system-aarch64 \
    -machine virt -cpu cortex-a57 -accel tcg,thread=single -smp 1 \
    -display none -net none -nodefaults \
    -device loader,file="$SCRATCH/a64_bare.bin",addr=0x40200000,cpu-num=0 \
    -plugin "$SCRATCH/libkdb_tcg.so,out=$SCRATCH/a64_tcg.bin,max=512" \
    </dev/null >/dev/null 2>&1 &
QPID=$!
QEMU_PIDS+=("$QPID")
wait_for_file_gt "$SCRATCH/a64_tcg.bin" 128 160 || true
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
QEMU_PIDS=()

ING_A64="$(nice -n 10 "$DEFOGGER_REC" qemu-ingest "$SCRATCH/a64_tcg.bin" "$SCRATCH/a64_tcg.ktr")"
echo "    AArch64 TCG: $ING_A64"
kdb_assert_grep "$ING_A64" "^QEMU_INGEST_OK total="
A64_INSN="$(echo "$ING_A64" | sed -n 's/.*insn=\([0-9]*\).*/\1/p')"
A64_MEM="$(echo "$ING_A64" | sed -n 's/.*mem=\([0-9]*\).*/\1/p')"
[ "$A64_INSN" -gt 0 ] || { echo "ERROR: a64 TCG captured 0 insn events" >&2; exit 1; }
[ "$A64_MEM" -gt 0 ] || { echo "ERROR: a64 TCG captured 0 mem events" >&2; exit 1; }
echo "[PASS] QEMU TCG plugin captured insn + mem events for both x86-64 and AArch64 into KTR"

if [ "${DEFOGGER_SKIP_QEMU_RR:-0}" = "1" ]; then
    echo "[SKIP] 9. QEMU icount rr=record/replay skipped (DEFOGGER_SKIP_QEMU_RR=1; load/QEMU-icount sensitive — run in check-full)"
else
echo "==> 9. QEMU icount rr=record + replay TWICE => identical event hashes + RSP bs/bc reverse..."
make_empty_qcow2 "$SCRATCH/rr_snap.qcow2"
RR_FILE="$SCRATCH/a64_rr.bin"

# 9a. Record deterministic icount execution with rrsnapshot=init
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
[ -s "$RR_FILE" ] || { echo "ERROR: rrfile not created" >&2; exit 1; }

# 9b. Replay #1 with TCG plugin
nice -n 10 timeout 12 qemu-system-aarch64 \
    -machine virt -cpu cortex-a57 -accel tcg,thread=single -smp 1 \
    -display none -net none -nodefaults \
    -icount shift=auto,rr=replay,rrfile="$RR_FILE",rrsnapshot=init \
    -drive file="$SCRATCH/rr_snap.qcow2",if=none,id=rrdisk \
    -device loader,file="$SCRATCH/a64_bare.bin",addr=0x40200000,cpu-num=0 \
    -plugin "$SCRATCH/libkdb_tcg.so,out=$SCRATCH/rep1.bin,max=256" \
    </dev/null >/dev/null 2>&1 &
QPID=$!
QEMU_PIDS+=("$QPID")
wait_for_file_gt "$SCRATCH/rep1.bin" 128 160 || true
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
QEMU_PIDS=()

# 9c. Replay #2 with TCG plugin
nice -n 10 timeout 12 qemu-system-aarch64 \
    -machine virt -cpu cortex-a57 -accel tcg,thread=single -smp 1 \
    -display none -net none -nodefaults \
    -icount shift=auto,rr=replay,rrfile="$RR_FILE",rrsnapshot=init \
    -drive file="$SCRATCH/rr_snap.qcow2",if=none,id=rrdisk \
    -device loader,file="$SCRATCH/a64_bare.bin",addr=0x40200000,cpu-num=0 \
    -plugin "$SCRATCH/libkdb_tcg.so,out=$SCRATCH/rep2.bin,max=256" \
    </dev/null >/dev/null 2>&1 &
QPID=$!
QEMU_PIDS+=("$QPID")
wait_for_file_gt "$SCRATCH/rep2.bin" 128 160 || true
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
QEMU_PIDS=()

ING_R1="$(nice -n 10 "$DEFOGGER_REC" qemu-ingest "$SCRATCH/rep1.bin" "$SCRATCH/rep1.ktr")"
ING_R2="$(nice -n 10 "$DEFOGGER_REC" qemu-ingest "$SCRATCH/rep2.bin" "$SCRATCH/rep2.ktr")"
echo "    Replay 1: $ING_R1"
echo "    Replay 2: $ING_R2"
HASH1="$(echo "$ING_R1" | sed -n 's/.*crc32c=\(0x[0-9a-f]*\).*/\1/p')"
HASH2="$(echo "$ING_R2" | sed -n 's/.*crc32c=\(0x[0-9a-f]*\).*/\1/p')"
[ -n "$HASH1" ] && [ "$HASH1" != "0x0" ] && [ "$HASH1" = "$HASH2" ] || { echo "ERROR: replay hashes invalid or differ: $HASH1 vs $HASH2" >&2; exit 1; }
echo "[PASS] QEMU icount replay twice produced identical event hashes ($HASH1)"

# 9d. QEMU rr=replay + gdbstub reverse debugging (bs / bc) via pure-asm qemu_ctl!
RR_SOCK="$SCRATCH/a64_rr.sock"
A64_BP_HERE="$(sym_addr "$SCRATCH/a64_bare.map" a64_bare.bp_here)"
A64_LOOP="$(sym_addr "$SCRATCH/a64_bare.map" a64_bare.store_loop)"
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

QOUT="$(nice -n 10 timeout 10 "$DEFOGGER_REC" qemu-ctl --unix "$RR_SOCK" \
    -ex "hbp 0x$A64_LOOP" \
    -ex "cont" \
    -ex "reg 0" \
    -ex "rmhbp 0x$A64_LOOP" \
    -ex "si" \
    -ex "si" \
    -ex "si" \
    -ex "reg 0" \
    -ex "bs" \
    -ex "bs" \
    -ex "bs" \
    -ex "reg 0" \
    -ex "hbp 0x$A64_BP_HERE" \
    -ex "bc" \
    -ex "reg 32" || true)"
kill "$QPID" 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
QEMU_PIDS=()
echo "$QOUT" | sed 's/^/    /'

kdb_assert_grep "$QOUT" "^BS_OK "
kdb_assert_grep "$QOUT" "^BC_OK "
# At store_loop: x0 = 0x56781234; after 3 si (str, add, b): x0 = 0x56781235; after 3 bs: x0 = 0x56781234!
REGS_X0=($(echo "$QOUT" | awk '/^REG 0=/ { print $2 }'))
[ "${REGS_X0[0]}" = "0=0x56781234" ] || { echo "ERROR: unexpected initial x0: ${REGS_X0[*]}" >&2; exit 1; }
[ "${REGS_X0[1]}" = "0=0x56781235" ] || { echo "ERROR: unexpected post-si x0: ${REGS_X0[*]}" >&2; exit 1; }
[ "${REGS_X0[2]}" = "0=0x56781234" ] || { echo "ERROR: unexpected post-bs x0: ${REGS_X0[*]}" >&2; exit 1; }
# After bc to bp_here, PC (reg 32) == A64_BP_HERE
kdb_assert_grep "$QOUT" "^REG 32=0x$A64_BP_HERE" "^REG 32=0x$A64_BP_HERE" -i
echo "[PASS] QEMU rr=replay RSP reverse debugging (bs + bc) verified on AArch64"
fi

echo "==> 10. Tier A streaming (>65,536 steps, no 8 MiB/65536 cap) & delta compression (<64 B/insn)..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I . \
    tests/defogger/fixtures/record/stream_loop.asm -o "$SCRATCH/stream_loop"
chmod +x "$SCRATCH/stream_loop"
REC_STRM="$(nice -n 10 "$DEFOGGER_REC" record --keyframe 8192 -o "$SCRATCH/stream.ktr" -- "$SCRATCH/stream_loop" | grep '^RECORD_OK')"
echo "    $REC_STRM"
STEPS_STRM="$(echo "$REC_STRM" | sed -n 's/.*steps=\([0-9]*\).*/\1/p')"
BPI_STRM="$(echo "$REC_STRM" | sed -n 's/.*bytes_per_insn=\([0-9]*\).*/\1/p')"
[ "$STEPS_STRM" -gt 90000 ] || { echo "ERROR: expected >90000 steps (past 65536 cap), got $STEPS_STRM" >&2; exit 1; }
[ "$BPI_STRM" -lt 64 ] || { echo "ERROR: expected <64 B/insn compressed, got $BPI_STRM B/insn" >&2; exit 1; }
REP_STRM="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/stream.ktr" \
    -ex "goto 80000" \
    -ex "regs" \
    -ex "si" \
    -ex "rsi" \
    -ex "regs" \
    -ex "goto $STEPS_STRM" \
    -ex "when")"
kdb_assert_grep "$REP_STRM" "^GOTO_OK step=80000 "
kdb_assert_grep "$REP_STRM" "^SI_OK step=80001 "
kdb_assert_grep "$REP_STRM" "^RSI_OK step=80000 "
kdb_assert_grep "$REP_STRM" "^WHEN step=$STEPS_STRM/$STEPS_STRM .* exact=1"
R1="$(echo "$REP_STRM" | grep '^REGS ' | sed -n '1p')"
R2="$(echo "$REP_STRM" | grep '^REGS ' | sed -n '2p')"
[ "$R1" = "$R2" ] || { echo "ERROR: si+rsi mismatch at step 80000: $R1 vs $R2" >&2; exit 1; }
echo "[PASS] stream_loop: $STEPS_STRM steps (>65536), $BPI_STRM B/insn (<64), exact seek & rsi/si at step 80000"

echo "==> 11. Tier A multi-thread per-thread streams (mt_audit)..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I . \
    tests/defogger/fixtures/record/mt_audit.asm -o "$SCRATCH/mt_audit"
chmod +x "$SCRATCH/mt_audit"
REC_MT="$(nice -n 10 "$DEFOGGER_REC" record --keyframe 64 -o "$SCRATCH/mt_audit.ktr" -- "$SCRATCH/mt_audit" | grep '^RECORD_OK')"
echo "    $REC_MT"
kdb_assert_grep "$REC_MT" "threads=2"
REP_MT="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/mt_audit.ktr" -ex "verify")"
kdb_assert_grep "$REP_MT" "^VERIFY_OK checked_steps="
echo "[PASS] mt_audit: threads=2 recorded into per-thread KTR streams, main stream verified 100% bit-exact"

echo "==> 12. Version-tagged legacy v1 KDRD reader compatibility test..."
python3 - "$SCRATCH/stores.ktr" "$SCRATCH/legacy_v1.ktr" <<'PY'
import struct, sys

def crc32c(data: bytes) -> int:
    c = 0xFFFFFFFF
    for b in data:
        c ^= b
        for _ in range(8):
            c = ((c >> 1) ^ 0x82F63B78) if (c & 1) else (c >> 1)
    return c ^ 0xFFFFFFFF

def make_chunk(kind, src_id, payload, codec=0, item_count=0, chunk_seq=0):
    hdr = bytearray(96)
    pcrc = crc32c(payload)
    # magic(0), header_bytes(4), kind(6), codec(8), flags(10), schema_id(12), source_id(16),
    # clock_id(20), clock_epoch(24), item_count(28), first_seq..tick_max(32..63),
    # stored_bytes(64), raw_bytes(72), payload_crc32c(80), header_crc32c(84), chunk_id(88)
    struct.pack_into("<IHHHHIIIII", hdr, 0, 0x4352544b, 96, kind, codec, 0, 0, src_id, 0, 0, item_count)
    struct.pack_into("<QQQQQQIIQ", hdr, 32, 0, 0, 0, 0, len(payload), len(payload), pcrc, 0, chunk_seq)
    hcrc = crc32c(bytes(hdr))
    struct.pack_into("<I", hdr, 84, hcrc)
    pad_len = (-len(payload)) & 7
    trl = struct.pack("<IIQQ", 0x4552544b, pcrc, chunk_seq, 96 + len(payload) + pad_len + 24)
    return bytes(hdr) + payload + (b"\x00" * pad_len) + trl

# Copy file header + keyframe 0 (REG_IMAGE + PAGE_IMAGEs) from stores.ktr, then append
# a 1-step v1 KDRD blob (version=1, KdbrStepHdrV1 + DELTA_REG_GP) + 1 EVT_CPU_INSN chunk!
src = open(sys.argv[1], "rb").read()
out = bytearray(src[:128])
off = 128
chunk_seq = 0
reg_rip = 0x400080
while off + 96 <= len(src):
    kind = struct.unpack_from("<H", src, off + 6)[0]
    stored = struct.unpack_from("<Q", src, off + 64)[0]
    aligned = (stored + 7) & ~7
    total = 96 + aligned + 24
    if kind == 10:  # KTR_CHUNK_REG_IMAGE (take keyframe 0 only)
        if chunk_seq > 0:
            break
        reg_rip = struct.unpack_from("<Q", src, off + 96 + 56 + 128)[0]
        out.extend(src[off:off + total])
        chunk_seq += 1
    elif kind == 9 and chunk_seq >= 1:  # KTR_CHUNK_PAGE_IMAGE for epoch 0
        ep = struct.unpack_from("<Q", src, off + 96 + 16)[0]
        if ep == 0:
            out.extend(src[off:off + total])
            chunk_seq += 1
        else:
            break
    elif kind == 8:
        break
    off += total

# Build 1-step v1 KDRD blob (KdbrDeltaChunkHdr v1 + KdbrStepHdrV1 + KdbrDeltaHdr + KdbrDeltaRegGp for RIP += 3)
blob = bytearray()
blob.extend(struct.pack("<IHHIIQQ", 0x4452444b, 1, 0, 1, 0, 0, 0))  # version=1!
blob.extend(struct.pack("<QQQIHBB", 0, 0, reg_rip, 1, 1, 3, 0))      # KdbrStepHdrV1 (32B)
blob.extend(struct.pack("<HHI", 1, 0, 24))                            # KdbrDeltaHdr (DELTA_REG_GP=1, 24B)
blob.extend(struct.pack("<IIQQ", 16, 0, reg_rip, reg_rip + 3))        # KdbrDeltaRegGp (reg_idx=16=RIP)
out.extend(make_chunk(8, 1, bytes(blob), codec=0, item_count=0, chunk_seq=chunk_seq))
chunk_seq += 1

# Append 1 raw EVT_CPU_INSN (kind=1, codec=0=KTR_CODEC_RAW, 64B KtrEvent)
ev = bytearray(64)
struct.pack_into("<HHIQQIIQQQQ", ev, 0, 1, 7, 1, 0, 0, 1, 1, reg_rip, 0, 3, 0)
out.extend(make_chunk(7, 1, bytes(ev), codec=0, item_count=1, chunk_seq=chunk_seq))
open(sys.argv[2], "wb").write(out)
PY
REP_V1="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/legacy_v1.ktr" -ex "verify" -ex "goto 1" -ex "regs" -ex "rsi" -ex "regs")"
kdb_assert_grep "$REP_V1" "^VERIFY_OK checked_steps=2"
echo "[PASS] legacy v1 KDRD trace decoded and round-trip verified via shared version-tagged codec"

echo "==> 13. Version-tagged v3 KDRD (A64 FP/SIMD/SVE delta kinds) reader compatibility test..."
python3 - "$SCRATCH/stores.ktr" "$SCRATCH/compat_v3.ktr" <<'PY'
import struct, sys

def crc32c(data: bytes) -> int:
    c = 0xFFFFFFFF
    for b in data:
        c ^= b
        for _ in range(8):
            c = ((c >> 1) ^ 0x82F63B78) if (c & 1) else (c >> 1)
    return c ^ 0xFFFFFFFF

def make_chunk(kind, src_id, payload, codec=0, item_count=0, chunk_seq=0):
    hdr = bytearray(96)
    pcrc = crc32c(payload)
    struct.pack_into("<IHHHHIIIII", hdr, 0, 0x4352544b, 96, kind, codec, 0, 0, src_id, 0, 0, item_count)
    struct.pack_into("<QQQQQQIIQ", hdr, 32, 0, 0, 0, 0, len(payload), len(payload), pcrc, 0, chunk_seq)
    hcrc = crc32c(bytes(hdr))
    struct.pack_into("<I", hdr, 84, hcrc)
    pad_len = (-len(payload)) & 7
    trl = struct.pack("<IIQQ", 0x4552544b, pcrc, chunk_seq, 96 + len(payload) + pad_len + 24)
    return bytes(hdr) + payload + (b"\x00" * pad_len) + trl

def uleb128(v: int) -> bytes:
    out = bytearray()
    while True:
        b = v & 0x7f
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            break
    return bytes(out)

src = open(sys.argv[1], "rb").read()
out = bytearray(src[:128])
off = 128
chunk_seq = 0
reg_rip = 0x400080
while off + 96 <= len(src):
    kind = struct.unpack_from("<H", src, off + 6)[0]
    stored = struct.unpack_from("<Q", src, off + 64)[0]
    aligned = (stored + 7) & ~7
    total = 96 + aligned + 24
    if kind == 10:
        if chunk_seq > 0:
            break
        reg_rip = struct.unpack_from("<Q", src, off + 96 + 56 + 128)[0]
        out.extend(src[off:off + total])
        chunk_seq += 1
    elif kind == 9 and chunk_seq >= 1:
        ep = struct.unpack_from("<Q", src, off + 96 + 16)[0]
        if ep == 0:
            out.extend(src[off:off + total])
            chunk_seq += 1
        else:
            break
    elif kind == 8:
        break
    off += total

# Build 1-step v3 KDRD blob containing GP XOR + all 5 A64 v3 delta kinds (6..10)
step_body = bytearray()
step_body.append(16)                                                   # GP reg 16 (RIP)
step_body.extend(uleb128(reg_rip ^ (reg_rip + 3)))
step_body.extend(struct.pack("<BI", 0x80 | 6, 16) + struct.pack("<IIII", 0, 0, 64, 0xf))            # DELTA_A64_FP_CTRL
step_body.extend(struct.pack("<BI", 0x80 | 7, 24) + struct.pack("<IIQQ", 8, 0, 0x1234, 0x5678))     # DELTA_A64_VREG
step_body.extend(struct.pack("<BI", 0x80 | 8, 16) + struct.pack("<HHHH", 20, 64, 16, 8) + b"\xaa"*8)# DELTA_A64_ZREG
step_body.extend(struct.pack("<BI", 0x80 | 9, 16) + struct.pack("<HHI", 4, 8, 0) + b"\xff"*8)       # DELTA_A64_PREG
step_body.extend(struct.pack("<BI", 0x80 | 10, 16) + struct.pack("<HHI", 8, 0, 0) + b"\x55"*8)      # DELTA_A64_FFR

step_rec = struct.pack("<QHHI", reg_rip, 1, 6, 16 + len(step_body)) + step_body
blob = struct.pack("<IHHIIQQ", 0x4452444b, 3, 0, 1, len(step_rec), 0, 0) + step_rec  # version=3!
out.extend(make_chunk(8, 1, bytes(blob), codec=0, item_count=0, chunk_seq=chunk_seq))
chunk_seq += 1

ev = bytearray(64)
struct.pack_into("<HHIQQIIQQQQ", ev, 0, 1, 7, 1, 0, 0, 1, 1, reg_rip, 0, 3, 0)
out.extend(make_chunk(7, 1, bytes(ev), codec=0, item_count=1, chunk_seq=chunk_seq))
open(sys.argv[2], "wb").write(out)
PY
REP_V3="$(nice -n 10 "$DEFOGGER_REC" replay "$SCRATCH/compat_v3.ktr" -ex "verify" -ex "goto 1" -ex "rsi")"
kdb_assert_grep "$REP_V3" "^VERIFY_OK checked_steps=2"
echo "[PASS] v3 KDRD trace (with A64 FP/V/Z/P/FFR deltas) decoded cleanly via shared version-tagged codec"

echo "=== ALL RECORD/REPLAY TESTS PASSED ==="
