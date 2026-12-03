// tools/defogger/arch/a64/decode.asm — Native x86-64 structured AArch64 (A64) decoder
// Dependencies: tools/defogger/arch/a64/types.asm, tools/defogger/arch/a64/tables.asm
// Regions: text
// Host ISA: x86-64 (SysV AMD64 ABI, freestanding, zero OS calls, caller-owned buffers)

import "tools/defogger/arch/a64/types.asm" as t
import "tools/defogger/arch/a64/tables.asm" as tbl

if_arch x86
    bits 64
end

if_arch x86_64
    contract a64_decode
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract _add_op
        inputs    rbx
        outputs   rdi
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract _add_reg
        inputs    rax, rcx, rbx
        outputs   rdi
        clobbers  rax, flags
        stack_max 16
        stack_net 0
    end
    contract _add_vreg
        inputs    rax, rcx, rdx, rbx
        outputs   rdi
        clobbers  rax, flags
        stack_max 16
        stack_net 0
    end
    contract _add_imm
        inputs    rax, rcx, rbx
        outputs   rdi
        clobbers  rax, flags
        stack_max 16
        stack_net 0
    end
    contract _add_rel
        inputs    rax, rbx
        outputs   rdi
        clobbers  rax, flags
        stack_max 16
        stack_net 0
    end
    contract _decode_bitmask
        inputs    rax, rcx, rdx, r8
        outputs   rax, rdx
        clobbers  rcx, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_res
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract _dec_dp_imm
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _dec_branch_sys
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _dec_dp_reg
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _dec_ldst
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _dec_fp_simd
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract _dec_fp_scalar
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _dec_crypto
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _dec_simd_vec
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _dec_simd_scalar
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _dec_sve
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _dec_sve_ls
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _dec_sve_25
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _s25_while_mn
        inputs    rax
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_sve_05
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _s05_perm_mn
        inputs    rax
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_sve_04
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _s04_hwd_mn
        inputs    rcx, r8
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _s04_bhwd_mn
        inputs    rcx, r8
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_sve_6465
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _dec_sve_4445
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _s4_nshift_mn
        inputs    rdx
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_sme_ext
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract _dec_sme_c1
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract _sc0_split_tile_off
        inputs    rax, r10
        outputs   rcx, rdx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _sc0_split_mv_tile_off
        inputs    rax, r10, r11
        outputs   rcx, rdx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _sls_ld1_mnem
        inputs    rax, rcx, r10
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _sls_ldn_mnem
        inputs    rax, r10
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _sls_stn_mnem
        inputs    rax, r10
        outputs   rcx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _sls_add_prf_pg
        inputs    rbx, r12
        clobbers  rax, rdi, flags
        stack_max 16
        stack_net 0
    end
    contract _sls_add_z1_pgz
        inputs    rbx, r12, rsi
        clobbers  rax, rdx, rdi, flags
        stack_max 16
        stack_net 0
    end
    contract _sls_add_zn_pgz
        inputs    rbx, r12, rdx, rsi
        clobbers  rax, rdi, flags
        stack_max 16
        stack_net 0
    end
    contract _sls_add_zn_pg
        inputs    rbx, r12, rdx, rsi
        clobbers  rax, rdi, flags
        stack_max 16
        stack_net 0
    end
end

region text
if_arch x86_64
    align 16

    // =========================================================================
    // Operand construction helpers
    // =========================================================================

    // _add_op(rbx=insn*) -> rdi=op* (clamps at A64_MAX_OPERANDS-1)
    _add_op:
        movzx eax, byte [rbx + t.A64Insn.op_count]
        cmp eax, t.A64_MAX_OPERANDS
        jb .ao_ok
        mov eax, t.A64_MAX_OPERANDS - 1
        jmp .ao_ptr
    .ao_ok:
        add byte [rbx + t.A64Insn.op_count], 1
    .ao_ptr:
        shl eax, 5
        lea rdi, [rbx + t.A64Insn.operands]
        add rdi, rax
        mov byte [rdi + t.A64Operand.lane], t.LANE_NONE
        mov byte [rdi + t.A64Operand.shift_amt], t.SH_OMIT
        mov byte [rdi + t.A64Operand.mem_base], t.REG_NONE
        mov byte [rdi + t.A64Operand.mem_index], t.REG_NONE
        ret

    // _add_reg(eax=reg_class, ecx=reg_id, rbx=insn*) -> rdi=op*
    _add_reg:
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], al
        mov byte [rdi + t.A64Operand.reg_id], cl
        ret

    // _add_vreg(eax=reg_id, ecx=arr, edx=lane, rbx=insn*) -> rdi=op*
    _add_vreg:
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], cl
        mov byte [rdi + t.A64Operand.lane], dl
        ret

    // _add_imm(rax=val, ecx=opf_flags, rbx=insn*) -> rdi=op*
    _add_imm:
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_IMM
        mov qword [rdi + t.A64Operand.imm], rax
        mov word [rdi + t.A64Operand.flags], cx
        ret

    // _add_rel(rax=target, rbx=insn*) -> rdi=op*
    _add_rel:
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REL
        mov qword [rdi + t.A64Operand.imm], rax
        mov qword [rbx + t.A64Insn.branch_target], rax
        or word [rbx + t.A64Insn.insn_flags], t.IF_HAS_TARGET
        ret

    // =========================================================================
    // _decode_bitmask(eax=N, ecx=imms, edx=immr, r8d=sf) -> rax=imm64, edx=ok
    // Exact ARMv8 DecodeBitMasks(N, imms, immr)
    // =========================================================================
    _decode_bitmask:
        // If sf == 0 and N != 0 -> invalid
        test r8d, r8d
        jnz .dbm_sf_ok
        test eax, eax
        jnz .dbm_inv
    .dbm_sf_ok:
        // t = (N << 6) | (~imms & 0x3F)
        mov r9d, ecx
        not r9d
        and r9d, 0x3F
        shl eax, 6
        or r9d, eax
        cmp r9d, 2
        jb .dbm_inv
        bsr r10d, r9d                       // len = 1..6
        mov r9d, 1
        mov r11d, ecx                       // save imms
        mov ecx, r10d
        shl r9d, cl                         // esize = 1 << len (2..64)
        lea r10d, [r9d - 1]                 // levels = esize - 1

        mov eax, r11d
        and eax, r10d                       // s = imms & levels
        cmp eax, r10d
        je .dbm_inv                         // all-ones pattern invalid
        and edx, r10d                       // r = immr & levels

        // welem = (1ULL << (s + 1)) - 1
        mov ecx, eax
        add ecx, 1
        mov eax, 1
        shl rax, cl
        sub rax, 1                          // welem (s < 63 so cl <= 63)

        // mask_esize = (esize == 64) ? -1 : ((1ULL << esize) - 1)
        cmp r9d, 64
        je .dbm_rot64
        mov ecx, r9d
        mov r11d, 1
        shl r11, cl
        sub r11, 1                          // mask_esize
        test edx, edx
        jz .dbm_rep
        mov ecx, edx
        mov r10, rax
        shr r10, cl
        mov ecx, r9d
        sub ecx, edx
        shl rax, cl
        or rax, r10
        and rax, r11
        jmp .dbm_rep

    .dbm_rot64:
        mov ecx, edx
        ror rax, cl
        mov edx, 1
        ret

    .dbm_rep:
        // Replicate esize-bit pattern in rax across 64 bits
        mov ecx, r9d
    .dbm_rep_lp:
        cmp ecx, 64
        jae .dbm_rep_done
        mov r10, rax
        shl r10, cl
        or rax, r10
        add ecx, ecx
        jmp .dbm_rep_lp
    .dbm_rep_done:
        test r8d, r8d
        jnz .dbm_ok
        mov eax, eax                        // zero-extend 32-bit for sf==0
    .dbm_ok:
        mov edx, 1
        ret
    .dbm_inv:
        xor eax, eax
        xor edx, edx
        ret

    // =========================================================================
    // _dec_res (op0 == 0000): UDF, SME/SME2, or Reserved
    // =========================================================================
    _dec_res:
        // UDF: bits[31:16] == 0x0000
        mov eax, r12d
        shr eax, 16
        test eax, eax
        jnz .dr_chk_sme
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_UDF
        mov byte [rbx + t.A64Insn.cf_class], t.CF_UDF
        mov eax, r12d
        and eax, 0xFFFF
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .dr_chk_sme:
        // SME / SME2 live in op0==0000 with bit 31 == 1 (0x80/81, 0xA0/A1, 0xC0/C1, 0xE0/E1)
        test r12d, 0x80000000
        jz .dr_reserved
        mov eax, r12d
        shr eax, 24                         // top byte: 0x80/81, 0xA0/A1, 0xC0/C1, 0xE0/E1
        cmp eax, 0xE0
        je .sme_ldst
        cmp eax, 0xE1
        je .sme_ldst_q
        cmp eax, 0x80
        je .sme_op_80
        cmp eax, 0x81
        je .sme_op_81
        cmp eax, 0xA0
        je .sme_op_a0
        cmp eax, 0xA1
        je .sme_op_a1
        jmp .dr_reserved

    // ---- SME ZA Tile LD1/ST1 (0xE0: b/h/w/d, 0xE1: q) ----
    // Bit 15 = V (0=h, 1=v); Bit 4 MUST be 0!
    .sme_ldst_q:
        // Check SME LDR/STR ZA array vector: (w & 0xFFDF9C10) == 0xE1000000
        mov eax, r12d
        and eax, 0xFFDF9C10
        cmp eax, 0xE1000000
        je .sme_ldrstr_za
        // 11100001 11 L Rm V Rv[1:0] Pg[2:0] Rn 0 ZAt[3:0]
        mov eax, r12d
        and eax, 0x00C00010
        cmp eax, 0x00C00000
        jne .dr_reserved
        mov r8d, 4                          // msz = 4 (Q)
        jmp .sme_ldst_go
    .sme_ldrstr_za:
        // LDR/STR za[w(12+Rv), imm4], [Xn{, #imm4, mul vl}]
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SME
        or word [rbx + t.A64Insn.insn_flags], t.IF_SVE
        mov ecx, tbl.MN_LDR
        test r12d, 0x00200000
        jz .slza_m
        mov ecx, tbl.MN_STR
    .slza_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.arr], t.ARR_NONE
        mov byte [rdi + t.A64Operand.mem_flags], 0x44   // bit2=array, bit6=w12..15
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov eax, r12d
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        // Op 1: [Xn{, #imm4, mul vl}]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        and eax, 15
        test eax, eax
        jz .slza_noimm
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_MUL_VL
        mov qword [rdi + t.A64Operand.imm], rax
    .slza_noimm:
        xor eax, eax
        ret
    .sme_ldst:
        test r12d, 0x10                     // bit 4 must be 0
        jnz .dr_reserved
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // msz = 0(B),1(H),2(W),3(D)
    .sme_ldst_go:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SME
        mov r9d, r12d
        shr r9d, 21
        and r9d, 1                          // L: 0=ld1, 1=st1
        // Select mnemonic
        test r9d, r9d
        jnz .sme_st_mn
        mov ecx, tbl.MN_LD1B
        test r8d, r8d
        jz .sme_ls_mset
        mov ecx, tbl.MN_LD1H
        cmp r8d, 1
        je .sme_ls_mset
        mov ecx, tbl.MN_LD1W
        cmp r8d, 2
        je .sme_ls_mset
        mov ecx, tbl.MN_LD1D
        cmp r8d, 3
        je .sme_ls_mset
        mov ecx, tbl.MN_LD1Q
        jmp .sme_ls_mset
    .sme_st_mn:
        mov ecx, tbl.MN_ST1B
        test r8d, r8d
        jz .sme_ls_mset
        mov ecx, tbl.MN_ST1H
        cmp r8d, 1
        je .sme_ls_mset
        mov ecx, tbl.MN_ST1W
        cmp r8d, 2
        je .sme_ls_mset
        mov ecx, tbl.MN_ST1D
        cmp r8d, 3
        je .sme_ls_mset
        mov ecx, tbl.MN_ST1Q
    .sme_ls_mset:
        mov word [rbx + t.A64Insn.mnemonic], cx
        // Op 0: OP_ZA_SLICE {za<tile><h|v>.<arr>[w<rv+12>, <off>]}
        //   ZAt_off = bits[3:0]; shift = 4 - msz; tile = bits >> shift; off = bits & ((1<<shift)-1)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov eax, r12d
        and eax, 15                         // bits[3:0]
        mov ecx, 4
        sub ecx, r8d                        // shift = 4 - msz (4,3,2,1,0)
        mov edx, eax
        shr edx, cl                         // tile
        mov byte [rdi + t.A64Operand.reg_id], dl
        mov edx, 1
        shl edx, cl
        sub edx, 1
        and eax, edx                        // off
        mov qword [rdi + t.A64Operand.imm], rax
        lea eax, [r8d + t.ARR_B]            // ARR_B..ARR_Q
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 13
        and eax, 3                          // Rv (0..3)
        mov byte [rdi + t.A64Operand.lane], al
        mov eax, r12d
        shr eax, 15
        and eax, 1                          // V = bit 15 (0=h, 1=v)
        or eax, 2                           // wrap in { ... }
        mov byte [rdi + t.A64Operand.mem_flags], al
        // Op 1: Pg (p0..p7, /z if load, none if store)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        test r9d, r9d
        jnz .sme_ls_mem
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
    .sme_ls_mem:
        // Op 2: [Xn|SP{, Xm{, lsl #msz}}] (omit Xm if Rm==31)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // Rm
        cmp eax, 31
        je .sme_ls_noidx
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_index], al
        test r8d, r8d
        jz .sme_ls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], r8b
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        jmp .sme_ls_ok
    .sme_ls_noidx:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
    .sme_ls_ok:
        xor eax, eax
        ret

    // ---- SME Outer Products (0x80/81/A0/A1, bit23==1) ----
    // Common emitter: r8d=mnem, r9d=dst_arr(H/S/D), r10d=src_arr(B/H/S/D)
    .sme_op_80:
        test r12d, 0x00800000
        jz .dr_reserved
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // bits[22:21]: 0=S/S, 1=FP8, 2=D/D
        mov ecx, r12d
        shr ecx, 3
        and ecx, 3                          // bits[4:3]: bit4=S(sub), bit3=op
        test eax, eax
        jz .sme_80_s
        cmp eax, 1
        je .sme_80_fp8
        cmp eax, 2
        jne .dr_reserved
        // 80c: fmopa/fmops za.d, z.d, z.d (bit3 must be 0)
        test ecx, 1
        jnz .dr_reserved
        mov r8d, tbl.MN_FMOPA
        test ecx, 2
        jz .sme_80_d_go
        mov r8d, tbl.MN_FMOPS
    .sme_80_d_go:
        mov r9d, t.ARR_D
        mov r10d, t.ARR_D
        jmp .sme_op_emit
    .sme_80_s:
        // 808: bit3=0 -> fmopa/fmops, bit3=1 -> bmopa/bmops (S/S)
        mov r8d, tbl.MN_FMOPA
        test ecx, 1
        jz .sme_80_s_sub
        mov r8d, tbl.MN_BMOPA
    .sme_80_s_sub:
        test ecx, 2
        jz .sme_80_s_go
        add r8d, 1                          // fmops / bmops
    .sme_80_s_go:
        mov r9d, t.ARR_S
        mov r10d, t.ARR_S
        jmp .sme_op_emit
    .sme_80_fp8:
        // 80a: fmopa (bit4 must be 0), bit3=0 -> za.s/z.b, bit3=1 -> za.h/z.b
        test ecx, 2
        jnz .dr_reserved
        mov r8d, tbl.MN_FMOPA
        mov r9d, t.ARR_S
        test ecx, 1
        jz .sme_80_fp8_go
        mov r9d, t.ARR_H
    .sme_80_fp8_go:
        mov r10d, t.ARR_B
        jmp .sme_op_emit

    .sme_op_81:
        test r12d, 0x00800000
        jz .dr_reserved
        mov eax, r12d
        shr eax, 21
        and eax, 3
        cmp eax, 1
        ja .dr_reserved
        mov ecx, r12d
        shr ecx, 3
        and ecx, 3                          // bit4=sub, bit3=sel
        mov r10d, t.ARR_H
        test eax, eax
        jnz .sme_81_a
        // 818: bit3=0 -> bfmopa/s (.s), bit3=1 -> fmopa/s (.h)
        mov r8d, tbl.MN_BFMOPA
        mov r9d, t.ARR_S
        test ecx, 1
        jz .sme_81_sub
        mov r8d, tbl.MN_FMOPA
        mov r9d, t.ARR_H
        jmp .sme_81_sub
    .sme_81_a:
        // 81a: bit3=0 -> fmopa/s (.s), bit3=1 -> bfmopa/s (.h)
        mov r8d, tbl.MN_FMOPA
        mov r9d, t.ARR_S
        test ecx, 1
        jz .sme_81_sub
        mov r8d, tbl.MN_BFMOPA
        mov r9d, t.ARR_H
    .sme_81_sub:
        test ecx, 2
        jz .sme_op_emit
        add r8d, 1
        jmp .sme_op_emit

    .sme_op_a0:
        test r12d, 0x00800000
        jz .sme2_mv_ls
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // 0=a08, 1=a0a, 2=a0c, 3=a0e
        mov ecx, r12d
        shr ecx, 3
        and ecx, 3                          // bit4=sub, bit3=h16
        mov r8d, tbl.MN_SMOPA
        test eax, 1
        jz .sme_a0_sz
        mov r8d, tbl.MN_SUMOPA
    .sme_a0_sz:
        test eax, 2
        jnz .sme_a0_d
        // S tile
        mov r9d, t.ARR_S
        mov r10d, t.ARR_B
        test ecx, 1
        jz .sme_a0_sub
        test eax, 1
        jnz .dr_reserved                    // a0a bit3=1 unalloc
        mov r10d, t.ARR_H
        jmp .sme_a0_sub
    .sme_a0_d:
        // D tile (bit3 must be 0)
        test ecx, 1
        jnz .dr_reserved
        mov r9d, t.ARR_D
        mov r10d, t.ARR_H
    .sme_a0_sub:
        test ecx, 2
        jz .sme_op_emit
        add r8d, 1
        jmp .sme_op_emit

    .sme_op_a1:
        test r12d, 0x00800000
        jz .sme2_mv_ls
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // 0=a18, 1=a1a, 2=a1c, 3=a1e
        mov ecx, r12d
        shr ecx, 3
        and ecx, 3
        mov r8d, tbl.MN_USMOPA
        test eax, 1
        jz .sme_a1_sz
        mov r8d, tbl.MN_UMOPA
    .sme_a1_sz:
        test eax, 2
        jnz .sme_a1_d
        mov r9d, t.ARR_S
        mov r10d, t.ARR_B
        test ecx, 1
        jz .sme_a1_sub
        test eax, 1
        jnz .dr_reserved
        mov r8d, tbl.MN_UMOPA               // a18 bit3=1 -> umopa/s .h
        mov r10d, t.ARR_H
        jmp .sme_a1_sub
    .sme_a1_d:
        test ecx, 1
        jnz .dr_reserved
        mov r9d, t.ARR_D
        mov r10d, t.ARR_H
        jmp .sme_a0_sub

    // ---- SME2 Multi-Vector Contiguous (0xA0) & Strided (0xA1) Loads & Stores (bit 23 == 0) ----
    .sme2_mv_ls:
        // If I (bit22) == 1 (imm mode), bit 20 must be 0
        test r12d, 0x00400000
        jz .sm2ls_i_ok
        test r12d, 0x00100000
        jnz .dr_reserved
    .sm2ls_i_ok:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_SME2 >> 32
        or word [rbx + t.A64Insn.insn_flags], t.IF_SVE
        mov r8d, r12d
        shr r8d, 13
        and r8d, 3                          // msz (0=B,1=H,2=W,3=D)
        mov r9d, 2                          // nreg = 2
        test r12d, 0x8000                   // N = bit 15
        jz .sm2ls_n_ok
        mov r9d, 4                          // nreg = 4
    .sm2ls_n_ok:
        mov eax, r12d
        and eax, 31                         // raw Zt
        test r12d, 0x01000000               // S = bit 24 (0=contig, 1=strided)
        jnz .sm2ls_strided
        // Contiguous: N=0 -> NT=bit0, reg=Zt&0x1E; N=1 -> bit1 must be 0, NT=bit0, reg=Zt&0x1C
        cmp r9d, 4
        jne .sm2ls_c2
        test eax, 2
        jnz .dr_reserved
        mov edx, eax
        and edx, 1                          // NT
        and eax, 0x1C                       // reg_id
        jmp .sm2ls_mn
    .sm2ls_c2:
        mov edx, eax
        and edx, 1                          // NT
        and eax, 0x1E                       // reg_id
        jmp .sm2ls_mn
    .sm2ls_strided:
        // Strided: N=0 -> NT=bit3, reg=(Zt&0x10)|(Zt&7), stride=8
        //          N=1 -> bit2 must be 0, NT=bit3, reg=(Zt&0x10)|(Zt&3), stride=4
        mov edx, eax
        shr edx, 3
        and edx, 1                          // NT
        cmp r9d, 4
        jne .sm2ls_s2
        test eax, 4
        jnz .dr_reserved
        and eax, 0x13                       // (Zt&0x10)|(Zt&3)
        jmp .sm2ls_mn
    .sm2ls_s2:
        and eax, 0x17                       // (Zt&0x10)|(Zt&7)
    .sm2ls_mn:
        // eax = reg_id, edx = NT(0/1), r8d = msz(0..3), r9d = nreg(2/4)
        mov r10d, eax                       // save reg_id
        test r12d, 0x00200000               // L = bit 21 (0=load, 1=store)
        jnz .sm2ls_st_mn
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        lea ecx, [r8d + tbl.MN_LD1B]
        test edx, edx
        jz .sm2ls_emit
        lea ecx, [r8d + tbl.MN_LDNT1B]
        jmp .sm2ls_emit
    .sm2ls_st_mn:
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        lea ecx, [r8d + tbl.MN_ST1B]
        test edx, edx
        jz .sm2ls_emit
        lea ecx, [r8d + tbl.MN_STNT1B]
    .sm2ls_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        // Op 0: { zN.t ... }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], r10b
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], r9b
        test r12d, 0x01000000
        jnz .sm2ls_fl_str
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sm2ls_op1
    .sm2ls_fl_str:
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_STRIDE
        mov eax, 8
        cmp r9d, 4
        jne .sm2ls_st_set
        mov eax, 4
    .sm2ls_st_set:
        mov qword [rdi + t.A64Operand.aux], rax
    .sm2ls_op1:
        // Op 1: PN(8 + bits[12:10])[/z if load]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_PN
        mov eax, r12d
        shr eax, 10
        and eax, 7
        add eax, 8
        mov byte [rdi + t.A64Operand.reg_id], al
        test r12d, 0x00200000
        jnz .sm2ls_op2
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
    .sm2ls_op2:
        // Op 2: [Xn, Xm{, lsl #msz}] (I==0) or [Xn{, #simm4*nreg, mul vl}] (I==1)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        test r12d, 0x00400000
        jnz .sm2ls_imm
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        test r8d, r8d
        jz .sm2ls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], r8b
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret
    .sm2ls_imm:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 16
        and eax, 15
        shl rax, 60
        sar rax, 60
        imul rax, r9
        test rax, rax
        jz .sm2ls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED | t.OPF_MUL_VL
    .sm2ls_ok:
        xor eax, eax
        ret
    .sme_a1_sub:
        test ecx, 2
        jz .sme_op_emit
        add r8d, 1

    .sme_op_emit:
        // Validate ZAd bits[2:0] against r9d (H: <=1, S: <=3, D: <=7)
        mov eax, r12d
        and eax, 7
        cmp r9d, t.ARR_H
        jne .sme_oe_cs
        cmp eax, 1
        ja .dr_reserved
        jmp .sme_oe_ok
    .sme_oe_cs:
        cmp r9d, t.ARR_S
        jne .sme_oe_ok
        cmp eax, 3
        ja .dr_reserved
    .sme_oe_ok:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SME
        mov word [rbx + t.A64Insn.mnemonic], r8w
        // Op 0: za<d>.<r9d>
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZA
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        // Op 1: Pn/m (bits[12:10])
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        // Op 2: Pm/m (bits[15:13])
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 13
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        // Op 3: Zn.<r10d> (bits[9:5])
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        // Op 4: Zm.<r10d> (bits[20:16])
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .dr_reserved:
        // Fallback to _dec_sme_ext / _dec_sme_c1 for SME2 / SME2.1 (0x80/81/A0/A1/C0/C1)
        test r12d, 0x80000000
        jz .dr_res_ret
        mov eax, r12d
        shr eax, 24
        cmp eax, 0xE0
        jae .dr_res_ret
        cmp eax, 0xC1
        je .dr_sme_c1
        call _dec_sme_ext
        ret
    .dr_sme_c1:
        call _dec_sme_c1
        ret
    .dr_res_ret:
        mov eax, t.A64_ERR_RESERVED
        ret

    // =========================================================================
    // _dec_dp_imm (op0 == 100x): Data Processing — Immediate
    // op1 = bits[25:23]
    // =========================================================================
    _dec_dp_imm:
        mov eax, r12d
        shr eax, 23
        and eax, 7                          // op1 = bits[25:23]
        cmp eax, 1
        jbe .di_pcrel                       // 00x: PC-rel addressing
        cmp eax, 2
        je .di_addsub                       // 010: Add/Sub imm
        cmp eax, 3
        je .di_addsub_tag                   // 011: Add/Sub imm with tags (MTE)
        cmp eax, 4
        je .di_logical                      // 100: Logical imm
        cmp eax, 5
        je .di_movwide                      // 101: Move wide imm
        cmp eax, 6
        je .di_bitfield                     // 110: Bitfield
        jmp .di_extract                     // 111: Extract

    // ---- PC-rel addressing: ADR (op=0) / ADRP (op=1) ----
    .di_pcrel:
        mov eax, r12d
        shr eax, 5
        and eax, 0x7FFFF                    // immhi[23:5] (19 bits)
        shl eax, 2
        mov ecx, r12d
        shr ecx, 29
        and ecx, 3                          // immlo[30:29]
        or eax, ecx                         // 21-bit signed imm
        shl rax, 43
        sar rax, 43                         // sign-extend 21 -> 64

        test r12d, 0x80000000               // bit 31 = op
        jnz .di_adrp
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ADR
        add rax, r13                        // pc + imm
        jmp .di_pcrel_emit
    .di_adrp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ADRP
        shl rax, 12
        mov rcx, r13
        and rcx, -4096                      // pc & ~0xFFF
        add rax, rcx
    .di_pcrel_emit:
        push rax
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        call _add_rel
        xor eax, eax
        ret

    // ---- Add/Sub immediate: ADD / ADDS / SUB / SUBS (+ MOV/CMP/CMN aliases) ----
    .di_addsub:
        mov eax, r12d
        shr eax, 22
        and eax, 1                          // sh = bit 22
        // Note: bit 23 is 0 here (op1==010)
        mov r8d, r12d
        shr r8d, 31                         // sf
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // op(bit30):S(bit29) -> 0=add,1=adds,2=sub,3=subs
        mov r10d, r12d
        and r10d, 31                        // rd
        mov r11d, r12d
        shr r11d, 5
        and r11d, 31                        // rn
        mov edx, r12d
        shr edx, 10
        and edx, 0xFFF                      // imm12

        // Check MOV (to/from SP) alias: ADD (op=0,S=0), sh==0, imm12==0, (rd==31 || rn==31)
        test r9d, r9d
        jnz .di_as_chk_cmp
        test eax, eax
        jnz .di_as_general
        test edx, edx
        jnz .di_as_general
        cmp r10d, 31
        je .di_as_mov
        cmp r11d, 31
        jne .di_as_general
    .di_as_mov:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, t.RC_WSP
        test r8d, r8d
        jz .di_as_mov_w
        mov eax, t.RC_XSP
    .di_as_mov_w:
        push rax
        mov ecx, r10d
        call _add_reg
        pop rax
        mov ecx, r11d
        call _add_reg
        xor eax, eax
        ret

    .di_as_chk_cmp:
        // CMP / CMN alias: S==1 (r9d==1 or r9d==3) and rd==31
        test r9d, 1
        jz .di_as_general
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        cmp r10d, 31
        jne .di_as_general
        mov ecx, tbl.MN_CMN
        cmp r9d, 1
        je .di_as_cmp_mn
        mov ecx, tbl.MN_CMP
    .di_as_cmp_mn:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax                            // sh
        push rdx                            // imm12
        mov eax, t.RC_WSP
        test r8d, r8d
        jz .di_as_cmp_rn
        mov eax, t.RC_XSP
    .di_as_cmp_rn:
        mov ecx, r11d
        call _add_reg
        pop rax                             // imm12
        mov ecx, t.OPF_HEX
        call _add_imm
        pop rax                             // sh
        test eax, eax
        jz .di_as_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], 12
    .di_as_ok:
        xor eax, eax
        ret

    .di_as_general:
        push rax                            // sh
        push rdx                            // imm12
        // Select mnemonic
        mov ecx, tbl.MN_ADD
        test r9d, r9d
        je .di_as_mset
        mov ecx, tbl.MN_ADDS
        cmp r9d, 1
        je .di_as_mset
        mov ecx, tbl.MN_SUB
        cmp r9d, 2
        je .di_as_mset
        mov ecx, tbl.MN_SUBS
    .di_as_mset:
        mov word [rbx + t.A64Insn.mnemonic], cx
        // Rd: ZR if S==1 else SP
        mov eax, t.RC_WSP
        test r9d, 1
        jz .di_as_rd_sp
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_as_rd_go
        mov eax, t.RC_X
        jmp .di_as_rd_go
    .di_as_rd_sp:
        test r8d, r8d
        jz .di_as_rd_go
        mov eax, t.RC_XSP
    .di_as_rd_go:
        mov ecx, r10d
        call _add_reg
        // Rn: always SP
        mov eax, t.RC_WSP
        test r8d, r8d
        jz .di_as_rn_go
        mov eax, t.RC_XSP
    .di_as_rn_go:
        mov ecx, r11d
        call _add_reg
        pop rax                             // imm12
        mov ecx, t.OPF_HEX
        call _add_imm
        pop rax                             // sh
        test eax, eax
        jz .di_as_done
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], 12
    .di_as_done:
        xor eax, eax
        ret

    // ---- Add/Sub immediate with tags (MTE): ADDG / SUBG, and CSSC SMAX/UMAX/SMIN/UMIN imm ----
    .di_addsub_tag:
        test r12d, 0x00400000               // bit 22 (o2): 1 = CSSC minmax imm
        jnz .di_cssc_minmax
        // ADDG / SUBG: sf=1, S=0 (bit29=0), o2=0 (bit22=0); op3(bits15:14) ignored per Arm ARM
        test r12d, 0x80000000
        jz .di_unk
        test r12d, 0x20000000               // bit29
        jnz .di_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov ecx, tbl.MN_ADDG
        test r12d, 0x40000000
        jz .di_ast_mn
        mov ecx, tbl.MN_SUBG
    .di_ast_mn:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        // uimm6 = bits[21:16] << 4
        mov eax, r12d
        shr eax, 16
        and eax, 0x3F
        shl eax, 4
        mov ecx, t.OPF_HEX
        call _add_imm
        // uimm4 = bits[13:10]
        mov eax, r12d
        shr eax, 10
        and eax, 15
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .di_cssc_minmax:
        // FEAT_CSSC: sf 0 0 100011 1 opc[3:0] imm8 Rn Rd
        test r12d, 0x60000000               // op=0, S=0
        jnz .di_unk
        mov eax, r12d
        shr eax, 18
        and eax, 15                         // opc: 0=smax, 1=umax, 2=smin, 3=umin
        cmp eax, 3
        ja .di_unk
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_SMAX
        mov edx, t.OPF_HEX | t.OPF_SIGNED
        test eax, eax
        jz .di_cmm_go
        mov ecx, tbl.MN_UMAX
        mov edx, t.OPF_HEX
        cmp eax, 1
        je .di_cmm_go
        mov ecx, tbl.MN_SMIN
        mov edx, t.OPF_HEX | t.OPF_SIGNED
        cmp eax, 2
        je .di_cmm_go
        mov ecx, tbl.MN_UMIN
        mov edx, t.OPF_HEX
    .di_cmm_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rdx
        mov eax, t.RC_W
        test r12d, 0x80000000
        jz .di_cmm_w
        mov eax, t.RC_X
    .di_cmm_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 10
        and eax, 0xFF
        pop rcx
        test ecx, t.OPF_SIGNED
        jz .di_cmm_imm
        movsx rax, al
    .di_cmm_imm:
        call _add_imm
        xor eax, eax
        ret

    // ---- Logical immediate: AND / ORR / EOR / ANDS (+ MOV / TST) ----
    .di_logical:
        mov r8d, r12d
        shr r8d, 31                         // sf
        mov eax, r12d
        shr eax, 22
        and eax, 1                          // N
        mov ecx, r12d
        shr ecx, 10
        and ecx, 0x3F                       // imms
        mov edx, r12d
        shr edx, 16
        and edx, 0x3F                       // immr
        call _decode_bitmask
        test edx, edx
        jz .di_unk                          // invalid bitmask

        push rax                            // imm64
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // opc: 0=and, 1=orr, 2=eor, 3=ands
        mov r10d, r12d
        and r10d, 31                        // rd
        mov r11d, r12d
        shr r11d, 5
        and r11d, 31                        // rn

        // Check TST alias: opc==3 && rd==31
        cmp r9d, 3
        jne .di_log_chk_mov
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        cmp r10d, 31
        jne .di_log_gen
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TST
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_log_tst_w
        mov eax, t.RC_X
    .di_log_tst_w:
        mov ecx, r11d
        call _add_reg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .di_log_chk_mov:
        // Check MOV (bitmask imm) alias: opc==1 (ORR) && rn==31
        // (Note: MoveWidePreferred check — llvm-objdump emits mov whenever ORR with Rn=ZR
        // unless imm can be encoded as MOVZ/MOVN, in which case it emits orr.
        // We emit mov when opc==1 && rn==31 && !movewide_preferred.)
        cmp r9d, 1
        jne .di_log_gen
        cmp r11d, 31
        jne .di_log_gen
        // Check if move-wide preferred: fits in 16-bit chunk or ~imm fits in 16-bit chunk
        mov rax, qword [rsp]
        test r8d, r8d
        jnz .di_log_mwp64
        // 32-bit: check (imm & 0xFFFF0000)==0 || (imm & 0x0000FFFF)==0 || (~imm & 0xFFFF0000)==0 || (~imm & 0x0000FFFF)==0
        mov ecx, eax
        test ecx, 0xFFFF0000
        jz .di_log_gen
        test ecx, 0x0000FFFF
        jz .di_log_gen
        not ecx
        test ecx, 0xFFFF0000
        jz .di_log_gen
        test ecx, 0x0000FFFF
        jz .di_log_gen
        jmp .di_log_mov
    .di_log_mwp64:
        // 64-bit: check if <=1 of the 4 16-bit halfwords is nonzero (or !=0xFFFF)
        mov rcx, rax
        mov edx, 0xFFFF
        xor r10d, r10d                         // nonzero count
        xor r11d, r11d                         // non-FFFF count
        // unrolled 4 chunks
        test rcx, rdx
        jz .mwp_c0z
        add r10d, 1
    .mwp_c0z:
        mov r9, rcx
        and r9, rdx
        cmp r9, rdx
        je .mwp_c0f
        add r11d, 1
    .mwp_c0f:
        shr rcx, 16
        test rcx, rdx
        jz .mwp_c1z
        add r10d, 1
    .mwp_c1z:
        mov r9, rcx
        and r9, rdx
        cmp r9, rdx
        je .mwp_c1f
        add r11d, 1
    .mwp_c1f:
        shr rcx, 16
        test rcx, rdx
        jz .mwp_c2z
        add r10d, 1
    .mwp_c2z:
        mov r9, rcx
        and r9, rdx
        cmp r9, rdx
        je .mwp_c2f
        add r11d, 1
    .mwp_c2f:
        shr rcx, 16
        test rcx, rdx
        jz .mwp_c3z
        add r10d, 1
    .mwp_c3z:
        mov r9, rcx
        and r9, rdx
        cmp r9, rdx
        je .mwp_c3f
        add r11d, 1
    .mwp_c3f:
        cmp r10d, 1
        jbe .di_log_gen_restore
        cmp r11d, 1
        jbe .di_log_gen_restore
    .di_log_mov:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, t.RC_WSP
        test r8d, r8d
        jz .di_log_mov_w
        mov eax, t.RC_XSP
    .di_log_mov_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        test r8d, r8d
        jnz .di_log_mov_imm
        movsxd rax, eax
    .di_log_mov_imm:
        call _add_imm
        xor eax, eax
        ret

    .di_log_gen_restore:
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3
        mov r10d, r12d
        and r10d, 31
        mov r11d, r12d
        shr r11d, 5
        and r11d, 31
    .di_log_gen:
        mov ecx, tbl.MN_AND
        test r9d, r9d
        je .di_log_mset
        mov ecx, tbl.MN_ORR
        cmp r9d, 1
        je .di_log_mset
        mov ecx, tbl.MN_EOR
        cmp r9d, 2
        je .di_log_mset
        mov ecx, tbl.MN_ANDS
    .di_log_mset:
        mov word [rbx + t.A64Insn.mnemonic], cx
        // Rd: SP for AND/ORR/EOR, ZR for ANDS
        mov eax, t.RC_WSP
        cmp r9d, 3
        jne .di_log_rd_sp
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_log_rd_go
        mov eax, t.RC_X
        jmp .di_log_rd_go
    .di_log_rd_sp:
        test r8d, r8d
        jz .di_log_rd_go
        mov eax, t.RC_XSP
    .di_log_rd_go:
        mov ecx, r10d
        call _add_reg
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_log_rn_go
        mov eax, t.RC_X
    .di_log_rn_go:
        mov ecx, r11d
        call _add_reg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // ---- Move wide immediate: MOVN (0) / MOVZ (2) / MOVK (3) (+ MOV alias) ----
    .di_movwide:
        mov r8d, r12d
        shr r8d, 31                         // sf
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // opc
        cmp r9d, 1
        je .di_unk                          // opc==01 unallocated
        mov r10d, r12d
        shr r10d, 21
        and r10d, 3                         // hw
        test r8d, r8d
        jnz .di_mw_hw_ok
        cmp r10d, 2
        jae .di_unk                         // hw>=2 invalid when sf==0
    .di_mw_hw_ok:
        mov r11d, r12d
        shr r11d, 5
        and r11d, 0xFFFF                    // imm16

        // MOV alias for MOVZ (opc==2): !(imm16==0 && hw!=0)
        cmp r9d, 2
        jne .di_mw_chk_movn
        test r11d, r11d
        jnz .di_mw_movz_alias
        test r10d, r10d
        jnz .di_mw_raw
    .di_mw_movz_alias:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_mw_mza_w
        mov eax, t.RC_X
    .di_mw_mza_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r11d
        mov ecx, r10d
        shl ecx, 4                          // hw * 16
        shl rax, cl
        test r8d, r8d
        jnz .di_mw_mza_64
        movsxd rax, eax
    .di_mw_mza_64:
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .di_mw_chk_movn:
        // MOV alias for MOVN (opc==0): !(imm16==0 && hw!=0) && !(sf==0 && imm16==0xFFFF)
        test r9d, r9d
        jnz .di_mw_raw
        test r11d, r11d
        jnz .di_mw_movn_c2
        test r10d, r10d
        jnz .di_mw_raw
    .di_mw_movn_c2:
        test r8d, r8d
        jnz .di_mw_movn_alias
        cmp r11d, 0xFFFF
        je .di_mw_raw
    .di_mw_movn_alias:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_mw_mna_w
        mov eax, t.RC_X
    .di_mw_mna_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r11d
        mov ecx, r10d
        shl ecx, 4
        shl rax, cl
        not rax
        test r8d, r8d
        jnz .di_mw_mna_64
        movsxd rax, eax                     // sign-extend 32-bit negative for signed formatting
    .di_mw_mna_64:
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .di_mw_raw:
        mov ecx, tbl.MN_MOVN
        test r9d, r9d
        jz .di_mw_mset
        mov ecx, tbl.MN_MOVZ
        cmp r9d, 2
        je .di_mw_mset
        mov ecx, tbl.MN_MOVK
    .di_mw_mset:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_mw_raw_w
        mov eax, t.RC_X
    .di_mw_raw_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r11d
        mov ecx, t.OPF_HEX
        call _add_imm
        test r10d, r10d
        jz .di_mw_done
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov eax, r10d
        shl eax, 4
        mov byte [rdi + t.A64Operand.shift_amt], al
    .di_mw_done:
        xor eax, eax
        ret

    // ---- Bitfield: SBFM (0) / BFM (1) / UBFM (2) + canonical aliases ----
    .di_bitfield:
        mov r8d, r12d
        shr r8d, 31                         // sf
        mov eax, r12d
        shr eax, 22
        and eax, 1                          // N
        cmp eax, r8d
        jne .di_unk                         // N must equal sf
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // opc
        cmp r9d, 3
        je .di_unk
        mov r10d, r12d
        shr r10d, 16
        and r10d, 0x3F                      // immr
        mov r11d, r12d
        shr r11d, 10
        and r11d, 0x3F                      // imms
        test r8d, r8d
        jnz .di_bf_chk
        cmp r10d, 32
        jae .di_unk
        cmp r11d, 32
        jae .di_unk

    .di_bf_chk:
        // regsize = sf ? 64 : 32
        mov edx, 32
        test r8d, r8d
        jz .di_bf_rs
        mov edx, 64
    .di_bf_rs:
        lea esi, [edx - 1]                  // regsize - 1 (31 or 63)

        // Dispatch by opc: 0=SBFM, 1=BFM, 2=UBFM
        test r9d, r9d
        jz .di_sbfm
        cmp r9d, 1
        je .di_bfm
        jmp .di_ubfm

    .di_sbfm:
        // ASR: imms == regsize - 1
        cmp r11d, esi
        jne .di_sbfm_ext
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ASR
        jmp .di_bf_2reg_immr
    .di_sbfm_ext:
        // SXTB (immr=0, imms=7), SXTH (immr=0, imms=15), SXTW (sf=1, immr=0, imms=31)
        test r10d, r10d
        jnz .di_sbfm_fx
        cmp r11d, 7
        je .di_sxtb
        cmp r11d, 15
        je .di_sxth
        test r8d, r8d
        jz .di_sbfm_fx
        cmp r11d, 31
        jne .di_sbfm_fx
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SXTW
        jmp .di_bf_ext_emit
    .di_sxtb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SXTB
        jmp .di_bf_ext_emit
    .di_sxth:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SXTH
        jmp .di_bf_ext_emit
    .di_sbfm_fx:
        // imms < immr -> SBFIZ Rd, Rn, #(regsize - immr), #(imms + 1)
        // else        -> SBFX  Rd, Rn, #immr, #(imms - immr + 1)
        cmp r11d, r10d
        jb .di_sbfiz
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SBFX
        jmp .di_bf_fx_emit
    .di_sbfiz:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SBFIZ
        jmp .di_bf_iz_emit

    .di_ubfm:
        // LSR: imms == regsize - 1
        cmp r11d, esi
        jne .di_ubfm_lsl
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LSR
        jmp .di_bf_2reg_immr
    .di_ubfm_lsl:
        // LSL: imms + 1 == immr (when imms != regsize - 1)
        lea eax, [r11d + 1]
        cmp eax, r10d
        jne .di_ubfm_ext
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LSL
        // shift = regsize - immr
        sub edx, r10d
        mov r10d, edx
        jmp .di_bf_2reg_immr
    .di_ubfm_ext:
        // UXTB (sf=0, immr=0, imms=7), UXTH (sf=0, immr=0, imms=15)
        test r8d, r8d
        jnz .di_ubfm_fx
        test r10d, r10d
        jnz .di_ubfm_fx
        cmp r11d, 7
        je .di_uxtb
        cmp r11d, 15
        jne .di_ubfm_fx
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_UXTH
        jmp .di_bf_ext_emit
    .di_uxtb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_UXTB
        jmp .di_bf_ext_emit
    .di_ubfm_fx:
        cmp r11d, r10d
        jb .di_ubfiz
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_UBFX
        jmp .di_bf_fx_emit
    .di_ubfiz:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_UBFIZ
        jmp .di_bf_iz_emit

    .di_bfm:
        cmp r11d, r10d
        jb .di_bfi
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFXIL
        jmp .di_bf_fx_emit
    .di_bfi:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFI
        jmp .di_bf_iz_emit

    .di_bf_2reg_immr:
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_bf2_w
        mov eax, t.RC_X
    .di_bf2_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .di_bf_ext_emit:
        // Rd (X if sf else W), Rn (always W!)
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_bfe_w
        mov eax, t.RC_X
    .di_bfe_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .di_bf_iz_emit:
        // Rd, Rn, #(regsize - immr), #(imms + 1)
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_bfiz_w
        mov eax, t.RC_X
    .di_bfiz_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, edx
        sub eax, r10d
        mov ecx, t.OPF_HEX
        call _add_imm
        lea eax, [r11d + 1]
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .di_bf_fx_emit:
        // Rd, Rn, #immr, #(imms - immr + 1)
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_bffx_w
        mov eax, t.RC_X
    .di_bffx_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, t.OPF_HEX
        call _add_imm
        mov eax, r11d
        sub eax, r10d
        add eax, 1
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // ---- Extract: EXTR / ROR + FEAT_PAuth_LR AUTIASPPC / AUTIBSPPC ----
    .di_extract:
        // AUTIASPPC (0xF380001F) / AUTIBSPPC (0xF3A0001F), mask 0xFFE0001F
        mov eax, r12d
        and eax, 0xFFE0001F
        cmp eax, 0xF380001F
        je .di_autiasppc
        cmp eax, 0xF3A0001F
        jne .di_ex_std
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_AUTIBSPPC
        jmp .di_autsppc_go
    .di_autiasppc:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_AUTIASPPC
    .di_autsppc_go:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        mov eax, r12d
        shr eax, 5
        and eax, 0xFFFF
        shl rax, 2
        mov rcx, r13
        sub rcx, rax
        mov rax, rcx
        call _add_rel
        xor eax, eax
        ret
    .di_ex_std:
        // op21=00 (bits30:29), o0=0 (bit21), N==sf (bit22==bit31)
        test r12d, 0x60200000
        jnz .di_unk
        mov r8d, r12d
        shr r8d, 31                         // sf
        mov eax, r12d
        shr eax, 22
        and eax, 1
        cmp eax, r8d
        jne .di_unk
        mov r11d, r12d
        shr r11d, 10
        and r11d, 0x3F                      // imms
        test r8d, r8d
        jnz .di_ex_ok
        cmp r11d, 32
        jae .di_unk
    .di_ex_ok:
        mov r9d, r12d
        shr r9d, 5
        and r9d, 31                         // rn
        mov r10d, r12d
        shr r10d, 16
        and r10d, 31                        // rm
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_ex_rc
        mov eax, t.RC_X
    .di_ex_rc:
        cmp r9d, r10d
        je .di_ex_ror
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_EXTR
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r9d
        call _add_reg
        pop rax
        mov ecx, r10d
        call _add_reg
        mov eax, r11d
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret
    .di_ex_ror:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ROR
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r9d
        call _add_reg
        mov eax, r11d
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .di_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_branch_sys (op0 == 101x): Branches, Exception Gen & System
    // =========================================================================
    _dec_branch_sys:
        // op0 = bits[31:29], op1 = bits[25:12]
        mov eax, r12d
        shr eax, 29                         // bits[31:29] (0..7)
        test eax, eax
        je .bs_b                            // 000: B
        cmp eax, 4
        je .bs_bl                           // 100: BL
        cmp eax, 1
        je .bs_cb_32                        // 001: CBZ/CBNZ (32) or TBZ/TBNZ
        cmp eax, 5
        je .bs_cb_64                        // 101: CBZ/CBNZ (64) or TBZ/TBNZ
        cmp eax, 2
        je .bs_bcond                        // 010: B.cond / BC.cond
        cmp eax, 6
        je .bs_exc_sys                      // 110: Exception / System / Uncond Br Reg
        // 011 / 111: FEAT_CMPBR (bit25==0: 0x74/0x75/0xF4/0xF5) or TBZ/TBNZ (bit25==1)
        test r12d, 0x02000000
        jz .bs_cmpbr
        jmp .bs_tbz

    // ---- FEAT_CMPBR: CB<cc> / CBB<cc> / CBH<cc> (0x74/0x75/0xF4/0xF5) ----
    .bs_cmpbr:
        mov r8d, r12d
        shr r8d, 31                         // sf
        mov r9d, r12d
        shr r9d, 21
        and r9d, 7                          // cc: 0,1,2,3,6,7 valid
        cmp r9d, 4
        je .bs_unk
        cmp r9d, 5
        je .bs_unk
        // Map cc (0,1,2,3,6,7) -> idx (0..5)
        mov r10d, r9d
        cmp r10d, 6
        jb .bs_cbr_idx
        sub r10d, 2
    .bs_cbr_idx:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_CMPBR >> 32
        mov byte [rbx + t.A64Insn.cf_class], t.CF_CBZ
        test r12d, 0x01000000               // bit 24: 0=reg, 1=imm
        jnz .bs_cmpbr_imm
        // Register form: h = bits[15:14]: 00=cb, 10=cbb(sf=0), 11=cbh(sf=0)
        mov r11d, r12d
        shr r11d, 14
        and r11d, 3
        cmp r11d, 1
        je .bs_unk
        test r11d, r11d
        jz .bs_cbr_full
        test r8d, r8d
        jnz .bs_unk                         // cbb/cbh require sf==0
        cmp r11d, 2
        je .bs_cbr_b
        lea ecx, [r10d + tbl.MN_CBHGT]
        jmp .bs_cbr_remit
    .bs_cbr_b:
        lea ecx, [r10d + tbl.MN_CBBGT]
        jmp .bs_cbr_remit
    .bs_cbr_full:
        lea ecx, [r10d + tbl.MN_CBGT]
    .bs_cbr_remit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .bs_cbr_rw
        mov eax, t.RC_X
    .bs_cbr_rw:
        push rax
        mov ecx, r12d
        and ecx, 31                         // Rt
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31                         // Rm
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 0x1FF                      // simm9
        shl rax, 55
        sar rax, 53                         // *4
        add rax, r13
        call _add_rel
        xor eax, eax
        ret
    .bs_cmpbr_imm:
        // Immediate form: bit 14 must be 0
        test r12d, 0x4000
        jnz .bs_unk
        // cc idx 0..5 -> cbgt, cblt, cbhi, cblo, cbeq, cbne
        lea ecx, [r10d + tbl.MN_CBGT]
        cmp r10d, 1
        jne .bs_cbri_c3
        mov ecx, tbl.MN_CBLT
        jmp .bs_cbri_m
    .bs_cbri_c3:
        cmp r10d, 3
        jne .bs_cbri_m
        mov ecx, tbl.MN_CBLO
    .bs_cbri_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .bs_cbri_w
        mov eax, t.RC_X
    .bs_cbri_w:
        mov ecx, r12d
        and ecx, 31                         // Rt
        call _add_reg
        mov eax, r12d
        shr eax, 15
        and eax, 0x3F                       // imm6
        mov ecx, t.OPF_HEX
        call _add_imm
        mov eax, r12d
        shr eax, 5
        and eax, 0x1FF                      // simm9
        shl rax, 55
        sar rax, 53
        add rax, r13
        call _add_rel
        xor eax, eax
        ret

    // ---- B / BL ----
    .bs_b:
        test r12d, 0x04000000               // bit 26 must be 1 (op0=101x -> bit28=1,bit27=0,bit26=1)
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_B
        mov byte [rbx + t.A64Insn.cf_class], t.CF_B
        jmp .bs_b_imm
    .bs_bl:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BL
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BL
    .bs_b_imm:
        mov eax, r12d
        and eax, 0x03FFFFFF                 // imm26
        shl rax, 38
        sar rax, 36                         // sign-extend and *4
        add rax, r13
        call _add_rel
        xor eax, eax
        ret

    // ---- CBZ / CBNZ (bits[25]=0) or TBZ / TBNZ (bits[25]=1) ----
    .bs_cb_32:
        test r12d, 0x02000000               // bit 25
        jnz .bs_tbz
        mov r8d, t.RC_W
        jmp .bs_cb_go
    .bs_cb_64:
        test r12d, 0x02000000
        jnz .bs_tbz
        mov r8d, t.RC_X
    .bs_cb_go:
        mov ecx, tbl.MN_CBZ
        test r12d, 0x01000000               // bit 24 = op
        jz .bs_cb_m
        mov ecx, tbl.MN_CBNZ
    .bs_cb_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_CBZ
        mov eax, r8d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 0x7FFFF                    // imm19
        shl rax, 45
        sar rax, 43                         // sign-extend * 4
        add rax, r13
        call _add_rel
        xor eax, eax
        ret

    // ---- TBZ / TBNZ ----
    .bs_tbz:
        // bits[30:25] == 011011 (0x36/0x37 -> bit29=1, bit25=1)
        // Wait: op0=101x => bit28=1,bit27=0,bit26=1; TBZ has bit30=0,bit29=1,bit25=1 (bits30:25 = 011011)
        test r12d, 0x40000000               // bit 30 must be 0
        jnz .bs_unk
        test r12d, 0x02000000               // bit 25 must be 1
        jz .bs_unk
        mov ecx, tbl.MN_TBZ
        test r12d, 0x01000000               // bit 24 = op
        jz .bs_tbz_m
        mov ecx, tbl.MN_TBNZ
    .bs_tbz_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_TBZ
        // bit_num = (b5<<5) | b40
        mov r8d, r12d
        shr r8d, 31                         // b5
        mov r9d, r12d
        shr r9d, 19
        and r9d, 31                         // b40
        mov eax, t.RC_W
        test r8d, r8d
        jz .bs_tbz_rc
        mov eax, t.RC_X
    .bs_tbz_rc:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r8d
        shl eax, 5
        or eax, r9d
        mov ecx, t.OPF_HEX
        call _add_imm
        mov eax, r12d
        shr eax, 5
        and eax, 0x3FFF                     // imm14
        shl rax, 50
        sar rax, 48                         // sign-extend * 4
        add rax, r13
        call _add_rel
        xor eax, eax
        ret

    // ---- B.<cond> / BC.<cond> + FEAT_PAuth_LR RETAASPPC / RETABSPPC ----
    .bs_bcond:
        test r12d, 0x02000000
        jnz .bs_unk
        test r12d, 0x01000000
        jnz .bs_retsppc
        mov ecx, tbl.MN_B
        test r12d, 0x10
        jz .bs_bc_m
        mov ecx, tbl.MN_BC
        mov qword [rbx + t.A64Insn.feature], t.FEAT_HBC
    .bs_bc_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BCOND
        mov eax, r12d
        and eax, 15
        mov byte [rbx + t.A64Insn.cc], al
        or word [rbx + t.A64Insn.insn_flags], t.IF_COND_SUFFIX | t.IF_READS_FLAGS
        mov eax, r12d
        shr eax, 5
        and eax, 0x7FFFF                    // imm19
        shl rax, 45
        sar rax, 43
        add rax, r13
        call _add_rel
        xor eax, eax
        ret
    .bs_retsppc:
        // RETAASPPC (0x5500001F) / RETABSPPC (0x5520001F), mask 0xFFC0001F
        mov eax, r12d
        and eax, 0xFFC0001F
        cmp eax, 0x5500001F
        jne .bs_unk
        mov ecx, tbl.MN_RETAASPPC
        test r12d, 0x00200000
        jz .bs_retsppc_m
        mov ecx, tbl.MN_RETABSPPC
    .bs_retsppc_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_RET
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        mov eax, r12d
        shr eax, 5
        and eax, 0xFFFF
        shl rax, 2
        mov rcx, r13
        sub rcx, rax
        mov rax, rcx
        call _add_rel
        xor eax, eax
        ret

    // ---- Exception / System / Uncond Branch Reg (bits[31:26] == 110101) ----
    .bs_exc_sys:
        // bits[25:24]: 00 = Exception gen, 01 = System, 10 = Uncond br reg, 11 = unalloc
        mov eax, r12d
        shr eax, 24
        and eax, 3
        test eax, eax
        jz .bs_exc
        cmp eax, 1
        je .bs_sys
        cmp eax, 2
        je .bs_ubr
        jmp .bs_unk

    // ---- Exception Generation (0xd4xxxxxx) ----
    .bs_exc:
        // TENTER: (word & 0xFFFC001F) == 0xD4E00000
        mov eax, r12d
        and eax, 0xFFFC001F
        cmp eax, 0xD4E00000
        je .bs_tenter
        // opc=bits[23:21], op2=bits[4:2], LL=bits[1:0]
        mov eax, r12d
        and eax, 0x1C                       // op2 must be 000
        jnz .bs_unk
        mov r8d, r12d
        shr r8d, 21
        and r8d, 7                          // opc
        mov r9d, r12d
        and r9d, 3                          // LL
        mov r10d, r12d
        shr r10d, 5
        and r10d, 0xFFFF                    // imm16

        test r8d, r8d
        jnz .bs_exc_brk
        // opc == 0: LL=1 SVC, LL=2 HVC, LL=3 SMC
        cmp r9d, 1
        je .bs_svc
        cmp r9d, 2
        je .bs_hvc
        cmp r9d, 3
        je .bs_smc
        jmp .bs_unk
    .bs_svc:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SVC
        mov byte [rbx + t.A64Insn.cf_class], t.CF_SVC
        jmp .bs_exc_imm
    .bs_hvc:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_HVC
        mov byte [rbx + t.A64Insn.cf_class], t.CF_HVC
        jmp .bs_exc_imm
    .bs_smc:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SMC
        mov byte [rbx + t.A64Insn.cf_class], t.CF_SMC
        jmp .bs_exc_imm
    .bs_exc_brk:
        cmp r8d, 1
        jne .bs_exc_hlt
        test r9d, r9d
        jnz .bs_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BRK
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BRK
        jmp .bs_exc_imm
    .bs_exc_hlt:
        cmp r8d, 2
        jne .bs_exc_dcps
        test r9d, r9d
        jnz .bs_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_HLT
        mov byte [rbx + t.A64Insn.cf_class], t.CF_HLT
        jmp .bs_exc_imm
    .bs_exc_dcps:
        cmp r8d, 5
        jne .bs_unk
        cmp r9d, 1
        jb .bs_unk
        mov ecx, tbl.MN_DCPS1
        cmp r9d, 1
        je .bs_dcps_m
        mov ecx, tbl.MN_DCPS2
        cmp r9d, 2
        je .bs_dcps_m
        mov ecx, tbl.MN_DCPS3
    .bs_dcps_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_DCPS
        test r10d, r10d
        jz .bs_ret_ok
    .bs_exc_imm:
        mov eax, r10d
        mov ecx, t.OPF_HEX
        call _add_imm
    .bs_ret_ok:
        xor eax, eax
        ret
    .bs_tenter:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TENTER
        mov eax, r12d
        shr eax, 5
        and eax, 0x7F
        mov ecx, t.OPF_HEX
        call _add_imm
        test r12d, 0x20000                  // bit 17 = nb
        jz .bs_ret_ok
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_BTI
        mov qword [rdi + t.A64Operand.imm], 4
        xor eax, eax
        ret

    // ---- Unconditional Branch (Register) (0xd6xxxxxx) ----
    .bs_ubr:
        // opc=bits[24:21] (bit24=0 here, so bits[23:21] 0..7? wait: bits[25:24]=10 => bit25=1,bit24=0)
        // op2=bits[20:16] must be 11111; op3=bits[15:10]; Rn=bits[9:5]; op4=bits[4:0]
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        jne .bs_unk
        mov r8d, r12d
        shr r8d, 21
        and r8d, 15                         // opc (0..7)
        mov r9d, r12d
        shr r9d, 10
        and r9d, 0x3F                       // op3
        mov r10d, r12d
        shr r10d, 5
        and r10d, 31                        // Rn
        mov r11d, r12d
        and r11d, 31                        // op4 (Rm for BRAA/BLRAA)

        // Plain BR(0), BLR(1), RET(2), ERET(4), DRPS(5) when op3==0 && op4==0
        test r9d, r9d
        jnz .bs_ubr_pauth
        test r11d, r11d
        jnz .bs_unk
        test r8d, r8d
        je .bs_br
        cmp r8d, 1
        je .bs_blr
        cmp r8d, 2
        je .bs_ret
        cmp r8d, 4
        je .bs_eret
        cmp r8d, 5
        je .bs_drps
        jmp .bs_unk
    .bs_br:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BR
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BR
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        xor eax, eax
        ret
    .bs_blr:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BLR
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BLR
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        xor eax, eax
        ret
    .bs_ret:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_RET
        mov byte [rbx + t.A64Insn.cf_class], t.CF_RET
        cmp r10d, 30                        // RET omits x30
        je .bs_ret_ok
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        xor eax, eax
        ret
    .bs_eret:
        cmp r10d, 31
        jne .bs_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ERET
        mov byte [rbx + t.A64Insn.cf_class], t.CF_ERET
        xor eax, eax
        ret
    .bs_drps:
        cmp r10d, 31
        jne .bs_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_DRPS
        mov byte [rbx + t.A64Insn.cf_class], t.CF_DRPS
        xor eax, eax
        ret

    .bs_ubr_pauth:
        // PAuth branches: op3 in {2, 3} (bit11=1, bit10=M)
        cmp r9d, 2
        je .bs_ubr_pa_ok
        cmp r9d, 3
        jne .bs_unk
    .bs_ubr_pa_ok:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        // M = r9d & 1 (0=A, 1=B)
        // opc==0: BRAAZ/BRABZ (op4==31), opc==1: BLRAAZ/BLRABZ (op4==31)
        // opc==2: RETAA/RETAB (Rn==31, op4==31), opc==4: ERETAA/ERETAB (Rn==31, op4==31)
        // opc==8? Wait: BRAA/BLRAA have bit24=1! Let's handle bit24=1 in .bs_sys? No, bit25=1,bit24=1 -> .bs_ubr_2reg!
        cmp r11d, 31
        jne .bs_unk
        test r8d, r8d
        je .bs_braaz
        cmp r8d, 1
        je .bs_blraaz
        cmp r8d, 2
        je .bs_retaa
        cmp r8d, 4
        je .bs_eretaa
        jmp .bs_unk
    .bs_braaz:
        mov ecx, tbl.MN_BRAAZ
        test r9d, 1
        jz .bs_braaz_m
        mov ecx, tbl.MN_BRABZ
    .bs_braaz_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BR
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        xor eax, eax
        ret
    .bs_blraaz:
        mov ecx, tbl.MN_BLRAAZ
        test r9d, 1
        jz .bs_blraaz_m
        mov ecx, tbl.MN_BLRABZ
    .bs_blraaz_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BLR
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        xor eax, eax
        ret
    .bs_retaa:
        cmp r10d, 31
        jne .bs_unk
        mov ecx, tbl.MN_RETAA
        test r9d, 1
        jz .bs_retaa_m
        mov ecx, tbl.MN_RETAB
    .bs_retaa_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_RET
        xor eax, eax
        ret
    .bs_eretaa:
        cmp r10d, 31
        jne .bs_unk
        mov ecx, tbl.MN_ERETAA
        test r9d, 1
        jz .bs_eretaa_m
        mov ecx, tbl.MN_ERETAB
    .bs_eretaa_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_ERET
        xor eax, eax
        ret

    // ---- System instructions (0xd5xxxxxx) ----
    .bs_sys:
        // Check bits[23:22]: 00 = sys/msr/mrs, 01 = FEAT_D128 mrrs/msrr/sysp, 10 = tchangef/b
        mov eax, r12d
        shr eax, 22
        and eax, 3
        cmp eax, 1
        je .bs_sys_d128
        cmp eax, 2
        je .bs_tchange
        test eax, eax
        jnz .bs_unk
        // Check bit 20 (op0[1]): if 1 => MRS (bit21=1) or MSR reg (bit21=0)
        test r12d, 0x00100000
        jnz .bs_mrs_msr

        // bit 20 == 0 => op0 in {0, 1}
        // Check bit 19 (op0[0]): if 1 => SYS (bit21=0) or SYSL (bit21=1)
        test r12d, 0x00080000
        jnz .bs_sys_op

        // op0 == 0 (0xd5000000..0xd507ffff / 0xd5200000..0xd527ffff)
        test r12d, 0x00200000
        jnz .bs_sys_op0_fb

        // Check CFINV / XAFLAG / AXFLAG (0xd5004x1f, 0xd5004x3f, 0xd5004x5f — CRm ignored!)
        mov eax, r12d
        and eax, 0xFFFFF0FF
        cmp eax, 0xD500401F
        je .bs_cfinv
        cmp eax, 0xD500403F
        je .bs_xaflag
        cmp eax, 0xD500405F
        je .bs_axflag

        // Check WFET (0xd5031000..1f) / WFIT (0xd5031020..3f)
        mov eax, r12d
        and eax, 0xFFFFFFE0
        cmp eax, 0xD5031000
        je .bs_wfet
        cmp eax, 0xD5031020
        je .bs_wfit

        // Check Hints: (word & 0xFFFFF01F) == 0xD503201F
        mov eax, r12d
        and eax, 0xFFFFF01F
        cmp eax, 0xD503201F
        je .bs_hint

        // Check Barriers: (word & 0xFFFFF01F) == 0xD503301F
        cmp eax, 0xD503301F
        je .bs_barrier

        // Check MSR (immediate) PSTATE: (word & 0xFFF8F01F) == 0xD500401F
        mov eax, r12d
        and eax, 0xFFF8F01F
        cmp eax, 0xD500401F
        je .bs_msr_pstate

    .bs_sys_op0_fb:
        // op0 == 0 fallback: CRn == 2 -> HINTE #imm16, else MSR/MRS S0_...
        mov eax, r12d
        and eax, 0xF000
        cmp eax, 0x2000
        je .bs_hinte
        mov r8d, r12d
        shr r8d, 5
        and r8d, 0x3FFF                     // op0=0 -> bit 14 = 0
        test r12d, 0x00200000
        jnz .bs_mrs_s0
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MSR
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSREG
        mov word [rdi + t.A64Operand.sysreg_id], r8w
        mov word [rdi + t.A64Operand.flags], t.OPF_SYSREG_W | t.OPF_SYSREG_LO
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .bs_mrs_s0:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MRS
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSREG
        mov word [rdi + t.A64Operand.sysreg_id], r8w
        mov word [rdi + t.A64Operand.flags], t.OPF_SYSREG_LO
        xor eax, eax
        ret
    .bs_hinte:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_HINTE
        // imm16 = (bit21<<15) | (op1<<12) | (CRm<<8) | (op2<<5) | Rt
        mov eax, r12d
        and eax, 0x0FFF                     // CRm<<8 | op2<<5 | Rt
        mov ecx, r12d
        shr ecx, 4
        and ecx, 0x7000                     // op1<<12
        or eax, ecx
        test r12d, 0x00200000
        jz .bs_hinte_emit
        or eax, 0x8000
    .bs_hinte_emit:
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .bs_tchange:
        // TCHANGEF/B imm: (w & 0xFFF80000) == 0xD5900000; reg: (w & 0xFFF8FC00) == 0xD5800000
        mov eax, r12d
        and eax, 0xFFF80000
        cmp eax, 0xD5900000
        je .bs_tc_imm
        mov eax, r12d
        and eax, 0xFFF9FC00
        cmp eax, 0xD5800000
        jne .bs_unk
        mov ecx, tbl.MN_TCHANGEF
        test r12d, 0x40000
        jz .bs_tcr_m
        mov ecx, tbl.MN_TCHANGEB
    .bs_tcr_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        test r12d, 0x20000                  // bit 17 = nb
        jz .bs_ret_ok
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_BTI
        mov qword [rdi + t.A64Operand.imm], 4
        xor eax, eax
        ret
    .bs_tc_imm:
        mov ecx, tbl.MN_TCHANGEF
        test r12d, 0x40000                  // bit 18
        jz .bs_tc_m
        mov ecx, tbl.MN_TCHANGEB
    .bs_tc_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 0x7F
        mov ecx, t.OPF_HEX
        call _add_imm
        test r12d, 0x20000                  // bit 17 = nb
        jz .bs_ret_ok
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_BTI
        mov qword [rdi + t.A64Operand.imm], 4
        xor eax, eax
        ret

    .bs_sys_d128:
        // FEAT_D128: MRRS / MSRR / SYSP (0xD5400000..0xD57FFFFF)
        // Rt must be even, except SYSP also allows Rt==31 (no reg pair)
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_D128 >> 32
        mov r9d, r12d
        and r9d, 31                         // Rt
        mov eax, r12d
        shr eax, 19
        and eax, 7                          // bits[21:19] = L:op0
        cmp eax, 1
        je .bs_sysp
        test r9d, 1
        jnz .bs_unk
        mov r8d, r12d
        shr r8d, 5
        and r8d, 0x7FFF                     // ((op0&1)<<14) | op1:crn:crm:op2
        xor r10d, r10d
        test eax, 2                         // op0[1]: 0 => op0 in {0,1}
        jnz .bs_d128_sr_hi
        or r10d, t.OPF_SYSREG_LO
    .bs_d128_sr_hi:
        test eax, 4                         // bit 21 (L): 1=MRRS, 0=MSRR
        jnz .bs_mrrs
        or r10d, t.OPF_SYSREG_W
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MSRR
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSREG
        mov word [rdi + t.A64Operand.sysreg_id], r8w
        mov word [rdi + t.A64Operand.flags], r10w
        mov eax, t.RC_X
        mov ecx, r9d
        call _add_reg
        mov eax, t.RC_X
        lea ecx, [r9d + 1]
        call _add_reg
        xor eax, eax
        ret
    .bs_mrrs:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MRRS
        mov eax, t.RC_X
        mov ecx, r9d
        call _add_reg
        mov eax, t.RC_X
        lea ecx, [r9d + 1]
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSREG
        mov word [rdi + t.A64Operand.sysreg_id], r8w
        mov word [rdi + t.A64Operand.flags], r10w
        xor eax, eax
        ret
    .bs_sysp:
        // SYSP #op1, c<CRn>, c<CRm>, #op2{, Xt, X(t+1)} — Rt even or 31
        // Check TLBIP alias (CRn in {8, 9} and found in tbl_sysop_enc with MN_TLBI!)
        cmp r9d, 31
        je .bs_sysp_ok
        test r9d, 1
        jnz .bs_unk
        mov r8d, r12d
        shr r8d, 5
        and r8d, 0x3FFF                     // enc14 = op1(3):crn(4):crm(4):op2(3)
        xor ecx, ecx
        mov edx, tbl.SYSOP_COUNT - 1
        lea r11, [rel tbl.tbl_sysop_enc]
    .bs_sp_bs:
        cmp ecx, edx
        jg .bs_sysp_ok
        mov r10d, ecx
        add r10d, edx
        shr r10d, 1
        movzx eax, word [r11 + r10 * 2]
        cmp eax, r8d
        je .bs_sp_found
        jb .bs_sp_hi
        lea edx, [r10d - 1]
        jmp .bs_sp_bs
    .bs_sp_hi:
        lea ecx, [r10d + 1]
        jmp .bs_sp_bs
    .bs_sp_found:
        lea r11, [rel tbl.tbl_sysop_mnem]
        cmp word [r11 + r10 * 2], tbl.MN_TLBI
        jne .bs_sysp_ok
        lea r11, [rel tbl.tbl_sysop_rt]
        cmp byte [r11 + r10], 1
        jne .bs_sysp_ok
        // ASIDE1* (CRn==8, op2==2) has no TLBIP alias (takes 64-bit ASID, not 128-bit VA/IPA)
        mov eax, r8d
        and eax, 0x0787                     // CRn (bits[10:7]) | op2 (bits[2:0])
        cmp eax, 0x0402
        je .bs_sysp_ok
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TLBIP
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSOP
        mov word [rdi + t.A64Operand.sysreg_id], r10w
        mov eax, t.RC_X
        mov ecx, r9d
        call _add_reg
        mov eax, t.RC_X
        lea ecx, [r9d + 1]
        call _add_reg
        xor eax, eax
        ret
    .bs_sysp_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SYSP
        mov eax, r12d
        shr eax, 16
        and eax, 7
        mov ecx, t.OPF_HEX
        call _add_imm
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_CR
        mov eax, r12d
        shr eax, 12
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_CR
        mov eax, r12d
        shr eax, 8
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        mov eax, r12d
        shr eax, 5
        and eax, 7
        mov ecx, t.OPF_HEX
        call _add_imm
        cmp r9d, 31
        je .bs_ret_ok
        mov eax, t.RC_X
        mov ecx, r9d
        call _add_reg
        mov eax, t.RC_X
        lea ecx, [r9d + 1]
        call _add_reg
        xor eax, eax
        ret

    .bs_cfinv:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_CFINV
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FLAGM
        xor eax, eax
        ret
    .bs_xaflag:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_XAFLAG
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FLAGM2
        xor eax, eax
        ret
    .bs_axflag:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_AXFLAG
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FLAGM2
        xor eax, eax
        ret
    .bs_wfet:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_WFET
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .bs_wfit:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_WFIT
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .bs_hint:
        mov r8d, r12d
        shr r8d, 5
        and r8d, 0x7F                       // imm7 = CRm:op2
        lea r9, [rel tbl.tbl_hint_mnem]
        movzx eax, word [r9 + r8 * 2]
        mov word [rbx + t.A64Insn.mnemonic], ax
        // Feature tags for BTI / PAuth hints
        cmp eax, tbl.MN_BTI
        jne .bs_h_nbt
        mov qword [rbx + t.A64Insn.feature], t.FEAT_BTI
    .bs_h_nbt:
        cmp eax, tbl.MN_HINT
        jne .bs_h_named
        mov eax, r8d
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
    .bs_h_named:
        lea r9, [rel tbl.tbl_hint_arg_off]
        movzx eax, word [r9 + r8 * 2]
        test eax, eax
        jz .bs_ret_ok
        or eax, 0x8000                      // hint arg pool marker
        mov r9d, eax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSOP
        mov word [rdi + t.A64Operand.sysreg_id], r9w
        xor eax, eax
        ret

    .bs_barrier:
        // op2 = bits[7:5], CRm = bits[11:8]
        mov r8d, r12d
        shr r8d, 5
        and r8d, 7                          // op2
        mov r9d, r12d
        shr r9d, 8
        and r9d, 15                         // CRm
        cmp r8d, 2
        je .bs_clrex
        cmp r8d, 4
        je .bs_dsb
        cmp r8d, 5
        je .bs_dmb
        cmp r8d, 6
        je .bs_isb
        cmp r8d, 7
        je .bs_sb
        jmp .bs_sys_op0_fb
    .bs_clrex:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_CLREX
        cmp r9d, 15
        je .bs_ret_ok
        mov eax, r9d
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
    .bs_dsb:
        // SSBB (CRm==0), PSSBB (CRm==4)
        test r9d, r9d
        jz .bs_ssbb
        cmp r9d, 4
        je .bs_pssbb
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_DSB
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_BARRIER
        mov qword [rdi + t.A64Operand.imm], r9
        xor eax, eax
        ret
    .bs_ssbb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SSBB
        xor eax, eax
        ret
    .bs_pssbb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PSSBB
        xor eax, eax
        ret
    .bs_dmb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_DMB
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_BARRIER
        mov qword [rdi + t.A64Operand.imm], r9
        xor eax, eax
        ret
    .bs_isb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ISB
        cmp r9d, 15
        je .bs_ret_ok
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_BARRIER
        mov qword [rdi + t.A64Operand.imm], r9
        xor eax, eax
        ret
    .bs_sb:
        test r9d, r9d
        jnz .bs_sys_op0_fb
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SB
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SB
        xor eax, eax
        ret

    .bs_msr_pstate:
        // op1 = bits[18:16], CRm = bits[11:8], op2 = bits[7:5]
        mov r8d, r12d
        shr r8d, 16
        and r8d, 7                          // op1
        mov r9d, r12d
        shr r9d, 5
        and r9d, 7                          // op2
        mov r10d, r12d
        shr r10d, 8
        and r10d, 15                        // CRm
        // Map (op1, op2) -> pstate_id:
        // (0,5)=spsel(0), (3,6)=daifset(1), (3,7)=daifclr(2),
        // (0,3)=uao(3), (0,4)=pan(4), (3,2)=dit(5), (3,4)=tco(6), (3,1)=ssbs(7), (1,0)=allint(8)
        mov eax, -1
        test r8d, r8d
        jnz .bs_ps_1
        cmp r9d, 5
        jne .bs_ps_0a
        xor eax, eax                        // spsel
        jmp .bs_ps_emit
    .bs_ps_0a:
        cmp r9d, 3
        jne .bs_ps_0b
        mov eax, 3                          // uao
        jmp .bs_ps_emit
    .bs_ps_0b:
        cmp r9d, 4
        jne .bs_sys_op0_fb
        mov eax, 4                          // pan
        jmp .bs_ps_emit
    .bs_ps_1:
        cmp r8d, 1
        jne .bs_ps_3
        test r9d, r9d
        jnz .bs_sys_op0_fb
        mov eax, 8                          // allint
        jmp .bs_ps_emit
    .bs_ps_3:
        cmp r8d, 3
        jne .bs_sys_op0_fb
        cmp r9d, 6
        jne .bs_ps_3a
        mov eax, 1                          // daifset
        jmp .bs_ps_emit
    .bs_ps_3a:
        cmp r9d, 7
        jne .bs_ps_3b
        mov eax, 2                          // daifclr
        jmp .bs_ps_emit
    .bs_ps_3b:
        cmp r9d, 2
        jne .bs_ps_3c
        mov eax, 5                          // dit
        jmp .bs_ps_emit
    .bs_ps_3c:
        cmp r9d, 4
        jne .bs_ps_3d
        mov eax, 6                          // tco
        jmp .bs_ps_emit
    .bs_ps_3d:
        cmp r9d, 1
        jne .bs_sys_op0_fb
        mov eax, 7                          // ssbs
    .bs_ps_emit:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MSR
        mov r11d, eax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_PSTATE
        mov word [rdi + t.A64Operand.sysreg_id], r11w
        mov eax, r10d
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // ---- SYS / SYSL + ic/dc/tlbi/at/cfp/dvp/cpp aliases ----
    .bs_sys_op:
        test r12d, 0x00200000               // bit 21: 0=SYS, 1=SYSL
        jnz .bs_sysl
        // Binary search enc14 = (word >> 5) & 0x3FFF in tbl_sysop_enc
        mov r8d, r12d
        shr r8d, 5
        and r8d, 0x3FFF                     // enc14 = op1(3):crn(4):crm(4):op2(3)
        xor ecx, ecx
        mov edx, tbl.SYSOP_COUNT - 1
        lea r9, [rel tbl.tbl_sysop_enc]
    .bs_so_bs:
        cmp ecx, edx
        jg .bs_sys_raw
        mov r10d, ecx
        add r10d, edx
        shr r10d, 1
        movzx r11d, word [r9 + r10 * 2]
        cmp r11d, r8d
        je .bs_so_found
        jb .bs_so_hi
        lea edx, [r10d - 1]
        jmp .bs_so_bs
    .bs_so_hi:
        lea ecx, [r10d + 1]
        jmp .bs_so_bs

    .bs_so_found:
        lea r9, [rel tbl.tbl_sysop_rt]
        movzx eax, byte [r9 + r10]          // 0=no rt, 1=always rt, 2=only if rt==31 (no rt), 3=rt if rt!=31
        mov ecx, r12d
        and ecx, 31                         // Rt
        cmp eax, 2
        jne .bs_so_chk3
        cmp ecx, 31
        jne .bs_sys_raw
        xor eax, eax
        jmp .bs_so_emit
    .bs_so_chk3:
        cmp eax, 3
        jne .bs_so_emit
        mov eax, 1
        cmp ecx, 31
        jne .bs_so_emit
        xor eax, eax
    .bs_so_emit:
        push rax                            // has_rt
        lea r9, [rel tbl.tbl_sysop_mnem]
        movzx edx, word [r9 + r10 * 2]
        mov word [rbx + t.A64Insn.mnemonic], dx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSOP
        mov word [rdi + t.A64Operand.sysreg_id], r10w
        pop rax
        test eax, eax
        jz .bs_ret_ok
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .bs_sys_raw:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SYS
        mov eax, r12d
        shr eax, 16
        and eax, 7                          // op1
        mov ecx, t.OPF_HEX
        call _add_imm
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_CR
        mov eax, r12d
        shr eax, 12
        and eax, 15                         // crn
        mov qword [rdi + t.A64Operand.imm], rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_CR
        mov eax, r12d
        shr eax, 8
        and eax, 15                         // crm
        mov qword [rdi + t.A64Operand.imm], rax
        mov eax, r12d
        shr eax, 5
        and eax, 7                          // op2
        mov ecx, t.OPF_HEX
        call _add_imm
        mov ecx, r12d
        and ecx, 31
        cmp ecx, 31
        je .bs_ret_ok
        mov eax, t.RC_X
        call _add_reg
        xor eax, eax
        ret

    .bs_sysl:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SYSL
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 16
        and eax, 7
        mov ecx, t.OPF_HEX
        call _add_imm
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_CR
        mov eax, r12d
        shr eax, 12
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_CR
        mov eax, r12d
        shr eax, 8
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        mov eax, r12d
        shr eax, 5
        and eax, 7
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // ---- MRS / MSR (register) ----
    .bs_mrs_msr:
        mov r8d, r12d
        shr r8d, 5
        and r8d, 0x7FFF                     // enc15 = ((op0-2)<<14)|(op1<<11)|(crn<<7)|(crm<<3)|op2
        test r12d, 0x00200000               // bit 21: 1=MRS, 0=MSR
        jnz .bs_mrs
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MSR
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSREG
        mov word [rdi + t.A64Operand.sysreg_id], r8w
        mov word [rdi + t.A64Operand.flags], t.OPF_SYSREG_W
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .bs_mrs:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MRS
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_SYSREG
        mov word [rdi + t.A64Operand.sysreg_id], r8w
        xor eax, eax
        ret

    .bs_unk:
        // Also check PAuth BRAA/BRAB/BLRAA/BLRAB (bits[31:24]==0xD7)
        mov eax, r12d
        shr eax, 24
        cmp eax, 0xD7
        jne .bs_ret_unk
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        jne .bs_ret_unk
        mov r8d, r12d
        shr r8d, 21
        and r8d, 7                          // opc: 0=BRAA/B, 1=BLRAA/B
        cmp r8d, 1
        ja .bs_ret_unk
        mov r9d, r12d
        shr r9d, 10
        and r9d, 0x3F
        cmp r9d, 2
        je .bs_pa2_ok
        cmp r9d, 3
        jne .bs_ret_unk
    .bs_pa2_ok:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        test r8d, r8d
        jnz .bs_blraa
        mov ecx, tbl.MN_BRAA
        test r9d, 1
        jz .bs_braa_m
        mov ecx, tbl.MN_BRAB
    .bs_braa_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BR
        jmp .bs_pa2_ops
    .bs_blraa:
        mov ecx, tbl.MN_BLRAA
        test r9d, 1
        jz .bs_blraa_m
        mov ecx, tbl.MN_BLRAB
    .bs_blraa_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.cf_class], t.CF_BLR
    .bs_pa2_ops:
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .bs_ret_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_dp_reg (op0 == x101): Data Processing — Register
    // =========================================================================
    _dec_dp_reg:
        mov r8d, r12d
        shr r8d, 31                         // sf
        // bit 28 (op1) splits:
        //   bit28==0, bit24==0: Logical (shifted reg)
        //   bit28==0, bit24==1, bit21==0: Add/Sub (shifted reg)
        //   bit28==0, bit24==1, bit21==1: Add/Sub (extended reg)
        //   bit28==1, bit24==1: DP 3-source
        //   bit28==1, bit24==0:
        //     bits[23:21]==000: Add/Sub with carry (op2=000000) or RMIF/SETF (op2!=0)
        //     bits[23:21]==010: Cond compare (bit11=0 reg, bit11=1 imm)
        //     bits[23:21]==100: Cond select
        //     bits[23:21]==110: DP 2-src (bit30=0) or DP 1-src (bit30=1)
        test r12d, 0x10000000               // bit 28
        jnz .dr_op1_1

        // bit 28 == 0
        test r12d, 0x01000000               // bit 24
        jnz .dr_addsub_re

        // ---- Logical (shifted register) ----
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // opc
        mov r10d, r12d
        shr r10d, 21
        and r10d, 1                         // N
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F                       // imm6
        test r8d, r8d
        jnz .dr_log_sh_ok
        cmp eax, 32
        jae .dr_unk
    .dr_log_sh_ok:
        mov edx, r12d
        shr edx, 22
        and edx, 3                          // shift (0=lsl,1=lsr,2=asr,3=ror)
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31                         // rn
        mov esi, r12d
        and esi, 31                         // rd

        // TST alias: opc==3, N==0, rd==31
        cmp r9d, 3
        jne .dr_log_chk_mov
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        test r10d, r10d
        jnz .dr_log_gen
        cmp esi, 31
        jne .dr_log_gen
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TST
        push rdx
        push rax
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_tst_w
        mov eax, t.RC_X
    .dr_tst_w:
        push rax
        call _add_reg                       // rn in ecx
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg                       // rm
        pop rax                             // imm6
        pop rdx                             // shift
        test eax, eax
        jnz .dr_log_setsh
        test edx, edx
        jz .dr_ok
    .dr_log_setsh:
        add edx, t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_type], dl
        mov byte [rdi + t.A64Operand.shift_amt], al
        xor eax, eax
        ret

    .dr_log_chk_mov:
        // MOV alias: opc==1 (ORR), N==0, shift==0, imm6==0, rn==31
        cmp r9d, 1
        jne .dr_log_gen
        cmp ecx, 31
        jne .dr_log_gen
        test r10d, r10d
        jnz .dr_log_mvn
        test edx, edx
        jnz .dr_log_gen
        test eax, eax
        jnz .dr_log_gen
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_mov_w
        mov eax, t.RC_X
    .dr_mov_w:
        push rax
        mov ecx, esi
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_log_mvn:
        // MVN alias: opc==1 (ORN), N==1, rn==31
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MVN
        push rdx
        push rax
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_mvn_w
        mov eax, t.RC_X
    .dr_mvn_w:
        push rax
        mov ecx, esi
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        test eax, eax
        jnz .dr_log_setsh
        test edx, edx
        jz .dr_ok
        jmp .dr_log_setsh

    .dr_log_gen:
        push rdx                            // shift
        push rax                            // imm6
        // opc*2 + N: 0=and,1=bic,2=orr,3=orn,4=eor,5=eon,6=ands,7=bics
        lea eax, [r9d * 2 + r10d]
        mov ecx, tbl.MN_AND
        test eax, eax
        je .dr_lg_m
        mov ecx, tbl.MN_BIC
        cmp eax, 1
        je .dr_lg_m
        mov ecx, tbl.MN_ORR
        cmp eax, 2
        je .dr_lg_m
        mov ecx, tbl.MN_ORN
        cmp eax, 3
        je .dr_lg_m
        mov ecx, tbl.MN_EOR
        cmp eax, 4
        je .dr_lg_m
        mov ecx, tbl.MN_EON
        cmp eax, 5
        je .dr_lg_m
        mov ecx, tbl.MN_ANDS
        cmp eax, 6
        je .dr_lg_m
        mov ecx, tbl.MN_BICS
    .dr_lg_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_lg_w
        mov eax, t.RC_X
    .dr_lg_w:
        push rax
        mov ecx, esi
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        test eax, eax
        jnz .dr_log_setsh
        test edx, edx
        jz .dr_ok
        jmp .dr_log_setsh

    // ---- Add/Sub shifted or extended register ----
    .dr_addsub_re:
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // op:S -> 0=add,1=adds,2=sub,3=subs
        test r9d, 1
        jz .dr_asre_nf
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
    .dr_asre_nf:
        test r12d, 0x00200000               // bit 21: 0=shifted, 1=extended
        jnz .dr_addsub_ext

        // Shifted register
        mov edx, r12d
        shr edx, 22
        and edx, 3                          // shift (3 is reserved!)
        cmp edx, 3
        je .dr_unk
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F                       // imm6
        test r8d, r8d
        jnz .dr_assh_ok
        cmp eax, 32
        jae .dr_unk
    .dr_assh_ok:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31                         // rn
        mov esi, r12d
        and esi, 31                         // rd

        // Check CMP/CMN alias (S==1 && rd==31)
        test r9d, 1
        jz .dr_assh_chk_neg
        cmp esi, 31
        jne .dr_assh_chk_neg
        mov r10d, tbl.MN_CMN
        cmp r9d, 1
        je .dr_assh_cmp_go
        mov r10d, tbl.MN_CMP
    .dr_assh_cmp_go:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        push rdx
        push rax
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_assh_cmp_w
        mov eax, t.RC_X
    .dr_assh_cmp_w:
        push rax
        call _add_reg                       // rn in ecx
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg                       // rm
        pop rax
        pop rdx
        test eax, eax
        jnz .dr_log_setsh
        test edx, edx
        jz .dr_ok
        jmp .dr_log_setsh

    .dr_assh_chk_neg:
        // Check NEG/NEGS alias: op==1 (r9d>=2) && rn==31
        cmp r9d, 2
        jb .dr_assh_gen
        cmp ecx, 31
        jne .dr_assh_gen
        mov r10d, tbl.MN_NEG
        cmp r9d, 2
        je .dr_assh_neg_m
        mov r10d, tbl.MN_NEGS
    .dr_assh_neg_m:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        push rdx
        push rax
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_assh_neg_w
        mov eax, t.RC_X
    .dr_assh_neg_w:
        push rax
        mov ecx, esi
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        test eax, eax
        jnz .dr_log_setsh
        test edx, edx
        jz .dr_ok
        jmp .dr_log_setsh

    .dr_assh_gen:
        push rdx
        push rax
        mov r10d, tbl.MN_ADD
        test r9d, r9d
        je .dr_assh_gm
        mov r10d, tbl.MN_ADDS
        cmp r9d, 1
        je .dr_assh_gm
        mov r10d, tbl.MN_SUB
        cmp r9d, 2
        je .dr_assh_gm
        mov r10d, tbl.MN_SUBS
    .dr_assh_gm:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_assh_gw
        mov eax, t.RC_X
    .dr_assh_gw:
        push rax
        mov ecx, esi
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        test eax, eax
        jnz .dr_log_setsh
        test edx, edx
        jz .dr_ok
        jmp .dr_log_setsh

    // ---- Add/Sub extended register ----
    .dr_addsub_ext:
        // opt = bits[23:22] must be 00
        test r12d, 0x00C00000
        jnz .dr_unk
        mov eax, r12d
        shr eax, 10
        and eax, 7                          // imm3 (0..4 valid; 5..7 unallocated)
        cmp eax, 4
        ja .dr_unk
        mov edx, r12d
        shr edx, 13
        and edx, 7                          // option (0..7 -> uxtb..sxtx)
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31                         // rn
        mov esi, r12d
        and esi, 31                         // rd

        push rdx                            // option
        push rax                            // imm3

        // CMP/CMN alias when S==1 && rd==31
        test r9d, 1
        jz .dr_asext_gen
        cmp esi, 31
        jne .dr_asext_gen
        mov r10d, tbl.MN_CMN
        cmp r9d, 1
        je .dr_asext_cmpm
        mov r10d, tbl.MN_CMP
    .dr_asext_cmpm:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        mov eax, t.RC_WSP
        test r8d, r8d
        jz .dr_asext_crn
        mov eax, t.RC_XSP
    .dr_asext_crn:
        call _add_reg                       // rn in ecx
        jmp .dr_asext_rm

    .dr_asext_gen:
        mov r10d, tbl.MN_ADD
        test r9d, r9d
        je .dr_asext_gm
        mov r10d, tbl.MN_ADDS
        cmp r9d, 1
        je .dr_asext_gm
        mov r10d, tbl.MN_SUB
        cmp r9d, 2
        je .dr_asext_gm
        mov r10d, tbl.MN_SUBS
    .dr_asext_gm:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        // Rd: SP if S==0 else ZR
        mov eax, t.RC_WSP
        test r9d, 1
        jz .dr_asext_rdsp
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_asext_rdg
        mov eax, t.RC_X
        jmp .dr_asext_rdg
    .dr_asext_rdsp:
        test r8d, r8d
        jz .dr_asext_rdg
        mov eax, t.RC_XSP
    .dr_asext_rdg:
        mov ecx, esi
        call _add_reg
        mov eax, t.RC_WSP
        test r8d, r8d
        jz .dr_asext_rn
        mov eax, t.RC_XSP
    .dr_asext_rn:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg

    .dr_asext_rm:
        pop rax                             // imm3
        pop rdx                             // option
        // Rm is X if (sf==1 && (option==3 || option==7)), else W
        mov r10d, t.RC_W
        test r8d, r8d
        jz .dr_asext_rmgo
        cmp edx, 3
        je .dr_asext_rmx
        cmp edx, 7
        jne .dr_asext_rmgo
    .dr_asext_rmx:
        mov r10d, t.RC_X
    .dr_asext_rmgo:
        push rdx
        push rax
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        pop rax                             // imm3
        pop rdx                             // option
        // LSL alias when (rd==31 || rn==31) and ((sf==0 && option==2) || (sf==1 && option==3))
        mov r10d, r12d
        and r10d, 31                        // rd
        mov r11d, r12d
        shr r11d, 5
        and r11d, 31                        // rn
        // Only if Rd/Rn is SP (not ZR when S==1)
        cmp r11d, 31
        je .dr_asext_chk_lsl
        test r9d, 1
        jnz .dr_asext_normal
        cmp r10d, 31
        jne .dr_asext_normal
    .dr_asext_chk_lsl:
        test r8d, r8d
        jz .dr_asext_lsl32
        cmp edx, 3
        jne .dr_asext_normal
        jmp .dr_asext_dolsl
    .dr_asext_lsl32:
        cmp edx, 2
        jne .dr_asext_normal
    .dr_asext_dolsl:
        test eax, eax
        jz .dr_ok                           // lsl #0 omitted
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], al
        xor eax, eax
        ret
    .dr_asext_normal:
        add edx, t.SH_UXTB
        mov byte [rdi + t.A64Operand.shift_type], dl
        test eax, eax
        jz .dr_ok
        mov byte [rdi + t.A64Operand.shift_amt], al
        xor eax, eax
        ret

    // ---- bit 28 == 1 ----
    .dr_op1_1:
        test r12d, 0x01000000               // bit 24: 1=DP 3-src
        jnz .dr_3src

        mov eax, r12d
        shr eax, 21
        and eax, 7                          // bits[23:21]
        test eax, eax
        jz .dr_adc_flags                    // 000: ADC/SBC or RMIF/SETF
        cmp eax, 2
        je .dr_ccmp                         // 010: CCMP/CCMN
        cmp eax, 4
        je .dr_csel                         // 100: CSEL/CSINC/CSINV/CSNEG
        cmp eax, 6
        je .dr_1or2src                      // 110: DP 2-src / DP 1-src
        jmp .dr_unk

    // ---- ADC / ADCS / SBC / SBCS / RMIF / SETF8 / SETF16 ----
    .dr_adc_flags:
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F                       // op2 = bits[15:10]
        test eax, eax
        jnz .dr_rmif_setf
        mov r9d, r12d
        shr r9d, 29
        and r9d, 3                          // 0=adc,1=adcs,2=sbc,3=sbcs
        or word [rbx + t.A64Insn.insn_flags], t.IF_READS_FLAGS
        test r9d, 1
        jz .dr_adc_nf
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
    .dr_adc_nf:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31                         // rn
        // NGC / NGCS alias when SBC/SBCS && rn==31
        cmp r9d, 2
        jb .dr_adc_gen
        cmp ecx, 31
        jne .dr_adc_gen
        mov r10d, tbl.MN_NGC
        cmp r9d, 2
        je .dr_ngc_m
        mov r10d, tbl.MN_NGCS
    .dr_ngc_m:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_ngc_w
        mov eax, t.RC_X
    .dr_ngc_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_adc_gen:
        mov r10d, tbl.MN_ADC
        test r9d, r9d
        je .dr_adc_gm
        mov r10d, tbl.MN_ADCS
        cmp r9d, 1
        je .dr_adc_gm
        mov r10d, tbl.MN_SBC
        cmp r9d, 2
        je .dr_adc_gm
        mov r10d, tbl.MN_SBCS
    .dr_adc_gm:
        mov word [rbx + t.A64Insn.mnemonic], r10w
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_adc_gw
        mov eax, t.RC_X
    .dr_adc_gw:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .dr_rmif_setf:
        // FEAT_CPA ADDPT/SUBPT: 1 op 0 11010000 Rm 001 imm3 Rn Rd (mask 0xBFE0E000 == 0x9A002000)
        mov eax, r12d
        and eax, 0xBFE0E000
        cmp eax, 0x9A002000
        jne .dr_chk_rmif
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_CPA >> 32
        mov ecx, tbl.MN_ADDPT
        test r12d, 0x40000000
        jz .dr_addpt_m
        mov ecx, tbl.MN_SUBPT
    .dr_addpt_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 10
        and eax, 7
        test eax, eax
        jz .dr_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], al
        xor eax, eax
        ret
    .dr_chk_rmif:
        // RMIF: sf=1, op=0, S=1, bits[14:10]=00001 (0xba000400), bit4=0
        mov eax, r12d
        and eax, 0xFFE07C10
        cmp eax, 0xBA000400
        jne .dr_chk_setf
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_RMIF
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FLAGM
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 15
        and eax, 0x3F
        mov ecx, t.OPF_HEX
        call _add_imm
        mov eax, r12d
        and eax, 15
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
    .dr_chk_setf:
        // SETF8: 0x3a00080d (mask 0xfffffc1f), SETF16: 0x3a00480d
        mov eax, r12d
        and eax, 0xFFFFFC1F
        cmp eax, 0x3A00080D
        je .dr_setf8
        cmp eax, 0x3A00480D
        jne .dr_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SETF16
        jmp .dr_setf_go
    .dr_setf8:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SETF8
    .dr_setf_go:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FLAGM
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- CCMP / CCMN (register & immediate) ----
    .dr_ccmp:
        // S=1 (bit29=1), o2=0 (bit10=0), o3=0 (bit4=0)
        test r12d, 0x20000000
        jz .dr_unk
        test r12d, 0x00000410
        jnz .dr_unk
        mov ecx, tbl.MN_CCMN
        test r12d, 0x40000000
        jz .dr_ccmp_m
        mov ecx, tbl.MN_CCMP
    .dr_ccmp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        or word [rbx + t.A64Insn.insn_flags], t.IF_READS_FLAGS | t.IF_SETS_FLAGS
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_ccmp_w
        mov eax, t.RC_X
    .dr_ccmp_w:
        push rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        test r12d, 0x800                    // bit 11: 0=reg, 1=imm5
        jnz .dr_ccmp_imm
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        jmp .dr_ccmp_nzcv
    .dr_ccmp_imm:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.OPF_HEX
        call _add_imm
    .dr_ccmp_nzcv:
        mov eax, r12d
        and eax, 15                         // nzcv
        mov ecx, t.OPF_HEX
        call _add_imm
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_COND
        mov eax, r12d
        shr eax, 12
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rbx + t.A64Insn.cc], al
        xor eax, eax
        ret

    // ---- Conditional Select: CSEL / CSINC / CSINV / CSNEG + aliases ----
    .dr_csel:
        // S=0 (bit29=0), op2[1]=0 (bit11=0)
        test r12d, 0x20000800
        jnz .dr_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_READS_FLAGS
        mov r9d, r12d
        shr r9d, 30
        and r9d, 1                          // op (0 or 1)
        mov r10d, r12d
        shr r10d, 10
        and r10d, 1                         // o2 (0 or 1)
        lea r9d, [r9d * 2 + r10d]           // 0=csel, 1=csinc, 2=csinv, 3=csneg
        mov r10d, r12d
        shr r10d, 5
        and r10d, 31                        // rn
        mov r11d, r12d
        shr r11d, 16
        and r11d, 31                        // rm
        mov edx, r12d
        shr edx, 12
        and edx, 15                         // cond
        mov byte [rbx + t.A64Insn.cc], dl

        // Aliases when cond[3:1] != 111 (i.e. cond < 14) and rn == rm:
        cmp edx, 14
        jae .dr_csel_gen
        cmp r10d, r11d
        jne .dr_csel_gen
        test r9d, r9d
        jz .dr_csel_gen                     // CSEL has no alias
        // Invert cond: cond ^ 1
        xor edx, 1
        cmp r10d, 31
        jne .dr_csel_ci
        // rn==rm==31: csinc->CSET, csinv->CSETM, csneg->CNEG (Arm ARM: CNEG allows Rn==Rm==31)
        cmp r9d, 1
        je .dr_cset
        cmp r9d, 2
        je .dr_csetm
        jmp .dr_csel_ci
    .dr_cset:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_CSET
        jmp .dr_cset_emit
    .dr_csetm:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_CSETM
    .dr_cset_emit:
        push rdx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_cset_w
        mov eax, t.RC_X
    .dr_cset_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_COND
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .dr_csel_ci:
        // rn==rm!=31: csinc->CINC, csinv->CINV, csneg->CNEG
        mov ecx, tbl.MN_CINC
        cmp r9d, 1
        je .dr_ci_m
        mov ecx, tbl.MN_CINV
        cmp r9d, 2
        je .dr_ci_m
        mov ecx, tbl.MN_CNEG
    .dr_ci_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rdx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_ci_w
        mov eax, t.RC_X
    .dr_ci_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r10d
        call _add_reg
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_COND
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .dr_csel_gen:
        mov ecx, tbl.MN_CSEL
        test r9d, r9d
        je .dr_csg_m
        mov ecx, tbl.MN_CSINC
        cmp r9d, 1
        je .dr_csg_m
        mov ecx, tbl.MN_CSINV
        cmp r9d, 2
        je .dr_csg_m
        mov ecx, tbl.MN_CSNEG
    .dr_csg_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rdx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_csg_w
        mov eax, t.RC_X
    .dr_csg_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r10d
        call _add_reg
        pop rax
        mov ecx, r11d
        call _add_reg
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_COND
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    // ---- Data-Processing 2-source (bit30=0) / 1-source (bit30=1) ----
    .dr_1or2src:
        test r12d, 0x20000000               // S must be 0 (except SUBPS which is S=1, op=0, sf=1, op2=0)
        jnz .dr_chk_subps
        test r12d, 0x40000000               // bit 30: 0=2-src, 1=1-src
        jnz .dr_1src

        // 2-source: opcode = bits[15:10]
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F
        cmp eax, 2
        je .dr_udiv
        cmp eax, 3
        je .dr_sdiv
        cmp eax, 8
        je .dr_lslv
        cmp eax, 9
        je .dr_lsrv
        cmp eax, 10
        je .dr_asrv
        cmp eax, 11
        je .dr_rorv
        cmp eax, 12
        je .dr_pacga
        test eax, eax
        je .dr_subp
        cmp eax, 4
        je .dr_irg
        cmp eax, 5
        je .dr_gmi
        cmp eax, 16
        jb .dr_unk
        cmp eax, 23
        jbe .dr_crc32
        cmp eax, 24
        je .dr_cssc_smax
        cmp eax, 25
        je .dr_cssc_umax
        cmp eax, 26
        je .dr_cssc_smin
        cmp eax, 27
        je .dr_cssc_umin
        jmp .dr_unk
    .dr_cssc_smax:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_SMAX
        jmp .dr_2src_emit
    .dr_cssc_umax:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_UMAX
        jmp .dr_2src_emit
    .dr_cssc_smin:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_SMIN
        jmp .dr_2src_emit
    .dr_cssc_umin:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_UMIN
        jmp .dr_2src_emit

    .dr_udiv:
        mov ecx, tbl.MN_UDIV
        jmp .dr_2src_emit
    .dr_sdiv:
        mov ecx, tbl.MN_SDIV
        jmp .dr_2src_emit
    .dr_lslv:
        mov ecx, tbl.MN_LSL
        jmp .dr_2src_emit
    .dr_lsrv:
        mov ecx, tbl.MN_LSR
        jmp .dr_2src_emit
    .dr_asrv:
        mov ecx, tbl.MN_ASR
        jmp .dr_2src_emit
    .dr_rorv:
        mov ecx, tbl.MN_ROR
        jmp .dr_2src_emit
    .dr_pacga:
        test r8d, r8d
        jz .dr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PACGA
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_subp:
        test r8d, r8d
        jz .dr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SUBP
        jmp .dr_subp_ops
    .dr_chk_subps:
        test r12d, 0x40000000
        jnz .dr_unk
        test r8d, r8d
        jz .dr_unk
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F
        test eax, eax
        jnz .dr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SUBPS
    .dr_subp_ops:
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_cmpp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_CMPP
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_irg:
        test r8d, r8d
        jz .dr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_IRG
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        cmp ecx, 31
        je .dr_ok
        mov eax, t.RC_X
        call _add_reg
        xor eax, eax
        ret
    .dr_gmi:
        test r8d, r8d
        jz .dr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_GMI
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_crc32:
        // eax = 16..23: low 2 bits = sz (0=b,1=h,2=w,3=x), bit 2 = C
        mov r9d, eax
        and r9d, 3                          // sz
        // sf==1 only allowed for sz==3; sf==0 only allowed for sz<=2
        cmp r9d, 3
        je .dr_crc_x
        test r8d, r8d
        jnz .dr_unk
        jmp .dr_crc_go
    .dr_crc_x:
        test r8d, r8d
        jz .dr_unk
    .dr_crc_go:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_CRC32
        sub eax, 16                         // 0..7
        add eax, tbl.MN_CRC32B
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, t.RC_W
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_crc_rm
        mov eax, t.RC_X
    .dr_crc_rm:
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .dr_2src_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_2s_w
        mov eax, t.RC_X
    .dr_2s_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- Data-Processing 1-source ----
    .dr_1src:
        mov r9d, r12d
        shr r9d, 16
        and r9d, 31                         // opcode2
        mov r10d, r12d
        shr r10d, 10
        and r10d, 0x3F                      // opcode
        cmp r9d, 1
        je .dr_1s_pauth
        test r9d, r9d
        jnz .dr_unk
        test r10d, r10d
        je .dr_rbit
        cmp r10d, 1
        je .dr_rev16
        cmp r10d, 2
        je .dr_rev_or_32
        cmp r10d, 3
        je .dr_rev64
        cmp r10d, 4
        je .dr_clz
        cmp r10d, 5
        je .dr_cls
        cmp r10d, 6
        je .dr_ctz
        cmp r10d, 7
        je .dr_cnt
        cmp r10d, 8
        je .dr_abs
        jmp .dr_unk
    .dr_rbit:
        mov ecx, tbl.MN_RBIT
        jmp .dr_1s_emit
    .dr_rev16:
        mov ecx, tbl.MN_REV16
        jmp .dr_1s_emit
    .dr_rev_or_32:
        mov ecx, tbl.MN_REV
        test r8d, r8d
        jz .dr_1s_emit
        mov ecx, tbl.MN_REV32
        jmp .dr_1s_emit
    .dr_rev64:
        test r8d, r8d
        jz .dr_unk
        mov ecx, tbl.MN_REV
        jmp .dr_1s_emit
    .dr_clz:
        mov ecx, tbl.MN_CLZ
        jmp .dr_1s_emit
    .dr_cls:
        mov ecx, tbl.MN_CLS
        jmp .dr_1s_emit
    .dr_ctz:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_CTZ
        jmp .dr_1s_emit
    .dr_cnt:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_CNT
        jmp .dr_1s_emit
    .dr_abs:
        mov dword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov dword [rbx + t.A64Insn.feature + 4], 0
        mov ecx, tbl.MN_ABS
    .dr_1s_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_1s_w
        mov eax, t.RC_X
    .dr_1s_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .dr_1s_pauth:
        // sf must be 1; opcode 0..7 = pac/aut with Xn(SP), 8..15 = pacz/autz (Rn==31), 16..17 = xpaci/xpacd (Rn==31)
        test r8d, r8d
        jz .dr_unk
        cmp r10d, 17
        ja .dr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        cmp r10d, 8
        jae .dr_1s_pa_1op
        lea eax, [r10d + tbl.MN_PACIA]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_1s_pa_1op:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        cmp ecx, 31
        jne .dr_unk
        lea eax, [r10d + tbl.MN_PACIA]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- Data-Processing 3-source ----
    .dr_3src:
        // op54 = bits[30:29] must be 00
        test r12d, 0x60000000
        jnz .dr_unk
        mov r9d, r12d
        shr r9d, 21
        and r9d, 7                          // op31
        mov r10d, r12d
        shr r10d, 15
        and r10d, 1                         // o0
        mov r11d, r12d
        shr r11d, 10
        and r11d, 31                        // Ra

        test r9d, r9d
        jz .dr_madd_msub
        test r8d, r8d
        jz .dr_unk                          // rest require sf==1
        cmp r9d, 1
        je .dr_smaddl
        cmp r9d, 2
        je .dr_smulh
        cmp r9d, 3
        je .dr_maddpt
        cmp r9d, 5
        je .dr_umaddl
        cmp r9d, 6
        je .dr_umulh
        jmp .dr_unk

    .dr_maddpt:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_CPA >> 32
        mov ecx, tbl.MN_MADDPT
        test r10d, r10d
        jz .dr_3s_4op
        mov ecx, tbl.MN_MSUBPT
        jmp .dr_3s_4op

    .dr_madd_msub:
        cmp r11d, 31
        je .dr_mul_mneg
        mov ecx, tbl.MN_MADD
        test r10d, r10d
        jz .dr_3s_4op
        mov ecx, tbl.MN_MSUB
    .dr_3s_4op:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        test r8d, r8d
        jz .dr_3s4_w
        mov eax, t.RC_X
    .dr_3s4_w:
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r11d
        call _add_reg
        xor eax, eax
        ret
    .dr_mul_mneg:
        mov ecx, tbl.MN_MUL
        test r10d, r10d
        jz .dr_2src_emit
        mov ecx, tbl.MN_MNEG
        jmp .dr_2src_emit

    .dr_smaddl:
        cmp r11d, 31
        je .dr_smull
        mov ecx, tbl.MN_SMADDL
        test r10d, r10d
        jz .dr_3s_long4
        mov ecx, tbl.MN_SMSUBL
        jmp .dr_3s_long4
    .dr_smull:
        mov ecx, tbl.MN_SMULL
        test r10d, r10d
        jz .dr_3s_long3
        mov ecx, tbl.MN_SMNEGL
        jmp .dr_3s_long3
    .dr_umaddl:
        cmp r11d, 31
        je .dr_umull
        mov ecx, tbl.MN_UMADDL
        test r10d, r10d
        jz .dr_3s_long4
        mov ecx, tbl.MN_UMSUBL
        jmp .dr_3s_long4
    .dr_umull:
        mov ecx, tbl.MN_UMULL
        test r10d, r10d
        jz .dr_3s_long3
        mov ecx, tbl.MN_UMNEGL
    .dr_3s_long3:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .dr_3s_long4:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r11d
        call _add_reg
        xor eax, eax
        ret
    .dr_smulh:
        test r10d, r10d
        jnz .dr_unk
        mov ecx, tbl.MN_SMULH
        jmp .dr_2src_emit
    .dr_umulh:
        test r10d, r10d
        jnz .dr_unk
        mov ecx, tbl.MN_UMULH
        jmp .dr_2src_emit

    .dr_ok:
        xor eax, eax
        ret
    .dr_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_ldst (op0 == x1x0): Loads and Stores
    // =========================================================================
    _dec_ldst:
        // op0 = bits[31:28], op1 = bit[26], op2 = bits[24:23]
        // 1. Load/Store Pair: bits[29:27] == 101 (op0[1:0] == 10 && bit27==1 => bit29=1,bit28=0,bit27=1)
        //    Check bits[29:25] & 0x1D == 0x14 (i.e. bit29=1,bit28=0,bit27=1,bit25=0)
        mov eax, r12d
        shr eax, 25
        and eax, 0x1D
        cmp eax, 0x14
        je .ls_pair

        // 2. Load/Store Register (unsigned offset, unscaled, pre, post, reg-off, unpriv, LSE, PAuth, RCPC2):
        //    bits[29:27] == 111 (bit29=1, bit28=1, bit27=1, bit25=0)
        cmp eax, 0x1C
        je .ls_reg

        // 3. Load register (literal): bits[29:27] == 011, bit25==0, bit24==0
        cmp eax, 0x0C
        je .ls_lit

        // 4. Load/Store Exclusive & Ordered & CAS/CASP: bits[29:27] == 001, bit26==0, bit25==0, bit24==0
        cmp eax, 0x04
        je .ls_excl_or_simd

        // 5. AdvSIMD Load/Store Structures: bits[29:25] == 00110 (bit29=0,bit28=0,bit27=1,bit26=1,bit25=0)
        //    Handled in .ls_excl_or_simd when bit26==1!
        jmp .ls_unk

    // ---- Load Register (Literal) OR RCPC2 (LDAPR/STLR unscaled) OR MTE Tags ----
    .ls_lit:
        // bit 24 == 1 => RCPC2 (bit21=0, V=0) or MTE tags (bit21=1, V=0, size=3)
        test r12d, 0x01000000
        jnz .ls_rcpc2_mte
        mov r8d, r12d
        shr r8d, 30                         // opc (0..3)
        mov r9d, r12d
        shr r9d, 26
        and r9d, 1                          // V (0=GP, 1=SIMD/FP)
        test r9d, r9d
        jnz .ls_lit_fp
        // GP literal: 0=ldr W, 1=ldr X, 2=ldrsw X, 3=prfm
        cmp r8d, 3
        je .ls_lit_prfm
        mov ecx, tbl.MN_LDR
        mov eax, t.RC_W
        mov byte [rbx + t.A64Insn.mem_size], 4
        test r8d, r8d
        jz .ls_lit_go
        mov eax, t.RC_X
        cmp r8d, 1
        jne .ls_lit_sw
        mov byte [rbx + t.A64Insn.mem_size], 8
        jmp .ls_lit_go
    .ls_lit_sw:
        mov ecx, tbl.MN_LDRSW
        mov byte [rbx + t.A64Insn.mem_size], 4
        jmp .ls_lit_go
    .ls_lit_fp:
        cmp r8d, 3
        je .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FP
        mov ecx, tbl.MN_LDR
        mov eax, t.RC_S
        mov byte [rbx + t.A64Insn.mem_size], 4
        test r8d, r8d
        jz .ls_lit_go
        mov eax, t.RC_D
        mov byte [rbx + t.A64Insn.mem_size], 8
        cmp r8d, 1
        je .ls_lit_go
        mov eax, t.RC_Q
        mov byte [rbx + t.A64Insn.mem_size], 16
    .ls_lit_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_lit_addr
    .ls_lit_prfm:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PRFM
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_PRFOP
        mov eax, r12d
        and eax, 31
        mov qword [rdi + t.A64Operand.imm], rax
    .ls_lit_addr:
        mov eax, r12d
        shr eax, 5
        and eax, 0x7FFFF                    // imm19
        shl rax, 45
        sar rax, 43                         // sign-extend * 4
        add rax, r13
        mov r11, rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_LITERAL
        mov qword [rdi + t.A64Operand.imm], r11
        mov qword [rbx + t.A64Insn.branch_target], r11
        or word [rbx + t.A64Insn.insn_flags], t.IF_HAS_TARGET
        xor eax, eax
        ret

    // ---- RCPC2 (LDAPR/STLR unscaled), MOPS, SETGO, RCPC3, LSUI_ATOMIC, LSE128, THE_RCW, MTE ----
    .ls_rcpc2_mte:
        test r12d, 0x04000000               // V (bit 26)
        jnz .ls_v1_lit24
        test r12d, 0x00200000               // bit 21: 0=RCPC2/MOPS/RCPC3, 1=MTE/LSUI/LSE128/RCW
        jnz .ls_v0_b21_1

        // V=0, bit21=0: check bits[11:10]
        mov eax, r12d
        shr eax, 10
        and eax, 3
        cmp eax, 1
        je .ls_mops                         // b11_10==01: MOPS (V=0)
        cmp eax, 2
        je .ls_rcpc3_pair                   // b11_10==10: RCPC3 ldiapp/stilp/ldap/ldapp/stlp
        cmp eax, 3
        je .ls_gcsstr                       // b11_10==11: FEAT_GCS gcsstr/gcssttr
        test eax, eax
        jnz .ls_unk
        mov r8d, r12d
        shr r8d, 30                         // size (0=B,1=H,2=W,3=X)
        mov r10d, r12d
        shr r10d, 22
        and r10d, 3                         // opc
        mov qword [rbx + t.A64Insn.feature], t.FEAT_RCPC2
        mov ecx, r8d
        mov eax, 1
        shl eax, cl
        mov byte [rbx + t.A64Insn.mem_size], al
        // Map (size, opc) -> (mnem, rc, rw, attr)
        test r10d, r10d
        jnz .ls_rc2_ld
        // opc == 0: STLURB/H/W/X
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_REL
        mov edx, tbl.MN_STLURB
        mov eax, t.RC_W
        test r8d, r8d
        jz .ls_rc2_emit
        mov edx, tbl.MN_STLURH
        cmp r8d, 1
        je .ls_rc2_emit
        mov edx, tbl.MN_STLUR
        cmp r8d, 2
        je .ls_rc2_emit
        mov eax, t.RC_X
        jmp .ls_rc2_emit
    .ls_rc2_ld:
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
        test r8d, r8d
        je .ls_rc2_b
        cmp r8d, 1
        je .ls_rc2_h
        cmp r8d, 2
        je .ls_rc2_w
        cmp r10d, 1
        jne .ls_unk
        mov edx, tbl.MN_LDAPUR
        mov eax, t.RC_X
        jmp .ls_rc2_emit
    .ls_rc2_b:
        mov edx, tbl.MN_LDAPURB
        mov eax, t.RC_W
        cmp r10d, 1
        je .ls_rc2_emit
        mov edx, tbl.MN_LDAPURSB
        cmp r10d, 3
        je .ls_rc2_emit
        mov eax, t.RC_X
        jmp .ls_rc2_emit
    .ls_rc2_h:
        mov edx, tbl.MN_LDAPURH
        mov eax, t.RC_W
        cmp r10d, 1
        je .ls_rc2_emit
        mov edx, tbl.MN_LDAPURSH
        cmp r10d, 3
        je .ls_rc2_emit
        mov eax, t.RC_X
        jmp .ls_rc2_emit
    .ls_rc2_w:
        cmp r10d, 3
        je .ls_unk
        mov edx, tbl.MN_LDAPUR
        mov eax, t.RC_W
        cmp r10d, 1
        je .ls_rc2_emit
        mov edx, tbl.MN_LDAPURSW
        mov eax, t.RC_X
    .ls_rc2_emit:
        mov word [rbx + t.A64Insn.mnemonic], dx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 12
        and eax, 0x1FF
        shl rax, 55
        sar rax, 55
        mov r11, rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    .ls_v1_lit24:
        // V=1, bit24=1: bit21 must be 0
        test r12d, 0x00200000
        jnz .ls_unk
        mov eax, r12d
        shr eax, 10
        and eax, 3                          // bits[11:10]
        cmp eax, 1
        je .ls_mops                         // MOPS (V=1)
        test eax, eax
        jz .ls_setgo                        // SETGO (V=1, sz=0, opc=3, b11_10=00)
        cmp eax, 2
        jne .ls_unk
        // FEAT_RCPC2 FP/SIMD LDAPUR/STLUR (V=1, bit21=0, b11_10=10)
        mov r8d, r12d
        shr r8d, 30                         // size
        mov r10d, r12d
        shr r10d, 22
        and r10d, 3                         // opc
        test r10d, 2
        jz .ls_rc2fp_n128
        test r8d, r8d
        jnz .ls_unk
        mov eax, t.RC_Q
        mov byte [rbx + t.A64Insn.mem_size], 16
        jmp .ls_rc2fp_go
    .ls_rc2fp_n128:
        mov ecx, r8d
        mov eax, 1
        shl eax, cl
        mov byte [rbx + t.A64Insn.mem_size], al
        lea eax, [r8d + t.RC_B]
    .ls_rc2fp_go:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_RCPC2 | t.FEAT_FP
        mov edx, tbl.MN_STLUR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_REL
        test r10d, 1
        jz .ls_rc2_emit
        mov edx, tbl.MN_LDAPUR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
        jmp .ls_rc2_emit

    .ls_setgo:
        // SETGO*: sz==0, V==1, opc==3 (0x1DC00000), op2(bits15:12) < 12, Rd != 31, Rd != Rn
        mov eax, r12d
        and eax, 0xFFC00000
        cmp eax, 0x1DC00000
        jne .ls_unk
        mov r9d, r12d
        and r9d, 31
        cmp r9d, 31
        je .ls_unk
        mov r10d, r12d
        shr r10d, 5
        and r10d, 31
        cmp r9d, r10d
        je .ls_unk
        mov ecx, r12d
        shr ecx, 12
        and ecx, 15
        cmp ecx, 12
        jae .ls_unk
        lea r8, [rel tbl.tbl_setgo]
        movzx edx, word [r8 + rcx * 2]
        test edx, edx
        jz .ls_unk
        mov dword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_MOPS >> 32
        mov word [rbx + t.A64Insn.mnemonic], dx
        // [Xd]!, Xn!
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_base], r9b
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        mov word [rdi + t.A64Operand.flags], t.OPF_BANG
        xor eax, eax
        ret

    .ls_mops:
        // MOPS: sz==0 (bits31:30==00), idx = (V<<6) | (op1<<4) | op2
        test r12d, 0xC0000000
        jnz .ls_unk
        mov eax, r12d
        shr eax, 20
        and eax, 0x40                       // V << 6
        mov ecx, r12d
        shr ecx, 18
        and ecx, 0x30                       // op1 << 4
        or eax, ecx
        mov ecx, r12d
        shr ecx, 12
        and ecx, 15                         // op2
        or eax, ecx
        lea r8, [rel tbl.tbl_mops]
        movzx edx, word [r8 + rax * 2]
        test edx, edx
        jz .ls_unk
        mov r9d, r12d
        and r9d, 31                         // Rd
        cmp r9d, 31
        je .ls_unk
        mov r10d, r12d
        shr r10d, 16
        and r10d, 31                        // Rs
        mov r11d, r12d
        shr r11d, 5
        and r11d, 31                        // Rn
        // Arm ARM MOPS: Rd, Rs, Rn must be pairwise distinct
        cmp r9d, r10d
        je .ls_unk
        cmp r9d, r11d
        je .ls_unk
        cmp r10d, r11d
        je .ls_unk
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_MOPS >> 32
        mov word [rbx + t.A64Insn.mnemonic], dx
        and eax, 0x30
        cmp eax, 0x30
        je .ls_mops_set
        // CPY*: Rs != 31; operands: [Xd]!, [Xs]!, Xn!
        cmp r10d, 31
        je .ls_unk
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_base], r9b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_base], r10b
        mov eax, t.RC_X
        mov ecx, r11d
        call _add_reg
        mov word [rdi + t.A64Operand.flags], t.OPF_BANG
        xor eax, eax
        ret
    .ls_mops_set:
        // SET*: operands: [Xd]!, Xn!, Xs
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_base], r9b
        mov eax, t.RC_X
        mov ecx, r11d
        call _add_reg
        mov word [rdi + t.A64Operand.flags], t.OPF_BANG
        mov eax, t.RC_X
        mov ecx, r10d
        call _add_reg
        xor eax, eax
        ret

    .ls_gcsstr:
        // FEAT_GCS: GCSSTR (0xD91F0C00) / GCSSTTR (0xD91F1C00), mask 0xFFFFEC00
        mov eax, r12d
        and eax, 0xFFFFEC00
        cmp eax, 0xD91F0C00
        jne .ls_unk
        mov ecx, tbl.MN_GCSSTR
        test r12d, 0x1000
        jz .ls_gcs_m
        mov ecx, tbl.MN_GCSSTTR
    .ls_gcs_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_size], 8
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_rcpc3_pair:
        // FEAT_RCPC3 (V=0, bit21=0, b11_10=10):
        //   sz=2 (W, 0x99) or sz=3 (X, 0xD9)
        //   opc in {0,1}: ldiapp/stilp/ldap/ldapp/stlp
        //   opc in {2,3}: pre-inc STLR / post-inc LDAPR (bits[20:12]==0)
        mov r8d, r12d
        shr r8d, 30                         // sz
        cmp r8d, 2
        jb .ls_unk
        mov r9d, r12d
        shr r9d, 22
        and r9d, 3                          // opc
        cmp r9d, 2
        jae .ls_rcpc3_wb
        mov r10d, r12d
        shr r10d, 12
        and r10d, 15                        // op2
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_RCPC3 >> 32
        mov eax, t.RC_W
        mov r11d, 8                         // imm = 8 for W, 16 for X
        mov byte [rbx + t.A64Insn.mem_size], 8
        cmp r8d, 2
        je .ls_rc3_sz
        mov eax, t.RC_X
        mov r11d, 16
        mov byte [rbx + t.A64Insn.mem_size], 16
    .ls_rc3_sz:
        cmp r10d, 1
        jbe .ls_rc3_ilp
        cmp r8d, 3
        jne .ls_unk
        cmp r10d, 5
        je .ls_rc3_lp
        cmp r10d, 7
        jne .ls_unk
        test r9d, r9d
        jz .ls_unk
        mov ecx, tbl.MN_LDAPP
        jmp .ls_rc3_noinc
    .ls_rc3_lp:
        mov ecx, tbl.MN_STLP
        test r9d, r9d
        jz .ls_rc3_noinc
        mov ecx, tbl.MN_LDAP
    .ls_rc3_noinc:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_rc3_ilp:
        mov ecx, tbl.MN_STILP
        test r9d, r9d
        jz .ls_rc3_ilp_m
        mov ecx, tbl.MN_LDIAPP
    .ls_rc3_ilp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        cmp r10d, 1
        je .ls_at_mem
        // op2 == 0: STILP -> [Xn, #-8/16]!, LDIAPP -> [Xn], #8/16
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov word [rdi + t.A64Operand.flags], t.OPF_DEC | t.OPF_SIGNED
        test r9d, r9d
        jnz .ls_rc3_post
        neg r11
        mov qword [rdi + t.A64Operand.imm], r11
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret
    .ls_rc3_post:
        mov qword [rdi + t.A64Operand.imm], r11
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_POST
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret
    .ls_rcpc3_wb:
        // FEAT_RCPC3 pre-inc STLR (opc==2) / post-inc LDAPR (opc==3), bits[20:12]==0
        test r12d, 0x001FF000
        jnz .ls_unk
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_RCPC3 >> 32
        mov eax, t.RC_W
        mov r11d, 4
        mov byte [rbx + t.A64Insn.mem_size], 4
        cmp r8d, 2
        je .ls_rc3_wb_sz
        mov eax, t.RC_X
        mov r11d, 8
        mov byte [rbx + t.A64Insn.mem_size], 8
    .ls_rc3_wb_sz:
        mov ecx, tbl.MN_STLR
        cmp r9d, 2
        je .ls_rc3_wb_m
        mov ecx, tbl.MN_LDAPR
    .ls_rc3_wb_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov word [rdi + t.A64Operand.flags], t.OPF_DEC | t.OPF_SIGNED
        cmp r9d, 3
        je .ls_rc3_post
        neg r11
        mov qword [rdi + t.A64Operand.imm], r11
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    .ls_v0_b21_1:
        // V=0, bit24=1, bit21=1:
        //   sz==3 -> MTE tags (.ls_mte_tag)
        //   sz in {0, 1} -> LSUI_ATOMIC (b11_10=01), LSE128/THE_RCW*P (b11_10=00), THE_RCWCAS/P (b11_10=10/11)
        mov r8d, r12d
        shr r8d, 30
        cmp r8d, 3
        je .ls_mte_tag
        cmp r8d, 2
        je .ls_unk
        mov r9d, r12d
        shr r9d, 22
        and r9d, 3                          // A:R (0..3)
        mov r10d, r12d
        shr r10d, 12
        and r10d, 15                        // opc
        mov eax, r12d
        shr eax, 10
        and eax, 3                          // b11_10
        cmp eax, 1
        je .ls_lsui_at
        test eax, eax
        jz .ls_lse128_rcwp
        // b11_10 in {2, 3}: opc must be 0 -> RCWCAS/RCWSCAS (2) or RCWCASP/RCWSCASP (3)
        test r10d, r10d
        jnz .ls_unk
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_THE >> 32
        mov ecx, r8d
        shl ecx, 5                          // s*32
        cmp eax, 3
        je .ls_rcwcasp
        lea edx, [ecx + r9d + tbl.MN_RCWCAS]
        mov word [rbx + t.A64Insn.mnemonic], dx
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_rcwcasp:
        // Rs even, Rt even
        mov r11d, r12d
        shr r11d, 16
        and r11d, 31
        test r11d, 1
        jnz .ls_unk
        test r12d, 1
        jnz .ls_unk
        lea edx, [ecx + r9d + tbl.MN_RCWCASP]
        mov word [rbx + t.A64Insn.mnemonic], dx
        mov eax, t.RC_X
        mov ecx, r11d
        call _add_reg
        mov eax, t.RC_X
        lea ecx, [r11d + 1]
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        add ecx, 1
        call _add_reg
        jmp .ls_at_mem

    .ls_lsui_at:
        // FEAT_LSUI atomics (b11_10==01): opc in {0=add, 1=clr, 3=set, 8=swpt}
        xor edx, edx
        test r10d, r10d
        jz .ls_lsui_at_ok
        mov edx, 1
        cmp r10d, 1
        je .ls_lsui_at_ok
        mov edx, 2
        cmp r10d, 3
        je .ls_lsui_at_ok
        mov edx, 3
        cmp r10d, 8
        jne .ls_unk
    .ls_lsui_at_ok:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_LSUI >> 32
        mov esi, t.RC_W
        test r8d, r8d
        jz .ls_lsui_at_rc
        mov esi, t.RC_X
    .ls_lsui_at_rc:
        // Check STT* alias: edx < 3 && A==0 (r9d < 2) && Rt == 31
        cmp edx, 3
        je .ls_lsui_at_ld
        cmp r9d, 2
        jae .ls_lsui_at_ld
        mov eax, r12d
        and eax, 31
        cmp eax, 31
        jne .ls_lsui_at_ld
        lea eax, [edx * 2 + r9d + tbl.MN_STTADD]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, esi
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_lsui_at_ld:
        lea eax, [edx * 4 + r9d + tbl.MN_LDTADD]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, esi
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_lse128_rcwp:
        // b11_10==00, sz in {0, 1}:
        //   sz=0, opc in {1=ldclrp, 3=ldsetp, 8=swpp} -> LSE128
        //   sz in {0,1}, opc in {9=rcwclrp, 10=rcwswpp, 11=rcwsetp} -> THE_RCW*P
        //   Operands: Xt, Xt2 (Rs), [Xn|SP]
        cmp r10d, 9
        jae .ls_rcwp_chk
        test r8d, r8d
        jnz .ls_unk
        xor edx, edx
        cmp r10d, 1
        je .ls_lse128_ok
        mov edx, 1
        cmp r10d, 3
        je .ls_lse128_ok
        mov edx, 2
        cmp r10d, 8
        jne .ls_unk
    .ls_lse128_ok:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_LSE
        lea eax, [edx * 4 + r9d + tbl.MN_LDCLRP]
        jmp .ls_lse128_emit
    .ls_rcwp_chk:
        cmp r10d, 11
        ja .ls_unk
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_THE >> 32
        // opc 9->clrp(3), 10->swpp(5), 11->setp(7)
        mov eax, r10d
        sub eax, 9
        lea edx, [eax * 2 + 3]              // 3, 5, 7
        shl r8d, 5                          // s*32
        lea eax, [edx * 4 + r9d + tbl.MN_RCWCAS]
        add eax, r8d
    .ls_lse128_emit:
        // Arm ARM: Rt != 31 && Rt2(Rs) != 31 for LSE128 / RCW*P
        mov ecx, r12d
        and ecx, 31
        cmp ecx, 31
        je .ls_unk
        mov edx, r12d
        shr edx, 16
        and edx, 31
        cmp edx, 31
        je .ls_unk
        mov word [rbx + t.A64Insn.mnemonic], ax
        push rdx
        mov eax, t.RC_X
        call _add_reg
        pop rcx
        mov eax, t.RC_X
        call _add_reg
        jmp .ls_at_mem

    .ls_mte_tag:
        // size must be 3 (bits[31:30]==11)
        mov eax, r12d
        shr eax, 30
        cmp eax, 3
        jne .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_TAG
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // opc (0..3)
        mov r9d, r12d
        shr r9d, 10
        and r9d, 3                          // op2: 00=ldg/stgm/ldgm/stzgm, 01=post, 10=offset, 11=pre
        test r9d, r9d
        jz .ls_mte_op2_0
        // op2 in {1,2,3}: STG(opc=0), STZG(opc=1), ST2G(opc=2), STZ2G(opc=3)
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov byte [rbx + t.A64Insn.mem_size], 16
        cmp r8d, 2
        jb .ls_mte_sz16
        mov byte [rbx + t.A64Insn.mem_size], 32
    .ls_mte_sz16:
        lea eax, [r8d + tbl.MN_STG]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        // simm9 << 4
        mov eax, r12d
        shr eax, 12
        and eax, 0x1FF
        shl rax, 55
        sar rax, 51                         // sign-extend * 16
        mov r11, rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        cmp r9d, 1
        je .ls_mte_post
        cmp r9d, 3
        je .ls_mte_pre
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret
    .ls_mte_post:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_POST
        xor eax, eax
        ret
    .ls_mte_pre:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    .ls_mte_op2_0:
        // opc=1: LDG Xt, [Xn, #simm9*16]; opc=0: STZGM (imm9==0), opc=2: STGM (imm9==0), opc=3: LDGM (imm9==0)
        cmp r8d, 1
        je .ls_mte_ldg
        test r12d, 0x001FF000               // imm9 must be 0
        jnz .ls_unk
        mov ecx, tbl.MN_STZGM
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        test r8d, r8d
        jz .ls_mte_gm
        mov ecx, tbl.MN_STGM
        cmp r8d, 2
        je .ls_mte_gm
        mov ecx, tbl.MN_LDGM
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
    .ls_mte_gm:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_mte_ldg:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LDG
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov byte [rbx + t.A64Insn.mem_size], 16
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 12
        and eax, 0x1FF
        shl rax, 55
        sar rax, 51
        mov r11, rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    // ---- Load/Store Pair: LDNP / STNP / LDP / STP / LDPSW / STGP ----
    .ls_pair:
        mov r8d, r12d
        shr r8d, 30                         // opc (0..3)
        mov r9d, r12d
        shr r9d, 26
        and r9d, 1                          // V (0=GP, 1=SIMD/FP)
        mov r10d, r12d
        shr r10d, 22
        and r10d, 7                         // bits[24:22]: mode(24:23):L(22)
        // mode (r10d>>1): 0=NT (ldnp/stnp), 1=post, 2=offset, 3=pre
        cmp r8d, 3
        je .ls_pair_lsui

        // Check STGP (MTE): V=0, opc=01, L=0, mode in {1,2,3}
        test r9d, r9d
        jnz .ls_pair_fp
        cmp r8d, 1
        jne .ls_pair_gp
        test r10d, 1                        // L==1 => LDPSW
        jnz .ls_pair_ldpsw
        // STGP (MTE): mode != 0
        cmp r10d, 2
        jb .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_MTE
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_STGP
        mov byte [rbx + t.A64Insn.mem_size], 16
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR | t.MA_TAG
        mov r11d, t.RC_X
        mov ecx, 4                          // scale = 16 (shift 4)
        jmp .ls_pair_emit

    .ls_pair_lsui:
        // FEAT_LSUI: LDTP/STTP/LDTNP/STTNP (opc==3, V=0->X/8B, V=1->Q/16B)
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_LSUI >> 32
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR | t.MA_UNPRIV
        mov r11d, t.RC_X
        mov ecx, 3
        mov byte [rbx + t.A64Insn.mem_size], 16
        test r9d, r9d
        jz .ls_plsui_mn
        mov r11d, t.RC_Q
        mov ecx, 4
        mov byte [rbx + t.A64Insn.mem_size], 32
    .ls_plsui_mn:
        mov eax, r10d
        shr eax, 1                          // mode 0..3
        test r10d, 1                        // L
        jnz .ls_plsui_ld
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov edx, tbl.MN_STTP
        test eax, eax
        jnz .ls_pair_setm
        mov edx, tbl.MN_STTNP
        or byte [rbx + t.A64Insn.mem_attr], t.MA_NONTEMP
        jmp .ls_pair_setm
    .ls_plsui_ld:
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov edx, tbl.MN_LDTP
        test eax, eax
        jnz .ls_pair_setm
        mov edx, tbl.MN_LDTNP
        or byte [rbx + t.A64Insn.mem_attr], t.MA_NONTEMP
        jmp .ls_pair_setm

    .ls_pair_ldpsw:
        cmp r10d, 2                         // mode==0 (NT) invalid for LDPSW
        jb .ls_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LDPSW
        mov byte [rbx + t.A64Insn.mem_size], 8
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR
        mov r11d, t.RC_X
        mov ecx, 2                          // scale = 4 (shift 2)
        jmp .ls_pair_emit

    .ls_pair_gp:
        mov r11d, t.RC_W
        mov ecx, 2                          // shift 2 (4B)
        mov byte [rbx + t.A64Insn.mem_size], 8
        test r8d, r8d
        jz .ls_pair_mn
        mov r11d, t.RC_X
        mov ecx, 3                          // shift 3 (8B)
        mov byte [rbx + t.A64Insn.mem_size], 16
        jmp .ls_pair_mn

    .ls_pair_fp:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FP
        mov r11d, t.RC_S
        mov ecx, 2
        mov byte [rbx + t.A64Insn.mem_size], 8
        test r8d, r8d
        jz .ls_pair_mn
        mov r11d, t.RC_D
        mov ecx, 3
        mov byte [rbx + t.A64Insn.mem_size], 16
        cmp r8d, 1
        je .ls_pair_mn
        mov r11d, t.RC_Q
        mov ecx, 4
        mov byte [rbx + t.A64Insn.mem_size], 32

    .ls_pair_mn:
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR
        mov eax, r10d
        shr eax, 1                          // mode 0..3
        test r10d, 1                        // L
        jnz .ls_pair_ld
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov edx, tbl.MN_STP
        test eax, eax
        jnz .ls_pair_setm
        mov edx, tbl.MN_STNP
        or byte [rbx + t.A64Insn.mem_attr], t.MA_NONTEMP
        jmp .ls_pair_setm
    .ls_pair_ld:
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov edx, tbl.MN_LDP
        test eax, eax
        jnz .ls_pair_setm
        mov edx, tbl.MN_LDNP
        or byte [rbx + t.A64Insn.mem_attr], t.MA_NONTEMP
    .ls_pair_setm:
        mov word [rbx + t.A64Insn.mnemonic], dx

    .ls_pair_emit:
        push rcx                            // shift
        mov eax, r11d
        mov ecx, r12d
        and ecx, 31                         // Rt
        call _add_reg
        mov eax, r11d
        mov ecx, r12d
        shr ecx, 10
        and ecx, 31                         // Rt2
        call _add_reg
        // imm7 = bits[21:15] signed << shift
        pop rcx
        mov eax, r12d
        shr eax, 15
        and eax, 0x7F
        shl rax, 57
        sar rax, 57
        shl rax, cl
        mov r11, rax                        // scaled signed offset

        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        mov eax, r10d
        shr eax, 1                          // mode: 0=NT, 1=post, 2=offset, 3=pre
        cmp eax, 1
        je .ls_pair_post
        cmp eax, 3
        je .ls_pair_pre
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret
    .ls_pair_post:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_POST
        xor eax, eax
        ret
    .ls_pair_pre:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    // ---- Load/Store Register (bits[29:27]==111, bit25==0) ----
    .ls_reg:
        // Check bit 24: 1 = Unsigned offset; 0 = Unscaled/Post/Unpriv/Pre/Atomic/RegOff/PAuth
        mov r8d, r12d
        shr r8d, 30                         // size (0=B, 1=H, 2=W, 3=X)
        mov r9d, r12d
        shr r9d, 26
        and r9d, 1                          // V (0=GP, 1=SIMD/FP)
        mov r10d, r12d
        shr r10d, 22
        and r10d, 3                         // opc (0..3)

        test r12d, 0x01000000               // bit 24
        jnz .ls_uimm

        // bit 24 == 0: check bit 21
        test r12d, 0x00200000               // bit 21
        jnz .ls_reg_b21_1

        // bit 21 == 0: bits[11:10] = 00 unscaled, 01 post-imm, 10 unpriv, 11 pre-imm
        // EXCEPT: MTE tags when V=0, size=3, opc=1 (bits[31:22]=0x364..0x366 -> wait: MTE is bits[29:22]=11011001 => bit29=1,28=1,27=0 -> not here!)
        // Wait: MTE STG/LDG has bits[29:24]=111001 => bit27=1! Let's check: STG is 0xd9200800 (bits[31:24]=0xD9 = 1101_1001 -> bit29=0! Wait: 0xD9 = 11011001: bit31=1,30=1,29=0,28=1,27=1,26=0,25=0,24=1 -> handled in .ls_lit/mte!).
        mov eax, r12d
        shr eax, 10
        and eax, 3                          // mode2: 0=unscaled, 1=post, 2=unpriv, 3=pre
        // RCPC2 (LDAPR/STLR unscaled): bit24=0, bit21=0, bits[11:10]=00, bits[29:27]=011? No, RCPC2 is bits[29:24]=011001 (0x19/0x59/0x99/0xd9)!
        jmp .ls_single_imm

    .ls_reg_b21_1:
        // bit 21 == 1:
        //   bits[11:10] == 10: Register offset (LDR/STR [Xn, Xm/Wm{, ext}])
        //   bits[11:10] == 00: LSE Atomics (V==0)
        //   bits[11:10] == 01 or 11: PAuth LDRAA/LDRAB (V==0, size==3, opc[1]==0)
        mov eax, r12d
        shr eax, 10
        and eax, 3
        cmp eax, 2
        je .ls_reg_off
        test eax, eax
        jz .ls_atomic
        // PAuth LDRAA / LDRAB: V==0, size==3, opc in {0, 2}? Actually LDRAA/B has bit31:24=0xF8, bit21=1, bit10=1
        // LDRAA: 0xf8200400 (S=bit22, M=bit23, W=bit11)
        test r9d, r9d
        jnz .ls_unk
        cmp r8d, 3
        jne .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_PAUTH
        mov ecx, tbl.MN_LDRAA
        test r12d, 0x00800000               // bit 23 = M
        jz .ls_ldraa_m
        mov ecx, tbl.MN_LDRAB
    .ls_ldraa_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_size], 8
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        // simm10 = (S<<9) | imm9(bits[20:12]), scaled * 8
        mov eax, r12d
        shr eax, 12
        and eax, 0x1FF
        mov ecx, r12d
        shr ecx, 22
        and ecx, 1
        shl ecx, 9
        or eax, ecx
        shl rax, 54
        sar rax, 51                         // sign-extend 10-bit * 8
        mov r11, rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        test r12d, 0x800                    // bit 11 = W (pre-index)
        jnz .ls_ldraa_pre
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret
    .ls_ldraa_pre:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    // ---- LSE Atomics, LSFE, THE_RCW, LS64 & RCPC LDAPR (bit24==0, bit21==1, bits[11:10]==00) ----
    .ls_atomic:
        test r9d, r9d
        jnz .ls_lsfe
        // A=bit23, R=bit22, o3=bit15, opc=bits[14:12]
        mov eax, r12d
        shr eax, 12
        and eax, 15                         // o3:opc (0..15)
        // Check RCPC LDAPR/B/H: o3:opc == 12 (0xC), A=1, R=0 (bits[23:22]==10)
        cmp eax, 12
        je .ls_rcpc_ldapr
        // Check THE_RCW (sz in {0,1}, opc in {9,10,11}) and LS64 (sz==3, A:R==0, opc in {9,10,11,13})
        cmp eax, 8
        ja .ls_rcw_ls64
        // Check LDAPR (o3=1, opc=000? No, LDAPR is in 0x38bfc000: size:111:000:10:1:11111:1100:00 => o3=1, opc=4, Rs=31, A=1, R=0!)
        // Wait: SWP is o3=1, opc=000 (eax==8).
        mov qword [rbx + t.A64Insn.feature], t.FEAT_LSE
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ATOMIC
        mov ecx, r8d
        mov edx, 1
        shl edx, cl
        mov byte [rbx + t.A64Insn.mem_size], dl
        // A/R flags
        mov r11d, r12d
        shr r11d, 22
        and r11d, 3                         // A:R (0=none, 1=L, 2=A, 3=AL)
        test r11d, 2
        jz .ls_at_na
        or byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
    .ls_at_na:
        test r11d, 1
        jz .ls_at_nr
        or byte [rbx + t.A64Insn.mem_attr], t.MA_REL
    .ls_at_nr:
        // Map A:R (0..3) -> order_idx (0=none, 1=A, 2=AL, 3=L)
        // 0->0, 1->3, 2->1, 3->2
        xor ecx, ecx
        test r11d, r11d
        je .ls_at_oi
        mov ecx, 3
        cmp r11d, 1
        je .ls_at_oi
        mov ecx, 1
        cmp r11d, 2
        je .ls_at_oi
        mov ecx, 2
    .ls_at_oi:
        // sz_idx: size=2,3 -> 0 (no suffix), size=0 -> 1 ('b'), size=1 -> 2 ('h')
        xor edx, edx
        test r8d, r8d
        jne .ls_at_s1
        mov edx, 1
        jmp .ls_at_sgo
    .ls_at_s1:
        cmp r8d, 1
        jne .ls_at_sgo
        mov edx, 2
    .ls_at_sgo:
        // Check ST* alias: eax < 8 && Rt == 31 && A == 0
        mov esi, r12d
        and esi, 31                         // Rt
        cmp eax, 8
        je .ls_at_swp
        cmp esi, 31
        jne .ls_at_ldop
        test r11d, 2
        jnz .ls_at_ldop
        // STADD/STCLR/...: base = MN_STADD + eax*6 + edx*2 + (R)
        imul eax, eax, 6
        lea eax, [eax + edx * 2]
        add eax, r11d                       // R is 0 or 1
        add eax, tbl.MN_STADD
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, t.RC_W
        cmp r8d, 3
        jne .ls_at_st_w
        mov eax, t.RC_X
    .ls_at_st_w:
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31                         // Rs
        call _add_reg
        jmp .ls_at_mem

    .ls_at_swp:
        // MN_SWP + edx*4 + order_idx
        lea eax, [edx * 4 + ecx + tbl.MN_SWP]
        jmp .ls_at_ld_emit
    .ls_at_ldop:
        // MN_LDADD + eax*12 + edx*4 + order_idx
        imul eax, eax, 12
        lea eax, [eax + edx * 4]
        add eax, ecx
        add eax, tbl.MN_LDADD
    .ls_at_ld_emit:
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, t.RC_W
        cmp r8d, 3
        jne .ls_at_ld_w
        mov eax, t.RC_X
    .ls_at_ld_w:
        push rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31                         // Rs
        call _add_reg
        pop rax
        mov ecx, esi                        // Rt
        call _add_reg
    .ls_at_mem:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        xor eax, eax
        ret

    .ls_rcpc_ldapr:
        mov ecx, r12d
        shr ecx, 22
        and ecx, 3
        cmp ecx, 2                          // A=1, R=0 (Rs ignored per Arm ARM)
        jne .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_RCPC
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
        mov ecx, r8d
        mov eax, 1
        shl eax, cl
        mov byte [rbx + t.A64Insn.mem_size], al
        mov edx, tbl.MN_LDAPRB
        mov eax, t.RC_W
        test r8d, r8d
        jz .ls_rcpc_go
        mov edx, tbl.MN_LDAPRH
        cmp r8d, 1
        je .ls_rcpc_go
        mov edx, tbl.MN_LDAPR
        cmp r8d, 2
        je .ls_rcpc_go
        mov eax, t.RC_X
    .ls_rcpc_go:
        mov word [rbx + t.A64Insn.mnemonic], dx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_lsfe:
        // FEAT_LSFE (V=1, bit24=0, bit21=1, b11_10=00):
        //   sz(r8d): 0=BF16(H), 1=FP16(H), 2=FP32(S), 3=FP64(D)
        //   ar(bits23:22): 0=none, 1=L, 2=A, 3=AL
        //   opc(bits15:12): 0,4,5,6,7 = LDBF/LDF*; 8,12,13,14,15 (A=0, Rt=31) = STBF/STF*
        mov eax, r12d
        shr eax, 12
        and eax, 15                         // opc
        mov ecx, eax
        and ecx, 7                          // low 3 bits: 0=add, 4=max, 5=min, 6=maxnm, 7=minnm
        xor edx, edx
        test ecx, ecx
        jz .ls_lsfe_op_ok
        cmp ecx, 4
        jb .ls_unk
        lea edx, [ecx - 3]                  // 1..4
    .ls_lsfe_op_ok:
        mov r11d, r12d
        shr r11d, 22
        and r11d, 3                         // A:R
        mov esi, t.RC_H
        cmp r8d, 2
        jb .ls_lsfe_rc
        mov esi, t.RC_S
        cmp r8d, 2
        je .ls_lsfe_rc
        mov esi, t.RC_D
    .ls_lsfe_rc:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_LSFE >> 32
        test eax, 8                         // bit 15: 0=LD, 1=ST
        jnz .ls_lsfe_st
        lea ecx, [edx * 4 + r11d + tbl.MN_LDBFADD]
        test r8d, r8d
        jz .ls_lsfe_ld_m
        add ecx, 20                         // MN_LDFADD
    .ls_lsfe_ld_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_lsfe_st:
        cmp r11d, 2
        jae .ls_unk
        mov ecx, r12d
        and ecx, 31
        cmp ecx, 31
        jne .ls_unk
        lea ecx, [edx * 2 + r11d + tbl.MN_STBFADD]
        test r8d, r8d
        jz .ls_lsfe_st_m
        add ecx, 10                         // MN_STFADD
    .ls_lsfe_st_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_rcw_ls64:
        // eax = opc (9..15), r8d = sz (0..3)
        mov r11d, r12d
        shr r11d, 22
        and r11d, 3                         // A:R
        cmp r8d, 1
        jbe .ls_the_rcw
        cmp r8d, 3
        jne .ls_unk
        test r11d, r11d
        jnz .ls_unk
        // LS64: Rt must be even and <= 22 (8-reg group Rt..Rt+7)
        mov ecx, r12d
        and ecx, 31
        test ecx, 1
        jnz .ls_unk
        cmp ecx, 22
        ja .ls_unk
        // opc=10 -> st64bv0, opc=11 -> st64bv, opc=9(Rs=31) -> st64b, opc=13(Rs=31) -> ld64b
        cmp eax, 10
        je .ls_st64bv0
        cmp eax, 11
        je .ls_st64bv
        cmp eax, 9
        je .ls_st64b
        cmp eax, 13
        jne .ls_unk
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        cmp ecx, 31
        jne .ls_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LD64B
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_st64b:
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        cmp ecx, 31
        jne .ls_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ST64B
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_st64bv0:
        mov ecx, tbl.MN_ST64BV0
        jmp .ls_st64bv_emit
    .ls_st64bv:
        mov ecx, tbl.MN_ST64BV
    .ls_st64bv_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_the_rcw:
        // THE_RCW (0x38/0x78): opc in {9=clr(2), 10=swp(4), 11=set(6)}
        cmp eax, 11
        ja .ls_unk
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_THE >> 32
        sub eax, 9
        lea edx, [eax * 2 + 2]              // 2, 4, 6
        shl r8d, 5                          // s*32
        lea ecx, [edx * 4 + r11d + tbl.MN_RCWCAS]
        add ecx, r8d
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    // ---- Single-register Load/Store helper (uimm, unscaled, post, unpriv, pre, reg-off) ----
    // Classify (V=r9d, size=r8d, opc=r10d) ->
    //   r11d = reg_class (or -1 for PRFM/PRFUM), esi = is_load(1)/store(0)/prfm(2)
    //   edx = scale_shift (0..4), eax = base_mnem (for uimm/post/pre/regoff; +9 for unscaled; +18 for unpriv)
    .ls_uimm:
        mov eax, 4                          // mode = 4 (unsigned offset)
        jmp .ls_single_common
    .ls_reg_off:
        mov eax, 5                          // mode = 5 (register offset)
    .ls_single_imm:
        // eax = 0 (unscaled), 1 (post), 2 (unpriv), 3 (pre)
    .ls_single_common:
        push rax                            // save mode (0..5)
        test r9d, r9d
        jnz .ls_sc_fp

        // GP load/store:
        // size=0 (B): opc 0=strb, 1=ldrb, 2=ldrsb(X), 3=ldrsb(W)
        // size=1 (H): opc 0=strh, 1=ldrh, 2=ldrsh(X), 3=ldrsh(W)
        // size=2 (W): opc 0=str(W), 1=ldr(W), 2=ldrsw(X), 3=unalloc
        // size=3 (X): opc 0=str(X), 1=ldr(X), 2=prfm(uimm/unscaled/regoff only), 3=unalloc
        mov edx, r8d                        // scale_shift = size (0..3)
        mov ecx, r8d
        mov esi, 1
        shl esi, cl
        mov byte [rbx + t.A64Insn.mem_size], sil

        test r8d, r8d
        je .ls_sc_b
        cmp r8d, 1
        je .ls_sc_h
        cmp r8d, 2
        je .ls_sc_w
        // size == 3 (X)
        cmp r10d, 3
        je .ls_sc_unk
        cmp r10d, 2
        je .ls_sc_prfm
        mov r11d, t.RC_X
        mov esi, r10d                       // 0=str, 1=ldr
        mov ecx, tbl.MN_STR
        test r10d, r10d
        jz .ls_sc_m
        mov ecx, tbl.MN_LDR
        jmp .ls_sc_m

    .ls_sc_prfm:
        // PRFM only valid for mode 0 (PRFUM), 4 (PRFM uimm), 5 (PRFM regoff / RPRFM)
        mov rax, qword [rsp]
        test eax, eax
        je .ls_sc_prfum
        cmp eax, 4
        je .ls_sc_prfm_ok
        cmp eax, 5
        jne .ls_sc_unk
        // FEAT_RPRFM: mode==5 with Rt[4:3]==11 -> rprfm <imm6>, <Xm>, [<Xn|SP>]
        mov eax, r12d
        and eax, 0x18
        cmp eax, 0x18
        jne .ls_sc_prfm_ok
        // Validate option[1]==1 (option in {2,3,6,7})
        mov r8d, r12d
        shr r8d, 13
        and r8d, 7
        test r8d, 2
        jz .ls_sc_unk
        pop rax                             // discard mode
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_RPRFM
        mov byte [rbx + t.A64Insn.mem_size], 0
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_RPRFM >> 32
        // imm6 = option[2]<<5 | option[0]<<4 | S<<3 | Rt[2:0]
        mov eax, r8d
        and eax, 4
        shl eax, 3                          // option[2] << 5
        mov ecx, r8d
        and ecx, 1
        shl ecx, 4                          // option[0] << 4
        or eax, ecx
        mov ecx, r12d
        shr ecx, 9
        and ecx, 8                          // S << 3
        or eax, ecx
        mov ecx, r12d
        and ecx, 7                          // Rt[2:0]
        or eax, ecx
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_PRFOP
        mov word [rdi + t.A64Operand.flags], t.OPF_RPRFM
        mov qword [rdi + t.A64Operand.imm], rax
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        xor eax, eax
        ret
    .ls_sc_prfm_ok:
        mov ecx, tbl.MN_PRFM
        mov r11d, -1
        mov esi, 2
        mov byte [rbx + t.A64Insn.mem_size], 0
        jmp .ls_sc_m_raw
    .ls_sc_prfum:
        mov ecx, tbl.MN_PRFUM
        mov r11d, -1
        mov esi, 2
        mov byte [rbx + t.A64Insn.mem_size], 0
        jmp .ls_sc_m_raw

    .ls_sc_b:
        mov r11d, t.RC_W
        cmp r10d, 2
        jne .ls_sc_b2
        mov r11d, t.RC_X
    .ls_sc_b2:
        mov esi, 1
        mov ecx, tbl.MN_STRB
        test r10d, r10d
        jnz .ls_sc_b3
        xor esi, esi
        jmp .ls_sc_m
    .ls_sc_b3:
        mov ecx, tbl.MN_LDRB
        cmp r10d, 1
        je .ls_sc_m
        mov ecx, tbl.MN_LDRSB
        jmp .ls_sc_m

    .ls_sc_h:
        mov r11d, t.RC_W
        cmp r10d, 2
        jne .ls_sc_h2
        mov r11d, t.RC_X
    .ls_sc_h2:
        mov esi, 1
        mov ecx, tbl.MN_STRH
        test r10d, r10d
        jnz .ls_sc_h3
        xor esi, esi
        jmp .ls_sc_m
    .ls_sc_h3:
        mov ecx, tbl.MN_LDRH
        cmp r10d, 1
        je .ls_sc_m
        mov ecx, tbl.MN_LDRSH
        jmp .ls_sc_m

    .ls_sc_w:
        cmp r10d, 3
        je .ls_sc_unk
        mov r11d, t.RC_W
        mov esi, 1
        mov ecx, tbl.MN_STR
        test r10d, r10d
        jnz .ls_sc_w2
        xor esi, esi
        jmp .ls_sc_m
    .ls_sc_w2:
        mov ecx, tbl.MN_LDR
        cmp r10d, 1
        je .ls_sc_m
        mov r11d, t.RC_X
        mov ecx, tbl.MN_LDRSW
        jmp .ls_sc_m

    .ls_sc_fp:
        // FP/SIMD load/store: no unpriv (mode==2)!
        mov rax, qword [rsp]
        cmp eax, 2
        je .ls_sc_unk
        // opc[1]==1 only valid when size==0 (Q, 128-bit)!
        test r10d, 2
        jz .ls_sc_fp_n128
        test r8d, r8d
        jnz .ls_sc_unk
        mov r11d, t.RC_Q
        mov edx, 4                          // scale_shift = 4 (16B)
        mov byte [rbx + t.A64Insn.mem_size], 16
        jmp .ls_sc_fp_go
    .ls_sc_fp_n128:
        mov edx, r8d
        mov ecx, r8d
        mov esi, 1
        shl esi, cl
        mov byte [rbx + t.A64Insn.mem_size], sil
        lea r11d, [r8d + t.RC_B]            // RC_B(5), RC_H(6), RC_S(7), RC_D(8)
    .ls_sc_fp_go:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FP
        mov esi, r10d
        and esi, 1                          // 0=str, 1=ldr
        mov ecx, tbl.MN_STR
        test esi, esi
        jz .ls_sc_m
        mov ecx, tbl.MN_LDR

    .ls_sc_m:
        // Adjust mnemonic for unscaled (mode==0 -> +9: MN_LDR..MN_LDRSW -> MN_LDUR..MN_LDURSW)
        // and unprivileged (mode==2 -> +18: MN_LDTR..MN_LDTRSW)
        mov rax, qword [rsp]
        test eax, eax
        jnz .ls_sc_m_chk2
        add ecx, 9
        jmp .ls_sc_m_raw
    .ls_sc_m_chk2:
        cmp eax, 2
        jne .ls_sc_m_raw
        add ecx, 18
        or byte [rbx + t.A64Insn.mem_attr], t.MA_UNPRIV

    .ls_sc_m_raw:
        mov word [rbx + t.A64Insn.mnemonic], cx
        cmp esi, 2
        je .ls_sc_op0_prf
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        test esi, esi
        jz .ls_sc_op0_reg
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
    .ls_sc_op0_reg:
        mov eax, r11d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_sc_addr
    .ls_sc_op0_prf:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_PRFOP
        mov eax, r12d
        and eax, 31
        mov qword [rdi + t.A64Operand.imm], rax

    .ls_sc_addr:
        pop rax                             // mode (0..5)
        cmp eax, 4
        je .ls_addr_uimm
        cmp eax, 5
        je .ls_addr_regoff

        // mode 0 (unscaled), 1 (post), 2 (unpriv), 3 (pre): simm9 = bits[20:12]
        mov ecx, r12d
        shr ecx, 12
        and ecx, 0x1FF
        shl rcx, 55
        sar rcx, 55
        mov r11, rcx                        // simm9
        push rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        pop rax
        cmp eax, 1
        je .ls_a_post
        cmp eax, 3
        je .ls_a_pre
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret
    .ls_a_post:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_POST
        xor eax, eax
        ret
    .ls_a_pre:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_PRE
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    .ls_addr_uimm:
        // uimm12 = bits[21:10] << scale_shift (edx)
        mov eax, r12d
        shr eax, 10
        and eax, 0xFFF
        mov ecx, edx
        shl rax, cl
        mov r11, rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX
        test r11, r11
        jz .ls_ok
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        xor eax, eax
        ret

    .ls_addr_regoff:
        // option = bits[15:13] (valid: 010=uxtw, 011=lsl, 110=sxtw, 111=sxtx), S = bit[12]
        mov r8d, r12d
        shr r8d, 13
        and r8d, 7                          // option
        cmp r8d, 2
        je .ls_ro_ok
        cmp r8d, 3
        je .ls_ro_ok
        cmp r8d, 6
        je .ls_ro_ok
        cmp r8d, 7
        jne .ls_unk
    .ls_ro_ok:
        mov r9d, r12d
        shr r9d, 12
        and r9d, 1                          // S
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_index], cl
        // Index is W if option in {2, 6} (bit 0 == 0)
        test r8d, 1
        jnz .ls_ro_x
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_IDX_32
    .ls_ro_x:
        cmp r8d, 3
        je .ls_ro_lsl
        // uxtw(2)->SH_UXTW(8), sxtw(6)->SH_SXTW(12), sxtx(7)->SH_SXTX(13)
        lea eax, [r8d + t.SH_UXTB]
        mov byte [rdi + t.A64Operand.shift_type], al
        test r9d, r9d
        jz .ls_ok
        mov byte [rdi + t.A64Operand.shift_amt], dl
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret
    .ls_ro_lsl:
        // LSL only printed when S==1
        test r9d, r9d
        jz .ls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], dl
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .ls_sc_unk:
        add rsp, 8
        jmp .ls_unk

    // ---- Load/Store Exclusive & Ordered & CAS/CASP, or AdvSIMD Ld/St Structures ----
    .ls_excl_or_simd:
        test r12d, 0x04000000               // bit 26: 1 = AdvSIMD ld/st structures
        jnz .ls_simd_struct

        // bit 26 == 0: Exclusive / Ordered / CAS / CASP / FEAT_LSUI (bit24=1)
        mov r8d, r12d
        shr r8d, 30                         // size (0=B, 1=H, 2=W, 3=X)
        mov r9d, r12d
        shr r9d, 21
        and r9d, 7                          // o2:L:o1 = bits[23:21]
        mov r10d, r12d
        shr r10d, 15
        and r10d, 1                         // o0 = bit 15
        mov r11d, r12d
        shr r11d, 16
        and r11d, 31                        // Rs
        mov edx, r12d
        shr edx, 10
        and edx, 31                         // Rt2

        test r12d, 0x01000000               // bit 24 == 1 => FEAT_LSUI excl/cas
        jnz .ls_lsui_excl_cas

        // CASP: bits[29:23]==0010000, bit21==1 (o2=0, o1=1), size in {0, 1} (bit31=0, bit30=sz: 0=W, 1=X)
        // Wait: CASP has bit31=0, bit30=sz, bits[29:23]=0010000, bit22=L, bit21=1, bit15=o0, Rt2=31
        test r12d, 0x00800000               // bit 23 = o2
        jnz .ls_ord_cas

        // o2 == 0: Exclusive (o1=0: single, o1=1 & bit31=1: pair, o1=1 & bit31=0: CASP!)
        test r9d, 1                         // o1
        jz .ls_excl_single
        test r12d, 0x80000000               // bit 31
        jz .ls_casp

        // Exclusive pair: LDXP/LDAXP (L=1) / STXP/STLXP (L=0)
        // size must be 2 (W) or 3 (X) (bit31=1 guaranteed)
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR | t.MA_EXCL
        mov eax, t.RC_W
        mov byte [rbx + t.A64Insn.mem_size], 8
        cmp r8d, 2
        je .ls_xp_sz
        mov eax, t.RC_X
        mov byte [rbx + t.A64Insn.mem_size], 16
    .ls_xp_sz:
        test r9d, 2                         // L
        jnz .ls_ldxp
        // STXP / STLXP Ws, Wt1, Wt2, [Xn]
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov ecx, tbl.MN_STXP
        test r10d, r10d
        jz .ls_stxp_m
        mov ecx, tbl.MN_STLXP
        or byte [rbx + t.A64Insn.mem_attr], t.MA_REL
    .ls_stxp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        mov eax, t.RC_W
        mov ecx, r11d                       // Rs
        call _add_reg
        pop rax
        push rax
        mov ecx, r12d
        and ecx, 31                         // Rt
        call _add_reg
        pop rax
        mov ecx, edx                        // Rt2
        call _add_reg
        jmp .ls_at_mem

    .ls_ldxp:
        // Arm ARM: Rs is ignored in LDXP/LDAXP
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov ecx, tbl.MN_LDXP
        test r10d, r10d
        jz .ls_ldxp_m
        mov ecx, tbl.MN_LDAXP
        or byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
    .ls_ldxp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, edx
        call _add_reg
        jmp .ls_at_mem

    .ls_casp:
        // CASP / CASPA / CASPAL / CASPL: Rt2 == 31, Rs even, Rt even
        cmp edx, 31
        jne .ls_unk
        test r11d, 1
        jnz .ls_unk
        test r12d, 1
        jnz .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_LSE
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR | t.MA_ATOMIC
        // L=bit22 (r9d>>1), o0=bit15 (r10d)
        mov eax, r9d
        and eax, 2                          // L<<1
        or eax, r10d                        // (L<<1)|o0 -> 0=casp, 1=caspl, 2=caspa, 3=caspal
        mov ecx, tbl.MN_CASP
        test eax, eax
        je .ls_casp_m
        mov ecx, tbl.MN_CASPL
        cmp eax, 1
        je .ls_casp_m
        mov ecx, tbl.MN_CASPA
        cmp eax, 2
        je .ls_casp_m
        mov ecx, tbl.MN_CASPAL
    .ls_casp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        mov byte [rbx + t.A64Insn.mem_size], 8
        test r8d, 1                         // bit30
        jz .ls_casp_rc
        mov eax, t.RC_X
        mov byte [rbx + t.A64Insn.mem_size], 16
    .ls_casp_rc:
        push rax
        mov ecx, r11d                       // Rs
        call _add_reg
        mov rax, qword [rsp]
        lea ecx, [r11d + 1]                 // Rs+1
        and ecx, 31
        call _add_reg
        mov rax, qword [rsp]
        mov ecx, r12d
        and ecx, 31                         // Rt
        call _add_reg
        pop rax
        mov ecx, r12d
        and ecx, 31
        add ecx, 1                          // Rt+1
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_excl_single:
        // Arm ARM: Rt2 is ignored in LDXR/LDAXR/STXR/STLXR
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_EXCL
        mov ecx, r8d
        mov eax, 1
        shl eax, cl
        mov byte [rbx + t.A64Insn.mem_size], al
        mov esi, t.RC_W
        cmp r8d, 3
        jne .ls_es_rc
        mov esi, t.RC_X
    .ls_es_rc:
        // sz_off: 0->1('b'), 1->2('h'), 2/3->0('')
        xor eax, eax
        test r8d, r8d
        jne .ls_es_s1
        mov eax, 1
        jmp .ls_es_sgo
    .ls_es_s1:
        cmp r8d, 1
        jne .ls_es_sgo
        mov eax, 2
    .ls_es_sgo:
        test r9d, 2                         // L
        jnz .ls_ldxr
        // STXR / STLXR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov ecx, tbl.MN_STXR
        test r10d, r10d
        jz .ls_stxr_m
        mov ecx, tbl.MN_STLXR
        or byte [rbx + t.A64Insn.mem_attr], t.MA_REL
    .ls_stxr_m:
        add ecx, eax
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        mov ecx, r11d                       // Ws
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        and ecx, 31                         // Rt
        call _add_reg
        jmp .ls_at_mem
    .ls_ldxr:
        // Arm ARM: Rs is ignored in LDXR/LDAXR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov ecx, tbl.MN_LDXR
        test r10d, r10d
        jz .ls_ldxr_m
        mov ecx, tbl.MN_LDAXR
        or byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
    .ls_ldxr_m:
        add ecx, eax
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_ord_cas:
        // o2 == 1:
        //   o1 == 1: CAS / CASA / CASAL / CASL (Rt2 == 31)
        //   o1 == 0: LDAR/STLR (o0=1), LDLAR/STLLR (o0=0) — Rs & Rt2 ignored per Arm ARM
        mov ecx, r8d
        mov eax, 1
        shl eax, cl
        mov byte [rbx + t.A64Insn.mem_size], al
        mov esi, t.RC_W
        cmp r8d, 3
        jne .ls_oc_rc
        mov esi, t.RC_X
    .ls_oc_rc:
        test r9d, 1                         // o1
        jnz .ls_cas_chk

        xor eax, eax
        test r8d, r8d
        jne .ls_oc_s1
        mov eax, 1
        jmp .ls_oc_sgo
    .ls_oc_s1:
        cmp r8d, 1
        jne .ls_oc_sgo
        mov eax, 2
    .ls_oc_sgo:
        test r9d, 2                         // L
        jnz .ls_ldar
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        or byte [rbx + t.A64Insn.mem_attr], t.MA_REL
        mov ecx, tbl.MN_STLLR
        test r10d, r10d
        jz .ls_stlr_m
        mov ecx, tbl.MN_STLR
    .ls_stlr_m:
        add ecx, eax
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_ldar:
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        or byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
        mov ecx, tbl.MN_LDLAR
        test r10d, r10d
        jz .ls_ldar_m
        mov ecx, tbl.MN_LDAR
    .ls_ldar_m:
        add ecx, eax
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_cas_chk:
        cmp edx, 31
        jne .ls_unk
    .ls_cas:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_LSE
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ATOMIC
        // L = (r9d>>1)&1, o0 = r10d -> 0=cas, 1=casl, 2=casa, 3=casal
        mov eax, r9d
        and eax, 2
        or eax, r10d
        // map to order 0=none, 1=a, 2=al, 3=l
        xor ecx, ecx
        test eax, eax
        je .ls_cas_oi
        mov ecx, 3
        cmp eax, 1
        je .ls_cas_oi
        mov ecx, 1
        cmp eax, 2
        je .ls_cas_oi
        mov ecx, 2
    .ls_cas_oi:
        xor eax, eax
        test r8d, r8d
        jne .ls_cas_s1
        mov eax, 1
        jmp .ls_cas_sgo
    .ls_cas_s1:
        cmp r8d, 1
        jne .ls_cas_sgo
        mov eax, 2
    .ls_cas_sgo:
        lea eax, [eax * 4 + ecx + tbl.MN_CAS]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, esi
        mov ecx, r11d
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    .ls_lsui_excl_cas:
        // FEAT_LSUI (bit24=1):
        //   o1 must be 0
        test r9d, 1
        jnz .ls_unk
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_LSUI >> 32
        test r9d, 4                         // o2 (bit23)
        jnz .ls_lsui_cas
        // o2=0: LDTXR/LDATXR/STTXR/STLTXR (size in {2, 3})
        cmp r8d, 2
        jb .ls_unk
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_EXCL | t.MA_UNPRIV
        mov esi, t.RC_W
        mov byte [rbx + t.A64Insn.mem_size], 4
        cmp r8d, 2
        je .ls_lsui_ex_sz
        mov esi, t.RC_X
        mov byte [rbx + t.A64Insn.mem_size], 8
    .ls_lsui_ex_sz:
        test r9d, 2                         // L
        jnz .ls_lsui_ldtxr
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov ecx, tbl.MN_STTXR
        test r10d, r10d
        jz .ls_lsui_st_m
        mov ecx, tbl.MN_STLTXR
        or byte [rbx + t.A64Insn.mem_attr], t.MA_REL
    .ls_lsui_st_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        mov ecx, r11d
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_lsui_ldtxr:
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov ecx, tbl.MN_LDTXR
        test r10d, r10d
        jz .ls_lsui_ld_m
        mov ecx, tbl.MN_LDATXR
        or byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
    .ls_lsui_ld_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_lsui_cas:
        // o2=1, o1=0: size==3 -> CAST*, size==1 -> CASPT* (Rs even, Rt even)
        cmp r8d, 1
        je .ls_lsui_caspt
        cmp r8d, 3
        jne .ls_unk
        mov byte [rbx + t.A64Insn.mem_size], 8
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ATOMIC | t.MA_UNPRIV
        mov eax, r9d
        and eax, 2                          // L<<1
        or eax, r10d                        // (L<<1)|o0 -> 0=cast,1=caslt,2=casat,3=casalt
        mov ecx, tbl.MN_CAST
        test eax, eax
        je .ls_lsui_cm
        mov ecx, tbl.MN_CASLT
        cmp eax, 1
        je .ls_lsui_cm
        mov ecx, tbl.MN_CASAT
        cmp eax, 2
        je .ls_lsui_cm
        mov ecx, tbl.MN_CASALT
    .ls_lsui_cm:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r11d
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem
    .ls_lsui_caspt:
        test r11d, 1
        jnz .ls_unk
        test r12d, 1
        jnz .ls_unk
        mov byte [rbx + t.A64Insn.mem_size], 16
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR | t.MA_ATOMIC | t.MA_UNPRIV
        mov eax, r9d
        and eax, 2
        or eax, r10d
        mov ecx, tbl.MN_CASPT
        test eax, eax
        je .ls_lsui_cpm
        mov ecx, tbl.MN_CASPLT
        cmp eax, 1
        je .ls_lsui_cpm
        mov ecx, tbl.MN_CASPAT
        cmp eax, 2
        je .ls_lsui_cpm
        mov ecx, tbl.MN_CASPALT
    .ls_lsui_cpm:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r11d
        call _add_reg
        mov eax, t.RC_X
        lea ecx, [r11d + 1]
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        add ecx, 1
        and ecx, 31
        call _add_reg
        jmp .ls_at_mem

    // ---- AdvSIMD Load/Store Multiple (bit24=0) & Single (bit24=1) Structures ----
    .ls_simd_struct:
        // Check FEAT_RCPC3 LDAP1 / STL1: (word & 0xBFBFCC00) == 0x0D018400
        mov eax, r12d
        and eax, 0xBFBFCC00
        cmp eax, 0x0D018400
        jne .ls_simd_std
        // bits[20:16] must be 00001 (already checked bit16=1 in mask? Wait: check bits[20:16]==1, bits[15:10]==100001 -> 0x0D018400!)
        mov eax, r12d
        and eax, 0xBFBFFC00
        cmp eax, 0x0D018400
        jne .ls_simd_std
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_RCPC3 >> 32
        mov byte [rbx + t.A64Insn.mem_size], 8
        mov ecx, tbl.MN_STL1
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_REL
        test r12d, 0x00400000               // L
        jz .ls_rcpc3_v1_m
        mov ecx, tbl.MN_LDAP1
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ACQ
    .ls_rcpc3_v1_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov byte [rdi + t.A64Operand.lane], 1
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_EL
        mov eax, r12d
        shr eax, 30
        and eax, 1
        mov qword [rdi + t.A64Operand.aux], rax
        jmp .ls_at_mem
    .ls_simd_std:
        // bit 31 must be 0
        test r12d, 0x80000000
        jnz .ls_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_ASIMD
        mov r8d, r12d
        shr r8d, 30
        and r8d, 1                          // Q
        mov r9d, r12d
        shr r9d, 22
        and r9d, 1                          // L (0=st, 1=ld)
        mov r10d, r12d
        shr r10d, 23
        and r10d, 1                         // post_idx (bit23)
        test r12d, 0x01000000               // bit 24: 0=multi, 1=single
        jnz .ls_simd_single

        // Multi-structure: bit21 must be 0; if post_idx==0, Rm(bits20:16) must be 0
        test r12d, 0x00200000
        jnz .ls_unk
        test r10d, r10d
        jnz .ls_sm_ok
        test r12d, 0x001F0000
        jnz .ls_unk
    .ls_sm_ok:
        mov r11d, r12d
        shr r11d, 12
        and r11d, 15                        // opcode
        mov edx, r12d
        shr edx, 10
        and edx, 3                          // size (0=B,1=H,2=S,3=D)
        // Map opcode -> (nregs, mnem_off 0..3 for ld1..ld4)
        // 0: ld4(4), 2: ld1(4), 4: ld3(3), 6: ld1(3), 7: ld1(1), 8: ld2(2), 10: ld1(2)
        xor ecx, ecx                          // nregs
        xor esi, esi                          // struct_n (0..3)
        cmp r11d, 7
        jne .ls_sm_o2
        mov ecx, 1
        xor esi, esi
        jmp .ls_sm_arr
    .ls_sm_o2:
        cmp r11d, 10
        jne .ls_sm_o3
        mov ecx, 2
        xor esi, esi
        jmp .ls_sm_arr
    .ls_sm_o3:
        cmp r11d, 6
        jne .ls_sm_o4
        mov ecx, 3
        xor esi, esi
        jmp .ls_sm_arr
    .ls_sm_o4:
        cmp r11d, 2
        jne .ls_sm_o5
        mov ecx, 4
        xor esi, esi
        jmp .ls_sm_arr
    .ls_sm_o5:
        cmp r11d, 8
        jne .ls_sm_o6
        mov ecx, 2
        mov esi, 1
        jmp .ls_sm_arr
    .ls_sm_o6:
        cmp r11d, 4
        jne .ls_sm_o7
        mov ecx, 3
        mov esi, 2
        jmp .ls_sm_arr
    .ls_sm_o7:
        test r11d, r11d
        jne .ls_unk
        mov ecx, 4
        mov esi, 3
    .ls_sm_arr:
        // size==3 && Q==0 only valid for LD1/ST1 (esi==0)
        cmp edx, 3
        jne .ls_sm_arr_ok
        test r8d, r8d
        jnz .ls_sm_arr_ok
        test esi, esi
        jnz .ls_unk
    .ls_sm_arr_ok:
        // arr = size*2 + Q + 1 (ARR_8B=1..ARR_2D=8)
        lea eax, [edx * 2 + r8d + 1]
        // mnemonic
        add esi, tbl.MN_ST1
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        test r9d, r9d
        jz .ls_sm_mn
        add esi, tbl.MN_LD1 - tbl.MN_ST1
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
    .ls_sm_mn:
        mov word [rbx + t.A64Insn.mnemonic], si
        // mem_size = nregs * (Q ? 16 : 8)
        mov esi, ecx
        shl esi, 3
        test r8d, r8d
        jz .ls_sm_ms
        shl esi, 1
    .ls_sm_ms:
        mov byte [rbx + t.A64Insn.mem_size], sil
        push rsi                            // post imm size
        push rcx                            // nregs
        push rax                            // arr
        call _add_op
        pop rax
        pop rcx
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov edx, r12d
        and edx, 31
        mov byte [rdi + t.A64Operand.reg_id], dl
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], cl
        pop r11                             // post imm size

        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        test r10d, r10d
        jz .ls_sm_npost
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_POST
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // Rm
        cmp eax, 31
        je .ls_sm_pimm
        mov byte [rdi + t.A64Operand.mem_index], al
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_POST_REG
        xor eax, eax
        ret
    .ls_sm_pimm:
        mov qword [rdi + t.A64Operand.imm], r11
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX
        xor eax, eax
        ret
    .ls_sm_npost:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        xor eax, eax
        ret

    .ls_simd_single:
        // Single-element structure: ld1..ld4 / st1..st4 / ld1r..ld4r
        test r10d, r10d
        jnz .ls_ss_ok
        test r12d, 0x001F0000
        jnz .ls_unk
    .ls_ss_ok:
        // R = bit21, opcode = bits[15:13], S = bit12, size = bits[11:10]
        mov r11d, r12d
        shr r11d, 13
        and r11d, 7                         // opcode (0..7)
        mov ecx, r12d
        shr ecx, 21
        and ecx, 1                          // R (0 -> 1 or 3 regs, 1 -> 2 or 4 regs)
        mov edx, r12d
        shr edx, 10
        and edx, 3                          // size
        mov esi, r12d
        shr esi, 12
        and esi, 1                          // S

        // Check replicate (LD1R..LD4R): L==1, opcode in {6,7}, S==0
        cmp r11d, 6
        jb .ls_ss_lane
        test r9d, r9d
        jz .ls_unk                          // no STnR
        test esi, esi
        jnz .ls_unk
        // nregs = (opcode==6 ? 1 : 3) + R  (1..4)
        mov eax, 1
        cmp r11d, 6
        je .ls_ssr_nr
        mov eax, 3
    .ls_ssr_nr:
        add eax, ecx                        // nregs 1..4
        // mnem = MN_LD1R + (nregs - 1)
        lea esi, [eax - 1 + tbl.MN_LD1R]
        mov word [rbx + t.A64Insn.mnemonic], si
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        // mem_size = nregs << size
        mov esi, eax
        push rcx
        mov ecx, edx
        shl esi, cl
        pop rcx
        mov byte [rbx + t.A64Insn.mem_size], sil
        // arr = size*2 + Q + 1
        lea edx, [edx * 2 + r8d + 1]
        push rsi                            // post_imm
        push rax                            // nregs
        push rdx                            // arr
        call _add_op
        pop rdx
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov ecx, r12d
        and ecx, 31
        mov byte [rdi + t.A64Operand.reg_id], cl
        mov byte [rdi + t.A64Operand.arr], dl
        mov byte [rdi + t.A64Operand.lane], al
        pop r11                             // post_imm
        jmp .ls_sm_mem_emit

    .ls_ss_lane:
        // Element size from opcode[2:1] (0=8b, 1=16b, 2=32/64b)
        // nregs = ((opcode & 1) ? 3 : 1) + R (1..4)
        mov eax, r11d
        and eax, 1
        lea eax, [eax * 2 + ecx + 1]        // nregs 1..4
        mov ecx, r11d
        shr ecx, 1                          // op_hi: 0=B, 1=H, 2=S/D
        test ecx, ecx
        je .ls_ssl_b
        cmp ecx, 1
        je .ls_ssl_h
        // op_hi == 2: size[0]==0 -> S (if size==0), D (if size==1)
        test edx, 2
        jnz .ls_unk
        test edx, 1
        jnz .ls_ssl_d
        // S (32-bit): lane = (Q<<1) | S
        mov edx, t.ARR_S
        lea ecx, [r8d * 2 + esi]            // lane 0..3
        mov esi, 2                          // elem_shift = 2 (4B)
        jmp .ls_ssl_emit
    .ls_ssl_d:
        // D (64-bit): S must be 0, lane = Q
        test esi, esi
        jnz .ls_unk
        mov edx, t.ARR_D
        mov ecx, r8d                        // lane 0..1
        mov esi, 3                          // elem_shift = 3 (8B)
        jmp .ls_ssl_emit
    .ls_ssl_h:
        // H (16-bit): size[0] must be 0, lane = (Q<<2) | (S<<1) | (size>>1)
        test edx, 1
        jnz .ls_unk
        shr edx, 1
        lea ecx, [r8d * 2 + esi]
        lea ecx, [ecx * 2 + edx]            // lane 0..7
        mov edx, t.ARR_H
        mov esi, 1                          // elem_shift = 1 (2B)
        jmp .ls_ssl_emit
    .ls_ssl_b:
        // B (8-bit): lane = (Q<<3) | (S<<2) | size
        lea ecx, [r8d * 2 + esi]
        lea ecx, [ecx * 4 + edx]            // lane 0..15
        mov edx, t.ARR_B
        xor esi, esi                        // elem_shift = 0 (1B)
    .ls_ssl_emit:
        // mnem = (L ? MN_LD1 : MN_ST1) + (nregs - 1)
        push rcx                            // lane
        mov ecx, tbl.MN_ST1
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        test r9d, r9d
        jz .ls_ssl_mn
        mov ecx, tbl.MN_LD1
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
    .ls_ssl_mn:
        lea ecx, [ecx + eax - 1]
        mov word [rbx + t.A64Insn.mnemonic], cx
        // post_imm = nregs << elem_shift
        mov r11d, eax
        mov ecx, esi
        shl r11d, cl
        mov byte [rbx + t.A64Insn.mem_size], r11b
        pop rcx                             // lane
        push r11                            // post_imm
        push rcx                            // lane
        push rax                            // nregs
        push rdx                            // arr
        call _add_op
        pop rdx
        pop rax
        pop rcx
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov esi, r12d
        and esi, 31
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], dl
        mov byte [rdi + t.A64Operand.lane], al
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_EL
        mov qword [rdi + t.A64Operand.aux], rcx
        pop r11                             // post_imm

    .ls_sm_mem_emit:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        test r10d, r10d
        jz .ls_sm_npost
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_POST
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .ls_sm_pimm
        mov byte [rdi + t.A64Operand.mem_index], al
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_POST_REG
        xor eax, eax
        ret

    .ls_ok:
        xor eax, eax
        ret
    .ls_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_fp_scalar (bit28==1, bit30==0): Scalar Floating-Point
    // =========================================================================
    _dec_fp_scalar:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_FP
        // ftype = bits[23:22]: 0=S, 1=D, 2=special(fcvt/fmov64top), 3=H(FP16)
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // ftype
        mov r9d, r12d
        shr r9d, 31                         // sf (bit31)
        // Map ftype -> rc (r10d): 0->RC_S(7), 1->RC_D(8), 3->RC_H(6), 2->0
        xor r10d, r10d
        test r8d, r8d
        jnz .fp_ft1
        mov r10d, t.RC_S
        jmp .fp_ft_ok
    .fp_ft1:
        cmp r8d, 1
        jne .fp_ft3
        mov r10d, t.RC_D
        jmp .fp_ft_ok
    .fp_ft3:
        cmp r8d, 3
        jne .fp_ft_ok
        mov r10d, t.RC_H
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
    .fp_ft_ok:
        // bit 29 must be 0
        test r12d, 0x20000000
        jnz .fp_unk
        // bit 24 == 1 => FP 3-source (FMADD/FMSUB/FNMADD/FNMSUB)
        test r12d, 0x01000000
        jnz .fp_3src

        // bit 24 == 0: bit 21 == 0 => FP <-> Fixed-point
        test r12d, 0x00200000
        jz .fp_fixed

        // bit 21 == 1: dispatch on bits[15:10]
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F                       // bits[15:10]
        test eax, eax
        jz .fp_int                          // 000000: FP <-> Integer
        test r9d, r9d
        jnz .fp_unk                         // remaining require sf==0
        mov ecx, eax
        and ecx, 0x1F
        cmp ecx, 0x10
        je .fp_1src                         // x10000: FP 1-source
        test eax, 3
        jz .fp_cmp_or_imm                   // xx00: compare (001000) or imm (xxx100)
        mov ecx, eax
        and ecx, 3
        cmp ecx, 1
        je .fp_ccmp                         // xxxx01: FP cond compare
        cmp ecx, 2
        je .fp_2src                         // xxxx10: FP 2-source
        jmp .fp_csel                        // xxxx11: FP cond select

    // ---- FP 3-source ----
    .fp_3src:
        test r9d, r9d
        jnz .fp_unk
        test r10d, r10d
        jz .fp_unk
        mov eax, r12d
        shr eax, 21
        and eax, 1                          // o1
        mov ecx, r12d
        shr ecx, 15
        and ecx, 1                          // o0
        lea eax, [eax * 2 + ecx + tbl.MN_FMADD]
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 10
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- FP <-> Fixed-point ----
    .fp_fixed:
        test r10d, r10d
        jz .fp_unk
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F                       // scale
        test r9d, r9d
        jnz .fp_fx_sc_ok
        cmp eax, 32
        jb .fp_unk                          // sf==0 requires scale[5]==1
    .fp_fx_sc_ok:
        mov edx, 64
        sub edx, eax                        // fbits = 64 - scale
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // rmode:opcode = bits[20:16]
        mov esi, t.RC_W
        test r9d, r9d
        jz .fp_fx_gp
        mov esi, t.RC_X
    .fp_fx_gp:
        cmp eax, 2                          // rmode=0, opcode=2: SCVTF Fd, Rn, #fbits
        je .fp_fx_scvtf
        cmp eax, 3                          // rmode=0, opcode=3: UCVTF
        je .fp_fx_ucvtf
        cmp eax, 24                         // rmode=3, opcode=0: FCVTZS Rd, Fn, #fbits
        je .fp_fx_fcvtzs
        cmp eax, 25                         // rmode=3, opcode=1: FCVTZU
        je .fp_fx_fcvtzu
        jmp .fp_unk
    .fp_fx_scvtf:
        mov ecx, tbl.MN_SCVTF
        jmp .fp_fx_i2f
    .fp_fx_ucvtf:
        mov ecx, tbl.MN_UCVTF
    .fp_fx_i2f:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret
    .fp_fx_fcvtzs:
        mov ecx, tbl.MN_FCVTZS
        jmp .fp_fx_f2i
    .fp_fx_fcvtzu:
        mov ecx, tbl.MN_FCVTZU
    .fp_fx_f2i:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    // ---- FP <-> Integer ----
    .fp_int:
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // rmode(20:19):opcode(18:16)
        mov esi, t.RC_W
        test r9d, r9d
        jz .fp_int_gp
        mov esi, t.RC_X
    .fp_int_gp:
        // Special FMOV top-half 64-bit: ftype==2, sf==1, rmode==1, opcode in {6,7}
        cmp r8d, 2
        jne .fp_int_norm
        test r9d, r9d
        jz .fp_unk
        cmp eax, 14                         // (1,6): fmov Xd, Vn.d[1]
        je .fp_fmov_top_to_gp
        cmp eax, 15                         // (1,7): fmov Vd.d[1], Xn
        je .fp_fmov_gp_to_top
        jmp .fp_unk
    .fp_fmov_top_to_gp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_D
        mov edx, 1
        call _add_vreg
        xor eax, eax
        ret
    .fp_fmov_gp_to_top:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_D
        mov edx, 1
        call _add_vreg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .fp_int_norm:
        test r10d, r10d
        jz .fp_unk
        // FJCVTZS: sf=0, ftype=1, rmode=3, opcode=6 (eax==30)
        cmp eax, 30
        jne .fp_int_not_js
        test r9d, r9d
        jnz .fp_unk
        cmp r8d, 1
        jne .fp_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_JSCVT
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FJCVTZS
        mov eax, t.RC_W
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_D
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .fp_int_not_js:
        // FMOV GP <-> FP: rmode==0, opcode==6 (F->R) or 7 (R->F)
        cmp eax, 6
        je .fp_fmov_f2r
        cmp eax, 7
        je .fp_fmov_r2f
        // SCVTF(2) / UCVTF(3): R -> F
        cmp eax, 2
        je .fp_int_scvtf
        cmp eax, 3
        je .fp_int_ucvtf
        // FCVT* (F -> R): (0,0)=ns,(0,1)=nu,(0,4)=as,(0,5)=au,(1,0)=ps,(1,1)=pu,(2,0)=ms,(2,1)=mu,(3,0)=zs,(3,1)=zu
        mov ecx, tbl.MN_FCVTNS
        test eax, eax
        jz .fp_int_f2r
        mov ecx, tbl.MN_FCVTNU
        cmp eax, 1
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTAS
        cmp eax, 4
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTAU
        cmp eax, 5
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTPS
        cmp eax, 8
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTPU
        cmp eax, 9
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTMS
        cmp eax, 16
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTMU
        cmp eax, 17
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTZS
        cmp eax, 24
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTZU
        cmp eax, 25
        je .fp_int_f2r
        // FEAT_FPRCVT (FP-register integer converts, valid iff sf != ftype)
        cmp r9d, r8d
        je .fp_unk
        mov esi, t.RC_S
        test r9d, r9d
        jz .fp_rcvt_sz
        mov esi, t.RC_D
    .fp_rcvt_sz:
        mov ecx, tbl.MN_FCVTNS
        cmp eax, 10
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTNU
        cmp eax, 11
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTPS
        cmp eax, 18
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTPU
        cmp eax, 19
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTMS
        cmp eax, 20
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTMU
        cmp eax, 21
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTZS
        cmp eax, 22
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTZU
        cmp eax, 23
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTAS
        cmp eax, 26
        je .fp_int_f2r
        mov ecx, tbl.MN_FCVTAU
        cmp eax, 27
        je .fp_int_f2r
        cmp eax, 28
        je .fp_int_scvtf
        cmp eax, 29
        je .fp_int_ucvtf
        jmp .fp_unk

    .fp_fmov_f2r:
        // Validate sf matches ftype (S->W, D->X, H->W/X)
        test r8d, r8d
        jne .fp_fm_f2r_1
        test r9d, r9d
        jnz .fp_unk
        jmp .fp_fm_f2r_ok
    .fp_fm_f2r_1:
        cmp r8d, 1
        jne .fp_fm_f2r_ok
        test r9d, r9d
        jz .fp_unk
    .fp_fm_f2r_ok:
        mov ecx, tbl.MN_FMOV
    .fp_int_f2r:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .fp_fmov_r2f:
        test r8d, r8d
        jne .fp_fm_r2f_1
        test r9d, r9d
        jnz .fp_unk
        jmp .fp_fm_r2f_ok
    .fp_fm_r2f_1:
        cmp r8d, 1
        jne .fp_fm_r2f_ok
        test r9d, r9d
        jz .fp_unk
    .fp_fm_r2f_ok:
        mov ecx, tbl.MN_FMOV
        jmp .fp_int_r2f
    .fp_int_scvtf:
        mov ecx, tbl.MN_SCVTF
        jmp .fp_int_r2f
    .fp_int_ucvtf:
        mov ecx, tbl.MN_UCVTF
    .fp_int_r2f:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, esi
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- FP 1-source ----
    .fp_1src:
        mov eax, r12d
        shr eax, 15
        and eax, 0x3F                       // opcode
        // Check BFCVT: ftype==1 (0x1E634000), opcode==6 -> bfcvt Hd, Sn
        cmp eax, 6
        jne .fp_1s_nbf
        cmp r8d, 1
        jne .fp_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_BF16
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFCVT
        mov eax, t.RC_H
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_S
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .fp_1s_nbf:
        test r10d, r10d
        jz .fp_unk
        // FCVT: opcode 4 (to S), 5 (to D), 7 (to H) — dst type != src ftype
        cmp eax, 4
        je .fp_fcvt_s
        cmp eax, 5
        je .fp_fcvt_d
        cmp eax, 7
        je .fp_fcvt_h
        // 0..3: fmov, fabs, fneg, fsqrt
        cmp eax, 3
        ja .fp_1s_rint
        lea ecx, [eax + tbl.MN_FMOV]
        jmp .fp_1s_emit
    .fp_1s_rint:
        // 8..12: frintn, frintp, frintm, frintz, frinta; 14: frintx; 15: frinti
        cmp eax, 8
        jb .fp_unk
        cmp eax, 12
        ja .fp_1s_r14
        lea ecx, [eax - 8 + tbl.MN_FRINTN]
        jmp .fp_1s_emit
    .fp_1s_r14:
        cmp eax, 14
        jne .fp_1s_r15
        mov ecx, tbl.MN_FRINTX
        jmp .fp_1s_emit
    .fp_1s_r15:
        cmp eax, 15
        jne .fp_1s_r32
        mov ecx, tbl.MN_FRINTI
        jmp .fp_1s_emit
    .fp_1s_r32:
        // 16..19: frint32z, frint32x, frint64z, frint64x (ftype 0 or 1)
        cmp eax, 16
        jb .fp_unk
        cmp eax, 19
        ja .fp_unk
        cmp r8d, 1
        ja .fp_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_FRINTTS
        lea ecx, [eax - 16 + tbl.MN_FRINT32Z]
    .fp_1s_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .fp_fcvt_s:
        test r8d, r8d
        jz .fp_unk
        mov edx, t.RC_S
        jmp .fp_fcvt_emit
    .fp_fcvt_d:
        cmp r8d, 1
        je .fp_unk
        mov edx, t.RC_D
        jmp .fp_fcvt_emit
    .fp_fcvt_h:
        cmp r8d, 3
        je .fp_unk
        mov edx, t.RC_H
    .fp_fcvt_emit:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVT
        mov eax, edx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- FP Compare (bits[15:10]==001000) or FP Imm (bits[12:10]==100) ----
    .fp_cmp_or_imm:
        test r10d, r10d
        jz .fp_unk
        test eax, 4                         // bit 12
        jnz .fp_imm
        cmp eax, 8
        jne .fp_unk
        // bits[2:0] must be 000
        test r12d, 7
        jnz .fp_unk
        mov edx, r12d
        shr edx, 3
        and edx, 3                          // opc: bit1=E, bit0=zero
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_FCMP
        test edx, 2
        jz .fp_cmp_m
        mov ecx, tbl.MN_FCMPE
    .fp_cmp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        test edx, 1
        jnz .fp_cmp_z
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .fp_cmp_z:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov word [rdi + t.A64Operand.flags], t.OPF_FP_ZERO
        xor eax, eax
        ret

    .fp_imm:
        // bits[9:5] must be 00000
        test r12d, 0x3E0
        jnz .fp_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov eax, r12d
        shr eax, 13
        and eax, 0xFF
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    // ---- FP Conditional Compare ----
    .fp_ccmp:
        test r10d, r10d
        jz .fp_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_READS_FLAGS | t.IF_SETS_FLAGS
        mov ecx, tbl.MN_FCCMP
        test r12d, 0x10
        jz .fp_ccmp_m
        mov ecx, tbl.MN_FCCMPE
    .fp_ccmp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, r12d
        and eax, 15
        mov ecx, t.OPF_HEX
        call _add_imm
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_COND
        mov eax, r12d
        shr eax, 12
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rbx + t.A64Insn.cc], al
        xor eax, eax
        ret

    // ---- FP 2-source ----
    .fp_2src:
        test r10d, r10d
        jz .fp_unk
        shr eax, 2                          // opcode = bits[15:12]
        cmp eax, 8
        ja .fp_unk
        lea ecx, [eax + tbl.MN_FMUL]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- FP Conditional Select ----
    .fp_csel:
        test r10d, r10d
        jz .fp_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_READS_FLAGS
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCSEL
        mov eax, r10d
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_COND
        mov eax, r12d
        shr eax, 12
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rbx + t.A64Insn.cc], al
        xor eax, eax
        ret

    .fp_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_crypto: AES, SHA1, SHA256, SHA512, SHA3, SM3, SM4
    // Called for 0xCE...... (SHA512/SHA3/SM3/SM4), 0x4E284800.. (AES), 0x5E00.. (SHA1/256)
    // =========================================================================
    _dec_crypto:
        mov eax, r12d
        shr eax, 24
        cmp eax, 0xCE
        je .cr_ce
        cmp eax, 0x4E
        je .cr_aes
        cmp eax, 0x5E
        je .cr_sha12
        jmp .cr_unk

    // ---- Crypto AES: 0x4E284800..0x4E287800 ----
    .cr_aes:
        mov eax, r12d
        and eax, 0xFFFF0C00
        cmp eax, 0x4E280800
        jne .cr_unk
        mov eax, r12d
        shr eax, 12
        and eax, 15                         // 4=aese, 5=aesd, 6=aesmc, 7=aesimc
        cmp eax, 4
        jb .cr_unk
        cmp eax, 7
        ja .cr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_AES
        lea ecx, [eax - 4 + tbl.MN_AESE]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    // ---- Crypto SHA1 / SHA256 (0x5E......) ----
    .cr_sha12:
        // 2-reg: 0x5E280800 (sha1h), 0x5E281800 (sha1su1), 0x5E282800 (sha256su0)
        mov eax, r12d
        and eax, 0xFFFF0C00
        cmp eax, 0x5E280800
        jne .cr_sha12_3
        mov eax, r12d
        shr eax, 12
        and eax, 15
        test eax, eax
        jz .cr_sha1h
        cmp eax, 1
        je .cr_sha1su1
        cmp eax, 2
        je .cr_sha256su0
        jmp .cr_unk
    .cr_sha1h:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA1
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SHA1H
        mov eax, t.RC_S
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_S
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .cr_sha1su1:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA1
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SHA1SU1
        jmp .cr_2v4s
    .cr_sha256su0:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA2
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SHA256SU0
    .cr_2v4s:
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .cr_sha12_3:
        // 3-reg: (word & 0xFFE08C00) == 0x5E000000
        mov eax, r12d
        and eax, 0xFFE08C00
        cmp eax, 0x5E000000
        jne .cr_unk
        mov eax, r12d
        shr eax, 12
        and eax, 7                          // opcode 0..6
        cmp eax, 6
        ja .cr_unk
        cmp eax, 3
        je .cr_sha1su0
        cmp eax, 6
        je .cr_sha256su1
        cmp eax, 4
        jae .cr_sha256h
        // 0=sha1c, 1=sha1p, 2=sha1m: Qd, Sn, Vm.4s
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA1
        lea ecx, [eax + tbl.MN_SHA1C]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_Q
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_S
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .cr_sha256h:
        // 4=sha256h, 5=sha256h2: Qd, Qn, Vm.4s
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA2
        lea ecx, [eax - 4 + tbl.MN_SHA256H]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_Q
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_Q
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .cr_sha1su0:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA1
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SHA1SU0
        jmp .cr_3v4s
    .cr_sha256su1:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA2
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SHA256SU1
    .cr_3v4s:
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    // ---- Crypto 0xCE...... (SHA3 / SHA512 / SM3 / SM4) ----
    .cr_ce:
        mov eax, r12d
        shr eax, 21
        and eax, 7                          // bits[23:21]
        test eax, eax
        jz .cr_eor3
        cmp eax, 1
        je .cr_bcax
        cmp eax, 2
        je .cr_sm3ss1_tt
        cmp eax, 4
        je .cr_xar
        cmp eax, 3
        je .cr_sha512_3
        cmp eax, 6
        je .cr_sha512_2
        jmp .cr_unk

    .cr_eor3:
        test r12d, 0x8000
        jnz .cr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA3
        mov ecx, tbl.MN_EOR3
        jmp .cr_eb_m
    .cr_bcax:
        test r12d, 0x8000
        jnz .cr_unk
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA3
        mov ecx, tbl.MN_BCAX
    .cr_eb_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 10
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .cr_sm3ss1_tt:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SM3
        test r12d, 0x8000
        jnz .cr_sm3tt
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SM3SS1
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 10
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .cr_sm3tt:
        // bits[11:10]=opcode: 0=sm3tt1a, 1=sm3tt1b, 2=sm3tt2a, 3=sm3tt2b; imm2=bits[13:12]; bit14==0
        test r12d, 0x4000
        jnz .cr_unk
        mov eax, r12d
        shr eax, 10
        and eax, 3
        lea ecx, [eax + tbl.MN_SM3TT1A]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_S
        mov edx, r12d
        shr edx, 12
        and edx, 3
        call _add_vreg
        xor eax, eax
        ret

    .cr_xar:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA3
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_XAR
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .cr_sha512_3:
        // bits[31:21]==0x673 (0xCE60....): bit15==1, bits[13:12]==00
        // op = (bit14<<2) | bits[11:10]:
        //   0=sha512h, 1=sha512h2, 2=sha512su1, 3=rax1, 4=sm3partw1, 5=sm3partw2, 6=sm4ekey
        mov eax, r12d
        and eax, 0x0000B000
        cmp eax, 0x00008000
        jne .cr_unk
        mov eax, r12d
        shr eax, 10
        and eax, 3
        test r12d, 0x4000
        jz .cr_s512_op
        or eax, 4
    .cr_s512_op:
        cmp eax, 6
        ja .cr_unk
        cmp eax, 2
        jb .cr_s512h
        cmp eax, 3
        jbe .cr_s512_v2d
        cmp eax, 6
        je .cr_sm4ekey
        // 4=sm3partw1, 5=sm3partw2
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SM3
        lea ecx, [eax - 4 + tbl.MN_SM3PARTW1]
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .cr_3v4s
    .cr_sm4ekey:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SM4
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SM4EKEY
        jmp .cr_3v4s
    .cr_s512h:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA2
        lea ecx, [eax + tbl.MN_SHA512H]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_Q
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_Q
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .cr_s512_v2d:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA2
        mov ecx, tbl.MN_SHA512SU1
        cmp eax, 2
        je .cr_s512_v2d_m
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA3
        mov ecx, tbl.MN_RAX1
    .cr_s512_v2d_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .cr_sha512_2:
        // 0xCEC08000 (sha512su0) / 0xCEC08400 (sm4e)
        mov eax, r12d
        and eax, 0xFFFFFC00
        cmp eax, 0xCEC08000
        je .cr_sha512su0
        cmp eax, 0xCEC08400
        je .cr_sm4e
        jmp .cr_unk
    .cr_sha512su0:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SHA2
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SHA512SU0
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .cr_sm4e:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SM4
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SM4E
        jmp .cr_2v4s

    .cr_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_simd_vec (bit28==0, bit31==0): Vector Advanced SIMD
    // =========================================================================
    _dec_simd_vec:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_ASIMD
        mov r8d, r12d
        shr r8d, 30
        and r8d, 1                          // Q
        mov r9d, r12d
        shr r9d, 29
        and r9d, 1                          // U
        mov r10d, r12d
        shr r10d, 22
        and r10d, 3                         // size (bits[23:22])

        // Check Crypto AES first: Q=1, U=0, bits[23:16]=0x28, bits[11:10]=10
        mov eax, r12d
        and eax, 0xFFFF0C00
        cmp eax, 0x4E280800
        je .sv_aes_fwd

        // bit 24 splits:
        //   0: Copy / Table / Permute / Extract / 3-same / 3-same-extra / 3-same-fp16 / 3-diff / 2-misc / Across
        //   1: Modified-imm / Shift-imm / Indexed-element
        test r12d, 0x01000000
        jnz .sv_b24_1

        // ---- bit 24 == 0 ----
        test r12d, 0x00200000               // bit 21
        jz .sv_b21_0

        // bit 21 == 1:
        //   bit 10 == 1 => Three-Same
        //   bits[11:10] == 00 => Three-Different
        //   bits[11:10] == 01 => Copy (size==00, bit15==0)
        //   bits[11:10] == 10 => Two-Reg Misc (bits[20:17]==1000) or Across Lanes (bits[20:17]==1100)
        test r12d, 0x400                    // bit 10
        jnz .sv_b10_1
        test r12d, 0x800                    // bit 11
        jz .sv_3diff
        // bits[11:10] == 10: check bits[20:17]
        mov eax, r12d
        shr eax, 17
        and eax, 15
        test eax, eax
        jz .sv_2misc
        cmp eax, 8
        je .sv_across
        cmp eax, 12
        je .sv_2misc_fp16
        jmp .sv_unk

    .sv_b10_1:
        jmp .sv_3same

    .sv_aes_fwd:
        call _dec_crypto
        ret

    // ---- AdvSIMD Three-Same ----
    .sv_3same:
        mov r11d, r12d
        shr r11d, 11
        and r11d, 31                        // opcode (0..31)
        // Logical ops: opcode == 3 -> (U<<2)|size: 0=and,1=bic,2=orr(mov),3=orn,4=eor,5=bsl,6=bit,7=bif
        cmp r11d, 3
        je .sv_3s_log
        // FP ops: opcode >= 24
        cmp r11d, 24
        jae .sv_3s_fp

        // Integer 3-same: look up tbl_s3s_u0 / tbl_s3s_u1
        lea rax, [rel tbl.tbl_s3s_u0]
        test r9d, r9d
        jz .sv_3si_tbl
        lea rax, [rel tbl.tbl_s3s_u1]
    .sv_3si_tbl:
        movzx ecx, word [rax + r11 * 2]
        test ecx, ecx
        jz .sv_unk
        // Check size==3 validity:
        // Only sqadd(1), sqsub(5), cmgt(6), cmge(7), sshl(8), sqshl(9), srshl(10), sqrshl(11),
        // add(16), cmtst(17), addp(23) (and U=1 counterparts) allow size==3 (and require Q==1!)
        cmp r10d, 3
        jne .sv_3si_sz_ok
        test r8d, r8d
        jz .sv_unk                          // 1D invalid for vector 3-same
        // Only ops 1,5,6,7,8,9,10,11,16,17 (and 23 when U=0) allow size==3 (2d)
        cmp r11d, 1
        je .sv_3si_sz_ok
        cmp r11d, 5
        jb .sv_unk
        cmp r11d, 11
        jbe .sv_3si_sz_ok
        cmp r11d, 16
        je .sv_3si_sz_ok
        cmp r11d, 17
        je .sv_3si_sz_ok
        cmp r11d, 23
        jne .sv_unk
        test r9d, r9d
        jnz .sv_unk
    .sv_3si_sz_ok:
        // sqdmulh/sqrdmulh (op=22) require size in {1, 2}
        cmp r11d, 22
        jne .sv_3si_chk_pmul
        test r10d, r10d
        jz .sv_unk
        cmp r10d, 3
        je .sv_unk
    .sv_3si_chk_pmul:
        cmp r11d, 19
        jne .sv_3si_emit
        test r9d, r9d
        jz .sv_3si_emit
        test r10d, r10d
        jnz .sv_unk                         // pmul requires size==0
    .sv_3si_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r10d * 2 + r8d + 1]       // arr = size*2 + Q + 1
        jmp .sv_emit_3v

    .sv_3s_log:
        // Logical 3-same: arr is 8b (Q=0) or 16b (Q=1)
        lea edx, [r8d + t.ARR_8B]
        lea eax, [r9d * 4 + r10d]           // 0..7
        // Check MOV alias: ORR (eax==2) && Rn == Rm
        cmp eax, 2
        jne .sv_3sl_nmov
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov esi, r12d
        shr esi, 16
        and esi, 31
        cmp ecx, esi
        jne .sv_3sl_nmov
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3sl_nmov:
        mov ecx, tbl.MN_AND
        test eax, eax
        jz .sv_3sl_m
        mov ecx, tbl.MN_BIC
        cmp eax, 1
        je .sv_3sl_m
        mov ecx, tbl.MN_ORR
        cmp eax, 2
        je .sv_3sl_m
        mov ecx, tbl.MN_ORN
        cmp eax, 3
        je .sv_3sl_m
        mov ecx, tbl.MN_EOR
        cmp eax, 4
        je .sv_3sl_m
        mov ecx, tbl.MN_BSL
        cmp eax, 5
        je .sv_3sl_m
        mov ecx, tbl.MN_BIT
        cmp eax, 6
        je .sv_3sl_m
        mov ecx, tbl.MN_BIF
    .sv_3sl_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .sv_emit_3v

    .sv_3s_fp:
        // Check FHM FMLAL/FMLSL (U=0, op=29, sz0=0) & FMLAL2/FMLSL2 (U=1, op=25, sz0=0)
        test r10d, 1
        jnz .sv_3sf_not_fhm
        test r9d, r9d
        jnz .sv_3sf_chk_fhm2
        cmp r11d, 29
        jne .sv_3sf_not_fhm
        mov ecx, tbl.MN_FMLAL
        test r10d, 2
        jz .sv_3sf_fhm_emit
        mov ecx, tbl.MN_FMLSL
        jmp .sv_3sf_fhm_emit
    .sv_3sf_chk_fhm2:
        cmp r11d, 25
        jne .sv_3sf_not_fhm
        mov ecx, tbl.MN_FMLAL2
        test r10d, 2
        jz .sv_3sf_fhm_emit
        mov ecx, tbl.MN_FMLSL2
    .sv_3sf_fhm_emit:
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        mov ecx, t.ARR_2H
        test r8d, r8d
        jz .sv_fhm_s1
        mov ecx, t.ARR_4H
    .sv_fhm_s1:
        push rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_3sf_not_fhm:
        // size[0] = 0 -> S (2s/4s), 1 -> D (2d, Q must be 1!)
        // size[1] = 0 -> tbl_s3s_u0/u1[op], 1 -> tbl_s3s_fp1_u0/u1[op-24]
        mov eax, r10d
        and eax, 1                          // sz0: 0=S, 1=D
        test eax, eax
        jz .sv_3sf_s
        test r8d, r8d
        jz .sv_unk                          // 1d invalid
        mov edx, t.ARR_2D
        jmp .sv_3sf_tbl
    .sv_3sf_s:
        lea edx, [r8d + t.ARR_2S]
    .sv_3sf_tbl:
        test r10d, 2                        // sz1
        jnz .sv_3sf_sz1
        lea rax, [rel tbl.tbl_s3s_u0]
        test r9d, r9d
        jz .sv_3sf_ld0
        lea rax, [rel tbl.tbl_s3s_u1]
    .sv_3sf_ld0:
        movzx ecx, word [rax + r11 * 2]
        jmp .sv_3sf_chk
    .sv_3sf_sz1:
        // Check FAMAX(U=0,op=27), FAMIN(U=1,op=27), FSCALE(U=1,op=31)
        cmp r11d, 27
        je .sv_3sf_famm
        cmp r11d, 31
        jne .sv_3sf_sz1_tbl
        test r9d, r9d
        jz .sv_3sf_sz1_tbl
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov ecx, tbl.MN_FSCALE
        jmp .sv_3sf_chk
    .sv_3sf_famm:
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FAMINMAX >> 32
        mov ecx, tbl.MN_FAMAX
        test r9d, r9d
        jz .sv_3sf_chk
        mov ecx, tbl.MN_FAMIN
        jmp .sv_3sf_chk
    .sv_3sf_sz1_tbl:
        sub r11d, 24
        lea rax, [rel tbl.tbl_s3s_fp1_u0]
        test r9d, r9d
        jz .sv_3sf_ld1
        lea rax, [rel tbl.tbl_s3s_fp1_u1]
    .sv_3sf_ld1:
        movzx ecx, word [rax + r11 * 2]
    .sv_3sf_chk:
        test ecx, ecx
        jz .sv_unk
        mov word [rbx + t.A64Insn.mnemonic], cx

    .sv_emit_3v:
        // Emit vD.<edx>, vN.<edx>, vM.<edx>
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        mov rcx, qword [rsp]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    // ---- AdvSIMD bit21==0: Copy, Table, Permute, Extract, 3-Same-FP16, 3-Same-Extra ----
    .sv_b21_0:
        // Check Copy first: size==00, bit15==0, bit10==1 (imm4 is bits[14:11])
        mov eax, r12d
        and eax, 0x00C08400
        cmp eax, 0x00000400
        je .sv_copy

        // Check Extract: U==1, size==00, bit15==0, bit10==0
        mov eax, r12d
        and eax, 0x20C08400
        cmp eax, 0x20000000
        je .sv_ext

        // Check Table Lookup (TBL/TBX): U==0, size==00, bit15==0, bits[11:10]==00
        mov eax, r12d
        and eax, 0x20C08C00
        test eax, eax
        jz .sv_tbl

        // Check FEAT_LUT (LUTI2/LUTI4): Q==1, U==0, size!=0, bit15==0, bits[11:10]==00
        mov eax, r12d
        and eax, 0x60008C00
        cmp eax, 0x40000000
        je .sv_lut

        // Check Permute: U==0, bit15==0, bits[11:10]==10
        mov eax, r12d
        and eax, 0x20008C00
        cmp eax, 0x00000800
        je .sv_perm

        // Check 3-Same FP16 & 3-Same Extra: bit10==1
        test r12d, 0x400
        jnz .sv_3s_extra
        jmp .sv_unk

    .sv_lut:
        // FEAT_LUT: LUTI2 / LUTI4 (Q=1, U=0, bit21=0, bit15=0, bits[11:10]=00, r10d=size in 1..3)
        mov eax, r12d
        shr eax, 12
        and eax, 7                          // bits[14:12]
        cmp r10d, 1
        je .sv_lut_s1
        cmp r10d, 2
        je .sv_lut_s2
        // size == 3: luti2 vD.8h, { vN.8h }, vM[0..7]
        mov ecx, tbl.MN_LUTI2
        mov edx, t.ARR_8H
        mov esi, 1                          // vlist count
        mov r11d, eax                       // idx = bits[14:12]
        jmp .sv_lut_emit
    .sv_lut_s2:
        // size == 2: bit12==1 -> luti2 vD.16b, { vN.16b }, vM[bits[14:13]]
        test eax, 1
        jz .sv_unk
        mov ecx, tbl.MN_LUTI2
        mov edx, t.ARR_16B
        mov esi, 1
        mov r11d, eax
        shr r11d, 1
        jmp .sv_lut_emit
    .sv_lut_s1:
        // size == 1: bit12==1 -> luti4 vD.8h, { vN.8h, vN+1.8h }, vM[bits[14:13]]
        //            (bits[13:12]==10) -> luti4 vD.16b, { vN.16b }, vM[bit14]
        test eax, 1
        jnz .sv_lut_s1_h
        mov ecx, eax
        and ecx, 3
        cmp ecx, 2
        jne .sv_unk
        mov ecx, tbl.MN_LUTI4
        mov edx, t.ARR_16B
        mov esi, 1
        mov r11d, eax
        shr r11d, 2
        jmp .sv_lut_emit
    .sv_lut_s1_h:
        mov ecx, tbl.MN_LUTI4
        mov edx, t.ARR_8H
        mov esi, 2
        mov r11d, eax
        shr r11d, 1
    .sv_lut_emit:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_LUT >> 32
        mov word [rbx + t.A64Insn.mnemonic], cx
        push r11                            // idx
        push rsi                            // vlist count
        push rdx                            // arr
        mov ecx, edx
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        call _add_op
        pop rdx                             // arr
        pop rsi                             // count
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], dl
        mov byte [rdi + t.A64Operand.lane], sil
        pop rdx                             // idx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        xor ecx, ecx                        // ARR_NONE -> prints vM[idx]
        call _add_vreg
        xor eax, eax
        ret

    .sv_ext:
        // EXT vD.8b/16b, vN, vM, #imm4 (Q=0 requires imm4[3]==0)
        mov eax, r12d
        shr eax, 11
        and eax, 15                         // imm4
        test r8d, r8d
        jnz .sv_ext_ok
        cmp eax, 8
        jae .sv_unk
    .sv_ext_ok:
        push rax
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_EXT
        lea edx, [r8d + t.ARR_8B]
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        mov rcx, qword [rsp]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .sv_tbl:
        // TBL (op=0) / TBX (op=1): op=bit12 (already checked 0? Wait: bit12 IS op! Check mask!)
        // Wait: in TBL/TBX, bits[14:13]=len (0..3 -> 1..4 regs), bit12=op (0=tbl, 1=tbx), bits[11:10]=00
        mov ecx, tbl.MN_TBL
        test r12d, 0x1000
        jz .sv_tbl_m
        mov ecx, tbl.MN_TBX
    .sv_tbl_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r8d + t.ARR_8B]
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_V
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_16B
        mov eax, r12d
        shr eax, 13
        and eax, 3
        add eax, 1
        mov byte [rdi + t.A64Operand.lane], al
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_perm:
        // opcode = bits[14:12]: 1=uzp1, 2=trn1, 3=zip1, 5=uzp2, 6=trn2, 7=zip2
        mov eax, r12d
        shr eax, 12
        and eax, 7
        cmp r10d, 3
        jne .sv_perm_ok
        test r8d, r8d
        jz .sv_unk                          // 1d invalid
    .sv_perm_ok:
        mov ecx, tbl.MN_UZP1
        cmp eax, 1
        je .sv_perm_m
        mov ecx, tbl.MN_TRN1
        cmp eax, 2
        je .sv_perm_m
        mov ecx, tbl.MN_ZIP1
        cmp eax, 3
        je .sv_perm_m
        mov ecx, tbl.MN_UZP2
        cmp eax, 5
        je .sv_perm_m
        mov ecx, tbl.MN_TRN2
        cmp eax, 6
        je .sv_perm_m
        cmp eax, 7
        jne .sv_unk
        mov ecx, tbl.MN_ZIP2
    .sv_perm_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r10d * 2 + r8d + 1]
        jmp .sv_emit_3v

    // ---- AdvSIMD 3-Same Extra (DotProd, RDM, FCMA, BF16, I8MM, FP16) ----
    .sv_3s_extra:
        // Check bits[15:11] (opcode) & bits[23:22] (size)
        // 1. SDOT / UDOT: U:0:01110:10:0:Rm:100101:Rn:Rd -> size==2, bits[15:10]==100101 (0x25)
        mov eax, r12d
        shr eax, 10
        and eax, 0x3F                       // bits[15:10]
        cmp eax, 0x25
        je .sv_sdot_udot
        // 2. USDOT (vec): Q:0:01110:10:0:Rm:100111:Rn:Rd -> U=0, size=2, bits[15:10]==0x27
        cmp eax, 0x27
        je .sv_usdot
        // 3. SQRDMLAH (0x21) / SQRDMLSH (0x23): U=1, size in {1,2}
        cmp eax, 0x21
        je .sv_sqrdmlah
        cmp eax, 0x23
        je .sv_sqrdmlsh
        // 4. SMMLA (U=0, size=2, 0x29), UMMLA (U=1, size=2, 0x29), USMMLA (U=0, size=2, 0x2B),
        //    BFMMLA (U=1, size=3, 0x3B), FMMLA FP8 (U=0, size=3 -> 8h,8h,8h; U=1, size=2 -> 4s,16b,16b; U=0, size=1 -> 8h,16b,16b)
        cmp eax, 0x29
        je .sv_mmla
        cmp eax, 0x2B
        je .sv_usmmla
        cmp eax, 0x3B
        je .sv_3se_3b
        // 5. 0x3F: BFDOT(U=1,sz=2), BFMLALB/T(U=1,sz=3), FDOT(U=0,sz=0..2), FMLALB/T(U=0,sz=3)
        cmp eax, 0x3F
        je .sv_3se_3f
        // 5b. 0x3D (U=0, sz=0/1): FP8 FCVTN/FCVTN2 3-reg
        cmp eax, 0x3D
        je .sv_3se_3d
        // 5c. 0x31 (U=0, sz=0/1): FP8 FMLALLBB/BT/TB/TT
        cmp eax, 0x31
        je .sv_3se_31
        // 5d. FAMAX/FAMIN FP16 (r10d==3, eax==0x07) & FSCALE FP16 (U=1, r10d==3, eax==0x0F)
        cmp eax, 0x07
        je .sv_3se_famm16
        cmp eax, 0x0F
        je .sv_3se_fscale16
        // 6. FCMLA: U=1, bits[15:13]==110 (0x31/0x33/0x35/0x37 -> rot=bits[12:11])
        mov ecx, eax
        and ecx, 0x39
        cmp ecx, 0x31
        je .sv_fcmla
        // 7. FCADD: U=1, bits[15:13]==111, bit11==0 -> 0x39 (rot=90) or 0x3D (rot=270)
        cmp eax, 0x39
        je .sv_fcadd
        // 8. Three-Same FP16:
        mov ecx, r12d
        and ecx, 0x0060C400
        cmp ecx, 0x00400400
        je .sv_3s_fp16
        jmp .sv_unk

    .sv_3se_famm16:
        cmp r10d, 3
        jne .sv_3s_fp16_chk
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FAMINMAX >> 32
        mov ecx, tbl.MN_FAMAX
        test r9d, r9d
        jz .sv_3se_h3
        mov ecx, tbl.MN_FAMIN
    .sv_3se_h3:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r8d + t.ARR_4H]
        jmp .sv_emit_3v

    .sv_3se_fscale16:
        cmp r10d, 3
        jne .sv_3s_fp16_chk
        test r9d, r9d
        jz .sv_3s_fp16_chk
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov ecx, tbl.MN_FSCALE
        jmp .sv_3se_h3
    .sv_3s_fp16_chk:
        test r10d, 1
        jz .sv_unk
        jmp .sv_3s_fp16

    .sv_3se_31:
        test r9d, r9d
        jnz .sv_fcmla
        cmp r10d, 1
        ja .sv_unk
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        lea ecx, [r8d * 2 + r10d + tbl.MN_FMLALLBB]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_3se_3d:
        test r9d, r9d
        jnz .sv_fcadd
        cmp r10d, 1
        ja .sv_unk
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        test r10d, r10d
        jnz .sv_3se_fcvtn_h
        // sz=0: Q=0 -> fcvtn 8b,4s,4s; Q=1 -> fcvtn2 16b,4s,4s
        mov ecx, tbl.MN_FCVTN
        mov edx, t.ARR_8B
        test r8d, r8d
        jz .sv_3se_fn_s
        mov ecx, tbl.MN_FCVTN2
        mov edx, t.ARR_16B
    .sv_3se_fn_s:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3se_fcvtn_h:
        // sz=1: Q=0 -> fcvtn 8b,4h,4h; Q=1 -> fcvtn 16b,8h,8h
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTN
        lea ecx, [r8d + t.ARR_8B]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_4H]
        push rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_3se_3b:
        // U=1: sz=0 -> fmmla 8h,16b,16b; sz=1 -> bfmmla; sz=2 -> fmmla 4s,16b,16b (Q=1)
        // U=0: sz=1 -> fmmla 4s,8h,8h; sz=3 -> fmmla 8h,8h,8h (Q=1)
        test r9d, r9d
        jz .sv_3se_3b_u0
        cmp r10d, 1
        je .sv_bfmmla
        test r8d, r8d
        jz .sv_unk
        cmp r10d, 2
        je .sv_3se_fmmla_4s_b
        test r10d, r10d
        jnz .sv_unk
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMMLA
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3se_fmmla_4s_b:
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov ecx, tbl.MN_FMMLA
        jmp .sv_mmla_go
    .sv_3se_3b_u0:
        test r8d, r8d
        jz .sv_unk
        cmp r10d, 3
        je .sv_3se_fmmla_8h
        cmp r10d, 1
        jne .sv_unk
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMMLA
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3se_fmmla_8h:
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMMLA
        mov edx, t.ARR_8H
        jmp .sv_emit_3v

    .sv_3se_3f:
        test r9d, r9d
        jz .sv_3se_3f_u0
        cmp r10d, 1
        je .sv_bfdot
        cmp r10d, 3
        jne .sv_unk
        // U=1, sz=3: bfmlalb (Q=0) / bfmlalt (Q=1) vD.4s, vN.8h, vM.8h
        or qword [rbx + t.A64Insn.feature], t.FEAT_BF16
        mov ecx, tbl.MN_BFMLALB
        test r8d, r8d
        jz .sv_3se_bfml_m
        mov ecx, tbl.MN_BFMLALT
    .sv_3se_bfml_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3se_3f_u0:
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        cmp r10d, 3
        je .sv_3se_fmlal_fp8
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FDOT
        test r10d, r10d
        jz .sv_3se_fdot_s_b
        cmp r10d, 1
        je .sv_3se_fdot_h_b
        // sz=2: fdot v.2s/4s, v.4h/8h, v.4h/8h
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_4H]
        jmp .sv_3se_fdot_src
    .sv_3se_fdot_s_b:
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_8B]
        jmp .sv_3se_fdot_src
    .sv_3se_fdot_h_b:
        lea ecx, [r8d + t.ARR_4H]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_8B]
    .sv_3se_fdot_src:
        push rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3se_fmlal_fp8:
        mov ecx, tbl.MN_FMLALB
        test r8d, r8d
        jz .sv_3se_fm8_m
        mov ecx, tbl.MN_FMLALT
    .sv_3se_fm8_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_sdot_udot:
        cmp r10d, 2
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_DOTPROD
        mov ecx, tbl.MN_SDOT
        test r9d, r9d
        jz .sv_dot_emit
        mov ecx, tbl.MN_UDOT
    .sv_dot_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        lea edx, [r8d + t.ARR_8B]
        push rdx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_usdot:
        test r9d, r9d
        jnz .sv_unk
        cmp r10d, 2
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_I8MM
        mov ecx, tbl.MN_USDOT
        jmp .sv_dot_emit

    .sv_sqrdmlah:
        test r9d, r9d
        jz .sv_unk
        cmp r10d, 1
        jb .sv_unk
        cmp r10d, 2
        ja .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_RDM
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SQRDMLAH
        lea edx, [r10d * 2 + r8d + 1]
        jmp .sv_emit_3v
    .sv_sqrdmlsh:
        test r9d, r9d
        jz .sv_unk
        cmp r10d, 1
        jb .sv_unk
        cmp r10d, 2
        ja .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_RDM
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SQRDMLSH
        lea edx, [r10d * 2 + r8d + 1]
        jmp .sv_emit_3v

    .sv_mmla:
        test r8d, r8d
        jz .sv_unk
        cmp r10d, 2
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_I8MM
        mov ecx, tbl.MN_SMMLA
        test r9d, r9d
        jz .sv_mmla_go
        mov ecx, tbl.MN_UMMLA
    .sv_mmla_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_usmmla:
        test r8d, r8d
        jz .sv_unk
        test r9d, r9d
        jnz .sv_unk
        cmp r10d, 2
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_I8MM
        mov ecx, tbl.MN_USMMLA
        jmp .sv_mmla_go

    .sv_bfmmla:
        test r8d, r8d
        jz .sv_unk
        test r9d, r9d
        jz .sv_unk
        cmp r10d, 1
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_BF16
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFMMLA
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_bfdot:
        test r9d, r9d
        jz .sv_unk
        cmp r10d, 1
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_BF16
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFDOT
        lea edx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        lea edx, [r8d + t.ARR_4H]
        push rdx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_fcmla:
        test r9d, r9d
        jz .sv_unk
        test r10d, r10d
        jz .sv_unk
        cmp r10d, 3
        jne .sv_fcmla_ok
        test r8d, r8d
        jz .sv_unk
    .sv_fcmla_ok:
        or qword [rbx + t.A64Insn.feature], t.FEAT_FCMA
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCMLA
        mov eax, r12d
        shr eax, 11
        and eax, 3
        imul eax, eax, 90                   // rot: 0, 90, 180, 270
        push rax
        lea edx, [r10d * 2 + r8d + 1]
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        mov rcx, qword [rsp]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sv_fcadd:
        test r9d, r9d
        jz .sv_unk
        test r10d, r10d
        jz .sv_unk
        cmp r10d, 3
        jne .sv_fcadd_ok
        test r8d, r8d
        jz .sv_unk
    .sv_fcadd_ok:
        or qword [rbx + t.A64Insn.feature], t.FEAT_FCMA
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCADD
        mov eax, 90
        test r12d, 0x1000
        jz .sv_fcadd_r
        mov eax, 270
    .sv_fcadd_r:
        push rax
        lea edx, [r10d * 2 + r8d + 1]
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        mov rcx, qword [rsp]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sv_3s_fp16:
        // a = bit23 (r10d >> 1), opc3 = bits[13:11] (0..7)
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov r11d, r12d
        shr r11d, 11
        and r11d, 7                         // 0..7
        lea edx, [r8d + t.ARR_4H]
        test r10d, 2                        // a (bit 23)
        jnz .sv_3sf16_a1
        add r11d, 24
        lea rax, [rel tbl.tbl_s3s_u0]
        test r9d, r9d
        jz .sv_3sf16_ld
        lea rax, [rel tbl.tbl_s3s_u1]
        jmp .sv_3sf16_ld
    .sv_3sf16_a1:
        lea rax, [rel tbl.tbl_s3s_fp1_u0]
        test r9d, r9d
        jz .sv_3sf16_ld
        lea rax, [rel tbl.tbl_s3s_fp1_u1]
    .sv_3sf16_ld:
        movzx ecx, word [rax + r11 * 2]
        test ecx, ecx
        jz .sv_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .sv_emit_3v

    // ---- AdvSIMD Copy (DUP, MOV/UMOV, SMOV, INS) ----
    .sv_copy:
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // imm5
        test eax, eax
        jz .sv_unk
        bsf ecx, eax                        // tz = 0(B), 1(H), 2(S), 3(D), 4(invalid)
        cmp ecx, 3
        ja .sv_unk
        mov r11d, r12d
        shr r11d, 11
        and r11d, 15                        // imm4
        test r9d, r9d
        jnz .sv_copy_ins_elem

        // U == 0: imm4 == 0 -> DUP(elem), 1 -> DUP(gen), 5 -> SMOV, 7 -> UMOV/MOV, 3 -> INS(gen)
        test r11d, r11d
        jz .sv_dup_elem
        cmp r11d, 1
        je .sv_dup_gen
        cmp r11d, 3
        je .sv_ins_gen
        cmp r11d, 5
        je .sv_smov
        cmp r11d, 7
        je .sv_umov
        jmp .sv_unk

    .sv_dup_elem:
        // DUP vD.<arr>, vN.<el>[idx] (idx = imm5 >> (tz+1))
        cmp ecx, 3
        jne .sv_de_ok
        test r8d, r8d
        jz .sv_unk                          // 1d invalid
    .sv_de_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_DUP
        lea edx, [ecx * 2 + r8d + 1]        // arr
        push rcx                            // tz
        push rax                            // imm5
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax                             // imm5
        pop rdx                             // tz
        mov ecx, edx
        add ecx, 1
        shr eax, cl                         // idx
        add edx, t.ARR_B                    // .b/.h/.s/.d
        mov ecx, edx
        mov edx, eax
        mov eax, r12d
        shr eax, 5
        and eax, 31
        call _add_vreg
        xor eax, eax
        ret

    .sv_dup_gen:
        cmp ecx, 3
        jne .sv_dg_ok
        test r8d, r8d
        jz .sv_unk
    .sv_dg_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_DUP
        lea edx, [ecx * 2 + r8d + 1]
        push rcx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, t.RC_W
        cmp ecx, 3
        jne .sv_dg_rc
        mov eax, t.RC_X
    .sv_dg_rc:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .sv_ins_gen:
        test r8d, r8d
        jz .sv_unk                          // Q must be 1
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov edx, ecx                        // tz
        add ecx, 1
        shr eax, cl                         // idx
        push rdx
        mov ecx, edx
        add ecx, t.ARR_B
        mov edx, eax
        mov eax, r12d
        and eax, 31
        call _add_vreg
        pop rdx
        mov eax, t.RC_W
        cmp edx, 3
        jne .sv_ig_rc
        mov eax, t.RC_X
    .sv_ig_rc:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .sv_smov:
        // Q=0 -> Wd (tz in 0,1), Q=1 -> Xd (tz in 0,1,2)
        cmp ecx, 3
        je .sv_unk
        test r8d, r8d
        jnz .sv_smov_ok
        cmp ecx, 2
        je .sv_unk
    .sv_smov_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SMOV
        push rcx
        push rax
        mov eax, t.RC_W
        test r8d, r8d
        jz .sv_smov_w
        mov eax, t.RC_X
    .sv_smov_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        mov ecx, edx
        add ecx, 1
        shr eax, cl
        add edx, t.ARR_B
        mov ecx, edx
        mov edx, eax
        mov eax, r12d
        shr eax, 5
        and eax, 31
        call _add_vreg
        xor eax, eax
        ret

    .sv_umov:
        // UMOV (or MOV alias when (Q=0 && tz=2) || (Q=1 && tz=3))
        test r8d, r8d
        jz .sv_umov_q0
        cmp ecx, 3
        jne .sv_unk
        mov edx, tbl.MN_MOV
        mov esi, t.RC_X
        jmp .sv_umov_emit
    .sv_umov_q0:
        cmp ecx, 3
        je .sv_unk
        mov edx, tbl.MN_UMOV
        mov esi, t.RC_W
        cmp ecx, 2
        jne .sv_umov_emit
        mov edx, tbl.MN_MOV
    .sv_umov_emit:
        mov word [rbx + t.A64Insn.mnemonic], dx
        push rcx
        push rax
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        mov ecx, edx
        add ecx, 1
        shr eax, cl
        add edx, t.ARR_B
        mov ecx, edx
        mov edx, eax
        mov eax, r12d
        shr eax, 5
        and eax, 31
        call _add_vreg
        xor eax, eax
        ret

    .sv_copy_ins_elem:
        // U==1, Q==1: MOV/INS vD.<el>[dst_idx], vN.<el>[src_idx]
        test r8d, r8d
        jz .sv_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov edx, ecx                        // tz (0..3)
        add ecx, 1
        shr eax, cl                         // dst_idx
        push rdx
        mov ecx, edx
        add ecx, t.ARR_B
        mov edx, eax
        mov eax, r12d
        and eax, 31
        call _add_vreg
        pop rdx                             // tz
        mov ecx, edx
        mov eax, r11d                       // imm4
        shr eax, cl                         // src_idx = imm4 >> tz
        lea ecx, [edx + t.ARR_B]
        mov edx, eax
        mov eax, r12d
        shr eax, 5
        and eax, 31
        call _add_vreg
        xor eax, eax
        ret

    // ---- AdvSIMD Two-Reg Misc ----
    .sv_2misc:
        mov r11d, r12d
        shr r11d, 12
        and r11d, 31                        // opcode (0..31)
        // Check special NOT/RBIT (U=1, op=5): size==0 -> NOT(MVN), size==1 -> RBIT
        cmp r11d, 5
        jne .sv_2m_nnot
        test r9d, r9d
        jz .sv_2m_tbl
        cmp r10d, 1
        ja .sv_unk
        mov ecx, tbl.MN_MVN
        test r10d, r10d
        jz .sv_2m_nr_m
        mov ecx, tbl.MN_RBIT
    .sv_2m_nr_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r8d + t.ARR_8B]
        jmp .sv_emit_2v

    .sv_2m_nnot:
        // Check NEG (U=1, op=11)
        cmp r11d, 11
        jne .sv_2m_nneg
        test r9d, r9d
        jz .sv_2m_tbl
        mov ecx, tbl.MN_NEG
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .sv_2m_normal
    .sv_2m_nneg:
        // Check FP 2-reg misc (opcode >= 12)
        cmp r11d, 12
        jae .sv_2m_fp
    .sv_2m_tbl:
        // Size validation for REV64(0,U0:sz<=2), REV32(0,U1:sz<=1), REV16(1,U0:sz==0), CLS/CLZ(4:sz<=2), CNT(5,U0:sz==0)
        test r11d, r11d
        jnz .sv_2m_chk1
        test r9d, r9d
        jnz .sv_2m_chk_r32
        cmp r10d, 2
        ja .sv_unk
        jmp .sv_2m_szok
    .sv_2m_chk_r32:
        cmp r10d, 1
        ja .sv_unk
        jmp .sv_2m_szok
    .sv_2m_chk1:
        cmp r11d, 1
        je .sv_2m_chk_sz0
        cmp r11d, 5
        je .sv_2m_chk_sz0
        cmp r11d, 4
        jne .sv_2m_szok
        cmp r10d, 2
        ja .sv_unk
        jmp .sv_2m_szok
    .sv_2m_chk_sz0:
        test r10d, r10d
        jnz .sv_unk
    .sv_2m_szok:
        lea rax, [rel tbl.tbl_s2m_u0]
        test r9d, r9d
        jz .sv_2m_ld
        lea rax, [rel tbl.tbl_s2m_u1]
    .sv_2m_ld:
        movzx ecx, word [rax + r11 * 2]
        test ecx, ecx
        jz .sv_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        // Compare against zero: op 8..10 (U=0: cmgt/cmeq/cmlt; U=1: cmge/cmle)
        cmp r11d, 8
        jb .sv_2m_normal
        cmp r11d, 10
        ja .sv_2m_normal
        test r9d, r9d
        jz .sv_2m_cmpz
        cmp r11d, 10
        je .sv_2m_normal                    // U=1, op=10 is NEG (not cmpz)
    .sv_2m_cmpz:
        cmp r10d, 3
        jne .sv_2m_cz_ok
        test r8d, r8d
        jz .sv_unk
    .sv_2m_cz_ok:
        lea edx, [r10d * 2 + r8d + 1]
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .sv_2m_normal:
        // Check pairwise long: saddlp/uaddlp/sadalp/uadalp (op 2, 6): dst is size+1!
        cmp r11d, 2
        je .sv_2m_plong
        cmp r11d, 6
        je .sv_2m_plong
        cmp r10d, 3
        jne .sv_2m_ok
        test r8d, r8d
        jz .sv_unk
    .sv_2m_ok:
        lea edx, [r10d * 2 + r8d + 1]
    .sv_emit_2v:
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_2m_plong:
        cmp r10d, 3
        je .sv_unk
        lea eax, [r10d + 1]
        lea edx, [eax * 2 + r8d + 1]        // dst arr (size+1, Q)
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r10d * 2 + r8d + 1]       // src arr (size, Q)
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_2m_fp:
        // Narrowing int: XTN(U=0,op=18), SQXTN(U=0,op=20), SQXTUN(U=1,op=18), UQXTN(U=1,op=20)
        cmp r11d, 18
        je .sv_2m_xtn
        cmp r11d, 19
        je .sv_2m_shll
        cmp r11d, 20
        je .sv_2m_xtn
        // FP narrowing/widening: op=22 (fcvtn/2, fcvtxn/2), op=23 (fcvtl/2, f1cvtl/2..bf2cvtl/2)
        cmp r11d, 22
        je .sv_2m_fcvtn
        cmp r11d, 23
        je .sv_2m_fcvtl
        // FP ops: sz0 = r10d & 1 (0=S, 1=D), sz1 = (r10d >> 1) & 1
        mov eax, r10d
        and eax, 1                          // 0=S, 1=D
        test eax, eax
        jz .sv_2mf_s
        test r8d, r8d
        jz .sv_unk
        mov edx, t.ARR_2D
        jmp .sv_2mf_chk_f0
    .sv_2mf_s:
        lea edx, [r8d + t.ARR_2S]
    .sv_2mf_chk_f0:
        // FP compare with #0.0 (sz1==1, op 12..14)
        cmp r11d, 12
        jb .sv_2mf_disp
        cmp r11d, 14
        ja .sv_2mf_disp
        test r10d, 2
        jz .sv_unk
    .sv_2mf_cmp0:
        cmp r11d, 12
        je .sv_2mf_c12
        cmp r11d, 13
        je .sv_2mf_c13
        test r9d, r9d
        jnz .sv_unk
        mov ecx, tbl.MN_FCMLT
        jmp .sv_2mf_cgo
    .sv_2mf_c12:
        mov ecx, tbl.MN_FCMGT
        test r9d, r9d
        jz .sv_2mf_cgo
        mov ecx, tbl.MN_FCMGE
        jmp .sv_2mf_cgo
    .sv_2mf_c13:
        mov ecx, tbl.MN_FCMEQ
        test r9d, r9d
        jz .sv_2mf_cgo
        mov ecx, tbl.MN_FCMLE
    .sv_2mf_cgo:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov word [rdi + t.A64Operand.flags], t.OPF_FP_ZERO
        xor eax, eax
        ret

    .sv_2m_shll:
        // SHLL / SHLL2: U=1, op=19, sz in {0,1,2} -> vD.<sz+1,Q=1>, vN.<sz,Q>, #(8<<sz)
        test r9d, r9d
        jz .sv_unk
        cmp r10d, 2
        ja .sv_unk
        mov ecx, tbl.MN_SHLL
        test r8d, r8d
        jz .sv_2m_shll_m
        mov ecx, tbl.MN_SHLL2
    .sv_2m_shll_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea ecx, [r10d * 2 + t.ARR_8H]      // dst: 8h(sz=0), 4s(sz=1), 2d(sz=2)
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r10d * 2 + r8d + t.ARR_8B]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, 8
        mov ecx, r10d
        shl eax, cl
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sv_2m_fcvtn:
        // op=22: U=0,sz=2 -> bfcvtn/2 (4h/8h,4s); U=0,sz=0/1 -> fcvtn/2; U=1,sz=1 -> fcvtxn/2
        cmp r10d, 2
        je .sv_2m_bfcvtn
        cmp r10d, 1
        ja .sv_unk
        test r9d, r9d
        jz .sv_2m_fn_u0
        cmp r10d, 1
        jne .sv_unk
        mov ecx, tbl.MN_FCVTXN
        test r8d, r8d
        jz .sv_2m_fn_emit
        mov ecx, tbl.MN_FCVTXN2
        jmp .sv_2m_fn_emit
    .sv_2m_bfcvtn:
        test r9d, r9d
        jnz .sv_unk
        mov ecx, tbl.MN_BFCVTN
        test r8d, r8d
        jz .sv_2m_bf_m
        mov ecx, tbl.MN_BFCVTN2
    .sv_2m_bf_m:
        xor r10d, r10d
        jmp .sv_2m_fn_emit
    .sv_2m_fn_u0:
        mov ecx, tbl.MN_FCVTN
        test r8d, r8d
        jz .sv_2m_fn_emit
        mov ecx, tbl.MN_FCVTN2
    .sv_2m_fn_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea ecx, [r10d * 2 + r8d + t.ARR_4H]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r10d * 2 + t.ARR_4S]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_2m_fcvtl:
        // op=23: U=0 -> fcvtl/2 (sz=0: 4s,4h/8h; sz=1: 2d,2s/4s); U=1 -> FP8 f1/f2/bf1/bf2cvtl/2 (8h, 8b/16b)
        test r9d, r9d
        jnz .sv_2m_fp8l
        cmp r10d, 1
        ja .sv_unk
        mov ecx, tbl.MN_FCVTL
        test r8d, r8d
        jz .sv_2m_fl_m
        mov ecx, tbl.MN_FCVTL2
    .sv_2m_fl_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea ecx, [r10d * 2 + t.ARR_4S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r10d * 2 + r8d + t.ARR_4H]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_2m_fp8l:
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        lea ecx, [r10d * 2 + r8d + tbl.MN_F1CVTL]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_8B]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_2misc_fp16:
        // Vector Two-Reg Misc FP16: bits[20:17]==12, bit22 must be 1 (r10d in {1,3})
        test r10d, 1
        jz .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov r11d, r12d
        shr r11d, 12
        and r11d, 31
        lea edx, [r8d + t.ARR_4H]
        cmp r11d, 12
        jb .sv_unk
        cmp r11d, 14
        jbe .sv_2m_fp16_c0
        // Reject frint32/64 (sz1=0, op=30/31) and urecpe/ursqrte (sz1=1, op=28) for FP16
        test r10d, 2
        jnz .sv_2m_fp16_s1
        cmp r11d, 30
        jae .sv_unk
        jmp .sv_2mf_disp
    .sv_2m_fp16_s1:
        cmp r11d, 28
        je .sv_unk
        jmp .sv_2mf_disp
    .sv_2m_fp16_c0:
        test r10d, 2
        jz .sv_unk
        jmp .sv_2mf_cmp0

    .sv_2mf_disp:
        // Map (U, sz1, op) -> mnem
        xor ecx, ecx
        test r10d, 2                        // sz1
        jnz .sv_2mf_sz1
        // sz1 == 0
        test r9d, r9d
        jnz .sv_2mf_0_u1
        // U=0, sz1=0: 24=frintn, 25=frintm, 26=fcvtns, 27=fcvtms, 28=fcvtas, 29=scvtf, 30=frint32z, 31=frint64z
        cmp r11d, 24
        jne .sv_2mf_00b
        mov ecx, tbl.MN_FRINTN
        jmp .sv_2mf_go
    .sv_2mf_00b:
        cmp r11d, 25
        jne .sv_2mf_00c
        mov ecx, tbl.MN_FRINTM
        jmp .sv_2mf_go
    .sv_2mf_00c:
        cmp r11d, 26
        jne .sv_2mf_00d
        mov ecx, tbl.MN_FCVTNS
        jmp .sv_2mf_go
    .sv_2mf_00d:
        cmp r11d, 27
        jne .sv_2mf_00e
        mov ecx, tbl.MN_FCVTMS
        jmp .sv_2mf_go
    .sv_2mf_00e:
        cmp r11d, 28
        jne .sv_2mf_00f
        mov ecx, tbl.MN_FCVTAS
        jmp .sv_2mf_go
    .sv_2mf_00f:
        cmp r11d, 29
        jne .sv_2mf_00g
        mov ecx, tbl.MN_SCVTF
        jmp .sv_2mf_go
    .sv_2mf_00g:
        cmp r11d, 30
        jne .sv_2mf_00h
        mov ecx, tbl.MN_FRINT32Z
        or qword [rbx + t.A64Insn.feature], t.FEAT_FRINTTS
        jmp .sv_2mf_go
    .sv_2mf_00h:
        cmp r11d, 31
        jne .sv_unk
        mov ecx, tbl.MN_FRINT64Z
        or qword [rbx + t.A64Insn.feature], t.FEAT_FRINTTS
        jmp .sv_2mf_go
    .sv_2mf_0_u1:
        // U=1, sz1=0: 24=frinta, 25=frintx, 26=fcvtnu, 27=fcvtmu, 28=fcvtau, 29=ucvtf, 30=frint32x, 31=frint64x
        cmp r11d, 24
        jne .sv_2mf_01b
        mov ecx, tbl.MN_FRINTA
        jmp .sv_2mf_go
    .sv_2mf_01b:
        cmp r11d, 25
        jne .sv_2mf_01c
        mov ecx, tbl.MN_FRINTX
        jmp .sv_2mf_go
    .sv_2mf_01c:
        cmp r11d, 26
        jne .sv_2mf_01d
        mov ecx, tbl.MN_FCVTNU
        jmp .sv_2mf_go
    .sv_2mf_01d:
        cmp r11d, 27
        jne .sv_2mf_01e
        mov ecx, tbl.MN_FCVTMU
        jmp .sv_2mf_go
    .sv_2mf_01e:
        cmp r11d, 28
        jne .sv_2mf_01f
        mov ecx, tbl.MN_FCVTAU
        jmp .sv_2mf_go
    .sv_2mf_01f:
        cmp r11d, 29
        jne .sv_2mf_01g
        mov ecx, tbl.MN_UCVTF
        jmp .sv_2mf_go
    .sv_2mf_01g:
        cmp r11d, 30
        jne .sv_2mf_01h
        mov ecx, tbl.MN_FRINT32X
        or qword [rbx + t.A64Insn.feature], t.FEAT_FRINTTS
        jmp .sv_2mf_go
    .sv_2mf_01h:
        cmp r11d, 31
        jne .sv_unk
        mov ecx, tbl.MN_FRINT64X
        or qword [rbx + t.A64Insn.feature], t.FEAT_FRINTTS
        jmp .sv_2mf_go

    .sv_2mf_sz1:
        test r9d, r9d
        jnz .sv_2mf_1_u1
        // U=0, sz1=1: 15=fabs, 24=frintp, 25=frintz, 26=fcvtps, 27=fcvtzs, 28=urecpe(sz0=0), 29=frecpe
        cmp r11d, 15
        jne .sv_2mf_10z
        mov ecx, tbl.MN_FABS
        jmp .sv_2mf_go
    .sv_2mf_10z:
        cmp r11d, 24
        jne .sv_2mf_10a
        mov ecx, tbl.MN_FRINTP
        jmp .sv_2mf_go
    .sv_2mf_10a:
        cmp r11d, 25
        jne .sv_2mf_10b
        mov ecx, tbl.MN_FRINTZ
        jmp .sv_2mf_go
    .sv_2mf_10b:
        cmp r11d, 26
        jne .sv_2mf_10c
        mov ecx, tbl.MN_FCVTPS
        jmp .sv_2mf_go
    .sv_2mf_10c:
        cmp r11d, 27
        jne .sv_2mf_10d
        mov ecx, tbl.MN_FCVTZS
        jmp .sv_2mf_go
    .sv_2mf_10d:
        cmp r11d, 28
        jne .sv_2mf_10e
        test r10d, 1
        jnz .sv_unk
        mov ecx, tbl.MN_URECPE
        jmp .sv_2mf_go
    .sv_2mf_10e:
        cmp r11d, 29
        jne .sv_unk
        mov ecx, tbl.MN_FRECPE
        jmp .sv_2mf_go
    .sv_2mf_1_u1:
        // U=1, sz1=1: 15=fneg, 25=frinti, 26=fcvtpu, 27=fcvtzu, 28=ursqrte(sz0=0), 29=frsqrte, 31=fsqrt
        cmp r11d, 15
        jne .sv_2mf_11z
        mov ecx, tbl.MN_FNEG
        jmp .sv_2mf_go
    .sv_2mf_11z:
        cmp r11d, 25
        jne .sv_2mf_11a
        mov ecx, tbl.MN_FRINTI
        jmp .sv_2mf_go
    .sv_2mf_11a:
        cmp r11d, 26
        jne .sv_2mf_11b
        mov ecx, tbl.MN_FCVTPU
        jmp .sv_2mf_go
    .sv_2mf_11b:
        cmp r11d, 27
        jne .sv_2mf_11c
        mov ecx, tbl.MN_FCVTZU
        jmp .sv_2mf_go
    .sv_2mf_11c:
        cmp r11d, 28
        jne .sv_2mf_11d
        test r10d, 1
        jnz .sv_unk
        mov ecx, tbl.MN_URSQRTE
        jmp .sv_2mf_go
    .sv_2mf_11d:
        cmp r11d, 29
        jne .sv_2mf_11e
        mov ecx, tbl.MN_FRSQRTE
        jmp .sv_2mf_go
    .sv_2mf_11e:
        cmp r11d, 31
        jne .sv_unk
        mov ecx, tbl.MN_FSQRT
    .sv_2mf_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .sv_emit_2v

    .sv_2m_xtn:
        cmp r10d, 3
        je .sv_unk
        mov ecx, tbl.MN_XTN
        test r9d, r9d
        jnz .sv_2mx_u1
        cmp r11d, 18
        je .sv_2mx_q
        mov ecx, tbl.MN_SQXTN
        jmp .sv_2mx_q
    .sv_2mx_u1:
        mov ecx, tbl.MN_SQXTUN
        cmp r11d, 18
        je .sv_2mx_q
        mov ecx, tbl.MN_UQXTN
    .sv_2mx_q:
        add ecx, r8d                        // +1 for XTN2 when Q==1
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r10d * 2 + r8d + 1]       // dst: (size, Q)
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        lea eax, [r10d + 1]
        lea ecx, [eax * 2 + 2]              // src: (size+1, Q=1) -> 8h/4s/2d
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    // ---- AdvSIMD Across Lanes ----
    .sv_across:
        mov r11d, r12d
        shr r11d, 12
        and r11d, 31                        // opcode
        // Integer: op=3 (saddlv/uaddlv), 10 (smaxv/umaxv), 26 (sminv/uminv), 27 (addv, U=0)
        // FP: op=12 (fmaxnmv/fminnmv), 15 (fmaxv/fminv)
        cmp r11d, 3
        je .sv_ac_addlv
        cmp r11d, 10
        je .sv_ac_maxv
        cmp r11d, 26
        je .sv_ac_minv
        cmp r11d, 27
        je .sv_ac_addv
        cmp r11d, 12
        je .sv_ac_fmnmv
        cmp r11d, 15
        je .sv_ac_fmv
        jmp .sv_unk
    .sv_ac_addlv:
        cmp r10d, 3
        je .sv_unk
        // Arm ARM: size==10 && Q==0 (.2s) is unallocated
        cmp r10d, 2
        jne .sv_ac_addlv_ok
        test r8d, r8d
        jz .sv_unk
    .sv_ac_addlv_ok:
        mov ecx, tbl.MN_SADDLV
        test r9d, r9d
        jz .sv_ac_lv_go
        mov ecx, tbl.MN_UADDLV
    .sv_ac_lv_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r10d + t.RC_H]            // dst: H(sz=0), S(sz=1), D(sz=2)
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        lea ecx, [r10d * 2 + r8d + 1]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_ac_maxv:
        cmp r10d, 3
        je .sv_unk
        cmp r10d, 2
        jne .sv_ac_maxv_ok
        test r8d, r8d
        jz .sv_unk
    .sv_ac_maxv_ok:
        mov ecx, tbl.MN_SMAXV
        test r9d, r9d
        jz .sv_ac_int_go
        mov ecx, tbl.MN_UMAXV
        jmp .sv_ac_int_go
    .sv_ac_minv:
        cmp r10d, 3
        je .sv_unk
        cmp r10d, 2
        jne .sv_ac_minv_ok
        test r8d, r8d
        jz .sv_unk
    .sv_ac_minv_ok:
        mov ecx, tbl.MN_SMINV
        test r9d, r9d
        jz .sv_ac_int_go
        mov ecx, tbl.MN_UMINV
        jmp .sv_ac_int_go
    .sv_ac_addv:
        test r9d, r9d
        jnz .sv_unk
        cmp r10d, 3
        je .sv_unk
        cmp r10d, 2
        jne .sv_ac_addv_ok
        test r8d, r8d
        jz .sv_unk
    .sv_ac_addv_ok:
        mov ecx, tbl.MN_ADDV
    .sv_ac_int_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r10d + t.RC_B]            // dst: B/H/S
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        lea ecx, [r10d * 2 + r8d + 1]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_ac_fmnmv:
        test r10d, 1
        jnz .sv_unk
        mov ecx, tbl.MN_FMAXNMV
        test r10d, 2
        jz .sv_ac_fp_chk
        mov ecx, tbl.MN_FMINNMV
        jmp .sv_ac_fp_chk
    .sv_ac_fmv:
        test r10d, 1
        jnz .sv_unk
        mov ecx, tbl.MN_FMAXV
        test r10d, 2
        jz .sv_ac_fp_chk
        mov ecx, tbl.MN_FMINV
    .sv_ac_fp_chk:
        test r9d, r9d
        jz .sv_ac_fp16
        test r8d, r8d
        jz .sv_unk                          // 4s only (Q=1, U=1)
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_S
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_ac_fp16:
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_H
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        lea ecx, [r8d + t.ARR_4H]
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    // ---- AdvSIMD Three-Different ----
    .sv_3diff:
        mov r11d, r12d
        shr r11d, 12
        and r11d, 15                        // opcode (0..15)
        lea rax, [rel tbl.tbl_s3d_u0]
        test r9d, r9d
        jz .sv_3d_ld
        lea rax, [rel tbl.tbl_s3d_u1]
    .sv_3d_ld:
        movzx ecx, word [rax + r11 * 2]
        test ecx, ecx
        jz .sv_unk
        // Narrowing ops (addhn=4, subhn=6): dst=(size,Q), src1=src2=(size+1, 1)
        // Widening ops (addw=1, subw=3): dst=src1=(size+1, 1), src2=(size, Q)
        // Long ops (0,2,5,7,8,9,10,11,12,13,14): dst=(size+1, 1), src1=src2=(size, Q)
        // PMULL (U=0, op=14): size=0 (8b->8h) or size=3 (1d/2d->1q, FEAT_AES)
        cmp r11d, 14
        jne .sv_3d_npm
        cmp r10d, 3
        je .sv_3d_pmull64
        test r10d, r10d
        jnz .sv_unk
        jmp .sv_3d_long
    .sv_3d_pmull64:
        or qword [rbx + t.A64Insn.feature], t.FEAT_AES
        add ecx, r8d                        // pmull / pmull2
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_1Q
        mov edx, t.LANE_NONE
        call _add_vreg
        lea edx, [r8d + t.ARR_1D]
        push rdx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3d_npm:
        cmp r10d, 3
        je .sv_unk
        cmp r11d, 4
        je .sv_3d_narrow
        cmp r11d, 6
        je .sv_3d_narrow
        cmp r11d, 1
        je .sv_3d_wide
        cmp r11d, 3
        je .sv_3d_wide
        // sqdmlal(9), sqdmlsl(11), sqdmull(13) require size in {1, 2} (not 0!)
        cmp r11d, 9
        je .sv_3d_no0
        cmp r11d, 11
        je .sv_3d_no0
        cmp r11d, 13
        jne .sv_3d_long
    .sv_3d_no0:
        test r10d, r10d
        jz .sv_unk
    .sv_3d_long:
        // Handle SMULL/UMULL/SQDMLAL/SQDMLSL/SQDMULL where *2 is not always +1
        test r8d, r8d
        jz .sv_3dl_m
        cmp ecx, tbl.MN_SMULL
        jne .sv_3dl_c1
        mov ecx, tbl.MN_SMULL2
        jmp .sv_3dl_m
    .sv_3dl_c1:
        cmp ecx, tbl.MN_UMULL
        jne .sv_3dl_c2
        mov ecx, tbl.MN_UMULL2
        jmp .sv_3dl_m
    .sv_3dl_c2:
        cmp ecx, tbl.MN_SQDMLAL
        jne .sv_3dl_c3
        mov ecx, tbl.MN_SQDMLAL2
        jmp .sv_3dl_m
    .sv_3dl_c3:
        cmp ecx, tbl.MN_SQDMLSL
        jne .sv_3dl_c4
        mov ecx, tbl.MN_SQDMLSL2
        jmp .sv_3dl_m
    .sv_3dl_c4:
        cmp ecx, tbl.MN_SQDMULL
        jne .sv_3dl_c5
        mov ecx, tbl.MN_SQDMULL2
        jmp .sv_3dl_m
    .sv_3dl_c5:
        add ecx, 1
    .sv_3dl_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r10d + 1]
        lea ecx, [eax * 2 + 2]              // dst: (size+1, Q=1)
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea edx, [r10d * 2 + r8d + 1]       // src: (size, Q)
        push rdx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3d_wide:
        add ecx, r8d
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r10d + 1]
        lea ecx, [eax * 2 + 2]
        push rcx
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r10d * 2 + r8d + 1]
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .sv_3d_narrow:
        add ecx, r8d
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea ecx, [r10d * 2 + r8d + 1]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea eax, [r10d + 1]
        lea ecx, [eax * 2 + 2]
        push rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    // ---- bit 24 == 1: Modified Imm / Shift Imm / Indexed Element ----
    .sv_b24_1:
        test r12d, 0x400                    // bit 10: 0=indexed elem, 1=mod-imm/shift-imm
        jz .sv_idx_elem
        // Both Modified Imm and Shift by Imm require bit 23 == 0!
        test r12d, 0x00800000
        jnz .sv_unk
        mov eax, r12d
        shr eax, 19
        and eax, 15                         // immh = bits[22:19]
        test eax, eax
        jz .sv_mod_imm
        jmp .sv_shift_imm

    // ---- AdvSIMD Modified Immediate (MOVI / MVNI / ORR / BIC / FMOV) ----
    .sv_mod_imm:
        // op = bit29 (r9d), cmode = bits[15:12], o2 = bit 11, abc = bits[18:16], defgh = bits[9:5]
        mov r11d, r12d
        shr r11d, 12
        and r11d, 15                        // cmode
        // Check o2 (bit 11): only valid for FMOV FP16 (o2=1, op=0, cmode=15)
        test r12d, 0x800
        jz .sv_mi_o2_0
        test r9d, r9d
        jnz .sv_unk
        cmp r11d, 15
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov eax, r12d
        shr eax, 16
        and eax, 7
        shl eax, 5
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        or eax, ecx
        push rax
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        lea ecx, [r8d + t.ARR_4H]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        jmp .sv_mi_fp_emit
    .sv_mi_o2_0:
        mov eax, r12d
        shr eax, 16
        and eax, 7                          // abc
        shl eax, 5
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31                         // defgh
        or eax, ecx                         // imm8 (abcdefgh)
        push rax                            // save imm8

        // Check MOVI 64-bit: op=1, cmode=1110 (14) -> expand 8 bits to 64-bit bytes!
        cmp r11d, 14
        jne .sv_mi_n64
        test r9d, r9d
        jz .sv_mi_b8
        // Expand imm8 bits to 8 bytes (each bit -> 0xFF or 0x00)
        pop rcx                             // imm8
        xor rax, rax
        mov edx, 8
    .sv_mi_e64:
        shl rax, 8
        test ecx, 0x80
        jz .sv_mi_e64z
        or al, 0xFF
    .sv_mi_e64z:
        shl ecx, 1
        sub edx, 1
        jnz .sv_mi_e64
        push rax
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOVI
        test r8d, r8d
        jz .sv_mi_64d
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        jmp .sv_mi_64imm
    .sv_mi_64d:
        mov eax, t.RC_D
        mov ecx, r12d
        and ecx, 31
        call _add_reg
    .sv_mi_64imm:
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .sv_mi_b8:
        // op=0, cmode=14: MOVI vD.8b/16b, #imm8
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOVI
        lea ecx, [r8d + t.ARR_8B]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .sv_mi_n64:
        // FMOV vec: cmode == 15
        cmp r11d, 15
        jne .sv_mi_int
        test r9d, r9d
        jz .sv_mi_f32
        // op=1, cmode=15: Q must be 1 -> FMOV vD.2d, #fpimm8
        test r8d, r8d
        jz .sv_mi_pop_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        jmp .sv_mi_fp_emit
    .sv_mi_f32:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
    .sv_mi_fp_emit:
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .sv_mi_int:
        // cmode 0..13:
        //   0..7: 32-bit (2s/4s): bit0=0 -> MOVI(op=0)/MVNI(op=1), bit0=1 -> ORR(op=0)/BIC(op=1); lsl #(cmode>>1)*8
        //   8..11: 16-bit (4h/8h): bit0=0 -> MOVI/MVNI, bit0=1 -> ORR/BIC; lsl #((cmode-8)>>1)*8
        //   12..13: 32-bit MSL: MOVI(op=0)/MVNI(op=1), msl #(8 or 16)
        cmp r11d, 12
        jae .sv_mi_msl
        cmp r11d, 8
        jae .sv_mi_16
        // 32-bit LSL
        lea edx, [r8d + t.ARR_2S]
        mov esi, r11d
        shr esi, 1
        shl esi, 3                          // shift = 0, 8, 16, 24
        jmp .sv_mi_sel_mn
    .sv_mi_16:
        lea edx, [r8d + t.ARR_4H]
        mov esi, r11d
        sub esi, 8
        shr esi, 1
        shl esi, 3                          // shift = 0, 8
    .sv_mi_sel_mn:
        test r11d, 1
        jnz .sv_mi_or_bic
        mov ecx, tbl.MN_MOVI
        test r9d, r9d
        jz .sv_mi_emit_lsl
        mov ecx, tbl.MN_MVNI
        jmp .sv_mi_emit_lsl
    .sv_mi_or_bic:
        mov ecx, tbl.MN_ORR
        test r9d, r9d
        jz .sv_mi_emit_lsl
        mov ecx, tbl.MN_BIC
    .sv_mi_emit_lsl:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        test esi, esi
        jz .sv_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], sil
        xor eax, eax
        ret

    .sv_mi_msl:
        mov ecx, tbl.MN_MOVI
        test r9d, r9d
        jz .sv_mi_msl_m
        mov ecx, tbl.MN_MVNI
    .sv_mi_msl_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        mov byte [rdi + t.A64Operand.shift_type], t.SH_MSL
        mov eax, 8
        cmp r11d, 12
        je .sv_mi_msl_s
        mov eax, 16
    .sv_mi_msl_s:
        mov byte [rdi + t.A64Operand.shift_amt], al
        xor eax, eax
        ret

    .sv_mi_pop_unk:
        add rsp, 8
        jmp .sv_unk

    // ---- AdvSIMD Shift by Immediate ----
    .sv_shift_imm:
        // eax = immh (1..15), immb = bits[18:16], opcode = bits[15:11]
        bsr esi, eax                        // esz = 0(B), 1(H), 2(S), 3(D)
        mov edx, r12d
        shr edx, 16
        and edx, 7                          // immb
        shl eax, 3
        or eax, edx                         // immh:immb (7 bits)
        mov r11d, r12d
        shr r11d, 11
        and r11d, 31                        // opcode

        // Compute shift_right = (16 << esz) - immh:immb; shift_left = immh:immb - (8 << esz)
        mov ecx, esi
        mov edx, 8
        shl edx, cl                         // 8, 16, 32, 64
        mov r10d, edx
        add r10d, edx                       // 16, 32, 64, 128
        sub r10d, eax                       // shift_right (1..esize)
        sub eax, edx                        // shift_left (0..esize-1)

        // Check same-size right shifts (op 0,2,4,6,8 -> sshr/ushr, ssra/usra, srshr/urshr, srsra/ursra, sri)
        // Same-size left shifts (op 10=shl, 12=sqshlu, 14=sqshl/uqshl, 10 U=1=sli)
        cmp esi, 3
        jne .sv_sh_szok
        test r8d, r8d
        jz .sv_unk                          // 1d invalid on vector shift
    .sv_sh_szok:
        test r11d, r11d
        je .sv_sh_shr
        cmp r11d, 2
        je .sv_sh_sra
        cmp r11d, 4
        je .sv_sh_rshr
        cmp r11d, 6
        je .sv_sh_rsra
        cmp r11d, 8
        je .sv_sh_sri
        cmp r11d, 10
        je .sv_sh_shl_sli
        cmp r11d, 12
        je .sv_sh_sqshlu
        cmp r11d, 14
        je .sv_sh_sqshl
        // Narrowing right shifts (esz 0..2): 16=shrn, 17=rshrn, 18=sqshrun, 19=sqrshrun, 20=sqshrn/uqshrn, 21=sqrshrn/uqrshrn
        cmp r11d, 16
        jb .sv_sh_chk_long
        cmp r11d, 21
        jbe .sv_sh_narrow
    .sv_sh_chk_long:
        // Long left shifts (esz 0..2): op=20? No, SSHLL/USHLL is op=20 (U=0/1)! Wait: SQSHRN is op=18, SSHLL is op=20!
        // Let's check exact opcodes:
        // 0:SSHR/USHR, 2:SSRA/USRA, 4:SRSHR/URSHR, 6:SRSRA/URSRA, 8:SRI(U=1), 10:SHL(U=0)/SLI(U=1),
        // 12:SQSHLU(U=1), 14:SQSHL(U=0)/UQSHL(U=1), 16:SHRN(U=0)/SQSHRUN(U=1), 17:RSHRN(U=0)/SQRSHRUN(U=1),
        // 18:SQSHRN(U=0)/UQSHRN(U=1), 19:SQRSHRN(U=0)/UQRSHRN(U=1), 20:SSHLL(U=0)/USHLL(U=1),
        // 28:SCVTF(U=0)/UCVTF(U=1), 31:FCVTZS(U=0)/FCVTZU(U=1)
        cmp r11d, 28
        je .sv_sh_cvtf
        cmp r11d, 31
        je .sv_sh_fcvtz
        jmp .sv_unk

    .sv_sh_shr:
        mov ecx, tbl.MN_SSHR
        test r9d, r9d
        jz .sv_sh_remit
        mov ecx, tbl.MN_USHR
        jmp .sv_sh_remit
    .sv_sh_sra:
        mov ecx, tbl.MN_SSRA
        test r9d, r9d
        jz .sv_sh_remit
        mov ecx, tbl.MN_USRA
        jmp .sv_sh_remit
    .sv_sh_rshr:
        mov ecx, tbl.MN_SRSHR
        test r9d, r9d
        jz .sv_sh_remit
        mov ecx, tbl.MN_URSHR
        jmp .sv_sh_remit
    .sv_sh_rsra:
        mov ecx, tbl.MN_SRSRA
        test r9d, r9d
        jz .sv_sh_remit
        mov ecx, tbl.MN_URSRA
        jmp .sv_sh_remit
    .sv_sh_sri:
        test r9d, r9d
        jz .sv_unk
        mov ecx, tbl.MN_SRI
    .sv_sh_remit:
        mov eax, r10d                       // shift_right
        jmp .sv_sh_emit_same
    .sv_sh_shl_sli:
        mov ecx, tbl.MN_SHL
        test r9d, r9d
        jz .sv_sh_emit_same
        mov ecx, tbl.MN_SLI
        jmp .sv_sh_emit_same
    .sv_sh_sqshlu:
        test r9d, r9d
        jz .sv_unk
        mov ecx, tbl.MN_SQSHLU
        jmp .sv_sh_emit_same
    .sv_sh_sqshl:
        mov ecx, tbl.MN_SQSHL
        test r9d, r9d
        jz .sv_sh_emit_same
        mov ecx, tbl.MN_UQSHL
    .sv_sh_emit_same:
        push rax                            // shift amount
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [esi * 2 + r8d + 1]
        push rdx
        mov eax, r12d
        and eax, 31
        mov ecx, edx
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sv_sh_narrow:
        cmp esi, 3
        je .sv_unk
        cmp r11d, 20
        je .sv_sh_long
        cmp r11d, 21
        je .sv_unk
        // 16: SHRN(U=0)/SQSHRUN(U=1), 17: RSHRN/SQRSHRUN, 18: SQSHRN/UQSHRN, 19: SQRSHRN/UQRSHRN
        mov ecx, tbl.MN_SHRN
        test r9d, r9d
        jnz .sv_shn_u1
        cmp r11d, 16
        je .sv_shn_go
        mov ecx, tbl.MN_RSHRN
        cmp r11d, 17
        je .sv_shn_go
        mov ecx, tbl.MN_SQSHRN
        cmp r11d, 18
        je .sv_shn_go
        mov ecx, tbl.MN_SQRSHRN
        jmp .sv_shn_go
    .sv_shn_u1:
        mov ecx, tbl.MN_SQSHRUN
        cmp r11d, 16
        je .sv_shn_go
        mov ecx, tbl.MN_SQRSHRUN
        cmp r11d, 17
        je .sv_shn_go
        mov ecx, tbl.MN_UQSHRN
        cmp r11d, 18
        je .sv_shn_go
        mov ecx, tbl.MN_UQRSHRN
    .sv_shn_go:
        add ecx, r8d                        // +1 for *2 when Q==1
        mov word [rbx + t.A64Insn.mnemonic], cx
        push r10                            // shift_right
        lea ecx, [esi * 2 + r8d + 1]        // dst: (esz, Q)
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea eax, [esi + 1]
        lea ecx, [eax * 2 + 2]              // src: (esz+1, Q=1)
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sv_sh_long:
        // SSHLL/USHLL (llvm-objdump prints sshll/ushll even when shift==0)
        push rax                            // shift_left
        mov ecx, tbl.MN_SSHLL
        test r9d, r9d
        jz .sv_shl_m
        mov ecx, tbl.MN_USHLL
    .sv_shl_m:
        add ecx, r8d
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [esi + 1]
        lea ecx, [eax * 2 + 2]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [esi * 2 + r8d + 1]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret
    .sv_sh_xtl:
        mov ecx, tbl.MN_SXTL
        test r9d, r9d
        jz .sv_shx_m
        mov ecx, tbl.MN_UXTL
    .sv_shx_m:
        add ecx, r8d
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [esi + 1]
        lea ecx, [eax * 2 + 2]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [esi * 2 + r8d + 1]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .sv_sh_cvtf:
        cmp esi, 1
        jb .sv_unk
        mov ecx, tbl.MN_SCVTF
        test r9d, r9d
        jz .sv_sh_remit
        mov ecx, tbl.MN_UCVTF
        jmp .sv_sh_remit
    .sv_sh_fcvtz:
        cmp esi, 1
        jb .sv_unk
        mov ecx, tbl.MN_FCVTZS
        test r9d, r9d
        jz .sv_sh_remit
        mov ecx, tbl.MN_FCVTZU
        jmp .sv_sh_remit

    // ---- AdvSIMD Vector x Indexed Element ----
    .sv_idx_elem:
        // U=bit29, size=bits[23:22], L=bit21, M=bit20, Rm=bits[19:16], opcode=bits[15:12], H=bit11
        mov r11d, r12d
        shr r11d, 12
        and r11d, 15                        // opcode (0..15)
        mov eax, r12d
        shr eax, 16
        and eax, 15                         // Rm (low 4 bits; M=bit20 is high bit for S/D)
        mov ecx, r12d
        shr ecx, 20
        and ecx, 1                          // M
        mov edx, r12d
        shr edx, 21
        and edx, 1                          // L
        mov esi, r12d
        shr esi, 11
        and esi, 1                          // H

        // Check SDOT/UDOT by element (op=14, size=2 -> 4b element!)
        cmp r11d, 14
        je .sv_ie_dot
        // Check USDOT(U=0,sz=2)/SUDOT(U=0,sz=0)/BFDOT(U=0,sz=1)/BFMLALB(U=0,sz=3,Q=0)/BFMLALT(U=0,sz=3,Q=1) on op=15
        cmp r11d, 15
        jne .sv_ie_not_op15
        test r9d, r9d
        jnz .sv_ie_rdm                      // U=1, op=15 -> SQRDMLSH
        cmp r10d, 2
        je .sv_ie_usdot
        test r10d, r10d
        je .sv_ie_sudot
        cmp r10d, 1
        je .sv_ie_bfdot
        // U=0, size=3, op=15 -> BFMLALB (Q=0) / BFMLALT (Q=1)
        jmp .sv_ie_bfmlal
    .sv_ie_not_op15:
        test r9d, r9d
        jnz .sv_ie_u1
        // U == 0:
        //   op=0: sz=0->fdot(.4b), sz=1->fdot(.2b), sz=2->fmlal, sz=3->fmlalb/t
        //   op=1,5,9: fmla/fmls/fmul (sz=0:FP16, sz=2:FP32, sz=3:FP64); sz=1,op=9 -> fdot(.2h)
        //   op=2,3,6,7,10,11: widening smlal/sqdmlal/smlsl/sqdmlsl/smull/sqdmull (+Q for *2)
        //   op=4: sz=2->fmlsl
        //   op=8,12,13: mul/sqdmulh/sqrdmulh
        test r11d, r11d
        je .sv_ie_u0_op0
        cmp r11d, 4
        je .sv_ie_fmlsl_u0
        cmp r11d, 2
        je .sv_ie_wide
        cmp r11d, 3
        je .sv_ie_wide
        cmp r11d, 6
        je .sv_ie_wide
        cmp r11d, 7
        je .sv_ie_wide
        cmp r11d, 10
        je .sv_ie_wide
        cmp r11d, 11
        je .sv_ie_wide
        cmp r11d, 8
        je .sv_ie_int_same
        cmp r11d, 12
        je .sv_ie_int_same
        cmp r11d, 13
        je .sv_ie_int_same
        cmp r11d, 1
        je .sv_ie_fp_same
        cmp r11d, 5
        je .sv_ie_fp_same
        cmp r11d, 9
        je .sv_ie_u0_op9
        jmp .sv_unk
    .sv_ie_u1:
        // U == 1:
        //   op=0,4: mla/mls
        //   op=1,3,5,7: fcmla (#0/#90/#180/#270)
        //   op=2,6,10: widening umlal/umlsl/umull (+Q for *2)
        //   op=8: sz=2->fmlal2, sz=0->fmlallbb/tb, sz=1->fmlallbt/tt
        //   op=9: fmulx (sz=0:FP16, sz=2:FP32, sz=3:FP64)
        //   op=12: sz=2->fmlsl2
        //   op=13: sqrdmlah
        test r11d, r11d
        je .sv_ie_int_same
        cmp r11d, 4
        je .sv_ie_int_same
        cmp r11d, 1
        je .sv_ie_fcmla
        cmp r11d, 3
        je .sv_ie_fcmla
        cmp r11d, 5
        je .sv_ie_fcmla
        cmp r11d, 7
        je .sv_ie_fcmla
        cmp r11d, 2
        je .sv_ie_wide
        cmp r11d, 6
        je .sv_ie_wide
        cmp r11d, 10
        je .sv_ie_wide
        cmp r11d, 8
        je .sv_ie_u1_op8
        cmp r11d, 12
        je .sv_ie_fmlsl2
        cmp r11d, 9
        je .sv_ie_fmulx
        cmp r11d, 13
        je .sv_ie_rdm
        jmp .sv_unk

    .sv_ie_sudot:
        or qword [rbx + t.A64Insn.feature], t.FEAT_I8MM
        mov ecx, tbl.MN_SUDOT
        jmp .sv_ied_go

    .sv_ie_bfdot:
        or qword [rbx + t.A64Insn.feature], t.FEAT_BF16
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFDOT
        // reg_m = bits[19:16] (0..15? No: M:Rm = bits[20:16]? Wait: check bfdot M bit!)
        // In 4f46fae4: M=0, Rm=6 -> v6.2h[2] (H=1,L=0). M:Rm is 5 bits (0..31) or 4 bits?
        // Arm ARM BFDOT (by element): Rm is 4 bits (bits[19:16]), M is bit 20 -> 5-bit Vm? No, bits[19:16] is Rm (0..15), M is bit 20 -> Vm = (M<<4)|Rm? Wait: check H:L!
        // In 4f46fae4: bits[21:16] = 000110 (L=0, M=0, Rm=6), bit11=1 (H=1) => lane = (H<<1)|L = 2, Vm = (M<<4)|Rm!
        shl ecx, 4
        or eax, ecx
        lea esi, [esi * 2 + edx]
        push rsi
        push rax
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_4H]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_2H
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_bfmlal:
        // U=0, sz=3, op=15: BFMLALB (Q=0) / BFMLALT (Q=1): vD.4s, vN.8h, vM.h[H:L:M]
        or qword [rbx + t.A64Insn.feature], t.FEAT_BF16
        mov edi, tbl.MN_BFMLALB
        test r8d, r8d
        jz .sv_ie_bfml_m
        mov edi, tbl.MN_BFMLALT
    .sv_ie_bfml_m:
        mov word [rbx + t.A64Insn.mnemonic], di
        lea esi, [esi * 2 + edx]
        lea esi, [esi * 2 + ecx]            // lane = H:L:M (0..7), Vm = Rm (0..15)
        push rsi
        push rax
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_H
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_u0_op0:
        test r10d, r10d
        jz .sv_ie_fdot4b
        cmp r10d, 1
        je .sv_ie_fdot2b
        cmp r10d, 2
        je .sv_ie_fmlal_u0
        // sz=3: FMLALB (Q=0) / FMLALT (Q=1) FP8 -> vD.8h, vN.16b, vM.b[H:L:M:Rm3?]
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov edi, tbl.MN_FMLALB
        test r8d, r8d
        jz .sv_ie_fp8ml_m
        mov edi, tbl.MN_FMLALT
    .sv_ie_fp8ml_m:
        mov word [rbx + t.A64Insn.mnemonic], di
        // Vm = Rm[2:0] (0..7), lane = (H<<3)|(L<<2)|(M<<1)|Rm[3]
        mov r11d, eax
        shr r11d, 3
        and eax, 7
        lea esi, [esi * 2 + edx]
        lea esi, [esi * 2 + ecx]
        lea esi, [esi * 2 + r11d]
        push rsi
        push rax
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_8H
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_B
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_fdot4b:
        // U=0, sz=0, op=0: FDOT vD.2s/4s, vN.8b/16b, vM.4b[H:L], Vm=Rm[3:0] (M must be 0? No, check M!)
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov ecx, tbl.MN_FDOT
        jmp .sv_ied_go

    .sv_ie_fdot2b:
        // U=0, sz=1, op=0: FDOT vD.4h/8h, vN.8b/16b, vM.2b[H:L:M], Vm=Rm (0..15)
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FDOT
        lea esi, [esi * 2 + edx]
        lea esi, [esi * 2 + ecx]            // H:L:M (0..7)
        push rsi
        push rax
        lea ecx, [r8d + t.ARR_4H]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_8B]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_2B
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_u0_op9:
        cmp r10d, 1
        jne .sv_ie_fp_same
        // U=0, sz=1, op=9: FDOT (FP16->FP32) vD.2s/4s, vN.4h/8h, vM.2h[H:L]
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FDOT
        shl ecx, 4
        or eax, ecx
        lea esi, [esi * 2 + edx]
        push rsi
        push rax
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_4H]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_2H
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_fmlal_u0:
        mov edi, tbl.MN_FMLAL
        jmp .sv_ie_fmlal_go
    .sv_ie_fmlsl_u0:
        cmp r10d, 2
        jne .sv_unk
        mov edi, tbl.MN_FMLSL
        jmp .sv_ie_fmlal_go
    .sv_ie_u1_op8:
        cmp r10d, 2
        je .sv_ie_fmlal2
        cmp r10d, 1
        ja .sv_unk
        // FP8 FMLALLBB/BT/TB/TT: sz=0 (Q=0:BB, Q=1:TB), sz=1 (Q=0:BT, Q=1:TT)
        or dword [rbx + t.A64Insn.feature + 4], t.FEAT_FP8 >> 32
        lea edi, [r8d * 2 + r10d + tbl.MN_FMLALLBB]
        mov word [rbx + t.A64Insn.mnemonic], di
        mov r11d, eax
        shr r11d, 3
        and eax, 7
        lea esi, [esi * 2 + edx]
        lea esi, [esi * 2 + ecx]
        lea esi, [esi * 2 + r11d]
        push rsi
        push rax
        mov eax, r12d
        and eax, 31
        mov ecx, t.ARR_4S
        mov edx, t.LANE_NONE
        call _add_vreg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_16B
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_B
        call _add_vreg
        xor eax, eax
        ret
    .sv_ie_fmlal2:
        mov edi, tbl.MN_FMLAL2
        jmp .sv_ie_fmlal_go
    .sv_ie_fmlsl2:
        cmp r10d, 2
        jne .sv_unk
        mov edi, tbl.MN_FMLSL2
    .sv_ie_fmlal_go:
        // FMLAL/FMLAL2/FMLSL/FMLSL2: vD.2s/4s, vN.2h/4h, vM.h[H:L:M], Vm=Rm(0..15)
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov word [rbx + t.A64Insn.mnemonic], di
        lea esi, [esi * 2 + edx]
        lea esi, [esi * 2 + ecx]
        push rsi
        push rax
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        mov ecx, t.ARR_2H
        test r8d, r8d
        jz .sv_ie_fmlal_vn
        mov ecx, t.ARR_4H
    .sv_ie_fmlal_vn:
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax
        pop rdx
        mov ecx, t.ARR_H
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_fcmla:
        // U=1, op in {1,3,5,7}: FCMLA vD, vN, vM.h/s[lane], #rot (0/90/180/270)
        // size==1 (H): Q=0->4h, Q=1->8h, Vm=Rm(0..15), lane=(H<<1)|L? Wait: M:H:L!
        //   In 6f585b38 (fcmla v24.8h, v25.8h, v24.h[2], #180):
        //   bits[21:16] = 011000 (L=0, M=1, Rm=8 => Vm=24!), bit11=1 (H=1) -> lane = (H<<1)|L = 2!
        // size==2 (S): Q=1 only (4s), Vm=(M<<4)|Rm, lane=H (L must be 0!)
        or qword [rbx + t.A64Insn.feature], t.FEAT_FCMA
        cmp r10d, 1
        je .sv_ie_fc_h
        cmp r10d, 2
        jne .sv_unk
        test r8d, r8d
        jz .sv_unk
        test edx, edx
        jnz .sv_unk
        shl ecx, 4
        or eax, ecx
        mov edx, esi                        // lane = H
        mov esi, t.ARR_S
        jmp .sv_ie_fc_emit
    .sv_ie_fc_h:
        // Arm ARM: FCMLA .4h (Q==0) requires H==0 (only 2 complex pairs: [0],[1])
        test r8d, r8d
        jnz .sv_ie_fc_h_ok
        test esi, esi
        jnz .sv_unk
    .sv_ie_fc_h_ok:
        shl ecx, 4
        or eax, ecx
        lea edx, [esi * 2 + edx]            // lane = (H<<1)|L
        mov esi, t.ARR_H
    .sv_ie_fc_emit:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCMLA
        push r11                            // op (1,3,5,7) -> rot = ((op-1)/2)*90
        push rax                            // Vm
        push rsi                            // elem_arr
        push rdx                            // lane
        lea ecx, [r10d * 2 + r8d + 1]
        push rcx
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rdx                             // lane
        pop rcx                             // elem_arr
        pop rax                             // Vm
        call _add_vreg
        pop rax                             // op
        shr eax, 1                          // 0..3
        imul eax, eax, 90
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sv_ie_wide:
        // Widening vector-by-element: size in {1=H->S, 2=S->D}
        // U=0: 2=smlal, 3=sqdmlal, 6=smlsl, 7=sqdmlsl, 10=smull, 11=sqdmull (+Q for *2)
        // U=1: 2=umlal, 6=umlsl, 10=umull (+Q for *2)
        cmp r10d, 1
        jb .sv_unk
        cmp r10d, 2
        ja .sv_unk
        test r9d, r9d
        jnz .sv_iew_u1
        mov edi, tbl.MN_SMLAL
        mov r9d, tbl.MN_SMLAL2
        cmp r11d, 2
        je .sv_iew_q
        mov edi, tbl.MN_SQDMLAL
        mov r9d, tbl.MN_SQDMLAL2
        cmp r11d, 3
        je .sv_iew_q
        mov edi, tbl.MN_SMLSL
        mov r9d, tbl.MN_SMLSL2
        cmp r11d, 6
        je .sv_iew_q
        mov edi, tbl.MN_SQDMLSL
        mov r9d, tbl.MN_SQDMLSL2
        cmp r11d, 7
        je .sv_iew_q
        mov edi, tbl.MN_SMULL
        mov r9d, tbl.MN_SMULL2
        cmp r11d, 10
        je .sv_iew_q
        mov edi, tbl.MN_SQDMULL
        mov r9d, tbl.MN_SQDMULL2
        jmp .sv_iew_q
    .sv_iew_u1:
        mov edi, tbl.MN_UMLAL
        mov r9d, tbl.MN_UMLAL2
        cmp r11d, 2
        je .sv_iew_q
        mov edi, tbl.MN_UMLSL
        mov r9d, tbl.MN_UMLSL2
        cmp r11d, 6
        je .sv_iew_q
        mov edi, tbl.MN_UMULL
        mov r9d, tbl.MN_UMULL2
    .sv_iew_q:
        test r8d, r8d
        jz .sv_iew_mset
        mov edi, r9d
    .sv_iew_mset:
        mov word [rbx + t.A64Insn.mnemonic], di
        cmp r10d, 1
        je .sv_iew_h
        // S -> D: Vm=(M<<4)|Rm, lane=(H<<1)|L, dst=2d, src=2s/4s, elem=.s
        shl ecx, 4
        or eax, ecx
        lea edx, [esi * 2 + edx]
        mov esi, t.ARR_S
        jmp .sv_iew_emit
    .sv_iew_h:
        // H -> S: Vm=Rm(0..15), lane=(H<<2)|(L<<1)|M, dst=4s, src=4h/8h, elem=.h
        lea edx, [esi * 2 + edx]
        lea edx, [edx * 2 + ecx]
        mov esi, t.ARR_H
    .sv_iew_emit:
        push rax                            // Vm
        push rsi                            // elem_arr
        push rdx                            // lane
        // dst: (size+1, Q=1) -> 4s (r10d=1) or 2d (r10d=2)
        lea eax, [r10d + 1]
        lea ecx, [eax * 2 + 2]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        // src: (size, Q) -> 4h/8h or 2s/4s
        lea ecx, [r10d * 2 + r8d + 1]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rdx
        pop rcx
        pop rax
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_dot:
        cmp r10d, 2
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_DOTPROD
        mov ecx, tbl.MN_SDOT
        test r9d, r9d
        jz .sv_ied_go
        mov ecx, tbl.MN_UDOT
    .sv_ied_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        // reg_m = bits[20:16] (0..31), lane = (H<<1)|L
        mov eax, r12d
        shr eax, 16
        and eax, 31
        lea esi, [esi * 2 + edx]
        push rsi
        push rax
        lea ecx, [r8d + t.ARR_2S]
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        lea ecx, [r8d + t.ARR_8B]
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rax                             // reg_m (0..31)
        pop rdx                             // lane (0..3)
        mov ecx, t.ARR_4B
        call _add_vreg
        xor eax, eax
        ret

    .sv_ie_usdot:
        cmp r10d, 2
        jne .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_I8MM
        mov ecx, tbl.MN_USDOT
        jmp .sv_ied_go

    .sv_ie_int_same:
        // size must be 1 (H) or 2 (S)
        cmp r10d, 1
        jb .sv_unk
        cmp r10d, 2
        ja .sv_unk
        mov edi, tbl.MN_MLA
        test r11d, r11d
        jz .sv_ie_same_go
        mov edi, tbl.MN_MLS
        cmp r11d, 4
        je .sv_ie_same_go
        mov edi, tbl.MN_MUL
        cmp r11d, 8
        je .sv_ie_same_go
        mov edi, tbl.MN_SQDMULH
        cmp r11d, 12
        je .sv_ie_same_go
        mov edi, tbl.MN_SQRDMULH
        jmp .sv_ie_same_go

    .sv_ie_rdm:
        cmp r10d, 1
        jb .sv_unk
        cmp r10d, 2
        ja .sv_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_RDM
        mov edi, tbl.MN_SQRDMLAH
        cmp r11d, 13
        je .sv_ie_same_go
        mov edi, tbl.MN_SQRDMLSH
        jmp .sv_ie_same_go

    .sv_ie_fp_same:
        // sz=0 -> FP16 (r10d=1 for H!), sz=2 -> S, sz=3 -> D (Q=1)
        cmp r10d, 1
        je .sv_unk
        test r10d, r10d
        jnz .sv_iefp_sd
        mov r10d, 1                         // map sz=0 to H(1)
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
    .sv_iefp_sd:
        mov edi, tbl.MN_FMLA
        cmp r11d, 1
        je .sv_ie_same_go
        mov edi, tbl.MN_FMLS
        cmp r11d, 5
        je .sv_ie_same_go
        mov edi, tbl.MN_FMUL
        jmp .sv_ie_same_go

    .sv_ie_fmulx:
        cmp r10d, 1
        je .sv_unk
        test r10d, r10d
        jnz .sv_iefx_sd
        mov r10d, 1
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
    .sv_iefx_sd:
        mov edi, tbl.MN_FMULX

    .sv_ie_same_go:
        // edi = mnem, r10d = size (1=H, 2=S, 3=D), eax = Rm(low4), ecx = M, edx = L, esi = H
        cmp r10d, 3
        jne .sv_iesg_szok
        test r8d, r8d
        jz .sv_unk
    .sv_iesg_szok:
        mov word [rbx + t.A64Insn.mnemonic], di
        // Compute reg_m and lane based on size:
        // H (1): reg_m = Rm (0..15), lane = (H<<2)|(L<<1)|M
        // S (2): reg_m = (M<<4)|Rm (0..31), lane = (H<<1)|L
        // D (3): reg_m = (M<<4)|Rm (0..31), lane = H (L must be 0)
        cmp r10d, 1
        je .sv_iesg_h
        cmp r10d, 2
        je .sv_iesg_s
        test edx, edx
        jnz .sv_unk
        shl ecx, 4
        or eax, ecx                         // reg_m 0..31
        mov edx, esi                        // lane = H
        mov ecx, t.ARR_D
        jmp .sv_iesg_emit
    .sv_iesg_s:
        shl ecx, 4
        or eax, ecx
        lea edx, [esi * 2 + edx]            // lane = (H<<1)|L
        mov ecx, t.ARR_S
        jmp .sv_iesg_emit
    .sv_iesg_h:
        lea edx, [esi * 2 + edx]
        lea edx, [edx * 2 + ecx]            // lane = (H<<2)|(L<<1)|M
        mov ecx, t.ARR_H
    .sv_iesg_emit:
        push rax                            // reg_m
        push rcx                            // elem_arr
        push rdx                            // lane
        lea ecx, [r10d * 2 + r8d + 1]       // vec arr
        push rcx
        mov eax, r12d
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        pop rdx                             // lane
        pop rcx                             // elem_arr
        pop rax                             // reg_m
        call _add_vreg
        xor eax, eax
        ret

    .sv_ok:
        xor eax, eax
        ret
    .sv_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_simd_scalar (bit28==1, bit30==1, bit31==0): Scalar AdvSIMD + SHA1/256
    // =========================================================================
    _dec_simd_scalar:
        // Check Crypto SHA1/SHA256 first (U==0, bit24==0)
        mov eax, r12d
        shr eax, 24
        cmp eax, 0x5E
        jne .ss_nocr
        call _dec_crypto
        test eax, eax
        jz .ss_ok
    .ss_nocr:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_ASIMD
        mov r9d, r12d
        shr r9d, 29
        and r9d, 1                          // U
        mov r10d, r12d
        shr r10d, 22
        and r10d, 3                         // size

        test r12d, 0x01000000               // bit 24
        jnz .ss_b24_1

        // Scalar Copy (DUP/MOV): U=0, size=00, bit21=0, bits[15:10]=000001
        mov eax, r12d
        and eax, 0x20E0FC00
        cmp eax, 0x00000400
        je .ss_copy

        // Scalar Pairwise: bits[21:17]==11000, bits[11:10]==10
        mov eax, r12d
        and eax, 0x003E0C00
        cmp eax, 0x00300800
        je .ss_pairwise

        // Scalar Three-Same: bit21=1, bit10=1
        mov eax, r12d
        and eax, 0x00200400
        cmp eax, 0x00200400
        je .ss_3same

        // Scalar Two-Reg Misc: bits[21:17]==10000 or 11100 (FP16), bits[11:10]==10
        mov eax, r12d
        and eax, 0x003E0C00
        cmp eax, 0x00200800
        je .ss_2misc
        cmp eax, 0x00380800
        je .ss_2misc_fp16

        // Scalar Three-Different (U=0, bit21=1, bits[11:10]=00): sqdmlal(9), sqdmlsl(11), sqdmull(13)
        mov eax, r12d
        and eax, 0x20200C00
        cmp eax, 0x00200000
        je .ss_3diff

        // Scalar Three-Same-Extra (U=1, bit21=0, bits[15:10]=0x21/0x23): sqrdmlah, sqrdmlsh
        mov eax, r12d
        and eax, 0x2020FC00
        cmp eax, 0x20008400
        je .ss_sqrdmlah
        cmp eax, 0x20008C00
        je .ss_sqrdmlsh

        // Scalar FP16 Three-Same (bit21=0, bit22=1, bit10=1)
        mov eax, r12d
        and eax, 0x00600400
        cmp eax, 0x00400400
        je .ss_3s_fp16
        jmp .ss_unk

    .ss_3diff:
        cmp r10d, 1
        jb .ss_unk
        cmp r10d, 2
        ja .ss_unk
        mov r11d, r12d
        shr r11d, 12
        and r11d, 15
        mov ecx, tbl.MN_SQDMLAL
        cmp r11d, 9
        je .ss_3d_emit
        mov ecx, tbl.MN_SQDMLSL
        cmp r11d, 11
        je .ss_3d_emit
        mov ecx, tbl.MN_SQDMULL
        cmp r11d, 13
        jne .ss_unk
    .ss_3d_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r10d + t.RC_B + 1]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        lea eax, [r10d + t.RC_B]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        lea eax, [r10d + t.RC_B]
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .ss_sqrdmlah:
        mov ecx, tbl.MN_SQRDMLAH
        jmp .ss_rdm_go
    .ss_sqrdmlsh:
        mov ecx, tbl.MN_SQRDMLSH
    .ss_rdm_go:
        cmp r10d, 1
        jb .ss_unk
        cmp r10d, 2
        ja .ss_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_RDM
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r10d + t.RC_B]
        jmp .ss_emit_3s

    .ss_3s_fp16:
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov r11d, r12d
        shr r11d, 11
        and r11d, 31
        mov edx, t.RC_H
        test r10d, 2
        jnz .ss_3sf16_sz1
        test r9d, r9d
        jnz .ss_3sf16_01
        mov ecx, tbl.MN_FMULX
        cmp r11d, 3
        je .ss_3sf_chk
        mov ecx, tbl.MN_FCMEQ
        cmp r11d, 4
        je .ss_3sf_chk
        mov ecx, tbl.MN_FRECPS
        cmp r11d, 7
        je .ss_3sf_chk
        jmp .ss_unk
    .ss_3sf16_01:
        mov ecx, tbl.MN_FCMGE
        cmp r11d, 4
        je .ss_3sf_chk
        mov ecx, tbl.MN_FACGE
        cmp r11d, 5
        je .ss_3sf_chk
        jmp .ss_unk
    .ss_3sf16_sz1:
        test r9d, r9d
        jnz .ss_3sf16_11
        mov ecx, tbl.MN_FRSQRTS
        cmp r11d, 7
        je .ss_3sf_chk
        jmp .ss_unk
    .ss_3sf16_11:
        mov ecx, tbl.MN_FABD
        cmp r11d, 2
        je .ss_3sf_chk
        mov ecx, tbl.MN_FCMGT
        cmp r11d, 4
        je .ss_3sf_chk
        mov ecx, tbl.MN_FACGT
        cmp r11d, 5
        je .ss_3sf_chk
        jmp .ss_unk

    .ss_copy:
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // imm5
        test eax, eax
        jz .ss_unk
        bsf ecx, eax                        // tz = 0(B),1(H),2(S),3(D)
        cmp ecx, 3
        ja .ss_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        push rcx
        push rax
        lea eax, [ecx + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        pop rdx
        mov ecx, edx
        add ecx, 1
        shr eax, cl                         // idx
        lea ecx, [edx + t.ARR_B]
        mov edx, eax
        mov eax, r12d
        shr eax, 5
        and eax, 31
        call _add_vreg
        xor eax, eax
        ret

    .ss_pairwise:
        mov r11d, r12d
        shr r11d, 12
        and r11d, 31                        // opcode
        cmp r11d, 27
        je .ss_pw_addp
        cmp r11d, 12
        je .ss_pw_fmnmp
        cmp r11d, 13
        je .ss_pw_faddp
        cmp r11d, 15
        je .ss_pw_fmaxp
        jmp .ss_unk
    .ss_pw_addp:
        test r9d, r9d
        jnz .ss_unk
        cmp r10d, 3
        jne .ss_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ADDP
        mov eax, t.RC_D
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov ecx, t.ARR_2D
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret
    .ss_pw_fmnmp:
        mov ecx, tbl.MN_FMAXNMP
        test r10d, 2
        jz .ss_pw_fp
        mov ecx, tbl.MN_FMINNMP
        jmp .ss_pw_fp
    .ss_pw_faddp:
        test r10d, 2
        jnz .ss_unk
        mov ecx, tbl.MN_FADDP
        jmp .ss_pw_fp
    .ss_pw_fmaxp:
        mov ecx, tbl.MN_FMAXP
        test r10d, 2
        jz .ss_pw_fp
        mov ecx, tbl.MN_FMINP
    .ss_pw_fp:
        test r9d, r9d
        jnz .ss_pw_fp_sd
        // U=0, bit22=0 => FP16 pairwise (h, v.2h)
        test r10d, 1
        jnz .ss_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_H
        mov edx, t.ARR_2H
        jmp .ss_pw_fp_go
    .ss_pw_fp_sd:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_S
        mov edx, t.ARR_2S
        test r10d, 1
        jz .ss_pw_fp_go
        mov eax, t.RC_D
        mov edx, t.ARR_2D
    .ss_pw_fp_go:
        push rdx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rcx
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov edx, t.LANE_NONE
        call _add_vreg
        xor eax, eax
        ret

    .ss_3same:
        mov r11d, r12d
        shr r11d, 11
        and r11d, 31
        cmp r11d, 24
        jae .ss_3s_fp
        // Scalar int 3-same: ONLY valid opcodes are:
        //   all sizes (0..3): 1(sqadd/uqadd), 5(sqsub/uqsub), 9(sqshl/uqshl), 11(sqrshl/uqrshl)
        //   size==3 (D) only: 6(cmgt/cmhi), 7(cmge/cmhs), 8(sshl/ushl), 10(srshl/urshl), 16(add/sub), 17(cmtst/cmeq)
        //   size in {1,2} (H,S): 22(sqdmulh/sqrdmulh)
        cmp r11d, 1
        je .ss_3si_any
        cmp r11d, 5
        je .ss_3si_any
        cmp r11d, 9
        je .ss_3si_any
        cmp r11d, 11
        je .ss_3si_any
        cmp r11d, 22
        je .ss_3si_hs
        cmp r11d, 6
        je .ss_3si_d
        cmp r11d, 7
        je .ss_3si_d
        cmp r11d, 8
        je .ss_3si_d
        cmp r11d, 10
        je .ss_3si_d
        cmp r11d, 16
        je .ss_3si_d
        cmp r11d, 17
        jne .ss_unk
    .ss_3si_d:
        cmp r10d, 3
        jne .ss_unk
        jmp .ss_3si_any
    .ss_3si_hs:
        cmp r10d, 1
        jb .ss_unk
        cmp r10d, 2
        ja .ss_unk
    .ss_3si_any:
        lea rax, [rel tbl.tbl_s3s_u0]
        test r9d, r9d
        jz .ss_3si_ld
        lea rax, [rel tbl.tbl_s3s_u1]
    .ss_3si_ld:
        movzx ecx, word [rax + r11 * 2]
        test ecx, ecx
        jz .ss_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [r10d + t.RC_B]
        jmp .ss_emit_3s
    .ss_3s_fp:
        // Scalar FP 3-same ONLY allows:
        //   U=0, sz1=0: 27(fmulx), 28(fcmeq), 31(frecps)
        //   U=0, sz1=1: 31(frsqrts)
        //   U=1, sz1=0: 28(fcmge), 29(facge)
        //   U=1, sz1=1: 26(fabd), 28(fcmgt), 29(facgt)
        mov edx, t.RC_S
        test r10d, 1
        jz .ss_3sf_rc
        mov edx, t.RC_D
    .ss_3sf_rc:
        test r10d, 2
        jnz .ss_3sf_sz1
        test r9d, r9d
        jnz .ss_3sf_01
        mov ecx, tbl.MN_FMULX
        cmp r11d, 27
        je .ss_3sf_chk
        mov ecx, tbl.MN_FCMEQ
        cmp r11d, 28
        je .ss_3sf_chk
        mov ecx, tbl.MN_FRECPS
        cmp r11d, 31
        je .ss_3sf_chk
        jmp .ss_unk
    .ss_3sf_01:
        mov ecx, tbl.MN_FCMGE
        cmp r11d, 28
        je .ss_3sf_chk
        mov ecx, tbl.MN_FACGE
        cmp r11d, 29
        je .ss_3sf_chk
        jmp .ss_unk
    .ss_3sf_sz1:
        test r9d, r9d
        jnz .ss_3sf_11
        mov ecx, tbl.MN_FRSQRTS
        cmp r11d, 31
        je .ss_3sf_chk
        jmp .ss_unk
    .ss_3sf_11:
        mov ecx, tbl.MN_FABD
        cmp r11d, 26
        je .ss_3sf_chk
        mov ecx, tbl.MN_FCMGT
        cmp r11d, 28
        je .ss_3sf_chk
        mov ecx, tbl.MN_FACGT
        cmp r11d, 29
        jne .ss_unk
    .ss_3sf_chk:
        mov word [rbx + t.A64Insn.mnemonic], cx
    .ss_emit_3s:
        mov eax, edx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .ss_2misc:
        mov r11d, r12d
        shr r11d, 12
        and r11d, 31
        // Common scalar 2-reg misc: sqabs(7,U0), sqneg(7,U1), abs(11,U0), neg(11,U1), sqxtn/uqxtn/sqxtun(20/18), frecpe/frsqrte/frecpx
        cmp r11d, 11
        jne .ss_2m_c2
        cmp r10d, 3
        jne .ss_unk
        mov ecx, tbl.MN_ABS
        test r9d, r9d
        jz .ss_2m_abneg
        mov ecx, tbl.MN_NEG
    .ss_2m_abneg:
        mov edx, t.RC_D
        jmp .ss_2m_emit
    .ss_2m_c2:
        cmp r11d, 7
        jne .ss_2m_c3
        mov ecx, tbl.MN_SQABS
        test r9d, r9d
        jz .ss_2m_s7
        mov ecx, tbl.MN_SQNEG
    .ss_2m_s7:
        lea edx, [r10d + t.RC_B]
        jmp .ss_2m_emit
    .ss_2m_c3:
        // suqadd(3,U0), usqadd(3,U1)
        cmp r11d, 3
        jne .ss_2m_cmp0
        mov ecx, tbl.MN_SUQADD
        test r9d, r9d
        jz .ss_2m_s7
        mov ecx, tbl.MN_USQADD
        jmp .ss_2m_s7
    .ss_2m_cmp0:
        // Integer compare with #0 (size==3, D): 8(cmgt/cmge), 9(cmeq/cmle), 10(cmlt,U0)
        cmp r11d, 8
        jb .ss_2m_fp0
        cmp r11d, 10
        ja .ss_2m_fp0
        cmp r10d, 3
        jne .ss_unk
        cmp r11d, 8
        je .ss_2m_c0_8
        cmp r11d, 9
        je .ss_2m_c0_9
        test r9d, r9d
        jnz .ss_unk
        mov ecx, tbl.MN_CMLT
        jmp .ss_2m_c0_go
    .ss_2m_c0_8:
        mov ecx, tbl.MN_CMGT
        test r9d, r9d
        jz .ss_2m_c0_go
        mov ecx, tbl.MN_CMGE
        jmp .ss_2m_c0_go
    .ss_2m_c0_9:
        mov ecx, tbl.MN_CMEQ
        test r9d, r9d
        jz .ss_2m_c0_go
        mov ecx, tbl.MN_CMLE
    .ss_2m_c0_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_D
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_D
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret
    .ss_2m_fp0:
        // FP compare with #0.0 (size in {2,3} -> S/D): 12(fcmgt/fcmge), 13(fcmeq/fcmle), 14(fcmlt,U0)
        cmp r11d, 12
        jb .ss_2m_nar
        cmp r11d, 14
        ja .ss_2m_nar
        test r10d, 2
        jz .ss_unk
        mov edx, t.RC_S
        test r10d, 1
        jz .ss_2m_f0_op
        mov edx, t.RC_D
    .ss_2m_f0_op:
        cmp r11d, 12
        je .ss_2m_f0_12
        cmp r11d, 13
        je .ss_2m_f0_13
        test r9d, r9d
        jnz .ss_unk
        mov ecx, tbl.MN_FCMLT
        jmp .ss_2m_f0_go
    .ss_2m_f0_12:
        mov ecx, tbl.MN_FCMGT
        test r9d, r9d
        jz .ss_2m_f0_go
        mov ecx, tbl.MN_FCMGE
        jmp .ss_2m_f0_go
    .ss_2m_f0_13:
        mov ecx, tbl.MN_FCMEQ
        test r9d, r9d
        jz .ss_2m_f0_go
        mov ecx, tbl.MN_FCMLE
    .ss_2m_f0_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, edx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov word [rdi + t.A64Operand.flags], t.OPF_FP_ZERO
        xor eax, eax
        ret
    .ss_2m_nar:
        // sqxtun(18,U1), sqxtn(20,U0), uqxtn(20,U1) (size 0..2), fcvtxn(22,U1,sz=1)
        cmp r11d, 18
        je .ss_2m_sqxtun
        cmp r11d, 20
        je .ss_2m_xtn
        cmp r11d, 22
        je .ss_2m_fcvtxn
        // FP converts & recpe/rsqrte/recpx: op 26..31 (S/D)
        mov edx, t.RC_S
        test r10d, 1
        jz .ss_2m_fpcvt
        mov edx, t.RC_D
        jmp .ss_2m_fpcvt
    .ss_2m_sqxtun:
        test r9d, r9d
        jz .ss_unk
        mov ecx, tbl.MN_SQXTUN
        jmp .ss_2m_nar_emit
    .ss_2m_xtn:
        mov ecx, tbl.MN_SQXTN
        test r9d, r9d
        jz .ss_2m_nar_emit
        mov ecx, tbl.MN_UQXTN
    .ss_2m_nar_emit:
        cmp r10d, 2
        ja .ss_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r10d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        lea eax, [r10d + t.RC_B + 1]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .ss_2m_fcvtxn:
        test r9d, r9d
        jz .ss_unk
        cmp r10d, 1
        jne .ss_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTXN
        mov eax, t.RC_S
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_D
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .ss_2misc_fp16:
        // Scalar Two-Reg Misc FP16: bits[21:17]==11100, bit22 must be 1 (r10d in {1,3})
        test r10d, 1
        jz .ss_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
        mov r11d, r12d
        shr r11d, 12
        and r11d, 31
        mov edx, t.RC_H
        // FP16 compare with #0.0: op 12..14, sz1==1 (r10d==3)
        cmp r11d, 12
        jb .ss_unk
        cmp r11d, 14
        ja .ss_2m_fpcvt
        test r10d, 2
        jz .ss_unk
        jmp .ss_2m_f0_op

    .ss_2m_fpcvt:
        // Shared S/D/H: r11d=op(26..31), r10d bit1=sz1, r9d=U, edx=RC_H/S/D
        cmp r11d, 26
        je .ss_2m_26
        cmp r11d, 27
        je .ss_2m_27
        cmp r11d, 28
        je .ss_2m_28
        cmp r11d, 29
        je .ss_2m_29
        cmp r11d, 31
        jne .ss_unk
        test r9d, r9d
        jnz .ss_unk
        test r10d, 2
        jz .ss_unk
        mov ecx, tbl.MN_FRECPX
        jmp .ss_2m_emit
    .ss_2m_26:
        mov ecx, tbl.MN_FCVTNS
        test r10d, 2
        jz .ss_2m_su
        mov ecx, tbl.MN_FCVTPS
        jmp .ss_2m_su
    .ss_2m_27:
        mov ecx, tbl.MN_FCVTMS
        test r10d, 2
        jz .ss_2m_su
        mov ecx, tbl.MN_FCVTZS
        jmp .ss_2m_su
    .ss_2m_28:
        test r10d, 2
        jnz .ss_unk
        mov ecx, tbl.MN_FCVTAS
    .ss_2m_su:
        test r9d, r9d
        jz .ss_2m_emit
        add ecx, 1
        jmp .ss_2m_emit
    .ss_2m_29:
        test r10d, 2
        jnz .ss_2m_recp
        mov ecx, tbl.MN_SCVTF
        test r9d, r9d
        jz .ss_2m_emit
        mov ecx, tbl.MN_UCVTF
        jmp .ss_2m_emit
    .ss_2m_recp:
        mov ecx, tbl.MN_FRECPE
        test r9d, r9d
        jz .ss_2m_emit
        mov ecx, tbl.MN_FRSQRTE
    .ss_2m_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, edx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .ss_b24_1:
        // bit 10 == 0 => Scalar by Indexed Element!
        test r12d, 0x400
        jz .ss_idx_elem
        // Scalar shift by immediate (bit23==0, bit10==1, immh!=0)
        test r12d, 0x00800000
        jnz .ss_unk
        mov eax, r12d
        shr eax, 19
        and eax, 15                         // immh
        test eax, eax
        jz .ss_unk
        bsr esi, eax                        // esz 0..3
        mov edx, r12d
        shr edx, 16
        and edx, 7
        shl eax, 3
        or eax, edx                         // immh:immb
        mov r11d, r12d
        shr r11d, 11
        and r11d, 31                        // opcode
        mov ecx, esi
        mov edx, 8
        shl edx, cl
        mov r10d, edx
        add r10d, edx
        sub r10d, eax                       // shift_right
        sub eax, edx                        // shift_left

        // Narrowing shifts (esz 0..2): 16=sqshrun(U1), 17=sqrshrun(U1), 18=sqshrn/uqshrn, 19=sqrshrn/uqrshrn
        cmp r11d, 16
        je .ss_sh_narrow
        cmp r11d, 17
        je .ss_sh_narrow
        cmp r11d, 18
        je .ss_sh_narrow
        cmp r11d, 19
        je .ss_sh_narrow
        // Fixed-point FP converts (esz 1..3): 28=scvtf/ucvtf, 31=fcvtzs/fcvtzu
        cmp r11d, 28
        je .ss_sh_fpcvt
        cmp r11d, 31
        je .ss_sh_fpcvt
        // Scalar shifts on D (esz==3): sshr(0), ssra(2), srshr(4), srsra(6), sri(8,U1), shl(10,U0), sli(10,U1), sqshlu(12,U1), sqshl(14)
        cmp r11d, 12
        je .ss_sh_sqshlu
        cmp r11d, 14
        je .ss_sh_sqshl
        cmp esi, 3
        jne .ss_unk
        test r11d, r11d
        je .ss_sh_shr
        cmp r11d, 2
        je .ss_sh_sra
        cmp r11d, 4
        je .ss_sh_rshr
        cmp r11d, 6
        je .ss_sh_rsra
        cmp r11d, 8
        je .ss_sh_sri
        cmp r11d, 10
        je .ss_sh_shl
        jmp .ss_unk
    .ss_sh_shr:
        mov ecx, tbl.MN_SSHR
        test r9d, r9d
        jz .ss_sh_rgo
        mov ecx, tbl.MN_USHR
        jmp .ss_sh_rgo
    .ss_sh_sra:
        mov ecx, tbl.MN_SSRA
        test r9d, r9d
        jz .ss_sh_rgo
        mov ecx, tbl.MN_USRA
        jmp .ss_sh_rgo
    .ss_sh_rshr:
        mov ecx, tbl.MN_SRSHR
        test r9d, r9d
        jz .ss_sh_rgo
        mov ecx, tbl.MN_URSHR
        jmp .ss_sh_rgo
    .ss_sh_rsra:
        mov ecx, tbl.MN_SRSRA
        test r9d, r9d
        jz .ss_sh_rgo
        mov ecx, tbl.MN_URSRA
        jmp .ss_sh_rgo
    .ss_sh_sri:
        test r9d, r9d
        jz .ss_unk
        mov ecx, tbl.MN_SRI
    .ss_sh_rgo:
        mov eax, r10d
        jmp .ss_sh_emit
    .ss_sh_shl:
        mov ecx, tbl.MN_SHL
        test r9d, r9d
        jz .ss_sh_emit
        mov ecx, tbl.MN_SLI
        jmp .ss_sh_emit
    .ss_sh_sqshlu:
        test r9d, r9d
        jz .ss_unk
        mov ecx, tbl.MN_SQSHLU
        jmp .ss_sh_emit
    .ss_sh_sqshl:
        mov ecx, tbl.MN_SQSHL
        test r9d, r9d
        jz .ss_sh_emit
        mov ecx, tbl.MN_UQSHL
    .ss_sh_emit:
        push rax
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea edx, [esi + t.RC_B]
        mov eax, edx
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .ss_ok:
        xor eax, eax
        ret
    .ss_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    .ss_sh_narrow:
        cmp esi, 2
        ja .ss_unk
        cmp r11d, 16
        jne .ss_shn_17
        test r9d, r9d
        jz .ss_unk
        mov ecx, tbl.MN_SQSHRUN
        jmp .ss_shn_emit
    .ss_shn_17:
        cmp r11d, 17
        jne .ss_shn_18
        test r9d, r9d
        jz .ss_unk
        mov ecx, tbl.MN_SQRSHRUN
        jmp .ss_shn_emit
    .ss_shn_18:
        cmp r11d, 18
        jne .ss_shn_19
        mov ecx, tbl.MN_SQSHRN
        test r9d, r9d
        jz .ss_shn_emit
        mov ecx, tbl.MN_UQSHRN
        jmp .ss_shn_emit
    .ss_shn_19:
        mov ecx, tbl.MN_SQRSHRN
        test r9d, r9d
        jz .ss_shn_emit
        mov ecx, tbl.MN_UQRSHRN
    .ss_shn_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push r10
        lea eax, [esi + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        lea eax, [esi + t.RC_H]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .ss_sh_fpcvt:
        cmp esi, 1
        jb .ss_unk
        cmp r11d, 28
        jne .ss_shf_31
        mov ecx, tbl.MN_SCVTF
        test r9d, r9d
        jz .ss_shf_emit
        mov ecx, tbl.MN_UCVTF
        jmp .ss_shf_emit
    .ss_shf_31:
        mov ecx, tbl.MN_FCVTZS
        test r9d, r9d
        jz .ss_shf_emit
        mov ecx, tbl.MN_FCVTZU
    .ss_shf_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push r10
        lea eax, [esi + t.RC_B]
        push rax
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .ss_idx_elem:
        // Scalar by indexed element: U=r9d, size=r10d, L=bit21, M=bit20, Rm=bits[19:16], op=bits[15:12], H=bit11
        mov r11d, r12d
        shr r11d, 12
        and r11d, 15                        // op
        mov eax, r12d
        shr eax, 16
        and eax, 15                         // Rm
        mov ecx, r12d
        shr ecx, 20
        and ecx, 1                          // M
        mov edx, r12d
        shr edx, 21
        and edx, 1                          // L
        mov esi, r12d
        shr esi, 11
        and esi, 1                          // H
        test r9d, r9d
        jnz .ss_ie_u1
        // U=0: 1=fmla, 5=fmls, 9=fmul (sz in {0=H,2=S,3=D}); 3=sqdmlal, 7=sqdmlsl, 11=sqdmull (sz in {1,2}); 12=sqdmulh, 13=sqrdmulh (sz in {1,2})
        cmp r11d, 1
        je .ss_ie_fp
        cmp r11d, 5
        je .ss_ie_fp
        cmp r11d, 9
        je .ss_ie_fp
        cmp r11d, 3
        je .ss_ie_wide
        cmp r11d, 7
        je .ss_ie_wide
        cmp r11d, 11
        je .ss_ie_wide
        cmp r11d, 12
        je .ss_ie_int
        cmp r11d, 13
        je .ss_ie_int
        jmp .ss_unk
    .ss_ie_u1:
        cmp r11d, 9
        je .ss_ie_fmulx
        cmp r11d, 13
        je .ss_ie_rdm
        cmp r11d, 15
        je .ss_ie_rdm
        jmp .ss_unk
    .ss_ie_fp:
        cmp r10d, 1
        je .ss_unk
        test r10d, r10d
        jnz .ss_iefp_sd
        mov r10d, 1
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
    .ss_iefp_sd:
        mov edi, tbl.MN_FMLA
        cmp r11d, 1
        je .ss_ie_same
        mov edi, tbl.MN_FMLS
        cmp r11d, 5
        je .ss_ie_same
        mov edi, tbl.MN_FMUL
        jmp .ss_ie_same
    .ss_ie_fmulx:
        cmp r10d, 1
        je .ss_unk
        test r10d, r10d
        jnz .ss_iefx_sd
        mov r10d, 1
        or qword [rbx + t.A64Insn.feature], t.FEAT_FP16
    .ss_iefx_sd:
        mov edi, tbl.MN_FMULX
        jmp .ss_ie_same
    .ss_ie_int:
        cmp r10d, 1
        jb .ss_unk
        cmp r10d, 2
        ja .ss_unk
        mov edi, tbl.MN_SQDMULH
        cmp r11d, 12
        je .ss_ie_same
        mov edi, tbl.MN_SQRDMULH
        jmp .ss_ie_same
    .ss_ie_rdm:
        cmp r10d, 1
        jb .ss_unk
        cmp r10d, 2
        ja .ss_unk
        or qword [rbx + t.A64Insn.feature], t.FEAT_RDM
        mov edi, tbl.MN_SQRDMLAH
        cmp r11d, 13
        je .ss_ie_same
        mov edi, tbl.MN_SQRDMLSH
    .ss_ie_same:
        // dst_rc = src_rc = r10d + RC_B (H/S/D)
        mov word [rbx + t.A64Insn.mnemonic], di
        lea r8d, [r10d + t.RC_B]
        jmp .ss_ie_emit_common
    .ss_ie_wide:
        cmp r10d, 1
        jb .ss_unk
        cmp r10d, 2
        ja .ss_unk
        mov edi, tbl.MN_SQDMLAL
        cmp r11d, 3
        je .ss_iew_m
        mov edi, tbl.MN_SQDMLSL
        cmp r11d, 7
        je .ss_iew_m
        mov edi, tbl.MN_SQDMULL
    .ss_iew_m:
        mov word [rbx + t.A64Insn.mnemonic], di
        lea r8d, [r10d + t.RC_H]            // dst is wider (S for H, D for S)
    .ss_ie_emit_common:
        // r8d = dst_rc, r10d = src_sz (1=H, 2=S, 3=D)
        cmp r10d, 1
        je .ss_iec_h
        cmp r10d, 2
        je .ss_iec_s
        test edx, edx
        jnz .ss_unk
        shl ecx, 4
        or eax, ecx
        mov edx, esi
        mov ecx, t.ARR_D
        jmp .ss_iec_go
    .ss_iec_s:
        shl ecx, 4
        or eax, ecx
        lea edx, [esi * 2 + edx]
        mov ecx, t.ARR_S
        jmp .ss_iec_go
    .ss_iec_h:
        lea edx, [esi * 2 + edx]
        lea edx, [edx * 2 + ecx]
        mov ecx, t.ARR_H
    .ss_iec_go:
        push rax                            // Vm
        push rcx                            // elem_arr
        push rdx                            // lane
        mov eax, r8d                        // dst_rc
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        lea eax, [r10d + t.RC_B]            // src_rc
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rdx
        pop rcx
        pop rax
        call _add_vreg
        xor eax, eax
        ret

    // =========================================================================
    // _dec_fp_simd (op0 == x111): Dispatcher for FP / Crypto / AdvSIMD
    // =========================================================================
    _dec_fp_simd:
        // bit 28 == 0 => Vector AdvSIMD (and Crypto AES)
        test r12d, 0x10000000
        jz .fs_vec
        // bit 28 == 1:
        //   bit 30 == 0 => Scalar Floating-Point
        //   bit 30 == 1, bit 31 == 0 => Scalar AdvSIMD & Crypto SHA1/256
        //   bit 30 == 1, bit 31 == 1 => Crypto SHA512/SHA3/SM3/SM4
        test r12d, 0x40000000
        jz .fs_scalar_fp
        test r12d, 0x80000000
        jnz .fs_crypto
        call _dec_simd_scalar
        ret
    .fs_vec:
        test r12d, 0x80000000
        jnz .fs_crypto
        call _dec_simd_vec
        ret
    .fs_scalar_fp:
        call _dec_fp_scalar
        ret
    .fs_crypto:
        call _dec_crypto
        ret
    .fs_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_sve (op0 == 0010): SVE / SVE2 decoder
    // =========================================================================
    _dec_sve:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_SVE
        or word [rbx + t.A64Insn.insn_flags], t.IF_SVE
        // bits[31:29] = op0_hi, bits[24:22] = sz/opc, bits[21] = ...
        mov r8d, r12d
        shr r8d, 29                         // bits[31:29] (0..7)
        mov r9d, r12d
        shr r9d, 22
        and r9d, 3                          // size (0=B,1=H,2=S,3=D)
        lea r10d, [r9d + t.ARR_B]           // Z element arr (.b/.h/.s/.d)

        // ---- op0_hi == 0 (0x04...... / 0x05......): SVE Int ALU / Bitwise / Index / Dup ----
        test r8d, r8d
        jnz .sve_c1

        // SVE 0x04 Predicated Int Binary (bit24=0, bit21=0)
        mov eax, r12d
        and eax, 0xFF200000
        cmp eax, 0x04000000
        je .sve_04_pred

        // SVE Int Binary Arithmetic (unpredicated): 00000100:sz:1:Rm:000:opc:Rn:Rd
        // ADD(0x04200000), SUB(0x04200400), SQADD(0x04201000), UQADD(0x04201400), SQSUB(0x04201800), UQSUB(0x04201C00)
        mov eax, r12d
        and eax, 0xFF20E000
        cmp eax, 0x04200000
        jne .sve_chk_log_unp
        mov eax, r12d
        shr eax, 10
        and eax, 7                          // opc
        mov ecx, tbl.MN_ADD
        test eax, eax
        jz .sve_3z_emit
        mov ecx, tbl.MN_SUB
        cmp eax, 1
        je .sve_3z_emit
        mov ecx, tbl.MN_SQADD
        cmp eax, 4
        je .sve_3z_emit
        mov ecx, tbl.MN_UQADD
        cmp eax, 5
        je .sve_3z_emit
        mov ecx, tbl.MN_SQSUB
        cmp eax, 6
        je .sve_3z_emit
        cmp eax, 7
        jne .sve_unk
        mov ecx, tbl.MN_UQSUB
        jmp .sve_3z_emit

    .sve_chk_log_unp:
        // SVE Bitwise Logical (unpredicated): 00000100:opc:1:Rm:001100:Rn:Rd
        // AND(0x04203000), ORR(0x04603000), EOR(0x04A03000), BIC(0x04E03000)
        mov eax, r12d
        and eax, 0xFF20FC00
        cmp eax, 0x04203000
        jne .sve_chk_index
        mov ecx, tbl.MN_AND
        test r9d, r9d
        jz .sve_3z_d
        mov ecx, tbl.MN_ORR
        cmp r9d, 1
        je .sve_3z_d
        mov ecx, tbl.MN_EOR
        cmp r9d, 2
        je .sve_3z_d
        mov ecx, tbl.MN_BIC
    .sve_3z_d:
        mov r10d, t.ARR_D
        jmp .sve_3z_emit

    .sve_chk_index:
        // SVE INDEX (imm, imm): 00000100:sz:1:imm5b:010000:imm5a:Zd
        mov eax, r12d
        and eax, 0xFF20FC00
        cmp eax, 0x04204000
        jne .sve_chk_cnt
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_INDEX
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        shr eax, 5
        and eax, 31
        shl rax, 59
        sar rax, 59
        mov ecx, t.OPF_DEC | t.OPF_SIGNED
        call _add_imm
        mov eax, r12d
        shr eax, 16
        and eax, 31
        shl rax, 59
        sar rax, 59
        mov ecx, t.OPF_DEC | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .sve_chk_cnt:
        // SVE ADDVL / ADDPL / RDVL: 00000100:00:1:Rd:01010:0/1:imm6:Rn
        // ADDVL: 0x04205000 (mask 0xFFE0F800), ADDPL: 0x04605000, RDVL: 0x04BF5000 (mask 0xFFFFF800)
        mov eax, r12d
        and eax, 0xFFFFF800
        cmp eax, 0x04BF5000
        jne .sve_chk_addvl
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_RDVL
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 0x3F
        shl rax, 58
        sar rax, 58
        mov ecx, t.OPF_DEC | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret
    .sve_chk_addvl:
        mov eax, r12d
        and eax, 0xFFA0F800
        cmp eax, 0x04205000
        jne .sve_chk_dup
        mov ecx, tbl.MN_ADDVL
        test r12d, 0x00400000
        jz .sve_avl_m
        mov ecx, tbl.MN_ADDPL
    .sve_avl_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 0x3F
        shl rax, 58
        sar rax, 58
        mov ecx, t.OPF_DEC | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .sve_chk_dup:
        // SVE DUP (scalar): 00000101:sz:100000:001110:Rn:Zd (0x05203800, mask 0xFF3FFC00)
        mov eax, r12d
        and eax, 0xFF3FFC00
        cmp eax, 0x05203800
        jne .sve_chk_sel
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, t.RC_WSP
        cmp r9d, 3
        jne .sve_dup_rc
        mov eax, t.RC_XSP
    .sve_dup_rc:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .sve_chk_sel:
        // SVE SEL (vectors): 00000101:sz:1:Zm:11:Pg(13:10):Zn:Zd (0x0520C000, mask 0xFF20C000)
        // Alias MOV Zd.<T>, Pg/m, Zn.<T> when Zd == Zm
        mov eax, r12d
        and eax, 0xFF20C000
        cmp eax, 0x0520C000
        jne .sve_unk
        mov eax, r12d
        and eax, 31
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        cmp eax, ecx
        jne .sve_sel_gen
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret
    .sve_sel_gen:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SEL
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    // ---- op0_hi == 1 (0x24/0x25): Compares & Predicates ----
    .sve_c1:
        cmp r8d, 1
        jne .sve_c3
        // 0x24 (bit24==0): SVE Integer Compares (vector & unsigned imm7)
        test r12d, 0x01000000
        jz .sve_24_cmp
        // PFALSE: 0x2518E400 (mask 0xFFFFFFF0)
        mov eax, r12d
        and eax, 0xFFFFFFF0
        cmp eax, 0x2518E400
        jne .sve_chk_ptrue
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PFALSE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        xor eax, eax
        ret
    .sve_chk_ptrue:
        // PTRUE / PTRUES: 00100101:sz:01100:S:111000:pat(9:5):0:Pd (0x2518E000, mask 0xFF3EFC10)
        mov eax, r12d
        and eax, 0xFF3EFC10
        cmp eax, 0x2518E000
        jne .sve_chk_while
        mov ecx, tbl.MN_PTRUE
        test r12d, 0x10000
        jz .sve_pt_m
        mov ecx, tbl.MN_PTRUES
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
    .sve_pt_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        // pat = bits[9:5]; 31 = all (omitted)
        mov eax, r12d
        shr eax, 5
        and eax, 31
        cmp eax, 31
        je .sve_ok
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_PATTERN
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .sve_chk_while:
        // WHILELT/LE/LO/LS: 00100101:sz:1:Rm:000:sf:U:1:Rn:0:lt:Pd (0x25200400, mask 0xFF20E400)
        mov eax, r12d
        and eax, 0xFF20E400
        cmp eax, 0x25200400
        jne .sve_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov eax, r12d
        shr eax, 4
        and eax, 1                          // eq (0=lt/lo, 1=le/ls)
        mov ecx, r12d
        shr ecx, 11
        and ecx, 1                          // U (0=signed, 1=unsigned)
        mov edx, tbl.MN_WHILELT
        test ecx, ecx
        jnz .sve_wh_u
        test eax, eax
        jz .sve_wh_m
        mov edx, tbl.MN_WHILELE
        jmp .sve_wh_m
    .sve_wh_u:
        mov edx, tbl.MN_WHILELO
        test eax, eax
        jz .sve_wh_m
        mov edx, tbl.MN_WHILELS
    .sve_wh_m:
        mov word [rbx + t.A64Insn.mnemonic], dx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, t.RC_W
        test r12d, 0x1000                   // sf = bit 12
        jz .sve_wh_rc
        mov eax, t.RC_X
    .sve_wh_rc:
        push rax
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        pop rax
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    // ---- op0_hi == 3 (0x64/0x65): SVE FP Arithmetic, FMA, FCMLA ----
    .sve_c3:
        cmp r8d, 3
        jne .sve_c5
        test r9d, r9d
        jz .sve_unk                         // sz=00 invalid for FP
        // 0x64 (bit24=0, bit21=0, bit15=0): FCMLA Zd.T, Pg/m, Zn.T, Zm.T, #rot
        mov eax, r12d
        and eax, 0xFF208000
        cmp eax, 0x64000000
        je .sve_64_fcmla
        // 0x65 (bit24=1, bit21=1): FMLA/FMLS/FNMLA/FNMLS/FMAD/FMSB/FNMAD/FNMSB
        mov eax, r12d
        and eax, 0xFF200000
        cmp eax, 0x65200000
        je .sve_65_fma
        // 01100101:sz:0:Zm:000:opc:Zn:Zd (0x65000000, mask 0xFF20E000)
        mov eax, r12d
        and eax, 0xFF20E000
        cmp eax, 0x65000000
        jne .sve_unk
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov ecx, tbl.MN_FADD
        test eax, eax
        jz .sve_3z_emit
        mov ecx, tbl.MN_FSUB
        cmp eax, 1
        je .sve_3z_emit
        cmp eax, 2
        jne .sve_unk
        mov ecx, tbl.MN_FMUL
        jmp .sve_3z_emit

    .sve_04_pred:
        // 0x04 bit21=0: bits[15:13] == 000 -> pred int binary; 010/011/110/111 -> mla/mls/mad/msb
        mov eax, r12d
        shr eax, 13
        and eax, 7
        test eax, eax
        jz .sve_04_pbin
        cmp eax, 2
        je .sve_04_mla
        cmp eax, 3
        je .sve_04_mls
        cmp eax, 6
        je .sve_04_mad
        cmp eax, 7
        je .sve_04_msb
        jmp .sve_unk
    .sve_04_mla:
        mov ecx, tbl.MN_MLA
        xor edx, edx                        // normal Zn, Zm
        jmp .sve_pred_3z_emit
    .sve_04_mls:
        mov ecx, tbl.MN_MLS
        xor edx, edx
        jmp .sve_pred_3z_emit
    .sve_04_mad:
        mov ecx, tbl.MN_MAD
        mov edx, 1                          // swapped Zm, Zn
        jmp .sve_pred_3z_emit
    .sve_04_msb:
        mov ecx, tbl.MN_MSB
        mov edx, 1
        jmp .sve_pred_3z_emit

    .sve_04_pbin:
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // opc (0..31)
        mov ecx, tbl.MN_ADD
        test eax, eax
        jz .sve_pbin_emit
        mov ecx, tbl.MN_SUB
        cmp eax, 1
        je .sve_pbin_emit
        mov ecx, tbl.MN_SUBR
        cmp eax, 3
        je .sve_pbin_emit
        mov ecx, tbl.MN_SMAX
        cmp eax, 8
        je .sve_pbin_emit
        mov ecx, tbl.MN_UMAX
        cmp eax, 9
        je .sve_pbin_emit
        mov ecx, tbl.MN_SMIN
        cmp eax, 10
        je .sve_pbin_emit
        mov ecx, tbl.MN_UMIN
        cmp eax, 11
        je .sve_pbin_emit
        mov ecx, tbl.MN_SABD
        cmp eax, 12
        je .sve_pbin_emit
        mov ecx, tbl.MN_UABD
        cmp eax, 13
        je .sve_pbin_emit
        mov ecx, tbl.MN_MUL
        cmp eax, 16
        je .sve_pbin_emit
        mov ecx, tbl.MN_SMULH
        cmp eax, 18
        je .sve_pbin_emit
        mov ecx, tbl.MN_UMULH
        cmp eax, 19
        je .sve_pbin_emit
        cmp eax, 20
        jb .sve_unk
        cmp eax, 23
        jbe .sve_04_div
        mov ecx, tbl.MN_ORR
        cmp eax, 24
        je .sve_pbin_emit
        mov ecx, tbl.MN_EOR
        cmp eax, 25
        je .sve_pbin_emit
        mov ecx, tbl.MN_AND
        cmp eax, 26
        je .sve_pbin_emit
        mov ecx, tbl.MN_BIC
        cmp eax, 27
        je .sve_pbin_emit
        jmp .sve_unk
    .sve_04_div:
        cmp r9d, 2
        jb .sve_unk                         // sdiv/udiv require S or D
        mov ecx, tbl.MN_SDIV
        cmp eax, 20
        je .sve_pbin_emit
        mov ecx, tbl.MN_UDIV
        cmp eax, 21
        je .sve_pbin_emit
        mov ecx, tbl.MN_SDIVR
        cmp eax, 22
        je .sve_pbin_emit
        mov ecx, tbl.MN_UDIVR
    .sve_pbin_emit:
        // Zd.T, Pg/m, Zd.T, Zn.T
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .sve_65_fma:
        mov eax, r12d
        shr eax, 13
        and eax, 7
        mov ecx, tbl.MN_FMLA
        test eax, eax
        jz .sve_fma_go
        mov ecx, tbl.MN_FMLS
        cmp eax, 1
        je .sve_fma_go
        lea ecx, [eax - 2 + tbl.MN_FNMLA]   // 2=fnmla,3=fnmls,4=fmad,5=fmsb,6=fnmad,7=fnmsb
    .sve_fma_go:
        xor edx, edx
    .sve_pred_3z_emit:
        // ecx = mnem, edx = 0 (Zn,Zm) or 1 (Zm,Zn)
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        pop rdx
        mov eax, r12d
        shr eax, 5
        and eax, 31                         // Zn
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31                         // Zm
        test edx, edx
        jz .sve_p3z_ord
        mov edx, eax
        mov eax, ecx
        mov ecx, edx
    .sve_p3z_ord:
        push rcx
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .sve_64_fcmla:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCMLA
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        shr eax, 13
        and eax, 3
        imul eax, eax, 90
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .sve_24_cmp:
        // 0x24: SVE Integer Compares (bit21=1: uimm7; bit21=0: vector same/wide)
        mov edx, r12d
        shr edx, 4
        and edx, 1                          // o2 (bit 4)
        test r12d, 0x00200000               // bit 21
        jnz .sve_24_uimm7
        // Vector compare: bits[15:13]
        mov eax, r12d
        shr eax, 13
        and eax, 7
        // Same-width: 0=hs/hi, 4=ge/gt, 5=eq/ne
        // Wide (.d, requires sz<3): 1=eq/ne, 2=ge/gt, 3=lt/le, 6=hs/hi, 7=lo/ls
        mov r8d, r10d                       // Zm arr = same-width by default
        test eax, eax
        jz .sve_24_hshi
        cmp eax, 4
        je .sve_24_gegt
        cmp eax, 5
        je .sve_24_eqne
        cmp r9d, 3
        je .sve_unk                         // wide compare invalid for sz==3
        mov r8d, t.ARR_D
        cmp eax, 1
        je .sve_24_eqne
        cmp eax, 2
        je .sve_24_gegt
        cmp eax, 3
        je .sve_24_ltle
        cmp eax, 6
        je .sve_24_hshi
        // eax == 7: lo/ls
        mov ecx, tbl.MN_CMPLO
        test edx, edx
        jz .sve_24_vemit
        mov ecx, tbl.MN_CMPLS
        jmp .sve_24_vemit
    .sve_24_hshi:
        mov ecx, tbl.MN_CMPHS
        test edx, edx
        jz .sve_24_vemit
        mov ecx, tbl.MN_CMPHI
        jmp .sve_24_vemit
    .sve_24_gegt:
        mov ecx, tbl.MN_CMPGE
        test edx, edx
        jz .sve_24_vemit
        mov ecx, tbl.MN_CMPGT
        jmp .sve_24_vemit
    .sve_24_eqne:
        mov ecx, tbl.MN_CMPEQ
        test edx, edx
        jz .sve_24_vemit
        mov ecx, tbl.MN_CMPNE
        jmp .sve_24_vemit
    .sve_24_ltle:
        mov ecx, tbl.MN_CMPLT
        test edx, edx
        jz .sve_24_vemit
        mov ecx, tbl.MN_CMPLE
    .sve_24_vemit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r8b
        xor eax, eax
        ret

    .sve_24_uimm7:
        // lt = bit 13, o2 = edx: (0,0)=hs, (0,1)=hi, (1,0)=lo, (1,1)=ls
        mov eax, r12d
        shr eax, 13
        and eax, 1
        mov ecx, tbl.MN_CMPHS
        test eax, eax
        jnz .sve_24u_lt
        test edx, edx
        jz .sve_24u_m
        mov ecx, tbl.MN_CMPHI
        jmp .sve_24u_m
    .sve_24u_lt:
        mov ecx, tbl.MN_CMPLO
        test edx, edx
        jz .sve_24u_m
        mov ecx, tbl.MN_CMPLS
    .sve_24u_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        shr eax, 14
        and eax, 0x7F
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // ---- op0_hi == 5 (0xA4/0xA5): SVE Contiguous Loads (LD1*/LDFF1*/LDNF1*) ----
    .sve_c5:
        cmp r8d, 5
        jne .sve_c7
        // Classify dtype = bits[24:21] (0..15) -> (kind 0..6, arr, lsl):
        //   kind: 0=b, 1=h, 2=w, 3=d, 4=sb, 5=sh, 6=sw
        mov eax, r12d
        shr eax, 21
        and eax, 15                         // dtype
        // bits[15:13]: 2=LD1 reg, 3=LDFF1 reg, 5=LD1(bit20=0)/LDNF1(bit20=1) imm
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7
        cmp r9d, 2
        je .sve_ld_dt
        cmp r9d, 3
        je .sve_ld_dt
        cmp r9d, 5
        jne .sve_unk
    .sve_ld_dt:
        // Map dtype(eax) -> r8d=kind(0..6), r10d=arr, edx=lsl(0..3)
        cmp eax, 3
        jbe .sve_ldt_b
        cmp eax, 4
        je .sve_ldt_sw
        cmp eax, 7
        jbe .sve_ldt_h
        cmp eax, 9
        jbe .sve_ldt_sh
        cmp eax, 11
        jbe .sve_ldt_w
        cmp eax, 14
        jbe .sve_ldt_sb
        // 15: d
        mov r8d, 3
        mov r10d, t.ARR_D
        mov edx, 3
        jmp .sve_ld_mn
    .sve_ldt_b:
        xor r8d, r8d
        lea r10d, [eax + t.ARR_B]
        xor edx, edx
        jmp .sve_ld_mn
    .sve_ldt_sw:
        mov r8d, 6
        mov r10d, t.ARR_D
        mov edx, 2
        jmp .sve_ld_mn
    .sve_ldt_h:
        mov r8d, 1
        lea r10d, [eax - 5 + t.ARR_H]
        mov edx, 1
        jmp .sve_ld_mn
    .sve_ldt_sh:
        mov r8d, 5
        mov r10d, t.ARR_D
        cmp eax, 8
        je .sve_ldt_sh_l
        mov r10d, t.ARR_S
    .sve_ldt_sh_l:
        mov edx, 1
        jmp .sve_ld_mn
    .sve_ldt_w:
        mov r8d, 2
        lea r10d, [eax - 10 + t.ARR_S]
        mov edx, 2
        jmp .sve_ld_mn
    .sve_ldt_sb:
        mov r8d, 4
        mov r10d, t.ARR_D
        cmp eax, 12
        je .sve_ldt_sb_l
        mov r10d, t.ARR_S
        cmp eax, 13
        je .sve_ldt_sb_l
        mov r10d, t.ARR_H
    .sve_ldt_sb_l:
        xor edx, edx
    .sve_ld_mn:
        // Select mnemonic by (r9d, bit20) and kind(r8d)
        cmp r9d, 3
        je .sve_ld_m_ff
        cmp r9d, 5
        jne .sve_ld_m_ld1
        test r12d, 0x00100000               // bit 20: 1=LDNF1
        jnz .sve_ld_m_nf
    .sve_ld_m_ld1:
        mov ecx, tbl.MN_LD1B
        test r8d, r8d
        jz .sve_ld_go
        mov ecx, tbl.MN_LD1H
        cmp r8d, 1
        je .sve_ld_go
        mov ecx, tbl.MN_LD1W
        cmp r8d, 2
        je .sve_ld_go
        mov ecx, tbl.MN_LD1D
        cmp r8d, 3
        je .sve_ld_go
        lea ecx, [r8d - 4 + tbl.MN_LD1SB]   // sb, sh, sw
        jmp .sve_ld_go
    .sve_ld_m_ff:
        cmp r8d, 4
        jae .sve_ld_m_ffs
        lea ecx, [r8d + tbl.MN_LDFF1B]
        jmp .sve_ld_go
    .sve_ld_m_ffs:
        lea ecx, [r8d - 4 + tbl.MN_LDFF1SB]
        jmp .sve_ld_go
    .sve_ld_m_nf:
        cmp r8d, 4
        jae .sve_ld_m_nfs
        lea ecx, [r8d + tbl.MN_LDNF1B]
        jmp .sve_ld_go
    .sve_ld_m_nfs:
        lea ecx, [r8d - 4 + tbl.MN_LDNF1SB]
    .sve_ld_go:
        // For r9d==2 (LD1 scalar+reg), Rm==31 is UNALLOCATED!
        cmp r9d, 2
        jne .sve_ld_emit
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sve_unk
    .sve_ld_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        push rdx                            // save lsl
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], 1
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        pop rdx                             // lsl
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        cmp r9d, 5
        je .sve_ls_imm4
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // Rm
        cmp eax, 31
        je .sve_ls_off0
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_index], al
        test edx, edx
        jz .sve_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], dl
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret
    .sve_ls_imm4:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 16
        and eax, 15                         // simm4
        shl rax, 60
        sar rax, 60
        test rax, rax
        jz .sve_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED | t.OPF_MUL_VL
        xor eax, eax
        ret
    .sve_ls_off0:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        xor eax, eax
        ret

    // ---- op0_hi == 7 (0xE4/0xE5): SVE Contiguous Stores (ST1B/H/W/D, STR Z) ----
    .sve_c7:
        cmp r8d, 7
        jne .sve_c4
        // Check STR Zt, [Xn, #imm9, mul vl]: (w & 0xFFC0E000) == 0xE5804000
        mov eax, r12d
        and eax, 0xFFC0E000
        cmp eax, 0xE5804000
        je .sve_str_z
        // bits[15:13]: 2=ST1 reg (Rm!=31), 7=ST1 imm (bit20==0)
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7
        cmp r9d, 2
        je .sve_st1_chk_rm
        cmp r9d, 7
        jne .sve_unk
        test r12d, 0x00100000
        jnz .sve_unk
        mov r9d, 5                          // reuse .sve_ls_imm4
        jmp .sve_st1_dt
    .sve_st1_chk_rm:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sve_unk
    .sve_st1_dt:
        // dtype = bits[24:21]:
        //   0..3: st1b (.b/.h/.s/.d, lsl=0)
        //   5..7: st1h (.h/.s/.d, lsl=1)
        //   8: st1w (.q, lsl=2), 10..11: st1w (.s/.d, lsl=2)
        //   14: st1d (.q, lsl=3), 15: st1d (.d, lsl=3)
        mov eax, r12d
        shr eax, 21
        and eax, 15
        cmp eax, 3
        jbe .sve_st_b
        cmp eax, 4
        je .sve_unk
        cmp eax, 7
        jbe .sve_st_h
        cmp eax, 8
        je .sve_st_wq
        cmp eax, 10
        je .sve_st_ws
        cmp eax, 11
        je .sve_st_wd
        cmp eax, 14
        je .sve_st_dq
        cmp eax, 15
        jne .sve_unk
        mov ecx, tbl.MN_ST1D
        mov r10d, t.ARR_D
        mov edx, 3
        jmp .sve_st1_emit
    .sve_st_b:
        mov ecx, tbl.MN_ST1B
        lea r10d, [eax + t.ARR_B]
        xor edx, edx
        jmp .sve_st1_emit
    .sve_st_h:
        mov ecx, tbl.MN_ST1H
        lea r10d, [eax - 5 + t.ARR_H]
        mov edx, 1
        jmp .sve_st1_emit
    .sve_st_wq:
        mov ecx, tbl.MN_ST1W
        mov r10d, t.ARR_Q
        mov edx, 2
        jmp .sve_st1_emit
    .sve_st_ws:
        mov ecx, tbl.MN_ST1W
        mov r10d, t.ARR_S
        mov edx, 2
        jmp .sve_st1_emit
    .sve_st_wd:
        mov ecx, tbl.MN_ST1W
        mov r10d, t.ARR_D
        mov edx, 2
        jmp .sve_st1_emit
    .sve_st_dq:
        mov ecx, tbl.MN_ST1D
        mov r10d, t.ARR_Q
        mov edx, 3
    .sve_st1_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], 1
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        cmp r9d, 5
        je .sve_ls_imm4
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_index], al
        test edx, edx
        jz .sve_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], dl
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sve_c4:
        cmp r8d, 4
        jne .sve_unk
        // LDR Zt, [Xn, #imm9, mul vl]: (w & 0xFFC0E000) == 0x85804000
        mov eax, r12d
        and eax, 0xFFC0E000
        cmp eax, 0x85804000
        jne .sve_unk
        mov ecx, tbl.MN_LDR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        jmp .sve_ldr_str_z
    .sve_str_z:
        mov ecx, tbl.MN_STR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
    .sve_ldr_str_z:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        // imm9 = (bits[21:16] << 3) | bits[12:10] (signed 9-bit)
        mov eax, r12d
        shr eax, 13
        and eax, 0x1F8
        mov ecx, r12d
        shr ecx, 10
        and ecx, 7
        or eax, ecx
        shl rax, 55
        sar rax, 55
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        test rax, rax
        jz .sve_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED | t.OPF_MUL_VL
        xor eax, eax
        ret

    .sve_3z_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .sve_ok:
        xor eax, eax
        ret
    .sve_unk:
        // Fallback: op0_hi >= 4 -> _dec_sve_ls; 3 -> _dec_sve_6465; 1 -> _dec_sve_25; 0 -> _dec_sve_04/05
        mov eax, r12d
        shr eax, 29
        cmp eax, 4
        jae .sve_fb_ls
        cmp eax, 3
        je .sve_fb_6465
        cmp eax, 2
        je .sve_fb_4445
        cmp eax, 1
        je .sve_fb_25
        test eax, eax
        jnz .sve_unk_ret
        test r12d, 0x01000000
        jz .sve_fb_04
        call _dec_sve_05
        ret
    .sve_fb_04:
        call _dec_sve_04
        ret
    .sve_fb_25:
        call _dec_sve_25
        ret
    .sve_fb_4445:
        call _dec_sve_4445
        ret
    .sve_fb_6465:
        call _dec_sve_6465
        ret
    .sve_fb_ls:
        call _dec_sve_ls
        ret
    .sve_unk_ret:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_sve_ls: SVE Gather/Scatter Loads & Stores, LD1R/RQ/RO, LD2/3/4, ST2/3/4, LDNT1/STNT1, Prefetches, LDR/STR P
    // =========================================================================
    _dec_sve_ls:
        mov r8d, r12d
        shr r8d, 29                         // op0_hi: 4(84/85), 5(A4/A5), 6(C4/C5), 7(E4/E5)
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7                          // b15_13 (0..7)
        mov r10d, r12d
        shr r10d, 23
        and r10d, 3                         // msz = bits[24:23] (0=B,1=H,2=W,3=D)

        cmp r8d, 4
        je .sls_84
        cmp r8d, 5
        je .sls_a4
        cmp r8d, 6
        je .sls_c4
        jmp .sls_e4

    // =========================================================================
    // 0x84/0x85: 32-bit Gather Loads, LD1R*, LDR P, Prefetches
    // =========================================================================
    .sls_84:
        // 1. LDR Pt, [Xn, #imm9, mul vl]: (w & 0xFFC0E010) == 0x85800000
        mov eax, r12d
        and eax, 0xFFC0E010
        cmp eax, 0x85800000
        je .sls_ldr_p
        // 2. PRF* prfop, Pg, [Xn, #imm6, mul vl]: (w & 0xFFC08010) == 0x85C00000
        mov eax, r12d
        and eax, 0xFFC08010
        cmp eax, 0x85C00000
        je .sls_prf_imm_vl
        // 3. PRF* prfop, Pg, [Xn, Xm{, lsl #msz}]: (w & 0xFE60E010) == 0x8400C000
        mov eax, r12d
        and eax, 0xFE60E010
        cmp eax, 0x8400C000
        je .sls_prf_sreg
        // 4. PRF* prfop, Pg, [Zn.s{, #imm5<<msz}]: (w & 0xFE60E010) == 0x8400E000
        cmp eax, 0x8400E000
        je .sls_prf_vi32
        // 5. PRF* prfop, Pg, [Xn, Zm.s, uxtw/sxtw {#msz}]: (w & 0xFFA08010) == 0x84200000
        mov eax, r12d
        and eax, 0xFFA08010
        cmp eax, 0x84200000
        je .sls_prf_g32
        // 6. LD1R* { Zt.<t> }, Pg/z, [Xn{, #imm6<<scale}]: (w & 0xFE408000) == 0x84408000
        mov eax, r12d
        and eax, 0xFE408000
        cmp eax, 0x84408000
        je .sls_ld1r
        // 7. LDNT1[s][b/h/w] { Zt.s }, Pg/z, [Zn.s, Xm]: (w & 0xFE60C000) == 0x84008000
        mov eax, r12d
        and eax, 0xFE60C000
        cmp eax, 0x84008000
        je .sls_ldnt1_g32
        // 8. 32-bit vec+imm LD1/LDFF1 { Zt.s }, Pg/z, [Zn.s{, #imm5<<msz}]: (w & 0xFE608000) == 0x84208000
        mov eax, r12d
        and eax, 0xFE608000
        cmp eax, 0x84208000
        je .sls_ld1_vi32
        // 9. 32-bit gather LD1/LDFF1 { Zt.s }, Pg/z, [Xn, Zm.s, uxtw/sxtw {#sh}]: bit 15 == 0
        test r12d, 0x8000
        jnz .sls_unk
        // msz=3 invalid; msz=2 & u=0 invalid; msz=0 & sc=1 invalid (prf handled above)
        cmp r10d, 3
        je .sls_unk
        mov eax, r12d
        shr eax, 14
        and eax, 1                          // u (0=signed, 1=unsigned)
        cmp r10d, 2
        jne .sls_84_g_chk0
        test eax, eax
        jz .sls_unk
    .sls_84_g_chk0:
        mov edx, r12d
        shr edx, 21
        and edx, 1                          // sc (scaled)
        test r10d, r10d
        jnz .sls_84_g_mn
        test edx, edx
        jnz .sls_unk
    .sls_84_g_mn:
        // Select mnemonic by (msz, u, ff=bit13)
        mov ecx, r12d
        shr ecx, 13
        and ecx, 1                          // ff
        call _sls_ld1_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov esi, t.ARR_S
        jmp .sls_emit_gather_xw

    .sls_ldr_p:
        mov ecx, tbl.MN_LDR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        jmp .sls_ls_p_go
    .sls_str_p:
        mov ecx, tbl.MN_STR
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
    .sls_ls_p_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov eax, r12d
        shr eax, 13
        and eax, 0x1F8
        mov ecx, r12d
        shr ecx, 10
        and ecx, 7
        or eax, ecx
        shl rax, 55
        sar rax, 55
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        test rax, rax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED | t.OPF_MUL_VL
        xor eax, eax
        ret

    .sls_prf_imm_vl:
        mov ecx, r12d
        shr ecx, 13
        and ecx, 3                          // msz
        lea eax, [ecx + tbl.MN_PRFB]
        mov word [rbx + t.A64Insn.mnemonic], ax
        call _sls_add_prf_pg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 63
        shl rax, 58
        sar rax, 58
        test rax, rax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED | t.OPF_MUL_VL
        xor eax, eax
        ret

    .sls_prf_sreg:
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // Rm
        cmp eax, 31
        je .sls_unk
        lea ecx, [r10d + tbl.MN_PRFB]
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        call _sls_add_prf_pg
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.mem_base], cl
        mov byte [rdi + t.A64Operand.mem_index], al
        test r10d, r10d
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_prf_vi32:
        mov esi, t.ARR_S
        jmp .sls_prf_vi_go
    .sls_prf_vi64:
        mov esi, t.ARR_D
    .sls_prf_vi_go:
        lea ecx, [r10d + tbl.MN_PRFB]
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rsi
        call _sls_add_prf_pg
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_BASE
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov cl, r10b
        shl eax, cl
        test eax, eax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX
        xor eax, eax
        ret

    .sls_prf_g32:
        mov esi, t.ARR_S
        jmp .sls_prf_g_xw
    .sls_prf_g64_xw:
        mov esi, t.ARR_D
    .sls_prf_g_xw:
        mov r10d, r12d
        shr r10d, 13
        and r10d, 3                         // msz
        lea ecx, [r10d + tbl.MN_PRFB]
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rsi
        call _sls_add_prf_pg
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        mov eax, t.SH_UXTW
        test r12d, 0x00400000
        jz .sls_pg_sh
        mov eax, t.SH_SXTW
    .sls_pg_sh:
        mov byte [rdi + t.A64Operand.shift_type], al
        test r10d, r10d
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_prf_g64_lsl:
        mov r10d, r12d
        shr r10d, 13
        and r10d, 3                         // msz
        lea ecx, [r10d + tbl.MN_PRFB]
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _sls_add_prf_pg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        test r10d, r10d
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_ld1r:
        // opc = r10d (bits[24:23]), sz = bits[14:13]
        mov eax, r12d
        shr eax, 13
        and eax, 3                          // sz
        test r10d, r10d
        jz .sls_ldr_0
        cmp r10d, 1
        je .sls_ldr_1
        cmp r10d, 2
        je .sls_ldr_2
        // opc=3: sz=0,1,2 -> ld1rsb(.d/.s/.h, sc=0); sz=3 -> ld1rd(.d, sc=3)
        cmp eax, 3
        je .sls_ldr_d
        mov ecx, tbl.MN_LD1RSB
        mov edx, 3
        sub edx, eax                        // 3,2,1 -> .d/.s/.h
        add edx, t.ARR_B
        xor esi, esi
        jmp .sls_ldr_emit
    .sls_ldr_d:
        mov ecx, tbl.MN_LD1RD
        mov edx, t.ARR_D
        mov esi, 3
        jmp .sls_ldr_emit
    .sls_ldr_0:
        mov ecx, tbl.MN_LD1RB
        lea edx, [eax + t.ARR_B]
        xor esi, esi
        jmp .sls_ldr_emit
    .sls_ldr_1:
        test eax, eax
        jz .sls_ldr_sw
        mov ecx, tbl.MN_LD1RH
        lea edx, [eax + t.ARR_B]
        mov esi, 1
        jmp .sls_ldr_emit
    .sls_ldr_sw:
        mov ecx, tbl.MN_LD1RSW
        mov edx, t.ARR_D
        mov esi, 2
        jmp .sls_ldr_emit
    .sls_ldr_2:
        cmp eax, 2
        jae .sls_ldr_w
        mov ecx, tbl.MN_LD1RSH
        mov edx, t.ARR_D
        test eax, eax
        jz .sls_ldr_2sh
        mov edx, t.ARR_S
    .sls_ldr_2sh:
        mov esi, 1
        jmp .sls_ldr_emit
    .sls_ldr_w:
        mov ecx, tbl.MN_LD1RW
        lea edx, [eax + t.ARR_B]
        mov esi, 2
    .sls_ldr_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], dl
        mov byte [rdi + t.A64Operand.lane], 1
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        pop rcx                             // scale
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 63
        shl eax, cl
        test eax, eax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX
        xor eax, eax
        ret

    .sls_ldnt1_g32:
        cmp r10d, 3
        je .sls_unk
        mov eax, r12d
        shr eax, 13
        and eax, 1                          // u
        cmp r10d, 2
        jne .sls_lnt32_ok
        test eax, eax
        jz .sls_unk
    .sls_lnt32_ok:
        mov esi, t.ARR_S
        jmp .sls_ldnt1_g_go

    .sls_ld1_vi32:
        cmp r10d, 3
        je .sls_unk
        mov eax, r12d
        shr eax, 14
        and eax, 1                          // u
        cmp r10d, 2
        jne .sls_vi32_ok
        test eax, eax
        jz .sls_unk
    .sls_vi32_ok:
        mov ecx, r12d
        shr ecx, 13
        and ecx, 1                          // ff
        call _sls_ld1_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov esi, t.ARR_S
        jmp .sls_emit_vi

    // =========================================================================
    // 0xC4/0xC5: 64-bit Gather Loads, LD1Q, LDNT1, Prefetches
    // =========================================================================
    .sls_c4:
        // 1. LD1Q { Zt.q }, Pg/z, [Zn.d{, Xm}]: (w & 0xFFE0E000) == 0xC400A000
        mov eax, r12d
        and eax, 0xFFE0E000
        cmp eax, 0xC400A000
        je .sls_ld1q
        // 2. PRF* [Zn.d{, #imm5<<msz}]: (w & 0xFE60E010) == 0xC400E000
        mov eax, r12d
        and eax, 0xFE60E010
        cmp eax, 0xC400E000
        je .sls_prf_vi64
        // 3. PRF* [Xn, Zm.d, uxtw/sxtw {#msz}]: (w & 0xFFA08010) == 0xC4200000
        mov eax, r12d
        and eax, 0xFFA08010
        cmp eax, 0xC4200000
        je .sls_prf_g64_xw
        // 4. PRF* [Xn, Zm.d{, lsl #msz}]: (w & 0xFFE08010) == 0xC4608000
        mov eax, r12d
        and eax, 0xFFE08010
        cmp eax, 0xC4608000
        je .sls_prf_g64_lsl
        // 5. LDNT1[s][b/h/w/d] { Zt.d }, Pg/z, [Zn.d{, Xm}]: (w & 0xFE60A000) == 0xC4008000
        mov eax, r12d
        and eax, 0xFE60A000
        cmp eax, 0xC4008000
        je .sls_ldnt1_g64
        // 6. 64-bit vec+imm: (w & 0xFE608000) == 0xC4208000
        mov eax, r12d
        and eax, 0xFE608000
        cmp eax, 0xC4208000
        je .sls_ld1_vi64
        // 7. 64-bit gather [Xn, Zm.d, uxtw/sxtw {#sh}]: bit 15 == 0
        test r12d, 0x8000
        jz .sls_c4_g_xw
        // 8. 64-bit gather [Xn, Zm.d{, lsl #sh}]: bit 15 == 1, bit 22 == 1
        test r12d, 0x00400000
        jz .sls_unk
        mov eax, r12d
        shr eax, 14
        and eax, 1                          // u
        cmp r10d, 3
        jne .sls_c4_gl_chk0
        test eax, eax
        jz .sls_unk
    .sls_c4_gl_chk0:
        mov edx, r12d
        shr edx, 21
        and edx, 1                          // sc
        test r10d, r10d
        jnz .sls_c4_gl_mn
        test edx, edx
        jnz .sls_unk
    .sls_c4_gl_mn:
        mov ecx, r12d
        shr ecx, 13
        and ecx, 1                          // ff
        call _sls_ld1_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        // Emit { Zt.d }, Pg/z, [Xn, Zm.d{, lsl #msz}]
        push rdx
        mov esi, t.ARR_D
        call _sls_add_z1_pgz
        call _add_op
        pop rdx                             // sc
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        test edx, edx
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_c4_g_xw:
        mov eax, r12d
        shr eax, 14
        and eax, 1                          // u
        cmp r10d, 3
        jne .sls_c4_gx_chk0
        test eax, eax
        jz .sls_unk
    .sls_c4_gx_chk0:
        mov edx, r12d
        shr edx, 21
        and edx, 1                          // sc
        test r10d, r10d
        jnz .sls_c4_gx_mn
        test edx, edx
        jnz .sls_unk
    .sls_c4_gx_mn:
        mov ecx, r12d
        shr ecx, 13
        and ecx, 1                          // ff
        call _sls_ld1_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov esi, t.ARR_D
        jmp .sls_emit_gather_xw

    .sls_ld1q:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LD1Q
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov esi, t.ARR_Q
        call _sls_add_z1_pgz
        mov esi, t.ARR_D
        jmp .sls_emit_vx

    .sls_ldnt1_g64:
        mov eax, r12d
        shr eax, 14
        and eax, 1                          // u
        cmp r10d, 3
        jne .sls_lnt64_ok
        test eax, eax
        jz .sls_unk
    .sls_lnt64_ok:
        mov esi, t.ARR_D
    .sls_ldnt1_g_go:
        // r10d=msz, eax=u(0=signed,1=unsigned), esi=ARR_S/D
        test eax, eax
        jz .sls_lnt_s
        lea ecx, [r10d + tbl.MN_LDNT1B]
        jmp .sls_lnt_m
    .sls_lnt_s:
        lea ecx, [r10d + tbl.MN_LDNT1SB]
    .sls_lnt_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        push rsi
        call _sls_add_z1_pgz
        pop rsi
        jmp .sls_emit_vx

    .sls_ld1_vi64:
        mov eax, r12d
        shr eax, 14
        and eax, 1                          // u
        cmp r10d, 3
        jne .sls_vi64_ok
        test eax, eax
        jz .sls_unk
    .sls_vi64_ok:
        mov ecx, r12d
        shr ecx, 13
        and ecx, 1                          // ff
        call _sls_ld1_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov esi, t.ARR_D
        jmp .sls_emit_vi

    // =========================================================================
    // 0xA4/0xA5: LD1RQ*, LD1RO*, LDNT1*, LD2/3/4[B/H/W/D/Q], LD1W/D {Zt.q}
    // =========================================================================
    .sls_a4:
        test r9d, r9d
        jz .sls_a4_rqro_reg
        cmp r9d, 1
        je .sls_a4_rqro_imm
        cmp r9d, 4
        je .sls_a4_q_reg
        cmp r9d, 6
        je .sls_a4_multi_reg
        cmp r9d, 7
        je .sls_a4_multi_imm
        jmp .sls_unk

    .sls_a4_rqro_reg:
        // bit 22 must be 0, Rm != 31
        test r12d, 0x00400000
        jnz .sls_unk
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sls_unk
        lea ecx, [r10d + tbl.MN_LD1RQB]
        test r12d, 0x00200000
        jz .sls_a4_rq_m
        lea ecx, [r10d + tbl.MN_LD1ROB]
    .sls_a4_rq_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        lea esi, [r10d + t.ARR_B]
        call _sls_add_z1_pgz
        mov edx, r10d                       // lsl = msz
        jmp .sls_emit_sreg

    .sls_a4_rqro_imm:
        // bit 22 must be 0
        test r12d, 0x00400000
        jnz .sls_unk
        // Check bit 20 == 1 -> LD1W/D { Zt.q }, Pg/z, [Xn{, #simm4, mul vl}] (bit24==1, bit21==0)
        test r12d, 0x00100000
        jnz .sls_a4_ld1q_imm
        // LD1RQ* (bit21==0, *16) / LD1RO* (bit21==1, *32)
        lea ecx, [r10d + tbl.MN_LD1RQB]
        mov edx, 4                          // shl 4 (*16)
        test r12d, 0x00200000
        jz .sls_a4_rqi_m
        lea ecx, [r10d + tbl.MN_LD1ROB]
        mov edx, 5                          // shl 5 (*32)
    .sls_a4_rqi_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        push rdx
        lea esi, [r10d + t.ARR_B]
        call _sls_add_z1_pgz
        call _add_op
        pop rcx                             // shift (4 or 5)
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 15
        shl rax, 60
        sar rax, 60
        sal rax, cl
        test rax, rax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED
        xor eax, eax
        ret

    .sls_a4_ld1q_imm:
        test r12d, 0x00200000
        jnz .sls_unk
        cmp r10d, 2
        jb .sls_unk
        mov ecx, tbl.MN_LD1W
        cmp r10d, 2
        je .sls_a4_l1qi_m
        mov ecx, tbl.MN_LD1D
    .sls_a4_l1qi_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        mov esi, t.ARR_Q
        call _sls_add_z1_pgz
        mov edx, 1
        jmp .sls_emit_imm4_vl

    .sls_a4_q_reg:
        // bits[22:21] == 00 -> LD1W/D { Zt.q }, Pg/z, [Xn, Xm, lsl #2/3]
        // bits[22:21] == 01 -> LD2Q/3Q/4Q (r10d in 1..3), [Xn, Xm, lsl #4]
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sls_unk
        mov eax, r12d
        shr eax, 21
        and eax, 3
        test eax, eax
        jz .sls_a4_l1qr
        cmp eax, 1
        jne .sls_unk
        test r10d, r10d
        jz .sls_unk
        // r10d = 1(ld2q), 2(ld3q), 3(ld4q)
        mov ecx, tbl.MN_LD2Q
        cmp r10d, 1
        je .sls_a4_lqr_go
        mov ecx, tbl.MN_LD3Q
        cmp r10d, 2
        je .sls_a4_lqr_go
        mov ecx, tbl.MN_LD4Q
    .sls_a4_lqr_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        lea edx, [r10d + 1]                 // nreg = 2,3,4
        mov esi, t.ARR_Q
        call _sls_add_zn_pgz
        mov edx, 4                          // lsl #4
        jmp .sls_emit_sreg
    .sls_a4_l1qr:
        cmp r10d, 2
        jb .sls_unk
        mov ecx, tbl.MN_LD1W
        mov edx, 2
        cmp r10d, 2
        je .sls_a4_l1qr_m
        mov ecx, tbl.MN_LD1D
        mov edx, 3
    .sls_a4_l1qr_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        push rdx
        mov esi, t.ARR_Q
        call _sls_add_z1_pgz
        pop rdx
        jmp .sls_emit_sreg

    .sls_a4_multi_reg:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sls_unk
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // 0=ldnt1, 1=ld2, 2=ld3, 3=ld4
        call _sls_ldn_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        lea edx, [eax + 1]
        lea esi, [r10d + t.ARR_B]
        call _sls_add_zn_pgz
        mov edx, r10d
        jmp .sls_emit_sreg

    .sls_a4_multi_imm:
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // 0..3
        test r12d, 0x00100000               // bit 20
        jnz .sls_a4_lqi_chk
        call _sls_ldn_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        lea edx, [eax + 1]                  // nreg = 1..4
        push rdx
        lea esi, [r10d + t.ARR_B]
        call _sls_add_zn_pgz
        pop rdx
        jmp .sls_emit_imm4_vl
    .sls_a4_lqi_chk:
        // bit20==1, bits[22:21]==00, r10d in 1..3 -> LD2Q/3Q/4Q imm
        test eax, eax
        jnz .sls_unk
        test r10d, r10d
        jz .sls_unk
        mov ecx, tbl.MN_LD2Q
        cmp r10d, 1
        je .sls_a4_lqi_go
        mov ecx, tbl.MN_LD3Q
        cmp r10d, 2
        je .sls_a4_lqi_go
        mov ecx, tbl.MN_LD4Q
    .sls_a4_lqi_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_READ
        lea edx, [r10d + 1]                 // nreg = 2,3,4
        push rdx
        mov esi, t.ARR_Q
        call _sls_add_zn_pgz
        pop rdx
        jmp .sls_emit_imm4_vl

    // =========================================================================
    // 0xE4/0xE5: STR P, ST1Q, STNT1*, ST2/3/4*, Scatter ST1*
    // =========================================================================
    .sls_e4:
        // 1. STR Pt, [Xn, #imm9, mul vl]: (w & 0xFFC0E010) == 0xE5800000
        mov eax, r12d
        and eax, 0xFFC0E010
        cmp eax, 0xE5800000
        je .sls_str_p
        test r9d, r9d
        jz .sls_e4_stnq
        cmp r9d, 1
        je .sls_e4_stnt_g
        cmp r9d, 3
        je .sls_e4_multi_reg
        cmp r9d, 7
        je .sls_e4_multi_imm
        cmp r9d, 4
        je .sls_e4_scat_xw
        cmp r9d, 6
        je .sls_e4_scat_xw
        cmp r9d, 5
        je .sls_e4_scat_5
        jmp .sls_unk

    .sls_e4_stnq:
        // 0xE4 only (bit24==0): bits[23:22] = 1(st2q), 2(st3q), 3(st4q); bit21=0(imm, bit20=0), bit21=1(reg, Rm!=31)
        test r12d, 0x01000000
        jnz .sls_unk
        mov eax, r12d
        shr eax, 22
        and eax, 3                          // 1,2,3
        test eax, eax
        jz .sls_unk
        mov ecx, tbl.MN_ST2Q
        cmp eax, 1
        je .sls_e4_sq_m
        mov ecx, tbl.MN_ST3Q
        cmp eax, 2
        je .sls_e4_sq_m
        mov ecx, tbl.MN_ST4Q
    .sls_e4_sq_m:
        lea edx, [eax + 1]                  // nreg = 2,3,4
        test r12d, 0x00200000
        jnz .sls_e4_sq_reg
        test r12d, 0x00100000
        jnz .sls_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        push rdx
        mov esi, t.ARR_Q
        call _sls_add_zn_pg
        pop rdx
        jmp .sls_emit_imm4_vl
    .sls_e4_sq_reg:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sls_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov esi, t.ARR_Q
        call _sls_add_zn_pg
        mov edx, 4
        jmp .sls_emit_sreg

    .sls_e4_stnt_g:
        // ST1Q { Zt.q }, Pg, [Zn.d{, Xm}]: (w & 0xFFE0E000) == 0xE4202000
        mov eax, r12d
        and eax, 0xFFE0E000
        cmp eax, 0xE4202000
        je .sls_st1q
        // STNT1[b/h/w/d] { Zt.s/d }, Pg, [Zn.s/d{, Xm}]: bit21 == 0
        test r12d, 0x00200000
        jnz .sls_unk
        mov esi, t.ARR_D
        test r12d, 0x00400000
        jz .sls_e4_stnt_ok
        cmp r10d, 3
        je .sls_unk
        mov esi, t.ARR_S
    .sls_e4_stnt_ok:
        lea ecx, [r10d + tbl.MN_STNT1B]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        push rsi
        mov edx, 1
        call _sls_add_zn_pg
        pop rsi
        jmp .sls_emit_vx
    .sls_st1q:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ST1Q
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        mov edx, 1
        mov esi, t.ARR_Q
        call _sls_add_zn_pg
        mov esi, t.ARR_D
        jmp .sls_emit_vx

    .sls_e4_multi_reg:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sls_unk
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // 0=stnt1, 1=st2, 2=st3, 3=st4
        call _sls_stn_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        lea edx, [eax + 1]
        lea esi, [r10d + t.ARR_B]
        call _sls_add_zn_pg
        mov edx, r10d
        jmp .sls_emit_sreg

    .sls_e4_multi_imm:
        test r12d, 0x00100000
        jz .sls_unk                         // bit20==0 is contiguous st1 (handled in _dec_sve)
        mov eax, r12d
        shr eax, 21
        and eax, 3                          // 0=stnt1, 1=st2, 2=st3, 3=st4
        call _sls_stn_mnem
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        lea edx, [eax + 1]
        push rdx
        lea esi, [r10d + t.ARR_B]
        call _sls_add_zn_pg
        pop rdx
        jmp .sls_emit_imm4_vl

    .sls_e4_scat_xw:
        // r9d = 4(uxtw) or 6(sxtw); bit22=0(.d) or 1(.s, msz!=3); bit21=sc (msz==0 && sc==1 invalid)
        mov esi, t.ARR_D
        test r12d, 0x00400000
        jz .sls_e4_sxw_sc
        cmp r10d, 3
        je .sls_unk
        mov esi, t.ARR_S
    .sls_e4_sxw_sc:
        mov edx, r12d
        shr edx, 21
        and edx, 1                          // sc
        test r10d, r10d
        jnz .sls_e4_sxw_go
        test edx, edx
        jnz .sls_unk
    .sls_e4_sxw_go:
        lea ecx, [r10d + tbl.MN_ST1B]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        push rdx
        push rsi
        mov edx, 1
        call _sls_add_zn_pg
        call _add_op
        pop rsi
        pop rdx                             // sc
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        mov eax, t.SH_UXTW
        cmp r9d, 4
        je .sls_e4_sxw_sh
        mov eax, t.SH_SXTW
    .sls_e4_sxw_sh:
        mov byte [rdi + t.A64Operand.shift_type], al
        test edx, edx
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_e4_scat_5:
        // bit22==0: ST1 { Zt.d }, Pg, [Xn, Zm.d{, lsl #msz}] (sc=bit21; msz==0 && sc==1 invalid)
        // bit22==1: ST1 { Zt.s/d }, Pg, [Zn.s/d{, #imm5<<msz}] (bit21=0->.s msz!=3, bit21=1->.d)
        test r12d, 0x00400000
        jnz .sls_e4_vi
        mov edx, r12d
        shr edx, 21
        and edx, 1
        test r10d, r10d
        jnz .sls_e4_sl_go
        test edx, edx
        jnz .sls_unk
    .sls_e4_sl_go:
        lea ecx, [r10d + tbl.MN_ST1B]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        push rdx
        mov edx, 1
        mov esi, t.ARR_D
        call _sls_add_zn_pg
        call _add_op
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        test edx, edx
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret
    .sls_e4_vi:
        mov esi, t.ARR_D
        test r12d, 0x00200000
        jz .sls_e4_vi_go
        cmp r10d, 3
        je .sls_unk
        mov esi, t.ARR_S
    .sls_e4_vi_go:
        lea ecx, [r10d + tbl.MN_ST1B]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_WRITE
        push rsi
        mov edx, 1
        call _sls_add_zn_pg
        pop rsi
        jmp .sls_emit_vi_mem

    // =========================================================================
    // Shared SVE LS Emitters
    // =========================================================================
    .sls_emit_gather_xw:
        // esi=ARR_S/D, edx=sc(0/1), r10d=msz, bit22=xs(0=uxtw,1=sxtw)
        push rdx
        push rsi
        call _sls_add_z1_pgz
        call _add_op
        pop rsi
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        mov eax, t.SH_UXTW
        test r12d, 0x00400000
        jz .sls_gxw_sh
        mov eax, t.SH_SXTW
    .sls_gxw_sh:
        mov byte [rdi + t.A64Operand.shift_type], al
        test edx, edx
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_amt], r10b
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_emit_vi:
        push rsi
        call _sls_add_z1_pgz
        pop rsi
    .sls_emit_vi_mem:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_BASE
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov cl, r10b
        shl eax, cl
        test eax, eax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX
        xor eax, eax
        ret

    .sls_emit_vx:
        // [Zn.<esi>{, Xm}] (omit Xm if Rm==31)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_BASE
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        je .sls_vx_z
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_index], al
        xor eax, eax
        ret
    .sls_vx_z:
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        xor eax, eax
        ret

    .sls_emit_sreg:
        // [Xn, Xm{, lsl #edx}]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        test edx, edx
        jz .sls_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], dl
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .sls_emit_imm4_vl:
        // [Xn{, #simm4*edx, mul vl}]
        push rdx
        call _add_op
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_OFFSET
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 15
        shl rax, 60
        sar rax, 60
        imul rax, rdx
        test rax, rax
        jz .sls_ok
        mov qword [rdi + t.A64Operand.imm], rax
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_HAS_IMM
        mov word [rdi + t.A64Operand.flags], t.OPF_HEX | t.OPF_SIGNED | t.OPF_MUL_VL
    .sls_ok:
        xor eax, eax
        ret
    .sls_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // Helper: select LD1/LDFF1 signed/unsigned mnemonic: r10d=msz, eax=u(0=s,1=u), ecx=ff(0/1) -> ecx=MN_*
    _sls_ld1_mnem:
        test ecx, ecx
        jnz .slm_ff
        test eax, eax
        jz .slm_s
        lea ecx, [r10d + tbl.MN_LD1B]
        ret
    .slm_s:
        lea ecx, [r10d + tbl.MN_LD1SB]
        ret
    .slm_ff:
        test eax, eax
        jz .slm_ffs
        lea ecx, [r10d + tbl.MN_LDFF1B]
        ret
    .slm_ffs:
        lea ecx, [r10d + tbl.MN_LDFF1SB]
        ret

    // Helper: select LDNT1/LD2/LD3/LD4 mnemonic: eax=0..3, r10d=msz -> ecx=MN_*
    _sls_ldn_mnem:
        test eax, eax
        jz .sln_nt
        cmp eax, 1
        je .sln_2
        cmp eax, 2
        je .sln_3
        lea ecx, [r10d + tbl.MN_LD4B]
        ret
    .sln_nt:
        lea ecx, [r10d + tbl.MN_LDNT1B]
        ret
    .sln_2:
        lea ecx, [r10d + tbl.MN_LD2B]
        ret
    .sln_3:
        lea ecx, [r10d + tbl.MN_LD3B]
        ret

    // Helper: select STNT1/ST2/ST3/ST4 mnemonic: eax=0..3, r10d=msz -> ecx=MN_*
    _sls_stn_mnem:
        test eax, eax
        jz .ssn_nt
        cmp eax, 1
        je .ssn_2
        cmp eax, 2
        je .ssn_3
        lea ecx, [r10d + tbl.MN_ST4B]
        ret
    .ssn_nt:
        lea ecx, [r10d + tbl.MN_STNT1B]
        ret
    .ssn_2:
        lea ecx, [r10d + tbl.MN_ST2B]
        ret
    .ssn_3:
        lea ecx, [r10d + tbl.MN_ST3B]
        ret

    // Helper: add prfop (bits[3:0]) and Pg (bits[12:10])
    _sls_add_prf_pg:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_PRFOP
        mov word [rdi + t.A64Operand.flags], t.OPF_SVE_PRF
        mov eax, r12d
        and eax, 15
        mov qword [rdi + t.A64Operand.imm], rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        ret

    // Helper: add { Zt.<esi> }, Pg/z
    _sls_add_z1_pgz:
        mov edx, 1
    // Helper: add { Zt.<esi> .. (edx regs) }, Pg/z
    _sls_add_zn_pgz:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        mov byte [rdi + t.A64Operand.lane], dl
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        ret

    // Helper: add { Zt.<esi> .. (edx regs) }, Pg (no /z)
    _sls_add_zn_pg:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        mov byte [rdi + t.A64Operand.lane], dl
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        ret

    // =========================================================================
    // _dec_sve_25: SVE 0x25 Predicate Compare Imm, Pred Logicals, BRK*, WHILE*, PSEL, PEXT, CNTP/INCP/DECP, Imm ALU
    // =========================================================================
    _dec_sve_25:
        // Must have bit 24 == 1 (0x25......)
        test r12d, 0x01000000
        jz .s25_unk
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz = bits[23:22]
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7                          // b15_13 (0..7)
        test r12d, 0x00200000               // bit 21
        jnz .s25_b21_1

        // ---- bit 21 == 0 ----
        // 1. Compare Vector with Signed Imm5: b15_13 in {0, 1, 4}
        test r9d, r9d
        jz .s25_cmp_i5
        cmp r9d, 1
        je .s25_cmp_i5
        cmp r9d, 4
        je .s25_cmp_i5
        // 2. Predicate Logical / BRKA/B/N: b15_13 in {2, 3}
        cmp r9d, 2
        je .s25_plog
        cmp r9d, 3
        je .s25_plog
        // 3. BRKPA / BRKPB / BRKPAS / BRKPBS / PNEXT: b15_13 in {6, 7}
        cmp r9d, 6
        jb .s25_unk
        // PNEXT Pd.<sz>, Pg, Pd.<sz>: (w & 0xFF3FFE10) == 0x2519C400
        mov eax, r12d
        and eax, 0xFF3FFE10
        cmp eax, 0x2519C400
        je .s25_pnext
        jmp .s25_brkp

    .s25_pnext:
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PNEXT
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s25_cmp_i5:
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov eax, r12d
        shr eax, 4
        and eax, 1                          // bit 4
        test r9d, r9d
        jz .s25_ci5_0
        cmp r9d, 1
        je .s25_ci5_1
        mov ecx, tbl.MN_CMPEQ
        test eax, eax
        jz .s25_ci5_go
        mov ecx, tbl.MN_CMPNE
        jmp .s25_ci5_go
    .s25_ci5_0:
        mov ecx, tbl.MN_CMPGE
        test eax, eax
        jz .s25_ci5_go
        mov ecx, tbl.MN_CMPGT
        jmp .s25_ci5_go
    .s25_ci5_1:
        mov ecx, tbl.MN_CMPLT
        test eax, eax
        jz .s25_ci5_go
        mov ecx, tbl.MN_CMPLE
    .s25_ci5_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        shr eax, 16
        and eax, 31
        shl rax, 59
        sar rax, 59
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .s25_plog:
        // Check bit 20: 1 -> BRKA/BRKB/BRKN; 0 -> Predicate logical (AND/BIC/EOR/SEL/ORR/ORN/NOR/NAND)
        test r12d, 0x00100000
        jnz .s25_brk1
        // Predicate logical: op = (bit23<<2)|(bit9<<1)|bit4; S = bit22
        mov r10d, r12d
        shr r10d, 10
        and r10d, 15                        // Pg (0..15)
        mov r11d, r12d
        shr r11d, 5
        and r11d, 15                        // Pn (0..15)
        mov esi, r12d
        shr esi, 16
        and esi, 15                         // Pm (0..15)
        mov eax, r12d
        shr eax, 21
        and eax, 4                          // bit23 << 2
        mov ecx, r12d
        shr ecx, 8
        and ecx, 2                          // bit9 << 1
        or eax, ecx
        mov ecx, r12d
        shr ecx, 4
        and ecx, 1                          // bit4
        or eax, ecx                         // op (0..7): 0=and,1=bic,2=eor,3=sel,4=orr,5=orn,6=nor,7=nand
        // Check S (bit 22)
        test r8d, 1
        jz .s25_pl_ns
        // S==1: op==3 (sel) is UNALLOCATED!
        cmp eax, 3
        je .s25_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        // Check aliases: ANDS(0) Pn==Pm -> MOVS Pd.b, Pg/z, Pn.b; ORRS(4) Pn==Pm==Pg -> MOVS Pd.b, Pn.b; EORS(2) Pm==Pg -> NOTS Pd.b, Pg/z, Pn.b
        test eax, eax
        jz .s25_pl_ands
        cmp eax, 2
        je .s25_pl_eors
        cmp eax, 4
        je .s25_pl_orrs
        mov ecx, tbl.MN_BICS
        cmp eax, 1
        je .s25_pl_4op
        mov ecx, tbl.MN_ORNS
        cmp eax, 5
        je .s25_pl_4op
        mov ecx, tbl.MN_NORS
        cmp eax, 6
        je .s25_pl_4op
        mov ecx, tbl.MN_NANDS
        jmp .s25_pl_4op
    .s25_pl_ands:
        cmp r11d, esi
        jne .s25_pl_ands4
        mov ecx, tbl.MN_MOVS
        jmp .s25_pl_3op_z
    .s25_pl_ands4:
        mov ecx, tbl.MN_ANDS
        jmp .s25_pl_4op
    .s25_pl_eors:
        cmp esi, r10d
        jne .s25_pl_eors4
        mov ecx, tbl.MN_NOTS
        jmp .s25_pl_3op_z
    .s25_pl_eors4:
        mov ecx, tbl.MN_EORS
        jmp .s25_pl_4op
    .s25_pl_orrs:
        cmp r11d, esi
        jne .s25_pl_orrs4
        cmp r11d, r10d
        jne .s25_pl_orrs4
        mov ecx, tbl.MN_MOVS
        jmp .s25_pl_2op
    .s25_pl_orrs4:
        mov ecx, tbl.MN_ORRS
        jmp .s25_pl_4op

    .s25_pl_ns:
        // S==0: check aliases
        test eax, eax
        jz .s25_pl_and
        cmp eax, 2
        je .s25_pl_eor
        cmp eax, 3
        je .s25_pl_sel
        cmp eax, 4
        je .s25_pl_orr
        mov ecx, tbl.MN_BIC
        cmp eax, 1
        je .s25_pl_4op
        mov ecx, tbl.MN_ORN
        cmp eax, 5
        je .s25_pl_4op
        mov ecx, tbl.MN_NOR
        cmp eax, 6
        je .s25_pl_4op
        mov ecx, tbl.MN_NAND
        jmp .s25_pl_4op
    .s25_pl_and:
        cmp r11d, esi
        jne .s25_pl_and4
        mov ecx, tbl.MN_MOV
        jmp .s25_pl_3op_z
    .s25_pl_and4:
        mov ecx, tbl.MN_AND
        jmp .s25_pl_4op
    .s25_pl_eor:
        cmp esi, r10d
        jne .s25_pl_eor4
        mov ecx, tbl.MN_NOT
        jmp .s25_pl_3op_z
    .s25_pl_eor4:
        mov ecx, tbl.MN_EOR
        jmp .s25_pl_4op
    .s25_pl_orr:
        cmp r11d, esi
        jne .s25_pl_orr4
        cmp r11d, r10d
        jne .s25_pl_orr4
        mov ecx, tbl.MN_MOV
        jmp .s25_pl_2op
    .s25_pl_orr4:
        mov ecx, tbl.MN_ORR
        jmp .s25_pl_4op
    .s25_pl_sel:
        mov eax, r12d
        and eax, 15                         // Pd
        cmp esi, eax
        jne .s25_pl_sel4
        mov ecx, tbl.MN_MOV
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov edx, t.ARR_P_M
        jmp .s25_pl_3op_emit
    .s25_pl_sel4:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SEL
        xor edx, edx                        // Pg has no /z
        jmp .s25_pl_4op_emit
    .s25_pl_2op:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov byte [rdi + t.A64Operand.reg_id], r11b
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        xor eax, eax
        ret
    .s25_pl_3op_z:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov edx, t.ARR_P_Z
    .s25_pl_3op_emit:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov byte [rdi + t.A64Operand.reg_id], r10b
        mov byte [rdi + t.A64Operand.arr], dl
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov byte [rdi + t.A64Operand.reg_id], r11b
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        xor eax, eax
        ret
    .s25_pl_4op:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov edx, t.ARR_P_Z
    .s25_pl_4op_emit:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov byte [rdi + t.A64Operand.reg_id], r10b
        mov byte [rdi + t.A64Operand.arr], dl
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov byte [rdi + t.A64Operand.reg_id], r11b
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        xor eax, eax
        ret

    .s25_brk1:
        // bit 9 must be 0
        test r12d, 0x200
        jnz .s25_unk
        mov r10d, r12d
        shr r10d, 10
        and r10d, 15                        // Pg
        mov r11d, r12d
        shr r11d, 5
        and r11d, 15                        // Pn
        mov eax, r12d
        shr eax, 16
        and eax, 15                         // bits[19:16]
        cmp eax, 8
        je .s25_brkn
        test eax, eax
        jnz .s25_unk
        // BRKA/BRKAS/BRKB/BRKBS: r8d bit1=b, bit0=S; bit4=M(0=/z,1=/m; invalid if S==1)
        mov edx, t.ARR_P_Z
        test r12d, 0x10
        jz .s25_brk1_m_ok
        test r8d, 1
        jnz .s25_unk
        mov edx, t.ARR_P_M
    .s25_brk1_m_ok:
        mov ecx, tbl.MN_BRKA
        test r8d, 2
        jz .s25_brk1_s
        mov ecx, tbl.MN_BRKB
    .s25_brk1_s:
        test r8d, 1
        jz .s25_brk1_go
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        add ecx, 1                          // MN_BRKAS / MN_BRKBS (check consecutive!)
        cmp r8d, 1
        je .s25_brk1_as
        mov ecx, tbl.MN_BRKBS
        jmp .s25_brk1_go
    .s25_brk1_as:
        mov ecx, tbl.MN_BRKAS
    .s25_brk1_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .s25_pl_3op_emit
    .s25_brkn:
        // BRKN / BRKNS: bit23==0, bit4==0
        test r8d, 2
        jnz .s25_unk
        test r12d, 0x10
        jnz .s25_unk
        mov ecx, tbl.MN_BRKN
        test r8d, 1
        jz .s25_brkn_go
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_BRKNS
    .s25_brkn_go:
        mov esi, r12d
        and esi, 15                         // op3 = Pd
        jmp .s25_pl_4op

    .s25_brkp:
        // BRKPA/BRKPB/BRKPAS/BRKPBS: bit23==0, bit20==0, bit9==0
        test r8d, 2
        jnz .s25_unk
        test r12d, 0x00100200
        jnz .s25_unk
        mov r10d, r12d
        shr r10d, 10
        and r10d, 15                        // Pg
        mov r11d, r12d
        shr r11d, 5
        and r11d, 15                        // Pn
        mov esi, r12d
        shr esi, 16
        and esi, 15                         // Pm
        test r12d, 0x10
        jnz .s25_brkpb
        mov ecx, tbl.MN_BRKPA
        test r8d, 1
        jz .s25_pl_4op
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_BRKPAS
        jmp .s25_pl_4op
    .s25_brkpb:
        mov ecx, tbl.MN_BRKPB
        test r8d, 1
        jz .s25_pl_4op
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_BRKPBS
        jmp .s25_pl_4op

    // ---- bit 21 == 1 ----
    .s25_b21_1:
        test r9d, r9d
        jz .s25_while_ge
        cmp r9d, 1
        jne .s25_b21_n1
        // Check CTERMEQ / CTERMNE: (w & 0xFFA0FC0F) == 0x25A02000 (sz in {2,3}, b21=1, b15_10=001000, b4=ne, b3_0=0)
        mov eax, r12d
        and eax, 0xFFA0FC0F
        cmp eax, 0x25A02000
        je .s25_cterm
        jmp .s25_while_rw
    .s25_cterm:
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_CTERMEQ
        test r12d, 0x10
        jz .s25_ct_m
        mov ecx, tbl.MN_CTERMNE
    .s25_ct_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.RC_W
        cmp r8d, 3
        jne .s25_ct_r
        mov r10d, t.RC_X
    .s25_ct_r:
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, r10d
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .s25_b21_n1:
        cmp r9d, 2
        je .s25_b21_23
        cmp r9d, 3
        je .s25_b21_23
        cmp r9d, 4
        je .s25_cnt_incp
        cmp r9d, 5
        je .s25_cnt_incp
        jmp .s25_imm_alu                    // r9d in {6, 7}

    .s25_while_ge:
        // WHILEGE/GT/HS/HI: bit10==0, bit12=sf, bit11=u, bit4=eq
        test r12d, 0x400
        jnz .s25_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_WHILEGE
        test r12d, 0x800
        jz .s25_wg_eq
        mov ecx, tbl.MN_WHILEHS
    .s25_wg_eq:
        test r12d, 0x10
        jz .s25_wg_emit
        cmp ecx, tbl.MN_WHILEGE
        je .s25_wg_gt
        mov ecx, tbl.MN_WHILEHI
        jmp .s25_wg_emit
    .s25_wg_gt:
        mov ecx, tbl.MN_WHILEGT
    .s25_wg_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov edx, t.RC_W
        test r12d, 0x1000
        jz .s25_wg_gp
        mov edx, t.RC_X
    .s25_wg_gp:
        mov eax, edx
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, edx
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .s25_while_rw:
        // WHILERW (bit4=0) / WHILEWR (bit4=1): bits[12:10]==100
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 4
        jne .s25_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_WHILEWR
        test r12d, 0x10
        jz .s25_wrw_go
        mov ecx, tbl.MN_WHILERW
    .s25_wrw_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .s25_b21_23:
        // Check PEXT: (w & 0xFF3FF810) == 0x25207010 (b15_13==3, b20_16==0, bit12==1, bit11==0, bit4==1)
        mov eax, r12d
        and eax, 0xFF3FF810
        cmp eax, 0x25207010
        je .s25_pext
        // Check WHILE* counter (bit12==0, bit4==1): pn(8+bits[2:0]).<sz>, Xn, Xm, vlx2(r9d=2)/vlx4(r9d=3)
        test r12d, 0x1000
        jnz .s25_b21_23_m1
        test r12d, 0x10
        jz .s25_psel
        // WHILE* counter
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov eax, r12d
        shr eax, 10
        and eax, 3                          // (u<<1)|lt
        shl eax, 1
        mov ecx, r12d
        shr ecx, 3
        and ecx, 1                          // eq
        or eax, ecx                         // 0=ge,1=gt,2=lt,3=le,4=hs,5=hi,6=lo,7=ls
        call _s25_while_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_PN
        mov eax, r12d
        and eax, 7
        add eax, 8
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLX
        mov eax, 2
        cmp r9d, 2
        je .s25_wc_vlx
        mov eax, 4
    .s25_wc_vlx:
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .s25_b21_23_m1:
        // bit12==1: if r9d==2 & bit4==1 -> WHILE* pair { pN.t, pM.t }, Xn, Xm
        //           else if bit4==0 & bit9==0 -> PSEL
        test r12d, 0x10
        jz .s25_psel
        cmp r9d, 2
        jne .s25_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov eax, r12d
        shr eax, 10
        and eax, 3
        shl eax, 1
        mov ecx, r12d
        and ecx, 1                          // eq = bit 0
        or eax, ecx
        call _s25_while_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 14                         // bits[3:1]*2 (even p0..p14)
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], 2
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        mov eax, t.RC_X
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .s25_psel:
        // PSEL: bit15==0, bit14==1 (r9d in {2,3}), bit9==0, bit4==0
        test r12d, 0x210
        jnz .s25_unk
        mov eax, r8d
        shl eax, 3
        mov ecx, r12d
        shr ecx, 18
        and ecx, 7
        or eax, ecx                         // imm5
        test eax, eax
        jz .s25_unk
        bsf ecx, eax                        // sz = 0..3
        cmp ecx, 3
        ja .s25_unk
        mov edx, ecx
        add ecx, 1
        shr eax, cl                         // idx
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PSEL
        push rax                            // save idx
        push rdx                            // save sz
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        pop rdx                             // sz
        pop rax                             // idx
        mov byte [rdi + t.A64Operand.kind], t.OP_P_IDX
        mov ecx, r12d
        shr ecx, 5
        and ecx, 15
        mov byte [rdi + t.A64Operand.reg_id], cl
        lea ecx, [edx + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], cl
        mov ecx, r12d
        shr ecx, 16
        and ecx, 3
        mov byte [rdi + t.A64Operand.lane], cl
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .s25_pext:
        // PEXT single (bit10=0, bit4=1): Pd.<sz>, PNn[imm2]
        // PEXT pair   (bit10=1, bit4=1, bit9=0): { Pd.<sz>, P(d+1).<sz> }, PNn[imm1]
        test r12d, 0x10
        jz .s25_unk
        test r12d, 0x400
        jnz .s25_pext_pair
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PEXT
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_PN
        mov eax, r12d
        shr eax, 5
        and eax, 7
        add eax, 8
        mov byte [rdi + t.A64Operand.reg_id], al
        mov eax, r12d
        shr eax, 8
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret
    .s25_pext_pair:
        test r12d, 0x200
        jnz .s25_unk
        test r12d, 0x10
        jz .s25_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PEXT
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], 2
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_PN
        mov eax, r12d
        shr eax, 5
        and eax, 7
        add eax, 8
        mov byte [rdi + t.A64Operand.reg_id], al
        mov eax, r12d
        shr eax, 8
        and eax, 1
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret

    .s25_cnt_incp:
        // r9d in {4, 5}: CNTP, FIRSTP, LASTP, INCP, DECP, SQINCP, UQINCP, SQDECP, UQDECP
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // opc (bits[20:16])
        test eax, eax
        jz .s25_cntp
        cmp eax, 1
        je .s25_firstp
        cmp eax, 2
        je .s25_lastp
        cmp r9d, 4
        jne .s25_unk
        cmp eax, 8
        jb .s25_unk
        cmp eax, 13
        ja .s25_unk
        // INCP/DECP/SQINCP/UQINCP/SQDECP/UQDECP: bits[12:11]==00 (Z) or 01 (GP)
        mov edx, r12d
        shr edx, 11
        and edx, 3
        cmp edx, 1
        ja .s25_unk
        // Check bit 9==0
        test r12d, 0x200
        jnz .s25_unk
        mov ecx, tbl.MN_SQINCP
        cmp eax, 8
        je .s25_ip_m
        mov ecx, tbl.MN_UQINCP
        cmp eax, 9
        je .s25_ip_m
        mov ecx, tbl.MN_SQDECP
        cmp eax, 10
        je .s25_ip_m
        mov ecx, tbl.MN_UQDECP
        cmp eax, 11
        je .s25_ip_m
        mov ecx, tbl.MN_INCP
        cmp eax, 12
        je .s25_ip_m
        mov ecx, tbl.MN_DECP
    .s25_ip_m:
        test edx, edx
        jz .s25_ip_z
        // GP form: bit10 = sf(0=32/W, 1=64/X); INCP/DECP require sf==1 (bit10==0? wait: check 25ad88d3 decp x19, p6.s -> bit10=0!)
        // Wait: 25a88826 sqincp x6, p1.s, w6 -> bit10=0; 25ea8df0 sqdecp x16, p15.d -> bit10=1!
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov esi, t.RC_X
        cmp eax, 12
        jae .s25_ip_gp_xd
        test r12d, 0x400
        jnz .s25_ip_gp_xd
        // 32-bit saturating: UQINCP/UQDECP -> wD, Pm.t; SQINCP/SQDECP -> xD, Pm.t, wD
        test eax, 1
        jnz .s25_ip_gp_w
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, t.RC_W
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .s25_ip_gp_w:
        mov esi, t.RC_W
        jmp .s25_ip_gp_go
    .s25_ip_gp_xd:
        cmp eax, 12
        jb .s25_ip_gp_go
        test r12d, 0x400
        jnz .s25_unk                        // INCP/DECP GP requires bit10==0
    .s25_ip_gp_go:
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret
    .s25_ip_z:
        // Vector form: bit10==0, sz!=0
        test r12d, 0x400
        jnz .s25_unk
        test r8d, r8d
        jz .s25_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s25_cntp:
        // Check counter form: (w & 0xFF3FF800) == 0x25208000 (r9d==4, bit12==0, bit11==0, bit9==1 -> cntp Xd, PNn.<sz>, vlx2/vlx4)
        cmp r9d, 4
        jne .s25_cntp_p
        test r12d, 0x1800
        jnz .s25_cntp_p
        test r12d, 0x200
        jz .s25_cntp_p
        // CNTP Xd, PNn.<sz>, vlx2(bit10=0)/vlx4(bit10=1)
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_CNTP
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_PN
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLX
        mov eax, 2
        test r12d, 0x400
        jz .s25_cp_vlx
        mov eax, 4
    .s25_cp_vlx:
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret
    .s25_cntp_p:
        mov ecx, tbl.MN_CNTP
        jmp .s25_p_3op
    .s25_firstp:
        mov ecx, tbl.MN_FIRSTP
        jmp .s25_p_3op
    .s25_lastp:
        mov ecx, tbl.MN_LASTP
    .s25_p_3op:
        // bit 9 must be 0
        test r12d, 0x200
        jnz .s25_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s25_imm_alu:
        // r9d in {6, 7}: sh = bit 13 (r9d & 1); opc = bits[20:16]; imm8 = bits[12:5]
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // opc
        mov edx, r9d
        and edx, 1                          // sh (0 or 1)
        cmp eax, 25
        je .s25_fmov_u
        cmp eax, 24
        je .s25_mov_i
        cmp eax, 16
        je .s25_mul_i
        cmp eax, 8
        jb .s25_add_i
        cmp eax, 11
        ja .s25_unk
        // 8=smax, 9=umax, 10=smin, 11=umin (sh must be 0)
        test edx, edx
        jnz .s25_unk
        mov ecx, tbl.MN_SMAX
        cmp eax, 8
        je .s25_ialu_s
        mov ecx, tbl.MN_UMAX
        cmp eax, 9
        je .s25_ialu_u
        mov ecx, tbl.MN_SMIN
        cmp eax, 10
        je .s25_ialu_s
        mov ecx, tbl.MN_UMIN
        jmp .s25_ialu_u
    .s25_mul_i:
        test edx, edx
        jnz .s25_unk
        mov ecx, tbl.MN_MUL
        jmp .s25_ialu_s
    .s25_add_i:
        cmp eax, 2
        je .s25_unk
        test edx, edx
        jz .s25_ai_m
        test r8d, r8d
        jz .s25_unk                         // sh=1 invalid for .b
    .s25_ai_m:
        mov ecx, tbl.MN_ADD
        test eax, eax
        jz .s25_ialu_u
        mov ecx, tbl.MN_SUB
        cmp eax, 1
        je .s25_ialu_u
        mov ecx, tbl.MN_SUBR
        cmp eax, 3
        je .s25_ialu_u
        mov ecx, tbl.MN_SQADD
        cmp eax, 4
        je .s25_ialu_u
        mov ecx, tbl.MN_UQADD
        cmp eax, 5
        je .s25_ialu_u
        mov ecx, tbl.MN_SQSUB
        cmp eax, 6
        je .s25_ialu_u
        mov ecx, tbl.MN_UQSUB
    .s25_ialu_u:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        shr eax, 5
        and eax, 255
        xor esi, esi                        // explicit lsl #8 flag when imm8==0 && sh==1
        test edx, edx
        jz .s25_ialu_emit
        test eax, eax
        jnz .s25_ialu_sh
        mov esi, 1
        jmp .s25_ialu_emit
    .s25_ialu_sh:
        shl eax, 8
        jmp .s25_ialu_emit
    .s25_ialu_s:
        mov word [rbx + t.A64Insn.mnemonic], cx
        xor esi, esi
        mov eax, r12d
        shr eax, 5
        and eax, 255
        shl rax, 56
        sar rax, 56
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        jmp .s25_ialu_emit_f
    .s25_ialu_emit:
        mov ecx, t.OPF_HEX
    .s25_ialu_emit_f:
        push rcx
        push rax
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        pop rcx
        call _add_imm
        test esi, esi
        jz .s25_ialu_done
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], 8
    .s25_ialu_done:
        xor eax, eax
        ret

    .s25_mov_i:
        // DUP (MOV) Zd.<sz>, #imm (sh=1 invalid for .b)
        test edx, edx
        jz .s25_mi_ok
        test r8d, r8d
        jz .s25_unk
    .s25_mi_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 5
        and eax, 255
        shl rax, 56
        sar rax, 56
        test edx, edx
        jz .s25_mi_mask
        shl rax, 8
    .s25_mi_mask:
        // Truncate signed imm to element width (8/16/32/64) for hex formatting
        test r8d, r8d
        jz .s25_mi_b
        cmp r8d, 1
        je .s25_mi_h
        cmp r8d, 2
        je .s25_mi_s
        jmp .s25_mi_em
    .s25_mi_b:
        and rax, 0xFF
        jmp .s25_mi_em
    .s25_mi_h:
        and rax, 0xFFFF
        jmp .s25_mi_em
    .s25_mi_s:
        mov eax, eax
    .s25_mi_em:
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s25_fmov_u:
        // FMOV Zd.<h/s/d>, #fpimm8 (sh must be 0, sz!=0)
        test edx, edx
        jnz .s25_unk
        test r8d, r8d
        jz .s25_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov eax, r12d
        shr eax, 5
        and eax, 255
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    .s25_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // Helper: map 0..7 -> WHILEGE/GT/LT/LE/HS/HI/LO/LS
    _s25_while_mn:
        mov ecx, tbl.MN_WHILEGE
        test eax, eax
        jz .swm_ret
        mov ecx, tbl.MN_WHILEGT
        cmp eax, 1
        je .swm_ret
        mov ecx, tbl.MN_WHILELT
        cmp eax, 2
        je .swm_ret
        mov ecx, tbl.MN_WHILELE
        cmp eax, 3
        je .swm_ret
        mov ecx, tbl.MN_WHILEHS
        cmp eax, 4
        je .swm_ret
        mov ecx, tbl.MN_WHILEHI
        cmp eax, 5
        je .swm_ret
        mov ecx, tbl.MN_WHILELO
        cmp eax, 6
        je .swm_ret
        mov ecx, tbl.MN_WHILELS
    .swm_ret:
        ret

    // =========================================================================
    // _dec_sve_05: SVE 0x05 Bitmask Imm, Pred CPY/FCPY, EXT/TBL/TBX/PERM, CLAST/LAST/COMPACT/SPLICE/REV
    // =========================================================================
    _dec_sve_05:
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz / opc (bits[23:22])
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7                          // b15_13 (0..7)
        test r12d, 0x00200000               // bit 21
        jnz .s05_b21_1

        // ---- bit 21 == 0 ----
        test r12d, 0x00100000               // bit 20
        jnz .s05_pred_cpy

        // SVE Bitmask Immediate: bits[19:18] must be 00
        test r12d, 0x000C0000
        jnz .s05_unk
        mov eax, r12d
        shr eax, 17
        and eax, 1                          // N = bit 17
        mov edx, r12d
        shr edx, 11
        and edx, 63                         // immr = bits[16:11]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 63                         // imms = bits[10:5]
        push r8                             // save opc
        push rcx                            // save imms
        push rax                            // save N
        mov r8d, 1                          // sf = 1 (64-bit)
        call _decode_bitmask
        pop r9                              // N
        pop r10                             // imms
        pop r8                              // opc
        test edx, edx
        jz .s05_unk
        // Determine element arr & truncate mask from N:imms
        not r10d
        and r10d, 0x3F
        shl r9d, 6
        or r10d, r9d
        bsr r11d, r10d                      // len: 6->.d, 5->.s, 4->.h, <=3->.b
        cmp r11d, 6
        je .s05_bm_d
        cmp r11d, 5
        je .s05_bm_s
        cmp r11d, 4
        je .s05_bm_h
        mov r10d, t.ARR_B
        and rax, 0xFF
        jmp .s05_bm_mn
    .s05_bm_h:
        mov r10d, t.ARR_H
        and rax, 0xFFFF
        jmp .s05_bm_mn
    .s05_bm_s:
        mov r10d, t.ARR_S
        mov eax, eax
        jmp .s05_bm_mn
    .s05_bm_d:
        mov r10d, t.ARR_D
    .s05_bm_mn:
        cmp r8d, 3
        je .s05_dupm
        mov ecx, tbl.MN_ORR
        test r8d, r8d
        jz .s05_bm_3op
        mov ecx, tbl.MN_EOR
        cmp r8d, 1
        je .s05_bm_3op
        mov ecx, tbl.MN_AND
    .s05_bm_3op:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
    .s05_dupm:
        // DUPM vs MOV: DUPM if sext(imm, esize) fits in signed imm8 or (esize>8 && imm8<<8)
        mov rdx, rax
        cmp r10d, t.ARR_B
        je .s05_dm_b
        cmp r10d, t.ARR_H
        je .s05_dm_h
        cmp r10d, t.ARR_S
        je .s05_dm_s
        jmp .s05_dm_chk
    .s05_dm_b:
        shl rdx, 56
        sar rdx, 56
        jmp .s05_dm_is_dup
    .s05_dm_h:
        shl rdx, 48
        sar rdx, 48
        jmp .s05_dm_chk
    .s05_dm_s:
        shl rdx, 32
        sar rdx, 32
    .s05_dm_chk:
        cmp rdx, -128
        jl .s05_dm_chk8
        cmp rdx, 127
        jle .s05_dm_is_dup
    .s05_dm_chk8:
        test dl, dl
        jnz .s05_dm_is_mov
        sar rdx, 8
        cmp rdx, -128
        jl .s05_dm_is_mov
        cmp rdx, 127
        jle .s05_dm_is_dup
    .s05_dm_is_mov:
        mov ecx, tbl.MN_MOV
        jmp .s05_dm_emit
    .s05_dm_is_dup:
        mov ecx, tbl.MN_DUPM
    .s05_dm_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s05_pred_cpy:
        // bit 15 == 0 -> MOV (predicated CPY imm8); r9d == 6 -> FMOV (predicated FCPY imm8)
        cmp r9d, 6
        je .s05_pred_fmov
        cmp r9d, 3
        ja .s05_unk
        // r9d bit1 = M(0=/z, 1=/m), bit0 = sh(0/1; invalid if sz==0)
        test r9d, 1
        jz .s05_pc_ok
        test r8d, r8d
        jz .s05_unk
    .s05_pc_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 16
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov eax, t.ARR_P_Z
        test r9d, 2
        jz .s05_pc_pg
        mov eax, t.ARR_P_M
    .s05_pc_pg:
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 5
        and eax, 255
        shl rax, 56
        sar rax, 56
        test r9d, 1
        jz .s05_pc_mask
        shl rax, 8
    .s05_pc_mask:
        test r8d, r8d
        jz .s05_pc_b
        cmp r8d, 1
        je .s05_pc_h
        cmp r8d, 2
        je .s05_pc_s
        jmp .s05_pc_em
    .s05_pc_b:
        and rax, 0xFF
        jmp .s05_pc_em
    .s05_pc_h:
        and rax, 0xFFFF
        jmp .s05_pc_em
    .s05_pc_s:
        mov eax, eax
    .s05_pc_em:
        mov ecx, t.OPF_HEX
        call _add_imm
        test r9d, 1
        jz .s05_pc_done
        cmp qword [rdi + t.A64Operand.imm], 0
        jne .s05_pc_done
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], 8
    .s05_pc_done:
        xor eax, eax
        ret

    .s05_pred_fmov:
        test r8d, r8d
        jz .s05_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FMOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 16
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov eax, r12d
        shr eax, 5
        and eax, 255
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret

    // ---- bit 21 == 1 ----
    .s05_b21_1:
        test r9d, r9d
        jz .s05_ext_permq
        cmp r9d, 1
        je .s05_tbl_dup
        cmp r9d, 2
        je .s05_perm_p
        cmp r9d, 3
        je .s05_perm_z
        cmp r9d, 4
        je .s05_clast_4
        cmp r9d, 5
        je .s05_clast_5
        jmp .s05_unk

    .s05_ext_permq:
        test r8d, r8d
        jz .s05_ext1
        cmp r8d, 1
        je .s05_ext2
        cmp r8d, 2
        jne .s05_unk
        // ZIP1/2(0/1), UZP1/2(2/3), TRN1/2(6/7) .q (4,5 unallocated!)
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 4
        je .s05_unk
        cmp eax, 5
        je .s05_unk
        cmp eax, 6
        jb .s05_pq_m
        sub eax, 2                          // 6->4(trn1), 7->5(trn2)
    .s05_pq_m:
        call _s05_perm_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_Q
        jmp .s05_emit_3z
    .s05_ext1:
        // EXT Zd.b, Zd.b, Zn.b, #imm8
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_EXT
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        mov eax, r12d
        shr eax, 13
        and eax, 0xF8
        mov ecx, r12d
        shr ecx, 10
        and ecx, 7
        or eax, ecx
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
    .s05_ext2:
        // EXT Zd.b, { Zn.b, Zn+1.b }, #imm8
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_EXT
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        mov byte [rdi + t.A64Operand.lane], 2
        mov eax, r12d
        shr eax, 13
        and eax, 0xF8
        mov ecx, r12d
        shr ecx, 10
        and ecx, 7
        or eax, ecx
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s05_tbl_dup:
        mov eax, r12d
        shr eax, 10
        and eax, 7                          // bits[12:10]
        test eax, eax
        jz .s05_dup_idx
        cmp eax, 1
        je .s05_dupq_extq
        cmp eax, 2
        je .s05_tbl2
        cmp eax, 3
        je .s05_tbx
        cmp eax, 4
        je .s05_tbl1
        cmp eax, 5
        je .s05_tbxq
        cmp eax, 6
        je .s05_insr_unpk
        jmp .s05_unk

    .s05_dup_idx:
        // MOV Zd.<t>, Zn.<t>[idx]: sz=0, imm5=bits[20:16] != 0 (wait: tz=0..3, or tz=4 -> .q!)
        // Actually in DUP (indexed), bits[23:22] is part of imm5: tsz = (bits[23:22]<<5)|bits[20:16]? No, sz must be 00, imm7=(bits[23:22]<<5)|bits[20:16]!
        mov eax, r8d
        shl eax, 5
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        or eax, ecx                         // imm7
        test eax, eax
        jz .s05_unk
        bsf ecx, eax                        // tz = 0(B),1(H),2(S),3(D),4(Q)
        cmp ecx, 4
        ja .s05_unk
        mov edx, ecx
        add ecx, 1
        shr eax, cl                         // idx
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        push rax
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov rdx, qword [rsp]
        lea eax, [edx + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        pop rdx
        pop rax
        test eax, eax
        jz .s05_di_scalar
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.reg_id], cl
        lea ecx, [edx + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], cl
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret
    .s05_di_scalar:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        lea ecx, [edx + t.RC_B]
        mov byte [rdi + t.A64Operand.reg_class], cl
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.reg_id], cl
        xor eax, eax
        ret

    .s05_dupq_extq:
        // sz==0 -> DUPQ Zd.<t>, Zn.<t>[idx] (imm5=bits[20:16]); sz==1 -> EXTQ Zd.b, Zd.b, Zn.b, #imm4
        cmp r8d, 1
        je .s05_extq
        test r8d, r8d
        jnz .s05_unk
        mov eax, r12d
        shr eax, 16
        and eax, 31
        test eax, eax
        jz .s05_unk
        bsf ecx, eax
        cmp ecx, 3
        ja .s05_unk
        mov edx, ecx
        add ecx, 1
        shr eax, cl
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_DUPQ
        push rax
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov rdx, qword [rsp]
        lea eax, [edx + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        pop rdx
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        mov byte [rdi + t.A64Operand.reg_id], cl
        lea ecx, [edx + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], cl
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret
    .s05_extq:
        test r12d, 0x00100000
        jnz .s05_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_EXTQ
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        mov eax, r12d
        shr eax, 16
        and eax, 15
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s05_tbl1:
        mov edx, 1
        jmp .s05_tbl_go
    .s05_tbl2:
        mov edx, 2
    .s05_tbl_go:
        // TBL Zd.<sz>, { Zn.<sz> [, Zn+1.<sz>] }, Zm.<sz>
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TBL
        lea r10d, [r8d + t.ARR_B]
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], dl
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_tbx:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TBX
        lea r10d, [r8d + t.ARR_B]
        jmp .s05_emit_3z
    .s05_tbxq:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_TBXQ
        lea r10d, [r8d + t.ARR_B]
        jmp .s05_emit_3z

    .s05_insr_unpk:
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // bits[20:16]
        cmp eax, 4
        je .s05_insr_gp
        cmp eax, 20
        je .s05_insr_fp
        cmp eax, 24
        je .s05_rev_z_u
        cmp eax, 16
        jb .s05_chk_pmov
        cmp eax, 19
        ja .s05_unk
        // SUNPKLO(16), SUNPKHI(17), UUNPKLO(18), UUNPKHI(19): sz != 0
        test r8d, r8d
        jz .s05_unk
        mov ecx, tbl.MN_SUNPKLO
        cmp eax, 16
        je .s05_unpk_em
        mov ecx, tbl.MN_SUNPKHI
        cmp eax, 17
        je .s05_unpk_em
        mov ecx, tbl.MN_UUNPKLO
        cmp eax, 18
        je .s05_unpk_em
        mov ecx, tbl.MN_UUNPKHI
    .s05_unpk_em:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B - 1]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret
    .s05_insr_gp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_INSR
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, t.RC_W
        cmp r8d, 3
        jne .s05_igp_r
        mov eax, t.RC_X
    .s05_igp_r:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .s05_insr_fp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_INSR
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .s05_rev_z_u:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_REV
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret
    .s05_chk_pmov:
        // PMOV (to pred / to vec): bits[20:19]==01 (0x08..0x0F)
        cmp eax, 8
        jb .s05_unk
        cmp eax, 15
        ja .s05_unk
        // v = (r8d << 2) | ((eax >> 1) & 3) in 1..15
        mov edx, eax
        shr edx, 1
        and edx, 3
        mov ecx, r8d
        shl ecx, 2
        or edx, ecx                         // v (0..15)
        test edx, edx
        jz .s05_unk
        cmp edx, 1
        je .s05_pm_b
        cmp edx, 3
        jbe .s05_pm_h
        cmp edx, 7
        jbe .s05_pm_s
        mov esi, t.ARR_D
        sub edx, 8
        jmp .s05_pm_dir
    .s05_pm_b:
        mov esi, t.ARR_B
        mov edx, t.LANE_NONE
        jmp .s05_pm_dir
    .s05_pm_h:
        mov esi, t.ARR_H
        sub edx, 2
        jmp .s05_pm_dir
    .s05_pm_s:
        mov esi, t.ARR_S
        sub edx, 4
    .s05_pm_dir:
        test eax, 1
        jnz .s05_pm_tovec
        // to_pred: bit4 must be 0 -> pmov Pd.<esi>, Zn[edx]
        test r12d, 0x10
        jnz .s05_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PMOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], dl
        xor eax, eax
        ret
    .s05_pm_tovec:
        // to_vec: bit9 must be 0 -> pmov Zd[edx], Pn.<esi>
        test r12d, 0x200
        jnz .s05_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_PMOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], dl
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        xor eax, eax
        ret

    .s05_perm_p:
        // Predicate REV: (w & 0xFF3FFE10) == 0x05344000 (bit20==1, b19_16==4, b12_10==0, bit9==0, bit4==0)
        test r12d, 0x00100000
        jnz .s05_rev_p
        // Predicate ZIP1/2, UZP1/2, TRN1/2: bit20==0, bit9==0, bit4==0, bits[12:10]=0..5
        test r12d, 0x00000210
        jnz .s05_unk
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 5
        ja .s05_unk
        call _s05_perm_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 16
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret
    .s05_rev_p:
        mov eax, r12d
        and eax, 0x001F1E10
        cmp eax, 0x00140000
        jne .s05_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_REV
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_perm_z:
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 5
        ja .s05_unk
        call _s05_perm_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
    .s05_emit_3z:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_clast_4:
        // b15_13 == 4: bits[20:16] selects op!
        mov eax, r12d
        shr eax, 16
        and eax, 31
        test eax, eax
        jz .s05_cpy_fp
        cmp eax, 1
        je .s05_compact
        cmp eax, 2
        je .s05_last_fp
        cmp eax, 3
        je .s05_last_fp
        cmp eax, 4
        jb .s05_unk
        cmp eax, 7
        jbe .s05_rev_m
        cmp eax, 8
        je .s05_clast_z
        cmp eax, 9
        je .s05_clast_z
        cmp eax, 10
        je .s05_clast_fp
        cmp eax, 11
        je .s05_clast_fp
        cmp eax, 12
        je .s05_splice1
        cmp eax, 13
        je .s05_splice2
        cmp eax, 14
        je .s05_revd_m
        cmp eax, 17
        je .s05_expand
        jmp .s05_unk

    .s05_clast_5:
        // b15_13 == 5: bits[20:16] selects op!
        mov eax, r12d
        shr eax, 16
        and eax, 31
        test eax, eax
        jz .s05_last_gp
        cmp eax, 1
        je .s05_last_gp
        cmp eax, 4
        jb .s05_unk
        cmp eax, 7
        jbe .s05_rev_z
        cmp eax, 8
        je .s05_cpy_gp
        cmp eax, 14
        je .s05_revd_z
        cmp eax, 16
        je .s05_clast_gp
        cmp eax, 17
        je .s05_clast_gp
        jmp .s05_unk

    .s05_cpy_fp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .s05_cpy_gp:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        mov eax, t.RC_WSP
        cmp r8d, 3
        jne .s05_cgp_r
        mov eax, t.RC_XSP
    .s05_cgp_r:
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .s05_compact:
        mov ecx, tbl.MN_COMPACT
        jmp .s05_comp_exp
    .s05_expand:
        mov ecx, tbl.MN_EXPAND
    .s05_comp_exp:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_last_fp:
        mov ecx, tbl.MN_LASTA
        cmp eax, 2
        je .s05_lfp_m
        mov ecx, tbl.MN_LASTB
    .s05_lfp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s05_last_gp:
        mov ecx, tbl.MN_LASTA
        test eax, eax
        jz .s05_lgp_m
        mov ecx, tbl.MN_LASTB
    .s05_lgp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_W
        cmp r8d, 3
        jne .s05_lgp_r
        mov eax, t.RC_X
    .s05_lgp_r:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s05_clast_z:
        mov ecx, tbl.MN_CLASTA
        cmp eax, 8
        je .s05_cz_m
        mov ecx, tbl.MN_CLASTB
    .s05_cz_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_clast_fp:
        mov ecx, tbl.MN_CLASTA
        cmp eax, 10
        je .s05_cfp_m
        mov ecx, tbl.MN_CLASTB
    .s05_cfp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s05_clast_gp:
        mov ecx, tbl.MN_CLASTA
        cmp eax, 16
        je .s05_cgp_m
        mov ecx, tbl.MN_CLASTB
    .s05_cgp_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov esi, t.RC_W
        cmp r8d, 3
        jne .s05_clgp_r
        mov esi, t.RC_X
    .s05_clgp_r:
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov eax, esi
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s05_splice1:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SPLICE
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_splice2:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SPLICE
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret

    .s05_rev_m:
        mov esi, t.ARR_P_M
        jmp .s05_rev_go
    .s05_rev_z:
        mov esi, t.ARR_P_Z
    .s05_rev_go:
        // 4=revb(sz>=1), 5=revh(sz>=2), 6=revw(sz==3), 7=rbit(all sz)
        cmp eax, 7
        je .s05_rbit
        cmp eax, 4
        je .s05_revb
        cmp eax, 5
        je .s05_revh
        cmp r8d, 3
        jne .s05_unk
        mov ecx, tbl.MN_REVW
        jmp .s05_rev_emit
    .s05_revb:
        cmp r8d, 1
        jb .s05_unk
        mov ecx, tbl.MN_REVB
        jmp .s05_rev_emit
    .s05_revh:
        cmp r8d, 2
        jb .s05_unk
        mov ecx, tbl.MN_REVH
        jmp .s05_rev_emit
    .s05_rbit:
        mov ecx, tbl.MN_RBIT
    .s05_rev_emit:
        lea r10d, [r8d + t.ARR_B]
    .s05_rev_emit_arr:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s05_revd_m:
        test r8d, r8d
        jnz .s05_unk
        mov esi, t.ARR_P_M
        mov ecx, tbl.MN_REVD
        mov r10d, t.ARR_Q
        jmp .s05_rev_emit_arr
    .s05_revd_z:
        test r8d, r8d
        jnz .s05_unk
        mov esi, t.ARR_P_Z
        mov ecx, tbl.MN_REVD
        mov r10d, t.ARR_Q
        jmp .s05_rev_emit_arr

    .s05_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    _s05_perm_mn:
        mov ecx, tbl.MN_ZIP1
        test eax, eax
        jz .spm_ret
        mov ecx, tbl.MN_ZIP2
        cmp eax, 1
        je .spm_ret
        mov ecx, tbl.MN_UZP1
        cmp eax, 2
        je .spm_ret
        mov ecx, tbl.MN_UZP2
        cmp eax, 3
        je .spm_ret
        mov ecx, tbl.MN_TRN1
        cmp eax, 4
        je .spm_ret
        mov ecx, tbl.MN_TRN2
    .spm_ret:
        ret

    // =========================================================================
    // _dec_sve_04: SVE 0x04 Reductions, Pred Shifts/Unary, XAR/EOR3/BSL, INDEX/ADDVL, MUL/SQDMULH, Shifts, ADR, CNT/INC/DEC
    // =========================================================================
    _dec_sve_04:
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz (bits[23:22])
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7                          // b15_13 (0..7)
        test r12d, 0x00200000               // bit 21
        jnz .s04_b21_1

        // ---- bit 21 == 0 ----
        test r9d, r9d
        jz .s04_b0_0
        cmp r9d, 1
        je .s04_reduc
        cmp r9d, 4
        je .s04_pshift
        cmp r9d, 5
        je .s04_punary
        jmp .s04_unk

    .s04_b0_0:
        // ADDPT(4) / SUBPT(5) Zd.d, Pg/m, Zd.d, Zm.d: sz==3, bits[20:16] in {4, 5}
        cmp r8d, 3
        jne .s04_unk
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov ecx, tbl.MN_ADDPT
        cmp eax, 4
        je .s04_b0_pt
        mov ecx, tbl.MN_SUBPT
        cmp eax, 5
        jne .s04_unk
    .s04_b0_pt:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_D
        jmp .s04_emit_z_pm_z_zm

    .s04_reduc:
        // b15_13 == 1: Reductions & MOVPRFX (bits[20:16])
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 16
        je .s04_movprfx_z
        cmp eax, 17
        je .s04_movprfx_m
        // SADDV(0)/UADDV(1): d, p, z.<b/h/s> (sz!=3)
        cmp eax, 1
        jbe .s04_addv
        // ADDQV(5): vD.<16b/8h/4s/2d>, p, zN.<sz>
        cmp eax, 5
        je .s04_addqv
        // SMAXV(8), UMAXV(9), SMINV(10), UMINV(11), ORV(24), EORV(25), ANDV(26)
        cmp eax, 8
        jb .s04_unk
        cmp eax, 11
        jbe .s04_red_sc
        cmp eax, 15
        jbe .s04_red_qv_mm
        cmp eax, 24
        jb .s04_unk
        cmp eax, 26
        jbe .s04_red_sc_log
        cmp eax, 28
        jb .s04_unk
        cmp eax, 30
        jbe .s04_red_qv_log
        jmp .s04_unk

    .s04_movprfx_z:
        mov esi, t.ARR_P_Z
        jmp .s04_mpx_go
    .s04_movprfx_m:
        mov esi, t.ARR_P_M
    .s04_mpx_go:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOVPRFX
        lea r10d, [r8d + t.ARR_B]
        jmp .s04_emit_z_p_zn

    .s04_addv:
        mov ecx, tbl.MN_UADDV
        test eax, eax
        jnz .s04_av_go
        cmp r8d, 3
        je .s04_unk
        mov ecx, tbl.MN_SADDV
    .s04_av_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_D
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .s04_red_tail

    .s04_red_sc:
        mov ecx, tbl.MN_SMAXV
        cmp eax, 8
        je .s04_rs_go
        mov ecx, tbl.MN_UMAXV
        cmp eax, 9
        je .s04_rs_go
        mov ecx, tbl.MN_SMINV
        cmp eax, 10
        je .s04_rs_go
        mov ecx, tbl.MN_UMINV
        jmp .s04_rs_go
    .s04_red_sc_log:
        mov ecx, tbl.MN_ORV
        cmp eax, 24
        je .s04_rs_go
        mov ecx, tbl.MN_EORV
        cmp eax, 25
        je .s04_rs_go
        mov ecx, tbl.MN_ANDV
    .s04_rs_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
    .s04_red_tail:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s04_addqv:
        mov ecx, tbl.MN_ADDQV
        jmp .s04_qv_go
    .s04_red_qv_mm:
        mov ecx, tbl.MN_SMAXQV
        cmp eax, 12
        je .s04_qv_go
        mov ecx, tbl.MN_UMAXQV
        cmp eax, 13
        je .s04_qv_go
        mov ecx, tbl.MN_SMINQV
        cmp eax, 14
        je .s04_qv_go
        mov ecx, tbl.MN_UMINQV
        jmp .s04_qv_go
    .s04_red_qv_log:
        mov ecx, tbl.MN_ORQV
        cmp eax, 28
        je .s04_qv_go
        mov ecx, tbl.MN_EORQV
        cmp eax, 29
        je .s04_qv_go
        mov ecx, tbl.MN_ANDQV
    .s04_qv_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        lea ecx, [r8d * 2 + t.ARR_16B]      // 0->16b(2), 1->8h(4), 2->4s(6), 3->2d(8)
        mov edx, t.LANE_NONE
        call _add_vreg
        jmp .s04_red_tail

    .s04_pshift:
        // b15_13 == 4: bit20==1 -> predicated reg shifts; bit20==0 -> predicated imm shifts
        mov eax, r12d
        shr eax, 16
        and eax, 31
        test eax, 16
        jz .s04_psh_imm
        and eax, 15
        // 0=asr,1=lsr,3=lsl, 4=asrr,5=lsrr,7=lslr, 8=asr(wide),9=lsr(wide),11=lsl(wide)
        cmp eax, 8
        jae .s04_psh_wide
        mov ecx, tbl.MN_ASR
        test eax, eax
        jz .s04_psh_rgo
        mov ecx, tbl.MN_LSR
        cmp eax, 1
        je .s04_psh_rgo
        mov ecx, tbl.MN_LSL
        cmp eax, 3
        je .s04_psh_rgo
        mov ecx, tbl.MN_ASRR
        cmp eax, 4
        je .s04_psh_rgo
        mov ecx, tbl.MN_LSRR
        cmp eax, 5
        je .s04_psh_rgo
        mov ecx, tbl.MN_LSLR
        cmp eax, 7
        jne .s04_unk
    .s04_psh_rgo:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        jmp .s04_emit_z_pm_z_zm
    .s04_psh_wide:
        cmp r8d, 3
        je .s04_unk
        mov ecx, tbl.MN_ASR
        cmp eax, 8
        je .s04_pshw_go
        mov ecx, tbl.MN_LSR
        cmp eax, 9
        je .s04_pshw_go
        mov ecx, tbl.MN_LSL
        cmp eax, 11
        jne .s04_unk
    .s04_pshw_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        xor eax, eax
        ret

    .s04_psh_imm:
        // Predicated imm shift: tsz = (r8d << 2) | bits[9:8]; imm3 = bits[7:5]
        // 0=asr(R), 1=lsr(R), 3=lsl(L), 4=asrd(R), 6=sqshl(L), 7=uqshl(L), 12=srshr(R), 13=urshr(R), 15=sqshlu(L)
        mov edx, r8d
        shl edx, 2
        mov ecx, r12d
        shr ecx, 8
        and ecx, 3
        or edx, ecx                         // tsz (0..15)
        test edx, edx
        jz .s04_unk
        bsr r10d, edx                       // esz = 0(B),1(H),2(S),3(D)
        mov esi, r12d
        shr esi, 5
        and esi, 7                          // imm3
        mov r11d, 1
        mov cl, r10b
        shl r11d, cl                        // 1,2,4,8
        mov ecx, edx
        sub ecx, r11d                       // tsz - (1<<esz)
        shl ecx, 3
        or ecx, esi                         // sh_left = ((tsz - (1<<esz)) << 3) | imm3
        mov r11d, 8
        push rcx
        mov cl, r10b
        shl r11d, cl                        // ebits = 8,16,32,64
        pop rcx
        mov edx, r11d
        sub edx, ecx                        // sh_right = ebits - sh_left
        // Select mnemonic & direction (eax=opc 0..15)
        mov r11d, edx                       // default right shift
        mov edx, tbl.MN_ASR
        test eax, eax
        jz .s04_pshi_go
        mov edx, tbl.MN_LSR
        cmp eax, 1
        je .s04_pshi_go
        mov edx, tbl.MN_ASRD
        cmp eax, 4
        je .s04_pshi_go
        mov edx, tbl.MN_SRSHR
        cmp eax, 12
        je .s04_pshi_go
        mov edx, tbl.MN_URSHR
        cmp eax, 13
        je .s04_pshi_go
        // Left shifts use sh_left (ecx)
        mov r11d, ecx
        mov edx, tbl.MN_LSL
        cmp eax, 3
        je .s04_pshi_go
        mov edx, tbl.MN_SQSHL
        cmp eax, 6
        je .s04_pshi_go
        mov edx, tbl.MN_UQSHL
        cmp eax, 7
        je .s04_pshi_go
        mov edx, tbl.MN_SQSHLU
        cmp eax, 15
        jne .s04_unk
    .s04_pshi_go:
        mov word [rbx + t.A64Insn.mnemonic], dx
        add r10d, t.ARR_B
        push r11
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s04_punary:
        // b15_13 == 5: bit20=M (0=/z, 1=/m), bits[19:16]=opc
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov esi, t.ARR_P_Z
        test eax, 16
        jz .s04_pu_op
        mov esi, t.ARR_P_M
    .s04_pu_op:
        and eax, 15
        // 0=sxtb(sz>=1), 1=uxtb(sz>=1), 2=sxth(sz>=2), 3=uxth(sz>=2), 4=sxtw(sz==3), 5=uxtw(sz==3)
        // 6=abs, 7=neg, 8=cls, 9=clz, 10=cnt, 11=cnot, 12=fabs(sz>=1), 13=fneg(sz>=1), 14=not
        cmp eax, 14
        ja .s04_unk
        cmp eax, 1
        jbe .s04_pu_xtb
        cmp eax, 3
        jbe .s04_pu_xth
        cmp eax, 5
        jbe .s04_pu_xtw
        cmp eax, 12
        je .s04_pu_fabs
        cmp eax, 13
        je .s04_pu_fneg
        mov ecx, tbl.MN_ABS
        cmp eax, 6
        je .s04_pu_go
        mov ecx, tbl.MN_NEG
        cmp eax, 7
        je .s04_pu_go
        mov ecx, tbl.MN_CLS
        cmp eax, 8
        je .s04_pu_go
        mov ecx, tbl.MN_CLZ
        cmp eax, 9
        je .s04_pu_go
        mov ecx, tbl.MN_CNT
        cmp eax, 10
        je .s04_pu_go
        mov ecx, tbl.MN_CNOT
        cmp eax, 11
        je .s04_pu_go
        mov ecx, tbl.MN_NOT
        jmp .s04_pu_go
    .s04_pu_xtb:
        cmp r8d, 1
        jb .s04_unk
        mov ecx, tbl.MN_SXTB
        test eax, eax
        jz .s04_pu_go
        mov ecx, tbl.MN_UXTB
        jmp .s04_pu_go
    .s04_pu_xth:
        cmp r8d, 2
        jb .s04_unk
        mov ecx, tbl.MN_SXTH
        cmp eax, 2
        je .s04_pu_go
        mov ecx, tbl.MN_UXTH
        jmp .s04_pu_go
    .s04_pu_xtw:
        cmp r8d, 3
        jne .s04_unk
        mov ecx, tbl.MN_SXTW
        cmp eax, 4
        je .s04_pu_go
        mov ecx, tbl.MN_UXTW
        jmp .s04_pu_go
    .s04_pu_fabs:
        cmp r8d, 1
        jb .s04_unk
        mov ecx, tbl.MN_FABS
        jmp .s04_pu_go
    .s04_pu_fneg:
        cmp r8d, 1
        jb .s04_unk
        mov ecx, tbl.MN_FNEG
    .s04_pu_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
    .s04_emit_z_p_zn:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s04_emit_z_pm_z_zm:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    // ---- bit 21 == 1 ----
    .s04_b21_1:
        test r9d, r9d
        jz .s04_b1_0
        cmp r9d, 1
        je .s04_b1_1
        cmp r9d, 2
        je .s04_b1_2
        cmp r9d, 3
        je .s04_b1_3
        cmp r9d, 4
        je .s04_b1_4
        cmp r9d, 5
        je .s04_b1_5
        cmp r9d, 6
        je .s04_b1_6
        jmp .s04_b1_7

    .s04_b1_0:
        // ADDPT(2) / SUBPT(3) unpred: sz==3, bits[12:10] in {2,3}
        cmp r8d, 3
        jne .s04_unk
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov ecx, tbl.MN_ADDPT
        cmp eax, 2
        je .s04_3z_d
        mov ecx, tbl.MN_SUBPT
        cmp eax, 3
        jne .s04_unk
    .s04_3z_d:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_D
        jmp .s04_emit_3z

    .s04_b1_1:
        // bits[12:10]: 5=XAR, 6=EOR3(sz=0)/BCAX(sz=1), 7=BSL/BSL1N/BSL2N/NBSL
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 5
        je .s04_xar
        cmp eax, 6
        je .s04_eor3_bcax
        cmp eax, 7
        jne .s04_unk
        mov ecx, tbl.MN_BSL
        test r8d, r8d
        jz .s04_bsl_emit
        mov ecx, tbl.MN_BSL1N
        cmp r8d, 1
        je .s04_bsl_emit
        mov ecx, tbl.MN_BSL2N
        cmp r8d, 2
        je .s04_bsl_emit
        mov ecx, tbl.MN_NBSL
        jmp .s04_bsl_emit
    .s04_eor3_bcax:
        cmp r8d, 1
        ja .s04_unk
        mov ecx, tbl.MN_EOR3
        test r8d, r8d
        jz .s04_bsl_emit
        mov ecx, tbl.MN_BCAX
    .s04_bsl_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        xor eax, eax
        ret

    .s04_xar:
        // XAR Zd.<t>, Zd.<t>, Zn.<t>, #imm: tsz=(r8d<<2)|bits[20:19], imm3=bits[18:16]
        mov edx, r8d
        shl edx, 2
        mov ecx, r12d
        shr ecx, 19
        and ecx, 3
        or edx, ecx
        test edx, edx
        jz .s04_unk
        bsr r10d, edx
        mov esi, r12d
        shr esi, 16
        and esi, 7
        mov eax, 1
        mov cl, r10b
        shl eax, cl
        sub edx, eax
        shl edx, 3
        or edx, esi
        mov eax, 8
        mov cl, r10b
        shl eax, cl
        sub eax, edx                        // imm = ebits - sh_left
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_XAR
        add r10d, t.ARR_B
        push rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s04_b1_2:
        // bits[12:10]: 1=INDEX(reg,imm), 2=INDEX(imm,reg), 3=INDEX(reg,reg), 6/7=ADDSVL(sz=0)/ADDSPL(sz=1)/RDSVL(sz=2,Rn=31)
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 1
        jb .s04_unk
        cmp eax, 3
        jbe .s04_index
        cmp eax, 6
        jb .s04_unk
        test r8d, r8d
        jz .s04_addsvl
        cmp r8d, 1
        je .s04_addspl
        cmp r8d, 2
        jne .s04_unk
        // RDSVL Xd, #simm6: bits[20:16]==31
        mov eax, r12d
        shr eax, 16
        and eax, 31
        cmp eax, 31
        jne .s04_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_RDSVL
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 63
        shl rax, 58
        sar rax, 58
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret
    .s04_addsvl:
        mov ecx, tbl.MN_ADDSVL
        jmp .s04_asvl_go
    .s04_addspl:
        mov ecx, tbl.MN_ADDSPL
    .s04_asvl_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_XSP
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_XSP
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        mov eax, r12d
        shr eax, 5
        and eax, 63
        shl rax, 58
        sar rax, 58
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .s04_index:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_INDEX
        mov r11d, eax                       // 1=(reg,imm), 2=(imm,reg), 3=(reg,reg)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov esi, t.RC_W
        cmp r8d, 3
        jne .s04_idx_op1
        mov esi, t.RC_X
    .s04_idx_op1:
        test r11d, 1
        jz .s04_idx_1imm
        mov eax, esi
        mov ecx, r12d
        shr ecx, 5
        and ecx, 31
        call _add_reg
        jmp .s04_idx_op2
    .s04_idx_1imm:
        mov eax, r12d
        shr eax, 5
        and eax, 31
        shl rax, 59
        sar rax, 59
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
    .s04_idx_op2:
        test r11d, 2
        jz .s04_idx_2imm
        mov eax, esi
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret
    .s04_idx_2imm:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        shl rax, 59
        sar rax, 59
        mov ecx, t.OPF_HEX | t.OPF_SIGNED
        call _add_imm
        xor eax, eax
        ret

    .s04_b1_3:
        // bits[12:10]: 0=mul, 1=pmul(sz=0), 2=smulh, 3=umulh, 4=sqdmulh, 5=sqrdmulh, 6=addqp, 7=addsubp
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov ecx, tbl.MN_MUL
        test eax, eax
        jz .s04_b1_3_go
        cmp eax, 1
        je .s04_pmul
        mov ecx, tbl.MN_SMULH
        cmp eax, 2
        je .s04_b1_3_go
        mov ecx, tbl.MN_UMULH
        cmp eax, 3
        je .s04_b1_3_go
        mov ecx, tbl.MN_SQDMULH
        cmp eax, 4
        je .s04_b1_3_go
        mov ecx, tbl.MN_SQRDMULH
        cmp eax, 5
        je .s04_b1_3_go
        mov ecx, tbl.MN_ADDQP
        cmp eax, 6
        je .s04_b1_3_go
        mov ecx, tbl.MN_ADDSUBP
        jmp .s04_b1_3_go
    .s04_pmul:
        test r8d, r8d
        jnz .s04_unk
        mov ecx, tbl.MN_PMUL
    .s04_b1_3_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
    .s04_emit_3z:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s04_b1_4:
        // Unpredicated wide reg shifts (bit12==0: 0=asr,1=lsr,3=lsl) & imm shifts (bit12==1: 4=asr,5=lsr,7=lsl)
        mov eax, r12d
        shr eax, 10
        and eax, 7
        test eax, 4
        jnz .s04_ush_imm
        cmp r8d, 3
        je .s04_unk
        mov ecx, tbl.MN_ASR
        test eax, eax
        jz .s04_ushw_go
        mov ecx, tbl.MN_LSR
        cmp eax, 1
        je .s04_ushw_go
        mov ecx, tbl.MN_LSL
        cmp eax, 3
        jne .s04_unk
    .s04_ushw_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        xor eax, eax
        ret

    .s04_ush_imm:
        and eax, 3
        cmp eax, 2
        je .s04_unk
        mov edx, r8d
        shl edx, 2
        mov ecx, r12d
        shr ecx, 19
        and ecx, 3
        or edx, ecx
        test edx, edx
        jz .s04_unk
        bsr r10d, edx
        mov esi, r12d
        shr esi, 16
        and esi, 7
        mov r11d, 1
        mov cl, r10b
        shl r11d, cl
        sub edx, r11d
        shl edx, 3
        or edx, esi                         // sh_left
        cmp eax, 3
        je .s04_ushi_l
        mov r11d, 8
        mov cl, r10b
        shl r11d, cl
        sub r11d, edx                       // sh_right
        mov edx, r11d
        mov ecx, tbl.MN_ASR
        test eax, eax
        jz .s04_ushi_go
        mov ecx, tbl.MN_LSR
        jmp .s04_ushi_go
    .s04_ushi_l:
        mov ecx, tbl.MN_LSL
    .s04_ushi_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        add r10d, t.ARR_B
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s04_b1_5:
        // bits[12:10]: 0..3 -> ADR; 4 -> FTSSEL(sz!=0); 6 -> FEXPA(sz!=0, b20_16==0)
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 3
        jbe .s04_adr
        cmp eax, 4
        je .s04_ftssel
        cmp eax, 7
        je .s04_movprfx_u
        cmp eax, 6
        jne .s04_unk
        test r8d, r8d
        jz .s04_unk
        test r12d, 0x001F0000
        jnz .s04_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FEXPA
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret
    .s04_movprfx_u:
        // Unpredicated MOVPRFX Zd, Zn: sz==0, bits[20:16]==0
        test r8d, r8d
        jnz .s04_unk
        test r12d, 0x001F0000
        jnz .s04_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOVPRFX
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        xor eax, eax
        ret
    .s04_ftssel:
        test r8d, r8d
        jz .s04_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FTSSEL
        lea r10d, [r8d + t.ARR_B]
        jmp .s04_emit_3z

    .s04_adr:
        // ADR Zd.<s/d>, [Zn.<s/d>, Zm.<s/d>{, lsl/uxtw/sxtw #msz}]
        // r8d = mode: 0=.d(sxtw), 1=.d(uxtw), 2=.s(lsl), 3=.d(lsl); eax = msz (bits[11:10])
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ADR
        mov r10d, t.ARR_D
        cmp r8d, 2
        jne .s04_adr_go
        mov r10d, t.ARR_S
    .s04_adr_go:
        push rax                            // save msz (0..3)
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        pop rdx                             // msz (0..3)
        mov byte [rdi + t.A64Operand.kind], t.OP_MEM
        mov byte [rdi + t.A64Operand.mem_mode], t.MEM_REG
        mov byte [rdi + t.A64Operand.mem_flags], t.MEMF_SVE_BASE | t.MEMF_SVE_IDX
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_base], al
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.mem_index], al
        cmp r8d, 2
        jae .s04_adr_lsl
        mov eax, t.SH_SXTW
        test r8d, r8d
        jz .s04_adr_xw
        mov eax, t.SH_UXTW
    .s04_adr_xw:
        mov byte [rdi + t.A64Operand.shift_type], al
        test edx, edx
        jz .s04_ok
        mov byte [rdi + t.A64Operand.shift_amt], dl
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret
    .s04_adr_lsl:
        test edx, edx
        jz .s04_ok
        mov byte [rdi + t.A64Operand.shift_type], t.SH_LSL
        mov byte [rdi + t.A64Operand.shift_amt], dl
        or byte [rdi + t.A64Operand.mem_flags], t.MEMF_EXT_SH
        xor eax, eax
        ret

    .s04_b1_6:
        // Vector INC/DEC/SQINC/UQINC/SQDEC/UQDEC (sz != 0, bit12 == 0)
        test r8d, r8d
        jz .s04_unk
        test r12d, 0x1000
        jnz .s04_unk
        mov eax, r12d
        shr eax, 10
        and eax, 3                          // bits[11:10]
        test r12d, 0x00100000               // bit 20: 1=inc/dec, 0=sq/uq
        jnz .s04_vincdec
        // 0=sqinc, 1=uqinc, 2=sqdec, 3=uqdec
        test eax, eax
        jz .s04_vsqinc
        cmp eax, 1
        je .s04_vuqinc
        cmp eax, 2
        je .s04_vsqdec
        mov ecx, tbl.MN_UQDECH
        jmp .s04_vid_sz
    .s04_vsqinc:
        mov ecx, tbl.MN_SQINCH
        jmp .s04_vid_sz
    .s04_vuqinc:
        mov ecx, tbl.MN_UQINCH
        jmp .s04_vid_sz
    .s04_vsqdec:
        mov ecx, tbl.MN_SQDECH
        jmp .s04_vid_sz
    .s04_vincdec:
        cmp eax, 1
        ja .s04_unk
        mov ecx, tbl.MN_INCH
        test eax, eax
        jz .s04_vid_sz
        mov ecx, tbl.MN_DECH
    .s04_vid_sz:
        // Pick H/W/D by r8d (1/2/3)
        call _s04_hwd_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        jmp .s04_pat_mul

    .s04_b1_7:
        // Scalar CNT/INC/DEC (bit12==0) & SQINC/UQINC/SQDEC/UQDEC (bit12==1)
        mov eax, r12d
        shr eax, 10
        and eax, 7                          // bits[12:10]
        test eax, 4
        jnz .s04_sq_sc
        // bit12 == 0: bit20==0 -> CNT(eax==0); bit20==1 -> INC(eax==0)/DEC(eax==1)
        test r12d, 0x00100000
        jnz .s04_sc_incdec
        test eax, eax
        jnz .s04_unk
        mov ecx, tbl.MN_CNTB
        jmp .s04_sc_x_emit
    .s04_sc_incdec:
        cmp eax, 1
        ja .s04_unk
        mov ecx, tbl.MN_INCB
        test eax, eax
        jz .s04_sc_x_emit
        mov ecx, tbl.MN_DECB
    .s04_sc_x_emit:
        call _s04_bhwd_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .s04_pat_mul

    .s04_sq_sc:
        // bit12==1: bits[11:10] = 0(sqinc), 1(uqinc), 2(sqdec), 3(uqdec); bit20 = sf (0=32, 1=64)
        and eax, 3
        mov ecx, tbl.MN_SQINCB
        test eax, eax
        jz .s04_sqs_m
        mov ecx, tbl.MN_UQINCB
        cmp eax, 1
        je .s04_sqs_m
        mov ecx, tbl.MN_SQDECB
        cmp eax, 2
        je .s04_sqs_m
        mov ecx, tbl.MN_UQDECB
    .s04_sqs_m:
        call _s04_bhwd_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        test r12d, 0x00100000
        jnz .s04_sqs_64
        // 32-bit: SQINC/SQDEC -> Xd, Wd, ...; UQINC/UQDEC -> Wd, ...
        test eax, 1
        jnz .s04_sqs_w
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, t.RC_W
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .s04_pat_mul
    .s04_sqs_w:
        mov eax, t.RC_W
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        jmp .s04_pat_mul
    .s04_sqs_64:
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg

    .s04_pat_mul:
        // pattern = bits[9:5], imm4 = (bits[19:16]) + 1
        mov eax, r12d
        shr eax, 5
        and eax, 31                         // pattern
        mov edx, r12d
        shr edx, 16
        and edx, 15
        add edx, 1                          // mul (1..16)
        cmp eax, 31
        jne .s04_pm_emit
        cmp edx, 1
        je .s04_ok                          // omit "all, mul #1"
    .s04_pm_emit:
        push rdx
        push rax
        call _add_op
        pop rax
        mov byte [rdi + t.A64Operand.kind], t.OP_PATTERN
        mov qword [rdi + t.A64Operand.imm], rax
        pop rdx
        cmp edx, 1
        je .s04_ok
        push rdx
        call _add_op
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_MUL_IMM
        mov qword [rdi + t.A64Operand.imm], rdx
    .s04_ok:
        xor eax, eax
        ret
    .s04_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // Helpers for CNT/INC/DEC/SQINC/UQINC/SQDEC/UQDEC B/H/W/D mnemonic selection
    _s04_hwd_mn:
        // ecx = MN_*H, r8d = 1(H), 2(W), 3(D)
        cmp r8d, 1
        je .shwd_ret
        cmp ecx, tbl.MN_INCH
        je .shwd_inc
        cmp ecx, tbl.MN_DECH
        je .shwd_dec
        cmp ecx, tbl.MN_SQINCH
        je .shwd_sqinc
        cmp ecx, tbl.MN_UQINCH
        je .shwd_uqinc
        cmp ecx, tbl.MN_SQDECH
        je .shwd_sqdec
        mov ecx, tbl.MN_UQDECW
        cmp r8d, 2
        je .shwd_ret
        mov ecx, tbl.MN_UQDECD
        ret
    .shwd_inc:
        mov ecx, tbl.MN_INCW
        cmp r8d, 2
        je .shwd_ret
        mov ecx, tbl.MN_INCD
        ret
    .shwd_dec:
        mov ecx, tbl.MN_DECW
        cmp r8d, 2
        je .shwd_ret
        mov ecx, tbl.MN_DECD
        ret
    .shwd_sqinc:
        mov ecx, tbl.MN_SQINCW
        cmp r8d, 2
        je .shwd_ret
        mov ecx, tbl.MN_SQINCD
        ret
    .shwd_uqinc:
        mov ecx, tbl.MN_UQINCW
        cmp r8d, 2
        je .shwd_ret
        mov ecx, tbl.MN_UQINCD
        ret
    .shwd_sqdec:
        mov ecx, tbl.MN_SQDECW
        cmp r8d, 2
        je .shwd_ret
        mov ecx, tbl.MN_SQDECD
    .shwd_ret:
        ret

    _s04_bhwd_mn:
        // ecx = MN_*B, r8d = 0(B), 1(H), 2(W), 3(D)
        test r8d, r8d
        jz .sbh_ret
        cmp ecx, tbl.MN_CNTB
        je .sbh_cnt
        cmp ecx, tbl.MN_INCB
        je .sbh_inc
        cmp ecx, tbl.MN_DECB
        je .sbh_dec
        cmp ecx, tbl.MN_SQINCB
        je .sbh_sqinc
        cmp ecx, tbl.MN_UQINCB
        je .sbh_uqinc
        cmp ecx, tbl.MN_SQDECB
        je .sbh_sqdec
        mov ecx, tbl.MN_UQDECH
        jmp _s04_hwd_mn
    .sbh_cnt:
        mov ecx, tbl.MN_CNTH
        cmp r8d, 1
        je .sbh_ret
        mov ecx, tbl.MN_CNTW
        cmp r8d, 2
        je .sbh_ret
        mov ecx, tbl.MN_CNTD
        ret
    .sbh_inc:
        mov ecx, tbl.MN_INCH
        jmp _s04_hwd_mn
    .sbh_dec:
        mov ecx, tbl.MN_DECH
        jmp _s04_hwd_mn
    .sbh_sqinc:
        mov ecx, tbl.MN_SQINCH
        jmp _s04_hwd_mn
    .sbh_uqinc:
        mov ecx, tbl.MN_UQINCH
        jmp _s04_hwd_mn
    .sbh_sqdec:
        mov ecx, tbl.MN_SQDECH
        jmp _s04_hwd_mn
    .sbh_ret:
        ret

    // =========================================================================
    // _dec_sve_6465: SVE / SVE2 Floating-Point (0x64 & 0x65)
    // =========================================================================
    _dec_sve_6465:
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz = bits[23:22]
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7                          // b15_13 (0..7)
        test r12d, 0x01000000               // bit 24: 0=0x64, 1=0x65
        jnz .s65_top

        // =====================================================================
        // 0x64
        // =====================================================================
        test r12d, 0x00200000               // bit 21
        jnz .s64_b21_1

        // ---- 0x64, bit 21 == 0: b15_13 in {4..7} ----
        cmp r9d, 4
        jb .s6_unk
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // op = bits[20:16]
        // 1. op >= 24: Predicated FP Unary /z (table lookup via tbl_sve_fp_unary!)
        cmp eax, 24
        jae .s64_fp_unary_z
        // 2. b15_13 == 4: FCADD (op=0/1), FADDP/FMAXNMP/FMINNMP/FMAXP/FMINP (op=16,20..23)
        cmp r9d, 4
        je .s64_b0_4
        // 3. b15_13 == 5: FADDQV/FMAXNMQV/FMINNMQV/FMAXQV/FMINQV (op=16,20..23), FCVTNT(8)/FCVTLT(9)/BFCVTNT(2)/FCVTXNT(2)
        cmp r9d, 5
        je .s64_b0_5
        jmp .s6_unk

    .s64_fp_unary_z:
        // Special case: FLOGB /z has sz=0, op=30, b15_13 in {5,6,7} -> .h/.s/.d
        test r8d, r8d
        jnz .s64_fuz_tbl
        cmp eax, 30
        jne .s64_fuz_tbl
        cmp r9d, 5
        jb .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FLOGB
        lea r10d, [r9d - 5 + t.ARR_H]
        mov r11d, r10d
        mov esi, t.ARR_P_Z
        jmp .s6_emit_z_p_zn
    .s64_fuz_tbl:
        // opc5 = ((op - 24) << 2) | (b15_13 - 4)
        mov ecx, eax
        sub ecx, 24
        shl ecx, 2
        lea edx, [r9d - 4]
        or ecx, edx                         // opc5 (0..31)
        // Reject sz=0 & opc5 in {26,28,30} (flogb /m slots)
        test r8d, r8d
        jnz .s64_fuz_lu
        cmp ecx, 24
        jae .s6_unk
    .s64_fuz_lu:
        mov esi, t.ARR_P_Z
        jmp .s6_fp_unary_lu

    .s64_b0_4:
        test r8d, r8d
        jz .s6_unk
        cmp eax, 1
        jbe .s64_fcadd
        mov ecx, tbl.MN_FADDP
        cmp eax, 16
        je .s64_fp_p2
        mov ecx, tbl.MN_FMAXNMP
        cmp eax, 20
        je .s64_fp_p2
        mov ecx, tbl.MN_FMINNMP
        cmp eax, 21
        je .s64_fp_p2
        mov ecx, tbl.MN_FMAXP
        cmp eax, 22
        je .s64_fp_p2
        mov ecx, tbl.MN_FMINP
        cmp eax, 23
        jne .s6_unk
    .s64_fp_p2:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        jmp .s6_emit_z_pm_z_zm
    .s64_fcadd:
        // FCADD Zd.<sz>, Pg/m, Zd.<sz>, Zn.<sz>, #90(op=0)/#270(op=1)
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCADD
        lea r10d, [r8d + t.ARR_B]
        mov edx, 90
        test eax, eax
        jz .s64_fca_go
        mov edx, 270
    .s64_fca_go:
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .s64_b0_5:
        // op=0: sz=2 -> fcvtnt(.h,.s,/z); op=1: sz=2 -> fcvtlt(.s,.h,/z)
        // op=2: sz=0 -> fcvtxnt(.s,.d,/z), sz=2 -> bfcvtnt(.h,.s,/z), sz=3 -> fcvtnt(.s,.d,/z)
        // op=3: sz=3 -> fcvtlt(.d,.s,/z)
        // op=8: sz=2 -> fcvtnt(.h,.s,/m); op=9: sz=2 -> fcvtlt(.s,.h,/m)
        // op=10: sz=0 -> fcvtxnt(.s,.d,/m), sz=3 -> fcvtnt(.s,.d,/m)
        // op=11: sz=3 -> fcvtlt(.d,.s,/m)
        // op=16,20..23: faddqv/fmaxnmqv/fminnmqv/fmaxqv/fminqv (sz!=0)
        test eax, eax
        jz .s64_fcvtnt_z2
        cmp eax, 1
        je .s64_fcvtlt_z2
        cmp eax, 2
        je .s64_cvtnt_z
        cmp eax, 3
        je .s64_fcvtlt_z3
        cmp eax, 8
        je .s64_fcvtnt_m2
        cmp eax, 9
        je .s64_fcvtlt_m2
        cmp eax, 10
        je .s64_fcvtnt_m03
        cmp eax, 11
        je .s64_fcvtlt_m3
        test r8d, r8d
        jz .s6_unk
        mov ecx, tbl.MN_FADDQV
        cmp eax, 16
        je .s64_fqv_go
        mov ecx, tbl.MN_FMAXNMQV
        cmp eax, 20
        je .s64_fqv_go
        mov ecx, tbl.MN_FMINNMQV
        cmp eax, 21
        je .s64_fqv_go
        mov ecx, tbl.MN_FMAXQV
        cmp eax, 22
        je .s64_fqv_go
        mov ecx, tbl.MN_FMINQV
        cmp eax, 23
        jne .s6_unk
    .s64_fqv_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        and eax, 31
        lea ecx, [r8d * 2 + t.ARR_16B]
        mov edx, t.LANE_NONE
        call _add_vreg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s64_cvtnt_z:
        mov esi, t.ARR_P_Z
        test r8d, r8d
        jz .s64_fcvtxnt_go
        cmp r8d, 3
        je .s64_fcvtnt_sd
        cmp r8d, 2
        jne .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFCVTNT
        mov r10d, t.ARR_H
        mov r11d, t.ARR_S
        jmp .s6_emit_z_p_zn
    .s64_fcvtnt_z2:
        cmp r8d, 2
        jne .s6_unk
        mov esi, t.ARR_P_Z
        jmp .s64_fcvtnt_hs
    .s64_fcvtlt_z2:
        cmp r8d, 2
        jne .s6_unk
        mov esi, t.ARR_P_Z
        jmp .s64_fcvtlt_sh
    .s64_fcvtlt_z3:
        cmp r8d, 3
        jne .s6_unk
        mov esi, t.ARR_P_Z
        jmp .s64_fcvtlt_ds
    .s64_fcvtnt_m2:
        cmp r8d, 2
        jne .s6_unk
        mov esi, t.ARR_P_M
    .s64_fcvtnt_hs:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTNT
        mov r10d, t.ARR_H
        mov r11d, t.ARR_S
        jmp .s6_emit_z_p_zn
    .s64_fcvtlt_m2:
        cmp r8d, 2
        jne .s6_unk
        mov esi, t.ARR_P_M
    .s64_fcvtlt_sh:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTLT
        mov r10d, t.ARR_S
        mov r11d, t.ARR_H
        jmp .s6_emit_z_p_zn
    .s64_fcvtnt_m03:
        mov esi, t.ARR_P_M
        test r8d, r8d
        jz .s64_fcvtxnt_go
        cmp r8d, 2
        je .s64_bfcvtnt_go
        cmp r8d, 3
        jne .s6_unk
    .s64_fcvtnt_sd:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTNT
        mov r10d, t.ARR_S
        mov r11d, t.ARR_D
        jmp .s6_emit_z_p_zn
    .s64_bfcvtnt_go:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFCVTNT
        mov r10d, t.ARR_H
        mov r11d, t.ARR_S
        jmp .s6_emit_z_p_zn
    .s64_fcvtlt_m3:
        cmp r8d, 3
        jne .s6_unk
        mov esi, t.ARR_P_M
    .s64_fcvtlt_ds:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTLT
        mov r10d, t.ARR_D
        mov r11d, t.ARR_S
        jmp .s6_emit_z_p_zn
    .s64_fcvtxnt_go:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCVTXNT
        mov r10d, t.ARR_S
        mov r11d, t.ARR_D
        jmp .s6_emit_z_p_zn

    // ---- 0x64, bit 21 == 1: Indexed & Widening FP ops ----
    .s64_b21_1:
        mov eax, r12d
        shr eax, 10
        and eax, 7                          // b12_10 (0..7)
        test r9d, r9d
        jz .s64_b1_0
        cmp r9d, 1
        je .s64_b1_1
        cmp r9d, 2
        je .s64_b1_2
        cmp r9d, 3
        je .s64_b1_3
        cmp r9d, 4
        je .s64_b1_4
        cmp r9d, 5
        je .s64_b1_5
        cmp r9d, 6
        je .s64_b1_6
        jmp .s64_b1_7

    .s64_b1_0:
        // b15_13==0: b12_10 in {0,1}: FMLA/FMLS indexed; {2,3}: BFMLA/BFMLS indexed (sz in 0..1); {4..7}: FCMLA indexed (sz in 2..3)
        cmp eax, 4
        jae .s64_fcmla_idx
        cmp eax, 2
        jae .s64_bfmla_idx
        mov ecx, tbl.MN_FMLA
        test eax, 1
        jz .s64_fm_idx_go
        mov ecx, tbl.MN_FMLS
        jmp .s64_fm_idx_go
    .s64_bfmla_idx:
        cmp r8d, 1
        ja .s6_unk
        mov ecx, tbl.MN_BFMLA
        test eax, 1
        jz .s64_fm_idx_go
        mov ecx, tbl.MN_BFMLS
    .s64_fm_idx_go:
        // sz=0/1 -> .h (Zm=bits[18:16], idx=(sz<<2)|bits[20:19]); sz=2 -> .s (Zm=bits[18:16], idx=bits[20:19]); sz=3 -> .d (Zm=bits[19:16], idx=bit20)
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov edx, r12d
        shr edx, 16
        and edx, 31                         // bits[20:16]
        cmp r8d, 2
        jb .s64_fmi_h
        je .s64_fmi_s
        mov r10d, t.ARR_D
        mov esi, edx
        shr esi, 4                          // idx = bit20 (0..1)
        and edx, 15                         // Zm (0..15)
        jmp .s6_emit_z_z_zi
    .s64_fmi_s:
        mov r10d, t.ARR_S
        mov esi, edx
        shr esi, 3                          // idx = bits[20:19] (0..3)
        and edx, 7                          // Zm (0..7)
        jmp .s6_emit_z_z_zi
    .s64_fmi_h:
        mov r10d, t.ARR_H
        mov esi, edx
        shr esi, 3
        mov ecx, r8d
        shl ecx, 2
        or esi, ecx                         // idx = (sz<<2)|bits[20:19] (0..7)
        and edx, 7                          // Zm (0..7)
        jmp .s6_emit_z_z_zi

    .s64_fcmla_idx:
        cmp r8d, 2
        jb .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCMLA
        and eax, 3
        imul eax, eax, 90                   // rot = 0,90,180,270
        push rax
        mov edx, r12d
        shr edx, 16
        and edx, 31
        cmp r8d, 2
        je .s64_fci_h
        mov r10d, t.ARR_S
        mov esi, edx
        shr esi, 4
        and edx, 15
        jmp .s64_fci_em
    .s64_fci_h:
        mov r10d, t.ARR_H
        mov esi, edx
        shr esi, 3
        and edx, 7
    .s64_fci_em:
        push rdx
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        pop rsi
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], dl
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], sil
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    .s64_b1_1:
        // b15_13==1: b12_10==0 -> FMUL indexed; b12_10==2 (sz<=1) -> BFMUL indexed; b12_10==1 -> FCLAMP(sz!=0)/BFCLAMP(sz=0)
        test eax, eax
        jz .s64_fmul_idx
        cmp eax, 2
        je .s64_bfmul_idx
        cmp eax, 1
        jne .s6_unk
        mov ecx, tbl.MN_BFCLAMP
        mov r10d, t.ARR_H
        test r8d, r8d
        jz .s64_cl_go
        mov ecx, tbl.MN_FCLAMP
        lea r10d, [r8d + t.ARR_B]
    .s64_cl_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .s6_emit_3z
    .s64_fmul_idx:
        mov ecx, tbl.MN_FMUL
        jmp .s64_fm_idx_go
    .s64_bfmul_idx:
        cmp r8d, 1
        ja .s6_unk
        mov ecx, tbl.MN_BFMUL
        jmp .s64_fm_idx_go

    .s64_b1_2:
        // b15_13==2: FDOT/BFDOT/FMLALB/FMLALT/BFMLALB/BFMLALT indexed
        cmp r8d, 2
        je .s64_b1_2_s2
        cmp r8d, 3
        je .s64_b1_2_s3
        cmp r8d, 1
        je .s64_b1_2_s1
        // sz==0:
        //   b12_10==0: FDOT z.s, z.h, z.h[bits[20:19]] (Zm=bits[18:16])
        //   b12_10 in {1,3}: FDOT z.h, z.b, z.b[(bit11<<2)|bits[20:19]] (Zm=bits[18:16]) -> wait: 643a46e2 has b12_10=001, b20_16=11010 -> idx=6! So idx=(bits[20:19]<<1)|bit11!
        //   b12_10 in {4..7}: FMLALB z.h, z.b, z.b[(bits[20:19]<<2)|bits[11:10]] (Zm=bits[18:16])
        test eax, eax
        jz .s64_fdot_sh
        cmp eax, 4
        jae .s64_fmlalb_hb
        cmp eax, 1
        je .s64_fdot_hb
        cmp eax, 3
        jne .s6_unk
    .s64_fdot_hb:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FDOT
        mov r10d, t.ARR_H
        mov r11d, t.ARR_B
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        shl esi, 1
        shr eax, 1
        and eax, 1
        or esi, eax                         // idx = (bits[20:19]<<1)|bit11 (0..7)
        and edx, 7
        jmp .s6_emit_z_z_zi_2
    .s64_fdot_sh:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FDOT
        mov r10d, t.ARR_S
        mov r11d, t.ARR_H
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        and edx, 7
        jmp .s6_emit_z_z_zi_2
    .s64_fmlalb_hb:
        mov ecx, tbl.MN_FMLALB
        jmp .s64_fmlal_hb_go
    .s64_b1_2_s1:
        // sz==1: b12_10==0 -> BFDOT z.s, z.h, z.h[bits[20:19]]; b12_10==1 -> FDOT z.s, z.b, z.b[bits[20:19]]
        test eax, eax
        jz .s64_bfdot_idx
        cmp eax, 1
        jne .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FDOT
        mov r10d, t.ARR_S
        mov r11d, t.ARR_B
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        and edx, 7
        jmp .s6_emit_z_z_zi_2
    .s64_bfdot_idx:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFDOT
        mov r10d, t.ARR_S
        mov r11d, t.ARR_H
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        and edx, 7
        jmp .s6_emit_z_z_zi_2
    .s64_b1_2_s2:
        // sz==2: b12_10 in {4..7} -> FMLALT z.h, z.b, z.b[idx]; b12_10 in {0..3} -> FMLALB(bit10=0)/FMLALT(bit10=1) z.s, z.h, z.h[(bits[20:19]<<1)|bit11]
        cmp eax, 4
        jae .s64_fmlalt_hb
        mov ecx, tbl.MN_FMLALB
        test eax, 1
        jz .s64_mlal_sh_idx
        mov ecx, tbl.MN_FMLALT
        jmp .s64_mlal_sh_idx
    .s64_fmlalt_hb:
        mov ecx, tbl.MN_FMLALT
    .s64_fmlal_hb_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_H
        mov r11d, t.ARR_B
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        shl esi, 2
        and eax, 3
        or esi, eax                         // idx = (bits[20:19]<<2)|bits[11:10] (0..15)
        and edx, 7
        jmp .s6_emit_z_z_zi_2
    .s64_b1_2_s3:
        cmp eax, 3
        ja .s6_unk
        mov ecx, tbl.MN_BFMLALB
        test eax, 1
        jz .s64_mlal_sh_idx
        mov ecx, tbl.MN_BFMLALT
    .s64_mlal_sh_idx:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_S
        mov r11d, t.ARR_H
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        shl esi, 1
        shr eax, 1
        and eax, 1
        or esi, eax                         // idx = (bits[20:19]<<1)|bit11 (0..7)
        and edx, 7
        jmp .s6_emit_z_z_zi_2

    .s64_b1_3:
        // b15_13==3: sz=2 -> FMLSLB/T indexed; sz=3 -> BFMLSLB/T indexed (b12_10 in 0..3)
        cmp r8d, 2
        jb .s6_unk
        cmp eax, 3
        ja .s6_unk
        cmp r8d, 2
        je .s64_b1_3_s2
        mov ecx, tbl.MN_BFMLSLB
        test eax, 1
        jz .s64_mlal_sh_idx
        mov ecx, tbl.MN_BFMLSLT
        jmp .s64_mlal_sh_idx
    .s64_b1_3_s2:
        mov ecx, tbl.MN_FMLSLB
        test eax, 1
        jz .s64_mlal_sh_idx
        mov ecx, tbl.MN_FMLSLT
        jmp .s64_mlal_sh_idx

    .s64_b1_4:
        // b15_13==4: unindexed FDOT/BFDOT/FMLALB/FMLALT/BFMLALB/BFMLALT/FMLALLBB/BT
        cmp r8d, 1
        je .s64_b1_4_s1
        cmp r8d, 2
        je .s64_b1_4_s2
        cmp r8d, 3
        je .s64_b1_4_s3
        // sz==0: 0=FDOT(s,h), 1=FDOT(h,b), 2=FMLALLBB(s,b), 6=FMLALLBT(s,b)
        test eax, eax
        jz .s64_u_fdot_sh
        cmp eax, 1
        je .s64_u_fdot_hb
        mov ecx, tbl.MN_FMLALLBB
        cmp eax, 2
        je .s64_u_sb
        mov ecx, tbl.MN_FMLALLBT
        cmp eax, 6
        je .s64_u_sb
        jmp .s6_unk
    .s64_u_fdot_sh:
        mov ecx, tbl.MN_FDOT
        jmp .s64_u_sh
    .s64_u_fdot_hb:
        mov ecx, tbl.MN_FDOT
        jmp .s64_u_hb
    .s64_b1_4_s1:
        mov ecx, tbl.MN_BFDOT
        test eax, eax
        jz .s64_u_sh
        mov ecx, tbl.MN_FDOT
        cmp eax, 1
        je .s64_u_sb
        jmp .s6_unk
    .s64_b1_4_s2:
        mov ecx, tbl.MN_FMLALB
        test eax, eax
        jz .s64_u_sh
        mov ecx, tbl.MN_FMLALT
        cmp eax, 1
        je .s64_u_sh
        mov ecx, tbl.MN_FMLALB
        cmp eax, 2
        je .s64_u_hb
        mov ecx, tbl.MN_FMLALT
        cmp eax, 6
        je .s64_u_hb
        jmp .s6_unk
    .s64_b1_4_s3:
        mov ecx, tbl.MN_BFMLALB
        test eax, eax
        jz .s64_u_sh
        mov ecx, tbl.MN_BFMLALT
        cmp eax, 1
        je .s64_u_sh
        jmp .s6_unk

    .s64_b1_5:
        // b15_13==5: sz=0 -> 2=FMLALLTB, 6=FMLALLTT; sz=2 -> 0=FMLSLB, 1=FMLSLT; sz=3 -> 0=BFMLSLB, 1=BFMLSLT
        test r8d, r8d
        jz .s64_b1_5_s0
        cmp r8d, 2
        jb .s6_unk
        je .s64_b1_5_s2
        mov ecx, tbl.MN_BFMLSLB
        test eax, eax
        jz .s64_u_sh
        mov ecx, tbl.MN_BFMLSLT
        cmp eax, 1
        je .s64_u_sh
        jmp .s6_unk
    .s64_b1_5_s0:
        mov ecx, tbl.MN_FMLALLTB
        cmp eax, 2
        je .s64_u_sb
        mov ecx, tbl.MN_FMLALLTT
        cmp eax, 6
        je .s64_u_sb
        jmp .s6_unk
    .s64_b1_5_s2:
        mov ecx, tbl.MN_FMLSLB
        test eax, eax
        jz .s64_u_sh
        mov ecx, tbl.MN_FMLSLT
        cmp eax, 1
        je .s64_u_sh
        jmp .s6_unk

    .s64_u_sh:
        mov r10d, t.ARR_S
        mov r11d, t.ARR_H
        jmp .s6_emit_3z_2
    .s64_u_hb:
        mov r10d, t.ARR_H
        mov r11d, t.ARR_B
        jmp .s6_emit_3z_2
    .s64_u_sb:
        mov r10d, t.ARR_S
        mov r11d, t.ARR_B
        jmp .s6_emit_3z_2

    .s64_b1_6:
        // b15_13==6: FMLALLBB/BT/TB/TT indexed (b12_10 in 0..3, sz=0..3)
        cmp eax, 3
        ja .s6_unk
        lea ecx, [r8d + tbl.MN_FMLALLBB]
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_S
        mov r11d, t.ARR_B
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        shl esi, 2
        or esi, eax                         // idx = (bits[20:19]<<2)|bits[11:10] (0..15)
        and edx, 7
        jmp .s6_emit_z_z_zi_2

    .s64_b1_7:
        // b15_13==7: FMMLA / BFMMLA (b12_10 in {0, 1})
        cmp eax, 1
        ja .s6_unk
        test r8d, r8d
        jz .s64_mm_s0
        cmp r8d, 1
        je .s64_mm_s1
        cmp r8d, 2
        je .s64_mm_s2
        // sz==3: 0=bfmmla(.h,.h), 1=fmmla(.d,.d)
        mov ecx, tbl.MN_BFMMLA
        mov r10d, t.ARR_H
        test eax, eax
        jz .s64_mm_same
        mov ecx, tbl.MN_FMMLA
        mov r10d, t.ARR_D
        jmp .s64_mm_same
    .s64_mm_s0:
        mov ecx, tbl.MN_FMMLA
        test eax, eax
        jz .s64_u_sb                        // .s, .b, .b
        jmp .s64_u_sh                       // .s, .h, .h
    .s64_mm_s1:
        mov ecx, tbl.MN_FMMLA
        test eax, eax
        jz .s64_u_hb                        // .h, .b, .b
        mov ecx, tbl.MN_BFMMLA
        jmp .s64_u_sh                       // .s, .h, .h
    .s64_mm_s2:
        mov ecx, tbl.MN_FMMLA
        mov r10d, t.ARR_H
        test eax, eax
        jz .s64_mm_same
        mov r10d, t.ARR_S
    .s64_mm_same:
        mov word [rbx + t.A64Insn.mnemonic], cx
        jmp .s6_emit_3z

        // =====================================================================
        // 0x65
        // =====================================================================
    .s65_top:
        test r12d, 0x00200000               // bit 21
        jnz .s65_b21_1

        // ---- 0x65, bit 21 == 0 ----
        test r9d, r9d
        jz .s65_b0_0
        cmp r9d, 1
        je .s65_b0_1
        cmp r9d, 2
        je .s65_fcm_2
        cmp r9d, 3
        je .s65_fcm_3
        cmp r9d, 4
        je .s65_b0_4
        cmp r9d, 5
        je .s65_b0_5
        cmp r9d, 6
        je .s65_fcm_6
        jmp .s65_fcm_7

    .s65_b0_0:
        // Unpredicated FP bin: sz==0 -> 0:bfadd,1:bfsub,2:bfmul (.h); sz!=0 -> 3:ftsmul, 6:frecps, 7:frsqrts
        mov eax, r12d
        shr eax, 10
        and eax, 7
        test r8d, r8d
        jz .s65_b0_0_bf
        mov ecx, tbl.MN_FTSMUL
        cmp eax, 3
        je .s65_b0_0_go
        mov ecx, tbl.MN_FRECPS
        cmp eax, 6
        je .s65_b0_0_go
        mov ecx, tbl.MN_FRSQRTS
        cmp eax, 7
        jne .s6_unk
    .s65_b0_0_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        jmp .s6_emit_3z
    .s65_b0_0_bf:
        mov ecx, tbl.MN_BFADD
        test eax, eax
        jz .s65_bf3_go
        mov ecx, tbl.MN_BFSUB
        cmp eax, 1
        je .s65_bf3_go
        mov ecx, tbl.MN_BFMUL
        cmp eax, 2
        jne .s6_unk
    .s65_bf3_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_H
        jmp .s6_emit_3z

    .s65_b0_1:
        // Reductions (FADDV/FADDA/FMAXNMV/FMINNMV/FMAXV/FMINV), FCM* #0.0, FRECPE/FRSQRTE, unpred converts
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // op = bits[20:16]
        cmp eax, 16
        jb .s65_b0_1_lo
        cmp eax, 19
        jbe .s65_fcm0
        cmp eax, 24
        je .s65_fadda
        jmp .s6_unk
    .s65_b0_1_lo:
        test eax, eax
        jz .s65_faddv
        cmp eax, 4
        jb .s6_unk
        cmp eax, 7
        jbe .s65_fmmv
        // op in {8..15}: unpredicated FRECPE(14)/FRSQRTE(15) & FP8/SVE2.2 converts (bits[12:10] in 4..7)
        mov ecx, r12d
        shr ecx, 10
        and ecx, 7
        cmp ecx, 4
        jb .s6_unk
        cmp eax, 14
        jae .s65_frecpe_u
        cmp eax, 8
        je .s65_fp8_c89
        cmp eax, 9
        je .s65_fp8_c89
        cmp eax, 10
        je .s65_fp8_c10
        cmp eax, 12
        je .s65_fp8_c12
        cmp eax, 13
        je .s65_fp8_c13
        jmp .s6_unk
    .s65_fp8_c89:
        test r8d, r8d
        jnz .s6_unk
        sub ecx, 4                          // 0..3: f1/f2/bf1/bf2
        cmp eax, 8
        je .s65_c8_mn
        mov edx, tbl.MN_F1CVTLT
        test ecx, ecx
        jz .s65_c89_go
        mov edx, tbl.MN_F2CVTLT
        cmp ecx, 1
        je .s65_c89_go
        mov edx, tbl.MN_BF1CVTLT
        cmp ecx, 2
        je .s65_c89_go
        mov edx, tbl.MN_BF2CVTLT
        jmp .s65_c89_go
    .s65_c8_mn:
        mov edx, tbl.MN_F1CVT
        test ecx, ecx
        jz .s65_c89_go
        mov edx, tbl.MN_F2CVT
        cmp ecx, 1
        je .s65_c89_go
        mov edx, tbl.MN_BF1CVT
        cmp ecx, 2
        je .s65_c89_go
        mov edx, tbl.MN_BF2CVT
    .s65_c89_go:
        mov word [rbx + t.A64Insn.mnemonic], dx
        mov r10d, t.ARR_H
        mov r11d, t.ARR_B
        jmp .s65_emit_2z_2
    .s65_fp8_c12:
        test r8d, r8d
        jz .s6_unk
        mov edx, tbl.MN_SCVTF
        cmp ecx, 4
        je .s65_c12_go
        mov edx, tbl.MN_UCVTF
        cmp ecx, 5
        je .s65_c12_go
        mov edx, tbl.MN_SCVTFLT
        cmp ecx, 6
        je .s65_c12_go
        mov edx, tbl.MN_UCVTFLT
    .s65_c12_go:
        mov word [rbx + t.A64Insn.mnemonic], dx
        lea r10d, [r8d + t.ARR_B]
        lea r11d, [r8d + t.ARR_B - 1]
        jmp .s65_emit_2z_2
    .s65_fp8_c10:
        test r8d, r8d
        jnz .s6_unk
        test r12d, 0x20                     // Rn must be even
        jnz .s6_unk
        mov edx, tbl.MN_FCVTN
        mov r11d, t.ARR_H
        cmp ecx, 4
        je .s65_c2r_go
        mov edx, tbl.MN_FCVTNB
        mov r11d, t.ARR_S
        cmp ecx, 5
        je .s65_c2r_go
        mov edx, tbl.MN_BFCVTN
        mov r11d, t.ARR_H
        cmp ecx, 6
        je .s65_c2r_go
        mov edx, tbl.MN_FCVTNT
        mov r11d, t.ARR_S
    .s65_c2r_go:
        mov r10d, t.ARR_B
        jmp .s65_emit_z_z2
    .s65_fp8_c13:
        test r8d, r8d
        jz .s6_unk
        cmp ecx, 5
        ja .s6_unk
        test r12d, 0x20                     // Rn must be even
        jnz .s6_unk
        mov edx, tbl.MN_FCVTZSN
        cmp ecx, 4
        je .s65_c13_go
        mov edx, tbl.MN_FCVTZUN
    .s65_c13_go:
        lea r10d, [r8d + t.ARR_B - 1]
        lea r11d, [r8d + t.ARR_B]
    .s65_emit_z_z2:
        mov word [rbx + t.A64Insn.mnemonic], dx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret
    .s65_emit_2z_2:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret
    .s65_frecpe_u:
        cmp ecx, 4
        jne .s6_unk
        test r8d, r8d
        jz .s6_unk
        mov ecx, tbl.MN_FRECPE
        cmp eax, 14
        je .s65_fru_go
        mov ecx, tbl.MN_FRSQRTE
    .s65_fru_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s65_fadda:
        test r8d, r8d
        jz .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FADDA
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s65_faddv:
        mov ecx, tbl.MN_FADDV
        jmp .s65_fred_go
    .s65_fmmv:
        mov ecx, tbl.MN_FMAXNMV
        cmp eax, 4
        je .s65_fred_go
        mov ecx, tbl.MN_FMINNMV
        cmp eax, 5
        je .s65_fred_go
        mov ecx, tbl.MN_FMAXV
        cmp eax, 6
        je .s65_fred_go
        mov ecx, tbl.MN_FMINV
    .s65_fred_go:
        test r8d, r8d
        jz .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea eax, [r8d + t.RC_B]
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .s65_fcm0:
        // FCMGE/GT/LT/LE/EQ/NE Pd.<sz>, Pg/z, Zn.<sz>, #0.0 (sz != 0)
        test r8d, r8d
        jz .s6_unk
        mov edx, r12d
        shr edx, 4
        and edx, 1                          // bit 4
        cmp eax, 16
        je .s65_f0_16
        cmp eax, 17
        je .s65_f0_17
        test edx, edx
        jnz .s6_unk
        mov ecx, tbl.MN_FCMEQ
        cmp eax, 18
        je .s65_f0_go
        mov ecx, tbl.MN_FCMNE
        jmp .s65_f0_go
    .s65_f0_16:
        mov ecx, tbl.MN_FCMGE
        test edx, edx
        jz .s65_f0_go
        mov ecx, tbl.MN_FCMGT
        jmp .s65_f0_go
    .s65_f0_17:
        mov ecx, tbl.MN_FCMLT
        test edx, edx
        jz .s65_f0_go
        mov ecx, tbl.MN_FCMLE
    .s65_f0_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov word [rdi + t.A64Operand.flags], t.OPF_FP_ZERO
        xor eax, eax
        ret

    .s65_fcm_2:
        mov ecx, tbl.MN_FCMGE
        test r12d, 0x10
        jz .s65_fcm_go
        mov ecx, tbl.MN_FCMGT
        jmp .s65_fcm_go
    .s65_fcm_3:
        mov ecx, tbl.MN_FCMEQ
        test r12d, 0x10
        jz .s65_fcm_go
        mov ecx, tbl.MN_FCMNE
        jmp .s65_fcm_go
    .s65_fcm_6:
        mov ecx, tbl.MN_FCMUO
        test r12d, 0x10
        jz .s65_fcm_go
        mov ecx, tbl.MN_FACGE
        jmp .s65_fcm_go
    .s65_fcm_7:
        test r12d, 0x10
        jz .s6_unk
        mov ecx, tbl.MN_FACGT
    .s65_fcm_go:
        test r8d, r8d
        jz .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s65_b0_4:
        // Predicated FP binary (bit20==0) & FTMAD (bit20==1, bits[19:16]=0..7, bits[12:10]==0)
        mov eax, r12d
        shr eax, 16
        and eax, 31
        test eax, 16
        jnz .s65_ftmad
        test r8d, r8d
        jz .s65_bf_pbin
        // sz in 1..3: 0=fadd,1=fsub,2=fmul,3=fsubr,4=fmaxnm,5=fminnm,6=fmax,7=fmin,8=fabd,9=fscale,10=fmulx,12=fdivr,13=fdiv,14=famax,15=famin
        cmp eax, 11
        je .s6_unk
        mov ecx, tbl.MN_FADD
        test eax, eax
        jz .s65_fpb_go
        mov ecx, tbl.MN_FSUB
        cmp eax, 1
        je .s65_fpb_go
        mov ecx, tbl.MN_FMUL
        cmp eax, 2
        je .s65_fpb_go
        mov ecx, tbl.MN_FSUBR
        cmp eax, 3
        je .s65_fpb_go
        mov ecx, tbl.MN_FMAXNM
        cmp eax, 4
        je .s65_fpb_go
        mov ecx, tbl.MN_FMINNM
        cmp eax, 5
        je .s65_fpb_go
        mov ecx, tbl.MN_FMAX
        cmp eax, 6
        je .s65_fpb_go
        mov ecx, tbl.MN_FMIN
        cmp eax, 7
        je .s65_fpb_go
        mov ecx, tbl.MN_FABD
        cmp eax, 8
        je .s65_fpb_go
        mov ecx, tbl.MN_FSCALE
        cmp eax, 9
        je .s65_fpb_go
        mov ecx, tbl.MN_FMULX
        cmp eax, 10
        je .s65_fpb_go
        mov ecx, tbl.MN_FDIVR
        cmp eax, 12
        je .s65_fpb_go
        mov ecx, tbl.MN_FDIV
        cmp eax, 13
        je .s65_fpb_go
        mov ecx, tbl.MN_FAMAX
        cmp eax, 14
        je .s65_fpb_go
        mov ecx, tbl.MN_FAMIN
    .s65_fpb_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        jmp .s6_emit_z_pm_z_zm
    .s65_bf_pbin:
        // sz==0: 0=bfadd,1=bfsub,2=bfmul,4=bfmaxnm,5=bfminnm,6=bfmax,7=bfmin,9=bfscale (.h)
        mov ecx, tbl.MN_BFADD
        test eax, eax
        jz .s65_bfb_go
        mov ecx, tbl.MN_BFSUB
        cmp eax, 1
        je .s65_bfb_go
        mov ecx, tbl.MN_BFMUL
        cmp eax, 2
        je .s65_bfb_go
        mov ecx, tbl.MN_BFMAXNM
        cmp eax, 4
        je .s65_bfb_go
        mov ecx, tbl.MN_BFMINNM
        cmp eax, 5
        je .s65_bfb_go
        mov ecx, tbl.MN_BFMAX
        cmp eax, 6
        je .s65_bfb_go
        mov ecx, tbl.MN_BFMIN
        cmp eax, 7
        je .s65_bfb_go
        mov ecx, tbl.MN_BFSCALE
        cmp eax, 9
        jne .s6_unk
    .s65_bfb_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_H
        jmp .s6_emit_z_pm_z_zm

    .s65_ftmad:
        // bit19==1 (eax in 24..31): FP Arithmetic with Immediate (#0.0/#0.5/#1.0/#2.0)
        // bit19==0 (eax in 16..23): FTMAD Zd.<sz>, Zd.<sz>, Zn.<sz>, #imm3 (bits[12:10]==0, sz!=0)
        test r8d, r8d
        jz .s6_unk
        test eax, 8
        jnz .s65_fp_imm
        test r12d, 0x00001C00
        jnz .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FTMAD
        lea r10d, [r8d + t.ARR_B]
        and eax, 7
        push rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s65_fp_imm:
        // bits[9:6] must be 0; bit 5 = i1; eax in 24..31
        test r12d, 0x3C0
        jnz .s6_unk
        sub eax, 24                         // 0..7: fadd,fsub,fmul,fsubr,fmaxnm,fminnm,fmax,fmin
        mov edx, r12d
        shr edx, 5
        and edx, 1                          // i1
        mov ecx, tbl.MN_FADD
        test eax, eax
        jz .s65_fpi_half1
        mov ecx, tbl.MN_FSUB
        cmp eax, 1
        je .s65_fpi_half1
        mov ecx, tbl.MN_FMUL
        cmp eax, 2
        je .s65_fpi_half2
        mov ecx, tbl.MN_FSUBR
        cmp eax, 3
        je .s65_fpi_half1
        mov ecx, tbl.MN_FMAXNM
        cmp eax, 4
        je .s65_fpi_z1
        mov ecx, tbl.MN_FMINNM
        cmp eax, 5
        je .s65_fpi_z1
        mov ecx, tbl.MN_FMAX
        cmp eax, 6
        je .s65_fpi_z1
        mov ecx, tbl.MN_FMIN
    .s65_fpi_z1:
        xor esi, esi
        mov r11d, t.OPF_FP_ZERO
        test edx, edx
        jz .s65_fpi_emit
        mov esi, 0x70
        xor r11d, r11d
        jmp .s65_fpi_emit
    .s65_fpi_half1:
        mov esi, 0x60
        xor r11d, r11d
        test edx, edx
        jz .s65_fpi_emit
        mov esi, 0x70
        jmp .s65_fpi_emit
    .s65_fpi_half2:
        mov esi, 0x60
        xor r11d, r11d
        test edx, edx
        jz .s65_fpi_emit
        xor esi, esi
    .s65_fpi_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        push r11
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        pop rsi
        pop r11
        mov byte [rdi + t.A64Operand.kind], t.OP_FPIMM
        mov qword [rdi + t.A64Operand.imm], rsi
        mov word [rdi + t.A64Operand.flags], r11w
        xor eax, eax
        ret

    .s65_b0_5:
        // Predicated FP Unary /m: table lookup via tbl_sve_fp_unary[(sz<<5)|opc5]
        mov ecx, r12d
        shr ecx, 16
        and ecx, 31
        mov esi, t.ARR_P_M
    .s6_fp_unary_lu:
        mov eax, r8d
        shl eax, 5
        or eax, ecx
        lea rdx, [rel tbl.tbl_sve_fp_unary]
        mov eax, dword [rdx + rax * 4]
        test eax, eax
        jz .s6_unk
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov r10d, eax
        shr r10d, 16
        and r10d, 255                       // dst_arr
        mov r11d, eax
        shr r11d, 24                        // src_arr
        jmp .s6_emit_z_p_zn

    .s65_b21_1:
        // BFMLA (b15_13==0, sz==0) & BFMLS (b15_13==1, sz==0): Zd.h, Pg/m, Zn.h, Zm.h
        test r8d, r8d
        jnz .s6_unk
        mov ecx, tbl.MN_BFMLA
        test r9d, r9d
        jz .s65_bfm_go
        mov ecx, tbl.MN_BFMLS
        cmp r9d, 1
        jne .s6_unk
    .s65_bfm_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        xor eax, eax
        ret

    // ---- Shared Emitters for 0x64/0x65 ----
    .s6_emit_z_p_zn:
        // Zd.<r10d>, Pg/<esi>, Zn.<r11d>
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    .s6_emit_z_pm_z_zm:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s6_emit_3z:
        mov r11d, r10d
        jmp .s6_emit_3z_mset
    .s6_emit_3z_2:
        mov word [rbx + t.A64Insn.mnemonic], cx
    .s6_emit_3z_mset:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    .s6_emit_z_z_zi:
        mov r11d, r10d
    .s6_emit_z_z_zi_2:
        // Zd.<r10d>, Zn.<r11d>, Zm(edx).<r11d>[esi]
        push rdx
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        pop rsi
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], dl
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], sil
        xor eax, eax
        ret

    .s6_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_sve_4445: SVE2 0x44 & 0x45 (Widening/Narrowing/Complex/Crypto/Hist/Match/LUT)
    // =========================================================================
    _dec_sve_4445:
        or qword [rbx + t.A64Insn.feature], t.FEAT_SVE2
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz
        mov r9d, r12d
        shr r9d, 13
        and r9d, 7                          // b15_13
        mov eax, r12d
        shr eax, 24
        and eax, 1                          // b24 (0=0x44, 1=0x45)
        mov ecx, r12d
        shr ecx, 21
        and ecx, 1                          // b21

        // Check special non-table blocks first:
        // 1. 0x44, b21=0, b15_13 in {4, 5}: predicated SVE2 binary/unary/pairwise
        test eax, eax
        jnz .s4_chk_45
        test ecx, ecx
        jnz .s4_tbl
        cmp r9d, 4
        je .s4_p4
        cmp r9d, 5
        je .s4_p5
        jmp .s4_tbl

    .s4_chk_45:
        // 2. 0x45, b21=1, b15_13 in {0, 1, 2, 4, 6, 7}
        test ecx, ecx
        jz .s4_chk_cadd
        cmp r9d, 2
        jb .s4_nshift
        je .s4_sqxtun
        cmp r9d, 4
        je .s4_match
        cmp r9d, 6
        je .s4_histcnt
        cmp r9d, 7
        jne .s4_tbl
        test r12d, 0x1000                   // b12==0 -> SVE-AES/SM4; b12==1 -> tbl (sm4ekey/rax1/pmull/pmlal)
        jz .s4_crypto
        jmp .s4_tbl
    .s4_chk_cadd:
        // 0x45, b21=0, b15_13=6, bits[20:17]==0, bits[12:11]==11: CADD(bit16=0) / SQCADD(bit16=1)
        cmp r9d, 6
        jne .s4_tbl
        mov edx, r12d
        and edx, 0x001E1800
        cmp edx, 0x00001800
        jne .s4_tbl
        mov edx, tbl.MN_CADD
        test r12d, 0x00010000
        jz .s4_cadd_go
        mov edx, tbl.MN_SQCADD
    .s4_cadd_go:
        mov word [rbx + t.A64Insn.mnemonic], dx
        lea r10d, [r8d + t.ARR_B]
        mov edx, 90
        test r12d, 0x400
        jz .s4_cadd_em
        mov edx, 270
    .s4_cadd_em:
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    // ---- Main 1024-entry table lookup: idx = (b24<<9)|(b21<<8)|(b15_13<<5)|(b12_10<<2)|sz ----
    .s4_tbl:
        shl eax, 9
        shl ecx, 8
        or eax, ecx
        mov edx, r9d
        shl edx, 5
        or eax, edx
        mov edx, r12d
        shr edx, 10
        and edx, 7
        shl edx, 2
        or eax, edx
        or eax, r8d                         // idx (0..1023)
        lea rdx, [rel tbl.tbl_sve2_4445]
        mov eax, dword [rdx + rax * 4]
        test eax, eax
        jz .s4_unk
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov ecx, eax
        shr ecx, 16
        and ecx, 255                        // tpl (1..12)
        mov r11d, eax
        shr r11d, 24                        // aux (0..255)

        cmp ecx, 1
        je .s4_t1
        cmp ecx, 2
        je .s4_t2
        cmp ecx, 3
        je .s4_t3
        cmp ecx, 4
        je .s4_t4
        cmp ecx, 5
        je .s4_t5
        cmp ecx, 6
        je .s4_t6
        cmp ecx, 7
        je .s4_t7
        cmp ecx, 8
        je .s4_t8
        cmp ecx, 9
        je .s4_t9
        cmp ecx, 10
        je .s4_t10
        cmp ecx, 11
        je .s4_t11
        cmp ecx, 12
        je .s4_t12
        cmp ecx, 13
        je .s4_t13
        cmp ecx, 14
        je .s4_t14
        cmp ecx, 15
        je .s4_t15
        jmp .s4_unk

    // TPL 1: Zd.<da>, Zn.<sa>, Zm.<sa>
    .s4_t1:
        mov r10d, r11d
        shr r10d, 4
        add r10d, t.ARR_B                   // da
        and r11d, 15
        add r11d, t.ARR_B                   // sa
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    // TPL 2: Zd.<da>, Zn.<da>, Zm.<sa>
    .s4_t2:
        mov r10d, r11d
        shr r10d, 4
        add r10d, t.ARR_B
        and r11d, 15
        add r11d, t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    // TPL 3: Zd.<da>, Zn.<sa>, Zm3.<sa>[bits[20:19]]
    .s4_t3:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        and edx, 7
        jmp .s4_t34_emit
    // TPL 4: Zd.<da>, Zn.<sa>, Zm4.<sa>[bit20]
    .s4_t4:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 4
        and esi, 1
        and edx, 15
        jmp .s4_t34_emit
    // TPL 13: Zd.<da>, Zn.<sa>, Zm3.<sa>[(bits[20:19]<<1)|bit11]
    .s4_t13:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        shl esi, 1
        mov ecx, r12d
        shr ecx, 11
        and ecx, 1
        or esi, ecx
        and edx, 7
        jmp .s4_t34_emit
    // TPL 14: Zd.<da>, Zn.<sa>, Zm3.<sa>[4 + bits[20:19]]
    .s4_t14:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        or esi, 4
        and edx, 7
        jmp .s4_t34_emit
    // TPL 15: Zd.<da>, Zn.<sa>, Zm4.<sa>[(bit20<<1)|bit11]
    .s4_t15:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 4
        and esi, 1
        shl esi, 1
        mov ecx, r12d
        shr ecx, 11
        and ecx, 1
        or esi, ecx
        and edx, 15
    .s4_t34_emit:
        mov r10d, r11d
        shr r10d, 4
        add r10d, t.ARR_B
        and r11d, 15
        add r11d, t.ARR_B
        push rdx
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        pop rsi
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], dl
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], sil
        xor eax, eax
        ret

    // TPL 5: Zd.<da>, Zn.<sa>, Zm.<sa>, #rot
    .s4_t5:
        mov edx, r11d
        shr edx, 6
        imul edx, edx, 90
        mov r10d, r11d
        shr r10d, 3
        and r10d, 7
        add r10d, t.ARR_B
        and r11d, 7
        add r11d, t.ARR_B
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    // TPL 6: Zd.<da>, Zn.<sa>, Zm3.<sa>[bits[20:19]], #rot
    .s4_t6:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 3
        and esi, 3
        and edx, 7
        jmp .s4_t67_emit
    // TPL 7: Zd.<da>, Zn.<sa>, Zm4.<sa>[bit20], #rot
    .s4_t7:
        mov edx, r12d
        shr edx, 16
        mov esi, edx
        shr esi, 4
        and esi, 1
        and edx, 15
    .s4_t67_emit:
        mov eax, r11d
        shr eax, 6
        imul eax, eax, 90
        mov r10d, r11d
        shr r10d, 3
        and r10d, 7
        add r10d, t.ARR_B
        and r11d, 7
        add r11d, t.ARR_B
        push rax                            // rot
        push rdx                            // Zm
        push rsi                            // idx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        pop rsi
        pop rdx
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], dl
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], sil
        pop rax
        mov ecx, t.OPF_DEC
        call _add_imm
        xor eax, eax
        ret

    // TPL 8: Shift-imm (SSRA/USRA/SRSRA/URSRA/SRI/SLI & SSHLLB/T/USHLLB/T)
    // aux bit1=is_right, bit0=is_wide
    .s4_t8:
        mov edx, r8d
        shl edx, 2
        mov ecx, r12d
        shr ecx, 19
        and ecx, 3
        or edx, ecx                         // tsz (0..15)
        test edx, edx
        jz .s4_unk
        bsr r10d, edx                       // esz (0..3)
        // Wide shifts (sshll/ushll) require esz <= 2 (tsz < 8)
        test r11d, 1
        jz .s4_t8_sz_ok
        cmp r10d, 2
        ja .s4_unk
    .s4_t8_sz_ok:
        mov esi, r12d
        shr esi, 16
        and esi, 7                          // imm3
        mov eax, 1
        mov cl, r10b
        shl eax, cl
        sub edx, eax
        shl edx, 3
        or edx, esi                         // sh_left
        test r11d, 2
        jz .s4_t8_sh_ok
        mov eax, 8
        mov cl, r10b
        shl eax, cl
        sub eax, edx                        // sh_right = ebits - sh_left
        mov edx, eax
    .s4_t8_sh_ok:
        mov esi, r10d
        add esi, t.ARR_B                    // src_arr
        mov r10d, esi
        test r11d, 1
        jz .s4_t8_emit
        add r10d, 1                         // dst_arr = src_arr + 1
    .s4_t8_emit:
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // TPL 9: TBLQ Zd.<da>, { Zn.<da> }, Zm.<da>
    .s4_t9:
        add r11d, t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 1
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    // TPL 10: PMULL/PMLAL { Zd.<da>, Zd+1.<da> }, Zn.<sa>, Zm.<sa> (Zd even!)
    .s4_t10:
        test r12d, 1
        jnz .s4_unk
        mov r10d, r11d
        shr r10d, 4
        add r10d, t.ARR_B
        and r11d, 15
        add r11d, t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], 2
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    // TPL 11: MADPT Zd.<da>, Zm.<da>, Zn.<da>
    .s4_t11:
        add r11d, t.ARR_B
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret

    // TPL 12: LUTI2/4/6 Zd.<da>, { Zn.<da>[, Zn+1.<da>] }, Zm[lane]
    .s4_t12:
        mov r10d, r11d
        shr r10d, 3
        and r10d, 7
        add r10d, t.ARR_B                   // da
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, 1
        test r11d, 0x80
        jz .s4_t12_n
        mov eax, 2
    .s4_t12_n:
        mov byte [rdi + t.A64Operand.lane], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        test r11d, 0x40
        jz .s4_ok
        mov eax, r11d
        and eax, 7
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret

    // ---- 0x44, b21=0, b15_13=4: Predicated SVE2 Binary ----
    .s4_p4:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        lea rdx, [rel tbl.tbl_sve2_p4]
        movzx ecx, word [rdx + rax * 2]
        test ecx, ecx
        jz .s4_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        jmp .s4_emit_z_pm_z_zn

    // ---- 0x44, b21=0, b15_13=5: Predicated SVE2 Unary/Pairwise ----
    .s4_p5:
        mov eax, r12d
        shr eax, 16
        and eax, 31
        // URECPE/URSQRTE (sz==2 only, op=0..3: 0=urecpe/m, 1=ursqrte/m, 2=urecpe/z, 3=ursqrte/z)
        cmp eax, 3
        jbe .s4_p5_urec
        lea rdx, [rel tbl.tbl_sve2_p5]
        movzx ecx, word [rdx + rax * 2]
        test ecx, ecx
        jz .s4_unk
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        // op in {4,5}: sadalp/uadalp (sz!=0, Zd.<sz>, Pg/m, Zn.<sz-1>)
        cmp eax, 5
        jbe .s4_p5_adalp
        // op in {8,9,10,11}: sqabs/sqneg (/m for 8,9; /z for 10,11)
        cmp eax, 11
        jbe .s4_p5_sq
        // op >= 16: pairwise (Zd.<sz>, Pg/m, Zd.<sz>, Zn.<sz>)
        jmp .s4_emit_z_pm_z_zn
    .s4_p5_urec:
        cmp r8d, 2
        jne .s4_unk
        mov ecx, tbl.MN_URECPE
        test eax, 1
        jz .s4_p5_ur_m
        mov ecx, tbl.MN_URSQRTE
    .s4_p5_ur_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_S
        mov r11d, t.ARR_S
        mov esi, t.ARR_P_M
        test eax, 2
        jz .s4_emit_z_p_zn
        mov esi, t.ARR_P_Z
        jmp .s4_emit_z_p_zn
    .s4_p5_adalp:
        test r8d, r8d
        jz .s4_unk
        mov esi, t.ARR_P_M
        lea r11d, [r10d - 1]
        jmp .s4_emit_z_p_zn
    .s4_p5_sq:
        mov esi, t.ARR_P_M
        cmp eax, 10
        jb .s4_p5_sq_go
        mov esi, t.ARR_P_Z
    .s4_p5_sq_go:
        mov r11d, r10d
    .s4_emit_z_p_zn:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        xor eax, eax
        ret
    .s4_emit_z_pm_z_zn:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    // ---- 0x45, b21=1, b15_13 in {0, 1}: Narrowing Shift-Imm (+ SVE2.1 2-reg narrowing shifts) ----
    .s4_nshift:
        // tsz = (r8d << 2) | bits[20:19]
        mov edx, r8d
        shl edx, 2
        mov ecx, r12d
        shr ecx, 19
        and ecx, 3
        or edx, ecx
        test edx, edx
        jz .s4_unk
        cmp edx, 7
        ja .s4_nshift_2reg
        bsr r10d, edx                       // esz (0..2)
        mov esi, r12d
        shr esi, 16
        and esi, 7                          // imm3
        mov eax, 1
        mov cl, r10b
        shl eax, cl
        sub edx, eax
        shl edx, 3
        or edx, esi
        mov eax, 8
        mov cl, r10b
        shl eax, cl
        sub eax, edx                        // sh = ebits - imm (1..8/16/32)
        // opc = (b15_13 << 3) | bits[12:10] (0..15):
        //   0/1: shrnb/t, 2/3: rshrnb/t, 4/5: sqshrunb/t, 6/7: sqrshrunb/t
        //   8/9: sqshrnb/t, 10/11: sqrshrnb/t, 12/13: uqshrnb/t, 14/15: uqrshrnb/t
        mov edx, r12d
        shr edx, 10
        and edx, 7
        mov ecx, r9d
        shl ecx, 3
        or edx, ecx
        call _s4_nshift_mn
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rax
        lea esi, [r10d + t.ARR_B]           // dst_arr
        lea r11d, [esi + 1]                 // src_arr
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s4_nshift_2reg:
        // SVE2.1 2-reg narrowing shifts: tsz in 8..15 (sz in {2,3}), Rn even!
        // b15_13==0: b12_10: 0=sqshrn(.b,.h), 1=sqrshrn(.b,.h), 2=sqshrun(.b,.h), 3=sqrshrun(.b,.h), 4=uqshrn(.b,.h), 5=uqrshrn(.b,.h)
        // Wait: 45b32bca (sqrshrn z10.h, {z30.s,z31.s}, #0xd) has sz=2, b20_16=10011, b15_13=1, b12_10=2!
        // Let's decode: tsz2 = (r8d & 1)<<2 | bits[20:19] (1..7? No: 45ad0047 has sz=2(10), b20_16=01101 -> .b,.h, #3; 45bf3ad4 has sz=2, b20_16=11111 -> .h,.s, #1!)
        // AHA! bits[20:16] = 01_xxx -> .b/.h (imm = 8 - xxx, 1..8); 1xxxx -> .h/.s (imm = 16 - xxxx, 1..16)!
        // Wait: check 45a80250: b20_16=01000 -> #8! 45ad0047: b20_16=01101 -> 16-13=3! 45b32bca: b20_16=10011 -> 32-19=13(0xd)! 45bf3ad4: b20_16=11111 -> 32-31=1!
        // EXACT!! imm5 = bits[20:16] (must be >= 8): bsr(imm5) = 3(.b/.h, 16-imm5) or 4(.h/.s, 32-imm5)!
        test r12d, 0x20                     // Rn must be even
        jnz .s4_unk
        cmp r8d, 2
        jne .s4_unk                         // only sz==2 (0x45A0..0x45BF)
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // imm5
        cmp eax, 8
        jb .s4_unk
        cmp eax, 16
        jae .s4_ns2_hs
        mov esi, t.ARR_B
        mov r11d, t.ARR_H
        mov edx, 16
        sub edx, eax                        // sh = 1..8
        jmp .s4_ns2_mn
    .s4_ns2_hs:
        mov esi, t.ARR_H
        mov r11d, t.ARR_S
        mov edx, 32
        sub edx, eax                        // sh = 1..16
    .s4_ns2_mn:
        // op = (b15_13 << 3) | bits[12:10]:
        //   0=sqshrn, 2=sqrshrun, 4=uqshrn, 8=sqshrun, 10=sqrshrn, 12=uqrshrn (bit10==0! Wait: check bit10!)
        // Look: 45ad0047 (b15_13=0, b12_10=000 -> sqshrn); 45ac08c0 (b15_13=0, b12_10=010 -> sqrshrun); 45ab12dd (b15_13=0, b12_10=100 -> uqshrn)
        //       45ab209d (b15_13=1, b12_10=000 -> sqshrun); 45b32bca (b15_13=1, b12_10=010 -> sqrshrn); 45bf3ad4 (b15_13=1, b12_10=110 -> uqrshrn)
        mov eax, r12d
        shr eax, 10
        and eax, 7
        test eax, 1                         // bit10 must be 0
        jnz .s4_unk
        shr eax, 1                          // 0..3
        mov ecx, r9d
        shl ecx, 2
        or eax, ecx                         // 0..7
        mov ecx, tbl.MN_SQSHRN
        test eax, eax
        jz .s4_ns2_emit
        mov ecx, tbl.MN_SQRSHRUN
        cmp eax, 1
        je .s4_ns2_emit
        mov ecx, tbl.MN_UQSHRN
        cmp eax, 2
        je .s4_ns2_emit
        mov ecx, tbl.MN_SQSHRUN
        cmp eax, 4
        je .s4_ns2_emit
        mov ecx, tbl.MN_SQRSHRN
        cmp eax, 5
        je .s4_ns2_emit
        mov ecx, tbl.MN_UQRSHRN
        cmp eax, 7
        jne .s4_unk
    .s4_ns2_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], sil
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 2
        pop rax
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .s4_crypto:
        // SVE-AES / SVE-SM4 / SVE-AES multi-vec: 0x45 b21=1 b15_13=7 b12=0, sz==0
        test r8d, r8d
        jnz .s4_unk
        mov eax, r12d
        shr eax, 16
        and eax, 31                         // b20_16
        test r12d, 0x800                    // b11: 0=single-vec, 1=multi-vec indexed
        jnz .s4_cr_mv
        // Single-vec: b20_16==0 (aesmc/aesimc, Rn==0), ==2 (aese/aesd), ==3 (sm4e, b10==0)
        cmp eax, 2
        je .s4_cr_aes
        cmp eax, 3
        je .s4_cr_sm4e
        test eax, eax
        jnz .s4_unk
        test r12d, 0x3E0                    // Rn must be 0 for aesmc/aesimc
        jnz .s4_unk
        mov ecx, tbl.MN_AESMC
        test r12d, 0x400
        jz .s4_cr_mc_m
        mov ecx, tbl.MN_AESIMC
    .s4_cr_mc_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov r10d, t.ARR_B
        mov eax, r12d
        and eax, 31
        mov esi, eax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret
    .s4_cr_aes:
        mov ecx, tbl.MN_AESE
        test r12d, 0x400
        jz .s4_cr_aes_m
        mov ecx, tbl.MN_AESD
    .s4_cr_aes_m:
        mov r10d, t.ARR_B
        jmp .s4_cr_3op
    .s4_cr_sm4e:
        test r12d, 0x400
        jnz .s4_unk
        mov ecx, tbl.MN_SM4E
        mov r10d, t.ARR_S
    .s4_cr_3op:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov esi, r12d
        and esi, 31
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret
    .s4_cr_mv:
        // Multi-vec AES indexed: bit17 must be 1; bit18=is4; bit16: 0=aese/aesd, 1=aesemc/aesdimc; bit10: 0=e, 1=d
        test eax, 2
        jz .s4_unk
        mov r10d, eax
        shr r10d, 2
        and r10d, 1                         // is4 (bit 18)
        test r10d, r10d
        jnz .s4_cr_mv_chk4
        test r12d, 1
        jnz .s4_unk
        jmp .s4_cr_mv_m
    .s4_cr_mv_chk4:
        test r12d, 3
        jnz .s4_unk
    .s4_cr_mv_m:
        test eax, 1                         // bit 16
        jnz .s4_cr_mv_mc
        mov ecx, tbl.MN_AESE
        test r12d, 0x400
        jz .s4_cr_mv_go
        mov ecx, tbl.MN_AESD
        jmp .s4_cr_mv_go
    .s4_cr_mv_mc:
        mov ecx, tbl.MN_AESEMC
        test r12d, 0x400
        jz .s4_cr_mv_go
        mov ecx, tbl.MN_AESDIMC
    .s4_cr_mv_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov esi, r12d
        and esi, 31
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        test r10d, r10d
        jnz .s4_cr_d4
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .s4_cr_op1
    .s4_cr_d4:
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
    .s4_cr_op1:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], t.ARR_B
        test r10d, r10d
        jnz .s4_cr_d4b
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .s4_cr_op2
    .s4_cr_d4b:
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
    .s4_cr_op2:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_Q
        mov eax, r12d
        shr eax, 19
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret

    .s4_sqxtun:
        // SQXTNB/T (0/1), UQXTNB/T (2/3), SQXTUNB/T (4/5) + SME2 SQCVTN(0)/UQCVTN(2)/SQCVTUN(4) (b18_16==1, tsz==2)
        mov eax, r12d
        shr eax, 16
        and eax, 7                          // bits[18:16]
        mov edx, r8d
        shl edx, 2
        mov ecx, r12d
        shr ecx, 19
        and ecx, 3
        or edx, ecx                         // tsz (1=b/h, 2=h/s, 4=s/d)
        cmp eax, 1
        je .s4_sqcvtn_mv
        test eax, eax
        jnz .s4_unk
        mov eax, r12d
        shr eax, 10
        and eax, 7
        cmp eax, 5
        ja .s4_unk
        mov r10d, t.ARR_B
        cmp edx, 1
        je .s4_sqx_ok
        mov r10d, t.ARR_H
        cmp edx, 2
        je .s4_sqx_ok
        mov r10d, t.ARR_S
        cmp edx, 4
        jne .s4_unk
    .s4_sqx_ok:
        mov ecx, tbl.MN_SQXTNB
        test eax, eax
        jz .s4_sqx_m
        mov ecx, tbl.MN_SQXTNT
        cmp eax, 1
        je .s4_sqx_m
        mov ecx, tbl.MN_UQXTNB
        cmp eax, 2
        je .s4_sqx_m
        mov ecx, tbl.MN_UQXTNT
        cmp eax, 3
        je .s4_sqx_m
        mov ecx, tbl.MN_SQXTUNB
        cmp eax, 4
        je .s4_sqx_m
        mov ecx, tbl.MN_SQXTUNT
    .s4_sqx_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + 1]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret
    .s4_sqcvtn_mv:
        // SME2: tsz==2 (h, {s,s}), Zn even (bit 5 == 0), b12_10 in {0, 2, 4}
        cmp edx, 2
        jne .s4_unk
        test r12d, 0x20
        jnz .s4_unk
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov ecx, tbl.MN_SQCVTN
        test eax, eax
        jz .s4_sqcm_go
        mov ecx, tbl.MN_UQCVTN
        cmp eax, 2
        je .s4_sqcm_go
        mov ecx, tbl.MN_SQCVTUN
        cmp eax, 4
        jne .s4_unk
    .s4_sqcm_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 30
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_S
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret

    .s4_match:
        cmp r8d, 1
        ja .s4_unk
        or word [rbx + t.A64Insn.insn_flags], t.IF_SETS_FLAGS
        mov ecx, tbl.MN_MATCH
        test r12d, 0x10
        jz .s4_m_go
        mov ecx, tbl.MN_NMATCH
    .s4_m_go:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s4_histcnt:
        cmp r8d, 2
        jb .s4_unk
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_HISTCNT
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_Z
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .s4_ok:
        xor eax, eax
        ret
    .s4_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    _s4_nshift_mn:
        // edx = 0..15 -> ecx = MN_*
        mov ecx, tbl.MN_SQSHRUNB
        test edx, edx
        jz .s4ns_r
        mov ecx, tbl.MN_SQSHRUNT
        cmp edx, 1
        je .s4ns_r
        mov ecx, tbl.MN_SQRSHRUNB
        cmp edx, 2
        je .s4ns_r
        mov ecx, tbl.MN_SQRSHRUNT
        cmp edx, 3
        je .s4ns_r
        mov ecx, tbl.MN_SHRNB
        cmp edx, 4
        je .s4ns_r
        mov ecx, tbl.MN_SHRNT
        cmp edx, 5
        je .s4ns_r
        mov ecx, tbl.MN_RSHRNB
        cmp edx, 6
        je .s4ns_r
        mov ecx, tbl.MN_RSHRNT
        cmp edx, 7
        je .s4ns_r
        mov ecx, tbl.MN_SQSHRNB
        cmp edx, 8
        je .s4ns_r
        mov ecx, tbl.MN_SQSHRNT
        cmp edx, 9
        je .s4ns_r
        mov ecx, tbl.MN_SQRSHRNB
        cmp edx, 10
        je .s4ns_r
        mov ecx, tbl.MN_SQRSHRNT
        cmp edx, 11
        je .s4ns_r
        mov ecx, tbl.MN_UQSHRNB
        cmp edx, 12
        je .s4ns_r
        mov ecx, tbl.MN_UQSHRNT
        cmp edx, 13
        je .s4ns_r
        mov ecx, tbl.MN_UQRSHRNB
        cmp edx, 14
        je .s4ns_r
        mov ecx, tbl.MN_UQRSHRNT
    .s4ns_r:
        ret

    // =========================================================================
    // _dec_sme_ext: SME2 / SME2.1 / SME-TMOP / SME-MOP4 (0x80/81/A0/A1/C0/C1)
    // =========================================================================
    _dec_sme_ext:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_SME2 >> 32
        or word [rbx + t.A64Insn.insn_flags], t.IF_SVE
        mov eax, r12d
        shr eax, 24                         // top8: 0x80, 0x81, 0xA0, 0xA1, 0xC0, 0xC1
        cmp eax, 0xC0
        je .sme_c0
        cmp eax, 0xC1
        je .sme_res                         // 0xC1 coming in next milestone!
        // 0x80, 0x81, 0xA0, 0xA1: check TMOP vs MOP4
        cmp eax, 0xA0
        jae .sme_mop4
        mov ecx, r12d
        shr ecx, 22
        and ecx, 3
        cmp ecx, 1
        je .sme_tmop
        jmp .sme_mop4

    // ---- SME-TMOP (0x804..807 & 0x814..817): bits[14:13]==00, bit2==0 ----
    .sme_tmop:
        test r12d, 0x6004
        jnz .sme_res
        // key = (b24<<3) | (b21<<2) | (b15<<1) | b3 (0..15)
        mov ecx, eax
        and ecx, 1
        shl ecx, 3
        mov edx, r12d
        shr edx, 19
        and edx, 4                          // b21 << 2
        or ecx, edx
        mov edx, r12d
        shr edx, 14
        and edx, 2                          // b15 << 1
        or ecx, edx
        mov edx, r12d
        shr edx, 3
        and edx, 1                          // b3
        or ecx, edx                         // key (0..15)
        // Map key -> (mnem, dst_arr, src_arr)
        mov r8d, t.ARR_S                    // default dst=.s
        mov r9d, t.ARR_B                    // default src=.b
        mov esi, tbl.MN_FTMOPA
        test ecx, ecx                       // 0: ftmopa .s, .s
        jz .stmp_ss
        mov esi, tbl.MN_STMOPA
        cmp ecx, 2                          // 2: stmopa .s, .b
        je .stmp_go
        cmp ecx, 3                          // 3: stmopa .s, .h
        je .stmp_sh
        mov esi, tbl.MN_FTMOPA
        cmp ecx, 4                          // 4: ftmopa .s, .b
        je .stmp_go
        cmp ecx, 5                          // 5: ftmopa .h, .b
        je .stmp_hb
        mov esi, tbl.MN_SUTMOPA
        cmp ecx, 6                          // 6: sutmopa .s, .b
        je .stmp_go
        mov esi, tbl.MN_BFTMOPA
        cmp ecx, 8                          // 8: bftmopa .s, .h
        je .stmp_sh
        mov esi, tbl.MN_FTMOPA
        cmp ecx, 9                          // 9: ftmopa .h, .h
        je .stmp_hh
        mov esi, tbl.MN_USTMOPA
        cmp ecx, 10                         // 10: ustmopa .s, .b
        je .stmp_go
        mov esi, tbl.MN_UTMOPA
        cmp ecx, 11                         // 11: utmopa .s, .h
        je .stmp_sh
        mov esi, tbl.MN_FTMOPA
        cmp ecx, 12                         // 12: ftmopa .s, .h
        je .stmp_sh
        mov esi, tbl.MN_BFTMOPA
        cmp ecx, 13                         // 13: bftmopa .h, .h
        je .stmp_hh
        mov esi, tbl.MN_UTMOPA
        cmp ecx, 14                         // 14: utmopa .s, .b
        je .stmp_go
        jmp .sme_res
    .stmp_ss:
        mov r9d, t.ARR_S
        jmp .stmp_go
    .stmp_sh:
        mov r9d, t.ARR_H
        jmp .stmp_go
    .stmp_hb:
        mov r8d, t.ARR_H
        jmp .stmp_chk_h
    .stmp_hh:
        mov r8d, t.ARR_H
        mov r9d, t.ARR_H
    .stmp_chk_h:
        test r12d, 2                        // .h tile: bit 1 must be 0 (za0.h/za1.h)
        jnz .sme_res
    .stmp_go:
        mov word [rbx + t.A64Insn.mnemonic], si
        // Op 0: za<ZAd>.<r8d>
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZA
        mov eax, r12d
        and eax, 3
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r8b
        // Op 1: { z<Zn&~1>.<r9d>, z<Zn|1>.<r9d> }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 30
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 2
        // Op 2: z<Zm>.<r9d>
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        // Op 3: z<Zk>[imm2] where Zk = 20 + (bit12?8:0) + bits[11:10], imm2 = (bit5<<1)|bit4
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 10
        and eax, 3
        add eax, 20
        test r12d, 0x1000
        jz .stmp_zk
        add eax, 8
    .stmp_zk:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov eax, r12d
        shr eax, 4
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret

    // ---- SME-MOP4 (0x80/81/A0/A1): bits[14:10] == 00000 ----
    .sme_mop4:
        test r12d, 0x7C00
        jnz .sme_res
        // Both Zn (bit 5) and Zm (bit 16) must be even!
        test r12d, 0x00010020
        jnz .sme_res
        mov ecx, r12d
        shr ecx, 21
        and ecx, 7                          // b23_21
        mov edx, r12d
        shr edx, 3
        and edx, 3                          // bit4=sub, bit3=h/d
        mov r10d, r12d
        shr r10d, 15
        and r10d, 1                         // b15
        cmp eax, 0xA0
        jae .sm4_a0a1
        // 0x80 / 0x81:
        cmp ecx, 6
        je .sm4_80_d
        cmp ecx, 1
        ja .sme_res
        // b23_21 in {0, 1}:
        mov r8d, t.ARR_S
        mov r9d, t.ARR_B
        test eax, 1
        jnz .sm4_81
        // 0x80, b23_21 in {0, 1}
        test ecx, ecx
        jnz .sm4_80_1
        test r10d, r10d
        jnz .sm4_80_0_int
        test edx, 1
        jnz .sme_res
        mov esi, tbl.MN_FMOP4A
        mov r9d, t.ARR_S
        jmp .sm4_sub_chk
    .sm4_80_0_int:
        mov esi, tbl.MN_SMOP4A
        test edx, 1
        jz .sm4_sub_chk
        mov r9d, t.ARR_H
        jmp .sm4_sub_chk
    .sm4_80_1:
        test r10d, r10d
        jnz .sm4_80_1_int
        mov esi, tbl.MN_FMOP4A
        test edx, 2
        jnz .sme_res                        // FP8 fmop4a has no sub!
        test edx, 1
        jz .sm4_emit
        mov r8d, t.ARR_H
        jmp .sm4_emit
    .sm4_80_1_int:
        test edx, 1
        jnz .sme_res
        mov esi, tbl.MN_SUMOP4A
        jmp .sm4_sub_chk
    .sm4_80_d:
        test eax, 1
        jnz .sme_res
        test r10d, r10d
        jnz .sme_res
        test edx, 1
        jz .sme_res
        mov esi, tbl.MN_FMOP4A
        mov r8d, t.ARR_D
        mov r9d, t.ARR_D
        jmp .sm4_sub_chk
    .sm4_81:
        test ecx, ecx
        jnz .sm4_81_1
        test r10d, r10d
        jnz .sm4_81_0_int
        mov r9d, t.ARR_H
        mov esi, tbl.MN_BFMOP4A
        test edx, 1
        jz .sm4_sub_chk
        mov esi, tbl.MN_FMOP4A
        mov r8d, t.ARR_H
        jmp .sm4_sub_chk
    .sm4_81_0_int:
        mov esi, tbl.MN_USMOP4A
        test edx, 1
        jz .sm4_sub_chk
        mov esi, tbl.MN_UMOP4A
        mov r9d, t.ARR_H
        jmp .sm4_sub_chk
    .sm4_81_1:
        test r10d, r10d
        jnz .sm4_81_1_int
        mov r9d, t.ARR_H
        mov esi, tbl.MN_FMOP4A
        test edx, 1
        jz .sm4_sub_chk
        mov esi, tbl.MN_BFMOP4A
        mov r8d, t.ARR_H
        jmp .sm4_sub_chk
    .sm4_81_1_int:
        test edx, 1
        jnz .sme_res
        mov esi, tbl.MN_UMOP4A
        jmp .sm4_sub_chk
    .sm4_a0a1:
        // 0xA0 / 0xA1: b23_21 in {6, 7}, b15==0, bit3==1 -> .d, .h
        cmp ecx, 6
        jb .sme_res
        test r10d, r10d
        jnz .sme_res
        test edx, 1
        jz .sme_res
        mov r8d, t.ARR_D
        mov r9d, t.ARR_H
        test eax, 1
        jnz .sm4_a1
        mov esi, tbl.MN_SMOP4A
        cmp ecx, 6
        je .sm4_sub_chk
        mov esi, tbl.MN_SUMOP4A
        jmp .sm4_sub_chk
    .sm4_a1:
        mov esi, tbl.MN_USMOP4A
        cmp ecx, 6
        je .sm4_sub_chk
        mov esi, tbl.MN_UMOP4A
    .sm4_sub_chk:
        test edx, 2
        jz .sm4_emit
        add esi, 1                          // *MOP4A -> *MOP4S (consecutive!)
    .sm4_emit:
        // Validate ZAd range: .d->0..7 (bits[2:0]), .s->0..3 (bit2==0), .h->0..1 (bits[2:1]==0)
        mov eax, r12d
        and eax, 7
        cmp r8d, t.ARR_D
        je .sm4_zad_ok
        cmp r8d, t.ARR_S
        je .sm4_zad_s
        cmp eax, 1
        ja .sme_res
        jmp .sm4_zad_ok
    .sm4_zad_s:
        cmp eax, 3
        ja .sme_res
    .sm4_zad_ok:
        mov word [rbx + t.A64Insn.mnemonic], si
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZA
        mov eax, r12d
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r8b
        // Op 1: Zn (single if bit9==0, pair if bit9==1)
        call _add_op
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        test r12d, 0x200
        jnz .sm4_n_pair
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        jmp .sm4_op2
    .sm4_n_pair:
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.lane], 2
    .sm4_op2:
        // Op 2: Zm (16 + bits[19:16]; single if bit20==0, pair if bit20==1)
        call _add_op
        mov eax, r12d
        shr eax, 16
        and eax, 15
        add eax, 16
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        test r12d, 0x00100000
        jnz .sm4_m_pair
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        xor eax, eax
        ret
    .sm4_m_pair:
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret

    // =========================================================================
    // 0xC0: SME MOVA/MOV/MOVAZ, ADDHA/ADDVA, ZERO, LUTI2/4/6 ZT0, LDR/STR ZT0
    // =========================================================================
    .sme_c0:
        // bit 21 must be 0
        test r12d, 0x00200000
        jnz .sme_res
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz (0..3)
        mov r9d, r12d
        shr r9d, 16
        and r9d, 31                         // b20_16 (0..31)

        // 1. ZERO { zt0 }: 0xC0480001; MOVT Xt, zt0[imm]: (w & 0xFFFF8FE0) == 0xC04C03E0
        cmp r12d, 0xC0480001
        je .sc0_zero_zt0
        mov eax, r12d
        and eax, 0xFFFF8FE0
        cmp eax, 0xC04C03E0
        je .sc0_movt_zt0
        // 2. ADDHA (b20_16=16) / ADDVA (b20_16=17): sz in {2, 3}, bit4==0
        cmp r9d, 16
        je .sc0_addha
        cmp r9d, 17
        je .sc0_addva
        // 3. MOVA/MOV (single tile-to-vec / vec-to-tile): b20_16 in {0, 1, 2, 3}
        cmp r9d, 3
        jbe .sc0_mov_1
        // 4. MOVA/MOV/MOVAZ (multi-vector 2/4-reg): b20_16 in {4, 6}
        cmp r9d, 4
        je .sc0_mov_mv_toza
        cmp r9d, 6
        je .sc0_mov_mv_fromza
        // 5. LUTI2/LUTI4/LUTI6 ZT0: sz in {2, 3}, b20_16 in {8..15, 24..31}
        cmp r8d, 2
        jb .sme_res
        cmp r9d, 8
        jb .sme_res
        cmp r9d, 15
        jbe .sc0_luti_zt0
        cmp r9d, 24
        jb .sme_res
        jmp .sc0_luti_zt0

    .sc0_zero_zt0:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_ZERO
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        mov byte [rdi + t.A64Operand.lane], 1
        xor eax, eax
        ret

    .sc0_addha:
        mov ecx, tbl.MN_ADDHA
        jmp .sc0_addhva
    .sc0_addva:
        mov ecx, tbl.MN_ADDVA
    .sc0_addhva:
        cmp r8d, 2
        jb .sme_res
        test r12d, 0x10
        jnz .sme_res
        cmp r8d, 2
        jne .sc0_ahv_d
        test r12d, 0x0C                     // .s: za0..za3
        jnz .sme_res
        jmp .sc0_ahv_em
    .sc0_ahv_d:
        test r12d, 0x08                     // .d: za0..za7
        jnz .sme_res
    .sc0_ahv_em:
        mov word [rbx + t.A64Insn.mnemonic], cx
        lea r10d, [r8d + t.ARR_B]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZA
        mov eax, r12d
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 13
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .sc0_mov_1:
        // b20_16: 0=vec->za(.b/.h/.s/.d), 1=vec->za(.q, sz==3), 2=za->vec(.b/.h/.s/.d), 3=za->vec(.q, sz==3)
        // Also MOVAZ (zeroing): when b20_16 in {2,3} and bits[12:10]==000 and bit9==1 -> movaz zD, zaT... (no predicate!)
        // Wait: check c0c3e385: 1100_0000_1100_0011_1110_0011_1000_0101 -> b20_16=3, bits[12:10]=000, bits[15:13]=111, bit9=1!
        mov r10d, r8d                       // elem sz: 0..3
        test r9d, 1
        jz .sc0_m1_sz_ok
        cmp r8d, 3
        jne .sme_res
        mov r10d, 4                         // .q
    .sc0_m1_sz_ok:
        test r9d, 2
        jnz .sc0_m1_fromza
        // Vector -> ZA: bit4 must be 0 -> mov za<t><h|v>.<arr>[w<12+rv>, <off>], p<g>/m, z<n>.<arr>
        test r12d, 0x10
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, r12d
        and eax, 15                         // tile:off4
        call _sc0_split_tile_off
        // returns ecx=tile, edx=off
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.reg_id], cl
        mov eax, r12d
        shr eax, 15
        and eax, 1
        mov byte [rdi + t.A64Operand.mem_flags], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov qword [rdi + t.A64Operand.imm], rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        xor eax, eax
        ret

    .sc0_m1_fromza:
        // ZA -> Vector: bit9==1 -> MOVAZ (bits[12:10]==000, no predicate!); bit9==0 -> MOV (with Pg/m)
        test r12d, 0x200
        jnz .sc0_m1_movaz
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_P
        mov eax, r12d
        shr eax, 10
        and eax, 7
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_P_M
        jmp .sc0_m1_za_src
    .sc0_m1_movaz:
        test r12d, 0x1C00
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOVAZ
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
    .sc0_m1_za_src:
        mov eax, r12d
        shr eax, 5
        and eax, 15                         // tile:off4
        call _sc0_split_tile_off
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.reg_id], cl
        mov eax, r12d
        shr eax, 15
        and eax, 1
        mov byte [rdi + t.A64Operand.mem_flags], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov qword [rdi + t.A64Operand.imm], rdx
        xor eax, eax
        ret

    .sc0_mov_mv_toza:
        // Multi-vector MOV to ZA (b20_16=4):
        //   bit12==0, bit11==1, sz==0 -> ZA array vector: mov za.d[w(8+rv), off, vgx2/4], {Zn..}
        //   bit12==0, bit11==0 -> ZA tile slice
        test r12d, 0x1010
        jnz .sme_res
        test r12d, 0x800
        jnz .sc0_mmt_arr
        mov r11d, 2
        test r12d, 0x400
        jz .sc0_mmt_n
        mov r11d, 4
        test r12d, 0x60
        jnz .sme_res
        jmp .sc0_mmt_ok
    .sc0_mmt_arr:
        test r8d, r8d
        jnz .sme_res
        test r12d, 0x8000
        jnz .sme_res
        test r12d, 8
        jnz .sme_res
        mov r11d, 2
        test r12d, 0x400
        jz .sc0_mmta_2
        mov r11d, 4
        test r12d, 0x60
        jnz .sme_res
        jmp .sc0_mmta_go
    .sc0_mmta_2:
        test r12d, 0x20
        jnz .sme_res
    .sc0_mmta_go:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov eax, 0x14
        cmp r11d, 4
        jne .sc0_mmta_vgx
        mov eax, 0x24
    .sc0_mmta_vgx:
        mov byte [rdi + t.A64Operand.mem_flags], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov eax, r12d
        and eax, 7
        mov qword [rdi + t.A64Operand.imm], rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov byte [rdi + t.A64Operand.lane], r11b
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret
    .sc0_mmt_n:
        test r12d, 0x20
        jnz .sme_res
    .sc0_mmt_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOV
        mov eax, r12d
        and eax, 15
        // For multi-vector: nreg=2 -> off *= 2 (bit0 of tile:off), nreg=4 -> off *= 4
        mov r10d, r8d
        call _sc0_split_mv_tile_off
        test ecx, 0x80                      // invalid sentinel
        jnz .sme_res
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.reg_id], cl
        mov eax, r12d
        shr eax, 15
        and eax, 1
        or eax, 8                           // bit3=range
        mov byte [rdi + t.A64Operand.mem_flags], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov qword [rdi + t.A64Operand.imm], rdx
        lea eax, [r11d - 1]
        mov qword [rdi + t.A64Operand.aux], rax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], r11b
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret

    .sc0_movt_zt0:
        // MOVT Xt, zt0[imm] (bit11==0) / MOVT zt0[imm], Xt (bit11==1? wait: c04c33fc has bit11=0 -> movt x28, zt0[24], imm = ((w>>12)&7)*8)
        // Wait: 0xc04c33fc has bits[11:10] = 00 -> bit 11 == 0! Check bit 11 == 1: bit11=1 is movt zt0[imm], Xt? Let's emit movt Xt, zt0[imm] for bit11=0 and movt zt0[imm], Xt for bit11=1!
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_MOVT
        mov r10d, r12d
        shr r10d, 12
        and r10d, 7
        shl r10d, 3                         // lane = 0, 8, 16, ..., 56
        test r12d, 0x800
        jnz .sc0_movt_to
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        mov byte [rdi + t.A64Operand.lane], r10b
        xor eax, eax
        ret
    .sc0_movt_to:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        mov byte [rdi + t.A64Operand.lane], r10b
        mov eax, t.RC_X
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        xor eax, eax
        ret

    .sc0_mov_mv_fromza:
        // Multi-vector MOV / MOVAZ from ZA (b20_16=6):
        //   bit12==0, bit11==1, sz==0 -> ZA array vector: mov/movaz {Zd..}, za.d[w(8+rv), off, vgx2/4]!
        //   bit12==0, bit11==0 -> ZA tile slice: mov/movaz {Zd..}, za<t><h|v>.<sz>[w(12+rv), off:off+n-1]
        test r12d, 0x1000
        jnz .sme_res
        test r12d, 0x800
        jnz .sc0_mmf_arr
        mov r11d, 2
        test r12d, 0x400
        jz .sc0_mmf_n
        mov r11d, 4
        test r12d, 3
        jnz .sme_res
        jmp .sc0_mmf_ok
    .sc0_mmf_arr:
        // ZA array vector (sz==0 -> .d? Wait: check sz=0 -> .d, bits[8:5]=off, bit15==0, bits[14:13]=rv, bit10=nreg, bit9=Z)
        test r8d, r8d
        jnz .sme_res
        test r12d, 0x8000
        jnz .sme_res
        mov r11d, 2
        test r12d, 0x400
        jz .sc0_mmfa_2
        mov r11d, 4
        test r12d, 3
        jnz .sme_res
        jmp .sc0_mmfa_go
    .sc0_mmfa_2:
        test r12d, 1
        jnz .sme_res
    .sc0_mmfa_go:
        mov ecx, tbl.MN_MOV
        test r12d, 0x200
        jz .sc0_mmfa_m
        mov ecx, tbl.MN_MOVAZ
    .sc0_mmfa_m:
        mov word [rbx + t.A64Insn.mnemonic], cx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov byte [rdi + t.A64Operand.lane], r11b
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.arr], t.ARR_D
        mov eax, 0x14                       // bit2=array, bits[5:4]=1 (vgx2)
        cmp r11d, 4
        jne .sc0_mmfa_vgx
        mov eax, 0x24                       // bit2=array, bits[5:4]=2 (vgx4)
    .sc0_mmfa_vgx:
        mov byte [rdi + t.A64Operand.mem_flags], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov eax, r12d
        shr eax, 5
        and eax, 7                          // off3 (0..7)
        test r12d, 0x100                    // bit8 must be 0? Check!
        jnz .sme_res
        mov qword [rdi + t.A64Operand.imm], rax
        xor eax, eax
        ret
    .sc0_mmf_n:
        test r12d, 1
        jnz .sme_res
    .sc0_mmf_ok:
        mov ecx, tbl.MN_MOV
        test r12d, 0x200
        jz .sc0_mmf_mn
        mov ecx, tbl.MN_MOVAZ
    .sc0_mmf_mn:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov eax, r12d
        shr eax, 5
        and eax, 15
        mov r10d, r8d
        call _sc0_split_mv_tile_off
        test ecx, 0x80
        jnz .sme_res
        push rcx
        push rdx
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], r11b
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        call _add_op
        pop rdx
        pop rcx
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.reg_id], cl
        mov eax, r12d
        shr eax, 15
        and eax, 1
        or eax, 8                           // bit3=range
        mov byte [rdi + t.A64Operand.mem_flags], al
        lea eax, [r8d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov qword [rdi + t.A64Operand.imm], rdx
        lea eax, [r11d - 1]
        mov qword [rdi + t.A64Operand.aux], rax
        xor eax, eax
        ret

    .sc0_luti_zt0:
        // LUTI2/LUTI4/LUTI6 ZT0 (sz=2 multi-reg, sz=3 single-reg): bits[11:10] must be 00!
        test r12d, 0xC00
        jnz .sme_res
        mov r10d, r12d
        shr r10d, 12
        and r10d, 3                         // esz = bits[13:12] (0=b, 1=h, 2=s; 3 invalid!)
        cmp r10d, 2
        ja .sme_res
        mov r11d, r12d
        shr r11d, 14
        and r11d, 3                         // bits[15:14]
        cmp r8d, 3
        je .sc0_luti_1reg
        // sz==2 (multi-reg):
        //   b20_16==10, b15_14==0: LUTI6 {Zd..Zd+3}.<esz>, zt0, {Zn..Zn+2} (Zd%4==0)
        //   b20_16==11, b15_14==0: LUTI4 {Zd..Zd+3}.<esz>, zt0, {Zn, Zn+1} (Zd%4==0, Zn even)
        //   b20_16 in {10,11}, b15_14==1,3? Wait: b15_14==1 (2-reg, idx=(b16<<1)|?); b15_14==2 (4-reg luti2); b15_14==3 (2-reg luti2/4!)
        //   b20_16 in {26,27,28..31}: strided 2-reg (stride=8, bit3==0!)
        test r9d, 16
        jnz .sc0_luti_strided
        cmp r9d, 12
        jae .sc0_luti2_mv
        cmp r9d, 10
        jb .sme_res
        // b20_16 in {10, 11}:
        test r11d, r11d
        jz .sc0_luti_mv4_0
        // b15_14 in {1, 3} -> LUTI4 2-reg, idx = (bit16<<1) | bit15 (0..3)
        // Wait: 0xc08aa1b4 has b20_16=10, b15_14=2 (10_1000) -> luti4 {z20.s-z23.s}, zt0, z13[0]!!
        cmp r11d, 2
        je .sc0_luti4_mv4
        // b15_14==1 or 3 -> 2-reg luti4
        test r12d, 1
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI4
        mov esi, r9d
        and esi, 1
        shl esi, 1
        mov eax, r11d
        shr eax, 1
        or esi, eax                         // idx = (bit16<<1) | (b15_14>>1)
        mov edx, 2
        jmp .sc0_luti_emit_mv
    .sc0_luti4_mv4:
        // b20_16 in {10, 11}, b15_14==2 -> LUTI4 4-reg, idx = bit16 (0..1); esz must be >= 1 (.h/.s)!
        test r10d, r10d
        jz .sme_res
        test r12d, 3
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI4
        mov esi, r9d
        and esi, 1
        mov edx, 4
        jmp .sc0_luti_emit_mv
    .sc0_luti_mv4_0:
        test r12d, 3
        jnz .sme_res
        cmp r9d, 10
        je .sc0_luti6_mv4
        // b20_16==11, b15_14==0 -> LUTI4 4-reg, zt0, { Zn, Zn+1 } (Zn even)
        test r12d, 0x20
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI4
        mov esi, 2                          // src list count = 2
        jmp .sc0_luti_mv4_list
    .sc0_luti6_mv4:
        cmp r10d, 1                         // esz must be 0(.b) or 1(.h)
        ja .sme_res
        test r12d, 0x60                     // bits[6:5] must be 00
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI6
        mov esi, 3                          // src list count = 3
    .sc0_luti_mv4_list:
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        cmp esi, 3
        jne .sc0_lmv4_rn
        shr eax, 2                          // LUTI6: Zn = bits[9:7] (0..7)
    .sc0_lmv4_rn:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], sil
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret

    .sc0_luti2_mv:
        // b20_16 in 12..15: b15_14==1/3 -> 2-reg (idx = ((r9d-12)<<1)|(b15_14>>1)); b15_14==2 -> 4-reg (idx = r9d-12)
        test r11d, r11d
        jz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI2
        cmp r11d, 2
        je .sc0_luti2_mv4
        test r12d, 1
        jnz .sme_res
        mov esi, r9d
        and esi, 3
        shl esi, 1
        mov eax, r11d
        shr eax, 1
        or esi, eax
        mov edx, 2
        jmp .sc0_luti_emit_mv
    .sc0_luti2_mv4:
        test r12d, 3
        jnz .sme_res
        mov esi, r9d
        and esi, 3
        mov edx, 4
    .sc0_luti_emit_mv:
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], dl
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], sil
        xor eax, eax
        ret

    .sc0_luti_strided:
        // b20_16 in {26,27} (LUTI4/6) or {28..31} (LUTI2), esz in {0,1}:
        //   b15_14 in {1,3}: strided 2-reg (stride=8, bit3==0)
        //   b15_14 == 2:     strided 4-reg (stride=4, bits[3:2]==00; LUTI4 requires esz==1)
        //   b15_14 == 0:     strided 4-reg LUTI6 (r9d==26, bits[3:2]==00, bits[6:5]==00) / LUTI4 (r9d==27, bits[3:2]==00, bit5==0)
        cmp r10d, 1
        ja .sme_res
        cmp r9d, 26
        jb .sme_res
        test r11d, 1
        jz .sc0_ls_4reg
        test r12d, 8
        jnz .sme_res
        mov ecx, tbl.MN_LUTI4
        cmp r9d, 28
        jb .sc0_ls_idx
        mov ecx, tbl.MN_LUTI2
    .sc0_ls_idx:
        mov word [rbx + t.A64Insn.mnemonic], cx
        mov esi, r9d
        and esi, 3
        cmp r9d, 28
        jae .sc0_ls_i2
        and esi, 1
    .sc0_ls_i2:
        shl esi, 1
        mov eax, r11d
        shr eax, 1
        or esi, eax
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], 2
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_STRIDE
        mov qword [rdi + t.A64Operand.aux], 8
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], sil
        xor eax, eax
        ret
    .sc0_ls_4reg:
        test r12d, 12                       // bits[3:2] must be 00
        jnz .sme_res
        test r11d, r11d
        jz .sc0_ls_4_list
        // b15_14 == 2: strided-4 LUTI2(28..31) / LUTI4(26..27, esz==1)
        cmp r9d, 28
        jae .sc0_ls4_l2
        test r10d, r10d
        jz .sme_res
        mov ecx, tbl.MN_LUTI4
        mov esi, r9d
        and esi, 1
        jmp .sc0_ls4_em
    .sc0_ls4_l2:
        mov ecx, tbl.MN_LUTI2
        mov esi, r9d
        and esi, 3
    .sc0_ls4_em:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_STRIDE
        mov qword [rdi + t.A64Operand.aux], 4
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], sil
        xor eax, eax
        ret
    .sc0_ls_4_list:
        cmp r9d, 26
        je .sc0_ls4_l6
        cmp r9d, 27
        jne .sme_res
        test r10d, r10d                     // strided-4 LUTI4 list: esz==0 (.b) only
        jnz .sme_res
        test r12d, 0x20
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI4
        mov esi, 2
        jmp .sc0_ls4_lm
    .sc0_ls4_l6:
        test r12d, 0x60
        jnz .sme_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI6
        mov esi, 3
    .sc0_ls4_lm:
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_STRIDE
        mov qword [rdi + t.A64Operand.aux], 4
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        cmp esi, 3
        jne .sc0_ls4_rn
        shr eax, 2
    .sc0_ls4_rn:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], sil
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret

    .sc0_luti_1reg:
        // sz==3 (single-reg): b20_16=8 (LUTI6, b15_14==1, esz<=1), 10..11 (LUTI4), 12..15 (LUTI2)
        cmp r9d, 15
        ja .sme_res
        cmp r9d, 8
        je .sc0_luti6_1
        cmp r9d, 10
        jb .sme_res
        mov ecx, tbl.MN_LUTI4
        mov esi, r9d
        and esi, 1
        cmp r9d, 12
        jb .sc0_l1_go
        mov ecx, tbl.MN_LUTI2
        mov esi, r9d
        and esi, 3
    .sc0_l1_go:
        shl esi, 2
        or esi, r11d
        jmp .sc0_l1_emit
    .sc0_luti6_1:
        test r10d, r10d                     // single-reg LUTI6: esz==0 (.b) only
        jnz .sme_res
        cmp r11d, 1
        jne .sme_res
        mov ecx, tbl.MN_LUTI6
        mov esi, t.LANE_NONE
    .sc0_l1_emit:
        mov word [rbx + t.A64Insn.mnemonic], cx
        push rsi
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        lea eax, [r10d + t.ARR_B]
        mov byte [rdi + t.A64Operand.arr], al
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_ZT0
        call _add_op
        pop rsi
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], sil
        xor eax, eax
        ret

    .sme_res:
        mov eax, t.A64_ERR_RESERVED
        ret

    // Helper: split 4-bit tile:off field (eax=0..15, r10d=elem_sz 0..4) -> ecx=tile, edx=off
    _sc0_split_tile_off:
        test r10d, r10d
        jz .ssto_b
        cmp r10d, 1
        je .ssto_h
        cmp r10d, 2
        je .ssto_s
        cmp r10d, 3
        je .ssto_d
        // .q: tile=eax(0..15), off=0
        mov ecx, eax
        xor edx, edx
        ret
    .ssto_b:
        xor ecx, ecx
        mov edx, eax
        ret
    .ssto_h:
        mov ecx, eax
        shr ecx, 3
        mov edx, eax
        and edx, 7
        ret
    .ssto_s:
        mov ecx, eax
        shr ecx, 2
        mov edx, eax
        and edx, 3
        ret
    .ssto_d:
        mov ecx, eax
        shr ecx, 1
        mov edx, eax
        and edx, 1
        ret

    // Helper: split multi-vector tile:off (eax=0..15, r10d=sz 0..3, r11d=nreg 2/4) -> ecx=tile (0x80=invalid), edx=off_start
    _sc0_split_mv_tile_off:
        cmp r11d, 4
        je .ssmv_4
        // nreg == 2:
        test r10d, r10d
        jz .ssmv2_b
        cmp r10d, 1
        je .ssmv2_h
        cmp r10d, 2
        je .ssmv2_s
        // .d: tile = eax & 7, bit3==0, off = 0
        test eax, 8
        jnz .ssmv_inv
        mov ecx, eax
        xor edx, edx
        ret
    .ssmv2_b:
        test eax, 8
        jnz .ssmv_inv
        xor ecx, ecx
        lea edx, [eax * 2]
        ret
    .ssmv2_h:
        test eax, 8
        jnz .ssmv_inv
        mov ecx, eax
        shr ecx, 2
        mov edx, eax
        and edx, 3
        shl edx, 1
        ret
    .ssmv2_s:
        test eax, 8
        jnz .ssmv_inv
        mov ecx, eax
        shr ecx, 1
        mov edx, eax
        and edx, 1
        shl edx, 1
        ret
    .ssmv_4:
        // nreg == 4: .d allows bit2 (tile 0..7, bit3==0, off=0); .b/.h/.s require bits[3:2]==00
        cmp r10d, 3
        je .ssmv4_d
        test eax, 12
        jnz .ssmv_inv
        test r10d, r10d
        jz .ssmv4_b
        cmp r10d, 1
        je .ssmv4_h
        jmp .ssmv4_s
    .ssmv4_d:
        test eax, 8
        jnz .ssmv_inv
        mov ecx, eax
        xor edx, edx
        ret
    .ssmv4_b:
        xor ecx, ecx
        lea edx, [eax * 4]
        ret
    .ssmv4_h:
        mov ecx, eax
        shr ecx, 1
        mov edx, eax
        and edx, 1
        shl edx, 2
        ret
    .ssmv4_s:
        mov ecx, eax
        xor edx, edx
        ret
    .ssmv_inv:
        mov ecx, 0x80
        xor edx, edx
        ret

    // =========================================================================
    // _dec_sme_c1: SME2 / SME2.1 0xC1 (multi-vector ZA indexed/unindexed & Z-to-Z)
    // =========================================================================
    _dec_sme_c1:
        mov dword [rbx + t.A64Insn.feature], 0
        mov dword [rbx + t.A64Insn.feature + 4], t.FEAT_SME2 >> 32
        or word [rbx + t.A64Insn.insn_flags], t.IF_SVE
        test r12d, 0x00200000
        jnz .sc1_b21_1

        // -----------------------------------------------------------------
        // SUB 0 (0xC1 b21 == 0): indexed ZA via tbl_sme2_c1_s0 (2048 x u32)
        // idx = (sz<<9)|(b20<<8)|(b15<<7)|(b12_10<<4)|(b5<<3)|b4_2
        // -----------------------------------------------------------------
        mov eax, r12d
        shr eax, 13
        and eax, 0x600                      // sz << 9
        mov ecx, r12d
        shr ecx, 12
        and ecx, 0x100                      // b20 << 8
        or eax, ecx
        mov ecx, r12d
        shr ecx, 8
        and ecx, 0x80                       // b15 << 7
        or eax, ecx
        mov ecx, r12d
        shr ecx, 6
        and ecx, 0x70                       // b12_10 << 4
        or eax, ecx
        mov ecx, r12d
        shr ecx, 2
        and ecx, 0x0F                       // (b5<<3) | b4_2
        or eax, ecx
        lea rdx, [rel tbl.tbl_sme2_c1_s0]
        mov r8d, dword [rdx + rax * 4]
        test r8d, r8d
        jz .sc1_res
        // Check need_b6 (bit 28)
        test r8d, 0x10000000
        jz .sc1_s0_chkalt
        test r12d, 0x40
        jnz .sc1_res
    .sc1_s0_chkalt:
        mov eax, r8d
        and eax, 0xFFF
        mov r9d, r8d
        shr r9d, 18
        and r9d, 3
        add r9d, t.ARR_B                    // sa = ARR_B..ARR_D
        test r8d, 0x40000000                // b6_alt (bit 30): b6==1 -> smlall->fmlall, fmla->fdot(.b)
        jz .sc1_s0_ok
        test r12d, 0x40
        jz .sc1_s0_ok
        cmp eax, tbl.MN_SMLALL
        je .sc1_s0_alt_fmlall
        mov eax, tbl.MN_FDOT
        mov r9d, t.ARR_B
        jmp .sc1_s0_ok
    .sc1_s0_alt_fmlall:
        mov eax, tbl.MN_FMLALL
    .sc1_s0_ok:
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov esi, r9d                        // save sa in esi
        // Op 0: OP_ZA_SLICE -> za.<da>[w(8+Rv), off/range{, vgx2/4}]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov eax, r8d
        shr eax, 16
        and eax, 3
        add eax, t.ARR_B
        mov byte [rdi + t.A64Operand.arr], al
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov r9d, r8d
        shr r9d, 24
        and r9d, 3                          // rmode (0, 1, 2)
        mov eax, r8d
        shr eax, 18
        and eax, 0x30                       // vgx << 4
        or eax, 4                           // bit 2 = ZA array
        test r9d, r9d
        jz .sc1_s0_norng
        or eax, 8                           // bit 3 = hex range
    .sc1_s0_norng:
        mov byte [rdi + t.A64Operand.mem_flags], al
        mov eax, r8d
        shr eax, 24
        and eax, 0x0C                       // off_hi << 2
        mov edx, r12d
        and edx, 3
        test r8d, 0x20000000                // b1_is_lane: off_lo is only 1 bit!
        jz .sc1_s0_off2
        and edx, 1
    .sc1_s0_off2:
        or eax, edx                         // off_raw
        mov ecx, r9d
        shl eax, cl
        mov qword [rdi + t.A64Operand.imm], rax
        mov eax, 1
        shl eax, cl
        sub eax, 1
        mov qword [rdi + t.A64Operand.aux], rax
        // Op 1: Zn (1/2/4-reg; multi-reg ignores bit 5!)
        mov r9d, esi                        // restore sa
        mov r10d, r8d
        shr r10d, 20
        and r10d, 3                         // zn_nreg (0=1, 1=2, 2=4)
        mov r11d, r12d
        shr r11d, 5
        and r11d, 31                        // Zn
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.arr], r9b
        test r10d, r10d
        jz .sc1_s0_zn1
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        and r11d, 30
        cmp r10d, 1
        je .sc1_s0_zn2
        and r11d, 28
        mov byte [rdi + t.A64Operand.reg_id], r11b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_s0_op2
    .sc1_s0_zn2:
        mov byte [rdi + t.A64Operand.reg_id], r11b
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .sc1_s0_op2
    .sc1_s0_zn1:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_id], r11b
    .sc1_s0_op2:
        // Op 2: z<Zm>.<sa>[<lane>]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov eax, r8d
        shr eax, 12
        and eax, 15
        test r8d, 0x20000000                // b1_is_lane -> lane += (r12d >> 1) & 1
        jz .sc1_s0_lset
        mov ecx, r12d
        shr ecx, 1
        and ecx, 1
        add eax, ecx
    .sc1_s0_lset:
        mov byte [rdi + t.A64Operand.lane], al
        xor eax, eax
        ret

    .sc1_b21_1:
        test r12d, 0x8000
        jnz .sc1_sub2

        // -----------------------------------------------------------------
        // SUB 1 (0xC1 b21 == 1, b15 == 0): unindexed ZA via tbl_sme2_c1_s1 (4096 x u32)
        // idx = (sz<<10)|(b20<<9)|(b16<<8)|(b12_10<<5)|(b5<<4)|(b4_2<<1)|b1
        // -----------------------------------------------------------------
        mov eax, r12d
        shr eax, 12
        and eax, 0xC00                      // sz << 10
        mov ecx, r12d
        shr ecx, 11
        and ecx, 0x200                      // b20 << 9
        or eax, ecx
        mov ecx, r12d
        shr ecx, 8
        and ecx, 0x100                      // b16 << 8
        or eax, ecx
        mov ecx, r12d
        shr ecx, 5
        and ecx, 0xE0                       // b12_10 << 5
        or eax, ecx
        mov ecx, r12d
        shr ecx, 1
        and ecx, 0x1F                       // (b5<<4) | (b4_2<<1) | b1
        or eax, ecx
        lea rdx, [rel tbl.tbl_sme2_c1_s1]
        mov r8d, dword [rdx + rax * 4]
        test r8d, r8d
        jz .sc1_res
        // Validate Zn align4 (zn_mode in {2, 4, 6})
        mov r10d, r8d
        shr r10d, 16
        and r10d, 7                         // zn_mode
        cmp r10d, 2
        je .sc1_s1_chkb6
        cmp r10d, 4
        je .sc1_s1_chkb6
        cmp r10d, 6
        jne .sc1_s1_chkzm
    .sc1_s1_chkb6:
        test r12d, 0x40
        jnz .sc1_res
    .sc1_s1_chkzm:
        mov r11d, r8d
        shr r11d, 19
        and r11d, 7                         // zm_mode
        cmp r11d, 6
        jne .sc1_s1_chkzm0
        // 2-op add/sub: bits[19:17] must be 000 (bit 16 is vgx2/vgx4!)
        test r12d, 0x000E0000
        jnz .sc1_res
        jmp .sc1_s1_chkzmal
    .sc1_s1_chkzm0:
        test r11d, r11d
        jnz .sc1_s1_chkzmal
        // 2-op fadd/fsub/bfadd/bfsub: bit 19 == 0, bit 17 == 0
        test r12d, 0x000A0000
        jnz .sc1_res
    .sc1_s1_chkzmal:
        test r8d, 0x10000000                // zm_al: bit 17 must be 0
        jz .sc1_s1_emit
        test r12d, 0x00020000
        jnz .sc1_res
    .sc1_s1_emit:
        mov eax, r8d
        and eax, 0xFFF
        mov esi, r8d
        shr esi, 12
        and esi, 3
        add esi, t.ARR_B                    // da in esi (may be overridden to ARR_H for 2-op fadd/bfadd!)
        test r11d, r11d
        jnz .sc1_s1_setm
        test r12d, 0x00040000               // 2-op bit 18 == 1 -> .h (sz==2: fadd/fsub .h; sz==3: bfadd/bfsub .h)
        jz .sc1_s1_setm
        mov esi, t.ARR_H
        test r12d, 0x00400000               // bit 22 (sz[0]): 0 -> sz=2 (fadd/fsub), 1 -> sz=3 (bfadd/bfsub)
        jz .sc1_s1_setm
        cmp eax, tbl.MN_FADD
        je .sc1_s1_bfadd
        mov eax, tbl.MN_BFSUB
        jmp .sc1_s1_setm
    .sc1_s1_bfadd:
        mov eax, tbl.MN_BFADD
    .sc1_s1_setm:
        mov word [rbx + t.A64Insn.mnemonic], ax
        // Op 0: OP_ZA_SLICE
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_ZA_SLICE
        mov byte [rdi + t.A64Operand.arr], sil
        mov eax, r12d
        shr eax, 13
        and eax, 3
        mov byte [rdi + t.A64Operand.lane], al
        mov r9d, r8d
        shr r9d, 24
        and r9d, 3                          // rmode
        mov eax, r8d
        shr eax, 18
        and eax, 0x30                       // vgx << 4
        or eax, 4
        test r9d, r9d
        jz .sc1_s1_norng
        or eax, 8
    .sc1_s1_norng:
        mov byte [rdi + t.A64Operand.mem_flags], al
        mov eax, r8d
        shr eax, 25
        and eax, 6                          // off_hi << 1
        mov edx, r12d
        and edx, 1
        or eax, edx
        mov ecx, r9d
        shl eax, cl
        mov qword [rdi + t.A64Operand.imm], rax
        mov eax, 1
        shl eax, cl
        sub eax, 1
        mov qword [rdi + t.A64Operand.aux], rax
        // Op 1: Zn
        mov r9d, r8d
        shr r9d, 14
        and r9d, 3
        add r9d, t.ARR_B                    // sa
        test r11d, r11d
        jnz .sc1_s1_sa_ok
        mov r9d, esi                        // 2-op: sa == da (may be ARR_H)
    .sc1_s1_sa_ok:
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.arr], r9b
        test r10d, r10d
        jz .sc1_s1_zn1
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        cmp r10d, 5
        je .sc1_s1_zn2_al
        cmp r10d, 6
        je .sc1_s1_zn4_al
        mov byte [rdi + t.A64Operand.reg_id], al
        cmp r10d, 2
        jbe .sc1_s1_zn2
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_s1_op2
    .sc1_s1_zn2_al:
        and eax, 30
        mov byte [rdi + t.A64Operand.reg_id], al
    .sc1_s1_zn2:
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .sc1_s1_op2
    .sc1_s1_zn4_al:
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_s1_op2
    .sc1_s1_zn1:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_id], al
    .sc1_s1_op2:
        // Op 2: Zm (if zm_mode in 1..5)
        test r11d, r11d
        jz .sc1_ok
        cmp r11d, 6
        je .sc1_ok
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.arr], r9b
        mov eax, r12d
        shr eax, 16
        and eax, 15
        cmp r11d, 1
        je .sc1_s1_zm1
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        cmp r11d, 3
        jbe .sc1_s1_zm2_mask
        and eax, 12                         // 4-reg: align 4
        jmp .sc1_s1_zm_hi_chk
    .sc1_s1_zm2_mask:
        and eax, 14                         // 2-reg: align 2
    .sc1_s1_zm_hi_chk:
        cmp r11d, 3
        je .sc1_s1_zm_hi
        cmp r11d, 5
        jne .sc1_s1_zm_lo
    .sc1_s1_zm_hi:
        add eax, 16
    .sc1_s1_zm_lo:
        mov byte [rdi + t.A64Operand.reg_id], al
        cmp r11d, 3
        jbe .sc1_s1_zm2
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret
    .sc1_s1_zm2:
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret
    .sc1_s1_zm1:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_id], al
    .sc1_ok:
        xor eax, eax
        ret

    // ---------------------------------------------------------------------
    // SUB 2 (0xC1 b21 == 1, b15 == 1): SME2 multi-vector Z-to-Z
    // Dispatch on bits[14:12]
    // ---------------------------------------------------------------------
    .sc1_sub2:
        mov r8d, r12d
        shr r8d, 22
        and r8d, 3                          // sz (0..3)
        mov eax, r12d
        shr eax, 12
        and eax, 7                          // bits[14:12]
        cmp eax, 1
        jbe .sc1_s2_sel
        cmp eax, 3
        jbe .sc1_s2_23
        cmp eax, 4
        je .sc1_s2_clamp
        cmp eax, 5
        je .sc1_s2_101
        cmp eax, 6
        je .sc1_s2_110
        jmp .sc1_s2_luti6

    // --- 000 / 001: SEL {Zd..}, pn(8..15), {Zn..}, {Zm..} (2-reg b16==0, 4-reg b16==1) ---
    .sc1_s2_sel:
        // Requires bit5==0, bit0==0
        test r12d, 0x21
        jnz .sc1_res
        mov r10d, r12d
        shr r10d, 16
        and r10d, 1                         // is4 (bit 16)
        test r10d, r10d
        jz .sc1_sel_ok
        // 4-reg requires bit17==0, bit6==0, bit1==0
        test r12d, 0x00020042
        jnz .sc1_res
    .sc1_sel_ok:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_SEL
        lea r9d, [r8d + t.ARR_B]            // arr = sz + ARR_B
        // Op 0: { Zd.. }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 30
        test r10d, r10d
        jz .sc1_sel_d2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_sel_pn
    .sc1_sel_d2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 2
    .sc1_sel_pn:
        // Op 1: pn(8 + bits[12:10])
        mov eax, t.RC_PN
        mov ecx, r12d
        shr ecx, 10
        and ecx, 7
        add ecx, 8
        call _add_reg
        // Op 2: { Zn.. }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 30
        test r10d, r10d
        jz .sc1_sel_n2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_sel_m
    .sc1_sel_n2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 2
    .sc1_sel_m:
        // Op 3: { Zm.. }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 30
        test r10d, r10d
        jz .sc1_sel_m2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret
    .sc1_sel_m2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret

    // --- 010 / 011: multi-vec in-place ops via tbl_sme2_c1_s2_23 (2048 x u16) ---
    .sc1_s2_23:
        // idx = (sz<<9)|(b12<<8)|(b11_10<<6)|(b9_5<<1)|b0
        mov eax, r8d
        shl eax, 9
        mov ecx, r12d
        shr ecx, 4
        and ecx, 0x1C0                      // (b12<<8) | (b11_10<<6)
        or eax, ecx
        mov ecx, r12d
        shr ecx, 4
        and ecx, 0x3E                       // b9_5 << 1
        or eax, ecx
        mov ecx, r12d
        and ecx, 1
        or eax, ecx
        lea rdx, [rel tbl.tbl_sme2_c1_s2_23]
        movzx r9d, word [rdx + rax * 2]
        test r9d, r9d
        jz .sc1_res
        mov r10d, r9d
        shr r10d, 14
        and r10d, 1                         // is4 (0=2-reg, 1=4-reg)
        test r10d, r10d
        jz .sc1_23_chk2
        // 4-reg: require bit 1 == 0
        test r12d, 2
        jnz .sc1_res
        test r12d, 0x1000                   // b12: 0=single Zm, 1=multi Zm
        jz .sc1_23_sgl_chk
        test r12d, 0x00030000               // multi-multi 4-reg: Zm align 4
        jnz .sc1_res
        jmp .sc1_23_emit
    .sc1_23_chk2:
        test r12d, 0x1000
        jz .sc1_23_sgl_chk
        test r12d, 0x00010000               // multi-multi 2-reg: Zm align 2
        jnz .sc1_res
        jmp .sc1_23_emit
    .sc1_23_sgl_chk:
        // b12 == 0 (single Zm): bit 20 must be 0
        test r12d, 0x00100000
        jnz .sc1_res
    .sc1_23_emit:
        mov eax, r9d
        and eax, 0xFFF
        mov word [rbx + t.A64Insn.mnemonic], ax
        mov r11d, r9d
        shr r11d, 12
        and r11d, 3
        add r11d, t.ARR_B                   // arr
        mov esi, r12d
        and esi, 30
        test r10d, r10d
        jz .sc1_23_zd2
        and esi, 28
    .sc1_23_zd2:
        // Op 0 & Op 1: { Zd.. }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], r11b
        test r10d, r10d
        jnz .sc1_23_op0_4
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .sc1_23_op1
    .sc1_23_op0_4:
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
    .sc1_23_op1:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.reg_id], sil
        mov byte [rdi + t.A64Operand.arr], r11b
        test r10d, r10d
        jnz .sc1_23_op1_4
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .sc1_23_op2
    .sc1_23_op1_4:
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
    .sc1_23_op2:
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.arr], r11b
        test r12d, 0x1000
        jnz .sc1_23_zm_mv
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov eax, r12d
        shr eax, 16
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        xor eax, eax
        ret
    .sc1_23_zm_mv:
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        test r10d, r10d
        jnz .sc1_23_zm4
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret
    .sc1_23_zm4:
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret

    // --- 100: SCLAMP / UCLAMP / FCLAMP / BFCLAMP ---
    .sc1_s2_clamp:
        mov r10d, r12d
        shr r10d, 11
        and r10d, 1                         // is4 (bit 11)
        test r10d, r10d
        jz .sc1_cl_ok4
        test r12d, 2
        jnz .sc1_res
    .sc1_cl_ok4:
        lea r9d, [r8d + t.ARR_B]            // arr = sz + ARR_B
        test r12d, 0x400                    // bit 10: 0=fp, 1=int
        jnz .sc1_cl_int
        test r12d, 1                        // fp requires bit 0 == 0
        jnz .sc1_res
        test r8d, r8d
        jz .sc1_cl_bf
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_FCLAMP
        jmp .sc1_cl_emit
    .sc1_cl_bf:
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFCLAMP
        mov r9d, t.ARR_H
        jmp .sc1_cl_emit
    .sc1_cl_int:
        mov eax, tbl.MN_SCLAMP
        test r12d, 1
        jz .sc1_cl_setm
        mov eax, tbl.MN_UCLAMP
    .sc1_cl_setm:
        mov word [rbx + t.A64Insn.mnemonic], ax
    .sc1_cl_emit:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 30
        test r10d, r10d
        jz .sc1_cl_d2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_cl_ops
    .sc1_cl_d2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        mov byte [rdi + t.A64Operand.lane], 2
    .sc1_cl_ops:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r9b
        xor eax, eax
        ret

    // --- 101: ZIP / UZP (2-reg) + SQRSHR/UQRSHR/SQRSHRU/SQRSHRN/UQRSHRN/SQRSHRUN ---
    .sc1_s2_101:
        mov r9d, r12d
        shr r9d, 10
        and r9d, 3                          // b11_10
        test r9d, r9d
        jz .sc1_zip_bhsd
        cmp r9d, 1
        jne .sc1_qrshr4
        test r8d, r8d
        jz .sc1_zip_q
        cmp r8d, 3
        je .sc1_qrshr2
        jmp .sc1_res
    .sc1_zip_q:
        mov r10d, t.ARR_Q
        jmp .sc1_zip_go
    .sc1_zip_bhsd:
        lea r10d, [r8d + t.ARR_B]
    .sc1_zip_go:
        mov eax, tbl.MN_ZIP
        test r12d, 1
        jz .sc1_zip_m
        mov eax, tbl.MN_UZP
    .sc1_zip_m:
        mov word [rbx + t.A64Insn.mnemonic], ax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 30
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        mov byte [rdi + t.A64Operand.lane], 2
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        xor eax, eax
        ret

    .sc1_qrshr2:
        // sz==3, b11_10==01: sqrshr/uqrshr/sqrshru z<Zd>.h, { z<Zn>.s, z<Zn+1>.s }, #imm
        test r12d, 0x00100000               // b20==1 -> sqrshru (requires b5==0)
        jnz .sc1_qr2_u
        mov eax, tbl.MN_SQRSHR
        test r12d, 0x20
        jz .sc1_qr2_m
        mov eax, tbl.MN_UQRSHR
        jmp .sc1_qr2_m
    .sc1_qr2_u:
        test r12d, 0x20
        jnz .sc1_res
        mov eax, tbl.MN_SQRSHRU
    .sc1_qr2_m:
        mov word [rbx + t.A64Insn.mnemonic], ax
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 30
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_S
        mov byte [rdi + t.A64Operand.lane], 2
        mov ecx, r12d
        shr ecx, 16
        and ecx, 15
        mov eax, 16
        sub eax, ecx
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    .sc1_qrshr4:
        // b11_10 in {2, 3}, sz in {1, 2, 3}: 4-reg qrshr*
        test r8d, r8d
        jz .sc1_res
        // b6=1, b5=1 is reserved
        mov eax, r12d
        and eax, 0x60
        cmp eax, 0x60
        je .sc1_res
        // Mnemonic: b11_10==2 (round) vs 3 (round-narrow); b6:b5 = 00(s), 01(u), 10(su)
        cmp r9d, 3
        je .sc1_qr4_n
        mov ecx, tbl.MN_SQRSHR
        test eax, 0x20
        jz .sc1_qr4_c1
        mov ecx, tbl.MN_UQRSHR
        jmp .sc1_qr4_setm
    .sc1_qr4_c1:
        test eax, 0x40
        jz .sc1_qr4_setm
        mov ecx, tbl.MN_SQRSHRU
        jmp .sc1_qr4_setm
    .sc1_qr4_n:
        mov ecx, tbl.MN_SQRSHRN
        test eax, 0x20
        jz .sc1_qr4_c2
        mov ecx, tbl.MN_UQRSHRN
        jmp .sc1_qr4_setm
    .sc1_qr4_c2:
        test eax, 0x40
        jz .sc1_qr4_setm
        mov ecx, tbl.MN_SQRSHRUN
    .sc1_qr4_setm:
        mov word [rbx + t.A64Insn.mnemonic], cx
        // sz==1 -> .b, {.s..}, imm = 32 - b20_16; sz==2/3 -> .h, {.d..}, imm = 64 - ((sz&1)<<5 | b20_16)
        cmp r8d, 1
        je .sc1_qr4_s1
        mov r10d, t.ARR_H
        mov r11d, t.ARR_D
        mov ecx, r8d
        and ecx, 1
        shl ecx, 5
        mov eax, r12d
        shr eax, 16
        and eax, 31
        or ecx, eax
        mov esi, 64
        sub esi, ecx
        jmp .sc1_qr4_emit
    .sc1_qr4_s1:
        mov r10d, t.ARR_B
        mov r11d, t.ARR_S
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov esi, 32
        sub esi, eax
    .sc1_qr4_emit:
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r10b
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        mov eax, esi
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret

    // --- 110: multi-vec unary (b11_10==00 via tbl_sme2_c1_s2_u) + FMUL/BFMUL (01/10) ---
    .sc1_s2_110:
        mov r9d, r12d
        shr r9d, 10
        and r9d, 3
        test r9d, r9d
        jz .sc1_s2_unary
        cmp r9d, 3
        je .sc1_res
        // FMUL (sz=1..3) / BFMUL (sz=0): bit 5 == 0, bit 0 == 0
        test r12d, 0x21
        jnz .sc1_res
        mov r10d, r12d
        shr r10d, 16
        and r10d, 1                         // is4 (bit 16)
        test r10d, r10d
        jz .sc1_fm_ok
        // 4-reg: bit 6 == 0, bit 1 == 0; and if b11_10==01 (multi-multi), bit 17 == 0
        test r12d, 0x42
        jnz .sc1_res
        cmp r9d, 1
        jne .sc1_fm_ok
        test r12d, 0x00020000
        jnz .sc1_res
    .sc1_fm_ok:
        mov eax, tbl.MN_FMUL
        lea r11d, [r8d + t.ARR_B]
        test r8d, r8d
        jnz .sc1_fm_m
        mov eax, tbl.MN_BFMUL
        mov r11d, t.ARR_H
    .sc1_fm_m:
        mov word [rbx + t.A64Insn.mnemonic], ax
        // Op 0: { Zd.. }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 30
        test r10d, r10d
        jz .sc1_fm_d2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_fm_n
    .sc1_fm_d2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 2
    .sc1_fm_n:
        // Op 1: { Zn.. }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 30
        test r10d, r10d
        jz .sc1_fm_n2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_fm_m2
    .sc1_fm_n2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], r11b
        mov byte [rdi + t.A64Operand.lane], 2
    .sc1_fm_m2:
        // Op 2: b11_10==01 -> { Zm.. } (Zm = bits[20:16] & ~1 / ~3); b11_10==10 -> z<Zm> (Zm = bits[20:17])
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.arr], r11b
        cmp r9d, 2
        je .sc1_fm_msgl
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov eax, r12d
        shr eax, 16
        and eax, 30
        test r10d, r10d
        jz .sc1_fm_mm2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret
    .sc1_fm_mm2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret
    .sc1_fm_msgl:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov eax, r12d
        shr eax, 17
        and eax, 15
        mov byte [rdi + t.A64Operand.reg_id], al
        xor eax, eax
        ret

    .sc1_s2_unary:
        // tbl_sme2_c1_s2_u (1024 x u32): idx = (sz<<8)|(b20<<7)|(b19_16<<3)|(b5<<2)|b1_0
        mov eax, r8d
        shl eax, 8
        mov ecx, r12d
        shr ecx, 13
        and ecx, 0xF8                       // (b20<<7) | (b19_16<<3)
        or eax, ecx
        mov ecx, r12d
        shr ecx, 3
        and ecx, 4                          // b5 << 2
        or eax, ecx
        mov ecx, r12d
        and ecx, 3
        or eax, ecx
        lea rdx, [rel tbl.tbl_sme2_c1_s2_u]
        mov r9d, dword [rdx + rax * 4]
        test r9d, r9d
        jz .sc1_res
        test r9d, 0x00400000                // need_b6
        jz .sc1_su_ok
        test r12d, 0x40
        jnz .sc1_res
    .sc1_su_ok:
        mov eax, r9d
        and eax, 0xFFF
        // 4-reg narrowing (zn_n==2) sqcvt/uqcvt/sqcvtu with bit 6 == 1 -> sqcvtn/uqcvtn/sqcvtun!
        mov ecx, r9d
        shr ecx, 20
        and ecx, 3
        cmp ecx, 2
        jne .sc1_su_setm
        test r12d, 0x40
        jz .sc1_su_setm
        cmp eax, tbl.MN_SQCVT
        je .sc1_su_sqn
        cmp eax, tbl.MN_UQCVT
        je .sc1_su_uqn
        cmp eax, tbl.MN_SQCVTU
        jne .sc1_su_setm
        mov eax, tbl.MN_SQCVTUN
        jmp .sc1_su_setm
    .sc1_su_sqn:
        mov eax, tbl.MN_SQCVTN
        jmp .sc1_su_setm
    .sc1_su_uqn:
        mov eax, tbl.MN_UQCVTN
    .sc1_su_setm:
        mov word [rbx + t.A64Insn.mnemonic], ax
        // Op 0: Zd (zd_n = bits[19:18]: 0=1-reg, 1=2-reg, 2=4-reg)
        mov r10d, r9d
        shr r10d, 12
        and r10d, 7
        add r10d, t.ARR_B                   // da
        mov r11d, r9d
        shr r11d, 18
        and r11d, 3                         // zd_n
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        and eax, 31
        test r11d, r11d
        jz .sc1_su_d1
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        and eax, 30
        cmp r11d, 1
        je .sc1_su_d2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_su_n
    .sc1_su_d2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 2
        jmp .sc1_su_n
    .sc1_su_d1:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_id], al
    .sc1_su_n:
        // Op 1: Zn (zn_n = bits[21:20]: 0=1-reg, 1=2-reg, 2=4-reg)
        mov r10d, r9d
        shr r10d, 15
        and r10d, 7
        add r10d, t.ARR_B                   // sa
        mov r11d, r9d
        shr r11d, 20
        and r11d, 3                         // zn_n
        call _add_op
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov byte [rdi + t.A64Operand.arr], r10b
        mov eax, r12d
        shr eax, 5
        and eax, 31
        test r11d, r11d
        jz .sc1_su_n1
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        and eax, 30
        cmp r11d, 1
        je .sc1_su_n2
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        xor eax, eax
        ret
    .sc1_su_n2:
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.lane], 2
        xor eax, eax
        ret
    .sc1_su_n1:
        mov byte [rdi + t.A64Operand.kind], t.OP_REG
        mov byte [rdi + t.A64Operand.reg_id], al
        xor eax, eax
        ret

    // --- 111: LUTI6 {Zd..}, {Zn, Zn+1}, {Zm, Zm+1}[sz] ---
    .sc1_s2_luti6:
        cmp r8d, 1
        ja .sc1_res
        test r12d, 0x400                    // bit 10 must be 1
        jz .sc1_res
        test r12d, 0x800                    // bit 11: 0=contiguous (b1_0==00), 1=strided-4 (b3_2==00)
        jnz .sc1_lu_str
        test r12d, 3
        jnz .sc1_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI6
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 28
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_RANGE
        jmp .sc1_lu_ops
    .sc1_lu_str:
        test r12d, 12                       // bits[3:2] must be 00
        jnz .sc1_res
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_LUTI6
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        mov byte [rdi + t.A64Operand.lane], 4
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_STRIDE
        mov qword [rdi + t.A64Operand.aux], 4
    .sc1_lu_ops:
        // Op 1: { z<Zn>.h, z<Zn+1>.h }
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 5
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_H
        mov byte [rdi + t.A64Operand.lane], 2
        // Op 2: { z<Zm>, z<Zm+1> }[sz]
        call _add_op
        mov byte [rdi + t.A64Operand.kind], t.OP_VLIST
        mov byte [rdi + t.A64Operand.reg_class], t.RC_Z
        mov eax, r12d
        shr eax, 16
        and eax, 31
        mov byte [rdi + t.A64Operand.reg_id], al
        mov byte [rdi + t.A64Operand.arr], t.ARR_NONE
        mov byte [rdi + t.A64Operand.lane], 2
        mov word [rdi + t.A64Operand.flags], t.OPF_VLIST_EL
        mov qword [rdi + t.A64Operand.aux], r8
        xor eax, eax
        ret

    .sc1_res:
        mov eax, t.A64_ERR_RESERVED
        ret

    // =========================================================================
    // a64_decode(rdi=A64DecodeCtx*, rsi=A64Insn*) -> eax=status
    // =========================================================================
    a64_decode:
        push rbx
        push r12
        push r13
        push r14

        test rdi, rdi
        jz .ad_badctx
        test rsi, rsi
        jz .ad_badctx

        mov rbx, rsi                        // insn*
        mov r14, rdi                        // ctx* (temp)

        // Zero-initialize A64Insn (256 bytes = 32 qwords)
        xor eax, eax
        mov ecx, 32
        mov rdi, rbx
        rep stosq

        mov byte [rbx + t.A64Insn.cc], t.CC_NONE

        // Validate bytes pointer & avail >= 4
        mov r12, qword [r14 + t.A64DecodeCtx.bytes]
        test r12, r12
        jz .ad_badctx_set
        mov rax, qword [r14 + t.A64DecodeCtx.avail]
        cmp rax, 4
        jb .ad_trunc

        mov r13, qword [r14 + t.A64DecodeCtx.address]
        mov qword [rbx + t.A64Insn.address], r13
        mov r14, qword [r14 + t.A64DecodeCtx.features]

        // Load 32-bit little-endian instruction word
        mov r12d, dword [r12]
        mov dword [rbx + t.A64Insn.raw], r12d
        mov byte [rbx + t.A64Insn.length], 4

        // Top-level dispatch on op0 = bits[28:25]
        mov eax, r12d
        shr eax, 25
        and eax, 15

        test eax, eax
        jz .ad_res                          // 0000: Reserved / UDF
        cmp eax, 2
        je .ad_sve                          // 0010: SVE / SVE2
        cmp eax, 8
        je .ad_dp_imm                       // 1000: DP Imm
        cmp eax, 9
        je .ad_dp_imm                       // 1001: DP Imm
        cmp eax, 10
        je .ad_br_sys                       // 1010: Branches & System
        cmp eax, 11
        je .ad_br_sys                       // 1011: Branches & System
        test eax, 4
        jz .ad_unk                          // 0001, 0011: Unallocated
        test eax, 1
        jz .ad_ldst                         // 0100, 0110, 1100, 1110: Loads & Stores
        test eax, 2
        jz .ad_dp_reg                       // 0101, 1101: DP Register
        jmp .ad_fp_simd                     // 0111, 1111: FP & AdvSIMD

    .ad_res:
        call _dec_res
        jmp .ad_finish
    .ad_sve:
        call _dec_sve
        jmp .ad_finish
    .ad_dp_imm:
        call _dec_dp_imm
        jmp .ad_finish
    .ad_br_sys:
        call _dec_branch_sys
        jmp .ad_finish
    .ad_ldst:
        call _dec_ldst
        jmp .ad_finish
    .ad_dp_reg:
        call _dec_dp_reg
        jmp .ad_finish
    .ad_fp_simd:
        call _dec_fp_simd

    .ad_finish:
        test eax, eax
        jnz .ad_err
        // Check ctx.features filter (0 = allow all)
        test r14, r14
        jz .ad_ok
        mov rcx, qword [rbx + t.A64Insn.feature]
        mov rdx, rcx
        and rdx, r14
        cmp rdx, rcx
        jne .ad_unk
    .ad_ok:
        mov byte [rbx + t.A64Insn.status], t.A64_OK
        xor eax, eax
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    .ad_unk:
        mov eax, t.A64_ERR_UNKNOWN
    .ad_err:
        mov byte [rbx + t.A64Insn.status], al
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    .ad_trunc:
        mov byte [rbx + t.A64Insn.status], t.A64_ERR_TRUNCATED
        mov eax, t.A64_ERR_TRUNCATED
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    .ad_badctx_set:
        mov byte [rbx + t.A64Insn.status], t.A64_ERR_BAD_CTX
    .ad_badctx:
        mov eax, t.A64_ERR_BAD_CTX
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
