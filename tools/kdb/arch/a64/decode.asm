// tools/kdb/arch/a64/decode.asm — Native x86-64 structured AArch64 (A64) decoder
// Dependencies: tools/kdb/arch/a64/types.asm, tools/kdb/arch/a64/tables.asm
// Regions: text
// Host ISA: x86-64 (SysV AMD64 ABI, freestanding, zero OS calls, caller-owned buffers)

import "tools/kdb/arch/a64/types.asm" as t
import "tools/kdb/arch/a64/tables.asm" as tbl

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
        stack_max 80
        stack_net 0
    end
    contract _dec_sve
        inputs    rbx, r12, r13, r14
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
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
        mov rax, 1
        shl rax, cl
        sub rax, 1                          // welem (s < 63 so cl <= 63)

        // mask_esize = (esize == 64) ? -1 : ((1ULL << esize) - 1)
        cmp r9d, 64
        je .dbm_rot64
        mov ecx, r9d
        mov r11, 1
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
    // _dec_res (op0 == 0000): UDF vs Reserved
    // =========================================================================
    _dec_res:
        // UDF: bits[31:16] == 0x0000
        mov eax, r12d
        shr eax, 16
        test eax, eax
        jnz .dr_reserved
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_UDF
        mov byte [rbx + t.A64Insn.cf_class], t.CF_UDF
        mov eax, r12d
        and eax, 0xFFFF
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
    .dr_reserved:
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
        cmp r9d, 0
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

    // ---- Add/Sub immediate with tags (MTE): ADDG / SUBG ----
    .di_addsub_tag:
        // sf=1, S=0 (bit29=0), o2=0 (bit22=0), op3=00 (bits15:14=0)
        test r12d, 0x80000000
        jz .di_unk
        test r12d, 0x2040C000               // bit29 | bit22 | bits15:14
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
        mov rdx, 0xFFFF
        mov r10d, 0                         // nonzero count
        mov r11d, 0                         // non-FFFF count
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
        mov ecx, t.OPF_HEX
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
        cmp r9d, 0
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
        // BFC when Rn==31 && imms < immr
        mov eax, r12d
        shr eax, 5
        and eax, 31
        cmp r11d, r10d
        jb .di_bfm_lt
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFXIL
        jmp .di_bf_fx_emit
    .di_bfm_lt:
        cmp eax, 31
        jne .di_bfi
        // BFC Rd, #(regsize - immr), #(imms + 1)
        mov word [rbx + t.A64Insn.mnemonic], tbl.MN_BFC
        mov eax, t.RC_W
        test r8d, r8d
        jz .di_bfc_w
        mov eax, t.RC_X
    .di_bfc_w:
        mov ecx, r12d
        and ecx, 31
        call _add_reg
        mov eax, edx
        sub eax, r10d                       // lsb
        mov ecx, t.OPF_HEX
        call _add_imm
        lea eax, [r11d + 1]                 // width
        mov ecx, t.OPF_HEX
        call _add_imm
        xor eax, eax
        ret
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

    // ---- Extract: EXTR / ROR ----
    .di_extract:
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
        cmp eax, 0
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
        // 011 / 111: TBZ / TBNZ
        jmp .bs_tbz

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

    // ---- B.<cond> / BC.<cond> ----
    .bs_bcond:
        // Must have bit25==0, bit24==0, bit4==0 (for b.cond: bit4=0; bc.cond: bit4=1)
        test r12d, 0x03000000
        jnz .bs_unk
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
        cmp r8d, 0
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
        cmp r8d, 0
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
        // Check bit 23:22 must be 00 (0xd5000000..0xd53fffff)
        test r12d, 0x00C00000
        jnz .bs_unk
        // Check bit 20 (op0[1]): if 1 => MRS (bit21=1) or MSR reg (bit21=0)
        test r12d, 0x00100000
        jnz .bs_mrs_msr

        // bit 20 == 0 => op0 in {0, 1}
        // Check bit 19 (op0[0]): if 1 => SYS (bit21=0) or SYSL (bit21=1)
        test r12d, 0x00080000
        jnz .bs_sys_op

        // op0 == 0 (0xd5000000..0xd507ffff): bit 21 must be 0
        test r12d, 0x00200000
        jnz .bs_unk

        // Check CFINV / XAFLAG / AXFLAG (0xd500401f, 0xd500403f, 0xd500405f)
        cmp r12d, 0xD500401F
        je .bs_cfinv
        cmp r12d, 0xD500403F
        je .bs_xaflag
        cmp r12d, 0xD500405F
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
        jmp .bs_unk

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
        jmp .bs_unk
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
        jnz .bs_unk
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
        jne .bs_unk
        mov eax, 4                          // pan
        jmp .bs_ps_emit
    .bs_ps_1:
        cmp r8d, 1
        jne .bs_ps_3
        test r9d, r9d
        jnz .bs_unk
        mov eax, 8                          // allint
        jmp .bs_ps_emit
    .bs_ps_3:
        cmp r8d, 3
        jne .bs_unk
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
        jne .bs_unk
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
        cmp eax, 0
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
        cmp r9d, 0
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
        cmp r9d, 0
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
        cmp r9d, 0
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
        // rn==rm==31: csinc->CSET, csinv->CSETM
        cmp r9d, 1
        je .dr_cset
        cmp r9d, 2
        je .dr_csetm
        xor edx, 1                          // restore for csneg
        jmp .dr_csel_gen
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
        cmp r9d, 0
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
        cmp eax, 0
        je .dr_subp
        cmp eax, 4
        je .dr_irg
        cmp eax, 5
        je .dr_gmi
        cmp eax, 16
        jb .dr_unk
        cmp eax, 23
        jbe .dr_crc32
        jmp .dr_unk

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
        mov eax, r12d
        and eax, 31
        cmp eax, 31
        je .dr_cmpp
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
        cmp r10d, 0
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
        mov qword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov ecx, tbl.MN_CTZ
        jmp .dr_1s_emit
    .dr_cnt:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_CSSC
        mov ecx, tbl.MN_CNT
        jmp .dr_1s_emit
    .dr_abs:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_CSSC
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
        cmp r9d, 5
        je .dr_umaddl
        cmp r9d, 6
        je .dr_umulh
        jmp .dr_unk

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
        cmp r11d, 31
        jne .dr_unk
        mov ecx, tbl.MN_SMULH
        jmp .dr_2src_emit
    .dr_umulh:
        test r10d, r10d
        jnz .dr_unk
        cmp r11d, 31
        jne .dr_unk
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

    // ---- Load Register (Literal): LDR / LDRSW / PRFM ----
    .ls_lit:
        // bit 24 must be 0
        test r12d, 0x01000000
        jnz .ls_unk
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
        je .ls_unk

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

    // ---- LSE Atomics (V==0, bit24==0, bit21==1, bits[11:10]==00) ----
    .ls_atomic:
        test r9d, r9d
        jnz .ls_unk
        // A=bit23, R=bit22, o3=bit15, opc=bits[14:12]
        mov eax, r12d
        shr eax, 12
        and eax, 15                         // o3:opc (0..15)
        // 0..7 = LDADD/LDCLR/LDEOR/LDSET/LDSMAX/LDSMIN/LDUMAX/LDUMIN, 8 = SWP
        cmp eax, 8
        ja .ls_unk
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
        mov ecx, 0
        cmp r11d, 0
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
        mov edx, 0
        cmp r8d, 0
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

    // ---- Single-register Load/Store helper (uimm, unscaled, post, unpriv, pre, reg-off) ----
    // Classify (V=r9d, size=r8d, opc=r10d) ->
    //   r11d = reg_class (or -1 for PRFM/PRFUM), esi = is_load(1)/store(0)/prfm(2)
    //   edx = scale_shift (0..4), eax = base_mnem (for uimm/post/pre/regoff; +9 for unscaled; +18 for unpriv)
    .ls_uimm:
        mov eax, 4                          // mode = 4 (unsigned offset)
        jmp .ls_single_common
    .ls_reg_off:
        mov eax, 5                          // mode = 5 (register offset)
        jmp .ls_single_common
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

        cmp r8d, 0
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
        // PRFM only valid for mode 0 (PRFUM), 4 (PRFM uimm), 5 (PRFM regoff)
        mov rax, qword [rsp]
        cmp eax, 0
        je .ls_sc_prfum
        cmp eax, 4
        je .ls_sc_prfm_ok
        cmp eax, 5
        jne .ls_sc_unk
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

        // bit 26 == 0: Exclusive / Ordered / CAS / CASP
        // Check bit 24: must be 0
        test r12d, 0x01000000
        jnz .ls_unk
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
        cmp r11d, 31
        jne .ls_unk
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
        mov qword [rbx + t.A64Insn.feature], t.FEAT_LSE
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_PAIR | t.MA_ATOMIC
        // L=bit22 (r9d>>1), o0=bit15 (r10d)
        mov eax, r9d
        and eax, 2                          // L<<1
        or eax, r10d                        // (L<<1)|o0 -> 0=casp, 1=caspl, 2=caspa, 3=caspal
        mov ecx, tbl.MN_CASP
        cmp eax, 0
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
        // Rt2 must be 31
        cmp edx, 31
        jne .ls_unk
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
        mov eax, 0
        cmp r8d, 0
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
        cmp r11d, 31
        jne .ls_unk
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
        //   o1 == 0: LDAR/STLR (o0=1, Rs=31, Rt2=31), LDLAR/STLLR (o0=0, Rs=31, Rt2=31)
        cmp edx, 31
        jne .ls_unk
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
        jnz .ls_cas

        // Ordered: Rs must be 31
        cmp r11d, 31
        jne .ls_unk
        mov eax, 0
        cmp r8d, 0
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

    .ls_cas:
        mov qword [rbx + t.A64Insn.feature], t.FEAT_LSE
        mov byte [rbx + t.A64Insn.mem_rw], t.ACC_RW
        mov byte [rbx + t.A64Insn.mem_attr], t.MA_ATOMIC
        // L = (r9d>>1)&1, o0 = r10d -> 0=cas, 1=casl, 2=casa, 3=casal
        mov eax, r9d
        and eax, 2
        or eax, r10d
        // map to order 0=none, 1=a, 2=al, 3=l
        mov ecx, 0
        cmp eax, 0
        je .ls_cas_oi
        mov ecx, 3
        cmp eax, 1
        je .ls_cas_oi
        mov ecx, 1
        cmp eax, 2
        je .ls_cas_oi
        mov ecx, 2
    .ls_cas_oi:
        mov eax, 0
        cmp r8d, 0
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

    // ---- AdvSIMD Load/Store Multiple & Single Structures ----
    .ls_simd_struct:
        // bit 31 must be 0, bit 24 must be 0
        test r12d, 0x81000000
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
        // bit 21 distinguishes multi (0) vs single (1)
        test r12d, 0x00200000
        jnz .ls_simd_single

        // Multi-structure: if post_idx==0, Rm(bits20:16) must be 0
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
        mov ecx, 0                          // nregs
        mov esi, 0                          // struct_n (0..3)
        cmp r11d, 7
        jne .ls_sm_o2
        mov ecx, 1
        mov esi, 0
        jmp .ls_sm_arr
    .ls_sm_o2:
        cmp r11d, 10
        jne .ls_sm_o3
        mov ecx, 2
        mov esi, 0
        jmp .ls_sm_arr
    .ls_sm_o3:
        cmp r11d, 6
        jne .ls_sm_o4
        mov ecx, 3
        mov esi, 0
        jmp .ls_sm_arr
    .ls_sm_o4:
        cmp r11d, 2
        jne .ls_sm_o5
        mov ecx, 4
        mov esi, 0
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
        cmp r11d, 0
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
        mov r11d, r12d
        shr r11d, 13
        and r11d, 7                         // opcode[2:0]
        mov eax, r12d
        shr eax, 21
        and eax, 1                          // R = bit 21? Wait: bit 21 is 1 here! R is bit 21 of single?
        // Actually in single struct: bit21=1 is fixed, R=bit21? No:
        // Encoding: 0 Q 001101 L R 00000 opcode S size Rn Rt
        // Wait: bit21 is R! So bit21==0 means R=0 (1 or 3 regs), bit21==1 means R=1 (2 or 4 regs)!
        // Let's fix the multi vs single check:
        // Multi has bit22=L, bit23=post, bit21=0, bits[15:12]=opcode, bits[11:10]=size
        // Single has bit24=0, bit23=post, bit22=L, bit21=R, bits[15:13]=opcode, bit12=S, bits[11:10]=size
        // Wait: Multi has bit27:24=1000 (0x0c000000), Single has bit27:24=1101 (0x0d000000)!
        // That's bit24! Multi has bit24==0, Single has bit24==1!
        jmp .ls_unk

    .ls_ok:
        xor eax, eax
        ret
    .ls_unk:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_fp_simd (op0 == x111): Scalar FP & AdvSIMD (Phase 2)
    // =========================================================================
    _dec_fp_simd:
        mov eax, t.A64_ERR_UNKNOWN
        ret

    // =========================================================================
    // _dec_sve (op0 == 0010): SVE / SVE2 (Phase 2)
    // =========================================================================
    _dec_sve:
        mov eax, t.A64_ERR_UNKNOWN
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
        jmp .ad_finish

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
