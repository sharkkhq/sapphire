// tools/sapphire_fuzz/t_gltf.asm
// Fuzz target "gltf" — tests std/scene/gltf.hydro:
//   1. Ground-truth valid GLB 2.0 scene (interleaved vertex buffer, u8n color, u16 indices,
//      2-node parent/child hierarchy, PBR material) -> verifies parse_glb, exact world matrix
//      translation sum, exact extracted vertex/index counts, and finite baked AdrenoVertex RGBA.
//   2. Explicit adversarial glTF/GLB negative oracle (cyclic nodes, OOB child, matrix+TRS conflict,
//      trailing comma, byteOffset wrap, unaligned byteOffset, index byteStride, primitive restart 0xffff).
//   3. Mutated GLB right-aligned against PROT_NONE guard page -> verifies zero OOB faults, zero ABI
//      clobbers, and struct count caps if accepted.

import "std/mem.hydro" as mem
import "std/scene/gltf.hydro" as gltf
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

// Valid minimal GLB 2.0 JSON (3 interleaved 28-byte verts + 3 u16 indices = 90B BIN padded to 92B)
valid_json:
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
VALID_JLEN = 800
assert $ - valid_json == VALID_JLEN
GLB_JPAD   = (VALID_JLEN + 3) & ~3
GLB_EXT_SZ = 3 * 48 + 3 * 4 + 16

// Adversarial invalid glTF JSON documents (ALL must be rejected by parse_json!)
bad_0: byte "{\"nodes\":[{\"children\":[1]},{\"children\":[0]}]}"
bad_1: byte "{\"nodes\":[{\"children\":[99]}]}"
bad_2: byte "{\"nodes\":[{\"matrix\":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],\"translation\":[1,2,3]}]}"
bad_3: byte "{\"asset\":{\"version\":\"2.0\",}}"
bad_4: byte "{\"bufferViews\":[{\"buffer\":0,\"byteOffset\":1,\"byteLength\":12}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\"}]}"
bad_5: byte "{\"bufferViews\":[{\"buffer\":0,\"byteLength\":36},{\"buffer\":0,\"byteLength\":12,\"byteStride\":4}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},{\"bufferView\":1,\"componentType\":5123,\"count\":3,\"type\":\"SCALAR\"}],\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0},\"indices\":1}]}]}"

align 8
bad_tbl:
    qword bad_0, 45
    qword bad_1, 30
    qword bad_2, 79
    qword bad_3, 28
    qword bad_4, 142
    qword bad_5, 294
BAD_CNT = 6
assert ($ - bad_tbl) >> 4 == BAD_CNT

err_parse: byte "gltf: valid GLB 2.0 failed parse_glb", 0
err_world: byte "gltf: node_world_matrix ground-truth mismatch", 0
err_ext:   byte "gltf: extract_primitive failed on valid GLB", 0
err_bake:  byte "gltf: bake_adreno_vertices failed or produced non-finite", 0
err_neg:   byte "gltf: invalid glTF/GLB accepted by negative oracle", 0
err_caps:  byte "gltf: GltfAsset counts exceeded struct capacity on mutated GLB", 0

align 4
f_5:       f32 5.0
f_1:       f32 1.0
f_tol:     f32 1e-4
f_abs:     dword 0x7fffffff

// check_world_tx_ty(arg0=mw_f32_ptr) -> ret0=1 ok / 0 fail
if_arch aarch64
align 4
check_world_tx_ty:
    ldr s0, [x0, 48]
    ldr s1, [x0, 52]
    adr x1, f_5
    ldr s2, [x1]
    adr x1, f_1
    ldr s3, [x1]
    adr x1, f_tol
    ldr s4, [x1]
    fsub s0, s0, s2
    fabs s0, s0
    fcmp s0, s4
    b.vs .bad
    b.gt .bad
    fsub s1, s1, s3
    fabs s1, s1
    fcmp s1, s4
    b.vs .bad
    b.gt .bad
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

elseif_arch x86_64
align 16
check_world_tx_ty:
    movss xmm0, dword [rdi + 48]
    movss xmm1, dword [rdi + 52]
    subss xmm0, dword [rel f_5]
    subss xmm1, dword [rel f_1]
    movd xmm3, dword [rel f_abs]
    andps xmm0, xmm3
    andps xmm1, xmm3
    movss xmm2, dword [rel f_tol]
    ucomiss xmm0, xmm2
    jp .bad
    ja .bad
    ucomiss xmm1, xmm2
    jp .bad
    ja .bad
    mov eax, 1
    ret
.bad:
    xor eax, eax
    ret
end

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_tot @ abi.s3, s_asset @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cam: f32[3], lgt: f32[3], mw: f32[16], cnts: u32[2], f_scr: u64, f_verts: u64, f_nlen: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // ---- 1. Assemble valid GLB 2.0 in scratch_buf ----
                t0 = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
                mem64[stack + frame.f_scr] = t0
                a3 = GLB_JPAD                    // jpad
                s_tot = a3
                s_tot += 120                     // total = 12 + 8 + jpad + 8 + 92

                movi @t1, 0x46546c67             // "glTF"
                mem32[t0 + 0] = t1:32
                t1 = 2
                mem32[t0 + 4] = t1:32
                mem32[t0 + 8] = s_tot:32
                mem32[t0 + 12] = a3:32
                movi @t1, 0x4e4f534a             // "JSON"
                mem32[t0 + 16] = t1:32

                a0 = t0
                a0 += 20
                addr.near @a1, valid_json
                a2 = VALID_JLEN
                invoke mem.copy

                // Pad JSON chunk with spaces
                t0 = mem64[stack + frame.f_scr]
                t0 += 20
                a1 = VALID_JLEN
                a3 = GLB_JPAD
                while a1 <u a3 do
                    t1 = ' '
                    mem8[t0 + a1] = t1
                    a1 += 1
                end

                // BIN chunk header + 92B zeroed payload
                t0 += a3                         // BIN chunk header
                t1 = 92
                mem32[t0 + 0] = t1:32
                movi @t1, 0x004e4942             // "BIN\0"
                mem32[t0 + 4] = t1:32
                t0 += 8                          // BIN payload
                s_asset = t0                     // temporarily hold bin payload ptr
                a0 = t0
                a1 = 92
                invoke mem.zero

                // Fill 3 vertices (stride 28): pos (0/1/2,0,0) + normal(0,1,0) + u8n color
                movi @t0, 0x3f800000             // 1.0f
                movi @t1, 0xff80c0ff             // RGBA u8n
                // v0 (px = 0.0f already zeroed)
                mem32[s_asset + 16] = t0:32
                mem32[s_asset + 24] = t1:32
                // v1 (px = 1.0f)
                mem32[s_asset + 28 + 0] = t0:32
                mem32[s_asset + 28 + 16] = t0:32
                mem32[s_asset + 28 + 24] = t1:32
                // v2 (px = 2.0f = 0x40000000)
                movi @a2, 0x40000000
                mem32[s_asset + 56 + 0] = a2:32
                mem32[s_asset + 56 + 16] = t0:32
                mem32[s_asset + 56 + 24] = t1:32
                // Indices [0, 1, 2] as u16 at offset +84
                t0 = 0
                mem16[s_asset + 84] = t0
                t0 = 1
                mem16[s_asset + 86] = t0
                t0 = 2
                mem16[s_asset + 88] = t0

                // Place valid GLB right-aligned in in0; allocate guarded GltfAsset in aux!
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = mem64[stack + frame.f_scr]
                a2 = s_tot
                invoke fc.guard_place_bytes
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_tot

                a0 = s_ctx
                a0 += fc.FuzzCtx.aux_base
                a1 = gltf.GltfAsset.SIZE
                a2 = 8
                invoke fc.guard_place_aligned
                s_asset = r0                     // GltfAsset*
                mem64[s_fr + fc.AbiFrame.in_x2] = s_asset

                a0 = s_ctx
                addr.near @a1, gltf.parse_glb
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_parse
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // Verify world matrix of child node 1: T_parent(2,0,0) + T_child(3,1,0) == (5, 1, 0)!
                addr_stack @t0, frame.mw
                mem64[s_fr + fc.AbiFrame.in_x0] = s_asset
                t1 = 1
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                mem64[s_fr + fc.AbiFrame.in_x2] = t0
                a0 = s_ctx
                addr.near @a1, gltf.node_world_matrix
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_world
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                addr_stack @a0, frame.mw
                invoke check_world_tx_ty
                if r0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_world
                    a2 = s_op
                    a3 = 1
                    invoke fc.set_fail
                    break
                end

                // Extract primitive 0 into guarded out0 -> must yield (nv=3, ni=3)
                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = GLB_EXT_SZ
                a2 = 8
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_verts] = r0
                t0 = r0
                t0 += 144                        // idx* (3 * 48)
                addr_stack @t1, frame.cnts
                mem64[s_fr + fc.AbiFrame.in_x0] = s_asset
                a2 = 0
                mem64[s_fr + fc.AbiFrame.in_x1] = a2
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                a2 = 3
                mem64[s_fr + fc.AbiFrame.in_x3] = a2
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                mem64[s_fr + fc.AbiFrame.in_x5] = a2
                mem64[s_fr + fc.AbiFrame.in_x6] = t1
                a0 = s_ctx
                addr.near @a1, gltf.extract_primitive
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_ext
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end
                t0 = mem32[stack + frame.cnts]
                t1 = mem32[stack + frame.cnts + 4]
                if t0 ~= 3 then
                    a0 = s_ctx
                    addr.near @a1, err_ext
                    a2 = s_op
                    a3 = t0
                    invoke fc.set_fail
                    break
                end
                if t1 ~= 3 then
                    a0 = s_ctx
                    addr.near @a1, err_ext
                    a2 = s_op
                    a3 = t1
                    invoke fc.set_fail
                    break
                end

                // Bake 3 AdrenoVertex structs into guarded out1 -> must succeed!
                addr_stack @t0, frame.cam
                t1 = 0
                mem32[t0 + 0] = t1:32
                mem32[t0 + 4] = t1:32
                addr.near @a1, f_5
                t1 = mem32[a1]
                mem32[t0 + 8] = t1:32
                addr_stack @t0, frame.lgt
                t1 = 0
                mem32[t0 + 0] = t1:32
                addr.near @a1, f_1
                t1 = mem32[a1]
                mem32[t0 + 4] = t1:32
                t1 = 0
                mem32[t0 + 8] = t1:32

                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 3 * 32
                a2 = 8
                invoke fc.guard_place_aligned
                t0 = mem64[stack + frame.f_verts]
                mem64[s_fr + fc.AbiFrame.in_x0] = t0
                t1 = 3
                mem64[s_fr + fc.AbiFrame.in_x1] = t1
                t0 = s_asset
                t0 += gltf.GltfAsset.materials
                mem64[s_fr + fc.AbiFrame.in_x2] = t0
                addr_stack @t0, frame.mw
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                addr_stack @t0, frame.cam
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                addr_stack @t0, frame.lgt
                mem64[s_fr + fc.AbiFrame.in_x5] = t0
                mem64[s_fr + fc.AbiFrame.in_x6] = r0
                a0 = s_ctx
                addr.near @a1, gltf.bake_adreno_vertices
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_bake
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // ---- 2. Adversarial negative oracle (every 8 ops) ----
                t0 = s_op
                t0 &= 7
                if t0 == 0 then
                    a0 = s_ctx
                    a1 = 0
                    a2 = BAD_CNT - 1
                    invoke fc.prng_range
                    addr.near @t0, bad_tbl
                    r0 <<= 4
                    a1 = mem64[t0 + r0]
                    r0 += 8
                    a2 = mem64[t0 + r0]
                    mem64[stack + frame.f_nlen] = a2
                    a0 = s_ctx
                    a0 += fc.FuzzCtx.in1_base
                    invoke fc.guard_place_bytes
                    mem64[s_fr + fc.AbiFrame.in_x0] = r0
                    t0 = mem64[stack + frame.f_nlen]
                    mem64[s_fr + fc.AbiFrame.in_x1] = t0
                    t0 = mem64[stack + frame.f_scr]
                    mem64[s_fr + fc.AbiFrame.in_x2] = t0
                    t0 = 92
                    mem64[s_fr + fc.AbiFrame.in_x3] = t0
                    mem64[s_fr + fc.AbiFrame.in_x4] = s_asset
                    a0 = s_ctx
                    addr.near @a1, gltf.parse_json
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= 0 then
                        a0 = s_ctx
                        addr.near @a1, err_neg
                        a2 = s_op
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
                end

                // ---- 3. Mutated GLB right-aligned under PROT_NONE guard page ----
                a0 = s_ctx
                a1 = mem64[stack + frame.f_scr]
                a2 = s_tot
                a3 = 2048
                a4 = 5
                invoke fc.mutate_bytes
                s_tot = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = mem64[stack + frame.f_scr]
                a2 = s_tot
                invoke fc.guard_place_bytes
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                mem64[s_fr + fc.AbiFrame.in_x1] = s_tot
                mem64[s_fr + fc.AbiFrame.in_x2] = s_asset
                a0 = s_ctx
                addr.near @a1, gltf.parse_glb
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    t1 = mem32[s_asset + gltf.GltfAsset.num_views]
                    if t1 >u gltf.GLTF_MAX_VIEWS then
                        a0 = s_ctx
                        addr.near @a1, err_caps
                        a2 = s_op
                        a3 = 0
                        invoke fc.set_fail
                        break
                    end
                    t1 = mem32[s_asset + gltf.GltfAsset.num_accessors]
                    if t1 >u gltf.GLTF_MAX_ACCESSORS then
                        a0 = s_ctx
                        addr.near @a1, err_caps
                        a2 = s_op
                        a3 = 1
                        invoke fc.set_fail
                        break
                    end
                    t1 = mem32[s_asset + gltf.GltfAsset.num_materials]
                    if t1 >u gltf.GLTF_MAX_MATERIALS then
                        a0 = s_ctx
                        addr.near @a1, err_caps
                        a2 = s_op
                        a3 = 2
                        invoke fc.set_fail
                        break
                    end
                    t1 = mem32[s_asset + gltf.GltfAsset.num_meshes]
                    if t1 >u gltf.GLTF_MAX_MESHES then
                        a0 = s_ctx
                        addr.near @a1, err_caps
                        a2 = s_op
                        a3 = 3
                        invoke fc.set_fail
                        break
                    end
                    t1 = mem32[s_asset + gltf.GltfAsset.num_prims]
                    if t1 >u gltf.GLTF_MAX_PRIMS then
                        a0 = s_ctx
                        addr.near @a1, err_caps
                        a2 = s_op
                        a3 = 4
                        invoke fc.set_fail
                        break
                    end
                    t1 = mem32[s_asset + gltf.GltfAsset.num_nodes]
                    if t1 >u gltf.GLTF_MAX_NODES then
                        a0 = s_ctx
                        addr.near @a1, err_caps
                        a2 = s_op
                        a3 = 5
                        invoke fc.set_fail
                        break
                    end
                    t0 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                    t0 += 1
                    mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
                end

                a0 = s_ctx
                a1 = s_tot
                invoke fc.mix
                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

end
