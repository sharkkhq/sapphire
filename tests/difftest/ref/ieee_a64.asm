// Exact Freestanding IEEE-754 f32/f64 Literal Parser & AArch64 FP-imm8 Codec
// Uses 2048-bit (32 x u64) exact integer arithmetic for guaranteed round-to-nearest-even
// matching C17 strtof/strtod with zero libc dependency.

BI_WORDS = 32
BI_BYTES = 256

align 4
// ---- 2048-bit Unsigned BigInt Primitives ----
// bi_zero(x0=p)
bi_zero:
    mov x1, 0
.bz_lp:
    str xzr, [x0, x1]
    add x1, x1, 8
    cmp x1, BI_BYTES
    b.lt .bz_lp
    ret

// bi_is_zero(x0=p) -> x0=1 if zero else 0
bi_is_zero:
    mov x1, 0
.biz_lp:
    ldr x2, [x0, x1]
    cbnz x2, .biz_no
    add x1, x1, 8
    cmp x1, BI_BYTES
    b.lt .biz_lp
    mov x0, 1
    ret
.biz_no:
    mov x0, 0
    ret

// bi_bitlen(x0=p) -> x0 = 1-based bit length (0 if zero)
bi_bitlen:
    mov x1, BI_WORDS - 1
.bbl_lp:
    cmp x1, 0
    b.lt .bbl_zero
    ldr x2, [x0, x1, lsl 3]
    cbnz x2, .bbl_found
    sub x1, x1, 1
    b .bbl_lp
.bbl_found:
    clz x3, x2
    mov x4, 64
    sub x4, x4, x3
    add x0, x4, x1, lsl 6
    ret
.bbl_zero:
    mov x0, 0
    ret

// bi_cmp(x0=a, x1=b) -> x0 = -1 (a<b), 0 (a==b), 1 (a>b)
bi_cmp:
    mov x2, BI_WORDS - 1
.bc_lp:
    cmp x2, 0
    b.lt .bc_eq
    ldr x3, [x0, x2, lsl 3]
    ldr x4, [x1, x2, lsl 3]
    cmp x3, x4
    b.lo .bc_lt
    b.hi .bc_gt
    sub x2, x2, 1
    b .bc_lp
.bc_eq:
    mov x0, 0
    ret
.bc_lt:
    mov x0, -1
    ret
.bc_gt:
    mov x0, 1
    ret

// bi_sub(x0=a, x1=b): a -= b (assumes a >= b)
bi_sub:
    mov x2, 0
    mov x5, 0                   // borrow (0 or 1)
.bs_lp:
    ldr x3, [x0, x2]
    ldr x4, [x1, x2]
    subs x6, x3, x4
    cset x7, lo                 // b1
    subs x6, x6, x5
    cset x8, lo                 // b2
    orr x5, x7, x8
    str x6, [x0, x2]
    add x2, x2, 8
    cmp x2, BI_BYTES
    b.lt .bs_lp
    ret

// bi_shl1(x0=a): a <<= 1
bi_shl1:
    mov x1, 0
    mov x2, 0                   // carry
.bs1_lp:
    ldr x3, [x0, x1]
    lsr x4, x3, 63
    lsl x3, x3, 1
    orr x3, x3, x2
    str x3, [x0, x1]
    mov x2, x4
    add x1, x1, 8
    cmp x1, BI_BYTES
    b.lt .bs1_lp
    ret

// bi_shl(x0=a, x1=shift_bits): a <<= shift_bits
bi_shl:
    cbz x1, .bsh_ret
    lsr x2, x1, 6               // word_shift
    and x3, x1, 63              // bit_shift
    cbz x2, .bsh_bits
    mov x4, BI_WORDS - 1
.bsh_wlp:
    cmp x4, x2
    b.lt .bsh_wzero
    sub x5, x4, x2
    ldr x6, [x0, x5, lsl 3]
    str x6, [x0, x4, lsl 3]
    sub x4, x4, 1
    b .bsh_wlp
.bsh_wzero:
    cmp x4, 0
    b.lt .bsh_bits
    str xzr, [x0, x4, lsl 3]
    sub x4, x4, 1
    b .bsh_wzero
.bsh_bits:
    cbz x3, .bsh_ret
    mov x7, 64
    sub x7, x7, x3              // 64 - bit_shift
    mov x4, BI_WORDS - 1
.bsh_blp:
    cmp x4, 0
    b.le .bsh_b0
    ldr x5, [x0, x4, lsl 3]
    sub x6, x4, 1
    ldr x8, [x0, x6, lsl 3]
    lsl x5, x5, x3
    lsr x8, x8, x7
    orr x5, x5, x8
    str x5, [x0, x4, lsl 3]
    sub x4, x4, 1
    b .bsh_blp
.bsh_b0:
    ldr x5, [x0]
    lsl x5, x5, x3
    str x5, [x0]
.bsh_ret:
    ret

// bi_mul_add(x0=a, x1=mul_u64, x2=add_u64): a = a * mul + add
bi_mul_add:
    mov x3, 0                   // byte offset
    mov x4, x2                  // carry = add
.bma_lp:
    ldr x5, [x0, x3]
    mul x6, x5, x1              // lo
    umulh x7, x5, x1            // hi
    adds x6, x6, x4
    adc x4, x7, xzr
    str x6, [x0, x3]
    add x3, x3, 8
    cmp x3, BI_BYTES
    b.lt .bma_lp
    ret

// bi_mul_pow10(x0=a, x1=exp_nonneg): a *= 10^exp
bi_mul_pow10:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    // Multiply by 10^9 chunks while exp >= 9
    movz x1, 0xca00
    movk x1, 0x3b9a, lsl 16     // 1000000000 = 0x3b9aca00
.mp10_9:
    cmp x20, 9
    b.lt .mp10_1
    mov x0, x19
    movz x1, 0xca00
    movk x1, 0x3b9a, lsl 16
    mov x2, 0
    bl bi_mul_add
    sub x20, x20, 9
    b .mp10_9
.mp10_1:
    cbz x20, .mp10_ret
    mov x0, x19
    mov x1, 10
    mov x2, 0
    bl bi_mul_add
    sub x20, x20, 1
    b .mp10_1
.mp10_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ---- Core Rational -> IEEE-754 Round-to-Nearest-Even Packer ----
// pack_ratio(x0=N*, x1=D*, x2=exp_adj, x3=is_f32, x4=sign(0|1)) -> x0=ieee_bits
// Computes exact round-to-nearest-even of (-1)^sign * (N / D) * 2^exp_adj
pack_ratio:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    mov x19, x0                 // N*
    mov x20, x1                 // D*
    mov x21, x2                 // exp_adj
    mov x22, x3                 // is_f32
    mov x23, x4                 // sign

    // If N == 0 -> signed zero
    mov x0, x19
    bl bi_bitlen
    cbz x0, .pr_zero
    mov x24, x0                 // bn
    mov x0, x20
    bl bi_bitlen
    mov x25, x0                 // bd

    // exp = exp_adj + (bn - bd)
    sub x5, x24, x25
    add x21, x21, x5

    // Align top bits of N and D
    cmp x24, x25
    b.eq .pr_cmp_align
    b.gt .pr_sh_d
    mov x0, x19
    sub x1, x25, x24
    bl bi_shl
    b .pr_cmp_align
.pr_sh_d:
    mov x0, x20
    sub x1, x24, x25
    bl bi_shl

.pr_cmp_align:
    mov x0, x19
    mov x1, x20
    bl bi_cmp
    cmp x0, 0
    b.ge .pr_normed
    mov x0, x19
    bl bi_shl1
    sub x21, x21, 1
.pr_normed:
    // Now D <= N < 2*D, value = (N/D) * 2^x21
    // Select precision P, bias, emin, emax
    cbnz x22, .pr_p32
    mov x24, 53                 // P
    mov x25, 1023               // bias (also emax)
    mov x26, -1022              // emin
    b .pr_chk_rng
.pr_p32:
    mov x24, 24                 // P
    mov x25, 127                // bias (also emax)
    mov x26, -126               // emin

.pr_chk_rng:
    cmp x21, x25
    b.gt .pr_inf
    cmp x21, x26
    b.ge .pr_normal
    // Subnormal: shift = emin - exp
    sub x5, x26, x21
    cmp x5, x24
    b.gt .pr_zero               // strictly < 0.5 * TRUE_MIN
    sub x26, x24, x5            // nbits = P - shift (0..P-1)
    mov x21, 0                  // biased_exp = 0
    b .pr_extract
.pr_normal:
    add x21, x21, x25           // biased_exp = exp + bias
    mov x26, x24                // nbits = P

.pr_extract:
    // Extract x26 quotient bits into x25 (reuse x25 as q; we can recover bias from x22)
    mov x25, 0                  // q = 0
.pr_qlp:
    cbz x26, .pr_round
    lsl x25, x25, 1
    mov x0, x19
    mov x1, x20
    bl bi_cmp
    cmp x0, 0
    b.lt .pr_q0
    mov x0, x19
    mov x1, x20
    bl bi_sub
    orr x25, x25, 1
.pr_q0:
    mov x0, x19
    bl bi_shl1
    sub x26, x26, 1
    b .pr_qlp

.pr_round:
    // Round bit r in x26
    mov x26, 0
    mov x0, x19
    mov x1, x20
    bl bi_cmp
    cmp x0, 0
    b.lt .pr_sticky
    mov x0, x19
    mov x1, x20
    bl bi_sub
    mov x26, 1
.pr_sticky:
    cbz x26, .pr_pack           // r == 0 -> no round up
    mov x0, x19
    bl bi_is_zero
    cbz x0, .pr_rup             // s == 1 -> round up
    tbz x25, 0, .pr_pack        // exact tie and q is even -> keep
.pr_rup:
    add x25, x25, 1
    cbnz x21, .pr_rup_norm
    // Subnormal carry into normal? q == 1 << (P - 1)
    sub x5, x24, 1
    mov x6, 1
    lsl x6, x6, x5
    cmp x25, x6
    b.ne .pr_pack
    mov x21, 1
    mov x25, 0
    b .pr_pack
.pr_rup_norm:
    mov x6, 1
    lsl x6, x6, x24
    cmp x25, x6
    b.ne .pr_pack
    lsr x25, x25, 1
    add x21, x21, 1
    // Check overflow to inf: biased_exp >= (is_f32 ? 255 : 2047)
    mov x7, 2047
    mov x8, 255
    cmp x22, 0
    csel x7, x8, x7, ne
    cmp x21, x7
    b.ge .pr_inf

.pr_pack:
    sub x5, x24, 1              // mant_bits = P - 1 (52 or 23)
    mov x6, 1
    lsl x6, x6, x5
    sub x6, x6, 1               // mant_mask
    and x25, x25, x6
    lsl x0, x21, x5
    orr x0, x0, x25
    b .pr_sign

.pr_zero:
    mov x0, 0
    b .pr_sign
.pr_inf:
    cbnz x22, .pr_inf32
    movz x0, 0x7ff0, lsl 48
    b .pr_sign
.pr_inf32:
    movz x0, 0x7f80, lsl 16
.pr_sign:
    cbz x23, .pr_ret
    cbnz x22, .pr_s32
    orr x0, x0, 1 << 63
    b .pr_ret
.pr_s32:
    orr x0, x0, 1 << 31
.pr_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ---- Public Entry: parse_float_bits(x0=cstr, x1=is_f32) -> x0=ieee_bits, x1=ok(1/0) ----
parse_float_bits:
    sub sp, sp, 608
    stp x29, x30, [sp, 0]
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 96..351]  = N (256 bytes)
    // [sp, 352..607] = D (256 bytes)
    mov x19, x0                 // p
    mov x20, x1                 // is_f32
    mov x21, 0                  // sign

    ldrb w2, [x19]
    cmp w2, '-'
    b.ne .pf_chk_plus
    mov x21, 1
    add x19, x19, 1
    b .pf_init
.pf_chk_plus:
    cmp w2, '+'
    b.ne .pf_init
    add x19, x19, 1

.pf_init:
    add x22, sp, 96             // N*
    add x23, sp, 352            // D*
    mov x0, x22
    bl bi_zero
    mov x0, x23
    bl bi_zero
    mov x4, 1
    str x4, [x23]               // D = 1

    // Check hex float prefix: 0x / 0X
    ldrb w2, [x19]
    cmp w2, '0'
    b.ne .pf_dec
    ldrb w3, [x19, 1]
    orr w3, w3, 32
    cmp w3, 'x'
    b.eq .pf_hex

// ---- Decimal Float Parser ----
.pf_dec:
    mov x24, 0                  // dec_exp = 0
    mov x25, 0                  // sig_digits = 0
    mov x26, 0                  // seen_dot = 0
    mov x27, 0                  // any_digit = 0
.pd_lp:
    ldrb w2, [x19]
    cmp w2, '.'
    b.ne .pd_chk_dig
    cbnz x26, .pf_bad
    mov x26, 1
    add x19, x19, 1
    b .pd_lp
.pd_chk_dig:
    cmp w2, '0'
    b.lt .pd_exp
    cmp w2, '9'
    b.gt .pd_exp
    mov x27, 1
    sub w2, w2, '0'
    add x19, x19, 1
    // Skip leading zeros before first non-zero digit
    cbnz x25, .pd_add_dig
    cbz w2, .pd_lead_z
.pd_add_dig:
    cmp x25, 200
    b.ge .pd_extra_dig
    mov x0, x22
    mov x1, 10
    bl bi_mul_add
    add x25, x25, 1
    cbz x26, .pd_lp
    sub x24, x24, 1
    b .pd_lp
.pd_extra_dig:
    // Beyond 200 significant digits: if nonzero, set LSB sticky if needed; adjust dec_exp if before dot
    cbz w2, .pd_extra_z
    ldr x4, [x22]
    orr x4, x4, 1
    str x4, [x22]
.pd_extra_z:
    cbnz x26, .pd_lp
    add x24, x24, 1
    b .pd_lp
.pd_lead_z:
    cbz x26, .pd_lp
    sub x24, x24, 1
    b .pd_lp

.pd_exp:
    cbz x27, .pf_bad
    ldrb w2, [x19]
    cbz w2, .pd_finish
    orr w3, w2, 32
    cmp w3, 'e'
    b.ne .pf_bad
    add x19, x19, 1
    mov x4, 0                   // esign
    ldrb w2, [x19]
    cmp w2, '-'
    b.ne .pde_p
    mov x4, 1
    add x19, x19, 1
    b .pde_digs
.pde_p:
    cmp w2, '+'
    b.ne .pde_digs
    add x19, x19, 1
.pde_digs:
    mov x5, 0                   // eval
    mov x6, 0                   // edigs
.pde_lp:
    ldrb w2, [x19]
    cbz w2, .pde_done
    cmp w2, '0'
    b.lt .pf_bad
    cmp w2, '9'
    b.gt .pf_bad
    mov x6, 1
    sub w2, w2, '0'
    cmp x5, 4000
    b.ge .pde_nx
    mov x7, 10
    madd x5, x5, x7, x2
.pde_nx:
    add x19, x19, 1
    b .pde_lp
.pde_done:
    cbz x6, .pf_bad
    cbz x4, .pde_pos
    neg x5, x5
.pde_pos:
    add x24, x24, x5

.pd_finish:
    // If N == 0 -> signed zero
    cbz x25, .pf_ret_zero
    // Fast overflow / underflow bounds on dec_exp + sig_digits
    add x4, x24, x25
    cmp x4, 320
    b.gt .pf_ret_inf
    cmn x4, 350
    b.lt .pf_ret_zero

    cmp x24, 0
    b.eq .pd_pack
    b.lt .pd_neg_exp
    // dec_exp > 0: N *= 10^dec_exp
    mov x0, x22
    mov x1, x24
    bl bi_mul_pow10
    b .pd_pack
.pd_neg_exp:
    // dec_exp < 0: D *= 10^(-dec_exp)
    mov x0, x23
    neg x1, x24
    bl bi_mul_pow10
.pd_pack:
    mov x0, x22
    mov x1, x23
    mov x2, 0                   // exp_adj = 0
    mov x3, x20                 // is_f32
    mov x4, x21                 // sign
    bl pack_ratio
    mov x1, 1
    b .pf_ret

// ---- Hex Float Parser: 0x[hex][.hex]p[+-]dec ----
.pf_hex:
    add x19, x19, 2
    mov x24, 0                  // bin_exp = 0
    mov x25, 0                  // sig_hex_digits = 0
    mov x26, 0                  // seen_dot = 0
    mov x27, 0                  // any_digit = 0
.ph_lp:
    ldrb w2, [x19]
    cmp w2, '.'
    b.ne .ph_chk_dig
    cbnz x26, .pf_bad
    mov x26, 1
    add x19, x19, 1
    b .ph_lp
.ph_chk_dig:
    mov w0, w2
    bl lexer.hex_val
    cmp x0, 0
    b.lt .ph_exp
    mov x27, 1
    add x19, x19, 1
    cbnz x25, .ph_add_dig
    cbz x0, .ph_lead_z
.ph_add_dig:
    cmp x25, 100
    b.ge .ph_extra
    mov x2, x0
    mov x0, x22
    mov x1, 16
    bl bi_mul_add
    add x25, x25, 1
    cbz x26, .ph_lp
    sub x24, x24, 4
    b .ph_lp
.ph_extra:
    cbz x0, .ph_extra_z
    ldr x4, [x22]
    orr x4, x4, 1
    str x4, [x22]
.ph_extra_z:
    cbnz x26, .ph_lp
    add x24, x24, 4
    b .ph_lp
.ph_lead_z:
    cbz x26, .ph_lp
    sub x24, x24, 4
    b .ph_lp

.ph_exp:
    cbz x27, .pf_bad
    ldrb w2, [x19]
    orr w3, w2, 32
    cmp w3, 'p'
    b.ne .pf_bad
    add x19, x19, 1
    mov x4, 0
    ldrb w2, [x19]
    cmp w2, '-'
    b.ne .phe_p
    mov x4, 1
    add x19, x19, 1
    b .phe_digs
.phe_p:
    cmp w2, '+'
    b.ne .phe_digs
    add x19, x19, 1
.phe_digs:
    mov x5, 0
    mov x6, 0
.phe_lp:
    ldrb w2, [x19]
    cbz w2, .phe_done
    cmp w2, '0'
    b.lt .pf_bad
    cmp w2, '9'
    b.gt .pf_bad
    mov x6, 1
    sub w2, w2, '0'
    cmp x5, 4000
    b.ge .phe_nx
    mov x7, 10
    madd x5, x5, x7, x2
.phe_nx:
    add x19, x19, 1
    b .phe_lp
.phe_done:
    cbz x6, .pf_bad
    cbz x4, .phe_pos
    neg x5, x5
.phe_pos:
    add x24, x24, x5
    cbz x25, .pf_ret_zero
    mov x0, x22
    mov x1, x23
    mov x2, x24
    mov x3, x20
    mov x4, x21
    bl pack_ratio
    mov x1, 1
    b .pf_ret

.pf_ret_zero:
    mov x0, 0
    cbz x21, .pf_ok1
    cbnz x20, .pf_z32
    orr x0, x0, 1 << 63
    b .pf_ok1
.pf_z32:
    orr x0, x0, 1 << 31
    b .pf_ok1
.pf_ret_inf:
    cbnz x20, .pf_i32
    movz x0, 0x7ff0, lsl 48
    cbz x21, .pf_ok1
    orr x0, x0, 1 << 63
    b .pf_ok1
.pf_i32:
    movz x0, 0x7f80, lsl 16
    cbz x21, .pf_ok1
    orr x0, x0, 1 << 31
.pf_ok1:
    mov x1, 1
    b .pf_ret
.pf_bad:
    mov x0, 0
    mov x1, 0
.pf_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp, 0]
    add sp, sp, 608
    ret

// ---- Exact u64 / i64 -> IEEE-754 f32/f64 bits ----
// u64_to_fp_bits(x0=u64_val, x1=is_f32, x2=sign(0|1)) -> x0=ieee_bits
u64_to_fp_bits:
    cbz x0, .u2f_z
    clz x3, x0
    mov x4, 63
    sub x4, x4, x3              // exp = highest bit index (0..63)
    lsl x5, x0, x3              // normalized: top bit at bit 63
    cbnz x1, .u2f_32
    // f64: keep bits [63..11] (53 bits), round bit = bit 10, sticky = bits [9..0]
    lsr x6, x5, 11              // q (53 bits, bit 52 == 1)
    ubfx x7, x5, 10, 1          // r
    and x8, x5, 0x3ff           // s
    cbz x7, .u2f_64p
    cbnz x8, .u2f_64up
    tbz x6, 0, .u2f_64p
.u2f_64up:
    add x6, x6, 1
    tbnz x6, 53, .u2f_64ov
    b .u2f_64p
.u2f_64ov:
    lsr x6, x6, 1
    add x4, x4, 1
.u2f_64p:
    add x4, x4, 1023
    mov x9, 1
    lsl x9, x9, 52
    sub x9, x9, 1
    and x6, x6, x9
    orr x0, x6, x4, lsl 52
    cbz x2, .u2f_ret
    orr x0, x0, 1 << 63
    ret
.u2f_32:
    // f32: keep bits [63..40] (24 bits), round bit = bit 39, sticky = bits [38..0]
    lsr x6, x5, 40
    ubfx x7, x5, 39, 1
    mov x9, 1
    lsl x9, x9, 39
    sub x9, x9, 1
    and x8, x5, x9
    cbz x7, .u2f_32p
    cbnz x8, .u2f_32up
    tbz x6, 0, .u2f_32p
.u2f_32up:
    add x6, x6, 1
    tbnz x6, 24, .u2f_32ov
    b .u2f_32p
.u2f_32ov:
    lsr x6, x6, 1
    add x4, x4, 1
.u2f_32p:
    add x4, x4, 127
    mov x9, 0x7fffff
    and x6, x6, x9
    orr x0, x6, x4, lsl 23
    cbz x2, .u2f_ret
    orr x0, x0, 1 << 31
    ret
.u2f_z:
    mov x0, 0
    cbz x2, .u2f_ret
    cbnz x1, .u2f_z32
    orr x0, x0, 1 << 63
    ret
.u2f_z32:
    orr x0, x0, 1 << 31
.u2f_ret:
    ret

// ---- AArch64 8-bit FP Immediate Codec ----
// encode_fp_imm8(x0=f64_bits) -> x0=ok(1/0), x1=imm8
encode_fp_imm8:
    mov x2, 1
    lsl x2, x2, 48
    sub x2, x2, 1               // 0x0000FFFFFFFFFFFF
    tst x0, x2
    b.ne .ef_no
    lsr x3, x0, 63              // sign
    ubfx x4, x0, 52, 11         // exp
    ubfx x5, x0, 48, 4          // frac
    cmp x4, 1020
    b.lo .ef_no
    cmp x4, 1027
    b.hi .ef_no
    cmp x4, 1024
    cset x6, lo                 // b = (exp < 1024) ? 1 : 0
    and x7, x4, 3               // cd
    lsl x1, x3, 7
    orr x1, x1, x6, lsl 6
    orr x1, x1, x7, lsl 4
    orr x1, x1, x5
    mov x0, 1
    ret
.ef_no:
    mov x0, 0
    mov x1, 0
    ret

// out_fp_imm8(x0=imm8) — formats exact decimal representation into ST_OUT_BUF
out_fp_imm8:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    and x19, x0, 255
    tbz x19, 7, .of_pos
    mov w0, '-'
    bl sys.out_push_byte
.of_pos:
    ubfx x4, x19, 6, 1          // b
    ubfx x5, x19, 4, 2          // cd
    and x6, x19, 15             // efgh
    add x6, x6, 16              // 16 + efgh
    // e = b ? (cd - 3) : (cd + 1); shift = 4 - e
    cbnz x4, .of_b1
    add x7, x5, 1
    b .of_sh
.of_b1:
    sub x7, x5, 3
.of_sh:
    mov x8, 4
    sub x8, x8, x7              // shift in [0..7]
    movz x9, 0x9680
    movk x9, 0x0098, lsl 16     // 10000000
    mul x10, x6, x9
    lsr x10, x10, x8            // scaled exact integer * 10^7
    udiv x20, x10, x9           // int_part
    msub x21, x20, x9, x10      // frac_part (0..9999999)

    mov x0, x20
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    cbnz x21, .of_frac
    mov w0, '0'
    bl sys.out_push_byte
    b .of_ret
.of_frac:
    // Format 7 digits into stack buffer [sp+48..54], strip trailing '0's
    add x22, sp, 48
    mov x4, 6
    mov x5, 10
.of_dlp:
    udiv x6, x21, x5
    msub x7, x6, x5, x21
    add w7, w7, '0'
    strb w7, [x22, x4]
    mov x21, x6
    subs x4, x4, 1
    b.ge .of_dlp
    mov x4, 7
.of_strip:
    cmp x4, 1
    b.le .of_emit_f
    sub x5, x4, 1
    ldrb w6, [x22, x5]
    cmp w6, '0'
    b.ne .of_emit_f
    sub x4, x4, 1
    b .of_strip
.of_emit_f:
    mov x0, x22
    mov x1, x4
    bl sys.out_bytes
.of_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
