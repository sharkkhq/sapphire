// Shared WP13 portable test harness (tests src/ext.asm on both sysv_x64 and aapcs64)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp12_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "std/os/vm.asm" as vm
import "std/alloc/growth.hydro" as growth
include once "std/alloc/growth.hydro" as growth
emit vm.text
emit growth.text
include once "src/storage.asm" as storage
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
import "src/compiler/syntax/ext_policy.hydro" as ext_policy
include once "src/compiler/syntax/ext_policy.hydro" as ext_policy
emit ext_policy.rodata
align 4
emit ext_policy.text
include once "src/ext.asm" as ext
include once "tests/difftest/fixtures/wp13/wrappers.asm" as wrap

ext_is_syntax_word    = ext.is_syntax_word
ext_is_portable_role  = ext.is_portable_role
ext_compound_to_binop = ext.compound_to_binop
ext_mem_width         = ext.mem_width
ext_extend_kind       = ext.extend_kind
w_buf_app             = wrap.w_buf_app
w_fmt_phys_reg        = wrap.w_fmt_phys_reg
w_phys_reg_name       = wrap.w_phys_reg_name
w_scopes_loops        = wrap.w_scopes_loops
