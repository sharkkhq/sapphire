// tools/sapphire_fuzz/t_parse.asm
// Fuzz target "parse" — tests std/parse.hydro via ground-truth round-trips, exact overflow/syntax
// negative oracle, independent f64/f32 reconstruction, and mutated slices under PROT_NONE guard pages.

import "std/fmt.hydro" as fmt
import "std/parse.hydro" as prs
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

// Negative oracle strings (each MUST be rejected by its corresponding scanner)
bad_u32_0:  byte "4294967296"
bad_u32_1:  byte "-1"
bad_u32_2:  byte "abc"
bad_u64_0:  byte "18446744073709551616"
bad_i64_0:  byte "-9223372036854775809"
bad_i64_1:  byte "9223372036854775808"
bad_i64_2:  byte "-"
bad_hex_0:  byte "100000000"
bad_hex_1:  byte "g123"
bad_f64_0:  byte "1e309"
bad_f64_1:  byte "-1e309"
bad_f64_2:  byte "1e"
bad_f64_3:  byte "1.5e+"
bad_f64_4:  byte "."
bad_f64_5:  byte "-."
bad_f32_0:  byte "3.5e38"
sub_f64:    byte "5e-324"
neg0_f64:   byte "-0.0"

err_u32:    byte "parse: scan_u32 round-trip mismatch", 0
err_u64:    byte "parse: scan_u64 round-trip mismatch", 0
err_i64:    byte "parse: scan_i64 round-trip mismatch", 0
err_hex:    byte "parse: scan_hex_u32 round-trip mismatch", 0
err_f64:    byte "parse: scan_f64 ground-truth mismatch", 0
err_f32:    byte "parse: scan_f32 ground-truth mismatch", 0
err_neg:    byte "parse: negative oracle accepted invalid input", 0
err_nan:    byte "parse: scan_f64/f32 returned NaN or Inf on mutated bytes", 0

align 8
f64_ten:    f64 10.0
f64_eps:    f64 1e-12
f64_abs:    qword 0x7fffffffffffffff
f64_sign:   qword 0x8000000000000000
f32_eps:    f32 1e-4
f32_abs:    dword 0x7fffffff

// Leaf helper: compute_ref_f64(arg0=mant_u64, arg1=exp_i64, arg2=sign_0_1) -> ret0=f64_bits
if_arch aarch64
align 4
compute_ref_f64:
    ucvtf d0, x0
    adr x3, f64_ten
    ldr d1, [x3]
    cmp x1, 0
    b.eq .sgn
    b.lt .div
.mlp:
    fmul d0, d0, d1
    subs x1, x1, 1
    b.ne .mlp
    b .sgn
.div:
    neg x1, x1
.dlp:
    fdiv d0, d0, d1
    subs x1, x1, 1
    b.ne .dlp
.sgn:
    cbz x2, .done
    fneg d0, d0
.done:
    fmov x0, d0
    ret

// check_f64_tol(arg0=got_bits, arg1=ref_bits) -> ret0=1 ok / 0 fail
align 4
check_f64_tol:
    fmov d0, x0
    fmov d1, x1
    fsub d2, d0, d1
    fabs d2, d2
    fabs d3, d1
    adr x2, f64_eps
    ldr d4, [x2]
    fmul d3, d3, d4
    fcmp d2, d3
    b.vs .bad
    b.gt .bad
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

// check_f32_tol(arg0=got_bits, arg1=ref_f64_bits) -> ret0=1 ok / 0 fail
align 4
check_f32_tol:
    fmov s0, w0
    fmov d1, x1
    fcvt s1, d1
    fsub s2, s0, s1
    fabs s2, s2
    fabs s3, s1
    adr x2, f32_eps
    ldr s4, [x2]
    fmul s3, s3, s4
    fcmp s2, s3
    b.vs .bad
    b.gt .bad
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

elseif_arch x86_64
align 16
compute_ref_f64:
    cvtsi2sd xmm0, rdi                  // mant is in [1..999,999,999], fits positive i64
    movsd xmm1, qword [rel f64_ten]
    test rsi, rsi
    jz .sgn
    js .div
    mov rcx, rsi
.mlp:
    mulsd xmm0, xmm1
    dec rcx
    jnz .mlp
    jmp .sgn
.div:
    mov rcx, rsi
    neg rcx
.dlp:
    divsd xmm0, xmm1
    dec rcx
    jnz .dlp
.sgn:
    test rdx, rdx
    jz .done
    movq rax, xmm0
    mov rcx, 0x8000000000000000
    xor rax, rcx
    ret
.done:
    movq rax, xmm0
    ret

align 16
check_f64_tol:
    movq xmm0, rdi
    movq xmm1, rsi
    movapd xmm2, xmm0
    subsd xmm2, xmm1
    movq xmm4, qword [rel f64_abs]
    andpd xmm2, xmm4                    // |got - ref|
    movapd xmm3, xmm1
    andpd xmm3, xmm4                    // |ref|
    mulsd xmm3, qword [rel f64_eps]     // |ref| * 1e-12
    ucomisd xmm2, xmm3
    jp .bad
    ja .bad
    mov eax, 1
    ret
.bad:
    xor eax, eax
    ret

align 16
check_f32_tol:
    movd xmm0, edi
    movq xmm1, rsi
    cvtsd2ss xmm1, xmm1
    movaps xmm2, xmm0
    subss xmm2, xmm1
    movd xmm4, dword [rel f32_abs]
    andps xmm2, xmm4                    // |got - ref|
    movaps xmm3, xmm1
    andps xmm3, xmm4                    // |ref|
    mulss xmm3, dword [rel f32_eps]     // |ref| * 1e-4
    ucomiss xmm2, xmm3
    jp .bad
    ja .bad
    mov eax, 1
    ret
.bad:
    xor eax, eax
    ret
end

// Helper: check_reject(arg0=ctx, arg1=fn_ptr, arg2=str*, arg3=len) -> ret0=0 ok (rejected), 1 fail
align 4
check_reject:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_ctx @ abi.s0, s_fn @ abi.s1, s_fr @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ctx = a0
            s_fn = a1
            a0 = s_ctx
            a0 += fc.FuzzCtx.in0_base
            a1 = a2
            a2 = a3
            invoke fc.guard_place_bytes
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]
            mem64[s_fr + fc.AbiFrame.in_x0] = r0
            mem64[s_fr + fc.AbiFrame.in_x1] = r1
            a0 = s_ctx
            a1 = s_fn
            invoke fc.call_target
            if r0 ~= 0 then
                r0 = 1
            else
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 == 0 then
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                    r0 = 0
                else
                    a0 = s_ctx
                    addr.near @a1, err_neg
                    a2 = 0
                    a3 = t0
                    invoke fc.set_fail
                end
            end
        end
        ret
    end

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_val @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[64], f_start: u64, f_sgn: u64, f_exp: u64, f_ref: u64, f_tot: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // ---- 1. Ground-truth scan_u32 round-trip (with optional trailing 'z') ----
                a0 = s_ctx
                invoke fc.prng_boundary_u64
                s_val = 0
                s_val:32 = r0:32
                addr_stack @a0, frame.buf
                a1 = 48
                a2 = s_val
                invoke fmt.u64_dec
                s_len = r0
                a0 = s_ctx
                a1 = 50
                invoke fc.prng_pct
                t0 = s_len
                if r0 ~= 0 then
                    addr_stack @t1, frame.buf
                    a1 = 'z'
                    mem8[t1 + s_len] = a1
                    t0 += 1
                end
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr_stack @a1, frame.buf
                a2 = t0
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_start] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = r1
                a0 = s_ctx
                addr.near @a1, prs.scan_u32
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_start]
                t1 += s_len
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_u32
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x1]
                if t0 ~= s_val then
                    a0 = s_ctx
                    addr.near @a1, err_u32
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                a0 = s_ctx
                a1 = s_val
                invoke fc.mix

                // ---- 2. Ground-truth scan_u64 round-trip ----
                a0 = s_ctx
                invoke fc.prng_boundary_u64
                s_val = r0
                addr_stack @a0, frame.buf
                a1 = 48
                a2 = s_val
                invoke fmt.u64_dec
                s_len = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr_stack @a1, frame.buf
                a2 = s_len
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_start] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = r1
                a0 = s_ctx
                addr.near @a1, prs.scan_u64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_start]
                t1 += s_len
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_u64
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x1]
                if t0 ~= s_val then
                    a0 = s_ctx
                    addr.near @a1, err_u64
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end

                // ---- 3. Ground-truth scan_i64 round-trip (including INT64_MIN!) ----
                a0 = s_ctx
                invoke fc.prng_boundary_u64
                s_val = r0
                addr_stack @a0, frame.buf
                a1 = 48
                a2 = s_val
                invoke fmt.i64_dec
                s_len = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr_stack @a1, frame.buf
                a2 = s_len
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_start] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = r1
                a0 = s_ctx
                addr.near @a1, prs.scan_i64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_start]
                t1 += s_len
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_i64
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x1]
                if t0 ~= s_val then
                    a0 = s_ctx
                    addr.near @a1, err_i64
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end

                // ---- 4. Ground-truth scan_hex_u32 round-trip ----
                a0 = s_ctx
                invoke fc.prng_boundary_u64
                s_val = 0
                s_val:32 = r0:32
                addr_stack @a0, frame.buf
                a1 = 48
                a2 = s_val
                invoke fmt.u64_hex
                s_len = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr_stack @a1, frame.buf
                a2 = s_len
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_start] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = r1
                a0 = s_ctx
                addr.near @a1, prs.scan_hex_u32
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_start]
                t1 += s_len
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_hex
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x1]
                if t0 ~= s_val then
                    a0 = s_ctx
                    addr.near @a1, err_hex
                    a2 = s_val
                    a3 = t0
                    invoke fc.set_fail
                    break
                end

                // ---- 5. Ground-truth scan_f64 & scan_f32: (+/-) mant * 10^exp ----
                a0 = s_ctx
                a1 = 0
                a2 = 1
                invoke fc.prng_range
                mem64[stack + frame.f_sgn] = r0
                a0 = s_ctx
                a1 = 1
                movi @a2, 999999999
                invoke fc.prng_range
                s_val = r0                      // mant
                a0 = s_ctx
                a1 = 0
                a2 = 40
                invoke fc.prng_range
                r0 -= 20
                mem64[stack + frame.f_exp] = r0 // exp in [-20, +20]

                addr_stack @s_len, frame.buf    // cursor
                t0 = mem64[stack + frame.f_sgn]
                if t0 ~= 0 then
                    t1 = '-'
                    mem8[s_len] = t1
                    s_len += 1
                end
                a0 = s_len
                a1 = 24
                a2 = s_val
                invoke fmt.u64_dec
                s_len += r0
                t1 = 'e'
                mem8[s_len] = t1
                s_len += 1
                a0 = s_len
                a1 = 16
                a2 = mem64[stack + frame.f_exp]
                invoke fmt.i64_dec
                s_len += r0
                addr_stack @t0, frame.buf
                s_len -= t0                     // formatted len

                a0 = s_val
                a1 = mem64[stack + frame.f_exp]
                a2 = mem64[stack + frame.f_sgn]
                invoke compute_ref_f64
                mem64[stack + frame.f_ref] = r0

                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr_stack @a1, frame.buf
                a2 = s_len
                invoke fc.guard_place_bytes
                mem64[stack + frame.f_start] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = r1
                a0 = s_ctx
                addr.near @a1, prs.scan_f64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_start]
                t1 += s_len
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_f64
                    a2 = s_val
                    a3 = mem64[stack + frame.f_exp]
                    invoke fc.set_fail
                    break
                end
                a0 = mem64[s_fr + fc.AbiFrame.out_d0]
                a1 = mem64[stack + frame.f_ref]
                invoke check_f64_tol
                if r0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_f64
                    a2 = s_val
                    a3 = mem64[stack + frame.f_exp]
                    invoke fc.set_fail
                    break
                end

                // Also verify scan_f32 on the same buffer
                a0 = s_ctx
                addr.near @a1, prs.scan_f32
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                t1 = mem64[stack + frame.f_start]
                t1 += s_len
                if t0 ~= t1 then
                    a0 = s_ctx
                    addr.near @a1, err_f32
                    a2 = s_val
                    a3 = mem64[stack + frame.f_exp]
                    invoke fc.set_fail
                    break
                end
                a0 = mem64[s_fr + fc.AbiFrame.out_d0]
                a1 = mem64[stack + frame.f_ref]
                invoke check_f32_tol
                if r0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_f32
                    a2 = s_val
                    a3 = mem64[stack + frame.f_exp]
                    invoke fc.set_fail
                    break
                end

                // ---- 6. Exact boundary & negative oracle (every 16 ops) ----
                t0 = s_op
                t0 &= 15
                if t0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, prs.scan_u32
                    addr.near @a2, bad_u32_0
                    a3 = 10
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_u64
                    addr.near @a2, bad_u64_0
                    a3 = 20
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_i64
                    addr.near @a2, bad_i64_0
                    a3 = 20
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_i64
                    addr.near @a2, bad_i64_1
                    a3 = 19
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_hex_u32
                    addr.near @a2, bad_hex_0
                    a3 = 9
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_f64
                    addr.near @a2, bad_f64_0
                    a3 = 5
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_f64
                    addr.near @a2, bad_f64_2
                    a3 = 2
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_f64
                    addr.near @a2, bad_f64_4
                    a3 = 1
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    a0 = s_ctx
                    addr.near @a1, prs.scan_f32
                    addr.near @a2, bad_f32_0
                    a3 = 6
                    invoke check_reject
                    if r0 ~= 0 then
                        break
                    end

                    // Check -0.0 preserves sign bit
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.in0_base
                    addr.near @a1, neg0_f64
                    a2 = 4
                    invoke fc.guard_place_bytes
                    mem64[s_fr + fc.AbiFrame.in_x0] = r0
                    mem64[s_fr + fc.AbiFrame.in_x1] = r1
                    a0 = s_ctx
                    addr.near @a1, prs.scan_f64
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_d0]
                    movi @t1, 0x8000000000000000
                    if t0 ~= t1 then
                        a0 = s_ctx
                        addr.near @a1, err_f64
                        a2 = t0
                        a3 = t1
                        invoke fc.set_fail
                        break
                    end

                    // Check 5e-324 parses as positive subnormal
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.in0_base
                    addr.near @a1, sub_f64
                    a2 = 6
                    invoke fc.guard_place_bytes
                    mem64[s_fr + fc.AbiFrame.in_x0] = r0
                    mem64[s_fr + fc.AbiFrame.in_x1] = r1
                    a0 = s_ctx
                    addr.near @a1, prs.scan_f64
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    t1 = mem64[s_fr + fc.AbiFrame.out_d0]
                    if t0 == 0 then
                        a0 = s_ctx
                        addr.near @a1, err_f64
                        a2 = 0
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                    if t1 == 0 then
                        a0 = s_ctx
                        addr.near @a1, err_f64
                        a2 = 0
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                end

                // ---- 7. Wild mutated buffer under PROT_NONE guard page ----
                a0 = s_ctx
                addr_stack @a1, frame.buf
                a2 = s_len
                a3 = 60
                a4 = 4
                invoke fc.mutate_bytes
                s_len = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr_stack @a1, frame.buf
                a2 = s_len
                invoke fc.guard_place_bytes
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = r1
                a0 = s_ctx
                addr.near @a1, prs.scan_f64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    t0 = mem64[s_fr + fc.AbiFrame.out_d0]
                    movi @t1, 0x7ff0000000000000
                    t0 &= t1
                    if t0 == t1 then
                        a0 = s_ctx
                        addr.near @a1, err_nan
                        a2 = s_op
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                end

                a0 = s_ctx
                addr.near @a1, prs.scan_f32
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    t0 = mem32[s_fr + fc.AbiFrame.out_d0]
                    movi @t1, 0x7f800000
                    t0 &= t1
                    if t0 == t1 then
                        a0 = s_ctx
                        addr.near @a1, err_nan
                        a2 = s_op
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                end

                a0 = s_ctx
                addr.near @a1, prs.scan_u64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr.near @a1, prs.scan_i64
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                a0 = s_ctx
                addr.near @a1, prs.scan_hex_u32
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

end
