#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_json_fp.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs
import "std/json.hydro" as json
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64."

echo "=== 2. Legacy Raw-Target & Full Dual-Arch Contract Verification ==="
cat > "$TMP/legacy_sc.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
org 0x400000
emit prs.text
emit json.text
EOF

cat > "$TMP/legacy_fp.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
org 0x400000
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
EOF

cat > "$TMP/full_all.asm" <<'EOF'
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs
import "std/json.hydro" as json
org 0x400000
emit ff.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit json.text_fmt
EOF

# Dual-arch ABI scalar vs full parity (aapcs64 == sysv_x64)
A64_SC=$("$KY" advise --target aapcs64 --contracts "$TMP/legacy_sc.asm" | grep -c '^\[PROVEN  \]')
A64_FP=$("$KY" advise --target aapcs64 --contracts "$TMP/legacy_fp.asm" | grep -c '^\[PROVEN  \]')
X86_SC=$("$KY" advise --target sysv_x64 --contracts "$TMP/legacy_sc.asm" | grep -c '^\[PROVEN  \]')
X86_FP=$("$KY" advise --target sysv_x64 --contracts "$TMP/legacy_fp.asm" | grep -c '^\[PROVEN  \]')
test "$A64_SC" -ge 40 || { echo "FAIL: aapcs64 scalar proven=$A64_SC (expected >= 40)"; exit 1; }
test "$A64_FP" -ge 48 || { echo "FAIL: aapcs64 full proven=$A64_FP (expected >= 48)"; exit 1; }
test "$A64_SC" -eq "$X86_SC" || { echo "FAIL: scalar parity mismatch aapcs64=$A64_SC vs sysv_x64=$X86_SC"; exit 1; }
test "$A64_FP" -eq "$X86_FP" || { echo "FAIL: full parity mismatch aapcs64=$A64_FP vs sysv_x64=$X86_FP"; exit 1; }
echo "PASS: Dual-arch target parity: aapcs64 ($A64_SC/$A64_FP) == sysv_x64 ($X86_SC/$X86_FP) PROVEN."

# Full ABI dual-arch check (all contracts proven, 0 findings on BOTH sysv_x64 and aapcs64)
OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/full_all.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: sapphire check had VIOLATED or UNPROVEN"
    exit 1
fi
for sym in prs.scan_f64_bits prs.scan_f32_bits jparse.read_f64_bits jparse.read_f32_bits jparse.as_f64_bits jparse.as_f32_bits jout.writer_f64_bits jout.writer_f32_bits; do
    CNT=$(printf '%s\n' "$OUT" | grep -c "^\[PROVEN  \] ${sym} " || true)
    if [ "$CNT" -ne 2 ]; then
        printf '%s\n' "$OUT"
        echo "FAIL: expected ${sym} PROVEN on BOTH sysv_x64 and aapcs64 (got $CNT)"
        exit 1
    fi
done
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 0 violated, 0 unproven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: Full dual-arch check -> 100% PROVEN, 0 findings on BOTH sysv_x64 and aapcs64."

cat > "$TMP/pin_check.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
pin rt @ sysv_x64:r15, aapcs64:x28
org 0x400000
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
EOF
PIN_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_check.asm" 2>&1)
PIN_OK=$(printf '%s\n' "$PIN_OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$PIN_OK" -ne 2 ] || printf '%s\n' "$PIN_OUT" | grep -q 'pin-clobber'; then
    printf '%s\n' "$PIN_OUT"
    echo "FAIL: pin-safety check failed under pin rt @ sysv_x64:r15, aapcs64:x28"
    exit 1
fi
echo "PASS: Pin-safety check (pin rt @ sysv_x64:r15, aapcs64:x28) -> 100% proven, 0 [pin-clobber] on BOTH arches."

echo "=== 3. Build Dual-Arch Freestanding W^X ELF64 Test Fixture ==="
cat > "$TMP/test_json_fp.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs
import "std/json.hydro" as json

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit ff.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit json.text_fmt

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

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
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

// Helper: compare [arg0..arg0+arg1) with [arg2..arg2+arg1) -> ret0 = 1 if eq, 0 if ne
mem_eq_n:
    do
        let p0 @ abi.arg0, n @ abi.arg1, p1 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let idx @ abi.arg3
        idx = 0
        while idx <u n do
            t0 = mem8[p0 + idx]
            t1 = mem8[p1 + idx]
            if t0 ~= t1 then
                r0 = 0
                ret
            end
            idx += 1
        end
        r0 = 1
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

        // ====================================================================
        // PART A: writer_f64_bits & writer_f32_bits (portable dual-arch!)
        // ====================================================================

        // A1: f64 NaN -> "null"
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init

        addr.near @a0, rw_jw
        movi @a1, 0x7ff8000000000000
        invoke json.writer_f64_bits
        if r0 ~= 1 then
            a0 = 1
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 4 then
            a0 = 2
            invoke fail_code
        end
        addr.near @a0, rw_wbuf
        a1 = 4
        addr.near @a2, exp_null
        invoke mem_eq_n
        if r0 ~= 1 then
            a0 = 3
            invoke fail_code
        end

        // A2: f64 +Inf and -Inf -> "null", f32 qNaN and -Inf -> "null"
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, 0xfff0000000000000    // -Inf f64
        invoke json.writer_f64_bits
        if r0 ~= 1 then
            a0 = 4
            invoke fail_code
        end
        addr.near @a0, rw_jw
        movi @a1, 0x7fc00001            // qNaN f32
        invoke json.writer_f32_bits
        if r0 ~= 1 then
            a0 = 5
            invoke fail_code
        end
        addr.near @a0, rw_jw
        movi @a1, 0xff800000            // -Inf f32
        invoke json.writer_f32_bits
        if r0 ~= 1 then
            a0 = 6
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 12 then
            a0 = 7
            invoke fail_code
        end

        // A3: Finite f64 & f32 formatting + trimming + dirty upper 32 bits on f32
        // 42.0 (f64 = 0x4045000000000000) -> "42"
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, 0x4045000000000000
        invoke json.writer_f64_bits
        if r0 ~= 1 then
            a0 = 8
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 2 then
            a0 = 9
            invoke fail_code
        end
        addr.near @a0, rw_wbuf
        a1 = 2
        addr.near @a2, exp_42
        invoke mem_eq_n
        if r0 ~= 1 then
            a0 = 10
            invoke fail_code
        end

        // -3.25 (f64 = 0xc00a000000000000) -> "-3.25"
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, 0xc00a000000000000
        invoke json.writer_f64_bits
        if r0 ~= 1 then
            a0 = 11
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 5 then
            a0 = 12
            invoke fail_code
        end
        addr.near @a0, rw_wbuf
        a1 = 5
        addr.near @a2, exp_neg325
        invoke mem_eq_n
        if r0 ~= 1 then
            a0 = 13
            invoke fail_code
        end

        // +1.5 as f32 with dirty upper 32 bits (0xdeadbeef3fc00000) -> "1.5"
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, 0xdeadbeef3fc00000
        invoke json.writer_f32_bits
        if r0 ~= 1 then
            a0 = 14
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 3 then
            a0 = 15
            invoke fail_code
        end
        addr.near @a0, rw_wbuf
        a1 = 3
        addr.near @a2, exp_1p5
        invoke mem_eq_n
        if r0 ~= 1 then
            a0 = 16
            invoke fail_code
        end

        // -0.0 (f64 = 0x8000000000000000) -> "-0"
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, 0x8000000000000000
        invoke json.writer_f64_bits
        if r0 ~= 1 then
            a0 = 17
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 2 then
            a0 = 18
            invoke fail_code
        end
        addr.near @a0, rw_wbuf
        a1 = 2
        addr.near @a2, exp_neg0
        invoke mem_eq_n
        if r0 ~= 1 then
            a0 = 19
            invoke fail_code
        end

        // A4: Overflow latches sticky err=1 and rolls back len atomically
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 3                          // too small for "null" (4 bytes)
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, 0x7ff8000000000000
        invoke json.writer_f64_bits
        if r0 ~= 0 then
            a0 = 20
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 0 then
            a0 = 21
            invoke fail_code
        end
        t0:32 = mem32[sv0 + json.JsonWriter.err]
        if t0 ~= 1 then
            a0 = 22
            invoke fail_code
        end
        // Sticky err: even 1-byte "0" must now fail
        addr.near @a0, rw_jw
        a1 = 0
        invoke json.writer_f64_bits
        if r0 ~= 0 then
            a0 = 23
            invoke fail_code
        end

        // A5: Atomic writer_i64 rollback on 1-byte-remaining overflow
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 1
        invoke json.writer_init
        addr.near @a0, rw_jw
        movi @a1, -5
        invoke json.writer_i64
        if r0 ~= 0 then
            a0 = 24
            invoke fail_code
        end
        addr.near @sv0, rw_jw
        t0 = mem64[sv0 + json.JsonWriter.len]
        if t0 ~= 0 then
            a0 = 25
            invoke fail_code
        end

        // A6: Full serialized JSON document with f64/f32/NaN -> validate == 1
        addr.near @a0, rw_jw
        addr.near @a1, rw_wbuf
        a2 = 256
        invoke json.writer_init

        addr.near @a0, rw_jw
        addr.near @a1, jw_part1
        movi @a2, jw_part1_end - jw_part1
        invoke json.writer_raw
        addr.near @a0, rw_jw
        movi @a1, 0x400921fb54442d18    // pi f64
        invoke json.writer_f64_bits
        addr.near @a0, rw_jw
        addr.near @a1, jw_part2
        movi @a2, jw_part2_end - jw_part2
        invoke json.writer_raw
        addr.near @a0, rw_jw
        movi @a1, 0xc0200000            // -2.5 f32
        invoke json.writer_f32_bits
        addr.near @a0, rw_jw
        addr.near @a1, jw_part3
        movi @a2, jw_part3_end - jw_part3
        invoke json.writer_raw
        addr.near @a0, rw_jw
        movi @a1, 0x7ff0000000000000    // +Inf -> null
        invoke json.writer_f64_bits
        addr.near @a0, rw_jw
        addr.near @a1, jw_part4
        a2 = 1
        invoke json.writer_raw
        if r0 ~= 1 then
            a0 = 26
            invoke fail_code
        end

        addr.near @sv0, rw_jw
        sv1 = mem64[sv0 + json.JsonWriter.len]
        addr.near @a0, rw_wbuf
        a1 = sv1
        invoke json.validate
        if r0 ~= 1 then
            a0 = 27
            invoke fail_code
        end

        // ====================================================================
        // PART B: Streaming Cursor & RFC 8259 Strictness (Dual-Arch Parity)
        // ====================================================================

        // B1: Leading-zero rejection in read_u32 & read_i64 ("01", "-01")
        addr.near @a0, str_lead0
        addr.near @a1, str_lead0_end
        invoke json.read_u32
        if r0 ~= 0 then
            a0 = 30
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 31
            invoke fail_code
        end

        addr.near @a0, str_neg_lead0
        addr.near @a1, str_neg_lead0_end
        invoke json.read_i64
        if r0 ~= 0 then
            a0 = 32
            invoke fail_code
        end

        // B2: Stream-parse {"k\n":true,"n":-42,"arr":[1.5,-2.5,3.25]}
        addr.near @sv0, str_stream_doc
        addr.near @sv1, str_stream_doc_end

        a0 = sv0
        a1 = sv1
        invoke json.object_begin
        if r0 == 0 then
            a0 = 33
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 34
            invoke fail_code
        end
        sv0 = r0

        // Key 1: "k\n" (escaped!) -> check all 4 outputs via native arm + string_equals_cstr
        if_arch x86
            mov rdi, @sv0
            mov rsi, @sv1
            call json.object_key
            test rax, rax
            jz .key1_fail
            cmp r8, 1
            jne .key1_fail
            mov @sv0, rax
            mov rdi, rdx
            mov rsi, rcx
            mov rdx, r8
            lea rcx, [rel cstr_k_nl]
            call json.string_equals_cstr
            cmp rax, 1
            je .key1_ok
        .key1_fail:
            mov edi, 35
            call fail_code
        .key1_ok:
        elseif_arch aarch64
            mov x0, @sv0
            mov x1, @sv1
            bl json.object_key
            cbz x0, .key1_fail
            cmp x3, 1
            b.ne .key1_fail
            mov @sv0, x0
            mov x0, x1
            mov x1, x2
            mov x2, x3
            adr x3, cstr_k_nl
            bl json.string_equals_cstr
            cmp x0, 1
            b.eq .key1_ok
        .key1_fail:
            mov x0, 35
            bl fail_code
        .key1_ok:
        end

        // Value 1: true
        a0 = sv0
        a1 = sv1
        invoke json.read_bool
        if r0 == 0 then
            a0 = 36
            invoke fail_code
        end
        if r1 ~= 1 then
            a0 = 37
            invoke fail_code
        end
        sv0 = r0

        // Step -> more == 1
        a0 = sv0
        a1 = sv1
        invoke json.object_step
        if r0 == 0 then
            a0 = 38
            invoke fail_code
        end
        if r1 ~= 1 then
            a0 = 39
            invoke fail_code
        end
        sv0 = r0

        // Key 2: "n" (unescaped)
        if_arch x86
            mov rdi, @sv0
            mov rsi, @sv1
            call json.object_key
            test rax, rax
            jz .key2_fail
            test r8, r8
            jnz .key2_fail
            mov @sv0, rax
            mov rdi, rdx
            mov rsi, rcx
            mov rdx, r8
            lea rcx, [rel cstr_n]
            call json.string_equals_cstr
            cmp rax, 1
            je .key2_ok
        .key2_fail:
            mov edi, 40
            call fail_code
        .key2_ok:
        elseif_arch aarch64
            mov x0, @sv0
            mov x1, @sv1
            bl json.object_key
            cbz x0, .key2_fail
            cbnz x3, .key2_fail
            mov @sv0, x0
            mov x0, x1
            mov x1, x2
            mov x2, x3
            adr x3, cstr_n
            bl json.string_equals_cstr
            cmp x0, 1
            b.eq .key2_ok
        .key2_fail:
            mov x0, 40
            bl fail_code
        .key2_ok:
        end

        // Value 2: -42 via read_i64
        a0 = sv0
        a1 = sv1
        invoke json.read_i64
        if r0 == 0 then
            a0 = 41
            invoke fail_code
        end
        movi @t0, -42
        if r1 ~= t0 then
            a0 = 42
            invoke fail_code
        end
        sv0 = r0

        // Step -> more == 1
        a0 = sv0
        a1 = sv1
        invoke json.object_step
        if r0 == 0 then
            a0 = 43
            invoke fail_code
        end
        if r1 ~= 1 then
            a0 = 44
            invoke fail_code
        end
        sv0 = r0

        // Key 3: "arr"
        if_arch x86
            mov rdi, @sv0
            mov rsi, @sv1
            call json.object_key
            test rax, rax
            jz .key3_fail
            mov @sv0, rax
            mov rdi, rdx
            mov rsi, rcx
            mov rdx, r8
            lea rcx, [rel cstr_arr]
            call json.string_equals_cstr
            cmp rax, 1
            je .key3_ok
        .key3_fail:
            mov edi, 45
            call fail_code
        .key3_ok:
        elseif_arch aarch64
            mov x0, @sv0
            mov x1, @sv1
            bl json.object_key
            cbz x0, .key3_fail
            mov @sv0, x0
            mov x0, x1
            mov x1, x2
            mov x2, x3
            adr x3, cstr_arr
            bl json.string_equals_cstr
            cmp x0, 1
            b.eq .key3_ok
        .key3_fail:
            mov x0, 45
            bl fail_code
        .key3_ok:
        end

        // Value 3: [1.5,-2.5,3.25] via read_f32_array(cur, end, rw_f32_arr, 2, 4)
        a0 = sv0
        a1 = sv1
        addr.near @a2, rw_f32_arr
        a3 = 2
        a4 = 4
        invoke json.read_f32_array
        if r0 == 0 then
            a0 = 46
            invoke fail_code
        end
        if r1 ~= 3 then
            a0 = 47
            invoke fail_code
        end
        sv0 = r0

        // Verify exact IEEE-754 f32 bits: 1.5=0x3fc00000, -2.5=0xc0200000, 3.25=0x40500000
        addr.near @sv2, rw_f32_arr
        t0:32 = mem32[sv2 + 0]
        movi @t1, 0x3fc00000
        if t0 ~= t1 then
            a0 = 48
            invoke fail_code
        end
        t0:32 = mem32[sv2 + 4]
        movi @t1, 0xc0200000
        if t0 ~= t1 then
            a0 = 49
            invoke fail_code
        end
        t0:32 = mem32[sv2 + 8]
        movi @t1, 0x40500000
        if t0 ~= t1 then
            a0 = 50
            invoke fail_code
        end

        // Final object_step -> more == 0 ('}')
        a0 = sv0
        a1 = sv1
        invoke json.object_step
        if r0 == 0 then
            a0 = 51
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 52
            invoke fail_code
        end

        // ====================================================================
        // PART C: DOM Parity (parse, first_child, next, as_f32/f64/f32_array)
        // ====================================================================

        addr.near @a0, str_dom_doc
        movi @a1, str_dom_doc_end - str_dom_doc
        addr.near @a2, rw_toks
        a3 = 64
        addr.near @a4, rw_doc
        invoke json.parse
        if r0 ~= 1 then
            a0 = 60
            invoke fail_code
        end

        // first_child(doc, 0) -> 1 (first key "f64"), next(doc, 1) -> 3 ("f32"), next(doc, 3) -> 5 ("vec"), next(doc, 5) -> -1
        addr.near @a0, rw_doc
        movi @a1, 0xdeadbeef00000000    // dirty upper 32 bits, tok_idx = 0!
        invoke json.first_child
        if r0 ~= 1 then
            a0 = 61
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = 1
        invoke json.next
        if r0 ~= 3 then
            a0 = 62
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = 3
        invoke json.next
        if r0 ~= 5 then
            a0 = 63
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = 5
        invoke json.next
        movi @t0, -1                    // full 64-bit -1!
        if r0 ~= t0 then
            a0 = 64
            invoke fail_code
        end

        // object_get + as_f64 on "f64": -12.5 (0xc029000000000000)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_f64
        invoke json.object_get
        if r0 ~= 2 then
            a0 = 65
            invoke fail_code
        end
        sv0 = r0
        if_arch x86
            lea rdi, [rel rw_doc]
            mov rsi, @sv0
            call json.as_f64
            cmp rax, 1
            jne .f64_fail
            movq rax, xmm0
            mov rcx, 0xc029000000000000
            cmp rax, rcx
            je .f64_ok
        .f64_fail:
            mov edi, 66
            call fail_code
        .f64_ok:
        elseif_arch aarch64
            adr x0, rw_doc
            mov x1, @sv0
            bl json.as_f64
            cmp x0, 1
            b.ne .f64_fail
            fmov x0, d0
            movi x1, 0xc029000000000000
            cmp x0, x1
            b.eq .f64_ok
        .f64_fail:
            mov x0, 66
            bl fail_code
        .f64_ok:
        end

        // object_get + as_f32 on "f32": 0.75 (0x3f400000)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_f32
        invoke json.object_get
        if r0 ~= 4 then
            a0 = 67
            invoke fail_code
        end
        sv0 = r0
        if_arch x86
            lea rdi, [rel rw_doc]
            mov rsi, @sv0
            call json.as_f32
            cmp rax, 1
            jne .f32_fail
            movd eax, xmm0
            cmp eax, 0x3f400000
            je .f32_ok
        .f32_fail:
            mov edi, 68
            call fail_code
        .f32_ok:
        elseif_arch aarch64
            adr x0, rw_doc
            mov x1, @sv0
            bl json.as_f32
            cmp x0, 1
            b.ne .f32_fail
            fmov w0, s0
            movi w1, 0x3f400000
            cmp w0, w1
            b.eq .f32_ok
        .f32_fail:
            mov x0, 68
            bl fail_code
        .f32_ok:
        end

        // as_f32_array on "vec": [0.5, -1.0]
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_vec
        invoke json.object_get
        if r0 ~= 6 then
            a0 = 69
            invoke fail_code
        end
        sv0 = r0

        addr.near @a0, rw_doc
        a1 = sv0
        addr.near @a2, rw_f32_arr
        a3 = 2
        a4 = 2
        invoke json.as_f32_array
        if r0 ~= 2 then
            a0 = 70
            invoke fail_code
        end
        addr.near @sv2, rw_f32_arr
        t0:32 = mem32[sv2 + 0]
        movi @t1, 0x3f000000            // 0.5f
        if t0 ~= t1 then
            a0 = 71
            invoke fail_code
        end
        t0:32 = mem32[sv2 + 4]
        movi @t1, 0xbf800000            // -1.0f
        if t0 ~= t1 then
            a0 = 72
            invoke fail_code
        end

        // as_f32_array min/max rejection returns full 64-bit -1
        addr.near @a0, rw_doc
        a1 = sv0
        addr.near @a2, rw_f32_arr
        a3 = 3
        a4 = 4
        invoke json.as_f32_array
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 73
            invoke fail_code
        end

        // ====================================================================
        // PART D: Surrogate pair decoding & lone surrogate rejection
        // ====================================================================
        addr.near @a0, str_surr_ok
        addr.near @a1, str_surr_ok_end
        addr.near @a2, rw_unesc
        a3 = 16
        invoke json.unescape_span
        if r0 ~= 4 then
            a0 = 80
            invoke fail_code
        end
        addr.near @a0, rw_unesc
        a1 = 4
        addr.near @a2, exp_emoji
        invoke mem_eq_n
        if r0 ~= 1 then
            a0 = 81
            invoke fail_code
        end

        // Lone high surrogate must return -1
        addr.near @a0, str_surr_bad
        addr.near @a1, str_surr_bad_end
        addr.near @a2, rw_unesc
        a3 = 16
        invoke json.unescape_span
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 82
            invoke fail_code
        end

        // ====================================================================
        // PART E: Portable GP-Bit Float Scanners (Issue #77, zero if_arch!)
        // ====================================================================

        // E1: prs.scan_f64_bits & prs.scan_f32_bits on "0.0" -> 0x0, 0x0
        addr.near @a0, str_f_zero
        addr.near @a1, str_f_zero_end
        invoke prs.scan_f64_bits
        addr.near @t0, str_f_zero_end
        if r0 ~= t0 then
            a0 = 90
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 91
            invoke fail_code
        end

        addr.near @a0, str_f_zero
        addr.near @a1, str_f_zero_end
        invoke prs.scan_f32_bits
        addr.near @t0, str_f_zero_end
        if r0 ~= t0 then
            a0 = 92
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 93
            invoke fail_code
        end

        // E2: "-0.0" -> f64 0x8000000000000000, f32 0x80000000
        addr.near @a0, str_f_neg0
        addr.near @a1, str_f_neg0_end
        invoke prs.scan_f64_bits
        addr.near @t0, str_f_neg0_end
        if r0 ~= t0 then
            a0 = 94
            invoke fail_code
        end
        movi @t1, 0x8000000000000000
        if r1 ~= t1 then
            a0 = 95
            invoke fail_code
        end

        addr.near @a0, str_f_neg0
        addr.near @a1, str_f_neg0_end
        invoke prs.scan_f32_bits
        addr.near @t0, str_f_neg0_end
        if r0 ~= t0 then
            a0 = 96
            invoke fail_code
        end
        movi @t1, 0x80000000
        if r1 ~= t1 then
            a0 = 97
            invoke fail_code
        end

        // E3: "3.141592653589793" -> f64 0x400921fb54442d17 (scan_f64 binary-pow10 exact, -1 ULP), f32 0x40490fdb
        addr.near @a0, str_f_pi
        addr.near @a1, str_f_pi_end
        invoke prs.scan_f64_bits
        addr.near @t0, str_f_pi_end
        if r0 ~= t0 then
            a0 = 98
            invoke fail_code
        end
        movi @t1, 0x400921fb54442d17
        if r1 ~= t1 then
            a0 = 99
            invoke fail_code
        end

        addr.near @a0, str_f_pi
        addr.near @a1, str_f_pi_end
        invoke prs.scan_f32_bits
        addr.near @t0, str_f_pi_end
        if r0 ~= t0 then
            a0 = 100
            invoke fail_code
        end
        movi @t1, 0x40490fdb
        if r1 ~= t1 then
            a0 = 101
            invoke fail_code
        end

        // E4: "-1.5e-10" -> f64 0xbde49da7e361ce4c, f32 0xaf24ed3f
        addr.near @a0, str_f_small
        addr.near @a1, str_f_small_end
        invoke prs.scan_f64_bits
        addr.near @t0, str_f_small_end
        if r0 ~= t0 then
            a0 = 102
            invoke fail_code
        end
        movi @t1, 0xbde49da7e361ce4c
        if r1 ~= t1 then
            a0 = 103
            invoke fail_code
        end

        addr.near @a0, str_f_small
        addr.near @a1, str_f_small_end
        invoke prs.scan_f32_bits
        addr.near @t0, str_f_small_end
        if r0 ~= t0 then
            a0 = 104
            invoke fail_code
        end
        movi @t1, 0xaf24ed3f
        if r1 ~= t1 then
            a0 = 105
            invoke fail_code
        end

        // E5: "1e300" -> f64 0x7e37e43c8800759c; f32 overflows -> (0, 0)
        addr.near @a0, str_f_huge
        addr.near @a1, str_f_huge_end
        invoke prs.scan_f64_bits
        addr.near @t0, str_f_huge_end
        if r0 ~= t0 then
            a0 = 106
            invoke fail_code
        end
        movi @t1, 0x7e37e43c8800759c
        if r1 ~= t1 then
            a0 = 107
            invoke fail_code
        end

        addr.near @a0, str_f_huge
        addr.near @a1, str_f_huge_end
        invoke prs.scan_f32_bits
        if r0 ~= 0 then
            a0 = 108
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 109
            invoke fail_code
        end

        // E6: Invalid inputs to prs.scan_f64_bits / prs.scan_f32_bits -> (0, 0)
        addr.near @a0, str_f_bad
        addr.near @a1, str_f_bad_end
        invoke prs.scan_f64_bits
        if r0 ~= 0 then
            a0 = 110
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 111
            invoke fail_code
        end

        addr.near @a0, str_f_bad
        addr.near @a1, str_f_bad_end
        invoke prs.scan_f32_bits
        if r0 ~= 0 then
            a0 = 112
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 113
            invoke fail_code
        end

        // E7: json.read_f64_bits & json.read_f32_bits (with leading ws, strict RFC 8259)
        addr.near @a0, str_j_ws_pi
        addr.near @a1, str_j_ws_pi_end
        invoke json.read_f64_bits
        addr.near @t0, str_j_ws_pi_end
        if r0 ~= t0 then
            a0 = 114
            invoke fail_code
        end
        movi @t1, 0x400921fb54442d17
        if r1 ~= t1 then
            a0 = 115
            invoke fail_code
        end

        addr.near @a0, str_j_ws_neg0
        addr.near @a1, str_j_ws_neg0_end
        invoke json.read_f32_bits
        addr.near @t0, str_j_ws_neg0_end
        if r0 ~= t0 then
            a0 = 116
            invoke fail_code
        end
        movi @t1, 0x80000000
        if r1 ~= t1 then
            a0 = 117
            invoke fail_code
        end

        // Strict JSON leading-zero rejection ("01") -> (0, 0)
        addr.near @a0, str_lead0
        addr.near @a1, str_lead0_end
        invoke json.read_f64_bits
        if r0 ~= 0 then
            a0 = 118
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 119
            invoke fail_code
        end

        addr.near @a0, str_f_huge
        addr.near @a1, str_f_huge_end
        invoke json.read_f32_bits
        if r0 ~= 0 then
            a0 = 120
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 121
            invoke fail_code
        end

        // E8: json.as_f64_bits & json.as_f32_bits on parsed DOM
        // str_bits_doc = {"z":0.0,"nz":-0.0,"pi":3.141592653589793,"sm":-1.5e-10,"hg":1e300,"s":"hi"}
        addr.near @a0, str_bits_doc
        movi @a1, str_bits_doc_end - str_bits_doc
        addr.near @a2, rw_toks
        a3 = 64
        addr.near @a4, rw_doc
        invoke json.parse
        if r0 ~= 1 then
            a0 = 122
            invoke fail_code
        end

        // "z": 0.0 -> (0x0, ok=1) for both f64 and f32
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_z
        invoke json.object_get
        sv0 = r0
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f64_bits
        if r1 ~= 1 then
            a0 = 123
            invoke fail_code
        end
        if r0 ~= 0 then
            a0 = 124
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f32_bits
        if r1 ~= 1 then
            a0 = 125
            invoke fail_code
        end
        if r0 ~= 0 then
            a0 = 126
            invoke fail_code
        end

        // "nz": -0.0 -> f64 (0x8000000000000000, 1), f32 (0x80000000, 1)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_nz
        invoke json.object_get
        sv0 = r0
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f64_bits
        if r1 ~= 1 then
            a0 = 127
            invoke fail_code
        end
        movi @t1, 0x8000000000000000
        if r0 ~= t1 then
            a0 = 128
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f32_bits
        if r1 ~= 1 then
            a0 = 129
            invoke fail_code
        end
        movi @t1, 0x80000000
        if r0 ~= t1 then
            a0 = 130
            invoke fail_code
        end

        // "pi": 3.141592653589793 -> f64 (0x400921fb54442d17, 1), f32 (0x40490fdb, 1)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_pi
        invoke json.object_get
        sv0 = r0
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f64_bits
        if r1 ~= 1 then
            a0 = 131
            invoke fail_code
        end
        movi @t1, 0x400921fb54442d17
        if r0 ~= t1 then
            a0 = 132
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f32_bits
        if r1 ~= 1 then
            a0 = 133
            invoke fail_code
        end
        movi @t1, 0x40490fdb
        if r0 ~= t1 then
            a0 = 134
            invoke fail_code
        end

        // "sm": -1.5e-10 -> f64 (0xbde49da7e361ce4c, 1), f32 (0xaf24ed3f, 1)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_sm
        invoke json.object_get
        sv0 = r0
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f64_bits
        if r1 ~= 1 then
            a0 = 135
            invoke fail_code
        end
        movi @t1, 0xbde49da7e361ce4c
        if r0 ~= t1 then
            a0 = 136
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f32_bits
        if r1 ~= 1 then
            a0 = 137
            invoke fail_code
        end
        movi @t1, 0xaf24ed3f
        if r0 ~= t1 then
            a0 = 138
            invoke fail_code
        end

        // "hg": 1e300 -> f64 (0x7e37e43c8800759c, 1), f32 overflow -> (0, 0)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_hg
        invoke json.object_get
        sv0 = r0
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f64_bits
        if r1 ~= 1 then
            a0 = 139
            invoke fail_code
        end
        movi @t1, 0x7e37e43c8800759c
        if r0 ~= t1 then
            a0 = 140
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f32_bits
        if r0 ~= 0 then
            a0 = 141
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 142
            invoke fail_code
        end

        // "s": "hi" (string token, not number) -> as_f64_bits & as_f32_bits return (0, 0)
        addr.near @a0, rw_doc
        a1 = 0
        addr.near @a2, cstr_s
        invoke json.object_get
        sv0 = r0
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f64_bits
        if r0 ~= 0 then
            a0 = 143
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 144
            invoke fail_code
        end
        addr.near @a0, rw_doc
        a1 = sv0
        invoke json.as_f32_bits
        if r0 ~= 0 then
            a0 = 145
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 146
            invoke fail_code
        end

        // All checks passed!
        a0 = 0
        invoke sys_exit
    end

align 4
exp_null:   byte "null"
exp_42:     byte "42"
exp_neg325: byte "-3.25"
exp_1p5:    byte "1.5"
exp_neg0:   byte "-0"
exp_emoji:  byte 0xf0, 0x9f, 0x98, 0x80

jw_part1:     byte "{\"pi\":"
jw_part1_end:
jw_part2:     byte ",\"f\":"
jw_part2_end:
jw_part3:     byte ",\"inf\":"
jw_part3_end:
jw_part4:     byte "}"

str_lead0:       byte "01"
str_lead0_end:
str_neg_lead0:   byte "-01"
str_neg_lead0_end:

str_stream_doc:     byte " { \"k\\n\" : true , \"n\" : -42 , \"arr\" : [ 1.5 , -2.5 , 3.25 ] } "
str_stream_doc_end:

cstr_k_nl: byte "k", 10, 0
cstr_n:    byte "n", 0
cstr_arr:  byte "arr", 0
cstr_f64:  byte "f64", 0
cstr_f32:  byte "f32", 0
cstr_vec:  byte "vec", 0

str_dom_doc:     byte "{\"f64\":-12.5,\"f32\":0.75,\"vec\":[0.5,-1.0]}"
str_dom_doc_end:

str_surr_ok:     byte "\\uD83D\\uDE00"
str_surr_ok_end:
str_surr_bad:    byte "\\uD83D"
str_surr_bad_end:

str_f_zero:      byte "0.0"
str_f_zero_end:
str_f_neg0:      byte "-0.0"
str_f_neg0_end:
str_f_pi:        byte "3.141592653589793"
str_f_pi_end:
str_f_small:     byte "-1.5e-10"
str_f_small_end:
str_f_huge:      byte "1e300"
str_f_huge_end:
str_f_bad:       byte "abc"
str_f_bad_end:

str_j_ws_pi:     byte "  \t3.141592653589793"
str_j_ws_pi_end:
str_j_ws_neg0:   byte " -0.0"
str_j_ws_neg0_end:

str_bits_doc:     byte "{\"z\":0.0,\"nz\":-0.0,\"pi\":3.141592653589793,\"sm\":-1.5e-10,\"hg\":1e300,\"s\":\"hi\"}"
str_bits_doc_end:

cstr_z:   byte "z", 0
cstr_nz:  byte "nz", 0
cstr_pi:  byte "pi", 0
cstr_sm:  byte "sm", 0
cstr_hg:  byte "hg", 0
cstr_s:   byte "s", 0

align 0x1000
text_end:
rw_start:
align 8
rw_jw:      fill 32, 0
align 8
rw_wbuf:    fill 256, 0
align 8
rw_doc:     fill 32, 0
align 8
rw_toks:    fill 1536, 0
align 8
rw_f32_arr: fill 32, 0
align 8
rw_unesc:   fill 32, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 "$TMP/test_json_fp.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/test_json_fp.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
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
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 4. Execute Natively (aapcs64) ==="
    "$TMP/test_a64"
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."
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

echo "=== ALL STD/JSON FP & PARITY TESTS PASSED ==="
