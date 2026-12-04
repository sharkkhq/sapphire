#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_vt.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/tui/vt.asm" as vt
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

if grep -qE '^\s*import\b' "$ROOT/std/tui/vt.asm"; then
    echo "FAIL: std/tui/vt.asm must have 0 imports (Layer 1 freestanding)"
    exit 1
fi
if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/tui/vt.asm"; then
    echo "FAIL: std/tui/vt.asm must have 0 syscall instructions"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64; std/tui/vt.asm is Layer 1 freestanding."

echo "=== 2. Multi-Target Contract Verification ==="
cat > "$TMP/check_vt.asm" <<'EOF'
import "std/tui/vt.asm" as vt
if_arch x86
    bits 64
end
org 0x400000
emit vt.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_vt.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '5 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 5 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 5/5 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build Dual-Arch Freestanding W^X ELF64 Torture Test Fixture ==="
cat > "$TMP/test_vt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/tui/vt.asm" as vt

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit vt.text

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
    stack_max 512
    noreturn
end

align 4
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

// Helper: record_event(arg0=ev_ptr, arg1=out_log_buf, arg2=out_idx) -> ret0=out_idx+1
// Copies 64B VtEvent (zeroing osc_ptr so bulk vs 1-byte pointers match) + up to 16B of OSC payload into 80B slot
record_event:
    do
        let ev @ abi.arg0, log @ abi.arg1, cnt @ abi.arg2
        let dst @ abi.arg3, k @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        // slot = log + cnt * 80
        dst = cnt
        dst <<= 2
        dst += cnt
        dst <<= 4
        dst += log

        // Copy 64 bytes of VtEvent
        k = 0
        while k <u 64 do
            t0 = mem64[ev + k]
            mem64[dst + k] = t0
            k += 8
        end
        // Normalize osc_ptr to 0 in log and copy first 16 bytes of OSC payload if VT_EV_OSC
        t0 = 0
        mem64[dst + 64] = t0
        mem64[dst + 72] = t0
        t1 = mem8[ev + vt.VtEvent.kind]
        if t1 == vt.VT_EV_OSC then
            t0 = mem64[ev + vt.VtEvent.osc_ptr]
            k:32 = mem32[ev + vt.VtEvent.cp_or_len]
            if k >u 16 then
                k = 16
            end
            t1 = 0
            dst += 64
            while t1 <u k do
                res = mem8[t0 + t1]
                mem8[dst + t1] = res
                t1 += 1
            end
            dst -= 64
        end
        t0 = 0
        mem64[dst + vt.VtEvent.osc_ptr] = t0

        res = cnt
        res += 1
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4, sv5 @ abi.s5

        // ====================================================================
        // PART A: Chunk-Boundary Invariance Torture Test (Bulk vs 1-Byte)
        // ====================================================================

        // A1: Bulk feed of torture_stream into rw_p1 -> rw_log1
        addr.near @a0, rw_p1
        invoke vt.vt_init

        addr.near @sv0, torture_stream
        movi @sv1, torture_stream_end - torture_stream
        sv2 = 0                         // bulk event count

        while sv1 >u 0 do
            addr.near @a0, rw_p1
            a1 = sv0
            a2 = sv1
            addr.near @a3, rw_ev
            invoke vt.vt_next
            sv0 += r0
            sv1 -= r0
            addr.near @a0, rw_ev
            t0 = mem8[a0 + vt.VtEvent.kind]
            if t0 == vt.VT_EV_NONE then
                break
            end
            if sv2 >=u 128 then
                a0 = 1
                invoke fail_code
            end
            addr.near @a1, rw_log1
            a2 = sv2
            invoke record_event
            sv2 = r0
        end

        // Must have produced a rich stream (>= 20 events)
        if sv2 <u 20 then
            a0 = 2
            invoke fail_code
        end

        // A2: 1-byte-at-a-time feed (+ empty len=0 no-op call between bytes!) into rw_p2 -> rw_log2
        addr.near @a0, rw_p2
        invoke vt.vt_init

        addr.near @sv0, torture_stream
        movi @sv1, torture_stream_end - torture_stream
        sv3 = 0                         // byte-wise event count

        while sv1 >u 0 do
            // Extra len == 0 no-op call must not mutate parser or emit
            addr.near @a0, rw_p2
            a1 = sv0
            a2 = 0
            addr.near @a3, rw_ev
            invoke vt.vt_next
            if r0 ~= 0 then
                a0 = 3
                invoke fail_code
            end
            addr.near @a0, rw_ev
            t0 = mem8[a0 + vt.VtEvent.kind]
            if t0 ~= vt.VT_EV_NONE then
                a0 = 4
                invoke fail_code
            end

            // Feed exactly 1 byte (loop because interrupted UTF-8 can return consumed == 0 with U+FFFD!)
            sv4 = 1
            while sv4 >u 0 do
                addr.near @a0, rw_p2
                a1 = sv0
                a2 = sv4
                addr.near @a3, rw_ev
                invoke vt.vt_next
                sv0 += r0
                sv1 -= r0
                sv4 -= r0
                addr.near @a0, rw_ev
                t0 = mem8[a0 + vt.VtEvent.kind]
                if t0 == vt.VT_EV_NONE then
                    if r0 == 0 then
                        a0 = 5          // progress invariant violated!
                        invoke fail_code
                    end
                    break
                end
                if sv3 >=u 128 then
                    a0 = 6
                    invoke fail_code
                end
                addr.near @a1, rw_log2
                a2 = sv3
                invoke record_event
                sv3 = r0
            end
        end

        // Exact event count match!
        if sv2 ~= sv3 then
            a0 = 7
            invoke fail_code
        end

        // Bit-for-bit identical event stream (sv2 * 80 bytes)!
        sv4 = sv2
        sv4 <<= 2
        sv4 += sv2
        sv4 <<= 4
        addr.near @sv0, rw_log1
        addr.near @sv1, rw_log2
        sv5 = 0
        while sv5 <u sv4 do
            t0 = mem8[sv0 + sv5]
            t1 = mem8[sv1 + sv5]
            if t0 ~= t1 then
                a0 = 8
                invoke fail_code
            end
            sv5 += 1
        end

        // Bit-for-bit identical final 320-byte VtParser state!
        addr.near @sv0, rw_p1
        addr.near @sv1, rw_p2
        sv5 = 0
        while sv5 <u vt.VtParser.SIZE do
            t0 = mem8[sv0 + sv5]
            t1 = mem8[sv1 + sv5]
            if t0 ~= t1 then
                a0 = 9
                invoke fail_code
            end
            sv5 += 1
        end

        // ====================================================================
        // PART B: Detailed SGR, CSI, UTF-8, OSC Overflow & DEC Special Checks
        // ====================================================================

        // B1a: 38;2;10;20;30;48:2::40:50:60 m (11 params <= 16)
        addr.near @a0, rw_p1
        invoke vt.vt_init
        addr.near @a0, rw_p1
        addr.near @a1, s_sgr_mix1
        movi @a2, s_sgr_mix1_end - s_sgr_mix1
        addr.near @a3, rw_ev
        invoke vt.vt_next

        addr.near @sv0, rw_ev
        t0 = mem8[sv0 + vt.VtEvent.kind]
        if t0 ~= vt.VT_EV_CSI then
            a0 = 20
            invoke fail_code
        end
        t0 = mem8[sv0 + vt.VtEvent.final_byte]
        if t0 ~= 'm' then
            a0 = 21
            invoke fail_code
        end

        // Op 0: 38;2;10;20;30 -> FG_RGB(0x000a141e)
        addr.near @a0, rw_ev
        a1 = 0
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 22
            invoke fail_code
        end
        sv1 = r0
        addr.near @sv2, rw_sgr
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_FG_RGB then
            a0 = 23
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.val]
        movi @t1, 0x000a141e
        if t0 ~= t1 then
            a0 = 24
            invoke fail_code
        end

        // Op 1: 48:2::40:50:60 -> BG_RGB(0x0028323c)
        addr.near @a0, rw_ev
        a1 = sv1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 25
            invoke fail_code
        end
        sv1 = r0
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_BG_RGB then
            a0 = 26
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.val]
        movi @t1, 0x0028323c
        if t0 ~= t1 then
            a0 = 27
            invoke fail_code
        end

        // B1b: 38:2:70:80:90;1;4:3;4:0 m (10 params <= 16)
        addr.near @a0, rw_p1
        invoke vt.vt_init
        addr.near @a0, rw_p1
        addr.near @a1, s_sgr_mix2
        movi @a2, s_sgr_mix2_end - s_sgr_mix2
        addr.near @a3, rw_ev
        invoke vt.vt_next
        sv1 = 0

        // Op 0: 38:2:70:80:90 -> FG_RGB(0x0046505a)
        addr.near @a0, rw_ev
        a1 = sv1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 28
            invoke fail_code
        end
        sv1 = r0
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_FG_RGB then
            a0 = 29
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.val]
        movi @t1, 0x0046505a
        if t0 ~= t1 then
            a0 = 30
            invoke fail_code
        end

        // Op 3: ;1 -> ATTR(1) (NOT swallowed by colon group!)
        addr.near @a0, rw_ev
        a1 = sv1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 31
            invoke fail_code
        end
        sv1 = r0
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_ATTR then
            a0 = 32
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.code]
        if t0 ~= 1 then
            a0 = 33
            invoke fail_code
        end

        // Op 4: 4:3 -> UL_STYLE(3)
        addr.near @a0, rw_ev
        a1 = sv1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 34
            invoke fail_code
        end
        sv1 = r0
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_UL_STYLE then
            a0 = 35
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.val]
        if t0 ~= 3 then
            a0 = 36
            invoke fail_code
        end

        // Op 5: 4:0 -> UL_STYLE(0)
        addr.near @a0, rw_ev
        a1 = sv1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 37
            invoke fail_code
        end
        sv1 = r0
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_UL_STYLE then
            a0 = 38
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.val]
        if t0 ~= 0 then
            a0 = 39
            invoke fail_code
        end

        // Exhausted -> ok == 0
        addr.near @a0, rw_ev
        a1 = sv1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 0 then
            a0 = 40
            invoke fail_code
        end

        // B2: Empty CSI m -> single SGR ATTR(0)
        addr.near @a0, rw_p1
        invoke vt.vt_init
        addr.near @a0, rw_p1
        addr.near @a1, s_csi_m_empty
        a2 = 3
        addr.near @a3, rw_ev
        invoke vt.vt_next
        addr.near @a0, rw_ev
        a1 = 0
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 1 then
            a0 = 41
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.kind]
        if t0 ~= vt.VT_SGR_ATTR then
            a0 = 42
            invoke fail_code
        end
        t0:32 = mem32[sv2 + vt.VtSgrOp.code]
        if t0 ~= 0 then
            a0 = 43
            invoke fail_code
        end
        addr.near @a0, rw_ev
        a1 = 1
        addr.near @a2, rw_sgr
        invoke vt.vt_sgr_next
        if r1 ~= 0 then
            a0 = 44
            invoke fail_code
        end

        // B3: Parameter saturation at 65535 (CSI 999999 A)
        addr.near @a0, rw_p1
        invoke vt.vt_init
        addr.near @a0, rw_p1
        addr.near @a1, s_csi_sat
        a2 = 9
        addr.near @a3, rw_ev
        invoke vt.vt_next
        addr.near @sv0, rw_ev
        t0 = mem16[sv0 + vt.VtEvent.params]
        movi @t1, 65535
        if t0 ~= t1 then
            a0 = 45
            invoke fail_code
        end

        // B4: OSC > 256 byte bounded overflow sets VT_FLAG_OSC_TRUNC & recovers cleanly
        addr.near @sv0, rw_big_osc
        t0 = 0x1b
        mem8[sv0 + 0] = t0
        t0 = ']'
        mem8[sv0 + 1] = t0
        t0 = '2'
        mem8[sv0 + 2] = t0
        t0 = ';'
        mem8[sv0 + 3] = t0
        sv1 = 4
        movi @sv2, 304
        t0 = 'X'
        while sv1 <u sv2 do
            mem8[sv0 + sv1] = t0
            sv1 += 1
        end
        t0 = 0x07                       // BEL terminator
        mem8[sv0 + 304] = t0
        t0 = 'Z'                        // Trailing printable after OSC recovery
        mem8[sv0 + 305] = t0

        addr.near @a0, rw_p1
        invoke vt.vt_init
        addr.near @a0, rw_p1
        addr.near @a1, rw_big_osc
        movi @a2, 306
        addr.near @a3, rw_ev
        invoke vt.vt_next
        if r0 ~= 305 then
            a0 = 46
            invoke fail_code
        end
        addr.near @sv0, rw_ev
        t0 = mem8[sv0 + vt.VtEvent.kind]
        if t0 ~= vt.VT_EV_OSC then
            a0 = 47
            invoke fail_code
        end
        t0 = mem8[sv0 + vt.VtEvent.flags]
        if t0 ~= vt.VT_FLAG_OSC_TRUNC then
            a0 = 48
            invoke fail_code
        end
        t0:32 = mem32[sv0 + vt.VtEvent.cp_or_len]
        if t0 ~= vt.VT_OSC_CAP then
            a0 = 49
            invoke fail_code
        end
        // Next byte 'Z' must parse cleanly in GROUND
        addr.near @a0, rw_p1
        addr.near @a1, rw_big_osc
        a1 += 305
        a2 = 1
        addr.near @a3, rw_ev
        invoke vt.vt_next
        t0 = mem8[sv0 + vt.VtEvent.kind]
        if t0 ~= vt.VT_EV_PRINT then
            a0 = 50
            invoke fail_code
        end
        t0:32 = mem32[sv0 + vt.VtEvent.cp_or_len]
        if t0 ~= 'Z' then
            a0 = 51
            invoke fail_code
        end

        // B5: DEC Special Graphics translation (vt_dec_special_cp)
        a0 = '_'
        invoke vt.vt_dec_special_cp
        if r0 ~= 0x00a0 then
            a0 = 52
            invoke fail_code
        end
        a0 = 'q'
        invoke vt.vt_dec_special_cp
        movi @t0, 0x2500
        if r0 ~= t0 then
            a0 = 53
            invoke fail_code
        end
        a0 = 'x'
        invoke vt.vt_dec_special_cp
        movi @t0, 0x2502
        if r0 ~= t0 then
            a0 = 54
            invoke fail_code
        end
        a0 = '~'
        invoke vt.vt_dec_special_cp
        if r0 ~= 0x00b7 then
            a0 = 55
            invoke fail_code
        end
        a0 = 'A'
        invoke vt.vt_dec_special_cp
        if r0 ~= 'A' then
            a0 = 56
            invoke fail_code
        end

        // All VT500 / xterm / truecolor tests passed!
        a0 = 0
        invoke sys_exit_group
    end

align 4
torture_stream:
    // ASCII + UTF-8 (é=C3 A9, ─=E2 94 80, ▛=E2 96 9B, 🚀=F0 9F 9A 80)
    byte "Hi", 0xc3, 0xa9, 0xe2, 0x94, 0x80, 0xe2, 0x96, 0x9b, 0xf0, 0x9f, 0x9a, 0x80
    // Incomplete UTF-8 (E2 82) interrupted by ESC [ 1 m
    byte 0xe2, 0x82, 0x1b, "[1m"
    // Inline C0 LF + DEL inside CSI 1 \n 0x7f 2 m
    byte 0x1b, "[1", 0x0a, 0x7f, "2m"
    // CAN aborting mid-CSI, then valid CSI ? 1 ; 25 ; 1049 ; 2004 h (DECSET)
    byte 0x1b, "[99", 0x18, 0x1b, "[?1;25;1049;2004h"
    // DECSCUSR (CSI 2 SP q), DECSTBM (CSI 1;24r), DSR (CSI 6n), DA1 (CSI c)
    byte 0x1b, "[2 q", 0x1b, "[1;24r", 0x1b, "[6n", 0x1b, "[c"
    // Late private prefix -> CSI_IGNORE (suppressed), followed by DECSC/DECRC & DEC Special
    byte 0x1b, "[1?25h", 0x1b, "7", 0x1b, "(0q", 0x1b, "(B", 0x1b, "8"
    // OSC with BEL, OSC with split ESC \, OSC aborted by ESC [ 5 m
    byte 0x1b, "]2;Win", 0x07, 0x1b, "]0;Tab", 0x1b, 0x5c, 0x1b, "]2;Cut", 0x1b, "[5m"
    // DCS with embedded BEL (must NOT terminate!) terminated by ESC \, then trailing '!'
    byte 0x1b, "Pignored", 0x07, "still", 0x1b, 0x5c, "!"
torture_stream_end:

s_sgr_mix1:     byte 0x1b, "[38;2;10;20;30;48:2::40:50:60m"
s_sgr_mix1_end:
s_sgr_mix2:     byte 0x1b, "[38:2:70:80:90;1;4:3;4:0m"
s_sgr_mix2_end:
s_csi_m_empty: byte 0x1b, "[m"
s_csi_sat:     byte 0x1b, "[999999A"

align 0x1000
text_end:
rw_start:
align 8
rw_p1:      fill 320, 0
align 8
rw_p2:      fill 320, 0
align 8
rw_ev:      fill 64, 0
align 8
rw_sgr:     fill 16, 0
align 8
rw_big_osc: fill 320, 0
align 8
rw_log1:    fill 10240, 0
align 8
rw_log2:    fill 10240, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_vt.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_vt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 4. Execute Natively (sysv_x64) ==="
    "$TMP/test_x64"
    echo "PASS: Native sysv_x64 chunk-boundary torture & SGR execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        echo "=== 5. Execute via $QEMU_A64 (aapcs64) ==="
        "$QEMU_A64" "$TMP/test_a64"
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 4. Execute Natively (aapcs64) ==="
    "$TMP/test_a64"
    echo "PASS: Native aapcs64 chunk-boundary torture & SGR execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        echo "=== 5. Execute via $QEMU_X64 (sysv_x64) ==="
        "$QEMU_X64" "$TMP/test_x64"
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== ALL STD/TUI/VT TESTS PASSED ==="
