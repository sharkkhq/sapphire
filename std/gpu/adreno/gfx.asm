// std/gpu/adreno/gfx.asm — Layer 1: Freestanding Adreno A7xx Hardware 3D Rasterizer Pipeline (AArch64)
// Dependencies: Layer 0 (pm4_regs.asm, a7xx_3d_regs.asm), Layer 1 (pm4.asm).
// Zero OS/kernel dependencies; 0 bytes emitted on import; preserves x18.
// Drives the Qualcomm Adreno A7xx fixed-function 3D rasterizer directly in sysmem mode:
//   VFD (2x vec4 vertex attrs: in_pos->r0.xyzw, in_col->r1.xyzw; note in_col aliases v0..v3!)
//   -> SP VS (outputs out_col->r3.xyzw @ VPC loc 0..3, out_pos->r2.xyzw @ VPC loc 4..7)
//   -> VPC / PC / GRAS (clipping, perspective divide, hardware viewport transform, triangle setup)
//   -> SP FS (hardware perspective barycentric ij in r0.xy, bary.f -> r1.xyzw RGBA output)
//   -> RB MRT0 (linear FMT6_8_8_8_8_UNORM RGBA8) + optional TILE6_3 macrotiled Z32_FLOAT depth!
// All routines are contract-verified by kyogre advise --contracts.

if_arch aarch64

import "pm4_regs.asm" as pm4r
import "a7xx_3d_regs.asm" as r3d
import "pm4.asm" as pm4

// Caller-supplied Adreno A7xx Hardware 3D Draw Descriptor (128 bytes)
// Note: vs_full_regs / fs_full_regs may optionally pack branchstack (0..64) in upper 16 bits.
// When depth_gpu_va != 0, hardware uses TILE6_3 macrotiled Z32_FLOAT:
//   - depth_gpu_va must be 4096-byte aligned
//   - depth_pitch must be a 256-byte multiple in [align_up(width, 64)*4 .. 0xfffc0]
//   - backing allocation must be >= depth_pitch * align_up(height, 16) bytes
struct GfxDrawDesc
    color_gpu_va:          u64      // +0   64B-aligned linear RGBA8 render target GPU VA
    color_pitch:           u32      // +8   bytes per row (64B multiple, width*4 .. 0x3fffc0)
    width:                 u32      // +12  render target width (1..16384)
    height:                u32      // +16  render target height (1..16384)
    depth_pitch:           u32      // +20  bytes per row for TILE6_3 Z32_FLOAT (256B mult, if depth != 0)
    depth_gpu_va:          u64      // +24  0 = depth disabled, nonzero = 4096B-aligned TILE6_3 Z32_FLOAT VA
    vs_gpu_va:             u64      // +32  128B-aligned VS ir3 code GPU VA
    vs_instrlen:           u32      // +40  VS size / 128
    vs_full_regs:          u32      // +44  [15:0]=VS full_regs (4..48), [31:16]=optional branchstack (0..64)
    vs_const_vec4s:        u32      // +48  VS const file vec4s (0..256)
    vs_const_upload_vec4s: u32      // +52  VS const vec4s to upload (<= align_up(vs_const_vec4s, 4))
    vs_consts_ptr:         u64      // +56  CPU pointer to VS constants (required if vs_const_upload_vec4s > 0)
    fs_gpu_va:             u64      // +64  128B-aligned FS ir3 code GPU VA
    fs_instrlen:           u32      // +72  FS size / 128
    fs_full_regs:          u32      // +76  [15:0]=FS full_regs (2..48), [31:16]=optional branchstack (0..64)
    fs_const_vec4s:        u32      // +80  FS const file vec4s (0..256)
    fs_const_upload_vec4s: u32      // +84  FS const vec4s to upload (<= align_up(fs_const_vec4s, 4))
    fs_consts_ptr:         u64      // +88  CPU pointer to FS constants (required if fs_const_upload_vec4s > 0)
    vb_gpu_va:             u64      // +96  4B-aligned vertex buffer GPU VA (stride B/vertex: vec4 pos + vec4 col)
    vb_size:               u32      // +104 vertex buffer byte size (>= 32)
    vb_stride:             u32      // +108 bytes per vertex (4B-aligned, 32..4095)
    ib_gpu_va:             u64      // +112 0 = non-indexed AUTO_INDEX, nonzero = 4B-aligned u32 index buffer VA
    vertex_count:          u32      // +120 vertex count (non-indexed) or index count (indexed)
    cull_mode:             u32      // +124 0=none, 1=cull_back, 2=cull_front
end
assert GfxDrawDesc.SIZE == 128
assert GfxDrawDesc.vs_gpu_va == 32
assert GfxDrawDesc.fs_gpu_va == 64
assert GfxDrawDesc.vb_gpu_va == 96
assert GfxDrawDesc.ib_gpu_va == 112

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract gfx_emit_draw
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x7, x9..x15, v0, v1, flags
    stack_max 112
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=4

// gfx_emit_draw(x0=Pm4Stream*, x1=GfxDrawDesc*) -> x0=1 ok / 0 invalid or overflow (atomic)
// Emits complete Adreno A7xx direct-sysmem 3D rasterization state, VS/FS shaders, VFD, VPC,
// viewport/scissor, MRT0 (+ optional Z32 depth), CP_DRAW_INDX_OFFSET, and CCU color/depth flush.
gfx_emit_draw:
    frame save x30, x19..x27 align 16
        mov x19, x0                 // Pm4Stream*
        mov x20, x1                 // GfxDrawDesc*
        cbz x19, .ret_zero
        ldr x27, [x19, pm4.Pm4Stream.dwords]
        cbz x20, .fail

        // Upfront complete validation (atomic: never mutates Pm4Stream on invalid GfxDrawDesc)
        ldr w22, [x20, GfxDrawDesc.width]
        ldr w23, [x20, GfxDrawDesc.height]
        cbz w22, .fail
        cbz w23, .fail
        cmp w22, 16384
        b.hi .fail
        cmp w23, 16384
        b.hi .fail

        ldr x9, [x20, GfxDrawDesc.color_gpu_va]
        cbz x9, .fail
        tst x9, 63
        b.ne .fail
        ldr w9, [x20, GfxDrawDesc.color_pitch]
        cbz w9, .fail
        tst w9, 63
        b.ne .fail
        lsl w10, w22, 2                     // min color_pitch = width * 4
        cmp w9, w10
        b.lo .fail
        movi w10, 0x3fffc0                  // RB_MRT_PITCH max (16-bit << 6)
        cmp w9, w10
        b.hi .fail

        // Optional TILE6_3 Z32_FLOAT depth validation: 4096B base, 256B pitch, >= align_up(width,64)*4
        ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
        cbz x9, .val_depth_ok
        tst x9, 4095
        b.ne .fail
        ldr w9, [x20, GfxDrawDesc.depth_pitch]
        cbz w9, .fail
        tst w9, 255
        b.ne .fail
        add w10, w22, 63
        and w10, w10, 0xffffffc0
        lsl w10, w10, 2                     // min depth_pitch = align_up(width, 64) * 4
        cmp w9, w10
        b.lo .fail
        movi w10, 0xfffc0                   // RB_DEPTH_BUFFER_PITCH max (14-bit << 6)
        cmp w9, w10
        b.hi .fail
    .val_depth_ok:

        ldr x9, [x20, GfxDrawDesc.vs_gpu_va]
        cbz x9, .fail
        tst x9, 127
        b.ne .fail
        ldr x9, [x20, GfxDrawDesc.fs_gpu_va]
        cbz x9, .fail
        tst x9, 127
        b.ne .fail
        ldr w9, [x20, GfxDrawDesc.vs_instrlen]
        cbz w9, .fail
        ldr w9, [x20, GfxDrawDesc.fs_instrlen]
        cbz w9, .fail

        // Validate VS/FS full_regs & optional upper-16-bit branchstack
        ldr w9, [x20, GfxDrawDesc.vs_full_regs]
        and w10, w9, 0xffff
        lsr w11, w9, 16
        cmp w10, 4
        b.lo .fail
        cmp w10, 48
        b.hi .fail
        cmp w11, 64
        b.hi .fail

        ldr w9, [x20, GfxDrawDesc.fs_full_regs]
        and w10, w9, 0xffff
        lsr w11, w9, 16
        cmp w10, 2
        b.lo .fail
        cmp w10, 48
        b.hi .fail
        cmp w11, 64
        b.hi .fail

        // Validate VS/FS const file sizes & upload counts against allocated CONSTLEN
        ldr w9, [x20, GfxDrawDesc.vs_const_vec4s]
        cmp w9, 256
        b.hi .fail
        add w10, w9, 3
        and w10, w10, 0xfffffffc            // allocated vec4s = align_up(vs_const_vec4s, 4)
        ldr w11, [x20, GfxDrawDesc.vs_const_upload_vec4s]
        cmp w11, w10
        b.hi .fail
        cbz w11, .val_vs_c_ok
        cmp w11, 128
        b.hi .fail
        ldr x12, [x20, GfxDrawDesc.vs_consts_ptr]
        cbz x12, .fail
    .val_vs_c_ok:

        ldr w9, [x20, GfxDrawDesc.fs_const_vec4s]
        cmp w9, 256
        b.hi .fail
        add w10, w9, 3
        and w10, w10, 0xfffffffc
        ldr w11, [x20, GfxDrawDesc.fs_const_upload_vec4s]
        cmp w11, w10
        b.hi .fail
        cbz w11, .val_fs_c_ok
        cmp w11, 128
        b.hi .fail
        ldr x12, [x20, GfxDrawDesc.fs_consts_ptr]
        cbz x12, .fail
    .val_fs_c_ok:

        // Validate VB, IB, vertex_count, and cull_mode
        ldr w9, [x20, GfxDrawDesc.vertex_count]
        cbz w9, .fail
        ldr x9, [x20, GfxDrawDesc.vb_gpu_va]
        cbz x9, .fail
        tst x9, 3
        b.ne .fail
        ldr w9, [x20, GfxDrawDesc.vb_size]
        cmp w9, 32
        b.lo .fail
        ldr w9, [x20, GfxDrawDesc.vb_stride]
        cmp w9, 32
        b.lo .fail
        cmp w9, 4095
        b.hi .fail
        tst w9, 3
        b.ne .fail
        ldr x9, [x20, GfxDrawDesc.ib_gpu_va]
        cbz x9, .val_ib_ok
        tst x9, 3
        b.ne .fail
    .val_ib_ok:
        ldr w9, [x20, GfxDrawDesc.cull_mode]
        cmp w9, 2
        b.hi .fail

        // 1. Direct sysmem render pass preamble: thread control, invalidate caches, disable draw states
        mov x0, x19
        movi w1, pm4r.CP_SET_THREAD_BR | pm4r.CP_THREAD_CONTROL_0_CONCURRENT_BIN_DISABLE_MASK
        bl pm4.pm4_emit_thread_control
        mov x25, x0

        mov x0, x19
        mov w1, pm4r.CCU_INVALIDATE_COLOR
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CCU_INVALIDATE_DEPTH
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CACHE_INVALIDATE7
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_wait_for_idle
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_disable_draw_states
        and x25, x25, x0

        // Invalidate HLSQ shader state + WFI
        mov x0, x19
        movi w1, r3d.HLSQ_INVALIDATE_CMD_OFFSET
        movi w2, 0x0007ffff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_wait_for_idle
        and x25, x25, x0

        // Switch CP into direct 3D sysmem mode + bypass visibility stream
        mov x0, x19
        mov w1, pm4r.RM6_DIRECT_RENDER
        bl pm4.pm4_emit_set_marker
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CP_SET_VISIBILITY_OVERRIDE
        mov w2, 1
        bl pm4.pm4_emit_pkt7_1
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CP_SET_MODE
        mov w2, 0
        bl pm4.pm4_emit_pkt7_1
        and x25, x25, x0

        // 2. Direct sysmem binning & render control (A7xx)
        mov x0, x19
        movi w1, r3d.GRAS_BIN_CONTROL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_BIN_CONTROL_OFFSET
        mov w2, 0                               // A7xx direct sysmem: RM6_DIRECT_RENDER selects sysmem
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_UNKNOWN_8811_OFFSET
        mov w2, 0x10
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_UNKNOWN_8812_OFFSET
        mov w2, 0x3ff                           // A7xx: all buffers in sysmem
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_UNKNOWN_88F0_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_UNKNOWN_8E06_OFFSET
        movi w2, 0x02080000                     // A740/X1-85 magic reg
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_CCU_CNTL_OFFSET
        mov w2, (2 << 2) | (3 << 5)             // CONCURRENT_RESOLVE_2 | CONCURRENT_UNRESOLVE_FULL
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_BLIT_CLEAR_MODE_OFFSET
        mov w2, 0                               // CLEAR_MODE_SYSMEM
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_CCU_CNTL2_OFFSET
        movi w2, 0x180 << 23                    // CCU bypass: depth_off=0 (1.5MiB), color_off=1.5MiB (384KiB), FULL
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_MODE_CONTROL_OFFSET
        mov w2, 5                               // CONSTANT_DEMOTION_ENABLE | ISAMMODE_GL(2)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_WINDOW_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_WINDOW_OFFSET2_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_WINDOW_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_TP_WINDOW_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_PS_2D_WINDOW_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_TP_RAS_MSAA_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_TP_DEST_MSAA_CNTL_OFFSET
        mov w2, 4                               // MSAA_DISABLE
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.VFD_ADD_OFFSET_OFFSET
        mov w2, 1                               // VFD_ADD_OFFSET_VERTEX
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.PC_MODE_CNTL_OFFSET
        mov w2, 0x3f                            // A740/X1-85 PC_MODE_CNTL
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_UNKNOWN_8E09_OFFSET
        mov w2, 4
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.GRAS_UNKNOWN_8007_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_ALPHA_CONTROL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.VFD_MODE_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.RB_RENDER_CNTL_OFFSET
        mov w2, 0                               // TYPE_TILED=0, LR_TB=0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.GRAS_SU_RENDER_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.GRAS_SC_CNTL_OFFSET
        mov w2, 2                               // CCUSINGLECACHELINESIZE = 2 (bits [2:0])
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // Disable LRZ, FSR, MSAA (1x), dither, sRGB, sample counting
        mov x0, x19
        movi w1, r3d.GRAS_RAS_MSAA_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_DEST_MSAA_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_RAS_MSAA_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEST_MSAA_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_LRZ_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_LRZ_CNTL2_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_LRZ_DEPTH_BUFFER_INFO_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_LRZ_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_FSR_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FSR_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_FSR_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_SAMPLE_COUNT_CONTROL_OFFSET
        mov w2, 1                               // disable sample counting
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DITHER_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_DITHER_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_SRGB_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_SRGB_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 3. Hardware 3D Viewport (X=[0..W], Y=[H..0] top-down NDC->screen, Z=[0..1]) & Scissors
        mov x0, x19
        movi w1, r3d.GRAS_CL_CNTL_OFFSET
        mov w2, 1 << 6                          // ZERO_GB_SCALE_Z = 1 ([0, 1] Z clip space)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.GRAS_CL_GUARDBAND_CLIP_ADJ_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // Compute f32 half_w = width * 0.5, half_h = height * 0.5, -half_h
        ucvtf s0, w22
        movi w9, 0x3f000000                     // 0.5f
        fmov s1, w9
        fmul s0, s0, s1                         // s0 = half_w
        fmov w24, s0                            // w24 = f32(half_w)
        ucvtf s0, w23
        fmul s0, s0, s1                         // s0 = half_h
        fmov w26, s0                            // w26 = f32(half_h)

        mov x0, x19
        movi w1, r3d.GRAS_CL_VPORT_XOFFSET_0
        mov w2, w24
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_VPORT_XSCALE_0
        mov w2, w24
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_VPORT_YOFFSET_0
        mov w2, w26
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_VPORT_YSCALE_0
        eor w2, w26, 0x80000000                 // -half_h (top-down screen Y)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_VPORT_ZOFFSET_0
        mov w2, 0                               // 0.0f
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_VPORT_ZSCALE_0
        movi w2, 0x3f800000                     // 1.0f
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_Z_CLAMP_MIN_0
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CL_Z_CLAMP_MAX_0
        movi w2, 0x3f800000
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // Scissors: TL=(0,0), BR=(width-1, height-1)
        sub w9, w22, 1
        sub w10, w23, 1
        orr w24, w9, w10, lsl 16                // br_xy
        mov x0, x19
        movi w1, r3d.GRAS_SC_WINDOW_SCISSOR_TL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SC_WINDOW_SCISSOR_BR_OFFSET
        mov w2, w24
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SC_VIEWPORT_SCISSOR_TL_0
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SC_VIEWPORT_SCISSOR_BR_0
        mov w2, w24
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SC_SCREEN_SCISSOR_TL_0
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SC_SCREEN_SCISSOR_BR_0
        mov w2, w24
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // Triangle setup / cull mode
        ldr w9, [x20, GfxDrawDesc.cull_mode]
        mov w2, 0
        cmp w9, 1
        mov w10, 2                              // CULL_BACK (bit 1)
        csel w2, w10, w2, eq
        cmp w9, 2
        mov w10, 1                              // CULL_FRONT (bit 0)
        csel w2, w10, w2, eq
        mov x0, x19
        movi w1, r3d.GRAS_SU_CNTL_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.GRAS_SU_CONSERVATIVE_RAS_CNTL_OFF
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.PC_DGEN_SU_CONSERVATIVE_RAS_CNTL
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.PC_RASTER_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.PC_RASTER_CNTL_V2_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.PC_POLYGON_MODE_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_POLYGON_MODE2_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_UNKNOWN_8110_OFFSET
        mov w2, 2
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_FS_UNKNOWN_A9AA_OFFSET
        mov w2, 0                               // fs_disable = false
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 4. Disable unused shader stages (HS, DS, GS)
        mov x0, x19
        movi w1, r3d.SP_HS_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_HS_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_DS_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_DS_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_GS_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_GS_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 5. Vertex Fetch & Decode (VFD): 1 interleaved VB (fetch_cnt=1), 2 vec4 float attrs (decode_cnt=2) -> r0.xyzw, r1.xyzw
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_0_OFFSET
        mov w2, 1 | (2 << 8)                    // fetch_cnt = 1, decode_cnt = 2
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_1_OFFSET
        movi w2, 0xfcfcfcfc                     // all sysvals INVALID_REG
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_2_OFFSET
        movi w2, 0x0000fcfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_3_OFFSET
        movi w2, 0xfcfcfcfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_4_OFFSET
        mov w2, 0xfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_5_OFFSET
        mov w2, 0xfcfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_CONTROL_6_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_INDEX_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_INSTANCE_START_OFFSET_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // VFD_FETCH[0]: vertex buffer base, size, stride
        mov x0, x19
        movi w1, r3d.VFD_FETCH_0_BASE
        ldr x2, [x20, GfxDrawDesc.vb_gpu_va]
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_FETCH_0_SIZE
        ldr w2, [x20, GfxDrawDesc.vb_size]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_FETCH_0_STRIDE
        ldr w2, [x20, GfxDrawDesc.vb_stride]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // VFD_DECODE[0]: idx=0, off=0, FMT6_32_32_32_32_FLOAT (0x82), FLOAT=1 -> r0.xyzw
        mov x0, x19
        movi w1, r3d.VFD_DECODE_0_INSTR
        movi w2, (r3d.FMT6_32_32_32_32_FLOAT << 20) | (1 << 30) | (1 << 31)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_DECODE_0_STEP_RATE
        mov w2, 1
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // VFD_DECODE[1]: idx=0, off=16, FMT6_32_32_32_32_FLOAT (0x82), FLOAT=1 -> r1.xyzw
        mov x0, x19
        movi w1, r3d.VFD_DECODE_1_INSTR
        movi w2, (16 << 5) | (r3d.FMT6_32_32_32_32_FLOAT << 20) | (1 << 30) | (1 << 31)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_DECODE_1_STEP_RATE
        mov w2, 1
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.VFD_DEST_CNTL_0
        mov w2, 0xf | (0 << 4)                  // r0.xyzw
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VFD_DEST_CNTL_1
        mov w2, 0xf | (4 << 4)                  // r1.xyzw
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 6. Vertex Shader (SP_VS_*) + VPC Linkage (out_col=r3.xyzw @ loc 0..3, out_pos=r2.xyzw @ loc 4..7)
        ldr w9, [x20, GfxDrawDesc.vs_full_regs]
        and w2, w9, 0x3f
        lsl w2, w2, 7
        lsr w9, w9, 16
        and w9, w9, 0x7e                        // branchstack even-aligned (bits [19:14])
        orr w2, w2, w9, lsl 13
        movi w3, (1 << 20)                      // SP_VS_CTRL_REG0: MERGEDREGS(20), THREADMODE=MULTI(0)
        orr w2, w2, w3
        mov x0, x19
        movi w1, r3d.SP_VS_CTRL_REG0_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_VS_OBJ_FIRST_EXEC_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_OBJ_START_OFFSET
        ldr x2, [x20, GfxDrawDesc.vs_gpu_va]
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_PVT_MEM_PARAM_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_PVT_MEM_ADDR_OFFSET
        mov x2, 0
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_PVT_MEM_SIZE_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_PVT_MEM_HW_STACK_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_VGPR_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_CONFIG_OFFSET
        mov w2, 0x100                           // ENABLED
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_INSTRLEN_OFFSET
        ldr w2, [x20, GfxDrawDesc.vs_instrlen]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        ldr w2, [x20, GfxDrawDesc.vs_const_vec4s]
        add w2, w2, 3
        lsr w2, w2, 2                           // CONSTLEN shr=2 (units of 4 vec4s)
        and w2, w2, 0xff
        orr w2, w2, 0x100                       // HLSQ_VS_CNTL: constlen | ENABLED
        mov x0, x19
        movi w1, r3d.HLSQ_VS_CNTL_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // VS -> VPC outputs: [0] = r3.xyzw (regid 12) -> loc 0, [1] = r2.xyzw (regid 8) -> loc 4
        mov x0, x19
        movi w1, r3d.SP_VS_OUT_0
        movi w2, (12 | (0xf << 8)) | ((8 | (0xf << 8)) << 16)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_VPC_DST_0
        mov w2, 0 | (4 << 8)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_VS_PRIMITIVE_CNTL_OFFSET
        mov w2, 2                               // OUT=2, FLAGS_REGID=0 (VS has no GS flags)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // VPC / PC linkage
        mov x0, x19
        movi w1, r3d.PC_PRIMITIVE_CNTL_0_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_PRIMITIVE_CNTL_0_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VS_PACK_OFFSET
        movi w2, 8 | (4 << 8) | (0xff << 16)    // STRIDE_IN_VPC=8, POSITIONLOC=4, PSIZELOC=0xff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.PC_VS_OUT_CNTL_OFFSET
        mov w2, 8                               // STRIDE_IN_VPC=8
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VS_CLIP_CNTL_OFFSET
        movi w2, 0x00ffff00                     // CLIP_MASK=0, DIST03=0xff, DIST47=0xff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VS_CLIP_CNTL_V2_OFFSET
        movi w2, 0x00ffff00
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_VS_CL_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VS_LAYER_CNTL_OFFSET
        movi w2, 0x00ffffff                     // LAYERLOC=0xff, VIEWLOC=0xff, SHADINGRATELOC=0xff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VS_LAYER_CNTL_V2_OFFSET
        movi w2, 0x00ffffff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_VS_LAYER_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_CNTL_0_OFFSET
        movi w2, 4 | (0xff << 8) | (1 << 16) | (0xff << 24) // NUMNONPOSVAR=4, PRIMIDLOC=0xff, VARYING=1, VIEWIDLOC=0xff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.PC_PS_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VARYING_INTERP_0
        mov w2, 0                               // smooth perspective interpolation for loc 0..3
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VARYING_PS_REPL_0
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VAR_DISABLE_0
        movi w2, 0xfffffff0                     // enable varying locs 0..3 only
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VAR_DISABLE_0 + 1
        movi w2, 0xffffffff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VAR_DISABLE_0 + 2
        movi w2, 0xffffffff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_VAR_DISABLE_0 + 3
        movi w2, 0xffffffff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.VPC_SO_DISABLE_OFFSET
        mov w2, 1
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 7. Fragment Shader (SP_FS_*, HLSQ_CONTROL_*, GRAS_CNTL, RB_RENDER_CONTROL0)
        ldr w9, [x20, GfxDrawDesc.fs_full_regs]
        and w2, w9, 0x3f
        lsl w2, w2, 7
        lsr w9, w9, 16
        and w9, w9, 0x7e                        // branchstack even-aligned (bits [19:14])
        orr w2, w2, w9, lsl 13
        movi w3, (1 << 31) | (1 << 24) | (1 << 22) | (1 << 20)  // MERGEDREGS | UNK24 | VARYING | THREAD128
        orr w2, w2, w3
        mov x0, x19
        movi w1, r3d.SP_FS_CTRL_REG0_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        mov x0, x19
        movi w1, r3d.SP_FS_OBJ_FIRST_EXEC_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_OBJ_START_OFFSET
        ldr x2, [x20, GfxDrawDesc.fs_gpu_va]
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_PVT_MEM_PARAM_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_PVT_MEM_ADDR_OFFSET
        mov x2, 0
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_PVT_MEM_SIZE_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_PVT_MEM_HW_STACK_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_VGPR_CONFIG_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_PS_ALIASED_COMPONENTS_CTRL
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_PS_ALIASED_COMPONENTS
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_FS_UNKNOWN_A9AA_OFFSET
        mov w2, 0                               // fs_disable = false
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_PREFETCH_CNTL_OFFSET
        movi w2, (0x1ff << 6) | (0x1ff << 16)   // A7xx CONSTSLOTID=0x1ff, CONSTSLOTID4COORD=0x1ff
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_UNKNOWN_A9AE_OFFSET
        movi w2, 2 | (1 << 8) | (1 << 9)        // sysval_regs_count=2 (r0.xy ij) | UNK8 | UNK9
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_CONFIG_OFFSET
        mov w2, 0x100                           // ENABLED
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_INSTRLEN_OFFSET
        ldr w2, [x20, GfxDrawDesc.fs_instrlen]
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        ldr w2, [x20, GfxDrawDesc.fs_const_vec4s]
        add w2, w2, 3
        lsr w2, w2, 2                           // CONSTLEN shr=2 (units of 4 vec4s)
        and w2, w2, 0xff
        orr w2, w2, 0x100                       // HLSQ_FS_CNTL: constlen | ENABLED
        mov x0, x19
        movi w1, r3d.HLSQ_FS_CNTL_OFFSET
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // FS barycentric interpolation inputs: IJ_PERSP_PIXEL in r0.x:r0.y!
        mov x0, x19
        movi w1, r3d.HLSQ_FS_CNTL_0_OFFSET
        mov w2, 1 | (1 << 1)                    // THREAD128 | VARYINGS
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_CONTROL_1_REG_OFFSET
        mov w2, 7                               // A7xx prim_alloc_threshold = 7
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_CONTROL_2_REG_OFFSET
        movi w2, 0xfcfcfcfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_CONTROL_3_REG_OFFSET
        movi w2, 0xfcfcfc00                     // IJ_PERSP_PIXEL = r0.x (0), others INVALID
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_CONTROL_4_REG_OFFSET
        movi w2, 0xfcfcfcfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.HLSQ_CONTROL_5_REG_OFFSET
        mov w2, 0xfcfc
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_CNTL_OFFSET
        mov w2, 1                               // IJ_PERSP_PIXEL = 1
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_RENDER_CONTROL0_OFFSET
        mov w2, 1 | (1 << 10)                   // IJ_PERSP_PIXEL | UNK10 (enable_varyings)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_RENDER_CONTROL1_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 8. Color Output (MRT0 = linear RGBA8 from FS r1.xyzw)
        mov x0, x19
        movi w1, r3d.SP_FS_OUTPUT_CNTL0_OFFSET
        movi w2, 0xfcfcfc00                     // DEPTH/SAMPMASK/STENCILREF = INVALID
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_FS_OUTPUT_CNTL0_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_OUTPUT_CNTL1_OFFSET
        mov w2, 1                               // 1 MRT
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_FS_OUTPUT_CNTL1_OFFSET
        mov w2, 1                               // 1 MRT
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_RENDER_COMPONENTS_OFFSET
        mov w2, 0xf                             // RT0 RGBA
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_RENDER_COMPONENTS_OFFSET
        mov w2, 0xf
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_OUTPUT_0
        mov w2, 4                               // r1.x (full-precision vec4 RGBA output)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_FS_MRT_0
        mov w2, r3d.FMT6_8_8_8_8_UNORM
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.SP_BLEND_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_BLEND_CNTL_OFFSET
        movi w2, 0xffff << 16                   // sample_mask = 0xffff, blend off
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_MRT_CONTROL_0
        mov w2, 0xf << 7                        // COMPONENT_ENABLE = 0xf (RGBA)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_MRT_BUF_INFO_0
        mov w2, r3d.FMT6_8_8_8_8_UNORM          // LINEAR, SWAP_WZYX=0 (RGBA8)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_MRT_PITCH_0
        ldr w2, [x20, GfxDrawDesc.color_pitch]
        lsr w2, w2, 6                           // pitch in 64-byte units
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_MRT_ARRAY_PITCH_0
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_MRT_BASE_0
        ldr x2, [x20, GfxDrawDesc.color_gpu_va]
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_MRT_BASE_GMEM_0
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        // 9. Optional Hardware Z32_FLOAT Depth Buffer (FUNC_LESS + Z write)
        mov x0, x19
        movi w1, r3d.RB_STENCIL_CONTROL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SU_STENCIL_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_PLANE_CNTL_OFFSET
        mov w2, 0                               // EARLY_Z
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SU_DEPTH_PLANE_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0

        ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
        cbz x9, .no_depth

        // Depth enabled: Z_TEST_ENABLE | Z_WRITE_ENABLE | FUNC_LESS<<2 | Z_READ_ENABLE
        mov x0, x19
        movi w1, r3d.RB_DEPTH_CNTL_OFFSET
        mov w2, 1 | (1 << 1) | (r3d.FUNC_LESS << 2) | (1 << 6)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SU_DEPTH_CNTL_OFFSET
        mov w2, 1
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_BUFFER_INFO_OFFSET
        mov w2, r3d.DEPTH6_32 | (3 << 5)        // A7xx Z32_FLOAT + TILE6_3 (macrotiled; HW depth requires TILE6_3)
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SU_DEPTH_BUFFER_INFO_OFFSET
        mov w2, r3d.DEPTH6_32
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_BUFFER_PITCH_OFFSET
        ldr w2, [x20, GfxDrawDesc.depth_pitch]
        lsr w2, w2, 6
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_BUFFER_ARRAY_PITCH_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_BUFFER_BASE_OFFSET
        ldr x2, [x20, GfxDrawDesc.depth_gpu_va]
        bl pm4.pm4_emit_pkt4_reg2
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_BUFFER_BASE_GMEM_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        b .depth_done
    .no_depth:
        mov x0, x19
        movi w1, r3d.RB_DEPTH_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SU_DEPTH_CNTL_OFFSET
        mov w2, 0
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.RB_DEPTH_BUFFER_INFO_OFFSET
        mov w2, r3d.DEPTH6_NONE
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
        mov x0, x19
        movi w1, r3d.GRAS_SU_DEPTH_BUFFER_INFO_OFFSET
        mov w2, r3d.DEPTH6_NONE
        bl pm4.pm4_emit_pkt4_reg1
        and x25, x25, x0
    .depth_done:

        // 10. Upload optional VS & FS constants
        ldr w5, [x20, GfxDrawDesc.vs_const_upload_vec4s]
        cbz w5, .no_vs_c
        mov x0, x19
        mov w1, r3d.CP_LOAD_STATE6_GEOM
        mov w2, r3d.SB6_VS_SHADER
        mov w3, 0
        ldr x4, [x20, GfxDrawDesc.vs_consts_ptr]
        bl pm4.pm4_emit_load_state6_stage
        and x25, x25, x0
    .no_vs_c:
        ldr w5, [x20, GfxDrawDesc.fs_const_upload_vec4s]
        cbz w5, .no_fs_c
        mov x0, x19
        mov w1, pm4r.CP_LOAD_STATE6_FRAG
        mov w2, r3d.SB6_FS_SHADER
        mov w3, 0
        ldr x4, [x20, GfxDrawDesc.fs_consts_ptr]
        bl pm4.pm4_emit_load_state6_stage
        and x25, x25, x0
    .no_fs_c:

        // 11. Issue Hardware 3D Draw: CP_DRAW_INDX_OFFSET (indexed DMA or non-indexed AUTO_INDEX)
        ldr x4, [x20, GfxDrawDesc.ib_gpu_va]
        cbnz x4, .draw_indexed
        mov x0, x19
        movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_AUTO_INDEX << 6) | (r3d.DI_VIS_IGNORE << 8)
        mov w2, 1                               // 1 instance
        ldr w3, [x20, GfxDrawDesc.vertex_count]
        bl pm4.pm4_emit_draw_indx_offset
        and x25, x25, x0
        b .post_draw
    .draw_indexed:
        mov x0, x19
        movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_DMA << 6) | (r3d.DI_VIS_IGNORE << 8) | (r3d.DI_INDEX_SIZE_32 << 10)
        mov w2, 1
        ldr w3, [x20, GfxDrawDesc.vertex_count]
        mov w5, w3                              // max_indices = index_count
        bl pm4.pm4_emit_draw_indx_offset_dma
        and x25, x25, x0

    .post_draw:
        // 12. Flush RB CCU color & depth caches to sysmem + WMW + WFI
        mov x0, x19
        mov w1, pm4r.CCU_FLUSH_COLOR
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CCU_FLUSH_DEPTH
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        mov w1, pm4r.CACHE_FLUSH7
        bl pm4.pm4_emit_event_write7_bare
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_wait_mem_writes
        and x25, x25, x0

        mov x0, x19
        bl pm4.pm4_emit_wait_for_idle
        and x25, x25, x0

        cbz x25, .fail
        mov x0, 1
        b .done

    .fail:
        str x27, [x19, pm4.Pm4Stream.dwords]
    .ret_zero:
        mov x0, 0
    .done:
    end
    ret

end
end
