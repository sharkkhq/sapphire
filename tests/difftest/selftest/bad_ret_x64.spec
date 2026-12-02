routine bad_ret_x64
source tests/difftest/selftest/bad_ret_x64.asm

arg x u64
compare ret0

# Deliberately no `expect`: proves cross-target diff alone catches single-target divergence
case diverge x=41
