// examples/gpu/vfxlab_engine.asm — Bare-Metal True-HDR 3D Hardware-Rasterized VFX.LAB Engine
//
// Zero libc, zero Mesa, zero Vulkan, zero OpenGL, zero Three.js!
// Runs 8 real multi-layer presets (57 layers) exported directly from vfx.lab-main/js/presets.js:
//   - Pass 1 (GPU_QUEUE_GFX): Hardware 3D rasterizer into linear RGBA16F HDR target + Z32 depth
//       * Draw 0: Studio 3D floor grid (additive over #0b0c13 backdrop)
//       * Draw 1..N: All active layers (meshes, live GPU Catmull-Rom ribbons, full-count billboard
//         particles, and opaque depth-writing Event Horizon occluder) with hardware RB+
//         ONE / ONE_MINUS_SRC_ALPHA FP16 blending and per-layer 64x2 RGBA8 monotone-cubic ramps!
//   - Pass 2 (GPU_QUEUE_COMPUTE): 4-level FP16 Dual-Kawase HDR Bloom + exact COMP_FS shoulder-knee
//     tonemapper + vignette -> direct XRGB8888 swapchain DMA-BUF!
//
// 100% contract-verified x86-64 SysV AMD64. Emits 0 bytes on import.

if_abi sysv_x64

import "../../std/mem.asm" as mem
import "../../std/gfx/math3d.asm" as m3d
import "../../std/gpu/types.asm" as gt
import "../../std/gpu/mem.asm" as gmem
import "../../std/gpu/backend.asm" as gpu
import "aquarium_shaders/vfxlab_shaders.asm" as vsh
import "aquarium_shaders/vfxlab_data.asm" as vdat

VFX_MAX_LAYERS_FRAME = 24
VFX_UBO_STRIDE       = 256          // 64 scalar uniforms (u0..u63) per draw (power of 2: shl 8)
VFX_SLAB_BYTES       = 48 * 1024 * 1024  // 48 MiB GPU slab: Z32 + RGBA16F HDR + 4 bloom mips + 12-preset meshes + ramps + UBOs
VFX_TEX_SLOT_SIZE    = 48           // GFX10.3 AmdGfxTexSlot (32B T# + 16B S#)
VFX_Z_CLEAR          = 0x3f800000   // 1.0f
VFX_LAYER_PASS_FLAGS = gt.GPU_PASS_NO_CLEAR_STATE | gt.GPU_PASS_NO_FLUSH | gt.GPU_PASS_BLEND_PREMUL | gt.GPU_PASS_DEPTH_NO_WRITE
VFX_OCC_PASS_FLAGS   = gt.GPU_PASS_NO_CLEAR_STATE | gt.GPU_PASS_NO_FLUSH

struct VfxEngine
    slab:          gt.GpuSlab
    arena:         gt.GpuArena
    vb_buf:        gt.GpuBuffer
    ib_buf:        gt.GpuBuffer
    ramps_buf:     gt.GpuBuffer
    tex_tbl_buf:   gt.GpuBuffer
    depth_buf:     gt.GpuBuffer
    hdr_buf:       gt.GpuBuffer     // Linear RGBA16F (8 bytes/px)
    bloom_mip:     gt.GpuBuffer[4]  // 4-level FP16 Dual-Kawase pyramid (1/2, 1/4, 1/8, 1/16)
    grid_vs_buf:   gt.GpuBuffer
    grid_fs_buf:   gt.GpuBuffer
    occ_vs_buf:    gt.GpuBuffer
    occ_fs_buf:    gt.GpuBuffer
    surf_vs_buf:   gt.GpuBuffer
    rib_vs_buf:    gt.GpuBuffer
    surf_fs_buf:   gt.GpuBuffer
    part_vs_buf:   gt.GpuBuffer
    part_fs_buf:   gt.GpuBuffer
    gfx_ib_buf:    gt.GpuBuffer[2]
    vs_ubo_buf:    gt.GpuBuffer[2]  // 16 layers * 256B per slot
    fs_ubo_buf:    gt.GpuBuffer[2]  // 16 layers * 256B per slot
    bloom_pre_p:   gt.GpuPipeline
    bloom_down_p:  gt.GpuPipeline
    bloom_up_p:    gt.GpuPipeline
    bloom_comp_p:  gt.GpuPipeline
    gfx_cb:        gt.GpuCmdBuf[2]
    gfx_fence:     gt.GpuFence
end
assert VfxEngine.SIZE <= 3072

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract vfx_mat4_mul
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, xmm0..xmm5, flags
    stack_max 0
    stack_net 0
end

contract vfx_ease_f32
    inputs    edi, xmm0
    outputs   xmm0
    clobbers  xmm1, xmm2, flags
    stack_max 0
    stack_net 0
end

contract vfx_build_vp
    inputs    rdi, rsi, xmm0, xmm1, xmm2, xmm3, xmm4
    outputs   none
    clobbers  rax, rcx, rdx, rdi, xmm0..xmm14, flags
    stack_max 208
    stack_net 0
end

contract vfx_build_model
    inputs    rdi, rsi, rdx, xmm0, xmm1, xmm2, xmm3, xmm4, xmm5, xmm6
    outputs   none
    clobbers  rax, rcx, xmm0..xmm14, flags
    stack_max 192
    stack_net 0
end

contract vfx_init
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 384
    stack_net 0
end

contract vfx_destroy
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract vfx_render_frame
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
    stack_max 1200
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// vfx_mat4_mul(rdi=Mat4* out, rsi=Mat4* A, rdx=Mat4* B): out = A * B (column-major)
vfx_mat4_mul:
    xor ecx, ecx
.col_lp:
    cmp ecx, 4
    jae .done
    mov eax, ecx
    shl eax, 4
    movups xmm4, [rdx + rax]
    movaps xmm0, xmm4
    shufps xmm0, xmm0, 0x00
    movups xmm5, [rsi + 0]
    mulps xmm0, xmm5
    movaps xmm1, xmm4
    shufps xmm1, xmm1, 0x55
    movups xmm5, [rsi + 16]
    mulps xmm1, xmm5
    addps xmm0, xmm1
    movaps xmm1, xmm4
    shufps xmm1, xmm1, 0xaa
    movups xmm5, [rsi + 32]
    mulps xmm1, xmm5
    addps xmm0, xmm1
    movaps xmm1, xmm4
    shufps xmm1, xmm1, 0xff
    movups xmm5, [rsi + 48]
    mulps xmm1, xmm5
    addps xmm0, xmm1
    movups [rdi + rax], xmm0
    inc ecx
    jmp .col_lp
.done:
    ret

// vfx_ease_f32(edi=mode(0=lin,1=in,2=out,3=inOut), xmm0=t) -> xmm0=eased(clamp(t,0,1))
vfx_ease_f32:
    xorps xmm1, xmm1
    maxss xmm0, xmm1
    minss xmm0, [rel vf_one]
    cmp edi, 1
    je .e_in
    cmp edi, 2
    je .e_out
    cmp edi, 3
    je .e_inout
    ret
.e_in:
    mulss xmm0, xmm0
    ret
.e_out:
    movss xmm1, [rel vf_one]
    subss xmm1, xmm0
    mulss xmm1, xmm1
    movss xmm0, [rel vf_one]
    subss xmm0, xmm1
    ret
.e_inout:
    // Smoothstep: t*t*(3 - 2*t)
    movss xmm1, xmm0
    mulss xmm1, xmm0
    movss xmm2, [rel vf_two]
    mulss xmm2, xmm0
    movss xmm0, [rel vf_three]
    subss xmm0, xmm2
    mulss xmm0, xmm1
    ret

// vfx_build_vp(rdi=Mat4* out_vp, rsi=f32* out_cam_basis(12 floats: R.xyz, U.xyz, F.xyz, camPos.xyz),
//              xmm0=yaw, xmm1=pitch, xmm2=dist, xmm3=tgt_y, xmm4=aspect)
vfx_build_vp:
    frame save rbx, r12, locals(cam_y: f32, cam_p: f32, cam_d: f32, cam_ty: f32, asp: f32, sy: f32, cy: f32, sp_v: f32, cp_v: f32), align 16
        mov rbx, rdi
        mov r12, rsi
        movss [rsp + frame.cam_y], xmm0
        movss [rsp + frame.cam_p], xmm1
        mulss xmm2, [rel vf_dist_fit]
        movss [rsp + frame.cam_d], xmm2
        movss [rsp + frame.cam_ty], xmm3
        movss [rsp + frame.asp], xmm4

        movss xmm0, [rsp + frame.cam_y]
        call m3d.sincos_f32
        movss [rsp + frame.sy], xmm0
        movss [rsp + frame.cy], xmm1

        movss xmm0, [rsp + frame.cam_p]
        call m3d.sincos_f32
        movss [rsp + frame.sp_v], xmm0
        movss [rsp + frame.cp_v], xmm1

        // Camera basis matching orbit_mvp_f32:
        //   R = (cy, 0, -sy)
        //   U = (sp*sy, cp, sp*cy)
        //   F (into screen, eye -> target) = (cp*sy, -sp, cp*cy)
        //   camPos (eye in world space) = target - dist * F = (-d*cp*sy, tgt_y + d*sp, -d*cp*cy)
        movss xmm5, [rsp + frame.cy]
        movss xmm6, [rsp + frame.sy]
        movss xmm7, [rsp + frame.cp_v]
        movss xmm8, [rsp + frame.sp_v]
        movss xmm9, [rel vf_neg1]

        // R = (cy, 0, -sy)
        movss [r12 + 0], xmm5
        xorps xmm10, xmm10
        movss [r12 + 4], xmm10
        movaps xmm11, xmm6
        mulss xmm11, xmm9
        movss [r12 + 8], xmm11

        // U = (sp*sy, cp, sp*cy)
        movaps xmm11, xmm8
        mulss xmm11, xmm6
        movss [r12 + 12], xmm11
        movss [r12 + 16], xmm7
        movaps xmm11, xmm8
        mulss xmm11, xmm5
        movss [r12 + 20], xmm11

        // F = (cp*sy, -sp, cp*cy)
        movaps xmm11, xmm7
        mulss xmm11, xmm6
        movss [r12 + 24], xmm11
        movaps xmm12, xmm8
        mulss xmm12, xmm9
        movss [r12 + 28], xmm12
        movaps xmm13, xmm7
        mulss xmm13, xmm5
        movss [r12 + 32], xmm13

        // camPos = (0, tgt_y, 0) - cam_d * F
        movss xmm10, [rsp + frame.cam_d]
        mulss xmm10, xmm9           // -cam_d
        movaps xmm14, xmm11
        mulss xmm14, xmm10
        movss [r12 + 36], xmm14     // camPos.x
        movaps xmm14, xmm12
        mulss xmm14, xmm10
        addss xmm14, [rsp + frame.cam_ty]
        movss [r12 + 40], xmm14     // camPos.y
        movaps xmm14, xmm13
        mulss xmm14, xmm10
        movss [r12 + 44], xmm14     // camPos.z

        // Build perspective VP via m3d.orbit_mvp_f32 (clip_z = proj_a*(view_z - zdist) + proj_z3)
        mov rdi, rbx
        movss xmm0, [rsp + frame.cam_y]
        movss xmm1, [rsp + frame.cam_p]
        movss xmm3, [rel vf_fov]
        movaps xmm2, xmm3
        divss xmm2, [rsp + frame.asp]
        movss xmm4, [rsp + frame.cam_d]
        movss xmm5, [rel vf_proj_a]
        movaps xmm6, xmm4
        subss xmm6, [rel vf_z_near]
        mulss xmm6, xmm5
        call m3d.orbit_mvp_f32

        // Shift target Y: col3 += col1 * (-tgt_y)
        movss xmm0, [rsp + frame.cam_ty]
        mulss xmm0, [rel vf_neg1]
        shufps xmm0, xmm0, 0x00
        movups xmm1, [rbx + 16]
        mulps xmm1, xmm0
        movups xmm2, [rbx + 48]
        addps xmm2, xmm1
        movups [rbx + 48], xmm2
    end
    ret

// vfx_build_model(rdi=Mat4* out_m, rsi=VfxLayer*, rdx=cam_basis_ptr,
//                 xmm0=px, xmm1=py, xmm2=pz, xmm3=scale, xmm4=ry, xmm5=rx, xmm6=rz)
// Supports full 3-axis Euler (Rz*Ry*Rx) AND camera-facing billboard (flags & 2, ring/disc in XZ faces camera)!
vfx_build_model:
    frame save rbx, r12, r13, locals(px: f32, py: f32, pz: f32, sx: f32, sy: f32, sz: f32, ry: f32, rx: f32, rz: f32, srx: f32, crx: f32, sry: f32, cry: f32, srz: f32, crz: f32), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        movss [rsp + frame.px], xmm0
        movss [rsp + frame.py], xmm1
        movss [rsp + frame.pz], xmm2
        movss [rsp + frame.ry], xmm4
        movss [rsp + frame.rx], xmm5
        movss [rsp + frame.rz], xmm6

        movss xmm0, [r12 + vdat.VfxLayer.size_x]
        mulss xmm0, xmm3
        movss [rsp + frame.sx], xmm0
        movss xmm0, [r12 + vdat.VfxLayer.size_y]
        mulss xmm0, xmm3
        movss [rsp + frame.sy], xmm0
        movss xmm0, [r12 + vdat.VfxLayer.size_z]
        mulss xmm0, xmm3
        movss [rsp + frame.sz], xmm0

        // Camera-facing billboard? (flags bit 1: map local X->R, local Y->-F, local Z->U so XZ ring faces camera!)
        test dword [r12 + vdat.VfxLayer.flags], 2
        jz .euler
        xorps xmm2, xmm2
        movss xmm0, [rsp + frame.sx]
        movss xmm1, [r13 + 0]
        mulss xmm1, xmm0
        movss [rbx + 0], xmm1
        movss xmm1, [r13 + 4]
        mulss xmm1, xmm0
        movss [rbx + 4], xmm1
        movss xmm1, [r13 + 8]
        mulss xmm1, xmm0
        movss [rbx + 8], xmm1
        movss [rbx + 12], xmm2

        movss xmm0, [rsp + frame.sy]
        mulss xmm0, [rel vf_neg1]
        movss xmm1, [r13 + 24]
        mulss xmm1, xmm0
        movss [rbx + 16], xmm1
        movss xmm1, [r13 + 28]
        mulss xmm1, xmm0
        movss [rbx + 20], xmm1
        movss xmm1, [r13 + 32]
        mulss xmm1, xmm0
        movss [rbx + 24], xmm1
        movss [rbx + 28], xmm2

        movss xmm0, [rsp + frame.sz]
        movss xmm1, [r13 + 12]
        mulss xmm1, xmm0
        movss [rbx + 32], xmm1
        movss xmm1, [r13 + 16]
        mulss xmm1, xmm0
        movss [rbx + 36], xmm1
        movss xmm1, [r13 + 20]
        mulss xmm1, xmm0
        movss [rbx + 40], xmm1
        movss [rbx + 44], xmm2
        jmp .set_pos

    .euler:
        movss xmm0, [rsp + frame.rx]
        call m3d.sincos_f32
        movss [rsp + frame.srx], xmm0
        movss [rsp + frame.crx], xmm1

        movss xmm0, [rsp + frame.ry]
        call m3d.sincos_f32
        movss [rsp + frame.sry], xmm0
        movss [rsp + frame.cry], xmm1

        movss xmm0, [rsp + frame.rz]
        call m3d.sincos_f32
        movss [rsp + frame.srz], xmm0
        movss [rsp + frame.crz], xmm1

        // Exact Three.js Euler('XYZ'): R = Rx(rx) * Ry(ry) * Rz(rz) * S(sx, sy, sz)
        // Col 0 (sx): r00 = cry*crz,  r10 = crx*srz + srx*sry*crz,  r20 = srx*srz - crx*sry*crz
        // Col 1 (sy): r01 = -cry*srz, r11 = crx*crz - srx*sry*srz,  r21 = srx*crz + crx*sry*srz
        // Col 2 (sz): r02 = sry,      r12 = -srx*cry,               r22 = crx*cry
        xorps xmm2, xmm2
        movss xmm7, [rsp + frame.sx]
        movss xmm0, [rsp + frame.cry]
        mulss xmm0, [rsp + frame.crz]
        mulss xmm0, xmm7
        movss [rbx + 0], xmm0
        movss xmm0, [rsp + frame.crx]
        mulss xmm0, [rsp + frame.srz]
        movss xmm1, [rsp + frame.srx]
        mulss xmm1, [rsp + frame.sry]
        mulss xmm1, [rsp + frame.crz]
        addss xmm0, xmm1
        mulss xmm0, xmm7
        movss [rbx + 4], xmm0
        movss xmm0, [rsp + frame.srx]
        mulss xmm0, [rsp + frame.srz]
        movss xmm1, [rsp + frame.crx]
        mulss xmm1, [rsp + frame.sry]
        mulss xmm1, [rsp + frame.crz]
        subss xmm0, xmm1
        mulss xmm0, xmm7
        movss [rbx + 8], xmm0
        movss [rbx + 12], xmm2

        movss xmm7, [rsp + frame.sy]
        movss xmm0, [rsp + frame.cry]
        mulss xmm0, [rsp + frame.srz]
        mulss xmm0, [rel vf_neg1]
        mulss xmm0, xmm7
        movss [rbx + 16], xmm0
        movss xmm0, [rsp + frame.crx]
        mulss xmm0, [rsp + frame.crz]
        movss xmm1, [rsp + frame.srx]
        mulss xmm1, [rsp + frame.sry]
        mulss xmm1, [rsp + frame.srz]
        subss xmm0, xmm1
        mulss xmm0, xmm7
        movss [rbx + 20], xmm0
        movss xmm0, [rsp + frame.srx]
        mulss xmm0, [rsp + frame.crz]
        movss xmm1, [rsp + frame.crx]
        mulss xmm1, [rsp + frame.sry]
        mulss xmm1, [rsp + frame.srz]
        addss xmm0, xmm1
        mulss xmm0, xmm7
        movss [rbx + 24], xmm0
        movss [rbx + 28], xmm2

        movss xmm7, [rsp + frame.sz]
        movss xmm0, [rsp + frame.sry]
        mulss xmm0, xmm7
        movss [rbx + 32], xmm0
        movss xmm0, [rsp + frame.srx]
        mulss xmm0, [rsp + frame.cry]
        mulss xmm0, [rel vf_neg1]
        mulss xmm0, xmm7
        movss [rbx + 36], xmm0
        movss xmm0, [rsp + frame.crx]
        mulss xmm0, [rsp + frame.cry]
        mulss xmm0, xmm7
        movss [rbx + 40], xmm0
        movss [rbx + 44], xmm2

    .set_pos:
        movss xmm0, [rsp + frame.px]
        movss [rbx + 48], xmm0
        movss xmm0, [rsp + frame.py]
        movss [rbx + 52], xmm0
        movss xmm0, [rsp + frame.pz]
        movss [rbx + 56], xmm0
        movss xmm0, [rel vf_one]
        movss [rbx + 60], xmm0
    end
    ret

// vfx_init(rdi=VfxEngine*, rsi=GpuDevice*, rdx=max_fb_bytes) -> rax=GPU_OK/-err
vfx_init:
    frame save rbx, r12, r13, r14, locals(td: gt.GpuTexDesc, sd: gt.GpuShaderDesc), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx

        mov rdi, rbx
        mov esi, VfxEngine.SIZE
        call mem.zero

        mov rdi, r12
        mov esi, VFX_SLAB_BYTES
        mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_SHADER_CODE | gt.GPU_MEM_CMD_BUFFER | gt.GPU_MEM_STORAGE_BUF
        lea rcx, [rbx + VfxEngine.slab]
        call gpu.slab_alloc
        test rax, rax
        jnz .done

        lea rdi, [rbx + VfxEngine.arena]
        lea rsi, [rbx + VfxEngine.slab]
        call gmem.gpu_arena_init
        test rax, rax
        jnz .done

        // 1. Z32 Depth (64 KiB aligned) + RGBA16F HDR color target (max_fb_bytes * 2!)
        lea rdi, [rbx + VfxEngine.arena]
        mov rsi, r13
        mov edx, 65536
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.depth_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        lea rdi, [rbx + VfxEngine.arena]
        mov rsi, r13
        shl rsi, 1                  // RGBA16F = 8 bytes/px
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.hdr_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        // 1b. 4-level FP16 Dual-Kawase bloom pyramid buffers (1/4, 1/16, 1/64, 1/256 of RGBA16F!)
        mov r14, r13
        shr r14, 1                  // mip0 max bytes = (max_fb_bytes*2)/4 = max_fb_bytes/2
        xor ecx, ecx
        push rcx
    .mip_alloc:
        pop rcx
        cmp ecx, 4
        jae .up_geo
        push rcx
        lea rdi, [rbx + VfxEngine.arena]
        mov rsi, r14
        add rsi, 4096
        mov edx, 256
        imul eax, ecx, gt.GpuBuffer.SIZE
        lea r8, [rbx + VfxEngine.bloom_mip]
        add r8, rax
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .mip_fail
        shr r14, 2
        pop rcx
        inc ecx
        push rcx
        jmp .mip_alloc
    .mip_fail:
        pop rcx
        jmp .done

    .up_geo:
        // 2. Upload baked VB, IB, and 57 x 512B RGBA8 ramp textures once!
        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vdat.VFXLAB_VB_BYTES
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.vb_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.vb_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vdat.vfx_vb_data]
        mov edx, vdat.VFXLAB_VB_BYTES
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vdat.VFXLAB_IB_BYTES
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.ib_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.ib_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vdat.vfx_ib_data]
        mov edx, vdat.VFXLAB_IB_BYTES
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vdat.VFXLAB_RAMPS_BYTES
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.ramps_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.ramps_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vdat.vfx_ramps_data]
        mov edx, vdat.VFXLAB_RAMPS_BYTES
        call mem.copy

        // 3. Build 57 GFX10.3 T#/S# texture descriptor slots (64x2 linear RGBA8, clamp)
        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vdat.VFXLAB_RAMP_COUNT * VFX_TEX_SLOT_SIZE + 256
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.tex_tbl_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        xor r14d, r14d
    .tex_lp:
        cmp r14d, vdat.VFXLAB_RAMP_COUNT
        jae .up_shaders
        mov rax, [rbx + VfxEngine.ramps_buf + gt.GpuBuffer.gpu_va]
        mov ecx, r14d
        shl ecx, 9
        add rax, rcx
        mov [rsp + frame.td + gt.GpuTexDesc.gpu_va], rax
        mov dword [rsp + frame.td + gt.GpuTexDesc.width], 64
        mov dword [rsp + frame.td + gt.GpuTexDesc.height], 2
        mov dword [rsp + frame.td + gt.GpuTexDesc.pitch], 256
        mov dword [rsp + frame.td + gt.GpuTexDesc.filter], gt.GPU_TEX_FILTER_LINEAR
        mov dword [rsp + frame.td + gt.GpuTexDesc.wrap], gt.GPU_TEX_WRAP_CLAMP
        imul eax, r14d, VFX_TEX_SLOT_SIZE
        mov rdi, [rbx + VfxEngine.tex_tbl_buf + gt.GpuBuffer.cpu_va]
        add rdi, rax
        lea rsi, [rsp + frame.td]
        call gpu.tex_write_desc
        test rax, rax
        jnz .done
        inc r14d
        jmp .tex_lp

    .up_shaders:
        // 4. Upload all 9 VS/FS binaries (256B aligned) + 4 FP16 Dual-Kawase compute pipelines
        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_grid_vs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.grid_vs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.grid_vs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_grid_vs_bin]
        mov edx, vsh.vfx_grid_vs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_grid_fs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.grid_fs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.grid_fs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_grid_fs_bin]
        mov edx, vsh.vfx_grid_fs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_occ_vs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.occ_vs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.occ_vs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_occ_vs_bin]
        mov edx, vsh.vfx_occ_vs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_occ_fs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.occ_fs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.occ_fs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_occ_fs_bin]
        mov edx, vsh.vfx_occ_fs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_surf_vs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.surf_vs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.surf_vs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_surf_vs_bin]
        mov edx, vsh.vfx_surf_vs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_rib_vs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.rib_vs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.rib_vs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_rib_vs_bin]
        mov edx, vsh.vfx_rib_vs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_surf_fs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.surf_fs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.surf_fs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_surf_fs_bin]
        mov edx, vsh.vfx_surf_fs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_part_vs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.part_vs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.part_vs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_part_vs_bin]
        mov edx, vsh.vfx_part_vs_SIZE
        call mem.copy

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, vsh.vfx_part_fs_SIZE
        mov edx, 256
        mov ecx, gt.GPU_MEM_SHADER_CODE
        lea r8, [rbx + VfxEngine.part_fs_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done
        mov rdi, [rbx + VfxEngine.part_fs_buf + gt.GpuBuffer.cpu_va]
        lea rsi, [rel vsh.vfx_part_fs_bin]
        mov edx, vsh.vfx_part_fs_SIZE
        call mem.copy

        // Create 4 FP16 Dual-Kawase bloom compute pipelines
        lea rdi, [rsp + frame.sd]
        mov esi, gt.GpuShaderDesc.SIZE
        call mem.zero
        lea rax, [rel vsh.vfx_bloom_pre_cs_bin]
        mov [rsp + frame.sd + gt.GpuShaderDesc.code_ptr], rax
        mov qword [rsp + frame.sd + gt.GpuShaderDesc.code_bytes], vsh.vfx_bloom_pre_cs_SIZE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.instr_units], vsh.vfx_bloom_pre_cs_INSTRLEN
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.full_regs], vsh.vfx_bloom_pre_cs_FULLREGS
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.const_vec4s], vsh.vfx_bloom_pre_cs_CONSTVEC4S
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.buf_cbase], vsh.vfx_bloom_pre_cs_BUF_CBASE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.user_cbase], vsh.vfx_bloom_pre_cs_USER_CBASE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.branchstack], vsh.vfx_bloom_pre_cs_BRANCHSTACK
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.local_x], vsh.vfx_bloom_pre_cs_LOCAL_X
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.local_y], vsh.vfx_bloom_pre_cs_LOCAL_Y
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.local_z], vsh.vfx_bloom_pre_cs_LOCAL_Z
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.num_bufs], vsh.vfx_bloom_pre_cs_NUM_BUFS
        lea rdi, [rbx + VfxEngine.bloom_pre_p]
        lea rsi, [rsp + frame.sd]
        lea rdx, [rbx + VfxEngine.arena]
        call gpu.pipeline_create
        test rax, rax
        jnz .done

        lea rax, [rel vsh.vfx_bloom_down_cs_bin]
        mov [rsp + frame.sd + gt.GpuShaderDesc.code_ptr], rax
        mov qword [rsp + frame.sd + gt.GpuShaderDesc.code_bytes], vsh.vfx_bloom_down_cs_SIZE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.instr_units], vsh.vfx_bloom_down_cs_INSTRLEN
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.full_regs], vsh.vfx_bloom_down_cs_FULLREGS
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.const_vec4s], vsh.vfx_bloom_down_cs_CONSTVEC4S
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.branchstack], vsh.vfx_bloom_down_cs_BRANCHSTACK
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.num_bufs], vsh.vfx_bloom_down_cs_NUM_BUFS
        lea rdi, [rbx + VfxEngine.bloom_down_p]
        lea rsi, [rsp + frame.sd]
        lea rdx, [rbx + VfxEngine.arena]
        call gpu.pipeline_create
        test rax, rax
        jnz .done

        lea rax, [rel vsh.vfx_bloom_up_cs_bin]
        mov [rsp + frame.sd + gt.GpuShaderDesc.code_ptr], rax
        mov qword [rsp + frame.sd + gt.GpuShaderDesc.code_bytes], vsh.vfx_bloom_up_cs_SIZE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.instr_units], vsh.vfx_bloom_up_cs_INSTRLEN
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.full_regs], vsh.vfx_bloom_up_cs_FULLREGS
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.const_vec4s], vsh.vfx_bloom_up_cs_CONSTVEC4S
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.branchstack], vsh.vfx_bloom_up_cs_BRANCHSTACK
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.num_bufs], vsh.vfx_bloom_up_cs_NUM_BUFS
        lea rdi, [rbx + VfxEngine.bloom_up_p]
        lea rsi, [rsp + frame.sd]
        lea rdx, [rbx + VfxEngine.arena]
        call gpu.pipeline_create
        test rax, rax
        jnz .done

        lea rax, [rel vsh.vfx_bloom_comp_cs_bin]
        mov [rsp + frame.sd + gt.GpuShaderDesc.code_ptr], rax
        mov qword [rsp + frame.sd + gt.GpuShaderDesc.code_bytes], vsh.vfx_bloom_comp_cs_SIZE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.instr_units], vsh.vfx_bloom_comp_cs_INSTRLEN
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.full_regs], vsh.vfx_bloom_comp_cs_FULLREGS
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.const_vec4s], vsh.vfx_bloom_comp_cs_CONSTVEC4S
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.branchstack], vsh.vfx_bloom_comp_cs_BRANCHSTACK
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.num_bufs], vsh.vfx_bloom_comp_cs_NUM_BUFS
        lea rdi, [rbx + VfxEngine.bloom_comp_p]
        lea rsi, [rsp + frame.sd]
        lea rdx, [rbx + VfxEngine.arena]
        call gpu.pipeline_create
        test rax, rax
        jnz .done

        // 5. Double-buffered GFX IBs (32 KiB each) + per-layer VS/FS UBO rings (16 * 256B)
        xor r14d, r14d
    .slot_lp:
        cmp r14d, 2
        jae .ok
        lea rdi, [rbx + VfxEngine.arena]
        mov esi, 32768
        mov edx, 256
        mov ecx, gt.GPU_MEM_CMD_BUFFER
        imul eax, r14d, gt.GpuBuffer.SIZE
        lea r8, [rbx + VfxEngine.gfx_ib_buf]
        add r8, rax
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, VFX_MAX_LAYERS_FRAME * VFX_UBO_STRIDE
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        imul eax, r14d, gt.GpuBuffer.SIZE
        lea r8, [rbx + VfxEngine.vs_ubo_buf]
        add r8, rax
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        lea rdi, [rbx + VfxEngine.arena]
        mov esi, VFX_MAX_LAYERS_FRAME * VFX_UBO_STRIDE
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        imul eax, r14d, gt.GpuBuffer.SIZE
        lea r8, [rbx + VfxEngine.fs_ubo_buf]
        add r8, rax
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        inc r14d
        jmp .slot_lp
    .ok:
        xor eax, eax
    .done:
    end
    ret

// vfx_destroy(rdi=VfxEngine*, rsi=GpuDevice*)
vfx_destroy:
    frame save rbx, align 16
        mov rbx, rdi
        cmp qword [rbx + VfxEngine.slab + gt.GpuSlab.gpu_va], 0
        je .done
        mov rdi, rsi
        lea rsi, [rbx + VfxEngine.slab]
        call gpu.slab_free
    .done:
    end
    ret

// vfx_render_frame(rdi=VfxEngine*, rsi=GpuDevice*, rdx=out_bloom_cb(GpuCmdBuf*), rcx=params_ptr,
//                  r8d=preset_idx, r9d=slot) -> rax=GPU_OK/-err
vfx_render_frame:
    frame save rbx, r12, r13, r14, r15, locals(pass: gt.GpuRenderPass, disp: gt.GpuDispatch, vp: m3d.Mat4, mdl: m3d.Mat4, mvp: m3d.Mat4, cam_basis: f32[12], pr_ptr: u64, par_ptr: u64, out_cb: u64, dev_ptr: u64, slot_id: u32, layer_i: u32, layer_end: u32, draw_k: u32, t_loop: f32, local_t: f32, t_norm: f32, vis_v: f32, mw: u32[4], mh: u32[4]), align 16
        mov rbx, rdi
        mov [rsp + frame.dev_ptr], rsi
        mov [rsp + frame.out_cb], rdx
        mov [rsp + frame.par_ptr], rcx
        mov [rsp + frame.slot_id], r9d

        imul eax, r8d, vdat.VfxPreset.SIZE
        lea r12, [rel vdat.vfx_presets]
        add r12, rax
        mov [rsp + frame.pr_ptr], r12

        // t_loop = fmod(anim_time, preset.duration)
        movss xmm0, [rcx + 20]
        movss xmm1, [r12 + vdat.VfxPreset.duration]
        divss xmm0, xmm1
        cvttss2si eax, xmm0
        cvtsi2ss xmm2, eax
        mulss xmm2, xmm1
        movss xmm0, [rcx + 20]
        subss xmm0, xmm2
        xorps xmm3, xmm3
        maxss xmm0, xmm3
        movss [rsp + frame.t_loop], xmm0

        // Build VP matrix + camera basis (R, U, F, camPos) from preset default cam + interactive orbit!
        movss xmm0, [r12 + vdat.VfxPreset.cam_theta]
        addss xmm0, [rcx + 24]
        movss xmm1, [rel vf_half_pi]
        subss xmm1, [r12 + vdat.VfxPreset.cam_phi]
        addss xmm1, [rcx + 28]
        minss xmm1, [rel vf_max_el]
        maxss xmm1, [rel vf_min_el]
        movss xmm2, [r12 + vdat.VfxPreset.cam_dist]
        mulss xmm2, [rcx + 32]
        movss xmm3, [r12 + vdat.VfxPreset.cam_tgt_y]
        cvtsi2ss xmm4, dword [rcx + 16]
        cvtsi2ss xmm5, dword [rcx + 12]
        divss xmm4, xmm5
        lea rdi, [rsp + frame.vp]
        lea rsi, [rsp + frame.cam_basis]
        call vfx_build_vp

        // Begin GFX command buffer g_vfx.gfx_cb[slot]
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuCmdBuf.SIZE
        lea r13, [rbx + VfxEngine.gfx_cb]
        add r13, rax
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        lea rsi, [rbx + VfxEngine.gfx_ib_buf]
        add rsi, rax
        mov rdi, r13
        call gpu.cmd_begin
        test rax, rax
        jnz .done

        // ---- Draw 0: Clear RGBA16F HDR target (to 0) + Z32 depth (to 1.0) & draw studio 3D floor grid ----
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        mov rdi, [rbx + VfxEngine.vs_ubo_buf + rax + gt.GpuBuffer.cpu_va]
        lea rsi, [rsp + frame.vp]
        mov edx, 64
        call mem.copy

        lea rdi, [rsp + frame.pass]
        mov esi, gt.GpuRenderPass.SIZE
        call mem.zero
        mov r14, [rsp + frame.par_ptr]
        mov rax, [rbx + VfxEngine.hdr_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.color_gpu_va], rax
        mov eax, [r14 + 8]
        mov [rsp + frame.pass + gt.GpuRenderPass.width], eax
        mov eax, [r14 + 12]
        mov [rsp + frame.pass + gt.GpuRenderPass.height], eax
        mov rax, [rbx + VfxEngine.depth_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.depth_gpu_va], rax
        mov rax, [rbx + VfxEngine.grid_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_grid_vs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_num_params], 1
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        mov rax, [rbx + VfxEngine.vs_ubo_buf + rax + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_unif_gpu_va], rax
        mov rax, [rbx + VfxEngine.grid_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.fs_vgprs], vsh.vfx_grid_fs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.cull_mode], gt.GPU_CULL_NONE
        mov rax, [rbx + VfxEngine.vb_buf + gt.GpuBuffer.gpu_va]
        add rax, vdat.VFXLAB_GRID_VB_OFF
        mov [rsp + frame.pass + gt.GpuRenderPass.vb_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vb_stride], 48
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vertex_count], vdat.VFXLAB_GRID_IDX_CNT
        mov dword [rsp + frame.pass + gt.GpuRenderPass.color_swap], gt.GPU_COLOR_RGBA16F
        mov rax, [rbx + VfxEngine.ib_buf + gt.GpuBuffer.gpu_va]
        add rax, vdat.VFXLAB_GRID_IB_OFF
        mov [rsp + frame.pass + gt.GpuRenderPass.idx_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.idx_type], gt.GPU_IDX_U32
        mov dword [rsp + frame.pass + gt.GpuRenderPass.pass_flags], gt.GPU_PASS_CLEAR_COLOR | gt.GPU_PASS_CLEAR_DEPTH | gt.GPU_PASS_NO_FLUSH | gt.GPU_PASS_DEPTH_NO_WRITE
        mov dword [rsp + frame.pass + gt.GpuRenderPass.clear_color], 0
        mov dword [rsp + frame.pass + gt.GpuRenderPass.clear_depth], VFX_Z_CLEAR

        mov rdi, r13
        lea rsi, [rsp + frame.pass]
        call gpu.cmd_begin_pass
        test rax, rax
        jnz .done

        // ---- Draw all active layers into linear RGBA16F with hardware FP16 blending! ----
        mov r12, [rsp + frame.pr_ptr]
        mov eax, [r12 + vdat.VfxPreset.first_layer]
        mov [rsp + frame.layer_i], eax
        add eax, [r12 + vdat.VfxPreset.layer_count]
        mov [rsp + frame.layer_end], eax
        mov dword [rsp + frame.draw_k], 1

    .layer_lp:
        mov eax, [rsp + frame.layer_i]
        cmp eax, [rsp + frame.layer_end]
        jae .end_gfx
        cmp dword [rsp + frame.draw_k], VFX_MAX_LAYERS_FRAME
        jae .end_gfx

        shl eax, 9                  // * 512 bytes (VfxLayer.SIZE == 512!)
        lea r15, [rel vdat.vfx_layers]
        add r15, rax

        // Active window check
        movss xmm0, [rsp + frame.t_loop]
        subss xmm0, [r15 + vdat.VfxLayer.start_t]
        movss [rsp + frame.local_t], xmm0
        test dword [r15 + vdat.VfxLayer.flags], 1
        jnz .layer_active
        xorps xmm1, xmm1
        comiss xmm0, xmm1
        jb .layer_nx
        movss xmm2, [r15 + vdat.VfxLayer.dur_t]
        addss xmm2, [r15 + vdat.VfxLayer.life_max]
        comiss xmm0, xmm2
        ja .layer_nx

    .layer_active:
        movss xmm0, [rsp + frame.local_t]
        divss xmm0, [r15 + vdat.VfxLayer.dur_t]
        xorps xmm1, xmm1
        maxss xmm0, xmm1
        minss xmm0, [rel vf_one]
        movss [rsp + frame.t_norm], xmm0

        // Sample vis_k[0..7]
        movss xmm1, xmm0
        mulss xmm1, [rel vf_seven]
        cvttss2si eax, xmm1
        cmp eax, 7
        jb .vis_ok
        mov eax, 6
    .vis_ok:
        cvtsi2ss xmm2, eax
        subss xmm1, xmm2
        movss xmm3, [r15 + vdat.VfxLayer.vis_k + rax * 4]
        movss xmm4, [r15 + vdat.VfxLayer.vis_k + rax * 4 + 4]
        subss xmm4, xmm3
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss [rsp + frame.vis_v], xmm3

        // Locate VS and FS UBO slice for draw_k (256B per draw!)
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        mov ecx, [rsp + frame.draw_k]
        shl ecx, 8                  // * 256 bytes
        mov r14, [rbx + VfxEngine.vs_ubo_buf + rax + gt.GpuBuffer.cpu_va]
        add r14, rcx
        mov rdx, [rbx + VfxEngine.fs_ubo_buf + rax + gt.GpuBuffer.cpu_va]
        add rdx, rcx

        mov eax, [r15 + vdat.VfxLayer.kind]
        cmp eax, 2
        je .draw_particles
        cmp eax, 3
        je .draw_occluder
        cmp eax, 1
        je .is_ribbon

        // ---- Mesh (kind=0): interpolate pos_k -> Model + MVP = VP * Model ----
        movss xmm1, [rsp + frame.t_norm]
        mulss xmm1, [rel vf_seven]
        cvttss2si eax, xmm1
        cmp eax, 7
        jb .pk_ok
        mov eax, 6
    .pk_ok:
        cvtsi2ss xmm2, eax
        subss xmm1, xmm2
        shl eax, 4
        movups xmm3, [r15 + vdat.VfxLayer.pos_k + rax]
        movups xmm4, [r15 + vdat.VfxLayer.pos_k + rax + 16]
        subps xmm4, xmm3
        shufps xmm1, xmm1, 0x00
        mulps xmm4, xmm1
        addps xmm3, xmm4

        movaps xmm0, xmm3
        movaps xmm1, xmm3
        shufps xmm1, xmm1, 0x55
        movaps xmm2, xmm3
        shufps xmm2, xmm2, 0xaa
        shufps xmm3, xmm3, 0xff

        movss xmm4, [r15 + vdat.VfxLayer.spin_rad]
        mulss xmm4, [rsp + frame.local_t]
        addss xmm4, [r15 + vdat.VfxLayer.rot_y]
        movss xmm5, [r15 + vdat.VfxLayer.rot_x]
        movss xmm6, [r15 + vdat.VfxLayer.rot_z]

        push rdx
        lea rdi, [rsp + 8 + frame.mdl]
        mov rsi, r15
        lea rdx, [rsp + 8 + frame.cam_basis]
        call vfx_build_model
        mov rdi, r14
        lea rsi, [rsp + 8 + frame.vp]
        lea rdx, [rsp + 8 + frame.mdl]
        call vfx_mat4_mul
        pop rdx

        // vfx_surf_vs uniforms u16..u25
        movss xmm0, [rsp + frame.local_t]
        movss [r14 + 64], xmm0      // u16 = uTime
        movss xmm0, [rsp + frame.t_norm]
        movss [r14 + 68], xmm0      // u17 = uT
        movss xmm0, [r15 + vdat.VfxLayer.twist]
        movss [r14 + 72], xmm0      // u18 = uTwist
        movss xmm0, [r15 + vdat.VfxLayer.wobble]
        movss [r14 + 76], xmm0      // u19 = uWobble
        movss xmm0, [r15 + vdat.VfxLayer.wob_tile]
        movss [r14 + 80], xmm0      // u20 = uWobTile
        movss xmm0, [r15 + vdat.VfxLayer.wob_speed]
        movss [r14 + 84], xmm0      // u21 = uWobSpeed
        movss xmm0, [r15 + vdat.VfxLayer.per1]
        movss [r14 + 88], xmm0      // u22 = uPer1
        movss xmm0, [rsp + frame.cam_basis + 24]
        movss [r14 + 92], xmm0      // u23 = camF.x
        movss xmm0, [rsp + frame.cam_basis + 28]
        movss [r14 + 96], xmm0      // u24 = camF.y
        movss xmm0, [rsp + frame.cam_basis + 32]
        movss [r14 + 100], xmm0     // u25 = camF.z

        mov rax, [rbx + VfxEngine.surf_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_surf_vs_FULLREGS
        jmp .fill_surf_fs

    .is_ribbon:
        // ---- Live GPU Catmull-Rom Ribbon (kind=1): vfx_rib_vs (u0..u35)! ----
        push rdx
        mov rdi, r14
        lea rsi, [rsp + 8 + frame.vp]
        mov edx, 64
        call mem.copy
        pop rdx

        movss xmm0, [rsp + frame.local_t]
        movss [r14 + 64], xmm0      // u16 = uTime
        movss xmm0, [rsp + frame.t_norm]
        movss [r14 + 68], xmm0      // u17 = uT

        // Eased uHead (u18) and uTail (u19) matching RibbonFX.update()!
        test dword [r15 + vdat.VfxLayer.flags], 4
        jz .rib_travel
        movss xmm0, [rel vf_one]
        movss [r14 + 72], xmm0      // uHead = 1.0
        xorps xmm0, xmm0
        movss [r14 + 76], xmm0      // uTail = 0.0
        movss xmm0, [rel vf_big]
        movss [r14 + 80], xmm0      // uLen = 1000.0
        jmp .rib_params
    .rib_travel:
        mov edi, [r15 + vdat.VfxLayer.flags]
        shr edi, 3
        and edi, 3                  // pathEase mode
        movss xmm0, [rsp + frame.t_norm]
        movss xmm3, [r15 + vdat.VfxLayer.travel]
        maxss xmm3, [rel vf_eps]
        divss xmm0, xmm3
        call vfx_ease_f32
        movss [r14 + 72], xmm0      // uHead
        movss xmm0, [rsp + frame.t_norm]
        subss xmm0, [r15 + vdat.VfxLayer.tail_delay]
        divss xmm0, xmm3
        call vfx_ease_f32
        movss [r14 + 76], xmm0      // uTail
        movss xmm0, [r15 + vdat.VfxLayer.rib_len]
        movss [r14 + 80], xmm0      // uLen

    .rib_params:
        movss xmm0, [r15 + vdat.VfxLayer.rib_width]
        movss [r14 + 84], xmm0      // u21 = uWidth
        movss xmm0, [r15 + vdat.VfxLayer.rib_strands]
        movss [r14 + 88], xmm0      // u22 = uStrands
        movss xmm0, [r15 + vdat.VfxLayer.helix_r]
        movss [r14 + 92], xmm0      // u23 = uHelixR
        movss xmm0, [r15 + vdat.VfxLayer.helix_turns]
        movss [r14 + 96], xmm0      // u24 = uHelixTurns
        movss xmm0, [r15 + vdat.VfxLayer.helix_spin]
        movss [r14 + 100], xmm0     // u25 = uHelixSpin
        movss xmm0, [r15 + vdat.VfxLayer.jit_amp]
        movss [r14 + 104], xmm0     // u26 = uJitAmp
        movss xmm0, [r15 + vdat.VfxLayer.jit_freq]
        movss [r14 + 108], xmm0     // u27 = uJitFreq
        movss xmm0, [r15 + vdat.VfxLayer.jit_rate]
        movss [r14 + 112], xmm0     // u28 = uJitRate
        movss xmm0, [r15 + vdat.VfxLayer.pin]
        movss [r14 + 116], xmm0     // u29 = uPin
        movss xmm0, [r15 + vdat.VfxLayer.strand_var]
        movss [r14 + 120], xmm0     // u30 = uStrandVar
        mov eax, [r15 + vdat.VfxLayer.flags]
        shr eax, 5
        and eax, 3
        cvtsi2ss xmm0, eax
        movss [r14 + 124], xmm0     // u31 = uFace
        movss xmm0, [rsp + frame.cam_basis + 36]
        movss [r14 + 128], xmm0     // u32 = camPos.x
        movss xmm0, [rsp + frame.cam_basis + 40]
        movss [r14 + 132], xmm0     // u33 = camPos.y
        movss xmm0, [rsp + frame.cam_basis + 44]
        movss [r14 + 136], xmm0     // u34 = camPos.z
        movss xmm0, [r15 + vdat.VfxLayer.anchor]
        movss [r14 + 140], xmm0     // u35 = uAnchor

        mov rax, [rbx + VfxEngine.rib_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_rib_vs_FULLREGS

    .fill_surf_fs:
        // Fill exact G_SURF FS UBO (u0..u36) at rdx!
        movss xmm0, [rsp + frame.local_t]
        movss [rdx + 0], xmm0
        movss xmm0, [rsp + frame.t_norm]
        movss [rdx + 4], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.tile_x]
        movss [rdx + 8], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.tile_y]
        movss [rdx + 12], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.scroll_x]
        movss [rdx + 16], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.scroll_y]
        movss [rdx + 20], xmm0
        cvtsi2ss xmm0, dword [r15 + vdat.VfxLayer.noise_type]
        movss [rdx + 24], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.cut]
        movss [rdx + 28], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.fill]
        movss [rdx + 32], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.soft]
        movss [rdx + 36], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.edge_boost]
        movss [rdx + 40], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.core]
        movss [rdx + 44], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.core_thr]
        movss [rdx + 48], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.bands]
        movss [rdx + 52], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.intensity]
        movss [rdx + 56], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.additive]
        movss [rdx + 60], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.alpha]
        movss [rdx + 64], xmm0
        cvtsi2ss xmm0, dword [r15 + vdat.VfxLayer.grad_map]
        movss [rdx + 68], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.fade_v0]
        movss [rdx + 72], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.fade_v1]
        movss [rdx + 76], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.fresnel]
        movss [rdx + 80], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.fres_pow]
        movss [rdx + 84], xmm0
        movss xmm0, [rsp + frame.vis_v]
        movss [rdx + 88], xmm0
        cvtsi2ss xmm0, dword [r15 + vdat.VfxLayer.kind]
        movss [rdx + 92], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.contrast]
        movss [rdx + 96], xmm0      // u24
        movss xmm0, [r15 + vdat.VfxLayer.distort]
        movss [rdx + 100], xmm0     // u25
        movss xmm0, [r15 + vdat.VfxLayer.skew]
        movss [rdx + 104], xmm0     // u26
        movss xmm0, [r15 + vdat.VfxLayer.edge_w]
        movss [rdx + 108], xmm0     // u27
        movss xmm0, [r15 + vdat.VfxLayer.tile2_x]
        movss [rdx + 112], xmm0     // u28
        movss xmm0, [r15 + vdat.VfxLayer.tile2_y]
        movss [rdx + 116], xmm0     // u29
        movss xmm0, [r15 + vdat.VfxLayer.scroll2_x]
        movss [rdx + 120], xmm0     // u30
        movss xmm0, [r15 + vdat.VfxLayer.scroll2_y]
        movss [rdx + 124], xmm0     // u31
        movss xmm0, [r15 + vdat.VfxLayer.per1]
        movss [rdx + 128], xmm0     // u32
        movss xmm0, [r15 + vdat.VfxLayer.per2]
        movss [rdx + 132], xmm0     // u33
        movss xmm0, [r15 + vdat.VfxLayer.edge_pow]
        movss [rdx + 136], xmm0     // u34
        movss xmm0, [r15 + vdat.VfxLayer.tail_erode]
        movss [rdx + 140], xmm0     // u35
        movss xmm0, [r15 + vdat.VfxLayer.bias]
        movss [rdx + 144], xmm0     // u36

        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_num_params], 2
        mov rax, [rbx + VfxEngine.surf_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.fs_vgprs], vsh.vfx_surf_fs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.pass_flags], VFX_LAYER_PASS_FLAGS
        jmp .emit_layer_draw

    .draw_occluder:
        // ---- Opaque Depth-Writing Occluder Sphere (kind=3, Black Hole Event Horizon!) ----
        movups xmm3, [r15 + vdat.VfxLayer.pos_k]
        movaps xmm0, xmm3
        movaps xmm1, xmm3
        shufps xmm1, xmm1, 0x55
        movaps xmm2, xmm3
        shufps xmm2, xmm2, 0xaa
        movss xmm3, [rel vf_one]
        xorps xmm4, xmm4
        xorps xmm5, xmm5
        xorps xmm6, xmm6
        push rdx
        lea rdi, [rsp + 8 + frame.mdl]
        mov rsi, r15
        lea rdx, [rsp + 8 + frame.cam_basis]
        call vfx_build_model
        mov rdi, r14
        lea rsi, [rsp + 8 + frame.vp]
        lea rdx, [rsp + 8 + frame.mdl]
        call vfx_mat4_mul
        pop rdx

        mov rax, [rbx + VfxEngine.occ_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_occ_vs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_num_params], 1
        mov rax, [rbx + VfxEngine.occ_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.fs_vgprs], vsh.vfx_occ_fs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.pass_flags], VFX_OCC_PASS_FLAGS
        jmp .emit_layer_draw

    .draw_particles:
        // ---- Full-Count Particle Layer (kind=2): rotAx + 3D curl turb + analytical velocity stretch! ----
        push rdx
        mov rdi, r14
        lea rsi, [rsp + 8 + frame.vp]
        mov edx, 64
        call mem.copy
        pop rdx

        // u16..u18 = camRight, u19..u21 = camUp
        movss xmm0, [rsp + frame.cam_basis + 0]
        movss [r14 + 64], xmm0
        movss xmm0, [rsp + frame.cam_basis + 4]
        movss [r14 + 68], xmm0
        movss xmm0, [rsp + frame.cam_basis + 8]
        movss [r14 + 72], xmm0
        movss xmm0, [rsp + frame.cam_basis + 12]
        movss [r14 + 76], xmm0
        movss xmm0, [rsp + frame.cam_basis + 16]
        movss [r14 + 80], xmm0
        movss xmm0, [rsp + frame.cam_basis + 20]
        movss [r14 + 84], xmm0
        // u22..u39 = time, dur, loop, drag, gravity, orbit, converge, stretch, spinRad, turbAmp/Freq/Speed, axis.xyz, emit.xyz
        movss xmm0, [rsp + frame.local_t]
        movss [r14 + 88], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.dur_t]
        movss [r14 + 92], xmm0
        mov eax, [r15 + vdat.VfxLayer.flags]
        and eax, 1
        cvtsi2ss xmm0, eax
        movss [r14 + 96], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.drag]
        movss [r14 + 100], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.gravity]
        movss [r14 + 104], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.orbit]
        movss [r14 + 108], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.converge]
        movss [r14 + 112], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.stretch]
        movss [r14 + 116], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.spin_rad]
        movss [r14 + 120], xmm0     // u30 = spinRad
        movss xmm0, [r15 + vdat.VfxLayer.turb_amp]
        movss [r14 + 124], xmm0     // u31 = turbAmp
        movss xmm0, [r15 + vdat.VfxLayer.turb_freq]
        movss [r14 + 128], xmm0     // u32 = turbFreq
        movss xmm0, [r15 + vdat.VfxLayer.turb_speed]
        movss [r14 + 132], xmm0     // u33 = turbSpeed
        movss xmm0, [r15 + vdat.VfxLayer.axis_x]
        movss [r14 + 136], xmm0     // u34 = axis.x
        movss xmm0, [r15 + vdat.VfxLayer.axis_y]
        movss [r14 + 140], xmm0     // u35 = axis.y
        movss xmm0, [r15 + vdat.VfxLayer.axis_z]
        movss [r14 + 144], xmm0     // u36 = axis.z
        movss xmm0, [r15 + vdat.VfxLayer.emit_x]
        movss [r14 + 148], xmm0     // u37 = emit.x
        movss xmm0, [r15 + vdat.VfxLayer.emit_y]
        movss [r14 + 152], xmm0     // u38 = emit.y
        movss xmm0, [r15 + vdat.VfxLayer.emit_z]
        movss [r14 + 156], xmm0     // u39 = emit.z

        // Particle FS UBO u0..u10 at rdx
        cvtsi2ss xmm0, dword [r15 + vdat.VfxLayer.noise_type]
        movss [rdx + 0], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.soft]
        movss [rdx + 4], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.halo]
        movss [rdx + 8], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.dissolve]
        movss [rdx + 12], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.core]
        movss [rdx + 16], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.intensity]
        movss [rdx + 20], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.additive]
        movss [rdx + 24], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.shade]
        movss [rdx + 28], xmm0
        movss xmm0, [rsp + frame.local_t]
        movss [rdx + 32], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.alpha]
        movss [rdx + 36], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.flicker]
        movss [rdx + 40], xmm0      // u10 = flicker

        mov rax, [rbx + VfxEngine.part_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_part_vs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_num_params], 1
        mov rax, [rbx + VfxEngine.part_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.fs_vgprs], vsh.vfx_part_fs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.pass_flags], VFX_LAYER_PASS_FLAGS

    .emit_layer_draw:
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        mov ecx, [rsp + frame.draw_k]
        shl ecx, 8                  // * 256 bytes
        mov r8, [rbx + VfxEngine.vs_ubo_buf + rax + gt.GpuBuffer.gpu_va]
        add r8, rcx
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_unif_gpu_va], r8
        mov r8, [rbx + VfxEngine.fs_ubo_buf + rax + gt.GpuBuffer.gpu_va]
        add r8, rcx
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_unif_gpu_va], r8

        mov eax, [r15 + vdat.VfxLayer.ramp_idx]
        imul eax, eax, VFX_TEX_SLOT_SIZE
        add rax, [rbx + VfxEngine.tex_tbl_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_tex_table_gpu_va], rax

        mov eax, [r15 + vdat.VfxLayer.vb_off]
        add rax, [rbx + VfxEngine.vb_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vb_gpu_va], rax
        mov eax, [r15 + vdat.VfxLayer.ib_off]
        add rax, [rbx + VfxEngine.ib_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.idx_gpu_va], rax
        mov eax, [r15 + vdat.VfxLayer.idx_count]
        mov [rsp + frame.pass + gt.GpuRenderPass.vertex_count], eax

        mov rdi, r13
        lea rsi, [rsp + frame.pass]
        call gpu.cmd_begin_pass
        test rax, rax
        jnz .done

        add dword [rsp + frame.draw_k], 1
    .layer_nx:
        add dword [rsp + frame.layer_i], 1
        jmp .layer_lp

    .end_gfx:
        // Flush RGBA16F HDR color/depth caches and submit 3D pass on GPU_QUEUE_GFX
        mov rdi, r13
        xor esi, esi
        call gpu.cmd_end_pass
        test rax, rax
        jnz .done

        mov rdi, [rsp + frame.dev_ptr]
        mov rsi, r13
        xor edx, edx
        xor ecx, ecx
        lea r8, [rbx + VfxEngine.gfx_fence]
        call gpu.submit_queue
        test rax, rax
        jnz .done

        mov rdi, [rsp + frame.dev_ptr]
        lea rsi, [rbx + VfxEngine.gfx_fence]
        mov rdx, -1
        call gpu.wait_fence
        test rax, rax
        jnz .done

        // ---- Pass 2: 4-Level FP16 Dual-Kawase HDR Bloom + Exact COMP_FS Shoulder Tonemap ----
        // Compute mip dimensions mw[0..3], mh[0..3] (clamped >= 2)
        mov r14, [rsp + frame.par_ptr]
        mov eax, [r14 + 8]          // gpu_w
        mov edx, [r14 + 12]         // gpu_h
        xor ecx, ecx
    .dim_lp:
        shr eax, 1
        cmp eax, 2
        jae .dw_ok
        mov eax, 2
    .dw_ok:
        shr edx, 1
        cmp edx, 2
        jae .dh_ok
        mov edx, 2
    .dh_ok:
        mov [rsp + frame.mw + rcx * 4], eax
        mov [rsp + frame.mh + rcx * 4], edx
        inc ecx
        cmp ecx, 4
        jb .dim_lp

        // 2a. Prefilter: hdr_buf (W x H) -> bloom_mip[0] (mw[0] x mh[0])
        lea rdi, [rsp + frame.disp]
        mov esi, gt.GpuDispatch.SIZE
        call mem.zero
        lea rax, [rbx + VfxEngine.bloom_pre_p]
        mov [rsp + frame.disp + gt.GpuDispatch.pipeline_ptr], rax
        mov rax, [rbx + VfxEngine.bloom_mip + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 0], rax
        mov rax, [rbx + VfxEngine.hdr_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 8], rax
        mov eax, [rsp + frame.mw + 0]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 0], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_x], eax
        mov eax, [rsp + frame.mh + 0]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 4], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_y], eax
        mov eax, [r14 + 8]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 8], eax
        mov eax, [r14 + 12]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 12], eax
        mov dword [rsp + frame.disp + gt.GpuDispatch.grid_z], 1
        mov dword [rsp + frame.disp + gt.GpuDispatch.num_uniforms], 4
        mov rdi, [rsp + frame.out_cb]
        lea rsi, [rsp + frame.disp]
        call gpu.cmd_dispatch
        test rax, rax
        jnz .done

        // 2b. Downsample 3x: mip[0]->mip[1]->mip[2]->mip[3]
        xor r15d, r15d
    .down_lp:
        cmp r15d, 3
        jae .up_start
        lea rax, [rbx + VfxEngine.bloom_down_p]
        mov [rsp + frame.disp + gt.GpuDispatch.pipeline_ptr], rax
        lea eax, [r15d + 1]
        imul ecx, eax, gt.GpuBuffer.SIZE
        mov rax, [rbx + VfxEngine.bloom_mip + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 0], rax
        imul ecx, r15d, gt.GpuBuffer.SIZE
        mov rax, [rbx + VfxEngine.bloom_mip + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 8], rax
        mov eax, [rsp + frame.mw + r15 * 4 + 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 0], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_x], eax
        mov eax, [rsp + frame.mh + r15 * 4 + 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 4], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_y], eax
        mov eax, [rsp + frame.mw + r15 * 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 8], eax
        mov eax, [rsp + frame.mh + r15 * 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 12], eax
        mov rdi, [rsp + frame.out_cb]
        lea rsi, [rsp + frame.disp]
        call gpu.cmd_dispatch
        test rax, rax
        jnz .done
        inc r15d
        jmp .down_lp

    .up_start:
        // 2c. Upsample & Accumulate 3x: mip[3]->mip[2]->mip[1]->mip[0]
        mov r15d, 2
    .up_lp:
        lea rax, [rbx + VfxEngine.bloom_up_p]
        mov [rsp + frame.disp + gt.GpuDispatch.pipeline_ptr], rax
        imul ecx, r15d, gt.GpuBuffer.SIZE
        mov rax, [rbx + VfxEngine.bloom_mip + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 0], rax
        lea eax, [r15d + 1]
        imul ecx, eax, gt.GpuBuffer.SIZE
        mov rax, [rbx + VfxEngine.bloom_mip + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 8], rax
        mov eax, [rsp + frame.mw + r15 * 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 0], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_x], eax
        mov eax, [rsp + frame.mh + r15 * 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 4], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_y], eax
        mov eax, [rsp + frame.mw + r15 * 4 + 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 8], eax
        mov eax, [rsp + frame.mh + r15 * 4 + 4]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 12], eax
        mov rdi, [rsp + frame.out_cb]
        lea rsi, [rsp + frame.disp]
        call gpu.cmd_dispatch
        test rax, rax
        jnz .done
        test r15d, r15d
        jz .do_comp
        dec r15d
        jmp .up_lp

    .do_comp:
        // 2d. Composite + Exact COMP_FS Shoulder-Knee HDR Tonemap + Vignette -> Swapchain XRGB8888!
        lea rax, [rbx + VfxEngine.bloom_comp_p]
        mov [rsp + frame.disp + gt.GpuDispatch.pipeline_ptr], rax
        mov rax, [r14 + 0]          // dst_fb_gpu_va
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 0], rax
        mov rax, [rbx + VfxEngine.hdr_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 8], rax
        mov rax, [rbx + VfxEngine.bloom_mip + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 16], rax
        mov eax, [r14 + 8]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 0], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_x], eax
        mov eax, [r14 + 12]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 4], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_y], eax
        mov eax, [rsp + frame.mw + 0]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 8], eax
        mov eax, [rsp + frame.mh + 0]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 12], eax
        mov rdi, [rsp + frame.out_cb]
        lea rsi, [rsp + frame.disp]
        call gpu.cmd_dispatch
        test rax, rax
        jnz .done

        mov rdi, [rsp + frame.out_cb]
        call gpu.cmd_end
    .done:
    end
    ret

align 16
vf_one:      f32 1.0
vf_two:      f32 2.0
vf_three:    f32 3.0
vf_neg1:     f32 -1.0
vf_seven:    f32 7.0
vf_eps:      f32 0.01
vf_big:      f32 1000.0
vf_fov:      f32 2.41421356
vf_dist_fit: f32 0.85
vf_proj_a:   f32 1.00200401
vf_z_near:   f32 0.20000000
vf_half_pi:  f32 1.57079633
vf_max_el:   f32 1.35
vf_min_el:   f32 -0.35

end
end
