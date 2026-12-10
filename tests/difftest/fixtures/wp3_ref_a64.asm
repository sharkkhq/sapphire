// Shared WP3 AArch64 reference harness (exposes original ref/expr_a64.asm routines + helpers)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp3_env.asm" as sapphire
include once "tests/difftest/ref/sys_a64.asm" as sys
include once "tests/difftest/ref/lexer_a64.asm" as lexer
include once "tests/difftest/ref/ieee_a64.asm" as ieee
include once "tests/difftest/fixtures/wp3_mock_core.asm" as core
include once "tests/difftest/ref/expr_a64.asm" as expr

make_node      = expr.make_node
make_int       = expr.make_int
make_priv_sym  = expr.make_priv_sym
make_unary     = expr.make_unary
parse          = expr.parse
parse_primary  = expr.parse_primary
parse_reloc_op = expr.parse_reloc_op
clear_ev_reloc = expr.clear_ev_reloc
parse_unary    = expr.parse_unary
parse_bin      = expr.parse_bin
parse_mul      = expr.parse_mul
parse_add      = expr.parse_add
parse_shift    = expr.parse_shift
parse_and      = expr.parse_and
parse_xor      = expr.parse_xor
parse_or       = expr.parse_or
eval           = expr.eval

align 4
eval_wrap:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    bl expr.eval
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    str x3, [x19, 24]
    ldr x4, [x28, sapphire.ST_ERR_COUNT]
    str x4, [x19, 32]
    ldr x4, [x28, sapphire.ST_EV_RSYM]
    str x4, [x19, 40]
    ldr x4, [x28, sapphire.ST_EV_RREG]
    str x4, [x19, 48]
    ldr x4, [x28, sapphire.ST_EV_RADD]
    str x4, [x19, 56]
    ldr x4, [x28, sapphire.ST_EV_ROP]
    str x4, [x19, 64]
    mov x0, x3
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

lex_parse_eval:
    stp x29, x30, [sp, -48]!
    str x19, [sp, 16]
    mov x19, x2
    str xzr, [sp, 32]
    mov x2, x1
    mov x1, x0
    adr x0, .s_file
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, .s_file
    bl expr.parse
    cbnz x0, .lpe_eval
    str xzr, [x19, 0]
    str xzr, [x19, 8]
    str xzr, [x19, 16]
    str xzr, [x19, 24]
    ldr x4, [x28, sapphire.ST_ERR_COUNT]
    str x4, [x19, 32]
    ldr x4, [x28, sapphire.ST_EV_RSYM]
    str x4, [x19, 40]
    ldr x4, [x28, sapphire.ST_EV_RREG]
    str x4, [x19, 48]
    ldr x4, [x28, sapphire.ST_EV_RADD]
    str x4, [x19, 56]
    ldr x4, [x28, sapphire.ST_EV_ROP]
    str x4, [x19, 64]
    ldr x4, [sp, 32]
    str x4, [x19, 72]
    str xzr, [x19, 80]
    mov x0, 0
    b .lpe_done
.lpe_eval:
    bl expr.eval
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    str x3, [x19, 24]
    ldr x4, [x28, sapphire.ST_ERR_COUNT]
    str x4, [x19, 32]
    ldr x4, [x28, sapphire.ST_EV_RSYM]
    str x4, [x19, 40]
    ldr x4, [x28, sapphire.ST_EV_RREG]
    str x4, [x19, 48]
    ldr x4, [x28, sapphire.ST_EV_RADD]
    str x4, [x19, 56]
    ldr x4, [x28, sapphire.ST_EV_ROP]
    str x4, [x19, 64]
    ldr x4, [sp, 32]
    str x4, [x19, 72]
    mov x4, 1
    str x4, [x19, 80]
    mov x0, x3
.lpe_done:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.s_file: byte "test.asm", 0

align 4
test_make_nodes:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x0, sapphire.EXPR_DOLLAR
    mov x1, 11
    mov x2, 0x1234
    bl expr.make_node
    ldr x4, [x0, 0]
    str x4, [x19, 0]
    ldr x4, [x0, 8]
    str x4, [x19, 8]
    ldr x4, [x0, 56]
    str x4, [x19, 16]

    movi x0, 0x11223344
    mov x1, -1
    mov x2, 22
    mov x3, 0x5678
    bl expr.make_int
    mov x20, x0
    ldr x4, [x0, 0]
    str x4, [x19, 24]
    ldr x4, [x0, 8]
    str x4, [x19, 32]
    ldr x4, [x0, 16]
    str x4, [x19, 40]
    ldr x4, [x0, 24]
    str x4, [x19, 48]
    ldr x4, [x0, 56]
    str x4, [x19, 56]

    mov x0, 77
    mov x1, 33
    mov x2, 0x9abc
    bl expr.make_priv_sym
    ldr x4, [x0, 0]
    str x4, [x19, 64]
    ldr x4, [x0, 8]
    str x4, [x19, 72]
    ldr x4, [x0, 16]
    str x4, [x19, 80]
    ldr x4, [x0, 56]
    str x4, [x19, 88]

    mov x0, sapphire.TOK_MINUS
    mov x1, x20
    mov x2, 44
    mov x3, 0xdef0
    bl expr.make_unary
    ldr x4, [x0, 0]
    str x4, [x19, 96]
    ldr x4, [x0, 8]
    str x4, [x19, 104]
    ldr x4, [x0, 48]
    str x4, [x19, 112]
    ldr x4, [x0, 56]
    str x4, [x19, 120]
    bl expr.eval
    str x0, [x19, 128]
    str x1, [x19, 136]
    str x2, [x19, 144]
    str x3, [x19, 152]
    mov x0, 1
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
