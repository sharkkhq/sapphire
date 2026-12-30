#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_core_plumbing.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/ds/hashmap.hydro" as hm
import "std/io.asm" as io
import "std/enc/codec.hydro" as codec
EOF

for abi in aapcs64 sysv_x64; do
    ./sapphire build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
    sz=$(wc -c < "$TMP/imp_${abi}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on both aapcs64 and sysv_x64."

echo "=== 2. Dual-Arch Contract Verification (./sapphire check --target sysv_x64,aapcs64 --contracts) ==="
cat > "$TMP/check_all.asm" <<'EOF'
import "std/ds/hashmap.hydro" as hm
import "std/io.asm" as io
import "std/enc/codec.hydro" as codec

org 0x400000

emit codec.rodata
emit hm.text
emit io.text
emit codec.text
EOF

check_out=$(./sapphire check --target sysv_x64,aapcs64 --contracts "$TMP/check_all.asm")
echo "$check_out"
proven_x64=$(printf '%s\n' "$check_out" | awk '/^# target: sysv_x64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/ && $3 ~ /^(hm|io|codec)\./' | wc -l)
proven_a64=$(printf '%s\n' "$check_out" | awk '/^# target: aapcs64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/ && $3 ~ /^(hm|io|codec)\./' | wc -l)
if [ "$proven_x64" -ne 24 ] || [ "$proven_a64" -ne 24 ]; then
    echo "FAIL: expected 24 PROVEN contracts on both targets (got sysv_x64=$proven_x64, aapcs64=$proven_a64)"
    exit 1
fi
if printf '%s\n' "$check_out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: found VIOLATED or UNPROVEN contracts"
    exit 1
fi
if ! printf '%s\n' "$check_out" | grep -q '0 violated, 0 unproven, 0 findings'; then
    echo "FAIL: expected 0 violated, 0 unproven, 0 findings"
    exit 1
fi
echo "PASS: 24/24 contracts PROVEN with 0 violations, 0 unproven, 0 findings on BOTH targets!"

echo "=== 3. Freestanding W^X ELF64 Dual-Arch Runtime Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/ds/hashmap.hydro" as hm
import "std/io.asm" as io
import "std/enc/codec.hydro" as codec


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit codec.rodata
emit hm.text
emit io.text
emit codec.text

// Helper: fail(code) -> exit_group(code)
contract fail
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end
fail:
    do
        let code @ abi.arg0
        if_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        end
    end

// Helper: memeq(a, b, len) -> 1 if equal, 0 otherwise
contract memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
memeq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
        let out @ abi.ret0

        idx = 0
        while idx <u len do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            if ba ~= bb then
                out = 0
                ret
            end
            idx += 1
        end
        out = 1
        ret
    end

// Helper: check_b64_vec(plain, plen, enc, elen) -> returns 1 if encode & decode match, 0 otherwise
contract check_b64_vec
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end
check_b64_vec:
    do
        let p_in @ abi.arg0, pl_in @ abi.arg1, e_in @ abi.arg2, el_in @ abi.arg3
        let p @ abi.s0, pl @ abi.s1, e @ abi.s2, el @ abi.s3, tmp @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            p = p_in
            pl = pl_in
            e = e_in
            el = el_in
            addr.near @tmp, work_buf

            // Encode plain -> work_buf
            a0 = p
            a1 = pl
            a2 = tmp
            a3 = 128
            invoke codec.base64_encode
            if r1 ~= 1 then
                r0 = 0
            else
                if r0 ~= el then
                    r0 = 0
                else
                    a0 = tmp
                    a1 = e
                    a2 = el
                    invoke memeq
                    if r0 ~= 0 then
                        // Decode enc -> work_buf2
                        addr.near @tmp, work_buf2
                        a0 = e
                        a1 = el
                        a2 = tmp
                        a3 = 128
                        invoke codec.base64_decode
                        if r1 ~= 1 then
                            r0 = 0
                        else
                            if r0 ~= pl then
                                r0 = 0
                            else
                                a0 = tmp
                                a1 = p
                                a2 = pl
                                invoke memeq
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Test Data (RO) ----
str_fnv_a:      byte "a"
str_l1:         byte "line1\n", 0
str_l2a:        byte "0123456789", 0
str_l2_full:    byte "0123456789\n"
str_l3:         byte "short_2nd\n"
str_l4:         byte "direct_big_line_over_16_bytes\n"
str_l4_part1:   byte "direct_b"
str_l4_part2:   byte "ig_line_over_16_bytes\n"
str_l5:         byte "last_no_nl", 0

hex_raw:        byte 0x00, 0x0f, 0xde, 0xad, 0xbe, 0xef
hex_exp:        byte "000fdeadbeef"
hex_mixed:      byte "000fDEADbeef"
hex_odd:        byte "abc"
hex_bad:        byte "0g"

b64_p0:         byte ""
b64_e0:         byte ""
b64_p1:         byte "f"
b64_e1:         byte "Zg=="
b64_p2:         byte "fo"
b64_e2:         byte "Zm8="
b64_p3:         byte "foo"
b64_e3:         byte "Zm9v"
b64_p4:         byte "foob"
b64_e4:         byte "Zm9vYg=="
b64_p5:         byte "fooba"
b64_e5:         byte "Zm9vYmE="
b64_p6:         byte "foobar"
b64_e6:         byte "Zm9vYmFy"

b64_bad_len:    byte "abc"
b64_bad_chr:    byte "Zm9!"
b64_bad_pad1:   byte "Zh=="
b64_bad_pad2:   byte "Zm9="
b64_bad_mid:    byte "Zg==AAAA"
b64_bad_pos1:   byte "Z=AA"
b64_bad_half:   byte "Zg=A"

utf8_valid_all: byte 0x41, 0xC3, 0xA9, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x98, 0x80
utf8_overlong2: byte 0xC0, 0x80
utf8_overlong3: byte 0xE0, 0x80, 0xAF
utf8_surrogate: byte 0xED, 0xA0, 0x80
utf8_too_big:   byte 0xF4, 0x90, 0x80, 0x80
utf8_trunc2:    byte 0xC3
utf8_trunc3:    byte 0xE2, 0x82
utf8_trunc4:    byte 0xF0, 0x9F, 0x98

align 16
_start:
if_arch x86
    and rsp, -16
end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1

        // ====================================================================
        // PART A: HashMap tests (exit codes 10..29 on failure)
        // ====================================================================
        addr.near @sv0, hm_state
        addr.near @sv1, hm_entries

        // hm.hash_bytes("") == 0xcbf29ce484222325
        a0 = sv0
        a1 = 0
        invoke hm.hash_bytes
        movi @t0, 0xcbf29ce484222325
        if r0 ~= t0 then
            a0 = 10
            tail_invoke fail
        end

        // hm.hash_bytes("a") == 0xaf63dc4c8601ec8c
        addr.near @a0, str_fnv_a
        a1 = 1
        invoke hm.hash_bytes
        movi @t0, 0xaf63dc4c8601ec8c
        if r0 ~= t0 then
            a0 = 11
            tail_invoke fail
        end

        // hm.hash_u64(0) != hm.hash_u64(1)
        a0 = 0
        invoke hm.hash_u64
        sv2 = r0
        a0 = 1
        invoke hm.hash_u64
        if r0 == sv2 then
            a0 = 12
            tail_invoke fail
        end

        // hm.init validation: reject cap=0, cap=1, cap=3, null
        a0 = 0
        a1 = sv1
        a2 = 8
        invoke hm.init
        if r0 ~= 0 then
            a0 = 13
            tail_invoke fail
        end
        a0 = sv0
        a1 = sv1
        a2 = 1
        invoke hm.init
        if r0 ~= 0 then
            a0 = 14
            tail_invoke fail
        end
        a0 = sv0
        a1 = sv1
        a2 = 3
        invoke hm.init
        if r0 ~= 0 then
            a0 = 15
            tail_invoke fail
        end

        // Valid hm.init(cap=8)
        a0 = sv0
        a1 = sv1
        a2 = 8
        invoke hm.init
        if r0 ~= 1 then
            a0 = 16
            tail_invoke fail
        end

        // Insert 8 keys (100..107 -> 1000..1007) filling entire cap=8 table
        sv2 = 0
        while sv2 <u 8 do
            a0 = sv0
            a1 = sv2
            a1 += 100
            a2 = sv2
            a2 += 1000
            invoke hm.put
            if r1 ~= 1 then
                a0 = 17
                tail_invoke fail
            end
            if r0 ~= 0 then
                a0 = 18
                tail_invoke fail
            end
            sv2 += 1
        end

        // Verify len == 8
        t0 = mem64[sv0 + hm.HashMap.len]
        if t0 ~= 8 then
            a0 = 19
            tail_invoke fail
        end

        // Full-table refusal: 9th distinct key returns (0, 0) without infinite loop
        a0 = sv0
        a1 = 999
        a2 = 5555
        invoke hm.put
        if r1 ~= 0 then
            a0 = 20
            tail_invoke fail
        end
        if r0 ~= 0 then
            a0 = 20
            tail_invoke fail
        end

        // Lookup missing key on full table returns (0, 0) cleanly
        a0 = sv0
        a1 = 999
        invoke hm.get
        if r1 ~= 0 then
            a0 = 21
            tail_invoke fail
        end

        // Update existing key on full table returns (old_val, 1)
        a0 = sv0
        a1 = 103
        a2 = 2003
        invoke hm.put
        if r1 ~= 1 then
            a0 = 22
            tail_invoke fail
        end
        if r0 ~= 1003 then
            a0 = 22
            tail_invoke fail
        end
        a0 = sv0
        a1 = 103
        invoke hm.get
        if r1 ~= 1 then
            a0 = 23
            tail_invoke fail
        end
        if r0 ~= 2003 then
            a0 = 23
            tail_invoke fail
        end

        // Delete keys 102 and 105 -> tombstones == 2, len == 6
        a0 = sv0
        a1 = 102
        invoke hm.remove
        if r1 ~= 1 then
            a0 = 24
            tail_invoke fail
        end
        if r0 ~= 1002 then
            a0 = 24
            tail_invoke fail
        end
        a0 = sv0
        a1 = 105
        invoke hm.remove
        if r1 ~= 1 then
            a0 = 25
            tail_invoke fail
        end
        if r0 ~= 1005 then
            a0 = 25
            tail_invoke fail
        end
        t0 = mem64[sv0 + hm.HashMap.len]
        if t0 ~= 6 then
            a0 = 26
            tail_invoke fail
        end
        t0 = mem64[sv0 + hm.HashMap.tombstones]
        if t0 ~= 2 then
            a0 = 26
            tail_invoke fail
        end

        // Verify deleted key not found, remaining keys still found
        a0 = sv0
        a1 = 102
        invoke hm.get
        if r1 ~= 0 then
            a0 = 27
            tail_invoke fail
        end
        a0 = sv0
        a1 = 107
        invoke hm.get
        if r1 ~= 1 then
            a0 = 27
            tail_invoke fail
        end
        if r0 ~= 1007 then
            a0 = 27
            tail_invoke fail
        end

        // Tombstone reuse: insert 2 new keys (200, 201) -> len == 8, tombstones == 0
        a0 = sv0
        a1 = 200
        a2 = 3000
        invoke hm.put
        if r1 ~= 1 then
            a0 = 28
            tail_invoke fail
        end
        a0 = sv0
        a1 = 201
        a2 = 3001
        invoke hm.put
        if r1 ~= 1 then
            a0 = 28
            tail_invoke fail
        end
        t0 = mem64[sv0 + hm.HashMap.len]
        if t0 ~= 8 then
            a0 = 29
            tail_invoke fail
        end
        t0 = mem64[sv0 + hm.HashMap.tombstones]
        if t0 ~= 0 then
            a0 = 29
            tail_invoke fail
        end
        a0 = sv0
        a1 = 201
        invoke hm.get
        if r1 ~= 1 then
            a0 = 29
            tail_invoke fail
        end
        if r0 ~= 3001 then
            a0 = 29
            tail_invoke fail
        end

        // ====================================================================
        // PART B: BufWriter / BufReader over Linux pipe2 (exit codes 30..49)
        // ====================================================================
        addr.near @sv0, pipe_fds
        a0 = sv0
        a1 = 0
        if_arch aarch64
            sys_trap lsys.SYS_PIPE2
        elseif_arch x86
            sys_trap lsys.SYS_PIPE2
        end
        if r0 <s 0 then
            a0 = 30
            tail_invoke fail
        end

        sv1 = smem32[sv0]             // read fd
        sv2 = smem32[sv0 + 4]         // write fd

        addr.near @sv3, bw_state
        addr.near @a2, bw_buf
        a0 = sv3
        a1 = sv2
        a3 = 16                     // small 16-byte buffer
        invoke io.writer_init

        // 1. writer_write_cstr("line1\n") -> 6
        a0 = sv3
        addr.near @a1, str_l1
        invoke io.writer_write_cstr
        if r0 ~= 6 then
            a0 = 31
            tail_invoke fail
        end

        // 2. writer_write_cstr("0123456789") -> 10 (fills buf to 16)
        a0 = sv3
        addr.near @a1, str_l2a
        invoke io.writer_write_cstr
        if r0 ~= 10 then
            a0 = 32
            tail_invoke fail
        end

        // 3. writer_write_byte('\n') -> 1 (triggers auto-flush of 16B, buffers '\n')
        a0 = sv3
        a1 = 10
        invoke io.writer_write_byte
        if r0 ~= 1 then
            a0 = 33
            tail_invoke fail
        end

        // 4. writer_write("short_2nd\n", 10) -> 10 (buffered: 11B)
        a0 = sv3
        addr.near @a1, str_l3
        a2 = 10
        invoke io.writer_write
        if r0 ~= 10 then
            a0 = 34
            tail_invoke fail
        end

        // 5. writer_write("direct_big_line_over_16_bytes\n", 30) -> 30 (>= cap: flushes 11B, writes 30B directly)
        a0 = sv3
        addr.near @a1, str_l4
        a2 = 30
        invoke io.writer_write
        if r0 ~= 30 then
            a0 = 35
            tail_invoke fail
        end

        // 6. writer_write_cstr("last_no_nl") -> 10 (buffered)
        a0 = sv3
        addr.near @a1, str_l5
        invoke io.writer_write_cstr
        if r0 ~= 10 then
            a0 = 36
            tail_invoke fail
        end

        // 7. writer_flush -> 0
        a0 = sv3
        invoke io.writer_flush
        if r0 ~= 0 then
            a0 = 37
            tail_invoke fail
        end

        // Close write end so reader hits clean EOF
        a0 = sv2
        if_arch aarch64
            sys_trap lsys.SYS_CLOSE
        elseif_arch x86
            sys_trap lsys.SYS_CLOSE
        end

        // Init BufReader with small 16-byte buffer
        addr.near @sv3, br_state
        addr.near @a2, br_buf
        a0 = sv3
        a1 = sv1
        a3 = 16
        invoke io.reader_init

        addr.near @sv4, work_buf

        // 1. reader_read(6) -> "line1\n"
        a0 = sv3
        a1 = sv4
        a2 = 6
        invoke io.reader_read
        if r0 ~= 6 then
            a0 = 38
            tail_invoke fail
        end
        a0 = sv4
        addr.near @a1, str_l1
        a2 = 6
        invoke memeq
        if r0 ~= 1 then
            a0 = 39
            tail_invoke fail
        end

        // 2. reader_read_line(32) -> 11 ("0123456789\n")
        a0 = sv3
        a1 = sv4
        a2 = 32
        invoke io.reader_read_line
        if r0 ~= 11 then
            a0 = 40
            tail_invoke fail
        end
        a0 = sv4
        addr.near @a1, str_l2_full
        a2 = 11
        invoke memeq
        if r0 ~= 1 then
            a0 = 41
            tail_invoke fail
        end

        // 3. reader_read_line(32) -> 10 ("short_2nd\n")
        a0 = sv3
        a1 = sv4
        a2 = 32
        invoke io.reader_read_line
        if r0 ~= 10 then
            a0 = 42
            tail_invoke fail
        end
        a0 = sv4
        addr.near @a1, str_l3
        a2 = 10
        invoke memeq
        if r0 ~= 1 then
            a0 = 43
            tail_invoke fail
        end

        // 4. reader_read_line(8) on 30-byte line -> -ENOSPC (-28)
        a0 = sv3
        a1 = sv4
        a2 = 8
        invoke io.reader_read_line
        t0 = lsys.ENOSPC
        t0 = -t0
        if r0 ~= t0 then
            a0 = 44
            tail_invoke fail
        end
        a0 = sv4
        addr.near @a1, str_l4_part1
        a2 = 8
        invoke memeq
        if r0 ~= 1 then
            a0 = 45
            tail_invoke fail
        end

        // 5. reader_read_line(64) reads rest of line -> 22 ("ig_line_over_16_bytes\n")
        a0 = sv3
        a1 = sv4
        a2 = 64
        invoke io.reader_read_line
        if r0 ~= 22 then
            a0 = 46
            tail_invoke fail
        end
        a0 = sv4
        addr.near @a1, str_l4_part2
        a2 = 22
        invoke memeq
        if r0 ~= 1 then
            a0 = 47
            tail_invoke fail
        end

        // 6. reader_read_line(32) on last line without '\n' -> 10 ("last_no_nl")
        a0 = sv3
        a1 = sv4
        a2 = 32
        invoke io.reader_read_line
        if r0 ~= 10 then
            a0 = 48
            tail_invoke fail
        end
        a0 = sv4
        addr.near @a1, str_l5
        a2 = 10
        invoke memeq
        if r0 ~= 1 then
            a0 = 48
            tail_invoke fail
        end

        // 7. Clean EOF on reader_read_line and reader_read -> 0
        a0 = sv3
        a1 = sv4
        a2 = 32
        invoke io.reader_read_line
        if r0 ~= 0 then
            a0 = 49
            tail_invoke fail
        end
        a0 = sv3
        a1 = sv4
        a2 = 32
        invoke io.reader_read
        if r0 ~= 0 then
            a0 = 49
            tail_invoke fail
        end

        // Close read end
        a0 = sv1
        if_arch aarch64
            sys_trap lsys.SYS_CLOSE
        elseif_arch x86
            sys_trap lsys.SYS_CLOSE
        end

        // ====================================================================
        // PART C: Codec tests — Hex, Base64, UTF-8 (exit codes 50..89)
        // ====================================================================
        addr.near @sv0, work_buf
        addr.near @sv1, work_buf2

        // Hex encode
        addr.near @a0, hex_raw
        a1 = 6
        a2 = sv0
        a3 = 12
        invoke codec.hex_encode
        if r1 ~= 1 then
            a0 = 50
            tail_invoke fail
        end
        if r0 ~= 12 then
            a0 = 50
            tail_invoke fail
        end
        a0 = sv0
        addr.near @a1, hex_exp
        a2 = 12
        invoke memeq
        if r0 ~= 1 then
            a0 = 51
            tail_invoke fail
        end

        // Hex encode too small dst_cap
        addr.near @a0, hex_raw
        a1 = 6
        a2 = sv0
        a3 = 11
        invoke codec.hex_encode
        if r1 ~= 0 then
            a0 = 52
            tail_invoke fail
        end

        // Hex capacity check must reject before touching the short input, even at usize.max.
        addr.near @a0, hex_raw
        movi @a1, 0xFFFFFFFFFFFFFFFF
        a2 = sv0
        movi @a3, 0xFFFFFFFFFFFFFFFF
        invoke codec.hex_encode
        if r1 ~= 0 then
            a0 = 57
            tail_invoke fail
        end
        if r0 ~= 0 then
            a0 = 57
            tail_invoke fail
        end

        // Hex decode (mixed case)
        addr.near @a0, hex_mixed
        a1 = 12
        a2 = sv1
        a3 = 16
        invoke codec.hex_decode
        if r1 ~= 1 then
            a0 = 53
            tail_invoke fail
        end
        if r0 ~= 6 then
            a0 = 53
            tail_invoke fail
        end
        a0 = sv1
        addr.near @a1, hex_raw
        a2 = 6
        invoke memeq
        if r0 ~= 1 then
            a0 = 54
            tail_invoke fail
        end

        // Hex decode invalid: odd length & non-hex char
        addr.near @a0, hex_odd
        a1 = 3
        a2 = sv1
        a3 = 16
        invoke codec.hex_decode
        if r1 ~= 0 then
            a0 = 55
            tail_invoke fail
        end
        addr.near @a0, hex_bad
        a1 = 2
        a2 = sv1
        a3 = 16
        invoke codec.hex_decode
        if r1 ~= 0 then
            a0 = 56
            tail_invoke fail
        end

        // Base64 RFC 4648 test vectors ("", "f", "fo", "foo", "foob", "fooba", "foobar")
        addr.near @a0, b64_p0
        a1 = 0
        addr.near @a2, b64_e0
        a3 = 0
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 60
            tail_invoke fail
        end

        addr.near @a0, b64_p1
        a1 = 1
        addr.near @a2, b64_e1
        a3 = 4
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 61
            tail_invoke fail
        end

        addr.near @a0, b64_p2
        a1 = 2
        addr.near @a2, b64_e2
        a3 = 4
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 62
            tail_invoke fail
        end

        addr.near @a0, b64_p3
        a1 = 3
        addr.near @a2, b64_e3
        a3 = 4
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 63
            tail_invoke fail
        end

        addr.near @a0, b64_p4
        a1 = 4
        addr.near @a2, b64_e4
        a3 = 8
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 64
            tail_invoke fail
        end

        addr.near @a0, b64_p5
        a1 = 5
        addr.near @a2, b64_e5
        a3 = 8
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 65
            tail_invoke fail
        end

        addr.near @a0, b64_p6
        a1 = 6
        addr.near @a2, b64_e6
        a3 = 8
        invoke check_b64_vec
        if r0 ~= 1 then
            a0 = 66
            tail_invoke fail
        end

        // Base64 strict rejections
        addr.near @a0, b64_bad_len
        a1 = 3
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 67
            tail_invoke fail
        end

        addr.near @a0, b64_bad_chr
        a1 = 4
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 68
            tail_invoke fail
        end

        addr.near @a0, b64_bad_pad1
        a1 = 4
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 69
            tail_invoke fail
        end

        addr.near @a0, b64_bad_pad2
        a1 = 4
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 70
            tail_invoke fail
        end

        addr.near @a0, b64_bad_mid
        a1 = 8
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 71
            tail_invoke fail
        end

        addr.near @a0, b64_bad_pos1
        a1 = 4
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 72
            tail_invoke fail
        end

        addr.near @a0, b64_bad_half
        a1 = 4
        a2 = sv1
        a3 = 16
        invoke codec.base64_decode
        if r1 ~= 0 then
            a0 = 73
            tail_invoke fail
        end

        // Base64 rejects an empty capacity before touching the short input, even at usize.max.
        addr.near @a0, b64_p3
        movi @a1, 0xFFFFFFFFFFFFFFFF
        a2 = sv1
        a3 = 0
        invoke codec.base64_encode
        if r1 ~= 0 then
            a0 = 74
            tail_invoke fail
        end
        if r0 ~= 0 then
            a0 = 74
            tail_invoke fail
        end

        // UTF-8 valid 1/2/3/4-byte codepoints: 'A', U+00E9, U+20AC, U+1F600
        addr.near @sv2, utf8_valid_all
        a0 = sv2
        a1 = 10
        invoke codec.utf8_validate
        if r0 ~= 1 then
            a0 = 75
            tail_invoke fail
        end

        // Decode 'A' (1 byte)
        a0 = sv2
        a1 = 10
        invoke codec.utf8_decode_next
        if r0 ~= 0x41 then
            a0 = 76
            tail_invoke fail
        end
        if r1 ~= 1 then
            a0 = 76
            tail_invoke fail
        end

        // Decode U+00E9 (2 bytes)
        a0 = sv2
        a0 += 1
        a1 = 9
        invoke codec.utf8_decode_next
        if r0 ~= 0x00E9 then
            a0 = 77
            tail_invoke fail
        end
        if r1 ~= 2 then
            a0 = 77
            tail_invoke fail
        end

        // Decode U+20AC (3 bytes)
        a0 = sv2
        a0 += 3
        a1 = 7
        invoke codec.utf8_decode_next
        movi @t0, 0x20AC
        if r0 ~= t0 then
            a0 = 78
            tail_invoke fail
        end
        if r1 ~= 3 then
            a0 = 78
            tail_invoke fail
        end

        // Decode U+1F600 (4 bytes)
        a0 = sv2
        a0 += 6
        a1 = 4
        invoke codec.utf8_decode_next
        movi @t0, 0x1F600
        if r0 ~= t0 then
            a0 = 79
            tail_invoke fail
        end
        if r1 ~= 4 then
            a0 = 79
            tail_invoke fail
        end

        // UTF-8 invalid rejections
        // 1. Overlong C0 80
        addr.near @a0, utf8_overlong2
        a1 = 2
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 80
            tail_invoke fail
        end
        addr.near @a0, utf8_overlong2
        a1 = 2
        invoke codec.utf8_decode_next
        movi @t0, 0xFFFD
        if r0 ~= t0 then
            a0 = 80
            tail_invoke fail
        end
        if r1 ~= 0 then
            a0 = 80
            tail_invoke fail
        end

        // 2. Overlong 3-byte E0 80 AF
        addr.near @a0, utf8_overlong3
        a1 = 3
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 81
            tail_invoke fail
        end

        // 3. Surrogate ED A0 80
        addr.near @a0, utf8_surrogate
        a1 = 3
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 82
            tail_invoke fail
        end

        // 4. Out-of-range F4 90 80 80 (> U+10FFFF)
        addr.near @a0, utf8_too_big
        a1 = 4
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 83
            tail_invoke fail
        end

        // 5. Truncated 2/3/4-byte sequences
        addr.near @a0, utf8_trunc2
        a1 = 1
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 84
            tail_invoke fail
        end
        addr.near @a0, utf8_trunc3
        a1 = 2
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 85
            tail_invoke fail
        end
        addr.near @a0, utf8_trunc4
        a1 = 3
        invoke codec.utf8_validate
        if r0 ~= 0 then
            a0 = 86
            tail_invoke fail
        end

        // 6. Empty input: utf8_decode_next -> (0xFFFD, 0), utf8_validate -> 1
        a0 = sv2
        a1 = 0
        invoke codec.utf8_decode_next
        movi @t0, 0xFFFD
        if r0 ~= t0 then
            a0 = 87
            tail_invoke fail
        end
        if r1 ~= 0 then
            a0 = 87
            tail_invoke fail
        end
        a0 = sv2
        a1 = 0
        invoke codec.utf8_validate
        if r0 ~= 1 then
            a0 = 88
            tail_invoke fail
        end

        // ALL TESTS PASSED! Exit 0
        a0 = 0
        if_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:

rw_start:
hm_state:       fill hm.HashMap.SIZE, 0
hm_entries:     fill hm.HmEntry.SIZE * 8, 0
pipe_fds:       fill 8, 0
bw_state:       fill io.BufWriter.SIZE, 0
bw_buf:         fill 16, 0
br_state:       fill io.BufReader.SIZE, 0
br_buf:         fill 16, 0
work_buf:       fill 128, 0
work_buf2:      fill 128, 0
file_end:
mem_end:
EOF

./sapphire build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_aapcs64"
./sapphire build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_sysv_x64"
chmod +x "$TMP/test_aapcs64" "$TMP/test_sysv_x64"

echo "Running aapcs64 binary..."
run_a64 "$TMP/test_aapcs64"
echo "PASS: aapcs64 runtime tests exited 0!"

echo "Running sysv_x64 binary via run_x64..."
run_x64 "$TMP/test_sysv_x64"
echo "PASS: sysv_x64 qemu-x86_64 runtime tests exited 0!"

echo "ALL CORE PLUMBING TESTS PASSED!"
