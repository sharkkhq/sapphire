// tools/defogger/arch/gpu/rdna/format.asm — Layer 1: Native x86-64 AMD RDNA2/RDNA3 Formatter
// Dependencies: tools/defogger/arch/gpu/rdna/types.asm, tools/defogger/arch/gpu/rdna/tables.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/tables.asm" as rtbl

bits 64

// ============================================================================
// Machine-Checkable Contracts (SysV AMD64 ABI)
// ============================================================================

contract rdna_fmt_ch
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract rdna_fmt_str
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, flags
    stack_max 0
    stack_net 0
end

contract rdna_fmt_u64_dec
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 48
    stack_net 0
end

contract rdna_fmt_i64_dec
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 64
    stack_net 0
end

contract rdna_fmt_hex
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 48
    stack_net 0
end

contract rdna_fmt_op
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, r11, flags
    stack_max 112
    stack_net 0
end

contract rdna_fmt_sdwa_sel
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, flags
    stack_max 16
    stack_net 0
end

contract rdna_format
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 176
    stack_net 0
end

// ============================================================================
// Read-only formatting strings
// ============================================================================

region rodata
    align 4

str_trunc:      byte "<truncated>", 0
str_unk:        byte "<unknown>", 0
str_inv:        byte "<invalid>", 0
str_bad:        byte "<bad_ctx>", 0
str_exp:        byte "exp", 0
str_off:        byte "off", 0
str_vcc_lo:     byte "vcc_lo", 0
str_vcc_hi:     byte "vcc_hi", 0
str_vcc:        byte "vcc", 0
str_exec_lo:    byte "exec_lo", 0
str_exec_hi:    byte "exec_hi", 0
str_exec:       byte "exec", 0
str_m0:         byte "m0", 0
str_null:       byte "null", 0
str_scc:        byte "src_scc", 0
str_vccz:       byte "src_vccz", 0
str_execz:      byte "src_execz", 0
str_lds_dir:    byte "src_lds_direct", 0
str_fsb_lo:     byte "src_flat_scratch_base_lo", 0
str_fsb_hi:     byte "src_flat_scratch_base_hi", 0
str_sh_base:    byte "src_shared_base", 0
str_sh_lim:     byte "src_shared_limit", 0
str_pr_base:    byte "src_private_base", 0
str_pr_lim:     byte "src_private_limit", 0
str_pops:       byte "src_pops_exiting_wave_id", 0
str_ttmp:       byte "ttmp", 0
str_attr:       byte "attr", 0
str_mrt:        byte "mrt", 0
str_mrtz:       byte "mrtz", 0
str_pos:        byte "pos", 0
str_param:      byte "param", 0
str_prim:       byte "prim", 0
str_dsb:        byte "dual_src_blend", 0
str_inv_tgt:    byte "invalid_target_", 0
str_lit_open:   byte "lit(0x", 0
str_unorm:      byte " unorm", 0
str_r128:       byte " r128", 0
str_a16:        byte " a16", 0
str_lwe:        byte " lwe", 0
str_d16:        byte " d16", 0
str_p10:        byte "p10", 0
str_p20:        byte "p20", 0
str_p0:         byte "p0", 0
str_inv_param:  byte "invalid_param_", 0
str_hwreg:      byte "hwreg(", 0
str_hwr_1:      byte "HW_REG_MODE", 0
str_hwr_2:      byte "HW_REG_STATUS", 0
str_hwr_3:      byte "HW_REG_TRAPSTS", 0
str_hwr_5:      byte "HW_REG_GPR_ALLOC", 0
str_hwr_6:      byte "HW_REG_LDS_ALLOC", 0
str_hwr_7:      byte "HW_REG_IB_STS", 0
str_hwr_15:     byte "HW_REG_SH_MEM_BASES", 0
str_hwr_16:     byte "HW_REG_TBA_LO", 0
str_hwr_17:     byte "HW_REG_TBA_HI", 0
str_hwr_18:     byte "HW_REG_TMA_LO", 0
str_hwr_19:     byte "HW_REG_TMA_HI", 0
str_hwr_18_11:  byte "HW_REG_PERF_SNAPSHOT_PC_LO", 0
str_hwr_19_11:  byte "HW_REG_PERF_SNAPSHOT_PC_HI", 0
str_hwr_20:     byte "HW_REG_FLAT_SCR_LO", 0
str_hwr_21:     byte "HW_REG_FLAT_SCR_HI", 0
str_hwr_23:     byte "HW_REG_HW_ID1", 0
str_hwr_24:     byte "HW_REG_HW_ID2", 0
str_hwr_25:     byte "HW_REG_POPS_PACKER", 0
str_hwr_27_11:  byte "HW_REG_PERF_SNAPSHOT_DATA", 0
str_hwr_29:     byte "HW_REG_SHADER_CYCLES", 0
str_comma:      byte ", ", 0
str_dual_sep:   byte " :: ", 0
str_vmcnt:      byte "vmcnt(", 0
str_expcnt:     byte "expcnt(", 0
str_lgkmcnt:    byte "lgkmcnt(", 0
str_offset:     byte " offset:", 0
str_offset0:    byte " offset0:", 0
str_offset1:    byte " offset1:", 0
str_idxen:      byte " idxen", 0
str_offen:      byte " offen", 0
str_glc:        byte " glc", 0
str_slc:        byte " slc", 0
str_dlc:        byte " dlc", 0
str_tfe:        byte " tfe", 0
str_lds:        byte " lds", 0
str_gds:        byte " gds", 0
str_clamp:      byte " clamp", 0
str_mul2:       byte " mul:2", 0
str_mul4:       byte " mul:4", 0
str_div2:       byte " div:2", 0
str_done:       byte " done", 0
str_compr:      byte " compr", 0
str_vm:         byte " vm", 0
str_row_en:     byte " row_en", 0
str_wait_vdst:  byte " wait_vdst:", 0
str_wait_exp:   byte " wait_exp:", 0
str_dmask:      byte " dmask:0x", 0
str_dpp8:       byte " dpp8:[", 0
str_qperm:      byte " quad_perm:[", 0
str_row_mask:   byte " row_mask:0x", 0
str_bank_mask:  byte " bank_mask:0x", 0
str_fi1:        byte " fi:1", 0
str_bc1:        byte " bound_ctrl:1", 0
str_sdwa_tag:   byte " sdwa", 0
str_dst_sel:    byte " dst_sel:", 0
str_dst_unu:    byte " dst_unused:", 0
str_src0_sel:   byte " src0_sel:", 0
str_src1_sel:   byte " src1_sel:", 0
str_sel_b0:     byte "BYTE_0", 0
str_sel_b1:     byte "BYTE_1", 0
str_sel_b2:     byte "BYTE_2", 0
str_sel_b3:     byte "BYTE_3", 0
str_sel_w0:     byte "WORD_0", 0
str_sel_w1:     byte "WORD_1", 0
str_sel_dw:     byte "DWORD", 0
str_unu_pad:    byte "UNUSED_PAD", 0
str_unu_sext:   byte "UNUSED_SEXT", 0
str_unu_pres:   byte "UNUSED_PRESERVE", 0
str_fmt_br:     byte " format:[", 0
str_fmt_num:    byte " format:", 0
str_suf_dpp:    byte "_dpp", 0
str_suf_e64dpp: byte "_e64_dpp", 0
str_suf_sdwa:   byte "_sdwa", 0
str_suf_g16:    byte "_g16", 0
str_0x:         byte "0x", 0

str_fp_05:      byte "0.5", 0
str_fp_n05:     byte "-0.5", 0
str_fp_10:      byte "1.0", 0
str_fp_n10:     byte "-1.0", 0
str_fp_20:      byte "2.0", 0
str_fp_n20:     byte "-2.0", 0
str_fp_40:      byte "4.0", 0
str_fp_n40:     byte "-4.0", 0
str_fp_inv2pi:   byte "0.15915494", 0
str_fp_inv2pi64: byte "0.15915494309189532", 0

str_dim_0:      byte " dim:SQ_RSRC_IMG_1D", 0
str_dim_1:      byte " dim:SQ_RSRC_IMG_2D", 0
str_dim_2:      byte " dim:SQ_RSRC_IMG_3D", 0
str_dim_3:      byte " dim:SQ_RSRC_IMG_CUBE", 0
str_dim_4:      byte " dim:SQ_RSRC_IMG_1D_ARRAY", 0
str_dim_5:      byte " dim:SQ_RSRC_IMG_2D_ARRAY", 0
str_dim_6:      byte " dim:SQ_RSRC_IMG_2D_MSAA", 0
str_dim_7:      byte " dim:SQ_RSRC_IMG_2D_MSAA_ARRAY", 0

str_ver_gfx7:   byte "UC_VERSION_GFX7", 0
str_ver_w64:    byte "|UC_VERSION_W64_BIT", 0
str_ver_w32:    byte "|UC_VERSION_W32_BIT", 0
str_ver_mdp:    byte "|UC_VERSION_MDP_BIT", 0

str_dalu_id0:   byte "instid0(", 0
str_dalu_skip:  byte "instskip(", 0
str_dalu_id1:   byte "instid1(", 0
str_dalu_pipe:  byte " | ", 0
str_dalu_i1:    byte "VALU_DEP_1", 0
str_dalu_i2:    byte "VALU_DEP_2", 0
str_dalu_i3:    byte "VALU_DEP_3", 0
str_dalu_i4:    byte "VALU_DEP_4", 0
str_dalu_i5:    byte "TRANS32_DEP_1", 0
str_dalu_i6:    byte "TRANS32_DEP_2", 0
str_dalu_i7:    byte "TRANS32_DEP_3", 0
str_dalu_i8:    byte "FMA_ACCUM_CYCLE_1", 0
str_dalu_i9:    byte "SALU_CYCLE_1", 0
str_dalu_i10:   byte "SALU_CYCLE_2", 0
str_dalu_i11:   byte "SALU_CYCLE_3", 0
str_dalu_s1:    byte "NEXT", 0
str_dalu_s2:    byte "SKIP_1", 0
str_dalu_s3:    byte "SKIP_2", 0
str_dalu_s4:    byte "SKIP_3", 0
str_dalu_s5:    byte "SKIP_4", 0

str_smsg_pre:   byte "sendmsg(", 0
str_smsg_00:    byte ", 0, 0)", 0
str_smsg_int:   byte "MSG_INTERRUPT)", 0
str_smsg_hs:    byte "MSG_HS_TESSFACTOR)", 0
str_smsg_deall: byte "MSG_DEALLOC_VGPRS)", 0
str_smsg_save:  byte "MSG_SAVEWAVE)", 0
str_smsg_stall: byte "MSG_STALL_WAVE_GEN)", 0
str_smsg_halt:  byte "MSG_HALT_WAVES)", 0
str_smsg_ord:   byte "MSG_ORDERED_PS_DONE)", 0
str_smsg_early: byte "MSG_EARLY_PRIM_DEALLOC)", 0
str_smsg_gsal:  byte "MSG_GS_ALLOC_REQ)", 0
str_smsg_db:    byte "MSG_GET_DOORBELL)", 0
str_smsg_r128:  byte "MSG_RTN_GET_DOORBELL)", 0
str_smsg_r129:  byte "MSG_RTN_GET_DDID)", 0
str_smsg_r130:  byte "MSG_RTN_GET_TMA)", 0
str_smsg_r131:  byte "MSG_RTN_GET_REALTIME)", 0
str_smsg_r132:  byte "MSG_RTN_SAVE_WAVE)", 0
str_smsg_r133:  byte "MSG_RTN_GET_TBA)", 0
str_smsg_gs:    byte "MSG_GS, ", 0
str_smsg_gsd:   byte "MSG_GS_DONE, ", 0
str_gs_nop:     byte "GS_OP_NOP", 0
str_gs_cut:     byte "GS_OP_CUT", 0
str_gs_emit:    byte "GS_OP_EMIT", 0
str_gs_ecut:    byte "GS_OP_EMIT_CUT", 0

str_wev_0:      byte "{ dont_wait_export_ready: 0 }", 0
str_wev_1:      byte "{ dont_wait_export_ready: 1 }", 0

str_sext_pre:   byte "sext(", 0
str_neg_pre:    byte "neg(", 0
str_opsel_pre:  byte " op_sel:[", 0
str_opsel_hi:   byte " op_sel_hi:[", 0
str_neg_lo:     byte " neg_lo:[", 0
str_neg_hi:     byte " neg_hi:[", 0
str_high:       byte " high", 0
str_lit_pre:    byte "lit(0x", 0
str_dc_hold:    byte "depctr_hold_cnt(", 0
str_dc_sasd:    byte "depctr_sa_sdst(", 0
str_dc_vavd:    byte "depctr_va_vdst(", 0
str_dc_vasd:    byte "depctr_va_sdst(", 0
str_dc_vass:    byte "depctr_va_ssrc(", 0
str_dc_vavc:    byte "depctr_va_vcc(", 0
str_dc_vmvs:    byte "depctr_vm_vsrc(", 0
str_row_shl:    byte " row_shl:", 0
str_row_shr:    byte " row_shr:", 0
str_row_ror:    byte " row_ror:", 0
str_row_mir:    byte " row_mirror", 0
str_row_hmir:   byte " row_half_mirror", 0
str_row_share:  byte " row_share:", 0
str_row_xmask:  byte " row_xmask:", 0

str_chans:      byte "xyzw"
str_hex_dig:    byte "0123456789abcdef"

// ============================================================================
// Buffer Writer Helpers (rdi=buf, rsi=cap, rdx=pos)
// ============================================================================

end

region text
    align 16

// rdna_fmt_ch(rdi=buf, rsi=cap, rdx=pos, cl=char) -> rdx=new_pos
rdna_fmt_ch:
    lea rax, [rdx + 1]
    cmp rax, rsi
    jae .skip
    mov byte [rdi + rdx], cl
    mov rdx, rax
.skip:
    ret

// rdna_fmt_str(rdi=buf, rsi=cap, rdx=pos, rcx=cstr) -> rdx=new_pos
rdna_fmt_str:
.lp:
    movzx eax, byte [rcx]
    test al, al
    jz .done
    lea r8, [rdx + 1]
    cmp r8, rsi
    jae .done
    mov byte [rdi + rdx], al
    mov rdx, r8
    inc rcx
    jmp .lp
.done:
    ret

// rdna_fmt_u64_dec(rdi=buf, rsi=cap, rdx=pos, rcx=val) -> rdx=new_pos
rdna_fmt_u64_dec:
    sub rsp, 40
    mov rax, rcx
    lea r8, [rsp + 32]
    xor r9d, r9d
    mov r10d, 10
    test rax, rax
    jnz .div_lp
    dec r8
    mov byte [r8], '0'
    mov r9d, 1
    jmp .emit_lp
.div_lp:
    test rax, rax
    jz .emit_lp
    push rdx
    xor edx, edx
    div r10
    add dl, '0'
    dec r8
    mov byte [r8], dl
    pop rdx
    inc r9d
    jmp .div_lp
.emit_lp:
    test r9d, r9d
    jz .done
    movzx eax, byte [r8]
    inc r8
    dec r9d
    lea rcx, [rdx + 1]
    cmp rcx, rsi
    jae .emit_lp
    mov byte [rdi + rdx], al
    mov rdx, rcx
    jmp .emit_lp
.done:
    add rsp, 40
    ret

// rdna_fmt_i64_dec(rdi=buf, rsi=cap, rdx=pos, rcx=sval) -> rdx=new_pos
rdna_fmt_i64_dec:
    test rcx, rcx
    jns .pos
    push rcx
    mov cl, '-'
    call rdna_fmt_ch
    pop rcx
    neg rcx
.pos:
    call rdna_fmt_u64_dec
    ret

// rdna_fmt_hex(rdi=buf, rsi=cap, rdx=pos, rcx=val) -> rdx=new_pos
rdna_fmt_hex:
    sub rsp, 40
    mov rax, rcx
    lea r8, [rsp + 32]
    xor r9d, r9d
    lea r10, [rel str_hex_dig]
    test rax, rax
    jnz .hex_lp
    dec r8
    mov byte [r8], '0'
    mov r9d, 1
    jmp .emit_lp
.hex_lp:
    test rax, rax
    jz .emit_lp
    mov rcx, rax
    and ecx, 0x0F
    movzx ecx, byte [r10 + rcx]
    dec r8
    mov byte [r8], cl
    shr rax, 4
    inc r9d
    jmp .hex_lp
.emit_lp:
    test r9d, r9d
    jz .done
    movzx eax, byte [r8]
    inc r8
    dec r9d
    lea rcx, [rdx + 1]
    cmp rcx, rsi
    jae .emit_lp
    mov byte [rdi + rdx], al
    mov rdx, rcx
    jmp .emit_lp
.done:
    add rsp, 40
    ret

// ============================================================================
// Operand Formatter: rdna_fmt_op(rdi=buf, rsi=cap, rdx=pos, rcx=RdnaOperand*, r8=RdnaInsn*) -> rdx
// ============================================================================
rdna_fmt_op:
    frame save rbx, r12, r13, r14 align 16
        mov r12, rcx                    // op*
        mov r13, r8                     // insn*
        movzx r14d, byte [r12 + rt.RdnaOperand.mods]

        // Leading sext / neg / abs (neg(imm) when RMOD_NEG set without RMOD_ABS on immediate/literal)
        test r14d, rt.RMOD_SEXT
        jz .no_sext
        lea rcx, [rel str_sext_pre]
        call rdna_fmt_str
.no_sext:
        test r14d, rt.RMOD_NEG
        jz .no_neg
        test r14d, rt.RMOD_ABS
        jnz .neg_dash
        movzx eax, byte [r12 + rt.RdnaOperand.kind]
        cmp eax, rt.ROP_IMM_INT
        je .neg_paren
        cmp eax, rt.ROP_IMM_FLOAT
        je .neg_paren
        cmp eax, rt.ROP_LITERAL
        jne .neg_dash
        // If literal will be wrapped as lit(0x...), LLVM prints -lit(0x...), not neg(lit(0x...))
        mov eax, dword [r12 + rt.RdnaOperand.imm]
        cmp eax, 64
        jbe .neg_dash
        cmp eax, 0xFFFFFFF0
        jae .neg_dash
        cmp eax, 0x3F000000
        je .neg_dash
        cmp eax, 0xBF000000
        je .neg_dash
        cmp eax, 0x3F800000
        je .neg_dash
        cmp eax, 0xBF800000
        je .neg_dash
        cmp eax, 0x40000000
        je .neg_dash
        cmp eax, 0xC0000000
        je .neg_dash
        cmp eax, 0x40800000
        je .neg_dash
        cmp eax, 0xC0800000
        je .neg_dash
        cmp eax, 0x3E22F983
        je .neg_dash
        jmp .neg_paren
.neg_dash:
        mov cl, '-'
        call rdna_fmt_ch
        jmp .no_neg
.neg_paren:
        lea rcx, [rel str_neg_pre]
        call rdna_fmt_str
        or r14d, 0x80                   // marker to emit closing ')' at .op_end
.no_neg:
        test r14d, rt.RMOD_ABS
        jz .no_abs1
        mov cl, '|'
        call rdna_fmt_ch
.no_abs1:

        movzx eax, byte [r12 + rt.RdnaOperand.kind]
        cmp eax, rt.ROP_SGPR
        je .f_sgpr
        cmp eax, rt.ROP_VGPR
        je .f_vgpr
        cmp eax, rt.ROP_SPECIAL
        je .f_special
        cmp eax, rt.ROP_IMM_INT
        je .f_imm_int
        cmp eax, rt.ROP_IMM_FLOAT
        je .f_imm_fp
        cmp eax, rt.ROP_LITERAL
        je .f_lit
        cmp eax, rt.ROP_OFF
        je .f_off
        cmp eax, rt.ROP_ATTR
        je .f_attr
        cmp eax, rt.ROP_REL
        je .f_rel
        cmp eax, rt.ROP_SIMM
        je .f_simm
        cmp eax, rt.ROP_EXP_TGT
        je .f_exp_tgt
        jmp .op_end

.f_sgpr:
        // Check SGPR wrap into vcc_lo/vcc_hi (e.g. s104 count=4 -> [s104,s105,vcc_lo,vcc_hi])
        movzx ebx, byte [r12 + rt.RdnaOperand.count]
        movzx ecx, word [r12 + rt.RdnaOperand.reg_id]
        lea eax, [ecx + ebx]
        cmp eax, 106
        ja .f_sgpr_wrap
        mov cl, 's'
        call rdna_fmt_ch
        jmp .f_reg_body
.f_sgpr_wrap:
        mov cl, '['
        call rdna_fmt_ch
        movzx r14d, word [r12 + rt.RdnaOperand.reg_id]
        xor ebx, ebx
.f_sw_lp:
        movzx eax, byte [r12 + rt.RdnaOperand.count]
        cmp ebx, eax
        jae .f_sw_end
        test ebx, ebx
        jz .f_sw_nc
        mov cl, ','
        call rdna_fmt_ch
.f_sw_nc:
        lea ecx, [r14d + ebx]
        cmp ecx, 106
        je .f_sw_vlo
        cmp ecx, 107
        je .f_sw_vhi
        push rcx
        mov cl, 's'
        call rdna_fmt_ch
        pop rcx
        call rdna_fmt_u64_dec
        jmp .f_sw_nx
.f_sw_vlo:
        lea rcx, [rel str_vcc_lo]
        call rdna_fmt_str
        jmp .f_sw_nx
.f_sw_vhi:
        lea rcx, [rel str_vcc_hi]
        call rdna_fmt_str
.f_sw_nx:
        inc ebx
        jmp .f_sw_lp
.f_sw_end:
        mov cl, ']'
        call rdna_fmt_ch
        movzx r14d, byte [r12 + rt.RdnaOperand.mods]
        jmp .op_end
.f_vgpr:
        mov cl, 'v'
        call rdna_fmt_ch
        // Check GFX11 True16 .l/.h (indicated by RMOD_LO16 / RMOD_HI16 in r14d)
        test r14d, rt.RMOD_LO16 | rt.RMOD_HI16
        jz .f_reg_body
        movzx ecx, word [r12 + rt.RdnaOperand.reg_id]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOPC
        ja .f_t16_nomask
        and ecx, 0x7F
.f_t16_nomask:
        call rdna_fmt_u64_dec
        mov cl, '.'
        call rdna_fmt_ch
        mov cl, 'l'
        test r14d, rt.RMOD_HI16
        jz .f_t16_ch
        mov cl, 'h'
.f_t16_ch:
        call rdna_fmt_ch
        jmp .op_end
.f_reg_body:
        movzx ebx, byte [r12 + rt.RdnaOperand.count]
        movzx ecx, word [r12 + rt.RdnaOperand.reg_id]
        cmp ebx, 1
        jbe .f_reg_single
        push rcx
        mov cl, '['
        call rdna_fmt_ch
        pop rcx
        push rcx
        call rdna_fmt_u64_dec
        mov cl, ':'
        call rdna_fmt_ch
        pop rcx
        add ecx, ebx
        dec ecx
        call rdna_fmt_u64_dec
        mov cl, ']'
        call rdna_fmt_ch
        jmp .op_end
.f_reg_single:
        call rdna_fmt_u64_dec
        jmp .op_end

.f_special:
        movzx eax, byte [r12 + rt.RdnaOperand.reg_class]
        movzx ebx, word [r12 + rt.RdnaOperand.reg_id]
        cmp eax, rt.RRC_VCC
        je .sp_vcc
        cmp eax, rt.RRC_EXEC
        je .sp_exec
        cmp eax, rt.RRC_M0
        je .sp_m0
        cmp eax, rt.RRC_NULL
        je .sp_null
        cmp eax, rt.RRC_TTMP
        je .sp_ttmp
        // Other special IDs
        cmp ebx, 253
        je .sp_scc
        cmp ebx, 251
        je .sp_vccz
        cmp ebx, 252
        je .sp_execz
        cmp ebx, 254
        je .sp_lds
        cmp ebx, 230
        je .sp_fsb_lo
        cmp ebx, 231
        je .sp_fsb_hi
        cmp ebx, 235
        je .sp_shb
        cmp ebx, 236
        je .sp_shl
        cmp ebx, 237
        je .sp_prb
        cmp ebx, 238
        je .sp_prl
        cmp ebx, 239
        je .sp_pops
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_hex
        jmp .op_end
.sp_vcc:
        cmp byte [r12 + rt.RdnaOperand.count], 2
        jae .sp_vcc64
        cmp ebx, 107
        je .sp_vcchi
        lea rcx, [rel str_vcc_lo]
        call rdna_fmt_str
        jmp .op_end
.sp_vcchi:
        lea rcx, [rel str_vcc_hi]
        call rdna_fmt_str
        jmp .op_end
.sp_vcc64:
        lea rcx, [rel str_vcc]
        call rdna_fmt_str
        jmp .op_end
.sp_exec:
        cmp byte [r12 + rt.RdnaOperand.count], 2
        jae .sp_exec64
        cmp ebx, 127
        je .sp_exechi
        lea rcx, [rel str_exec_lo]
        call rdna_fmt_str
        jmp .op_end
.sp_exechi:
        lea rcx, [rel str_exec_hi]
        call rdna_fmt_str
        jmp .op_end
.sp_exec64:
        lea rcx, [rel str_exec]
        call rdna_fmt_str
        jmp .op_end
.sp_m0:
        lea rcx, [rel str_m0]
        call rdna_fmt_str
        jmp .op_end
.sp_null:
        lea rcx, [rel str_null]
        call rdna_fmt_str
        jmp .op_end
.sp_ttmp:
        lea rcx, [rel str_ttmp]
        call rdna_fmt_str
        sub ebx, 108
        movzx eax, byte [r12 + rt.RdnaOperand.count]
        cmp eax, 1
        jbe .sp_ttmp_1
        push rax
        mov cl, '['
        call rdna_fmt_ch
        mov ecx, ebx
        call rdna_fmt_u64_dec
        mov cl, ':'
        call rdna_fmt_ch
        pop rax
        lea ecx, [ebx + eax - 1]
        call rdna_fmt_u64_dec
        mov cl, ']'
        call rdna_fmt_ch
        jmp .op_end
.sp_ttmp_1:
        mov ecx, ebx
        call rdna_fmt_u64_dec
        jmp .op_end
.sp_scc:
        lea rcx, [rel str_scc]
        call rdna_fmt_str
        jmp .op_end
.sp_vccz:
        lea rcx, [rel str_vccz]
        call rdna_fmt_str
        jmp .op_end
.sp_execz:
        lea rcx, [rel str_execz]
        call rdna_fmt_str
        jmp .op_end
.sp_lds:
        lea rcx, [rel str_lds_dir]
        call rdna_fmt_str
        jmp .op_end
.sp_fsb_lo:
        lea rcx, [rel str_fsb_lo]
        call rdna_fmt_str
        jmp .op_end
.sp_fsb_hi:
        lea rcx, [rel str_fsb_hi]
        call rdna_fmt_str
        jmp .op_end
.sp_shb:
        lea rcx, [rel str_sh_base]
        call rdna_fmt_str
        jmp .op_end
.sp_shl:
        lea rcx, [rel str_sh_lim]
        call rdna_fmt_str
        jmp .op_end
.sp_prb:
        lea rcx, [rel str_pr_base]
        call rdna_fmt_str
        jmp .op_end
.sp_prl:
        lea rcx, [rel str_pr_lim]
        call rdna_fmt_str
        jmp .op_end
.sp_pops:
        lea rcx, [rel str_pops]
        call rdna_fmt_str
        jmp .op_end

.f_imm_int:
        mov rcx, qword [r12 + rt.RdnaOperand.imm]
        // SMEM offsets (op2) print signed hex (-0x... / 0x...); s_atc_probe* op0 prints decimal for 0..64, hex for >64
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SMEM
        jne .f_imm_dec
        lea rax, [r13 + rt.RdnaInsn.ops]
        cmp r12, rax
        jne .f_smem_off_hex
        cmp rcx, 64
        ja .f_lit_val
        jmp .f_imm_dec
.f_smem_off_hex:
        test rcx, rcx
        jns .f_lit_val
        mov rbx, rcx
        neg rbx
        mov cl, '-'
        call rdna_fmt_ch
        mov rcx, rbx
        jmp .f_lit_val
.f_imm_dec:
        call rdna_fmt_i64_dec
        jmp .op_end

.f_imm_fp:
        movzx eax, word [r12 + rt.RdnaOperand.reg_id]
        sub eax, 240
        lea rcx, [rel str_fp_05]
        cmp eax, 0
        je .fp_go
        lea rcx, [rel str_fp_n05]
        cmp eax, 1
        je .fp_go
        lea rcx, [rel str_fp_10]
        cmp eax, 2
        je .fp_go
        lea rcx, [rel str_fp_n10]
        cmp eax, 3
        je .fp_go
        lea rcx, [rel str_fp_20]
        cmp eax, 4
        je .fp_go
        lea rcx, [rel str_fp_n20]
        cmp eax, 5
        je .fp_go
        lea rcx, [rel str_fp_40]
        cmp eax, 6
        je .fp_go
        lea rcx, [rel str_fp_n40]
        cmp eax, 7
        je .fp_go
        lea rcx, [rel str_fp_inv2pi]
        cmp byte [r12 + rt.RdnaOperand.count], 2
        jb .fp_go
        lea rcx, [rel str_fp_inv2pi64]
.fp_go:
        call rdna_fmt_str
        jmp .op_end

.f_lit:
        mov rcx, qword [r12 + rt.RdnaOperand.imm]
        // In VOP3/VOP3P/VOPD/MUBUF/MTBUF: 32-bit literals matching inline consts print as lit(0x...)
        // Exceptions: 64-bit operands (width==64), packed f16 VOP3P (v_pk_fma_f16 etc.), VOPD dot2acc_f32_*
        cmp byte [r12 + rt.RdnaOperand.width], 64
        je .f_lit_val
        movzx eax, byte [r13 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_VOP3
        je .f_lit_chk_inl
        cmp eax, rt.RENC_MUBUF
        je .f_lit_chk_inl
        cmp eax, rt.RENC_MTBUF
        je .f_lit_chk_inl
        cmp eax, rt.RENC_VOP3P
        je .f_lit_v3p
        cmp eax, rt.RENC_VOPD
        jne .f_lit_val
        // VOPD: skip lit() on dot2acc_f32_f16/bf16 (mnem 0x6f8/0x6f9); when BOTH OpX & OpY are fmamk/fmaak (shape>=4), print inline const
        lea rax, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*4]
        cmp r12, rax
        je .f_lit_vopdy
        cmp word [r13 + rt.RdnaInsn.mnemonic], 0x6F8
        je .f_lit_val
        cmp word [r13 + rt.RdnaInsn.mnemonic], 0x6F9
        je .f_lit_val
        jmp .f_lit_vopd_both
.f_lit_vopdy:
        cmp word [r13 + rt.RdnaInsn.mnemonic2], 0x6F8
        je .f_lit_val
        cmp word [r13 + rt.RdnaInsn.mnemonic2], 0x6F9
        je .f_lit_val
.f_lit_vopd_both:
        mov eax, dword [r13 + rt.RdnaInsn.mod_extra]
        mov r8d, eax
        and eax, 0xFF
        cmp eax, 4
        jb .f_lit_chk_inl
        shr r8d, 8
        and r8d, 0xFF
        cmp r8d, 4
        jb .f_lit_chk_inl
.f_lit_vopd_inl:
        cmp ecx, 64
        jbe .f_imm_dec
        cmp ecx, 0xFFFFFFF0
        jae .f_vopd_ineg
        lea rax, [rel str_fp_05]
        cmp ecx, 0x3F000000
        je .f_vopd_fp
        lea rax, [rel str_fp_n05]
        cmp ecx, 0xBF000000
        je .f_vopd_fp
        lea rax, [rel str_fp_10]
        cmp ecx, 0x3F800000
        je .f_vopd_fp
        lea rax, [rel str_fp_n10]
        cmp ecx, 0xBF800000
        je .f_vopd_fp
        lea rax, [rel str_fp_20]
        cmp ecx, 0x40000000
        je .f_vopd_fp
        lea rax, [rel str_fp_n20]
        cmp ecx, 0xC0000000
        je .f_vopd_fp
        lea rax, [rel str_fp_40]
        cmp ecx, 0x40800000
        je .f_vopd_fp
        lea rax, [rel str_fp_n40]
        cmp ecx, 0xC0800000
        je .f_vopd_fp
        lea rax, [rel str_fp_inv2pi]
        cmp ecx, 0x3E22F983
        je .f_vopd_fp
        jmp .f_lit_val
.f_vopd_ineg:
        movsxd rcx, ecx
        call rdna_fmt_i64_dec
        jmp .op_end
.f_vopd_fp:
        mov rcx, rax
        call rdna_fmt_str
        jmp .op_end
.f_lit_v3p:
        // Packed f16 VOP3P ops (ops 0x0e..0x12) do not wrap f32 inline constants in lit()
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x0E
        jb .f_lit_chk_inl
        cmp eax, 0x12
        jbe .f_lit_val
.f_lit_chk_inl:
        cmp ecx, 64
        jbe .f_lit_wrap
        cmp ecx, 0xFFFFFFF0
        jae .f_lit_wrap
        cmp ecx, 0x3F000000
        je .f_lit_wrap
        cmp ecx, 0xBF000000
        je .f_lit_wrap
        cmp ecx, 0x3F800000
        je .f_lit_wrap
        cmp ecx, 0xBF800000
        je .f_lit_wrap
        cmp ecx, 0x40000000
        je .f_lit_wrap
        cmp ecx, 0xC0000000
        je .f_lit_wrap
        cmp ecx, 0x40800000
        je .f_lit_wrap
        cmp ecx, 0xC0800000
        je .f_lit_wrap
        cmp ecx, 0x3E22F983
        jne .f_lit_val
.f_lit_wrap:
        mov rbx, rcx
        lea rcx, [rel str_lit_pre]
        call rdna_fmt_str
        mov rcx, rbx
        call rdna_fmt_hex
        mov cl, ')'
        call rdna_fmt_ch
        jmp .op_end
        cmp byte [r12 + rt.RdnaOperand.flags], 1
        jne .f_lit_val
        push rcx
        lea rcx, [rel str_lit_open]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_hex
        mov cl, ')'
        call rdna_fmt_ch
        jmp .op_end
.f_lit_val:
        push rcx
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_hex
        jmp .op_end

.f_off:
        lea rcx, [rel str_off]
        call rdna_fmt_str
        jmp .op_end

.f_attr:
        lea rcx, [rel str_attr]
        call rdna_fmt_str
        movzx ecx, word [r12 + rt.RdnaOperand.reg_id]
        call rdna_fmt_u64_dec
        mov cl, '.'
        call rdna_fmt_ch
        movzx eax, byte [r12 + rt.RdnaOperand.flags]
        and eax, 3
        lea rcx, [rel str_chans]
        mov cl, byte [rcx + rax]
        call rdna_fmt_ch
        jmp .op_end

.f_rel:
        movzx rcx, word [r12 + rt.RdnaOperand.imm]
        call rdna_fmt_u64_dec
        jmp .op_end

.f_simm:
        movzx eax, byte [r12 + rt.RdnaOperand.flags]
        cmp eax, 1                      // always decimal (s_endpgm imm, s_call_b64, s_subvector_loop_*, s_waitcnt_vscnt)
        je .f_simm_dec
        cmp eax, 2                      // hwreg(id, offset, size)
        je .f_simm_hwreg
        cmp eax, 3                      // v_interp_mov_f32_e32 param
        je .f_simm_iparam
        cmp eax, 4                      // 0..64 decimal, >64 hex (s_nop, s_trap, s_sleep, etc.)
        je .f_simm_dec64
        cmp eax, 5                      // sendmsg(...) or decimal
        je .f_simm_sendmsg
        cmp eax, 6                      // s_version
        je .f_simm_version
        cmp eax, 7                      // s_delay_alu
        je .f_simm_delay_alu
        cmp eax, 8                      // s_waitcnt_depctr
        je .f_simm_depctr
        cmp eax, 9                      // s_wait_event
        je .f_simm_wait_event
        mov rcx, qword [r12 + rt.RdnaOperand.imm]
        jmp .f_lit_val
.f_simm_dec64:
        mov rcx, qword [r12 + rt.RdnaOperand.imm]
        cmp rcx, 64
        ja .f_lit_val
        call rdna_fmt_u64_dec
        jmp .op_end
.f_simm_dec:
        mov rcx, qword [r12 + rt.RdnaOperand.imm]
        call rdna_fmt_u64_dec
        jmp .f_simm_clr_end
.f_simm_wait_event:
        mov rcx, qword [r12 + rt.RdnaOperand.imm]
        cmp rcx, 0
        je .f_wev_0
        cmp rcx, 1
        je .f_wev_1
        jmp .f_lit_val
.f_wev_0:
        lea rcx, [rel str_wev_0]
        call rdna_fmt_str
        jmp .op_end
.f_wev_1:
        lea rcx, [rel str_wev_1]
        call rdna_fmt_str
        jmp .op_end
.f_simm_depctr:
        // s_waitcnt_depctr: bits[6:5] must be 0 and simm != 0xff9f, else print 0xXXXX
        mov rbx, qword [r12 + rt.RdnaOperand.imm]
        test ebx, 0x0060
        jnz .f_dc_hex
        cmp ebx, 0xFF9F
        je .f_dc_hex
        xor r14d, r14d                  // emitted_any
        // 1. depctr_hold_cnt: bit 7 (default 1)
        test ebx, 0x0080
        jnz .f_dc_sasd
        lea rcx, [rel str_dc_hold]
        call rdna_fmt_str
        mov cl, '0'
        call rdna_fmt_ch
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dc_sasd:
        // 2. depctr_sa_sdst: bit 0 (default 1)
        test ebx, 0x0001
        jnz .f_dc_vavd
        test r14d, r14d
        jz .f_dc_sasd_ns
        mov cl, ' '
        call rdna_fmt_ch
.f_dc_sasd_ns:
        lea rcx, [rel str_dc_sasd]
        call rdna_fmt_str
        mov cl, '0'
        call rdna_fmt_ch
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dc_vavd:
        // 3. depctr_va_vdst: bits 15:12 (default 15)
        mov eax, ebx
        shr eax, 12
        and eax, 0x0F
        cmp eax, 15
        je .f_dc_vasd
        test r14d, r14d
        jz .f_dc_vavd_ns
        mov cl, ' '
        call rdna_fmt_ch
.f_dc_vavd_ns:
        lea rcx, [rel str_dc_vavd]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 12
        and ecx, 0x0F
        call rdna_fmt_u64_dec
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dc_vasd:
        // 4. depctr_va_sdst: bits 11:9 (default 7)
        mov eax, ebx
        shr eax, 9
        and eax, 7
        cmp eax, 7
        je .f_dc_vass
        test r14d, r14d
        jz .f_dc_vasd_ns
        mov cl, ' '
        call rdna_fmt_ch
.f_dc_vasd_ns:
        lea rcx, [rel str_dc_vasd]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 9
        and ecx, 7
        call rdna_fmt_u64_dec
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dc_vass:
        // 5. depctr_va_ssrc: bit 8 (default 1)
        test ebx, 0x0100
        jnz .f_dc_vavc
        test r14d, r14d
        jz .f_dc_vass_ns
        mov cl, ' '
        call rdna_fmt_ch
.f_dc_vass_ns:
        lea rcx, [rel str_dc_vass]
        call rdna_fmt_str
        mov cl, '0'
        call rdna_fmt_ch
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dc_vavc:
        // 6. depctr_va_vcc: bit 1 (default 1)
        test ebx, 0x0002
        jnz .f_dc_vmvs
        test r14d, r14d
        jz .f_dc_vavc_ns
        mov cl, ' '
        call rdna_fmt_ch
.f_dc_vavc_ns:
        lea rcx, [rel str_dc_vavc]
        call rdna_fmt_str
        mov cl, '0'
        call rdna_fmt_ch
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dc_vmvs:
        // 7. depctr_vm_vsrc: bits 4:2 (default 7)
        mov eax, ebx
        shr eax, 2
        and eax, 7
        cmp eax, 7
        je .f_simm_clr_end
        test r14d, r14d
        jz .f_dc_vmvs_ns
        mov cl, ' '
        call rdna_fmt_ch
.f_dc_vmvs_ns:
        lea rcx, [rel str_dc_vmvs]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 2
        and ecx, 7
        call rdna_fmt_u64_dec
        mov cl, ')'
        call rdna_fmt_ch
        jmp .f_simm_clr_end
.f_dc_hex:
        mov rcx, rbx
        jmp .f_lit_val
.f_simm_version:
        // s_version: bits[12:8] must be 0 else hex; bits[7:0]=ver (0->UC_VERSION_GFX7), bits[15:13]=MDP|W32|W64
        mov rbx, qword [r12 + rt.RdnaOperand.imm]
        test ebx, 0x1F00
        jz .f_ver_sym
        mov rcx, rbx
        jmp .f_lit_val
.f_ver_sym:
        // Count flags in bits[15:13] into r14d (0..3)
        mov eax, ebx
        shr eax, 13
        and eax, 7
        popcnt r14d, eax
        // Emit (r14d - 1) leading '(' if r14d >= 2
        cmp r14d, 2
        jb .f_ver_base
        mov cl, '('
        call rdna_fmt_ch
        cmp r14d, 3
        jb .f_ver_base
        mov cl, '('
        call rdna_fmt_ch
.f_ver_base:
        mov eax, ebx
        and eax, 0xFF
        test eax, eax
        jnz .f_ver_num
        lea rcx, [rel str_ver_gfx7]
        call rdna_fmt_str
        jmp .f_ver_fl
.f_ver_num:
        mov ecx, eax
        call rdna_fmt_u64_dec
.f_ver_fl:
        // Emit flags in order: W64 (0x2000), W32 (0x4000), MDP (0x8000); close ')' after 1st/2nd flag if needed
        xor r14d, r14d                  // emitted_count
        test ebx, 0x2000
        jz .f_ver_w32
        lea rcx, [rel str_ver_w64]
        call rdna_fmt_str
        inc r14d
.f_ver_w32:
        test ebx, 0x4000
        jz .f_ver_mdp
        test r14d, r14d
        jz .f_ver_w32_no_cl
        mov cl, ')'
        call rdna_fmt_ch
.f_ver_w32_no_cl:
        lea rcx, [rel str_ver_w32]
        call rdna_fmt_str
        inc r14d
.f_ver_mdp:
        test ebx, 0x8000
        jz .f_simm_clr_end
        test r14d, r14d
        jz .f_ver_mdp_emit
        mov cl, ')'
        call rdna_fmt_ch
.f_ver_mdp_emit:
        lea rcx, [rel str_ver_mdp]
        call rdna_fmt_str
.f_simm_clr_end:
        xor r14d, r14d
        jmp .op_end

.f_simm_delay_alu:
        // GFX11 s_delay_alu: simm[3:0]=instid0, simm[6:4]=instskip, simm[10:7]=instid1
        mov rbx, qword [r12 + rt.RdnaOperand.imm]
        and ebx, 0x7FF
        test ebx, ebx
        jnz .f_dalu_nz
        mov cl, '0'
        call rdna_fmt_ch
        jmp .op_end
.f_dalu_nz:
        xor r14d, r14d                  // any_emitted flag
        mov eax, ebx
        and eax, 0x0F
        test eax, eax
        jz .f_dalu_skip
        lea rcx, [rel str_dalu_id0]
        call rdna_fmt_str
        mov eax, ebx
        and eax, 0x0F
        jmp .f_dalu_id0_sel
.f_dalu_id0_ret:
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dalu_skip:
        mov eax, ebx
        shr eax, 4
        and eax, 7
        test eax, eax
        jz .f_dalu_id1
        test r14d, r14d
        jz .f_dalu_sk_np
        lea rcx, [rel str_dalu_pipe]
        call rdna_fmt_str
.f_dalu_sk_np:
        lea rcx, [rel str_dalu_skip]
        call rdna_fmt_str
        mov eax, ebx
        shr eax, 4
        and eax, 7
        lea rcx, [rel str_dalu_s1]
        cmp eax, 1
        je .f_dalu_sk_emit
        lea rcx, [rel str_dalu_s2]
        cmp eax, 2
        je .f_dalu_sk_emit
        lea rcx, [rel str_dalu_s3]
        cmp eax, 3
        je .f_dalu_sk_emit
        lea rcx, [rel str_dalu_s4]
        cmp eax, 4
        je .f_dalu_sk_emit
        lea rcx, [rel str_dalu_s5]
        cmp eax, 5
        jne .f_dalu_sk_cl
.f_dalu_sk_emit:
        call rdna_fmt_str
.f_dalu_sk_cl:
        mov cl, ')'
        call rdna_fmt_ch
        mov r14d, 1
.f_dalu_id1:
        mov eax, ebx
        shr eax, 7
        and eax, 0x0F
        test eax, eax
        jz .f_simm_clr_end
        test r14d, r14d
        jz .f_dalu_i1_np
        lea rcx, [rel str_dalu_pipe]
        call rdna_fmt_str
.f_dalu_i1_np:
        lea rcx, [rel str_dalu_id1]
        call rdna_fmt_str
        mov eax, ebx
        shr eax, 7
        and eax, 0x0F
        mov r14d, 2                     // marker: return to .f_dalu_id1_ret
.f_dalu_id0_sel:
        lea rcx, [rel str_dalu_i1]
        cmp eax, 1
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i2]
        cmp eax, 2
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i3]
        cmp eax, 3
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i4]
        cmp eax, 4
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i5]
        cmp eax, 5
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i6]
        cmp eax, 6
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i7]
        cmp eax, 7
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i8]
        cmp eax, 8
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i9]
        cmp eax, 9
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i10]
        cmp eax, 10
        je .f_dalu_id_emit
        lea rcx, [rel str_dalu_i11]
        cmp eax, 11
        jne .f_dalu_id_done
.f_dalu_id_emit:
        call rdna_fmt_str
.f_dalu_id_done:
        cmp r14d, 2
        jne .f_dalu_id0_ret
        mov cl, ')'
        call rdna_fmt_ch
        jmp .f_simm_clr_end

.f_simm_sendmsg:
        mov rbx, qword [r12 + rt.RdnaOperand.imm]
        cmp dword [r13 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .f_smsg11
        // GFX10: check id=imm[3:0], op=imm[6:4], stream=imm[9:8] (bits[15:10] ignored by LLVM)
        mov eax, ebx
        and eax, 0x0F
        // id == 2 (MSG_GS) or id == 3 (MSG_GS_DONE)
        cmp eax, 2
        je .f_smsg10_gs
        cmp eax, 3
        je .f_smsg10_gs
        // Non-GS: op and stream (bits 9:4) must be 0, else decimal
        test ebx, 0x3F0
        jnz .f_simm_dec
        lea rcx, [rel str_smsg_pre]
        call rdna_fmt_str
        mov eax, ebx
        and eax, 0x0F
        lea rcx, [rel str_smsg_int]
        cmp eax, 1
        je .f_smsg_str
        lea rcx, [rel str_smsg_save]
        cmp eax, 4
        je .f_smsg_str
        lea rcx, [rel str_smsg_stall]
        cmp eax, 5
        je .f_smsg_str
        lea rcx, [rel str_smsg_halt]
        cmp eax, 6
        je .f_smsg_str
        lea rcx, [rel str_smsg_ord]
        cmp eax, 7
        je .f_smsg_str
        lea rcx, [rel str_smsg_early]
        cmp eax, 8
        je .f_smsg_str
        lea rcx, [rel str_smsg_gsal]
        cmp eax, 9
        je .f_smsg_str
        lea rcx, [rel str_smsg_db]
        cmp eax, 10
        je .f_smsg_str
        mov ecx, eax
        call rdna_fmt_u64_dec
        lea rcx, [rel str_smsg_00]
        call rdna_fmt_str
        jmp .f_simm_clr_end
.f_smsg10_gs:
        // op = (ebx>>4)&7 (0..3), stream = (ebx>>8)&3; if op>3 or (id==2 && op==0) or (op==0 && stream!=0) -> dec
        mov r14d, ebx
        shr r14d, 4
        and r14d, 7
        cmp r14d, 3
        ja .f_simm_dec
        test r14d, r14d
        jnz .f_smsg10_gs_go
        cmp eax, 2
        je .f_smsg10_gs_num0
        test ebx, 0x300
        jnz .f_simm_dec
.f_smsg10_gs_go:
        mov r14d, eax
        lea rcx, [rel str_smsg_pre]
        call rdna_fmt_str
        lea rcx, [rel str_smsg_gs]
        cmp r14d, 2
        je .f_smsg10_gsp
        lea rcx, [rel str_smsg_gsd]
.f_smsg10_gsp:
        call rdna_fmt_str
        lea rcx, [rel str_gs_nop]
        cmp r14d, 0
        je .f_smsg10_gsop
        lea rcx, [rel str_gs_cut]
        cmp r14d, 1
        je .f_smsg10_gsop
        lea rcx, [rel str_gs_emit]
        cmp r14d, 2
        je .f_smsg10_gsop
        lea rcx, [rel str_gs_ecut]
.f_smsg10_gsop:
        call rdna_fmt_str
        test r14d, r14d
        jz .f_smsg10_gscl
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 3
        call rdna_fmt_u64_dec
.f_smsg10_gscl:
        mov cl, ')'
        call rdna_fmt_ch
        jmp .f_simm_clr_end
.f_smsg10_gs_num0:
        test ebx, 0x300
        jnz .f_simm_dec
        lea rcx, [rel str_smsg_pre]
        call rdna_fmt_str
        mov ecx, 2
        call rdna_fmt_u64_dec
        lea rcx, [rel str_smsg_00]
        call rdna_fmt_str
        jmp .op_end
.f_smsg11:
        // GFX11: if > 255 -> decimal; else sendmsg(NAME) or sendmsg(N, 0, 0)
        cmp ebx, 255
        ja .f_simm_dec
        lea rcx, [rel str_smsg_pre]
        call rdna_fmt_str
        lea rcx, [rel str_smsg_int]
        cmp ebx, 1
        je .f_smsg_str
        lea rcx, [rel str_smsg_hs]
        cmp ebx, 2
        je .f_smsg_str
        lea rcx, [rel str_smsg_deall]
        cmp ebx, 3
        je .f_smsg_str
        lea rcx, [rel str_smsg_stall]
        cmp ebx, 5
        je .f_smsg_str
        lea rcx, [rel str_smsg_halt]
        cmp ebx, 6
        je .f_smsg_str
        lea rcx, [rel str_smsg_gsal]
        cmp ebx, 9
        je .f_smsg_str
        lea rcx, [rel str_smsg_r128]
        cmp ebx, 128
        je .f_smsg_str
        lea rcx, [rel str_smsg_r129]
        cmp ebx, 129
        je .f_smsg_str
        lea rcx, [rel str_smsg_r130]
        cmp ebx, 130
        je .f_smsg_str
        lea rcx, [rel str_smsg_r131]
        cmp ebx, 131
        je .f_smsg_str
        lea rcx, [rel str_smsg_r132]
        cmp ebx, 132
        je .f_smsg_str
        lea rcx, [rel str_smsg_r133]
        cmp ebx, 133
        je .f_smsg_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        lea rcx, [rel str_smsg_00]
        call rdna_fmt_str
        jmp .op_end
.f_smsg_str:
        call rdna_fmt_str
        jmp .op_end
.f_simm_iparam:
        mov rbx, qword [r12 + rt.RdnaOperand.imm]
        lea rcx, [rel str_p10]
        cmp ebx, 0
        je .f_ip_str
        lea rcx, [rel str_p20]
        cmp ebx, 1
        je .f_ip_str
        lea rcx, [rel str_p0]
        cmp ebx, 2
        je .f_ip_str
        lea rcx, [rel str_inv_param]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        jmp .op_end
.f_ip_str:
        call rdna_fmt_str
        jmp .op_end
.f_simm_hwreg:
        mov rbx, qword [r12 + rt.RdnaOperand.imm]
        lea rcx, [rel str_hwreg]
        call rdna_fmt_str
        mov eax, ebx
        and eax, 0x3F                   // id = simm16[5:0]
        // Map known HW_REG_* names (GFX10 vs GFX11)
        lea rcx, [rel str_hwr_1]
        cmp eax, 1
        je .hwr_name
        lea rcx, [rel str_hwr_2]
        cmp eax, 2
        je .hwr_name
        lea rcx, [rel str_hwr_3]
        cmp eax, 3
        je .hwr_name
        lea rcx, [rel str_hwr_5]
        cmp eax, 5
        je .hwr_name
        lea rcx, [rel str_hwr_6]
        cmp eax, 6
        je .hwr_name
        lea rcx, [rel str_hwr_7]
        cmp eax, 7
        je .hwr_name
        lea rcx, [rel str_hwr_15]
        cmp eax, 15
        je .hwr_name
        lea rcx, [rel str_hwr_20]
        cmp eax, 20
        je .hwr_name
        lea rcx, [rel str_hwr_21]
        cmp eax, 21
        je .hwr_name
        lea rcx, [rel str_hwr_23]
        cmp eax, 23
        je .hwr_name
        lea rcx, [rel str_hwr_24]
        cmp eax, 24
        je .hwr_name
        lea rcx, [rel str_hwr_29]
        cmp eax, 29
        je .hwr_name
        cmp dword [r13 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .hwr_g11
        lea rcx, [rel str_hwr_16]
        cmp eax, 16
        je .hwr_name
        lea rcx, [rel str_hwr_17]
        cmp eax, 17
        je .hwr_name
        lea rcx, [rel str_hwr_18]
        cmp eax, 18
        je .hwr_name
        lea rcx, [rel str_hwr_19]
        cmp eax, 19
        je .hwr_name
        lea rcx, [rel str_hwr_25]
        cmp eax, 25
        je .hwr_name
        jmp .hwr_num
.hwr_g11:
        lea rcx, [rel str_hwr_18_11]
        cmp eax, 18
        je .hwr_name
        lea rcx, [rel str_hwr_19_11]
        cmp eax, 19
        je .hwr_name
        lea rcx, [rel str_hwr_27_11]
        cmp eax, 27
        je .hwr_name
.hwr_num:
        mov ecx, eax
        call rdna_fmt_u64_dec
        jmp .hwr_off
.hwr_name:
        call rdna_fmt_str
.hwr_off:
        // offset = (simm16 >> 6) & 0x1F, size = ((simm16 >> 11) & 0x1F) + 1
        // Omit ", 0, 32" when offset==0 && size==32
        mov eax, ebx
        shr eax, 6
        and eax, 0x1F
        mov ecx, ebx
        shr ecx, 11
        and ecx, 0x1F
        inc ecx
        test eax, eax
        jnz .hwr_emit_os
        cmp ecx, 32
        je .hwr_close
.hwr_emit_os:
        push rcx
        push rax
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_u64_dec
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_u64_dec
.hwr_close:
        mov cl, ')'
        call rdna_fmt_ch
        jmp .op_end

.f_exp_tgt:
        movzx ebx, word [r12 + rt.RdnaOperand.reg_id]
        cmp ebx, 8
        jb .exp_mrt
        cmp ebx, 8
        je .exp_mrtz
        cmp ebx, 9
        je .exp_chk_null
        cmp ebx, 12
        jb .exp_inv
        cmp ebx, 16
        jbe .exp_pos
        cmp ebx, 20
        je .exp_prim
        cmp dword [r13 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .exp_g11_tgt
        cmp ebx, 32
        jb .exp_inv
        cmp ebx, 63
        jbe .exp_param
        jmp .exp_inv
.exp_chk_null:
        cmp dword [r13 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .exp_inv
        jmp .exp_null
.exp_prim:
        lea rcx, [rel str_prim]
        call rdna_fmt_str
        jmp .op_end
.exp_g11_tgt:
        cmp ebx, 21
        je .exp_dsb
        cmp ebx, 22
        je .exp_dsb
.exp_inv:
        lea rcx, [rel str_inv_tgt]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        jmp .op_end
.exp_dsb:
        lea rcx, [rel str_dsb]
        call rdna_fmt_str
        lea ecx, [ebx - 21]
        call rdna_fmt_u64_dec
        jmp .op_end
.exp_mrt:
        lea rcx, [rel str_mrt]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        jmp .op_end
.exp_mrtz:
        lea rcx, [rel str_mrtz]
        call rdna_fmt_str
        jmp .op_end
.exp_null:
        lea rcx, [rel str_null]
        call rdna_fmt_str
        jmp .op_end
.exp_pos:
        lea rcx, [rel str_pos]
        call rdna_fmt_str
        lea ecx, [ebx - 12]
        call rdna_fmt_u64_dec
        jmp .op_end
.exp_param:
        lea rcx, [rel str_param]
        call rdna_fmt_str
        lea ecx, [ebx - 32]
        call rdna_fmt_u64_dec

.op_end:
        test r14d, rt.RMOD_ABS
        jz .chk_sext_end
        mov cl, '|'
        call rdna_fmt_ch
.chk_sext_end:
        test r14d, rt.RMOD_SEXT | 0x80
        jz .done
        mov cl, ')'
        call rdna_fmt_ch
.done:
    end
    ret

// rdna_fmt_sdwa_sel(rdi=buf, rsi=cap, rdx=pos, ecx=sel(0..7)) -> rdx
rdna_fmt_sdwa_sel:
    mov eax, ecx
    lea rcx, [rel str_sel_b0]
    test eax, eax
    jz .s_go
    lea rcx, [rel str_sel_b1]
    cmp eax, 1
    je .s_go
    lea rcx, [rel str_sel_b2]
    cmp eax, 2
    je .s_go
    lea rcx, [rel str_sel_b3]
    cmp eax, 3
    je .s_go
    lea rcx, [rel str_sel_w0]
    cmp eax, 4
    je .s_go
    lea rcx, [rel str_sel_w1]
    cmp eax, 5
    je .s_go
    lea rcx, [rel str_sel_dw]
.s_go:
    call rdna_fmt_str
    ret

// ============================================================================
// Main Formatter: rdna_format(rdi=RdnaInsn*, rsi=syntax, rdx=out_buf, rcx=out_cap) -> rax=len
// ============================================================================
rdna_format:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi                    // insn
        mov rdi, rdx                    // out_buf
        mov rsi, rcx                    // out_cap
        xor edx, edx                    // pos = 0

        test rdi, rdi
        jz .ret_zero
        test rsi, rsi
        jz .ret_zero

        test r12, r12
        jz .fmt_bad

        movzx eax, byte [r12 + rt.RdnaInsn.status]
        test eax, eax
        jnz .fmt_err

        // Special formatting for VOPD dual-issue
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOPD
        je .fmt_vopd

        // Mnemonic
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_EXP
        je .mnem_exp
        movzx eax, word [r12 + rt.RdnaInsn.mnemonic]
        lea r8, [rel rtbl.tbl_mnem_off]
        mov eax, dword [r8 + rax*4]
        lea rcx, [rel rtbl.tbl_mnem_pool]
        add rcx, rax
        call rdna_fmt_str
        // GFX10 MIMG g16 suffix (raw0[0]==1 and opcode!=0)
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_MIMG
        jne .chk_dpp_mnem
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .chk_dpp_mnem
        test dword [r12 + rt.RdnaInsn.raw0], 1
        jz .chk_dpp_mnem
        cmp word [r12 + rt.RdnaInsn.opcode], 0
        je .chk_dpp_mnem
        lea rcx, [rel str_suf_g16]
        call rdna_fmt_str
.chk_dpp_mnem:
        // If DPP16/DPP8 or SDWA on an _e32 mnemonic, replace trailing "_e32" with "_dpp" / "_sdwa";
        // Exception: GFX11 VOPC DPP8 omits "_dpp" (just strips "_e32")
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_DPP8 | rt.RIF_SDWA
        jz .after_mnem
        cmp rdx, 4
        jb .mnem_ext_suf
        cmp dword [rdi + rdx - 4], 0x3233655f   // "_e32" little-endian
        jne .mnem_ext_suf
        sub rdx, 4
.mnem_ext_suf:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jnz .mnem_sdwa
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jb .mnem_dpp
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOPC
        je .after_mnem
.mnem_dpp:
        // GFX11 VOP3-DPP: if mnemonic doesn't end in "_e64", append "_e64_dpp", else "_dpp"
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .mnem_dpp_std
        cmp rdx, 4
        jb .mnem_e64dpp
        cmp dword [rdi + rdx - 4], 0x3436655f   // "_e64" little-endian
        je .mnem_dpp_std
.mnem_e64dpp:
        lea rcx, [rel str_suf_e64dpp]
        call rdna_fmt_str
        jmp .after_mnem
.mnem_dpp_std:
        lea rcx, [rel str_suf_dpp]
        call rdna_fmt_str
        jmp .after_mnem
.mnem_sdwa:
        lea rcx, [rel str_suf_sdwa]
        call rdna_fmt_str
        jmp .after_mnem

.mnem_exp:
        lea rcx, [rel str_exp]
        call rdna_fmt_str

.after_mnem:
        // Special SOPP s_waitcnt formatting
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_SOPP
        jne .normal_ops
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_WAIT_OP
        jnz .fmt_sopp_waitcnt

.normal_ops:
        movzx r13d, byte [r12 + rt.RdnaInsn.op_count]
        test r13d, r13d
        jz .after_ops

        mov cl, ' '
        call rdna_fmt_ch

        xor ebx, ebx                    // i = 0
.op_lp:
        cmp ebx, r13d
        jae .after_ops
        test ebx, ebx
        jz .op_no_comma
        lea rcx, [rel str_comma]
        call rdna_fmt_str
.op_no_comma:
        // MIMG NSA op1: format coordinate list [vA, vB, ...] (last element may be v[X:Y] on GFX11 when count > 5)
        cmp ebx, 1
        jne .op_normal_ptr
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_MIMG
        jne .op_normal_ptr
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_NSA
        jnz .op_mimg_nsa
.op_normal_ptr:
        imul rax, rbx, rt.RdnaOperand.SIZE
        lea rcx, [r12 + rt.RdnaInsn.ops + rax]
        // Apply GFX11 True16 .l/.h flag if VOP1/VOP2/VOPC and mod_extra2 bit ebx is set
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jb .op_call
        movzx eax, byte [r12 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_VOP1
        jb .op_call
        cmp eax, rt.RENC_VOPC
        ja .op_call
        cmp byte [rcx + rt.RdnaOperand.kind], rt.ROP_VGPR
        jne .op_call
        mov r8, qword [r12 + rt.RdnaInsn.mod_extra2]
        // For v_fmamk_f16 (GFX11 VOP2 op 55, 4 ops with op2=literal), op3 (vsrc1) is True16
        mov r9d, ebx
        cmp ebx, 3
        jne .op_t16_bt
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP2
        jne .op_t16_bt
        cmp word [r12 + rt.RdnaInsn.opcode], 55
        jne .op_t16_bt
        or r8, 4
        mov r9d, 2
.op_t16_bt:
        bt r8, r9
        jnc .op_call
        and byte [rcx + rt.RdnaOperand.mods], ~(rt.RMOD_LO16 | rt.RMOD_HI16)
        test word [rcx + rt.RdnaOperand.reg_id], 0x80
        jnz .op_t16_h
        or byte [rcx + rt.RdnaOperand.mods], rt.RMOD_LO16
        jmp .op_call
.op_t16_h:
        or byte [rcx + rt.RdnaOperand.mods], rt.RMOD_HI16
.op_call:
        mov r8, r12
        call rdna_fmt_op
        inc ebx
        jmp .op_lp

.op_mimg_nsa:
        // r14d = total num_addr_dwords, r15d = max_slots (1 + 4*nsize), ebp = slot index k
        movzx r14d, byte [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE + rt.RdnaOperand.count]
        mov rax, qword [r12 + rt.RdnaInsn.mod_extra]
        shr eax, 12
        and eax, 3
        lea r15d, [eax*4 + 1]           // max_slots (5 for nsize=1, 9 for nsize=2, 13 for nsize=3)
        mov cl, '['
        call rdna_fmt_ch
        xor ebp, ebp
.nsa_lp:
        cmp ebp, r14d
        jae .nsa_done
        cmp ebp, r15d
        jae .nsa_done
        test ebp, ebp
        jz .nsa_no_comma
        lea rcx, [rel str_comma]
        call rdna_fmt_str
.nsa_no_comma:
        // Fetch vaddr[ebp]: 0->raw1[7:0], 1..4->raw2 bytes 0..3, 5..8->raw3 bytes 0..3, 9..12->raw4 bytes 0..3
        test ebp, ebp
        jnz .nsa_gt0
        movzx eax, byte [r12 + rt.RdnaInsn.raw1]
        jmp .nsa_got_reg
.nsa_gt0:
        lea ecx, [ebp - 1]
        cmp ecx, 4
        jb .nsa_r2
        cmp ecx, 8
        jb .nsa_r3
        sub ecx, 8
        movzx eax, byte [r12 + rt.RdnaInsn.raw4 + rcx]
        jmp .nsa_got_reg
.nsa_r2:
        movzx eax, byte [r12 + rt.RdnaInsn.raw2 + rcx]
        jmp .nsa_got_reg
.nsa_r3:
        sub ecx, 4
        movzx eax, byte [r12 + rt.RdnaInsn.raw3 + rcx]
.nsa_got_reg:
        // Check if this is the last slot (ebp == r15d - 1) and r14d > r15d -> range v[reg : reg + r14d - r15d]
        lea ecx, [ebp + 1]
        cmp ecx, r15d
        jne .nsa_single
        cmp r14d, r15d
        jbe .nsa_single
        push rax
        mov cl, 'v'
        call rdna_fmt_ch
        mov cl, '['
        call rdna_fmt_ch
        pop rax
        push rax
        mov ecx, eax
        call rdna_fmt_u64_dec
        mov cl, ':'
        call rdna_fmt_ch
        pop rax
        add eax, r14d
        sub eax, r15d
        mov ecx, eax
        call rdna_fmt_u64_dec
        mov cl, ']'
        call rdna_fmt_ch
        jmp .nsa_next
.nsa_single:
        push rax
        mov cl, 'v'
        call rdna_fmt_ch
        pop rcx
        call rdna_fmt_u64_dec
.nsa_next:
        inc ebp
        jmp .nsa_lp
.nsa_done:
        mov cl, ']'
        call rdna_fmt_ch
        inc ebx
        jmp .op_lp

.after_ops:
        // Encoding-specific trailing modifiers
        movzx eax, byte [r12 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_EXP
        je .mod_exp
        cmp eax, rt.RENC_LDSDIR
        je .mod_ldsdir
        cmp eax, rt.RENC_VINTERP
        je .mod_vinterp
        cmp eax, rt.RENC_MIMG
        je .mod_mimg
        cmp eax, rt.RENC_DS
        je .mod_ds
        cmp eax, rt.RENC_FLAT
        je .mod_flat
        cmp eax, rt.RENC_GLOBAL
        je .mod_flat
        cmp eax, rt.RENC_SCRATCH
        je .mod_flat
        cmp eax, rt.RENC_MUBUF
        je .mod_flat
        cmp eax, rt.RENC_MTBUF
        je .mod_flat
        cmp eax, rt.RENC_SMEM
        je .mod_smem
        jmp .mod_vop

.mod_exp:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_EXP_DONE
        jz .mexp_c
        lea rcx, [rel str_done]
        call rdna_fmt_str
.mexp_c:
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .mexp_row
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_EXP_COMPR
        jz .mexp_v
        lea rcx, [rel str_compr]
        call rdna_fmt_str
.mexp_v:
        test qword [r12 + rt.RdnaInsn.mod_extra], 0x1000
        jz .finish
        lea rcx, [rel str_vm]
        call rdna_fmt_str
        jmp .finish
.mexp_row:
        test qword [r12 + rt.RdnaInsn.mod_extra], 0x2000
        jz .finish
        lea rcx, [rel str_row_en]
        call rdna_fmt_str
        jmp .finish

.mod_ldsdir:
        lea rcx, [rel str_wait_vdst]
        call rdna_fmt_str
        mov rcx, qword [r12 + rt.RdnaInsn.mod_extra]
        call rdna_fmt_u64_dec
        jmp .finish

.mod_vinterp:
        // VINTERP: clamp, op_sel:[b11,b12,b13,b14] (if != 0), wait_exp:N
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
        jz .mvi_opsel
        lea rcx, [rel str_clamp]
        call rdna_fmt_str
.mvi_opsel:
        cmp word [r12 + rt.RdnaInsn.opcode], 2
        jb .mvi_wexp
        mov rbx, qword [r12 + rt.RdnaInsn.mod_extra]
        mov eax, ebx
        shr eax, 8
        and eax, 0x0F
        test eax, eax
        jz .mvi_wexp
        mov r14d, eax
        lea rcx, [rel str_opsel_pre]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 3
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ']'
        call rdna_fmt_ch
.mvi_wexp:
        lea rcx, [rel str_wait_exp]
        call rdna_fmt_str
        mov rcx, qword [r12 + rt.RdnaInsn.mod_extra]
        and ecx, 7
        call rdna_fmt_u64_dec
        jmp .finish

.mod_mimg:
        mov rbx, qword [r12 + rt.RdnaInsn.mod_extra]
        mov eax, ebx
        shr eax, 8
        and eax, 0x0F
        test eax, eax
        jz .mimg_dim
        push rax
        lea rcx, [rel str_dmask]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_hex
.mimg_dim:
        mov eax, ebx
        shr eax, 3
        and eax, 7
        lea rcx, [rel str_dim_0]
        cmp eax, 0
        je .mimg_dim_go
        lea rcx, [rel str_dim_1]
        cmp eax, 1
        je .mimg_dim_go
        lea rcx, [rel str_dim_2]
        cmp eax, 2
        je .mimg_dim_go
        lea rcx, [rel str_dim_3]
        cmp eax, 3
        je .mimg_dim_go
        lea rcx, [rel str_dim_4]
        cmp eax, 4
        je .mimg_dim_go
        lea rcx, [rel str_dim_5]
        cmp eax, 5
        je .mimg_dim_go
        lea rcx, [rel str_dim_6]
        cmp eax, 6
        je .mimg_dim_go
        lea rcx, [rel str_dim_7]
.mimg_dim_go:
        call rdna_fmt_str
        // MIMG trailing flags in LLVM order: unorm, glc, slc, dlc, r128, a16, tfe, lwe, d16
        mov ebx, dword [r12 + rt.RdnaInsn.raw0]
        mov r13d, dword [r12 + rt.RdnaInsn.raw1]
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .mi_fl11
        // GFX10: w0[12]=unorm, w0[13]=glc, w0[25]=slc, w0[7]=dlc, w0[15]=r128, w1[30]=a16, w0[16]=tfe, w0[17]=lwe, w1[31]=d16
        test ebx, 0x1000
        jz .mi10_glc
        lea rcx, [rel str_unorm]
        call rdna_fmt_str
.mi10_glc:
        test ebx, 0x2000
        jz .mi10_slc
        lea rcx, [rel str_glc]
        call rdna_fmt_str
.mi10_slc:
        test ebx, 0x02000000
        jz .mi10_dlc
        lea rcx, [rel str_slc]
        call rdna_fmt_str
.mi10_dlc:
        test ebx, 0x80
        jz .mi10_r128
        lea rcx, [rel str_dlc]
        call rdna_fmt_str
.mi10_r128:
        test ebx, 0x8000
        jz .mi10_a16
        lea rcx, [rel str_r128]
        call rdna_fmt_str
.mi10_a16:
        test r13d, 0x40000000
        jz .mi10_tfe
        lea rcx, [rel str_a16]
        call rdna_fmt_str
.mi10_tfe:
        test ebx, 0x10000
        jz .mi10_lwe
        lea rcx, [rel str_tfe]
        call rdna_fmt_str
.mi10_lwe:
        test ebx, 0x20000
        jz .mi10_d16
        lea rcx, [rel str_lwe]
        call rdna_fmt_str
.mi10_d16:
        test r13d, 0x80000000
        jz .finish
        lea rcx, [rel str_d16]
        call rdna_fmt_str
        jmp .finish
.mi_fl11:
        // GFX11: w0[7]=unorm, w0[14]=glc, w0[12]=slc, w0[13]=dlc, w0[15]=r128, w0[16]=a16, w1[21]=tfe, w1[22]=lwe, w0[17]=d16
        test ebx, 0x80
        jz .mi11_glc
        lea rcx, [rel str_unorm]
        call rdna_fmt_str
.mi11_glc:
        test ebx, 0x4000
        jz .mi11_slc
        lea rcx, [rel str_glc]
        call rdna_fmt_str
.mi11_slc:
        test ebx, 0x1000
        jz .mi11_dlc
        lea rcx, [rel str_slc]
        call rdna_fmt_str
.mi11_dlc:
        test ebx, 0x2000
        jz .mi11_r128
        lea rcx, [rel str_dlc]
        call rdna_fmt_str
.mi11_r128:
        test ebx, 0x8000
        jz .mi11_a16
        lea rcx, [rel str_r128]
        call rdna_fmt_str
.mi11_a16:
        test ebx, 0x10000
        jz .mi11_tfe
        lea rcx, [rel str_a16]
        call rdna_fmt_str
.mi11_tfe:
        test r13d, 0x00200000
        jz .mi11_lwe
        lea rcx, [rel str_tfe]
        call rdna_fmt_str
.mi11_lwe:
        test r13d, 0x00400000
        jz .mi11_d16
        lea rcx, [rel str_lwe]
        call rdna_fmt_str
.mi11_d16:
        test ebx, 0x20000
        jz .finish
        lea rcx, [rel str_d16]
        call rdna_fmt_str
        jmp .finish

.mod_smem:
        // SMEM: if op_count==3 and op2 is a register (not imm/null), emit offset:0x... / offset:-0x... if mod_extra!=0
        cmp byte [r12 + rt.RdnaInsn.op_count], 3
        jne .finish
        movzx eax, byte [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2 + rt.RdnaOperand.kind]
        cmp eax, rt.ROP_IMM_INT
        je .sm_flags
        cmp eax, rt.ROP_SPECIAL
        jne .sm_chk_off
        cmp byte [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2 + rt.RdnaOperand.reg_class], rt.RRC_NULL
        je .sm_flags
.sm_chk_off:
        mov rbx, qword [r12 + rt.RdnaInsn.mod_extra]
        test rbx, rbx
        jz .sm_flags
        lea rcx, [rel str_offset]
        call rdna_fmt_str
        test rbx, rbx
        jns .sm_off_pos
        mov cl, '-'
        call rdna_fmt_ch
        neg rbx
.sm_off_pos:
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        mov rcx, rbx
        call rdna_fmt_hex
.sm_flags:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
        jz .sm_dlc
        lea rcx, [rel str_glc]
        call rdna_fmt_str
.sm_dlc:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
        jz .finish
        lea rcx, [rel str_dlc]
        call rdna_fmt_str
        jmp .finish

.mod_ds:
        mov rbx, qword [r12 + rt.RdnaInsn.mod_extra]
        test rbx, rbx
        jz .mds_gds
        // 2-offset DS ops (14,15,46,47,55,56,78,79,110,111,119,120) use offset0:X offset1:Y
        movzx eax, word [r12 + rt.RdnaInsn.opcode]
        and eax, 0x3F
        cmp eax, 14
        je .mds_off2
        cmp eax, 15
        je .mds_off2
        cmp eax, 46
        je .mds_off2
        cmp eax, 47
        je .mds_off2
        cmp eax, 55
        je .mds_off2
        cmp eax, 56
        je .mds_off2
        lea rcx, [rel str_offset]
        call rdna_fmt_str
        mov rcx, rbx
        call rdna_fmt_u64_dec
        jmp .mds_gds
.mds_off2:
        mov ecx, ebx
        and ecx, 0xFF
        test ecx, ecx
        jz .mds_o2_1
        push rcx
        lea rcx, [rel str_offset0]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_u64_dec
.mds_o2_1:
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0xFF
        test ecx, ecx
        jz .mds_gds
        push rcx
        lea rcx, [rel str_offset1]
        call rdna_fmt_str
        pop rcx
        call rdna_fmt_u64_dec
.mds_gds:
        test dword [r12 + rt.RdnaInsn.raw0], 0x20000
        jz .finish
        lea rcx, [rel str_gds]
        call rdna_fmt_str
        jmp .finish

.mod_flat:
        // MTBUF format:[BUF_FMT_...] before offset
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_MTBUF
        jne .mfl_off
        mov rbx, qword [r12 + rt.RdnaInsn.mod_extra2]
        and ebx, 0x7F
        lea r8, [rel rtbl.tbl_g10_buf_fmt]
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jb .mt_fmt_lu
        lea r8, [rel rtbl.tbl_g11_buf_fmt]
.mt_fmt_lu:
        mov eax, dword [r8 + rbx*4]
        test eax, eax
        jz .mt_fmt_num
        push rax
        lea rcx, [rel str_fmt_br]
        call rdna_fmt_str
        pop rax
        lea r8, [rel rtbl.tbl_mnem_off]
        mov eax, dword [r8 + rax*4]
        lea rcx, [rel rtbl.tbl_mnem_pool]
        add rcx, rax
        call rdna_fmt_str
        mov cl, ']'
        call rdna_fmt_ch
        jmp .mfl_off
.mt_fmt_num:
        cmp ebx, 1                      // format:1 is default and omitted by LLVM
        je .mfl_off
        lea rcx, [rel str_fmt_num]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
.mfl_off:
        // MUBUF/MTBUF: emit idxen, offen before offset:N
        movzx eax, byte [r12 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_MUBUF
        je .mfl_buf_ie
        cmp eax, rt.RENC_MTBUF
        jne .mfl_off_val
.mfl_buf_ie:
        mov ebx, dword [r12 + rt.RdnaInsn.raw0]
        shr ebx, 12
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jb .mfl_ie_chk
        mov ebx, dword [r12 + rt.RdnaInsn.raw1]
        shr ebx, 22
.mfl_ie_chk:
        test ebx, 2                     // idxen
        jz .mfl_chk_offen
        lea rcx, [rel str_idxen]
        call rdna_fmt_str
.mfl_chk_offen:
        test ebx, 1                     // offen
        jz .mfl_off_val
        lea rcx, [rel str_offen]
        call rdna_fmt_str
.mfl_off_val:
        mov rbx, qword [r12 + rt.RdnaInsn.mod_extra]
        test rbx, rbx
        jz .mfl_flags
        lea rcx, [rel str_offset]
        call rdna_fmt_str
        mov rcx, rbx
        call rdna_fmt_i64_dec
.mfl_flags:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
        jz .mfl_slc
        lea rcx, [rel str_glc]
        call rdna_fmt_str
.mfl_slc:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_SLC
        jz .mfl_dlc
        lea rcx, [rel str_slc]
        call rdna_fmt_str
.mfl_dlc:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
        jz .mfl_tfe
        lea rcx, [rel str_dlc]
        call rdna_fmt_str
.mfl_tfe:
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_MUBUF
        jne .mfl_lds
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .mfl_tfe11
        test dword [r12 + rt.RdnaInsn.raw1], 0x00800000
        jz .mfl_lds
        lea rcx, [rel str_tfe]
        call rdna_fmt_str
        jmp .mfl_lds
.mfl_tfe11:
        test dword [r12 + rt.RdnaInsn.raw1], 0x00200000
        jz .finish
        lea rcx, [rel str_tfe]
        call rdna_fmt_str
        jmp .finish
.mfl_lds:
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .finish
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_MTBUF
        je .finish
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_MUBUF
        je .mfl_lds_mb
        test dword [r12 + rt.RdnaInsn.raw0], 0x2000
        jz .finish
        lea rcx, [rel str_lds]
        call rdna_fmt_str
        jmp .finish
.mfl_lds_mb:
        test dword [r12 + rt.RdnaInsn.raw0], 0x10000
        jz .finish
        lea rcx, [rel str_lds]
        call rdna_fmt_str
        jmp .finish

.mod_vop:
        // VOP3P op_sel / op_sel_hi / neg_lo / neg_hi (before clamp)
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        je .mv_vop3p
        // VOP3 op_sel (only if mod_extra2 bit 3 = has_opsel, and w0[14:11] != 0) before clamp / omod
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .mv_clamp
        // GFX10 v_interp_p1ll_f16 (0x342) / v_interp_p1lv_f16 (0x343): emit " high" if raw1[8] == 1
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jae .mv3_chk_os
        cmp word [r12 + rt.RdnaInsn.opcode], 0x342
        je .mv3_p1l_hi
        cmp word [r12 + rt.RdnaInsn.opcode], 0x343
        jne .mv3_chk_os
.mv3_p1l_hi:
        test dword [r12 + rt.RdnaInsn.raw1], 0x100
        jz .mv_clamp
        lea rcx, [rel str_high]
        call rdna_fmt_str
        jmp .mv_clamp
.mv3_chk_os:
        test qword [r12 + rt.RdnaInsn.mod_extra2], 8
        jz .mv_clamp
        mov eax, dword [r12 + rt.RdnaInsn.raw0]
        shr eax, 11
        and eax, 0x0F
        // GFX11 v_dot2_f16_f16 (614) / v_dot2_bf16_bf16 (615): bits 1:0 of op_sel are unused (always 0)
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jb .mv3_os_nz
        cmp word [r12 + rt.RdnaInsn.opcode], 614
        je .mv3_os_dot2
        cmp word [r12 + rt.RdnaInsn.opcode], 615
        jne .mv3_os_nz
.mv3_os_dot2:
        and eax, 0x0C
.mv3_os_nz:
        test eax, eax
        jz .mv_clamp
        mov r14d, eax                   // op_sel bits[3:0] = [s0, s1, s2, d]
        mov r15d, dword [r12 + rt.RdnaInsn.mod_extra]
        and r15d, 3                     // nsrc (1, 2, or 3)
        // GFX11 v_fmac_f16_e64 (op 0x136): has implicit 3rd source, so op_sel has 4 elements
        cmp dword [r12 + rt.RdnaInsn.arch], rt.RDNA_ARCH_GFX1100
        jb .mv3_os_go
        cmp word [r12 + rt.RdnaInsn.opcode], 0x136
        jne .mv3_os_go
        mov r15d, 3
.mv3_os_go:
        lea rcx, [rel str_opsel_pre]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        cmp r15d, 2
        jb .mv3_os_dst
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        cmp r15d, 3
        jb .mv3_os_dst
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
.mv3_os_dst:
        test qword [r12 + rt.RdnaInsn.mod_extra], 0x80 // v_cmpx_*_e64 has no dst -> omit op_sel[3]
        jnz .mv3_os_cl
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 3
        and ecx, 1
        call rdna_fmt_u64_dec
.mv3_os_cl:
        mov cl, ']'
        call rdna_fmt_ch
        jmp .mv_clamp

.mv_vop3p:
        // VOP3P: nsrc in mod_extra[1:0] (2 or 3); r15d = nsrc, ebp = mask ((1<<nsrc)-1)
        mov r15d, dword [r12 + rt.RdnaInsn.mod_extra]
        and r15d, 3
        mov ebp, 3
        cmp r15d, 3
        jne .v3p_m_ok
        mov ebp, 7
.v3p_m_ok:
        mov ebx, dword [r12 + rt.RdnaInsn.raw0]
        mov r13d, dword [r12 + rt.RdnaInsn.raw1]
        // op_sel = w0[13:11] & mask
        mov r14d, ebx
        shr r14d, 11
        and r14d, ebp
        test r14d, r14d
        jz .v3p_oshi
        lea rcx, [rel str_opsel_pre]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        cmp r15d, 3
        jb .v3p_os_cl
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
.v3p_os_cl:
        mov cl, ']'
        call rdna_fmt_ch
.v3p_oshi:
        // op_sel_hi = ((w1[28:27]) | ((w0[14]) << 2)) & mask
        mov r14d, r13d
        shr r14d, 27
        and r14d, 3
        mov eax, ebx
        shr eax, 12
        and eax, 4
        or r14d, eax
        and r14d, ebp
        // For v_fma_mix*: default op_sel_hi is 0 (emit if != 0), and skip neg_lo/neg_hi
        movzx eax, word [r12 + rt.RdnaInsn.mnemonic]
        cmp eax, rtbl.RDNA_MNEM_FMA_MIX_F32
        je .v3p_oshi_mix
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXLO_F16
        je .v3p_oshi_mix
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXHI_F16
        je .v3p_oshi_mix
        // Non-mix VOP3P: v_dot4_* / v_dot8_* (ops 22..25) do not print op_sel_hi; others default to all-1s (ebp)
        movzx eax, word [r12 + rt.RdnaInsn.opcode]
        cmp eax, 22
        jb .v3p_oshi_cmp
        cmp eax, 25
        jbe .v3p_neglo
.v3p_oshi_cmp:
        cmp r14d, ebp
        je .v3p_neglo
        lea rcx, [rel str_opsel_hi]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        cmp r15d, 3
        jb .v3p_oshi_cl
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
.v3p_oshi_cl:
        mov cl, ']'
        call rdna_fmt_ch
.v3p_neglo:
        // neg_lo = w1[31:29] & mask
        mov r14d, r13d
        shr r14d, 29
        and r14d, ebp
        test r14d, r14d
        jz .v3p_neghi
        lea rcx, [rel str_neg_lo]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        cmp r15d, 3
        jb .v3p_nl_cl
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
.v3p_nl_cl:
        mov cl, ']'
        call rdna_fmt_ch
.v3p_neghi:
        // neg_hi = w0[10:8] & mask
        mov r14d, ebx
        shr r14d, 8
        and r14d, ebp
        test r14d, r14d
        jz .mv_clamp
        lea rcx, [rel str_neg_hi]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        cmp r15d, 3
        jb .v3p_nh_cl
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
.v3p_nh_cl:
        mov cl, ']'
        call rdna_fmt_ch
        jmp .mv_clamp
.v3p_oshi_mix:
        test r14d, r14d
        jz .mv_clamp
        lea rcx, [rel str_opsel_hi]
        call rdna_fmt_str
        mov ecx, r14d
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 1
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, r14d
        shr ecx, 2
        and ecx, 1
        call rdna_fmt_u64_dec
        mov cl, ']'
        call rdna_fmt_ch

.mv_clamp:
        // VOP3 clamp / omod
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
        jz .mv_omod
        lea rcx, [rel str_clamp]
        call rdna_fmt_str
.mv_omod:
        movzx eax, word [r12 + rt.RdnaInsn.insn_flags]
        shr eax, rt.RIF_OMOD_SHIFT
        and eax, 3
        test eax, eax
        jz .mv_dpp
        lea rcx, [rel str_mul2]
        cmp eax, 1
        je .mv_omod_go
        lea rcx, [rel str_mul4]
        cmp eax, 2
        je .mv_omod_go
        lea rcx, [rel str_div2]
.mv_omod_go:
        call rdna_fmt_str

.mv_dpp:
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jnz .mv_dpp16
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_DPP8
        jnz .mv_dpp8
        test word [r12 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .finish
        // Full SDWA formatting: dst_sel=w1[10:8], dst_unused=w1[12:11], src0_sel=w1[18:16], src1_sel=w1[26:24]
        mov ebx, dword [r12 + rt.RdnaInsn.raw1]
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOPC
        je .sdwa_src0
        lea rcx, [rel str_dst_sel]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 7
        call rdna_fmt_sdwa_sel
        lea rcx, [rel str_dst_unu]
        call rdna_fmt_str
        mov eax, ebx
        shr eax, 11
        and eax, 3
        lea rcx, [rel str_unu_pad]
        test eax, eax
        jz .sdwa_u_go
        cmp eax, 3
        je .sdwa_u_go
        lea rcx, [rel str_unu_sext]
        cmp eax, 1
        je .sdwa_u_go
        lea rcx, [rel str_unu_pres]
.sdwa_u_go:
        call rdna_fmt_str
.sdwa_src0:
        lea rcx, [rel str_src0_sel]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 16
        and ecx, 7
        call rdna_fmt_sdwa_sel
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP1
        je .finish
        lea rcx, [rel str_src1_sel]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 24
        and ecx, 7
        call rdna_fmt_sdwa_sel
        jmp .finish

.mv_dpp16:
        mov ebx, dword [r12 + rt.RdnaInsn.raw1]
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .dpp16_gotw
        mov ebx, dword [r12 + rt.RdnaInsn.raw2]
.dpp16_gotw:
        mov eax, ebx
        shr eax, 8
        and eax, 0x1FF                  // dpp_ctrl (0..511)
        cmp eax, 0x100
        jae .dpp16_ctrl_hi
        lea rcx, [rel str_qperm]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 3
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, ebx
        shr ecx, 10
        and ecx, 3
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, ebx
        shr ecx, 12
        and ecx, 3
        call rdna_fmt_u64_dec
        mov cl, ','
        call rdna_fmt_ch
        mov ecx, ebx
        shr ecx, 14
        and ecx, 3
        call rdna_fmt_u64_dec
        mov cl, ']'
        call rdna_fmt_ch
        jmp .dpp16_masks
.dpp16_ctrl_hi:
        // 0x101..0x10f: row_shl:1..15
        cmp eax, 0x101
        jb .dpp16_masks
        cmp eax, 0x10F
        ja .dpp16_chk_shr
        lea rcx, [rel str_row_shl]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0x0F
        call rdna_fmt_u64_dec
        jmp .dpp16_masks
.dpp16_chk_shr:
        cmp eax, 0x111
        jb .dpp16_masks
        cmp eax, 0x11F
        ja .dpp16_chk_ror
        lea rcx, [rel str_row_shr]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0x0F
        call rdna_fmt_u64_dec
        jmp .dpp16_masks
.dpp16_chk_ror:
        cmp eax, 0x121
        jb .dpp16_masks
        cmp eax, 0x12F
        ja .dpp16_chk_mir
        lea rcx, [rel str_row_ror]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0x0F
        call rdna_fmt_u64_dec
        jmp .dpp16_masks
.dpp16_chk_mir:
        cmp eax, 0x140
        jne .dpp16_chk_hmir
        lea rcx, [rel str_row_mir]
        call rdna_fmt_str
        jmp .dpp16_masks
.dpp16_chk_hmir:
        cmp eax, 0x141
        jne .dpp16_chk_share
        lea rcx, [rel str_row_hmir]
        call rdna_fmt_str
        jmp .dpp16_masks
.dpp16_chk_share:
        cmp eax, 0x150
        jb .dpp16_masks
        cmp eax, 0x15F
        ja .dpp16_chk_xmask
        lea rcx, [rel str_row_share]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0x0F
        call rdna_fmt_u64_dec
        jmp .dpp16_masks
.dpp16_chk_xmask:
        cmp eax, 0x160
        jb .dpp16_masks
        cmp eax, 0x16F
        ja .dpp16_masks
        lea rcx, [rel str_row_xmask]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0x0F
        call rdna_fmt_u64_dec
.dpp16_masks:
        lea rcx, [rel str_row_mask]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 28
        and ecx, 0x0F
        call rdna_fmt_hex
        lea rcx, [rel str_bank_mask]
        call rdna_fmt_str
        mov ecx, ebx
        shr ecx, 24
        and ecx, 0x0F
        call rdna_fmt_hex
        test ebx, 0x80000
        jz .dpp16_fi
        lea rcx, [rel str_bc1]
        call rdna_fmt_str
.dpp16_fi:
        test ebx, 0x40000
        jz .finish
        lea rcx, [rel str_fi1]
        call rdna_fmt_str
        jmp .finish

.mv_dpp8:
        mov ebx, dword [r12 + rt.RdnaInsn.raw1]
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .dpp8_gotw
        mov ebx, dword [r12 + rt.RdnaInsn.raw2]
.dpp8_gotw:
        lea rcx, [rel str_dpp8]
        call rdna_fmt_str
        shr ebx, 8                      // 8 x 3-bit lane selectors
        xor r13d, r13d
.dpp8_lp:
        cmp r13d, 8
        jae .dpp8_end
        test r13d, r13d
        jz .dpp8_nc
        mov cl, ','
        call rdna_fmt_ch
.dpp8_nc:
        mov ecx, ebx
        and ecx, 7
        call rdna_fmt_u64_dec
        shr ebx, 3
        inc r13d
        jmp .dpp8_lp
.dpp8_end:
        mov cl, ']'
        call rdna_fmt_ch
        mov eax, dword [r12 + rt.RdnaInsn.raw0]
        cmp byte [r12 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .dpp8_fi_chk
        mov eax, dword [r12 + rt.RdnaInsn.raw1]
.dpp8_fi_chk:
        and eax, 0x1FF
        cmp eax, 0xEA
        jne .finish
        lea rcx, [rel str_fi1]
        call rdna_fmt_str
        jmp .finish

        // ---- s_waitcnt vmcnt(N) expcnt(N) lgkmcnt(N) ----
.fmt_sopp_waitcnt:
        movzx ebx, byte [r12 + rt.RdnaInsn.wait_vm]
        cmp ebx, rt.RWAIT_NONE
        je .wc_exp
        mov cl, ' '
        call rdna_fmt_ch
        lea rcx, [rel str_vmcnt]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        mov cl, ')'
        call rdna_fmt_ch
.wc_exp:
        movzx ebx, byte [r12 + rt.RdnaInsn.wait_exp]
        cmp ebx, rt.RWAIT_NONE
        je .wc_lgkm
        mov cl, ' '
        call rdna_fmt_ch
        lea rcx, [rel str_expcnt]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        mov cl, ')'
        call rdna_fmt_ch
.wc_lgkm:
        movzx ebx, byte [r12 + rt.RdnaInsn.wait_lgkm]
        cmp ebx, rt.RWAIT_NONE
        je .finish
        mov cl, ' '
        call rdna_fmt_ch
        lea rcx, [rel str_lgkmcnt]
        call rdna_fmt_str
        mov ecx, ebx
        call rdna_fmt_u64_dec
        mov cl, ')'
        call rdna_fmt_ch
        jmp .finish

        // ---- VOPD: mnem1 op0, op1, op2 :: mnem2 op3, op4, op5 ----
.fmt_vopd:
        movzx eax, word [r12 + rt.RdnaInsn.mnemonic]
        lea r8, [rel rtbl.tbl_mnem_off]
        mov eax, dword [r8 + rax*4]
        lea rcx, [rel rtbl.tbl_mnem_pool]
        add rcx, rax
        call rdna_fmt_str
        mov cl, ' '
        call rdna_fmt_ch
        lea rcx, [r12 + rt.RdnaInsn.ops]
        mov r8, r12
        call rdna_fmt_op
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov r8, r12
        call rdna_fmt_op
        // OpX: shape 1=mov (2 ops), 4=fmamk (lit, vsrc1), 5=fmaak (vsrc1, lit), else vsrc1
        mov rax, qword [r12 + rt.RdnaInsn.mod_extra]
        and eax, 0xFF
        cmp eax, 1
        je .vopd_sep
        cmp eax, 4
        je .vopd_x_fmamk
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov r8, r12
        call rdna_fmt_op
        mov rax, qword [r12 + rt.RdnaInsn.mod_extra]
        and eax, 0xFF
        cmp eax, 5
        jne .vopd_sep
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        mov ecx, dword [r12 + rt.RdnaInsn.raw2]
        call rdna_fmt_hex
        jmp .vopd_sep
.vopd_x_fmamk:
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        mov ecx, dword [r12 + rt.RdnaInsn.raw2]
        call rdna_fmt_hex
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov r8, r12
        call rdna_fmt_op
.vopd_sep:
        lea rcx, [rel str_dual_sep]
        call rdna_fmt_str
        movzx eax, word [r12 + rt.RdnaInsn.mnemonic2]
        lea r8, [rel rtbl.tbl_mnem_off]
        mov eax, dword [r8 + rax*4]
        lea rcx, [rel rtbl.tbl_mnem_pool]
        add rcx, rax
        call rdna_fmt_str
        mov cl, ' '
        call rdna_fmt_ch
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov r8, r12
        call rdna_fmt_op
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*4]
        mov r8, r12
        call rdna_fmt_op
        mov rax, qword [r12 + rt.RdnaInsn.mod_extra]
        shr eax, 8
        and eax, 0xFF
        cmp eax, 1
        je .finish
        cmp eax, 4
        je .vopd_y_fmamk
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*5]
        mov r8, r12
        call rdna_fmt_op
        mov rax, qword [r12 + rt.RdnaInsn.mod_extra]
        shr eax, 8
        and eax, 0xFF
        cmp eax, 5
        jne .finish
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        mov ecx, dword [r12 + rt.RdnaInsn.raw2]
        call rdna_fmt_hex
        jmp .finish
.vopd_y_fmamk:
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [rel str_0x]
        call rdna_fmt_str
        mov ecx, dword [r12 + rt.RdnaInsn.raw2]
        call rdna_fmt_hex
        lea rcx, [rel str_comma]
        call rdna_fmt_str
        lea rcx, [r12 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*5]
        mov r8, r12
        call rdna_fmt_op
        jmp .finish

.fmt_err:
        cmp eax, rt.RDNA_ERR_TRUNCATED
        je .e_trunc
        cmp eax, rt.RDNA_ERR_UNKNOWN
        je .e_unk
        cmp eax, rt.RDNA_ERR_INVALID
        je .e_inv
.fmt_bad:
        lea rcx, [rel str_bad]
        call rdna_fmt_str
        jmp .finish
.e_trunc:
        lea rcx, [rel str_trunc]
        call rdna_fmt_str
        jmp .finish
.e_unk:
        lea rcx, [rel str_unk]
        call rdna_fmt_str
        jmp .finish
.e_inv:
        lea rcx, [rel str_inv]
        call rdna_fmt_str

.finish:
        mov byte [rdi + rdx], 0
        mov rax, rdx
        jmp .ret_out
.ret_zero:
        xor eax, eax
.ret_out:
    end
    ret
end
