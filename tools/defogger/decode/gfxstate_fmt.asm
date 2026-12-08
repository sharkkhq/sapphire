// tools/defogger/decode/gfxstate_fmt.asm — Layer 1: Pure freestanding formatters for GFX draw-state & image inspection
// Formats:
//   - gfx_fmt_draws:        `gpu draws` (draw list + per-draw timeline with EOP timestamps)
//   - gfx_fmt_draw_state:   `gpu draw <n> state` (full pipeline state, descriptors, preamble)
//   - gfx_fmt_draw_shaders: `gpu draw <n> shaders` (VS/PS VAs, RSRC, user SGPRs, SHA-256, .defogger source)
//   - gfx_fmt_draw_rt:      `gpu draw <n> rt` (CB_COLOR0..7 format, swizzle, DCC/FMASK, masks)
//   - gfx_fmt_draw_depth:   `gpu draw <n> depth` (DB_Z/STENCIL base, format, swizzle, zfunc)
//   - gfx_fmt_image:        `gpu image <va> [format]` (surface decode, DCC guard, pixel inspection)
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.

if_arch x86_64
bits 64

import "std/fmt.asm" as fmt
import "std/gpu/amd/gfx10_3d_regs.asm" as g3d
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/capture/gpu/state.asm" as gst
import "defogger/ui/gpuimg.asm" as gimg
import "defogger/decode/gfxstate.asm" as gxs

struct GfxOutBuf
    ptr: u64
    cap: u64
    pos: u64
end
assert GfxOutBuf.SIZE == 24

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract _gf_ch
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, flags
    stack_max 0
    stack_net 0
end

contract _gf_cstr
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract _gf_dec
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract _gf_hex0x
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract _gf_draw_kind_name
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract _gf_prim_name
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract _gf_cb_fmt_name
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract _gf_sw_mode_name
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract _gf_zfunc_name
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract _gf_fmt_one_shader
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract gfx_fmt_draws
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract gfx_fmt_draw_state
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
    stack_net 0
end

contract gfx_fmt_draw_shaders
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract gfx_fmt_draw_rt
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract gfx_fmt_draw_depth
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract gfx_fmt_image
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

// ============================================================================
// Read-Only Strings
// ============================================================================

region rodata, align=8
s_hex:          byte "0123456789abcdef"
s_0x:           byte "0x", 0
s_nl:           byte 10, 0
s_sp:           byte " ", 0
s_none:         byte "none", 0
s_unavail:      byte "unavailable", 0
s_on:           byte "on", 0
s_off:          byte "off", 0

s_dk_auto:      byte "DRAW_INDEX_AUTO", 0
s_dk_idx2:      byte "DRAW_INDEX_2", 0
s_dk_ind:       byte "DRAW_INDIRECT", 0
s_dk_idx_ind:   byte "DRAW_INDEX_INDIRECT", 0
s_dk_ind_m:     byte "DRAW_INDIRECT_MULTI", 0
s_dk_idx_ind_m: byte "DRAW_INDEX_INDIRECT_MULTI", 0
s_dk_unk:       byte "DRAW_UNKNOWN", 0

s_pt_pt:        byte "POINTLIST", 0
s_pt_line:      byte "LINELIST", 0
s_pt_lstr:      byte "LINESTRIP", 0
s_pt_tri:       byte "TRILIST", 0
s_pt_tfan:      byte "TRIFAN", 0
s_pt_tstr:      byte "TRISTRIP", 0
s_pt_unk:       byte "PRIM?", 0

s_cf_inv:       byte "COLOR_INVALID", 0
s_cf_8:         byte "COLOR_8", 0
s_cf_16:        byte "COLOR_16", 0
s_cf_88:        byte "COLOR_8_8", 0
s_cf_32:        byte "COLOR_32", 0
s_cf_1616:      byte "COLOR_16_16", 0
s_cf_1010102:   byte "COLOR_10_10_10_2", 0
s_cf_2101010:   byte "COLOR_2_10_10_10", 0
s_cf_8888:      byte "COLOR_8_8_8_8", 0
s_cf_3232:      byte "COLOR_32_32", 0
s_cf_16161616:  byte "COLOR_16_16_16_16", 0
s_cf_32323232:  byte "COLOR_32_32_32_32", 0
s_cf_unk:       byte "COLOR_FMT?", 0

s_sw_lin:       byte "SW_LINEAR", 0
s_sw_256s:      byte "SW_256B_S", 0
s_sw_256d:      byte "SW_256B_D", 0
s_sw_64kz:      byte "SW_64KB_Z", 0
s_sw_64ks:      byte "SW_64KB_S", 0
s_sw_64kd:      byte "SW_64KB_D", 0
s_sw_64kzx:     byte "SW_64KB_Z_X", 0
s_sw_unk:       byte "SW_MODE?", 0

s_zf_0:         byte "NEVER", 0
s_zf_1:         byte "LESS", 0
s_zf_2:         byte "EQUAL", 0
s_zf_3:         byte "LEQUAL", 0
s_zf_4:         byte "GREATER", 0
s_zf_5:         byte "NOTEQUAL", 0
s_zf_6:         byte "GEQUAL", 0
s_zf_7:         byte "ALWAYS", 0

s_dr_hdr1:      byte "gfx draws=", 0
s_dr_hdr2:      byte " gfx_ibs=", 0
s_dr_hdr3:      byte " packets=", 0
s_dr_note:      byte "note: graphics queues cannot be wave-debugged without root; pipeline state & surfaces are fully observable", 10, 0
s_dr_row1:      byte "  draw #", 0
s_dr_sub:       byte " submit=", 0
s_dr_off:       byte " ib_off=", 0
s_dr_vtx:       byte " verts=", 0
s_dr_inst:      byte " inst=", 0
s_dr_prim:      byte " prim=", 0
s_dr_rts:       byte " rt_mask=", 0
s_dr_eop:       byte " eop_ts=", 0
s_dr_cal:       byte " cal_cpu_ns=", 0
s_dr_bad:       byte "error: invalid draw index", 10, 0

s_st_hdr:       byte "draw #", 0
s_st_kind:      byte " kind=", 0
s_st_pre:       byte "  preamble: ctx_ctl=", 0
s_st_shd:       byte " shadow=", 0
s_st_clr:       byte " clear_state=", 0
s_st_ld:        byte " load_pkts=", 0
s_st_vp:        byte "  viewport: xscale=", 0
s_st_xo:        byte " xoff=", 0
s_st_ys:        byte " yscale=", 0
s_st_yo:        byte " yoff=", 0
s_st_sc:        byte "  scissor: tl=(", 0
s_st_br:        byte ") br=(", 0
s_st_rp:        byte ")", 10, 0
s_st_rast:      byte "  rasterizer: pa_su_sc_mode_cntl=", 0
s_st_cull:      byte " cull=", 0
s_st_c_none:    byte "none", 0
s_st_c_front:   byte "front", 0
s_st_c_back:    byte "back", 0
s_st_c_both:    byte "front+back", 0
s_st_blend:     byte "  blend: cb_blend0_control=", 0
s_st_en:        byte " enable=", 0
s_st_vb:        byte "  vertex_buf: va=", 0
s_st_strd:      byte " stride=", 0
s_st_ib:        byte "  index_buf: va=", 0
s_st_ityp:      byte " type=", 0
s_st_it16:      byte "u16", 0
s_st_it32:      byte "u32", 0
s_st_it8:       byte "u8", 0
s_st_tex:       byte "  fs_tex_table: va=", 0
s_st_timg:      byte "    T#[0]: va=", 0
s_st_tdim:      byte " dim=", 0
s_st_tfmt:      byte " fmt=", 0
s_st_tsw:       byte " sw=", 0
s_st_tdcc:      byte " dcc=", 0
s_st_tsmp:      byte "    S#[0]: mag=", 0
s_st_tmin:      byte " min=", 0
s_st_tclp:      byte " clamp_x=", 0

s_sh_vs:        byte "VS", 0
s_sh_ps:        byte "PS", 0
s_sh_pre:       byte "  stage=", 0
s_sh_va:        byte " va=", 0
s_sh_r1:        byte " rsrc1=", 0
s_sh_r2:        byte " rsrc2=", 0
s_sh_vgpr:      byte " vgprs=", 0
s_sh_bo:        byte " bo=", 0
s_sh_sha:       byte " sha256=", 0
s_sh_src:       byte " source=", 0
s_sh_name:      byte " name=", 0
s_sh_unb:       byte " [unbound]", 10, 0
s_sh_sgpr:      byte "    user_sgprs:", 0

s_rt_hdr:       byte "draw #", 0
s_rt_masks:     byte " cb_target_mask=", 0
s_rt_smask:     byte " cb_shader_mask=", 0
s_rt_cctl:      byte " cb_color_control=", 0
s_rt_row:       byte "  mrt", 0
s_rt_va:        byte ": va=", 0
s_rt_dim:       byte " dim=", 0
s_rt_fmt:       byte " fmt=", 0
s_rt_swap:      byte " swap=", 0
s_rt_sw:        byte " sw=", 0
s_rt_dcc:       byte " dcc=", 0
s_rt_fmask:     byte " fmask=", 0
s_rt_fc:        byte " fast_clear=", 0
s_rt_bo:        byte " bo=", 0
s_rt_avail:     byte "captured", 0

s_db_hdr:       byte "draw #", 0
s_db_dis:       byte " depth: disabled", 10, 0
s_db_rva:       byte "  z_read_va=", 0
s_db_wva:       byte " z_write_va=", 0
s_db_fmt:       byte "  db_z_info=", 0
s_db_zfmt:      byte " z_fmt=", 0
s_db_zf_32:     byte "Z_32_FLOAT", 0
s_db_zf_16:     byte "Z_16", 0
s_db_zf_24:     byte "Z_24", 0
s_db_zf_inv:    byte "Z_INVALID", 0
s_db_ctl:       byte "  db_depth_control=", 0
s_db_zen:       byte " z_en=", 0
s_db_zw:        byte " z_write=", 0
s_db_zfn:       byte " zfunc=", 0
s_db_sten:      byte " stencil_en=", 0
s_db_sz:        byte "  db_depth_size_xy=", 0

s_im_notf:      byte "image: gpu_va ", 0
s_im_notf2:     byte " not mapped or BO unavailable", 10, 0
s_im_hdr:       byte "image: va=", 0
s_im_dim:       byte " dim=", 0
s_im_fmt:       byte " fmt=", 0
s_im_sw:        byte " sw=", 0
s_im_dcc_msg:   byte "  [unavailable: DCC-compressed surface — raw metadata decode not supported]", 10, 0
s_im_px:        byte "  pixel(", 0
s_im_px2:       byte ") = rgba(", 0
s_im_raw:       byte ") raw=", 0
s_im_fn0:       byte "RGBA8", 0
s_im_fn1:       byte "BGRA8", 0
s_im_fn2:       byte "RGBA16F", 0
s_im_fn3:       byte "R32F", 0
s_im_fn4:       byte "D32F", 0
s_im_fn5:       byte "R10G10B10A2", 0
s_ascii_ramp:   byte " .:-=+*#%@"
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

_gf_ch:
    mov rax, qword [rdi + GfxOutBuf.pos]
    cmp rax, qword [rdi + GfxOutBuf.cap]
    jae .ch_d
    mov rcx, qword [rdi + GfxOutBuf.ptr]
    mov byte [rcx + rax], sil
    inc rax
    mov qword [rdi + GfxOutBuf.pos], rax
.ch_d:
    ret

_gf_cstr:
    mov rax, qword [rdi + GfxOutBuf.pos]
    mov rcx, qword [rdi + GfxOutBuf.cap]
    mov rdx, qword [rdi + GfxOutBuf.ptr]
.cs_lp:
    mov r8b, byte [rsi]
    test r8b, r8b
    jz .cs_d
    cmp rax, rcx
    jae .cs_d
    mov byte [rdx + rax], r8b
    inc rax
    inc rsi
    jmp .cs_lp
.cs_d:
    mov qword [rdi + GfxOutBuf.pos], rax
    ret

_gf_dec:
    frame save rbx, locals(tmp: u8[32]), align 16
        mov rbx, rdi
        mov rdx, rsi
        lea rdi, [rsp + frame.tmp]
        mov esi, 32
        call fmt.u64_dec
        test rdx, rdx
        jz .dec_d
        mov byte [rsp + frame.tmp + rax], 0
        mov rdi, rbx
        lea rsi, [rsp + frame.tmp]
        call _gf_cstr
    .dec_d:
    end
    ret

_gf_hex0x:
    frame save rbx, locals(tmp: u8[32]), align 16
        mov rbx, rdi
        push rsi
        lea rsi, [rel s_0x]
        call _gf_cstr
        pop rdx
        lea rdi, [rsp + frame.tmp]
        mov esi, 32
        call fmt.u64_hex
        test rdx, rdx
        jz .hx_d
        mov byte [rsp + frame.tmp + rax], 0
        mov rdi, rbx
        lea rsi, [rsp + frame.tmp]
        call _gf_cstr
    .hx_d:
    end
    ret

_gf_draw_kind_name:
    cmp esi, gxs.GFX_DRAW_AUTO
    je .dk1
    cmp esi, gxs.GFX_DRAW_INDEX_2
    je .dk2
    cmp esi, gxs.GFX_DRAW_INDIRECT
    je .dk3
    cmp esi, gxs.GFX_DRAW_INDEX_INDIRECT
    je .dk4
    cmp esi, gxs.GFX_DRAW_IND_MULTI
    je .dk5
    cmp esi, gxs.GFX_DRAW_IDX_IND_MULTI
    je .dk6
    lea rsi, [rel s_dk_unk]
    jmp _gf_cstr
.dk1:
    lea rsi, [rel s_dk_auto]
    jmp _gf_cstr
.dk2:
    lea rsi, [rel s_dk_idx2]
    jmp _gf_cstr
.dk3:
    lea rsi, [rel s_dk_ind]
    jmp _gf_cstr
.dk4:
    lea rsi, [rel s_dk_idx_ind]
    jmp _gf_cstr
.dk5:
    lea rsi, [rel s_dk_ind_m]
    jmp _gf_cstr
.dk6:
    lea rsi, [rel s_dk_idx_ind_m]
    jmp _gf_cstr

_gf_prim_name:
    cmp esi, 1
    je .p1
    cmp esi, 2
    je .p2
    cmp esi, 3
    je .p3
    cmp esi, 4
    je .p4
    cmp esi, 5
    je .p5
    cmp esi, 6
    je .p6
    lea rsi, [rel s_pt_unk]
    jmp _gf_cstr
.p1:
    lea rsi, [rel s_pt_pt]
    jmp _gf_cstr
.p2:
    lea rsi, [rel s_pt_line]
    jmp _gf_cstr
.p3:
    lea rsi, [rel s_pt_lstr]
    jmp _gf_cstr
.p4:
    lea rsi, [rel s_pt_tri]
    jmp _gf_cstr
.p5:
    lea rsi, [rel s_pt_tfan]
    jmp _gf_cstr
.p6:
    lea rsi, [rel s_pt_tstr]
    jmp _gf_cstr

_gf_cb_fmt_name:
    test esi, esi
    jz .cf0
    cmp esi, 1
    je .cf1
    cmp esi, 2
    je .cf2
    cmp esi, 3
    je .cf3
    cmp esi, 4
    je .cf4
    cmp esi, 5
    je .cf5
    cmp esi, 8
    je .cf8
    cmp esi, 9
    je .cf9
    cmp esi, 10
    je .cf10
    cmp esi, 11
    je .cf11
    cmp esi, 12
    je .cf12
    cmp esi, 14
    je .cf14
    lea rsi, [rel s_cf_unk]
    jmp _gf_cstr
.cf0:
    lea rsi, [rel s_cf_inv]
    jmp _gf_cstr
.cf1:
    lea rsi, [rel s_cf_8]
    jmp _gf_cstr
.cf2:
    lea rsi, [rel s_cf_16]
    jmp _gf_cstr
.cf3:
    lea rsi, [rel s_cf_88]
    jmp _gf_cstr
.cf4:
    lea rsi, [rel s_cf_32]
    jmp _gf_cstr
.cf5:
    lea rsi, [rel s_cf_1616]
    jmp _gf_cstr
.cf8:
    lea rsi, [rel s_cf_1010102]
    jmp _gf_cstr
.cf9:
    lea rsi, [rel s_cf_2101010]
    jmp _gf_cstr
.cf10:
    lea rsi, [rel s_cf_8888]
    jmp _gf_cstr
.cf11:
    lea rsi, [rel s_cf_3232]
    jmp _gf_cstr
.cf12:
    lea rsi, [rel s_cf_16161616]
    jmp _gf_cstr
.cf14:
    lea rsi, [rel s_cf_32323232]
    jmp _gf_cstr

_gf_sw_mode_name:
    test esi, esi
    jz .sw0
    cmp esi, 1
    je .sw1
    cmp esi, 2
    je .sw2
    cmp esi, 8
    je .sw8
    cmp esi, 9
    je .sw9
    cmp esi, 10
    je .sw10
    cmp esi, 24
    je .sw24
    lea rsi, [rel s_sw_unk]
    jmp _gf_cstr
.sw0:
    lea rsi, [rel s_sw_lin]
    jmp _gf_cstr
.sw1:
    lea rsi, [rel s_sw_256s]
    jmp _gf_cstr
.sw2:
    lea rsi, [rel s_sw_256d]
    jmp _gf_cstr
.sw8:
    lea rsi, [rel s_sw_64kz]
    jmp _gf_cstr
.sw9:
    lea rsi, [rel s_sw_64ks]
    jmp _gf_cstr
.sw10:
    lea rsi, [rel s_sw_64kd]
    jmp _gf_cstr
.sw24:
    lea rsi, [rel s_sw_64kzx]
    jmp _gf_cstr

_gf_zfunc_name:
    and esi, 7
    test esi, esi
    jz .zf0
    cmp esi, 1
    je .zf1
    cmp esi, 2
    je .zf2
    cmp esi, 3
    je .zf3
    cmp esi, 4
    je .zf4
    cmp esi, 5
    je .zf5
    cmp esi, 6
    je .zf6
    lea rsi, [rel s_zf_7]
    jmp _gf_cstr
.zf0:
    lea rsi, [rel s_zf_0]
    jmp _gf_cstr
.zf1:
    lea rsi, [rel s_zf_1]
    jmp _gf_cstr
.zf2:
    lea rsi, [rel s_zf_2]
    jmp _gf_cstr
.zf3:
    lea rsi, [rel s_zf_3]
    jmp _gf_cstr
.zf4:
    lea rsi, [rel s_zf_4]
    jmp _gf_cstr
.zf5:
    lea rsi, [rel s_zf_5]
    jmp _gf_cstr
.zf6:
    lea rsi, [rel s_zf_6]
    jmp _gf_cstr

// _gf_fmt_one_shader(rdi=GfxOutBuf*, rsi=stage_cstr, rdx=GfxShaderSnap*, rcx=DefoggerView* nullable)
_gf_fmt_one_shader:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // out
        mov r12, rdx                // GfxShaderSnap*
        mov r13, rcx                // DefoggerView*

        push rsi
        lea rsi, [rel s_sh_pre]
        call _gf_cstr
        pop rsi
        mov rdi, rbx
        call _gf_cstr

        test dword [r12 + gxs.GfxShaderSnap.flags], gxs.GFX_SH_F_BOUND
        jnz .fs_bound
        mov rdi, rbx
        lea rsi, [rel s_sh_unb]
        call _gf_cstr
        jmp .fs_done

    .fs_bound:
        mov rdi, rbx
        lea rsi, [rel s_sh_va]
        call _gf_cstr
        mov rdi, rbx
        mov rsi, qword [r12 + gxs.GfxShaderSnap.gpu_va]
        call _gf_hex0x

        mov rdi, rbx
        lea rsi, [rel s_sh_r1]
        call _gf_cstr
        mov rdi, rbx
        mov esi, dword [r12 + gxs.GfxShaderSnap.rsrc1]
        call _gf_hex0x

        mov rdi, rbx
        lea rsi, [rel s_sh_r2]
        call _gf_cstr
        mov rdi, rbx
        mov esi, dword [r12 + gxs.GfxShaderSnap.rsrc2]
        call _gf_hex0x

        // Wave32 VGPRs = ((rsrc1 & 0x3f) + 1) * 8
        mov rdi, rbx
        lea rsi, [rel s_sh_vgpr]
        call _gf_cstr
        mov esi, dword [r12 + gxs.GfxShaderSnap.rsrc1]
        and esi, 0x3f
        inc esi
        shl esi, 3
        mov rdi, rbx
        call _gf_dec

        mov rdi, rbx
        lea rsi, [rel s_sh_bo]
        call _gf_cstr
        mov esi, dword [r12 + gxs.GfxShaderSnap.bo_handle]
        test esi, esi
        jz .fs_nobo
        mov rdi, rbx
        call _gf_dec
        jmp .fs_chk_hash
    .fs_nobo:
        mov rdi, rbx
        lea rsi, [rel s_unavail]
        call _gf_cstr

    .fs_chk_hash:
        test dword [r12 + gxs.GfxShaderSnap.flags], gxs.GFX_SH_F_HASH_VALID
        jz .fs_chk_dfg
        mov rdi, rbx
        lea rsi, [rel s_sh_sha]
        call _gf_cstr
        // Print first 8 bytes of SHA-256 as 16 hex chars
        xor r14d, r14d
    .fs_hlp:
        cmp r14d, 8
        jae .fs_chk_dfg
        movzx r15d, byte [r12 + gxs.GfxShaderSnap.sha256 + r14]
        lea rax, [rel s_hex]
        mov ecx, r15d
        shr ecx, 4
        movzx esi, byte [rax + rcx]
        mov rdi, rbx
        call _gf_ch
        lea rax, [rel s_hex]
        mov ecx, r15d
        and ecx, 0xf
        movzx esi, byte [rax + rcx]
        mov rdi, rbx
        call _gf_ch
        inc r14d
        jmp .fs_hlp

    .fs_chk_dfg:
        test dword [r12 + gxs.GfxShaderSnap.flags], gxs.GFX_SH_F_DFG_MATCHED
        jz .fs_nl1
        test r13, r13
        jz .fs_nl1
        mov rdi, r13
        mov esi, dword [r12 + gxs.GfxShaderSnap.dfg_shader_id]
        call sidecar.shader_get
        test rax, rax
        jz .fs_nl1
        mov r14, rax                // Shader*
        mov rdi, rbx
        lea rsi, [rel s_sh_name]
        call _gf_cstr
        mov rdi, r13
        mov esi, dword [r14 + sidecar.SH_NAME_STR]
        call sidecar.get_string
        test rax, rax
        jz .fs_src
        mov rdi, rbx
        mov rsi, rax
        call _gf_cstr
    .fs_src:
        mov eax, dword [r12 + gxs.GfxShaderSnap.dfg_file_id]
        cmp rax, qword [r13 + sidecar.DefoggerView.files_cnt]
        jae .fs_nl1
        imul rax, rax, sidecar.DFG_FILE_SZ
        add rax, qword [r13 + sidecar.DefoggerView.files_ptr]
        mov esi, dword [rax + sidecar.FILE_PATH_STR]
        mov rdi, r13
        call sidecar.get_string
        test rax, rax
        jz .fs_nl1
        push rax
        mov rdi, rbx
        lea rsi, [rel s_sh_src]
        call _gf_cstr
        pop rsi
        mov rdi, rbx
        call _gf_cstr
        mov rdi, rbx
        mov sil, ':'
        call _gf_ch
        mov rdi, rbx
        mov esi, dword [r12 + gxs.GfxShaderSnap.dfg_line]
        call _gf_dec

    .fs_nl1:
        mov rdi, rbx
        mov sil, 10
        call _gf_ch

        // Print non-empty user SGPRs
        mov r14d, dword [r12 + gxs.GfxShaderSnap.user_valid]
        test r14d, r14d
        jz .fs_done
        mov rdi, rbx
        lea rsi, [rel s_sh_sgpr]
        call _gf_cstr
        xor r15d, r15d
    .fs_ulp:
        cmp r15d, 16
        jae .fs_un
        bt r14d, r15d
        jnc .fs_unx
        mov rdi, rbx
        mov sil, ' '
        call _gf_ch
        mov rdi, rbx
        mov sil, 's'
        call _gf_ch
        mov rdi, rbx
        mov esi, r15d
        call _gf_dec
        mov rdi, rbx
        mov sil, '='
        call _gf_ch
        mov rdi, rbx
        mov esi, dword [r12 + gxs.GfxShaderSnap.user_sgprs + r15*4]
        call _gf_hex0x
    .fs_unx:
        inc r15d
        jmp .fs_ulp
    .fs_un:
        mov rdi, rbx
        mov sil, 10
        call _gf_ch

    .fs_done:
    end
    ret

// gfx_fmt_draws(rdi=GfxDrawTable*, rsi=out_buf, rdx=out_cap) -> rax=bytes_written
gfx_fmt_draws:
    frame save rbx, r12, r13, r14, locals(ob: GfxOutBuf), align 16
        mov rbx, rdi                // GfxDrawTable*
        mov [rsp + frame.ob + GfxOutBuf.ptr], rsi
        mov [rsp + frame.ob + GfxOutBuf.cap], rdx
        mov qword [rsp + frame.ob + GfxOutBuf.pos], 0
        lea r12, [rsp + frame.ob]

        mov rdi, r12
        lea rsi, [rel s_dr_hdr1]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rbx + gxs.GfxDrawTable.draw_cnt]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_dr_hdr2]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rbx + gxs.GfxDrawTable.gfx_ib_cnt]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_dr_hdr3]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rbx + gxs.GfxDrawTable.pkt_cnt]
        call _gf_dec
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        mov rdi, r12
        lea rsi, [rel s_dr_note]
        call _gf_cstr

        xor r13d, r13d
    .fd_lp:
        cmp r13d, dword [rbx + gxs.GfxDrawTable.draw_cnt]
        jae .fd_done
        imul rax, r13, gxs.GfxDrawSnap.SIZE
        lea r14, [rbx + gxs.GfxDrawTable.draws + rax]

        mov rdi, r12
        lea rsi, [rel s_dr_row1]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.draw_id]
        call _gf_dec

        mov rdi, r12
        lea rsi, [rel s_dr_sub]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.submit_id]
        call _gf_dec

        mov rdi, r12
        lea rsi, [rel s_dr_off]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.ib_byte_off]
        call _gf_hex0x

        mov rdi, r12
        mov sil, ' '
        call _gf_ch
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.draw_kind]
        call _gf_draw_kind_name

        mov rdi, r12
        lea rsi, [rel s_dr_vtx]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.vertex_count]
        call _gf_dec

        mov rdi, r12
        lea rsi, [rel s_dr_inst]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.instance_count]
        call _gf_dec

        mov rdi, r12
        lea rsi, [rel s_dr_prim]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.prim_type]
        call _gf_prim_name

        mov rdi, r12
        lea rsi, [rel s_dr_rts]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r14 + gxs.GfxDrawSnap.rt_active_mask]
        call _gf_hex0x

        mov rdi, r12
        lea rsi, [rel s_dr_eop]
        call _gf_cstr
        test dword [r14 + gxs.GfxDrawSnap.state_flags], gxs.GFX_ST_F_EOP_TS_VALID
        jz .fd_noeop
        mov rdi, r12
        mov rsi, qword [r14 + gxs.GfxDrawSnap.eop_ts_val]
        call _gf_dec
        mov rax, qword [r14 + gxs.GfxDrawSnap.cal_cpu_ns]
        test rax, rax
        jz .fd_nl
        mov rdi, r12
        lea rsi, [rel s_dr_cal]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [r14 + gxs.GfxDrawSnap.cal_cpu_ns]
        call _gf_dec
        jmp .fd_nl
    .fd_noeop:
        mov rdi, r12
        lea rsi, [rel s_none]
        call _gf_cstr
    .fd_nl:
        mov rdi, r12
        mov sil, 10
        call _gf_ch
        inc r13d
        jmp .fd_lp

    .fd_done:
        mov rax, [rsp + frame.ob + GfxOutBuf.pos]
    end
    ret

// gfx_fmt_draw_state(rdi=GfxDrawTable*, esi=draw_idx, rdx=GpuCapSession* nullable, rcx=out_buf, r8=out_cap) -> rax=bytes
gfx_fmt_draw_state:
    frame save rbx, r12, r13, r14, r15, locals(ob: GfxOutBuf, sess: u64, imgd: gxs.GfxImgDesc, smpd: gxs.GfxSampDesc), align 16
        mov rbx, rdi
        mov [rsp + frame.sess], rdx
        mov [rsp + frame.ob + GfxOutBuf.ptr], rcx
        mov [rsp + frame.ob + GfxOutBuf.cap], r8
        mov qword [rsp + frame.ob + GfxOutBuf.pos], 0
        lea r12, [rsp + frame.ob]

        cmp esi, dword [rbx + gxs.GfxDrawTable.draw_cnt]
        jb .ds_ok
        mov rdi, r12
        lea rsi, [rel s_dr_bad]
        call _gf_cstr
        jmp .ds_ret

    .ds_ok:
        mov eax, esi
        imul rax, rax, gxs.GfxDrawSnap.SIZE
        lea r13, [rbx + gxs.GfxDrawTable.draws + rax]

        // Header
        mov rdi, r12
        lea rsi, [rel s_st_hdr]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.draw_id]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_kind]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.draw_kind]
        call _gf_draw_kind_name
        mov rdi, r12
        lea rsi, [rel s_dr_vtx]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.vertex_count]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_dr_inst]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.instance_count]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_dr_prim]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.prim_type]
        call _gf_prim_name
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Preamble: CONTEXT_CONTROL, CLEAR_STATE, LOAD_*
        mov rdi, r12
        lea rsi, [rel s_st_pre]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.ctx_load_ctl]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_shd]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.ctx_shadow_ctl]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_clr]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.clear_state_cnt]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_ld]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.load_pkt_cnt]
        call _gf_dec
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Viewport (raw f32 bits)
        mov rdi, r12
        lea rsi, [rel s_st_vp]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.vp_xscale]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_xo]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.vp_xoffset]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_ys]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.vp_yscale]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_yo]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.vp_yoffset]
        call _gf_hex0x
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Scissor
        mov rdi, r12
        lea rsi, [rel s_st_sc]
        call _gf_cstr
        mov eax, dword [r13 + gxs.GfxDrawSnap.scissor_tl]
        mov esi, eax
        and esi, 0x7fff
        mov rdi, r12
        call _gf_dec
        mov rdi, r12
        mov sil, ','
        call _gf_ch
        mov esi, dword [r13 + gxs.GfxDrawSnap.scissor_tl]
        shr esi, 16
        and esi, 0x7fff
        mov rdi, r12
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_br]
        call _gf_cstr
        mov esi, dword [r13 + gxs.GfxDrawSnap.scissor_br]
        and esi, 0x7fff
        mov rdi, r12
        call _gf_dec
        mov rdi, r12
        mov sil, ','
        call _gf_ch
        mov esi, dword [r13 + gxs.GfxDrawSnap.scissor_br]
        shr esi, 16
        and esi, 0x7fff
        mov rdi, r12
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_rp]
        call _gf_cstr

        // Rasterizer
        mov rdi, r12
        lea rsi, [rel s_st_rast]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.pa_su_sc_mode_cntl]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_cull]
        call _gf_cstr
        mov eax, dword [r13 + gxs.GfxDrawSnap.pa_su_sc_mode_cntl]
        and eax, 3
        cmp eax, 0
        je .rc0
        cmp eax, 1
        je .rc1
        cmp eax, 2
        je .rc2
        lea rsi, [rel s_st_c_both]
        jmp .rc_p
    .rc0:
        lea rsi, [rel s_st_c_none]
        jmp .rc_p
    .rc1:
        lea rsi, [rel s_st_c_front]
        jmp .rc_p
    .rc2:
        lea rsi, [rel s_st_c_back]
    .rc_p:
        mov rdi, r12
        call _gf_cstr
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Blend
        mov rdi, r12
        lea rsi, [rel s_st_blend]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.cb_blend0_control]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_en]
        call _gf_cstr
        test dword [r13 + gxs.GfxDrawSnap.cb_blend0_control], g3d.CB_BLEND0_CONTROL_ENABLE_MASK
        jz .bl_off
        lea rsi, [rel s_on]
        jmp .bl_p
    .bl_off:
        lea rsi, [rel s_off]
    .bl_p:
        mov rdi, r12
        call _gf_cstr
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Vertex buffer
        mov rdi, r12
        lea rsi, [rel s_st_vb]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [r13 + gxs.GfxDrawSnap.vb_va]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_strd]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.vb_stride]
        call _gf_dec
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Index buffer
        mov rdi, r12
        lea rsi, [rel s_st_ib]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [r13 + gxs.GfxDrawSnap.idx_va]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_ityp]
        call _gf_cstr
        mov eax, dword [r13 + gxs.GfxDrawSnap.idx_type]
        cmp eax, 1
        je .it32
        cmp eax, 2
        je .it8
        lea rsi, [rel s_st_it16]
        jmp .it_p
    .it32:
        lea rsi, [rel s_st_it32]
        jmp .it_p
    .it8:
        lea rsi, [rel s_st_it8]
    .it_p:
        mov rdi, r12
        call _gf_cstr
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Optional FS T#/S# descriptor table decode if fs_tex_table_va is captured in session BO pool
        mov r14, qword [r13 + gxs.GfxDrawSnap.fs_tex_table_va]
        test r14, r14
        jz .ds_ret
        mov rdi, r12
        lea rsi, [rel s_st_tex]
        call _gf_cstr
        mov rdi, r12
        mov rsi, r14
        call _gf_hex0x
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        mov r15, [rsp + frame.sess]
        test r15, r15
        jz .ds_ret
        mov rdi, r15
        mov rsi, r14
        call gst.gpu_va_lookup
        test rax, rax
        jz .ds_ret
        mov rbx, rax
        mov esi, dword [rbx + gst.GpuVaEntry.bo_handle]
        mov rdi, r15
        call gst.gpu_bo_find
        test rax, rax
        jz .ds_ret
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .ds_ret
        mov rcx, r14
        sub rcx, qword [rbx + gst.GpuVaEntry.gpu_va]
        add rcx, qword [rbx + gst.GpuVaEntry.bo_offset]
        lea rdx, [rcx + 48]
        mov r8d, dword [rax + gst.GpuBoEntry.snap_len]
        cmp rdx, r8
        ja .ds_ret
        mov edx, dword [rax + gst.GpuBoEntry.snap_off]
        add rdx, qword [r15 + gst.GpuCapSession.bo_pool_ptr]
        add rdx, rcx                // ptr to 48B AmdGfxTexSlot (32B T# + 16B S#)

        push rdx
        mov rdi, rdx
        lea rsi, [rsp + frame.imgd + 8]
        call gxs.gfxstate_decode_img_rsrc
        pop rdx
        add rdx, 32
        mov rdi, rdx
        lea rsi, [rsp + frame.smpd]
        call gxs.gfxstate_decode_samp_rsrc

        // Print T#[0]
        mov rdi, r12
        lea rsi, [rel s_st_timg]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [rsp + frame.imgd + gxs.GfxImgDesc.base_va]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_st_tdim]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.imgd + gxs.GfxImgDesc.width]
        call _gf_dec
        mov rdi, r12
        mov sil, 'x'
        call _gf_ch
        mov rdi, r12
        mov esi, dword [rsp + frame.imgd + gxs.GfxImgDesc.height]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_tfmt]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.imgd + gxs.GfxImgDesc.format]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_tsw]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.imgd + gxs.GfxImgDesc.sw_mode]
        call _gf_sw_mode_name
        mov rdi, r12
        lea rsi, [rel s_st_tdcc]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.imgd + gxs.GfxImgDesc.dcc_en]
        call _gf_dec
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        // Print S#[0]
        mov rdi, r12
        lea rsi, [rel s_st_tsmp]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.smpd + gxs.GfxSampDesc.mag_filter]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_tmin]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.smpd + gxs.GfxSampDesc.min_filter]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_st_tclp]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.smpd + gxs.GfxSampDesc.clamp_x]
        call _gf_dec
        mov rdi, r12
        mov sil, 10
        call _gf_ch

    .ds_ret:
        mov rax, [rsp + frame.ob + GfxOutBuf.pos]
    end
    ret

// gfx_fmt_draw_shaders(rdi=GfxDrawTable*, esi=draw_idx, rdx=DefoggerView* nullable, rcx=out_buf, r8=out_cap) -> rax=bytes
gfx_fmt_draw_shaders:
    frame save rbx, r12, r13, r14, locals(ob: GfxOutBuf), align 16
        mov rbx, rdi
        mov r14, rdx                // DefoggerView*
        mov [rsp + frame.ob + GfxOutBuf.ptr], rcx
        mov [rsp + frame.ob + GfxOutBuf.cap], r8
        mov qword [rsp + frame.ob + GfxOutBuf.pos], 0
        lea r12, [rsp + frame.ob]

        cmp esi, dword [rbx + gxs.GfxDrawTable.draw_cnt]
        jb .dsh_ok
        mov rdi, r12
        lea rsi, [rel s_dr_bad]
        call _gf_cstr
        jmp .dsh_ret
    .dsh_ok:
        mov eax, esi
        imul rax, rax, gxs.GfxDrawSnap.SIZE
        lea r13, [rbx + gxs.GfxDrawTable.draws + rax]

        mov rdi, r12
        lea rsi, [rel s_st_hdr]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.draw_id]
        call _gf_dec
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        mov rdi, r12
        lea rsi, [rel s_sh_vs]
        lea rdx, [r13 + gxs.GfxDrawSnap.vs]
        mov rcx, r14
        call _gf_fmt_one_shader

        mov rdi, r12
        lea rsi, [rel s_sh_ps]
        lea rdx, [r13 + gxs.GfxDrawSnap.ps]
        mov rcx, r14
        call _gf_fmt_one_shader

    .dsh_ret:
        mov rax, [rsp + frame.ob + GfxOutBuf.pos]
    end
    ret

// gfx_fmt_draw_rt(rdi=GfxDrawTable*, esi=draw_idx, rdx=out_buf, rcx=out_cap) -> rax=bytes
gfx_fmt_draw_rt:
    frame save rbx, r12, r13, r14, r15, locals(ob: GfxOutBuf), align 16
        mov rbx, rdi
        mov [rsp + frame.ob + GfxOutBuf.ptr], rdx
        mov [rsp + frame.ob + GfxOutBuf.cap], rcx
        mov qword [rsp + frame.ob + GfxOutBuf.pos], 0
        lea r12, [rsp + frame.ob]

        cmp esi, dword [rbx + gxs.GfxDrawTable.draw_cnt]
        jb .drt_ok
        mov rdi, r12
        lea rsi, [rel s_dr_bad]
        call _gf_cstr
        jmp .drt_ret
    .drt_ok:
        mov eax, esi
        imul rax, rax, gxs.GfxDrawSnap.SIZE
        lea r13, [rbx + gxs.GfxDrawTable.draws + rax]

        mov rdi, r12
        lea rsi, [rel s_rt_hdr]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.draw_id]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_rt_masks]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.cb_target_mask]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_rt_smask]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.cb_shader_mask]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_rt_cctl]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.cb_color_control]
        call _gf_hex0x
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        xor r14d, r14d
    .drt_lp:
        cmp r14d, 8
        jae .drt_ret
        imul rax, r14, gxs.GfxRtSnap.SIZE
        lea r15, [r13 + gxs.GfxDrawSnap.rts + rax]
        test dword [r15 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_VALID
        jz .drt_nx

        mov rdi, r12
        lea rsi, [rel s_rt_row]
        call _gf_cstr
        mov rdi, r12
        mov esi, r14d
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_rt_va]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [r15 + gxs.GfxRtSnap.gpu_va]
        call _gf_hex0x

        mov rdi, r12
        lea rsi, [rel s_rt_dim]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r15 + gxs.GfxRtSnap.width]
        call _gf_dec
        mov rdi, r12
        mov sil, 'x'
        call _gf_ch
        mov rdi, r12
        mov esi, dword [r15 + gxs.GfxRtSnap.height]
        call _gf_dec

        mov rdi, r12
        lea rsi, [rel s_rt_fmt]
        call _gf_cstr
        mov esi, dword [r15 + gxs.GfxRtSnap.info]
        shr esi, 2
        and esi, 0x1f
        mov rdi, r12
        call _gf_cb_fmt_name

        mov rdi, r12
        lea rsi, [rel s_rt_swap]
        call _gf_cstr
        mov esi, dword [r15 + gxs.GfxRtSnap.info]
        shr esi, 11
        and esi, 3
        mov rdi, r12
        call _gf_dec

        mov rdi, r12
        lea rsi, [rel s_rt_sw]
        call _gf_cstr
        mov esi, dword [r15 + gxs.GfxRtSnap.attrib3]
        shr esi, 14
        and esi, 0x1f
        mov rdi, r12
        call _gf_sw_mode_name

        mov rdi, r12
        lea rsi, [rel s_rt_dcc]
        call _gf_cstr
        test dword [r15 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_DCC_EN
        jz .rt_dcc0
        lea rsi, [rel s_on]
        jmp .rt_dccp
    .rt_dcc0:
        lea rsi, [rel s_off]
    .rt_dccp:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        lea rsi, [rel s_rt_fmask]
        call _gf_cstr
        test dword [r15 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_FMASK_EN
        jz .rt_fm0
        lea rsi, [rel s_on]
        jmp .rt_fmp
    .rt_fm0:
        lea rsi, [rel s_off]
    .rt_fmp:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        lea rsi, [rel s_rt_fc]
        call _gf_cstr
        test dword [r15 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_FAST_CLEAR
        jz .rt_fc0
        lea rsi, [rel s_on]
        jmp .rt_fcp
    .rt_fc0:
        lea rsi, [rel s_off]
    .rt_fcp:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        lea rsi, [rel s_rt_bo]
        call _gf_cstr
        test dword [r15 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_BO_AVAIL
        jz .rt_bo0
        lea rsi, [rel s_rt_avail]
        jmp .rt_bop
    .rt_bo0:
        lea rsi, [rel s_unavail]
    .rt_bop:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        mov sil, 10
        call _gf_ch
    .drt_nx:
        inc r14d
        jmp .drt_lp

    .drt_ret:
        mov rax, [rsp + frame.ob + GfxOutBuf.pos]
    end
    ret

// gfx_fmt_draw_depth(rdi=GfxDrawTable*, esi=draw_idx, rdx=out_buf, rcx=out_cap) -> rax=bytes
gfx_fmt_draw_depth:
    frame save rbx, r12, r13, locals(ob: GfxOutBuf), align 16
        mov rbx, rdi
        mov [rsp + frame.ob + GfxOutBuf.ptr], rdx
        mov [rsp + frame.ob + GfxOutBuf.cap], rcx
        mov qword [rsp + frame.ob + GfxOutBuf.pos], 0
        lea r12, [rsp + frame.ob]

        cmp esi, dword [rbx + gxs.GfxDrawTable.draw_cnt]
        jb .ddb_ok
        mov rdi, r12
        lea rsi, [rel s_dr_bad]
        call _gf_cstr
        jmp .ddb_ret
    .ddb_ok:
        mov eax, esi
        imul rax, rax, gxs.GfxDrawSnap.SIZE
        lea r13, [rbx + gxs.GfxDrawTable.draws + rax]

        mov rdi, r12
        lea rsi, [rel s_db_hdr]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.draw_id]
        call _gf_dec

        test dword [r13 + gxs.GfxDrawSnap.depth_flags], gxs.GFX_DB_F_VALID
        jnz .ddb_en
        mov rdi, r12
        lea rsi, [rel s_db_dis]
        call _gf_cstr
        jmp .ddb_ret

    .ddb_en:
        mov rdi, r12
        mov sil, 10
        call _gf_ch
        mov rdi, r12
        lea rsi, [rel s_db_rva]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [r13 + gxs.GfxDrawSnap.z_read_va]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_db_wva]
        call _gf_cstr
        mov rdi, r12
        mov rsi, qword [r13 + gxs.GfxDrawSnap.z_write_va]
        call _gf_hex0x
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        mov rdi, r12
        lea rsi, [rel s_db_fmt]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.db_z_info]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_db_zfmt]
        call _gf_cstr
        mov eax, dword [r13 + gxs.GfxDrawSnap.db_z_info]
        and eax, 3
        cmp eax, 3
        je .dz3
        cmp eax, 1
        je .dz1
        cmp eax, 2
        je .dz2
        lea rsi, [rel s_db_zf_inv]
        jmp .dz_p
    .dz3:
        lea rsi, [rel s_db_zf_32]
        jmp .dz_p
    .dz1:
        lea rsi, [rel s_db_zf_16]
        jmp .dz_p
    .dz2:
        lea rsi, [rel s_db_zf_24]
    .dz_p:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        lea rsi, [rel s_rt_sw]
        call _gf_cstr
        mov esi, dword [r13 + gxs.GfxDrawSnap.db_z_info]
        shr esi, g3d.DB_Z_INFO_SW_MODE_SHIFT
        and esi, 0x1f
        mov rdi, r12
        call _gf_sw_mode_name
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        mov rdi, r12
        lea rsi, [rel s_db_ctl]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.db_depth_control]
        call _gf_hex0x

        mov rdi, r12
        lea rsi, [rel s_db_zen]
        call _gf_cstr
        test dword [r13 + gxs.GfxDrawSnap.depth_flags], gxs.GFX_DB_F_Z_EN
        jz .dzen0
        lea rsi, [rel s_on]
        jmp .dzenp
    .dzen0:
        lea rsi, [rel s_off]
    .dzenp:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        lea rsi, [rel s_db_zw]
        call _gf_cstr
        test dword [r13 + gxs.GfxDrawSnap.depth_flags], gxs.GFX_DB_F_Z_WRITE
        jz .dzw0
        lea rsi, [rel s_on]
        jmp .dzwp
    .dzw0:
        lea rsi, [rel s_off]
    .dzwp:
        mov rdi, r12
        call _gf_cstr

        mov rdi, r12
        lea rsi, [rel s_db_zfn]
        call _gf_cstr
        mov esi, dword [r13 + gxs.GfxDrawSnap.db_depth_control]
        shr esi, 4
        and esi, 7
        mov rdi, r12
        call _gf_zfunc_name

        mov rdi, r12
        lea rsi, [rel s_db_sten]
        call _gf_cstr
        test dword [r13 + gxs.GfxDrawSnap.depth_flags], gxs.GFX_DB_F_STENCIL_EN
        jz .dst0
        lea rsi, [rel s_on]
        jmp .dstp
    .dst0:
        lea rsi, [rel s_off]
    .dstp:
        mov rdi, r12
        call _gf_cstr
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        mov rdi, r12
        lea rsi, [rel s_db_sz]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [r13 + gxs.GfxDrawSnap.db_depth_size_xy]
        call _gf_hex0x
        mov rdi, r12
        mov sil, 10
        call _gf_ch

    .ddb_ret:
        mov rax, [rsp + frame.ob + GfxOutBuf.pos]
    end
    ret

// gfx_fmt_image(rdi=GpuCapSession*, rsi=GfxDrawTable* nullable, rdx=gpu_va, ecx=fmt_override (-1=auto),
//               r8=out_buf, r9=out_cap) -> rax=bytes_written
gfx_fmt_image:
    frame save rbx, r12, r13, r14, r15, locals(ob: GfxOutBuf, desc: gimg.GpuImgDesc, px: gimg.GpuPixelVal, va: u64, fmt_ov: i32), align 16
        mov rbx, rdi                // GpuCapSession*
        mov r13, rsi                // GfxDrawTable*
        mov [rsp + frame.va], rdx
        mov [rsp + frame.fmt_ov], ecx
        mov [rsp + frame.ob + GfxOutBuf.ptr], r8
        mov [rsp + frame.ob + GfxOutBuf.cap], r9
        mov qword [rsp + frame.ob + GfxOutBuf.pos], 0
        lea r12, [rsp + frame.ob]

        // Look up VA -> BO snapshot
        mov rdi, rbx
        mov rsi, rdx
        call gst.gpu_va_lookup
        test rax, rax
        jz .im_unav
        mov r14, rax                // GpuVaEntry*
        mov esi, dword [r14 + gst.GpuVaEntry.bo_handle]
        mov rdi, rbx
        call gst.gpu_bo_find
        test rax, rax
        jz .im_unav
        mov r15, rax                // GpuBoEntry*
        test dword [r15 + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .im_unav

        mov rax, [rsp + frame.va]
        sub rax, qword [r14 + gst.GpuVaEntry.gpu_va]
        add rax, qword [r14 + gst.GpuVaEntry.bo_offset]
        mov ecx, dword [r15 + gst.GpuBoEntry.snap_len]
        cmp rax, rcx
        jae .im_unav
        sub rcx, rax
        mov edx, dword [r15 + gst.GpuBoEntry.snap_off]
        add rdx, qword [rbx + gst.GpuCapSession.bo_pool_ptr]
        add rdx, rax

        // Populate GpuImgDesc defaults (64x64 RGBA8 linear unless inferred from draw table)
        mov [rsp + frame.desc + gimg.GpuImgDesc.data_ptr], rdx
        mov [rsp + frame.desc + gimg.GpuImgDesc.data_len], rcx
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.width], 64
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.height], 64
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.pitch_bytes], 0
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA8
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.sw_mode], gimg.GPUIMG_SW_LINEAR
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.dcc_en], 0
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.pipe_xor], 0

        // Auto-infer W/H/format/swizzle/DCC from last draw referencing this VA
        test r13, r13
        jz .im_ov
        mov r14d, dword [r13 + gxs.GfxDrawTable.draw_cnt]
        test r14d, r14d
        jz .im_ov
        dec r14d
    .im_scan:
        imul rax, r14, gxs.GfxDrawSnap.SIZE
        lea r15, [r13 + gxs.GfxDrawTable.draws + rax]
        // Check MRT0..7
        xor ecx, ecx
    .im_mrt:
        cmp ecx, 8
        jae .im_chk_z
        imul rdx, rcx, gxs.GfxRtSnap.SIZE
        lea r8, [r15 + gxs.GfxDrawSnap.rts + rdx]
        test dword [r8 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_VALID
        jz .im_mrt_nx
        mov rax, qword [r8 + gxs.GfxRtSnap.gpu_va]
        cmp rax, [rsp + frame.va]
        jne .im_mrt_nx
        mov eax, dword [r8 + gxs.GfxRtSnap.width]
        mov [rsp + frame.desc + gimg.GpuImgDesc.width], eax
        mov eax, dword [r8 + gxs.GfxRtSnap.height]
        mov [rsp + frame.desc + gimg.GpuImgDesc.height], eax
        mov eax, dword [r8 + gxs.GfxRtSnap.attrib3]
        shr eax, 14
        and eax, 0x1f
        mov [rsp + frame.desc + gimg.GpuImgDesc.sw_mode], eax
        test dword [r8 + gxs.GfxRtSnap.flags], gxs.GFX_RT_F_DCC_EN
        jz .im_mrt_fmt
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.dcc_en], 1
    .im_mrt_fmt:
        mov eax, dword [r8 + gxs.GfxRtSnap.info]
        mov edx, eax
        shr edx, 2
        and edx, 0x1f               // CB format
        cmp edx, 12                 // COLOR_16_16_16_16
        je .im_f16
        cmp edx, 4                  // COLOR_32
        je .im_f32
        cmp edx, 8                  // COLOR_10_10_10_2
        je .im_f10
        // COLOR_8_8_8_8: check COMP_SWAP (1=BGRA8)
        shr eax, 11
        and eax, 3
        cmp eax, 1
        je .im_bgra
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA8
        jmp .im_ov
    .im_bgra:
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_BGRA8
        jmp .im_ov
    .im_f16:
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA16F
        jmp .im_ov
    .im_f32:
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_R32F
        jmp .im_ov
    .im_f10:
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_R10G10B10A2
        jmp .im_ov
    .im_mrt_nx:
        inc ecx
        jmp .im_mrt

    .im_chk_z:
        test dword [r15 + gxs.GfxDrawSnap.depth_flags], gxs.GFX_DB_F_VALID
        jz .im_scan_nx
        mov rax, qword [r15 + gxs.GfxDrawSnap.z_write_va]
        cmp rax, [rsp + frame.va]
        jne .im_scan_nx
        mov dword [rsp + frame.desc + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_D32F
        mov eax, dword [r15 + gxs.GfxDrawSnap.db_z_info]
        shr eax, g3d.DB_Z_INFO_SW_MODE_SHIFT
        and eax, 0x1f
        mov [rsp + frame.desc + gimg.GpuImgDesc.sw_mode], eax
        mov eax, dword [r15 + gxs.GfxDrawSnap.db_depth_size_xy]
        mov edx, eax
        and edx, 0x3fff
        inc edx
        mov [rsp + frame.desc + gimg.GpuImgDesc.width], edx
        shr eax, g3d.DB_DEPTH_SIZE_XY_Y_MAX_SHIFT
        and eax, 0x3fff
        inc eax
        mov [rsp + frame.desc + gimg.GpuImgDesc.height], eax
        jmp .im_ov

    .im_scan_nx:
        test r14d, r14d
        jz .im_ov
        dec r14d
        jmp .im_scan

    .im_ov:
        mov eax, [rsp + frame.fmt_ov]
        test eax, eax
        js .im_print_hdr
        cmp eax, gimg.GPUIMG_FMT_COUNT
        jae .im_print_hdr
        mov [rsp + frame.desc + gimg.GpuImgDesc.format], eax

    .im_print_hdr:
        mov rdi, r12
        lea rsi, [rel s_im_hdr]
        call _gf_cstr
        mov rdi, r12
        mov rsi, [rsp + frame.va]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_im_dim]
        call _gf_cstr
        mov rdi, r12
        mov esi, [rsp + frame.desc + gimg.GpuImgDesc.width]
        call _gf_dec
        mov rdi, r12
        mov sil, 'x'
        call _gf_ch
        mov rdi, r12
        mov esi, [rsp + frame.desc + gimg.GpuImgDesc.height]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_im_fmt]
        call _gf_cstr
        mov eax, [rsp + frame.desc + gimg.GpuImgDesc.format]
        cmp eax, 1
        je .fn1
        cmp eax, 2
        je .fn2
        cmp eax, 3
        je .fn3
        cmp eax, 4
        je .fn4
        cmp eax, 5
        je .fn5
        lea rsi, [rel s_im_fn0]
        jmp .fn_p
    .fn1:
        lea rsi, [rel s_im_fn1]
        jmp .fn_p
    .fn2:
        lea rsi, [rel s_im_fn2]
        jmp .fn_p
    .fn3:
        lea rsi, [rel s_im_fn3]
        jmp .fn_p
    .fn4:
        lea rsi, [rel s_im_fn4]
        jmp .fn_p
    .fn5:
        lea rsi, [rel s_im_fn5]
    .fn_p:
        mov rdi, r12
        call _gf_cstr
        mov rdi, r12
        lea rsi, [rel s_im_sw]
        call _gf_cstr
        mov rdi, r12
        mov esi, [rsp + frame.desc + gimg.GpuImgDesc.sw_mode]
        call _gf_sw_mode_name
        mov rdi, r12
        mov sil, 10
        call _gf_ch

        cmp dword [rsp + frame.desc + gimg.GpuImgDesc.dcc_en], 0
        je .im_sample
        mov rdi, r12
        lea rsi, [rel s_im_dcc_msg]
        call _gf_cstr
        jmp .im_ret

    .im_sample:
        // Inspect (0, 0) and center pixel (w/2, h/2)
        xor r14d, r14d              // sample 0: (0,0), sample 1: (w/2, h/2)
    .im_smp_lp:
        cmp r14d, 2
        jae .im_ret
        xor esi, esi
        xor edx, edx
        test r14d, r14d
        jz .im_smp_rd
        mov esi, [rsp + frame.desc + gimg.GpuImgDesc.width]
        shr esi, 1
        mov edx, [rsp + frame.desc + gimg.GpuImgDesc.height]
        shr edx, 1
    .im_smp_rd:
        push rsi
        push rdx
        lea rdi, [rsp + frame.desc + 16]
        lea rcx, [rsp + frame.px + 16]
        call gimg.gpuimg_read_pixel
        pop rdx
        pop rsi
        test eax, eax
        jnz .im_smp_nx

        push rdx
        push rsi
        mov rdi, r12
        lea rsi, [rel s_im_px]
        call _gf_cstr
        pop rsi
        mov rdi, r12
        call _gf_dec
        mov rdi, r12
        mov sil, ','
        call _gf_ch
        pop rsi
        mov rdi, r12
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_im_px2]
        call _gf_cstr
        mov rdi, r12
        movzx esi, byte [rsp + frame.px + gimg.GpuPixelVal.r8]
        call _gf_dec
        mov rdi, r12
        mov sil, ','
        call _gf_ch
        mov rdi, r12
        movzx esi, byte [rsp + frame.px + gimg.GpuPixelVal.g8]
        call _gf_dec
        mov rdi, r12
        mov sil, ','
        call _gf_ch
        mov rdi, r12
        movzx esi, byte [rsp + frame.px + gimg.GpuPixelVal.b8]
        call _gf_dec
        mov rdi, r12
        mov sil, ','
        call _gf_ch
        mov rdi, r12
        movzx esi, byte [rsp + frame.px + gimg.GpuPixelVal.a8]
        call _gf_dec
        mov rdi, r12
        lea rsi, [rel s_im_raw]
        call _gf_cstr
        mov rdi, r12
        mov esi, dword [rsp + frame.px + gimg.GpuPixelVal.raw_lo]
        call _gf_hex0x
        mov rdi, r12
        mov sil, 10
        call _gf_ch
    .im_smp_nx:
        inc r14d
        jmp .im_smp_lp

    .im_unav:
        mov rdi, r12
        lea rsi, [rel s_im_notf]
        call _gf_cstr
        mov rdi, r12
        mov rsi, [rsp + frame.va]
        call _gf_hex0x
        mov rdi, r12
        lea rsi, [rel s_im_notf2]
        call _gf_cstr

    .im_ret:
        mov rax, [rsp + frame.ob + GfxOutBuf.pos]
    end
    ret

end
end
