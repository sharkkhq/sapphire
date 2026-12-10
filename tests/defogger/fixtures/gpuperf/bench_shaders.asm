// tests/defogger/fixtures/gpuperf/bench_shaders.asm — Minimal Sapphire RDNA2 shader fixture
// for .defogger GPU provenance attribution of recorded SQTT traces.
bits 64
org 0

shader compute gp_alu_cs, local=(64, 1, 1)
    buffer  out_buf @ 0
    uniform u_iters @ 0

    let gid @ v0, i @ v1, n @ v2, a @ v3, b @ v4, c @ v5, d @ v6, k1 @ v7, k2 @ v8, off @ v9
    gid = global_id.x
    n   = u_iters
    a   = u32_to_f32(gid)
    k1  = 0.0001
    a   = fmul(a, k1)
    b   = 1.000123
    c   = 0.999871
    d   = 0.5
    k1  = 1.00001
    k2  = 0.00037
    i   = 0
    while u32 i < n do
        a = fma(a, c, k2)
        b = fma(b, c, a)
        d = fma(d, k1, b)
        a = fma(d, c, k2)
        b = fma(a, k1, d)
        d = fadd(d, k1)
        a = fma(a, d, b)
        b = fma(b, d, k2)
        i = i + 1
    end
    d   = fadd(a, b)
    n   = f32_to_u32(d)
    off = gid & 1023
    off = off << 2
    store32 out_buf[off], n
    end_shader
end

shader compute gp_mem_cs, local=(64, 1, 1)
    buffer  src_buf @ 0
    buffer  dst_buf @ 1
    uniform u_iters @ 0

    let gid @ v0, i @ v1, n @ v2, off0 @ v3, off1 @ v4, off2 @ v5, off3 @ v6
    let acc @ v7, r0 @ v8, r1 @ v9, r2 @ v10, r3 @ v11
    gid  = global_id.x
    n    = u_iters
    off0 = gid & 1023
    off0 = off0 << 2
    off1 = off0 + 4096
    off2 = off0 + 8192
    off3 = off0 + 12288
    acc  = 0
    i    = 0
    while u32 i < n do
        r0  = load32 src_buf[off0]
        r1  = load32 src_buf[off1]
        r2  = load32 src_buf[off2]
        r3  = load32 src_buf[off3]
        acc = acc ^ r0
        acc = acc ^ r1
        acc = acc ^ r2
        acc = acc ^ r3
        i   = i + 1
    end
    store32 dst_buf[off0], acc
    end_shader
end

alu_blob:
    emit gp_alu_cs as amd_rdna2
mem_blob:
    emit gp_mem_cs as amd_rdna2
