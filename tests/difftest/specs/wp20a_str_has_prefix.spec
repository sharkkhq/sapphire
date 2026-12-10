# Differential test spec for src/advise.asm:str_has_prefix
routine str_has_prefix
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

arg s cstr
arg pfx cstr
compare ret0

case exact   s="advise:ignore" pfx="advise:ignore"
case prefix  s="advise:ignore zero-branch" pfx="advise:ignore"
case empty_p s="hello" pfx=""
case empty_s s="" pfx="a"
case both_e  s="" pfx=""
case mism    s="advise:contract" pfx="advise:ignore"
case short_s s="adv" pfx="advise"
