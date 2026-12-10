// Shared WP2 portable test harness (exposes all 18 src/ieee.asm + src/lexer.asm routines)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp2_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
include once "src/ieee.asm" as ieee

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
