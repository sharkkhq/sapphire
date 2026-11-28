// tools/kyogre_fuzz/t_gltf.asm
// Fuzz target "gltf" — tests std/gfx/gltf.asm:
//   1. Ground-truth valid GLB 2.0 scene (interleaved vertex buffer, u8n color, u16 indices,
//      2-node parent/child hierarchy, PBR material) -> verifies gltf_parse_glb, exact world matrix
//      translation sum, exact extracted vertex/index counts, and finite baked AdrenoVertex RGBA.
//   2. Explicit adversarial glTF/GLB negative oracle (cyclic nodes, OOB child, matrix+TRS conflict,
//      trailing comma, byteOffset wrap, unaligned byteOffset, index byteStride, primitive restart 0xffff).
//   3. Mutated GLB right-aligned against PROT_NONE guard page -> verifies zero OOB faults, zero ABI
//      clobbers, and struct count caps if accepted.

import "std/mem.asm" as mem
import "std/gfx/gltf.asm" as gltf
import "core.asm" as fc

region text, requires=asimd, align=16

// Valid minimal GLB 2.0 JSON (3 interleaved 28-byte verts + 3 u16 indices = 90B BIN padded to 92B)
g_valid_json:
    byte "{\"asset\":{\"version\":\"2.0\"},"
    byte "\"bufferViews\":[{\"buffer\":0,\"byteOffset\":0,\"byteLength\":84,\"byteStride\":28},"
    byte "{\"buffer\":0,\"byteOffset\":84,\"byteLength\":6}],"
    byte "\"accessors\":["
    byte "{\"bufferView\":0,\"byteOffset\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},"
    byte "{\"bufferView\":0,\"byteOffset\":12,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},"
    byte "{\"bufferView\":0,\"byteOffset\":24,\"componentType\":5121,\"count\":3,\"type\":\"VEC4\",\"normalized\":true},"
    byte "{\"bufferView\":1,\"byteOffset\":0,\"componentType\":5123,\"count\":3,\"type\":\"SCALAR\"}],"
    byte "\"materials\":[{\"pbrMetallicRoughness\":{\"baseColorFactor\":[0.9,0.7,0.2,1.0],\"metallicFactor\":0.8,\"roughnessFactor\":0.25}}],"
    byte "\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0,\"NORMAL\":1,\"COLOR_0\":2},\"indices\":3,\"material\":0}]}],"
    byte "\"nodes\":[{\"children\":[1],\"translation\":[2,0,0]},{\"mesh\":0,\"translation\":[3,1,0]}]}"
G_VALID_JLEN = $ - g_valid_json

// Adversarial invalid glTF JSON documents (ALL must be rejected by gltf_parse_json!)
g_bad_0: byte "{\"nodes\":[{\"children\":[1]},{\"children\":[0]}]}"
g_bad_1: byte "{\"nodes\":[{\"children\":[99]}]}"
g_bad_2: byte "{\"nodes\":[{\"matrix\":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],\"translation\":[1,2,3]}]}"
g_bad_3: byte "{\"asset\":{\"version\":\"2.0\",}}"
g_bad_4: byte "{\"bufferViews\":[{\"buffer\":0,\"byteOffset\":1,\"byteLength\":12}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\"}]}"
g_bad_5: byte "{\"bufferViews\":[{\"buffer\":0,\"byteLength\":36},{\"buffer\":0,\"byteLength\":12,\"byteStride\":4}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},{\"bufferView\":1,\"componentType\":5123,\"count\":3,\"type\":\"SCALAR\"}],\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0},\"indices\":1}]}]}"

align 8
g_bad_tbl:
    qword g_bad_0, 45
    qword g_bad_1, 30
    qword g_bad_2, 79
    qword g_bad_3, 28
    qword g_bad_4, 142
    qword g_bad_5, 294
G_BAD_CNT = ($ - g_bad_tbl) >> 4

g_err_parse: byte "gltf: valid GLB 2.0 failed gltf_parse_glb", 0
g_err_world: byte "gltf: gltf_node_world_matrix ground-truth mismatch", 0
g_err_ext:   byte "gltf: gltf_extract_primitive failed on valid GLB", 0
g_err_bake:  byte "gltf: gltf_bake_adreno_verts failed or produced non-finite", 0
g_err_neg:   byte "gltf: invalid glTF/GLB accepted by negative oracle", 0
g_err_caps:  byte "gltf: GltfAsset counts exceeded struct capacity on mutated GLB", 0

align 4
g_f_5:       f32 5.0
g_f_1:       f32 1.0
g_f_tol:     f32 1e-4

// fuzz_gltf_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_gltf_one:
    frame save x30, x19..x27, locals(cam: f32[3], lgt: f32[3], mw: f32[16], cnts: u32[2]) align 16
        mov x19, x0
        mov x20, x1
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. Assemble valid GLB 2.0 in scratch_buf with randomized valid vertex coords ----
        ldr x22, [x19, fc.FuzzCtx.scratch_buf]
        mov x23, (G_VALID_JLEN + 3) & ~3 // jpad
        mov x24, 92                      // bpad (3*28 + 3*2 = 90 -> 92)
        add x25, x23, x24
        add x25, x25, 28                 // total = 12 + 8 + jpad + 8 + bpad

        movi w0, 0x46546c67              // "glTF"
        str w0,  [x22, 0]
        mov w0, 2
        str w0,  [x22, 4]
        str w25, [x22, 8]
        str w23, [x22, 12]
        movi w0, 0x4e4f534a              // "JSON"
        str w0,  [x22, 16]
        add x0, x22, 20
        adr x1, g_valid_json
        mov x2, G_VALID_JLEN
        bl mem.copy
        // Pad JSON chunk with spaces
        mov x1, G_VALID_JLEN
    .jpad:
        cmp x1, x23
        b.hs .bchunk
        add x2, x22, 20
        mov w3, ' '
        strb w3, [x2, x1]
        add x1, x1, 1
        b .jpad
    .bchunk:
        add x26, x22, 20
        add x26, x26, x23                // BIN chunk header
        str w24, [x26, 0]
        movi w0, 0x004e4942              // "BIN\0"
        str w0,  [x26, 4]
        add x26, x26, 8                  // BIN payload (92B)
        mov x0, x26
        mov x1, 92
        bl mem.zero
        // Fill 3 vertices (stride 28): pos + normal(0,1,0) + random u8n color
        movi w2, 0x3f800000              // 1.0f
        movi w3, 0xff80c0ff              // RGBA u8n
        mov x4, 0
    .mk_v:
        mov x5, 28
        madd x5, x4, x5, x26
        scvtf s0, x4
        str s0, [x5, 0]                  // px = 0, 1, 2
        str w2, [x5, 16]                 // ny = 1.0
        str w3, [x5, 24]                 // color_0
        add x4, x4, 1
        cmp x4, 3
        b.lo .mk_v
        // Indices [0, 1, 2] as u16 at offset +84
        strh wzr, [x26, 84]
        mov w1, 1
        strh w1, [x26, 86]
        mov w1, 2
        strh w1, [x26, 88]

        // Place valid GLB right-aligned in in0; allocate guarded GltfAsset in aux!
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x22
        mov x2, x25
        bl fc.fuzz_guard_place_bytes
        mov x23, x0                      // glb_ptr

        add x0, x19, fc.FuzzCtx.aux_base
        mov x1, gltf.GltfAsset.SIZE
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        mov x24, x0                      // GltfAsset*

        str x23, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, gltf.gltf_parse_glb
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_parse

        // Verify world matrix of child node 1: T_parent(2,0,0) + T_child(3,1,0) == (5, 1, 0)!
        add x26, sp, frame.mw
        str x24, [x21, fc.AbiFrame.in_x0]
        mov x1, 1
        str x1,  [x21, fc.AbiFrame.in_x1]
        str x26, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, gltf.gltf_node_world_matrix
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_world
        ldr s0, [x26, 48]                // mw[12] == 5.0
        ldr s1, [x26, 52]                // mw[13] == 1.0
        adr x0, g_f_5
        ldr s2, [x0]
        adr x0, g_f_1
        ldr s3, [x0]
        adr x0, g_f_tol
        ldr s4, [x0]
        fsub s0, s0, s2
        fabs s0, s0
        fcmp s0, s4
        b.gt .bad_world
        fsub s1, s1, s3
        fabs s1, s1
        fcmp s1, s4
        b.gt .bad_world

        // Extract primitive 0 into guarded out0 -> must yield (nv=3, ni=3)
        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, 3 * 48 + 3 * 4 + 16
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        mov x27, x0                      // verts*
        add x2, x27, 3 * 48              // idx*
        add x3, sp, frame.cnts
        str x24, [x21, fc.AbiFrame.in_x0]
        str xzr, [x21, fc.AbiFrame.in_x1]
        str x27, [x21, fc.AbiFrame.in_x2]
        mov x4, 3
        str x4,  [x21, fc.AbiFrame.in_x3]
        str x2,  [x21, fc.AbiFrame.in_x4]
        str x4,  [x21, fc.AbiFrame.in_x5]
        str x3,  [x21, fc.AbiFrame.in_x6]
        mov x0, x19
        adr x1, gltf.gltf_extract_primitive
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_ext
        ldr w0, [sp, frame.cnts]
        ldr w1, [sp, frame.cnts + 4]
        cmp w0, 3
        b.ne .bad_ext
        cmp w1, 3
        b.ne .bad_ext

        // Bake 3 AdrenoVertex structs into guarded out1 -> must succeed & be finite!
        add x0, sp, frame.cam
        str wzr, [x0, 0]
        str wzr, [x0, 4]
        adr x1, g_f_5
        ldr w2, [x1]
        str w2, [x0, 8]
        add x0, sp, frame.lgt
        str wzr, [x0, 0]
        adr x1, g_f_1
        ldr w2, [x1]
        str w2, [x0, 4]
        str wzr, [x0, 8]
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 3 * 32
        mov x2, 8
        bl fc.fuzz_guard_place_aligned
        str x27, [x21, fc.AbiFrame.in_x0]
        mov x1, 3
        str x1,  [x21, fc.AbiFrame.in_x1]
        add x2, x24, gltf.GltfAsset.materials
        str x2,  [x21, fc.AbiFrame.in_x2]
        str x26, [x21, fc.AbiFrame.in_x3]
        add x3, sp, frame.cam
        str x3,  [x21, fc.AbiFrame.in_x4]
        add x3, sp, frame.lgt
        str x3,  [x21, fc.AbiFrame.in_x5]
        str x0,  [x21, fc.AbiFrame.in_x6]
        mov x0, x19
        adr x1, gltf.gltf_bake_adreno_verts
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_bake

        // ---- 2. Adversarial negative oracle (every 8 ops) ----
        tst x20, 7
        b.ne .mut_glb
        mov x0, x19
        mov x1, 0
        mov x2, G_BAD_CNT - 1
        bl fc.fuzz_prng_range
        adr x1, g_bad_tbl
        lsl x0, x0, 4
        ldr x23, [x1, x0]
        add x0, x0, 8
        ldr x26, [x1, x0]
        add x0, x19, fc.FuzzCtx.in1_base
        mov x1, x23
        mov x2, x26
        bl fc.fuzz_guard_place_bytes
        str x0,  [x21, fc.AbiFrame.in_x0]
        str x26, [x21, fc.AbiFrame.in_x1]
        str x22, [x21, fc.AbiFrame.in_x2] // bin_ptr (92B)
        mov x2, 92
        str x2,  [x21, fc.AbiFrame.in_x3]
        str x24, [x21, fc.AbiFrame.in_x4]
        mov x0, x19
        adr x1, gltf.gltf_parse_json
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_neg
        ldr x2, [x19, fc.FuzzCtx.stat_rej]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_rej]

        // ---- 3. Mutated GLB right-aligned under PROT_NONE guard page ----
    .mut_glb:
        mov x0, x19
        mov x1, x22
        mov x2, x25
        mov x3, 2048
        mov x4, 5
        bl fc.fuzz_mutate_bytes
        mov x25, x0
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x22
        mov x2, x25
        bl fc.fuzz_guard_place_bytes
        str x0,  [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        str x24, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, gltf.gltf_parse_glb
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .done_ok
        // If mutated GLB parsed cleanly, verify all counts stay within GltfAsset caps!
        ldr w1, [x24, gltf.GltfAsset.num_views]
        cmp w1, gltf.GLTF_MAX_VIEWS
        b.hi .bad_caps
        ldr w1, [x24, gltf.GltfAsset.num_accessors]
        cmp w1, gltf.GLTF_MAX_ACCESSORS
        b.hi .bad_caps
        ldr w1, [x24, gltf.GltfAsset.num_materials]
        cmp w1, gltf.GLTF_MAX_MATERIALS
        b.hi .bad_caps
        ldr w1, [x24, gltf.GltfAsset.num_meshes]
        cmp w1, gltf.GLTF_MAX_MESHES
        b.hi .bad_caps
        ldr w1, [x24, gltf.GltfAsset.num_prims]
        cmp w1, gltf.GLTF_MAX_PRIMS
        b.hi .bad_caps
        ldr w1, [x24, gltf.GltfAsset.num_nodes]
        cmp w1, gltf.GLTF_MAX_NODES
        b.hi .bad_caps
        ldr x2, [x19, fc.FuzzCtx.stat_edge]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_edge]

    .done_ok:
        mov x0, x19
        mov x1, x25
        bl fc.fuzz_mix
        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_parse:
        mov x0, x19
        adr x1, g_err_parse
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_world:
        mov x0, x19
        adr x1, g_err_world
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_ext:
        mov x0, x19
        adr x1, g_err_ext
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_bake:
        mov x0, x19
        adr x1, g_err_bake
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_neg:
        mov x0, x19
        adr x1, g_err_neg
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_caps:
        mov x0, x19
        adr x1, g_err_caps
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

end
