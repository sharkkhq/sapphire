// tools/kdb/arch/gpu/ir3/decode.asm — Layer 1: Native x86-64 Adreno A7xx ir3 Structured Decoder
// Dependencies: tools/kdb/arch/gpu/ir3/types.asm, tools/kdb/arch/gpu/ir3/tables.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "types.asm" as it
import "tables.asm" as itbl

bits 64

// ============================================================================
// Machine-Checkable Contracts (SysV AMD64 ABI)
// ============================================================================

contract ir3_set_reg
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rsi, flags
    stack_max 0
    stack_net 0
end

contract ir3_set_multisrc
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rsi, rdx, flags
    stack_max 16
    stack_net 0
end

contract ir3_decode
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text
    align 16

// ir3_set_reg(rdi=Ir3Operand*, esi=regid(0..255), edx=is_full(0=half, 1=full))
// Special hardware regids: 244..245 (0xF4..0xF5) = a0.x/a1.x, 248..251 (0xF8..0xFB) = p0.x..w
ir3_set_reg:
    mov byte [rdi + it.Ir3Operand.kind], it.IOP_REG
    mov word [rdi + it.Ir3Operand.reg_id], si
    cmp esi, 248
    jb .not_pred
    cmp esi, 251
    ja .not_pred
    mov byte [rdi + it.Ir3Operand.reg_file], it.IRF_P
    sub esi, 248
    mov word [rdi + it.Ir3Operand.reg_id], si
    ret
.not_pred:
    cmp esi, 244
    jb .is_gpr
    cmp esi, 245
    ja .is_gpr
    mov byte [rdi + it.Ir3Operand.reg_file], it.IRF_A
    sub esi, 244
    shl esi, 2
    mov word [rdi + it.Ir3Operand.reg_id], si
    ret
.is_gpr:
    mov al, it.IRF_HR
    test edx, edx
    jz .store_rf
    mov al, it.IRF_R
.store_rf:
    mov byte [rdi + it.Ir3Operand.reg_file], al
    ret

// ir3_set_multisrc(rdi=Ir3Operand*, esi=src16, edx=is_full)
// Cat2/3/4 16-bit multisrc:
//   bits[13:12]: 0=GPR, 1=CONST, 2=IMM11 (signed), 3=REL_GPR/CONST
//   bit 14: abs / mod0, bit 15: neg / mod1
//   bits[10:0]: regid / constid / imm11
ir3_set_multisrc:
    xor eax, eax
    test esi, 0x4000
    jz .m_no_abs
    or al, it.IMOD_ABS
.m_no_abs:
    test esi, 0x8000
    jz .m_no_neg
    or al, it.IMOD_NEG
.m_no_neg:
    mov byte [rdi + it.Ir3Operand.mods], al

    mov ecx, esi
    shr ecx, 12
    and ecx, 3
    test ecx, ecx
    jz .m_gpr
    cmp ecx, 1
    je .m_const
    cmp ecx, 2
    je .m_imm
    // Relative addressing (ecx == 3): bit 11 = const(1)/gpr(0), bits[10:0] = signed offset
    mov byte [rdi + it.Ir3Operand.kind], it.IOP_REG_REL
    mov al, it.IRF_R
    test esi, 0x0800
    jz .m_rel_rf
    mov al, it.IRF_C
.m_rel_rf:
    mov byte [rdi + it.Ir3Operand.reg_file], al
    mov eax, esi
    and eax, 0x03FF
    test eax, 0x0200
    jz .m_rel_pos
    or eax, 0xFFFFFC00
.m_rel_pos:
    movsxd rax, eax
    mov qword [rdi + it.Ir3Operand.imm], rax
    ret

.m_gpr:
    and esi, 0xFF
    call ir3_set_reg
    ret

.m_const:
    mov byte [rdi + it.Ir3Operand.kind], it.IOP_REG
    mov al, it.IRF_HC
    test edx, edx
    jz .m_c_rf
    mov al, it.IRF_C
.m_c_rf:
    mov byte [rdi + it.Ir3Operand.reg_file], al
    and esi, 0x07FF
    mov word [rdi + it.Ir3Operand.reg_id], si
    ret

.m_imm:
    mov byte [rdi + it.Ir3Operand.kind], it.IOP_IMM
    mov eax, esi
    and eax, 0x07FF
    test eax, 0x0400
    jz .m_imm_pos
    or eax, 0xFFFFF800
.m_imm_pos:
    movsxd rax, eax
    mov qword [rdi + it.Ir3Operand.imm], rax
    ret

// ============================================================================
// Main Entry: ir3_decode(rdi=Ir3DecodeCtx*, rsi=Ir3Insn*) -> rax=status
// ============================================================================
ir3_decode:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        test rdi, rdi
        jz .bad_ctx
        test rsi, rsi
        jz .bad_ctx

        mov r12, rdi                    // ctx
        mov r13, rsi                    // insn

        // Zero-initialize Ir3Insn (192 bytes = 24 qwords)
        xor eax, eax
        mov ecx, 24
        mov rdi, r13
        rep stosq

        mov r14, qword [r12 + it.Ir3DecodeCtx.bytes]
        test r14, r14
        jz .bad_ctx_set

        mov rax, qword [r12 + it.Ir3DecodeCtx.address]
        mov qword [r13 + it.Ir3Insn.address], rax

        cmp qword [r12 + it.Ir3DecodeCtx.avail], 8
        jb .truncated

        mov rbx, qword [r14]            // raw 64-bit ir3 instruction
        mov qword [r13 + it.Ir3Insn.raw], rbx
        mov byte [r13 + it.Ir3Insn.length], 8

        // Common header bits: cat=bits[63:61], sy=bit60, jp=bit59
        mov rax, rbx
        shr rax, 61
        mov byte [r13 + it.Ir3Insn.category], al
        mov r15d, eax                   // r15d = category (0..7)

        xor ebp, ebp                    // ebp = flags
        bt rbx, 60
        jnc .no_sy
        or ebp, it.IR3F_SY
.no_sy:
        bt rbx, 59
        jnc .no_jp
        or ebp, it.IR3F_JP
.no_jp:

        cmp r15d, 0
        je .cat0
        cmp r15d, 1
        je .cat1
        cmp r15d, 2
        je .cat2
        cmp r15d, 3
        je .cat3
        cmp r15d, 4
        je .cat4
        cmp r15d, 5
        je .cat5
        cmp r15d, 6
        je .cat6
        jmp .cat7

        // ---- Category 0: Flow Control ----
.cat0:
        bt rbx, 44
        jnc .c0_noss
        or ebp, it.IR3F_SS
.c0_noss:
        mov rax, rbx
        shr rax, 40
        and eax, 7
        mov byte [r13 + it.Ir3Insn.rpt], al
        mov rax, rbx
        shr rax, 55
        and eax, 0x0F
        mov byte [r13 + it.Ir3Insn.opc], al
        lea r8, [rel itbl.tbl_ir3_cat0]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp

        movzx eax, byte [r13 + it.Ir3Insn.opc]
        test eax, eax                   // nop
        jz .ok
        cmp eax, 1                      // br [!]p0.c, #off
        je .c0_br
        cmp eax, 2                      // jump #off
        je .c0_jump
        cmp eax, 3                      // call #off
        je .c0_call
        cmp eax, 4                      // ret
        je .c0_ret
        cmp eax, 5                      // kill
        je .c0_kill
        cmp eax, 6                      // end
        je .c0_end
        jmp .ok

.c0_br:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_BRANCH
        mov byte [r13 + it.Ir3Insn.op_count], 2
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_REG
        mov byte [rdi + it.Ir3Operand.reg_file], it.IRF_P
        mov rax, rbx
        shr rax, 45
        and eax, 3
        mov word [rdi + it.Ir3Operand.reg_id], ax
        bt rbx, 52
        jnc .c0_br_noinv
        mov byte [rdi + it.Ir3Operand.mods], it.IMOD_INV
.c0_br_noinv:
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_REL
        movsxd rax, ebx                 // signed 32-bit insn delta
        mov qword [rdi + it.Ir3Operand.imm], rax
        shl rax, 3
        add rax, qword [r13 + it.Ir3Insn.address]
        mov qword [r13 + it.Ir3Insn.branch_target], rax
        or word [r13 + it.Ir3Insn.flags], it.IR3F_HAS_TARGET
        jmp .ok

.c0_jump:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_JUMP
        jmp .c0_rel_only
.c0_call:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_CALL
.c0_rel_only:
        mov byte [r13 + it.Ir3Insn.op_count], 1
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_REL
        movsxd rax, ebx
        mov qword [rdi + it.Ir3Operand.imm], rax
        shl rax, 3
        add rax, qword [r13 + it.Ir3Insn.address]
        mov qword [r13 + it.Ir3Insn.branch_target], rax
        or word [r13 + it.Ir3Insn.flags], it.IR3F_HAS_TARGET
        jmp .ok
.c0_ret:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_RET
        jmp .ok
.c0_kill:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_KILL
        jmp .ok
.c0_end:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_END
        jmp .ok

        // ---- Category 1: mov / cov / mova / movs ----
.cat1:
        bt rbx, 58
        jnc .c1_noss
        or ebp, it.IR3F_SS
.c1_noss:
        bt rbx, 55
        jnc .c1_noeven
        or ebp, it.IR3F_ROUND_EVEN
.c1_noeven:
        mov rax, rbx
        shr rax, 40
        and eax, 7
        mov byte [r13 + it.Ir3Insn.rpt], al

        // src_type = bits[52:50], dst_type = bits[48:46]
        mov rax, rbx
        shr rax, 50
        and eax, 7
        mov byte [r13 + it.Ir3Insn.src_type], al
        mov r8d, eax                    // r8d = src_type
        mov rax, rbx
        shr rax, 46
        and eax, 7
        mov byte [r13 + it.Ir3Insn.dst_type], al
        mov r9d, eax                    // r9d = dst_type

        // opc_cat1 = bits[57:56]; if 0 and src_type != dst_type -> cov (1), else mov (0)
        mov rax, rbx
        shr rax, 56
        and eax, 3
        test eax, eax
        jnz .c1_nonmov
        cmp r8d, r9d
        je .c1_lu
        mov eax, 1                      // cov
        jmp .c1_lu
.c1_nonmov:
        cmp eax, 1
        jne .c1_chk_movs
        mov eax, 2                      // mova
        jmp .c1_lu
.c1_chk_movs:
        cmp eax, 3
        jne .c1_swz
        mov eax, 8                      // movs
        jmp .c1_lu
.c1_swz:
        mov eax, 5                      // swz
.c1_lu:
        mov byte [r13 + it.Ir3Insn.opc], al
        lea r10, [rel itbl.tbl_ir3_cat1]
        mov eax, dword [r10 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax

        // Check full vs half for dst (f32=1, u32=3, s32=5 -> full)
        xor edx, edx
        cmp r9d, it.IR3_T_F32
        je .c1_dfull
        cmp r9d, it.IR3_T_U32
        je .c1_dfull
        cmp r9d, it.IR3_T_S32
        jne .c1_dhalf
.c1_dfull:
        mov edx, 1
        or ebp, it.IR3F_FULL
.c1_dhalf:
        mov word [r13 + it.Ir3Insn.flags], bp
        mov byte [r13 + it.Ir3Insn.op_count], 2

        // op0 = dst = bits[39:32]
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        call ir3_set_reg

        // op1 = src: enc = bits[54:53] (0=gpr, 1=const, 2=imm32, 3=rel)
        xor edx, edx
        cmp r8d, it.IR3_T_F32
        je .c1_sfull
        cmp r8d, it.IR3_T_U32
        je .c1_sfull
        cmp r8d, it.IR3_T_S32
        jne .c1_shalf
.c1_sfull:
        mov edx, 1
.c1_shalf:
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov rax, rbx
        shr rax, 53
        and eax, 3
        test eax, eax
        jz .c1_src_gpr
        cmp eax, 1
        je .c1_src_const
        cmp eax, 2
        je .c1_src_imm
        // Relative
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_REG_REL
        mov byte [rdi + it.Ir3Operand.reg_file], it.IRF_R
        mov eax, ebx
        and eax, 0x3FF
        movsxd rax, eax
        mov qword [rdi + it.Ir3Operand.imm], rax
        jmp .ok
.c1_src_gpr:
        mov esi, ebx
        and esi, 0xFF
        call ir3_set_reg
        jmp .ok
.c1_src_const:
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_REG
        mov al, it.IRF_HC
        test edx, edx
        jz .c1_sc_rf
        mov al, it.IRF_C
.c1_sc_rf:
        mov byte [rdi + it.Ir3Operand.reg_file], al
        mov eax, ebx
        and eax, 0x7FF
        mov word [rdi + it.Ir3Operand.reg_id], ax
        jmp .ok
.c1_src_imm:
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_IMM
        mov eax, ebx                    // zero-extend 32-bit imm
        mov qword [rdi + it.Ir3Operand.imm], rax
        jmp .ok

        // ---- Category 2: ALU2 ----
.cat2:
        bt rbx, 44
        jnc .c2_noss
        or ebp, it.IR3F_SS
.c2_noss:
        xor r14d, r14d                  // r14d = full
        bt rbx, 52
        jnc .c2_half
        mov r14d, 1
        or ebp, it.IR3F_FULL
.c2_half:
        mov rax, rbx
        shr rax, 40
        and eax, 7
        mov byte [r13 + it.Ir3Insn.rpt], al
        mov rax, rbx
        shr rax, 48
        and eax, 7
        mov byte [r13 + it.Ir3Insn.cond], al
        mov rax, rbx
        shr rax, 53
        and eax, 0x3F
        mov byte [r13 + it.Ir3Insn.opc], al
        cmp eax, 57                     // bary.f: bit 47 = (ei)
        jne .c2_chk_sat
        bt rbx, 47
        jnc .c2_lu
        or ebp, it.IR3F_EI
        jmp .c2_lu
.c2_chk_sat:
        bt rbx, 47
        jnc .c2_lu
        or ebp, it.IR3F_SAT
.c2_lu:
        lea r8, [rel itbl.tbl_ir3_cat2]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp

        // op0 = dst = bits[39:32], op1 = src1 = bits[15:0], op2 = src2 = bits[31:16]
        mov byte [r13 + it.Ir3Insn.op_count], 3
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        mov edx, r14d
        call ir3_set_reg

        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov esi, ebx
        and esi, 0xFFFF
        mov edx, r14d
        call ir3_set_multisrc

        // 1-source cat2 ops: absneg.f(6), floor.f(9), ceil.f(10), rndne.f(11), rndaz.f(12), trunc.f(13), absneg.s(26), not.b(30), clz.b(33), bfrev.b(51), clz.s(52), cbits.b(61)
        movzx eax, byte [r13 + it.Ir3Insn.opc]
        cmp eax, 6
        je .c2_1src
        cmp eax, 9
        je .c2_1src
        cmp eax, 10
        je .c2_1src
        cmp eax, 11
        je .c2_1src
        cmp eax, 12
        je .c2_1src
        cmp eax, 13
        je .c2_1src
        cmp eax, 26
        je .c2_1src
        cmp eax, 30
        je .c2_1src
        cmp eax, 33
        je .c2_1src
        cmp eax, 51
        je .c2_1src
        cmp eax, 52
        je .c2_1src
        cmp eax, 61
        je .c2_1src

        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*2]
        mov esi, ebx
        shr esi, 16
        and esi, 0xFFFF
        mov edx, r14d
        call ir3_set_multisrc
        jmp .ok
.c2_1src:
        mov byte [r13 + it.Ir3Insn.op_count], 2
        jmp .ok

        // ---- Category 3: ALU3 (mad / sel / sad / fma / dp) ----
.cat3:
        bt rbx, 44
        jnc .c3_noss
        or ebp, it.IR3F_SS
.c3_noss:
        or ebp, it.IR3F_FULL
        mov rax, rbx
        shr rax, 40
        and eax, 7
        mov byte [r13 + it.Ir3Insn.rpt], al
        mov rax, rbx
        shr rax, 55
        and eax, 0x0F
        mov byte [r13 + it.Ir3Insn.opc], al
        lea r8, [rel itbl.tbl_ir3_cat3]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp

        mov byte [r13 + it.Ir3Insn.op_count], 4
        // op0 = dst = bits[39:32]
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op1 = src1 = bits[15:0]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov esi, ebx
        and esi, 0xFFFF
        mov edx, 1
        call ir3_set_multisrc
        // op2 = src2 = bits[54:47] (GPR)
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*2]
        mov rax, rbx
        shr rax, 47
        mov esi, eax
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op3 = src3 = bits[31:16]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*3]
        mov esi, ebx
        shr esi, 16
        and esi, 0xFFFF
        mov edx, 1
        call ir3_set_multisrc
        jmp .ok

        // ---- Category 4: SFU ----
.cat4:
        bt rbx, 44
        jnc .c4_noss
        or ebp, it.IR3F_SS
.c4_noss:
        xor r14d, r14d
        bt rbx, 52
        jnc .c4_half
        mov r14d, 1
        or ebp, it.IR3F_FULL
.c4_half:
        mov rax, rbx
        shr rax, 40
        and eax, 7
        mov byte [r13 + it.Ir3Insn.rpt], al
        mov rax, rbx
        shr rax, 53
        and eax, 0x3F
        cmp eax, 16
        jae .unknown
        mov byte [r13 + it.Ir3Insn.opc], al
        lea r8, [rel itbl.tbl_ir3_cat4]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp

        mov byte [r13 + it.Ir3Insn.op_count], 2
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        mov edx, r14d
        call ir3_set_reg
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov esi, ebx
        and esi, 0xFFFF
        mov edx, r14d
        call ir3_set_multisrc
        jmp .ok

        // ---- Category 5: TEX ----
.cat5:
        mov byte [r13 + it.Ir3Insn.mem_class], it.IR3_MEM_TEX
        mov byte [r13 + it.Ir3Insn.mem_rw], it.IR3_ACC_READ
        xor r14d, r14d
        bt rbx, 0
        jnc .c5_half
        mov r14d, 1
        or ebp, it.IR3F_FULL
.c5_half:
        mov rax, rbx
        shr rax, 44
        and eax, 7
        mov byte [r13 + it.Ir3Insn.dst_type], al
        mov rax, rbx
        shr rax, 40
        and eax, 0x0F
        mov byte [r13 + it.Ir3Insn.wrmask], al
        mov rax, rbx
        shr rax, 54
        and eax, 0x1F
        mov byte [r13 + it.Ir3Insn.opc], al
        lea r8, [rel itbl.tbl_ir3_cat5]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp

        mov byte [r13 + it.Ir3Insn.op_count], 4
        // op0 = dst = bits[39:32]
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        mov edx, r14d
        call ir3_set_reg
        // op1 = src1 = bits[8:1]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov esi, ebx
        shr esi, 1
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op2 = s#samp = bits[24:21]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*2]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_SAMP
        mov eax, ebx
        shr eax, 21
        and eax, 0x0F
        mov word [rdi + it.Ir3Operand.reg_id], ax
        // op3 = t#tex = bits[31:25]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*3]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_TEX
        mov eax, ebx
        shr eax, 25
        and eax, 0x7F
        mov word [rdi + it.Ir3Operand.reg_id], ax
        jmp .ok

        // ---- Category 6: MEM ----
.cat6:
        or ebp, it.IR3F_FULL
        mov rax, rbx
        shr rax, 49
        and eax, 7
        mov byte [r13 + it.Ir3Insn.dst_type], al
        mov rax, rbx
        shr rax, 54
        and eax, 0x1F
        mov byte [r13 + it.Ir3Insn.opc], al
        mov r15d, eax                   // r15d = cat6 opc
        lea r8, [rel itbl.tbl_ir3_cat6]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp

        // Classify load (0,1,2) vs store (3,4,5) vs atomic (16..26)
        cmp r15d, 2
        jbe .c6_load
        cmp r15d, 5
        jbe .c6_store
        cmp r15d, 16
        jb .ok
        cmp r15d, 26
        jbe .c6_atomic
        jmp .ok

.c6_load:
        mov byte [r13 + it.Ir3Insn.mem_rw], it.IR3_ACC_READ
        lea eax, [r15d + 1]             // 0->GLOBAL(1), 1->LOCAL(2), 2->PRIVATE(3)
        mov byte [r13 + it.Ir3Insn.mem_class], al
        mov byte [r13 + it.Ir3Insn.op_count], 3
        // op0 = dst = bits[39:32]
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op1 = mem [r{base}+0] where base = bits[21:14]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_MEM
        mov byte [rdi + it.Ir3Operand.mem_space], r15b
        mov eax, ebx
        shr eax, 14
        and eax, 0xFF
        mov word [rdi + it.Ir3Operand.reg_id], ax
        // op2 = imm size (1)
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*2]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_IMM
        mov eax, ebx
        shr eax, 24
        and eax, 0x7F
        test eax, eax
        jnz .c6_ld_sz
        mov eax, 1
.c6_ld_sz:
        mov qword [rdi + it.Ir3Operand.imm], rax
        jmp .ok

.c6_store:
        mov byte [r13 + it.Ir3Insn.mem_rw], it.IR3_ACC_WRITE
        lea eax, [r15d - 2]             // 3->GLOBAL(1), 4->LOCAL(2), 5->PRIVATE(3)
        mov byte [r13 + it.Ir3Insn.mem_class], al
        mov byte [r13 + it.Ir3Insn.op_count], 3
        // op0 = mem [r{base}+0] where base = bits[48:41]
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_MEM
        lea ecx, [r15d - 3]
        mov byte [rdi + it.Ir3Operand.mem_space], cl
        mov rax, rbx
        shr rax, 41
        and eax, 0xFF
        mov word [rdi + it.Ir3Operand.reg_id], ax
        // op1 = val = bits[8:1]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov esi, ebx
        shr esi, 1
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op2 = imm size
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*2]
        mov byte [rdi + it.Ir3Operand.kind], it.IOP_IMM
        mov eax, ebx
        shr eax, 24
        and eax, 0x7F
        test eax, eax
        jnz .c6_st_sz
        mov eax, 1
.c6_st_sz:
        mov qword [rdi + it.Ir3Operand.imm], rax
        jmp .ok

.c6_atomic:
        mov byte [r13 + it.Ir3Insn.mem_rw], it.IR3_ACC_READ | it.IR3_ACC_WRITE | it.IR3_ACC_ATOMIC
        mov al, it.IR3_MEM_LOCAL
        bt rbx, 52
        jnc .c6_at_mc
        mov al, it.IR3_MEM_GLOBAL
.c6_at_mc:
        mov byte [r13 + it.Ir3Insn.mem_class], al
        mov byte [r13 + it.Ir3Insn.op_count], 3
        // op0 = dst = bits[39:32]
        lea rdi, [r13 + it.Ir3Insn.ops]
        mov rax, rbx
        shr rax, 32
        mov esi, eax
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op1 = addr = bits[21:14]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE]
        mov esi, ebx
        shr esi, 14
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        // op2 = val = bits[31:24]
        lea rdi, [r13 + it.Ir3Insn.ops + it.Ir3Operand.SIZE*2]
        mov esi, ebx
        shr esi, 24
        and esi, 0xFF
        mov edx, 1
        call ir3_set_reg
        jmp .ok

        // ---- Category 7: Barriers / Fences / Cache ----
.cat7:
        mov byte [r13 + it.Ir3Insn.cf_class], it.IR3_CF_BARRIER
        mov rax, rbx
        shr rax, 55
        and eax, 0x0F
        mov byte [r13 + it.Ir3Insn.opc], al
        lea r8, [rel itbl.tbl_ir3_cat7]
        mov eax, dword [r8 + rax*4]
        test eax, eax
        jz .unknown
        mov word [r13 + it.Ir3Insn.mnemonic], ax
        mov word [r13 + it.Ir3Insn.flags], bp
        // Scope flags (g=bit54, l=bit53, r=bit52, w=bit51) stored in wrmask
        mov rax, rbx
        shr rax, 51
        and eax, 0x0F
        mov byte [r13 + it.Ir3Insn.wrmask], al
        jmp .ok

.truncated:
        mov byte [r13 + it.Ir3Insn.status], it.IR3_ERR_TRUNCATED
        mov byte [r13 + it.Ir3Insn.length], 0
        mov eax, it.IR3_ERR_TRUNCATED
        jmp .done
.unknown:
        mov byte [r13 + it.Ir3Insn.status], it.IR3_ERR_UNKNOWN
        mov eax, it.IR3_ERR_UNKNOWN
        jmp .done
.bad_ctx_set:
        mov byte [r13 + it.Ir3Insn.status], it.IR3_ERR_BAD_CTX
.bad_ctx:
        mov eax, it.IR3_ERR_BAD_CTX
        jmp .done
.ok:
        xor eax, eax
.done:
    end
    ret
end
