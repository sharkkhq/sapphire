# Differential test spec for src/advise_rules.asm:a64_can_single_mov_imm
routine a64_can_single_mov_imm
source src/advise_rules.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp20a_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp20a_x86_consts.asm" as x86_enc
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp20a_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp20a_core_decl_stub.asm" as core_decl
preamble include once "tests/difftest/fixtures/wp20a_core_abi_stub.asm" as core_abi
preamble include once "tests/difftest/fixtures/wp20a_advise_lint_stub.asm" as advise_lint
preamble include once "tests/difftest/fixtures/wp20a_advise_fmt_stub.asm" as advise_fmt
preamble include once "tests/difftest/fixtures/wp20a_advise_fix_stub.asm" as advise_fix
preamble include once "tests/difftest/fixtures/wp20a_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp20a_advise_contracts_stub.asm" as advise_contracts
preamble include once "tests/difftest/fixtures/wp20a_rules_stub.asm" as advise_rules
preamble include once "tests/difftest/fixtures/wp20a_intent_stub.asm" as advise_intent
preamble include once "src/advise.asm" as advise
ref_aapcs64 tests/difftest/ref/advise_rules_a64.asm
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
ref_const include once "tests/difftest/ref/advise_a64.asm" as advise

arg val u64
arg is_64 u64
compare ret0

case zero64   val=0 is_64=1
case movz_l0  val=0x1234 is_64=1
case movz_l1  val=0x12340000 is_64=1
case movz_l2  val=0x123400000000 is_64=1
case movz_l3  val=0x1234000000000000 is_64=1
case movn_m1  val=0xffffffffffffffff is_64=1
case movn_l0  val=0xffffffffffff0000 is_64=1
case two_lane val=0x12345678 is_64=1
case movz32   val=0xabcd0000 is_64=0
case movn32   val=0xffff1234 is_64=0
case two32    val=0x12345678 is_64=0
