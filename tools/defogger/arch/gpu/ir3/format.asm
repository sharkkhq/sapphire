// tools/defogger/arch/gpu/ir3/format.asm — Layer 1: Native x86-64 Adreno A7xx ir3 Formatter
// Dependencies: tools/defogger/arch/gpu/ir3/types.asm, tools/defogger/arch/gpu/ir3/tables.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "defogger/arch/gpu/ir3/types.asm" as it
import "defogger/arch/gpu/ir3/tables.asm" as itbl

bits 64

// ============================================================================
// Machine-Checkable Contracts (SysV AMD64 ABI)
// ============================================================================

contract ir3_fmt_ch
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract ir3_fmt_str
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, flags
    stack_max 0
    stack_net 0
end

contract ir3_fmt_u64_dec
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 48
    stack_net 0
end

contract ir3_fmt_i64_dec
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 64
    stack_net 0
end

contract ir3_fmt_type
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, flags
    stack_max 16
    stack_net 0
end

contract ir3_fmt_op
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 96
    stack_net 0
end

contract ir3_format
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

// ============================================================================
// Read-only Strings
// ============================================================================

region rodata
    align 4

s_trunc:     byte "<truncated>", 0
s_unk:       byte "<unknown>", 0
s_inv:       byte "<invalid>", 0
s_bad:       byte "<bad_ctx>", 0
s_sy:        byte "(sy)", 0
s_ss:        byte "(ss)", 0
s_jp:        byte "(jp)", 0
s_rpt:       byte "(rpt", 0
s_sat:       byte "(sat)", 0
s_ei:        byte "(ei)", 0
s_even:      byte "(even)", 0
s_posinf:    byte "(pos_infinity)", 0
s_neginf:    byte "(neg_infinity)", 0
s_atom_mid:  byte ".untyped.1d.", 0
s_atom_end:  byte ".1.g", 0
s_neg:       byte "(neg)", 0
s_abs:       byte "(abs)", 0
s_comma:     byte ", ", 0
s_hr:        byte "hr", 0
s_hc:        byte "hc", 0
s_a0x:       byte "a0.x", 0
s_a1x:       byte "a1.x", 0
s_rel_r:     byte "r<a0.x+", 0
s_rel_c:     byte "c<a0.x+", 0
s_t_f16:     byte "f16", 0
s_t_f32:     byte "f32", 0
s_t_u16:     byte "u16", 0
s_t_u32:     byte "u32", 0
s_t_s16:     byte "s16", 0
s_t_s32:     byte "s32", 0
s_t_u8:      byte "u8", 0
s_t_s8:      byte "s8", 0
s_c_lt:      byte ".lt", 0
s_c_le:      byte ".le", 0
s_c_gt:      byte ".gt", 0
s_c_ge:      byte ".ge", 0
s_c_eq:      byte ".eq", 0
s_c_ne:      byte ".ne", 0
s_chans:     byte "xyzw"
s_mspaces:   byte "glp"
end

// ============================================================================
// Implementation
// ============================================================================

region text
    align 16

ir3_fmt_ch:
    lea rax, [rdx + 1]
    cmp rax, rsi
    jae .skip
    mov byte [rdi + rdx], cl
    mov rdx, rax
.skip:
    ret

ir3_fmt_str:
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

ir3_fmt_u64_dec:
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

ir3_fmt_i64_dec:
    test rcx, rcx
    jns .pos
    push rcx
    mov cl, '-'
    call ir3_fmt_ch
    pop rcx
    neg rcx
.pos:
    call ir3_fmt_u64_dec
    ret

// ir3_fmt_type(rdi=buf, rsi=cap, rdx=pos, ecx=type_id(0..7)) -> rdx
ir3_fmt_type:
    and ecx, 7
    lea rax, [rel s_t_f16]
    cmp ecx, 0
    je .go
    lea rax, [rel s_t_f32]
    cmp ecx, 1
    je .go
    lea rax, [rel s_t_u16]
    cmp ecx, 2
    je .go
    lea rax, [rel s_t_u32]
    cmp ecx, 3
    je .go
    lea rax, [rel s_t_s16]
    cmp ecx, 4
    je .go
    lea rax, [rel s_t_s32]
    cmp ecx, 5
    je .go
    lea rax, [rel s_t_u8]
    cmp ecx, 6
    je .go
    lea rax, [rel s_t_s8]
.go:
    mov rcx, rax
    call ir3_fmt_str
    ret

// ir3_fmt_op(rdi=buf, rsi=cap, rdx=pos, rcx=Ir3Operand*) -> rdx
ir3_fmt_op:
    frame save rbx, r12 align 16
        mov r12, rcx
        movzx ebx, byte [r12 + it.Ir3Operand.mods]
        test ebx, it.IMOD_INV
        jz .no_inv
        mov cl, '!'
        call ir3_fmt_ch
.no_inv:
        test ebx, it.IMOD_NEG
        jz .no_neg
        lea rcx, [rel s_neg]
        call ir3_fmt_str
.no_neg:
        test ebx, it.IMOD_ABS
        jz .no_abs
        lea rcx, [rel s_abs]
        call ir3_fmt_str
.no_abs:
        movzx eax, byte [r12 + it.Ir3Operand.kind]
        cmp eax, it.IOP_REG
        je .f_reg
        cmp eax, it.IOP_IMM
        je .f_imm
        cmp eax, it.IOP_REL
        je .f_rel
        cmp eax, it.IOP_MEM
        je .f_mem
        cmp eax, it.IOP_TEX
        je .f_tex
        cmp eax, it.IOP_SAMP
        je .f_samp
        cmp eax, it.IOP_REG_REL
        je .f_reg_rel
        jmp .done

.f_reg:
        movzx eax, byte [r12 + it.Ir3Operand.reg_file]
        movzx ebx, word [r12 + it.Ir3Operand.reg_id]
        cmp eax, it.IRF_R
        je .rf_r
        cmp eax, it.IRF_HR
        je .rf_hr
        cmp eax, it.IRF_C
        je .rf_c
        cmp eax, it.IRF_HC
        je .rf_hc
        cmp eax, it.IRF_P
        je .rf_p
        // IRF_A
        lea rcx, [rel s_a0x]
        test ebx, 4
        jz .rf_a_go
        lea rcx, [rel s_a1x]
.rf_a_go:
        call ir3_fmt_str
        jmp .done

.rf_r:
        mov cl, 'r'
        call ir3_fmt_ch
        jmp .rf_num_comp
.rf_hr:
        lea rcx, [rel s_hr]
        call ir3_fmt_str
        jmp .rf_num_comp
.rf_c:
        mov cl, 'c'
        call ir3_fmt_ch
        jmp .rf_num_comp
.rf_hc:
        lea rcx, [rel s_hc]
        call ir3_fmt_str
        jmp .rf_num_comp
.rf_p:
        mov cl, 'p'
        call ir3_fmt_ch
.rf_num_comp:
        mov ecx, ebx
        shr ecx, 2
        call ir3_fmt_u64_dec
        mov cl, '.'
        call ir3_fmt_ch
        and ebx, 3
        lea rcx, [rel s_chans]
        mov cl, byte [rcx + rbx]
        call ir3_fmt_ch
        jmp .done

.f_imm:
        mov rcx, qword [r12 + it.Ir3Operand.imm]
        call ir3_fmt_i64_dec
        jmp .done

.f_rel:
        mov cl, '#'
        call ir3_fmt_ch
        mov rcx, qword [r12 + it.Ir3Operand.imm]
        call ir3_fmt_i64_dec
        jmp .done

.f_mem:
        movzx eax, byte [r12 + it.Ir3Operand.mem_space]
        and eax, 3
        cmp eax, 2
        jbe .fm_sp_ok
        xor eax, eax
.fm_sp_ok:
        lea rcx, [rel s_mspaces]
        mov cl, byte [rcx + rax]
        call ir3_fmt_ch
        mov cl, '['
        call ir3_fmt_ch
        mov cl, 'r'
        call ir3_fmt_ch
        movzx ebx, word [r12 + it.Ir3Operand.reg_id]
        mov ecx, ebx
        shr ecx, 2
        call ir3_fmt_u64_dec
        mov cl, '.'
        call ir3_fmt_ch
        and ebx, 3
        lea rcx, [rel s_chans]
        mov cl, byte [rcx + rbx]
        call ir3_fmt_ch
        mov cl, ']'
        call ir3_fmt_ch
        jmp .done

.f_tex:
        mov cl, 't'
        call ir3_fmt_ch
        mov cl, '#'
        call ir3_fmt_ch
        movzx ecx, word [r12 + it.Ir3Operand.reg_id]
        call ir3_fmt_u64_dec
        jmp .done

.f_samp:
        mov cl, 's'
        call ir3_fmt_ch
        mov cl, '#'
        call ir3_fmt_ch
        movzx ecx, word [r12 + it.Ir3Operand.reg_id]
        call ir3_fmt_u64_dec
        jmp .done

.f_reg_rel:
        lea rcx, [rel s_rel_r]
        cmp byte [r12 + it.Ir3Operand.reg_file], it.IRF_C
        jne .frr_go
        lea rcx, [rel s_rel_c]
.frr_go:
        call ir3_fmt_str
        mov rcx, qword [r12 + it.Ir3Operand.imm]
        call ir3_fmt_i64_dec
        mov cl, '>'
        call ir3_fmt_ch

.done:
    end
    ret

// ============================================================================
// Main Formatter: ir3_format(rdi=Ir3Insn*, rsi=syntax, rdx=out_buf, rcx=out_cap) -> rax=len
// ============================================================================
ir3_format:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi
        mov rdi, rdx
        mov rsi, rcx
        xor edx, edx

        test rdi, rdi
        jz .ret_zero
        test rsi, rsi
        jz .ret_zero
        test r12, r12
        jz .fmt_bad

        movzx eax, byte [r12 + it.Ir3Insn.status]
        test eax, eax
        jnz .fmt_err

        // Prefix flags: (sy)(ss)(jp)(rptN)(sat)
        movzx ebx, word [r12 + it.Ir3Insn.flags]
        test ebx, it.IR3F_SY
        jz .p_ss
        lea rcx, [rel s_sy]
        call ir3_fmt_str
.p_ss:
        test ebx, it.IR3F_SS
        jz .p_jp
        lea rcx, [rel s_ss]
        call ir3_fmt_str
.p_jp:
        test ebx, it.IR3F_JP
        jz .p_rpt
        lea rcx, [rel s_jp]
        call ir3_fmt_str
.p_rpt:
        movzx ecx, byte [r12 + it.Ir3Insn.rpt]
        test ecx, ecx
        jz .p_sat
        push rcx
        lea rcx, [rel s_rpt]
        call ir3_fmt_str
        pop rcx
        call ir3_fmt_u64_dec
        mov cl, ')'
        call ir3_fmt_ch
.p_sat:
        test ebx, it.IR3F_SAT
        jz .p_mnem
        lea rcx, [rel s_sat]
        call ir3_fmt_str

        // Mnemonic
.p_mnem:
        movzx eax, word [r12 + it.Ir3Insn.mnemonic]
        lea r8, [rel itbl.tbl_ir3_mnem_off]
        mov eax, dword [r8 + rax*4]
        lea rcx, [rel itbl.tbl_ir3_mnem_pool]
        add rcx, rax
        call ir3_fmt_str

        // Category-specific mnemonic suffixes:
        movzx r13d, byte [r12 + it.Ir3Insn.category]
        cmp r13d, 1
        je .suf_cat1
        cmp r13d, 2
        je .suf_cat2
        cmp r13d, 5
        je .suf_cat5
        cmp r13d, 6
        je .suf_cat6
        cmp r13d, 7
        je .suf_cat7
        jmp .emit_ops

.suf_cat1:
        // .<src_type><dst_type> for mov/cov
        movzx eax, byte [r12 + it.Ir3Insn.opc]
        cmp eax, 1
        ja .emit_ops
        mov cl, '.'
        call ir3_fmt_ch
        movzx ecx, byte [r12 + it.Ir3Insn.src_type]
        call ir3_fmt_type
        movzx ecx, byte [r12 + it.Ir3Insn.dst_type]
        call ir3_fmt_type
        jmp .emit_ops

.suf_cat2:
        // Condition suffix for cmps.f(5), cmpv.f(7), cmps.u(20), cmps.s(21), cmpv.u(34), cmpv.s(35)
        movzx eax, byte [r12 + it.Ir3Insn.opc]
        cmp eax, 5
        je .c2_cond
        cmp eax, 7
        je .c2_cond
        cmp eax, 20
        je .c2_cond
        cmp eax, 21
        je .c2_cond
        cmp eax, 34
        je .c2_cond
        cmp eax, 35
        je .c2_cond
        // bary.f (ei) is emitted right before op0 (no space between (ei) and dst)
        jmp .emit_ops

.c2_cond:
        movzx eax, byte [r12 + it.Ir3Insn.cond]
        lea rcx, [rel s_c_lt]
        cmp eax, 0
        je .c2_cgo
        lea rcx, [rel s_c_le]
        cmp eax, 1
        je .c2_cgo
        lea rcx, [rel s_c_gt]
        cmp eax, 2
        je .c2_cgo
        lea rcx, [rel s_c_ge]
        cmp eax, 3
        je .c2_cgo
        lea rcx, [rel s_c_eq]
        cmp eax, 4
        je .c2_cgo
        lea rcx, [rel s_c_ne]
.c2_cgo:
        call ir3_fmt_str
        jmp .emit_ops

.suf_cat5:
        // Cat5 type is emitted in parentheses before wrmask: `sam (f32)(xyzw)r2.x`
        jmp .emit_ops

.suf_cat6:
        // Cat6 atomics (opc 16..27): `.untyped.1d.<type>.1.g`
        movzx eax, byte [r12 + it.Ir3Insn.opc]
        cmp eax, 16
        jb .c6_plain_type
        cmp eax, 27
        ja .c6_plain_type
        lea rcx, [rel s_atom_mid]
        call ir3_fmt_str
        movzx ecx, byte [r12 + it.Ir3Insn.dst_type]
        call ir3_fmt_type
        lea rcx, [rel s_atom_end]
        call ir3_fmt_str
        jmp .emit_ops
.c6_plain_type:
        mov cl, '.'
        call ir3_fmt_ch
        movzx ecx, byte [r12 + it.Ir3Insn.dst_type]
        call ir3_fmt_type
        jmp .emit_ops

.suf_cat7:
        movzx r14d, byte [r12 + it.Ir3Insn.wrmask]
        test r14d, 8
        jz .c7_l
        mov cl, '.'
        call ir3_fmt_ch
        mov cl, 'g'
        call ir3_fmt_ch
.c7_l:
        test r14d, 4
        jz .c7_r
        mov cl, '.'
        call ir3_fmt_ch
        mov cl, 'l'
        call ir3_fmt_ch
.c7_r:
        test r14d, 2
        jz .c7_w
        mov cl, '.'
        call ir3_fmt_ch
        mov cl, 'r'
        call ir3_fmt_ch
.c7_w:
        test r14d, 1
        jz .emit_ops
        mov cl, '.'
        call ir3_fmt_ch
        mov cl, 'w'
        call ir3_fmt_ch

.emit_ops:
        movzx r13d, byte [r12 + it.Ir3Insn.op_count]
        test r13d, r13d
        jz .finish
        mov cl, ' '
        call ir3_fmt_ch
        // Cat1 cov rounding mode before dst: (even)/(pos_infinity)/(neg_infinity) from raw[56:55]
        cmp byte [r12 + it.Ir3Insn.category], 1
        jne .chk_c2_ei
        cmp byte [r12 + it.Ir3Insn.opc], 1
        jne .op_loop_init
        mov rax, qword [r12 + it.Ir3Insn.raw]
        shr rax, 55
        and eax, 3
        test eax, eax
        jz .op_loop_init
        lea rcx, [rel s_even]
        cmp eax, 1
        je .emit_rnd
        lea rcx, [rel s_posinf]
        cmp eax, 2
        je .emit_rnd
        lea rcx, [rel s_neginf]
.emit_rnd:
        call ir3_fmt_str
        jmp .op_loop_init
.chk_c2_ei:
        // Cat2 bary.f (ei) directly before dst (no space)
        cmp byte [r12 + it.Ir3Insn.category], 2
        jne .chk_c5_pre
        cmp byte [r12 + it.Ir3Insn.opc], 57
        jne .op_loop_init
        test word [r12 + it.Ir3Insn.flags], it.IR3F_EI
        jz .op_loop_init
        lea rcx, [rel s_ei]
        call ir3_fmt_str
        jmp .op_loop_init
.chk_c5_pre:
        // For cat5, emit (type)(xyzw) before op0
        cmp byte [r12 + it.Ir3Insn.category], 5
        jne .op_loop_init
        mov cl, '('
        call ir3_fmt_ch
        movzx ecx, byte [r12 + it.Ir3Insn.dst_type]
        call ir3_fmt_type
        mov cl, ')'
        call ir3_fmt_ch
        movzx r14d, byte [r12 + it.Ir3Insn.wrmask]
        test r14d, r14d
        jz .op_loop_init
        mov cl, '('
        call ir3_fmt_ch
        test r14d, 1
        jz .wm_y
        mov cl, 'x'
        call ir3_fmt_ch
.wm_y:
        test r14d, 2
        jz .wm_z
        mov cl, 'y'
        call ir3_fmt_ch
.wm_z:
        test r14d, 4
        jz .wm_w
        mov cl, 'z'
        call ir3_fmt_ch
.wm_w:
        test r14d, 8
        jz .wm_end
        mov cl, 'w'
        call ir3_fmt_ch
.wm_end:
        mov cl, ')'
        call ir3_fmt_ch

.op_loop_init:
        xor ebx, ebx
.op_lp:
        cmp ebx, r13d
        jae .finish
        test ebx, ebx
        jz .op_nc
        lea rcx, [rel s_comma]
        call ir3_fmt_str
.op_nc:
        imul rax, rbx, it.Ir3Operand.SIZE
        lea rcx, [r12 + it.Ir3Insn.ops + rax]
        call ir3_fmt_op
        inc ebx
        jmp .op_lp

.fmt_err:
        cmp eax, it.IR3_ERR_TRUNCATED
        je .e_trunc
        cmp eax, it.IR3_ERR_UNKNOWN
        je .e_unk
        cmp eax, it.IR3_ERR_INVALID
        je .e_inv
.fmt_bad:
        lea rcx, [rel s_bad]
        call ir3_fmt_str
        jmp .finish
.e_trunc:
        lea rcx, [rel s_trunc]
        call ir3_fmt_str
        jmp .finish
.e_unk:
        lea rcx, [rel s_unk]
        call ir3_fmt_str
        jmp .finish
.e_inv:
        lea rcx, [rel s_inv]
        call ir3_fmt_str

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
