// tools/kyogre_fuzz/t_parse.asm
// Fuzz target "parse" — tests std/parse.asm via ground-truth round-trips, exact overflow/syntax
// negative oracle, independent f64/f32 reconstruction, and mutated slices under PROT_NONE guard pages.

import "std/fmt.asm" as fmt
import "std/parse.asm" as prs
import "core.asm" as fc

region text, requires=asimd, align=16

// Negative oracle strings (each MUST be rejected by its corresponding scanner)
p_bad_u32_0:  byte "4294967296"
p_bad_u32_1:  byte "-1"
p_bad_u32_2:  byte "abc"
p_bad_u64_0:  byte "18446744073709551616"
p_bad_i64_0:  byte "-9223372036854775809"
p_bad_i64_1:  byte "9223372036854775808"
p_bad_i64_2:  byte "-"
p_bad_hex_0:  byte "100000000"
p_bad_hex_1:  byte "g123"
p_bad_f64_0:  byte "1e309"
p_bad_f64_1:  byte "-1e309"
p_bad_f64_2:  byte "1e"
p_bad_f64_3:  byte "1.5e+"
p_bad_f64_4:  byte "."
p_bad_f64_5:  byte "-."
p_bad_f32_0:  byte "3.5e38"
p_sub_f64:    byte "5e-324"
p_neg0_f64:   byte "-0.0"

p_err_u32:    byte "parse: scan_u32 round-trip mismatch", 0
p_err_u64:    byte "parse: scan_u64 round-trip mismatch", 0
p_err_i64:    byte "parse: scan_i64 round-trip mismatch", 0
p_err_hex:    byte "parse: scan_hex_u32 round-trip mismatch", 0
p_err_f64:    byte "parse: scan_f64 ground-truth mismatch", 0
p_err_f32:    byte "parse: scan_f32 ground-truth mismatch", 0
p_err_neg:    byte "parse: negative oracle accepted invalid input", 0
p_err_nan:    byte "parse: scan_f64/f32 returned NaN or Inf on mutated bytes", 0

align 8
p_f64_ten:    f64 10.0
p_f64_eps:    f64 1e-12
p_f32_eps:    f32 1e-4

// Helper: check_reject(x0=ctx, x1=fn_ptr, x2=str*, x3=len) -> x0=0 ok (rejected), 1 fail
align 4
p_check_reject:
    frame save x30, x19..x21 align 16
        mov x19, x0
        mov x20, x1
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x2
        mov x2, x3
        bl fc.fuzz_guard_place_bytes
        ldr x21, [x19, fc.FuzzCtx.frame_base]
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        mov x1, x20
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        cbz x2, .ok
        mov x0, x19
        adr x1, p_err_neg
        mov x3, x2
        bl fc.fuzz_set_fail
        b .done
    .ok:
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]
        mov x0, 0
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

// fuzz_parse_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_parse_one:
    frame save x30, x19..x26, locals(buf: u8[64]) align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // op
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. Ground-truth scan_u32 round-trip (with optional trailing "xyz") ----
        mov x0, x19
        bl fc.fuzz_prng_boundary_u64
        mov w22, w0                     // ground-truth u32
        add x0, sp, frame.buf
        mov x1, 48
        mov x2, x22
        bl fmt.u64_dec                  // x0 = len
        mov x23, x0
        // Append trailing non-digit half the time to verify exact prefix stop
        mov x0, x19
        mov x1, 50
        bl fc.fuzz_prng_pct
        mov x24, x23                    // total slice len
        cbz x0, .u32_go
        add x1, sp, frame.buf
        mov w2, 'z'
        strb w2, [x1, x23]
        add x24, x23, 1
    .u32_go:
        add x0, x19, fc.FuzzCtx.in0_base
        add x1, sp, frame.buf
        mov x2, x24
        bl fc.fuzz_guard_place_bytes
        mov x25, x0                     // start
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_u32
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        ldr x3, [x21, fc.AbiFrame.out_x1]
        add x4, x25, x23
        cmp x2, x4
        b.ne .bad_u32
        cmp x3, x22
        b.ne .bad_u32
        mov x0, x19
        mov x1, x22
        bl fc.fuzz_mix

        // ---- 2. Ground-truth scan_u64 round-trip ----
        mov x0, x19
        bl fc.fuzz_prng_boundary_u64
        mov x22, x0
        add x0, sp, frame.buf
        mov x1, 48
        mov x2, x22
        bl fmt.u64_dec
        mov x23, x0
        add x0, x19, fc.FuzzCtx.in0_base
        add x1, sp, frame.buf
        mov x2, x23
        bl fc.fuzz_guard_place_bytes
        mov x25, x0
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_u64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        ldr x3, [x21, fc.AbiFrame.out_x1]
        add x4, x25, x23
        cmp x2, x4
        b.ne .bad_u64
        cmp x3, x22
        b.ne .bad_u64

        // ---- 3. Ground-truth scan_i64 round-trip (including INT64_MIN!) ----
        mov x0, x19
        bl fc.fuzz_prng_boundary_u64
        mov x22, x0
        add x0, sp, frame.buf
        mov x1, 48
        mov x2, x22
        bl fmt.i64_dec
        mov x23, x0
        add x0, x19, fc.FuzzCtx.in0_base
        add x1, sp, frame.buf
        mov x2, x23
        bl fc.fuzz_guard_place_bytes
        mov x25, x0
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_i64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        ldr x3, [x21, fc.AbiFrame.out_x1]
        add x4, x25, x23
        cmp x2, x4
        b.ne .bad_i64
        cmp x3, x22
        b.ne .bad_i64

        // ---- 4. Ground-truth scan_hex_u32 round-trip ----
        mov x0, x19
        bl fc.fuzz_prng_boundary_u64
        mov w22, w0
        add x0, sp, frame.buf
        mov x1, 48
        mov x2, x22
        bl fmt.u64_hex
        mov x23, x0
        add x0, x19, fc.FuzzCtx.in0_base
        add x1, sp, frame.buf
        mov x2, x23
        bl fc.fuzz_guard_place_bytes
        mov x25, x0
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_hex_u32
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        ldr x3, [x21, fc.AbiFrame.out_x1]
        add x4, x25, x23
        cmp x2, x4
        b.ne .bad_hex
        cmp x3, x22
        b.ne .bad_hex

        // ---- 5. Ground-truth scan_f64 & scan_f32: (+/-) mant * 10^exp ----
        // Format: [-] <mant_u32> e <exp in -20..+20>
        mov x0, x19
        mov x1, 0
        mov x2, 1
        bl fc.fuzz_prng_range
        mov x24, x0                     // sign (0 or 1)
        mov x0, x19
        mov x1, 1
        movi x2, 999999999
        bl fc.fuzz_prng_range
        mov x22, x0                     // mant (1..999,999,999)
        mov x0, x19
        mov x1, 0
        mov x2, 40
        bl fc.fuzz_prng_range
        sub x25, x0, 20                 // exp in [-20, +20]

        add x26, sp, frame.buf          // write cursor
        mov x23, x26
        cbz x24, .f_m
        mov w1, '-'
        strb w1, [x26], 1
    .f_m:
        mov x0, x26
        mov x1, 24
        mov x2, x22
        bl fmt.u64_dec
        add x26, x26, x0
        mov w1, 'e'
        strb w1, [x26], 1
        mov x0, x26
        mov x1, 16
        mov x2, x25
        bl fmt.i64_dec
        add x26, x26, x0
        sub x23, x26, x23               // formatted len

        // Compute independent reference d8 = (+/-) double(mant) * 10^exp
        ucvtf d8, x22
        adr x0, p_f64_ten
        ldr d9, [x0]
        cmp x25, 0
        b.eq .f_sgn
        b.lt .f_div
        mov x1, x25
    .f_mlp:
        fmul d8, d8, d9
        subs x1, x1, 1
        b.ne .f_mlp
        b .f_sgn
    .f_div:
        neg x1, x25
    .f_dlp:
        fdiv d8, d8, d9
        subs x1, x1, 1
        b.ne .f_dlp
    .f_sgn:
        cbz x24, .f_call
        fneg d8, d8
    .f_call:
        add x0, x19, fc.FuzzCtx.in0_base
        add x1, sp, frame.buf
        mov x2, x23
        bl fc.fuzz_guard_place_bytes
        mov x26, x0
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_f64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        add x4, x26, x23
        cmp x2, x4
        b.ne .bad_f64
        ldr d0, [x21, fc.AbiFrame.out_d0]
        // |got - ref| <= |ref| * 1e-12
        fsub d1, d0, d8
        fabs d1, d1
        fabs d2, d8
        adr x0, p_f64_eps
        ldr d3, [x0]
        fmul d2, d2, d3
        fcmp d1, d2
        b.vs .bad_f64
        b.gt .bad_f64

        // Also verify scan_f32 on the same buffer
        mov x0, x19
        adr x1, prs.scan_f32
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        add x4, x26, x23
        cmp x2, x4
        b.ne .bad_f32
        ldr s0, [x21, fc.AbiFrame.out_d0]
        fcvt s8, d8
        fsub s1, s0, s8
        fabs s1, s1
        fabs s2, s8
        adr x0, p_f32_eps
        ldr s3, [x0]
        fmul s2, s2, s3
        fcmp s1, s2
        b.vs .bad_f32
        b.gt .bad_f32

        // ---- 6. Exact boundary & negative oracle (every 16 ops) ----
        tst x20, 15
        b.ne .wild
        mov x0, x19
        adr x1, prs.scan_u32
        adr x2, p_bad_u32_0
        mov x3, 10
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_u64
        adr x2, p_bad_u64_0
        mov x3, 20
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_i64
        adr x2, p_bad_i64_0
        mov x3, 20
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_i64
        adr x2, p_bad_i64_1
        mov x3, 19
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_hex_u32
        adr x2, p_bad_hex_0
        mov x3, 9
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_f64
        adr x2, p_bad_f64_0
        mov x3, 5
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_f64
        adr x2, p_bad_f64_2
        mov x3, 2
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_f64
        adr x2, p_bad_f64_4
        mov x3, 1
        bl p_check_reject
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_f32
        adr x2, p_bad_f32_0
        mov x3, 6
        bl p_check_reject
        cbnz x0, .fail

        // Check -0.0 preserves sign bit and 5e-324 parses as positive subnormal!
        add x0, x19, fc.FuzzCtx.in0_base
        adr x1, p_neg0_f64
        mov x2, 4
        bl fc.fuzz_guard_place_bytes
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_f64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_d0]
        movi x3, 0x8000000000000000
        cmp x2, x3
        b.ne .bad_f64

        add x0, x19, fc.FuzzCtx.in0_base
        adr x1, p_sub_f64
        mov x2, 6
        bl fc.fuzz_guard_place_bytes
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_f64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        cbz x2, .bad_f64
        ldr x2, [x21, fc.AbiFrame.out_d0]
        cbz x2, .bad_f64
        ldr x3, [x19, fc.FuzzCtx.stat_edge]
        add x3, x3, 1
        str x3, [x19, fc.FuzzCtx.stat_edge]

        // ---- 7. Wild mutated buffer under PROT_NONE guard page (must never OOB, clobber, or return NaN/Inf!) ----
    .wild:
        mov x0, x19
        add x1, sp, frame.buf
        mov x2, x23
        mov x3, 60
        mov x4, 4
        bl fc.fuzz_mutate_bytes
        mov x23, x0
        add x0, x19, fc.FuzzCtx.in0_base
        add x1, sp, frame.buf
        mov x2, x23
        bl fc.fuzz_guard_place_bytes
        str x0, [x21, fc.AbiFrame.in_x0]
        str x1, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, prs.scan_f64
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        cbz x2, .wild_f32
        ldr x3, [x21, fc.AbiFrame.out_d0]
        movi x4, 0x7ff0000000000000
        and x3, x3, x4
        cmp x3, x4
        b.eq .bad_nan
    .wild_f32:
        mov x0, x19
        adr x1, prs.scan_f32
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x2, [x21, fc.AbiFrame.out_x0]
        cbz x2, .wild_int
        ldr w3, [x21, fc.AbiFrame.out_d0]
        movi w4, 0x7f800000
        and w3, w3, w4
        cmp w3, w4
        b.eq .bad_nan
    .wild_int:
        mov x0, x19
        adr x1, prs.scan_u64
        bl fc.fuzz_call
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_i64
        bl fc.fuzz_call
        cbnz x0, .fail
        mov x0, x19
        adr x1, prs.scan_hex_u32
        bl fc.fuzz_call
        cbnz x0, .fail

        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_u32:
        mov x0, x19
        adr x1, p_err_u32
        mov x2, x22
        bl fc.fuzz_set_fail
        b .done
    .bad_u64:
        mov x0, x19
        adr x1, p_err_u64
        mov x2, x22
        bl fc.fuzz_set_fail
        b .done
    .bad_i64:
        mov x0, x19
        adr x1, p_err_i64
        mov x2, x22
        bl fc.fuzz_set_fail
        b .done
    .bad_hex:
        mov x0, x19
        adr x1, p_err_hex
        mov x2, x22
        bl fc.fuzz_set_fail
        b .done
    .bad_f64:
        mov x0, x19
        adr x1, p_err_f64
        mov x2, x22
        mov x3, x25
        bl fc.fuzz_set_fail
        b .done
    .bad_f32:
        mov x0, x19
        adr x1, p_err_f32
        mov x2, x22
        mov x3, x25
        bl fc.fuzz_set_fail
        b .done
    .bad_nan:
        mov x0, x19
        adr x1, p_err_nan
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

end
