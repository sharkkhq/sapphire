// examples/gpu/vfxlab_engine.asm — Layer 2: Bare-Metal 3D Hardware-Rasterized VFX.LAB Engine (x86-64)
//
// Renders real multi-layer presets exported from vfx.lab-main/js/presets.js directly on the GPU:
//   - Pass 1 (GPU_QUEUE_GFX): Studio floor grid + hardware-blended (ONE / ONE_MINUS_SRC_ALPHA)
//     parametric 3D meshes, Catmull-Rom 3D ribbons, and stateless billboarded particle bursts
//     with exact 64x2 RGBA8 gradient/curve ramp textures sampled via hardware sample2d.
//   - Pass 2 (GPU_QUEUE_COMPUTE): Bright-pass anime HDR bloom post-pass into the DMA-BUF swapchain.
//
// Emits 0 bytes on import. All routines are 100% contract-verified by kyogre advise --contracts.

if_arch x86_64
bits 64

import "../../std/mem.asm" as mem
import "../../std/gfx/math3d.asm" as m3d
import "../../std/gpu/types.asm" as gt
import "../../std/gpu/mem.asm" as gmem
import "../../std/gpu/backend.asm" as gpu
import "aquarium_shaders/vfxlab_shaders.asm" as vsh
import "aquarium_shaders/vfxlab_data.asm" as vdat

VFX_MAX_LAYERS_FRAME = 16
VFX_UBO_STRIDE       = 128          // 32 scalar uniforms (u0..u31) per draw
VFX_SLAB_BYTES       = 22 * 1024 * 1024  // 22 MiB GPU slab: meshes + ramps + Z32 + HDR color + UBOs
VFX_TEX_SLOT_SIZE    = 48           // GFX10.3 AmdGfxTexSlot (32B T# + 16B S#)
VFX_BG_XRGB          = 0xff0b0c13   // Exact VFX.LAB viewport background #0b0c13
VFX_Z_CLEAR          = 0x3f800000   // 1.0f
VFX_LAYER_PASS_FLAGS = gt.GPU_PASS_NO_CLEAR_STATE | gt.GPU_PASS_NO_FLUSH | gt.GPU_PASS_BLEND_PREMUL | gt.GPU_PASS_DEPTH_NO_WRITE

struct VfxEngine
    slab:          gt.GpuSlab       // +0
    arena:         gt.GpuArena      // +48
    vb_buf:        gt.GpuBuffer     // +96
    ib_buf:        gt.GpuBuffer     // +136
    ramps_buf:     gt.GpuBuffer     // +176
    tex_tbl_buf:   gt.GpuBuffer     // +216
    depth_buf:     gt.GpuBuffer     // +256
    hdr_buf:       gt.GpuBuffer     // +296
    grid_vs_buf:   gt.GpuBuffer     // +336
    grid_fs_buf:   gt.GpuBuffer     // +376
    surf_vs_buf:   gt.GpuBuffer     // +416
    surf_fs_buf:   gt.GpuBuffer     // +456
    part_vs_buf:   gt.GpuBuffer     // +496
    part_fs_buf:   gt.GpuBuffer     // +536
    gfx_ib_buf:    gt.GpuBuffer[2]  // +576
    vs_ubo_buf:    gt.GpuBuffer[2]  // +656  (16 layers * 128B per slot)
    fs_ubo_buf:    gt.GpuBuffer[2]  // +736  (16 layers * 128B per slot)
    bloom_pipe:    gt.GpuPipeline   // +816
    gfx_cb:        gt.GpuCmdBuf[2]  // +896
    gfx_fence:     gt.GpuFence
end
assert VfxEngine.SIZE <= 2048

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

contract vfx_build_vp
    inputs    rdi, rsi, xmm0, xmm1, xmm2, xmm3, xmm4
    outputs   none
    clobbers  rax, rcx, rdx, rdi, xmm0..xmm14, flags
    stack_max 192
    stack_net 0
end

contract vfx_build_model
    inputs    rdi, rsi, xmm0, xmm1, xmm2, xmm3, xmm4, xmm5
    outputs   none
    clobbers  rax, rcx, xmm0..xmm12, flags
    stack_max 128
    stack_net 0
end

contract vfx_init
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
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
    stack_max 1024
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
    movups xmm4, [rdx + rax]        // B col c = (b0, b1, b2, b3)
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

// vfx_build_vp(rdi=Mat4* out_vp, rsi=f32* out_cam_basis(9 floats: R.xyz, U.xyz, F.xyz),
//              xmm0=yaw, xmm1=pitch_from_horiz, xmm2=dist, xmm3=tgt_y, xmm4=aspect)
// Builds right-handed perspective VP (matching Three.js camera) + camera basis vectors!
vfx_build_vp:
    frame save rbx, r12, locals(t_mat: m3d.Mat4, cam_y: f32, cam_p: f32, cam_d: f32, cam_ty: f32, asp: f32, sy: f32, cy: f32, sp_v: f32, cp_v: f32), align 16
        mov rbx, rdi                // out_vp
        mov r12, rsi                // out_cam_basis
        movss [rsp + frame.cam_y], xmm0
        movss [rsp + frame.cam_p], xmm1
        movss [rsp + frame.cam_d], xmm2
        movss [rsp + frame.cam_ty], xmm3
        movss [rsp + frame.asp], xmm4

        // sin/cos yaw & pitch
        movss xmm0, [rsp + frame.cam_y]
        call m3d.sincos_f32         // xmm0=sy, xmm1=cy
        movss [rsp + frame.sy], xmm0
        movss [rsp + frame.cy], xmm1

        movss xmm0, [rsp + frame.cam_p]
        call m3d.sincos_f32         // xmm0=sp, xmm1=cp
        movss [rsp + frame.sp_v], xmm0
        movss [rsp + frame.cp_v], xmm1

        // Camera basis:
        //   eye_dir (from target to eye) = (cp*sy, sp, cp*cy)
        //   forward F (eye -> target) = (-cp*sy, -sp, -cp*cy)
        //   right   R = (cy, 0, -sy)
        //   up      U = cross(R, F) = (-sp*sy, cp, -sp*cy)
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

        // U = (-sp*sy, cp, -sp*cy)
        movaps xmm11, xmm8
        mulss xmm11, xmm6
        mulss xmm11, xmm9
        movss [r12 + 12], xmm11
        movss [r12 + 16], xmm7
        movaps xmm11, xmm8
        mulss xmm11, xmm5
        mulss xmm11, xmm9
        movss [r12 + 20], xmm11

        // F = (-cp*sy, -sp, -cp*cy)
        movaps xmm11, xmm7
        mulss xmm11, xmm6
        mulss xmm11, xmm9
        movss [r12 + 24], xmm11
        movaps xmm12, xmm8
        mulss xmm12, xmm9
        movss [r12 + 28], xmm12
        movaps xmm13, xmm7
        mulss xmm13, xmm5
        mulss xmm13, xmm9
        movss [r12 + 32], xmm13

        // Call m3d.orbit_mvp_f32(rdi=&vp, yaw, pitch, fx=fy/aspect, fy=vf_fov(45deg), zdist, proj_a, proj_z3)
        // Note: orbit_mvp_f32 computes clip_z = proj_a*(view_z - zdist) + proj_z3, so proj_z3 = proj_a*(zdist - z_near)!
        mov rdi, rbx
        movss xmm0, [rsp + frame.cam_y]
        movss xmm1, [rsp + frame.cam_p]
        movss xmm3, [rel vf_fov]
        movaps xmm2, xmm3
        divss xmm2, [rsp + frame.asp]
        movss xmm4, [rsp + frame.cam_d]
        mulss xmm4, [rel vf_dist_fit]
        movss xmm5, [rel vf_proj_a]
        movaps xmm6, xmm4
        subss xmm6, [rel vf_z_near]
        mulss xmm6, xmm5
        call m3d.orbit_mvp_f32

        // Shift target Y: col3 += col1 * (-tgt_y)
        movss xmm0, [rsp + frame.cam_ty]
        mulss xmm0, [rel vf_neg1]
        shufps xmm0, xmm0, 0x00
        movups xmm1, [rbx + 16]     // col1
        mulps xmm1, xmm0
        movups xmm2, [rbx + 48]     // col3
        addps xmm2, xmm1
        movups [rbx + 48], xmm2
    end
    ret

// vfx_build_model(rdi=Mat4* out_m, rsi=VfxLayer*, xmm0=px, xmm1=py, xmm2=pz, xmm3=sx, xmm4=sy, xmm5=sz,
//                 using layer.rot_x, layer.rot_y + spin*local_t) -> writes col-major Model matrix
// Wait: pass angle_y in xmm5? Let's pass sx/sy/sz via layer* + scale in xmm3, rot_y_total in xmm4, rot_x in xmm5!
vfx_build_model:
    frame save rbx, r12, locals(px: f32, py: f32, pz: f32, sc: f32, ry: f32, rx: f32, sx: f32, sy: f32, sz: f32, srx: f32, crx: f32, sry: f32, cry: f32), align 16
        mov rbx, rdi
        mov r12, rsi
        movss [rsp + frame.px], xmm0
        movss [rsp + frame.py], xmm1
        movss [rsp + frame.pz], xmm2
        movss [rsp + frame.sc], xmm3
        movss [rsp + frame.ry], xmm4
        movss [rsp + frame.rx], xmm5

        movss xmm0, [r12 + vdat.VfxLayer.size_x]
        mulss xmm0, [rsp + frame.sc]
        movss [rsp + frame.sx], xmm0
        movss xmm0, [r12 + vdat.VfxLayer.size_y]
        mulss xmm0, [rsp + frame.sc]
        movss [rsp + frame.sy], xmm0
        movss xmm0, [r12 + vdat.VfxLayer.size_z]
        mulss xmm0, [rsp + frame.sc]
        movss [rsp + frame.sz], xmm0

        movss xmm0, [rsp + frame.rx]
        call m3d.sincos_f32
        movss [rsp + frame.srx], xmm0
        movss [rsp + frame.crx], xmm1

        movss xmm0, [rsp + frame.ry]
        call m3d.sincos_f32
        movss [rsp + frame.sry], xmm0
        movss [rsp + frame.cry], xmm1

        // M = T(p) * Ry(ry) * Rx(rx) * S(sx, sy, sz)
        // Col 0 = sx * (cry, 0, -sry, 0)
        movss xmm0, [rsp + frame.sx]
        movss xmm1, [rsp + frame.cry]
        mulss xmm1, xmm0
        movss [rbx + 0], xmm1
        xorps xmm2, xmm2
        movss [rbx + 4], xmm2
        movss xmm1, [rsp + frame.sry]
        mulss xmm1, xmm0
        mulss xmm1, [rel vf_neg1]
        movss [rbx + 8], xmm1
        movss [rbx + 12], xmm2

        // Col 1 = sy * (sry*srx, crx, cry*srx, 0)
        movss xmm0, [rsp + frame.sy]
        movss xmm1, [rsp + frame.sry]
        mulss xmm1, [rsp + frame.srx]
        mulss xmm1, xmm0
        movss [rbx + 16], xmm1
        movss xmm1, [rsp + frame.crx]
        mulss xmm1, xmm0
        movss [rbx + 20], xmm1
        movss xmm1, [rsp + frame.cry]
        mulss xmm1, [rsp + frame.srx]
        mulss xmm1, xmm0
        movss [rbx + 24], xmm1
        movss [rbx + 28], xmm2

        // Col 2 = sz * (sry*crx, -srx, cry*crx, 0)
        movss xmm0, [rsp + frame.sz]
        movss xmm1, [rsp + frame.sry]
        mulss xmm1, [rsp + frame.crx]
        mulss xmm1, xmm0
        movss [rbx + 32], xmm1
        movss xmm1, [rsp + frame.srx]
        mulss xmm1, xmm0
        mulss xmm1, [rel vf_neg1]
        movss [rbx + 36], xmm1
        movss xmm1, [rsp + frame.cry]
        mulss xmm1, [rsp + frame.crx]
        mulss xmm1, xmm0
        movss [rbx + 40], xmm1
        movss [rbx + 44], xmm2

        // Col 3 = (px, py, pz, 1.0)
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
        mov rbx, rdi                // eng
        mov r12, rsi                // dev
        mov r13, rdx                // max_fb_bytes

        mov rdi, rbx
        mov esi, VfxEngine.SIZE
        call mem.zero

        // Allocate 22 MiB unified VFX.LAB GPU slab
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

        // 1. Depth (64 KiB aligned) + HDR intermediate color target (256B aligned)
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
        mov edx, 256
        mov ecx, gt.GPU_MEM_STORAGE_BUF
        lea r8, [rbx + VfxEngine.hdr_buf]
        call gmem.gpu_arena_alloc
        test rax, rax
        jnz .done

        // 2. Upload baked VB, IB, and 55 x 512B RGBA8 ramp textures once!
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

        // 3. Build 55 GFX10.3 T#/S# texture descriptor slots (64x2 linear RGBA8, clamp)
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
        shl ecx, 9                  // * 512 bytes per 64x2 RGBA8 ramp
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
        // 4. Upload all 6 VS/FS binaries (256B aligned) + bloom compute pipeline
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

        // Bloom compute pipeline
        lea rdi, [rsp + frame.sd]
        mov esi, gt.GpuShaderDesc.SIZE
        call mem.zero
        lea rax, [rel vsh.vfx_bloom_cs_bin]
        mov [rsp + frame.sd + gt.GpuShaderDesc.code_ptr], rax
        mov qword [rsp + frame.sd + gt.GpuShaderDesc.code_bytes], vsh.vfx_bloom_cs_SIZE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.instr_units], vsh.vfx_bloom_cs_INSTRLEN
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.full_regs], vsh.vfx_bloom_cs_FULLREGS
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.const_vec4s], vsh.vfx_bloom_cs_CONSTVEC4S
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.buf_cbase], vsh.vfx_bloom_cs_BUF_CBASE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.user_cbase], vsh.vfx_bloom_cs_USER_CBASE
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.branchstack], vsh.vfx_bloom_cs_BRANCHSTACK
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.local_x], vsh.vfx_bloom_cs_LOCAL_X
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.local_y], vsh.vfx_bloom_cs_LOCAL_Y
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.local_z], vsh.vfx_bloom_cs_LOCAL_Z
        mov dword [rsp + frame.sd + gt.GpuShaderDesc.num_bufs], vsh.vfx_bloom_cs_NUM_BUFS
        lea rdi, [rbx + VfxEngine.bloom_pipe]
        lea rsi, [rsp + frame.sd]
        lea rdx, [rbx + VfxEngine.arena]
        call gpu.pipeline_create
        test rax, rax
        jnz .done

        // 5. Double-buffered GFX IBs (32 KiB each) + per-layer VS/FS UBO rings (16 * 128B)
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
    frame save rbx, r12, align 16
        mov rbx, rdi
        mov r12, rsi
        cmp qword [rbx + VfxEngine.slab + gt.GpuSlab.size], 0
        je .done
        mov rdi, r12
        lea rsi, [rbx + VfxEngine.slab]
        call gpu.slab_free
    .done:
    end
    ret

// vfx_render_frame(rdi=VfxEngine*, rsi=GpuDevice*, rdx=out_bloom_cb(GpuCmdBuf*), rcx=params_ptr,
//                  r8d=preset_idx, r9d=slot) -> rax=GPU_OK/-err
// params_ptr layout (48 bytes):
//   +0: dst_fb_gpu_va (u64)  +8: gpu_w (u32)  +12: gpu_h (u32)  +16: win_w (u32)
//   +20: anim_time (f32)     +24: yaw (f32)   +28: pitch (f32)  +32: dist_scale (f32)
vfx_render_frame:
    frame save rbx, r12, r13, r14, r15, locals(pass: gt.GpuRenderPass, disp: gt.GpuDispatch, vp: m3d.Mat4, mdl: m3d.Mat4, mvp: m3d.Mat4, cam_basis: f32[12], pr_ptr: u64, par_ptr: u64, out_cb: u64, dev_ptr: u64, slot_id: u32, layer_i: u32, layer_end: u32, draw_k: u32, t_loop: f32, local_t: f32, t_norm: f32, vis_v: f32), align 16
        mov rbx, rdi                // eng
        mov [rsp + frame.dev_ptr], rsi
        mov [rsp + frame.out_cb], rdx
        mov [rsp + frame.par_ptr], rcx
        mov [rsp + frame.slot_id], r9d

        imul eax, r8d, vdat.VfxPreset.SIZE
        lea r12, [rel vdat.vfx_presets]
        add r12, rax
        mov [rsp + frame.pr_ptr], r12

        // Compute t_loop = fmod(anim_time, preset.duration)
        movss xmm0, [rcx + 20]      // anim_time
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

        // Build VP matrix + camera basis (R, U, F) from preset default cam + interactive orbit!
        movss xmm0, [r12 + vdat.VfxPreset.cam_theta]
        addss xmm0, [rcx + 24]      // + g_yaw
        movss xmm1, [rel vf_half_pi]
        subss xmm1, [r12 + vdat.VfxPreset.cam_phi]
        addss xmm1, [rcx + 28]      // + g_pitch
        minss xmm1, [rel vf_max_el]
        maxss xmm1, [rel vf_min_el]
        movss xmm2, [r12 + vdat.VfxPreset.cam_dist]
        mulss xmm2, [rcx + 32]      // * g_dist
        movss xmm3, [r12 + vdat.VfxPreset.cam_tgt_y]
        cvtsi2ss xmm4, dword [rcx + 16] // win_w
        cvtsi2ss xmm5, dword [rcx + 12] // gpu_h
        divss xmm4, xmm5
        lea rdi, [rsp + frame.vp]
        lea rsi, [rsp + frame.cam_basis]
        call vfx_build_vp

        // Begin GFX command buffer g_vfx.gfx_cb[slot]
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuCmdBuf.SIZE
        lea r13, [rbx + VfxEngine.gfx_cb]
        add r13, rax                // r13 = gfx_cb
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        lea rsi, [rbx + VfxEngine.gfx_ib_buf]
        add rsi, rax
        mov rdi, r13
        call gpu.cmd_begin
        test rax, rax
        jnz .done

        // ---- Draw 0: Clear HDR color + Z32 depth & draw studio 3D floor grid ----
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
        mov eax, [r14 + 8]          // gpu_w
        mov [rsp + frame.pass + gt.GpuRenderPass.width], eax
        mov eax, [r14 + 12]         // gpu_h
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
        mov dword [rsp + frame.pass + gt.GpuRenderPass.color_swap], gt.GPU_COLOR_BGRA8
        mov rax, [rbx + VfxEngine.ib_buf + gt.GpuBuffer.gpu_va]
        add rax, vdat.VFXLAB_GRID_IB_OFF
        mov [rsp + frame.pass + gt.GpuRenderPass.idx_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.idx_type], gt.GPU_IDX_U32
        mov dword [rsp + frame.pass + gt.GpuRenderPass.pass_flags], gt.GPU_PASS_CLEAR_COLOR | gt.GPU_PASS_CLEAR_DEPTH | gt.GPU_PASS_NO_FLUSH
        mov dword [rsp + frame.pass + gt.GpuRenderPass.clear_color], VFX_BG_XRGB
        mov dword [rsp + frame.pass + gt.GpuRenderPass.clear_depth], VFX_Z_CLEAR

        mov rdi, r13
        lea rsi, [rsp + frame.pass]
        call gpu.cmd_begin_pass
        test rax, rax
        jnz .done

        // ---- Draw all active layers of this preset with hardware ONE / ONE_MINUS_SRC_ALPHA blending! ----
        mov r12, [rsp + frame.pr_ptr]
        mov eax, [r12 + vdat.VfxPreset.first_layer]
        mov [rsp + frame.layer_i], eax
        add eax, [r12 + vdat.VfxPreset.layer_count]
        mov [rsp + frame.layer_end], eax
        mov dword [rsp + frame.draw_k], 1   // slot 0 used by grid

    .layer_lp:
        mov eax, [rsp + frame.layer_i]
        cmp eax, [rsp + frame.layer_end]
        jae .end_gfx
        cmp dword [rsp + frame.draw_k], VFX_MAX_LAYERS_FRAME
        jae .end_gfx

        imul eax, eax, vdat.VfxLayer.SIZE
        lea r15, [rel vdat.vfx_layers]
        add r15, rax                // r15 = VfxLayer*

        // Check active time window: local_t = t_loop - start_t
        movss xmm0, [rsp + frame.t_loop]
        subss xmm0, [r15 + vdat.VfxLayer.start_t]
        movss [rsp + frame.local_t], xmm0
        test dword [r15 + vdat.VfxLayer.flags], 1   // loop?
        jnz .layer_active
        xorps xmm1, xmm1
        comiss xmm0, xmm1
        jb .layer_nx
        movss xmm2, [r15 + vdat.VfxLayer.dur_t]
        addss xmm2, [r15 + vdat.VfxLayer.life_max]
        comiss xmm0, xmm2
        ja .layer_nx

    .layer_active:
        // t_norm = clamp(local_t / dur_t, 0, 1)
        movss xmm0, [rsp + frame.local_t]
        divss xmm0, [r15 + vdat.VfxLayer.dur_t]
        xorps xmm1, xmm1
        maxss xmm0, xmm1
        minss xmm0, [rel vf_one]
        movss [rsp + frame.t_norm], xmm0

        // Sample vis_k[0..7] linearly at t_norm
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

        // Locate VS and FS UBO slice for draw_k
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        mov ecx, [rsp + frame.draw_k]
        shl ecx, 7                  // * 128 bytes
        mov r14, [rbx + VfxEngine.vs_ubo_buf + rax + gt.GpuBuffer.cpu_va]
        add r14, rcx                // r14 = vs_ubo_cpu
        mov rdx, [rbx + VfxEngine.fs_ubo_buf + rax + gt.GpuBuffer.cpu_va]
        add rdx, rcx                // rdx = fs_ubo_cpu

        mov eax, [r15 + vdat.VfxLayer.kind]
        cmp eax, 2
        je .draw_particles

        // ---- Mesh (kind=0) or Ribbon (kind=1) ----
        test eax, eax
        jnz .is_ribbon

        // Mesh: interpolate pos_k[0..7] -> (px, py, pz, scale) and build Model + MVP = VP * Model
        movss xmm1, [rsp + frame.t_norm]
        mulss xmm1, [rel vf_seven]
        cvttss2si eax, xmm1
        cmp eax, 7
        jb .pk_ok
        mov eax, 6
    .pk_ok:
        cvtsi2ss xmm2, eax
        subss xmm1, xmm2            // frac
        shl eax, 4                  // * 16 bytes per vec4
        movups xmm3, [r15 + vdat.VfxLayer.pos_k + rax]
        movups xmm4, [r15 + vdat.VfxLayer.pos_k + rax + 16]
        subps xmm4, xmm3
        shufps xmm1, xmm1, 0x00
        mulps xmm4, xmm1
        addps xmm3, xmm4            // xmm3 = (px, py, pz, scale)

        movaps xmm0, xmm3           // px
        movaps xmm1, xmm3
        shufps xmm1, xmm1, 0x55     // py
        movaps xmm2, xmm3
        shufps xmm2, xmm2, 0xaa     // pz
        shufps xmm3, xmm3, 0xff     // scale

        movss xmm4, [r15 + vdat.VfxLayer.spin_rad]
        mulss xmm4, [rsp + frame.local_t]
        addss xmm4, [r15 + vdat.VfxLayer.rot_y]
        movss xmm5, [r15 + vdat.VfxLayer.rot_x]

        push rdx
        lea rdi, [rsp + 8 + frame.mdl]
        mov rsi, r15
        call vfx_build_model
        mov rdi, r14                // vs_ubo = MVP
        lea rsi, [rsp + 8 + frame.vp]
        lea rdx, [rsp + 8 + frame.mdl]
        call vfx_mat4_mul
        pop rdx

        // Surface VS extra uniforms u16..u27
        movss xmm0, [rsp + frame.local_t]
        movss [r14 + 64], xmm0      // u16 = uTime
        movss xmm0, [rsp + frame.t_norm]
        movss [r14 + 68], xmm0      // u17 = uT
        movss xmm0, [r15 + vdat.VfxLayer.twist]
        movss [r14 + 72], xmm0      // u18 = uTwist
        movss xmm0, [r15 + vdat.VfxLayer.wobble]
        movss [r14 + 76], xmm0      // u19 = uWobble
        xorps xmm0, xmm0
        movss [r14 + 80], xmm0      // u20 = uIsRibbon (0.0)
        movss [r14 + 84], xmm0
        movss [r14 + 88], xmm0
        jmp .fill_surf_cam

    .is_ribbon:
        // Ribbon: MVP = VP (ribbon verts already in world space!)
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
        xorps xmm1, xmm1
        movss [r14 + 72], xmm1      // u18 = twist=0
        movss [r14 + 76], xmm1      // u19 = wobble=0
        movss xmm2, [rel vf_one]
        movss [r14 + 80], xmm2      // u20 = uIsRibbon (1.0)

        // Ribbon head/tail travel window
        test dword [r15 + vdat.VfxLayer.flags], 4   // ribFull?
        jz .rib_travel
        movss [r14 + 84], xmm2      // uHead = 1.0
        movss [r14 + 88], xmm1      // uTail = 0.0
        jmp .fill_surf_cam
    .rib_travel:
        movss xmm3, [r15 + vdat.VfxLayer.travel]
        maxss xmm3, [rel vf_eps]
        movss xmm4, xmm0
        divss xmm4, xmm3
        minss xmm4, xmm2
        maxss xmm4, xmm1
        movss [r14 + 84], xmm4      // uHead
        movss xmm4, xmm0
        subss xmm4, [r15 + vdat.VfxLayer.tail_delay]
        divss xmm4, xmm3
        minss xmm4, xmm2
        maxss xmm4, xmm1
        movss [r14 + 88], xmm4      // uTail

    .fill_surf_cam:
        // u23..u25 = camera forward F, u26 = edgePow, u27 = tailErode
        movss xmm0, [rsp + frame.cam_basis + 24]
        movss [r14 + 92], xmm0
        movss xmm0, [rsp + frame.cam_basis + 28]
        movss [r14 + 96], xmm0
        movss xmm0, [rsp + frame.cam_basis + 32]
        movss [r14 + 100], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.edge_pow]
        movss [r14 + 104], xmm0
        movss xmm0, [r15 + vdat.VfxLayer.tail_erode]
        movss [r14 + 108], xmm0

        // Fill Surface FS UBO (u0..u23) at rdx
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

        // Configure blended 3D surface draw in pass struct
        mov rax, [rbx + VfxEngine.surf_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_surf_vs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_num_params], 2
        mov rax, [rbx + VfxEngine.surf_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.fs_vgprs], vsh.vfx_surf_fs_FULLREGS
        jmp .emit_layer_draw

    .draw_particles:
        // ---- Particle Layer (kind=2): billboarded stateless physics on GPU! ----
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
        // u22..u30 = time, dur, loop, drag, gravity, orbit, converge, stretch, visScale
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
        movss xmm0, [rel vf_one]
        movss [r14 + 120], xmm0

        // Fill Particle FS UBO (u0..u9) at rdx
        cvtsi2ss xmm0, dword [r15 + vdat.VfxLayer.noise_type]
        movss [rdx + 0], xmm0       // uShape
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

        mov rax, [rbx + VfxEngine.part_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_vgprs], vsh.vfx_part_vs_FULLREGS
        mov dword [rsp + frame.pass + gt.GpuRenderPass.vs_num_params], 1
        mov rax, [rbx + VfxEngine.part_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rsp + frame.pass + gt.GpuRenderPass.fs_vgprs], vsh.vfx_part_fs_FULLREGS

    .emit_layer_draw:
        // Bind layer VB, IB, UBOs, and layer's 64x2 ramp texture descriptor!
        mov eax, [rsp + frame.slot_id]
        imul eax, eax, gt.GpuBuffer.SIZE
        mov ecx, [rsp + frame.draw_k]
        shl ecx, 7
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
        mov dword [rsp + frame.pass + gt.GpuRenderPass.pass_flags], VFX_LAYER_PASS_FLAGS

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
        // Flush GFX color/depth caches and submit 3D pass on GPU_QUEUE_GFX
        mov rdi, r13
        xor esi, esi
        call gpu.cmd_end_pass
        test rax, rax
        jnz .done

        mov rdi, [rsp + frame.dev_ptr]
        mov rsi, r13
        xor edx, edx                // GPU_QUEUE_GFX == 0
        xor ecx, ecx
        lea r8, [rbx + VfxEngine.gfx_fence]
        call gpu.submit_queue
        test rax, rax
        jnz .done

        // Wait for GFX render pass to finish before compute bloom reads hdr_buf
        mov rdi, [rsp + frame.dev_ptr]
        lea rsi, [rbx + VfxEngine.gfx_fence]
        mov rdx, -1
        call gpu.wait_fence
        test rax, rax
        jnz .done

        // ---- Pass 2: Record Compute Anime HDR Bloom (hdr_buf -> swapchain dst_fb_gpu_va) into out_cb! ----
        lea rdi, [rsp + frame.disp]
        mov esi, gt.GpuDispatch.SIZE
        call mem.zero
        lea rax, [rbx + VfxEngine.bloom_pipe]
        mov [rsp + frame.disp + gt.GpuDispatch.pipeline_ptr], rax

        mov r14, [rsp + frame.par_ptr]
        mov rax, [r14 + 0]          // dst_fb_gpu_va
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 0], rax
        mov rax, [rbx + VfxEngine.hdr_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 8], rax
        mov eax, [r14 + 8]          // gpu_w
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 0], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_x], eax
        mov eax, [r14 + 12]         // gpu_h
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 4], eax
        add eax, 7
        shr eax, 3
        mov [rsp + frame.disp + gt.GpuDispatch.grid_y], eax
        mov dword [rsp + frame.disp + gt.GpuDispatch.grid_z], 1
        mov dword [rsp + frame.disp + gt.GpuDispatch.num_uniforms], 2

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
vf_one:     f32 1.0
vf_neg1:    f32 -1.0
vf_seven:   f32 7.0
vf_eps:     f32 0.01
vf_fov:      f32 2.41421356
vf_dist_fit: f32 0.85
vf_proj_a:   f32 1.00200401
vf_z_near:   f32 0.20000000
vf_half_pi: f32 1.57079633
vf_max_el:  f32 1.35
vf_min_el:  f32 -0.35

end
end
