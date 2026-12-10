# Differential test spec for src/advise.asm:a64_reg_bit
routine a64_reg_bit
source src/advise.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp20a_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp20a_x86_consts.asm" as x86_enc
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp20a_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp20a_core_decl_stub.asm" as core_decl
preamble include once "tests/difftest/fixtures/wp20a_core_abi_stub.asm" as core_abi
preamble include once "tests/difftest/fixtures/wp20a_advise_lint_stub.asm" as advise_lint
preamble include once "tests/difftest/fixtures/wp20a_advise_fmt_stub.asm" as advise_fmt
preamble include once "tests/difftest/fixtures/wp20a_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp20a_advise_contracts_stub.asm" as advise_contracts
preamble include once "tests/difftest/fixtures/wp20a_rules_stub.asm" as advise_rules
preamble include once "tests/difftest/fixtures/wp20a_intent_stub.asm" as advise_intent
ref_aapcs64 tests/difftest/ref/advise_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp20a_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp20a_x86_consts.asm" as x86_enc
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/fixtures/wp20a_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp20a_core_decl_stub.asm" as core_decl
ref_const include once "tests/difftest/fixtures/wp20a_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp20a_advise_contracts_stub.asm" as advise_contracts
ref_const include once "tests/difftest/fixtures/wp20a_rules_stub.asm" as advise_rules
ref_const include once "tests/difftest/fixtures/wp20a_intent_stub.asm" as advise_intent

arg cls u64
arg num u64
compare ret0

case x0      cls=1 num=0
case x30     cls=1 num=30
case xzr     cls=1 num=31
case w15     cls=2 num=15
case wzr     cls=2 num=31
case sp      cls=3 num=31
case wsp     cls=4 num=31
case v0      cls=5 num=0
