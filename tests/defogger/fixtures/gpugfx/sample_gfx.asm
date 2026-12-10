// tests/defogger/fixtures/gpugfx/sample_gfx.asm — Minimal Sapphire VS+FS shader fixture for .defogger content-hash resolution
bits 64
org 0x400000

shader vertex tri_vs
    let px @ v0, py @ v1, pz @ v2, pw @ v3
    let ox @ v4, oy @ v5, oz @ v6, ow @ v7
    let cr @ v8, cg @ v9, cb @ v10, ca @ v11

    cr = in_col.x
    cg = in_col.y
    cb = in_col.z
    ca = in_col.w
    ox = in_pos.x
    oy = in_pos.y
    oz = in_pos.z
    ow = in_pos.w
    end_shader
end

shader fragment tri_fs
    v0 = bary(0)
    v1 = bary(1)
    v2 = bary(2)
    v3 = bary_last(3)
    end_shader
end

_start:
    ret

align 256
vs_blob:
    emit tri_vs as amd_rdna2

align 256
fs_blob:
    emit tri_fs as amd_rdna2
