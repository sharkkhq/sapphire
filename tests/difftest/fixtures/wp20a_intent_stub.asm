// Stubs for advise_intent.* when testing src/advise.asm or src/advise_rules.asm in isolation
align 4
check_paired_memory:
check_indexed_memory:
check_tail_call:
check_leaf_frame:
check_loop_backedge:
check_accumulator_chain:
check_vectorization:
check_fp_gpr_bounce:
check_stack_scratch_reload:
check_unfused_setcc_branch:
check_div_in_loop:
check_pow2_imul:
check_perf_antipatterns:
check_cold_arm_pressure:
check_hot_loop_tiny_callee:
check_large_stack_frame:
    do
        ret
    end
