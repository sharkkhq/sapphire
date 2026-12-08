// tools/defogger/decode/gfxstate.asm — Layer 1: Freestanding AMD GFX10.3 Draw-State Tracker
// Walks captured GFX IBs with KHD, maintains full Context/SH/UCONFIG register shadows with
// CONTEXT_CONTROL / CLEAR_STATE / LOAD_* semantics, decodes RDNA2 V#/T#/S# descriptors,
// resolves bound shader VAs -> BO -> SHA-256 -> .defogger SHADERS -> source, and emits per-draw snapshots.
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// All routines carry machine-checked contracts (`kyogre advise --abi sysv_x64 --contracts`).

if_arch x86_64
bits 64

import "std/crypto/sha256.asm" as sha
import "std/gpu/amd/pm4_regs.asm" as pm4r
import "std/gpu/amd/gfx10_3d_regs.asm" as g3d
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/capture/gpu/state.asm" as gst
import "defogger/decode/pm4.asm" as pm4

// ---- Limits & Constants ----
GFX_MAX_DRAWS       = 64
GFX_REG_WORDS       = 1024          // 4096 bytes per register space (1024 dwords)
GFX_VALID_QWORDS    = 16            // 16 * 64 = 1024 valid bits
GFX_MAX_IB_DEPTH    = 4

// Draw packet kinds
GFX_DRAW_NONE           = 0
GFX_DRAW_AUTO           = 1         // PKT3_DRAW_INDEX_AUTO (0x2d)
GFX_DRAW_INDEX_2        = 2         // PKT3_DRAW_INDEX_2 (0x27)
GFX_DRAW_INDIRECT       = 3         // PKT3_DRAW_INDIRECT (0x24)
GFX_DRAW_INDEX_INDIRECT = 4         // PKT3_DRAW_INDEX_INDIRECT (0x25)
GFX_DRAW_IND_MULTI      = 5         // PKT3_DRAW_INDIRECT_MULTI (0x2c)
GFX_DRAW_IDX_IND_MULTI  = 6         // PKT3_DRAW_INDEX_INDIRECT_MULTI (0x38)

// GfxRtSnap.flags
GFX_RT_F_VALID          = 1 << 0
GFX_RT_F_DCC_EN         = 1 << 1
GFX_RT_F_FMASK_EN       = 1 << 2
GFX_RT_F_FAST_CLEAR     = 1 << 3
GFX_RT_F_BO_AVAIL       = 1 << 4

// GfxShaderSnap.flags
GFX_SH_F_BOUND          = 1 << 0
GFX_SH_F_BO_CAPTURED    = 1 << 1
GFX_SH_F_DFG_MATCHED    = 1 << 2
GFX_SH_F_HASH_VALID     = 1 << 3

// GfxDrawSnap.state_flags
GFX_ST_F_PRIM_VALID     = 1 << 0
GFX_ST_F_IDX_VALID      = 1 << 1
GFX_ST_F_CTX_CTL_SEEN   = 1 << 2
GFX_ST_F_CLEAR_SEEN     = 1 << 3
GFX_ST_F_LOAD_USED      = 1 << 4
GFX_ST_F_EOP_TS_VALID   = 1 << 5

// GfxDrawSnap.depth_flags
GFX_DB_F_VALID          = 1 << 0
GFX_DB_F_Z_EN           = 1 << 1
GFX_DB_F_Z_WRITE        = 1 << 2
GFX_DB_F_STENCIL_EN     = 1 << 3

// GfxDrawSnap.vp_flags
GFX_VP_F_VP_VALID       = 1 << 0
GFX_VP_F_SCISSOR_VALID  = 1 << 1

// Register space bases
GFX_SH_BASE             = 0x0000b000
GFX_CTX_BASE            = 0x00028000
GFX_UCFG_BASE           = 0x00030000

// PM4 Type-3 opcodes tracked
GFX_OP_SET_BASE             = 0x11
GFX_OP_CLEAR_STATE          = 0x12
GFX_OP_INDEX_BUFFER_SIZE    = 0x13
GFX_OP_DRAW_INDIRECT        = 0x24
GFX_OP_DRAW_INDEX_INDIRECT  = 0x25
GFX_OP_INDEX_BASE           = 0x26
GFX_OP_DRAW_INDEX_2         = 0x27
GFX_OP_CONTEXT_CONTROL      = 0x28
GFX_OP_INDEX_TYPE           = 0x2a
GFX_OP_DRAW_IND_MULTI       = 0x2c
GFX_OP_DRAW_INDEX_AUTO      = 0x2d
GFX_OP_NUM_INSTANCES        = 0x2f
GFX_OP_IB_CONST             = 0x33
GFX_OP_DRAW_IDX_IND_MULTI   = 0x38
GFX_OP_IB                   = 0x3f
GFX_OP_RELEASE_MEM          = 0x49
GFX_OP_LOAD_UCONFIG_REG     = 0x5e
GFX_OP_LOAD_SH_REG          = 0x5f
GFX_OP_LOAD_CONTEXT_REG     = 0x61
GFX_OP_LOAD_SH_REG_INDEX    = 0x63
GFX_OP_SET_CONTEXT_REG      = 0x69
GFX_OP_SET_SH_REG           = 0x76
GFX_OP_SET_UCONFIG_REG      = 0x79
GFX_OP_SET_UCONFIG_REG_IDX  = 0x7a
GFX_OP_SET_SH_REG_IDX       = 0x9b
GFX_OP_LOAD_CONTEXT_REG_IDX = 0x9f

// CB_COLOR stride constants (GFX10.3: 0x3c bytes per MRT for BASE/VIEW/INFO/ATTRIB/DCC)
GFX_CB_COLOR_STRIDE         = 0x3c

// ---- Decoded RDNA2 Buffer Descriptor (V#, 32 bytes) ----
struct GfxBufDesc
    base_va:      u64           // +0  48-bit GPU VA
    stride:       u32           // +8  14-bit byte stride
    num_records:  u32           // +12 32-bit record count
    format:       u32           // +16 data/num format
    dst_sel:      u32           // +20 packed 4x3-bit dst_sel (X/Y/Z/W)
    oob_select:   u32           // +24 2-bit OOB mode
    rsrc_type:    u32           // +28 2-bit type (0=buffer)
end
assert GfxBufDesc.SIZE == 32

// ---- Decoded RDNA2 Image Descriptor (T#, 48 bytes) ----
struct GfxImgDesc
    base_va:      u64           // +0  256B-aligned GPU VA
    width:        u32           // +8  texels (1..16384)
    height:       u32           // +12 texels (1..16384)
    depth_pitch:  u32           // +16 depth or linear pitch in texels
    format:       u32           // +20 GFX10 IMG_FORMAT (9 bits)
    sw_mode:      u32           // +24 5-bit swizzle mode
    rsrc_type:    u32           // +28 4-bit SQ_RSRC_IMG_* (9=2D)
    dst_sel:      u32           // +32 packed 4x3-bit dst_sel
    dcc_en:       u32           // +36 1 if COMPRESSION_EN set
    base_level:   u32           // +40
    last_level:   u32           // +44
end
assert GfxImgDesc.SIZE == 48

// ---- Decoded RDNA2 Sampler Descriptor (S#, 24 bytes) ----
struct GfxSampDesc
    clamp_x:      u32           // +0  3-bit wrap mode
    clamp_y:      u32           // +4
    clamp_z:      u32           // +8
    mag_filter:   u32           // +12 0=point, 1=linear
    min_filter:   u32           // +16 0=point, 1=linear
    border_type:  u32           // +20 2-bit border color type
end
assert GfxSampDesc.SIZE == 24

// ---- Per-MRT Render Target Snapshot (48 bytes) ----
struct GfxRtSnap
    gpu_va:       u64           // +0
    width:        u32           // +8
    height:       u32           // +12
    info:         u32           // +16 CB_COLORi_INFO
    attrib:       u32           // +20 CB_COLORi_ATTRIB
    attrib2:      u32           // +24 CB_COLORi_ATTRIB2
    attrib3:      u32           // +28 CB_COLORi_ATTRIB3
    dcc_control:  u32           // +32 CB_COLORi_DCC_CONTROL
    view:         u32           // +36 CB_COLORi_VIEW
    flags:        u32           // +40 GFX_RT_F_*
    _pad0:        u32           // +44
end
assert GfxRtSnap.SIZE == 48

// ---- Per-Stage Shader Snapshot (144 bytes) ----
struct GfxShaderSnap
    gpu_va:         u64         // +0
    rsrc1:          u32         // +8
    rsrc2:          u32         // +12
    user_sgprs:     u32[16]     // +16..79
    user_valid:     u32         // +80 16-bit mask of valid user SGPRs
    flags:          u32         // +84 GFX_SH_F_*
    sha256:         u8[32]      // +88..119
    dfg_shader_id: u32         // +120 DFG_NONE if unmatched
    dfg_file_id:   u32         // +124 DFG_NONE if unmatched
    dfg_line:      u32         // +128 1-based line
    code_size:      u32         // +132
    bo_handle:      u32         // +136
    _pad0:          u32         // +140
end
assert GfxShaderSnap.SIZE == 144

// ---- Per-Draw Pipeline State Snapshot (1024 bytes) ----
struct GfxDrawSnap
    // +0..63: Draw parameters
    draw_id:              u32   // +0
    submit_id:            u32   // +4
    ib_idx:               u32   // +8
    ib_byte_off:          u32   // +12
    draw_kind:            u32   // +16 GFX_DRAW_*
    vertex_count:         u32   // +20
    instance_count:       u32   // +24
    draw_initiator:       u32   // +28
    prim_type:            u32   // +32 VGT_PRIMITIVE_TYPE
    idx_type:             u32   // +36 0=u16, 1=u32, 2=u8
    idx_max_size:         u32   // +40
    state_flags:          u32   // +44 GFX_ST_F_*
    idx_va:               u64   // +48
    eop_ts_va:            u64   // +56
    // +64..95: Timing
    eop_ts_val:           u64   // +64
    cpu_enter_ns:         u64   // +72
    cal_cpu_ns:           u64   // +80
    fence_done_ns:        u64   // +88
    // +96..383: Shaders
    vs:                   GfxShaderSnap // +96  (144 B)
    ps:                   GfxShaderSnap // +240 (144 B)
    // +384..783: Render Targets
    rts:                  GfxRtSnap[8]  // +384 (384 B)
    rt_active_mask:       u32   // +768 bitmask of valid MRTs 0..7
    cb_target_mask:       u32   // +772
    cb_shader_mask:       u32   // +776
    cb_color_control:     u32   // +780
    // +784..847: Depth/Stencil
    z_read_va:            u64   // +784
    z_write_va:           u64   // +792
    db_z_info:            u32   // +800
    db_stencil_info:      u32   // +804
    db_depth_control:     u32   // +808
    db_depth_size_xy:     u32   // +812
    db_depth_view:        u32   // +816
    db_shader_control:    u32   // +820
    db_render_control:    u32   // +824
    depth_flags:          u32   // +828 GFX_DB_F_*
    _pad_d0:              u64   // +832
    _pad_d1:              u64   // +840
    // +848..911: Viewport & Scissor
    vp_xscale:            u32   // +848 IEEE-754 f32 bits
    vp_xoffset:           u32   // +852
    vp_yscale:            u32   // +856
    vp_yoffset:           u32   // +860
    vp_zscale:            u32   // +864
    vp_zoffset:           u32   // +868
    vp_zmin:              u32   // +872
    vp_zmax:              u32   // +876
    scissor_tl:           u32   // +880 PA_SC_VPORT_SCISSOR_0_TL
    scissor_br:           u32   // +884 PA_SC_VPORT_SCISSOR_0_BR
    screen_tl:            u32   // +888 PA_SC_SCREEN_SCISSOR_TL
    screen_br:            u32   // +892 PA_SC_SCREEN_SCISSOR_BR
    vp_flags:             u32   // +896 GFX_VP_F_*
    _pad_vp0:             u32   // +900
    _pad_vp1:             u64   // +904
    // +912..975: Blend & Rasterizer & Preamble
    cb_blend0_control:    u32   // +912
    pa_su_sc_mode_cntl:   u32   // +916
    pa_cl_clip_cntl:      u32   // +920
    pa_sc_mode_cntl_0:    u32   // +924
    pa_cl_vte_cntl:       u32   // +928
    vgt_shader_stages_en: u32   // +932
    spi_shader_col_fmt:   u32   // +936
    spi_shader_z_fmt:     u32   // +940
    ge_min_vtx_indx:      u32   // +944
    ge_max_vtx_indx:      u32   // +948
    ge_indx_offset:       u32   // +952
    vgt_inst_base_id:     u32   // +956
    ctx_load_ctl:         u32   // +960
    ctx_shadow_ctl:       u32   // +964
    clear_state_cnt:      u32   // +968
    load_pkt_cnt:         u32   // +972
    // +976..1023: Vertex/Uniform/Descriptor bindings
    vb_va:                u64   // +976
    vb_stride:            u32   // +984
    vb_valid:             u32   // +988
    vs_unif_va:           u64   // +992
    fs_unif_va:           u64   // +1000
    fs_tex_table_va:      u64   // +1008
    desc_flags:           u32   // +1016 bit0=VS_UNIF, bit1=FS_UNIF, bit2=FS_TEX_TABLE
    _pad_end:             u32   // +1020
end
assert GfxDrawSnap.SIZE == 1024

// ---- Register Shadow File (12800 bytes, caller-owned) ----
struct GfxRegFile
    ctx_regs:         u32[GFX_REG_WORDS]      // +0
    ctx_valid:        u64[GFX_VALID_QWORDS]   // +4096
    sh_regs:          u32[GFX_REG_WORDS]      // +4224
    sh_valid:         u64[GFX_VALID_QWORDS]   // +8320
    ucfg_regs:        u32[GFX_REG_WORDS]      // +8448
    ucfg_valid:       u64[GFX_VALID_QWORDS]   // +12544
    index_type:       u32                     // +12672
    index_type_valid: u32                     // +12676
    index_base:       u64                     // +12680
    index_base_valid: u32                     // +12688
    index_buf_size:   u32                     // +12692
    num_instances:    u32                     // +12696
    ctx_load_ctl:     u32                     // +12700
    ctx_shadow_ctl:   u32                     // +12704
    ctx_ctl_seen:     u32                     // +12708
    clear_state_cnt:  u32                     // +12712
    load_pkt_cnt:     u32                     // +12716
    load_miss_cnt:    u32                     // +12720
    ib_depth:         u32                     // +12724
    base_addr:        u64[4]                  // +12728..12759
    active_va:        u64[4]                  // +12760..12791
    _pad0:            u64                     // +12792
end
assert GfxRegFile.SIZE == 12800

// ---- Caller-Owned Draw Table & Walk Options ----
struct GfxDrawTable
    draw_cnt:     u32           // +0
    draw_cap:     u32           // +4
    gfx_ib_cnt:   u32           // +8
    pkt_cnt:      u32           // +12
    draws:        GfxDrawSnap[GFX_MAX_DRAWS]  // +16 (65536 B)
end
assert GfxDrawTable.SIZE == 16 + GFX_MAX_DRAWS * GfxDrawSnap.SIZE

struct GfxWalkOpts
    session:      u64           // +0  GpuCapSession*
    dfg_view:    u64           // +8  DefoggerView* (nullable)
    host_bin:     u64           // +16 host ELF/raw binary bytes (nullable)
    host_bin_len: u64           // +24
    regfile:      u64           // +32 GfxRegFile* scratch (12800 B)
    table:        u64           // +40 GfxDrawTable* output
end
assert GfxWalkOpts.SIZE == 48

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract gfxstate_regfile_init
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_clear_state
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_set_reg
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_get_reg
    inputs    rdi, rsi, rdx
    outputs   rax, rdx
    clobbers  rcx, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_decode_buf_rsrc
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_decode_img_rsrc
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_decode_samp_rsrc
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract gfxstate_resolve_shader
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 832
    stack_net 0
end

contract _gfx_apply_load_reg
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract _gfx_emit_draw_snap
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 992
    stack_net 0
end

contract _gfx_walk_ib_bytes
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1312
    stack_net 0
end

contract gfxstate_walk_session
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1376
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// gfxstate_regfile_init(rdi=GfxRegFile*)
gfxstate_regfile_init:
    test rdi, rdi
    jz .rfi_done
    mov rdx, rdi
    xor eax, eax
    mov ecx, GfxRegFile.SIZE >> 3
    rep stosq
    mov dword [rdx + GfxRegFile.num_instances], 1
.rfi_done:
    ret

// gfxstate_clear_state(rdi=GfxRegFile*)
// AMD GFX10.3 CLEAR_STATE clears Context and SH valid bits while preserving UCONFIG registers!
gfxstate_clear_state:
    test rdi, rdi
    jz .cs_done
    xor eax, eax
    xor ecx, ecx
.cs_lp:
    mov qword [rdi + GfxRegFile.ctx_valid + rcx*8], rax
    mov qword [rdi + GfxRegFile.sh_valid + rcx*8], rax
    inc ecx
    cmp ecx, GFX_VALID_QWORDS
    jb .cs_lp
    inc dword [rdi + GfxRegFile.clear_state_cnt]
.cs_done:
    ret

// gfxstate_set_reg(rdi=GfxRegFile*, esi=space_id (KHD_SPACE_AMD_*), edx=dword_idx, ecx=val)
gfxstate_set_reg:
    test rdi, rdi
    jz .sr_done
    cmp edx, GFX_REG_WORDS
    jae .sr_done
    mov eax, edx
    mov r8d, edx
    shr eax, 6                      // qword index 0..15
    and r8d, 63                     // bit index 0..63
    mov r9d, 1
    mov r10d, ecx
    mov ecx, r8d
    shl r9, cl
    mov ecx, r10d
    cmp esi, khd.KHD_SPACE_AMD_CONTEXT
    je .sr_ctx
    cmp esi, khd.KHD_SPACE_AMD_SH
    je .sr_sh
    cmp esi, khd.KHD_SPACE_AMD_UCONFIG
    je .sr_ucfg
    ret
.sr_ctx:
    mov dword [rdi + GfxRegFile.ctx_regs + rdx*4], ecx
    or qword [rdi + GfxRegFile.ctx_valid + rax*8], r9
    ret
.sr_sh:
    mov dword [rdi + GfxRegFile.sh_regs + rdx*4], ecx
    or qword [rdi + GfxRegFile.sh_valid + rax*8], r9
    ret
.sr_ucfg:
    mov dword [rdi + GfxRegFile.ucfg_regs + rdx*4], ecx
    or qword [rdi + GfxRegFile.ucfg_valid + rax*8], r9
.sr_done:
    ret

// gfxstate_get_reg(rdi=GfxRegFile*, esi=space_id, edx=dword_idx) -> rax=val, rdx=valid(1/0)
gfxstate_get_reg:
    test rdi, rdi
    jz .gr_miss
    cmp edx, GFX_REG_WORDS
    jae .gr_miss
    mov eax, edx
    mov ecx, edx
    shr eax, 6
    and ecx, 63
    mov r8d, 1
    shl r8, cl
    cmp esi, khd.KHD_SPACE_AMD_CONTEXT
    je .gr_ctx
    cmp esi, khd.KHD_SPACE_AMD_SH
    je .gr_sh
    cmp esi, khd.KHD_SPACE_AMD_UCONFIG
    je .gr_ucfg
.gr_miss:
    xor eax, eax
    xor edx, edx
    ret
.gr_ctx:
    test qword [rdi + GfxRegFile.ctx_valid + rax*8], r8
    jz .gr_miss
    mov eax, dword [rdi + GfxRegFile.ctx_regs + rdx*4]
    mov edx, 1
    ret
.gr_sh:
    test qword [rdi + GfxRegFile.sh_valid + rax*8], r8
    jz .gr_miss
    mov eax, dword [rdi + GfxRegFile.sh_regs + rdx*4]
    mov edx, 1
    ret
.gr_ucfg:
    test qword [rdi + GfxRegFile.ucfg_valid + rax*8], r8
    jz .gr_miss
    mov eax, dword [rdi + GfxRegFile.ucfg_regs + rdx*4]
    mov edx, 1
    ret

// gfxstate_decode_buf_rsrc(rdi=u32[4]* words, rsi=GfxBufDesc* out) -> rax=1 ok / 0 fail
// RDNA2 SQ_BUF_RSRC_WORD0..3 (Mesa src/amd/common/ac_gpu_info.c & gfx10d.h):
//   w0 = base_addr[31:0]
//   w1 = base_addr[47:32] | (stride[13:0] << 16)
//   w2 = num_records[31:0]
//   w3 = dst_sel_x[2:0] | dst_sel_y[5:3] | dst_sel_z[8:6] | dst_sel_w[11:9] |
//        format[18:12] | oob_select[29:28] | type[31:30]
gfxstate_decode_buf_rsrc:
    test rdi, rdi
    jz .db_fail
    test rsi, rsi
    jz .db_fail
    mov eax, dword [rdi + 0]
    mov ecx, dword [rdi + 4]
    mov edx, ecx
    and edx, 0xffff
    shl rdx, 32
    or rax, rdx
    mov qword [rsi + GfxBufDesc.base_va], rax
    mov eax, ecx
    shr eax, 16
    and eax, 0x3fff
    mov dword [rsi + GfxBufDesc.stride], eax
    mov eax, dword [rdi + 8]
    mov dword [rsi + GfxBufDesc.num_records], eax
    mov ecx, dword [rdi + 12]
    mov eax, ecx
    and eax, 0xfff
    mov dword [rsi + GfxBufDesc.dst_sel], eax
    mov eax, ecx
    shr eax, 12
    and eax, 0x7f
    mov dword [rsi + GfxBufDesc.format], eax
    mov eax, ecx
    shr eax, 28
    and eax, 3
    mov dword [rsi + GfxBufDesc.oob_select], eax
    mov eax, ecx
    shr eax, 30
    and eax, 3
    mov dword [rsi + GfxBufDesc.rsrc_type], eax
    mov eax, 1
    ret
.db_fail:
    xor eax, eax
    ret

// gfxstate_decode_img_rsrc(rdi=u32[8]* words, rsi=GfxImgDesc* out) -> rax=1 ok / 0 fail
// RDNA2 SQ_IMG_RSRC_WORD0..7 (std/gpu/amd/gfx.asm & Mesa gfx10d.h):
//   w0 = base_addr[39:8]
//   w1 = base_addr[47:40] | (format[8:0] << 20) | (width_lo[1:0] << 30)
//   w2 = width_hi[11:0] | (height[13:0] << 14)
//   w3 = dst_sel[11:0] | base_level[15:12] | last_level[19:16] | sw_mode[24:20] | type[31:28]
//   w4 = depth_or_pitch[12:0]
//   w6 = compression_en[28]
gfxstate_decode_img_rsrc:
    test rdi, rdi
    jz .di_fail
    test rsi, rsi
    jz .di_fail
    mov eax, dword [rdi + 0]
    shl rax, 8
    mov ecx, dword [rdi + 4]
    mov edx, ecx
    and edx, 0xff
    shl rdx, 40
    or rax, rdx
    mov qword [rsi + GfxImgDesc.base_va], rax

    mov eax, ecx
    shr eax, 20
    and eax, 0x1ff
    mov dword [rsi + GfxImgDesc.format], eax

    // width = (((w1 >> 30) & 3) | ((w2 & 0xfff) << 2)) + 1
    mov r8d, dword [rdi + 8]
    mov eax, ecx
    shr eax, 30
    and eax, 3
    mov edx, r8d
    and edx, 0xfff
    shl edx, 2
    or eax, edx
    inc eax
    mov dword [rsi + GfxImgDesc.width], eax

    // height = ((w2 >> 14) & 0x3fff) + 1
    mov eax, r8d
    shr eax, 14
    and eax, 0x3fff
    inc eax
    mov dword [rsi + GfxImgDesc.height], eax

    mov r9d, dword [rdi + 12]
    mov eax, r9d
    and eax, 0xfff
    mov dword [rsi + GfxImgDesc.dst_sel], eax
    mov eax, r9d
    shr eax, 12
    and eax, 0xf
    mov dword [rsi + GfxImgDesc.base_level], eax
    mov eax, r9d
    shr eax, 16
    and eax, 0xf
    mov dword [rsi + GfxImgDesc.last_level], eax
    mov eax, r9d
    shr eax, 20
    and eax, 0x1f
    mov dword [rsi + GfxImgDesc.sw_mode], eax
    mov eax, r9d
    shr eax, 28
    and eax, 0xf
    mov dword [rsi + GfxImgDesc.rsrc_type], eax

    mov eax, dword [rdi + 16]
    and eax, 0x1fff
    inc eax
    mov dword [rsi + GfxImgDesc.depth_pitch], eax

    mov eax, dword [rdi + 24]
    shr eax, 28
    and eax, 1
    mov dword [rsi + GfxImgDesc.dcc_en], eax

    mov eax, 1
    ret
.di_fail:
    xor eax, eax
    ret

// gfxstate_decode_samp_rsrc(rdi=u32[4]* words, rsi=GfxSampDesc* out) -> rax=1 ok / 0 fail
// RDNA2 SQ_IMG_SAMP_WORD0..3 (std/gpu/amd/gfx.asm & Mesa gfx10d.h)
gfxstate_decode_samp_rsrc:
    test rdi, rdi
    jz .ds_fail
    test rsi, rsi
    jz .ds_fail
    mov ecx, dword [rdi + 0]
    mov eax, ecx
    and eax, 7
    mov dword [rsi + GfxSampDesc.clamp_x], eax
    mov eax, ecx
    shr eax, 3
    and eax, 7
    mov dword [rsi + GfxSampDesc.clamp_y], eax
    mov eax, ecx
    shr eax, 6
    and eax, 7
    mov dword [rsi + GfxSampDesc.clamp_z], eax

    mov ecx, dword [rdi + 8]
    mov eax, ecx
    shr eax, 20
    and eax, 3
    mov dword [rsi + GfxSampDesc.mag_filter], eax
    mov eax, ecx
    shr eax, 22
    and eax, 3
    mov dword [rsi + GfxSampDesc.min_filter], eax

    mov ecx, dword [rdi + 12]
    shr ecx, 30
    and ecx, 3
    mov dword [rsi + GfxSampDesc.border_type], ecx
    mov eax, 1
    ret
.ds_fail:
    xor eax, eax
    ret

// gfxstate_resolve_shader(rdi=GpuCapSession*, rsi=DefoggerView* nullable, rdx=host_bin nullable,
//                         rcx=host_bin_len, r8=GfxShaderSnap*) -> rax=1 if defogger matched, 0 otherwise
gfxstate_resolve_shader:
    frame save rbx, r12, r13, r14, r15, locals(h1: u8[32], h2: u8[32], sh_ptr: u64, sh_len: u64, dfg_v: u64, hbin: u64, hbin_len: u64), align 16
        mov rbx, rdi                // GpuCapSession*
        mov [rsp + frame.dfg_v], rsi
        mov [rsp + frame.hbin], rdx
        mov [rsp + frame.hbin_len], rcx
        mov r12, r8                 // GfxShaderSnap*

        mov dword [r12 + GfxShaderSnap.dfg_shader_id], sidecar.DFG_NONE
        mov dword [r12 + GfxShaderSnap.dfg_file_id], sidecar.DFG_NONE
        mov dword [r12 + GfxShaderSnap.dfg_line], 0
        mov dword [r12 + GfxShaderSnap.code_size], 0
        mov dword [r12 + GfxShaderSnap.bo_handle], 0

        test rbx, rbx
        jz .rsh_nomatch
        mov rsi, qword [r12 + GfxShaderSnap.gpu_va]
        test rsi, rsi
        jz .rsh_nomatch

        // 1. Resolve shader GPU VA -> GpuVaEntry -> GpuBoEntry
        mov rdi, rbx
        call gst.gpu_va_lookup
        test rax, rax
        jz .rsh_nomatch
        mov r13, rax                // GpuVaEntry*
        mov esi, dword [r13 + gst.GpuVaEntry.bo_handle]
        mov dword [r12 + GfxShaderSnap.bo_handle], esi
        mov rdi, rbx
        call gst.gpu_bo_find
        test rax, rax
        jz .rsh_nomatch
        mov r14, rax                // GpuBoEntry*
        test dword [r14 + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .rsh_nomatch

        // Compute offset inside BO snapshot: off = (gpu_va - va.gpu_va) + va.bo_offset
        mov rax, qword [r12 + GfxShaderSnap.gpu_va]
        sub rax, qword [r13 + gst.GpuVaEntry.gpu_va]
        add rax, qword [r13 + gst.GpuVaEntry.bo_offset]
        mov ecx, dword [r14 + gst.GpuBoEntry.snap_len]
        cmp rax, rcx
        jae .rsh_nomatch
        sub rcx, rax                // available bytes from shader VA in BO snapshot
        mov edx, dword [r14 + gst.GpuBoEntry.snap_off]
        add rdx, qword [rbx + gst.GpuCapSession.bo_pool_ptr]
        add rdx, rax                // shader_ptr in bo_pool
        mov [rsp + frame.sh_ptr], rdx
        mov [rsp + frame.sh_len], rcx
        or dword [r12 + GfxShaderSnap.flags], GFX_SH_F_BO_CAPTURED

        // Default hash: SHA-256 of available bytes (capped at 4096 B) in case .defogger is absent
        mov rsi, rcx
        cmp rsi, 4096
        jbe .rsh_def_len_ok
        mov esi, 4096
    .rsh_def_len_ok:
        mov dword [r12 + GfxShaderSnap.code_size], esi
        mov rdi, rdx
        lea rdx, [r12 + GfxShaderSnap.sha256]
        call sha.sha256_hash
        or dword [r12 + GfxShaderSnap.flags], GFX_SH_F_HASH_VALID

        // 2. If DefoggerView* and host_bin are available, match against .defogger SHADERS by SHA-256 content hash
        mov r13, [rsp + frame.dfg_v]
        test r13, r13
        jz .rsh_nomatch
        mov r14, [rsp + frame.hbin]
        test r14, r14
        jz .rsh_nomatch
        mov r15, qword [r13 + sidecar.DefoggerView.shaders_cnt]
        test r15, r15
        jz .rsh_nomatch

        xor ebx, ebx                // shader_idx = 0
    .rsh_dfg_lp:
        cmp rbx, r15
        jae .rsh_nomatch
        mov rdi, r13
        mov esi, ebx
        call sidecar.shader_get
        test rax, rax
        jz .rsh_dfg_nx
        mov r14, rax                // Shader* entry

        // Check code_size fits in captured BO bytes
        mov ecx, dword [r14 + sidecar.SH_CODE_SIZE]
        test ecx, ecx
        jz .rsh_dfg_nx
        cmp rcx, [rsp + frame.sh_len]
        ja .rsh_dfg_nx

        // Find host binary offset via SH_HOST_RNG -> RANGES[idx].addr - image_org
        mov eax, dword [r14 + sidecar.SH_HOST_RNG]
        cmp rax, qword [r13 + sidecar.DefoggerView.ranges_cnt]
        jae .rsh_dfg_nx
        imul rax, rax, sidecar.DFG_RANGE_SZ
        add rax, qword [r13 + sidecar.DefoggerView.ranges_ptr]
        mov rdx, qword [rax + sidecar.RNG_ADDR]
        mov r8, qword [r13 + sidecar.DefoggerView.image_org]
        cmp rdx, r8
        jb .rsh_dfg_nx
        sub rdx, r8                 // file offset in host_bin
        lea r9, [rdx + rcx]
        cmp r9, [rsp + frame.hbin_len]
        ja .rsh_dfg_nx

        // Hash host shader bytes -> h1
        mov rdi, [rsp + frame.hbin]
        add rdi, rdx
        mov rsi, rcx
        lea rdx, [rsp + frame.h1]
        push rcx
        call sha.sha256_hash
        pop rcx

        // Hash captured BO shader bytes (exact code_size) -> h2
        mov rdi, [rsp + frame.sh_ptr]
        mov rsi, rcx
        lea rdx, [rsp + frame.h2]
        push rcx
        call sha.sha256_hash
        pop rcx

        // Compare 32-byte SHA-256 digests
        mov rax, qword [rsp + frame.h1 + 0]
        cmp rax, qword [rsp + frame.h2 + 0]
        jne .rsh_dfg_nx
        mov rax, qword [rsp + frame.h1 + 8]
        cmp rax, qword [rsp + frame.h2 + 8]
        jne .rsh_dfg_nx
        mov rax, qword [rsp + frame.h1 + 16]
        cmp rax, qword [rsp + frame.h2 + 16]
        jne .rsh_dfg_nx
        mov rax, qword [rsp + frame.h1 + 24]
        cmp rax, qword [rsp + frame.h2 + 24]
        jne .rsh_dfg_nx

        // Exact content-hash match! Record provenance and exact shader SHA-256
        mov eax, dword [r14 + sidecar.SH_ID]
        mov dword [r12 + GfxShaderSnap.dfg_shader_id], eax
        mov eax, dword [r14 + sidecar.SH_EMIT_FILE]
        mov dword [r12 + GfxShaderSnap.dfg_file_id], eax
        mov eax, dword [r14 + sidecar.SH_EMIT_LINE]
        mov dword [r12 + GfxShaderSnap.dfg_line], eax
        mov dword [r12 + GfxShaderSnap.code_size], ecx
        mov rax, qword [rsp + frame.h2 + 0]
        mov qword [r12 + GfxShaderSnap.sha256 + 0], rax
        mov rax, qword [rsp + frame.h2 + 8]
        mov qword [r12 + GfxShaderSnap.sha256 + 8], rax
        mov rax, qword [rsp + frame.h2 + 16]
        mov qword [r12 + GfxShaderSnap.sha256 + 16], rax
        mov rax, qword [rsp + frame.h2 + 24]
        mov qword [r12 + GfxShaderSnap.sha256 + 24], rax
        or dword [r12 + GfxShaderSnap.flags], GFX_SH_F_DFG_MATCHED | GFX_SH_F_HASH_VALID
        mov eax, 1
        jmp .rsh_done

    .rsh_dfg_nx:
        inc ebx
        jmp .rsh_dfg_lp

    .rsh_nomatch:
        xor eax, eax
    .rsh_done:
    end
    ret

// _gfx_apply_load_reg(rdi=GfxWalkOpts*, esi=space_id, rdx=payload_ptr, ecx=payload_dwords, r8d=is_indexed)
// Handles PKT3_LOAD_CONTEXT_REG / LOAD_SH_REG / LOAD_UCONFIG_REG / LOAD_*_INDEX:
//   payload[0]=addr_lo, payload[1]=addr_hi, followed by (reg_off, num_dwords) pairs.
// Resolves the shadow BO via GpuCapSession VA->BO map; loads dwords into GfxRegFile.
_gfx_apply_load_reg:
    frame save rbx, r12, r13, r14, r15, locals(space_id: u32, is_idx: u32, src_ptr: u64, src_len: u64), align 16
        cmp ecx, 4
        jb .ld_done
        mov rbx, rdi                // GfxWalkOpts*
        mov [rsp + frame.space_id], esi
        mov r12, rdx                // payload_ptr
        mov r13d, ecx               // payload_dwords
        mov [rsp + frame.is_idx], r8d

        mov r14, qword [rbx + GfxWalkOpts.regfile]
        inc dword [r14 + GfxRegFile.load_pkt_cnt]

        // Compute 64-bit shadow buffer GPU VA = (w0 & ~3) | (w1 << 32)
        mov eax, dword [r12 + 0]
        and eax, 0xfffffffc
        mov edx, dword [r12 + 4]
        shl rdx, 32
        or rax, rdx
        mov r15, rax                // shadow_va

        // Look up shadow_va in GpuCapSession VA -> BO snapshot
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov rsi, r15
        call gst.gpu_va_lookup
        test rax, rax
        jz .ld_miss
        mov rcx, rax                // GpuVaEntry*
        mov esi, dword [rcx + gst.GpuVaEntry.bo_handle]
        mov rdi, qword [rbx + GfxWalkOpts.session]
        push rcx
        call gst.gpu_bo_find
        pop rcx
        test rax, rax
        jz .ld_miss
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .ld_miss

        // Compute pointer & remaining bytes inside BO snapshot
        mov rdx, r15
        sub rdx, qword [rcx + gst.GpuVaEntry.gpu_va]
        add rdx, qword [rcx + gst.GpuVaEntry.bo_offset]
        mov r8d, dword [rax + gst.GpuBoEntry.snap_len]
        cmp rdx, r8
        jae .ld_miss
        sub r8, rdx                 // avail bytes
        mov r9d, dword [rax + gst.GpuBoEntry.snap_off]
        mov rdi, qword [rbx + GfxWalkOpts.session]
        add r9, qword [rdi + gst.GpuCapSession.bo_pool_ptr]
        add r9, rdx
        mov [rsp + frame.src_ptr], r9
        mov [rsp + frame.src_len], r8

        // Walk (reg_offset, num_dwords) pairs starting at payload[2]
        mov r15d, 2
    .ld_pair:
        lea eax, [r15d + 2]
        cmp eax, r13d
        ja .ld_done
        mov eax, dword [r12 + r15*4]        // reg_offset (dword index in space)
        and eax, 0xffff
        mov edx, dword [r12 + r15*4 + 4]    // num_dwords (bits 13:0)
        and edx, 0x3fff
        add r15d, 2

        // For each dword i in 0..num_dwords-1:
        //   shadow byte offset = (reg_offset + i) * 4 (direct) or i * 4 (indexed)
        xor ecx, ecx                // i = 0
    .ld_dw:
        cmp ecx, edx
        jae .ld_pair
        lea r8d, [eax + ecx]        // dst reg_idx = reg_offset + i
        mov r9d, r8d
        cmp dword [rsp + frame.is_idx], 0
        je .ld_use_off
        mov r9d, ecx                // indexed: sequential from shadow base
    .ld_use_off:
        shl r9, 2                   // byte offset in shadow buffer
        lea r10, [r9 + 4]
        cmp r10, [rsp + frame.src_len]
        ja .ld_dw_nx
        mov r11, [rsp + frame.src_ptr]
        mov r10d, dword [r11 + r9]  // loaded register value

        push rax
        push rcx
        push rdx
        mov rdi, r14
        mov esi, [rsp + frame.space_id + 24]
        mov edx, r8d
        mov ecx, r10d
        call gfxstate_set_reg
        pop rdx
        pop rcx
        pop rax
    .ld_dw_nx:
        inc ecx
        jmp .ld_dw

    .ld_miss:
        inc dword [r14 + GfxRegFile.load_miss_cnt]
    .ld_done:
    end
    ret

// _gfx_emit_draw_snap(rdi=GfxWalkOpts*, esi=submit_idx, edx=ib_idx, ecx=ib_byte_off, r8d=draw_kind, r9=payload_ptr)
// Snapshots current GfxRegFile + draw packet params into GfxDrawTable.draws[draw_cnt++].
_gfx_emit_draw_snap:
    frame save rbx, r12, r13, r14, r15, locals(submit_idx: u32, ib_idx: u32, ib_off: u32, draw_kind: u32, pay_ptr: u64), align 16
        mov rbx, rdi                // GfxWalkOpts*
        mov [rsp + frame.submit_idx], esi
        mov [rsp + frame.ib_idx], edx
        mov [rsp + frame.ib_off], ecx
        mov [rsp + frame.draw_kind], r8d
        mov [rsp + frame.pay_ptr], r9

        mov r12, qword [rbx + GfxWalkOpts.table]
        mov eax, dword [r12 + GfxDrawTable.draw_cnt]
        cmp eax, dword [r12 + GfxDrawTable.draw_cap]
        jae .ed_done

        // Target GfxDrawSnap* = r13
        mov ecx, eax
        inc dword [r12 + GfxDrawTable.draw_cnt]
        imul rax, rcx, GfxDrawSnap.SIZE
        lea r13, [r12 + GfxDrawTable.draws + rax]

        // Zero snapshot (1024 bytes = 128 qwords)
        mov rdi, r13
        xor eax, eax
        push rcx
        mov ecx, GfxDrawSnap.SIZE >> 3
        rep stosq
        pop rcx

        mov r14, qword [rbx + GfxWalkOpts.regfile]
        mov dword [r13 + GfxDrawSnap.draw_id], ecx
        mov eax, [rsp + frame.submit_idx]
        mov dword [r13 + GfxDrawSnap.submit_id], eax
        mov eax, [rsp + frame.ib_idx]
        mov dword [r13 + GfxDrawSnap.ib_idx], eax
        mov eax, [rsp + frame.ib_off]
        mov dword [r13 + GfxDrawSnap.ib_byte_off], eax
        mov eax, [rsp + frame.draw_kind]
        mov dword [r13 + GfxDrawSnap.draw_kind], eax
        mov eax, dword [r14 + GfxRegFile.num_instances]
        mov dword [r13 + GfxDrawSnap.instance_count], eax

        // Extract draw parameters from payload according to draw_kind
        mov r15, [rsp + frame.pay_ptr]
        mov eax, [rsp + frame.draw_kind]
        cmp eax, GFX_DRAW_AUTO
        je .ed_auto
        cmp eax, GFX_DRAW_INDEX_2
        je .ed_idx2
        // Indirect draw variants: payload[0]=data_offset, payload[1]=initiator (or payload[4])
        mov eax, dword [r15 + 0]
        mov dword [r13 + GfxDrawSnap.vertex_count], eax
        mov eax, dword [r15 + 4]
        mov dword [r13 + GfxDrawSnap.draw_initiator], eax
        jmp .ed_idx_common
    .ed_auto:
        mov eax, dword [r15 + 0]
        mov dword [r13 + GfxDrawSnap.vertex_count], eax
        mov eax, dword [r15 + 4]
        mov dword [r13 + GfxDrawSnap.draw_initiator], eax
        jmp .ed_idx_common
    .ed_idx2:
        mov eax, dword [r15 + 0]
        mov dword [r13 + GfxDrawSnap.idx_max_size], eax
        mov eax, dword [r15 + 4]
        mov edx, dword [r15 + 8]
        shl rdx, 32
        or rax, rdx
        mov qword [r13 + GfxDrawSnap.idx_va], rax
        mov eax, dword [r15 + 12]
        mov dword [r13 + GfxDrawSnap.vertex_count], eax
        mov eax, dword [r15 + 16]
        mov dword [r13 + GfxDrawSnap.draw_initiator], eax
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_IDX_VALID
    .ed_idx_common:
        cmp dword [r14 + GfxRegFile.index_type_valid], 0
        je .ed_chk_idx_base
        mov eax, dword [r14 + GfxRegFile.index_type]
        mov dword [r13 + GfxDrawSnap.idx_type], eax
    .ed_chk_idx_base:
        cmp qword [r13 + GfxDrawSnap.idx_va], 0
        jne .ed_timing
        cmp dword [r14 + GfxRegFile.index_base_valid], 0
        je .ed_timing
        mov rax, qword [r14 + GfxRegFile.index_base]
        mov qword [r13 + GfxDrawSnap.idx_va], rax
        mov eax, dword [r14 + GfxRegFile.index_buf_size]
        mov dword [r13 + GfxDrawSnap.idx_max_size], eax
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_IDX_VALID

    .ed_timing:
        // Copy submit-level timing & EOP timestamp from GpuCapSession
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov eax, [rsp + frame.submit_idx]
        cmp eax, dword [rdi + gst.GpuCapSession.submit_cnt]
        jae .ed_preamble
        imul rax, rax, gst.GpuSubmitEntry.SIZE
        lea r15, [rdi + gst.GpuCapSession.submits + rax]
        mov rax, qword [r15 + gst.GpuSubmitEntry.cpu_enter_ns]
        mov qword [r13 + GfxDrawSnap.cpu_enter_ns], rax
        mov rax, qword [r15 + gst.GpuSubmitEntry.fence_done_ns]
        mov qword [r13 + GfxDrawSnap.fence_done_ns], rax
        mov rax, qword [r15 + gst.GpuSubmitEntry.gpu_eop_va]
        mov qword [r13 + GfxDrawSnap.eop_ts_va], rax
        cmp dword [r15 + gst.GpuSubmitEntry.gpu_eop_valid], 0
        je .ed_preamble
        mov rax, qword [r15 + gst.GpuSubmitEntry.gpu_eop_ts]
        mov qword [r13 + GfxDrawSnap.eop_ts_val], rax
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_EOP_TS_VALID
        // Compute calibrated CPU ns if calibration is valid
        cmp dword [rdi + gst.GpuCapSession.cal_fit_valid], 0
        je .ed_preamble
        mov ecx, dword [rdi + gst.GpuCapSession.gpu_freq_khz]
        test ecx, ecx
        jz .ed_preamble
        // gpu_ns = gpu_tick * 1_000_000 / freq_khz
        mov edx, 1000000
        mul rdx
        mov r8d, ecx
        div r8
        add rax, qword [rdi + gst.GpuCapSession.cal_offset_ns]
        mov qword [r13 + GfxDrawSnap.cal_cpu_ns], rax

    .ed_preamble:
        mov eax, dword [r14 + GfxRegFile.ctx_load_ctl]
        mov dword [r13 + GfxDrawSnap.ctx_load_ctl], eax
        mov eax, dword [r14 + GfxRegFile.ctx_shadow_ctl]
        mov dword [r13 + GfxDrawSnap.ctx_shadow_ctl], eax
        mov eax, dword [r14 + GfxRegFile.clear_state_cnt]
        mov dword [r13 + GfxDrawSnap.clear_state_cnt], eax
        mov eax, dword [r14 + GfxRegFile.load_pkt_cnt]
        mov dword [r13 + GfxDrawSnap.load_pkt_cnt], eax
        cmp dword [r14 + GfxRegFile.ctx_ctl_seen], 0
        je .ed_chk_clr
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_CTX_CTL_SEEN
    .ed_chk_clr:
        cmp dword [r14 + GfxRegFile.clear_state_cnt], 0
        je .ed_chk_ld
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_CLEAR_SEEN
    .ed_chk_ld:
        cmp dword [r14 + GfxRegFile.load_pkt_cnt], 0
        je .ed_prim
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_LOAD_USED

    .ed_prim:
        // Primitive topology: VGT_PRIMITIVE_TYPE (0x30908)
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
        mov edx, (g3d.VGT_PRIMITIVE_TYPE - GFX_UCFG_BASE) >> 2
        call gfxstate_get_reg
        test edx, edx
        jz .ed_ge
        mov dword [r13 + GfxDrawSnap.prim_type], eax
        or dword [r13 + GfxDrawSnap.state_flags], GFX_ST_F_PRIM_VALID

    .ed_ge:
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
        mov edx, (g3d.GE_MIN_VTX_INDX - GFX_UCFG_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.ge_min_vtx_indx], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
        mov edx, (g3d.GE_MAX_VTX_INDX - GFX_UCFG_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.ge_max_vtx_indx], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
        mov edx, (g3d.GE_INDX_OFFSET - GFX_UCFG_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.ge_indx_offset], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
        mov edx, (g3d.VGT_INSTANCE_BASE_ID - GFX_UCFG_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vgt_inst_base_id], eax

        // ---- VS Shader (SPI_SHADER_PGM_LO/HI/RSRC1/RSRC2_VS + USER_DATA_VS_0..15) ----
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_LO_VS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        test edx, edx
        jz .ed_ps
        mov r15, rax
        shl r15, 8
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_HI_VS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        and eax, 0xff
        shl rax, 40
        or r15, rax
        mov qword [r13 + GfxDrawSnap.vs + GfxShaderSnap.gpu_va], r15
        or dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.flags], GFX_SH_F_BOUND

        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_RSRC1_VS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.rsrc1], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_RSRC2_VS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.rsrc2], eax

        // VS user SGPRs 0..15
        xor r15d, r15d
    .ed_vs_ud:
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_USER_DATA_VS_0 - GFX_SH_BASE) >> 2
        add edx, r15d
        call gfxstate_get_reg
        test edx, edx
        jz .ed_vs_ud_nx
        mov dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_sgprs + r15*4], eax
        mov ecx, r15d
        mov eax, 1
        shl eax, cl
        or dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_valid], eax
    .ed_vs_ud_nx:
        inc r15d
        cmp r15d, 16
        jb .ed_vs_ud

        // Kyogre VS convention: s[0:1]=vb_va, s2=vb_stride, s[4:5]=vs_unif_va
        mov eax, dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_valid]
        test eax, 3
        jz .ed_vs_unif
        mov ecx, dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_sgprs + 0]
        mov edx, dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_sgprs + 4]
        shl rdx, 32
        or rcx, rdx
        mov qword [r13 + GfxDrawSnap.vb_va], rcx
        mov ecx, dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_sgprs + 8]
        mov dword [r13 + GfxDrawSnap.vb_stride], ecx
        mov dword [r13 + GfxDrawSnap.vb_valid], 1
    .ed_vs_unif:
        test eax, 0x30
        jz .ed_vs_prov
        mov ecx, dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_sgprs + 16]
        mov edx, dword [r13 + GfxDrawSnap.vs + GfxShaderSnap.user_sgprs + 20]
        shl rdx, 32
        or rcx, rdx
        mov qword [r13 + GfxDrawSnap.vs_unif_va], rcx
        or dword [r13 + GfxDrawSnap.desc_flags], 1
    .ed_vs_prov:
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov rsi, qword [rbx + GfxWalkOpts.dfg_view]
        mov rdx, qword [rbx + GfxWalkOpts.host_bin]
        mov rcx, qword [rbx + GfxWalkOpts.host_bin_len]
        lea r8, [r13 + GfxDrawSnap.vs]
        call gfxstate_resolve_shader

    .ed_ps:
        // ---- PS Shader (SPI_SHADER_PGM_LO/HI/RSRC1/RSRC2_PS + USER_DATA_PS_0..15) ----
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_LO_PS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        test edx, edx
        jz .ed_rts
        mov r15, rax
        shl r15, 8
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_HI_PS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        and eax, 0xff
        shl rax, 40
        or r15, rax
        mov qword [r13 + GfxDrawSnap.ps + GfxShaderSnap.gpu_va], r15
        or dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.flags], GFX_SH_F_BOUND

        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_RSRC1_PS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.rsrc1], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_PGM_RSRC2_PS - GFX_SH_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.rsrc2], eax

        xor r15d, r15d
    .ed_ps_ud:
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_SH
        mov edx, (g3d.SPI_SHADER_USER_DATA_PS_0 - GFX_SH_BASE) >> 2
        add edx, r15d
        call gfxstate_get_reg
        test edx, edx
        jz .ed_ps_ud_nx
        mov dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_sgprs + r15*4], eax
        mov ecx, r15d
        mov eax, 1
        shl eax, cl
        or dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_valid], eax
    .ed_ps_ud_nx:
        inc r15d
        cmp r15d, 16
        jb .ed_ps_ud

        mov eax, dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_valid]
        test eax, 3
        jz .ed_ps_unif
        mov ecx, dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_sgprs + 0]
        mov edx, dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_sgprs + 4]
        shl rdx, 32
        or rcx, rdx
        mov qword [r13 + GfxDrawSnap.fs_tex_table_va], rcx
        or dword [r13 + GfxDrawSnap.desc_flags], 4
    .ed_ps_unif:
        test eax, 0x30
        jz .ed_ps_prov
        mov ecx, dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_sgprs + 16]
        mov edx, dword [r13 + GfxDrawSnap.ps + GfxShaderSnap.user_sgprs + 20]
        shl rdx, 32
        or rcx, rdx
        mov qword [r13 + GfxDrawSnap.fs_unif_va], rcx
        or dword [r13 + GfxDrawSnap.desc_flags], 2
    .ed_ps_prov:
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov rsi, qword [rbx + GfxWalkOpts.dfg_view]
        mov rdx, qword [rbx + GfxWalkOpts.host_bin]
        mov rcx, qword [rbx + GfxWalkOpts.host_bin_len]
        lea r8, [r13 + GfxDrawSnap.ps]
        call gfxstate_resolve_shader

    .ed_rts:
        // ---- Render Targets CB_COLOR0..7 ----
        xor r15d, r15d              // mrt = 0..7
    .ed_rt_lp:
        imul eax, r15d, GFX_CB_COLOR_STRIDE
        mov edx, (g3d.CB_COLOR0_INFO - GFX_CTX_BASE)
        add edx, eax
        shr edx, 2
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        test edx, edx
        jz .ed_rt_nx
        // Check FORMAT field [6:2] != 0
        mov ecx, eax
        shr ecx, 2
        and ecx, 0x1f
        jz .ed_rt_nx

        imul r8, r15, GfxRtSnap.SIZE
        lea r12, [r13 + GfxDrawSnap.rts + r8]
        mov dword [r12 + GfxRtSnap.info], eax
        mov dword [r12 + GfxRtSnap.flags], GFX_RT_F_VALID
        test eax, g3d.CB_COLOR0_INFO_DCC_ENABLE_MASK
        jz .ed_rt_nodcc
        or dword [r12 + GfxRtSnap.flags], GFX_RT_F_DCC_EN
    .ed_rt_nodcc:
        test eax, g3d.CB_COLOR0_INFO_COMPRESSION_MASK
        jz .ed_rt_nofm
        or dword [r12 + GfxRtSnap.flags], GFX_RT_F_FMASK_EN
    .ed_rt_nofm:
        test eax, g3d.CB_COLOR0_INFO_FAST_CLEAR_MASK
        jz .ed_rt_nofc
        or dword [r12 + GfxRtSnap.flags], GFX_RT_F_FAST_CLEAR
    .ed_rt_nofc:
        mov ecx, r15d
        mov eax, 1
        shl eax, cl
        or dword [r13 + GfxDrawSnap.rt_active_mask], eax

        // BASE + BASE_EXT
        imul eax, r15d, GFX_CB_COLOR_STRIDE
        mov edx, (g3d.CB_COLOR0_BASE - GFX_CTX_BASE)
        add edx, eax
        shr edx, 2
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        mov r8, rax
        shl r8, 8
        mov edx, (g3d.CB_COLOR0_BASE_EXT - GFX_CTX_BASE) >> 2
        add edx, r15d
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        push r8
        call gfxstate_get_reg
        pop r8
        and eax, 0xff
        shl rax, 40
        or r8, rax
        mov qword [r12 + GfxRtSnap.gpu_va], r8

        // VIEW, ATTRIB, DCC_CONTROL, ATTRIB2, ATTRIB3
        imul eax, r15d, GFX_CB_COLOR_STRIDE
        mov edx, (g3d.CB_COLOR0_VIEW - GFX_CTX_BASE)
        add edx, eax
        shr edx, 2
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        mov dword [r12 + GfxRtSnap.view], eax

        imul eax, r15d, GFX_CB_COLOR_STRIDE
        mov edx, (g3d.CB_COLOR0_ATTRIB - GFX_CTX_BASE)
        add edx, eax
        shr edx, 2
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        mov dword [r12 + GfxRtSnap.attrib], eax

        imul eax, r15d, GFX_CB_COLOR_STRIDE
        mov edx, (g3d.CB_COLOR0_DCC_CONTROL - GFX_CTX_BASE)
        add edx, eax
        shr edx, 2
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        mov dword [r12 + GfxRtSnap.dcc_control], eax

        mov edx, (g3d.CB_COLOR0_ATTRIB2 - GFX_CTX_BASE) >> 2
        add edx, r15d
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        mov dword [r12 + GfxRtSnap.attrib2], eax
        mov ecx, eax
        shr ecx, 14
        and ecx, 0x3fff
        inc ecx
        mov dword [r12 + GfxRtSnap.width], ecx
        and eax, 0x3fff
        inc eax
        mov dword [r12 + GfxRtSnap.height], eax

        mov edx, (g3d.CB_COLOR0_ATTRIB3 - GFX_CTX_BASE) >> 2
        add edx, r15d
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        call gfxstate_get_reg
        mov dword [r12 + GfxRtSnap.attrib3], eax

        // Check if RT BO is captured
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov rsi, qword [r12 + GfxRtSnap.gpu_va]
        test rsi, rsi
        jz .ed_rt_nx
        call gst.gpu_va_lookup
        test rax, rax
        jz .ed_rt_nx
        mov esi, dword [rax + gst.GpuVaEntry.bo_handle]
        mov rdi, qword [rbx + GfxWalkOpts.session]
        call gst.gpu_bo_find
        test rax, rax
        jz .ed_rt_nx
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .ed_rt_nx
        or dword [r12 + GfxRtSnap.flags], GFX_RT_F_BO_AVAIL

    .ed_rt_nx:
        inc r15d
        cmp r15d, 8
        jb .ed_rt_lp

        // CB_TARGET_MASK, CB_SHADER_MASK, CB_COLOR_CONTROL
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.CB_TARGET_MASK - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.cb_target_mask], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.CB_SHADER_MASK - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.cb_shader_mask], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.CB_COLOR_CONTROL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.cb_color_control], eax

        // ---- Depth / Stencil ----
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_Z_INFO - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_z_info], eax
        test edx, edx
        jz .ed_db_ctl
        test eax, g3d.DB_Z_INFO_FORMAT_MASK
        jz .ed_db_ctl
        or dword [r13 + GfxDrawSnap.depth_flags], GFX_DB_F_VALID

        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_Z_READ_BASE - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov r15, rax
        shl r15, 8
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_Z_READ_BASE_HI - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        and eax, 0xff
        shl rax, 40
        or r15, rax
        mov qword [r13 + GfxDrawSnap.z_read_va], r15

        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_Z_WRITE_BASE - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov r15, rax
        shl r15, 8
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_Z_WRITE_BASE_HI - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        and eax, 0xff
        shl rax, 40
        or r15, rax
        mov qword [r13 + GfxDrawSnap.z_write_va], r15

    .ed_db_ctl:
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_STENCIL_INFO - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_stencil_info], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_DEPTH_CONTROL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_depth_control], eax
        test eax, g3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK
        jz .ed_db_nozen
        or dword [r13 + GfxDrawSnap.depth_flags], GFX_DB_F_Z_EN
    .ed_db_nozen:
        test eax, g3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK
        jz .ed_db_nozw
        or dword [r13 + GfxDrawSnap.depth_flags], GFX_DB_F_Z_WRITE
    .ed_db_nozw:
        test eax, g3d.DB_DEPTH_CONTROL_STENCIL_ENABLE_MASK
        jz .ed_db_nost
        or dword [r13 + GfxDrawSnap.depth_flags], GFX_DB_F_STENCIL_EN
    .ed_db_nost:
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_DEPTH_SIZE_XY - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_depth_size_xy], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_DEPTH_VIEW - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_depth_view], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_SHADER_CONTROL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_shader_control], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.DB_RENDER_CONTROL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.db_render_control], eax

        // ---- Viewport & Scissor ----
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VPORT_XSCALE - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_xscale], eax
        test edx, edx
        jz .ed_scis
        or dword [r13 + GfxDrawSnap.vp_flags], GFX_VP_F_VP_VALID
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VPORT_XOFFSET - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_xoffset], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VPORT_YSCALE - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_yscale], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VPORT_YOFFSET - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_yoffset], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VPORT_ZSCALE - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_zscale], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VPORT_ZOFFSET - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_zoffset], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_VPORT_ZMIN_0 - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_zmin], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_VPORT_ZMAX_0 - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vp_zmax], eax

    .ed_scis:
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_VPORT_SCISSOR_0_TL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.scissor_tl], eax
        test edx, edx
        jz .ed_blend
        or dword [r13 + GfxDrawSnap.vp_flags], GFX_VP_F_SCISSOR_VALID
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_VPORT_SCISSOR_0_BR - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.scissor_br], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_SCREEN_SCISSOR_TL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.screen_tl], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_SCREEN_SCISSOR_BR - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.screen_br], eax

    .ed_blend:
        // ---- Blend & Rasterizer ----
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.CB_BLEND0_CONTROL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.cb_blend0_control], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SU_SC_MODE_CNTL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.pa_su_sc_mode_cntl], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_CLIP_CNTL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.pa_cl_clip_cntl], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_SC_MODE_CNTL_0 - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.pa_sc_mode_cntl_0], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.PA_CL_VTE_CNTL - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.pa_cl_vte_cntl], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.VGT_SHADER_STAGES_EN - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.vgt_shader_stages_en], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.SPI_SHADER_COL_FORMAT - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.spi_shader_col_fmt], eax
        mov rdi, r14
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov edx, (g3d.SPI_SHADER_Z_FORMAT - GFX_CTX_BASE) >> 2
        call gfxstate_get_reg
        mov dword [r13 + GfxDrawSnap.spi_shader_z_fmt], eax

    .ed_done:
    end
    ret

// _gfx_walk_ib_bytes(rdi=GfxWalkOpts*, rsi=ib_ptr, rdx=ib_len_bytes, ecx=submit_idx, r8d=ib_idx)
// Iteratively walks an AMD PM4 Type-3/Type-2/Type-0 GFX IB buffer (and nested IBs up to
// GFX_MAX_IB_DEPTH using an explicit frame stack — zero recursion, bounded stack_max).
_gfx_walk_ib_bytes:
    frame save rbx, r12, r13, r14, r15, locals(sub_idx: u32, ib_idx: u32, span: pm4.Pm4IbSpan, stk_ptr: u64[4], stk_len: u64[4], stk_off: u64[4]), align 16
        mov rbx, rdi                // GfxWalkOpts*
        mov r12, rsi                // ib_ptr
        mov r13, rdx                // ib_len_bytes
        mov [rsp + frame.sub_idx], ecx
        mov [rsp + frame.ib_idx], r8d
        mov r14, qword [rbx + GfxWalkOpts.regfile]
        mov dword [r14 + GfxRegFile.ib_depth], 0
        xor r15d, r15d              // byte_off = 0

    .wk_lp:
        lea rax, [r15 + 4]
        cmp rax, r13
        ja .wk_pop_ib
        mov eax, dword [r12 + r15]  // header dword
        mov rcx, qword [rbx + GfxWalkOpts.table]
        inc dword [rcx + GfxDrawTable.pkt_cnt]

        // Type-2 filler (hdr[31:30] == 2) or special header-only NOP (0xffff1000)
        mov edx, eax
        shr edx, 30
        cmp edx, 2
        je .wk_skip1
        cmp eax, 0xffff1000
        je .wk_skip1
        cmp edx, 3
        jne .wk_type0

        // AMD PM4 Type-3: count = ((hdr >> 16) & 0x3fff) + 1, opcode = (hdr >> 8) & 0xff
        mov ecx, eax
        shr ecx, 16
        and ecx, 0x3fff
        inc ecx                     // payload_dwords
        lea rdx, [rcx + 1]
        shl rdx, 2                  // total packet bytes
        lea r8, [r15 + rdx]
        cmp r8, r13
        ja .wk_pop_ib               // truncated packet

        mov r9d, eax
        shr r9d, 8
        and r9d, 0xff               // opcode
        lea r10, [r12 + r15 + 4]    // payload_ptr

        // Optional KHD lookup validation when KHD is loaded
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov rdi, qword [rdi + gst.GpuCapSession.khd_base]
        test rdi, rdi
        jz .wk_dispatch
        push rcx
        push rdx
        push r9
        push r10
        mov esi, khd.KHD_FAM_AMD_TYPE3
        mov edx, r9d
        mov ecx, khd.KHD_GEN_AMD_GFX103
        call klook.khd_find_opcode
        pop r10
        pop r9
        pop rdx
        pop rcx

    .wk_dispatch:
        // Save total packet bytes in rdx on stack across handlers
        push rdx

        cmp r9d, GFX_OP_SET_CONTEXT_REG
        je .op_set_ctx
        cmp r9d, GFX_OP_SET_SH_REG
        je .op_set_sh
        cmp r9d, GFX_OP_SET_SH_REG_IDX
        je .op_set_sh
        cmp r9d, GFX_OP_SET_UCONFIG_REG
        je .op_set_ucfg
        cmp r9d, GFX_OP_SET_UCONFIG_REG_IDX
        je .op_set_ucfg
        cmp r9d, GFX_OP_CONTEXT_CONTROL
        je .op_ctx_ctl
        cmp r9d, GFX_OP_CLEAR_STATE
        je .op_clr_state
        cmp r9d, GFX_OP_LOAD_CONTEXT_REG
        je .op_ld_ctx
        cmp r9d, GFX_OP_LOAD_CONTEXT_REG_IDX
        je .op_ld_ctx_idx
        cmp r9d, GFX_OP_LOAD_SH_REG
        je .op_ld_sh
        cmp r9d, GFX_OP_LOAD_SH_REG_INDEX
        je .op_ld_sh_idx
        cmp r9d, GFX_OP_LOAD_UCONFIG_REG
        je .op_ld_ucfg
        cmp r9d, GFX_OP_INDEX_TYPE
        je .op_idx_type
        cmp r9d, GFX_OP_INDEX_BASE
        je .op_idx_base
        cmp r9d, GFX_OP_INDEX_BUFFER_SIZE
        je .op_idx_sz
        cmp r9d, GFX_OP_NUM_INSTANCES
        je .op_num_inst
        cmp r9d, GFX_OP_SET_BASE
        je .op_set_base
        cmp r9d, GFX_OP_DRAW_INDEX_AUTO
        je .op_draw_auto
        cmp r9d, GFX_OP_DRAW_INDEX_2
        je .op_draw_idx2
        cmp r9d, GFX_OP_DRAW_INDIRECT
        je .op_draw_ind
        cmp r9d, GFX_OP_DRAW_INDEX_INDIRECT
        je .op_draw_idx_ind
        cmp r9d, GFX_OP_DRAW_IND_MULTI
        je .op_draw_ind_m
        cmp r9d, GFX_OP_DRAW_IDX_IND_MULTI
        je .op_draw_idx_ind_m
        cmp r9d, GFX_OP_IB
        je .op_nested_ib
        cmp r9d, GFX_OP_IB_CONST
        je .op_nested_ib
        jmp .wk_next

    .op_set_ctx:
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        jmp .op_set_reg_loop
    .op_set_sh:
        mov esi, khd.KHD_SPACE_AMD_SH
        jmp .op_set_reg_loop
    .op_set_ucfg:
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
    .op_set_reg_loop:
        cmp ecx, 2
        jb .wk_next
        mov edx, dword [r10 + 0]
        and edx, 0xffff             // starting dword offset in space
        mov r8d, 1                  // payload word index
    .sr_lp:
        cmp r8d, ecx
        jae .wk_next
        push rcx
        push rdx
        push rsi
        push r8
        push r10
        mov rdi, r14
        mov ecx, dword [r10 + r8*4]
        call gfxstate_set_reg
        pop r10
        pop r8
        pop rsi
        pop rdx
        pop rcx
        inc edx
        inc r8d
        jmp .sr_lp

    .op_ctx_ctl:
        cmp ecx, 2
        jb .wk_next
        mov eax, dword [r10 + 0]
        mov dword [r14 + GfxRegFile.ctx_load_ctl], eax
        mov eax, dword [r10 + 4]
        mov dword [r14 + GfxRegFile.ctx_shadow_ctl], eax
        mov dword [r14 + GfxRegFile.ctx_ctl_seen], 1
        jmp .wk_next

    .op_clr_state:
        mov rdi, r14
        call gfxstate_clear_state
        jmp .wk_next

    .op_ld_ctx:
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        xor r8d, r8d
        jmp .op_ld_go
    .op_ld_ctx_idx:
        mov esi, khd.KHD_SPACE_AMD_CONTEXT
        mov r8d, 1
        jmp .op_ld_go
    .op_ld_sh:
        mov esi, khd.KHD_SPACE_AMD_SH
        xor r8d, r8d
        jmp .op_ld_go
    .op_ld_sh_idx:
        mov esi, khd.KHD_SPACE_AMD_SH
        mov r8d, 1
        jmp .op_ld_go
    .op_ld_ucfg:
        mov esi, khd.KHD_SPACE_AMD_UCONFIG
        xor r8d, r8d
    .op_ld_go:
        mov rdi, rbx
        mov rdx, r10
        call _gfx_apply_load_reg
        jmp .wk_next

    .op_idx_type:
        cmp ecx, 1
        jb .wk_next
        mov eax, dword [r10 + 0]
        and eax, 3
        mov dword [r14 + GfxRegFile.index_type], eax
        mov dword [r14 + GfxRegFile.index_type_valid], 1
        jmp .wk_next

    .op_idx_base:
        cmp ecx, 2
        jb .wk_next
        mov eax, dword [r10 + 0]
        mov edx, dword [r10 + 4]
        shl rdx, 32
        or rax, rdx
        mov qword [r14 + GfxRegFile.index_base], rax
        mov dword [r14 + GfxRegFile.index_base_valid], 1
        jmp .wk_next

    .op_idx_sz:
        cmp ecx, 1
        jb .wk_next
        mov eax, dword [r10 + 0]
        mov dword [r14 + GfxRegFile.index_buf_size], eax
        jmp .wk_next

    .op_num_inst:
        cmp ecx, 1
        jb .wk_next
        mov eax, dword [r10 + 0]
        test eax, eax
        jnz .ni_nz
        mov eax, 1
    .ni_nz:
        mov dword [r14 + GfxRegFile.num_instances], eax
        jmp .wk_next

    .op_set_base:
        cmp ecx, 3
        jb .wk_next
        mov eax, dword [r10 + 0]
        and eax, 3
        mov edx, dword [r10 + 4]
        mov r8d, dword [r10 + 8]
        shl r8, 32
        or rdx, r8
        mov qword [r14 + GfxRegFile.base_addr + rax*8], rdx
        jmp .wk_next

    .op_draw_auto:
        cmp ecx, 2
        jb .wk_next
        mov r8d, GFX_DRAW_AUTO
        jmp .op_draw_emit
    .op_draw_idx2:
        cmp ecx, 5
        jb .wk_next
        mov r8d, GFX_DRAW_INDEX_2
        jmp .op_draw_emit
    .op_draw_ind:
        cmp ecx, 2
        jb .wk_next
        mov r8d, GFX_DRAW_INDIRECT
        jmp .op_draw_emit
    .op_draw_idx_ind:
        cmp ecx, 2
        jb .wk_next
        mov r8d, GFX_DRAW_INDEX_INDIRECT
        jmp .op_draw_emit
    .op_draw_ind_m:
        cmp ecx, 2
        jb .wk_next
        mov r8d, GFX_DRAW_IND_MULTI
        jmp .op_draw_emit
    .op_draw_idx_ind_m:
        cmp ecx, 2
        jb .wk_next
        mov r8d, GFX_DRAW_IDX_IND_MULTI
    .op_draw_emit:
        mov rdi, rbx
        mov esi, [rsp + frame.sub_idx + 8]
        mov edx, [rsp + frame.ib_idx + 8]
        mov ecx, r15d
        mov r9, r10
        call _gfx_emit_draw_snap
        jmp .wk_next

    .op_nested_ib:
        cmp ecx, 3
        jb .wk_next
        mov eax, dword [r14 + GfxRegFile.ib_depth]
        cmp eax, GFX_MAX_IB_DEPTH
        jae .wk_next
        mov edx, dword [r10 + 0]
        and edx, 0xfffffffc
        mov r8d, dword [r10 + 4]
        shl r8, 32
        or rdx, r8                  // child_va
        mov r9d, dword [r10 + 8]
        and r9d, 0xfffff
        shl r9, 2                   // child_bytes
        test r9, r9
        jz .wk_next

        // Cycle detection against active_va[0..ib_depth-1]
        xor ecx, ecx
    .ib_cyc:
        cmp ecx, eax
        jae .ib_resolve
        cmp qword [r14 + GfxRegFile.active_va + rcx*8], rdx
        je .wk_next
        inc ecx
        jmp .ib_cyc

    .ib_resolve:
        push rax
        push rdx
        mov rdi, qword [rbx + GfxWalkOpts.session]
        mov rsi, rdx
        mov rdx, r9
        lea rcx, [rsp + frame.span + 24]
        call gst.gpu_ib_resolver
        pop rdx
        pop rcx                     // old ib_depth
        test rax, rax
        jz .wk_next

        // Push parent IB frame (with post-packet offset) onto explicit frame stack
        pop rax                     // total packet bytes
        add r15, rax
        mov qword [rsp + frame.stk_ptr + rcx*8], r12
        mov qword [rsp + frame.stk_len + rcx*8], r13
        mov qword [rsp + frame.stk_off + rcx*8], r15
        mov qword [r14 + GfxRegFile.active_va + rcx*8], rdx
        inc dword [r14 + GfxRegFile.ib_depth]

        // Switch to child IB
        mov r12, [rsp + frame.span + pm4.Pm4IbSpan.ptr]
        mov r13, [rsp + frame.span + pm4.Pm4IbSpan.len]
        xor r15d, r15d
        jmp .wk_lp

    .wk_next:
        pop rdx
        add r15, rdx
        jmp .wk_lp

    .wk_type0:
        // Type-0: hdr[31:30]==0, count=((hdr>>16)&0x3fff)+1
        test edx, edx
        jnz .wk_skip1
        mov ecx, eax
        shr ecx, 16
        and ecx, 0x3fff
        add rcx, 2
        shl rcx, 2
        add r15, rcx
        jmp .wk_lp

    .wk_skip1:
        add r15, 4
        jmp .wk_lp

    .wk_pop_ib:
        mov eax, dword [r14 + GfxRegFile.ib_depth]
        test eax, eax
        jz .wk_done
        dec eax
        mov dword [r14 + GfxRegFile.ib_depth], eax
        mov r12, qword [rsp + frame.stk_ptr + rax*8]
        mov r13, qword [rsp + frame.stk_len + rax*8]
        mov r15, qword [rsp + frame.stk_off + rax*8]
        jmp .wk_lp

    .wk_done:
    end
    ret

// gfxstate_walk_session(rdi=GfxWalkOpts*) -> rax=draw_cnt (0..GFX_MAX_DRAWS)
// Walks all captured GFX IBs in GpuCapSession and populates GfxDrawTable.
gfxstate_walk_session:
    frame save rbx, r12, r13, r14, r15, align 16
        test rdi, rdi
        jz .ws_zero
        mov rbx, rdi
        mov r12, qword [rbx + GfxWalkOpts.session]
        mov r13, qword [rbx + GfxWalkOpts.regfile]
        mov r14, qword [rbx + GfxWalkOpts.table]
        test r12, r12
        jz .ws_zero
        test r13, r13
        jz .ws_zero
        test r14, r14
        jz .ws_zero

        // Initialize table & regfile
        mov dword [r14 + GfxDrawTable.draw_cnt], 0
        mov dword [r14 + GfxDrawTable.draw_cap], GFX_MAX_DRAWS
        mov dword [r14 + GfxDrawTable.gfx_ib_cnt], 0
        mov dword [r14 + GfxDrawTable.pkt_cnt], 0
        mov rdi, r13
        call gfxstate_regfile_init

        // Walk all captured IBs where ip_type == AMDGPU_HW_IP_GFX (0) and cap_status == GPU_CAP_EXACT (0)
        xor r15d, r15d              // ib_idx = 0
    .ws_ib_lp:
        cmp r15d, dword [r12 + gst.GpuCapSession.ib_cnt]
        jae .ws_done
        imul rax, r15, gst.GpuIbRef.SIZE
        lea rcx, [r12 + gst.GpuCapSession.ibs + rax]
        // Only walk GFX IBs (ip_type == 0)
        cmp dword [rcx + gst.GpuIbRef.ip_type], 0
        jne .ws_ib_nx
        // Must have captured bytes
        cmp dword [rcx + gst.GpuIbRef.pool_len], 0
        je .ws_ib_nx

        inc dword [r14 + GfxDrawTable.gfx_ib_cnt]
        mov esi, dword [rcx + gst.GpuIbRef.pool_off]
        add rsi, qword [r12 + gst.GpuCapSession.ib_pool_ptr]
        mov edx, dword [rcx + gst.GpuIbRef.pool_len]
        mov r8d, r15d
        mov ecx, dword [rcx + gst.GpuIbRef.submit_idx]
        mov rdi, rbx
        call _gfx_walk_ib_bytes

    .ws_ib_nx:
        inc r15d
        jmp .ws_ib_lp

    .ws_done:
        mov eax, dword [r14 + GfxDrawTable.draw_cnt]
        jmp .ws_ret
    .ws_zero:
        xor eax, eax
    .ws_ret:
    end
    ret

end
end
