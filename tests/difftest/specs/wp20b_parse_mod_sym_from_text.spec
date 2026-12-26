# Differential test spec for src/advise_contracts.asm:parse_mod_sym_from_text
routine parse_mod_sym_from_text
source src/advise_contracts.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp20b_a64_enc_consts.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp20b_x86_enc_consts.asm" as x86_enc
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp20b_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp20b_core_abi_stub.asm" as core_abi
preamble include once "tests/difftest/fixtures/wp20b_advise_stub.asm" as advise
preamble include once "tests/difftest/fixtures/wp20b_advise_fix_stub.asm" as advise_fix
preamble include once "tests/difftest/fixtures/wp20a_advise_lint_stub.asm" as advise_lint
ref_aapcs64 tests/difftest/ref/advise_contracts_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp20b_a64_enc_consts.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp20b_x86_enc_consts.asm" as x86_enc
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/fixtures/wp20b_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp20b_advise_stub.asm" as advise

arg text cstr
arg default_mod u64
arg buf1 outbuf
arg buf2 outbuf
compare ret0
compare mem buf1[0:16]
compare mem buf2[0:16]

case unqual      text="cb_io"         default_mod=7 buf1=zero(128) buf2=zero(128)
case unqual_ws   text="   \tfoo_12"  default_mod=3 buf1=zero(128) buf2=zero(128)
case qual_ok     text="modA.my_cb"    default_mod=5 buf1=zero(128) buf2=zero(128)
case qual_unk    text="badmod.my_cb"  default_mod=5 buf1=zero(128) buf2=zero(128)
case empty       text=""              default_mod=2 buf1=zero(128) buf2=zero(128)
case ws_only     text="   "           default_mod=2 buf1=zero(128) buf2=zero(128)
case trailing_dot text="modA."        default_mod=2 buf1=zero(128) buf2=zero(128)
