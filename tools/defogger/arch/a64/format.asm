// tools/defogger/arch/a64/format.asm — Native x86-64 AArch64 instruction formatter
// Dependencies: tools/defogger/arch/a64/types.asm, tools/defogger/arch/a64/tables.asm
// Regions: text, rodata
// Host ISA: x86-64 (SysV AMD64 ABI, freestanding, zero OS calls, caller-owned buffers)

import "tools/defogger/arch/a64/types.asm" as t
import "tools/defogger/arch/a64/tables.asm" as tbl

if_arch x86
    bits 64
end

if_arch x86_64
    contract a64_format
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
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
    contract _fmt_u64_dec
        inputs    rax, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, r8, r9, flags
        stack_max 32
        stack_net 0
    end
    contract _fmt_s64_imm
        inputs    rax, rcx, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, r8, r9, flags
        stack_max 48
        stack_net 0
    end
    contract _fmt_reg
        inputs    rax, rcx, rdx, r8, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, rsi, r8..r11, flags
        stack_max 72
        stack_net 0
    end
    contract _fmt_sysreg
        inputs    rax, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, rsi, r8, r9, r10, flags
        stack_max 48
        stack_net 0
    end
    contract _fmt_fpimm8
        inputs    rax, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, r8, r9, r10, flags
        stack_max 56
        stack_net 0
    end
    contract _fmt_operand
        inputs    rdi, r12, r13, r14
        outputs   r14
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 112
        stack_net 0
    end
end

region rodata
    _fmt_s_trunc:  byte "<truncated>", 0
    _fmt_s_unk:    byte "<unknown>", 0
    _fmt_s_res:    byte "<reserved>", 0
    _fmt_s_badctx: byte "<bad_ctx>", 0
    _fmt_s_cm:     byte ", ", 0
    _fmt_s_xzr:    byte "xzr", 0
    _fmt_s_wzr:    byte "wzr", 0
    _fmt_s_sp:     byte "sp", 0
    _fmt_s_wsp:    byte "wsp", 0
    _fmt_s_fpzero: byte "#0.0", 0
    _fmt_s_0x:     byte "0x", 0
    _fmt_s_vl_op:  byte "{ ", 0
    _fmt_s_vl_cl:  byte " }", 0
    _fmt_s_mulvl:  byte ", mul vl", 0
    align 8
    _fmt_tbl_pat:
        byte "pow2",0,0,0,0
        byte "vl1",0,0,0,0,0
        byte "vl2",0,0,0,0,0
        byte "vl3",0,0,0,0,0
        byte "vl4",0,0,0,0,0
        byte "vl5",0,0,0,0,0
        byte "vl6",0,0,0,0,0
        byte "vl7",0,0,0,0,0
        byte "vl8",0,0,0,0,0
        byte "vl16",0,0,0,0
        byte "vl32",0,0,0,0
        byte "vl64",0,0,0,0
        byte "vl128",0,0,0
        byte "vl256",0,0,0
        byte "mul4",0,0,0,0
        byte "mul3",0,0,0,0
        byte "all",0,0,0,0,0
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
    // _fmt_u64_hex(rax=val, r12=buf, r13=max_len, r14=len) -> r14
    // Emits lowercase hex without 0x prefix
    // =========================================================================
    _fmt_u64_hex:
        sub rsp, 24
        lea r8, [rel _fmt_hex_dig]
        xor ecx, ecx
        test rax, rax
        jnz .fh_lp
        mov byte [rsp], '0'
        mov ecx, 1
        jmp .fh_out
    .fh_lp:
        test rax, rax
        jz .fh_out
        mov rdx, rax
        and edx, 15
        movzx edx, byte [r8 + rdx]
        mov byte [rsp + rcx], dl
        add ecx, 1
        shr rax, 4
        jmp .fh_lp
    .fh_out:
        sub ecx, 1
        js .fh_done
        movzx eax, byte [rsp + rcx]
        cmp r14, r13
        jae .fh_out
        mov byte [r12 + r14], al
        add r14, 1
        jmp .fh_out
    .fh_done:
        add rsp, 24
        ret

    // =========================================================================
    // _fmt_u64_dec(rax=val, r12=buf, r13=max_len, r14=len) -> r14
    // =========================================================================
    _fmt_u64_dec:
        sub rsp, 24
        xor ecx, ecx
        test rax, rax
        jnz .fd_lp
        mov byte [rsp], '0'
        mov ecx, 1
        jmp .fd_out
    .fd_lp:
        test rax, rax
        jz .fd_out
        xor edx, edx
        mov r8d, 10
        div r8
        add dl, '0'
        mov byte [rsp + rcx], dl
        add ecx, 1
        jmp .fd_lp
    .fd_out:
        sub ecx, 1
        js .fd_done
        movzx eax, byte [rsp + rcx]
        cmp r14, r13
        jae .fd_out
        mov byte [r12 + r14], al
        add r14, 1
        jmp .fd_out
    .fd_done:
        add rsp, 24
        ret

    // =========================================================================
    // _fmt_s64_imm(rax=val, rcx=opf_flags, r12..r14) -> r14
    // Formats #[-]0x... or #[-]dec according to OPF_HEX / OPF_SIGNED / OPF_NO_HASH
    // =========================================================================
    _fmt_s64_imm:
        push rbx
        mov rbx, rax
        mov r9d, ecx
        test r9d, t.OPF_NO_HASH
        jnz .fsi_noh
        mov al, '#'
        call _fmt_ch
    .fsi_noh:
        test r9d, t.OPF_SIGNED
        jz .fsi_pos
        test rbx, rbx
        jns .fsi_pos
        mov al, '-'
        call _fmt_ch
        neg rbx
    .fsi_pos:
        test r9d, t.OPF_HEX
        jz .fsi_dec
        mov al, '0'
        call _fmt_ch
        mov al, 'x'
        call _fmt_ch
        mov rax, rbx
        call _fmt_u64_hex
        pop rbx
        ret
    .fsi_dec:
        mov rax, rbx
        call _fmt_u64_dec
        pop rbx
        ret

    // =========================================================================
    // _fmt_reg(al=reg_class, cl=reg_id, dl=arr, r8b=lane, r12..r14) -> r14
    // =========================================================================
    _fmt_reg:
        push rbx
        push rbp
        movzx ebx, al               // reg_class
        movzx ebp, cl               // reg_id
        movzx r10d, dl              // arr
        movzx r11d, r8b             // lane
        push r10
        push r11

        cmp ebx, t.RC_X
        je .fr_x
        cmp ebx, t.RC_W
        je .fr_w
        cmp ebx, t.RC_XSP
        je .fr_xsp
        cmp ebx, t.RC_WSP
        je .fr_wsp
        cmp ebx, t.RC_B
        je .fr_b
        cmp ebx, t.RC_H
        je .fr_h
        cmp ebx, t.RC_S
        je .fr_s
        cmp ebx, t.RC_D
        je .fr_d
        cmp ebx, t.RC_Q
        je .fr_q
        cmp ebx, t.RC_V
        je .fr_v
        cmp ebx, t.RC_Z
        je .fr_z
        cmp ebx, t.RC_P
        je .fr_p
        cmp ebx, t.RC_ZA
        je .fr_za
        cmp ebx, t.RC_PN
        je .fr_pn
        cmp ebx, t.RC_ZT0
        je .fr_zt0
        jmp .fr_done

    .fr_x:
        cmp ebp, 31
        jne .fr_x_num
        lea rsi, [rel _fmt_s_xzr]
        call _fmt_cstr
        jmp .fr_done
    .fr_x_num:
        mov al, 'x'
        jmp .fr_emit_num

    .fr_w:
        cmp ebp, 31
        jne .fr_w_num
        lea rsi, [rel _fmt_s_wzr]
        call _fmt_cstr
        jmp .fr_done
    .fr_w_num:
        mov al, 'w'
        jmp .fr_emit_num

    .fr_xsp:
        cmp ebp, 31
        jne .fr_x_num
        lea rsi, [rel _fmt_s_sp]
        call _fmt_cstr
        jmp .fr_done

    .fr_wsp:
        cmp ebp, 31
        jne .fr_w_num
        lea rsi, [rel _fmt_s_wsp]
        call _fmt_cstr
        jmp .fr_done

    .fr_b:
        mov al, 'b'
        jmp .fr_emit_num
    .fr_h:
        mov al, 'h'
        jmp .fr_emit_num
    .fr_s:
        mov al, 's'
        jmp .fr_emit_num
    .fr_d:
        mov al, 'd'
        jmp .fr_emit_num
    .fr_q:
        mov al, 'q'
        jmp .fr_emit_num

    .fr_v:
        mov al, 'v'
        call _fmt_ch
        mov eax, ebp
        call _fmt_u64_dec
        mov rax, qword [rsp + 8]    // arr
        test eax, eax
        jz .fr_v_lane
        cmp eax, t.ARR_2H
        ja .fr_v_lane
        push rax
        mov al, '.'
        call _fmt_ch
        pop rax
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
    .fr_v_lane:
        mov rax, qword [rsp]        // lane
        cmp eax, t.LANE_NONE
        je .fr_done
        push rax
        mov al, '['
        call _fmt_ch
        pop rax
        call _fmt_u64_dec
        mov al, ']'
        call _fmt_ch
        jmp .fr_done

    .fr_z:
        mov al, 'z'
        call _fmt_ch
        mov eax, ebp
        call _fmt_u64_dec
        mov rax, qword [rsp + 8]    // arr
        test eax, eax
        jz .fr_v_lane
        cmp eax, t.ARR_Q
        ja .fr_v_lane
        push rax
        mov al, '.'
        call _fmt_ch
        pop rax
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fr_v_lane

    .fr_pn:
        mov al, 'p'
        call _fmt_ch
        mov al, 'n'
        call _fmt_ch
        jmp .fr_p_num

    .fr_zt0:
        mov al, 'z'
        call _fmt_ch
        mov al, 't'
        call _fmt_ch
        mov al, '0'
        call _fmt_ch
        jmp .fr_v_lane

    .fr_p:
        mov al, 'p'
        call _fmt_ch
    .fr_p_num:
        mov eax, ebp
        call _fmt_u64_dec
        mov rax, qword [rsp + 8]    // arr
        test eax, eax
        jz .fr_v_lane
        cmp eax, t.ARR_P_Z
        jb .fr_p_dot
        cmp eax, t.ARR_P_M
        ja .fr_v_lane
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fr_done
    .fr_p_dot:
        push rax
        mov al, '.'
        call _fmt_ch
        pop rax
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fr_v_lane

    .fr_za:
        mov al, 'z'
        call _fmt_ch
        mov al, 'a'
        call _fmt_ch
        mov eax, ebp
        call _fmt_u64_dec
        mov rax, qword [rsp + 8]
        test eax, eax
        jz .fr_done
        cmp eax, t.ARR_Q
        ja .fr_done
        push rax
        mov al, '.'
        call _fmt_ch
        pop rax
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fr_done

    .fr_emit_num:
        call _fmt_ch
        mov eax, ebp
        call _fmt_u64_dec

    .fr_done:
        add rsp, 16
        pop rbp
        pop rbx
        ret

    // =========================================================================
    // _fmt_sysreg(eax=enc15, r12..r14) -> r14
    // Binary search tbl_sysreg_enc[0..SYSREG_COUNT-1]; fallback s<op0>_<op1>_c<n>_c<m>_<op2>
    // enc15 = ((op0-2)<<14) | (op1<<11) | (crn<<7) | (crm<<3) | op2
    // =========================================================================
    _fmt_sysreg:
        push rbx
        mov ebx, eax
        and ebx, 0x1FFFF                    // bit 16 = op0<2 (LO), bit 15 = is_write, bits 14:0 = enc15
        test ebx, 0x10000
        jnz .fsr_generic_lo

        // Binary search
        xor ecx, ecx                        // lo = 0
        mov edx, tbl.SYSREG_COUNT - 1       // hi = N - 1
        lea r8, [rel tbl.tbl_sysreg_enc]
    .fsr_bs:
        cmp ecx, edx
        jg .fsr_generic
        mov r9d, ecx
        add r9d, edx
        shr r9d, 1                          // mid
        movzx r10d, word [r8 + r9 * 2]
        mov eax, ebx
        and eax, 0x7FFF
        cmp r10d, eax
        je .fsr_found
        jb .fsr_hi
        lea edx, [r9d - 1]
        jmp .fsr_bs
    .fsr_hi:
        lea ecx, [r9d + 1]
        jmp .fsr_bs

    .fsr_found:
        lea r8, [rel tbl.tbl_sysreg_rw]
        movzx eax, byte [r8 + r9]
        mov ecx, 1
        test ebx, 0x8000
        jz .fsr_chk_rw
        mov ecx, 2
    .fsr_chk_rw:
        test eax, ecx
        jz .fsr_generic
        lea r8, [rel tbl.tbl_sysreg_off]
        movzx eax, word [r8 + r9 * 2]
        lea rsi, [rel tbl.tbl_sysreg_pool]
        add rsi, rax
        call _fmt_cstr
        pop rbx
        ret

    .fsr_generic_lo:
        and ebx, 0x7FFF
        mov al, 's'
        call _fmt_ch
        mov eax, ebx
        shr eax, 14                         // op0 (0 or 1)
        call _fmt_u64_dec
        jmp .fsr_gen_rest

    .fsr_generic:
        and ebx, 0x7FFF
        mov al, 's'
        call _fmt_ch
        mov eax, ebx
        shr eax, 14
        add eax, 2                          // op0 (2 or 3)
        call _fmt_u64_dec
    .fsr_gen_rest:
        mov al, '_'
        call _fmt_ch
        mov eax, ebx
        shr eax, 11
        and eax, 7                          // op1
        call _fmt_u64_dec
        mov al, '_'
        call _fmt_ch
        mov al, 'c'
        call _fmt_ch
        mov eax, ebx
        shr eax, 7
        and eax, 15                         // crn
        call _fmt_u64_dec
        mov al, '_'
        call _fmt_ch
        mov al, 'c'
        call _fmt_ch
        mov eax, ebx
        shr eax, 3
        and eax, 15                         // crm
        call _fmt_u64_dec
        mov al, '_'
        call _fmt_ch
        mov eax, ebx
        and eax, 7                          // op2
        call _fmt_u64_dec
        pop rbx
        ret

    // =========================================================================
    // _fmt_fpimm8(eax=imm8, r12..r14) -> r14
    // Formats AArch64 8-bit floating-point immediate:
    //   sign = imm8[7], exp = ((imm8[6]^1)<<2 | imm8[5:4]) - 3 (range -3..4)
    //   val = (-1)^sign * (16 + (imm8 & 15)) / 16 * 2^exp
    // Scaled by 10^8 -> exact integer + 8 fractional digits (matches llvm-objdump)
    // =========================================================================
    _fmt_fpimm8:
        push rbx
        mov ebx, eax
        mov al, '#'
        call _fmt_ch
        test ebx, 0x80
        jz .ffp_pos
        mov al, '-'
        call _fmt_ch
    .ffp_pos:
        // numerator = (16 + (imm8 & 15)) * 100000000
        mov eax, ebx
        and eax, 15
        add eax, 16
        imul rax, rax, 100000000
        // exp_raw = ((imm8>>4) & 7) ^ 4  -> 0..7 represents 2^(exp_raw - 3)
        // Total power of 2 = exp_raw - 7 (range -7..0), i.e., shift right by (7 - exp_raw)
        mov ecx, ebx
        shr ecx, 4
        and ecx, 7
        xor ecx, 4                          // 0..7
        mov edx, 7
        sub edx, ecx                        // shift right 0..7
        mov ecx, edx
        shr rax, cl                         // rax = value * 10^8

        // Split integer and fractional parts
        xor edx, edx
        mov r8d, 100000000
        div r8                              // rax = int_part, rdx = frac_part (0..99999999)
        push rdx
        call _fmt_u64_dec
        mov al, '.'
        call _fmt_ch
        pop rax                             // frac_part

        // Emit 8 digits (always at least 1 digit, trim trailing zeros beyond 1)
        sub rsp, 16
        mov ecx, 7
    .ffp_flp:
        xor edx, edx
        mov r8d, 10
        div r8
        add dl, '0'
        mov byte [rsp + rcx], dl
        sub ecx, 1
        jns .ffp_flp

        // Find last non-'0' (keep at least index 0)
        mov r9d, 7
    .ffp_trim:
        test r9d, r9d
        jz .ffp_emit
        cmp byte [rsp + r9], '0'
        jne .ffp_emit
        sub r9d, 1
        jmp .ffp_trim
    .ffp_emit:
        xor ecx, ecx
    .ffp_elp:
        cmp ecx, r9d
        ja .ffp_done
        movzx eax, byte [rsp + rcx]
        call _fmt_ch
        add ecx, 1
        jmp .ffp_elp
    .ffp_done:
        add rsp, 16
        pop rbx
        ret

    // =========================================================================
    // _fmt_operand(rdi=A64Operand*, r12..r14) -> r14
    // =========================================================================
    _fmt_operand:
        push rbx
        push rbp
        mov rbx, rdi
        movzx eax, byte [rbx + t.A64Operand.kind]

        cmp eax, t.OP_REG
        je .fo_reg
        cmp eax, t.OP_IMM
        je .fo_imm
        cmp eax, t.OP_FPIMM
        je .fo_fpimm
        cmp eax, t.OP_MEM
        je .fo_mem
        cmp eax, t.OP_REL
        je .fo_rel
        cmp eax, t.OP_COND
        je .fo_cond
        cmp eax, t.OP_SYSREG
        je .fo_sysreg
        cmp eax, t.OP_BARRIER
        je .fo_bar
        cmp eax, t.OP_PRFOP
        je .fo_prf
        cmp eax, t.OP_PSTATE
        je .fo_pstate
        cmp eax, t.OP_VLIST
        je .fo_vlist
        cmp eax, t.OP_SYSOP
        je .fo_sysop
        cmp eax, t.OP_BTI
        je .fo_bti
        cmp eax, t.OP_CR
        je .fo_cr
        cmp eax, t.OP_ZA_SLICE
        je .fo_za_slice
        cmp eax, t.OP_P_IDX
        je .fo_p_idx
        cmp eax, t.OP_VLX
        je .fo_vlx
        cmp eax, t.OP_PATTERN
        je .fo_pat
        cmp eax, t.OP_MUL_IMM
        je .fo_mul_imm
        jmp .fo_done

    .fo_reg:
        movzx eax, byte [rbx + t.A64Operand.reg_class]
        movzx ecx, byte [rbx + t.A64Operand.reg_id]
        movzx edx, byte [rbx + t.A64Operand.arr]
        movzx r8d, byte [rbx + t.A64Operand.lane]
        call _fmt_reg
        test word [rbx + t.A64Operand.flags], t.OPF_BANG
        jz .fo_reg_sh
        mov al, '!'
        call _fmt_ch
    .fo_reg_sh:
        movzx eax, byte [rbx + t.A64Operand.shift_type]
        test eax, eax
        jz .fo_done
        cmp eax, t.SH_SXTX
        ja .fo_done
        push rax
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        pop rax
        shl eax, 3
        lea rsi, [rel tbl.tbl_shift_names]
        add rsi, rax
        call _fmt_cstr
        movzx eax, byte [rbx + t.A64Operand.shift_amt]
        cmp eax, t.SH_OMIT
        je .fo_done
        push rax
        mov al, ' '
        call _fmt_ch
        mov al, '#'
        call _fmt_ch
        pop rax
        call _fmt_u64_dec
        jmp .fo_done

    .fo_imm:
        mov rax, qword [rbx + t.A64Operand.imm]
        movzx ecx, word [rbx + t.A64Operand.flags]
        call _fmt_s64_imm
        movzx eax, byte [rbx + t.A64Operand.shift_type]
        test eax, eax
        jz .fo_done
        cmp eax, t.SH_SXTX
        ja .fo_done
        push rax
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        pop rax
        shl eax, 3
        lea rsi, [rel tbl.tbl_shift_names]
        add rsi, rax
        call _fmt_cstr
        movzx eax, byte [rbx + t.A64Operand.shift_amt]
        cmp eax, t.SH_OMIT
        je .fo_done
        push rax
        mov al, ' '
        call _fmt_ch
        mov al, '#'
        call _fmt_ch
        pop rax
        call _fmt_u64_dec
        jmp .fo_done

    .fo_fpimm:
        movzx eax, word [rbx + t.A64Operand.flags]
        test eax, t.OPF_FP_ZERO
        jz .fo_fp8
        lea rsi, [rel _fmt_s_fpzero]
        call _fmt_cstr
        jmp .fo_done
    .fo_fp8:
        mov rax, qword [rbx + t.A64Operand.imm]
        and eax, 0xFF
        call _fmt_fpimm8
        jmp .fo_done

    .fo_mem:
        movzx ebp, byte [rbx + t.A64Operand.mem_mode]
        cmp ebp, t.MEM_LITERAL
        je .fo_rel
        mov al, '['
        call _fmt_ch
        mov eax, t.RC_XSP
        xor edx, edx
        test byte [rbx + t.A64Operand.mem_flags], t.MEMF_SVE_BASE
        jz .fo_mem_bgo
        mov eax, t.RC_Z
        movzx edx, byte [rbx + t.A64Operand.arr]
    .fo_mem_bgo:
        movzx ecx, byte [rbx + t.A64Operand.mem_base]
        mov r8d, t.LANE_NONE
        call _fmt_reg
        cmp ebp, t.MEM_POST
        je .fo_mem_post
        cmp ebp, t.MEM_REG
        je .fo_mem_reg
        // MEM_OFFSET or MEM_PRE
        movzx eax, byte [rbx + t.A64Operand.mem_flags]
        test eax, t.MEMF_HAS_IMM
        jz .fo_mem_cl
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        mov rax, qword [rbx + t.A64Operand.imm]
        movzx ecx, word [rbx + t.A64Operand.flags]
        call _fmt_s64_imm
        test word [rbx + t.A64Operand.flags], t.OPF_MUL_VL
        jz .fo_mem_cl
        lea rsi, [rel _fmt_s_mulvl]
        call _fmt_cstr
    .fo_mem_cl:
        mov al, ']'
        call _fmt_ch
        cmp ebp, t.MEM_PRE
        jne .fo_done
        mov al, '!'
        call _fmt_ch
        jmp .fo_done

    .fo_mem_post:
        mov al, ']'
        call _fmt_ch
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        movzx eax, byte [rbx + t.A64Operand.mem_flags]
        test eax, t.MEMF_POST_REG
        jnz .fo_mem_post_reg
        mov rax, qword [rbx + t.A64Operand.imm]
        movzx ecx, word [rbx + t.A64Operand.flags]
        call _fmt_s64_imm
        jmp .fo_done
    .fo_mem_post_reg:
        mov eax, t.RC_X
        movzx ecx, byte [rbx + t.A64Operand.mem_index]
        xor edx, edx
        mov r8d, t.LANE_NONE
        call _fmt_reg
        jmp .fo_done

    .fo_mem_reg:
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        movzx eax, byte [rbx + t.A64Operand.mem_flags]
        test eax, t.MEMF_SVE_IDX
        jnz .fo_mem_sve_idx
        mov edx, t.RC_X
        test eax, t.MEMF_IDX_32
        jz .fo_mr_idx
        mov edx, t.RC_W
    .fo_mr_idx:
        mov eax, edx
        movzx ecx, byte [rbx + t.A64Operand.mem_index]
        xor edx, edx
        mov r8d, t.LANE_NONE
        call _fmt_reg
        jmp .fo_mr_ext
    .fo_mem_sve_idx:
        mov eax, t.RC_Z
        movzx ecx, byte [rbx + t.A64Operand.mem_index]
        movzx edx, byte [rbx + t.A64Operand.arr]
        mov r8d, t.LANE_NONE
        call _fmt_reg
    .fo_mr_ext:
        movzx eax, byte [rbx + t.A64Operand.shift_type]
        test eax, eax
        jz .fo_mr_cl
        cmp eax, t.SH_SXTX
        ja .fo_mr_cl
        push rax
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        pop rax
        shl eax, 3
        lea rsi, [rel tbl.tbl_shift_names]
        add rsi, rax
        call _fmt_cstr
        movzx eax, byte [rbx + t.A64Operand.mem_flags]
        test eax, t.MEMF_EXT_SH
        jz .fo_mr_cl
        mov al, ' '
        call _fmt_ch
        mov al, '#'
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.shift_amt]
        call _fmt_u64_dec
    .fo_mr_cl:
        mov al, ']'
        call _fmt_ch
        jmp .fo_done

    .fo_rel:
        lea rsi, [rel _fmt_s_0x]
        call _fmt_cstr
        mov rax, qword [rbx + t.A64Operand.imm]
        call _fmt_u64_hex
        jmp .fo_done

    .fo_cond:
        mov rax, qword [rbx + t.A64Operand.imm]
        and eax, 15
        shl eax, 2
        lea rsi, [rel tbl.tbl_cond_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done

    .fo_sysreg:
        movzx eax, word [rbx + t.A64Operand.sysreg_id]
        movzx ecx, word [rbx + t.A64Operand.flags]
        test ecx, t.OPF_SYSREG_W
        jz .fo_sr_lo
        or eax, 0x8000
    .fo_sr_lo:
        test ecx, t.OPF_SYSREG_LO
        jz .fo_sr_call
        or eax, 0x10000
    .fo_sr_call:
        call _fmt_sysreg
        jmp .fo_done

    .fo_bar:
        mov rax, qword [rbx + t.A64Operand.imm]
        and eax, 15
        mov r8d, eax
        shl eax, 3
        lea rsi, [rel tbl.tbl_bar_names]
        add rsi, rax
        cmp byte [rsi], 0
        je .fo_bar_imm
        call _fmt_cstr
        jmp .fo_done
    .fo_bar_imm:
        mov al, '#'
        call _fmt_ch
        lea rsi, [rel _fmt_s_0x]
        call _fmt_cstr
        mov eax, r8d
        call _fmt_u64_hex
        jmp .fo_done

    .fo_prf:
        mov rax, qword [rbx + t.A64Operand.imm]
        test word [rbx + t.A64Operand.flags], t.OPF_RPRFM
        jnz .fo_rprf
        test word [rbx + t.A64Operand.flags], t.OPF_SVE_PRF
        jnz .fo_sve_prf
        and eax, 31
        mov r8d, eax
        imul eax, eax, 12
        lea rsi, [rel tbl.tbl_prfop_names]
        add rsi, rax
        cmp byte [rsi], 0
        je .fo_prf_imm
        call _fmt_cstr
        jmp .fo_done
    .fo_sve_prf:
        and eax, 15
        mov r8d, eax
        cmp eax, 5
        jbe .fo_sve_prf_ok
        cmp eax, 8
        jb .fo_prf_imm
        cmp eax, 13
        ja .fo_prf_imm
        add eax, 8                          // map 8..13 -> 16..21 (pstl1keep..pstl3strm)
    .fo_sve_prf_ok:
        imul eax, eax, 12
        lea rsi, [rel tbl.tbl_prfop_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done
    .fo_rprf:
        and eax, 63
        mov r8d, eax
        cmp eax, 5
        ja .fo_prf_imm
        shl eax, 3
        lea rsi, [rel tbl.tbl_rprfm_names]
        add rsi, rax
        cmp byte [rsi], 0
        je .fo_prf_imm
        call _fmt_cstr
        jmp .fo_done
    .fo_prf_imm:
        mov al, '#'
        call _fmt_ch
        lea rsi, [rel _fmt_s_0x]
        call _fmt_cstr
        mov eax, r8d
        call _fmt_u64_hex
        jmp .fo_done

    .fo_pstate:
        movzx eax, word [rbx + t.A64Operand.sysreg_id]
        cmp eax, 12
        ja .fo_done
        imul eax, eax, 12
        lea rsi, [rel tbl.tbl_pstate_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done

    .fo_vlist:
        lea rsi, [rel _fmt_s_vl_op]
        call _fmt_cstr
        movzx ebp, byte [rbx + t.A64Operand.lane]   // count 1..4
        test word [rbx + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jz .fo_vl_norange
        cmp ebp, 3
        jb .fo_vl_norange
        // Dash range only if no wrap past z31 (reg_id + count <= 32)
        movzx eax, byte [rbx + t.A64Operand.reg_id]
        add eax, ebp
        cmp eax, 32
        ja .fo_vl_norange
        // Dash range: { zN.t - zM.t }
        movzx eax, byte [rbx + t.A64Operand.reg_class]
        movzx ecx, byte [rbx + t.A64Operand.reg_id]
        movzx edx, byte [rbx + t.A64Operand.arr]
        mov r8d, t.LANE_NONE
        call _fmt_reg
        mov al, ' '
        call _fmt_ch
        mov al, '-'
        call _fmt_ch
        mov al, ' '
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.reg_class]
        movzx ecx, byte [rbx + t.A64Operand.reg_id]
        lea ecx, [ecx + ebp - 1]
        and ecx, 31
        movzx edx, byte [rbx + t.A64Operand.arr]
        mov r8d, t.LANE_NONE
        call _fmt_reg
        jmp .fo_vl_end
    .fo_vl_norange:
        xor r11d, r11d
    .fo_vl_lp:
        cmp r11d, ebp
        jae .fo_vl_end
        test r11d, r11d
        jz .fo_vl_nocomma
        push r11
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        pop r11
    .fo_vl_nocomma:
        push r11
        mov eax, r11d
        test word [rbx + t.A64Operand.flags], t.OPF_VLIST_STRIDE
        jz .fo_vl_step1
        imul eax, dword [rbx + t.A64Operand.aux]
    .fo_vl_step1:
        movzx ecx, byte [rbx + t.A64Operand.reg_id]
        add ecx, eax
        and ecx, 31
        movzx eax, byte [rbx + t.A64Operand.reg_class]
        movzx edx, byte [rbx + t.A64Operand.arr]
        mov r8d, t.LANE_NONE
        call _fmt_reg
        pop r11
        add r11d, 1
        jmp .fo_vl_lp
    .fo_vl_end:
        lea rsi, [rel _fmt_s_vl_cl]
        call _fmt_cstr
        movzx eax, word [rbx + t.A64Operand.flags]
        test eax, t.OPF_VLIST_EL
        jz .fo_done
        mov al, '['
        call _fmt_ch
        mov rax, qword [rbx + t.A64Operand.aux]
        call _fmt_u64_dec
        mov al, ']'
        call _fmt_ch
        jmp .fo_done

    .fo_sysop:
        movzx eax, word [rbx + t.A64Operand.sysreg_id]
        test eax, 0x8000
        jnz .fo_hintarg
        cmp eax, tbl.SYSOP_COUNT
        jae .fo_done
        lea r8, [rel tbl.tbl_sysop_off]
        movzx eax, word [r8 + rax * 2]
        lea rsi, [rel tbl.tbl_sysop_pool]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done
    .fo_hintarg:
        and eax, 0x7FFF
        lea rsi, [rel tbl.tbl_hint_arg_pool]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done

    .fo_bti:
        mov rax, qword [rbx + t.A64Operand.imm]
        cmp eax, 4
        ja .fo_done
        shl eax, 2
        lea rsi, [rel tbl.tbl_bti_names]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done

    .fo_cr:
        mov al, 'c'
        call _fmt_ch
        mov rax, qword [rbx + t.A64Operand.imm]
        and eax, 15
        call _fmt_u64_dec
        jmp .fo_done

    .fo_za_slice:
        // mem_flags:
        //   bit0: 0=h, 1=v (when bit2==0)
        //   bit1: wrap in { ... }
        //   bit2: 1=ZA array ("za.<arr>[w<8+lane>, ...]"), 0=ZA tile ("za<reg_id><h|v>.<arr>[w<12+lane>, ...]")
        //   bit3: 1=hex range "0x<imm>:0x<imm+aux>"
        //   bits[5:4]: 1=", vgx2", 2=", vgx4"
        test byte [rbx + t.A64Operand.mem_flags], 2
        jz .fzs_nb1
        mov al, '{'
        call _fmt_ch
    .fzs_nb1:
        mov al, 'z'
        call _fmt_ch
        mov al, 'a'
        call _fmt_ch
        test byte [rbx + t.A64Operand.mem_flags], 4
        jnz .fzs_dot
        movzx eax, byte [rbx + t.A64Operand.reg_id]
        call _fmt_u64_dec
        mov al, 'h'
        test byte [rbx + t.A64Operand.mem_flags], 1
        jz .fzs_hv
        mov al, 'v'
    .fzs_hv:
        call _fmt_ch
    .fzs_dot:
        movzx eax, byte [rbx + t.A64Operand.arr]
        test eax, eax
        jz .fzs_nodot
        mov al, '.'
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.arr]
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
    .fzs_nodot:
        mov al, '['
        call _fmt_ch
        mov al, 'w'
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.lane]
        test byte [rbx + t.A64Operand.mem_flags], 0x40
        jnz .fzs_w12
        test byte [rbx + t.A64Operand.mem_flags], 4
        jnz .fzs_w8
    .fzs_w12:
        add eax, 12
        jmp .fzs_wgo
    .fzs_w8:
        add eax, 8
    .fzs_wgo:
        call _fmt_u64_dec
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        test byte [rbx + t.A64Operand.mem_flags], 8
        jnz .fzs_range
        mov rax, qword [rbx + t.A64Operand.imm]
        call _fmt_u64_dec
        jmp .fzs_vgx
    .fzs_range:
        lea rsi, [rel _fmt_s_0x]
        call _fmt_cstr
        mov rax, qword [rbx + t.A64Operand.imm]
        call _fmt_u64_hex
        mov al, ':'
        call _fmt_ch
        lea rsi, [rel _fmt_s_0x]
        call _fmt_cstr
        mov rax, qword [rbx + t.A64Operand.imm]
        add rax, qword [rbx + t.A64Operand.aux]
        call _fmt_u64_hex
    .fzs_vgx:
        movzx eax, byte [rbx + t.A64Operand.mem_flags]
        shr eax, 4
        and eax, 3
        test eax, eax
        jz .fzs_cl
        push rax
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        mov al, 'v'
        call _fmt_ch
        mov al, 'g'
        call _fmt_ch
        mov al, 'x'
        call _fmt_ch
        pop rax
        shl eax, 1                          // 1->2, 2->4
        call _fmt_u64_dec
    .fzs_cl:
        mov al, ']'
        call _fmt_ch
        test byte [rbx + t.A64Operand.mem_flags], 2
        jz .fo_done
        mov al, '}'
        call _fmt_ch
        jmp .fo_done

    .fo_p_idx:
        // p<reg_id>.<arr>[w<lane+12>, <imm>]
        mov al, 'p'
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.reg_id]
        call _fmt_u64_dec
        mov al, '.'
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.arr]
        shl eax, 2
        lea rsi, [rel tbl.tbl_arr_names]
        add rsi, rax
        call _fmt_cstr
        mov al, '['
        call _fmt_ch
        mov al, 'w'
        call _fmt_ch
        movzx eax, byte [rbx + t.A64Operand.lane]
        add eax, 12
        call _fmt_u64_dec
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
        mov rax, qword [rbx + t.A64Operand.imm]
        call _fmt_u64_dec
        mov al, ']'
        call _fmt_ch
        jmp .fo_done

    .fo_vlx:
        mov al, 'v'
        call _fmt_ch
        mov al, 'l'
        call _fmt_ch
        mov al, 'x'
        call _fmt_ch
        mov rax, qword [rbx + t.A64Operand.imm]
        call _fmt_u64_dec
        jmp .fo_done

    .fo_pat:
        mov rax, qword [rbx + t.A64Operand.imm]
        and eax, 31
        cmp eax, 13
        jbe .fo_pat_tbl
        cmp eax, 29
        jae .fo_pat_hi
        mov al, '#'
        call _fmt_ch
        mov rax, qword [rbx + t.A64Operand.imm]
        and eax, 31
        call _fmt_u64_dec
        jmp .fo_done
    .fo_pat_hi:
        sub eax, 15                         // 29->14(mul4), 30->15(mul3), 31->16(all)
    .fo_pat_tbl:
        shl eax, 3
        lea rsi, [rel _fmt_tbl_pat]
        add rsi, rax
        call _fmt_cstr
        jmp .fo_done

    .fo_mul_imm:
        mov al, 'm'
        call _fmt_ch
        mov al, 'u'
        call _fmt_ch
        mov al, 'l'
        call _fmt_ch
        mov al, ' '
        call _fmt_ch
        mov rax, qword [rbx + t.A64Operand.imm]
        mov ecx, t.OPF_HEX
        call _fmt_s64_imm

    .fo_done:
        pop rbp
        pop rbx
        ret

    // =========================================================================
    // a64_format(rdi=A64Insn*, rsi=syntax, rdx=out_buf*, rcx=out_cap) -> rax=len
    // =========================================================================
    a64_format:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15

        test rdx, rdx
        jz .af_zero
        test rcx, rcx
        jz .af_zero

        mov r15, rdi                    // insn*
        mov r12, rdx                    // out_buf
        lea r13, [rcx - 1]              // max_len (reserve NUL)
        xor r14d, r14d                  // len = 0

        test r15, r15
        jz .af_badctx

        movzx eax, byte [r15 + t.A64Insn.status]
        test eax, eax
        jz .af_ok
        cmp eax, t.A64_ERR_TRUNCATED
        je .af_trunc
        cmp eax, t.A64_ERR_UNKNOWN
        je .af_unk
        cmp eax, t.A64_ERR_RESERVED
        je .af_res
    .af_badctx:
        lea rsi, [rel _fmt_s_badctx]
        call _fmt_cstr
        jmp .af_nul
    .af_trunc:
        lea rsi, [rel _fmt_s_trunc]
        call _fmt_cstr
        jmp .af_nul
    .af_unk:
        lea rsi, [rel _fmt_s_unk]
        call _fmt_cstr
        jmp .af_nul
    .af_res:
        lea rsi, [rel _fmt_s_res]
        call _fmt_cstr
        jmp .af_nul

    .af_ok:
        // Mnemonic string
        movzx eax, word [r15 + t.A64Insn.mnemonic]
        cmp eax, tbl.MN_COUNT
        jae .af_unk
        lea r8, [rel tbl.tbl_mnem_off]
        movzx eax, word [r8 + rax * 2]
        lea rsi, [rel tbl.tbl_mnem_pool]
        add rsi, rax
        call _fmt_cstr

        // Optional .<cond> suffix (b.eq, bc.ne)
        movzx eax, word [r15 + t.A64Insn.insn_flags]
        test eax, t.IF_COND_SUFFIX
        jz .af_ops
        mov al, '.'
        call _fmt_ch
        movzx eax, byte [r15 + t.A64Insn.cc]
        and eax, 15
        shl eax, 2
        lea rsi, [rel tbl.tbl_cond_names]
        add rsi, rax
        call _fmt_cstr

    .af_ops:
        movzx ebx, byte [r15 + t.A64Insn.op_count]
        test ebx, ebx
        jz .af_nul
        cmp ebx, t.A64_MAX_OPERANDS
        jbe .af_ops_go
        mov ebx, t.A64_MAX_OPERANDS
    .af_ops_go:
        mov al, ' '
        call _fmt_ch

        xor ebp, ebp                    // i = 0
    .af_op_lp:
        cmp ebp, ebx
        jae .af_nul
        test ebp, ebp
        jz .af_op_nc
        lea rsi, [rel _fmt_s_cm]
        call _fmt_cstr
    .af_op_nc:
        mov eax, ebp
        shl eax, 5                      // i * 32
        lea rdi, [r15 + t.A64Insn.operands]
        add rdi, rax
        call _fmt_operand
        add ebp, 1
        jmp .af_op_lp

    .af_nul:
        mov byte [r12 + r14], 0
        mov rax, r14
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    .af_zero:
        xor eax, eax
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
