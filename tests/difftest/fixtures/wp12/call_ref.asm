// ref_wrap adapters: unpack WP12 parameter records into pre-WP12 AArch64 signatures
align 4
emit_a64_pair:
    mov x9, x0
    ldr x0, [x9, 0]
    ldr x1, [x9, 8]
    ldr x2, [x9, 16]
    ldr x3, [x9, 24]
    ldr x4, [x9, 32]
    ldr x5, [x9, 40]
    ldr x6, [x9, 48]
    b frames.emit_a64_pair

parse_open:
    stp x29, x30, [sp, -32]!
    mov x9, x0
    ldr x10, [x9, 64]       // cond_depth
    ldr x11, [x9, 72]       // out_fr
    stp x10, x11, [sp, -16]!
    ldr x0, [x9, 0]
    ldr x1, [x9, 8]
    ldr x2, [x9, 16]
    ldr x3, [x9, 24]
    ldr x4, [x9, 32]
    ldr x5, [x9, 40]
    ldr x6, [x9, 48]
    ldr x7, [x9, 56]
    bl frames.parse_open
    add sp, sp, 16
    ldp x29, x30, [sp], 32
    ret

parse_open_portable:
    stp x29, x30, [sp, -32]!
    mov x9, x0
    ldr x10, [x9, 64]       // cond_depth
    ldr x11, [x9, 72]       // out_fr
    stp x10, x11, [sp, -16]!
    ldr x0, [x9, 0]
    ldr x1, [x9, 8]
    ldr x2, [x9, 16]
    ldr x3, [x9, 24]
    ldr x4, [x9, 32]
    ldr x5, [x9, 40]
    ldr x6, [x9, 48]
    ldr x7, [x9, 56]
    bl frames.parse_open_portable
    add sp, sp, 16
    ldp x29, x30, [sp], 32
    ret

try_expand_mech_insn:
    mov x9, x0
    ldr x0, [x9, 0]
    ldr x1, [x9, 8]
    ldr x2, [x9, 16]
    ldr x3, [x9, 24]
    ldr x4, [x9, 32]
    ldr x5, [x9, 40]
    ldr x6, [x9, 48]
    b frames.try_expand_mech_insn
