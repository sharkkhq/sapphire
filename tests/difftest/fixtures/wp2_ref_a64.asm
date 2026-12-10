// Shared WP2 AArch64 reference harness (exposes all 18 original ref/ieee_a64.asm + ref/lexer_a64.asm routines)
include once "tests/difftest/fixtures/wp2_env.asm" as sapphire
include once "tests/difftest/ref/sys_a64.asm" as sys
include once "tests/difftest/ref/lexer_a64.asm" as lexer
include once "tests/difftest/ref/ieee_a64.asm" as ieee

bi_zero          = ieee.bi_zero
bi_is_zero       = ieee.bi_is_zero
bi_bitlen        = ieee.bi_bitlen
bi_cmp           = ieee.bi_cmp
bi_sub           = ieee.bi_sub
bi_shl1          = ieee.bi_shl1
bi_shl           = ieee.bi_shl
bi_mul_add       = ieee.bi_mul_add
bi_mul_pow10     = ieee.bi_mul_pow10
pack_ratio       = ieee.pack_ratio
parse_float_bits = ieee.parse_float_bits
u64_to_fp_bits   = ieee.u64_to_fp_bits
encode_fp_imm8   = ieee.encode_fp_imm8
out_fp_imm8      = ieee.out_fp_imm8

tok_ptr          = lexer.tok_ptr
hex_val          = lexer.hex_val
parse_escape     = lexer.parse_escape
lex_source       = lexer.lex_source
