// Stubs for advise_intent.* when testing src/advise.asm or src/advise_rules.asm in isolation
align 4
check_paired_memory:
check_indexed_memory:
check_tail_call:
check_leaf_frame:
check_loop_backedge:
check_accumulator_chain:
check_vectorization:
    do portable
        ret
    end
