// Stubs for advise_rules.* when testing src/advise.asm in isolation
align 4
check_repeat_zero_test:
check_zero_branch:
check_branch_to_next:
check_redundant_move:
check_multiply_add:
check_address_arithmetic:
check_constant_materialization:
check_direct_match_dispatch:
check_x86_proven_rules:
check_proven_cleanup:
check_flag_source:
check_store_reload_pair:
next_insn_idx:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
