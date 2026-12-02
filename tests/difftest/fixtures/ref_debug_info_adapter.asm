// AArch64 reference adapter for WP8 routines whose interface changed:
//   - record_shader_emit(ShaderEmitArgs*) -> original 8-arg record_shader_emit(x0..x7)
//   - build_gpu_tables(sbuf, shbuf, shrbuf, shrgbuf, out_counts*) -> original 3-ret build_gpu_tables
//   - fmt_priv_label(dst*, id) -> original ".L" + frames.buf_u64

align 4
ref_record_shader_emit:
    mov x8, x0
    ldr x0, [x8, 0]
    ldr x1, [x8, 8]
    ldr x2, [x8, 16]
    ldr x3, [x8, 24]
    ldr x4, [x8, 32]
    ldr x5, [x8, 40]
    ldr x6, [x8, 48]
    ldr x7, [x8, 56]
    b record_shader_emit

align 4
ref_build_gpu_tables:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x4
    bl build_gpu_tables
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
ref_fmt_priv_label:
    stp x29, x30, [sp, -16]!
    mov w2, '.'
    strb w2, [x0], 1
    mov w2, 'L'
    strb w2, [x0], 1
    bl frames.buf_u64
    ldp x29, x30, [sp], 16
    ret
