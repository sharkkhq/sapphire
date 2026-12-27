// Shared WP13 reference AArch64 test harness (preserved pre-WP13 native AArch64 ext.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp12_env.asm" as sapphire
include once "src/sys.asm" as sys
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "src/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_a64.asm" as a64_enc
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_x86.asm" as x86_enc
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_core.asm" as core
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_cabi.asm" as core_abi
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_cdecl.asm" as core_decl
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_cemit.asm" as core_emit
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_dbg.asm" as debug_info
include once "tests/difftest/fixtures/wp_contracts/wp13_stub_frames.asm" as frames
include once "src/expr.asm" as expr
include once "tests/difftest/ref/ext_a64.asm" as ext
include once "tests/difftest/fixtures/wp13/wrappers_ref.asm" as wrap

ext_is_syntax_word    = ext.ext_is_syntax_word
ext_is_portable_role  = ext.ext_is_portable_role
ext_compound_to_binop = ext.ext_compound_to_binop
ext_mem_width         = ext.ext_mem_width
ext_extend_kind       = ext.ext_extend_kind
w_buf_app             = wrap.w_buf_app
w_fmt_phys_reg        = wrap.w_fmt_phys_reg
w_phys_reg_name       = wrap.w_phys_reg_name
w_scopes_loops        = wrap.w_scopes_loops
