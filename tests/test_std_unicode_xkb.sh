#!/usr/bin/env bash
# tests/test_std_unicode_xkb.sh — Dual-Arch (aapcs64 + sysv_x64) std/unicode.asm & std/os/xkb.asm Suite
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${KYOGRE:-$ROOT/kyogre}"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_unicode_xkb.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_unicode_xkb.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/unicode.asm" as uni
import "std/os/xkb.asm" as xkb
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

for f in "$ROOT/std/unicode.asm" "$ROOT/std/os/xkb.asm"; do
    stripped="$(sed 's://.*::' "$f")"
    if printf '%s\n' "$stripped" | grep -qE '^\s*(import|include)\b'; then
        echo "FAIL: $f must have 0 import/include directives (Layer 1 freestanding)"
        exit 1
    fi
    if printf '%s\n' "$stripped" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
        echo "FAIL: $f must have 0 svc/syscall/sys_trap instructions"
        exit 1
    fi
    if printf '%s\n' "$stripped" | grep -qE '^\s*region\s+(data|bss)\b'; then
        echo "FAIL: $f must have 0 mutable data/bss regions"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64; both modules are Layer 1 freestanding."

echo "=== 2. Dual-Arch Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/unicode.asm" as uni
import "std/os/xkb.asm" as xkb

if_arch x86
    bits 64
end
org 0x400000

emit uni.rodata
emit xkb.rodata
emit uni.text
emit xkb.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_contracts.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '25 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected '25 proven, 0 violated, 0 unproven, 0 findings' on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 25/25 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build Dual-Arch Freestanding W^X ELF64 Runtime Fixture ==="
cat > "$TMP/test_unicode_xkb.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/unicode.asm" as uni
import "std/os/xkb.asm" as xkb

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit uni.rodata
emit xkb.rodata
emit uni.text
emit xkb.text

contract sys_exit_group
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

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 1024
    noreturn
end

align 16
sys_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit_group
    end

// Helper: check_roundtrip(cp: arg0, expected_len: arg1)
// Encodes cp via utf8_encode, verifies length, feeds bytes through utf8_feed, verifies decoded cp & idle flush.
check_roundtrip:
    do
        let cp_in @ abi.arg0, elen_in @ abi.arg1
        let cp @ abi.s0, elen @ abi.s1, idx @ abi.s2, last @ abi.s3, buf @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            cp = cp_in
            elen = elen_in
            addr.near @buf, rw_enc_buf

            a0 = cp
            a1 = buf
            invoke uni.utf8_encode
            if r0 ~= elen then
                a0 = 10
                invoke fail_code
            end

            addr.near @a0, rw_u8st
            invoke uni.utf8_init

            idx = 0
            last = elen
            last -= 1
            while idx <u last do
                addr.near @a0, rw_u8st
                a1 = mem8[buf + idx]
                invoke uni.utf8_feed
                movi @t0, -1
                if r0 ~= t0 then
                    a0 = 11
                    invoke fail_code
                end
                idx += 1
            end

            addr.near @a0, rw_u8st
            a1 = mem8[buf + last]
            invoke uni.utf8_feed
            if r0 ~= cp then
                a0 = 12
                invoke fail_code
            end

            addr.near @a0, rw_u8st
            invoke uni.utf8_flush
            movi @t0, -1
            if r0 ~= t0 then
                a0 = 13
                invoke fail_code
            end
        end
        ret
    end

// Helper: check_invalid_seq(ptr: arg0, len: arg1)
// Feeds all bytes into a fresh Utf8State; asserts >=1 0xFFFD, 0 valid scalars, and idle state after.
check_invalid_seq:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1
        let ptr @ abi.s0, slen @ abi.s1, idx @ abi.s2, seen_err @ abi.s3
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ptr = ptr_in
            slen = len_in

            addr.near @a0, rw_u8st
            invoke uni.utf8_init

            seen_err = 0
            idx = 0
            while idx <u slen do
                addr.near @a0, rw_u8st
                a1 = mem8[ptr + idx]
                invoke uni.utf8_feed
                movi @t0, 0xFFFD
                if r0 == t0 then
                    seen_err = 1
                else
                    movi @t0, -1
                    if r0 ~= t0 then
                        a0 = 20
                        invoke fail_code
                    end
                end
                idx += 1
            end

            if seen_err == 0 then
                a0 = 21
                invoke fail_code
            end

            addr.near @a0, rw_u8st
            invoke uni.utf8_flush
            movi @t0, -1
            if r0 ~= t0 then
                a0 = 22
                invoke fail_code
            end
        end
        ret
    end

// Helper: check_bounded_reject(cp: arg0, cap: arg1)
// Fills rw_enc_buf with 0xA5 canary, calls utf8_encode_bounded(cp, buf, cap), verifies return 0 & canary untouched.
check_bounded_reject:
    do
        let cp_in @ abi.arg0, cap_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let buf @ abi.s0
        let r0 @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, abi.s0, align 16
            addr.near @buf, rw_enc_buf
            t0 = 0xA5
            mem8[buf] = t0
            mem8[buf + 1] = t0
            mem8[buf + 2] = t0
            mem8[buf + 3] = t0

            a0 = cp_in
            a2 = cap_in
            a1 = buf
            invoke uni.utf8_encode_bounded
            if r0 ~= 0 then
                a0 = 15
                invoke fail_code
            end
            t0 = mem8[buf]
            if t0 ~= 0xA5 then
                a0 = 16
                invoke fail_code
            end
            t0 = mem8[buf + 1]
            if t0 ~= 0xA5 then
                a0 = 16
                invoke fail_code
            end
            t0 = mem8[buf + 2]
            if t0 ~= 0xA5 then
                a0 = 16
                invoke fail_code
            end
            t0 = mem8[buf + 3]
            if t0 ~= 0xA5 then
                a0 = 16
                invoke fail_code
            end
        end
        ret
    end

// Helper: fill_canary(buf: arg0, len: arg1)
fill_canary:
    do
        let buf @ abi.arg0, len @ abi.arg1
        let idx @ abi.t0, val @ abi.t1
        idx = 0
        val = 0xA5
        while idx <u len do
            mem8[buf + idx] = val
            idx += 1
        end
        ret
    end

// Helper: check_canary(buf: arg0, from: arg1, total: arg2, err_code: arg3)
check_canary:
    do
        let buf @ abi.arg0, idx @ abi.arg1, total @ abi.arg2, err @ abi.arg3
        let val @ abi.t0
        while idx <u total do
            val = mem8[buf + idx]
            if val ~= 0xA5 then
                buf = err
                invoke fail_code
            end
            idx += 1
        end
        ret
    end

// Helper: check_bytes_eq(got_ptr: arg0, got_len: arg1, exp_ptr: arg2, exp_len: arg3, err_code: arg4)
check_bytes_eq:
    do
        let gp @ abi.arg0, gl @ abi.arg1, ep @ abi.arg2, el @ abi.arg3, err @ abi.arg4
        let idx @ abi.t0, c1 @ abi.t1, c2 @ abi.arg5
        if gl ~= el then
            gp = err
            invoke fail_code
        end
        idx = 0
        while idx <u el do
            c1 = mem8[gp + idx]
            c2 = mem8[ep + idx]
            if c1 ~= c2 then
                gp = err
                invoke fail_code
            end
            idx += 1
        end
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

        // ====================================================================
        // PART 1: std/unicode.asm
        // ====================================================================

        // 1.1: NULL safety
        a0 = 0
        invoke uni.utf8_init

        a0 = 0
        a1 = 'A'
        invoke uni.utf8_feed
        movi @t0, 0xFFFD
        if r0 ~= t0 then
            a0 = 1
            invoke fail_code
        end

        a0 = 0
        invoke uni.utf8_flush
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 2
            invoke fail_code
        end

        a0 = 'A'
        a1 = 0
        invoke uni.utf8_encode
        if r0 ~= 0 then
            a0 = 3
            invoke fail_code
        end

        // 1.2: Valid 1/2/3/4-byte boundary scalars round-trip (utf8_encode -> utf8_feed)
        addr.near @sv0, tbl_utf8_roundtrip
        movi @sv1, tbl_utf8_roundtrip_end - tbl_utf8_roundtrip
        sv1 >>= 3
        sv2 = 0
        while sv2 <u sv1 do
            t0 = sv2
            t0 <<= 3
            a0:32 = mem32[sv0 + t0]
            t0 += 4
            a1:32 = mem32[sv0 + t0]
            invoke check_roundtrip
            sv2 += 1
        end

        // 1.3: utf8_encode rejects surrogates (0xD800, 0xDFFF) and > 0x10FFFF (0x110000)
        movi @a0, 0xD800
        addr.near @a1, rw_enc_buf
        invoke uni.utf8_encode
        if r0 ~= 0 then
            a0 = 14
            invoke fail_code
        end

        movi @a0, 0xDFFF
        addr.near @a1, rw_enc_buf
        invoke uni.utf8_encode
        if r0 ~= 0 then
            a0 = 14
            invoke fail_code
        end

        movi @a0, 0x110000
        addr.near @a1, rw_enc_buf
        invoke uni.utf8_encode
        if r0 ~= 0 then
            a0 = 14
            invoke fail_code
        end

        // 1.4: utf8_encode_bounded rejects undersized cap leaving canary untouched
        a0 = 'A'
        a1 = 0
        invoke check_bounded_reject

        movi @a0, 0x80
        a1 = 1
        invoke check_bounded_reject

        movi @a0, 0x800
        a1 = 2
        invoke check_bounded_reject

        movi @a0, 0x1F600
        a1 = 3
        invoke check_bounded_reject

        // Exact cap succeeds
        movi @a0, 0x1F600
        addr.near @a1, rw_enc_buf
        a2 = 4
        invoke uni.utf8_encode_bounded
        if r0 ~= 4 then
            a0 = 17
            invoke fail_code
        end

        // 1.5: Overlongs, surrogates, out-of-range, stray continuations
        addr.near @a0, inv_c0_80
        a1 = 2
        invoke check_invalid_seq

        addr.near @a0, inv_c1_bf
        a1 = 2
        invoke check_invalid_seq

        addr.near @a0, inv_e0_80_80
        a1 = 3
        invoke check_invalid_seq

        addr.near @a0, inv_e0_9f_bf
        a1 = 3
        invoke check_invalid_seq

        addr.near @a0, inv_f0_80_80_80
        a1 = 4
        invoke check_invalid_seq

        addr.near @a0, inv_f0_8f_bf_bf
        a1 = 4
        invoke check_invalid_seq

        addr.near @a0, inv_ed_a0_80
        a1 = 3
        invoke check_invalid_seq

        addr.near @a0, inv_ed_bf_bf
        a1 = 3
        invoke check_invalid_seq

        addr.near @a0, inv_f4_90_80_80
        a1 = 4
        invoke check_invalid_seq

        addr.near @a0, inv_f5_80_80_80
        a1 = 4
        invoke check_invalid_seq

        addr.near @a0, inv_fe
        a1 = 1
        invoke check_invalid_seq

        addr.near @a0, inv_ff
        a1 = 1
        invoke check_invalid_seq

        addr.near @a0, inv_80
        a1 = 1
        invoke check_invalid_seq

        addr.near @a0, inv_bf
        a1 = 1
        invoke check_invalid_seq

        // 1.6: utf8_flush on idle (-1) vs truncated E2 82 (0xFFFD + reset)
        addr.near @a0, rw_u8st
        invoke uni.utf8_init

        addr.near @a0, rw_u8st
        invoke uni.utf8_flush
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 23
            invoke fail_code
        end

        addr.near @a0, rw_u8st
        a1 = 0xE2
        invoke uni.utf8_feed
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 24
            invoke fail_code
        end

        addr.near @a0, rw_u8st
        a1 = 0x82
        invoke uni.utf8_feed
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 25
            invoke fail_code
        end

        addr.near @a0, rw_u8st
        invoke uni.utf8_flush
        movi @t0, 0xFFFD
        if r0 ~= t0 then
            a0 = 26
            invoke fail_code
        end

        // Must be reset after flush
        addr.near @a0, rw_u8st
        invoke uni.utf8_flush
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 27
            invoke fail_code
        end

        // 1.7: utf8_feed_resync: 0xC3 then 'A' -> (0xFFFD, 0), re-feed 'A' -> ('A', 1)
        addr.near @a0, rw_u8st
        invoke uni.utf8_init

        addr.near @a0, rw_u8st
        a1 = 0xC3
        invoke uni.utf8_feed_resync
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 28
            invoke fail_code
        end
        if r1 ~= 1 then
            a0 = 29
            invoke fail_code
        end

        addr.near @a0, rw_u8st
        a1 = 'A'
        invoke uni.utf8_feed_resync
        movi @t0, 0xFFFD
        if r0 ~= t0 then
            a0 = 30
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 31
            invoke fail_code
        end

        addr.near @a0, rw_u8st
        a1 = 'A'
        invoke uni.utf8_feed_resync
        if r0 ~= 'A' then
            a0 = 32
            invoke fail_code
        end
        if r1 ~= 1 then
            a0 = 33
            invoke fail_code
        end

        // 1.8: unicode_wcwidth table check (0, 1, and 2 column widths)
        addr.near @sv0, tbl_wcwidth
        movi @sv1, tbl_wcwidth_end - tbl_wcwidth
        sv1 >>= 3
        sv2 = 0
        while sv2 <u sv1 do
            t0 = sv2
            t0 <<= 3
            a0:32 = mem32[sv0 + t0]
            invoke uni.unicode_wcwidth
            t0 = sv2
            t0 <<= 3
            t0 += 4
            t1:32 = mem32[sv0 + t0]
            if r0 ~= t1 then
                a0 = 35
                invoke fail_code
            end
            sv2 += 1
        end

        // 1.9: UTF-16LE / UTF-16BE <-> UTF-8 transcoding tests
        // 1.9.1: Empty / NULL safety for all 3 routines
        addr.near @a0, rw_tx_buf
        a1 = 64
        invoke fill_canary

        a0 = 0
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        if r0 ~= 0 then
            a0 = 120
            invoke fail_code
        end

        addr.near @a0, vec_mix_u16le
        a1 = 0
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        if r0 ~= 0 then
            a0 = 121
            invoke fail_code
        end

        addr.near @a0, vec_mix_u16le
        a1 = 18
        a2 = 0
        a3 = 64
        invoke uni.utf16le_to_utf8
        if r0 ~= 0 then
            a0 = 122
            invoke fail_code
        end

        addr.near @a0, vec_mix_u16le
        a1 = 18
        addr.near @a2, rw_tx_buf
        a3 = 0
        invoke uni.utf16le_to_utf8
        if r0 ~= 0 then
            a0 = 123
            invoke fail_code
        end

        a0 = 0
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        if r0 ~= 0 then
            a0 = 124
            invoke fail_code
        end

        addr.near @a0, vec_mix_u16be
        a1 = 18
        a2 = 0
        a3 = 64
        invoke uni.utf16be_to_utf8
        if r0 ~= 0 then
            a0 = 125
            invoke fail_code
        end

        a0 = 0
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        if r0 ~= 0 then
            a0 = 126
            invoke fail_code
        end

        addr.near @a0, vec_mix_u8
        a1 = 0
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        if r0 ~= 0 then
            a0 = 127
            invoke fail_code
        end

        addr.near @a0, vec_mix_u8
        a1 = 19
        a2 = 0
        a3 = 64
        invoke uni.utf8_to_utf16le
        if r0 ~= 0 then
            a0 = 128
            invoke fail_code
        end

        addr.near @a0, vec_mix_u8
        a1 = 19
        addr.near @a2, rw_tx_buf
        a3 = 0
        invoke uni.utf8_to_utf16le
        if r0 ~= 0 then
            a0 = 129
            invoke fail_code
        end

        addr.near @a0, rw_tx_buf
        a1 = 0
        a2 = 64
        a3 = 130
        invoke check_canary

        // 1.9.2: Full-spectrum ASCII + 2B (é, Ω) + 3B (中, €) + 4B astral (😀, 𝄞)
        // UTF-8 -> UTF-16LE
        addr.near @a0, rw_tx_buf
        a1 = 64
        invoke fill_canary

        addr.near @a0, vec_mix_u8
        movi @a1, vec_mix_u8_end - vec_mix_u8
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        sv0 = r0

        addr.near @a0, rw_tx_buf
        a1 = sv0
        addr.near @a2, vec_mix_u16le
        movi @a3, vec_mix_u16le_end - vec_mix_u16le
        a4 = 131
        invoke check_bytes_eq

        addr.near @a0, rw_tx_buf
        a1 = sv0
        a2 = 64
        a3 = 132
        invoke check_canary

        // Round-trip UTF-16LE -> UTF-8
        addr.near @a0, rw_tx_buf2
        a1 = 64
        invoke fill_canary

        addr.near @a0, rw_tx_buf
        a1 = sv0
        addr.near @a2, rw_tx_buf2
        a3 = 64
        invoke uni.utf16le_to_utf8
        sv1 = r0

        addr.near @a0, rw_tx_buf2
        a1 = sv1
        addr.near @a2, vec_mix_u8
        movi @a3, vec_mix_u8_end - vec_mix_u8
        a4 = 133
        invoke check_bytes_eq

        addr.near @a0, rw_tx_buf2
        a1 = sv1
        a2 = 64
        a3 = 134
        invoke check_canary

        // UTF-16BE -> UTF-8
        addr.near @a0, rw_tx_buf2
        a1 = 64
        invoke fill_canary

        addr.near @a0, vec_mix_u16be
        movi @a1, vec_mix_u16be_end - vec_mix_u16be
        addr.near @a2, rw_tx_buf2
        a3 = 64
        invoke uni.utf16be_to_utf8
        sv1 = r0

        addr.near @a0, rw_tx_buf2
        a1 = sv1
        addr.near @a2, vec_mix_u8
        movi @a3, vec_mix_u8_end - vec_mix_u8
        a4 = 135
        invoke check_bytes_eq

        addr.near @a0, rw_tx_buf2
        a1 = sv1
        a2 = 64
        a3 = 136
        invoke check_canary

        // 1.9.3: BOM handling (leading strip, BOM-only, double BOM, mid-stream U+FEFF, opposite-endian BOM)
        // Leading LE BOM + 'A' -> "A"
        addr.near @a0, vec_bom_le_a
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a
        a3 = 1
        a4 = 140
        invoke check_bytes_eq

        // Leading BE BOM + 'A' -> "A"
        addr.near @a0, vec_bom_be_a
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a
        a3 = 1
        a4 = 141
        invoke check_bytes_eq

        // BOM-only LE -> 0 bytes
        addr.near @a0, vec_bom_le_a
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        if r0 ~= 0 then
            a0 = 142
            invoke fail_code
        end

        // BOM-only BE -> 0 bytes
        addr.near @a0, vec_bom_be_a
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        if r0 ~= 0 then
            a0 = 143
            invoke fail_code
        end

        // Double leading LE BOM -> strips only first, encodes second as EF BB BF
        addr.near @a0, vec_bom_le_double
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_bom_u8
        a3 = 3
        a4 = 144
        invoke check_bytes_eq

        // Mid-stream U+FEFF preserved (LE & BE)
        addr.near @a0, vec_mid_bom_le
        a1 = 6
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_mid_bom_u8
        a3 = 5
        a4 = 145
        invoke check_bytes_eq

        addr.near @a0, vec_mid_bom_be
        a1 = 6
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_mid_bom_u8
        a3 = 5
        a4 = 146
        invoke check_bytes_eq

        // Opposite-endian BOM NOT stripped (encoded as U+FFFE -> EF BF BE)
        addr.near @a0, vec_bom_be_in_le
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffe_a_u8
        a3 = 4
        a4 = 147
        invoke check_bytes_eq

        addr.near @a0, vec_bom_le_in_be
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffe_a_u8
        a3 = 4
        a4 = 148
        invoke check_bytes_eq

        // 1.9.4: Surrogate & trailing odd byte edge cases
        // Isolated high surrogate at EOF (LE & BE)
        addr.near @a0, vec_hi_eof_le
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_u8
        a3 = 3
        a4 = 150
        invoke check_bytes_eq

        addr.near @a0, vec_hi_eof_be
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_u8
        a3 = 3
        a4 = 151
        invoke check_bytes_eq

        // Isolated high surrogate followed by 'A' -> U+FFFD + 'A' (LE & BE)
        addr.near @a0, vec_hi_a_le
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_a_u8
        a3 = 4
        a4 = 152
        invoke check_bytes_eq

        addr.near @a0, vec_hi_a_be
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_a_u8
        a3 = 4
        a4 = 153
        invoke check_bytes_eq

        // Isolated high surrogate followed by valid surrogate pair 😀 -> U+FFFD + 😀 (LE & BE)
        addr.near @a0, vec_hi_pair_le
        a1 = 6
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_emoji_u8
        a3 = 7
        a4 = 154
        invoke check_bytes_eq

        addr.near @a0, vec_hi_pair_be
        a1 = 6
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_emoji_u8
        a3 = 7
        a4 = 155
        invoke check_bytes_eq

        // Isolated low surrogate followed by 'A' -> U+FFFD + 'A' (LE & BE)
        addr.near @a0, vec_lo_a_le
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_a_u8
        a3 = 4
        a4 = 156
        invoke check_bytes_eq

        addr.near @a0, vec_lo_a_be
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_a_u8
        a3 = 4
        a4 = 157
        invoke check_bytes_eq

        // Trailing odd byte (1 byte alone, and 'A' + odd byte, and high-surrogate + odd byte)
        addr.near @a0, vec_odd1
        a1 = 1
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_u8
        a3 = 3
        a4 = 158
        invoke check_bytes_eq

        addr.near @a0, vec_odd1
        a1 = 1
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_u8
        a3 = 3
        a4 = 159
        invoke check_bytes_eq

        addr.near @a0, vec_a_odd_le
        a1 = 3
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a_fffd_u8
        a3 = 4
        a4 = 160
        invoke check_bytes_eq

        addr.near @a0, vec_hi_odd_le
        a1 = 3
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd2_u8
        a3 = 6
        a4 = 161
        invoke check_bytes_eq

        // 1.9.5: Truncation / small dst_cap (no partial UTF-8 and no lone high surrogate!)
        // 'A' + 😀 in UTF-16LE -> UTF-8 with dst_cap = 4: only 'A' (1 byte) written, canary untouched
        addr.near @a0, rw_tx_buf
        a1 = 16
        invoke fill_canary

        addr.near @a0, vec_a_emoji_u16le
        a1 = 6
        addr.near @a2, rw_tx_buf
        a3 = 4
        invoke uni.utf16le_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a
        a3 = 1
        a4 = 165
        invoke check_bytes_eq

        addr.near @a0, rw_tx_buf
        a1 = 1
        a2 = 16
        a3 = 166
        invoke check_canary

        // 😀 + 'A' in UTF-16LE -> UTF-8 with dst_cap = 3: stops immediately (0 bytes), does NOT write 'A'
        addr.near @a0, rw_tx_buf
        a1 = 16
        invoke fill_canary

        addr.near @a0, vec_emoji_a_u16le
        a1 = 6
        addr.near @a2, rw_tx_buf
        a3 = 3
        invoke uni.utf16le_to_utf8
        if r0 ~= 0 then
            a0 = 167
            invoke fail_code
        end

        addr.near @a0, rw_tx_buf
        a1 = 0
        a2 = 16
        a3 = 168
        invoke check_canary

        // 'A' + '€' in UTF-16BE -> UTF-8 with dst_cap = 3: only 'A' (1 byte) written, canary untouched
        addr.near @a0, rw_tx_buf
        a1 = 16
        invoke fill_canary

        addr.near @a0, vec_a_euro_u16be
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 3
        invoke uni.utf16be_to_utf8
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a
        a3 = 1
        a4 = 180
        invoke check_bytes_eq

        addr.near @a0, rw_tx_buf
        a1 = 1
        a2 = 16
        a3 = 181
        invoke check_canary

        // 'A' + 😀 in UTF-8 -> UTF-16LE with dst_cap = 5: only 'A' (2 bytes) written, NO lone high surrogate!
        addr.near @a0, rw_tx_buf
        a1 = 16
        invoke fill_canary

        addr.near @a0, vec_a_emoji_u8
        a1 = 5
        addr.near @a2, rw_tx_buf
        a3 = 5
        invoke uni.utf8_to_utf16le
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a_u16le
        a3 = 2
        a4 = 169
        invoke check_bytes_eq

        addr.near @a0, rw_tx_buf
        a1 = 2
        a2 = 16
        a3 = 170
        invoke check_canary

        // 'A' in UTF-8 -> UTF-16LE with dst_cap = 1: 0 bytes written, canary untouched
        addr.near @a0, rw_tx_buf
        a1 = 16
        invoke fill_canary

        addr.near @a0, exp_a
        a1 = 1
        addr.near @a2, rw_tx_buf
        a3 = 1
        invoke uni.utf8_to_utf16le
        if r0 ~= 0 then
            a0 = 171
            invoke fail_code
        end

        addr.near @a0, rw_tx_buf
        a1 = 0
        a2 = 16
        a3 = 172
        invoke check_canary

        // Truncated UTF-8 E2 82 -> UTF-16LE with dst_cap = 1: flush must not write partial byte
        addr.near @a0, rw_tx_buf
        a1 = 16
        invoke fill_canary

        addr.near @a0, vec_u8_trunc_eof
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 1
        invoke uni.utf8_to_utf16le
        if r0 ~= 0 then
            a0 = 173
            invoke fail_code
        end

        addr.near @a0, rw_tx_buf
        a1 = 0
        a2 = 16
        a3 = 174
        invoke check_canary

        // 1.9.6: Invalid UTF-8 input to utf8_to_utf16le (overlong, surrogate, truncated, bad continuation resync)
        // Overlong C0 80 -> FD FF FD FF
        addr.near @a0, inv_c0_80
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd2_u16le
        a3 = 4
        a4 = 175
        invoke check_bytes_eq

        // Surrogate ED A0 80 -> 3x U+FFFD (WHATWG resync)
        addr.near @a0, inv_ed_a0_80
        a1 = 3
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd3_u16le
        a3 = 6
        a4 = 176
        invoke check_bytes_eq

        // Truncated 'A' + E2 82 at EOF -> 'A' + U+FFFD
        addr.near @a0, vec_u8_a_trunc
        a1 = 3
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_a_fffd_u16le
        a3 = 4
        a4 = 177
        invoke check_bytes_eq

        // Bad continuation C3 'A' -> U+FFFD + 'A' (resync preserves 'A')
        addr.near @a0, vec_u8_bad_cont
        a1 = 2
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd_a_u16le
        a3 = 4
        a4 = 178
        invoke check_bytes_eq

        // Out-of-range F4 90 80 80 -> 4x U+FFFD
        addr.near @a0, inv_f4_90_80_80
        a1 = 4
        addr.near @a2, rw_tx_buf
        a3 = 64
        invoke uni.utf8_to_utf16le
        a1 = r0
        addr.near @a0, rw_tx_buf
        addr.near @a2, exp_fffd4_u16le
        a3 = 8
        a4 = 179
        invoke check_bytes_eq

        // ====================================================================
        // PART 2: std/os/xkb.asm
        // ====================================================================

        // 2.1: Error paths (NULL/empty keymap, invalid km, evdev >= 256)
        a0 = 0
        addr.near @a1, km_us_txt
        movi @a2, km_us_txt_end - km_us_txt
        invoke xkb.xkb_compile
        if r0 ~= 0 then
            a0 = 40
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 0
        a2 = 16
        invoke xkb.xkb_compile
        if r0 ~= 0 then
            a0 = 41
            invoke fail_code
        end

        addr.near @a0, rw_km
        addr.near @a1, km_us_txt
        a2 = 0
        invoke xkb.xkb_compile
        if r0 ~= 0 then
            a0 = 42
            invoke fail_code
        end

        a0 = 0
        a1 = 30
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0 then
            a0 = 43
            invoke fail_code
        end

        // Uncompiled (valid == 0) keymap -> 0
        addr.near @a0, rw_km
        a1 = 30
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0 then
            a0 = 44
            invoke fail_code
        end

        // 2.2: US QWERTY + aliases + preserve + comments + modifier_map
        addr.near @a0, rw_km
        addr.near @a1, km_us_txt
        movi @a2, km_us_txt_end - km_us_txt
        invoke xkb.xkb_compile
        if r0 ~= 1 then
            a0 = 50
            invoke fail_code
        end

        // evdev >= 256 -> 0
        addr.near @a0, rw_km
        a1 = 256
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0 then
            a0 = 51
            invoke fail_code
        end

        // 'a' (evdev 30): none -> 'a', Shift -> 'A', Lock -> 'A', Shift+Lock -> 'a'
        addr.near @a0, rw_km
        a1 = 30
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'a' then
            a0 = 52
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = xkb.XKB_MOD_SHIFT
        invoke xkb.xkb_lookup
        if r0 ~= 'A' then
            a0 = 53
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = xkb.XKB_MOD_LOCK
        invoke xkb.xkb_lookup
        if r0 ~= 'A' then
            a0 = 54
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = xkb.XKB_MOD_SHIFT + xkb.XKB_MOD_LOCK
        invoke xkb.xkb_lookup
        if r0 ~= 'a' then
            a0 = 55
            invoke fail_code
        end

        // '1' (evdev 2, TWO_LEVEL): none -> '1', Shift -> '!', Lock -> '1', Shift+Lock -> '!'
        addr.near @a0, rw_km
        a1 = 2
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= '1' then
            a0 = 56
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 2
        a2 = xkb.XKB_MOD_SHIFT
        invoke xkb.xkb_lookup
        if r0 ~= '!' then
            a0 = 57
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 2
        a2 = xkb.XKB_MOD_LOCK
        invoke xkb.xkb_lookup
        if r0 ~= '1' then
            a0 = 58
            invoke fail_code
        end

        // Ctrl+C (evdev 46, ALPHABETIC): Control masked out -> 'c'
        addr.near @a0, rw_km
        a1 = 46
        a2 = xkb.XKB_MOD_CTRL
        invoke xkb.xkb_lookup
        if r0 ~= 'c' then
            a0 = 59
            invoke fail_code
        end

        // NumLock (Mod2) on KP7 (evdev 71, KEYPAD): none -> KP_Home (0xFF95), Mod2 -> KP_7 (0xFFB7), Mod2+Shift -> KP_Home
        addr.near @a0, rw_km
        a1 = 71
        a2 = 0
        invoke xkb.xkb_lookup
        movi @t0, 0xFF95
        if r0 ~= t0 then
            a0 = 60
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 71
        a2 = xkb.XKB_MOD_MOD2
        invoke xkb.xkb_lookup
        movi @t0, 0xFFB7
        if r0 ~= t0 then
            a0 = 61
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 71
        a2 = xkb.XKB_MOD_MOD2 + xkb.XKB_MOD_SHIFT
        invoke xkb.xkb_lookup
        movi @t0, 0xFF95
        if r0 ~= t0 then
            a0 = 62
            invoke fail_code
        end

        // Alias resolution: `alias <BKSL> = <AC12>;` -> evdev 43 produces '\' and '|'
        addr.near @a0, rw_km
        a1 = 43
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0x5C then
            a0 = 63
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 43
        a2 = xkb.XKB_MOD_SHIFT
        invoke xkb.xkb_lookup
        if r0 ~= '|' then
            a0 = 64
            invoke fail_code
        end

        // modifier_map check: <LFSH> (evdev 42) -> Shift, <LCTL> (evdev 29) -> Control
        addr.near @sv0, rw_km
        t0 = mem8[sv0 + xkb.XkbKeymap.mod_map + 42]
        if t0 ~= xkb.XKB_MOD_SHIFT then
            a0 = 65
            invoke fail_code
        end
        t0 = mem8[sv0 + xkb.XkbKeymap.mod_map + 29]
        if t0 ~= xkb.XKB_MOD_CTRL then
            a0 = 66
            invoke fail_code
        end

        // 2.3: German QWERTZ (FOUR_LEVEL + AltGr/Mod5)
        addr.near @a0, rw_km
        addr.near @a1, km_de_txt
        movi @a2, km_de_txt_end - km_de_txt
        invoke xkb.xkb_compile
        if r0 ~= 1 then
            a0 = 70
            invoke fail_code
        end

        // Z/Y swap: evdev 21 -> 'z', evdev 44 -> 'y'
        addr.near @a0, rw_km
        a1 = 21
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'z' then
            a0 = 71
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 44
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'y' then
            a0 = 72
            invoke fail_code
        end

        // AltGr+Q (evdev 16, Mod5) -> '@'
        addr.near @a0, rw_km
        a1 = 16
        a2 = xkb.XKB_MOD_MOD5
        invoke xkb.xkb_lookup
        if r0 ~= '@' then
            a0 = 73
            invoke fail_code
        end

        // AltGr+E (evdev 18, Mod5) -> 0x20AC (EuroSign)
        addr.near @a0, rw_km
        a1 = 18
        a2 = xkb.XKB_MOD_MOD5
        invoke xkb.xkb_lookup
        movi @t0, 0x20AC
        if r0 ~= t0 then
            a0 = 74
            invoke fail_code
        end

        // odiaeresis (evdev 39 -> 0x00F6) & ssharp (evdev 12 -> 0x00DF)
        addr.near @a0, rw_km
        a1 = 39
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0x00F6 then
            a0 = 75
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 12
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0x00DF then
            a0 = 76
            invoke fail_code
        end

        // 2.4: French AZERTY
        addr.near @a0, rw_km
        addr.near @a1, km_fr_txt
        movi @a2, km_fr_txt_end - km_fr_txt
        invoke xkb.xkb_compile
        if r0 ~= 1 then
            a0 = 80
            invoke fail_code
        end

        // A/Q swap: evdev 16 -> 'a', evdev 30 -> 'q'
        addr.near @a0, rw_km
        a1 = 16
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'a' then
            a0 = 81
            invoke fail_code
        end
        addr.near @a0, rw_km
        a1 = 30
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'q' then
            a0 = 82
            invoke fail_code
        end

        // Z/W swap: evdev 17 -> 'z', evdev 44 -> 'w'
        addr.near @a0, rw_km
        a1 = 17
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'z' then
            a0 = 83
            invoke fail_code
        end
        addr.near @a0, rw_km
        a1 = 44
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'w' then
            a0 = 84
            invoke fail_code
        end

        // <AE02> (evdev 3): eacute (0x00E9), Shift -> '2', AltGr -> '~'
        addr.near @a0, rw_km
        a1 = 3
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 0x00E9 then
            a0 = 85
            invoke fail_code
        end
        addr.near @a0, rw_km
        a1 = 3
        a2 = xkb.XKB_MOD_SHIFT
        invoke xkb.xkb_lookup
        if r0 ~= '2' then
            a0 = 86
            invoke fail_code
        end
        addr.near @a0, rw_km
        a1 = 3
        a2 = xkb.XKB_MOD_MOD5
        invoke xkb.xkb_lookup
        if r0 ~= '~' then
            a0 = 87
            invoke fail_code
        end

        // 2.5: Dvorak physical I (evdev 23) -> 'c' -> xkb_sym_to_canon_evdev('c') == 46
        addr.near @a0, rw_km
        addr.near @a1, km_dv_txt
        movi @a2, km_dv_txt_end - km_dv_txt
        invoke xkb.xkb_compile
        if r0 ~= 1 then
            a0 = 90
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 23
        a2 = 0
        invoke xkb.xkb_lookup
        if r0 ~= 'c' then
            a0 = 91
            invoke fail_code
        end

        a0 = r0
        invoke xkb.xkb_sym_to_canon_evdev
        if r0 ~= 46 then
            a0 = 92
            invoke fail_code
        end

        // 2.6: Multi-group (xkb_lookup_group: Group 0 vs Group 1)
        addr.near @a0, rw_km
        addr.near @a1, km_mg_txt
        movi @a2, km_mg_txt_end - km_mg_txt
        invoke xkb.xkb_compile
        if r0 ~= 1 then
            a0 = 95
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = 0
        a3 = 0
        invoke xkb.xkb_lookup_group
        if r0 ~= 'a' then
            a0 = 96
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = xkb.XKB_MOD_SHIFT
        a3 = 0
        invoke xkb.xkb_lookup_group
        if r0 ~= 'A' then
            a0 = 97
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = 0
        a3 = 1
        invoke xkb.xkb_lookup_group
        if r0 ~= 'q' then
            a0 = 98
            invoke fail_code
        end

        addr.near @a0, rw_km
        a1 = 30
        a2 = xkb.XKB_MOD_SHIFT
        a3 = 1
        invoke xkb.xkb_lookup_group
        if r0 ~= 'Q' then
            a0 = 99
            invoke fail_code
        end

        // 2.7: Hex & Uxxxx keysym parsing
        addr.near @a0, ks_0xff0d
        a1 = 6
        invoke xkb.xkb_parse_keysym
        movi @t0, 0xFF0D
        if r0 ~= t0 then
            a0 = 100
            invoke fail_code
        end

        addr.near @a0, ks_0x20ac
        a1 = 6
        invoke xkb.xkb_parse_keysym
        movi @t0, 0x20AC
        if r0 ~= t0 then
            a0 = 101
            invoke fail_code
        end

        addr.near @a0, ks_u00e9
        a1 = 5
        invoke xkb.xkb_parse_keysym
        if r0 ~= 0x00E9 then
            a0 = 102
            invoke fail_code
        end

        addr.near @a0, ks_u1f600
        a1 = 6
        invoke xkb.xkb_parse_keysym
        movi @t0, 0x0101F600
        if r0 ~= t0 then
            a0 = 103
            invoke fail_code
        end

        addr.near @a0, ks_bad_hex
        a1 = 6
        invoke xkb.xkb_parse_keysym
        if r0 ~= 0 then
            a0 = 104
            invoke fail_code
        end

        addr.near @a0, ks_bad_hi
        a1 = 7
        invoke xkb.xkb_parse_keysym
        if r0 ~= 0 then
            a0 = 105
            invoke fail_code
        end

        addr.near @a0, ks_bad_sur
        a1 = 5
        invoke xkb.xkb_parse_keysym
        if r0 ~= 0 then
            a0 = 106
            invoke fail_code
        end

        // 2.8: xkb_keysym_to_unicode table check
        addr.near @sv0, tbl_ks_to_uni
        movi @sv1, tbl_ks_to_uni_end - tbl_ks_to_uni
        sv1 >>= 3
        sv2 = 0
        while sv2 <u sv1 do
            t0 = sv2
            t0 <<= 3
            a0:32 = mem32[sv0 + t0]
            invoke xkb.xkb_keysym_to_unicode
            t0 = sv2
            t0 <<= 3
            t0 += 4
            t1:32 = mem32[sv0 + t0]
            if r0 ~= t1 then
                a0 = 110
                invoke fail_code
            end
            sv2 += 1
        end

        // 2.9: xkb_sym_to_canon_evdev table check
        addr.near @sv0, tbl_sym_to_evdev
        movi @sv1, tbl_sym_to_evdev_end - tbl_sym_to_evdev
        sv1 >>= 3
        sv2 = 0
        while sv2 <u sv1 do
            t0 = sv2
            t0 <<= 3
            a0:32 = mem32[sv0 + t0]
            invoke xkb.xkb_sym_to_canon_evdev
            t0 = sv2
            t0 <<= 3
            t0 += 4
            t1:32 = mem32[sv0 + t0]
            if r0 ~= t1 then
                a0 = 115
                invoke fail_code
            end
            sv2 += 1
        end

        // All tests passed!
        a0 = 0
        invoke sys_exit_group
    end

// ============================================================================
// Read-Only Test Vectors
// ============================================================================

align 4
tbl_utf8_roundtrip:
    dword 0x000000, 1
    dword 0x00007F, 1
    dword 0x000080, 2
    dword 0x0007FF, 2
    dword 0x000800, 3
    dword 0x00D7FF, 3
    dword 0x00E000, 3
    dword 0x00FFFF, 3
    dword 0x010000, 4
    dword 0x01F600, 4
    dword 0x10FFFF, 4
tbl_utf8_roundtrip_end:

inv_c0_80:       byte 0xC0, 0x80
inv_c1_bf:       byte 0xC1, 0xBF
inv_e0_80_80:    byte 0xE0, 0x80, 0x80
inv_e0_9f_bf:    byte 0xE0, 0x9F, 0xBF
inv_f0_80_80_80: byte 0xF0, 0x80, 0x80, 0x80
inv_f0_8f_bf_bf: byte 0xF0, 0x8F, 0xBF, 0xBF
inv_ed_a0_80:    byte 0xED, 0xA0, 0x80
inv_ed_bf_bf:    byte 0xED, 0xBF, 0xBF
inv_f4_90_80_80: byte 0xF4, 0x90, 0x80, 0x80
inv_f5_80_80_80: byte 0xF5, 0x80, 0x80, 0x80
inv_fe:          byte 0xFE
inv_ff:          byte 0xFF
inv_80:          byte 0x80
inv_bf:          byte 0xBF

// UTF-16 <-> UTF-8 transcoding test vectors
// Mixed: 'A' (U+0041), 'é' (U+00E9), 'Ω' (U+03A9), '中' (U+4E2D), '€' (U+20AC), '😀' (U+1F600), '𝄞' (U+1D11E)
vec_mix_u8:
    byte 0x41
    byte 0xC3, 0xA9
    byte 0xCE, 0xA9
    byte 0xE4, 0xB8, 0xAD
    byte 0xE2, 0x82, 0xAC
    byte 0xF0, 0x9F, 0x98, 0x80
    byte 0xF0, 0x9D, 0x84, 0x9E
vec_mix_u8_end:

vec_mix_u16le:
    byte 0x41, 0x00
    byte 0xE9, 0x00
    byte 0xA9, 0x03
    byte 0x2D, 0x4E
    byte 0xAC, 0x20
    byte 0x3D, 0xD8, 0x00, 0xDE
    byte 0x34, 0xD8, 0x1E, 0xDD
vec_mix_u16le_end:

vec_mix_u16be:
    byte 0x00, 0x41
    byte 0x00, 0xE9
    byte 0x03, 0xA9
    byte 0x4E, 0x2D
    byte 0x20, 0xAC
    byte 0xD8, 0x3D, 0xDE, 0x00
    byte 0xD8, 0x34, 0xDD, 0x1E
vec_mix_u16be_end:

vec_bom_le_a:       byte 0xFF, 0xFE, 0x41, 0x00
vec_bom_be_a:       byte 0xFE, 0xFF, 0x00, 0x41
vec_bom_le_double:  byte 0xFF, 0xFE, 0xFF, 0xFE
vec_mid_bom_le:     byte 0x41, 0x00, 0xFF, 0xFE, 0x42, 0x00
vec_mid_bom_be:     byte 0x00, 0x41, 0xFE, 0xFF, 0x00, 0x42
vec_bom_be_in_le:   byte 0xFE, 0xFF, 0x41, 0x00
vec_bom_le_in_be:   byte 0xFF, 0xFE, 0x00, 0x41

vec_hi_eof_le:      byte 0x00, 0xD8
vec_hi_eof_be:      byte 0xD8, 0x00
vec_hi_a_le:        byte 0x00, 0xD8, 0x41, 0x00
vec_hi_a_be:        byte 0xD8, 0x00, 0x00, 0x41
vec_hi_pair_le:     byte 0x00, 0xD8, 0x3D, 0xD8, 0x00, 0xDE
vec_hi_pair_be:     byte 0xD8, 0x00, 0xD8, 0x3D, 0xDE, 0x00
vec_lo_a_le:        byte 0x00, 0xDC, 0x41, 0x00
vec_lo_a_be:        byte 0xDC, 0x00, 0x00, 0x41
vec_odd1:           byte 0x41
vec_a_odd_le:       byte 0x41, 0x00, 0x99
vec_hi_odd_le:      byte 0x00, 0xD8, 0x99

vec_a_emoji_u16le:  byte 0x41, 0x00, 0x3D, 0xD8, 0x00, 0xDE
vec_emoji_a_u16le:  byte 0x3D, 0xD8, 0x00, 0xDE, 0x41, 0x00
vec_a_euro_u16be:   byte 0x00, 0x41, 0x20, 0xAC
vec_a_emoji_u8:     byte 0x41, 0xF0, 0x9F, 0x98, 0x80
vec_u8_trunc_eof:   byte 0xE2, 0x82
vec_u8_a_trunc:     byte 0x41, 0xE2, 0x82
vec_u8_bad_cont:    byte 0xC3, 0x41

exp_a:              byte 0x41
exp_bom_u8:         byte 0xEF, 0xBB, 0xBF
exp_mid_bom_u8:     byte 0x41, 0xEF, 0xBB, 0xBF, 0x42
exp_fffe_a_u8:      byte 0xEF, 0xBF, 0xBE, 0x41
exp_fffd_u8:        byte 0xEF, 0xBF, 0xBD
exp_fffd2_u8:       byte 0xEF, 0xBF, 0xBD, 0xEF, 0xBF, 0xBD
exp_fffd_a_u8:      byte 0xEF, 0xBF, 0xBD, 0x41
exp_a_fffd_u8:      byte 0x41, 0xEF, 0xBF, 0xBD
exp_fffd_emoji_u8:  byte 0xEF, 0xBF, 0xBD, 0xF0, 0x9F, 0x98, 0x80
exp_a_u16le:        byte 0x41, 0x00
exp_fffd2_u16le:    byte 0xFD, 0xFF, 0xFD, 0xFF
exp_fffd3_u16le:    byte 0xFD, 0xFF, 0xFD, 0xFF, 0xFD, 0xFF
exp_fffd4_u16le:    byte 0xFD, 0xFF, 0xFD, 0xFF, 0xFD, 0xFF, 0xFD, 0xFF
exp_a_fffd_u16le:   byte 0x41, 0x00, 0xFD, 0xFF
exp_fffd_a_u16le:   byte 0xFD, 0xFF, 0x41, 0x00

align 4
tbl_wcwidth:
    // Width 0
    dword 0x000000, 0   // NUL
    dword 0x000007, 0   // BEL
    dword 0x00001B, 0   // ESC
    dword 0x00007F, 0   // DEL
    dword 0x000085, 0   // NEL
    dword 0x000300, 0   // Combining Grave Accent
    dword 0x000301, 0   // Combining Acute Accent
    dword 0x00200B, 0   // ZWSP
    dword 0x00200D, 0   // ZWJ
    dword 0x003099, 0   // Combining Katakana-Hiragana Voiced Sound Mark (inside CJK block)
    dword 0x00FE0F, 0   // VS16
    dword 0x001160, 0   // Hangul Jamo medial
    // Width 1
    dword 0x000020, 1   // ASCII space
    dword 0x000041, 1   // 'A'
    dword 0x00007E, 1   // '~'
    dword 0x0000E9, 1   // 'é'
    dword 0x0020AC, 1   // '€'
    dword 0x0000AD, 1   // Soft hyphen
    dword 0x002500, 1   // Box Drawing light horizontal
    dword 0x00253C, 1   // Box Drawing light vertical and horizontal
    dword 0x002588, 1   // Full Block
    dword 0x002800, 1   // Braille blank
    dword 0x0028FF, 1   // Braille all dots
    dword 0x00FF71, 1   // Halfwidth Katakana A
    dword 0x01FA00, 1   // Chess symbol
    // Width 2
    dword 0x004E2D, 2   // CJK '中'
    dword 0x006587, 2   // CJK '文'
    dword 0x003042, 2   // Hiragana 'あ'
    dword 0x00AC00, 2   // Hangul '가'
    dword 0x00FF21, 2   // Fullwidth 'Ａ'
    dword 0x01F600, 2   // Emoji grinning face
    dword 0x01F680, 2   // Emoji rocket
    dword 0x002705, 2   // Check mark emoji
    dword 0x020000, 2   // CJK Extension B
tbl_wcwidth_end:

ks_0xff0d:  byte "0xff0d"
ks_0x20ac:  byte "0x20ac"
ks_u00e9:   byte "U00E9"
ks_u1f600:  byte "U1F600"
ks_bad_hex: byte "0xZZZZ"
ks_bad_hi:  byte "U110000"
ks_bad_sur: byte "UD800"

align 4
tbl_ks_to_uni:
    dword 0x0041,     0x0041    // ASCII 'A'
    dword 0x0020,     0x0020    // ASCII ' '
    dword 0x007E,     0x007E    // ASCII '~'
    dword 0x00E9,     0x00E9    // Latin-1 'é'
    dword 0x00DF,     0x00DF    // Latin-1 'ß'
    dword 0x20AC,     0x20AC    // EuroSign
    dword 0x0101F600, 0x01F600  // Direct Unicode emoji
    dword 0xFFB5,     '5'       // KP_5
    dword 0xFFAB,     '+'       // KP_Add
    dword 0xFF0D,     0         // Return
    dword 0xFF1B,     0         // Escape
    dword 0xFF51,     0         // Left
    dword 0xFFBE,     0         // F1
    dword 0xFFE1,     0         // Shift_L
    dword 0xFE51,     0         // dead_acute
    dword 0x0000,     0         // NoSymbol
tbl_ks_to_uni_end:

align 4
tbl_sym_to_evdev:
    // Letters (case-insensitive)
    dword 'a',    30
    dword 'A',    30
    dword 'c',    46
    dword 'C',    46
    dword 'z',    44
    dword 'Z',    44
    // Digits
    dword '0',    11
    dword '1',    2
    dword '9',    10
    // Control / Navigation / F1-F12 / Modifiers
    dword 0xFF1B, 1             // Escape
    dword 0xFF08, 14            // BackSpace
    dword 0xFF09, 15            // Tab
    dword 0xFE20, 15            // ISO_Left_Tab
    dword 0xFF0D, 28            // Return
    dword 0xFF50, 102           // Home
    dword 0xFF52, 103           // Up
    dword 0xFF55, 104           // Page_Up
    dword 0xFF51, 105           // Left
    dword 0xFF53, 106           // Right
    dword 0xFF57, 107           // End
    dword 0xFF54, 108           // Down
    dword 0xFF56, 109           // Page_Down
    dword 0xFF63, 110           // Insert
    dword 0xFFFF, 111           // Delete
    dword 0xFFBE, 59            // F1
    dword 0xFFC7, 68            // F10
    dword 0xFFC8, 87            // F11
    dword 0xFFC9, 88            // F12
    dword 0xFFE1, 42            // Shift_L
    dword 0xFFE2, 54            // Shift_R
    dword 0xFFE3, 29            // Control_L
    dword 0xFFE5, 58            // Caps_Lock
    dword 0xFFE9, 56            // Alt_L
    dword 0xFFEB, 125           // Super_L
    // Unmapped -> 0
    dword 0x20AC, 0
    dword 0x0000, 0
    dword 0x0101F600, 0
tbl_sym_to_evdev_end:

// XKB Keymap 1: US QWERTY + aliases + preserve + comments + modifier_map
km_us_txt:
    byte "xkb_keymap {", 10
    byte "// US QWERTY test keymap", 10
    byte "xkb_keycodes {", 10
    byte "  <AE01> = 10;", 10
    byte "  <LCTL> = 37;", 10
    byte "  <AC01> = 38;", 10
    byte "  <LFSH> = 50;", 10
    byte "  <AC12> = 51;", 10
    byte "  <AB03> = 54;", 10
    byte "  <CAPS> = 66;", 10
    byte "  <NMLK> = 77;", 10
    byte "  <KP7>  = 79;", 10
    byte "  alias <BKSL> = <AC12>;", 10
    byte "};", 10
    byte "xkb_types {", 10
    byte "  type \"ONE_LEVEL\" { modifiers = none; };", 10
    byte "  type \"TWO_LEVEL\" { modifiers = Shift; map[Shift] = Level2; };", 10
    byte "  type \"ALPHABETIC\" {", 10
    byte "    // Shift and Lock cancel each other", 10
    byte "    modifiers = Shift+Lock;", 10
    byte "    map[Shift] = Level2;", 10
    byte "    map[Lock] = Level2;", 10
    byte "    preserve[Shift+Lock] = None;", 10
    byte "  };", 10
    byte "  type \"FOUR_LEVEL\" {", 10
    byte "    modifiers = Shift+LevelThree;", 10
    byte "    map[Shift] = Level2;", 10
    byte "    map[LevelThree] = Level3;", 10
    byte "    map[Shift+LevelThree] = Level4;", 10
    byte "  };", 10
    byte "  type \"KEYPAD\" {", 10
    byte "    modifiers = Shift+NumLock;", 10
    byte "    map[Shift] = Level2;", 10
    byte "    map[NumLock] = Level2;", 10
    byte "  };", 10
    byte "};", 10
    byte "xkb_symbols {", 10
    byte "  key <AE01> { type=\"TWO_LEVEL\", symbols[Group1]=[ 1, exclam ] };", 10
    byte "  key <AC01> { type=\"ALPHABETIC\", symbols[Group1]=[ a, A ] };", 10
    byte "  key <AB03> { type=\"ALPHABETIC\", symbols[Group1]=[ c, C ] };", 10
    byte "  key <BKSL> { type=\"TWO_LEVEL\", symbols[Group1]=[ backslash, bar ] };", 10
    byte "  key <KP7>  { type=\"KEYPAD\", symbols[Group1]=[ KP_Home, KP_7 ] };", 10
    byte "  key <LFSH> { type=\"ONE_LEVEL\", symbols[Group1]=[ Shift_L ] };", 10
    byte "  modifier_map Shift { <LFSH> };", 10
    byte "  modifier_map Control { <LCTL> };", 10
    byte "  modifier_map Lock { <CAPS> };", 10
    byte "  modifier_map Mod2 { <NMLK> };", 10
    byte "};", 10
    byte "};", 10
km_us_txt_end:

// XKB Keymap 2: German QWERTZ (FOUR_LEVEL + AltGr/Mod5)
km_de_txt:
    byte "xkb_keymap {", 10
    byte "xkb_keycodes {", 10
    byte "  <AE11> = 20;", 10
    byte "  <AD01> = 24;", 10
    byte "  <AD03> = 26;", 10
    byte "  <AD06> = 29;", 10
    byte "  <AC10> = 47;", 10
    byte "  <AB01> = 52;", 10
    byte "};", 10
    byte "xkb_types {", 10
    byte "  type \"ALPHABETIC\" { modifiers = Shift+Lock; map[Shift] = Level2; map[Lock] = Level2; };", 10
    byte "  type \"FOUR_LEVEL\" { modifiers = Shift+Mod5; map[Shift] = Level2; map[Mod5] = Level3; map[Shift+Mod5] = Level4; };", 10
    byte "};", 10
    byte "xkb_symbols {", 10
    byte "  key <AD01> { type=\"FOUR_LEVEL\", symbols[Group1]=[ q, Q, at, NoSymbol ] };", 10
    byte "  key <AD03> { type=\"FOUR_LEVEL\", symbols[Group1]=[ e, E, EuroSign, EuroSign ] };", 10
    byte "  key <AD06> { type=\"ALPHABETIC\", symbols[Group1]=[ z, Z ] };", 10
    byte "  key <AB01> { type=\"ALPHABETIC\", symbols[Group1]=[ y, Y ] };", 10
    byte "  key <AC10> { type=\"ALPHABETIC\", symbols[Group1]=[ odiaeresis, Odiaeresis ] };", 10
    byte "  key <AE11> { type=\"FOUR_LEVEL\", symbols[Group1]=[ ssharp, question, backslash, questiondown ] };", 10
    byte "};", 10
    byte "};", 10
km_de_txt_end:

// XKB Keymap 3: French AZERTY
km_fr_txt:
    byte "xkb_keymap {", 10
    byte "xkb_keycodes {", 10
    byte "  <AE02> = 11;", 10
    byte "  <AD01> = 24;", 10
    byte "  <AD02> = 25;", 10
    byte "  <AC01> = 38;", 10
    byte "  <AB01> = 52;", 10
    byte "};", 10
    byte "xkb_types {", 10
    byte "  type \"ALPHABETIC\" { modifiers = Shift+Lock; map[Shift] = Level2; map[Lock] = Level2; };", 10
    byte "  type \"FOUR_LEVEL\" { modifiers = Shift+LevelThree; map[Shift] = Level2; map[LevelThree] = Level3; map[Shift+LevelThree] = Level4; };", 10
    byte "};", 10
    byte "xkb_symbols {", 10
    byte "  key <AE02> { type=\"FOUR_LEVEL\", symbols[Group1]=[ eacute, 2, asciitilde, NoSymbol ] };", 10
    byte "  key <AD01> { type=\"ALPHABETIC\", symbols[Group1]=[ a, A ] };", 10
    byte "  key <AD02> { type=\"ALPHABETIC\", symbols[Group1]=[ z, Z ] };", 10
    byte "  key <AC01> { type=\"ALPHABETIC\", symbols[Group1]=[ q, Q ] };", 10
    byte "  key <AB01> { type=\"ALPHABETIC\", symbols[Group1]=[ w, W ] };", 10
    byte "};", 10
    byte "};", 10
km_fr_txt_end:

// XKB Keymap 4: Dvorak (physical I evdev 23 -> 'c')
km_dv_txt:
    byte "xkb_keymap {", 10
    byte "xkb_keycodes { <AD08> = 31; };", 10
    byte "xkb_types { type \"ALPHABETIC\" { modifiers = Shift+Lock; map[Shift] = Level2; map[Lock] = Level2; }; };", 10
    byte "xkb_symbols { key <AD08> { type=\"ALPHABETIC\", symbols[Group1]=[ c, C ] }; };", 10
    byte "};", 10
km_dv_txt_end:

// XKB Keymap 5: Multi-group (Group1 = a/A, Group2 = q/Q)
km_mg_txt:
    byte "xkb_keymap {", 10
    byte "xkb_keycodes { <AC01> = 38; };", 10
    byte "xkb_types { type \"ALPHABETIC\" { modifiers = Shift+Lock; map[Shift] = Level2; map[Lock] = Level2; }; };", 10
    byte "xkb_symbols {", 10
    byte "  key <AC01> { type[Group1]=\"ALPHABETIC\", symbols[Group1]=[ a, A ], type[Group2]=\"ALPHABETIC\", symbols[Group2]=[ q, Q ] };", 10
    byte "};", 10
    byte "};", 10
km_mg_txt_end:

align 0x1000
text_end:
rw_start:
align 8
rw_u8st:    fill 8, 0
align 8
rw_enc_buf: fill 8, 0
align 8
rw_tx_buf:  fill 64, 0
align 8
rw_tx_buf2: fill 64, 0
align 8
rw_km:      fill 19976, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_unicode_xkb.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_unicode_xkb.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 4. Execute Natively (aapcs64) ==="
    "$TMP/test_a64"
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        echo "=== 5. Execute via $QEMU_X64 (sysv_x64) ==="
        "$QEMU_X64" "$TMP/test_x64"
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    else
        echo "FAIL: qemu-x86_64 not found for sysv_x64 dual-arch runtime verification"
        exit 1
    fi
elif [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 4. Execute Natively (sysv_x64) ==="
    "$TMP/test_x64"
    echo "PASS: Native sysv_x64 execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        echo "=== 5. Execute via $QEMU_A64 (aapcs64) ==="
        "$QEMU_A64" "$TMP/test_a64"
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== ALL STD/UNICODE & STD/OS/XKB TESTS PASSED ==="
