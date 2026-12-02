// Reference AArch64 wrappers appended to tests/difftest/ref/core_gc_a64.asm
align 4
ref_open_chunk:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x9, x1
    ldr x0, [x9, 0]     // OCA_STMTS
    ldr x1, [x9, 8]     // OCA_START
    ldr x2, [x9, 16]    // OCA_MOD
    ldr x3, [x9, 24]    // OCA_SRC_REG
    ldr x4, [x9, 32]    // OCA_FLAGS
    ldr x5, [x9, 40]    // OCA_REG_IDX
    ldr x6, [x9, 48]    // OCA_HAS_LBL
    bl open_chunk
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_close_chunk:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    mov x1, x2
    bl close_chunk
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_partition_stream:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    mov x1, x2
    mov x2, x3
    bl partition_stream
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_mark_chunk:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    bl mark_chunk
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_mark_sym:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    bl mark_sym
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_walk_expr:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    mov x1, x2
    mov x2, x3
    mov x3, x4
    bl walk_expr
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_scan_stmt_refs:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    bl scan_stmt_refs
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_seed_root_asserts:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    mov x1, x2
    bl seed_root_asserts
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_scan_chunk_asserts:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    bl scan_chunk_asserts
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

ref_compact_stream:
    stp x29, x30, [sp, -32]!
    str x27, [sp, 16]
    mov x27, x0
    mov x0, x1
    bl compact_stream
    ldr x27, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
