#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"

TMP="$(mktemp -d /tmp/opencode/test_std_ds.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Purity Check ==="
for mod in bytebuf interner spsc seqlock; do
    cat > "$TMP/import_${mod}.asm" <<EOF
import "std/ds/${mod}.asm" as dsmod
EOF
    for target in aapcs64 sysv_x64; do
        "$KY" build --target "$target" "$TMP/import_${mod}.asm" -o "$TMP/imp_${mod}_${target}.bin"
        sz=$(wc -c < "$TMP/imp_${mod}_${target}.bin")
        if [ "$sz" -ne 0 ]; then
            echo "FAIL: import-only std/ds/${mod}.asm emitted $sz bytes on $target (expected 0)"
            exit 1
        fi
    done
done

# Layer 1 freestanding purity check: zero svc/syscall/sys_trap in interner, spsc, seqlock,
# and in bytebuf.asm before `region linux`.
for mod in interner spsc seqlock; do
    if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/ds/${mod}.asm"; then
        echo "FAIL: std/ds/${mod}.asm must have 0 svc/syscall/sys_trap instructions (Layer 1 freestanding)"
        exit 1
    fi
done

BB_BEFORE_LINUX=$(sed '/^region linux/q' "$ROOT/std/ds/bytebuf.asm")
if printf '%s\n' "$BB_BEFORE_LINUX" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
    echo "FAIL: std/ds/bytebuf.asm before region linux must have 0 svc/syscall/sys_trap instructions"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64 for all 4 modules; Layer 1 freestanding purity verified."

echo "=== 2. Multi-Target Contract Check (Core-Only & Full + bb.text_fmt + bb.linux) ==="
cat > "$TMP/check_core.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/ds/bytebuf.asm" as bb
import "std/ds/interner.asm" as strint
import "std/ds/spsc.asm" as spsc
import "std/ds/seqlock.asm" as sl

org 0x400000

emit atom.text
emit bb.text
emit strint.text
emit spsc.text
emit sl.text
EOF

cat > "$TMP/check_full.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/fmt_float.asm" as ff
import "std/ds/bytebuf.asm" as bb
import "std/ds/interner.asm" as strint
import "std/ds/spsc.asm" as spsc
import "std/ds/seqlock.asm" as sl

org 0x400000

emit atom.text
emit ff.text
emit bb.text
emit bb.text_fmt
emit bb.linux
emit strint.text
emit spsc.text
emit sl.text
EOF

# Expected proven counts per target:
#   atom.text (16) + bb.text (20) + strint.text (6) + spsc.text (7) + sl.text (7) = 56 per target -> 112 across 2 targets
#   full adds ff.text (15) + bb.text_fmt (2) + bb.linux (4) -> 77 per target -> 154 across 2 targets
for fixture in core full; do
    set +e
    OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/check_${fixture}.asm" 2>&1)
    RC=$?
    set -e
    if [ "$RC" -ne 0 ]; then
        printf '%s\n' "$OUT"
        echo "FAIL: sapphire check ($fixture) exited with status $RC"
        exit 1
    fi
    if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        printf '%s\n' "$OUT"
        echo "FAIL: sapphire check ($fixture) had VIOLATED or UNPROVEN entries"
        exit 1
    fi
    if [ "$fixture" = "core" ]; then
        PER_TARGET=56
        EXPECTED_PROVEN=112
    else
        PER_TARGET=77
        EXPECTED_PROVEN=154
    fi
    ZERO_CNT=$(printf '%s\n' "$OUT" | grep -c "${PER_TARGET} proven, 0 violated, 0 unproven, 0 findings" || true)
    if [ "$ZERO_CNT" -ne 2 ]; then
        printf '%s\n' "$OUT"
        echo "FAIL: sapphire check ($fixture) did not report '${PER_TARGET} proven, 0 violated, 0 unproven, 0 findings' on both targets (got $ZERO_CNT)"
        exit 1
    fi
    PROVEN_CNT=$(printf '%s\n' "$OUT" | grep -c '^\[PROVEN' || true)
    if [ "$PROVEN_CNT" -ne "$EXPECTED_PROVEN" ]; then
        printf '%s\n' "$OUT"
        echo "FAIL: sapphire check ($fixture) proven count $PROVEN_CNT != expected $EXPECTED_PROVEN"
        exit 1
    fi
    echo "PASS: sapphire check ($fixture, sysv_x64+aapcs64) -> $PROVEN_CNT PROVEN (${PER_TARGET}/target), 0 VIOLATED, 0 UNPROVEN, 0 findings."
done

# Pin-safety check for std/ds/bytebuf.asm under `pin rt @ sysv_x64:r15, aapcs64:x28`
cat > "$TMP/check_bb_pin.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/fmt_float.asm" as ff
import "std/ds/bytebuf.asm" as bb

org 0x400000

emit ff.text
emit bb.text
emit bb.text_fmt
emit bb.linux
EOF
set +e
OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/check_bb_pin.asm" 2>&1)
RC=$?
set -e
if [ "$RC" -ne 0 ] || printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: sapphire check (bytebuf pin rt) failed (rc=$RC)"
    exit 1
fi
PIN_ZERO_CNT=$(printf '%s\n' "$OUT" | grep -c "41 proven, 0 violated, 0 unproven, 0 findings" || true)
if [ "$PIN_ZERO_CNT" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: sapphire check (bytebuf pin rt) expected 41 proven / 0 findings on both targets (got $PIN_ZERO_CNT)"
    exit 1
fi
echo "PASS: sapphire check (bytebuf pin rt @ r15/x28, sysv_x64+aapcs64) -> 82 PROVEN (41/target), 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build & Run Dual-Arch Freestanding W^X ELF64 Test Fixture ==="
cat > "$TMP/test_ds.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/atomic.asm" as atom
import "std/fmt_float.asm" as ff
import "std/ds/bytebuf.asm" as bb
import "std/ds/interner.asm" as strint
import "std/ds/spsc.asm" as spsc
import "std/ds/seqlock.asm" as sl

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit atom.text
emit ff.text
emit bb.text
emit bb.text_fmt
emit bb.linux
emit strint.text
emit spsc.text
emit sl.text

contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract assert_bb_eq
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 1024
    noreturn
end

align 4
sys_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit
    end

// assert_bb_eq(arg0=bb, arg1=expected_ptr, arg2=expected_len, arg3=fail_num)
assert_bb_eq:
    do
        let bb_p @ abi.arg0, exp_p @ abi.arg1, exp_n @ abi.arg2, code @ abi.arg3
        let data_p @ abi.arg4, ch1 @ abi.arg5
        let idx @ abi.t0, ch0 @ abi.t1

        idx = mem64[bb_p + bb.ByteBuf.len]
        if idx ~= exp_n then
            bb_p = code
            tail_invoke fail_code
        end
        data_p = mem64[bb_p + bb.ByteBuf.data]
        idx = 0
        while idx <u exp_n do
            ch0 = mem8[data_p + idx]
            ch1 = mem8[exp_p + idx]
            if ch0 ~= ch1 then
                bb_p = code
                tail_invoke fail_code
            end
            idx += 1
        end
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, res1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4, p5 @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16

            // ================================================================
            // PART A: ByteBuf (`std/ds/bytebuf.asm`)
            // ================================================================

            // A1. init validation
            // NULL bb -> 0
            a0 = 0
            addr.near @a1, rw_bb_buf
            a2 = 64
            invoke bb.init
            if res ~= 0 then
                a0 = 1
                invoke fail_code
            end

            // NULL buf with cap > 0 -> 0
            addr.near @a0, rw_bb
            a1 = 0
            a2 = 16
            invoke bb.init
            if res ~= 0 then
                a0 = 2
                invoke fail_code
            end

            // (NULL, 0) valid -> 1
            addr.near @a0, rw_bb
            a1 = 0
            a2 = 0
            invoke bb.init
            if res ~= 1 then
                a0 = 3
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.capacity
            if res ~= 0 then
                a0 = 4
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.data
            if res ~= 0 then
                a0 = 5
                invoke fail_code
            end

            // Address wrap (buf = -4, cap = 8) -> 0
            addr.near @a0, rw_bb
            movi @a1, 0xFFFFFFFFFFFFFFFC
            a2 = 8
            invoke bb.init
            if res ~= 0 then
                a0 = 6
                invoke fail_code
            end

            // Valid init: cap = 64
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 64
            invoke bb.init
            if res ~= 1 then
                a0 = 7
                invoke fail_code
            end

            // Verify getters on fresh ByteBuf
            addr.near @a0, rw_bb
            invoke bb.len
            if res ~= 0 then
                a0 = 8
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.capacity
            if res ~= 64 then
                a0 = 9
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.data
            addr.near @t0, rw_bb_buf
            if res ~= t0 then
                a0 = 10
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.remaining
            if res ~= 64 then
                a0 = 11
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= 0 then
                a0 = 12
                invoke fail_code
            end

            // A2. Odd-offset unaligned writes: u8, u16_le/be, u32_le/be, u64_le/be
            // [0]: u8 0xA5
            addr.near @a0, rw_bb
            a1 = 0xA5
            invoke bb.push_u8
            if res ~= 1 then
                a0 = 13
                invoke fail_code
            end

            // [1..2]: u16_le 0x1234 -> 34 12
            addr.near @a0, rw_bb
            movi @a1, 0x1234
            invoke bb.push_u16_le
            if res ~= 1 then
                a0 = 14
                invoke fail_code
            end

            // [3..4]: u16_be 0x5678 -> 56 78
            addr.near @a0, rw_bb
            movi @a1, 0x5678
            invoke bb.push_u16_be
            if res ~= 1 then
                a0 = 15
                invoke fail_code
            end

            // [5..8]: u32_le 0x89ABCDEF -> EF CD AB 89
            addr.near @a0, rw_bb
            movi @a1, 0x89ABCDEF
            invoke bb.push_u32_le
            if res ~= 1 then
                a0 = 16
                invoke fail_code
            end

            // [9..12]: u32_be 0x01020304 -> 01 02 03 04
            addr.near @a0, rw_bb
            movi @a1, 0x01020304
            invoke bb.push_u32_be
            if res ~= 1 then
                a0 = 17
                invoke fail_code
            end

            // [13..20]: u64_le 0x1122334455667788 -> 88 77 66 55 44 33 22 11
            addr.near @a0, rw_bb
            movi @a1, 0x1122334455667788
            invoke bb.push_u64_le
            if res ~= 1 then
                a0 = 18
                invoke fail_code
            end

            // [21..28]: u64_be 0x0123456789ABCDEF -> 01 23 45 67 89 AB CD EF
            addr.near @a0, rw_bb
            movi @a1, 0x0123456789ABCDEF
            invoke bb.push_u64_be
            if res ~= 1 then
                a0 = 19
                invoke fail_code
            end

            // Verify len == 29, remaining == 35, and exact 29 emitted bytes
            addr.near @a0, rw_bb
            invoke bb.len
            if res ~= 29 then
                a0 = 20
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.remaining
            if res ~= 35 then
                a0 = 21
                invoke fail_code
            end

            addr.near @p0, rw_bb_buf
            addr.near @p1, ro_bb_expected
            p2 = 0
            while p2 <u 29 do
                t0 = mem8[p0 + p2]
                t1 = mem8[p1 + p2]
                if t0 ~= t1 then
                    a0 = 22
                    invoke fail_code
                end
                p2 += 1
            end

            // A3. push_bytes: n==0 with src==NULL, overlapping self-append, exact-fit + canary, overflow, reserve, truncate, reset
            // n == 0 with src == NULL succeeds
            addr.near @a0, rw_bb
            a1 = 0
            a2 = 0
            invoke bb.push_bytes
            if res ~= 1 then
                a0 = 23
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= 0 then
                a0 = 24
                invoke fail_code
            end

            // Init 32-byte buffer with canary byte 0xCC at rw_bb_buf + 32
            addr.near @p0, rw_bb_buf
            t0 = 0xCC
            mem8[p0 + 32] = t0
            addr.near @a0, rw_bb
            a1 = p0
            a2 = 32
            invoke bb.init
            if res ~= 1 then
                a0 = 25
                invoke fail_code
            end

            // Push 16 bytes "0123456789ABCDEF", truncate to 8, then overlapping self-append from buf+4, len=8
            // dst = buf+8, src = buf+4, dst - src = 4 < 8 -> exercises backward memmove path!
            // Expected buf[8..15] == "456789AB"
            addr.near @a0, rw_bb
            addr.near @a1, ro_hex16
            a2 = 16
            invoke bb.push_bytes
            if res ~= 1 then
                a0 = 26
                invoke fail_code
            end
            addr.near @a0, rw_bb
            a1 = 8
            invoke bb.truncate
            if res ~= 1 then
                a0 = 27
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a1 += 4
            a2 = 8
            invoke bb.push_bytes
            if res ~= 1 then
                a0 = 28
                invoke fail_code
            end
            addr.near @p0, rw_bb_buf
            p0 += 8
            addr.near @p1, ro_hex16
            p1 += 4
            p2 = 0
            while p2 <u 8 do
                t0 = mem8[p0 + p2]
                t1 = mem8[p1 + p2]
                if t0 ~= t1 then
                    a0 = 29
                    invoke fail_code
                end
                p2 += 1
            end

            // Exact-fit remaining 16 bytes -> len == 32, canary intact
            addr.near @a0, rw_bb
            addr.near @a1, ro_hex16
            a2 = 16
            invoke bb.push_bytes
            if res ~= 1 then
                a0 = 30
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.len
            if res ~= 32 then
                a0 = 31
                invoke fail_code
            end
            addr.near @p0, rw_bb_buf
            t0 = mem8[p0 + 32]
            if t0 ~= 0xCC then
                a0 = 32
                invoke fail_code
            end

            // Overflow sets ERR_OVERFLOW without changing len or canary
            addr.near @a0, rw_bb
            addr.near @a1, ro_hex16
            a2 = 1
            invoke bb.push_bytes
            if res ~= 0 then
                a0 = 33
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 34
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.len
            if res ~= 32 then
                a0 = 35
                invoke fail_code
            end
            addr.near @p0, rw_bb_buf
            t0 = mem8[p0 + 32]
            if t0 ~= 0xCC then
                a0 = 36
                invoke fail_code
            end

            // reset clears len and err
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            invoke bb.len
            if res ~= 0 then
                a0 = 37
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= 0 then
                a0 = 38
                invoke fail_code
            end

            // reserve overflow check with UINT64_MAX
            addr.near @a0, rw_bb
            movi @a1, 0xFFFFFFFFFFFFFFFF
            invoke bb.ensure_capacity
            if res ~= 0 then
                a0 = 39
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 40
                invoke fail_code
            end

            // truncate rejects new_len > len
            addr.near @a0, rw_bb
            a1 = 1
            invoke bb.truncate
            if res ~= 0 then
                a0 = 41
                invoke fail_code
            end

            // A4. Non-owned ByteBuf rejected by reserve_mmap (when growth needed) & destroy_mmap
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            a1 = 64
            invoke bb.ensure_capacity_mmap
            if res ~= 0 then
                a0 = 42
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 43
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.destroy_mmap
            if res ~= 0 then
                a0 = 44
                invoke fail_code
            end

            // A5. init_mmap -> push_bytes_mmap forcing multi-page mremap growth -> verify prefix -> destroy_mmap x2
            addr.near @a0, rw_bb
            movi @a1, 4096
            invoke bb.init_mmap
            if res ~= 1 then
                a0 = 45
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.capacity
            movi @t0, 4096
            if res ~= t0 then
                a0 = 46
                invoke fail_code
            end

            // Push 16-byte prefix
            addr.near @a0, rw_bb
            addr.near @a1, ro_hex16
            a2 = 16
            invoke bb.push_bytes_mmap
            if res ~= 1 then
                a0 = 47
                invoke fail_code
            end

            // Fill 9000-byte payload buffer with deterministic pattern (idx ^ 0x5A)
            addr.near @p0, rw_big_src
            p1 = 0
            movi @p2, 9000
            while p1 <u p2 do
                t0 = p1
                t1 = 0x5A
                t0 ~= t1
                mem8[p0 + p1] = t0
                p1 += 1
            end

            // Push 9000 bytes -> forces multi-page mremap growth (> 8192 B)
            addr.near @a0, rw_bb
            addr.near @a1, rw_big_src
            movi @a2, 9000
            invoke bb.push_bytes_mmap
            if res ~= 1 then
                a0 = 48
                invoke fail_code
            end

            // Verify len == 9016 and cap >= 9016
            addr.near @a0, rw_bb
            invoke bb.len
            movi @t0, 9016
            if res ~= t0 then
                a0 = 49
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.capacity
            movi @t0, 9016
            if res <u t0 then
                a0 = 50
                invoke fail_code
            end

            // Verify prefix bytes preserved intact + payload bytes intact
            addr.near @a0, rw_bb
            invoke bb.data
            p0 = res
            addr.near @p1, ro_hex16
            p2 = 0
            while p2 <u 16 do
                t0 = mem8[p0 + p2]
                t1 = mem8[p1 + p2]
                if t0 ~= t1 then
                    a0 = 51
                    invoke fail_code
                end
                p2 += 1
            end
            p0 += 16
            p2 = 0
            movi @p3, 9000
            while p2 <u p3 do
                t0 = mem8[p0 + p2]
                t1 = p2
                p4 = 0x5A
                t1 ~= p4
                t1 &= 0xFF
                if t0 ~= t1 then
                    a0 = 52
                    invoke fail_code
                end
                p2 += 1
            end

            // Destroy mmap -> 1; second destroy -> 0
            addr.near @a0, rw_bb
            invoke bb.destroy_mmap
            if res ~= 1 then
                a0 = 53
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.destroy_mmap
            if res ~= 0 then
                a0 = 54
                invoke fail_code
            end

            // A6. push_cstr: empty, normal, concat, null -> ERR_INVALID + sticky refusal, overflow -> ERR_OVERFLOW + sticky refusal
            a0 = 0
            addr.near @a1, ro_cstr_hello
            invoke bb.push_cstr
            if res ~= 0 then
                a0 = 160
                invoke fail_code
            end

            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 128
            invoke bb.init
            if res ~= 1 then
                a0 = 161
                invoke fail_code
            end

            // Empty string
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_empty
            invoke bb.push_cstr
            if res ~= 1 then
                a0 = 162
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_empty
            a2 = 0
            a3 = 163
            invoke assert_bb_eq

            // Normal string + second string
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_hello
            invoke bb.push_cstr
            if res ~= 1 then
                a0 = 164
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_world
            invoke bb.push_cstr
            if res ~= 1 then
                a0 = 165
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_hw
            a2 = 13
            a3 = 166
            invoke assert_bb_eq

            // Null cstr -> ERR_INVALID, len unchanged
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_cstr
            if res ~= 0 then
                a0 = 167
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_INVALID then
                a0 = 168
                invoke fail_code
            end
            // Sticky refusal even for empty string when err != 0
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_empty
            invoke bb.push_cstr
            if res ~= 0 then
                a0 = 169
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_hw
            a2 = 13
            a3 = 170
            invoke assert_bb_eq

            // Overflow -> ERR_OVERFLOW + sticky refusal
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 4
            invoke bb.init
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_hello
            invoke bb.push_cstr
            if res ~= 0 then
                a0 = 171
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 172
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_cstr_empty
            invoke bb.push_cstr
            if res ~= 0 then
                a0 = 173
                invoke fail_code
            end

            // A7. push_u64_dec: 0, 42, 18446744073709551615, overflow + sticky
            a0 = 0
            a1 = 0
            invoke bb.push_u64_dec
            if res ~= 0 then
                a0 = 174
                invoke fail_code
            end

            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 128
            invoke bb.init

            // 0
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_u64_dec
            if res ~= 1 then
                a0 = 175
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_0
            a2 = 1
            a3 = 176
            invoke assert_bb_eq

            // 42
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            a1 = 42
            invoke bb.push_u64_dec
            if res ~= 1 then
                a0 = 177
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_42
            a2 = 2
            a3 = 178
            invoke assert_bb_eq

            // UINT64_MAX = 18446744073709551615
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0xFFFFFFFFFFFFFFFF
            invoke bb.push_u64_dec
            if res ~= 1 then
                a0 = 179
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_u64max
            a2 = 20
            a3 = 180
            invoke assert_bb_eq

            // Overflow (cap=19 for 20-digit UINT64_MAX) + sticky
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 19
            invoke bb.init
            addr.near @a0, rw_bb
            movi @a1, 0xFFFFFFFFFFFFFFFF
            invoke bb.push_u64_dec
            if res ~= 0 then
                a0 = 181
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 182
                invoke fail_code
            end
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_u64_dec
            if res ~= 0 then
                a0 = 183
                invoke fail_code
            end

            // A8. push_i64_dec: 0, 123456789, -1, INT64_MIN, INT64_MAX, overflow + sticky
            a0 = 0
            a1 = 0
            invoke bb.push_i64_dec
            if res ~= 0 then
                a0 = 184
                invoke fail_code
            end

            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 128
            invoke bb.init

            // 0
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_i64_dec
            if res ~= 1 then
                a0 = 185
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_0
            a2 = 1
            a3 = 186
            invoke assert_bb_eq

            // 123456789
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 123456789
            invoke bb.push_i64_dec
            if res ~= 1 then
                a0 = 187
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_123456789
            a2 = 9
            a3 = 188
            invoke assert_bb_eq

            // -1
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, -1
            invoke bb.push_i64_dec
            if res ~= 1 then
                a0 = 189
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_neg1
            a2 = 2
            a3 = 190
            invoke assert_bb_eq

            // INT64_MIN = -9223372036854775808
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x8000000000000000
            invoke bb.push_i64_dec
            if res ~= 1 then
                a0 = 191
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_i64min
            a2 = 20
            a3 = 192
            invoke assert_bb_eq

            // INT64_MAX = 9223372036854775807
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x7FFFFFFFFFFFFFFF
            invoke bb.push_i64_dec
            if res ~= 1 then
                a0 = 193
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_i64max
            a2 = 19
            a3 = 194
            invoke assert_bb_eq

            // Overflow (cap=19 for 20-char INT64_MIN) -> len stays 0 + ERR_OVERFLOW + sticky
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 19
            invoke bb.init
            addr.near @a0, rw_bb
            movi @a1, 0x8000000000000000
            invoke bb.push_i64_dec
            if res ~= 0 then
                a0 = 195
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 196
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.len
            if res ~= 0 then
                a0 = 197
                invoke fail_code
            end
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_i64_dec
            if res ~= 0 then
                a0 = 198
                invoke fail_code
            end

            // A9. push_f64_short: 0.0, -0.0, 1.5, 3.141592653589793, 1e-100, NaN, +Inf, overflow + sticky
            a0 = 0
            a1 = 0
            invoke bb.push_f64_short
            if res ~= 0 then
                a0 = 199
                invoke fail_code
            end

            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 128
            invoke bb.init

            // 0.0 -> "0"
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 200
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_0
            a2 = 1
            a3 = 201
            invoke assert_bb_eq

            // -0.0 -> "-0"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x8000000000000000
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 202
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_neg0
            a2 = 2
            a3 = 203
            invoke assert_bb_eq

            // 1.5 -> "1.5"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x3FF8000000000000
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 204
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_1p5
            a2 = 3
            a3 = 205
            invoke assert_bb_eq

            // 3.141592653589793 -> "3.141592653589793"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x400921FB54442D18
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 206
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_pi64
            a2 = 17
            a3 = 207
            invoke assert_bb_eq

            // 1e-100 -> "1e-100"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x2B2BFF2EE48E0530
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 208
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_1em100
            a2 = 6
            a3 = 209
            invoke assert_bb_eq

            // NaN -> "nan"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x7FF8000000000000
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 210
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_nan
            a2 = 3
            a3 = 211
            invoke assert_bb_eq

            // +Inf -> "inf"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0x7FF0000000000000
            invoke bb.push_f64_short
            if res ~= 1 then
                a0 = 212
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_inf
            a2 = 3
            a3 = 213
            invoke assert_bb_eq

            // f64 overflow (cap=2 for "1.5") + sticky
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 2
            invoke bb.init
            addr.near @a0, rw_bb
            movi @a1, 0x3FF8000000000000
            invoke bb.push_f64_short
            if res ~= 0 then
                a0 = 214
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 215
                invoke fail_code
            end
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_f64_short
            if res ~= 0 then
                a0 = 216
                invoke fail_code
            end

            // A10. push_f32_short: 0.0f, -2.5f, 3.1415927f (+ upper-32 garbage), overflow + sticky
            a0 = 0
            a1 = 0
            invoke bb.push_f32_short
            if res ~= 0 then
                a0 = 217
                invoke fail_code
            end

            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 128
            invoke bb.init

            // 0.0f -> "0"
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_f32_short
            if res ~= 1 then
                a0 = 218
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_0
            a2 = 1
            a3 = 219
            invoke assert_bb_eq

            // -2.5f -> "-2.5"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0xC0200000
            invoke bb.push_f32_short
            if res ~= 1 then
                a0 = 220
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_neg2p5
            a2 = 4
            a3 = 221
            invoke assert_bb_eq

            // 3.1415927f with garbage in upper 32 bits -> "3.1415927"
            addr.near @a0, rw_bb
            invoke bb.reset
            addr.near @a0, rw_bb
            movi @a1, 0xDEADBEEF40490FDB
            invoke bb.push_f32_short
            if res ~= 1 then
                a0 = 222
                invoke fail_code
            end
            addr.near @a0, rw_bb
            addr.near @a1, ro_str_pi32
            a2 = 9
            a3 = 223
            invoke assert_bb_eq

            // f32 overflow (cap=3 for "-2.5") + sticky
            addr.near @a0, rw_bb
            addr.near @a1, rw_bb_buf
            a2 = 3
            invoke bb.init
            addr.near @a0, rw_bb
            movi @a1, 0xC0200000
            invoke bb.push_f32_short
            if res ~= 0 then
                a0 = 224
                invoke fail_code
            end
            addr.near @a0, rw_bb
            invoke bb.error
            if res ~= bb.ERR_OVERFLOW then
                a0 = 225
                invoke fail_code
            end
            addr.near @a0, rw_bb
            a1 = 0
            invoke bb.push_f32_short
            if res ~= 0 then
                a0 = 226
                invoke fail_code
            end

            // ================================================================
            // PART B: StringInterner (`std/ds/interner.asm`)
            // ================================================================

            // B1. init validation
            // Unaligned scratch (+1) -> 0
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            a1 += 1
            movi @a2, 512
            a3 = 8
            a4 = 4
            invoke strint.init
            if res ~= 0 then
                a0 = 55
                invoke fail_code
            end

            // Non-pow2 buckets (6) -> 0
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            movi @a2, 512
            a3 = 6
            a4 = 2
            invoke strint.init
            if res ~= 0 then
                a0 = 56
                invoke fail_code
            end

            // max_strings == 0 -> 0
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            movi @a2, 512
            a3 = 8
            a4 = 0
            invoke strint.init
            if res ~= 0 then
                a0 = 57
                invoke fail_code
            end

            // max_strings > bucket_cap / 2 (5 > 4) -> 0
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            movi @a2, 512
            a3 = 8
            a4 = 5
            invoke strint.init
            if res ~= 0 then
                a0 = 58
                invoke fail_code
            end

            // Undersized scratch (need 4*8 + 24*4 + 1 = 129, pass 128) -> 0
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            a2 = 128
            a3 = 8
            a4 = 4
            invoke strint.init
            if res ~= 0 then
                a0 = 59
                invoke fail_code
            end

            // Valid init: bucket_cap=8, max_strings=4, scratch_cap=256 (arena_cap=128)
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            movi @a2, 256
            a3 = 8
            a4 = 4
            invoke strint.init
            if res ~= 1 then
                a0 = 60
                invoke fail_code
            end

            // B2. Intern empty string ("", 0) with ptr == NULL
            addr.near @a0, rw_intern
            a1 = 0
            a2 = 0
            invoke strint.lookup
            if res1 ~= 0 then
                a0 = 61
                invoke fail_code
            end

            addr.near @a0, rw_intern
            a1 = 0
            a2 = 0
            invoke strint.put
            if res1 ~= 1 then
                a0 = 62
                invoke fail_code
            end
            p0 = res

            addr.near @a0, rw_intern
            a1 = p0
            invoke strint.get
            if res == 0 then
                a0 = 63
                invoke fail_code
            end
            if res1 ~= 0 then
                a0 = 64
                invoke fail_code
            end
            t0 = mem8[res]
            if t0 ~= 0 then
                a0 = 65
                invoke fail_code
            end

            // B3. Embedded NUL spans: "a\0b", "a\0c", "a" -> distinct IDs & exact lengths
            addr.near @a0, rw_intern
            addr.near @a1, ro_str_a0b
            a2 = 3
            invoke strint.put
            if res1 ~= 1 then
                a0 = 66
                invoke fail_code
            end
            p1 = res

            addr.near @a0, rw_intern
            addr.near @a1, ro_str_a0c
            a2 = 3
            invoke strint.put
            if res1 ~= 1 then
                a0 = 67
                invoke fail_code
            end
            p2 = res

            addr.near @a0, rw_intern
            addr.near @a1, ro_str_a0b
            a2 = 1
            invoke strint.put
            if res1 ~= 1 then
                a0 = 68
                invoke fail_code
            end
            p3 = res

            // Distinct IDs: p0, p1, p2, p3 (0, 1, 2, 3)
            if p0 == p1 then
                a0 = 69
                invoke fail_code
            end
            if p1 == p2 then
                a0 = 70
                invoke fail_code
            end
            if p2 == p3 then
                a0 = 71
                invoke fail_code
            end
            if p1 == p3 then
                a0 = 72
                invoke fail_code
            end

            // Verify get exact lengths & bytes for "a\0b", "a\0c", "a"
            addr.near @a0, rw_intern
            a1 = p1
            invoke strint.get
            if res1 ~= 3 then
                a0 = 73
                invoke fail_code
            end
            t0 = mem8[res + 0]
            if t0 ~= 0x61 then
                a0 = 74
                invoke fail_code
            end
            t0 = mem8[res + 1]
            if t0 ~= 0 then
                a0 = 75
                invoke fail_code
            end
            t0 = mem8[res + 2]
            if t0 ~= 0x62 then
                a0 = 76
                invoke fail_code
            end
            t0 = mem8[res + 3]
            if t0 ~= 0 then
                a0 = 77
                invoke fail_code
            end

            addr.near @a0, rw_intern
            a1 = p2
            invoke strint.get
            if res1 ~= 3 then
                a0 = 78
                invoke fail_code
            end
            t0 = mem8[res + 2]
            if t0 ~= 0x63 then
                a0 = 79
                invoke fail_code
            end

            addr.near @a0, rw_intern
            a1 = p3
            invoke strint.get
            if res1 ~= 1 then
                a0 = 80
                invoke fail_code
            end
            t0 = mem8[res + 0]
            if t0 ~= 0x61 then
                a0 = 81
                invoke fail_code
            end
            t0 = mem8[res + 1]
            if t0 ~= 0 then
                a0 = 82
                invoke fail_code
            end

            // B4. Duplicate inserts & lookup match put
            addr.near @a0, rw_intern
            addr.near @a1, ro_str_a0b
            a2 = 3
            invoke strint.lookup
            if res1 ~= 1 then
                a0 = 83
                invoke fail_code
            end
            if res ~= p1 then
                a0 = 84
                invoke fail_code
            end

            addr.near @a0, rw_intern
            addr.near @a1, ro_str_a0c
            a2 = 3
            invoke strint.put
            if res1 ~= 1 then
                a0 = 85
                invoke fail_code
            end
            if res ~= p2 then
                a0 = 86
                invoke fail_code
            end

            // B5. Exhaustion (count == max_strings == 4):
            // New string fails (0, 0) without corrupting existing entries;
            // already-interned string STILL returns (existing_id, 1)!
            addr.near @a0, rw_intern
            invoke strint.count
            if res ~= 4 then
                a0 = 87
                invoke fail_code
            end

            addr.near @a0, rw_intern
            addr.near @a1, ro_str_new
            a2 = 3
            invoke strint.put
            if res ~= 0 then
                a0 = 88
                invoke fail_code
            end
            if res1 ~= 0 then
                a0 = 89
                invoke fail_code
            end

            addr.near @a0, rw_intern
            addr.near @a1, ro_str_a0b
            a2 = 3
            invoke strint.put
            if res1 ~= 1 then
                a0 = 90
                invoke fail_code
            end
            if res ~= p1 then
                a0 = 91
                invoke fail_code
            end

            // Invalid ID >= count in get -> (0, 0)
            addr.near @a0, rw_intern
            a1 = 4
            invoke strint.get
            if res ~= 0 then
                a0 = 92
                invoke fail_code
            end
            if res1 ~= 0 then
                a0 = 93
                invoke fail_code
            end

            // B6. Arena exhaustion: bucket_cap=8, max_strings=4, scratch_cap=134 -> arena_cap=6 bytes
            addr.near @a0, rw_intern
            addr.near @a1, rw_intern_scratch
            a2 = 134
            a3 = 8
            a4 = 4
            invoke strint.init
            if res ~= 1 then
                a0 = 94
                invoke fail_code
            end

            // Insert "ab" (len 2, needs 3 bytes) -> id 0
            addr.near @a0, rw_intern
            addr.near @a1, ro_str_ab
            a2 = 2
            invoke strint.put
            if res1 ~= 1 then
                a0 = 95
                invoke fail_code
            end
            p0 = res

            // Insert "new" (len 3, needs 4 bytes, only 3 left) -> (0, 0)
            addr.near @a0, rw_intern
            addr.near @a1, ro_str_new
            a2 = 3
            invoke strint.put
            if res ~= 0 then
                a0 = 96
                invoke fail_code
            end
            if res1 ~= 0 then
                a0 = 97
                invoke fail_code
            end

            // Already-interned "ab" STILL returns (p0, 1) when arena cannot fit new strings
            addr.near @a0, rw_intern
            addr.near @a1, ro_str_ab
            a2 = 2
            invoke strint.put
            if res1 ~= 1 then
                a0 = 98
                invoke fail_code
            end
            if res ~= p0 then
                a0 = 99
                invoke fail_code
            end

            addr.near @a0, rw_intern
            invoke strint.bytes_used
            if res ~= 3 then
                a0 = 100
                invoke fail_code
            end

            // ================================================================
            // PART C: SpscRing (`std/ds/spsc.asm`)
            // ================================================================

            // C1. init validation
            // Unaligned (< 64B) header rejected
            addr.near @a0, rw_spsc
            a0 += 8
            addr.near @a1, rw_spsc_buf
            a2 = 4
            a3 = 13
            invoke spsc.init
            if res ~= 0 then
                a0 = 101
                invoke fail_code
            end

            // Non-pow2 cap (6) rejected
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_buf
            a2 = 6
            a3 = 13
            invoke spsc.init
            if res ~= 0 then
                a0 = 102
                invoke fail_code
            end

            // cap == 1 rejected
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_buf
            a2 = 1
            a3 = 13
            invoke spsc.init
            if res ~= 0 then
                a0 = 103
                invoke fail_code
            end

            // elem_size == 0 rejected
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_buf
            a2 = 4
            a3 = 0
            invoke spsc.init
            if res ~= 0 then
                a0 = 104
                invoke fail_code
            end

            // cap * elem_size 64-bit overflow rejected (2^31 * 2^33 = 2^64)
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_buf
            movi @a2, 0x80000000
            movi @a3, 0x200000000
            invoke spsc.init
            if res ~= 0 then
                a0 = 105
                invoke fail_code
            end

            // C2. Odd stride (13 bytes), cap = 4: FIFO, wraparound, full, empty, discard pop (dst == 0)
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_buf
            a2 = 4
            a3 = 13
            invoke spsc.init
            if res ~= 1 then
                a0 = 106
                invoke fail_code
            end

            addr.near @a0, rw_spsc
            invoke spsc.capacity
            if res ~= 4 then
                a0 = 107
                invoke fail_code
            end
            addr.near @a0, rw_spsc
            invoke spsc.len
            if res ~= 0 then
                a0 = 108
                invoke fail_code
            end
            addr.near @a0, rw_spsc
            invoke spsc.is_empty
            if res ~= 1 then
                a0 = 109
                invoke fail_code
            end
            addr.near @a0, rw_spsc
            invoke spsc.is_full
            if res ~= 0 then
                a0 = 110
                invoke fail_code
            end

            // Pop from empty -> 0
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_tmp
            invoke spsc.pop
            if res ~= 0 then
                a0 = 111
                invoke fail_code
            end

            // Push 4 items (id = 1..4), each 13 bytes: byte j = id*16 + j
            p0 = 1
            while p0 <=u 4 do
                addr.near @p1, rw_spsc_tmp
                p2 = 0
                while p2 <u 13 do
                    t0 = p0
                    t0 <<= 4
                    t0 += p2
                    mem8[p1 + p2] = t0
                    p2 += 1
                end
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp
                invoke spsc.push
                if res ~= 1 then
                    a0 = 112
                    invoke fail_code
                end
                p0 += 1
            end

            // Full checks
            addr.near @a0, rw_spsc
            invoke spsc.len
            if res ~= 4 then
                a0 = 113
                invoke fail_code
            end
            addr.near @a0, rw_spsc
            invoke spsc.is_full
            if res ~= 1 then
                a0 = 114
                invoke fail_code
            end
            addr.near @a0, rw_spsc
            invoke spsc.is_empty
            if res ~= 0 then
                a0 = 115
                invoke fail_code
            end

            // Push when full -> 0
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_tmp
            invoke spsc.push
            if res ~= 0 then
                a0 = 116
                invoke fail_code
            end

            // Pop 2 items (id = 1, 2) and verify exact 13 bytes
            p0 = 1
            while p0 <=u 2 do
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp
                invoke spsc.pop
                if res ~= 1 then
                    a0 = 117
                    invoke fail_code
                end
                addr.near @p1, rw_spsc_tmp
                p2 = 0
                while p2 <u 13 do
                    t0 = mem8[p1 + p2]
                    t1 = p0
                    t1 <<= 4
                    t1 += p2
                    t1 &= 0xFF
                    if t0 ~= t1 then
                        a0 = 118
                        invoke fail_code
                    end
                    p2 += 1
                end
                p0 += 1
            end

            // Push 2 more items (id = 5, 6) wrapping around ring
            p0 = 5
            while p0 <=u 6 do
                addr.near @p1, rw_spsc_tmp
                p2 = 0
                while p2 <u 13 do
                    t0 = p0
                    t0 <<= 4
                    t0 += p2
                    mem8[p1 + p2] = t0
                    p2 += 1
                end
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp
                invoke spsc.push
                if res ~= 1 then
                    a0 = 119
                    invoke fail_code
                end
                p0 += 1
            end

            // Discard pop (dst == 0) drops id = 3
            addr.near @a0, rw_spsc
            a1 = 0
            invoke spsc.pop
            if res ~= 1 then
                a0 = 120
                invoke fail_code
            end

            // Remaining 3 pops must be id = 4, 5, 6
            p0 = 4
            while p0 <=u 6 do
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp
                invoke spsc.pop
                if res ~= 1 then
                    a0 = 121
                    invoke fail_code
                end
                addr.near @p1, rw_spsc_tmp
                p2 = 0
                while p2 <u 13 do
                    t0 = mem8[p1 + p2]
                    t1 = p0
                    t1 <<= 4
                    t1 += p2
                    t1 &= 0xFF
                    if t0 ~= t1 then
                        a0 = 122
                        invoke fail_code
                    end
                    p2 += 1
                end
                p0 += 1
            end

            addr.near @a0, rw_spsc
            invoke spsc.is_empty
            if res ~= 1 then
                a0 = 123
                invoke fail_code
            end

            // C3. Struct stride (24 bytes), cap = 4, multi-lap FIFO
            addr.near @a0, rw_spsc
            addr.near @a1, rw_spsc_buf
            a2 = 4
            a3 = 24
            invoke spsc.init
            if res ~= 1 then
                a0 = 124
                invoke fail_code
            end

            p0 = 0
            while p0 <u 10 do
                addr.near @p1, rw_spsc_tmp
                t0 = p0
                t0 += 100
                mem64[p1 + 0] = t0
                t0 += 1000
                mem64[p1 + 8] = t0
                t0 += 1000
                mem64[p1 + 16] = t0
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp
                invoke spsc.push
                if res ~= 1 then
                    a0 = 125
                    invoke fail_code
                end

                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp2
                invoke spsc.pop
                if res ~= 1 then
                    a0 = 126
                    invoke fail_code
                end
                addr.near @p1, rw_spsc_tmp2
                t0 = p0
                t0 += 100
                t1 = mem64[p1 + 0]
                if t1 ~= t0 then
                    a0 = 127
                    invoke fail_code
                end
                t0 += 1000
                t1 = mem64[p1 + 8]
                if t1 ~= t0 then
                    a0 = 128
                    invoke fail_code
                end
                t0 += 1000
                t1 = mem64[p1 + 16]
                if t1 ~= t0 then
                    a0 = 129
                    invoke fail_code
                end
                p0 += 1
            end

            // C4. UINT32_MAX counter wrap test: seed head = 0xFFFFFFFE, tail = 0xFFFFFFFE
            // Push 4 items (crossing 0), pop 4 items, verify exact FIFO order and head == tail == 2!
            addr.near @a0, rw_spsc
            movi @a1, 0xFFFFFFFE
            invoke atom.store_release_u32
            addr.near @a0, rw_spsc
            a0 += spsc.SpscRing.tail
            movi @a1, 0xFFFFFFFE
            invoke atom.store_release_u32

            p0 = 1
            while p0 <=u 4 do
                addr.near @p1, rw_spsc_tmp
                mem64[p1 + 0] = p0
                t0 = p0
                t1 = 17
                t0 *= t1
                mem64[p1 + 8] = t0
                t1 = 3
                t0 *= t1
                mem64[p1 + 16] = t0
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp
                invoke spsc.push
                if res ~= 1 then
                    a0 = 130
                    invoke fail_code
                end
                p0 += 1
            end

            addr.near @a0, rw_spsc
            invoke spsc.len
            if res ~= 4 then
                a0 = 131
                invoke fail_code
            end
            addr.near @a0, rw_spsc
            invoke spsc.is_full
            if res ~= 1 then
                a0 = 132
                invoke fail_code
            end

            p0 = 1
            while p0 <=u 4 do
                addr.near @a0, rw_spsc
                addr.near @a1, rw_spsc_tmp2
                invoke spsc.pop
                if res ~= 1 then
                    a0 = 133
                    invoke fail_code
                end
                addr.near @p1, rw_spsc_tmp2
                t1 = mem64[p1 + 0]
                if t1 ~= p0 then
                    a0 = 134
                    invoke fail_code
                end
                t0 = p0
                t1 = 17
                t0 *= t1
                t1 = mem64[p1 + 8]
                if t1 ~= t0 then
                    a0 = 135
                    invoke fail_code
                end
                t1 = 3
                t0 *= t1
                t1 = mem64[p1 + 16]
                if t1 ~= t0 then
                    a0 = 136
                    invoke fail_code
                end
                p0 += 1
            end

            // Verify head == 2 and tail == 2
            addr.near @p0, rw_spsc
            t0:32 = mem32[p0 + spsc.SpscRing.head]
            if t0:32 ~= 2 then
                a0 = 137
                invoke fail_code
            end
            t0:32 = mem32[p0 + spsc.SpscRing.tail]
            if t0:32 ~= 2 then
                a0 = 138
                invoke fail_code
            end

            // ================================================================
            // PART D: Seqlock (`std/ds/seqlock.asm`)
            // ================================================================

            // D1. init sets seq == 0
            addr.near @p0, rw_seqlock
            movi @t0, 0x1234
            mem64[p0 + sl.Seqlock.seq] = t0
            addr.near @a0, rw_seqlock
            invoke sl.init
            addr.near @p0, rw_seqlock
            t0 = mem64[p0 + sl.Seqlock.seq]
            if t0 ~= 0 then
                a0 = 139
                invoke fail_code
            end

            // D2. write_begin -> seq == 1 (odd), read_copy returns 0 immediately
            addr.near @a0, rw_seqlock
            invoke sl.write_begin
            addr.near @p0, rw_seqlock
            t0 = mem64[p0 + sl.Seqlock.seq]
            if t0 ~= 1 then
                a0 = 140
                invoke fail_code
            end
            addr.near @a0, rw_seqlock
            addr.near @a1, rw_sl_shared
            addr.near @a2, rw_sl_dst
            a3 = 32
            invoke sl.read_copy
            if res ~= 0 then
                a0 = 141
                invoke fail_code
            end

            // D3. write_end -> seq == 2 (even), read_begin -> 2, read_retry(sl, 2) -> 0
            addr.near @a0, rw_seqlock
            invoke sl.write_end
            addr.near @p0, rw_seqlock
            t0 = mem64[p0 + sl.Seqlock.seq]
            if t0 ~= 2 then
                a0 = 142
                invoke fail_code
            end
            addr.near @a0, rw_seqlock
            invoke sl.read_begin
            if res ~= 2 then
                a0 = 143
                invoke fail_code
            end
            addr.near @a0, rw_seqlock
            a1 = 2
            invoke sl.read_retry
            if res ~= 0 then
                a0 = 144
                invoke fail_code
            end

            // D4. Simulated concurrent write between read_begin and read_retry -> read_retry returns 1
            addr.near @a0, rw_seqlock
            invoke sl.read_begin
            p0 = res
            addr.near @a0, rw_seqlock
            invoke sl.write_begin
            addr.near @a0, rw_seqlock
            invoke sl.write_end
            addr.near @a0, rw_seqlock
            a1 = p0
            invoke sl.read_retry
            if res ~= 1 then
                a0 = 145
                invoke fail_code
            end

            // D5. write_copy + read_copy round-trip of 32-byte struct
            addr.near @p0, rw_sl_src
            movi @t0, 0x0102030405060708
            mem64[p0 + 0] = t0
            movi @t0, 0x1112131415161718
            mem64[p0 + 8] = t0
            movi @t0, 0x2122232425262728
            mem64[p0 + 16] = t0
            movi @t0, 0x3132333435363738
            mem64[p0 + 24] = t0

            addr.near @a0, rw_seqlock
            addr.near @a1, rw_sl_shared
            addr.near @a2, rw_sl_src
            a3 = 32
            invoke sl.write_copy

            addr.near @a0, rw_seqlock
            addr.near @a1, rw_sl_shared
            addr.near @a2, rw_sl_dst
            a3 = 32
            invoke sl.read_copy
            if res ~= 1 then
                a0 = 146
                invoke fail_code
            end

            addr.near @p0, rw_sl_src
            addr.near @p1, rw_sl_dst
            p2 = 0
            while p2 <u 32 do
                t0 = mem8[p0 + p2]
                t1 = mem8[p1 + p2]
                if t0 ~= t1 then
                    a0 = 147
                    invoke fail_code
                end
                p2 += 1
            end

            // D6. Rollover test: seed seq = 0xFFFFFFFFFFFFFFFE
            // write_begin -> 0xFFFFFFFFFFFFFFFF, write_end -> 0, read_begin -> 0, read_retry(sl, 0) -> 0
            addr.near @a0, rw_seqlock
            movi @a1, 0xFFFFFFFFFFFFFFFE
            invoke atom.store_release_u64

            addr.near @a0, rw_seqlock
            invoke sl.write_begin
            addr.near @p0, rw_seqlock
            t0 = mem64[p0 + sl.Seqlock.seq]
            movi @t1, 0xFFFFFFFFFFFFFFFF
            if t0 ~= t1 then
                a0 = 148
                invoke fail_code
            end

            addr.near @a0, rw_seqlock
            invoke sl.write_end
            addr.near @p0, rw_seqlock
            t0 = mem64[p0 + sl.Seqlock.seq]
            if t0 ~= 0 then
                a0 = 149
                invoke fail_code
            end

            addr.near @a0, rw_seqlock
            invoke sl.read_begin
            if res ~= 0 then
                a0 = 150
                invoke fail_code
            end

            addr.near @a0, rw_seqlock
            a1 = 0
            invoke sl.read_retry
            if res ~= 0 then
                a0 = 151
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

ro_bb_expected:
    byte 0xA5
    byte 0x34, 0x12
    byte 0x56, 0x78
    byte 0xEF, 0xCD, 0xAB, 0x89
    byte 0x01, 0x02, 0x03, 0x04
    byte 0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11
    byte 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF

ro_hex16:
    byte "0123456789ABCDEF"

ro_cstr_empty:
    byte 0
ro_cstr_hello:
    byte "hello", 0
ro_cstr_world:
    byte ", world!", 0
ro_cstr_hw:
    byte "hello, world!"
ro_str_0:
    byte "0"
ro_str_42:
    byte "42"
ro_str_u64max:
    byte "18446744073709551615"
ro_str_123456789:
    byte "123456789"
ro_str_neg1:
    byte "-1"
ro_str_i64min:
    byte "-9223372036854775808"
ro_str_i64max:
    byte "9223372036854775807"
ro_str_neg0:
    byte "-0"
ro_str_1p5:
    byte "1.5"
ro_str_pi64:
    byte "3.141592653589793"
ro_str_1em100:
    byte "1e-100"
ro_str_nan:
    byte "nan"
ro_str_inf:
    byte "inf"
ro_str_neg2p5:
    byte "-2.5"
ro_str_pi32:
    byte "3.1415927"

ro_str_a0b:
    byte 'a', 0, 'b'
ro_str_a0c:
    byte 'a', 0, 'c'
ro_str_new:
    byte "new"
ro_str_ab:
    byte "ab"

align 0x1000
text_end:
rw_start:
align 8
rw_bb:            fill 32, 0
align 8
rw_bb_buf:        fill 128, 0
align 8
rw_big_src:       fill 9000, 0
align 8
rw_intern:        fill 64, 0
align 8
rw_intern_scratch: fill 512, 0
align 64
rw_spsc:          fill 192, 0
align 8
rw_spsc_buf:      fill 256, 0
align 8
rw_spsc_tmp:      fill 32, 0
align 8
rw_spsc_tmp2:     fill 32, 0
align 64
rw_seqlock:       fill 64, 0
align 8
rw_sl_shared:     fill 32, 0
align 8
rw_sl_src:        fill 32, 0
align 8
rw_sl_dst:        fill 32, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 "$TMP/test_ds.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/test_ds.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

echo "=== 4. Execute Natively (aapcs64) ==="
(ulimit -c 0; "$TMP/test_a64")
echo "PASS: Native aapcs64 execution succeeded (exit 0)."

echo "=== 5. Execute via qemu-x86_64 (sysv_x64) ==="
(ulimit -c 0; cd "$TMP" && run_x64 "$TMP/test_x64")
echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."

echo "=== ALL STD/DS TESTS PASSED ==="
