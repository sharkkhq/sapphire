// Shared WP12 reference AArch64 test harness (preserved pre-WP12 native AArch64 frames.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp12_env.asm" as sapphire
include once "src/sys.asm" as sys
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "src/lexer.asm" as lexer
include once "src/expr.asm" as expr
include once "tests/difftest/fixtures/wp12/stubs_rec.asm" as wp12_rec
include once "tests/difftest/fixtures/wp12/stubs_misc.asm" as wp12_misc
include once "tests/difftest/fixtures/wp12/stubs_a64.asm" as a64_enc
include once "tests/difftest/fixtures/wp12/stubs_x86.asm" as x86_enc
include once "tests/difftest/fixtures/wp12/stubs_x86_dis.asm" as x86_dis
include once "tests/difftest/fixtures/wp12/stubs_dbg.asm" as debug_info
include once "tests/difftest/fixtures/wp12/stubs_cdecl.asm" as core_decl
include once "tests/difftest/fixtures/wp12/stubs_cabi.asm" as core_abi
include once "tests/difftest/fixtures/wp12/stubs_core.asm" as core
include once "tests/difftest/ref/frames_a64.asm" as frames
include once "tests/difftest/fixtures/wp12/call_ref.asm" as fcall
include once "tests/difftest/fixtures/wp12/wrappers.asm" as wrap

parse_a64_dreg         = frames.parse_a64_dreg
is_portable_save_role  = frames.is_portable_save_role
a64_fits_single_mov    = frames.a64_fits_single_mov
w_add_lookup_const     = wrap.w_add_lookup_const
w_buf_cstr             = wrap.w_buf_cstr
w_buf_u64              = wrap.w_buf_u64
w_buf_hex              = wrap.w_buf_hex
w_parse_save_reg       = wrap.w_parse_save_reg
w_parse_mech_gp_reg    = wrap.w_parse_mech_gp_reg
w_format_tok_span      = wrap.w_format_tok_span
w_try_eval_const_quiet = wrap.w_try_eval_const_quiet
w_emit_helpers         = wrap.w_emit_helpers
w_proepi               = wrap.w_proepi
w_parse_open           = wrap.w_parse_open
w_mech                 = wrap.w_mech
