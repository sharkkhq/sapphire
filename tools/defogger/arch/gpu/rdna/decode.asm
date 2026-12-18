// tools/defogger/arch/gpu/rdna/decode.asm — Layer 1: Native x86-64 AMD RDNA2 (GFX10.3) & RDNA3 (GFX11) Structured Decoder
// Dependencies: tools/defogger/arch/gpu/rdna/types.asm, tools/defogger/arch/gpu/rdna/tables.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/tables.asm" as rtbl

bits 64

// ============================================================================
// Machine-Checkable Contracts (SysV AMD64 ABI)
// ============================================================================

contract rdna_decode
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end

contract rdna_set_ssrc
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract rdna_set_vsrc
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract rdna_set_vgpr
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rsi, rdi, flags
    stack_max 0
    stack_net 0
end

contract rdna_set_sdst
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract rdna_dec_scalar
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract rdna_dec_vop_e32
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract rdna_dec_vop3_group
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract rdna_dec_mem_group
    inputs    rdi, rsi, rdx, rcx, r8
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

// rdna_set_vgpr(rdi=RdnaOperand*, esi=vreg_num(0..255), edx=reg_count)
rdna_set_vgpr:
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_VGPR
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_VGPR
    and esi, 0xFF
    mov word [rdi + rt.RdnaOperand.reg_id], si
    mov byte [rdi + rt.RdnaOperand.count], dl
    mov eax, edx
    shl eax, 5
    mov byte [rdi + rt.RdnaOperand.width], al
    ret

// rdna_set_ssrc(rdi=RdnaOperand*, esi=ssrc8(0..255), edx=reg_count, ecx=is_gfx11, r8d=lit32) -> eax=0 ok / 1 invalid
rdna_set_ssrc:
    and esi, 0xFF
    mov byte [rdi + rt.RdnaOperand.count], dl
    mov eax, edx
    shl eax, 5
    mov byte [rdi + rt.RdnaOperand.width], al

    // 0..105: s0..s105 (allow 4-reg wrap at 104 into vcc_lo/vcc_hi, so reg_id+count <= 108)
    cmp esi, 105
    ja .not_sgpr
    cmp edx, 2
    jb .sgpr_ok
    je .sgpr_al2
    and esi, 0xFC
    jmp .sgpr_chk_hi
.sgpr_al2:
    and esi, 0xFE
.sgpr_chk_hi:
    lea eax, [esi + edx]
    cmp eax, 108
    ja .ssrc_inv
.sgpr_ok:
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SGPR
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_SGPR
    mov word [rdi + rt.RdnaOperand.reg_id], si
    xor eax, eax
    ret

.not_sgpr:
    // 106..107: vcc_lo / vcc_hi (vcc when count==2 only valid for 106)
    cmp esi, 107
    ja .not_vcc
    cmp edx, 2
    jb .vcc_ok
    ja .ssrc_inv
    cmp esi, 106
    jne .ssrc_inv
.vcc_ok:
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_VCC
    mov word [rdi + rt.RdnaOperand.reg_id], si
    xor eax, eax
    ret

.not_vcc:
    // 108..123: ttmp0..ttmp15 (reg_id + count <= 124)
    cmp esi, 123
    ja .not_ttmp
    cmp edx, 2
    jb .ttmp_ok
    je .ttmp_al2
    and esi, 0xFC
    jmp .ttmp_chk_hi
.ttmp_al2:
    and esi, 0xFE
.ttmp_chk_hi:
    lea eax, [esi + edx]
    cmp eax, 124
    ja .ssrc_inv
.ttmp_ok:
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_TTMP
    mov word [rdi + rt.RdnaOperand.reg_id], si
    xor eax, eax
    ret

.not_ttmp:
    // 124 (0x7C): GFX10=m0 (32-bit only), GFX11=null (any width)
    cmp esi, 124
    jne .chk_125
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov word [rdi + rt.RdnaOperand.reg_id], si
    test ecx, ecx
    jnz .is_null
    cmp edx, 1
    ja .ssrc_inv
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_M0
    xor eax, eax
    ret
.is_null:
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NULL
    xor eax, eax
    ret

.chk_125:
    // 125 (0x7D): GFX10=null (any width), GFX11=m0 (32-bit only)
    cmp esi, 125
    jne .chk_exec
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov word [rdi + rt.RdnaOperand.reg_id], si
    test ecx, ecx
    jnz .is_m0
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NULL
    xor eax, eax
    ret
.is_m0:
    cmp edx, 1
    ja .ssrc_inv
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_M0
    xor eax, eax
    ret

.chk_exec:
    // 126..127: exec_lo / exec_hi (exec when count==2 only valid for 126)
    cmp esi, 127
    ja .chk_int_pos
    cmp edx, 2
    jb .exec_ok
    ja .ssrc_inv
    cmp esi, 126
    jne .ssrc_inv
.exec_ok:
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_EXEC
    mov word [rdi + rt.RdnaOperand.reg_id], si
    xor eax, eax
    ret

.chk_int_pos:
    // 128..192: inline int 0..64
    cmp esi, 192
    ja .chk_int_neg
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_IMM_INT
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NONE
    mov word [rdi + rt.RdnaOperand.reg_id], si
    sub esi, 128
    movsxd rax, esi
    mov qword [rdi + rt.RdnaOperand.imm], rax
    xor eax, eax
    ret

.chk_int_neg:
    // 193..208: inline int -1..-16
    cmp esi, 208
    ja .chk_hi_spec
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_IMM_INT
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NONE
    mov word [rdi + rt.RdnaOperand.reg_id], si
    mov eax, 192
    sub eax, esi
    movsxd rax, eax
    mov qword [rdi + rt.RdnaOperand.imm], rax
    xor eax, eax
    ret

.chk_hi_spec:
    // 230..231: src_flat_scratch_base_lo/hi
    cmp esi, 230
    jb .ssrc_inv
    cmp esi, 231
    jbe .spec_32_only
    // 232..234: unallocated!
    cmp esi, 235
    jb .ssrc_inv
    // 235..239: src_shared_base..src_pops_exiting_wave_id (count==1 only)
    cmp esi, 239
    jbe .spec_32_only
    // 240..248: inline float constants
    cmp esi, 248
    ja .chk_251
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_IMM_FLOAT
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NONE
    mov word [rdi + rt.RdnaOperand.reg_id], si
    xor eax, eax
    ret

.chk_251:
    // 249..250: unallocated!
    cmp esi, 251
    jb .ssrc_inv
    // 251..253: src_vccz, src_execz, scc (count==1 only)
    cmp esi, 253
    jbe .spec_32_only
    // 254 (lds_direct) invalid in scalar ssrc; 255 = literal
    cmp esi, 255
    jne .ssrc_inv
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NONE
    mov word [rdi + rt.RdnaOperand.reg_id], 255
    mov eax, r8d
    mov qword [rdi + rt.RdnaOperand.imm], rax
    xor eax, eax
    ret

.spec_32_only:
    // Only 231 (0xE7 = src_flat_scratch_base_hi) is invalid for 64-bit operands
    cmp esi, 231
    jne .spec_ok
    cmp edx, 1
    ja .ssrc_inv
.spec_ok:
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_SPECIAL
    mov word [rdi + rt.RdnaOperand.reg_id], si
    xor eax, eax
    ret

.ssrc_inv:
    mov eax, 1
    ret

// rdna_set_sdst(rdi=RdnaOperand*, esi=sdst7(0..127), edx=reg_count, ecx=is_gfx11) -> eax=0 ok / 1 invalid
rdna_set_sdst:
    and esi, 0x7F
    xor r8d, r8d
    call rdna_set_ssrc
    ret

// rdna_set_vsrc(rdi=RdnaOperand*, esi=vsrc9(0..511), edx=reg_count, ecx=is_gfx11, r8d=lit32) -> eax=0 ok / 1 invalid
rdna_set_vsrc:
    cmp esi, 256
    jb .as_ssrc
    sub esi, 256
    call rdna_set_vgpr
    xor eax, eax
    ret
.as_ssrc:
    // 254 = src_lds_direct is valid in vector sources (count==1)
    cmp esi, 254
    jne .call_ssrc
    cmp edx, 1
    ja .vsrc_inv
    mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
    mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_SPECIAL
    mov word [rdi + rt.RdnaOperand.reg_id], 254
    mov byte [rdi + rt.RdnaOperand.count], 1
    mov byte [rdi + rt.RdnaOperand.width], 32
    xor eax, eax
    ret
.vsrc_inv:
    mov eax, 1
    ret
.call_ssrc:
    call rdna_set_ssrc
    ret

// ============================================================================
// Main Entry: rdna_decode(rdi=RdnaDecodeCtx*, rsi=RdnaInsn*) -> rax=status
// ============================================================================
rdna_decode:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        test rdi, rdi
        jz .bad_ctx
        test rsi, rsi
        jz .bad_ctx

        mov r12, rdi                    // ctx
        mov r13, rsi                    // insn

        // Zero-initialize RdnaInsn (256 bytes = 32 qwords)
        xor eax, eax
        mov ecx, 32
        mov rdi, r13
        rep stosq

        // Initialize wait_* sentinels to RWAIT_NONE (0xFF)
        mov dword [r13 + rt.RdnaInsn.wait_vm], 0xFFFFFFFF

        // Validate ctx.bytes and ctx.arch
        mov r14, qword [r12 + rt.RdnaDecodeCtx.bytes]
        test r14, r14
        jz .bad_ctx_set

        mov eax, dword [r12 + rt.RdnaDecodeCtx.arch]
        mov dword [r13 + rt.RdnaInsn.arch], eax
        xor r15d, r15d                  // r15d = is_gfx11
        cmp eax, rt.RDNA_ARCH_GFX1030
        je .arch_ok
        cmp eax, rt.RDNA_ARCH_GFX1032
        je .arch_ok
        cmp eax, rt.RDNA_ARCH_GFX1036
        je .arch_ok
        cmp eax, rt.RDNA_ARCH_GFX1100
        jne .bad_ctx_set
        mov r15d, 1

.arch_ok:
        mov rax, qword [r12 + rt.RdnaDecodeCtx.address]
        mov qword [r13 + rt.RdnaInsn.address], rax
        test dword [r12 + rt.RdnaDecodeCtx.flags], rt.RDNA_FLAG_WAVE64
        jz .no_w64
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAVE64
.no_w64:
        mov rbp, qword [r12 + rt.RdnaDecodeCtx.avail]
        cmp rbp, 4
        jb .truncated

        // Read primary 32-bit dword w0
        mov ebx, dword [r14]
        mov dword [r13 + rt.RdnaInsn.raw0], ebx
        mov byte [r13 + rt.RdnaInsn.length], 4

        // Dispatch on top bits of w0:
        //   bit 31 == 0           -> VOP1 / VOPC / VOP2 (e32)
        //   bits[31:30] == 0b10   -> SOP2 / SOPK / SOP1 / SOPC / SOPP
        //   bits[31:30] == 0b11   -> VOP3 / VOP3P / VOPD / VINTRP / VINTERP / LDSDIR / DS / FLAT / MUBUF / MTBUF / MIMG / SMEM / EXP
        test ebx, 0x80000000
        jz .go_vop_e32

        test ebx, 0x40000000
        jz .go_scalar

        // bits[31:30] == 0b11: distinguish VOP3/VOP3P/VOPD/VINTRP/VINTERP/LDSDIR vs memory/EXP
        mov eax, ebx
        shr eax, 26                     // 0x30..0x3F
        cmp eax, 0x35
        jbe .go_vop3_grp
        jmp .go_mem_grp

.go_vop_e32:
        mov rdi, r12
        mov rsi, r13
        mov edx, ebx
        mov ecx, r15d
        mov r8, rbp
        call rdna_dec_vop_e32
        jmp .done

.go_scalar:
        mov rdi, r12
        mov rsi, r13
        mov edx, ebx
        mov ecx, r15d
        mov r8, rbp
        call rdna_dec_scalar
        jmp .done

.go_vop3_grp:
        mov rdi, r12
        mov rsi, r13
        mov edx, ebx
        mov ecx, r15d
        mov r8, rbp
        call rdna_dec_vop3_group
        jmp .done

.go_mem_grp:
        mov rdi, r12
        mov rsi, r13
        mov edx, ebx
        mov ecx, r15d
        mov r8, rbp
        call rdna_dec_mem_group
        jmp .done

.truncated:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_TRUNCATED
        mov byte [r13 + rt.RdnaInsn.length], 0
        mov eax, rt.RDNA_ERR_TRUNCATED
        jmp .done

.bad_ctx_set:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_BAD_CTX
.bad_ctx:
        mov eax, rt.RDNA_ERR_BAD_CTX
.done:
    end
    ret

// ============================================================================
// Scalar Encodings: SOP2 / SOPK / SOP1 / SOPC / SOPP
// rdna_dec_scalar(rdi=ctx, rsi=insn, edx=w0, ecx=is_gfx11, r8=avail) -> rax=status
// ============================================================================
rdna_dec_scalar:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi                    // ctx
        mov r13, rsi                    // insn
        mov ebx, edx                    // w0
        mov r15d, ecx                   // is_gfx11
        mov rbp, r8                     // avail
        mov r14, qword [r12 + rt.RdnaDecodeCtx.bytes]

        mov eax, ebx
        shr eax, 23
        cmp eax, 0x17F                  // 0b101111111 = SOPP
        je .is_sopp
        cmp eax, 0x17E                  // 0b101111110 = SOPC
        je .is_sopc
        cmp eax, 0x17D                  // 0b101111101 = SOP1
        je .is_sop1
        mov eax, ebx
        shr eax, 28
        cmp eax, 0xB                    // 0b1011 = SOPK
        je .is_sopk

        // ---- SOP2: bit 29 must be 0; op=w0[28:23], sdst=w0[22:16], ssrc1=w0[15:8], ssrc0=w0[7:0] ----
        test ebx, 0x20000000
        jnz .unknown
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SOP2
        mov eax, ebx
        shr eax, 23
        and eax, 0x3F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_sop2]
        test r15d, r15d
        jz .sop2_lu
        lea r9, [rel rtbl.tbl_g11_sop2]
.sop2_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 0x0F
        mov byte [r13 + rt.RdnaInsn.cf_class], al

        // Check literal in ssrc0 or ssrc1
        xor r11d, r11d                  // lit32
        mov eax, ebx
        and eax, 0xFF
        cmp eax, 0xFF
        je .sop2_lit
        mov eax, ebx
        shr eax, 8
        and eax, 0xFF
        cmp eax, 0xFF
        jne .sop2_ops
.sop2_lit:
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL

.sop2_ops:
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        // op0 = sdst
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        test r10d, 0x10000000           // dst64
        jz .sop2_d1
        mov edx, 2
.sop2_d1:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown

        // op1 = ssrc0
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x20000000           // src64
        jz .sop2_s0_1
        mov edx, 2
.sop2_s0_1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown

        // op2 = ssrc1 (64-bit only if shape bit 7 set: 0x00800000)
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, ebx
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x00800000
        jz .sop2_s1_1
        mov edx, 2
.sop2_s1_1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

        // ---- SOPK: op=w0[27:23], sdst=w0[22:16], simm16=w0[15:0] ----
.is_sopk:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SOPK
        mov eax, ebx
        shr eax, 23
        and eax, 0x1F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_sopk]
        test r15d, r15d
        jz .sopk_lu
        lea r9, [rel rtbl.tbl_g11_sopk]
.sopk_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 0x0F
        mov byte [r13 + rt.RdnaInsn.cf_class], al

        // Check mandatory lit32 (bit 30 = RDF_LIT32)
        xor r11d, r11d
        test r10d, 0x40000000
        jz .sopk_nolit
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL
.sopk_nolit:
        mov eax, r10d
        shr eax, 16
        and eax, 0xFF                   // shape
        cmp eax, 3                      // s_waitcnt_vscnt / vmcnt / expcnt / lgkmcnt
        jne .sopk_not_wait
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAIT_OP
        mov byte [r13 + rt.RdnaInsn.cf_class], rt.RCF_WAITCNT
        mov edx, ebx
        and edx, 0x3F                   // 6-bit wait count
        mov byte [r13 + rt.RdnaInsn.wait_vs], dl
        mov byte [r13 + rt.RdnaInsn.wait_counters], rt.RCNT_VS
        jmp .sopk_2op

.sopk_not_wait:
        cmp eax, 2                      // simm16 only (s_version)
        jne .sopk_2op
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 6
        movzx eax, bx
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

.sopk_2op:
        // Check special SOPK opcodes:
        //   GFX10: 18=getreg, 19=setreg, 21=setreg_imm32, 22=call, 27..28=subvector_loop
        //   GFX11: 17=getreg, 18=setreg, 19=setreg_imm32, 20=call, 22..23=subvector_loop
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sopk_sp11
        cmp eax, 18
        je .sopk_getreg
        cmp eax, 19
        je .sopk_setreg
        cmp eax, 21
        je .sopk_setreg_imm
        cmp eax, 22
        je .sopk_dec
        cmp eax, 27
        je .sopk_dec
        cmp eax, 28
        je .sopk_dec
        jmp .sopk_std
.sopk_sp11:
        cmp eax, 17
        je .sopk_getreg
        cmp eax, 18
        je .sopk_setreg
        cmp eax, 19
        je .sopk_setreg_imm
        cmp eax, 20
        je .sopk_dec
        cmp eax, 22
        je .sopk_dec
        cmp eax, 23
        je .sopk_dec
        jmp .sopk_std

.sopk_getreg:
        // s_getreg_b32 sdst, hwreg(...)
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 2        // hwreg(...)
        movzx eax, bx
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

.sopk_setreg:
        // s_setreg_b32 hwreg(...), sdst
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 2        // hwreg(...)
        movzx eax, bx
        mov qword [rdi + rt.RdnaOperand.imm], rax
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok

.sopk_setreg_imm:
        // s_setreg_imm32_b32 hwreg(...), lit32
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 2        // hwreg(...)
        movzx eax, bx
        mov qword [rdi + rt.RdnaOperand.imm], rax
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        mov eax, r11d
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

.sopk_dec:
        // s_call_b64 / s_subvector_loop_begin / s_subvector_loop_end: decimal simm16 (flags=1)
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        test r10d, 0x10000000
        jz .sopk_dec_d1
        mov edx, 2
.sopk_dec_d1:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 1        // unsigned decimal
        movzx eax, bx
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

.sopk_std:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        test r10d, 0x10000000
        jz .sopk_d1
        mov edx, 2
.sopk_d1:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown

        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        movzx eax, bx
        mov qword [rdi + rt.RdnaOperand.imm], rax
        // If shape == 1 (lit32), add op2 = literal
        mov eax, r10d
        shr eax, 16
        and eax, 0xFF
        cmp eax, 1
        jne .ok
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        mov eax, r11d
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

        // ---- SOP1: op=w0[15:8] (bit 15 must be 0), sdst=w0[22:16], ssrc0=w0[7:0] ----
.is_sop1:
        test ebx, 0x00008000
        jnz .unknown
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SOP1
        mov eax, ebx
        shr eax, 8
        and eax, 0x7F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_sop1]
        test r15d, r15d
        jz .sop1_lu
        lea r9, [rel rtbl.tbl_g11_sop1]
.sop1_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 0x0F
        mov byte [r13 + rt.RdnaInsn.cf_class], al

        xor r11d, r11d
        // s_getpc_b64 (g10:31, g11:71) & GFX11 s_sendmsg_rtn_b32/b64 (76..77) do not read a literal on ssrc0==0xFF
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sop1_nolit11
        cmp ecx, 31
        je .sop1_getpc
        jmp .sop1_chk_lit
.sop1_nolit11:
        cmp ecx, 71
        je .sop1_getpc
        cmp ecx, 76
        je .sop1_sendmsg_rtn
        cmp ecx, 77
        je .sop1_sendmsg_rtn
.sop1_chk_lit:
        mov eax, ebx
        and eax, 0xFF
        cmp eax, 0xFF
        jne .sop1_ops
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL

.sop1_ops:
        // s_movrels_b32/b64 (GFX10: 46..47, GFX11: 64..65) & s_rfe_b64 (GFX10: 34, GFX11: 74) require register src0 (<= 123)
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sop1_rel11
        cmp ecx, 46
        je .sop1_rel_chk
        cmp ecx, 47
        je .sop1_rel_chk
        cmp ecx, 34
        je .sop1_rel_chk
        jmp .sop1_rel_ok
.sop1_rel11:
        cmp ecx, 64
        je .sop1_rel_chk
        cmp ecx, 65
        je .sop1_rel_chk
        cmp ecx, 74
        jne .sop1_rel_ok
.sop1_rel_chk:
        mov eax, ebx
        and eax, 0xFF
        cmp eax, 123
        ja .unknown
.sop1_rel_ok:
        mov eax, r10d
        shr eax, 16
        and eax, 0xFF                   // shape: 1 = 1-op (src only, e.g. s_setpc_b64, s_rfe_b64)
        cmp eax, 1
        je .sop1_1op
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        test r10d, 0x10000000
        jz .sop1_d1
        mov edx, 2
.sop1_d1:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown

        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x20000000
        jz .sop1_s1
        mov edx, 2
.sop1_s1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

.sop1_getpc:
        // s_getpc_b64: 1 operand = sdst (2 regs), ignores ssrc0
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 2
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok

.sop1_sendmsg_rtn:
        // GFX11 s_sendmsg_rtn_b32 (76) / s_sendmsg_rtn_b64 (77): op0=sdst(1/2), op1=sendmsg(w0[7:0])
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 16
        and esi, 0x7F
        mov edx, 1
        test r10d, 0x10000000
        jz .sop1_smr_d1
        mov edx, 2
.sop1_smr_d1:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 5
        mov eax, ebx
        and eax, 0xFF
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

.sop1_1op:
        // s_setpc_b64 (g10:32, g11:72) & s_rfe_b64 require SReg_64 (register only, < 128)
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x10000000
        jz .sop1_1_s1
        mov edx, 2
.sop1_1_s1:
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sop1_1_chk11
        cmp ecx, 32
        je .sop1_1_regonly
        jmp .sop1_1_ssrc
.sop1_1_chk11:
        cmp ecx, 72
        jne .sop1_1_ssrc
.sop1_1_regonly:
        cmp esi, 128
        jae .unknown
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok
.sop1_1_ssrc:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

        // ---- SOPC: op=w0[22:16], ssrc1=w0[15:8], ssrc0=w0[7:0] ----
.is_sopc:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SOPC
        mov eax, ebx
        shr eax, 16
        and eax, 0x7F
        cmp eax, 32
        jae .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_sopc]
        test r15d, r15d
        jz .sopc_lu
        lea r9, [rel rtbl.tbl_g11_sopc]
.sopc_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w

        xor r11d, r11d
        mov eax, ebx
        and eax, 0xFF
        cmp eax, 0xFF
        je .sopc_lit
        mov eax, ebx
        shr eax, 8
        and eax, 0xFF
        cmp eax, 0xFF
        jne .sopc_ops
.sopc_lit:
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL

.sopc_ops:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x10000000
        jz .sopc_s0_1
        mov edx, 2
.sopc_s0_1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown

        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x20000000
        jz .sopc_s1_1
        mov edx, 2
.sopc_s1_1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

        // ---- SOPP: op=w0[22:16], simm16=w0[15:0] ----
.is_sopp:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SOPP
        mov eax, ebx
        shr eax, 16
        and eax, 0x7F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_sopp]
        test r15d, r15d
        jz .sopp_lu
        lea r9, [rel rtbl.tbl_g11_sopp]
.sopp_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 0x0F
        mov byte [r13 + rt.RdnaInsn.cf_class], al

        mov eax, r10d
        shr eax, 16
        and eax, 0xFF                   // shape: 0=none, 1=imm(dec/hex), 2=hex, 3=branch, 4=waitcnt, 5=sendmsg
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax
        test eax, eax
        jnz .sopp_has_op
        test ebx, 0xFFFF                // 0-operand SOPP requires simm16 == 0 (except s_endpgm, which prints decimal imm when != 0)
        jz .ok
        cmp word [r13 + rt.RdnaInsn.opcode], 1
        je .sopp_endpgm_imm
        cmp word [r13 + rt.RdnaInsn.opcode], 0x30
        jne .unknown
.sopp_endpgm_imm:
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        movzx edx, bx
        mov qword [rdi + rt.RdnaOperand.imm], rdx
        mov byte [rdi + rt.RdnaOperand.flags], 1
        jmp .ok
.sopp_has_op:

        cmp eax, 3
        je .sopp_branch
        cmp eax, 4
        je .sopp_waitcnt

        // Generic simm16 operand: map SOPP shape -> ROP_SIMM flags
        //   shape 2 -> flags 0 (always hex: s_clause, s_round_mode, s_ttracedata_imm, s_inst_prefetch*)
        //   shape 5 -> flags 5 (sendmsg)
        //   shape 1 -> flags 7 (s_delay_alu), 8 (s_waitcnt_depctr), 9 (s_wait_event), or 4 (0..64 dec else hex)
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        movzx edx, bx
        mov qword [rdi + rt.RdnaOperand.imm], rdx
        cmp eax, 2
        je .sopp_fl_hex
        cmp eax, 5
        je .sopp_fl_set
        // shape == 1: check special SOPP opcodes
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sopp_sp11
        cmp ecx, 35
        je .sopp_fl_depctr
        mov al, 4
        jmp .sopp_fl_set
.sopp_sp11:
        cmp ecx, 7
        je .sopp_fl_dalu
        cmp ecx, 8
        je .sopp_fl_depctr
        cmp ecx, 11
        je .sopp_fl_wev
        mov al, 4
        jmp .sopp_fl_set
.sopp_fl_hex:
        xor eax, eax
        jmp .sopp_fl_set
.sopp_fl_dalu:
        mov al, 7
        jmp .sopp_fl_set
.sopp_fl_depctr:
        mov al, 8
        jmp .sopp_fl_set
.sopp_fl_wev:
        mov al, 9
.sopp_fl_set:
        mov byte [rdi + rt.RdnaOperand.flags], al
        jmp .ok

.sopp_branch:
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_REL
        movsx rax, bx                   // signed simm16
        mov qword [rdi + rt.RdnaOperand.imm], rax
        shl rax, 2
        add rax, 4
        add rax, qword [r13 + rt.RdnaInsn.address]
        mov qword [r13 + rt.RdnaInsn.branch_target], rax
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_TARGET
        jmp .ok

.sopp_waitcnt:
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAIT_OP
        mov byte [r13 + rt.RdnaInsn.cf_class], rt.RCF_WAITCNT
        movzx eax, bx
        xor edx, edx                    // wait_counters bitmask
        test r15d, r15d
        jnz .wait_g11

        // GFX10 s_waitcnt: vm = (imm & 0xF) | ((imm >> 10) & 0x30), exp = (imm >> 4) & 7, lgkm = (imm >> 8) & 0x3F
        mov ecx, eax
        and ecx, 0x0F
        mov r8d, eax
        shr r8d, 10
        and r8d, 0x30
        or ecx, r8d
        cmp ecx, 0x3F
        je .w10_exp
        mov byte [r13 + rt.RdnaInsn.wait_vm], cl
        or edx, rt.RCNT_VM
.w10_exp:
        mov ecx, eax
        shr ecx, 4
        and ecx, 7
        cmp ecx, 7
        je .w10_lgkm
        mov byte [r13 + rt.RdnaInsn.wait_exp], cl
        or edx, rt.RCNT_EXP
.w10_lgkm:
        mov ecx, eax
        shr ecx, 8
        and ecx, 0x3F
        cmp ecx, 0x3F
        je .wait_done
        mov byte [r13 + rt.RdnaInsn.wait_lgkm], cl
        or edx, rt.RCNT_LGKM
        jmp .wait_done

.wait_g11:
        // GFX11 s_waitcnt: exp = imm & 7, lgkm = (imm >> 4) & 0x3F, vm = (imm >> 10) & 0x3F
        mov ecx, eax
        shr ecx, 10
        and ecx, 0x3F
        cmp ecx, 0x3F
        je .w11_exp
        mov byte [r13 + rt.RdnaInsn.wait_vm], cl
        or edx, rt.RCNT_VM
.w11_exp:
        mov ecx, eax
        and ecx, 7
        cmp ecx, 7
        je .w11_lgkm
        mov byte [r13 + rt.RdnaInsn.wait_exp], cl
        or edx, rt.RCNT_EXP
.w11_lgkm:
        mov ecx, eax
        shr ecx, 4
        and ecx, 0x3F
        cmp ecx, 0x3F
        je .wait_done
        mov byte [r13 + rt.RdnaInsn.wait_lgkm], cl
        or edx, rt.RCNT_LGKM

.wait_done:
        mov byte [r13 + rt.RdnaInsn.wait_counters], dl
        jmp .ok

.trunc:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_TRUNCATED
        mov byte [r13 + rt.RdnaInsn.length], 0
        mov eax, rt.RDNA_ERR_TRUNCATED
        jmp .ret_out
.unknown:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_UNKNOWN
        mov eax, rt.RDNA_ERR_UNKNOWN
        jmp .ret_out
.ok:
        xor eax, eax
.ret_out:
    end
    ret

// ============================================================================
// Vector 32-bit Encodings: VOP1 / VOP2 / VOPC (including literals, DPP16, DPP8, SDWA)
// rdna_dec_vop_e32(rdi=ctx, rsi=insn, edx=w0, ecx=is_gfx11, r8=avail) -> rax=status
// ============================================================================
rdna_dec_vop_e32:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi                    // ctx
        mov r13, rsi                    // insn
        mov ebx, edx                    // w0
        mov r15d, ecx                   // is_gfx11
        mov rbp, r8                     // avail
        mov r14, qword [r12 + rt.RdnaDecodeCtx.bytes]

        // Classify VOP1 (bits[30:25]==0x3F), VOPC (0x3E), VOP2 (0x00..0x3D)
        mov eax, ebx
        shr eax, 25
        and eax, 0x3F
        cmp eax, 0x3F
        je .is_vop1
        cmp eax, 0x3E
        je .is_vopc

        // ---- VOP2: op=w0[30:25], vdst=w0[24:17], vsrc1=w0[16:9], src0=w0[8:0] ----
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP2
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_vop2]
        test r15d, r15d
        jz .vop2_lu
        lea r9, [rel rtbl.tbl_g11_vop2]
.vop2_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 21
        and eax, 7
        mov qword [r13 + rt.RdnaInsn.mod_extra2], rax

        // Check extra dword: src0 in {0xFF, 0xFA, 0xE9, 0xEA, 0xF9} or mandatory lit32 (RDF_LIT32)
        xor r11d, r11d
        mov eax, ebx
        and eax, 0x1FF
        cmp eax, 0xFA
        je .vop2_dpp16
        cmp eax, 0xE9
        je .vop2_dpp8
        cmp eax, 0xEA
        je .vop2_dpp8
        cmp eax, 0xF9
        je .vop2_sdwa
        cmp eax, 0xFF
        je .vop2_lit
        test r10d, 0x40000000           // mandatory lit32 (fmamk/fmaak)
        jz .vop2_build
.vop2_lit:
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL
        jmp .vop2_build

.vop2_dpp16:
        test r10d, 0x40000000           // mandatory-literal VOP2 (fmamk/fmaak) cannot use DPP/SDWA
        jnz .unknown
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop2_ext]
        test r15d, r15d
        jz .v2_d16_lu
        lea r9, [rel rtbl.tbl_g11_vop2_ext]
.v2_d16_lu:
        movzx ecx, byte [r9 + rax]
        test cl, 1
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        test cl, 8
        jnz .v2_d16_ok
        test r11d, 0x00F00000
        jnz .unknown
.v2_d16_ok:
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jmp .vop2_build

.vop2_dpp8:
        test r10d, 0x40000000
        jnz .unknown
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop2_ext]
        test r15d, r15d
        jz .v2_d8_lu
        lea r9, [rel rtbl.tbl_g11_vop2_ext]
.v2_d8_lu:
        test byte [r9 + rax], 2
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP8
        jmp .vop2_build

.vop2_sdwa:
        test r10d, 0x40000000
        jnz .unknown
        test r15d, r15d                 // SDWA removed on GFX11
        jnz .unknown
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop2_ext]
        movzx ecx, byte [r9 + rax]
        test cl, 4
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        test cl, 8
        jnz .v2_sd_ok
        test r11d, 0x30306000
        jnz .unknown
.v2_sd_ok:
        // Reject invalid SDWA sel==7 (dst_unused==3 is accepted by LLVM as UNUSED_PAD)
        mov eax, r11d
        shr eax, 8
        and eax, 7
        cmp eax, 7
        je .unknown
        mov eax, r11d
        shr eax, 16
        and eax, 7
        cmp eax, 7
        je .unknown
        mov eax, r11d
        shr eax, 24
        and eax, 7
        cmp eax, 7
        je .unknown
        test cl, 16                     // sext allowed?
        jnz .v2_sd_chk_ldexp
        test r11d, 0x08080000           // src0_sext / src1_sext
        jnz .unknown
        jmp .v2_sd_chk_s
.v2_sd_chk_ldexp:
        // v_ldexp_f16 (op 59): src0 is float (no sext), src1 is int (no abs/neg)
        cmp word [r13 + rt.RdnaInsn.opcode], 59
        jne .v2_sd_chk_s
        test r11d, 0x30080000
        jnz .unknown
.v2_sd_chk_s:
        // Reject invalid SDWA s0/s1 SGPR register encoding (w1[23]=s0, w1[31]=s1)
        test r11d, 0x00800000
        jz .v2_sd_s1
        mov eax, r11d
        and eax, 0xFF
        cmp eax, 209
        jb .v2_sd_s1
        cmp eax, 230
        jb .unknown
.v2_sd_s1:
        test r11d, 0x80000000
        jz .v2_sd_store
        mov eax, ebx
        shr eax, 9
        and eax, 0xFF
        cmp eax, 209
        jb .v2_sd_store
        cmp eax, 230
        jb .unknown
.v2_sd_store:
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        // Apply SDWA clamp (w1[13]) and omod (w1[15:14])
        test r11d, 0x2000
        jz .v2_sd_omod
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.v2_sd_omod:
        mov eax, r11d
        shr eax, 14
        and eax, 3
        shl eax, rt.RIF_OMOD_SHIFT
        or word [r13 + rt.RdnaInsn.insn_flags], ax

.vop2_build:
        // op0 = vdst
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 17
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr

        // op1 = src0 (if DPP/SDWA, src0 is raw1[7:0], SGPR/const if SDWA s0=w1[23])
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_DPP8 | rt.RIF_SDWA
        jnz .vop2_s0_ext
        mov esi, ebx
        and esi, 0x1FF
        mov edx, 1
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        // Mask 16-bit literal for VOP2 *_f16 ops (50..59)
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        jne .vop2_s1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 50
        jb .vop2_s1
        cmp eax, 59
        ja .vop2_s1
        and qword [rdi + rt.RdnaOperand.imm], 0xFFFF
        jmp .vop2_s1
.vop2_s0_ext:
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vop2_s0_vgpr
        test r11d, 0x00800000           // SDWA s0=1 -> SGPR/const
        jz .vop2_s0_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vop2_s0_mods
.vop2_s0_vgpr:
        call rdna_set_vgpr
.vop2_s0_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        // Apply DPP16 (only if float mods allowed, bit 3 of vop2_ext) or SDWA src0 modifiers
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_SDWA
        jz .vop2_s1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jz .v2_m0_go
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop2_ext]
        test r15d, r15d
        jz .v2_m0_lu
        lea r9, [rel rtbl.tbl_g11_vop2_ext]
.v2_m0_lu:
        test byte [r9 + rax], 8
        jz .vop2_s1
        test r15d, r15d
        jnz .v2_m0_go
        cmp eax, 13                     // GFX10 v_dot4c_i32_i8_dpp ignores abs/neg
        je .vop2_s1
.v2_m0_go:
        xor eax, eax
        test r11d, 0x00100000
        jz .v2_m0_abs
        or eax, rt.RMOD_NEG
.v2_m0_abs:
        test r11d, 0x00200000
        jz .v2_m0_sext
        or eax, rt.RMOD_ABS
.v2_m0_sext:
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .v2_m0_set
        test r11d, 0x00080000
        jz .v2_m0_set
        or eax, rt.RMOD_SEXT
.v2_m0_set:
        mov byte [rdi + rt.RdnaOperand.mods], al

.vop2_s1:
        // Check shape for FMAMK (4), FMAAK (5), 5-op co_ci (6), or 4-op cndmask (3)
        mov eax, r10d
        shr eax, 16
        and eax, 0x1F
        cmp eax, 4                      // fmamk: vdst, src0, lit32, vsrc1
        je .vop2_fmamk
        cmp eax, 5                      // fmaak: vdst, src0, vsrc1, lit32
        je .vop2_fmaak
        cmp eax, 6                      // co_ci: vdst, vcc, src0, vsrc1, vcc
        je .vop2_coci

        // op2 = vsrc1 (SGPR/const if SDWA s1=w1[31])
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vop2_s1_vgpr
        test r11d, 0x80000000
        jz .vop2_s1_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vop2_s1_mods
.vop2_s1_vgpr:
        call rdna_set_vgpr
.vop2_s1_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jnz .v2_m1_dpp
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vop2_s1_done
        xor eax, eax
        test r11d, 0x10000000
        jz .v2_m1_sabs
        or eax, rt.RMOD_NEG
.v2_m1_sabs:
        test r11d, 0x20000000
        jz .v2_m1_ssext
        or eax, rt.RMOD_ABS
.v2_m1_ssext:
        test r11d, 0x08000000
        jz .v2_m1_set
        or eax, rt.RMOD_SEXT
        jmp .v2_m1_set
.v2_m1_dpp:
        // v_ldexp_f16 (op 59) has integer src1 -> no float neg/abs; integer VOP2 ops have bit 3 == 0 in vop2_ext
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 59
        je .vop2_s1_done
        lea r9, [rel rtbl.tbl_g10_vop2_ext]
        test r15d, r15d
        jz .v2_m1_lu
        lea r9, [rel rtbl.tbl_g11_vop2_ext]
.v2_m1_lu:
        test byte [r9 + rax], 8
        jz .vop2_s1_done
        test r15d, r15d
        jnz .v2_m1_go
        cmp eax, 13                     // GFX10 v_dot4c_i32_i8_dpp ignores abs/neg
        je .vop2_s1_done
.v2_m1_go:
        xor eax, eax
        test r11d, 0x00400000
        jz .v2_m1_dabs
        or eax, rt.RMOD_NEG
.v2_m1_dabs:
        test r11d, 0x00800000
        jz .v2_m1_set
        or eax, rt.RMOD_ABS
.v2_m1_set:
        mov byte [rdi + rt.RdnaOperand.mods], al
.vop2_s1_done:
        mov byte [r13 + rt.RdnaInsn.op_count], 3

        mov eax, r10d
        shr eax, 16
        and eax, 0x1F
        cmp eax, 3                      // implicit vcc_lo / vcc
        jne .ok
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, 0x6A                   // vcc_lo (or vcc if wave64)
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAVE64
        jz .vop2_vcc1
        mov edx, 2
.vop2_vcc1:
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

.vop2_fmamk:
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        mov eax, r11d
        mov qword [rdi + rt.RdnaOperand.imm], rax
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .ok

.vop2_fmaak:
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        mov eax, r11d
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok

.vop2_coci:
        // Move op1 (src0) to op2, insert vcc at op1, vsrc1 at op3, vcc at op4
        mov byte [r13 + rt.RdnaInsn.op_count], 5
        mov rax, qword [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov qword [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2], rax
        mov rax, qword [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE + 8]
        mov qword [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2 + 8], rax
        mov rax, qword [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE + 16]
        mov qword [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2 + 16], rax
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, 0x6A
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAVE64
        jz .vop2_cc1
        mov edx, 2
.vop2_cc1:
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*4]
        mov esi, 0x6A
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAVE64
        jz .vop2_cc2
        mov edx, 2
.vop2_cc2:
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

        // ---- VOP1: op=w0[16:9], vdst=w0[24:17], src0=w0[8:0] ----
.is_vop1:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP1
        mov eax, ebx
        shr eax, 9
        and eax, 0xFF
        cmp eax, 128
        jae .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_vop1]
        test r15d, r15d
        jz .vop1_lu
        lea r9, [rel rtbl.tbl_g11_vop1]
.vop1_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 21
        and eax, 7
        mov qword [r13 + rt.RdnaInsn.mod_extra2], rax

        // 0-operand VOP1 (e.g. v_nop, v_clrexcp, v_pipeflush): vdst & src0 must be 0
        mov eax, r10d
        shr eax, 16
        and eax, 0x1F
        test eax, eax
        jnz .vop1_has_ops
        test ebx, 0x01FE01FF
        jnz .unknown
        jmp .ok
.vop1_has_ops:

        // Check extra dword (lit32 / DPP16 / DPP8 / SDWA)
        xor r11d, r11d
        mov eax, ebx
        and eax, 0x1FF
        cmp eax, 0xFA
        je .vop1_dpp16
        cmp eax, 0xE9
        je .vop1_dpp8
        cmp eax, 0xEA
        je .vop1_dpp8
        cmp eax, 0xF9
        je .vop1_sdwa
        cmp eax, 0xFF
        jne .vop1_chk_vgpr
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL
.vop1_chk_vgpr:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop1_ext]
        test r15d, r15d
        jz .v1_vg_lu
        lea r9, [rel rtbl.tbl_g11_vop1_ext]
.v1_vg_lu:
        test byte [r9 + rax], 0x40      // vgpr-only src0 (e.g. v_swaprel_b32, v_movrels_b32, v_swap_b32/b16)
        jz .vop1_build
        mov eax, ebx
        and eax, 0x1FF
        cmp eax, 256
        jae .vop1_build
        cmp eax, 253                    // v_swap_b32 / v_movrels_b32 allow src_scc (253)
        je .vop1_build
        cmp eax, 235                    // 235..239: src_shared_base..src_pops_exiting_wave_id
        jb .v1_vg_chk124
        cmp eax, 239
        jbe .vop1_build
.v1_vg_chk124:
        cmp eax, 124                    // GFX11 v_swap_b16 / v_movrels_b32 allow null (124)
        jne .unknown
        test r15d, r15d
        jz .unknown
        jmp .vop1_build
.vop1_dpp16:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop1_ext]
        test r15d, r15d
        jz .v1_d16_lu
        lea r9, [rel rtbl.tbl_g11_vop1_ext]
.v1_d16_lu:
        movzx ecx, byte [r9 + rax]
        test cl, 1
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        test r11d, 0x00C00000           // unused src1 abs/neg w1[23:22]
        jnz .unknown
        test cl, 8
        jnz .v1_d16_ok
        test r11d, 0x00300000
        jnz .unknown
.v1_d16_ok:
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jmp .vop1_build
.vop1_dpp8:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop1_ext]
        test r15d, r15d
        jz .v1_d8_lu
        lea r9, [rel rtbl.tbl_g11_vop1_ext]
.v1_d8_lu:
        test byte [r9 + rax], 2
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP8
        jmp .vop1_build
.vop1_sdwa:
        test r15d, r15d
        jnz .unknown
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop1_ext]
        movzx ecx, byte [r9 + rax]
        test cl, 4
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        test r11d, 0xFF000000           // VOP1 SDWA has no src1 (w1[31:24] must be 0)
        jnz .unknown
        test cl, 8
        jnz .v1_sd_ok
        test r11d, 0x00306000
        jnz .unknown
.v1_sd_ok:
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        test r11d, 0x2000
        jz .v1_sd_omod
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.v1_sd_omod:
        mov eax, r11d
        shr eax, 14
        and eax, 3
        shl eax, rt.RIF_OMOD_SHIFT
        or word [r13 + rt.RdnaInsn.insn_flags], ax

.vop1_build:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 17
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x10000000
        jz .vop1_d1
        mov edx, 2
.vop1_d1:
        // Special case: v_readfirstlane_b32 (shape==10) has SGPR dst
        mov eax, r10d
        shr eax, 16
        and eax, 0x1F
        cmp eax, 10
        je .vop1_sdst
        call rdna_set_vgpr
        jmp .vop1_s0
.vop1_sdst:
        cmp esi, 127
        ja .unknown
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown

.vop1_s0:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_DPP8 | rt.RIF_SDWA
        jnz .vop1_s0_ext
        mov esi, ebx
        and esi, 0x1FF
        mov edx, 1
        test r10d, 0x20000000
        jz .vop1_s1
        mov edx, 2
.vop1_s1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        // Mask 16-bit literal when VOP1 src0 is 16-bit (mod_extra2 bit 1 set)
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        jne .ok
        test qword [r13 + rt.RdnaInsn.mod_extra2], 2
        jz .ok
        and qword [rdi + rt.RdnaOperand.imm], 0xFFFF
        jmp .ok
.vop1_s0_ext:
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vop1_s0_vgpr
        test r11d, 0x00800000
        jz .vop1_s0_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vop1_s0_mods
.vop1_s0_vgpr:
        call rdna_set_vgpr
.vop1_s0_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_SDWA
        jz .ok
        xor eax, eax
        test r11d, 0x00100000
        jz .v1_m0_abs
        or eax, rt.RMOD_NEG
.v1_m0_abs:
        test r11d, 0x00200000
        jz .v1_m0_sext
        or eax, rt.RMOD_ABS
.v1_m0_sext:
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .v1_m0_set
        test r11d, 0x00080000
        jz .v1_m0_set
        or eax, rt.RMOD_SEXT
.v1_m0_set:
        mov byte [rdi + rt.RdnaOperand.mods], al
        jmp .ok

        // ---- VOPC: op=w0[24:17], vsrc1=w0[16:9], src0=w0[8:0] ----
.is_vopc:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOPC
        mov eax, ebx
        shr eax, 17
        and eax, 0xFF
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_vopc]
        test r15d, r15d
        jz .vopc_lu
        lea r9, [rel rtbl.tbl_g11_vopc]
.vopc_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 21
        and eax, 7
        mov qword [r13 + rt.RdnaInsn.mod_extra2], rax

        xor r11d, r11d
        mov eax, ebx
        and eax, 0x1FF
        cmp eax, 0xFA
        je .vopc_dpp16
        cmp eax, 0xE9
        je .vopc_dpp8
        cmp eax, 0xEA
        je .vopc_dpp8
        cmp eax, 0xF9
        je .vopc_sdwa
        cmp eax, 0xFF
        jne .vopc_build
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL
        jmp .vopc_build
.vopc_dpp16:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vc_d16_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vc_d16_lu:
        movzx ecx, byte [r9 + rax]
        test cl, 1
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        test cl, 8
        jnz .vc_d16_ok
        test r11d, 0x00F00000
        jnz .unknown
.vc_d16_ok:
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jmp .vopc_build
.vopc_dpp8:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vc_d8_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vc_d8_lu:
        test byte [r9 + rax], 2
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP8
        jmp .vopc_build
.vopc_sdwa:
        test r15d, r15d
        jnz .unknown
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        movzx ecx, byte [r9 + rax]
        test cl, 4
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        test cl, 8
        jnz .vc_sd_ok
        test r11d, 0x30306000
        jnz .unknown
.vc_sd_ok:
        // VOPC SDWA: dst_sel/dst_unused/clamp/omod (w1[15:8]) must be 0
        test r11d, 0x0000FF00
        jnz .unknown
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA

.vopc_build:
        // Check if v_cmpx_* (bit 5 of vopc_ext): omits implicit vcc_lo dst (2 ops: src0, src1)
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vopc_cmpx_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vopc_cmpx_lu:
        test byte [r9 + rax], 0x20
        jnz .vopc_cmpx_build

        mov byte [r13 + rt.RdnaInsn.op_count], 3
        // op0 = implicit vcc_lo (Wave32) or vcc (Wave64)
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, 0x6A
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAVE64
        jz .vopc_w32
        mov edx, 2
.vopc_w32:
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown

        // op1 = src0
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_DPP8 | rt.RIF_SDWA
        jnz .vopc_s0_ext
        mov esi, ebx
        and esi, 0x1FF
        mov edx, 1
        test r10d, 0x20000000
        jz .vopc_s0_1
        mov edx, 2
.vopc_s0_1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        // Mask 16-bit literal for 16-bit VOPC src0 (GFX11 mod_extra2 bit 1; GFX10 f16/i16/u16 ops)
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        jne .vopc_s1
        test qword [r13 + rt.RdnaInsn.mod_extra2], 2
        jnz .vopc_lit16
        test r15d, r15d
        jnz .vopc_s1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0xE0
        jb .vopc_s1
.vopc_lit16:
        and qword [rdi + rt.RdnaOperand.imm], 0xFFFF
        jmp .vopc_s1
.vopc_s0_ext:
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vopc_s0_vgpr
        test r11d, 0x00800000
        jz .vopc_s0_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vopc_s0_mods
.vopc_s0_vgpr:
        call rdna_set_vgpr
.vopc_s0_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_SDWA
        jz .vopc_s1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jz .vc_m0_go
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vc_m0_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vc_m0_lu:
        test byte [r9 + rax], 8
        jz .vopc_s1
.vc_m0_go:
        xor eax, eax
        test r11d, 0x00100000
        jz .vc_m0_abs
        or eax, rt.RMOD_NEG
.vc_m0_abs:
        test r11d, 0x00200000
        jz .vc_m0_sext
        or eax, rt.RMOD_ABS
.vc_m0_sext:
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vc_m0_set
        test r11d, 0x00080000
        jz .vc_m0_set
        or eax, rt.RMOD_SEXT
.vc_m0_set:
        mov byte [rdi + rt.RdnaOperand.mods], al

.vopc_s1:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x20000000
        jz .vopc_s1_1
        // v_cmp_class_f64_e32 (g10:0xa8, g11:0x7f): src1 is 32-bit class mask!
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .vopc_cls11
        cmp eax, 0xA8
        je .vopc_s1_1
        jmp .vopc_s1_2
.vopc_cls11:
        cmp eax, 0x7F
        je .vopc_s1_1
.vopc_s1_2:
        mov edx, 2
.vopc_s1_1:
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vopc_s1_vgpr
        test r11d, 0x80000000
        jz .vopc_s1_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vopc_s1_mods
.vopc_s1_vgpr:
        call rdna_set_vgpr
.vopc_s1_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jnz .vc_m1_dpp
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .ok
        xor eax, eax
        test r11d, 0x10000000
        jz .vc_m1_sabs
        or eax, rt.RMOD_NEG
.vc_m1_sabs:
        test r11d, 0x20000000
        jz .vc_m1_ssext
        or eax, rt.RMOD_ABS
.vc_m1_ssext:
        test r11d, 0x08000000
        jz .vc_m1_set
        or eax, rt.RMOD_SEXT
        jmp .vc_m1_set
.vc_m1_dpp:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vc_m1_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vc_m1_lu:
        test byte [r9 + rax], 8
        jz .ok
        xor eax, eax
        test r11d, 0x00400000
        jz .vc_m1_dabs
        or eax, rt.RMOD_NEG
.vc_m1_dabs:
        test r11d, 0x00800000
        jz .vc_m1_set
        or eax, rt.RMOD_ABS
.vc_m1_set:
        mov byte [rdi + rt.RdnaOperand.mods], al
        jmp .ok

.vopc_cmpx_build:
        // Shift mod_extra2 right by 1 so True16 bits align with op0=src0, op1=src1 (if bit0 set, set both bits 0..1)
        mov rax, qword [r13 + rt.RdnaInsn.mod_extra2]
        shr rax, 1
        test rax, 1
        jz .vopc_x_t16_ok
        or rax, 3
.vopc_x_t16_ok:
        mov qword [r13 + rt.RdnaInsn.mod_extra2], rax
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_DPP8 | rt.RIF_SDWA
        jnz .vopc_x_s0_ext
        mov esi, ebx
        and esi, 0x1FF
        mov edx, 1
        test r10d, 0x20000000
        jz .vopc_x_s0_1
        mov edx, 2
.vopc_x_s0_1:
        mov ecx, r15d
        mov r8d, r11d
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_LITERAL
        jne .vopc_x_s1
        test qword [r13 + rt.RdnaInsn.mod_extra2], 1
        jnz .vopcx_lit16
        test r15d, r15d
        jnz .vopc_x_s1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0xE0
        jb .vopc_x_s1
.vopcx_lit16:
        and qword [rdi + rt.RdnaOperand.imm], 0xFFFF
        jmp .vopc_x_s1
.vopc_x_s0_ext:
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vopc_x_s0_vgpr
        test r11d, 0x00800000
        jz .vopc_x_s0_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vopc_x_s0_mods
.vopc_x_s0_vgpr:
        call rdna_set_vgpr
.vopc_x_s0_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_SDWA
        jz .vopc_x_s1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jz .vcx_m0_go
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vcx_m0_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vcx_m0_lu:
        test byte [r9 + rax], 8
        jz .vopc_x_s1
        test r15d, r15d
        jz .vcx_m0_go
        cmp eax, 0xB0                   // GFX11 v_cmpx_*_i16/u16 (0xb0..0xbf) ignores abs/neg
        jb .vcx_m0_go
        cmp eax, 0xBF
        jbe .vopc_x_s1
.vcx_m0_go:
        xor eax, eax
        test r11d, 0x00100000
        jz .vcx_m0_abs
        or eax, rt.RMOD_NEG
.vcx_m0_abs:
        test r11d, 0x00200000
        jz .vcx_m0_sext
        or eax, rt.RMOD_ABS
.vcx_m0_sext:
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vcx_m0_set
        test r11d, 0x00080000
        jz .vcx_m0_set
        or eax, rt.RMOD_SEXT
.vcx_m0_set:
        mov byte [rdi + rt.RdnaOperand.mods], al
.vopc_x_s1:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x20000000
        jz .vopc_x_s1_1
        // v_cmpx_class_f64_e32 (g10:0xb8, g11:0xff): src1 is 32-bit class mask!
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .vopcx_cls11
        cmp eax, 0xB8
        je .vopc_x_s1_1
        jmp .vopc_x_s1_2
.vopcx_cls11:
        cmp eax, 0xFF
        je .vopc_x_s1_1
.vopc_x_s1_2:
        mov edx, 2
.vopc_x_s1_1:
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .vopc_x_s1_vgpr
        test r11d, 0x80000000
        jz .vopc_x_s1_vgpr
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .vopc_x_s1_mods
.vopc_x_s1_vgpr:
        call rdna_set_vgpr
.vopc_x_s1_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jnz .vcx_m1_dpp
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SDWA
        jz .ok
        xor eax, eax
        test r11d, 0x10000000
        jz .vcx_m1_sabs
        or eax, rt.RMOD_NEG
.vcx_m1_sabs:
        test r11d, 0x20000000
        jz .vcx_m1_ssext
        or eax, rt.RMOD_ABS
.vcx_m1_ssext:
        test r11d, 0x08000000
        jz .vcx_m1_set
        or eax, rt.RMOD_SEXT
        jmp .vcx_m1_set
.vcx_m1_dpp:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vopc_ext]
        test r15d, r15d
        jz .vcx_m1_lu
        lea r9, [rel rtbl.tbl_g11_vopc_ext]
.vcx_m1_lu:
        test byte [r9 + rax], 8
        jz .ok
        test r15d, r15d
        jz .vcx_m1_go
        cmp eax, 0xB0                   // GFX11 v_cmpx_*_i16/u16 (0xb0..0xbf) ignores abs/neg
        jb .vcx_m1_go
        cmp eax, 0xBF
        jbe .ok
.vcx_m1_go:
        xor eax, eax
        test r11d, 0x00400000
        jz .vcx_m1_dabs
        or eax, rt.RMOD_NEG
.vcx_m1_dabs:
        test r11d, 0x00800000
        jz .vcx_m1_set
        or eax, rt.RMOD_ABS
.vcx_m1_set:
        mov byte [rdi + rt.RdnaOperand.mods], al
        jmp .ok

.trunc:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_TRUNCATED
        mov byte [r13 + rt.RdnaInsn.length], 0
        mov eax, rt.RDNA_ERR_TRUNCATED
        jmp .ret_out
.unknown:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_UNKNOWN
        mov eax, rt.RDNA_ERR_UNKNOWN
        jmp .ret_out
.ok:
        xor eax, eax
.ret_out:
    end
    ret

// ============================================================================
// VOP3 / VOP3P / VOP3SD / VOPD / VINTRP / VINTERP / LDSDIR
// rdna_dec_vop3_group(rdi=ctx, rsi=insn, edx=w0, ecx=is_gfx11, r8=avail) -> rax=status
// ============================================================================
rdna_dec_vop3_group:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi
        mov r13, rsi
        mov ebx, edx                    // w0
        mov r15d, ecx                   // is_gfx11
        mov rbp, r8                     // avail
        mov r14, qword [r12 + rt.RdnaDecodeCtx.bytes]

        mov eax, ebx
        shr eax, 24                     // top byte 0xC0..0xD7
        cmp eax, 0xC8
        jb .unknown
        cmp eax, 0xCB
        jbe .is_c8_cb
        cmp eax, 0xCC
        je .is_vop3p
        cmp eax, 0xCD
        je .is_vinterp
        cmp eax, 0xCE
        je .is_ldsdir
        cmp eax, 0xD3
        je .is_fmamix
        cmp eax, 0xD4
        jb .unknown
        jmp .is_vop3                    // 0xD4..0xD7

        // ---- 0xC8..0xCB: GFX10 VINTRP (32-bit) vs GFX11 VOPD (64/96-bit) ----
.is_c8_cb:
        test r15d, r15d
        jnz .is_vopd

        // GFX10 VINTRP: vdst=w0[25:18], op=w0[17:16], attr=w0[15:10], attrchan=w0[9:8], vsrc=w0[7:0]
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VINTRP
        mov eax, ebx
        shr eax, 16
        and eax, 3
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_vintrp]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov byte [r13 + rt.RdnaInsn.op_count], 3

        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 18
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr

        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        and esi, 0xFF
        cmp word [r13 + rt.RdnaInsn.opcode], 2          // v_interp_mov_f32_e32: param p10/p20/p0/invalid_param_N
        je .vintrp_mov_p
        mov edx, 1
        call rdna_set_vgpr
        jmp .vintrp_attr
.vintrp_mov_p:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SIMM
        mov byte [rdi + rt.RdnaOperand.flags], 3        // interp param
        mov qword [rdi + rt.RdnaOperand.imm], rsi
.vintrp_attr:

        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_ATTR
        mov eax, ebx
        shr eax, 10
        and eax, 0x3F
        mov word [rdi + rt.RdnaOperand.reg_id], ax
        mov eax, ebx
        shr eax, 8
        and eax, 3
        mov byte [rdi + rt.RdnaOperand.flags], al
        jmp .ok

        // GFX11 VOPD: 64-bit (+ optional 32-bit literal)
.is_vopd:
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]       // w1
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOPD

        // OpX = w0[25:22], OpY = w0[21:17]
        mov eax, ebx
        shr eax, 22
        and eax, 0x0F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g11_vopdx]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w

        mov eax, ebx
        shr eax, 17
        and eax, 0x1F
        lea r9, [rel rtbl.tbl_g11_vopdy]
        mov r8d, dword [r9 + rax*4]
        test r8d, r8d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic2], r8w

        // Store OpX/OpY shapes in mod_extra
        mov eax, r10d
        shr eax, 16
        and eax, 0xFF
        mov edx, r8d
        shr edx, 16
        and edx, 0xFF
        shl edx, 8
        or eax, edx
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax

        // Check literal: srcx0==0xFF, srcy0==0xFF, or OpX/OpY is fmamk/fmaak (shape 4 or 5)
        xor edx, edx                    // lit32
        mov eax, ebx
        and eax, 0x1FF
        cmp eax, 0xFF
        je .vopd_has_lit
        mov eax, r11d
        and eax, 0x1FF
        cmp eax, 0xFF
        je .vopd_has_lit
        mov eax, r10d
        shr eax, 16
        and eax, 0xFF
        cmp eax, 4
        jae .vopd_has_lit
        mov eax, r8d
        shr eax, 16
        and eax, 0xFF
        cmp eax, 4
        jb .vopd_ops
.vopd_has_lit:
        cmp rbp, 12
        jb .trunc
        mov edx, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], edx
        mov byte [r13 + rt.RdnaInsn.length], 12
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL

.vopd_ops:
        // Pack 6 operands: [vdstx, srcx0, vsrcx1, vdsty, srcy0, vsrcy1]
        // Note: lit32 is stored in [r13 + rt.RdnaInsn.raw2] (0 if no literal)
        mov byte [r13 + rt.RdnaInsn.op_count], 6
        // op0 = vdstx = w1[31:24]
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        mov edx, 1
        call rdna_set_vgpr
        // op1 = srcx0 = w0[8:0]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        and esi, 0x1FF
        mov edx, 1
        mov ecx, r15d
        mov r8d, dword [r13 + rt.RdnaInsn.raw2]
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        // op2 = vsrcx1 = w0[16:9]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, ebx
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        // op3 = vdsty = ((w1[23:17] << 1) | ((w1[24] ^ 1)))
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        shr esi, 17
        and esi, 0x7F
        shl esi, 1
        mov eax, r11d
        shr eax, 24
        and eax, 1
        xor eax, 1
        or esi, eax
        mov edx, 1
        call rdna_set_vgpr
        // op4 = srcy0 = w1[8:0]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*4]
        mov esi, r11d
        and esi, 0x1FF
        mov edx, 1
        mov ecx, r15d
        mov r8d, dword [r13 + rt.RdnaInsn.raw2]
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        // op5 = vsrcy1 = w1[16:9]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*5]
        mov esi, r11d
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .ok

        // ---- GFX11 LDSDIR (0xCE, 32-bit) ----
.is_ldsdir:
        test r15d, r15d
        jz .unknown
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_LDSDIR
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_LDSDIR
        mov byte [r13 + rt.RdnaInsn.mem_rw], rt.RACC_READ
        mov byte [r13 + rt.RdnaInsn.wait_counters], rt.RCNT_EXP
        mov eax, ebx
        shr eax, 20
        and eax, 0x0F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g11_ldsdir]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        // op0 = vdst = w0[7:0]; wait_vdst = w0[19:16]
        mov eax, ebx
        shr eax, 16
        and eax, 0x0F
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        // lds_direct_load (op==1) has only 1 operand (vdst); lds_param_load (op==0) also has attrN.c
        cmp word [r13 + rt.RdnaInsn.opcode], 1
        jne .ldsdir_param
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        jmp .ok
.ldsdir_param:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_ATTR
        mov eax, ebx
        shr eax, 10
        and eax, 0x3F
        mov word [rdi + rt.RdnaOperand.reg_id], ax
        mov eax, ebx
        shr eax, 8
        and eax, 3
        mov byte [rdi + rt.RdnaOperand.flags], al
        jmp .ok

        // ---- GFX11 VINTERP (0xCD, 64-bit) ----
.is_vinterp:
        test r15d, r15d
        jz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VINTERP
        mov byte [r13 + rt.RdnaInsn.wait_counters], rt.RCNT_EXP
        mov eax, ebx
        shr eax, 16
        and eax, 0x7F
        cmp eax, 16
        jae .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g11_vinterp]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        // clamp = w0[15], wait_exp = w0[10:8], op_sel = w0[14:11] stored in mod_extra = wait_exp | (op_sel<<8)
        test ebx, 0x8000
        jz .vi_noclamp
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.vi_noclamp:
        mov eax, ebx
        shr eax, 8
        and eax, 7
        mov edx, ebx
        shr edx, 3
        and edx, 0x0F00                 // op_sel << 8
        or eax, edx
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        // vdst = w0[7:0], src0 = w1[8:0], src1 = w1[17:9], src2 = w1[26:18]
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        // For op 3,5 (p2_f16_f32 / p2_rtz_f16_f32), vdst is 16-bit (.l/.h from op_sel[3] = w0[14])
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 3
        je .vi_d16
        cmp eax, 5
        jne .vi_s0
.vi_d16:
        mov dl, rt.RMOD_LO16
        test ebx, 0x4000
        jz .vi_d16_set
        mov dl, rt.RMOD_HI16
.vi_d16_set:
        lea rdi, [r13 + rt.RdnaInsn.ops]
        or byte [rdi + rt.RdnaOperand.mods], dl
.vi_s0:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        and esi, 0x1FF
        cmp esi, 256
        jae .vi_s0_vgpr
        cmp word [r13 + rt.RdnaInsn.opcode], 2
        jae .vi_s0_vgpr_lo
        // Allow VGPR_32 special regs (235..239, 251..253, 124)
        cmp esi, 124
        je .vi_s0_spec
        cmp esi, 235
        jb .unknown
        cmp esi, 239
        jbe .vi_s0_spec
        cmp esi, 251
        jb .unknown
        cmp esi, 253
        ja .unknown
.vi_s0_spec:
        mov edx, 1
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        jmp .vi_s0_mods
.vi_s0_vgpr:
        sub esi, 256
.vi_s0_vgpr_lo:
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        // For op >= 2 (f16_f32), src0 is 16-bit (.l/.h from op_sel[0] = w0[11])
        cmp word [r13 + rt.RdnaInsn.opcode], 2
        jb .vi_s0_mods
        mov dl, rt.RMOD_LO16
        test ebx, 0x0800
        jz .vi_s0_16set
        mov dl, rt.RMOD_HI16
.vi_s0_16set:
        or byte [rdi + rt.RdnaOperand.mods], dl
.vi_s0_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test r11d, 0x20000000           // neg0 = w1[29]
        jz .vi_s1
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.vi_s1:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 9
        and esi, 0x1FF
        cmp esi, 256
        jae .vi_s1_vgpr
        cmp esi, 124
        je .vi_s1_spec
        cmp esi, 235
        jb .unknown
        cmp esi, 239
        jbe .vi_s1_spec
        cmp esi, 251
        jb .unknown
        cmp esi, 253
        ja .unknown
.vi_s1_spec:
        mov edx, 1
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        jmp .vi_s1_mods
.vi_s1_vgpr:
        sub esi, 256
        mov edx, 1
        call rdna_set_vgpr
.vi_s1_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        test r11d, 0x40000000           // neg1 = w1[30]
        jz .vi_s2_start
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.vi_s2_start:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        shr esi, 18
        and esi, 0x1FF
        cmp esi, 256
        jae .vi_s2_vgpr
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 2
        je .vi_s2_vgpr_lo
        cmp eax, 4
        je .vi_s2_vgpr_lo
        cmp esi, 124
        je .vi_s2_spec
        cmp esi, 235
        jb .unknown
        cmp esi, 239
        jbe .vi_s2_spec
        cmp esi, 251
        jb .unknown
        cmp esi, 253
        ja .unknown
.vi_s2_spec:
        mov edx, 1
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_ssrc
        jmp .vi_s2_mods
.vi_s2_vgpr:
        sub esi, 256
.vi_s2_vgpr_lo:
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        // For op 2,4 (p10_f16_f32 / p10_rtz_f16_f32), src2 is 16-bit (.l/.h from op_sel[2] = w0[13])
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 2
        je .vi_s2_16
        cmp eax, 4
        jne .vi_s2_mods
.vi_s2_16:
        mov dl, rt.RMOD_LO16
        test ebx, 0x2000
        jz .vi_s2_16set
        mov dl, rt.RMOD_HI16
.vi_s2_16set:
        or byte [rdi + rt.RdnaOperand.mods], dl
.vi_s2_mods:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        test r11d, 0x80000000           // neg2 = w1[31]
        jz .ok
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
        jmp .ok

        // ---- 0xD3: V_FMA_MIX_F32 / V_FMA_MIXLO_F16 / V_FMA_MIXHI_F16 (64/96-bit) ----
.is_fmamix:
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        mov eax, ebx
        shr eax, 16
        and eax, 0xFF
        cmp eax, 160
        jb .unknown
        cmp eax, 162
        ja .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        mov r10d, 0x00030000 | rtbl.RDNA_MNEM_FMA_MIX_F32
        cmp eax, 160
        je .fmamix_ok
        mov r10d, 0x00030000 | rtbl.RDNA_MNEM_FMA_MIXLO_F16
        cmp eax, 161
        je .fmamix_ok
        mov r10d, 0x00030000 | rtbl.RDNA_MNEM_FMA_MIXHI_F16
.fmamix_ok:
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        test ebx, 0x8000
        jz .vop3_common
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
        jmp .vop3_common

        // ---- VOP3P (0xCC, 64/96-bit) ----
.is_vop3p:
        test ebx, 0x00800000
        jnz .unknown
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        mov eax, ebx
        shr eax, 16
        and eax, 0x7F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_vop3p]
        test r15d, r15d
        jz .v3p_lu
        lea r9, [rel rtbl.tbl_g11_vop3p]
.v3p_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        // Check 16-bit per-opcode VOP3P legality (w0[15:8], w1[31:27], VGPR-only src0/1/2)
        lea r9, [rel rtbl.tbl_g10_vop3p_leg]
        test r15d, r15d
        jz .v3p_leg_lu
        lea r9, [rel rtbl.tbl_g11_vop3p_leg]
.v3p_leg_lu:
        movzx edx, word [r9 + rax*2]
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0xFF                   // w0[15:8] -> bits 7:0
        mov eax, r11d
        shr eax, 19
        and eax, 0x1F00                 // w1[31:27] -> bits 12:8
        or ecx, eax
        mov eax, edx
        not eax
        and eax, 0x1FFF
        test ecx, eax
        jnz .unknown
        // Check VGPR-only constraints (bits 13, 14, 15 = src0, src1, src2)
        test edx, 0x2000
        jz .v3p_vg1
        mov eax, r11d
        and eax, 0x1FF
        cmp eax, 256
        jb .unknown
.v3p_vg1:
        test edx, 0x4000
        jz .v3p_vg2
        mov eax, r11d
        shr eax, 9
        and eax, 0x1FF
        cmp eax, 256
        jb .unknown
.v3p_vg2:
        test edx, 0x8000
        jz .v3p_vg_ok
        mov eax, r11d
        shr eax, 18
        and eax, 0x1FF
        cmp eax, 256
        jb .unknown
.v3p_vg_ok:
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        test ebx, 0x8000                // clamp bit 15
        jz .v3p_noclamp
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.v3p_noclamp:
        jmp .vop3_common

        // ---- VOP3 / VOP3SD (0xD4..0xD7, 64/96-bit) ----
.is_vop3:
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        mov eax, ebx
        shr eax, 16
        and eax, 0x3FF
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_vop3]
        test r15d, r15d
        jz .v3_lu
        lea r9, [rel rtbl.tbl_g11_vop3]
.v3_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        // Load per-opcode VOP3 format flags into mod_extra2 (bits[2:0]=abs/neg, bit3=has_opsel, bits[7:4]=GFX11 True16)
        lea r9, [rel rtbl.tbl_g10_vop3_fmt]
        test r15d, r15d
        jz .v3_fmt_lu
        lea r9, [rel rtbl.tbl_g11_vop3_fmt]
.v3_fmt_lu:
        movzx edx, byte [r9 + rax]
        // GFX11 v_cmp_*_f16_e64 / v_cmpx_*_f16_e64 (op < 0x100): when w0[14:13] != 0, non-True16 form
        // GFX11 v_fmac_f16_e64 (op 0x136): when w0[13] != 0, non-True16 form
        test r15d, r15d
        jz .v3_fmt_st
        cmp eax, 0x136
        je .v3_fmt_fmac16
        cmp eax, 0x100
        jae .v3_fmt_st
        test ebx, 0x6000
        jz .v3_fmt_st
        and edx, 7
        jmp .v3_fmt_st
.v3_fmt_fmac16:
        test ebx, 0x2000
        jz .v3_fmt_st
        and edx, 7
.v3_fmt_st:
        mov qword [r13 + rt.RdnaInsn.mod_extra2], rdx
        // Check 13-bit per-opcode VOP3 modifier legality (abs0..2, opsel0..3, clamp, omod, neg0..2)
        lea r9, [rel rtbl.tbl_g10_vop3_leg]
        test r15d, r15d
        jz .v3_leg_lu
        lea r9, [rel rtbl.tbl_g11_vop3_leg]
.v3_leg_lu:
        movzx edx, word [r9 + rax*2]
        // Build used-modifier bitmask in ecx:
        // bits 7:0 = w0[15:8] (abs0..2, opsel0..3, clamp)
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0xFF
        // bit 8 = (w1[28:27] != 0) (omod)
        test r11d, 0x18000000
        jz .v3_leg_neg
        or ecx, 0x0100
.v3_leg_neg:
        // bits 11:9 = w1[31:29] (neg0..2)
        mov eax, r11d
        shr eax, 20
        and eax, 0x0E00
        or ecx, eax
        not edx
        test ecx, edx
        jnz .unknown
        // GFX10 v_interp_p1ll_f16 (0x342) / v_interp_p1lv_f16 (0x343): custom form (vdst, vsrc1, attr [, vsrc2]) + high = w1[8]
        test r15d, r15d
        jnz .v3_not_p1lv
        cmp word [r13 + rt.RdnaInsn.opcode], 0x342
        je .v3_interp_p1ll
        cmp word [r13 + rt.RdnaInsn.opcode], 0x343
        je .v3_interp_p1lv
.v3_not_p1lv:
        test r10d, 0x80000000           // VOP3SD
        jz .v3_not_sd
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3SD
.v3_not_sd:
        test ebx, 0x8000                // clamp bit 15
        jz .v3_omod
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.v3_omod:
        mov eax, r11d
        shr eax, 27
        and eax, 3
        shl eax, rt.RIF_OMOD_SHIFT
        or word [r13 + rt.RdnaInsn.insn_flags], ax

.vop3_common:
        // Check literal only in active sources (nsrc = (r10d>>16)&3; v_cmpx_*_e64 has nsrc=2)
        mov ecx, r10d
        shr ecx, 16
        and ecx, 3
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .v3_lit_chk
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop3_leg]
        test r15d, r15d
        jz .v3_lchk_lu
        lea r9, [rel rtbl.tbl_g11_vop3_leg]
.v3_lchk_lu:
        test word [r9 + rax*2], 0x2000
        jz .v3_lit_chk
        mov ecx, 2
.v3_lit_chk:
        // GFX11 VOP3-DPP (src0 in {0xFA, 0xE9, 0xEA} when tbl_g11_vop3_leg bit 14 is set)
        test r15d, r15d
        jz .v3_lit_normal
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .v3_lit_normal
        mov eax, r11d
        and eax, 0x1FF
        cmp eax, 0xFA
        je .v3_dpp16
        cmp eax, 0xE9
        je .v3_dpp8
        cmp eax, 0xEA
        je .v3_dpp8
        jmp .v3_lit_normal
.v3_dpp16:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g11_vop3_leg]
        test word [r9 + rax*2], 0x4000
        jz .unknown
        cmp rbp, 12
        jb .trunc
        mov r9d, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], r9d
        mov byte [r13 + rt.RdnaInsn.length], 12
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16
        jmp .v3_ops
.v3_dpp8:
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g11_vop3_leg]
        test word [r9 + rax*2], 0x4000
        jz .unknown
        cmp rbp, 12
        jb .trunc
        mov r9d, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], r9d
        mov byte [r13 + rt.RdnaInsn.length], 12
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP8
        jmp .v3_ops
.v3_lit_normal:
        xor r9d, r9d                    // lit32
        test ecx, ecx
        jz .v3_ops
        mov eax, r11d
        and eax, 0x1FF
        cmp eax, 0xFF
        je .v3_lit
        cmp ecx, 2
        jb .v3_ops
        mov eax, r11d
        shr eax, 9
        and eax, 0x1FF
        cmp eax, 0xFF
        je .v3_lit
        cmp ecx, 3
        jb .v3_ops
        mov eax, r11d
        shr eax, 18
        and eax, 0x1FF
        cmp eax, 0xFF
        jne .v3_ops
.v3_lit:
        cmp rbp, 12
        jb .trunc
        mov r9d, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], r9d
        mov byte [r13 + rt.RdnaInsn.length], 12
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL

.v3_ops:
        // shape = r10d[23:16]: bits 1:0 = nsrc, bit 2 = is_vcmp(sdst), bit 3/4/5 = src0/1/2_64
        mov eax, r10d
        shr eax, 16
        and eax, 0xFF
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax
        xor ebp, ebp                    // op_idx = 0

        // op0 = dst (skip if VOP3 v_cmpx_*_e64 where leg bit 13 is set!)
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .v3_has_dst
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_vop3_leg]
        test r15d, r15d
        jz .v3_cmpx_chk
        lea r9, [rel rtbl.tbl_g11_vop3_leg]
.v3_cmpx_chk:
        test word [r9 + rcx*2], 0x2000
        jnz .v3_cmpx_srcs
.v3_has_dst:
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        test r10d, 0x10000000           // dst64
        jz .v3_d1
        mov edx, 2
.v3_d1:
        test eax, 4                     // is_vcmp -> sdst
        jnz .v3_dst_sgpr
        // GFX11 v_wmma_* (VOP3P ops 0x40..0x45): vdst is 8 VGPRs
        test r15d, r15d
        jz .v3_dst_v
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        jne .v3_dst_v
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        cmp ecx, 0x40
        jb .v3_dst_v
        cmp ecx, 0x45
        ja .v3_dst_v
        mov edx, 8
.v3_dst_v:
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops]
        // GFX11 VOP3 True16 dst (.l/.h from op_sel[3] = w0[14])
        test r15d, r15d
        jz .v3_after_d0
        test qword [r13 + rt.RdnaInsn.mod_extra2], 0x10
        jz .v3_after_d0
        mov dl, rt.RMOD_LO16
        test ebx, 0x4000
        jz .v3_d_t16
        mov dl, rt.RMOD_HI16
.v3_d_t16:
        or byte [rdi + rt.RdnaOperand.mods], dl
        jmp .v3_after_d0
.v3_dst_sgpr:
        test ebx, 0x80                  // VOP3 sdst: 0..127 via sdst; on GFX11 also special regs 230..231, 235..239, 251..254
        jz .v3_dst_sdst7
        test r15d, r15d
        jz .unknown
        cmp esi, 230
        jb .unknown
        cmp esi, 231
        jbe .v3_dst_spec
        cmp esi, 235
        jb .unknown
        cmp esi, 239
        jbe .v3_dst_spec
        cmp esi, 251
        jb .unknown
        cmp esi, 254
        ja .unknown
.v3_dst_spec:
        mov ecx, r15d
        xor r8d, r8d
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        jmp .v3_after_d0
.v3_dst_sdst7:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
.v3_after_d0:
        inc ebp
        jmp .v3_chk_sd
.v3_cmpx_srcs:
        // On GFX11, 16-bit integer v_cmpx_*_i16/u16_e64 (opcodes 0xB0..0xBF) reject os2|os3 when os0|os1 is set
        test r15d, r15d
        jz .v3_cmpx_set2
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0xB0
        jb .v3_cmpx_set2
        cmp eax, 0xBF
        ja .v3_cmpx_set2
        test ebx, 0x1800
        jz .v3_cmpx_set2
        test ebx, 0x6000
        jnz .unknown
.v3_cmpx_set2:
        // v_cmpx_*_e64 always has 2 sources (src0, src1), no dst; mark bit 7 in mod_extra
        and r10d, 0xFFFCFFFF
        or r10d, 0x00020000
        and qword [r13 + rt.RdnaInsn.mod_extra], ~3
        or qword [r13 + rt.RdnaInsn.mod_extra], 0x82
.v3_chk_sd:

        // If VOP3SD (bit 31 of r10d), op1 = sdst = w0[14:8]
        test r10d, 0x80000000
        jz .v3_srcs
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        shr esi, 8
        and esi, 0x7F
        mov edx, 1
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_WAVE64
        jz .v3_sd1
        mov edx, 2
.v3_sd1:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        inc ebp

.v3_srcs:
        mov r12d, r10d
        shr r12d, 16
        and r12d, 3                     // nsrc = 0..3
        // Reject unused neg2 (w1[31]) when nsrc < 3, and neg1 (w1[30]) when nsrc < 2
        cmp r12d, 3
        jae .v3_chk_nsrc0
        test r11d, 0x80000000
        jnz .unknown
        cmp r12d, 2
        jae .v3_chk_nsrc0
        test r11d, 0x40000000
        jnz .unknown
.v3_chk_nsrc0:
        test r12d, r12d
        jz .v3_done

        // src0 = w1[8:0] (or raw2[7:0] VGPR if GFX11 VOP3-DPP)
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DPP16 | rt.RIF_DPP8
        jz .v3_s0_normal
        mov esi, dword [r13 + rt.RdnaInsn.raw2]
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .v3_s0_post
.v3_s0_normal:
        mov esi, r11d
        and esi, 0x1FF
        mov edx, 1
        test r10d, 0x00080000           // shape bit 3 = src0_64
        jz .v3_s0_wmma
        mov edx, 2
        jmp .v3_s0_1
.v3_s0_wmma:
        // GFX11 v_wmma_* (VOP3P ops 0x40..0x45): src0 is 8/4/2 VGPRs
        test r15d, r15d
        jz .v3_s0_1
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        jne .v3_s0_1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x40
        jb .v3_s0_1
        cmp eax, 0x45
        ja .v3_s0_1
        mov edx, 8
        cmp eax, 0x44
        jb .v3_s0_1
        mov edx, 4
        je .v3_s0_1
        mov edx, 2
.v3_s0_1:
        mov ecx, r15d
        mov r8d, dword [r13 + rt.RdnaInsn.raw2]
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
.v3_s0_post:
        // Apply abs/neg modifiers for VOP3, VOP3P v_fma_mix*, and VOP3SD v_div_scale*
        movzx eax, byte [r13 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_VOP3
        je .v3_s0_mod
        cmp eax, rt.RENC_VOP3P
        je .v3_s0_p
        cmp eax, rt.RENC_VOP3SD
        jne .v3_s0_nomod
        // VOP3SD: only v_div_scale_f32/f64 (g10: 0x16d..0x16e, g11: 0x2fc..0x2fd) apply neg
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x16D
        je .v3_s0_negonly
        cmp eax, 0x16E
        je .v3_s0_negonly
        cmp eax, 0x2FC
        je .v3_s0_negonly
        cmp eax, 0x2FD
        jne .v3_s0_nomod
.v3_s0_negonly:
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        test r11d, 0x20000000
        jz .v3_s0_nomod
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
        jmp .v3_s0_nomod
.v3_s0_p:
        movzx eax, word [r13 + rt.RdnaInsn.mnemonic]
        cmp eax, rtbl.RDNA_MNEM_FMA_MIX_F32
        je .v3_s0_mod
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXLO_F16
        je .v3_s0_mod
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXHI_F16
        jne .v3_s0_nomod
.v3_s0_mod:
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .v3_s0_apply_an
        // GFX11 VOP3 True16 src0 (.l/.h from op_sel[0] = w0[11])
        test r15d, r15d
        jz .v3_s0_chk_an
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_VGPR
        jne .v3_s0_chk_an
        test qword [r13 + rt.RdnaInsn.mod_extra2], 0x20
        jz .v3_s0_chk_an
        mov dl, rt.RMOD_LO16
        test ebx, 0x0800
        jz .v3_s0_t16
        mov dl, rt.RMOD_HI16
.v3_s0_t16:
        or byte [rdi + rt.RdnaOperand.mods], dl
.v3_s0_chk_an:
        test qword [r13 + rt.RdnaInsn.mod_extra2], 1
        jz .v3_s0_nomod
.v3_s0_apply_an:
        test ebx, 0x0100                // abs0 = w0[8]
        jz .v3_s0_nabs
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_ABS
.v3_s0_nabs:
        test r11d, 0x20000000           // neg0 = w1[29]
        jz .v3_s0_nomod
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.v3_s0_nomod:
        inc ebp
        cmp r12d, 1
        je .v3_done

        // src1 = w1[17:9]
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        mov esi, r11d
        shr esi, 9
        and esi, 0x1FF
        mov edx, 1
        test r10d, 0x00100000           // shape bit 4 = src1_64
        jz .v3_s1_wmma
        mov edx, 2
        jmp .v3_s1_1
.v3_s1_wmma:
        test r15d, r15d
        jz .v3_s1_1
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        jne .v3_s1_1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x40
        jb .v3_s1_1
        cmp eax, 0x45
        ja .v3_s1_1
        mov edx, 8
        cmp eax, 0x44
        jb .v3_s1_1
        mov edx, 4
        je .v3_s1_1
        mov edx, 2
.v3_s1_1:
        mov ecx, r15d
        mov r8d, dword [r13 + rt.RdnaInsn.raw2]
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        movzx eax, byte [r13 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_VOP3
        je .v3_s1_mod
        cmp eax, rt.RENC_VOP3P
        je .v3_s1_p
        cmp eax, rt.RENC_VOP3SD
        jne .v3_s1_nomod
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x16D
        je .v3_s1_negonly
        cmp eax, 0x16E
        je .v3_s1_negonly
        cmp eax, 0x2FC
        je .v3_s1_negonly
        cmp eax, 0x2FD
        jne .v3_s1_nomod
.v3_s1_negonly:
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        test r11d, 0x40000000
        jz .v3_s1_nomod
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
        jmp .v3_s1_nomod
.v3_s1_p:
        movzx eax, word [r13 + rt.RdnaInsn.mnemonic]
        cmp eax, rtbl.RDNA_MNEM_FMA_MIX_F32
        je .v3_s1_mod
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXLO_F16
        je .v3_s1_mod
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXHI_F16
        jne .v3_s1_nomod
.v3_s1_mod:
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .v3_s1_apply_an
        test r15d, r15d
        jz .v3_s1_chk_an
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_VGPR
        jne .v3_s1_chk_an
        test qword [r13 + rt.RdnaInsn.mod_extra2], 0x40
        jz .v3_s1_chk_an
        mov dl, rt.RMOD_LO16
        test ebx, 0x1000
        jz .v3_s1_t16
        mov dl, rt.RMOD_HI16
.v3_s1_t16:
        or byte [rdi + rt.RdnaOperand.mods], dl
.v3_s1_chk_an:
        test qword [r13 + rt.RdnaInsn.mod_extra2], 2
        jz .v3_s1_nomod
.v3_s1_apply_an:
        test ebx, 0x0200                // abs1 = w0[9]
        jz .v3_s1_nabs
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_ABS
.v3_s1_nabs:
        test r11d, 0x40000000           // neg1 = w1[30]
        jz .v3_s1_nomod
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.v3_s1_nomod:
        inc ebp
        cmp r12d, 2
        je .v3_done

        // src2 = w1[26:18]
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        mov esi, r11d
        shr esi, 18
        and esi, 0x1FF
        // VOP3SD carry-in ops (not v_div_scale): src2 rejects inline constants/literals (128..255)
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3SD
        jne .v3_s2_set
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x16D
        je .v3_s2_set
        cmp eax, 0x16E
        je .v3_s2_set
        cmp eax, 0x2FC
        je .v3_s2_set
        cmp eax, 0x2FD
        je .v3_s2_set
        cmp esi, 128
        jb .v3_s2_set
        cmp esi, 256
        jb .unknown
.v3_s2_set:
        mov edx, 1
        test r10d, 0x00200000           // shape bit 5 = src2_64
        jz .v3_s2_wmma
        mov edx, 2
        jmp .v3_s2_1
.v3_s2_wmma:
        test r15d, r15d
        jz .v3_s2_1
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3P
        jne .v3_s2_1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x40
        jb .v3_s2_1
        cmp eax, 0x45
        ja .v3_s2_1
        cmp esi, 128                    // v_wmma_* src2 rejects SGPRs (0..127); allows inline consts & VGPRs
        jb .unknown
        cmp esi, 256
        jb .v3_s2_1
        mov edx, 8
.v3_s2_1:
        mov ecx, r15d
        mov r8d, dword [r13 + rt.RdnaInsn.raw2]
        call rdna_set_vsrc
        test eax, eax
        jnz .unknown
        movzx eax, byte [r13 + rt.RdnaInsn.enc]
        cmp eax, rt.RENC_VOP3
        je .v3_s2_mod
        cmp eax, rt.RENC_VOP3P
        je .v3_s2_p
        cmp eax, rt.RENC_VOP3SD
        jne .v3_s2_nomod
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 0x16D
        je .v3_s2_negonly
        cmp eax, 0x16E
        je .v3_s2_negonly
        cmp eax, 0x2FC
        je .v3_s2_negonly
        cmp eax, 0x2FD
        jne .v3_s2_nomod
.v3_s2_negonly:
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        test r11d, 0x80000000
        jz .v3_s2_nomod
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
        jmp .v3_s2_nomod
.v3_s2_p:
        movzx eax, word [r13 + rt.RdnaInsn.mnemonic]
        cmp eax, rtbl.RDNA_MNEM_FMA_MIX_F32
        je .v3_s2_mod
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXLO_F16
        je .v3_s2_mod
        cmp eax, rtbl.RDNA_MNEM_FMA_MIXHI_F16
        jne .v3_s2_nomod
.v3_s2_mod:
        imul rax, rbp, rt.RdnaOperand.SIZE
        lea rdi, [r13 + rt.RdnaInsn.ops + rax]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_VOP3
        jne .v3_s2_apply_an
        test r15d, r15d
        jz .v3_s2_chk_an
        cmp byte [rdi + rt.RdnaOperand.kind], rt.ROP_VGPR
        jne .v3_s2_chk_an
        test qword [r13 + rt.RdnaInsn.mod_extra2], 0x80
        jz .v3_s2_chk_an
        mov dl, rt.RMOD_LO16
        test ebx, 0x2000
        jz .v3_s2_t16
        mov dl, rt.RMOD_HI16
.v3_s2_t16:
        or byte [rdi + rt.RdnaOperand.mods], dl
.v3_s2_chk_an:
        test qword [r13 + rt.RdnaInsn.mod_extra2], 4
        jz .v3_s2_nomod
.v3_s2_apply_an:
        test ebx, 0x0400                // abs2 = w0[10]
        jz .v3_s2_nabs
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_ABS
.v3_s2_nabs:
        test r11d, 0x80000000           // neg2 = w1[31]
        jz .v3_s2_nomod
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.v3_s2_nomod:
        inc ebp

.v3_done:
        mov byte [r13 + rt.RdnaInsn.op_count], bpl
        jmp .ok

.v3_interp_p1ll:
        // GFX10 v_interp_p1ll_f16 (op 0x342): src1=w1[17:9] must be VGPR (>= 256); 3 ops (vdst, vsrc1, attr) + high
        mov eax, r11d
        shr eax, 9
        and eax, 0x1FF
        cmp eax, 256
        jb .unknown
        test ebx, 0x8000
        jz .vp1ll_omod
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.vp1ll_omod:
        mov eax, r11d
        shr eax, 27
        and eax, 3
        shl eax, rt.RIF_OMOD_SHIFT
        or word [r13 + rt.RdnaInsn.insn_flags], ax
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test ebx, 0x0200
        jz .vp1ll_n1
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_ABS
.vp1ll_n1:
        test r11d, 0x40000000
        jz .vp1ll_attr
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.vp1ll_attr:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_ATTR
        mov eax, r11d
        and eax, 0x3F
        mov word [rdi + rt.RdnaOperand.reg_id], ax
        mov eax, r11d
        shr eax, 6
        and eax, 3
        mov byte [rdi + rt.RdnaOperand.flags], al
        jmp .ok

.v3_interp_p1lv:
        // GFX10 v_interp_p1lv_f16 (op 0x343): src1=w1[17:9] and src2=w1[26:18] must be VGPRs (>= 256)
        mov eax, r11d
        shr eax, 9
        and eax, 0x1FF
        cmp eax, 256
        jb .unknown
        mov eax, r11d
        shr eax, 18
        and eax, 0x1FF
        cmp eax, 256
        jb .unknown
        test ebx, 0x8000
        jz .vp1lv_omod
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_CLAMP
.vp1lv_omod:
        mov eax, r11d
        shr eax, 27
        and eax, 3
        shl eax, rt.RIF_OMOD_SHIFT
        or word [r13 + rt.RdnaInsn.insn_flags], ax
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        // op0 = vdst = w0[7:0]
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        // op1 = vsrc1 = w1[17:9] - 256, abs1=w0[9], neg1=w1[30]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 9
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test ebx, 0x0200
        jz .vp1lv_n1
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_ABS
.vp1lv_n1:
        test r11d, 0x40000000
        jz .vp1lv_attr
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
.vp1lv_attr:
        // op2 = attr from w1[7:0]: attr = w1[5:0], chan = w1[7:6]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_ATTR
        mov eax, r11d
        and eax, 0x3F
        mov word [rdi + rt.RdnaOperand.reg_id], ax
        mov eax, r11d
        shr eax, 6
        and eax, 3
        mov byte [rdi + rt.RdnaOperand.flags], al
        // op3 = vsrc2 = w1[26:18] - 256, abs2=w0[10], neg2=w1[31]
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        shr esi, 18
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        test ebx, 0x0400
        jz .vp1lv_n2
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_ABS
.vp1lv_n2:
        test r11d, 0x80000000
        jz .ok
        or byte [rdi + rt.RdnaOperand.mods], rt.RMOD_NEG
        jmp .ok

.trunc:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_TRUNCATED
        mov byte [r13 + rt.RdnaInsn.length], 0
        mov eax, rt.RDNA_ERR_TRUNCATED
        jmp .ret_out
.unknown:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_UNKNOWN
        mov eax, rt.RDNA_ERR_UNKNOWN
        jmp .ret_out
.ok:
        xor eax, eax
.ret_out:
    end
    ret

// ============================================================================
// Memory & Export Encodings: DS / FLAT / GLOBAL / SCRATCH / MUBUF / MTBUF / MIMG / SMEM / EXP
// rdna_dec_mem_group(rdi=ctx, rsi=insn, edx=w0, ecx=is_gfx11, r8=avail) -> rax=status
// ============================================================================
rdna_dec_mem_group:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi
        mov r13, rsi
        mov ebx, edx                    // w0
        mov r15d, ecx                   // is_gfx11
        mov rbp, r8                     // avail
        mov r14, qword [r12 + rt.RdnaDecodeCtx.bytes]

        // All memory/export encodings are at least 64-bit
        cmp rbp, 8
        jb .trunc
        mov r11d, dword [r14 + 4]       // w1
        mov dword [r13 + rt.RdnaInsn.raw1], r11d
        mov byte [r13 + rt.RdnaInsn.length], 8

        mov eax, ebx
        shr eax, 26                     // 0x36..0x3F
        cmp eax, 0x36
        je .is_ds
        cmp eax, 0x37
        je .is_flat
        cmp eax, 0x38
        je .is_mubuf
        cmp eax, 0x3A
        je .is_mtbuf
        cmp eax, 0x3C
        je .is_mimg
        cmp eax, 0x3D
        je .is_smem
        cmp eax, 0x3E
        je .is_exp
        jmp .unknown

        // ---- DS (0x36): op=w0[25:18], w0[17]=gds, w0[16]=don't-care ----
.is_ds:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_DS
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_DS
        mov byte [r13 + rt.RdnaInsn.wait_counters], rt.RCNT_LGKM
        mov eax, ebx
        shr eax, 18
        and eax, 0xFF
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_ds]
        test r15d, r15d
        jz .ds_lu
        lea r9, [rel rtbl.tbl_g11_ds]
.ds_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        // Check per-opcode DS legality (gds bit 17 + unused w1 bytes)
        lea r9, [rel rtbl.tbl_g10_ds_leg]
        test r15d, r15d
        jz .ds_leg_lu
        lea r9, [rel rtbl.tbl_g11_ds_leg]
.ds_leg_lu:
        movzx ecx, byte [r9 + rax]
        test ebx, 0x00020000
        jz .ds_chk_gds0
        test cl, 0x20                   // gds=1 legal?
        jz .unknown
        jmp .ds_chk_w1
.ds_chk_gds0:
        test cl, 0x10                   // gds=0 legal?
        jz .unknown
.ds_chk_w1:
        // Unused w1 bytes must be 0: bit0=addr, bit1=data0, bit2=data1, bit3=vdst
        test cl, 1
        jnz .ds_w1_b1
        test r11d, 0x000000FF
        jnz .unknown
.ds_w1_b1:
        test cl, 2
        jnz .ds_w1_b2
        test r11d, 0x0000FF00
        jnz .unknown
.ds_w1_b2:
        test cl, 4
        jnz .ds_w1_b3
        test r11d, 0x00FF0000
        jnz .unknown
.ds_w1_b3:
        test cl, 8
        jnz .ds_w1_ok
        test r11d, 0xFF000000
        jnz .unknown
.ds_w1_ok:
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 7
        mov byte [r13 + rt.RdnaInsn.mem_rw], al

        // Store raw 16-bit offset in mod_extra
        movzx edx, bx
        mov qword [r13 + rt.RdnaInsn.mod_extra], rdx

        // data count = shape & 0x1F
        mov r12d, r10d
        shr r12d, 16
        and r12d, 0x1F
        test r12d, r12d
        jnz .ds_dc_ok
        mov r12d, 1
.ds_dc_ok:
        // If 0-data/no-addr (e.g. ds_nop, ds_consume, ds_append, ds_gws_*):
        test cl, 0x0F
        jz .ok
        // GFX11 ds_add_gs_reg_rtn (0x7a) / ds_sub_gs_reg_rtn (0x7b): vdst(2), data0(1) (no addr)
        cmp cl, 0x2A
        je .ds_gs_reg
        // If atomic_rtn (bit 30): op0 = vdst, op1 = addr, [op2 = data0 [, op3 = data1]]
        // Else if read (1): op0 = vdst, op1 = addr
        // Else (write): op0 = addr, op1 = data0 [, op2 = data1]
        test r10d, 0x40000000           // _rtn
        jnz .ds_rtn
        cmp al, rt.RACC_READ
        je .ds_read
        // Write / non-rtn atomic: addr, data0 [, data1]
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        test cl, 4                      // 2-data write (e.g. ds_write2_b32, ds_cmpst_b32)
        jz .ok
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 16
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        jmp .ok

.ds_read:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        mov edx, r12d
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .ok

.ds_gs_reg:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        mov edx, 2
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .ok

.ds_rtn:
        // For 2-addr wrxchg2_rtn (ops 46, 47 = b32; 110, 111 = b64): vdst = 2*w, data0 = w, data1 = w
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        mov edx, r12d
        cmp eax, 46
        je .ds_rtn_w2
        cmp eax, 47
        je .ds_rtn_w2
        cmp eax, 110
        je .ds_rtn_w4
        cmp eax, 111
        jne .ds_rtn_go
.ds_rtn_w4:
        mov edx, 4
        mov r12d, 2
        jmp .ds_rtn_go
.ds_rtn_w2:
        mov edx, 2
        mov r12d, 1
.ds_rtn_go:
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        // 2-data rtn (cl bit 2 set): add op3 = data1
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_ds_leg]
        test r15d, r15d
        jz .ds_rtn2_lu
        lea r9, [rel rtbl.tbl_g11_ds_leg]
.ds_rtn2_lu:
        test byte [r9 + rax], 4
        jz .ok
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        shr esi, 16
        and esi, 0xFF
        mov edx, r12d
        // GFX11 ds_bvh_stack_rtn_b32 (op 0xad): data1 is 4 VGPRs
        test r15d, r15d
        jz .ds_rtn2_set
        cmp eax, 0xAD
        jne .ds_rtn2_set
        mov edx, 4
.ds_rtn2_set:
        call rdna_set_vgpr
        jmp .ok

        // ---- FLAT / GLOBAL / SCRATCH (0x37) ----
.is_flat:
        // seg: GFX10 = w0[15:14], GFX11 = w0[17:16]
        mov eax, ebx
        test r15d, r15d
        jnz .fl_seg11
        test r11d, 0x00800000           // GFX10 w1[23] reserved on all segments
        jnz .unknown
        shr eax, 14
        and eax, 3
        // GFX10 lds (w0[13]) only legal on global/scratch ops 8..12 (ubyte/sbyte/ushort/sshort/dword)
        test ebx, 0x00002000
        jz .fl10_nold
        test eax, eax
        jz .unknown
        mov edx, ebx
        shr edx, 18
        and edx, 0x7F
        cmp edx, 8
        jb .unknown
        cmp edx, 12
        ja .unknown
.fl10_nold:
        test ebx, 0x10000               // glc
        jz .fl10_slc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
.fl10_slc:
        test ebx, 0x20000               // slc
        jz .fl10_dlc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SLC
.fl10_dlc:
        test ebx, 0x1000                // dlc
        jz .fl_seg_done
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
        jmp .fl_seg_done
.fl_seg11:
        shr eax, 16
        and eax, 3
        // GFX11 w1[23] is sve on SCRATCH (seg==1), reserved (must be 0) on FLAT (0) and GLOBAL (2)
        cmp eax, 1
        je .fl11_sve_ok
        test r11d, 0x00800000
        jnz .unknown
.fl11_sve_ok:
        test ebx, 0x4000                // glc
        jz .fl11_slc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
.fl11_slc:
        test ebx, 0x8000                // slc
        jz .fl11_dlc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SLC
.fl11_dlc:
        test ebx, 0x2000                // dlc
        jz .fl_seg_done
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DLC

.fl_seg_done:
        mov edx, ebx
        shr edx, 18
        and edx, 0x7F
        mov word [r13 + rt.RdnaInsn.opcode], dx
        // Unsigned 12/13-bit offset on FLAT (seg==0); signed 12/13-bit on SCRATCH/GLOBAL (seg==1,2)
        mov ecx, ebx
        and ecx, 0x0FFF
        test r15d, r15d
        jz .fl_off_s12
        mov ecx, ebx
        and ecx, 0x1FFF
        test eax, eax
        jz .fl_off_store
        test ecx, 0x1000
        jz .fl_off_store
        or ecx, 0xFFFFE000
        jmp .fl_off_store
.fl_off_s12:
        test eax, eax
        jz .fl_off_store
        test ecx, 0x0800
        jz .fl_off_store
        or ecx, 0xFFFFF000
.fl_off_store:
        movsxd rcx, ecx
        mov qword [r13 + rt.RdnaInsn.mod_extra], rcx

        cmp eax, 3
        je .unknown
        cmp eax, 2
        je .fl_global
        cmp eax, 1
        je .fl_scratch
        // FLAT (seg==0): saddr must be null (0x7D GFX10 / 0x7C GFX11)
        mov ecx, r11d
        shr ecx, 16
        and ecx, 0x7F
        mov ebp, 0x7D
        test r15d, r15d
        jz .fl_f_chk
        mov ebp, 0x7C
.fl_f_chk:
        cmp ecx, ebp
        jne .unknown
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_FLAT
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_FLAT
        lea r9, [rel rtbl.tbl_g10_flat]
        test r15d, r15d
        jz .fl_lu
        lea r9, [rel rtbl.tbl_g11_flat]
        jmp .fl_lu
.fl_scratch:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_SCRATCH
        lea r9, [rel rtbl.tbl_g10_scratch]
        test r15d, r15d
        jz .fl_lu
        lea r9, [rel rtbl.tbl_g11_scratch]
        jmp .fl_lu
.fl_global:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_GLOBAL
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_GLOBAL
        lea r9, [rel rtbl.tbl_g10_global]
        test r15d, r15d
        jz .fl_lu
        lea r9, [rel rtbl.tbl_g11_global]

.fl_lu:
        mov r10d, dword [r9 + rdx*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 7
        mov byte [r13 + rt.RdnaInsn.mem_rw], al

        // Waitcnt counter attribution
        mov dl, rt.RCNT_VM
        cmp al, rt.RACC_WRITE
        jne .fl_cnt_ok
        mov dl, rt.RCNT_VS
.fl_cnt_ok:
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_FLAT
        jne .fl_cnt_set
        or dl, rt.RCNT_LGKM
.fl_cnt_set:
        mov byte [r13 + rt.RdnaInsn.wait_counters], dl

        // Data reg count = shape & 0x1F
        mov r12d, r10d
        shr r12d, 16
        and r12d, 0x1F
        test r12d, r12d
        jnz .fl_dc_ok
        mov r12d, 1
.fl_dc_ok:
        // saddr = w1[22:16]; null sentinel = 0x7D (GFX10) or 0x7C (GFX11)
        mov ecx, r11d
        shr ecx, 16
        and ecx, 0x7F
        mov ebp, 0x7D
        test r15d, r15d
        jz .fl_saddr_chk
        mov ebp, 0x7C
.fl_saddr_chk:
        // vaddr count: 1 if SCRATCH or saddr != off, else 2
        mov r9d, 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        je .fl_va1
        cmp ecx, ebp
        je .fl_va2
.fl_va1:
        mov r9d, 1
.fl_va2:
        // Check GLOBAL addtid (no vaddr; 2 ops: vdst/vdata, saddr; saddr allows exec)
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_GLOBAL
        jne .fl_not_addtid
        movzx edx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .fl_addtid11
        cmp edx, 22
        je .fl_addtid_ld
        cmp edx, 23
        je .fl_addtid_st
        jmp .fl_not_addtid
.fl_addtid11:
        cmp edx, 40
        je .fl_addtid_ld
        cmp edx, 41
        je .fl_addtid_st
        jmp .fl_not_addtid
.fl_addtid_ld:
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        mov edx, 1
        call rdna_set_vgpr
        jmp .fl_addtid_sa
.fl_addtid_st:
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
.fl_addtid_sa:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 16
        and esi, 0x7F
        cmp esi, ebp
        je .fl_saddr_off
        mov edx, 2
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok
.fl_not_addtid:
        // Atomic vs Store vs Load
        test al, rt.RACC_ATOMIC
        jnz .fl_atomic
        cmp al, rt.RACC_WRITE
        je .fl_store
        // Load: vdst, vaddr [, saddr] (GFX10 lds=w0[13] omits vdst; SCRATCH vaddr=off when GFX10 saddr!=off or GFX11 sve==0)
        test r15d, r15d
        jnz .fl_ld_normal
        test ebx, 0x2000
        jz .fl_ld_normal
        // GFX10 global/scratch load with lds: op0=vaddr (or off if scratch && saddr!=off), op1=saddr
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        lea rdi, [r13 + rt.RdnaInsn.ops]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_lds_va
        cmp ecx, ebp
        je .fl_lds_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_lds_sa
.fl_lds_va:
        mov esi, r11d
        and esi, 0xFF
        mov edx, r9d
        call rdna_set_vgpr
.fl_lds_sa:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 16
        and esi, 0x7F
        cmp esi, ebp
        je .fl_saddr_off
        mov edx, 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_saddr_go
        mov edx, 1
        jmp .fl_saddr_go
.fl_ld_normal:
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        mov edx, r12d
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        // SCRATCH vaddr is `off` when: GFX10 saddr!=off (ecx!=ebp), or GFX11 sve==0 (w1[23]==0)
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_ld_va
        test r15d, r15d
        jz .fl_ld_sc10
        test r11d, 0x00800000
        jnz .fl_ld_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_ld_after_va
.fl_ld_sc10:
        cmp ecx, ebp
        je .fl_ld_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_ld_after_va
.fl_ld_va:
        mov esi, r11d
        and esi, 0xFF
        mov edx, r9d
        call rdna_set_vgpr
.fl_ld_after_va:
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_FLAT
        je .ok
        // GLOBAL/SCRATCH also has saddr (or off)
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 16
        and esi, 0x7F
        cmp esi, ebp
        je .fl_saddr_off
        mov edx, 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_saddr_go
        mov edx, 1
.fl_saddr_go:
        // GLOBAL saddr (edx==2) cannot be exec_lo/exec_hi (126..127); GFX11 SCRATCH saddr (SReg_32_XEXEC_HI) cannot be exec_hi (127)
        cmp edx, 2
        jne .fl_saddr_sc_chk
        cmp esi, 126
        jae .unknown
        jmp .fl_saddr_call
.fl_saddr_sc_chk:
        test r15d, r15d
        jz .fl_saddr_call
        cmp esi, 127
        je .unknown
.fl_saddr_call:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok
.fl_saddr_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .ok

.fl_atomic:
        // Atomic with GLC: vdst, vaddr, vdata [, saddr]; without GLC: vaddr, vdata [, saddr]
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
        jz .fl_store
        // GLC atomic: op0=vdst (cmpswap/fcmpswap uses r12d>>1), op1=vaddr, op2=vdata, [op3=saddr]
        mov edx, r12d
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .fl_at_cs11
        cmp eax, 49
        je .fl_at_cs_half
        cmp eax, 62
        je .fl_at_cs_half
        cmp eax, 81
        je .fl_at_cs_half
        cmp eax, 94
        je .fl_at_cs_half
        jmp .fl_at_vdst
.fl_at_cs11:
        cmp eax, 52
        je .fl_at_cs_half
        cmp eax, 66
        je .fl_at_cs_half
        cmp eax, 80
        jne .fl_at_vdst
.fl_at_cs_half:
        shr edx, 1
.fl_at_vdst:
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 24
        call rdna_set_vgpr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_at_va
        test r15d, r15d
        jz .fl_at_sc10
        test r11d, 0x00800000
        jnz .fl_at_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_at_vdata
.fl_at_sc10:
        cmp ecx, ebp
        je .fl_at_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_at_vdata
.fl_at_va:
        mov esi, r11d
        and esi, 0xFF
        mov edx, r9d
        call rdna_set_vgpr
.fl_at_vdata:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_FLAT
        je .ok
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        shr esi, 16
        and esi, 0x7F
        cmp esi, ebp
        je .fl_saddr_off
        mov edx, 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_saddr_go
        mov edx, 1
        jmp .fl_saddr_go

.fl_store:
        // Store: vaddr, vdata [, saddr] (SCRATCH vaddr=off when GFX10 saddr!=off or GFX11 sve==0)
        lea rdi, [r13 + rt.RdnaInsn.ops]
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_st_va
        test r15d, r15d
        jz .fl_st_sc10
        test r11d, 0x00800000
        jnz .fl_st_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_st_vdata
.fl_st_sc10:
        cmp ecx, ebp
        je .fl_st_va
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .fl_st_vdata
.fl_st_va:
        mov esi, r11d
        and esi, 0xFF
        mov edx, r9d
        call rdna_set_vgpr
.fl_st_vdata:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        mov byte [r13 + rt.RdnaInsn.op_count], 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_FLAT
        je .ok
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 16
        and esi, 0x7F
        cmp esi, ebp
        je .fl_saddr_off
        mov edx, 2
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_SCRATCH
        jne .fl_saddr_go
        mov edx, 1
        jmp .fl_saddr_go

        // ---- MUBUF (0x38): GFX10 op=w0[25:18] (0..135); GFX11 op=w0[24:18] (w0[25]==0) ----
.is_mubuf:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_MUBUF
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_MUBUF
        mov eax, ebx
        shr eax, 18
        and eax, 0xFF
        test r15d, r15d
        jnz .mb_g11
        cmp eax, 136
        jae .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_mubuf]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        // Check GFX10 MUBUF legality: bit0=lds(w0[16]), bit1=tfe(w1[23]), bit2=0-op
        lea r9, [rel rtbl.tbl_g10_mubuf_leg]
        movzx ecx, byte [r9 + rax]
        test ebx, 0x00010000
        jz .mb10_tfe
        test cl, 1
        jz .unknown
.mb10_tfe:
        test r11d, 0x00800000
        jz .mb10_dlc
        test cl, 2
        jz .unknown
        // GFX10 MUBUF: lds (w0[16]) and tfe (w1[23]) are mutually exclusive
        test ebx, 0x00010000
        jnz .unknown
.mb10_dlc:
        // GFX10 MUBUF atomics cannot set dlc (w0[15])
        test r10d, 0x04000000
        jz .mb_chk0
        test ebx, 0x00008000
        jnz .unknown
        jmp .mb_chk0
.mb_g11:
        test eax, 0x80                  // GFX11 w0[25] must be 0
        jnz .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g11_mubuf]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        // Check GFX11 MUBUF legality: bit1=tfe(w1[21]), bit2=0-op
        lea r9, [rel rtbl.tbl_g11_mubuf_leg]
        movzx ecx, byte [r9 + rax]
        test r11d, 0x00200000
        jz .mb_chk0
        test cl, 2
        jz .unknown
.mb_chk0:
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        // 0-op (GFX10: 113, 114; GFX11: 43, 44 = buffer_gl0_inv / buffer_gl1_inv)
        test r15d, r15d
        jnz .mb_chk0_11
        cmp eax, 113
        je .mb10_inv
        cmp eax, 114
        jne .buf_common
.mb10_inv:
        test ebx, 0x0001F000
        jnz .unknown
        jmp .ok
.mb_chk0_11:
        cmp eax, 43
        je .mb11_inv
        cmp eax, 44
        jne .buf_common
.mb11_inv:
        test ebx, 0x00006000
        jnz .unknown
        test r11d, 0x00E00000
        jnz .unknown
        jmp .ok

        // ---- MTBUF (0x3A): GFX10 op=w1[21]:w0[18:15] (0..31), GFX11 op=w0[18:15] (0..15), fmt=w0[25:19] ----
.is_mtbuf:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_MTBUF
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_MTBUF
        mov eax, ebx
        shr eax, 19
        and eax, 0x7F
        mov qword [r13 + rt.RdnaInsn.mod_extra2], rax
        mov eax, ebx
        shr eax, 15
        and eax, 0x0F
        test r15d, r15d
        jnz .mt_g11
        test r11d, 0x00800000           // GFX10 w1[23] reserved
        jnz .unknown
        test r11d, 0x00200000           // GFX10 d16 bit w1[21]
        jz .mt_g10_lu
        or eax, 16
.mt_g10_lu:
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_mtbuf]
        jmp .mt_lu
.mt_g11:
        test r11d, 0x00200000           // GFX11 w1[21] reserved
        jnz .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g11_mtbuf]
.mt_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w

.buf_common:
        mov eax, r10d
        shr eax, 24
        and eax, 7
        mov byte [r13 + rt.RdnaInsn.mem_rw], al
        // MUBUF atomics cannot set tfe (w1[23]) on GFX10
        test al, rt.RACC_ATOMIC
        jz .buf_notfe
        test r15d, r15d
        jnz .buf_notfe
        test r11d, 0x00800000
        jnz .unknown
.buf_notfe:
        mov dl, rt.RCNT_VM
        cmp al, rt.RACC_WRITE
        jne .buf_cnt
        mov dl, rt.RCNT_VS
.buf_cnt:
        mov byte [r13 + rt.RdnaInsn.wait_counters], dl
        // Set GLC/SLC/DLC flags in insn_flags (GFX10: w0[14]=glc, w1[22]=slc, w0[15]=dlc; GFX11: w0[14]=glc, w0[12]=slc, w0[13]=dlc)
        test ebx, 0x4000
        jz .buf_fl_slc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
.buf_fl_slc:
        test r15d, r15d
        jnz .buf_fl_11
        test r11d, 0x00400000
        jz .buf_fl10_dlc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SLC
.buf_fl10_dlc:
        test ebx, 0x8000
        jz .buf_fl_done
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
        jmp .buf_fl_done
.buf_fl_11:
        test ebx, 0x1000
        jz .buf_fl11_dlc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_SLC
.buf_fl11_dlc:
        test ebx, 0x2000
        jz .buf_fl_done
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
.buf_fl_done:
        // Store 12-bit offset in mod_extra
        mov eax, ebx
        and eax, 0x0FFF
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax
        // Data count (+1 if TFE: GFX10 w1[23], GFX11 w1[21] on MUBUF)
        mov r12d, r10d
        shr r12d, 16
        and r12d, 0x1F
        test r12d, r12d
        jnz .buf_dc_ok
        mov r12d, 1
.buf_dc_ok:
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_MUBUF
        jne .buf_no_tfe_inc
        test r15d, r15d
        jnz .buf_tfe11
        test r11d, 0x00800000
        jz .buf_no_tfe_inc
        inc r12d
        jmp .buf_no_tfe_inc
.buf_tfe11:
        test r11d, 0x00200000
        jz .buf_no_tfe_inc
        inc r12d
.buf_no_tfe_inc:
        // If GFX10 MUBUF with lds (w0[16]), omit vdata (3 ops: vaddr, srsrc, soffset)
        test r15d, r15d
        jnz .buf_4ops
        cmp byte [r13 + rt.RdnaInsn.enc], rt.RENC_MUBUF
        jne .buf_4ops
        test ebx, 0x00010000
        jz .buf_4ops
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov eax, ebx
        shr eax, 12
        and eax, 3
        test eax, eax
        jz .buf_lds_va_off
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        cmp eax, 3
        jne .buf_lds_va_go
        mov edx, 2
.buf_lds_va_go:
        call rdna_set_vgpr
        jmp .buf_lds_srsrc
.buf_lds_va_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.buf_lds_srsrc:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        shr esi, 16
        and esi, 0x1F
        shl esi, 2
        mov edx, 4
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 24
        xor r8d, r8d
        cmp esi, 0xFF
        jne .buf_soff_go
        cmp rbp, 12
        jb .trunc
        mov r8d, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], r8d
        mov byte [r13 + rt.RdnaInsn.length], 12
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL
        jmp .buf_soff_go
.buf_4ops:
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        // op0 = vdata = w1[15:8]
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        // op1 = vaddr (GFX10: offen=w0[12], idxen=w0[13]; GFX11: offen=w1[22], idxen=w1[23])
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov eax, ebx
        shr eax, 12
        and eax, 3
        test r15d, r15d
        jz .buf_va_chk
        mov eax, r11d
        shr eax, 22
        and eax, 3
.buf_va_chk:
        test eax, eax
        jz .buf_va_off
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        cmp eax, 3
        jne .buf_va_go
        mov edx, 2
.buf_va_go:
        call rdna_set_vgpr
        jmp .buf_srsrc
.buf_va_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.buf_srsrc:
        // op2 = srsrc = (w1[20:16] << 2), 4 SGPRs
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 16
        and esi, 0x1F
        shl esi, 2
        mov edx, 4
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        // op3 = soffset = w1[31:24] (0xFF = 32-bit literal -> 12-byte instruction)
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        shr esi, 24
        xor r8d, r8d
        cmp esi, 0xFF
        jne .buf_soff_go
        cmp rbp, 12
        jb .trunc
        mov r8d, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], r8d
        mov byte [r13 + rt.RdnaInsn.length], 12
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_HAS_LITERAL
        mov byte [rdi + rt.RdnaOperand.flags], 1        // format as lit(0x...)
.buf_soff_go:
        mov edx, 1
        mov ecx, r15d
        call rdna_set_ssrc
        test eax, eax
        jnz .unknown
        jmp .ok

        // ---- MIMG (0x3C): GFX10 op=w0[24:18], g16=w0[0]; GFX11 op=w0[25:18] (0..144), nsa=w0[0] ----
.is_mimg:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_MIMG
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_MIMG
        mov eax, ebx
        shr eax, 18
        test r15d, r15d
        jnz .mi_g11_op
        and eax, 0x7F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_mimg]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        lea r9, [rel rtbl.tbl_g10_mimg_leg]
        movzx ecx, byte [r9 + rax]
        // GFX10 MIMG: d16 (w1[31]) is illegal on pck loads/stores (2..5, 10..11), get_resinfo (14), atomics (15..31), get_lod (96)
        test r11d, 0x80000000
        jz .mi10_g16
        cmp eax, 96
        je .unknown
        cmp eax, 14
        jb .mi10_d16_lo
        cmp eax, 31
        jbe .unknown
        jmp .mi10_g16
.mi10_d16_lo:
        cmp eax, 2
        jb .mi10_g16
        cmp eax, 5
        jbe .unknown
        cmp eax, 10
        je .unknown
        cmp eax, 11
        je .unknown
.mi10_g16:
        // Check w0[0] (g16) against leg bit 0
        test ebx, 1
        jz .mi_chk_hi
        test cl, 1
        jz .unknown
        // If op==0 and g16==1 -> image_msaa_load
        test eax, eax
        jnz .mi_chk_hi
        mov r10w, rtbl.RDNA_MNEM_IMAGE_MSAA_LOAD
        jmp .mi_chk_hi
.mi_g11_op:
        and eax, 0xFF
        cmp eax, 145
        jae .unknown
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g11_mimg]
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        lea r9, [rel rtbl.tbl_g11_mimg_leg]
        movzx ecx, byte [r9 + rax]
        test ebx, 1
        jz .mi_chk_hi
        test cl, 1
        jz .unknown
.mi_chk_hi:
        // Check w0[17:12] against leg bits 1..6 (bit1=w0[17], bit2=w0[16], ..., bit6=w0[12])
        // Reverse order: test each bit of w0[17:12]
        mov edx, ebx
        shr edx, 12
        and edx, 0x3F
        // leg bits 6:1 correspond to w0[12..17] reversed: bit6=w0[12], bit5=w0[13], bit4=w0[14], bit3=w0[15], bit2=w0[16], bit1=w0[17]
        // Check each bit cleanly
        test edx, 0x20
        jz .mi_b16
        test cl, 0x02
        jz .unknown
.mi_b16:
        test edx, 0x10
        jz .mi_b15
        test cl, 0x04
        jz .unknown
.mi_b15:
        test edx, 0x08
        jz .mi_b14
        test cl, 0x08
        jz .unknown
.mi_b14:
        test edx, 0x04
        jz .mi_b13
        test cl, 0x10
        jz .unknown
.mi_b13:
        test edx, 0x02
        jz .mi_b12
        test cl, 0x20
        jz .unknown
.mi_b12:
        test edx, 0x01
        jz .mi_leg_ok
        test cl, 0x40
        jz .unknown
.mi_leg_ok:
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 7
        mov byte [r13 + rt.RdnaInsn.mem_rw], al
        mov dl, rt.RCNT_VM
        cmp al, rt.RACC_WRITE
        jne .mi_cnt
        mov dl, rt.RCNT_VS
.mi_cnt:
        mov byte [r13 + rt.RdnaInsn.wait_counters], dl

        // Check NSA: GFX10 nsize = w0[2:1] (0..max_nsize[op]); GFX11 nsa = w0[0] (0 or 1 extra dword)
        xor eax, eax
        test r15d, r15d
        jnz .mi_nsa11
        mov eax, ebx
        shr eax, 1
        and eax, 3
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        lea r9, [rel rtbl.tbl_g10_mimg_nsize]
        movzx edx, byte [r9 + rcx]
        // When GFX10 g16 (w0[0]) is set, max_nsize is 2 (except op 59 and 111 which allow 3)
        test ebx, 1
        jz .mi10_ns_cmp
        cmp edx, 3
        jb .mi10_ns_cmp
        cmp ecx, 59
        je .mi10_ns_cmp
        cmp ecx, 111
        je .mi10_ns_cmp
        mov edx, 2
.mi10_ns_cmp:
        cmp al, dl
        ja .unknown
        jmp .mi_nsa_chk
.mi_nsa11:
        test ebx, 1                     // GFX11 nsa_en = w0[0]
        jz .mi_no_nsa
        mov eax, 1
.mi_nsa_chk:
        test eax, eax
        jz .mi_no_nsa
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_NSA
        lea ecx, [eax*4 + 8]
        cmp rbp, rcx
        jb .trunc
        mov byte [r13 + rt.RdnaInsn.length], cl
        mov edx, dword [r14 + 8]
        mov dword [r13 + rt.RdnaInsn.raw2], edx
        cmp eax, 2
        jb .mi_no_nsa
        mov edx, dword [r14 + 12]
        mov dword [r13 + rt.RdnaInsn.raw3], edx
        cmp eax, 3
        jb .mi_no_nsa
        mov edx, dword [r14 + 16]
        mov dword [r13 + rt.RdnaInsn.raw4], edx
.mi_no_nsa:
        // Normalize dmask (w0[11:8]), dim (GFX10: w0[5:3], GFX11: w0[4:2]), nsize (eax) into mod_extra = (nsize<<12)|(dmask<<8)|(dim<<3)
        mov r8d, eax                    // save nsize (0..3)
        mov eax, ebx
        test r15d, r15d
        jnz .mi_dim11
        shr eax, 3
        and eax, 7
        jmp .mi_dim_ok
.mi_dim11:
        shr eax, 2
        and eax, 7
.mi_dim_ok:
        mov edx, eax                    // edx = dim (0..7)
        shl eax, 3
        mov ecx, ebx
        and ecx, 0x0F00
        or eax, ecx
        shl r8d, 12
        or eax, r8d
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax

        // Compute exact MIMG vaddr dword count from tbl_g10/g11_mimg_addr[op], dim(edx), a16, g16
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .mi_af11
        lea r9, [rel rtbl.tbl_g10_mimg_addr]
        jmp .mi_af_ld
.mi_af11:
        lea r9, [rel rtbl.tbl_g11_mimg_addr]
.mi_af_ld:
        movzx eax, byte [r9 + rcx]      // eax = addr_flags
        test al, 0x80
        jz .mi_va_calc
        mov ebp, eax
        and ebp, 0x0F                   // special fixed count (get_resinfo=1, bvh=11/12)
        jmp .mi_va_ok
.mi_va_calc:
        // nc (coords) from dim(edx): 0->1, 1->2, 2->3, 3->3, 4->2, 5->3, 6->3, 7->4
        // ng (grads)  from dim(edx): 0->1, 1->2, 2->3, 3->2, 4->1, 5->2, 6->2, 7->2
        mov ecx, 1                      // nc
        mov r8d, 1                      // ng
        test edx, edx
        jz .mi_nc_ok
        cmp edx, 1
        je .mi_d1
        cmp edx, 2
        je .mi_d2
        cmp edx, 4
        je .mi_d4
        cmp edx, 7
        je .mi_d7
        // dim 3, 5, 6 -> nc=3, ng=2
        mov ecx, 3
        mov r8d, 2
        jmp .mi_nc_ok
.mi_d1:
        mov ecx, 2
        mov r8d, 2
        jmp .mi_nc_ok
.mi_d2:
        mov ecx, 3
        mov r8d, 3
        jmp .mi_nc_ok
.mi_d4:
        mov ecx, 2
        mov r8d, 1
        jmp .mi_nc_ok
.mi_d7:
        mov ecx, 4
        mov r8d, 2
.mi_nc_ok:
        // ebp = fixed (o + b + c) = popcnt(eax & 7)
        mov r9d, eax
        and r9d, 7
        popcnt ebp, r9d
        // gradients (bit 3): if set, add 2*((ng+1)>>1) if g16 else 2*ng
        test al, 0x08
        jz .mi_va_coords
        test al, 0x40                   // GFX11 *_g16 opcode
        jnz .mi_va_g16
        test r15d, r15d
        jnz .mi_va_g32
        test ebx, 1                     // GFX10 g16 = w0[0]
        jnz .mi_va_g16
.mi_va_g32:
        shl r8d, 1
        jmp .mi_va_gadd
.mi_va_g16:
        inc r8d
        and r8d, ~1                     // 2 * ((ng + 1) >> 1)
.mi_va_gadd:
        add ebp, r8d
.mi_va_coords:
        // coords + l(bit4) + cl(bit5)
        test al, 0x10
        jz .mi_va_cl
        inc ecx
.mi_va_cl:
        test al, 0x20
        jz .mi_va_a16
        inc ecx
.mi_va_a16:
        // If a16 (GFX10: w1[30], GFX11: w0[16]), coords = (ecx + 1) >> 1
        test r15d, r15d
        jnz .mi_a16_11
        test r11d, 0x40000000
        jz .mi_va_addc
        jmp .mi_a16_pack
.mi_a16_11:
        test ebx, 0x10000
        jz .mi_va_addc
.mi_a16_pack:
        inc ecx
        shr ecx, 1
.mi_va_addc:
        add ebp, ecx
.mi_va_ok:

        // vdata width: gather4* (shape low 5 bits == 4) uses 4; else popcnt(dmask) (default 1)
        mov eax, r10d
        shr eax, 16
        and eax, 0x1F
        cmp eax, 4
        jne .mi_dc_pop
        mov r12d, 4
        jmp .mi_dc_d16
.mi_dc_pop:
        mov eax, ebx
        shr eax, 8
        and eax, 0x0F
        popcnt r12d, eax
        test r12d, r12d
        jnz .mi_dc_d16
        mov r12d, 1
.mi_dc_d16:
        // d16 halves vdata count: (r12d + 1) >> 1 (GFX10: w1[31], GFX11: w0[17])
        test r15d, r15d
        jnz .mi_d16_11
        test r11d, 0x80000000
        jz .mi_dc_tfe
        inc r12d
        shr r12d, 1
        jmp .mi_dc_tfe
.mi_d16_11:
        test ebx, 0x20000
        jz .mi_dc_tfe
        inc r12d
        shr r12d, 1
.mi_dc_tfe:
        // tfe adds +1 to vdata count (GFX10: w0[16], GFX11: w1[21])
        test r15d, r15d
        jnz .mi_tfe_11
        test ebx, 0x10000
        jz .mi_dc_ok
        inc r12d
        jmp .mi_dc_ok
.mi_tfe_11:
        test r11d, 0x00200000
        jz .mi_dc_ok
        inc r12d
.mi_dc_ok:
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        // op0 = vdata = w1[15:8]
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, r12d
        call rdna_set_vgpr
        // op1 = vaddr = w1[7:0], count = ebp
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, r11d
        and esi, 0xFF
        mov edx, ebp
        call rdna_set_vgpr
        // op2 = srsrc = (w1[20:16] << 2), 8 SGPRs
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 16
        and esi, 0x1F
        shl esi, 2
        mov edx, 8
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        // If shape says 4 ops (sample/gather has ssamp); else ssamp field must be 0
        mov eax, r10d
        shr eax, 21
        and eax, 7
        cmp eax, 4
        jae .mi_has_samp
        test r15d, r15d
        jnz .mi_ns11
        test r11d, 0x03E00000
        jnz .unknown
        jmp .ok
.mi_ns11:
        test r11d, 0x7C000000
        jnz .unknown
        jmp .ok
.mi_has_samp:
        mov byte [r13 + rt.RdnaInsn.op_count], 4
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        mov esi, r11d
        test r15d, r15d
        jnz .mi_samp11
        shr esi, 21
        jmp .mi_samp_go
.mi_samp11:
        shr esi, 26
.mi_samp_go:
        and esi, 0x1F
        shl esi, 2
        mov edx, 4
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok

        // ---- SMEM (0x3D): w0[25:24]==0 ----
.is_smem:
        test ebx, 0x03000000
        jnz .unknown
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_SMEM
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_SMEM
        mov byte [r13 + rt.RdnaInsn.wait_counters], rt.RCNT_LGKM
        mov eax, ebx
        shr eax, 18
        and eax, 0x3F
        mov word [r13 + rt.RdnaInsn.opcode], ax
        lea r9, [rel rtbl.tbl_g10_smem]
        test r15d, r15d
        jz .sm_lu
        lea r9, [rel rtbl.tbl_g11_smem]
.sm_lu:
        mov r10d, dword [r9 + rax*4]
        test r10d, r10d
        jz .unknown
        mov word [r13 + rt.RdnaInsn.mnemonic], r10w
        mov eax, r10d
        shr eax, 24
        and eax, 7
        mov byte [r13 + rt.RdnaInsn.mem_rw], al
        // Signed 21-bit offset in w1[20:0]
        mov eax, r11d
        and eax, 0x1FFFFF
        test eax, 0x100000
        jz .sm_off_ok
        or eax, 0xFFE00000
.sm_off_ok:
        movsxd rax, eax
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax

        // Check 0-op SMEM (e.g. s_dcache_inv, s_gl1_inv): GFX10 any w0/w1; GFX11 w0[14:13]==0
        mov eax, r10d
        shr eax, 21
        and eax, 7                      // nops
        test eax, eax
        jnz .sm_has_ops
        test r15d, r15d
        jz .ok
        test ebx, 0x00006000
        jnz .unknown
        jmp .ok
.sm_has_ops:
        // s_atc_probe / s_atc_probe_buffer: GFX10 ops 38..39, GFX11 ops 34..35 (sdata is 7-bit imm; GFX11 w0[14:13]==0)
        movzx ecx, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sm_atc11
        cmp ecx, 38
        je .sm_do_ops
        cmp ecx, 39
        je .sm_do_ops
        jmp .sm_chk_sdata
.sm_atc11:
        cmp ecx, 34
        je .sm_atc11_chk
        cmp ecx, 35
        jne .sm_chk_sdata
.sm_atc11_chk:
        test ebx, 0x00006000
        jnz .unknown
        jmp .sm_do_ops
.sm_chk_sdata:
        // Set SMEM glc/dlc flags (GFX10: w0[16]=glc, w0[14]=dlc; GFX11: w0[14]=glc, w0[13]=dlc)
        test r15d, r15d
        jnz .sm_fl11
        test ebx, 0x10000
        jz .sm10_dlc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
.sm10_dlc:
        test ebx, 0x4000
        jz .sm_fl_done
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
        jmp .sm_fl_done
.sm_fl11:
        test ebx, 0x4000
        jz .sm11_dlc
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_GLC
.sm11_dlc:
        test ebx, 0x2000
        jz .sm_fl_done
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_DLC
.sm_fl_done:
        // SMEM sdata cannot be exec_lo/exec_hi (126..127) or m0 (124 on g10, 125 on g11)
        mov eax, ebx
        shr eax, 6
        and eax, 0x7F
        cmp eax, 126
        jae .unknown
        mov ecx, 124
        test r15d, r15d
        jz .sm_chk_m0
        mov ecx, 125
.sm_chk_m0:
        cmp eax, ecx
        je .unknown
.sm_do_ops:

        mov r12d, r10d
        shr r12d, 16
        and r12d, 0x1F                  // sdata count
        test r12d, r12d
        jnz .sm_dc_ok
        mov r12d, 1
.sm_dc_ok:
        mov byte [r13 + rt.RdnaInsn.op_count], 3
        // op0 = sdata = w0[12:6] (or 7-bit immediate for s_atc_probe / s_atc_probe_buffer)
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov esi, ebx
        shr esi, 6
        and esi, 0x7F
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sm_sd_11
        cmp eax, 38
        je .sm_sdata_imm
        cmp eax, 39
        je .sm_sdata_imm
        jmp .sm_sd_reg
.sm_sd_11:
        cmp eax, 34
        je .sm_sdata_imm
        cmp eax, 35
        je .sm_sdata_imm
.sm_sd_reg:
        mov edx, r12d
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .sm_sbase
.sm_sdata_imm:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_IMM_INT
        mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NONE
        mov qword [rdi + rt.RdnaOperand.imm], rsi
.sm_sbase:
        // GFX10 s_memtime (36) / s_memrealtime (37): 1 operand (sdata) only!
        test r15d, r15d
        jnz .sm_sbase_do
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        cmp eax, 36
        je .sm_1op
        cmp eax, 37
        jne .sm_sbase_do
.sm_1op:
        mov byte [r13 + rt.RdnaInsn.op_count], 1
        jmp .ok
.sm_sbase_do:
        // op1 = sbase = w0[5:0]*2, 4 SGPRs for s_buffer_* (ops 8..15) and s_atc_probe_buffer (g10:39, g11:35)
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        mov esi, ebx
        and esi, 0x3F
        shl esi, 1
        mov edx, 2
        movzx eax, word [r13 + rt.RdnaInsn.opcode]
        test r15d, r15d
        jnz .sm_sb_11
        cmp eax, 39
        je .sm_sb4
        jmp .sm_sb_rng
.sm_sb_11:
        cmp eax, 35
        je .sm_sb4
.sm_sb_rng:
        cmp eax, 8
        jb .sm_sb_go
        cmp eax, 15
        ja .sm_sb_go
.sm_sb4:
        mov edx, 4
.sm_sb_go:
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        // op2 = soffset = w1[31:25] (if null 0x7D/0x7C -> immediate offset)
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        mov esi, r11d
        shr esi, 25
        and esi, 0x7F
        mov ebp, 0x7D
        test r15d, r15d
        jz .sm_soff_chk
        mov ebp, 0x7C
.sm_soff_chk:
        cmp esi, ebp
        je .sm_imm_off
        mov edx, 1
        mov ecx, r15d
        call rdna_set_sdst
        test eax, eax
        jnz .unknown
        jmp .ok
.sm_imm_off:
        mov rax, qword [r13 + rt.RdnaInsn.mod_extra]
        test rax, rax
        jz .sm_null_off
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_IMM_INT
        mov qword [rdi + rt.RdnaOperand.imm], rax
        jmp .ok
.sm_null_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_SPECIAL
        mov byte [rdi + rt.RdnaOperand.reg_class], rt.RRC_NULL
        jmp .ok

        // ---- EXP (0x3E): en=w0[3:0], tgt=w0[9:4], GFX10: compr=w0[10], done=w0[11], vm=w0[12]; GFX11: done=w0[11], row_en=w0[13] ----
.is_exp:
        mov byte [r13 + rt.RdnaInsn.enc], rt.RENC_EXP
        mov byte [r13 + rt.RdnaInsn.mem_class], rt.RMEM_EXP
        mov byte [r13 + rt.RdnaInsn.mem_rw], rt.RACC_WRITE
        mov byte [r13 + rt.RdnaInsn.wait_counters], rt.RCNT_EXP
        test ebx, 0x800                 // done
        jz .exp_nodone
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_EXP_DONE
.exp_nodone:
        test r15d, r15d
        jnz .exp_nocompr
        test ebx, 0x400                 // compr (GFX10 only)
        jz .exp_nocompr
        or word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_EXP_COMPR
.exp_nocompr:
        mov eax, ebx
        and eax, 0x3FFF                 // en + tgt + flags (includes GFX11 row_en = 0x2000)
        mov qword [r13 + rt.RdnaInsn.mod_extra], rax
        mov byte [r13 + rt.RdnaInsn.op_count], 5
        // op0 = target = w0[9:4]
        lea rdi, [r13 + rt.RdnaInsn.ops]
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_EXP_TGT
        mov eax, ebx
        shr eax, 4
        and eax, 0x3F
        mov word [rdi + rt.RdnaOperand.reg_id], ax

        // op1..op4 = vsrc0..3 (or off if corresponding en bit == 0; GFX10 compr: ch0/1=vsrc0, ch2/3=vsrc1)
        test word [r13 + rt.RdnaInsn.insn_flags], rt.RIF_EXP_COMPR
        jnz .exp_compr
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test ebx, 1
        jz .exp_s0_off
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .exp_s1
.exp_s0_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.exp_s1:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        test ebx, 2
        jz .exp_s1_off
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .exp_s2
.exp_s1_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.exp_s2:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        test ebx, 4
        jz .exp_s2_off
        mov esi, r11d
        shr esi, 16
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .exp_s3
.exp_s2_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.exp_s3:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*4]
        test ebx, 8
        jz .exp_s3_off
        mov esi, r11d
        shr esi, 24
        mov edx, 1
        call rdna_set_vgpr
        jmp .ok
.exp_s3_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .ok

.exp_compr:
        // Compressed 16-bit export (GFX10): each en bit independently enables ch0..3 (ch0/1=vsrc0, ch2/3=vsrc1)
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE]
        test ebx, 1
        jz .expc_0_off
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .expc_1
.expc_0_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.expc_1:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*2]
        test ebx, 2
        jz .expc_1_off
        mov esi, r11d
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .expc_2
.expc_1_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.expc_2:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*3]
        test ebx, 4
        jz .expc_2_off
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .expc_3
.expc_2_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
.expc_3:
        lea rdi, [r13 + rt.RdnaInsn.ops + rt.RdnaOperand.SIZE*4]
        test ebx, 8
        jz .expc_3_off
        mov esi, r11d
        shr esi, 8
        and esi, 0xFF
        mov edx, 1
        call rdna_set_vgpr
        jmp .ok
.expc_3_off:
        mov byte [rdi + rt.RdnaOperand.kind], rt.ROP_OFF
        jmp .ok

.trunc:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_TRUNCATED
        mov byte [r13 + rt.RdnaInsn.length], 0
        mov eax, rt.RDNA_ERR_TRUNCATED
        jmp .ret_out
.unknown:
        mov byte [r13 + rt.RdnaInsn.status], rt.RDNA_ERR_UNKNOWN
        mov eax, rt.RDNA_ERR_UNKNOWN
        jmp .ret_out
.ok:
        xor eax, eax
.ret_out:
    end
    ret
end
