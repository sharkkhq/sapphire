// tools/defogger/arch/x86/format.asm — Native x86-64 Intel/Kyogre instruction formatter
// Dependencies: tools/defogger/arch/x86/types.asm, tools/defogger/arch/x86/tables.asm
// Regions: text, rodata
// Host ISA: x86-64 (SysV AMD64 ABI, freestanding, zero OS calls, caller-owned buffers)

import "tools/defogger/arch/x86/types.asm" as t
import "tools/defogger/arch/x86/tables.asm" as tbl

if_arch x86
    bits 64
end

if_arch x86_64
    contract x86_format
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _fmt_ch
        inputs    rax, r12, r13, r14
        outputs   r14
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _fmt_cstr
        inputs    rsi, r12, r13, r14
        outputs   r14
        clobbers  rax, rsi, flags
        stack_max 0
        stack_net 0
    end
    contract _fmt_u64_hex
        inputs    rax, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, r8, r9, flags
        stack_max 32
        stack_net 0
    end
    contract _fmt_u8_dec
        inputs    rax, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _fmt_gp
        inputs    rax, rcx, r12, r13, r14
        outputs   r14
        clobbers  rax, rdx, rsi, flags
        stack_max 8
        stack_net 0
    end
end

region rodata
    _fmt_s_trunc:  byte "<truncated>", 0
    _fmt_s_unk:    byte "<unknown>", 0
    _fmt_s_inv:    byte "<invalid>", 0
    _fmt_s_badctx: byte "<bad_ctx>", 0
    _fmt_s_lock:   byte "lock ", 0
    _fmt_s_rep:    byte "rep ", 0
    _fmt_s_repne:  byte "repne ", 0
    _fmt_s_nf:     byte "{nf} ", 0
    _fmt_s_dfv:    byte " {dfv=", 0
    _fmt_s_of:     byte "of", 0
    _fmt_s_sf:     byte "sf", 0
    _fmt_s_zf:     byte "zf", 0
    _fmt_s_cf:     byte "cf", 0
    _fmt_s_cm:     byte ", ", 0
    _fmt_s_plus:   byte " + ", 0
    _fmt_s_minus:  byte " - ", 0
    _fmt_s_rip:    byte "rip", 0
    _fmt_s_eip:    byte "eip", 0
    _fmt_s_cr:     byte "cr", 0
    _fmt_s_dr:     byte "dr", 0
    _fmt_s_tr:     byte "tr", 0
    _fmt_s_xmm:    byte "xmm", 0
    _fmt_s_ymm:    byte "ymm", 0
    _fmt_s_zmm:    byte "zmm", 0
    _fmt_s_mm:     byte "mm", 0
    _fmt_s_st:     byte "st(", 0
    _fmt_s_tmm:    byte "tmm", 0
    _fmt_s_1to:    byte "{1to", 0
    _fmt_s_sae:    byte "{sae}", 0
    _fmt_s_rn:     byte "{rn-sae}", 0
    _fmt_s_rd:     byte "{rd-sae}", 0
    _fmt_s_ru:     byte "{ru-sae}", 0
    _fmt_s_rz:     byte "{rz-sae}", 0
    _fmt_s_sz1:    byte "byte ", 0
    _fmt_s_sz2:    byte "word ", 0
    _fmt_s_sz4:    byte "dword ", 0
    _fmt_s_sz8:    byte "qword ", 0
    _fmt_s_sz10:   byte "tbyte ", 0
    _fmt_s_sz16:   byte "oword ", 0
    _fmt_s_sz32:   byte "yword ", 0
    _fmt_s_sz64:   byte "zword ", 0
    _fmt_hex_dig:  byte "0123456789abcdef"
end

region text
if_arch x86_64
    align 16

    // =========================================================================
    // _fmt_ch(al=char, r12=buf, r13=max_len, r14=len) -> r14=new_len
    // =========================================================================
    _fmt_ch:
        cmp r14, r13
        jae .fc_done
        mov byte [r12 + r14], al
        add r14, 1
    .fc_done:
        ret

    // =========================================================================
    // _fmt_cstr(rsi=cstr*, r12=buf, r13=max_len, r14=len) -> r14=new_len
    // =========================================================================
    _fmt_cstr:
    .fcs_lp:
        movzx eax, byte [rsi]
        test al, al
        jz .fcs_done
        cmp r14, r13
        jae .fcs_done
        mov byte [r12 + r14], al
        add r14, 1
        add rsi, 1
        jmp .fcs_lp
    .fcs_done:
        ret

    // =========================================================================
    // _fmt_u64_hex(rax=val, r12=buf, r13=max_len, r14=len) -> r14=new_len
    // Emits "0x<lowercase hex>"
    // =========================================================================
    _fmt_u64_hex:
        sub rsp, 32
        mov r8, rax
        mov al, '0'
        cmp r14, r13
        jae .fh_done
        mov byte [r12 + r14], al
        add r14, 1
        cmp r14, r13
        jae .fh_done
        mov byte [r12 + r14], 'x'
        add r14, 1

        test r8, r8
        jnz .fh_nz
        cmp r14, r13
        jae .fh_done
        mov byte [r12 + r14], '0'
        add r14, 1
        jmp .fh_done

    .fh_nz:
        lea r9, [rel _fmt_hex_dig]
        lea rcx, [rsp + 24]
    .fh_gen:
        mov rdx, r8
        and edx, 15
        movzx eax, byte [r9 + rdx]
        sub rcx, 1
        mov byte [rcx], al
        shr r8, 4
        jnz .fh_gen

        lea rdx, [rsp + 24]
    .fh_cpy:
        cmp rcx, rdx
        jae .fh_done
        cmp r14, r13
        jae .fh_done
        movzx eax, byte [rcx]
        mov byte [r12 + r14], al
        add r14, 1
        add rcx, 1
        jmp .fh_cpy

    .fh_done:
        add rsp, 32
        ret

    // =========================================================================
    // _fmt_u8_dec(eax=val 0..99, r12=buf, r13=max_len, r14=len) -> r14=new_len
    // =========================================================================
    _fmt_u8_dec:
        cmp eax, 10
        jb .fud_1
        xor edx, edx
        mov ecx, 10
        div ecx
        add al, '0'
        cmp r14, r13
        jae .fud_done
        mov byte [r12 + r14], al
        add r14, 1
        mov eax, edx
    .fud_1:
        add al, '0'
        cmp r14, r13
        jae .fud_done
        mov byte [r12 + r14], al
        add r14, 1
    .fud_done:
        ret

    // =========================================================================
    // _fmt_gp(eax=reg_id, ecx=size 1|2|4|8, r12/r13/r14) -> r14
    // =========================================================================
    _fmt_gp:
        and eax, 31
        cmp eax, 16
        jae .fgp_egpr
        shl eax, 3
        cmp cl, 1
        je .fgp_1
        cmp cl, 2
        je .fgp_2
        cmp cl, 4
        je .fgp_4
        lea rdx, [rel tbl.tbl_gp64]
        jmp .fgp_emit
    .fgp_1:
        lea rdx, [rel tbl.tbl_gp8_lo]
        jmp .fgp_emit
    .fgp_2:
        lea rdx, [rel tbl.tbl_gp16]
        jmp .fgp_emit
    .fgp_4:
        lea rdx, [rel tbl.tbl_gp32]
    .fgp_emit:
        lea rsi, [rdx + rax]
        call _fmt_cstr
        ret
    .fgp_egpr:
        // APX EGPR r16..r31 with optional b/w/d suffix (preserves rcx)
        mov edx, eax
        mov al, 'r'
        call _fmt_ch
        mov al, '1'
        cmp edx, 20
        jb .fgp_eg_d2
        mov al, '2'
        sub edx, 10
        cmp edx, 20
        jb .fgp_eg_d2
        mov al, '3'
        sub edx, 10
    .fgp_eg_d2:
        call _fmt_ch
        lea eax, [edx - 10 + '0']
        call _fmt_ch
        cmp cl, 1
        je .fgp_eg_b
        cmp cl, 2
        je .fgp_eg_w
        cmp cl, 4
        je .fgp_eg_d
        ret
    .fgp_eg_b:
        mov al, 'b'
        call _fmt_ch
        ret
    .fgp_eg_w:
        mov al, 'w'
        call _fmt_ch
        ret
    .fgp_eg_d:
        mov al, 'd'
        call _fmt_ch
        ret

    // =========================================================================
    // x86_format — Format X86Insn into caller-owned buffer (Intel/Kyogre syntax)
    //   Convention : Single value (rax = written_len, excluding NUL)
    //   Inputs     : rdi = X86Insn*, rsi = syntax (0=intel), rdx = out_buf*, rcx = out_cap
    //   Outputs    : rax = bytes written (NUL-terminated if out_cap > 0)
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, r8..r11, flags
    //   Stack      : <= 96 bytes (balanced)
    // =========================================================================
    x86_format:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15

        test rdx, rdx
        jz .ret_zero
        test rcx, rcx
        jz .ret_zero

        mov r12, rdx                // out_buf
        lea r13, [rcx - 1]          // max_len (reserve 1 byte for NUL)
        xor r14d, r14d              // len = 0
        mov r15, rdi                // insn*

        test r15, r15
        jz .fmt_bad_ctx

        movzx eax, byte [r15 + t.X86Insn.status]
        test eax, eax
        jz .fmt_ok
        cmp eax, t.X86_ERR_TRUNCATED
        je .fmt_trunc
        cmp eax, t.X86_ERR_UNKNOWN
        je .fmt_unk
        cmp eax, t.X86_ERR_INVALID
        je .fmt_inv
    .fmt_bad_ctx:
        lea rsi, [rel _fmt_s_badctx]
        call _fmt_cstr
        jmp .fmt_fin
    .fmt_trunc:
        lea rsi, [rel _fmt_s_trunc]
        call _fmt_cstr
        jmp .fmt_fin
    .fmt_unk:
        lea rsi, [rel _fmt_s_unk]
        call _fmt_cstr
        jmp .fmt_fin
    .fmt_inv:
        lea rsi, [rel _fmt_s_inv]
        call _fmt_cstr
        jmp .fmt_fin

    .fmt_ok:
        // 1. Emit non-mandatory prefixes (lock, rep, repne)
        mov ebx, dword [r15 + t.X86Insn.prefixes]
        test ebx, t.PFX_LOCK
        jz .p_nolock
        lea rsi, [rel _fmt_s_lock]
        call _fmt_cstr
    .p_nolock:
        test ebx, t.PFX_MAND_PP
        jnz .p_done
        test ebx, t.PFX_REP
        jz .p_norep
        lea rsi, [rel _fmt_s_rep]
        call _fmt_cstr
        jmp .p_done
    .p_norep:
        test ebx, t.PFX_REPNE
        jz .p_done
        lea rsi, [rel _fmt_s_repne]
        call _fmt_cstr
    .p_done:
        test byte [r15 + t.X86Insn.apx_flags], t.APX_NF
        jz .p_nonf
        lea rsi, [rel _fmt_s_nf]
        call _fmt_cstr
    .p_nonf:

        // 2. Emit mnemonic string
        movzx eax, word [r15 + t.X86Insn.mnemonic]
        lea rdx, [rel tbl.tbl_mnem_off]
        mov eax, dword [rdx + rax*4]
        lea rdx, [rel tbl.tbl_mnem_pool]
        lea rsi, [rdx + rax]
        call _fmt_cstr

        // 2b. Emit APX {dfv=...} if present (CCMP/CTEST)
        test byte [r15 + t.X86Insn.apx_flags], t.APX_DFV
        jz .no_dfv
        lea rsi, [rel _fmt_s_dfv]
        call _fmt_cstr
        movzx ebx, byte [r15 + t.X86Insn.apx_dfv]
        xor ebp, ebp                // emitted_any flag
        test ebx, 8
        jz .dfv_no_of
        lea rsi, [rel _fmt_s_of]
        call _fmt_cstr
        mov ebp, 1
    .dfv_no_of:
        test ebx, 4
        jz .dfv_no_sf
        test ebp, ebp
        jz .dfv_sf_nc
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
    .dfv_sf_nc:
        lea rsi, [rel _fmt_s_sf]
        call _fmt_cstr
        mov ebp, 1
    .dfv_no_sf:
        test ebx, 2
        jz .dfv_no_zf
        test ebp, ebp
        jz .dfv_zf_nc
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
    .dfv_zf_nc:
        lea rsi, [rel _fmt_s_zf]
        call _fmt_cstr
        mov ebp, 1
    .dfv_no_zf:
        test ebx, 1
        jz .dfv_no_cf
        test ebp, ebp
        jz .dfv_cf_nc
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
    .dfv_cf_nc:
        lea rsi, [rel _fmt_s_cf]
        call _fmt_cstr
    .dfv_no_cf:
        mov al, '}'
        call _fmt_ch
    .no_dfv:

        // 3. Emit operands
        movzx ebp, byte [r15 + t.X86Insn.op_count]
        test ebp, ebp
        jz .fmt_fin

        xor ebx, ebx                // operand index 0..op_count-1
    .op_lp:
        test ebx, ebx
        jnz .op_comma
        mov al, ' '
        call _fmt_ch
        jmp .op_body
    .op_comma:
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
    .op_body:
        mov eax, ebx
        shl eax, 5                  // * 32 (X86Operand.SIZE)
        lea r11, [r15 + t.X86Insn.operands]
        add r11, rax                // r11 = op*

        movzx eax, byte [r11 + t.X86Operand.kind]
        cmp eax, t.OP_REG
        je .op_reg
        cmp eax, t.OP_MEM
        je .op_mem
        cmp eax, t.OP_IMM
        je .op_imm
        cmp eax, t.OP_REL
        je .op_rel
        cmp eax, t.OP_PTR
        je .op_ptr
        jmp .op_next

    .op_reg:
        movzx edx, byte [r11 + t.X86Operand.reg_class]
        movzx eax, byte [r11 + t.X86Operand.reg_id]
        movzx ecx, byte [r11 + t.X86Operand.size]
        cmp edx, t.RC_GP
        je .reg_gp
        cmp edx, t.RC_GP_HI
        je .reg_gphi
        cmp edx, t.RC_SEG
        je .reg_seg
        cmp edx, t.RC_CR
        je .reg_cr
        cmp edx, t.RC_DR
        je .reg_dr
        cmp edx, t.RC_XMM
        je .reg_xmm
        cmp edx, t.RC_YMM
        je .reg_ymm
        cmp edx, t.RC_ZMM
        je .reg_zmm
        cmp edx, t.RC_MM
        je .reg_mm
        cmp edx, t.RC_ST
        je .reg_st
        cmp edx, t.RC_K
        je .reg_k
        cmp edx, t.RC_TMM
        je .reg_tmm
        cmp edx, t.RC_TR
        je .reg_tr
        jmp .op_after_evex

    .reg_gp:
        call _fmt_gp
        jmp .op_after_evex
    .reg_gphi:
        and eax, 7
        shl eax, 3
        lea rdx, [rel tbl.tbl_gp8_hi]
        lea rsi, [rdx + rax]
        call _fmt_cstr
        jmp .op_after_evex
    .reg_seg:
        and eax, 7
        shl eax, 3
        lea rdx, [rel tbl.tbl_seg]
        lea rsi, [rdx + rax]
        call _fmt_cstr
        jmp .op_after_evex
    .reg_cr:
        push rax
        lea rsi, [rel _fmt_s_cr]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_dr:
        push rax
        lea rsi, [rel _fmt_s_dr]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_xmm:
        push rax
        lea rsi, [rel _fmt_s_xmm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_ymm:
        push rax
        lea rsi, [rel _fmt_s_ymm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_zmm:
        push rax
        lea rsi, [rel _fmt_s_zmm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_mm:
        push rax
        lea rsi, [rel _fmt_s_mm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_st:
        push rax
        lea rsi, [rel _fmt_s_st]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        mov al, ')'
        call _fmt_ch
        jmp .op_after_evex
    .reg_k:
        push rax
        mov al, 'k'
        call _fmt_ch
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_tmm:
        push rax
        lea rsi, [rel _fmt_s_tmm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex
    .reg_tr:
        push rax
        lea rsi, [rel _fmt_s_tr]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .op_after_evex

    .op_mem:
        // Size qualifier unless MEM_NO_SZ
        test byte [r11 + t.X86Operand.mem_flags], t.MEM_NO_SZ
        jnz .mem_nosz
        movzx eax, byte [r11 + t.X86Operand.size]
        cmp al, 1
        je .msz_1
        cmp al, 2
        je .msz_2
        cmp al, 4
        je .msz_4
        cmp al, 8
        je .msz_8
        cmp al, 10
        je .msz_10
        cmp al, 16
        je .msz_16
        cmp al, 32
        je .msz_32
        cmp al, 64
        je .msz_64
        jmp .mem_nosz
    .msz_1:  lea rsi, [rel _fmt_s_sz1]
    jmp .msz_do
    .msz_2:  lea rsi, [rel _fmt_s_sz2]
    jmp .msz_do
    .msz_4:  lea rsi, [rel _fmt_s_sz4]
    jmp .msz_do
    .msz_8:  lea rsi, [rel _fmt_s_sz8]
    jmp .msz_do
    .msz_10: lea rsi, [rel _fmt_s_sz10]
    jmp .msz_do
    .msz_16: lea rsi, [rel _fmt_s_sz16]
    jmp .msz_do
    .msz_32: lea rsi, [rel _fmt_s_sz32]
    jmp .msz_do
    .msz_64: lea rsi, [rel _fmt_s_sz64]
    .msz_do:
        call _fmt_cstr
    .mem_nosz:
        mov al, '['
        call _fmt_ch

        // Segment override
        movzx eax, byte [r11 + t.X86Operand.mem_seg]
        test eax, eax
        jz .mem_noseg
        sub eax, 1
        and eax, 7
        shl eax, 3
        lea rdx, [rel tbl.tbl_seg]
        lea rsi, [rdx + rax]
        call _fmt_cstr
        mov al, ':'
        call _fmt_ch
    .mem_noseg:
        // Check 16-bit addressing
        test byte [r11 + t.X86Operand.mem_flags], t.MEM_RM16
        jz .mem_32_64
        movzx eax, byte [r11 + t.X86Operand.mem_rm16]
        and eax, 7
        shl eax, 3
        lea rdx, [rel tbl.tbl_rm16]
        lea rsi, [rdx + rax]
        call _fmt_cstr
        mov r10d, 1                 // has_part = 1
        jmp .mem_disp

    .mem_32_64:
        xor r10d, r10d              // has_part = 0
        movzx eax, byte [r11 + t.X86Operand.mem_base]
        cmp eax, t.REG_NONE
        je .mem_idx
        cmp eax, t.REG_RIP
        jne .mem_base_gp
        lea rsi, [rel _fmt_s_rip]
        cmp byte [r11 + t.X86Operand.mem_asize], 4
        jne .mem_rip_go
        lea rsi, [rel _fmt_s_eip]
    .mem_rip_go:
        call _fmt_cstr
        mov r10d, 1
        jmp .mem_idx
    .mem_base_gp:
        movzx ecx, byte [r11 + t.X86Operand.mem_asize]
        call _fmt_gp
        mov r10d, 1

    .mem_idx:
        movzx eax, byte [r11 + t.X86Operand.mem_index]
        cmp eax, t.REG_NONE
        je .mem_disp
        test r10d, r10d
        jz .mem_idx_np
        lea rsi, [rel _fmt_s_plus]
        call _fmt_cstr
    .mem_idx_np:
        movzx eax, byte [r11 + t.X86Operand.mem_index]
        movzx edx, byte [r11 + t.X86Operand.mem_flags]
        test edx, t.MEM_VSIB_XMM
        jnz .mem_vsib_x
        test edx, t.MEM_VSIB_YMM
        jnz .mem_vsib_y
        test edx, t.MEM_VSIB_ZMM
        jnz .mem_vsib_z
        movzx ecx, byte [r11 + t.X86Operand.mem_asize]
        call _fmt_gp
        jmp .mem_scale
    .mem_vsib_x:
        push rax
        lea rsi, [rel _fmt_s_xmm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .mem_scale
    .mem_vsib_y:
        push rax
        lea rsi, [rel _fmt_s_ymm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        jmp .mem_scale
    .mem_vsib_z:
        push rax
        lea rsi, [rel _fmt_s_zmm]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
    .mem_scale:
        movzx eax, byte [r11 + t.X86Operand.mem_scale]
        cmp al, 1
        jbe .mem_idx_done
        push rax
        mov al, '*'
        call _fmt_ch
        pop rax
        add al, '0'
        call _fmt_ch
    .mem_idx_done:
        mov r10d, 1

    .mem_disp:
        test byte [r11 + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        jz .mem_close
        mov rax, qword [r11 + t.X86Operand.imm_or_disp]
        test r10d, r10d
        jz .mem_disp_abs
        test rax, rax
        jz .mem_close
        js .mem_disp_neg
        push rax
        lea rsi, [rel _fmt_s_plus]
        call _fmt_cstr
        pop rax
        call _fmt_u64_hex
        jmp .mem_close
    .mem_disp_neg:
        neg rax
        push rax
        lea rsi, [rel _fmt_s_minus]
        call _fmt_cstr
        pop rax
        call _fmt_u64_hex
        jmp .mem_close
    .mem_disp_abs:
        call _fmt_u64_hex
    .mem_close:
        mov al, ']'
        call _fmt_ch
        test byte [r11 + t.X86Operand.mem_flags], t.MEM_BCAST
        jz .op_after_evex
        movzx eax, byte [r15 + t.X86Insn.evex_bcast]
        test eax, eax
        jz .op_after_evex
        push rax
        lea rsi, [rel _fmt_s_1to]
        call _fmt_cstr
        pop rax
        call _fmt_u8_dec
        mov al, '}'
        call _fmt_ch
        jmp .op_after_evex

    .op_imm:
        mov rax, qword [r11 + t.X86Operand.imm_or_disp]
        call _fmt_u64_hex
        jmp .op_next

    .op_rel:
        mov rax, qword [r11 + t.X86Operand.imm_or_disp]
        call _fmt_u64_hex
        jmp .op_next

    .op_ptr:
        mov rax, qword [r11 + t.X86Operand.imm_or_disp]
        shr rax, 32
        call _fmt_u64_hex
        mov al, ':'
        call _fmt_ch
        mov eax, dword [r11 + t.X86Operand.imm_or_disp]
        call _fmt_u64_hex
        jmp .op_next

    .op_after_evex:
        // Skip EVEX opmask/rounding for APX map 4
        cmp byte [r15 + t.X86Insn.opcode_map], t.MAP_EVEX_M4
        je .op_next
        // If operand 0 and EVEX opmask {k1..k7} is set, append {kN}{z}
        test ebx, ebx
        jnz .op_check_rc
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX
        jz .op_next
        movzx eax, byte [r15 + t.X86Insn.evex_aaa]
        test eax, eax
        jz .op_check_rc
        push rax
        mov al, '{'
        call _fmt_ch
        mov al, 'k'
        call _fmt_ch
        pop rax
        call _fmt_u8_dec
        mov al, '}'
        call _fmt_ch
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_Z
        jz .op_check_rc
        mov al, '{'
        call _fmt_ch
        mov al, 'z'
        call _fmt_ch
        mov al, '}'
        call _fmt_ch

    .op_check_rc:
        // If EVEX rounding/SAE is active, emit after the last non-immediate operand
        movzx eax, byte [r15 + t.X86Insn.evex_rc]
        test eax, eax
        jz .op_next
        lea ecx, [ebx + 1]
        cmp ecx, ebp
        je .op_emit_rc
        // Or if this is op_count-2 and the final operand is OP_IMM
        lea ecx, [ebx + 2]
        cmp ecx, ebp
        jne .op_next
        cmp byte [r11 + 32 + t.X86Operand.kind], t.OP_IMM
        jne .op_next
    .op_emit_rc:
        cmp eax, t.EVEX_RC_SAE
        je .rc_sae
        cmp eax, t.EVEX_RC_RN
        je .rc_rn
        cmp eax, t.EVEX_RC_RD
        je .rc_rd
        cmp eax, t.EVEX_RC_RU
        je .rc_ru
        lea rsi, [rel _fmt_s_rz]
        jmp .rc_do
    .rc_sae:
        lea rsi, [rel _fmt_s_sae]
        jmp .rc_do
    .rc_rn:
        lea rsi, [rel _fmt_s_rn]
        jmp .rc_do
    .rc_rd:
        lea rsi, [rel _fmt_s_rd]
        jmp .rc_do
    .rc_ru:
        lea rsi, [rel _fmt_s_ru]
    .rc_do:
        call _fmt_cstr

    .op_next:
        add ebx, 1
        cmp ebx, ebp
        jb .op_lp

        // VPERMIL2PS/VPERMIL2PD 5th operand: 2-bit control immediate stored in op3.imm_or_disp
        movzx eax, word [r15 + t.X86Insn.mnemonic]
        cmp eax, tbl.MN_VPERMIL2PS
        je .fmt_vpermil2_imm
        cmp eax, tbl.MN_VPERMIL2PD
        jne .fmt_fin
    .fmt_vpermil2_imm:
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        mov rax, qword [r15 + t.X86Insn.operands + 96 + t.X86Operand.imm_or_disp]
        call _fmt_u64_hex

    .fmt_fin:
        mov byte [r12 + r14], 0
        mov rax, r14
        jmp .epilogue

    .ret_zero:
        xor eax, eax
    .epilogue:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
