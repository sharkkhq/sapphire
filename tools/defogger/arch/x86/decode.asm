// tools/defogger/arch/x86/decode.asm — Native x86-64 structured x86 (16/32/64-bit) decoder
// Dependencies: tools/defogger/arch/x86/types.asm, tools/defogger/arch/x86/tables.asm
// Regions: text
// Host ISA: x86-64 (SysV AMD64 ABI, freestanding, zero OS calls, caller-owned buffers)

import "tools/defogger/arch/x86/types.asm" as t
import "tools/defogger/arch/x86/tables.asm" as tbl

if_arch x86
    bits 64
end

if_arch x86_64
    contract x86_decode
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract _dec_mk_desc
        inputs    rax, rcx, rdx, r8, r9, r10
        outputs   rbx
        clobbers  rax, rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_read_u8
        inputs    r12, r13, r14
        outputs   rax, rdx, r14
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_read_u16
        inputs    r12, r13, r14
        outputs   rax, rdx, r14
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_read_u32
        inputs    r12, r13, r14
        outputs   rax, rdx, r14
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_read_u64
        inputs    r12, r13, r14
        outputs   rax, rdx, r14
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_read_imm8_op
        inputs    rdi, r12, r13, r14
        outputs   rdx, r14
        clobbers  rax, flags
        stack_max 8
        stack_net 0
    end
    contract _dec_read_imm8_sext_op
        inputs    rdi, r12, r13, r14, r15
        outputs   rdx, r14
        clobbers  rax, flags
        stack_max 8
        stack_net 0
    end
    contract _dec_read_immz_op
        inputs    rdi, r12, r13, r14, r15
        outputs   rdx, r14
        clobbers  rax, flags
        stack_max 8
        stack_net 0
    end
    contract _dec_read_moffs_op
        inputs    rdi, rcx, r12, r13, r14, r15
        outputs   rdx, r14
        clobbers  rax, r8, flags
        stack_max 8
        stack_net 0
    end
    contract _dec_set_gp_reg
        inputs    rdi, rax, rcx, r15
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _dec_set_opreg
        inputs    rdi, rcx, r15
        outputs   rdi
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_set_modrm_gp_reg
        inputs    rdi, rcx, r15
        outputs   rdi
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_set_modrm_vec_reg
        inputs    rdi, rsi, rcx, r15
        outputs   rdi
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_set_vvvv_vec_reg
        inputs    rdi, rsi, rcx, r15
        outputs   rdi
        clobbers  rax
        stack_max 0
        stack_net 0
    end
    contract _dec_set_modrm_mm_reg
        inputs    rdi, r15
        outputs   rdi
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_set_modrm_k_reg
        inputs    rdi, r15
        outputs   rdi
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_set_k_reg
        inputs    rdi, rax
        outputs   rdi
        clobbers  rax
        stack_max 0
        stack_net 0
    end
    contract _dec_set_st_reg
        inputs    rdi, rax
        outputs   rdi
        clobbers  rax
        stack_max 0
        stack_net 0
    end
    contract _dec_get_vec_shape
        inputs    rbx, r15
        outputs   rsi, rcx
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract _dec_decode_modrm_rm
        inputs    rbx, rdi, rcx, rsi, rbp, r12, r13, r14, r15
        outputs   rdx, r14
        clobbers  rax, r8, r9, r10, r11, flags
        stack_max 24
        stack_net 0
    end
    contract _dec_special
        inputs    rbx, rbp, r12, r13, r14, r15
        outputs   rbx, rdx, r14
        clobbers  rax, rcx, r8..r11, flags
        stack_max 24
        stack_net 0
    end
    contract _dec_x87
        inputs    rbx, rbp, r12, r13, r14, r15
        outputs   rbx, rdx, r14
        clobbers  rax, rcx, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract _dec_operands
        inputs    rbx, rbp, r12, r13, r14, r15
        outputs   rdx, r14
        clobbers  rax, rcx, rdi, rsi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
end

region text
if_arch x86_64
    align 16

    // =========================================================================
    // x86_decode — Decode one x86 (16/32/64-bit) instruction into X86Insn
    //   Convention : Single value (rax = status: X86_OK or X86_ERR_*)
    //   Inputs     : rdi = X86DecodeCtx*, rsi = X86Insn*
    //   Outputs    : rax = status (also stored in insn.status)
    //   Clobbers   : rax, rcx, rdx, rsi, rdi, r8..r11, flags
    //   Stack      : <= 128 bytes (balanced)
    //   Memory     : reads ctx and [ctx.bytes, ctx.bytes + min(ctx.avail, 15)); writes [rsi, rsi+192)
    // =========================================================================
    // Local stack frame layout (relative to rsp, 48 bytes allocated after 6 callee-saved pushes):
    //   [rsp +  0] = last_rep (u8: 0=none, 2=F3, 3=F2)
    //   [rsp +  1] = tmp_vsib (u8: 0 or MEM_VSIB_*)
    //   [rsp +  2] = tmp_modrm_read (u8: 0 or 1)
    //   [rsp +  3] = tmp_rm_sz (u8)
    //   [rsp +  8] = saved_ctx (u64)
    //   [rsp + 16] = tmp_disp_op_idx (u8)
    //   [rsp + 24] = scratch0 (u64)
    //   [rsp + 32] = scratch1 (u64)
    //
    // Register conventions inside x86_decode:
    //   r12 = ctx.bytes (u8*)
    //   r13 = ctx.avail (u64)
    //   r14 = pos (u64, bytes consumed so far)
    //   r15 = insn (X86Insn*)
    //   rbx = current OpDesc (u64)
    //   rbp = mode (u64: 16, 32, or 64)
    x86_decode:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48

        // Validate pointers
        test rdi, rdi
        jz .bad_ctx_null
        test rsi, rsi
        jz .bad_ctx_null

        mov r15, rsi
        mov qword [rsp + 8], rdi

        // Zero-initialize X86Insn (192 bytes = 24 qwords)
        xor eax, eax
        mov ecx, 24
        mov rdx, r15
    .zero_lp:
        mov qword [rdx], rax
        add rdx, 8
        sub ecx, 1
        jnz .zero_lp
        mov byte [r15 + t.X86Insn.cc], 0xFF

        // Load and validate context
        mov r12, qword [rdi + t.X86DecodeCtx.bytes]
        mov r13, qword [rdi + t.X86DecodeCtx.avail]
        mov rax, qword [rdi + t.X86DecodeCtx.address]
        mov qword [r15 + t.X86Insn.address], rax
        movzx ebp, byte [rdi + t.X86DecodeCtx.mode]
        mov byte [r15 + t.X86Insn.mode], bpl

        cmp ebp, 64
        je .mode_ok
        cmp ebp, 32
        je .mode_ok
        cmp ebp, 16
        je .mode_ok
        jmp .err_bad_ctx
    .mode_ok:
        test r13, r13
        jz .err_truncated
        test r12, r12
        jz .err_bad_ctx

        xor r14d, r14d              // pos = 0
        mov qword [rsp + 0], 0      // last_rep=0, tmp_vsib=0, tmp_modrm_read=0

        // =====================================================================
        // 1. Legacy Prefix & REX Loop
        // =====================================================================
    .pfx_loop:
        cmp r14, 15
        jae .err_invalid
        cmp r14, r13
        jae .err_truncated
        movzx eax, byte [r12 + r14]

        // Check legacy prefix bytes
        cmp al, 0xF0
        je .pfx_lock
        cmp al, 0xF2
        je .pfx_f2
        cmp al, 0xF3
        je .pfx_f3
        cmp al, 0x66
        je .pfx_66
        cmp al, 0x67
        je .pfx_67
        cmp al, 0x26
        je .pfx_es
        cmp al, 0x2E
        je .pfx_cs
        cmp al, 0x36
        je .pfx_ss
        cmp al, 0x3E
        je .pfx_ds
        cmp al, 0x64
        je .pfx_fs
        cmp al, 0x65
        je .pfx_gs

        // REX prefix (0x40..0x4F) in 64-bit mode only
        cmp ebp, 64
        jne .pfx_done
        mov ecx, eax
        and ecx, 0xF0
        cmp ecx, 0x40
        jne .pfx_done

        // Record REX (if another legacy prefix follows, it will clear PFX_REX)
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX
        mov byte [r15 + t.X86Insn.rex], al
        add r14, 1
        jmp .pfx_loop

    .pfx_lock:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_LOCK
        jmp .pfx_clr_rex
    .pfx_f2:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REPNE
        mov byte [rsp + 0], 3
        jmp .pfx_clr_rex
    .pfx_f3:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REP
        mov byte [rsp + 0], 2
        jmp .pfx_clr_rex
    .pfx_66:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_OSIZE
        jmp .pfx_clr_rex
    .pfx_67:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_ASIZE
        jmp .pfx_clr_rex
    .pfx_es:
        mov byte [r15 + t.X86Insn.seg_override], t.SEG_ES
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SEG
        jmp .pfx_clr_rex
    .pfx_cs:
        mov byte [r15 + t.X86Insn.seg_override], t.SEG_CS
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SEG
        jmp .pfx_clr_rex
    .pfx_ss:
        mov byte [r15 + t.X86Insn.seg_override], t.SEG_SS
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SEG
        jmp .pfx_clr_rex
    .pfx_ds:
        mov byte [r15 + t.X86Insn.seg_override], t.SEG_DS
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SEG
        jmp .pfx_clr_rex
    .pfx_fs:
        mov byte [r15 + t.X86Insn.seg_override], t.SEG_FS
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SEG
        jmp .pfx_clr_rex
    .pfx_gs:
        mov byte [r15 + t.X86Insn.seg_override], t.SEG_GS
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SEG
    .pfx_clr_rex:
        // Any legacy prefix after a REX invalidates the earlier REX
        and dword [r15 + t.X86Insn.prefixes], 0xFFFFFFDF
        mov byte [r15 + t.X86Insn.rex], 0
        add r14, 1
        jmp .pfx_loop

    .pfx_done:
        // Unpack active REX bits into PFX_REX_W/R/X/B and vex_w
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_REX
        jz .no_rex_unpack
        movzx ecx, byte [r15 + t.X86Insn.rex]
        test cl, 8
        jz .rx_nrw
        or edx, t.PFX_REX_W
        mov byte [r15 + t.X86Insn.vex_w], 1
    .rx_nrw:
        test cl, 4
        jz .rx_nrr
        or edx, t.PFX_REX_R
    .rx_nrr:
        test cl, 2
        jz .rx_nrx
        or edx, t.PFX_REX_X
    .rx_nrx:
        test cl, 1
        jz .rx_nrb
        or edx, t.PFX_REX_B
    .rx_nrb:
        mov dword [r15 + t.X86Insn.prefixes], edx
    .no_rex_unpack:

        // Compute legacy mandatory prefix pp: F3/F2 takes priority over 66
        movzx ecx, byte [rsp + 0]   // last_rep (0, 2=F3, 3=F2)
        test ecx, ecx
        jnz .pp_set
        test edx, t.PFX_OSIZE
        jz .pp_set
        mov ecx, 1
    .pp_set:
        mov byte [r15 + t.X86Insn.vex_pp], cl

        // Compute default osize and asize
        cmp ebp, 64
        je .sz_64
        cmp ebp, 32
        je .sz_32
        // 16-bit mode
        mov ecx, 2
        test edx, t.PFX_OSIZE
        jz .sz16_no66
        mov ecx, 4
    .sz16_no66:
        mov byte [r15 + t.X86Insn.osize], cl
        mov ecx, 2
        test edx, t.PFX_ASIZE
        jz .sz16_no67
        mov ecx, 4
    .sz16_no67:
        mov byte [r15 + t.X86Insn.asize], cl
        jmp .check_vex

    .sz_32:
        mov ecx, 4
        test edx, t.PFX_OSIZE
        jz .sz32_no66
        mov ecx, 2
    .sz32_no66:
        mov byte [r15 + t.X86Insn.osize], cl
        mov ecx, 4
        test edx, t.PFX_ASIZE
        jz .sz32_no67
        mov ecx, 2
    .sz32_no67:
        mov byte [r15 + t.X86Insn.asize], cl
        jmp .check_vex

    .sz_64:
        mov ecx, 4
        test edx, t.PFX_REX_W
        jnz .sz64_w
        test edx, t.PFX_OSIZE
        jz .sz64_oset
        mov ecx, 2
        jmp .sz64_oset
    .sz64_w:
        mov ecx, 8
    .sz64_oset:
        mov byte [r15 + t.X86Insn.osize], cl
        mov ecx, 8
        test edx, t.PFX_ASIZE
        jz .sz64_aset
        mov ecx, 4
    .sz64_aset:
        mov byte [r15 + t.X86Insn.asize], cl

        // =====================================================================
        // 2. Check VEX2 (C5), VEX3 (C4), EVEX (62), or Legacy Opcode Escape
        // =====================================================================
    .check_vex:
        // eax still holds byte at [r12 + r14]
        cmp al, 0xC5
        je .try_vex2
        cmp al, 0xC4
        je .try_vex3
        cmp al, 0x62
        je .try_evex
        cmp al, 0xD5
        je .try_rex2
        cmp al, 0x8F
        je .try_xop
        jmp .legacy_op

    // ---- AMD XOP Prefix (0x8F RXB.mmmmm W.vvvv.L.pp) for maps 8, 9, A (incl. TBM/LWP) ----
    .try_xop:
        // Peek byte 1: if (b1 & 0x38) == 0 -> legacy 8F /0 (POP r/m)
        lea rcx, [r14 + 1]
        cmp rcx, 15
        jae .legacy_op
        cmp rcx, r13
        jae .legacy_op
        movzx ecx, byte [r12 + rcx]
        test ecx, 0x38
        jz .legacy_op
        // In 16/32-bit mode, XOP requires b1[7:6] == 11 (R=1, X=1)
        cmp ebp, 64
        je .do_xop
        mov eax, ecx
        and eax, 0xC0
        cmp eax, 0xC0
        jne .legacy_op
    .do_xop:
        xor ebx, ebx
        // XOP cannot combine with LOCK/66/F2/F3/REX
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_LOCK | t.PFX_REP | t.PFX_REPNE | t.PFX_OSIZE | t.PFX_REX
        jnz .err_invalid
        add r14, 1                  // consume 0x8F
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r8d, eax                // b1 = ~R ~X ~B mmmmm
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r9d, eax                // b2 = W ~vvvv L pp
        // Decode RXB / W / vvvv / L / pp
        or dword [r15 + t.X86Insn.prefixes], t.PFX_XOP
        cmp ebp, 64
        jne .xop_no_rxb
        test r8d, 0x80
        jnz .xop_nr
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
    .xop_nr:
        test r8d, 0x40
        jnz .xop_nx
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_X
    .xop_nx:
        test r8d, 0x20
        jnz .xop_no_rxb
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_B
    .xop_no_rxb:
        mov ecx, r9d
        shr ecx, 7
        and ecx, 1
        mov byte [r15 + t.X86Insn.vex_w], cl
        test ecx, ecx
        jz .xop_nw
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
    .xop_nw:
        mov ecx, r9d
        shr ecx, 3
        not ecx
        and ecx, 15
        cmp ebp, 64
        je .xop_v_ok
        and ecx, 7
    .xop_v_ok:
        mov byte [r15 + t.X86Insn.vex_vvvv], cl
        mov ecx, r9d
        shr ecx, 2
        and ecx, 1
        mov byte [r15 + t.X86Insn.vex_l], cl
        mov ecx, r9d
        and ecx, 3
        mov byte [r15 + t.X86Insn.vex_pp], cl
        // All XOP/TBM/LWP ops require pp == 0
        test ecx, ecx
        jnz .err_unknown
        // Read opcode byte
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.opcode], al
        mov r10d, eax               // r10d = opcode
        mov ecx, r8d
        and ecx, 0x1F               // map: 8, 9, or 10 (0x0A)
        cmp ecx, 8
        je .xop_map8
        cmp ecx, 9
        je .xop_map9
        cmp ecx, 10
        je .xop_mapA
        jmp .err_unknown

    // -- XOP Map 8: 4-op MAC/CMOV/PERM, VPROTx imm8, VPCOMx imm8 --
    .xop_map8:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_XOP_M8
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_XOP
        // 4-op vec: A2(vpcmov, L=0/1), A3(vpperm, L=0)
        cmp r10d, 0xA2
        je .xop8_vpcmov
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        cmp r10d, 0xA3
        je .xop8_vpperm
        // 4-op MAC (W=0): 85,86,8E,95,96,9E,A6,B6
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .err_unknown
        mov eax, tbl.MN_VPMACSSWW
        cmp r10d, 0x85
        je .xop_vec4
        mov eax, tbl.MN_VPMACSSWD
        cmp r10d, 0x86
        je .xop_vec4
        mov eax, tbl.MN_VPMACSSDD
        cmp r10d, 0x8E
        je .xop_vec4
        mov eax, tbl.MN_VPMACSWW
        cmp r10d, 0x95
        je .xop_vec4
        mov eax, tbl.MN_VPMACSWD
        cmp r10d, 0x96
        je .xop_vec4
        mov eax, tbl.MN_VPMACSDD
        cmp r10d, 0x9E
        je .xop_vec4
        mov eax, tbl.MN_VPMADCSSWD
        cmp r10d, 0xA6
        je .xop_vec4
        mov eax, tbl.MN_VPMADCSWD
        cmp r10d, 0xB6
        je .xop_vec4
        // VPROTx imm8 (C0..C3): 2-op vec + imm8
        cmp r10d, 0xC0
        jb .err_unknown
        cmp r10d, 0xC3
        jbe .xop8_vprot_i8
        // VPCOMx (CC..CF) & VPCOMUx (EC..EF): 3-op vec + imm8
        cmp r10d, 0xCC
        jb .err_unknown
        cmp r10d, 0xCF
        jbe .xop8_vpcom
        cmp r10d, 0xEC
        jb .err_unknown
        cmp r10d, 0xEF
        jbe .xop8_vpcomu
        jmp .err_unknown
    .xop8_vpcmov:
        mov eax, tbl.MN_VPCMOV
        jmp .xop_vec4
    .xop8_vpperm:
        mov eax, tbl.MN_VPPERM
        jmp .xop_vec4
    .xop8_vprot_i8:
        lea eax, [r10d - 0xC0 + tbl.MN_VPROTB]
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        jmp .finish_ok
    .xop8_vpcom:
        lea eax, [r10d - 0xCC + tbl.MN_VPCOMB]
        jmp .ext_ev_vec3_i8
    .xop8_vpcomu:
        lea eax, [r10d - 0xEC + tbl.MN_VPCOMUB]
        jmp .ext_ev_vec3_i8

    // Shared 4-op vector decoder (XOP map 8 & FMA4 map 3):
    // op0=reg, op1=vvvv, W=0 ? (op2=rm, op3=imm8[7:4]) : (op2=imm8[7:4], op3=rm)
    .xop_vec4:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 4
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .xv4_w1
        // W=0: op2=rm, op3=imm4
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r8d, eax                // save raw imm8
        shr eax, 4
        cmp ebp, 64
        je .xv4_r0_ok
        and eax, 7
    .xv4_r0_ok:
        add rdi, t.X86Operand.SIZE
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        and r8d, 3
        mov qword [rdi + t.X86Operand.imm_or_disp], r8
        jmp .finish_ok
    .xv4_w1:
        // W=1: op2=imm4, op3=rm
        lea rdi, [r15 + t.X86Insn.operands + 96]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r8d, eax
        shr eax, 4
        cmp ebp, 64
        je .xv4_r1_ok
        and eax, 7
    .xv4_r1_ok:
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        and r8d, 3
        mov qword [r15 + t.X86Insn.operands + 96 + t.X86Operand.imm_or_disp], r8
        jmp .finish_ok

    // -- XOP Map 9: TBM (01/02), LWP (12), VFRCZ (80..83), VPROT/VPSHL/VPSHA (90..9B), VPHADD/SUB (C1..E3) --
    .xop_map9:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_XOP_M9
        cmp r10d, 0x01
        je .xop9_tbm01
        cmp r10d, 0x02
        je .xop9_tbm02
        cmp r10d, 0x12
        je .xop9_lwp12
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_XOP
        // VFRCZps/pd/ss/sd (80..83, W=0)
        cmp r10d, 0x80
        jb .err_unknown
        cmp r10d, 0x83
        jbe .xop9_vfrcz
        // All remaining map 9 vector ops require L=0
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        // 90..9B: VPROTx (90..93), VPSHLx (94..97), VPSHAx (98..9B)
        cmp r10d, 0x90
        jb .err_unknown
        cmp r10d, 0x9B
        jbe .xop9_rotsh
        // W=0 required for VPHADD/VPHSUB
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .err_unknown
        mov eax, tbl.MN_VPHADDBW
        cmp r10d, 0xC1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDBD
        cmp r10d, 0xC2
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDBQ
        cmp r10d, 0xC3
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDWD
        cmp r10d, 0xC6
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDWQ
        cmp r10d, 0xC7
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDDQ
        cmp r10d, 0xCB
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDUBW
        cmp r10d, 0xD1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDUBD
        cmp r10d, 0xD2
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDUBQ
        cmp r10d, 0xD3
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDUWD
        cmp r10d, 0xD6
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDUWQ
        cmp r10d, 0xD7
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHADDUDQ
        cmp r10d, 0xDB
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHSUBBW
        cmp r10d, 0xE1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHSUBWD
        cmp r10d, 0xE2
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VPHSUBDQ
        cmp r10d, 0xE3
        je .ext_ev_vec2_ax
        jmp .err_unknown

    .xop9_vfrcz:
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .err_unknown
        lea eax, [r10d - 0x80 + tbl.MN_VFRCZPS]
        cmp r10d, 0x82
        jb .ext_ev_vec2_ax
        // Scalar vfrczss (82, m32) / vfrczsd (83, m64), L=0
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 4
        cmp r10d, 0x82
        je .xop9_frcz_rm
        mov ecx, 8
    .xop9_frcz_rm:
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .xop9_rotsh:
        // 90..93 -> VPROTB..Q, 94..97 -> VPSHLB..Q, 98..9B -> VPSHAB..Q
        cmp r10d, 0x94
        jb .xop9_rs_rot
        cmp r10d, 0x98
        jb .xop9_rs_shl
        lea eax, [r10d - 0x98 + tbl.MN_VPSHAB]
        jmp .xop9_rs_go
    .xop9_rs_rot:
        lea eax, [r10d - 0x90 + tbl.MN_VPROTB]
        jmp .xop9_rs_go
    .xop9_rs_shl:
        lea eax, [r10d - 0x94 + tbl.MN_VPSHLB]
    .xop9_rs_go:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_vec_reg
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .xop9_rs_w1
        // W=0: op1=rm, op2=vvvv
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        jmp .finish_ok
    .xop9_rs_w1:
        // W=1: op1=vvvv, op2=rm
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .xop9_tbm01:
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_TBM
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        test ecx, ecx
        jz .err_unknown
        lea eax, [ecx - 1 + tbl.MN_BLCFILL]
        jmp .xop9_tbm_2op
    .xop9_tbm02:
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_TBM
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        mov eax, tbl.MN_BLCMSK
        cmp ecx, 1
        je .xop9_tbm_2op
        mov eax, tbl.MN_BLCI
        cmp ecx, 6
        jne .err_unknown
    .xop9_tbm_2op:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov ecx, 4
        cmp ebp, 64
        jne .xop9_tbm_sz
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .xop9_tbm_sz
        mov ecx, 8
    .xop9_tbm_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.op_count], 2
        jmp .finish_ok

    .xop9_lwp12:
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_TBM
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .err_invalid
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        mov eax, tbl.MN_LLWPCB
        test ecx, ecx
        jz .xop9_lwp_ok
        mov eax, tbl.MN_SLWPCB
        cmp ecx, 1
        jne .err_unknown
    .xop9_lwp_ok:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov ecx, 4
        cmp ebp, 64
        jne .xop9_lwp_sz
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .xop9_lwp_sz
        mov ecx, 8
    .xop9_lwp_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.op_count], 1
        jmp .finish_ok

    // -- XOP Map A: TBM BEXTR imm32 (0x10), LWPINS/LWPVAL (0x12 /0 /1) --
    .xop_mapA:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_XOP_MA
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_TBM
        cmp r10d, 0x10
        je .xopA_bextr
        cmp r10d, 0x12
        je .xopA_lwp
        jmp .err_unknown
    .xopA_bextr:
        mov word [r15 + t.X86Insn.mnemonic], 925    // MN_BEXTR
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 4
        cmp ebp, 64
        jne .xopA_bx_sz
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .xopA_bx_sz
        mov ecx, 8
    .xopA_bx_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_read_u32
        test edx, edx
        jnz .ret_err_edx
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 4
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 3
        jmp .finish_ok
    .xopA_lwp:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        mov eax, tbl.MN_LWPINS
        test ecx, ecx
        jz .xopA_lwp_ok
        mov eax, tbl.MN_LWPVAL
        cmp ecx, 1
        jne .err_unknown
    .xopA_lwp_ok:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov ecx, 4
        cmp ebp, 64
        jne .xopA_lwp_sz
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .xopA_lwp_sz
        mov ecx, 8
    .xopA_lwp_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 4
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_read_u32
        test edx, edx
        jnz .ret_err_edx
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 4
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 3
        jmp .finish_ok

    .try_rex2:
        // APX REX2 prefix (0xD5 <payload>) in 64-bit mode only (invalid if REX already seen)
        cmp ebp, 64
        jne .legacy_op
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_REX
        jnz .err_invalid
        add r14, 1                  // consume 0xD5
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        // eax = payload: M0(7) R4(6) X4(5) B4(4) W(3) R3(2) X3(1) B3(0)
        mov byte [r15 + t.X86Insn.rex2], al
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_APX
        mov edx, dword [r15 + t.X86Insn.prefixes]
        or edx, t.PFX_REX2
        test al, 0x08
        jz .rx2_nw
        or edx, t.PFX_REX_W
        mov byte [r15 + t.X86Insn.vex_w], 1
        mov byte [r15 + t.X86Insn.osize], 8
    .rx2_nw:
        test al, 0x04
        jz .rx2_nr3
        or edx, t.PFX_REX_R
    .rx2_nr3:
        test al, 0x02
        jz .rx2_nx3
        or edx, t.PFX_REX_X
    .rx2_nx3:
        test al, 0x01
        jz .rx2_nb3
        or edx, t.PFX_REX_B
    .rx2_nb3:
        test al, 0x40
        jz .rx2_nr4
        or edx, t.PFX_EVEX_RP
    .rx2_nr4:
        test al, 0x20
        jz .rx2_nx4
        or edx, t.PFX_APX_X4
    .rx2_nx4:
        test al, 0x10
        jz .rx2_nb4
        or edx, t.PFX_APX_B4
    .rx2_nb4:
        mov dword [r15 + t.X86Insn.prefixes], edx
        mov r8d, eax                // save payload (bit 7 = M0)
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        // M0==0: map 0 (1-byte), except D5 00 A1 <imm64> = JMPABS!
        test r8d, 0x80
        jnz .rx2_m1
        cmp al, 0xA1
        jne .rx2_m0_std
        test r8d, 0x08                      // JMPABS requires REX2.M0=0, W=0
        jnz .err_invalid
        // JMPABS imm64
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_1B
        mov byte [r15 + t.X86Insn.opcode], 0xA1
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_JMPABS
        mov byte [r15 + t.X86Insn.cf_class], t.CF_JMP
        call _dec_read_u64
        test edx, edx
        jnz .ret_err_edx
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 8
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov qword [r15 + t.X86Insn.branch_target], rax
        or dword [r15 + t.X86Insn.prefixes], t.PFX_HAS_TARGET
        mov byte [r15 + t.X86Insn.op_count], 1
        jmp .finish_ok
    .rx2_m0_std:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_1B
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map
    .rx2_m1:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_0F
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map

    .try_vex2:
        // In 16/32-bit mode, VEX2 only if next byte[7:6] == 11
        cmp ebp, 64
        je .do_vex2
        lea rcx, [r14 + 1]
        cmp rcx, 15
        jae .err_invalid
        cmp rcx, r13
        jae .err_truncated
        movzx ecx, byte [r12 + rcx]
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .legacy_op
    .do_vex2:
        // VEX cannot combine with LOCK/66/F2/F3/REX
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_LOCK | t.PFX_REP | t.PFX_REPNE | t.PFX_OSIZE | t.PFX_REX
        jnz .err_invalid
        add r14, 1                  // consume C5
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        // b1 = R(~7) vvvv(~6:3) L(2) pp(1:0)
        or dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2
        test al, 0x80
        jnz .v2_nr
        cmp ebp, 64
        jne .v2_nr
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
    .v2_nr:
        mov ecx, eax
        shr ecx, 3
        not ecx
        and ecx, 15
        cmp ebp, 64
        je .v2_v_ok
        and ecx, 7
    .v2_v_ok:
        mov byte [r15 + t.X86Insn.vex_vvvv], cl
        mov ecx, eax
        shr ecx, 2
        and ecx, 1
        mov byte [r15 + t.X86Insn.vex_l], cl
        and eax, 3
        mov byte [r15 + t.X86Insn.vex_pp], al
        mov byte [r15 + t.X86Insn.vex_w], 0
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_0F
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map

    .try_vex3:
        cmp ebp, 64
        je .do_vex3
        lea rcx, [r14 + 1]
        cmp rcx, 15
        jae .err_invalid
        cmp rcx, r13
        jae .err_truncated
        movzx ecx, byte [r12 + rcx]
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .legacy_op
    .do_vex3:
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_LOCK | t.PFX_REP | t.PFX_REPNE | t.PFX_OSIZE | t.PFX_REX
        jnz .err_invalid
        add r14, 1                  // consume C4
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r8d, eax                // b1
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r9d, eax                // b2

        // Validate map in b1[4:0]: 1=0F, 2=0F38, 3=0F3A, 5=MAP5 (AMX-FP8)
        mov ecx, r8d
        and ecx, 0x1F
        cmp ecx, 1
        jb .err_invalid
        cmp ecx, 3
        jbe .v3_map_ok
        cmp ecx, 5
        jne .err_unknown
    .v3_map_ok:
        mov byte [r15 + t.X86Insn.opcode_map], cl
        or dword [r15 + t.X86Insn.prefixes], t.PFX_VEX3

        cmp ebp, 64
        jne .v3_no64_rxb
        test r8d, 0x80
        jnz .v3_nr
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
    .v3_nr:
        test r8d, 0x40
        jnz .v3_nx
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_X
    .v3_nx:
        test r8d, 0x20
        jnz .v3_nb
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_B
    .v3_nb:
    .v3_no64_rxb:
        // b2 = W(7) vvvv(~6:3) L(2) pp(1:0)
        test r9d, 0x80
        jz .v3_nw
        mov byte [r15 + t.X86Insn.vex_w], 1
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
    .v3_nw:
        mov ecx, r9d
        shr ecx, 3
        not ecx
        and ecx, 15
        cmp ebp, 64
        je .v3_v_ok
        and ecx, 7
    .v3_v_ok:
        mov byte [r15 + t.X86Insn.vex_vvvv], cl
        mov ecx, r9d
        shr ecx, 2
        and ecx, 1
        mov byte [r15 + t.X86Insn.vex_l], cl
        and r9d, 3
        mov byte [r15 + t.X86Insn.vex_pp], r9b

        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map

    .try_evex:
        cmp ebp, 64
        je .do_evex
        lea rcx, [r14 + 1]
        cmp rcx, 15
        jae .err_invalid
        cmp rcx, r13
        jae .err_truncated
        movzx ecx, byte [r12 + rcx]
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .legacy_op
    .do_evex:
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_LOCK | t.PFX_REP | t.PFX_REPNE | t.PFX_OSIZE | t.PFX_REX
        jnz .err_invalid
        add r14, 1                  // consume 62
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r8d, eax                // P0
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r9d, eax                // P1
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov r10d, eax               // P2

        // Validate EVEX fixed bits:
        // In 32-bit mode: P0[3]==0, P1[2]==1
        // In 64-bit mode (APX): P0[3]=B4, P1[2]=~X4
        cmp ebp, 64
        je .ev_64_bits
        test r8d, 0x08
        jnz .err_invalid
        test r9d, 0x04
        jz .err_invalid
    .ev_64_bits:

        // Map in P0[2:0]: 1=0F, 2=0F38, 3=0F3A, 4=MAP4 (APX, 64-bit), 5=MAP5, 6=MAP6
        mov ecx, r8d
        and ecx, 0x07
        test ecx, ecx
        jz .err_invalid
        cmp ecx, 3
        jbe .ev_map_ok
        cmp ecx, 4
        je .ev_map4_chk
        cmp ecx, 5
        je .ev_map_ok
        cmp ecx, 6
        jne .err_unknown
        jmp .ev_map_ok
    .ev_map4_chk:
        cmp ebp, 64
        jne .err_unknown
        mov ecx, t.MAP_EVEX_M4
    .ev_map_ok:
        mov byte [r15 + t.X86Insn.opcode_map], cl
        or dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX

        cmp ebp, 64
        jne .ev_no64
        test r8d, 0x80
        jnz .ev_nr
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
    .ev_nr:
        test r8d, 0x40
        jnz .ev_nx
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_X
    .ev_nx:
        test r8d, 0x20
        jnz .ev_nb
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_B
    .ev_nb:
        test r8d, 0x10
        jnz .ev_nrp
        or dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_RP
    .ev_nrp:
        test r8d, 0x08
        jz .ev_nb4
        or dword [r15 + t.X86Insn.prefixes], t.PFX_APX_B4
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_APX
    .ev_nb4:
        test r9d, 0x04
        jnz .ev_nx4
        or dword [r15 + t.X86Insn.prefixes], t.PFX_APX_X4
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_APX
    .ev_nx4:
    .ev_no64:
        // P1 = W(7) vvvv(~6:3) 1(2) pp(1:0)
        test r9d, 0x80
        jz .ev_nw
        mov byte [r15 + t.X86Insn.vex_w], 1
        or dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
    .ev_nw:
        mov ecx, r9d
        shr ecx, 3
        not ecx
        and ecx, 15
        // P2[3] = ~V'
        test r10d, 0x08
        jnz .ev_nvp
        cmp ebp, 64
        jne .ev_nvp
        or ecx, 16
        or dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_VP
    .ev_nvp:
        cmp ebp, 64
        je .ev_vok
        and ecx, 7
    .ev_vok:
        mov byte [r15 + t.X86Insn.vex_vvvv], cl
        and r9d, 3
        mov byte [r15 + t.X86Insn.vex_pp], r9b

        // P2 = z(7) L'L(6:5) b(4) V'(3) aaa(2:0)
        // Save raw P2[3:0] in apx_dfv temporarily if MAP_EVEX_M4 (we decode map 4 directly)
        mov byte [r15 + t.X86Insn.rex2], r10b
        test r10d, 0x80
        jz .ev_nz
        or dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_Z
    .ev_nz:
        test r10d, 0x10
        jz .ev_nb2
        or dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_B
    .ev_nb2:
        mov ecx, r10d
        shr ecx, 5
        and ecx, 3
        mov byte [r15 + t.X86Insn.vex_l], cl
        and r10d, 7
        mov byte [r15 + t.X86Insn.evex_aaa], r10b

        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.opcode], al
        cmp byte [r15 + t.X86Insn.opcode_map], t.MAP_EVEX_M4
        je .evex_map4
        jmp .dispatch_map

        // =====================================================================
        // Legacy opcode byte(s)
        // =====================================================================
    .legacy_op:
        add r14, 1                  // consume first opcode byte (in al)
        cmp al, 0x0F
        jne .leg_1b
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        cmp al, 0x38
        je .leg_0f38
        cmp al, 0x3A
        je .leg_0f3a
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_0F
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map
    .leg_0f38:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_0F38
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map
    .leg_0f3a:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_0F3A
        mov byte [r15 + t.X86Insn.opcode], al
        jmp .dispatch_map
    .leg_1b:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_1B
        mov byte [r15 + t.X86Insn.opcode], al

        // =====================================================================
        // 3. Primary Table Lookup & Dispatch Loop
        // =====================================================================
    .dispatch_map:
        movzx eax, byte [r15 + t.X86Insn.opcode_map]
        movzx ecx, byte [r15 + t.X86Insn.opcode]
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX
        jnz .lu_evex
        cmp eax, t.MAP_1B
        je .lu_1b
        cmp eax, t.MAP_0F
        je .lu_0f
        cmp eax, t.MAP_0F38
        je .lu_0f38
        cmp eax, t.MAP_0F3A
        je .lu_0f3a
        cmp eax, t.MAP_EVEX_M5
        je .disp_ext_fallback
        jmp .err_unknown
    .lu_evex:
        cmp eax, t.MAP_0F
        je .lu_ev_m1
        cmp eax, t.MAP_0F38
        je .lu_ev_m2
        cmp eax, t.MAP_0F3A
        je .lu_ev_m3
        cmp eax, t.MAP_EVEX_M5
        je .lu_ev_m5
        cmp eax, t.MAP_EVEX_M6
        je .lu_ev_m6
        jmp .err_unknown
    .lu_ev_m1:
        lea rdx, [rel tbl.tbl_evex_m1]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_ev_m2:
        lea rdx, [rel tbl.tbl_evex_m2]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_ev_m3:
        lea rdx, [rel tbl.tbl_evex_m3]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_ev_m5:
        lea rdx, [rel tbl.tbl_evex_m5]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_ev_m6:
        lea rdx, [rel tbl.tbl_evex_m6]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_1b:
        lea rdx, [rel tbl.tbl_1b]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_0f:
        lea rdx, [rel tbl.tbl_0f]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_0f38:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX3
        jz .lu_0f38_tbl
        cmp ecx, 0xCB
        jb .lu_0f38_tbl
        cmp ecx, 0xCD
        jbe .ext_vex3
    .lu_0f38_tbl:
        lea rdx, [rel tbl.tbl_0f38]
        mov rbx, qword [rdx + rcx*8]
        jmp .dispatch_loop
    .lu_0f3a:
        lea rdx, [rel tbl.tbl_0f3a]
        mov rbx, qword [rdx + rcx*8]

    .dispatch_loop:
        mov rax, rbx
        shr rax, 12
        and eax, 0x0F               // dk
        cmp eax, t.DK_NORMAL
        je .have_normal
        test eax, eax
        jz .disp_ext_fallback
        cmp eax, t.DK_GROUP
        je .disp_group
        cmp eax, t.DK_PP
        je .disp_pp
        cmp eax, t.DK_VEX_PP
        je .disp_vex_pp
        cmp eax, t.DK_MODE
        je .disp_mode
        cmp eax, t.DK_SPECIAL
        je .disp_special
        cmp eax, t.DK_EVEX_PPW
        je .disp_evex_ppw
        jmp .err_unknown

    .disp_evex_ppw:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, ebx
        and eax, 0xFFF
        shl eax, 3
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        shl ecx, 1
        add eax, ecx
        movzx ecx, byte [r15 + t.X86Insn.vex_w]
        add eax, ecx
        lea rdx, [rel tbl.tbl_evex_ppw]
        mov rbx, qword [rdx + rax*8]
        jmp .dispatch_loop

    .disp_mode:
        mov eax, ebx
        and eax, 0xFFF
        shl eax, 1
        cmp ebp, 64
        jne .dm_32
        add eax, 1
    .dm_32:
        lea rdx, [rel tbl.tbl_mode]
        mov rbx, qword [rdx + rax*8]
        jmp .dispatch_loop

    .disp_pp:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, ebx
        and eax, 0xFFF
        shl eax, 2
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        add eax, ecx
        lea rdx, [rel tbl.tbl_pp]
        mov rbx, qword [rdx + rax*8]
        jmp .dispatch_loop

    .disp_vex_pp:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, ebx
        and eax, 0xFFF
        shl eax, 3
        mov ecx, dword [r15 + t.X86Insn.prefixes]
        test ecx, t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .dvp_leg
        add eax, 4
    .dvp_leg:
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        add eax, ecx
        lea rdx, [rel tbl.tbl_vex_pp]
        mov rbx, qword [rdx + rax*8]
        jmp .dispatch_loop

    .disp_group:
        // Ensure ModRM byte is read
        test dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        jnz .dg_have_modrm
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
    .dg_have_modrm:
        movzx ecx, byte [r15 + t.X86Insn.modrm]
        shr ecx, 3
        and ecx, 7                  // /reg
        mov eax, ebx
        and eax, 0xFFF
        shl eax, 3
        add eax, ecx
        lea rdx, [rel tbl.tbl_groups]
        mov rbx, qword [rdx + rax*8]
        jmp .dispatch_loop

        // =====================================================================
        // 4. Special Opcode Handlers (DK_SPECIAL)
        // =====================================================================
    .disp_special:
        call _dec_special
        test edx, edx
        jnz .ret_err_edx

        // =====================================================================
        // 5. Normal OpDesc Resolved -> Decode ModRM, Operands, Immediates
        // =====================================================================
    .have_normal:
        // Store mnemonic, cf_class, feature, flags
        mov eax, ebx
        and eax, 0xFFF
        mov word [r15 + t.X86Insn.mnemonic], ax

        mov rax, rbx
        shr rax, 24
        and eax, 0x0F
        mov byte [r15 + t.X86Insn.cf_class], al

        // Feature mask
        mov rax, rbx
        shr rax, 28
        and eax, 0x3F
        lea rdx, [rel tbl.tbl_feat_mask]
        mov eax, dword [rdx + rax*4]
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX
        jz .feat_store
        or eax, t.FEAT_AVX512F
    .feat_store:
        mov dword [r15 + t.X86Insn.feature], eax

        // Flags read/written
        mov rax, rbx
        shr rax, 34
        and eax, 0x3F
        lea rdx, [rel tbl.tbl_flags_prof]
        mov ecx, dword [rdx + rax*8]
        mov dword [r15 + t.X86Insn.flags_read], ecx
        mov ecx, dword [rdx + rax*8 + 4]
        mov dword [r15 + t.X86Insn.flags_written], ecx

        // Condition code if EX_CC_LOW4
        mov rax, rbx
        shr rax, 40
        test al, t.EX_CC_LOW4
        jz .no_cc
        movzx ecx, byte [r15 + t.X86Insn.opcode]
        and ecx, 0x0F
        mov byte [r15 + t.X86Insn.cc], cl
    .no_cc:
        // Effective osize for EX_DEF64 in 64-bit mode
        test al, t.EX_DEF64
        jz .no_def64
        cmp ebp, 64
        jne .no_def64
        test dword [r15 + t.X86Insn.prefixes], t.PFX_OSIZE
        jnz .no_def64
        mov byte [r15 + t.X86Insn.osize], 8
    .no_def64:
        // Read ModRM if EX_MODRM and not already read
        test al, t.EX_MODRM
        jz .dec_ops
        test dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        jnz .chk_evex_rc
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM

    .chk_evex_rc:
        // EVEX embedded rounding / SAE when EVEX.b=1 and mod==3
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_B
        jz .dec_ops
        cmp byte [r15 + t.X86Insn.modrm], 0xC0
        jb .dec_ops
        mov rax, rbx
        shr rax, 52
        test al, t.EV_ER
        jnz .set_evex_er
        test al, t.EV_SAE
        jz .dec_ops
        mov byte [r15 + t.X86Insn.evex_rc], t.EVEX_RC_SAE
        jmp .dec_ops
    .set_evex_er:
        movzx eax, byte [r15 + t.X86Insn.vex_l]
        add eax, t.EVEX_RC_RN
        mov byte [r15 + t.X86Insn.evex_rc], al

        // =====================================================================
        // 6. Operand Encoding Dispatch (enc = bits 16..23 of rbx)
        // =====================================================================
    .dec_ops:
        call _dec_operands
        test edx, edx
        jnz .ret_err_edx

        // =====================================================================
        // 7. Finalize Length, RIP-Relative Targets, Branch Targets, Mem RW
        // =====================================================================
    .finish_ok:
        cmp r14, 15
        ja .err_invalid
        mov byte [r15 + t.X86Insn.length], r14b

        // Extract mem_rw from OpDesc extra flags
        mov rax, rbx
        shr rax, 40
        xor edx, edx
        test al, t.EX_MEM_R
        jz .f_nmr
        or edx, t.ACC_READ
    .f_nmr:
        test al, t.EX_MEM_W
        jz .f_nmw
        or edx, t.ACC_WRITE
    .f_nmw:
        // Post-pass over decoded operands
        movzx ecx, byte [r15 + t.X86Insn.op_count]
        test ecx, ecx
        jz .f_done
        lea rdi, [r15 + t.X86Insn.operands]
    .f_op_lp:
        movzx eax, byte [rdi + t.X86Operand.kind]
        cmp eax, t.OP_MEM
        je .f_op_mem
        cmp eax, t.OP_REL
        je .f_op_rel
        jmp .f_op_next
    .f_op_mem:
        mov byte [rdi + t.X86Operand.access], dl
        mov byte [r15 + t.X86Insn.mem_rw], dl
        movzx r8d, byte [rdi + t.X86Operand.size]
        mov byte [r15 + t.X86Insn.mem_size], r8b
        test byte [rdi + t.X86Operand.mem_flags], t.MEM_RIP_REL
        jz .f_op_next
        mov r8, qword [r15 + t.X86Insn.address]
        add r8, r14
        add r8, qword [rdi + t.X86Operand.imm_or_disp]
        cmp byte [r15 + t.X86Insn.asize], 4
        jne .f_rip_st
        mov r8d, r8d                // zero-extend 32-bit EIP target
    .f_rip_st:
        mov qword [rdi + t.X86Operand.rip_target], r8
        jmp .f_op_next
    .f_op_rel:
        mov r8, qword [r15 + t.X86Insn.address]
        add r8, r14
        add r8, qword [rdi + t.X86Operand.imm_or_disp]
        cmp ebp, 16
        je .f_rel_16
        cmp ebp, 32
        je .f_rel_32
        jmp .f_rel_st
    .f_rel_16:
        and r8, 0xFFFF
        jmp .f_rel_st
    .f_rel_32:
        mov r8d, r8d
    .f_rel_st:
        mov qword [rdi + t.X86Operand.imm_or_disp], r8
        mov qword [r15 + t.X86Insn.branch_target], r8
        or dword [r15 + t.X86Insn.prefixes], t.PFX_HAS_TARGET
    .f_op_next:
        add rdi, t.X86Operand.SIZE
        sub ecx, 1
        jnz .f_op_lp

    .f_done:
        mov byte [r15 + t.X86Insn.status], t.X86_OK
        xor eax, eax
        jmp .epilogue

        // =====================================================================
        // APX EVEX Map 4 (Extended Legacy Space, 64-bit mode only)
        // Entry: al = opcode, r15 = X86Insn*, r12/r13/r14 = stream
        //   rex2 holds raw P2 byte: z(7) L'L(6:5) ND/ZU(4) V4'(3) NF(2) scc/00(1:0)
        //   vex_vvvv holds 0..31 (~P1[6:3] | (V4<<4)); for CCMP/CTEST, dfv = (~vvvv)&15
        // =====================================================================
    .evex_map4:
        xor ebx, ebx
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_APX
        // Compute effective osize for map 4: W=1->8, else pp==1->2, else 4
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jz .em4_nw
        mov ecx, 8
        jmp .em4_oset
    .em4_nw:
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        jne .em4_oset
        mov ecx, 2
    .em4_oset:
        mov byte [r15 + t.X86Insn.osize], cl

        // Read ModRM byte (all EVEX map 4 instructions have ModRM)
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM

        movzx r8d, byte [r15 + t.X86Insn.opcode]
        movzx r9d, byte [r15 + t.X86Insn.rex2]      // raw P2
        movzx r10d, byte [r15 + t.X86Insn.modrm]
        shr r10d, 3
        and r10d, 7                                 // reg_ext = (modrm>>3)&7

        // Extract ND (bit 4 of P2) and NF (bit 2 of P2)
        xor r11d, r11d
        test r9d, 0x10
        jz .em4_nnd
        or r11d, t.APX_ND
    .em4_nnd:
        test r9d, 0x04
        jz .em4_nnf
        or r11d, t.APX_NF
    .em4_nnf:

        // ---- 1. CCMPcc (38/39/3A/3B) & CTESTcc (84/85) ----
        cmp r8d, 0x38
        jb .em4_alu_bin
        cmp r8d, 0x3B
        jbe .em4_ccmp_rm
        cmp r8d, 0x84
        je .em4_ctest_rm
        cmp r8d, 0x85
        je .em4_ctest_rm

        // ---- 2. 40..4F: SETcc/SETZUcc (pp=3), CFCMOVcc (ND=0), CMOVcc NDD (ND=1) ----
        cmp r8d, 0x40
        jb .em4_chk_other
        cmp r8d, 0x4F
        jbe .em4_40_4f

    .em4_chk_other:
        // ---- 3. 80/81/83: Group 1 ALU imm (/0..6) or CCMP imm (/7) ----
        cmp r8d, 0x80
        je .em4_grp1
        cmp r8d, 0x81
        je .em4_grp1
        cmp r8d, 0x83
        je .em4_grp1

        // ---- 4. 8F /0 (ND=1): POP2 / POP2P ----
        cmp r8d, 0x8F
        je .em4_pop2

        // ---- 5. FF /6 (ND=1): PUSH2 / PUSH2P; FE/FF /0,/1: INC/DEC ----
        cmp r8d, 0xFE
        je .em4_incdec
        cmp r8d, 0xFF
        je .em4_ff

        // ---- 6. 69 / 6B / AF: IMUL / IMULZU ----
        cmp r8d, 0x69
        je .em4_imul_imm
        cmp r8d, 0x6B
        je .em4_imul_imm
        cmp r8d, 0xAF
        je .em4_imul_2

        // ---- 7. C0/C1/D0/D1/D2/D3: Group 2 Shifts/Rotates ----
        cmp r8d, 0xC0
        je .em4_shift
        cmp r8d, 0xC1
        je .em4_shift
        cmp r8d, 0xD0
        je .em4_shift
        cmp r8d, 0xD1
        je .em4_shift
        cmp r8d, 0xD2
        je .em4_shift
        cmp r8d, 0xD3
        je .em4_shift

        // ---- 8. F6 / F7: CTEST imm (/0), NOT/NEG/MUL/IMUL/DIV/IDIV (/2..7) ----
        cmp r8d, 0xF6
        je .em4_grp3
        cmp r8d, 0xF7
        je .em4_grp3

        // ---- 9. Promoted 0F/0F38: 24(shld imm), A5(shld cl), AC(shrd imm), AD(shrd cl), 60/61(movbe), 66(adcx/adox), 88(popcnt) ----
        cmp r8d, 0x88
        je .em4_popcnt
        cmp r8d, 0x66
        je .em4_adx
        cmp r8d, 0x60
        je .em4_movbe
        cmp r8d, 0x61
        je .em4_movbe
        jmp .err_unknown

    // ---- Promoted 1B ALU binary (00..35, op&7 in 0..3) ----
    .em4_alu_bin:
        mov eax, r8d
        and eax, 7
        cmp eax, 3
        ja .err_unknown
        mov ecx, r8d
        shr ecx, 3
        add ecx, 304                                // MN_ADD(304)..MN_XOR(310)
        mov word [r15 + t.X86Insn.mnemonic], cx
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        test r8d, 1
        jnz .em4_ab_sz
        mov ecx, 1
    .em4_ab_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        test r11d, t.APX_ND
        jz .em4_ab_2op
        // 3-op NDD: dst=vvvv, src1=(dir?reg:rm), src2=(dir?rm:reg)
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        add rdi, t.X86Operand.SIZE
        jmp .em4_ab_srcs
    .em4_ab_2op:
        mov byte [r15 + t.X86Insn.op_count], 2
    .em4_ab_srcs:
        test r8d, 2                                 // dir: 0=(rm,reg), 2=(reg,rm)
        jnz .em4_ab_reg_rm
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        jmp .finish_ok
    .em4_ab_reg_rm:
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    // ---- CCMPcc (38/39/3A/3B) & CTESTcc (84/85) ----
    .em4_ccmp_rm:
        mov eax, r9d
        and eax, 15                                 // scc 0..15
        mov byte [r15 + t.X86Insn.cc], al
        add eax, tbl.MN_CCMPO
        mov word [r15 + t.X86Insn.mnemonic], ax
        jmp .em4_ct_dfv
    .em4_ctest_rm:
        mov eax, r9d
        and eax, 15
        mov byte [r15 + t.X86Insn.cc], al
        add eax, tbl.MN_CTESTO
        mov word [r15 + t.X86Insn.mnemonic], ax
    .em4_ct_dfv:
        // dfv = (~vex_vvvv) & 15 (raw P1[6:3])
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        not eax
        and eax, 15
        mov byte [r15 + t.X86Insn.apx_dfv], al
        mov byte [r15 + t.X86Insn.apx_flags], t.APX_DFV
        movzx ecx, byte [r15 + t.X86Insn.osize]
        test r8d, 1
        jnz .em4_ct_sz
        mov ecx, 1
    .em4_ct_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        cmp r8d, 0x3A
        je .em4_ab_reg_rm
        cmp r8d, 0x3B
        je .em4_ab_reg_rm
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        jmp .finish_ok

    // ---- 40..4F: SETcc/SETZUcc, CFCMOVcc, CMOVcc NDD ----
    .em4_40_4f:
        mov eax, r8d
        and eax, 15                                 // cc 0..15
        mov byte [r15 + t.X86Insn.cc], al
        cmp byte [r15 + t.X86Insn.vex_pp], 3
        je .em4_setcc
        test r11d, t.APX_ND
        jnz .em4_cmov_ndd
        // CFCMOVcc: NF bit (bit 2 of P2) is direction (1 = rm,reg; 0 = reg,rm)
        add eax, tbl.MN_CFCMOVO
        mov word [r15 + t.X86Insn.mnemonic], ax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        test r9d, 0x04
        jz .em4_ab_reg_rm
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        jmp .finish_ok
    .em4_cmov_ndd:
        add eax, tbl.MN_CMOVO
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], t.APX_ND
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        add rdi, t.X86Operand.SIZE
        jmp .em4_ab_reg_rm
    .em4_setcc:
        test r11d, t.APX_ND                         // ZU bit
        jz .em4_set_nozu
        add eax, tbl.MN_SETZUO
        mov byte [r15 + t.X86Insn.apx_flags], t.APX_ZU
        jmp .em4_set_m
    .em4_set_nozu:
        add eax, tbl.MN_SETO
    .em4_set_m:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov ecx, 1
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    // ---- Group 1 ALU imm (80/81/83) & CCMP imm (/7) ----
    .em4_grp1:
        cmp r10d, 7
        je .em4_ccmp_imm
        lea eax, [r10d + 304]                       // ADD..XOR
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp r8d, 0x80
        jne .em4_g1_sz
        mov ecx, 1
    .em4_g1_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        test r11d, t.APX_ND
        jz .em4_g1_2op
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        add rdi, t.X86Operand.SIZE
        jmp .em4_g1_rm
    .em4_g1_2op:
        mov byte [r15 + t.X86Insn.op_count], 2
    .em4_g1_rm:
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        movzx r8d, byte [r15 + t.X86Insn.opcode]
        cmp r8d, 0x81
        je .em4_imm_iz
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        cmp r8d, 0x83
        jne .em4_imm_set
        movsx rax, al
        jmp .em4_imm_set
    .em4_imm_iz:
        cmp ecx, 2
        je .em4_imm_i16
        call _dec_read_u32
        test edx, edx
        jnz .ret_err_edx
        movsxd rax, eax
        jmp .em4_imm_set
    .em4_imm_i16:
        call _dec_read_u16
        test edx, edx
        jnz .ret_err_edx
        movsx rax, ax
    .em4_imm_set:
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], cl
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        jmp .finish_ok

    .em4_ccmp_imm:
        mov eax, r9d
        and eax, 15
        mov byte [r15 + t.X86Insn.cc], al
        add eax, tbl.MN_CCMPO
        mov word [r15 + t.X86Insn.mnemonic], ax
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        not eax
        and eax, 15
        mov byte [r15 + t.X86Insn.apx_dfv], al
        mov byte [r15 + t.X86Insn.apx_flags], t.APX_DFV
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        cmp r8d, 0x80
        jne .em4_g1_2op
        mov ecx, 1
        jmp .em4_g1_2op

    // ---- POP2 / POP2P (8F /0, ND=1) ----
    .em4_pop2:
        test r10d, r10d
        jnz .err_unknown
        test r11d, t.APX_ND
        jz .err_unknown
        mov eax, tbl.MN_POP2
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jz .em4_p2_emit
        mov eax, tbl.MN_POP2P
        jmp .em4_p2_emit

    // ---- FF: PUSH2/PUSH2P (/6, ND=1) or INC/DEC (/0,/1) ----
    .em4_ff:
        cmp r10d, 6
        jne .em4_incdec
        test r11d, t.APX_ND
        jz .err_unknown
        mov eax, tbl.MN_PUSH2
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jz .em4_p2_emit
        mov eax, tbl.MN_PUSH2P
    .em4_p2_emit:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], t.APX_ND
        mov ecx, 8
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.op_count], 2
        jmp .finish_ok

    // ---- INC / DEC (FE/FF /0,/1) ----
    .em4_incdec:
        cmp r10d, 1
        ja .err_unknown
        lea eax, [r10d + 318]                       // MN_INC(318), MN_DEC(319)
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp r8d, 0xFE
        jne .em4_id_sz
        mov ecx, 1
    .em4_id_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        test r11d, t.APX_ND
        jz .em4_id_1op
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        add rdi, t.X86Operand.SIZE
        jmp .em4_id_rm
    .em4_id_1op:
        mov byte [r15 + t.X86Insn.op_count], 1
    .em4_id_rm:
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    // ---- IMUL / IMULZU (69, 6B, AF) ----
    .em4_imul_imm:
        mov eax, 325                                // MN_IMUL
        test r11d, t.APX_ND
        jz .em4_im_nozu
        mov eax, tbl.MN_IMULZU
        and r11d, t.APX_NF
        or r11d, t.APX_ZU
    .em4_im_nozu:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        movzx r8d, byte [r15 + t.X86Insn.opcode]
        cmp r8d, 0x69
        je .em4_imm_iz
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        movsx rax, al
        jmp .em4_imm_set

    .em4_imul_2:
        mov word [r15 + t.X86Insn.mnemonic], 325    // MN_IMUL
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        test r11d, t.APX_ND
        jz .em4_im2_2op
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        add rdi, t.X86Operand.SIZE
        jmp .em4_ab_reg_rm
    .em4_im2_2op:
        mov byte [r15 + t.X86Insn.op_count], 2
        jmp .em4_ab_reg_rm

    // ---- Group 2 Shifts/Rotates (C0/C1/D0/D1/D2/D3) ----
    .em4_shift:
        cmp r10d, 6
        je .err_unknown
        lea eax, [r10d + 339]                       // ROL..SAR (339..346)
        cmp r10d, 7
        jne .em4_sh_m
        mov eax, 346                                // MN_SAR
    .em4_sh_m:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        test r8d, 1
        jnz .em4_sh_sz
        mov ecx, 1
    .em4_sh_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        test r11d, t.APX_ND
        jz .em4_sh_2op
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        add rdi, t.X86Operand.SIZE
        jmp .em4_sh_rm
    .em4_sh_2op:
        mov byte [r15 + t.X86Insn.op_count], 2
    .em4_sh_rm:
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        movzx r8d, byte [r15 + t.X86Insn.opcode]
        cmp r8d, 0xC1
        jbe .em4_sh_imm8
        cmp r8d, 0xD1
        jbe .em4_sh_one
        // CL
        mov eax, 1
        mov ecx, 1
        call _dec_set_gp_reg
        jmp .finish_ok
    .em4_sh_one:
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], 1
        jmp .finish_ok
    .em4_sh_imm8:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        jmp .finish_ok

    // ---- Group 3 (F6/F7): CTEST imm (/0), NOT/NEG/MUL/IMUL/DIV/IDIV (/2..7) ----
    .em4_grp3:
        test r10d, r10d
        jz .em4_ctest_imm
        cmp r10d, 1
        je .err_unknown
        mov eax, 369                                // NOT
        cmp r10d, 2
        je .em4_g3_un
        mov eax, 370                                // NEG
        cmp r10d, 3
        je .em4_g3_un
        mov eax, 371                                // MUL
        cmp r10d, 4
        je .em4_g3_un
        mov eax, 325                                // IMUL
        cmp r10d, 5
        je .em4_g3_un
        mov eax, 372                                // DIV
        cmp r10d, 6
        je .em4_g3_un
        mov eax, 373                                // IDIV
    .em4_g3_un:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp r8d, 0xF6
        jne .em4_id_sz
        mov ecx, 1
        jmp .em4_id_sz
    .em4_ctest_imm:
        mov eax, r9d
        and eax, 15
        mov byte [r15 + t.X86Insn.cc], al
        add eax, tbl.MN_CTESTO
        mov word [r15 + t.X86Insn.mnemonic], ax
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        not eax
        and eax, 15
        mov byte [r15 + t.X86Insn.apx_dfv], al
        mov byte [r15 + t.X86Insn.apx_flags], t.APX_DFV
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        cmp r8d, 0xF6
        jne .em4_cti_rm
        mov ecx, 1
    .em4_cti_rm:
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        movzx r8d, byte [r15 + t.X86Insn.opcode]
        cmp r8d, 0xF6
        jne .em4_imm_iz
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        jmp .em4_imm_set

    // ---- POPCNT (88), ADCX/ADOX (66), MOVBE (60/61) ----
    .em4_popcnt:
        mov word [r15 + t.X86Insn.mnemonic], 645    // MN_POPCNT
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        jmp .em4_ab_reg_rm
    .em4_adx:
        mov eax, 922                                // MN_ADCX
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        je .em4_adx_m
        mov eax, 923                                // MN_ADOX
        cmp byte [r15 + t.X86Insn.vex_pp], 2
        jne .err_unknown
    .em4_adx_m:
        mov word [r15 + t.X86Insn.mnemonic], ax
        mov byte [r15 + t.X86Insn.apx_flags], r11b
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        test r11d, t.APX_ND
        jz .em4_im2_2op
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        add rdi, t.X86Operand.SIZE
        jmp .em4_ab_reg_rm
    .em4_movbe:
        mov word [r15 + t.X86Insn.mnemonic], 916    // MN_MOVBE
        movzx ecx, byte [r15 + t.X86Insn.osize]
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        cmp r8d, 0x60
        je .em4_ab_reg_rm
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        jmp .finish_ok

        // =====================================================================
        // Extended Fallback Decoder (only reached on DK_INVALID / VEX3 map 5)
        // Covers: APX EVEX BMI1/2, AVX10.2, AMX-COMPLEX/FP8/TF32, Xeon Phi, UDB, VMX
        // =====================================================================
    .disp_ext_fallback:
        xor ebx, ebx
        mov eax, dword [r15 + t.X86Insn.prefixes]
        test eax, t.PFX_EVEX
        jnz .ext_evex
        test eax, t.PFX_VEX3
        jnz .ext_vex3
        // Legacy fallback: 0xD6 (64-bit UDB), 0F 78/79 (VMREAD/VMWRITE)
        movzx ecx, byte [r15 + t.X86Insn.opcode_map]
        movzx edx, byte [r15 + t.X86Insn.opcode]
        test ecx, ecx
        jz .ext_leg_1b
        cmp ecx, t.MAP_0F38
        je .ext_leg_0f38
        cmp ecx, t.MAP_0F
        jne .err_unknown
        // VMREAD (0F 78, pp=0) / VMWRITE (0F 79, pp=0) / VIA PadLock (0F A6/A7)
        cmp edx, 0xA6
        je .ext_padlock_a6
        cmp edx, 0xA7
        je .ext_padlock_a7
        cmp byte [r15 + t.X86Insn.vex_pp], 0
        jne .err_unknown
        cmp edx, 0x78
        je .ext_vmread
        cmp edx, 0x79
        jne .err_unknown
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_VMWRITE
        jmp .ext_vmx_go
    .ext_padlock_a6:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, tbl.MN_MONTMUL
        cmp al, 0xC0
        je .ext_padlock_ok
        mov ecx, tbl.MN_XSHA1
        cmp al, 0xC8
        je .ext_padlock_ok
        mov ecx, tbl.MN_XSHA256
        cmp al, 0xD0
        je .ext_padlock_ok
        jmp .err_unknown
    .ext_padlock_a7:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, tbl.MN_XSTORERNG
        cmp al, 0xC0
        je .ext_padlock_ok
        mov ecx, tbl.MN_XCRYPTECB
        cmp al, 0xC8
        je .ext_padlock_ok
        mov ecx, tbl.MN_XCRYPTCBC
        cmp al, 0xD0
        je .ext_padlock_ok
        mov ecx, tbl.MN_XCRYPTCTR
        cmp al, 0xD8
        je .ext_padlock_ok
        mov ecx, tbl.MN_XCRYPTCFB
        cmp al, 0xE0
        je .ext_padlock_ok
        mov ecx, tbl.MN_XCRYPTOFB
        cmp al, 0xE8
        jne .err_unknown
    .ext_padlock_ok:
        mov word [r15 + t.X86Insn.mnemonic], cx
        mov byte [r15 + t.X86Insn.op_count], 0
        jmp .finish_ok
    .ext_vmread:
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_VMREAD
    .ext_vmx_go:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_VMX
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 4
        cmp ebp, 64
        jne .ext_vmx_sz
        mov ecx, 8
    .ext_vmx_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        cmp byte [r15 + t.X86Insn.opcode], 0x79
        je .em4_ab_reg_rm
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        jmp .finish_ok

    .ext_leg_0f38:
        // RAO-INT: 0F 38 FC (pp=0: aadd, pp=1: aand, pp=2: axor, pp=3: aor)
        // CET WRSS/WRUSS: 0F 38 F6 (pp=0: wrssd/q), 0F 38 F5 (pp=1: wrussd/q)
        // MOVDIRI: 0F 38 F9 (pp=0)
        // MOVDIR64B/ENQCMD/ENQCMDS: 0F 38 F8 (pp=1/3/2)
        cmp edx, 0xFC
        je .ext_rao_fc
        cmp edx, 0xF6
        je .ext_wrss
        cmp edx, 0xF5
        je .ext_wruss
        cmp edx, 0xF9
        je .ext_movdiri
        cmp edx, 0xF8
        je .ext_movdir64b
        jmp .err_unknown
    .ext_rao_fc:
        movzx eax, byte [r15 + t.X86Insn.vex_pp]
        add eax, tbl.MN_AADD
        jmp .ext_m3264_r
    .ext_wrss:
        cmp byte [r15 + t.X86Insn.vex_pp], 0
        jne .err_unknown
        mov eax, tbl.MN_WRSSD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ext_m3264_r
        mov eax, tbl.MN_WRSSQ
        jmp .ext_m3264_r
    .ext_wruss:
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        jne .err_unknown
        mov eax, tbl.MN_WRUSSD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ext_m3264_r
        mov eax, tbl.MN_WRUSSQ
        jmp .ext_m3264_r
    .ext_movdiri:
        cmp byte [r15 + t.X86Insn.vex_pp], 0
        jne .err_unknown
        mov eax, tbl.MN_MOVDIRI
    .ext_m3264_r:
        mov word [r15 + t.X86Insn.mnemonic], ax
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        je .err_invalid
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jz .ext_rao_sz
        mov ecx, 8
    .ext_rao_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        jmp .finish_ok
    .ext_movdir64b:
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        mov eax, tbl.MN_MOVDIR64B
        cmp ecx, 1
        je .ext_md64_ok
        mov eax, tbl.MN_ENQCMDS
        cmp ecx, 2
        je .ext_md64_ok
        mov eax, tbl.MN_ENQCMD
        cmp ecx, 3
        jne .err_unknown
    .ext_md64_ok:
        mov word [r15 + t.X86Insn.mnemonic], ax
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        je .err_invalid
        movzx ecx, byte [r15 + t.X86Insn.asize]
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 64
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .ext_leg_1b:
        cmp edx, 0xD6
        jne .err_unknown
        cmp ebp, 64
        jne .err_unknown
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_UDB
        mov byte [r15 + t.X86Insn.cf_class], t.CF_TRAP
        mov byte [r15 + t.X86Insn.op_count], 0
        jmp .finish_ok

    // ---- VEX3 Fallback: FMA4, SM3, SM4, SHA512, AVX-VNNI-INT8/16, AVX-IFMA, AVX-NE-CONVERT, CMPccXADD, AMX ----
    .ext_vex3:
        xor ebx, ebx
        movzx ecx, byte [r15 + t.X86Insn.opcode_map]
        movzx r8d, byte [r15 + t.X86Insn.opcode]
        movzx r9d, byte [r15 + t.X86Insn.vex_pp]
        movzx r10d, byte [r15 + t.X86Insn.vex_w]
        cmp ecx, t.MAP_0F38
        je .ext_v3_m2
        cmp ecx, t.MAP_0F3A
        je .ext_v3_m3
        cmp ecx, t.MAP_EVEX_M5
        jne .err_unknown
        // AMX-FP8 (64-bit, W=0, L=0): map5 0xFD
        cmp ebp, 64
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        cmp r8d, 0xFD
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AMX_FP8
        mov eax, tbl.MN_TDPBF8PS
        test r9d, r9d
        jz .ext_amx_tmm3
        mov eax, tbl.MN_TDPHF8PS
        cmp r9d, 1
        je .ext_amx_tmm3
        mov eax, tbl.MN_TDPHBF8PS
        cmp r9d, 2
        je .ext_amx_tmm3
        mov eax, tbl.MN_TDPBHF8PS
        jmp .ext_amx_tmm3

    // -- VEX3 Map 2 (0F38): AMX-COMPLEX/TF32, SM3, SM4, SHA512, AVX-VNNI-INT8/16, AVX-IFMA, AVX-NE-CONVERT, CMPccXADD --
    .ext_v3_m2:
        // CMPccXADD (64-bit, L=0, pp=1, E0..EF): cmp<cc>xadd m32/64, r32/64, r32/64
        cmp r8d, 0xE0
        jb .v3_m2_no_cx
        cmp r8d, 0xEF
        jbe .v3_cmpccxadd
    .v3_m2_no_cx:
        // AVX-IFMA (pp=1, W=1): B4=vpmadd52luq, B5=vpmadd52huq
        cmp r8d, 0xB4
        je .v3_ifma
        cmp r8d, 0xB5
        je .v3_ifma
        // Everything below requires W=0
        test r10d, r10d
        jnz .err_unknown
        // AVX-VNNI-INT8: 50/51 (pp=0/2/3)
        cmp r8d, 0x50
        je .v3_vnni8
        cmp r8d, 0x51
        je .v3_vnni8
        // AVX-VNNI-INT16: D2/D3 (pp=0/1/2)
        cmp r8d, 0xD2
        je .v3_vnni16
        cmp r8d, 0xD3
        je .v3_vnni16
        // SM3 / SM4: DA (pp=0:vsm3msg1, pp=1:vsm3msg2, pp=2:vsm4key4, pp=3:vsm4rnds4)
        cmp r8d, 0xDA
        je .v3_sm34
        // SHA512 (L=1, pp=3): CB=vsha512rnds2, CC=vsha512msg1, CD=vsha512msg2
        cmp r8d, 0xCB
        je .v3_sha512_rnds2
        cmp r8d, 0xCC
        je .v3_sha512_msg1
        cmp r8d, 0xCD
        je .v3_sha512_msg2
        // AVX-NE-CONVERT: 72(pp=2:vcvtneps2bf16), B0(pp=0..3:vcvtne[oe][ph|bf16]2ps), B1(pp=1..2:vbcstne[sh|bf16]2ps)
        cmp r8d, 0x72
        je .v3_ne_ps2bf16
        cmp r8d, 0xB0
        je .v3_ne_b0
        cmp r8d, 0xB1
        je .v3_ne_b1
        // VEX GFNI: CF (pp=1, W=0): vgf2p8mulb
        cmp r8d, 0xCF
        je .v3_gfni_mulb
        // AMX-COMPLEX (6C) & AMX-TF32 (48) (64-bit, L=0)
        cmp ebp, 64
        jne .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        cmp r8d, 0x6C
        je .ext_amx_cplx
        cmp r8d, 0x48
        jne .err_unknown
        cmp r9d, 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AMX_TF32
        mov eax, tbl.MN_TMMULTF32PS
        jmp .ext_amx_tmm3

    .v3_cmpccxadd:
        cmp ebp, 64
        jne .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        cmp r9d, 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_CMPCCXADD
        lea eax, [r8d - 0xE0 + tbl.MN_CMPOXADD]
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        je .err_invalid
        mov ecx, 4
        test r10d, r10d
        jz .v3_cx_sz
        mov ecx, 8
    .v3_cx_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        jmp .finish_ok

    .v3_ifma:
        cmp r9d, 1
        jne .err_unknown
        cmp r10d, 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX_IFMA
        mov eax, 1149               // MN_VPMADD52LUQ
        cmp r8d, 0xB4
        je .ext_ev_vec3_ax
        mov eax, 1150               // MN_VPMADD52HUQ
        jmp .ext_ev_vec3_ax

    .v3_vnni8:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX_VNNI_INT
        cmp r8d, 0x51
        je .v3_vnni8_s
        mov eax, tbl.MN_VPDPBUUD
        test r9d, r9d
        jz .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPBSUD
        cmp r9d, 2
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPBSSD
        cmp r9d, 3
        je .ext_ev_vec3_ax
        jmp .err_unknown
    .v3_vnni8_s:
        mov eax, tbl.MN_VPDPBUUDS
        test r9d, r9d
        jz .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPBSUDS
        cmp r9d, 2
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPBSSDS
        cmp r9d, 3
        je .ext_ev_vec3_ax
        jmp .err_unknown

    .v3_vnni16:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX_VNNI_INT
        cmp r8d, 0xD3
        je .v3_vnni16_s
        mov eax, tbl.MN_VPDPWUUD
        test r9d, r9d
        jz .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPWUSD
        cmp r9d, 1
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPWSUD
        cmp r9d, 2
        je .ext_ev_vec3_ax
        jmp .err_unknown
    .v3_vnni16_s:
        mov eax, tbl.MN_VPDPWUUDS
        test r9d, r9d
        jz .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPWUSDS
        cmp r9d, 1
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VPDPWSUDS
        cmp r9d, 2
        je .ext_ev_vec3_ax
        jmp .err_unknown

    .v3_sm34:
        cmp r9d, 2
        jae .v3_sm4
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SM3
        mov eax, tbl.MN_VSM3MSG1
        test r9d, r9d
        jz .ext_ev_vec3_ax
        mov eax, tbl.MN_VSM3MSG2
        jmp .ext_ev_vec3_ax
    .v3_sm4:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SM4
        mov eax, tbl.MN_VSM4KEY4
        cmp r9d, 2
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VSM4RNDS4
        jmp .ext_ev_vec3_ax

    .v3_sha512_rnds2:
        cmp r9d, 3
        jne .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SHA512
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_VSHA512RNDS2
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .err_invalid
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        mov ecx, 32
        mov esi, t.RC_YMM
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .v3_sha512_msg1:
        cmp r9d, 3
        jne .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SHA512
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_VSHA512MSG1
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .err_invalid
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        mov ecx, 32
        mov esi, t.RC_YMM
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .v3_sha512_msg2:
        cmp r9d, 3
        jne .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SHA512
        mov eax, tbl.MN_VSHA512MSG2
        jmp .ext_ev_vec2_ax

    .v3_ne_ps2bf16:
        cmp r9d, 2
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX_NE_CONVERT
        mov word [r15 + t.X86Insn.mnemonic], 1174   // MN_VCVTNEPS2BF16
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_get_vec_shape
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .v3_ne_b0:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX_NE_CONVERT
        mov eax, tbl.MN_VCVTNEOPH2PS
        test r9d, r9d
        jz .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTNEEPH2PS
        cmp r9d, 1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTNEEBF162PS
        cmp r9d, 2
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTNEOBF162PS
        jmp .ext_ev_vec2_ax

    .v3_ne_b1:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX_NE_CONVERT
        mov eax, tbl.MN_VBCSTNESH2PS
        cmp r9d, 1
        je .v3_ne_b1_go
        mov eax, tbl.MN_VBCSTNEBF162PS
        cmp r9d, 2
        jne .err_unknown
    .v3_ne_b1_go:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        je .err_invalid
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 2
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .v3_gfni_mulb:
        cmp r9d, 1
        jne .err_unknown
        mov eax, 1242               // MN_VGF2P8MULB
        jmp .ext_ev_vec3_ax

    // -- VEX3 Map 3 (0F3A): SM3RNDS2 (DE), VEX GFNI (CE/CF), & AMD FMA4 (48/49/5C..5F/68..6F/78..7F) --
    .ext_v3_m3:
        cmp r9d, 1
        jne .err_unknown
        // VEX GFNI: CE=vgf2p8affineqb, CF=vgf2p8affineinvqb (W=1, pp=1, imm8)
        cmp r8d, 0xCE
        je .v3_gfni_aff
        cmp r8d, 0xCF
        je .v3_gfni_affinv
        // SM3RNDS2: DE (W=0, L=0, pp=1)
        cmp r8d, 0xDE
        jne .v3_fma4
        test r10d, r10d
        jnz .err_unknown
        cmp byte [r15 + t.X86Insn.vex_l], 0
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SM3
        mov eax, tbl.MN_VSM3RNDS2
        jmp .ext_ev_vec3_i8
    .v3_gfni_aff:
        cmp r10d, 1
        jne .err_unknown
        mov eax, 1313               // MN_VGF2P8AFFINEQB
        jmp .ext_ev_vec3_i8
    .v3_gfni_affinv:
        cmp r10d, 1
        jne .err_unknown
        mov eax, 1314               // MN_VGF2P8AFFINEINVQB
        jmp .ext_ev_vec3_i8
    .v3_fma4:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_XOP
        mov eax, tbl.MN_VPERMIL2PS
        cmp r8d, 0x48
        je .xop_vec4
        mov eax, tbl.MN_VPERMIL2PD
        cmp r8d, 0x49
        je .xop_vec4
        cmp r8d, 0x5C
        jb .err_unknown
        cmp r8d, 0x5F
        jbe .v3_fma4_5c
        cmp r8d, 0x68
        jb .err_unknown
        cmp r8d, 0x6F
        jbe .v3_fma4_68
        cmp r8d, 0x78
        jb .err_unknown
        cmp r8d, 0x7F
        jbe .v3_fma4_78
        jmp .err_unknown
    .v3_fma4_5c:
        lea eax, [r8d - 0x5C + tbl.MN_VFMADDSUBPS]
        jmp .xop_vec4
    .v3_fma4_68:
        lea eax, [r8d - 0x68 + tbl.MN_VFMADDPS]
        jmp .xop_vec4
    .v3_fma4_78:
        lea eax, [r8d - 0x78 + tbl.MN_VFNMADDPS]
        jmp .xop_vec4
    .ext_amx_cplx:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AMX_COMPLEX
        mov eax, tbl.MN_TCMMRLFP16PS
        test r9d, r9d
        jz .ext_amx_tmm3
        mov eax, tbl.MN_TCMMIMFP16PS
        cmp r9d, 1
        jne .err_unknown
    .ext_amx_tmm3:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        and ecx, 0xC0
        cmp ecx, 0xC0
        jne .err_invalid
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        // op0 = tmm(reg), op1 = tmm(rm), op2 = tmm(vvvv)
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], cl
        add rdi, t.X86Operand.SIZE
        mov ecx, eax
        and ecx, 7
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], cl
        add rdi, t.X86Operand.SIZE
        movzx ecx, byte [r15 + t.X86Insn.vex_vvvv]
        and ecx, 7
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], cl
        jmp .finish_ok

    // ---- EVEX Fallback: APX BMI1/2, AVX10.2, Xeon Phi ----
    .ext_evex:
        movzx ecx, byte [r15 + t.X86Insn.opcode_map]
        movzx r8d, byte [r15 + t.X86Insn.opcode]
        movzx r9d, byte [r15 + t.X86Insn.vex_pp]
        movzx r10d, byte [r15 + t.X86Insn.vex_w]
        cmp ecx, t.MAP_0F38
        je .ext_ev_m2
        cmp ecx, t.MAP_0F3A
        je .ext_ev_m3
        cmp ecx, t.MAP_EVEX_M5
        je .ext_ev_m5
        cmp ecx, t.MAP_EVEX_M6
        je .ext_ev_m6
        jmp .err_unknown

    // -- EVEX Map 2: APX BMI1/2 + Xeon Phi (ER, PF, 4FMAPS, 4VNNIW) --
    .ext_ev_m2:
        // APX BMI1/2 (64-bit): F2(andn), F5(bzhi/pext/pdep), F6(mulx), F7(shlx/sarx/shrx)
        cmp r8d, 0xF2
        je .ext_apx_andn
        cmp r8d, 0xF5
        je .ext_apx_f5
        cmp r8d, 0xF7
        je .ext_apx_f7
        // Xeon Phi ER: C8(vexp2), CA(vrcp28p), CB(vrcp28s), CC(vrsqrt28p), CD(vrsqrt28s)
        cmp r8d, 0xC8
        je .ext_phi_exp2
        cmp r8d, 0xCA
        je .ext_phi_rcp28p
        cmp r8d, 0xCB
        je .ext_phi_rcp28s
        cmp r8d, 0xCC
        je .ext_phi_rsq28p
        cmp r8d, 0xCD
        je .ext_phi_rsq28s
        // Xeon Phi PF: C6 / C7 (VSIB prefetch)
        cmp r8d, 0xC6
        je .ext_phi_pf
        cmp r8d, 0xC7
        je .ext_phi_pf
        // Xeon Phi 4FMAPS (9A/AA/9B/AB, pp=3, W=0) & 4VNNIW (52/53, pp=3, W=0)
        cmp r8d, 0x9A
        je .ext_phi_4f
        cmp r8d, 0xAA
        je .ext_phi_4f
        cmp r8d, 0x9B
        je .ext_phi_4fs
        cmp r8d, 0xAB
        je .ext_phi_4fs
        cmp r8d, 0x52
        je .ext_phi_4v
        cmp r8d, 0x53
        je .ext_phi_4v
        // AVX10.2 / EVEX SM3, SM4, AVX-VNNI-INT8/16 (W=0)
        test r10d, r10d
        jnz .err_unknown
        cmp r8d, 0x50
        je .v3_vnni8
        cmp r8d, 0x51
        je .v3_vnni8
        cmp r8d, 0xD2
        je .v3_vnni16
        cmp r8d, 0xD3
        je .v3_vnni16
        cmp r8d, 0xDA
        je .ext_ev_sm34
        // AVX10.2 FP8 BF8 (map 2 0x74, W=0): pp=3 vcvt2ph2bf8, pp=2 vcvtph2bf8, pp=0 vcvtbiasph2bf8
        cmp r8d, 0x74
        je .ext_ev_m2_74
        // AVX10.2 vcvt2ps2phx (map 2 0x67, pp=1, W=0)
        cmp r8d, 0x67
        je .ext_ev_m2_67
        jmp .err_unknown

    .ext_ev_m2_67:
        cmp r9d, 1
        jne .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX10_2
        mov eax, tbl.MN_VCVT2PS2PHX
        jmp .ext_ev_vec3_ax

    .ext_ev_m2_74:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX10_2
        mov eax, tbl.MN_VCVT2PH2BF8
        cmp r9d, 3
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VCVTPH2BF8
        cmp r9d, 2
        je .ext_ev_half_vec2
        mov eax, tbl.MN_VCVTBIASPH2BF8
        test r9d, r9d
        jz .ext_ev_half_vec3
        jmp .err_unknown

    .ext_ev_half_vec2:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        // dst = half-width vec (L=2->ymm, L=1/0->xmm), src = full-width vec
        mov esi, t.RC_XMM
        mov ecx, 16
        cmp byte [r15 + t.X86Insn.vex_l], 2
        jne .ehv2_dst
        mov esi, t.RC_YMM
        mov ecx, 32
    .ehv2_dst:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_get_vec_shape
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .ext_ev_half_vec3:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov esi, t.RC_XMM
        mov ecx, 16
        cmp byte [r15 + t.X86Insn.vex_l], 2
        jne .ehv3_dst
        mov esi, t.RC_YMM
        mov ecx, 32
    .ehv3_dst:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_get_vec_shape
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .ext_ev_full_half2:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_XMM
        mov ecx, 16
        cmp byte [r15 + t.X86Insn.vex_l], 2
        jne .efh2_src
        mov esi, t.RC_YMM
        mov ecx, 32
    .efh2_src:
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .ext_ev_sm34:
        cmp r9d, 2
        jae .v3_sm4
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SM3
        mov eax, tbl.MN_VSM3MSG1
        test r9d, r9d
        jz .ext_ev_vec3_ax
        mov eax, tbl.MN_VSM3MSG2
        jmp .ext_ev_vec3_ax

    .ext_apx_andn:
        cmp ebp, 64
        jne .err_unknown
        test r9d, r9d
        jnz .err_unknown
        mov word [r15 + t.X86Insn.mnemonic], 918    // MN_ANDN
        jmp .ext_apx_bmi_3op
    .ext_apx_f5:
        cmp ebp, 64
        jne .err_unknown
        mov eax, 920                                // BZHI (pp=0)
        test r9d, r9d
        jz .ext_apx_bmi_rev
        mov eax, 924                                // PEXT (pp=2)
        cmp r9d, 2
        je .ext_apx_bmi_3op_ax
        mov eax, 925                                // PDEP (pp=3)
        cmp r9d, 3
        jne .err_unknown
        jmp .ext_apx_bmi_3op_ax
    .ext_apx_f7:
        cmp ebp, 64
        jne .err_unknown
        mov eax, 927                                // SHLX (pp=1)
        cmp r9d, 1
        je .ext_apx_bmi_rev
        mov eax, 928                                // SARX (pp=2)
        cmp r9d, 2
        je .ext_apx_bmi_rev
        mov eax, 929                                // SHRX (pp=3)
        cmp r9d, 3
        jne .err_unknown
    .ext_apx_bmi_rev:
        // op reg, rm, vvvv (bzhi/shlx/sarx/shrx)
        mov word [r15 + t.X86Insn.mnemonic], ax
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_APX
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_EVEX_M4
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jz .ext_bmir_sz
        mov ecx, 8
    .ext_bmir_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        jmp .finish_ok
    .ext_apx_bmi_3op_ax:
        mov word [r15 + t.X86Insn.mnemonic], ax
    .ext_apx_bmi_3op:
        // op reg, vvvv, rm (andn/pext/pdep)
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_APX
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_EVEX_M4
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jz .ext_bmi3_sz
        mov ecx, 8
    .ext_bmi3_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        add rdi, t.X86Operand.SIZE
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    // -- Xeon Phi ER --
    .ext_phi_exp2:
        cmp r9d, 1
        jne .err_unknown
        mov eax, tbl.MN_VEXP2PS
        test r10d, r10d
        jz .ext_phi_2op
        mov eax, tbl.MN_VEXP2PD
        jmp .ext_phi_2op
    .ext_phi_rcp28p:
        cmp r9d, 1
        jne .err_unknown
        mov eax, tbl.MN_VRCP28PS
        test r10d, r10d
        jz .ext_phi_2op
        mov eax, tbl.MN_VRCP28PD
        jmp .ext_phi_2op
    .ext_phi_rsq28p:
        cmp r9d, 1
        jne .err_unknown
        mov eax, tbl.MN_VRSQRT28PS
        test r10d, r10d
        jz .ext_phi_2op
        mov eax, tbl.MN_VRSQRT28PD
    .ext_phi_2op:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX512ER
        mov word [r15 + t.X86Insn.mnemonic], ax
        jmp .ext_ev_vec2
    .ext_phi_rcp28s:
        cmp r9d, 1
        jne .err_unknown
        mov eax, tbl.MN_VRCP28SS
        test r10d, r10d
        jz .ext_phi_3s
        mov eax, tbl.MN_VRCP28SD
        jmp .ext_phi_3s
    .ext_phi_rsq28s:
        cmp r9d, 1
        jne .err_unknown
        mov eax, tbl.MN_VRSQRT28SS
        test r10d, r10d
        jz .ext_phi_3s
        mov eax, tbl.MN_VRSQRT28SD
    .ext_phi_3s:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX512ER
        mov word [r15 + t.X86Insn.mnemonic], ax
        jmp .ext_ev_s3

    // -- Xeon Phi PF (VSIB gather/scatter prefetch: C6/C7 /1,/2,/5,/6) --
    .ext_phi_pf:
        cmp r9d, 1
        jne .err_unknown
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7                          // reg_ext: 1=gpf0, 2=gpf1, 5=spf0, 6=spf1
        xor edx, edx
        cmp ecx, 1
        je .ext_pf_m
        mov edx, 4
        cmp ecx, 2
        je .ext_pf_m
        mov edx, 8
        cmp ecx, 5
        je .ext_pf_m
        mov edx, 12
        cmp ecx, 6
        jne .err_unknown
    .ext_pf_m:
        // idx = edx + (op==C7 ? 1 : 0) + (W ? 2 : 0)
        cmp r8d, 0xC7
        jne .ext_pf_d
        add edx, 1
    .ext_pf_d:
        test r10d, r10d
        jz .ext_pf_s
        add edx, 2
    .ext_pf_s:
        add edx, tbl.MN_VGATHERPF0DPS
        mov word [r15 + t.X86Insn.mnemonic], dx
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX512PF
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 1
        mov byte [rdi + t.X86Operand.mem_flags], t.MEM_VSIB_ZMM
        mov ecx, 4
        test r10d, r10d
        jz .ext_pf_msz
        mov ecx, 8
    .ext_pf_msz:
        mov esi, t.RC_ZMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    // -- Xeon Phi 4FMAPS & 4VNNIW (pp=3, W=0): zmm, zmm(vvvv), m128 --
    .ext_phi_4f:
        cmp r9d, 3
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX512_4FMAPS
        mov eax, tbl.MN_V4FMADDPS
        cmp r8d, 0x9A
        je .ext_phi_4m128
        mov eax, tbl.MN_V4FNMADDPS
        jmp .ext_phi_4m128
    .ext_phi_4fs:
        cmp r9d, 3
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX512_4FMAPS
        mov eax, tbl.MN_V4FMADDSS
        cmp r8d, 0x9B
        je .ext_phi_4m128
        mov eax, tbl.MN_V4FNMADDSS
        jmp .ext_phi_4m128
    .ext_phi_4v:
        cmp r9d, 3
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX512_4VNNIW
        mov eax, tbl.MN_VP4DPWSSD
        cmp r8d, 0x52
        je .ext_phi_4m128
        mov eax, tbl.MN_VP4DPWSSDS
    .ext_phi_4m128:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    // -- EVEX Map 3: AVX10.2 VMINMAX* (0x52/0x53) & EVEX SM3RNDS2 (0xDE) --
    .ext_ev_m3:
        cmp r8d, 0x52
        je .ext_a10_mm_p
        cmp r8d, 0x53
        je .ext_a10_mm_s
        cmp r8d, 0xDE
        jne .err_unknown
        cmp r9d, 1
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_SM3
        mov eax, tbl.MN_VSM3RNDS2
        jmp .ext_ev_vec3_i8
    .ext_a10_mm_p:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX10_2
        // pp=0,W=0 -> vminmaxph; pp=1,W=0 -> vminmaxps; pp=1,W=1 -> vminmaxpd; pp=3,W=0 -> vminmaxbf16
        mov eax, tbl.MN_VMINMAXPH
        test r9d, r9d
        jz .ext_a10_mmp_w0
        cmp r9d, 1
        je .ext_a10_mmp_pspd
        cmp r9d, 3
        jne .err_unknown
        mov eax, tbl.MN_VMINMAXBF16
    .ext_a10_mmp_w0:
        test r10d, r10d
        jnz .err_unknown
        jmp .ext_ev_vec3_i8
    .ext_a10_mmp_pspd:
        mov eax, tbl.MN_VMINMAXPS
        test r10d, r10d
        jz .ext_ev_vec3_i8
        mov eax, tbl.MN_VMINMAXPD
        jmp .ext_ev_vec3_i8
    .ext_a10_mm_s:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX10_2
        mov eax, tbl.MN_VMINMAXSH
        test r9d, r9d
        jz .ext_a10_mms_w0
        cmp r9d, 1
        jne .err_unknown
        mov eax, tbl.MN_VMINMAXSS
        test r10d, r10d
        jz .ext_ev_s3_i8
        mov eax, tbl.MN_VMINMAXSD
        jmp .ext_ev_s3_i8
    .ext_a10_mms_w0:
        test r10d, r10d
        jnz .err_unknown
        jmp .ext_ev_s3_i8

    // -- EVEX Map 5: AVX10.2 saturating converts, FP8 converts & BF16 ops --
    .ext_ev_m5:
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX10_2
        // AVX10.2 FP8 converts (W=0): 0x74 (bf8s), 0x18 (hf8), 0x1B (hf8s), 0x1E (hf82ph)
        test r10d, r10d
        jnz .ext_ev_m5_notfp8
        cmp r8d, 0x74
        je .ext_m5_fp8_74
        cmp r8d, 0x18
        je .ext_m5_fp8_18
        cmp r8d, 0x1B
        je .ext_m5_fp8_1b
        cmp r8d, 0x1E
        je .ext_m5_fp8_1e
    .ext_ev_m5_notfp8:
        // 0x2F (pp=1, W=0): vcomisbf16 xmm, xmm/m16
        cmp r8d, 0x2F
        je .ext_a10_comisbf16
        // 0x58/59/5C/5D/5E/5F (pp=1, W=0): vadd/mul/sub/min/div/max bf16 (3-op vec)
        cmp r8d, 0x58
        je .ext_a10_bf16_3
        cmp r8d, 0x59
        je .ext_a10_bf16_3
        cmp r8d, 0x5C
        je .ext_a10_bf16_3
        cmp r8d, 0x5D
        je .ext_a10_bf16_3
        cmp r8d, 0x5E
        je .ext_a10_bf16_3
        cmp r8d, 0x5F
        je .ext_a10_bf16_3
        // 0x51 (pp=1, W=0): vsqrtbf16 (2-op vec)
        cmp r8d, 0x51
        je .ext_a10_sqrtbf16
        // 0x68/69/6A/6B: vcvtt*2ibs / vcvt*2ibs / vcvtt*2iubs / vcvt*2iubs
        cmp r8d, 0x68
        je .ext_a10_ibs
        cmp r8d, 0x69
        je .ext_a10_ibs
        cmp r8d, 0x6A
        je .ext_a10_ibs
        cmp r8d, 0x6B
        je .ext_a10_ibs
        // 0x6C/6D: vcvttpd2udqs/vcvttpd2dqs/vcvttps2udqs/vcvttps2dqs & vcvttss/sd2sis/usis
        cmp r8d, 0x6C
        je .ext_a10_dqs_sis
        cmp r8d, 0x6D
        je .ext_a10_dqs_sis
        jmp .err_unknown

    .ext_a10_comisbf16:
        cmp r9d, 1
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_VCOMISBF16
        jmp .ext_ev_s2
    .ext_a10_sqrtbf16:
        cmp r9d, 1
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        mov word [r15 + t.X86Insn.mnemonic], tbl.MN_VSQRTBF16
        jmp .ext_ev_vec2
    .ext_a10_bf16_3:
        cmp r9d, 1
        jne .err_unknown
        test r10d, r10d
        jnz .err_unknown
        mov eax, tbl.MN_VADDBF16
        cmp r8d, 0x58
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VMULBF16
        cmp r8d, 0x59
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VSUBBF16
        cmp r8d, 0x5C
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VMINBF16
        cmp r8d, 0x5D
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VDIVBF16
        cmp r8d, 0x5E
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VMAXBF16
        jmp .ext_ev_vec3_ax
    .ext_a10_ibs:
        // 0x68(tt_ibs)/0x69(ibs)/0x6A(tt_iubs)/0x6B(iubs)
        // pp=0: ph, pp=1: ps, pp=3: bf16 (W=0)
        test r10d, r10d
        jnz .err_unknown
        cmp r8d, 0x68
        je .ext_ibs_68
        cmp r8d, 0x69
        je .ext_ibs_69
        cmp r8d, 0x6A
        je .ext_ibs_6a
        // 0x6B: vcvt*2iubs
        mov eax, tbl.MN_VCVTPH2IUBS
        test r9d, r9d
        jz .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTPS2IUBS
        cmp r9d, 1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTBF162IUBS
        cmp r9d, 3
        je .ext_ev_vec2_ax
        jmp .err_unknown
    .ext_ibs_68:
        mov eax, tbl.MN_VCVTTPH2IBS
        test r9d, r9d
        jz .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTTPS2IBS
        cmp r9d, 1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTTBF162IBS
        cmp r9d, 3
        je .ext_ev_vec2_ax
        jmp .err_unknown
    .ext_ibs_69:
        mov eax, tbl.MN_VCVTPH2IBS
        test r9d, r9d
        jz .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTPS2IBS
        cmp r9d, 1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTBF162IBS
        cmp r9d, 3
        je .ext_ev_vec2_ax
        jmp .err_unknown
    .ext_ibs_6a:
        mov eax, tbl.MN_VCVTTPH2IUBS
        test r9d, r9d
        jz .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTTPS2IUBS
        cmp r9d, 1
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTTBF162IUBS
        cmp r9d, 3
        je .ext_ev_vec2_ax
        jmp .err_unknown

    .ext_a10_dqs_sis:
        // pp=2(F3): vcvttss2usis(6C)/vcvttss2sis(6D) -> gp, xmm/m32
        // pp=3(F2): vcvttsd2usis(6C)/vcvttsd2sis(6D) -> gp, xmm/m64
        // pp=0(NP), W=1: vcvttpd2udqs(6C)/vcvttpd2dqs(6D) -> half-vec, full-vec
        // pp=0(NP), W=0: vcvttps2udqs(6C)/vcvttps2dqs(6D) -> full-vec, full-vec
        cmp r9d, 2
        jae .ext_a10_sis
        test r9d, r9d
        jnz .err_unknown
        test r10d, r10d
        jnz .ext_a10_pd2dqs
        mov eax, tbl.MN_VCVTTPS2UDQS
        cmp r8d, 0x6C
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VCVTTPS2DQS
        jmp .ext_ev_vec2_ax
    .ext_a10_pd2dqs:
        mov eax, tbl.MN_VCVTTPD2UDQS
        cmp r8d, 0x6C
        je .ext_a10_half_dst
        mov eax, tbl.MN_VCVTTPD2DQS
    .ext_a10_half_dst:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape             // esi=full RC, ecx=full size
        push rsi
        push rcx
        cmp ecx, 16
        je .ext_hd_128
        shr ecx, 1
        sub esi, 1
    .ext_hd_128:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_vec_reg
        pop rcx
        pop rsi
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok
    .ext_a10_sis:
        // gp, xmm/m
        cmp r9d, 2
        je .ext_a10_ss2sis
        mov eax, tbl.MN_VCVTTSD2USIS
        cmp r8d, 0x6C
        je .ext_a10_sis_go
        mov eax, tbl.MN_VCVTTSD2SIS
        jmp .ext_a10_sis_go
    .ext_a10_ss2sis:
        mov eax, tbl.MN_VCVTTSS2USIS
        cmp r8d, 0x6C
        je .ext_a10_sis_go
        mov eax, tbl.MN_VCVTTSS2SIS
    .ext_a10_sis_go:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 4
        test r10d, r10d
        jz .ext_sis_sz
        mov ecx, 8
    .ext_sis_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_gp_reg
        add rdi, t.X86Operand.SIZE
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok

    .ext_m5_fp8_74:
        mov eax, tbl.MN_VCVT2PH2BF8S
        cmp r9d, 3
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VCVTPH2BF8S
        cmp r9d, 2
        je .ext_ev_half_vec2
        mov eax, tbl.MN_VCVTBIASPH2BF8S
        test r9d, r9d
        jz .ext_ev_half_vec3
        jmp .err_unknown
    .ext_m5_fp8_18:
        mov eax, tbl.MN_VCVT2PH2HF8
        cmp r9d, 3
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VCVTPH2HF8
        cmp r9d, 2
        je .ext_ev_half_vec2
        mov eax, tbl.MN_VCVTBIASPH2HF8
        test r9d, r9d
        jz .ext_ev_half_vec3
        jmp .err_unknown
    .ext_m5_fp8_1b:
        mov eax, tbl.MN_VCVT2PH2HF8S
        cmp r9d, 3
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VCVTPH2HF8S
        cmp r9d, 2
        je .ext_ev_half_vec2
        mov eax, tbl.MN_VCVTBIASPH2HF8S
        test r9d, r9d
        jz .ext_ev_half_vec3
        jmp .err_unknown
    .ext_m5_fp8_1e:
        cmp r9d, 3
        jne .err_unknown
        mov eax, tbl.MN_VCVTHF82PH
        jmp .ext_ev_full_half2

    // -- EVEX Map 6: AVX10.2 BF16 FMA/RCP/RSQRT/GETEXP/SCALEF (pp=0, W=0) --
    .ext_ev_m6:
        test r9d, r9d
        jnz .err_unknown
        test r10d, r10d
        jnz .err_unknown
        or dword [r15 + t.X86Insn.feature_ext], t.FEAT2_AVX10_2
        mov eax, tbl.MN_VFMADD132BF16
        cmp r8d, 0x98
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFMADD213BF16
        cmp r8d, 0xA8
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFMADD231BF16
        cmp r8d, 0xB8
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFMSUB132BF16
        cmp r8d, 0x9A
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFMSUB213BF16
        cmp r8d, 0xAA
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFMSUB231BF16
        cmp r8d, 0xBA
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFNMADD132BF16
        cmp r8d, 0x9C
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFNMADD213BF16
        cmp r8d, 0xAC
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFNMADD231BF16
        cmp r8d, 0xBC
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFNMSUB132BF16
        cmp r8d, 0x9E
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFNMSUB213BF16
        cmp r8d, 0xAE
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VFNMSUB231BF16
        cmp r8d, 0xBE
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VSCALEFBF16
        cmp r8d, 0x2C
        je .ext_ev_vec3_ax
        mov eax, tbl.MN_VGETEXPBF16
        cmp r8d, 0x42
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VRCPBF16
        cmp r8d, 0x4C
        je .ext_ev_vec2_ax
        mov eax, tbl.MN_VRSQRTBF16
        cmp r8d, 0x4E
        je .ext_ev_vec2_ax
        jmp .err_unknown

    // -- Shared EVEX fallback emitters --
    .ext_ev_vec2_ax:
        mov word [r15 + t.X86Insn.mnemonic], ax
    .ext_ev_vec2:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok
    .ext_ev_vec3_ax:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok
    .ext_ev_vec3_i8:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 4
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        jmp .finish_ok
    .ext_ev_s2:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 16
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 2
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok
    .ext_ev_s3:
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 16
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 3
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        jmp .finish_ok
    .ext_ev_s3_i8:
        mov word [r15 + t.X86Insn.mnemonic], ax
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, 16
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [r15 + t.X86Insn.op_count], 4
        call _dec_set_modrm_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_set_vvvv_vec_reg
        add rdi, t.X86Operand.SIZE
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .ret_err_edx
        add rdi, t.X86Operand.SIZE
        call _dec_read_u8
        test edx, edx
        jnz .ret_err_edx
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        jmp .finish_ok

    .err_truncated:
        mov edx, t.X86_ERR_TRUNCATED
        jmp .ret_err_edx
    .err_unknown:
        mov edx, t.X86_ERR_UNKNOWN
        jmp .ret_err_edx
    .err_invalid:
        mov edx, t.X86_ERR_INVALID
        jmp .ret_err_edx
    .err_bad_ctx:
        mov edx, t.X86_ERR_BAD_CTX
    .ret_err_edx:
        mov byte [r15 + t.X86Insn.status], dl
        mov byte [r15 + t.X86Insn.length], 0
        mov eax, edx
        jmp .epilogue

    .bad_ctx_null:
        mov eax, t.X86_ERR_BAD_CTX
    .epilogue:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // =========================================================================
    // Internal Helpers (called within x86_decode; preserve rbx,rbp,r12..r15,rdi,rsi,rcx)
    // =========================================================================

    // .read_u8 -> eax=u8, edx=0 or X86_ERR_*
    _dec_read_u8:
        cmp r14, 15
        jae .ru_inv
        cmp r14, r13
        jae .ru_trunc
        movzx eax, byte [r12 + r14]
        add r14, 1
        xor edx, edx
        ret
    .ru_inv:
        xor eax, eax
        mov edx, t.X86_ERR_INVALID
        ret
    .ru_trunc:
        xor eax, eax
        mov edx, t.X86_ERR_TRUNCATED
        ret

    // .read_u16 -> eax=u16, edx=0 or err
    _dec_read_u16:
        lea rdx, [r14 + 2]
        cmp rdx, 15
        ja .inv
        cmp rdx, r13
        ja .trunc
        movzx eax, word [r12 + r14]
        add r14, 2
        xor edx, edx
        ret
    .inv:
        xor eax, eax
        mov edx, t.X86_ERR_INVALID
        ret
    .trunc:
        xor eax, eax
        mov edx, t.X86_ERR_TRUNCATED
        ret

    // .read_u32 -> eax=u32, edx=0 or err
    _dec_read_u32:
        lea rdx, [r14 + 4]
        cmp rdx, 15
        ja .inv
        cmp rdx, r13
        ja .trunc
        mov eax, dword [r12 + r14]
        add r14, 4
        xor edx, edx
        ret
    .inv:
        xor eax, eax
        mov edx, t.X86_ERR_INVALID
        ret
    .trunc:
        xor eax, eax
        mov edx, t.X86_ERR_TRUNCATED
        ret

    // .read_u64 -> rax=u64, edx=0 or err
    _dec_read_u64:
        lea rdx, [r14 + 8]
        cmp rdx, 15
        ja .inv
        cmp rdx, r13
        ja .trunc
        mov rax, qword [r12 + r14]
        add r14, 8
        xor edx, edx
        ret
    .inv:
        xor eax, eax
        mov edx, t.X86_ERR_INVALID
        ret
    .trunc:
        xor eax, eax
        mov edx, t.X86_ERR_TRUNCATED
        ret

    // .read_imm8_op(rdi=op*) -> edx=err
    _dec_read_imm8_op:
        call _dec_read_u8
        test edx, edx
        jnz .rio_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
    .rio_ret:
        ret

    // .read_imm8_sext_op(rdi=op*) -> edx=err (sign-extended to osize)
    _dec_read_imm8_sext_op:
        call _dec_read_u8
        test edx, edx
        jnz .riso_ret
        movsx rax, al
        cmp byte [r15 + t.X86Insn.osize], 8
        je .riso_st
        cmp byte [r15 + t.X86Insn.osize], 2
        je .riso_16
        mov eax, eax
        jmp .riso_st
    .riso_16:
        and eax, 0xFFFF
    .riso_st:
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
    .riso_ret:
        ret

    // .read_immz_op(rdi=op*) -> edx=err (16-bit if osize==2, else 32-bit sign-ext to 64 if osize==8)
    _dec_read_immz_op:
        cmp byte [r15 + t.X86Insn.osize], 2
        je .riz_16
        call _dec_read_u32
        test edx, edx
        jnz .riz_ret
        cmp byte [r15 + t.X86Insn.osize], 8
        jne .riz_32
        movsxd rax, eax
    .riz_32:
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 4
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
    .riz_ret:
        ret
    .riz_16:
        call _dec_read_u16
        test edx, edx
        jnz .riz_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 2
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        ret

    // .read_moffs_op(rdi=op*, ecx=mem_sz) -> edx=err
    _dec_read_moffs_op:
        movzx eax, byte [r15 + t.X86Insn.asize]
        mov byte [rdi + t.X86Operand.kind], t.OP_MEM
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.mem_base], t.REG_NONE
        mov byte [rdi + t.X86Operand.mem_index], t.REG_NONE
        mov byte [rdi + t.X86Operand.mem_asize], al
        movzx r8d, byte [r15 + t.X86Insn.seg_override]
        mov byte [rdi + t.X86Operand.mem_seg], r8b
        mov byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        cmp al, 8
        je .rmo_64
        cmp al, 4
        je .rmo_32
        call _dec_read_u16
        test edx, edx
        jnz .rmo_ret
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        ret
    .rmo_32:
        call _dec_read_u32
        test edx, edx
        jnz .rmo_ret
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        ret
    .rmo_64:
        call _dec_read_u64
        test edx, edx
        jnz .rmo_ret
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
    .rmo_ret:
        ret

    // .set_gp_reg(rdi=op*, eax=reg_id, ecx=size)
    _dec_set_gp_reg:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [rdi + t.X86Operand.reg_class], t.RC_GP
        cmp cl, 1
        jne .sgr_ret
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX | t.PFX_REX2 | t.PFX_EVEX
        jnz .sgr_ret
        cmp al, 4
        jb .sgr_ret
        cmp al, 7
        ja .sgr_ret
        mov byte [rdi + t.X86Operand.reg_class], t.RC_GP_HI
    .sgr_ret:
        ret

    // .set_opreg(rdi=op*, ecx=size): reg_id = (opcode & 7) | (REX.B<<3) | (APX.B4<<4)
    _dec_set_opreg:
        movzx eax, byte [r15 + t.X86Insn.opcode]
        and eax, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_B
        jz .sor_1
        or eax, 8
    .sor_1:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_APX_B4
        jz .sor_2
        or eax, 16
    .sor_2:
        jmp _dec_set_gp_reg

    // .set_modrm_gp_reg(rdi=op*, ecx=size)
    _dec_set_modrm_gp_reg:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
        jz .smgr_1
        or eax, 8
    .smgr_1:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_RP
        jz .smgr_2
        or eax, 16
    .smgr_2:
        jmp _dec_set_gp_reg

    // .set_modrm_vec_reg(rdi=op*, esi=reg_class, ecx=size)
    _dec_set_modrm_vec_reg:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_REX_R
        jz .smvr_1
        or eax, 8
    .smvr_1:
        test edx, t.PFX_EVEX_RP
        jz .smvr_2
        or eax, 16
    .smvr_2:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        ret

    // .set_vvvv_vec_reg(rdi=op*, esi=reg_class, ecx=size)
    _dec_set_vvvv_vec_reg:
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        ret

    // .set_modrm_mm_reg(rdi=op*)
    _dec_set_modrm_mm_reg:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 8
        mov byte [rdi + t.X86Operand.reg_class], t.RC_MM
        mov byte [rdi + t.X86Operand.reg_id], al
        ret

    // .set_modrm_k_reg(rdi=op*)
    _dec_set_modrm_k_reg:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
    _dec_set_k_reg:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 2
        mov byte [rdi + t.X86Operand.reg_class], t.RC_K
        mov byte [rdi + t.X86Operand.reg_id], al
        ret

    // .set_st_reg(rdi=op*, eax=st_idx)
    _dec_set_st_reg:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 10
        mov byte [rdi + t.X86Operand.reg_class], t.RC_ST
        mov byte [rdi + t.X86Operand.reg_id], al
        ret

    // =========================================================================
    // .decode_modrm_rm(rdi=op*, ecx=size, esi=reg_class) -> edx=err
    // Preserves rdi, ecx, esi!
    // =========================================================================
    _dec_decode_modrm_rm:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        mov r8d, eax
        shr r8d, 6                  // mod (0..3)
        and eax, 7                  // rm  (0..7)
        cmp r8d, 3
        jne .dmr_mem

        // Register operand (mod == 3)
        mov edx, dword [r15 + t.X86Insn.prefixes]
        cmp esi, t.RC_MM
        je .dmr_reg_raw
        cmp esi, t.RC_K
        je .dmr_reg_raw
        cmp esi, t.RC_ST
        je .dmr_reg_raw
        test edx, t.PFX_REX_B
        jz .dmr_reg_nb
        or eax, 8
    .dmr_reg_nb:
        // For EVEX vector regs, X bit extends rm[4]
        cmp esi, t.RC_XMM
        jb .dmr_reg_gp
        test edx, t.PFX_EVEX
        jz .dmr_reg_raw
        test edx, t.PFX_REX_X
        jz .dmr_reg_raw
        or eax, 16
        jmp .dmr_reg_raw
    .dmr_reg_gp:
        test edx, t.PFX_APX_B4
        jz .dmr_reg_gp_go
        or eax, 16
    .dmr_reg_gp_go:
        call _dec_set_gp_reg
        xor edx, edx
        ret
    .dmr_reg_raw:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        xor edx, edx
        ret

    .dmr_mem:
        mov byte [rdi + t.X86Operand.kind], t.OP_MEM
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.mem_base], t.REG_NONE
        mov byte [rdi + t.X86Operand.mem_index], t.REG_NONE
        mov byte [rdi + t.X86Operand.mem_scale], 0
        movzx r9d, byte [r15 + t.X86Insn.seg_override]
        mov byte [rdi + t.X86Operand.mem_seg], r9b
        movzx r9d, byte [r15 + t.X86Insn.asize]
        mov byte [rdi + t.X86Operand.mem_asize], r9b

        // EVEX broadcast flag, element mem size override, and {1toN} count
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_B
        jz .dmr_nbcast
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_BCAST
        mov r10, rbx
        shr r10, 52
        test r10b, t.EV_BCAST
        jz .dmr_nbcast
        // Compute element size in r11d: 2 if EV_FP16, 8 if EV_ELEM64, 4 if EV_ELEM32, else vex_w?8:4
        mov r11d, 2
        test r10b, t.EV_FP16
        jnz .dmr_bc_have_e
        mov r11d, 8
        test r10b, t.EV_ELEM64
        jnz .dmr_bc_have_e
        mov r11d, 4
        test r10b, t.EV_ELEM32
        jnz .dmr_bc_have_e
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .dmr_bc_have_e
        mov r11d, 8
    .dmr_bc_have_e:
        mov byte [rdi + t.X86Operand.size], r11b
        // Broadcast factor N = (tup==TUP_HV ? VL/2 : (tup==TUP_QVM ? VL/4 : VL)) / elem
        push rcx
        movzx ecx, byte [r15 + t.X86Insn.vex_l]
        mov r10d, 16
        shl r10d, cl
        pop rcx
        mov rdx, rbx
        shr rdx, 48
        and edx, 0x0F
        cmp edx, t.TUP_HV
        jne .dmr_bc_not_hv
        shr r10d, 1
        jmp .dmr_bc_div
    .dmr_bc_not_hv:
        cmp edx, t.TUP_QVM
        jne .dmr_bc_div
        shr r10d, 2
    .dmr_bc_div:
        cmp r11d, 2
        je .dmr_bc_d2
        cmp r11d, 4
        je .dmr_bc_d4
        shr r10d, 3
        jmp .dmr_bc_st
    .dmr_bc_d2:
        shr r10d, 1
        jmp .dmr_bc_st
    .dmr_bc_d4:
        shr r10d, 2
    .dmr_bc_st:
        mov byte [r15 + t.X86Insn.evex_bcast], r10b
    .dmr_nbcast:
        cmp r9d, 2
        je .dmr_mem16

        // 32/64-bit addressing
        cmp eax, 4
        je .dmr_sib
        cmp eax, 5
        jne .dmr_base_only
        test r8d, r8d
        jnz .dmr_base_only

        // mod==0, rm==5: disp32 (RIP-relative in 64-bit mode!)
        call _dec_read_u32
        test edx, edx
        jnz .dmr_ret
        movsxd rax, eax
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        cmp ebp, 64
        jne .dmr_ok
        mov byte [rdi + t.X86Operand.mem_base], t.REG_RIP
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_RIP_REL
        jmp .dmr_ok

    .dmr_base_only:
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_REX_B
        jz .dmr_bo_nb
        or eax, 8
    .dmr_bo_nb:
        test edx, t.PFX_APX_B4
        jz .dmr_bo_nb4
        or eax, 16
    .dmr_bo_nb4:
        mov byte [rdi + t.X86Operand.mem_base], al
        jmp .dmr_disp32_64

    .dmr_sib:
        call _dec_read_u8
        test edx, edx
        jnz .dmr_ret
        or dword [r15 + t.X86Insn.prefixes], t.PFX_SIB
        // scale = 1 << (sib >> 6)
        mov r9d, eax
        shr r9d, 6
        mov r10d, 1
        push rcx
        mov cl, r9b
        shl r10d, cl
        pop rcx
        // index = ((sib >> 3) & 7) | (REX.X << 3) | (APX.X4 << 4)
        mov r9d, eax
        shr r9d, 3
        and r9d, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_X
        jz .dmr_sib_nx
        or r9d, 8
    .dmr_sib_nx:
        // Check VSIB
        movzx r11d, byte [rdi + t.X86Operand.mem_flags]
        and r11d, t.MEM_VSIB_XMM | t.MEM_VSIB_YMM | t.MEM_VSIB_ZMM
        test r11d, r11d
        jnz .dmr_vsib_idx
        test dword [r15 + t.X86Insn.prefixes], t.PFX_APX_X4
        jz .dmr_sib_nx4
        or r9d, 16
    .dmr_sib_nx4:
        cmp r9d, 4                  // RSP/ESP means no index
        je .dmr_sib_noidx
        mov byte [rdi + t.X86Operand.mem_index], r9b
        mov byte [rdi + t.X86Operand.mem_scale], r10b
        jmp .dmr_sib_noidx
    .dmr_vsib_idx:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_VP
        jz .dmr_vsib_1
        or r9d, 16
    .dmr_vsib_1:
        mov byte [rdi + t.X86Operand.mem_index], r9b
        mov byte [rdi + t.X86Operand.mem_scale], r10b
        or byte [rdi + t.X86Operand.mem_flags], r11b
    .dmr_sib_noidx:
        // base = (sib & 7) | (REX.B << 3)
        and eax, 7
        test r8d, r8d
        jnz .dmr_sib_base
        cmp eax, 5
        jne .dmr_sib_base
        // mod==0 && (sib&7)==5 -> no base, disp32!
        call _dec_read_u32
        test edx, edx
        jnz .dmr_ret
        movsxd rax, eax
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        jmp .dmr_ok
    .dmr_sib_base:
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_REX_B
        jz .dmr_sib_nb
        or eax, 8
    .dmr_sib_nb:
        test edx, t.PFX_APX_B4
        jz .dmr_sib_nb4
        or eax, 16
    .dmr_sib_nb4:
        mov byte [rdi + t.X86Operand.mem_base], al

    .dmr_disp32_64:
        cmp r8d, 1
        je .dmr_d8
        cmp r8d, 2
        je .dmr_d32
        jmp .dmr_ok
    .dmr_d8:
        call _dec_read_u8
        test edx, edx
        jnz .dmr_ret
        movsx rax, al
        // EVEX compressed displacement disp8*N per Intel SDM tuple types
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX
        jz .dmr_d8_store
        mov r9, rbx
        shr r9, 48
        mov r10d, r9d
        and r10d, 0x0F              // tup (0..15)
        test r10d, r10d
        jz .dmr_d8_store
        shr r9d, 4                  // r9d = EV_* flags (bits 52..59)
        // Compute VL = 16 << vex_l in r11d
        push rcx
        movzx ecx, byte [r15 + t.X86Insn.vex_l]
        mov r11d, 16
        shl r11d, cl
        pop rcx
        // Compute elem size in r8d (2/4/8)
        mov r8d, 2
        test r9d, t.EV_FP16
        jnz .dmr_e_ok
        mov r8d, 8
        test r9d, t.EV_ELEM64
        jnz .dmr_e_ok
        mov r8d, 4
        test r9d, t.EV_ELEM32
        jnz .dmr_e_ok
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .dmr_e_ok
        mov r8d, 8
    .dmr_e_ok:
        // Dispatch tuple type -> scale factor N in r11d
        cmp r10d, t.TUP_FV
        je .tup_fv
        cmp r10d, t.TUP_HV
        je .tup_hv
        cmp r10d, t.TUP_FVM
        je .tup_scale               // N = VL (already in r11d)
        cmp r10d, t.TUP_T1S
        je .tup_elem
        cmp r10d, t.TUP_T1S8
        je .dmr_d8_store            // N = 1
        cmp r10d, t.TUP_T1S16
        je .tup_2
        cmp r10d, t.TUP_T1F32
        je .tup_4
        cmp r10d, t.TUP_T1F64
        je .tup_8
        cmp r10d, t.TUP_T2
        je .tup_t2
        cmp r10d, t.TUP_T4
        je .tup_t4
        cmp r10d, t.TUP_T8
        je .tup_32
        cmp r10d, t.TUP_HVM
        je .tup_hvm
        cmp r10d, t.TUP_QVM
        je .tup_qvm
        cmp r10d, t.TUP_OVM
        je .tup_ovm
        // TUP_M128 (15): if EV_MOVDDUP set -> (VL==16 ? 8 : VL), else 16
        test r9d, t.EV_MOVDDUP
        jz .tup_16
        cmp r11d, 16
        jne .tup_scale
        mov r11d, 8
        jmp .tup_scale
    .tup_fv:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_B
        jnz .tup_elem
        jmp .tup_scale              // N = VL
    .tup_hv:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_B
        jnz .tup_elem
    .tup_hvm:
        shr r11d, 1                 // N = VL / 2
        jmp .tup_scale
    .tup_qvm:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX_B
        jnz .tup_qvm_bc
        shr r11d, 2                 // N = VL / 4
        jmp .tup_scale
    .tup_qvm_bc:
        test r9d, t.EV_BCAST
        jnz .tup_elem
        shr r11d, 2
        jmp .tup_scale
    .tup_ovm:
        shr r11d, 3                 // N = VL / 8
        jmp .tup_scale
    .tup_elem:
        mov r11d, r8d
        jmp .tup_scale
    .tup_2:
        mov r11d, 2
        jmp .tup_scale
    .tup_4:
        mov r11d, 4
        jmp .tup_scale
    .tup_8:
        mov r11d, 8
        jmp .tup_scale
    .tup_16:
        mov r11d, 16
        jmp .tup_scale
    .tup_32:
        mov r11d, 32
        jmp .tup_scale
    .tup_t2:
        mov r11d, 8
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .tup_scale
        mov r11d, 16
        jmp .tup_scale
    .tup_t4:
        mov r11d, 16
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .tup_scale
        mov r11d, 32
    .tup_scale:
        imul rax, r11
    .dmr_d8_store:
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        jmp .dmr_ok
    .dmr_d32:
        call _dec_read_u32
        test edx, edx
        jnz .dmr_ret
        movsxd rax, eax
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        jmp .dmr_ok

    .dmr_mem16:
        test r8d, r8d
        jnz .dmr_m16_reg
        cmp eax, 6
        jne .dmr_m16_reg
        // [disp16]
        call _dec_read_u16
        test edx, edx
        jnz .dmr_ret
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        jmp .dmr_ok
    .dmr_m16_reg:
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_RM16
        mov byte [rdi + t.X86Operand.mem_rm16], al
        cmp r8d, 1
        je .dmr_d8
        cmp r8d, 2
        jne .dmr_ok
        call _dec_read_u16
        test edx, edx
        jnz .dmr_ret
        movsx rax, ax
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_HAS_DISP

    .dmr_ok:
        xor edx, edx
    .dmr_ret:
        ret

    // Helper macro-like builder: pack normal desc into rbx:
    //   eax=mnem, ecx=enc, edx=cf, r8d=feat_id, r9d=fl_id, r10d=extra
    _dec_mk_desc:
        and eax, 0xFFF
        or eax, (t.DK_NORMAL << 12)
        shl ecx, 16
        or eax, ecx
        shl edx, 24
        or eax, edx
        mov rbx, rax
        mov rax, r8
        shl rax, 28
        or rbx, rax
        mov rax, r9
        shl rax, 34
        or rbx, rax
        mov rax, r10
        shl rax, 40
        or rbx, rax
        ret


    // Helper: get vector reg class (esi) & byte size (ecx) based on vex_l and EX_SCALAR
    _dec_get_vec_shape:
        mov rax, rbx
        shr rax, 40
        test al, t.EX_SCALAR
        jnz .gvs_scalar
        cmp byte [r15 + t.X86Insn.evex_rc], 0
        jne .gvs_512
        movzx eax, byte [r15 + t.X86Insn.vex_l]
        cmp al, 2
        je .gvs_512
        cmp al, 1
        je .gvs_256
        mov esi, t.RC_XMM
        mov ecx, 16
        ret
    .gvs_256:
        mov esi, t.RC_YMM
        mov ecx, 32
        ret
    .gvs_512:
        mov esi, t.RC_ZMM
        mov ecx, 64
        ret
    .gvs_scalar:
        mov esi, t.RC_XMM
        mov rax, rbx
        shr rax, 52
        test al, t.EV_FP16
        jnz .gvs_sc2
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_pp], 3    // F2 = sd (8B)
        je .gvs_sc8
        cmp byte [r15 + t.X86Insn.vex_pp], 1    // 66 = lpd/hpd (8B)
        je .gvs_sc8
        ret
    .gvs_sc2:
        mov ecx, 2
        ret
    .gvs_sc8:
        mov ecx, 8
        ret



        // 4. Special Opcode Handlers (DK_SPECIAL)
        // =====================================================================
    _dec_special:
        mov eax, ebx
        and eax, 0xFFF
        cmp eax, tbl.SPEC_NOP_90
        je .sp_nop_90
        cmp eax, tbl.SPEC_CBW
        je .sp_cbw
        cmp eax, tbl.SPEC_CWD
        je .sp_cwd
        cmp eax, tbl.SPEC_IRET
        je .sp_iret
        cmp eax, tbl.SPEC_MOVS
        je .sp_movs
        cmp eax, tbl.SPEC_CMPS
        je .sp_cmps
        cmp eax, tbl.SPEC_STOS
        je .sp_stos
        cmp eax, tbl.SPEC_LODS
        je .sp_lods
        cmp eax, tbl.SPEC_SCAS
        je .sp_scas
        cmp eax, tbl.SPEC_INS
        je .sp_ins
        cmp eax, tbl.SPEC_OUTS
        je .sp_outs
        cmp eax, tbl.SPEC_PUSHF
        je .sp_pushf
        cmp eax, tbl.SPEC_POPF
        je .sp_popf
        cmp eax, tbl.SPEC_JCXZ
        je .sp_jcxz
        cmp eax, tbl.SPEC_0F1E
        je .sp_0f1e
        cmp eax, tbl.SPEC_GRP11_B
        je .sp_grp11_b
        cmp eax, tbl.SPEC_GRP11_V
        je .sp_grp11_v
        cmp eax, tbl.SPEC_GRP7
        je .sp_grp7
        cmp eax, tbl.SPEC_GRP15
        je .sp_grp15
        cmp eax, tbl.SPEC_GRP9
        je .sp_grp9
        cmp eax, tbl.SPEC_VZERO
        je .sp_vzero
        cmp eax, tbl.SPEC_MOVD_Q
        je .sp_movd_q
        cmp eax, tbl.SPEC_MOVD_Q_S
        je .sp_movd_q_s
        cmp eax, tbl.SPEC_0F_12
        je .sp_0f_12
        cmp eax, tbl.SPEC_0F_16
        je .sp_0f_16
        cmp eax, tbl.SPEC_0F_D6
        je .sp_0f_d6
        cmp eax, tbl.SPEC_0F_71
        je .sp_0f_71
        cmp eax, tbl.SPEC_0F_72
        je .sp_0f_72
        cmp eax, tbl.SPEC_0F_73
        je .sp_0f_73
        cmp eax, tbl.SPEC_0F_C2
        je .sp_0f_c2
        cmp eax, tbl.SPEC_0F_38_F3
        je .sp_0f_38_f3
        cmp eax, tbl.SPEC_AMX_49
        je .sp_amx_49
        cmp eax, tbl.SPEC_EVEX_71
        je .sp_evex_71
        cmp eax, tbl.SPEC_EVEX_72
        je .sp_evex_72
        cmp eax, tbl.SPEC_EVEX_73
        je .sp_evex_73
        cmp eax, tbl.SPEC_EVEX_12
        je .sp_evex_12
        cmp eax, tbl.SPEC_EVEX_16
        je .sp_evex_16
        cmp eax, tbl.SPEC_X87_D8
        jb .sp_unk
        cmp eax, tbl.SPEC_X87_DF
        jbe .sp_call_x87
        mov edx, t.X86_ERR_UNKNOWN
        ret

    .sp_nop_90:
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_REX_B | t.PFX_APX_B4
        jnz .sp_90_xchg
        test edx, t.PFX_REP
        jnz .sp_90_pause
        mov eax, tbl.MN_NOP
        jmp .sp_none_base
    .sp_90_pause:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, tbl.MN_PAUSE
        jmp .sp_none_base
    .sp_90_xchg:
        mov eax, tbl.MN_XCHG
        mov ecx, tbl.ENC_AX_OPREG
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_none_base:
        xor ecx, ecx
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret

    // Size-variant 0-op mnemonics (osize 2 -> base, 4 -> base+1, 8 -> base+2)
    .sp_cbw:
        mov eax, tbl.MN_CBW
        jmp .sp_osize_3
    .sp_cwd:
        mov eax, tbl.MN_CWD
        jmp .sp_osize_3
    .sp_movs:
        mov eax, tbl.MN_MOVSW
        jmp .sp_osize_3
    .sp_cmps:
        mov eax, tbl.MN_CMPSW
        jmp .sp_osize_3
    .sp_stos:
        mov eax, tbl.MN_STOSW
        jmp .sp_osize_3
    .sp_lods:
        mov eax, tbl.MN_LODSW
        jmp .sp_osize_3
    .sp_scas:
        mov eax, tbl.MN_SCASW
    .sp_osize_3:
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp cl, 2
        je .sp_none_base
        add eax, 1
        cmp cl, 4
        je .sp_none_base
        add eax, 1
        jmp .sp_none_base

    .sp_ins:
        mov eax, tbl.MN_INSW
        cmp byte [r15 + t.X86Insn.osize], 2
        je .sp_none_base
        add eax, 1
        jmp .sp_none_base
    .sp_outs:
        mov eax, tbl.MN_OUTSW
        cmp byte [r15 + t.X86Insn.osize], 2
        je .sp_none_base
        add eax, 1
        jmp .sp_none_base

    .sp_iret:
        mov eax, tbl.MN_IRET
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp cl, 2
        je .sp_iret_mk
        add eax, 1
        cmp cl, 4
        je .sp_iret_mk
        add eax, 1
    .sp_iret_mk:
        xor ecx, ecx
        mov edx, t.CF_IRET
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_pushf:
        mov eax, tbl.MN_PUSHF
        jmp .sp_d64_3
    .sp_popf:
        mov eax, tbl.MN_POPF
    .sp_d64_3:
        cmp ebp, 64
        je .sp_d64_64
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp cl, 2
        je .sp_none_base
        add eax, 1
        jmp .sp_none_base
    .sp_d64_64:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_OSIZE
        jnz .sp_none_base
        add eax, 2
        jmp .sp_none_base

    .sp_jcxz:
        mov eax, tbl.MN_JCXZ
        movzx ecx, byte [r15 + t.X86Insn.asize]
        cmp cl, 2
        je .sp_jcxz_mk
        add eax, 1
        cmp cl, 4
        je .sp_jcxz_mk
        add eax, 1
    .sp_jcxz_mk:
        mov ecx, tbl.ENC_REL8
        mov edx, t.CF_LOOP
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_DEF64
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_0f1e:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        cmp byte [r15 + t.X86Insn.vex_pp], 2    // F3 prefix?
        jne .sp_0f1e_nop
        cmp al, 0xFA
        je .sp_endbr64
        cmp al, 0xFB
        je .sp_endbr32
    .sp_0f1e_nop:
        mov eax, tbl.MN_NOP
        mov ecx, tbl.ENC_NOP_RM
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_endbr64:
        mov eax, tbl.MN_ENDBR64
        jmp .sp_endbr_mk
    .sp_endbr32:
        mov eax, tbl.MN_ENDBR32
    .sp_endbr_mk:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        xor ecx, ecx
        xor edx, edx
        mov r8d, 27                 // FEAT_CET
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_grp11_b:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        test ecx, ecx
        jz .sp_g11b_mov
        cmp al, 0xF8
        jne .sp_unk
        mov eax, tbl.MN_XABORT
        mov ecx, tbl.ENC_IMM8
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_g11b_mov:
        mov eax, tbl.MN_MOV
        mov ecx, tbl.ENC_RM8_IMM8
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_grp11_v:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        test ecx, ecx
        jz .sp_g11v_mov
        cmp al, 0xF8
        jne .sp_unk
        mov eax, tbl.MN_XBEGIN
        mov ecx, tbl.ENC_RELZ
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_g11v_mov:
        mov eax, tbl.MN_MOV
        mov ecx, tbl.ENC_RMV_IMMZ
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F 01 (Grp7)
    .sp_grp7:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 6
        cmp ecx, 3
        je .sp_g7_reg
        // Memory form
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        test cl, cl
        je .g7_sgdt
        cmp cl, 1
        je .g7_sidt
        cmp cl, 2
        je .g7_lgdt
        cmp cl, 3
        je .g7_lidt
        cmp cl, 4
        je .g7_smsw
        cmp cl, 6
        je .g7_lmsw
        cmp cl, 7
        je .g7_invlpg
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g7_sgdt:
        mov eax, tbl.MN_SGDT
        jmp .g7_m_only
    .g7_sidt:
        mov eax, tbl.MN_SIDT
        jmp .g7_m_only
    .g7_lgdt:
        mov eax, tbl.MN_LGDT
        jmp .g7_m_only
    .g7_lidt:
        mov eax, tbl.MN_LIDT
        jmp .g7_m_only
    .g7_invlpg:
        mov eax, tbl.MN_INVLPG
    .g7_m_only:
        mov ecx, tbl.ENC_M_ONLY
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret
    .g7_smsw:
        mov eax, tbl.MN_SMSW
        jmp .g7_m16
    .g7_lmsw:
        mov eax, tbl.MN_LMSW
    .g7_m16:
        mov ecx, tbl.ENC_M16
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_g7_reg:
        // mod==3 special 0F 01 opcodes
        cmp al, 0xC1
        je .g7_vmcall
        cmp al, 0xC2
        je .g7_vmlaunch
        cmp al, 0xC3
        je .g7_vmresume
        cmp al, 0xC4
        je .g7_vmxoff
        cmp al, 0xC8
        je .g7_monitor
        cmp al, 0xC9
        je .g7_mwait
        cmp al, 0xCA
        je .g7_clac
        cmp al, 0xCB
        je .g7_stac
        cmp al, 0xD0
        je .g7_xgetbv
        cmp al, 0xC7
        je .g7_pbndkb
        cmp al, 0xD1
        je .g7_xsetbv
        cmp al, 0xD4
        je .g7_vmfunc
        cmp al, 0xD5
        je .g7_xend
        cmp al, 0xD6
        je .g7_xtest
        cmp al, 0xD8
        jb .g7_no_svm
        cmp al, 0xDF
        jbe .g7_svm
    .g7_no_svm:
        cmp al, 0xE8
        je .g7_serialize
        cmp al, 0xF8
        je .g7_swapgs
        cmp al, 0xF9
        je .g7_rdtscp
        cmp al, 0xFA
        je .g7_monitorx
        cmp al, 0xFB
        je .g7_mwaitx
        cmp al, 0xFC
        je .g7_clzero
        cmp al, 0xFD
        je .g7_rdpru
        cmp al, 0xFF
        je .g7_tlbsync
        // /4 smsw r, /6 lmsw r
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 4
        je .g7_smsw
        cmp cl, 6
        je .g7_lmsw
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g7_vmcall:    mov eax, tbl.MN_VMCALL
    jmp .sp_none_base
    .g7_vmlaunch:  mov eax, tbl.MN_VMLAUNCH
    jmp .sp_none_base
    .g7_vmresume:  mov eax, tbl.MN_VMRESUME
    jmp .sp_none_base
    .g7_vmxoff:    mov eax, tbl.MN_VMXOFF
    jmp .sp_none_base
    .g7_monitor:   mov eax, tbl.MN_MONITOR
    jmp .sp_none_base
    .g7_mwait:     mov eax, tbl.MN_MWAIT
    jmp .sp_none_base
    .g7_clac:      mov eax, tbl.MN_CLAC
    jmp .sp_none_base
    .g7_stac:      mov eax, tbl.MN_STAC
    jmp .sp_none_base
    .g7_xgetbv:    mov eax, tbl.MN_XGETBV
    mov r8d, 24
    jmp .g7_feat_none
    .g7_xsetbv:    mov eax, tbl.MN_XSETBV
    mov r8d, 24
    jmp .g7_feat_none
    .g7_vmfunc:    mov eax, tbl.MN_VMFUNC
    jmp .sp_none_base
    .g7_xend:      mov eax, tbl.MN_XEND
    jmp .sp_none_base
    .g7_xtest:     mov eax, tbl.MN_XTEST
    jmp .sp_none_base
    .g7_serialize: mov eax, tbl.MN_SERIALIZE
    jmp .sp_none_base
    .g7_pbndkb:    mov eax, tbl.MN_PBNDKB
    jmp .sp_none_base
    .g7_svm:
        and eax, 7
        add eax, 143                // MN_VMRUN..MN_INVLPGA
        jmp .sp_none_base
    .g7_swapgs:    mov eax, tbl.MN_SWAPGS
    jmp .sp_none_base
    .g7_monitorx:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REP
        jnz .g7_mcommit
        mov eax, tbl.MN_MONITORX
        jmp .sp_none_base
    .g7_mcommit:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, tbl.MN_MCOMMIT
        jmp .sp_none_base
    .g7_mwaitx:    mov eax, tbl.MN_MWAITX
    jmp .sp_none_base
    .g7_clzero:    mov eax, tbl.MN_CLZERO
    jmp .sp_none_base
    .g7_rdpru:     mov eax, tbl.MN_RDPRU
    jmp .sp_none_base
    .g7_tlbsync:   mov eax, tbl.MN_TLBSYNC
    jmp .sp_none_base
    .g7_rdtscp:    mov eax, tbl.MN_RDTSCP
    mov r8d, 26
    .g7_feat_none:
        xor ecx, ecx
        xor edx, edx
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F AE (Grp15)
    .sp_grp15:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 6
        cmp ecx, 3
        je .sp_g15_reg
        // Memory forms
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        test cl, cl
        je .g15_fxsave
        cmp cl, 1
        je .g15_fxrstor
        cmp cl, 2
        je .g15_ldmxcsr
        cmp cl, 3
        je .g15_stmxcsr
        cmp cl, 4
        je .g15_xsave
        cmp cl, 5
        je .g15_xrstor
        cmp cl, 6
        je .g15_xsaveopt
        // /7: clflush (none) or clflushopt (66)
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        je .g15_clflushopt
        mov eax, tbl.MN_CLFLUSH
        jmp .g15_monly
    .g15_clflushopt:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, tbl.MN_CLFLUSHOPT
        jmp .g15_monly
    .g15_fxsave:   mov eax, tbl.MN_FXSAVE
    jmp .g15_monly
    .g15_fxrstor:  mov eax, tbl.MN_FXRSTOR
    jmp .g15_monly
    .g15_xsave:    mov eax, tbl.MN_XSAVE
    jmp .g15_xsave_m
    .g15_xrstor:   mov eax, tbl.MN_XRSTOR
    jmp .g15_xsave_m
    .g15_xsaveopt:
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        je .g15_clwb
        mov eax, tbl.MN_XSAVEOPT
        jmp .g15_xsave_m
    .g15_clwb:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, tbl.MN_CLWB
        jmp .g15_monly
    .g15_ldmxcsr:
        mov eax, tbl.MN_LDMXCSR
        mov ecx, tbl.ENC_M32
        xor edx, edx
        mov r8d, 4                  // FEAT_SSE
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret
    .g15_stmxcsr:
        mov eax, tbl.MN_STMXCSR
        mov ecx, tbl.ENC_M32
        xor edx, edx
        mov r8d, 4
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        call _dec_mk_desc
        xor edx, edx
        ret
    .g15_xsave_m:
        mov ecx, tbl.ENC_M_ONLY
        xor edx, edx
        mov r8d, 24                 // FEAT_XSAVE
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret
    .g15_monly:
        mov ecx, tbl.ENC_M_ONLY
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret

    .sp_g15_reg:
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp byte [r15 + t.X86Insn.vex_pp], 2    // F3: rdfsbase/rdgsbase/wrfsbase/wrgsbase
        je .g15_fsgs
        cmp cl, 5
        je .g15_lfence
        cmp cl, 6
        je .g15_mfence
        cmp cl, 7
        je .g15_sfence
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g15_lfence: mov eax, tbl.MN_LFENCE
    mov r8d, 5
    jmp .g7_feat_none
    .g15_mfence: mov eax, tbl.MN_MFENCE
    mov r8d, 5
    jmp .g7_feat_none
    .g15_sfence: mov eax, tbl.MN_SFENCE
    mov r8d, 4
    jmp .g7_feat_none
    .g15_fsgs:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        test cl, cl
        je .g15_rdfs
        cmp cl, 1
        je .g15_rdgs
        cmp cl, 2
        je .g15_wrfs
        cmp cl, 3
        je .g15_wrgs
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g15_rdfs: mov eax, tbl.MN_RDFSBASE
    jmp .g15_rmv
    .g15_rdgs: mov eax, tbl.MN_RDGSBASE
    jmp .g15_rmv
    .g15_wrfs: mov eax, tbl.MN_WRFSBASE
    jmp .g15_rmv
    .g15_wrgs: mov eax, tbl.MN_WRGSBASE
    .g15_rmv:
        mov ecx, tbl.ENC_RMV
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F C7 (Grp9)
    .sp_grp9:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 6
        mov edx, eax
        shr edx, 3
        and edx, 7                  // /reg
        cmp cl, 3
        je .g9_reg
        cmp dl, 1
        je .g9_cmpxchg
        cmp dl, 4
        je .g9_xsavec
        cmp dl, 5
        je .g9_xsaves
        cmp dl, 3
        je .g9_xrstors
        cmp dl, 6
        je .g9_vmptrld
        cmp dl, 7
        je .g9_vmptrst
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g9_cmpxchg:
        mov eax, tbl.MN_CMPXCHG8B
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
        jz .g9_c_mk
        mov eax, tbl.MN_CMPXCHG16B
    .g9_c_mk:
        mov ecx, tbl.ENC_M64
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R | t.EX_MEM_W | t.EX_LOCK_OK
        call _dec_mk_desc
        xor edx, edx
        ret
    .g9_xsavec:  mov eax, tbl.MN_XSAVEC
    jmp .g15_xsave_m
    .g9_xsaves:  mov eax, tbl.MN_XSAVES
    jmp .g15_xsave_m
    .g9_xrstors: mov eax, tbl.MN_XRSTORS
    jmp .g15_xsave_m
    .g9_vmptrld: mov eax, tbl.MN_VMPTRLD
    jmp .g15_monly
    .g9_vmptrst: mov eax, tbl.MN_VMPTRST
    jmp .g15_monly
    .g9_reg:
        cmp dl, 6
        je .g9_rdrand
        cmp dl, 7
        je .g9_rdseed_pid
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g9_rdrand:
        mov eax, tbl.MN_RDRAND
        jmp .g9_rmv
    .g9_rdseed_pid:
        cmp byte [r15 + t.X86Insn.vex_pp], 2
        je .g9_rdpid
        mov eax, tbl.MN_RDSEED
        jmp .g9_rmv
    .g9_rdpid:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        mov eax, tbl.MN_RDPID
    .g9_rmv:
        mov ecx, tbl.ENC_RMV
        xor edx, edx
        mov r8d, 31                 // FEAT_RDRAND
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F 77: emms (legacy) / vzeroupper (VEX L=0) / vzeroall (VEX L=1)
    .sp_vzero:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .sp_emms
        mov eax, tbl.MN_VZEROUPPER
        cmp byte [r15 + t.X86Insn.vex_l], 0
        je .sp_vz_mk
        mov eax, tbl.MN_VZEROALL
    .sp_vz_mk:
        xor ecx, ecx
        xor edx, edx
        mov r8d, 12                 // FEAT_AVX
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_emms:
        mov eax, tbl.MN_EMMS
        xor ecx, ecx
        xor edx, edx
        mov r8d, 3                  // FEAT_MMX
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F 6E: movd / movq (W=1) / vmovd / vmovq
    .sp_movd_q:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jnz .sp_vmovd_q
        cmp cl, 1
        je .sp_movd_xmm
        test cl, cl
        jnz .sp_unk
        mov eax, tbl.MN_MOVD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .sp_md_mm
        mov eax, tbl.MN_MOVQ
    .sp_md_mm:
        mov ecx, tbl.ENC_MM_RM32
        xor edx, edx
        mov r8d, 3
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_movd_xmm:
        mov eax, tbl.MN_MOVD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .sp_md_x
        mov eax, tbl.MN_MOVQ
    .sp_md_x:
        mov ecx, tbl.ENC_V_RM32
        xor edx, edx
        mov r8d, 5                  // FEAT_SSE2
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_vmovd_q:
        cmp cl, 1
        jne .sp_unk
        mov eax, tbl.MN_VMOVD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .sp_vmd_x
        mov eax, tbl.MN_VMOVQ
    .sp_vmd_x:
        mov ecx, tbl.ENC_V_RM32
        xor edx, edx
        mov r8d, 12
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F 7E: movd/movq store (none/66) or movq/vmovq load (F3)
    .sp_movd_q_s:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jnz .sp_vmovd_qs
        cmp cl, 2
        je .sp_7e_f3
        cmp cl, 1
        je .sp_7e_66
        test cl, cl
        jnz .sp_unk
        mov eax, tbl.MN_MOVD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .sp_7e_mm
        mov eax, tbl.MN_MOVQ
    .sp_7e_mm:
        mov ecx, tbl.ENC_RM32_MM
        xor edx, edx
        mov r8d, 3
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_7e_66:
        mov eax, tbl.MN_MOVD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .sp_7e_x
        mov eax, tbl.MN_MOVQ
    .sp_7e_x:
        mov ecx, tbl.ENC_RM32_V
        xor edx, edx
        mov r8d, 5
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_7e_f3:
        mov eax, tbl.MN_MOVQ
        mov ecx, tbl.ENC_V_VM_2OP
        xor edx, edx
        mov r8d, 5
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R | t.EX_SCALAR
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_vmovd_qs:
        cmp cl, 2
        je .sp_v7e_f3
        cmp cl, 1
        jne .sp_unk
        mov eax, tbl.MN_VMOVD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .sp_v7e_x
        mov eax, tbl.MN_VMOVQ
    .sp_v7e_x:
        mov ecx, tbl.ENC_RM32_V
        xor edx, edx
        mov r8d, 12
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_v7e_f3:
        mov eax, tbl.MN_VMOVQ
        mov ecx, tbl.ENC_V_VM_2OP
        xor edx, edx
        mov r8d, 12
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R | t.EX_SCALAR
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F 12: movlps/movhlps (none), movlpd (66), movsldup (F3), movddup (F2)
    .sp_0f_12:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jnz .sp_v0f12
        test cl, cl
        je .sp_12_none
        cmp cl, 1
        je .sp_12_66
        cmp cl, 2
        je .sp_12_f3
        mov eax, tbl.MN_MOVDDUP
        mov r8d, 6                  // SSE3
        mov ecx, tbl.ENC_V_VM_2OP
        jmp .sp_12_mk
    .sp_12_none:
        mov eax, tbl.MN_MOVLPS
        shr al, 0
        movzx edx, byte [r15 + t.X86Insn.modrm]
        shr edx, 6
        cmp dl, 3
        jne .sp_12_n2
        mov eax, tbl.MN_MOVHLPS
    .sp_12_n2:
        mov r8d, 4
        mov ecx, tbl.ENC_V_VM_2OP
        jmp .sp_12_mk
    .sp_12_66:
        mov eax, tbl.MN_MOVLPD
        mov r8d, 5
        mov ecx, tbl.ENC_V_VM_2OP
        jmp .sp_12_mk
    .sp_12_f3:
        mov eax, tbl.MN_MOVSLDUP
        mov r8d, 6
        mov ecx, tbl.ENC_V_VM_2OP
    .sp_12_mk:
        xor edx, edx
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_v0f12:
        test cl, cl
        je .sp_v12_none
        cmp cl, 1
        je .sp_v12_66
        cmp cl, 2
        je .sp_v12_f3
        mov eax, tbl.MN_VMOVDDUP
        mov ecx, tbl.ENC_V_VM_2OP
        mov r8d, 12
        jmp .sp_12_mk
    .sp_v12_none:
        mov eax, tbl.MN_VMOVLPS
        movzx edx, byte [r15 + t.X86Insn.modrm]
        shr edx, 6
        cmp dl, 3
        jne .sp_v12_n2
        mov eax, tbl.MN_VMOVHLPS
    .sp_v12_n2:
        mov ecx, tbl.ENC_V_VM
        mov r8d, 12
        jmp .sp_12_mk
    .sp_v12_66:
        mov eax, tbl.MN_VMOVLPD
        mov ecx, tbl.ENC_V_VM
        mov r8d, 12
        jmp .sp_12_mk
    .sp_v12_f3:
        mov eax, tbl.MN_VMOVSLDUP
        mov ecx, tbl.ENC_V_VM_2OP
        mov r8d, 12
        jmp .sp_12_mk

    // 0F 16: movhps/movlhps (none), movhpd (66), movshdup (F3)
    .sp_0f_16:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jnz .sp_v0f16
        test cl, cl
        je .sp_16_none
        cmp cl, 1
        je .sp_16_66
        cmp cl, 2
        je .sp_16_f3
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .sp_16_none:
        mov eax, tbl.MN_MOVHPS
        movzx edx, byte [r15 + t.X86Insn.modrm]
        shr edx, 6
        cmp dl, 3
        jne .sp_16_n2
        mov eax, tbl.MN_MOVLHPS
    .sp_16_n2:
        mov r8d, 4
        mov ecx, tbl.ENC_V_VM_2OP
        jmp .sp_12_mk
    .sp_16_66:
        mov eax, tbl.MN_MOVHPD
        mov r8d, 5
        mov ecx, tbl.ENC_V_VM_2OP
        jmp .sp_12_mk
    .sp_16_f3:
        mov eax, tbl.MN_MOVSHDUP
        mov r8d, 6
        mov ecx, tbl.ENC_V_VM_2OP
        jmp .sp_12_mk
    .sp_v0f16:
        test cl, cl
        je .sp_v16_none
        cmp cl, 1
        je .sp_v16_66
        cmp cl, 2
        je .sp_v16_f3
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .sp_v16_none:
        mov eax, tbl.MN_VMOVHPS
        movzx edx, byte [r15 + t.X86Insn.modrm]
        shr edx, 6
        cmp dl, 3
        jne .sp_v16_n2
        mov eax, tbl.MN_VMOVLHPS
    .sp_v16_n2:
        mov ecx, tbl.ENC_V_VM
        mov r8d, 12
        jmp .sp_12_mk
    .sp_v16_66:
        mov eax, tbl.MN_VMOVHPD
        mov ecx, tbl.ENC_V_VM
        mov r8d, 12
        jmp .sp_12_mk
    .sp_v16_f3:
        mov eax, tbl.MN_VMOVSHDUP
        mov ecx, tbl.ENC_V_VM_2OP
        mov r8d, 12
        jmp .sp_12_mk

    // 0F D6: movq (66), movq2dq (F3), movdq2q (F2)
    .sp_0f_d6:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        cmp cl, 1
        jne .sp_d6_other
        mov eax, tbl.MN_MOVQ
        mov r8d, 5
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .sp_d6_mk
        mov eax, tbl.MN_VMOVQ
        mov r8d, 12
    .sp_d6_mk:
        mov ecx, tbl.ENC_VM_V
        xor edx, edx
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_W | t.EX_SCALAR
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_d6_other:
        cmp cl, 2
        je .sp_d6_q2dq
        cmp cl, 3
        je .sp_d6_dq2q
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .sp_d6_q2dq:
        mov eax, tbl.MN_MOVQ2DQ
        mov ecx, tbl.ENC_V_VM_2OP
        xor edx, edx
        mov r8d, 5
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret
    .sp_d6_dq2q:
        mov eax, tbl.MN_MOVDQ2Q
        mov ecx, tbl.ENC_MM_MMM
        xor edx, edx
        mov r8d, 5
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F 71 / 72 / 73 (Grp12/13/14: packed shift by imm8)
    .sp_0f_71:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 2
        je .s71_rl
        cmp cl, 4
        je .s71_ra
        cmp cl, 6
        je .s71_ll
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .s71_rl: mov eax, tbl.MN_PSRLW
    mov r11d, tbl.MN_VPSRLW
    jmp .s7x_fin
    .s71_ra: mov eax, tbl.MN_PSRAW
    mov r11d, tbl.MN_VPSRAW
    jmp .s7x_fin
    .s71_ll: mov eax, tbl.MN_PSLLW
    mov r11d, tbl.MN_VPSLLW
    jmp .s7x_fin

    .sp_0f_72:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 2
        je .s72_rl
        cmp cl, 4
        je .s72_ra
        cmp cl, 6
        je .s72_ll
        // EVEX /0 vprord/vprorq, /1 vprold/vprolq
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX
        jz .sp_unk
        test cl, cl
        je .s72_ror
        cmp cl, 1
        je .s72_rol
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .s72_ror:
        mov r11d, tbl.MN_VPRORD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .s7x_vex_only
        mov r11d, tbl.MN_VPRORQ
        jmp .s7x_vex_only
    .s72_rol:
        mov r11d, tbl.MN_VPROLD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .s7x_vex_only
        mov r11d, tbl.MN_VPROLQ
        jmp .s7x_vex_only
    .s72_rl: mov eax, tbl.MN_PSRLD
    mov r11d, tbl.MN_VPSRLD
    jmp .s7x_fin
    .s72_ra: mov eax, tbl.MN_PSRAD
    mov r11d, tbl.MN_VPSRAD
    jmp .s7x_fin
    .s72_ll: mov eax, tbl.MN_PSLLD
    mov r11d, tbl.MN_VPSLLD
    jmp .s7x_fin

    .sp_0f_73:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 2
        je .s73_rl
        cmp cl, 3
        je .s73_rldq
        cmp cl, 6
        je .s73_ll
        cmp cl, 7
        je .s73_lldq
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .s73_rl:   mov eax, tbl.MN_PSRLQ
    mov r11d, tbl.MN_VPSRLQ
    jmp .s7x_fin
    .s73_rldq: mov eax, tbl.MN_PSRLDQ
    mov r11d, tbl.MN_VPSRLDQ
    jmp .s7x_fin
    .s73_ll:   mov eax, tbl.MN_PSLLQ
    mov r11d, tbl.MN_VPSLLQ
    jmp .s7x_fin
    .s73_lldq: mov eax, tbl.MN_PSLLDQ
    mov r11d, tbl.MN_VPSLLDQ

    .s7x_fin:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jnz .s7x_vex_only
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        je .s7x_sse2
        cmp byte [r15 + t.X86Insn.vex_pp], 0
        jne .sp_unk
        mov ecx, tbl.ENC_MM_SHIFT_IMM8
        xor edx, edx
        mov r8d, 3
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret
    .s7x_sse2:
        mov ecx, tbl.ENC_V_SHIFT_IMM8
        xor edx, edx
        mov r8d, 5
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret
    .s7x_vex_only:
        mov eax, r11d
        mov ecx, tbl.ENC_V_SHIFT_IMM8
        xor edx, edx
        mov r8d, 12
        xor r9d, r9d
        mov r10d, t.EX_MODRM
        call _dec_mk_desc
        xor edx, edx
        ret

    // 0F C2: cmpps/cmppd/cmpss/cmpsd (EVEX outputs to k-reg!)
    .sp_0f_c2:
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MAND_PP
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        mov edx, dword [r15 + t.X86Insn.prefixes]
        test edx, t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jnz .s_c2_vex
        lea eax, [ecx + tbl.MN_CMPPS]
        cmp cl, 3
        jne .s_c2_l1
        mov eax, tbl.MN_CMPSD
    .s_c2_l1:
        mov ecx, tbl.ENC_V_VM_IMM8
        xor edx, edx
        mov r8d, 5
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret
    .s_c2_vex:
        lea eax, [ecx + tbl.MN_VCMPPS]
        mov ecx, tbl.ENC_V_VM_IMM8
        mov r8d, 12
        test edx, t.PFX_EVEX
        jz .s_c2_vmk
        mov ecx, tbl.ENC_K_VM_IMM8
        mov r8d, 20                 // FEAT_AVX512F
    .s_c2_vmk:
        xor edx, edx
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret

    // VEX 0F 38 F3 (Grp17: /1 blsr, /2 blsmsk, /3 blsi)
    .sp_0f_38_f3:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3
        jz .sp_unk
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 1
        je .g17_blsr
        cmp cl, 2
        je .g17_blsmsk
        cmp cl, 3
        je .g17_blsi
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .g17_blsr:   mov eax, tbl.MN_BLSR
    jmp .g17_mk
    .g17_blsmsk: mov eax, tbl.MN_BLSMSK
    jmp .g17_mk
    .g17_blsi:   mov eax, tbl.MN_BLSI
    .g17_mk:
        mov ecx, tbl.ENC_BMI_V_RM
        xor edx, edx
        mov r8d, 15                 // FEAT_BMI1
        mov r9d, 4                  // LOGIC
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret

    // VEX 0F 38 49: AMX tilerelease / ldtilecfg / sttilecfg / tilezero
    .sp_amx_49:
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX3
        jz .sp_unk
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        test cl, cl
        jz .amx49_np
        cmp cl, 1
        je .amx49_66
        cmp cl, 3
        je .amx49_f2
        jmp .sp_unk
    .amx49_np:
        cmp al, 0xC0
        je .amx49_rel
        cmp al, 0xC0
        jae .sp_unk
        test al, 0x38
        jnz .sp_unk
        mov eax, tbl.MN_LDTILECFG
        mov ecx, tbl.ENC_M512
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        jmp .amx49_mk
    .amx49_rel:
        mov eax, tbl.MN_TILERELEASE
        xor ecx, ecx
        xor r10d, r10d
        jmp .amx49_mk
    .amx49_66:
        cmp al, 0xC0
        jae .sp_unk
        test al, 0x38
        jnz .sp_unk
        mov eax, tbl.MN_STTILECFG
        mov ecx, tbl.ENC_M512
        mov r10d, t.EX_MODRM | t.EX_MEM_W
        jmp .amx49_mk
    .amx49_f2:
        cmp al, 0xC0
        jb .sp_unk
        test al, 7
        jnz .sp_unk
        mov eax, tbl.MN_TILEZERO
        mov ecx, tbl.ENC_TMM_ONLY
        mov r10d, t.EX_MODRM
    .amx49_mk:
        xor edx, edx
        xor r8d, r8d
        xor r9d, r9d
        call _dec_mk_desc
        xor edx, edx
        ret

    // EVEX 66 0F 71: vpsrlw / vpsraw / vpsllw
    .sp_evex_71:
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        jne .sp_unk
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 2
        je .ev71_rl
        cmp cl, 4
        je .ev71_ra
        cmp cl, 6
        je .ev71_ll
        jmp .sp_unk
    .ev71_rl: mov eax, tbl.MN_VPSRLW
        jmp .ev7x_fvm
    .ev71_ra: mov eax, tbl.MN_VPSRAW
        jmp .ev7x_fvm
    .ev71_ll: mov eax, tbl.MN_VPSLLW
    .ev7x_fvm:
        mov ecx, tbl.ENC_V_EVEX_SHIFT_IMM8
        xor edx, edx
        mov r8d, 21
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        mov eax, t.TUP_FVM
        shl rax, 48
        or rbx, rax
        xor edx, edx
        ret

    // EVEX 66 0F 72: vprord/q, vprold/q, vpsrld, vpsrad/q, vpslld
    .sp_evex_72:
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        jne .sp_unk
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        test cl, cl
        jz .ev72_ror
        cmp cl, 1
        je .ev72_rol
        cmp cl, 2
        je .ev72_rl
        cmp cl, 4
        je .ev72_ra
        cmp cl, 6
        je .ev72_ll
        jmp .sp_unk
    .ev72_ror:
        mov eax, tbl.MN_VPRORD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ev7x_fv
        mov eax, tbl.MN_VPRORQ
        jmp .ev7x_fv
    .ev72_rol:
        mov eax, tbl.MN_VPROLD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ev7x_fv
        mov eax, tbl.MN_VPROLQ
        jmp .ev7x_fv
    .ev72_rl:
        mov eax, tbl.MN_VPSRLD
        jmp .ev7x_fv
    .ev72_ra:
        mov eax, tbl.MN_VPSRAD
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ev7x_fv
        mov eax, tbl.MN_VPSRAQ
        jmp .ev7x_fv
    .ev72_ll:
        mov eax, tbl.MN_VPSLLD
    .ev7x_fv:
        mov ecx, tbl.ENC_V_EVEX_SHIFT_IMM8
        xor edx, edx
        mov r8d, 20
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        mov eax, (t.TUP_FV | (t.EV_BCAST << 4))
        shl rax, 48
        or rbx, rax
        xor edx, edx
        ret

    // EVEX 66 0F 73: vpsrlq, vpsrldq, vpsllq, vpslldq
    .sp_evex_73:
        cmp byte [r15 + t.X86Insn.vex_pp], 1
        jne .sp_unk
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        mov ecx, eax
        shr ecx, 3
        and ecx, 7
        cmp cl, 2
        je .ev73_rlq
        cmp cl, 3
        je .ev73_rldq
        cmp cl, 6
        je .ev73_llq
        cmp cl, 7
        je .ev73_lldq
        jmp .sp_unk
    .ev73_rlq:  mov eax, tbl.MN_VPSRLQ
        jmp .ev7x_fv
    .ev73_rldq: mov eax, tbl.MN_VPSRLDQ
        jmp .ev7x_fvm
    .ev73_llq:  mov eax, tbl.MN_VPSLLQ
        jmp .ev7x_fv
    .ev73_lldq: mov eax, tbl.MN_VPSLLDQ
        jmp .ev7x_fvm

    // EVEX 0F 12: vmovlps/vmovhlps, vmovlpd, vmovsldup, vmovddup
    .sp_evex_12:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        test cl, cl
        jz .ev12_np
        cmp cl, 1
        je .ev12_66
        cmp cl, 2
        je .ev12_f3
        // pp=3 (F2): vmovddup
        mov eax, tbl.MN_VMOVDDUP
        mov ecx, tbl.ENC_V_VM_2OP
        xor edx, edx
        mov r8d, 20
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        mov eax, (t.TUP_M128 | (t.EV_MOVDDUP << 4))
        shl rax, 48
        or rbx, rax
        xor edx, edx
        ret
    .ev12_np:
        cmp al, 0xC0
        jae .ev12_hlps
        mov eax, tbl.MN_VMOVLPS
        mov ecx, tbl.ENC_V_V_M64
        mov r11d, t.TUP_T2
        jmp .ev12_mk
    .ev12_hlps:
        mov eax, tbl.MN_VMOVHLPS
        mov ecx, tbl.ENC_V_VM
        xor r11d, r11d
        jmp .ev12_mk
    .ev12_66:
        cmp al, 0xC0
        jae .sp_unk
        mov eax, tbl.MN_VMOVLPD
        mov ecx, tbl.ENC_V_V_M64
        mov r11d, t.TUP_T1S
        jmp .ev12_mk
    .ev12_f3:
        mov eax, tbl.MN_VMOVSLDUP
        mov ecx, tbl.ENC_V_VM_2OP
        mov r11d, t.TUP_FVM
    .ev12_mk:
        xor edx, edx
        mov r8d, 20
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        mov eax, r11d
        shl rax, 48
        or rbx, rax
        xor edx, edx
        ret

    // EVEX 0F 16: vmovhps/vmovlhps, vmovhpd, vmovshdup
    .sp_evex_16:
        call _dec_read_u8
        test edx, edx
        jnz .sp_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        movzx ecx, byte [r15 + t.X86Insn.vex_pp]
        test cl, cl
        jz .ev16_np
        cmp cl, 1
        je .ev16_66
        cmp cl, 2
        je .ev16_f3
        jmp .sp_unk
    .ev16_np:
        cmp al, 0xC0
        jae .ev16_lhps
        mov eax, tbl.MN_VMOVHPS
        mov ecx, tbl.ENC_V_V_M64
        mov r11d, t.TUP_T2
        jmp .ev12_mk
    .ev16_lhps:
        mov eax, tbl.MN_VMOVLHPS
        mov ecx, tbl.ENC_V_VM
        xor r11d, r11d
        jmp .ev12_mk
    .ev16_66:
        cmp al, 0xC0
        jae .sp_unk
        mov eax, tbl.MN_VMOVHPD
        mov ecx, tbl.ENC_V_V_M64
        mov r11d, t.TUP_T1S
        jmp .ev12_mk
    .ev16_f3:
        mov eax, tbl.MN_VMOVSHDUP
        mov ecx, tbl.ENC_V_VM_2OP
        mov r11d, t.TUP_FVM
        jmp .ev12_mk

    .sp_call_x87:
        call _dec_x87
        ret
    .sp_unk:
        mov edx, t.X86_ERR_UNKNOWN
    .sp_ret:
        ret

    // x87 D8..DF handler
    _dec_x87:
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_X87
        call _dec_read_u8
        test edx, edx
        jnz .x87_ret
        mov byte [r15 + t.X86Insn.modrm], al
        or dword [r15 + t.X86Insn.prefixes], t.PFX_MODRM
        movzx r11d, byte [r15 + t.X86Insn.opcode]
        sub r11d, 0xD8              // 0..7
        mov ecx, eax
        shr ecx, 6                  // mod
        mov edx, eax
        shr edx, 3
        and edx, 7                  // /reg
        cmp cl, 3
        je .x87_reg

        // Memory forms (mod < 3)
        test r11d, r11d
        je .x87_d8_m
        cmp r11d, 1
        je .x87_d9_m
        cmp r11d, 2
        je .x87_da_m
        cmp r11d, 3
        je .x87_db_m
        cmp r11d, 4
        je .x87_dc_m
        cmp r11d, 5
        je .x87_dd_m
        cmp r11d, 6
        je .x87_de_m
        // DF mem
        test dl, dl
        je .x87_fild16
        cmp dl, 1
        je .x87_fisttp16
        cmp dl, 2
        je .x87_fist16
        cmp dl, 3
        je .x87_fistp16
        cmp dl, 4
        je .x87_fbld
        cmp dl, 5
        je .x87_fild64
        cmp dl, 6
        je .x87_fbstp
        mov eax, tbl.MN_FISTP
        mov ecx, tbl.ENC_X87_M64
        jmp .x87_mk
    .x87_fild16:   mov eax, tbl.MN_FILD
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk
    .x87_fisttp16: mov eax, tbl.MN_FISTTP
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk
    .x87_fist16:   mov eax, tbl.MN_FIST
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk
    .x87_fistp16:  mov eax, tbl.MN_FISTP
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk
    .x87_fbld:     mov eax, tbl.MN_FBLD
    mov ecx, tbl.ENC_X87_M80
    jmp .x87_mk
    .x87_fild64:   mov eax, tbl.MN_FILD
    mov ecx, tbl.ENC_X87_M64
    jmp .x87_mk
    .x87_fbstp:    mov eax, tbl.MN_FBSTP
    mov ecx, tbl.ENC_X87_M80
    jmp .x87_mk

    .x87_d8_m:
        lea eax, [edx + tbl.MN_FADD]
        mov ecx, tbl.ENC_X87_M32
        jmp .x87_mk
    .x87_dc_m:
        lea eax, [edx + tbl.MN_FADD]
        mov ecx, tbl.ENC_X87_M64
        jmp .x87_mk
    .x87_da_m:
        lea eax, [edx + tbl.MN_FIADD]
        mov ecx, tbl.ENC_X87_M32
        jmp .x87_mk
    .x87_de_m:
        lea eax, [edx + tbl.MN_FIADD]
        mov ecx, tbl.ENC_X87_M16
        jmp .x87_mk
    .x87_d9_m:
        test dl, dl
        je .x87_fld32
        cmp dl, 2
        je .x87_fst32
        cmp dl, 3
        je .x87_fstp32
        cmp dl, 4
        je .x87_fldenv
        cmp dl, 5
        je .x87_fldcw
        cmp dl, 6
        je .x87_fnstenv
        cmp dl, 7
        je .x87_fnstcw
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_fld32:   mov eax, tbl.MN_FLD
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fst32:   mov eax, tbl.MN_FST
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fstp32:  mov eax, tbl.MN_FSTP
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fldenv:  mov eax, tbl.MN_FLDENV
    mov ecx, tbl.ENC_X87_MENV
    jmp .x87_mk
    .x87_fldcw:   mov eax, tbl.MN_FLDCW
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk
    .x87_fnstenv: mov eax, tbl.MN_FNSTENV
    mov ecx, tbl.ENC_X87_MENV
    jmp .x87_mk
    .x87_fnstcw:  mov eax, tbl.MN_FNSTCW
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk

    .x87_db_m:
        test dl, dl
        je .x87_fild32
        cmp dl, 1
        je .x87_fisttp32
        cmp dl, 2
        je .x87_fist32
        cmp dl, 3
        je .x87_fistp32
        cmp dl, 5
        je .x87_fld80
        cmp dl, 7
        je .x87_fstp80
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_fild32:   mov eax, tbl.MN_FILD
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fisttp32: mov eax, tbl.MN_FISTTP
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fist32:   mov eax, tbl.MN_FIST
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fistp32:  mov eax, tbl.MN_FISTP
    mov ecx, tbl.ENC_X87_M32
    jmp .x87_mk
    .x87_fld80:    mov eax, tbl.MN_FLD
    mov ecx, tbl.ENC_X87_M80
    jmp .x87_mk
    .x87_fstp80:   mov eax, tbl.MN_FSTP
    mov ecx, tbl.ENC_X87_M80
    jmp .x87_mk

    .x87_dd_m:
        test dl, dl
        je .x87_fld64
        cmp dl, 1
        je .x87_fisttp64
        cmp dl, 2
        je .x87_fst64
        cmp dl, 3
        je .x87_fstp64
        cmp dl, 4
        je .x87_frstor
        cmp dl, 6
        je .x87_fnsave
        cmp dl, 7
        je .x87_fnstsw
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_fld64:    mov eax, tbl.MN_FLD
    mov ecx, tbl.ENC_X87_M64
    jmp .x87_mk
    .x87_fisttp64: mov eax, tbl.MN_FISTTP
    mov ecx, tbl.ENC_X87_M64
    jmp .x87_mk
    .x87_fst64:    mov eax, tbl.MN_FST
    mov ecx, tbl.ENC_X87_M64
    jmp .x87_mk
    .x87_fstp64:   mov eax, tbl.MN_FSTP
    mov ecx, tbl.ENC_X87_M64
    jmp .x87_mk
    .x87_frstor:   mov eax, tbl.MN_FRSTOR
    mov ecx, tbl.ENC_X87_MENV
    jmp .x87_mk
    .x87_fnsave:   mov eax, tbl.MN_FNSAVE
    mov ecx, tbl.ENC_X87_MENV
    jmp .x87_mk
    .x87_fnstsw:   mov eax, tbl.MN_FNSTSW
    mov ecx, tbl.ENC_X87_M16
    jmp .x87_mk

    .x87_reg:
        // mod==3 x87 register forms (all 2 bytes total!)
        test r11d, r11d
        je .x87_d8_r
        cmp r11d, 1
        je .x87_d9_r
        cmp r11d, 2
        je .x87_da_r
        cmp r11d, 3
        je .x87_db_r
        cmp r11d, 4
        je .x87_dc_r
        cmp r11d, 5
        je .x87_dd_r
        cmp r11d, 6
        je .x87_de_r
        // DF reg
        test dl, dl
        jz .x87_ffreep
        cmp al, 0xE0
        je .x87_fnstsw_ax
        cmp dl, 5
        je .x87_fucomip
        cmp dl, 6
        je .x87_fcomip
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_ffreep:    mov eax, tbl.MN_FFREEP
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fnstsw_ax: mov eax, tbl.MN_FNSTSW
    mov ecx, tbl.ENC_X87_AX
    jmp .x87_mk_r
    .x87_fucomip:   mov eax, tbl.MN_FUCOMIP
    mov ecx, tbl.ENC_X87_ST0_STI
    jmp .x87_mk_r
    .x87_fcomip:    mov eax, tbl.MN_FCOMIP
    mov ecx, tbl.ENC_X87_ST0_STI
    jmp .x87_mk_r

    .x87_d8_r:
        lea eax, [edx + tbl.MN_FADD]
        mov ecx, tbl.ENC_X87_ST0_STI
        jmp .x87_mk_r
    .x87_dc_r:
        cmp dl, 2
        je .x87_unk
        cmp dl, 3
        je .x87_unk
        cmp dl, 4
        je .x87_dc_subr
        cmp dl, 5
        je .x87_dc_sub
        cmp dl, 6
        je .x87_dc_divr
        cmp dl, 7
        je .x87_dc_div
        lea eax, [edx + tbl.MN_FADD]
        mov ecx, tbl.ENC_X87_STI_ST0
        jmp .x87_mk_r
    .x87_dc_subr:
        mov eax, tbl.MN_FSUBR
        mov ecx, tbl.ENC_X87_STI_ST0
        jmp .x87_mk_r
    .x87_dc_sub:
        mov eax, tbl.MN_FSUB
        mov ecx, tbl.ENC_X87_STI_ST0
        jmp .x87_mk_r
    .x87_dc_divr:
        mov eax, tbl.MN_FDIVR
        mov ecx, tbl.ENC_X87_STI_ST0
        jmp .x87_mk_r
    .x87_dc_div:
        mov eax, tbl.MN_FDIV
        mov ecx, tbl.ENC_X87_STI_ST0
        jmp .x87_mk_r
    .x87_de_r:
        cmp al, 0xD9
        je .x87_fcompp
        test dl, dl
        je .x87_faddp
        cmp dl, 1
        je .x87_fmulp
        cmp dl, 4
        je .x87_fsubrp
        cmp dl, 5
        je .x87_fsubp
        cmp dl, 6
        je .x87_fdivrp
        cmp dl, 7
        je .x87_fdivp
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_fcompp: mov eax, tbl.MN_FCOMPP
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_faddp:  mov eax, tbl.MN_FADDP
    mov ecx, tbl.ENC_X87_STI_ST0
    jmp .x87_mk_r
    .x87_fmulp:  mov eax, tbl.MN_FMULP
    mov ecx, tbl.ENC_X87_STI_ST0
    jmp .x87_mk_r
    .x87_fsubrp: mov eax, tbl.MN_FSUBRP
    mov ecx, tbl.ENC_X87_STI_ST0
    jmp .x87_mk_r
    .x87_fsubp:  mov eax, tbl.MN_FSUBP
    mov ecx, tbl.ENC_X87_STI_ST0
    jmp .x87_mk_r
    .x87_fdivrp: mov eax, tbl.MN_FDIVRP
    mov ecx, tbl.ENC_X87_STI_ST0
    jmp .x87_mk_r
    .x87_fdivp:  mov eax, tbl.MN_FDIVP
    mov ecx, tbl.ENC_X87_STI_ST0
    jmp .x87_mk_r

    .x87_dd_r:
        test dl, dl
        je .x87_ffree
        cmp dl, 2
        je .x87_fst_r
        cmp dl, 3
        je .x87_fstp_r
        cmp dl, 4
        je .x87_fucom
        cmp dl, 5
        je .x87_fucomp
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_ffree:  mov eax, tbl.MN_FFREE
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fst_r:  mov eax, tbl.MN_FST
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fstp_r: mov eax, tbl.MN_FSTP
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fucom:  mov eax, tbl.MN_FUCOM
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fucomp: mov eax, tbl.MN_FUCOMP
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r

    .x87_da_r:
        cmp al, 0xE9
        je .x87_fucompp
        cmp dl, 3
        ja .x87_unk
        lea eax, [edx + tbl.MN_FCMOVB]
        mov ecx, tbl.ENC_X87_ST0_STI
        jmp .x87_mk_r
    .x87_fucompp: mov eax, tbl.MN_FUCOMPP
    xor ecx, ecx
    jmp .x87_mk_r

    .x87_db_r:
        cmp al, 0xE0
        je .x87_fneni
        cmp al, 0xE1
        je .x87_fndisi
        cmp al, 0xE2
        je .x87_fnclex
        cmp al, 0xE3
        je .x87_fninit
        cmp al, 0xE4
        je .x87_fnsetpm
        cmp al, 0xE5
        je .x87_frstpm
        cmp dl, 3
        jbe .x87_fcmovn
        cmp dl, 5
        je .x87_fucomi
        cmp dl, 6
        je .x87_fcomi
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_fneni:   mov eax, tbl.MN_FNENI
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fndisi:  mov eax, tbl.MN_FNDISI
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fnsetpm: mov eax, tbl.MN_FNSETPM
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_frstpm:  mov eax, tbl.MN_FRSTPM
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fnclex: mov eax, tbl.MN_FNCLEX
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fninit: mov eax, tbl.MN_FNINIT
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fcmovn: lea eax, [edx + tbl.MN_FCMOVNB]
    mov ecx, tbl.ENC_X87_ST0_STI
    jmp .x87_mk_r
    .x87_fucomi: mov eax, tbl.MN_FUCOMI
    mov ecx, tbl.ENC_X87_ST0_STI
    jmp .x87_mk_r
    .x87_fcomi:  mov eax, tbl.MN_FCOMI
    mov ecx, tbl.ENC_X87_ST0_STI
    jmp .x87_mk_r

    .x87_d9_r:
        test dl, dl
        je .x87_fld_r
        cmp dl, 1
        je .x87_fxch
        cmp al, 0xD0
        je .x87_fnop
        cmp al, 0xE0
        jb .x87_unk
        // D9 E0..FF: direct zero-op x87 math
        cmp al, 0xE0
        je .x87_fchs
        cmp al, 0xE1
        je .x87_fabs
        cmp al, 0xE4
        je .x87_ftst
        cmp al, 0xE5
        je .x87_fxam
        cmp al, 0xE8
        je .x87_fld1
        cmp al, 0xE9
        je .x87_fldl2t
        cmp al, 0xEA
        je .x87_fldl2e
        cmp al, 0xEB
        je .x87_fldpi
        cmp al, 0xEC
        je .x87_fldlg2
        cmp al, 0xED
        je .x87_fldln2
        cmp al, 0xEE
        je .x87_fldz
        cmp al, 0xF0
        je .x87_f2xm1
        cmp al, 0xF1
        je .x87_fyl2x
        cmp al, 0xF2
        je .x87_fptan
        cmp al, 0xF3
        je .x87_fpatan
        cmp al, 0xF4
        je .x87_fxtract
        cmp al, 0xF5
        je .x87_fprem1
        cmp al, 0xF6
        je .x87_fdecstp
        cmp al, 0xF7
        je .x87_fincstp
        cmp al, 0xF8
        je .x87_fprem
        cmp al, 0xF9
        je .x87_fyl2xp1
        cmp al, 0xFA
        je .x87_fsqrt
        cmp al, 0xFB
        je .x87_fsincos
        cmp al, 0xFC
        je .x87_frndint
        cmp al, 0xFD
        je .x87_fscale
        cmp al, 0xFE
        je .x87_fsin
        cmp al, 0xFF
        je .x87_fcos
        mov edx, t.X86_ERR_UNKNOWN
        ret
    .x87_fld_r:   mov eax, tbl.MN_FLD
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fxch:    mov eax, tbl.MN_FXCH
    mov ecx, tbl.ENC_X87_STI
    jmp .x87_mk_r
    .x87_fnop:    mov eax, tbl.MN_FNOP
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fchs:    mov eax, tbl.MN_FCHS
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fabs:    mov eax, tbl.MN_FABS
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_ftst:    mov eax, tbl.MN_FTST
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fxam:    mov eax, tbl.MN_FXAM
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fld1:    mov eax, tbl.MN_FLD1
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fldl2t:  mov eax, tbl.MN_FLDL2T
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fldl2e:  mov eax, tbl.MN_FLDL2E
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fldpi:   mov eax, tbl.MN_FLDPI
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fldlg2:  mov eax, tbl.MN_FLDLG2
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fldln2:  mov eax, tbl.MN_FLDLN2
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fldz:    mov eax, tbl.MN_FLDZ
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_f2xm1:   mov eax, tbl.MN_F2XM1
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fyl2x:   mov eax, tbl.MN_FYL2X
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fptan:   mov eax, tbl.MN_FPTAN
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fpatan:  mov eax, tbl.MN_FPATAN
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fxtract: mov eax, tbl.MN_FXTRACT
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fprem1:  mov eax, tbl.MN_FPREM1
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fdecstp: mov eax, tbl.MN_FDECSTP
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fincstp: mov eax, tbl.MN_FINCSTP
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fprem:   mov eax, tbl.MN_FPREM
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fyl2xp1: mov eax, tbl.MN_FYL2XP1
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fsqrt:   mov eax, tbl.MN_FSQRT
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fsincos: mov eax, tbl.MN_FSINCOS
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_frndint: mov eax, tbl.MN_FRNDINT
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fscale:  mov eax, tbl.MN_FSCALE
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fsin:    mov eax, tbl.MN_FSIN
    xor ecx, ecx
    jmp .x87_mk_r
    .x87_fcos:    mov eax, tbl.MN_FCOS
    xor ecx, ecx
    jmp .x87_mk_r

    .x87_mk:
        xor edx, edx
        mov r8d, 2                  // FEAT_X87
        xor r9d, r9d
        mov r10d, t.EX_MODRM | t.EX_MEM_R
        call _dec_mk_desc
        xor edx, edx
        ret
    .x87_mk_r:
        xor edx, edx
        mov r8d, 2
        xor r9d, r9d
        xor r10d, r10d
        call _dec_mk_desc

        // =====================================================================
        xor edx, edx
        ret
    .x87_unk:
        mov edx, t.X86_ERR_UNKNOWN
    .x87_ret:
        ret

        // 6. Operand Encoding Dispatch (enc = bits 16..23 of rbx)
        // =====================================================================
    _dec_operands:
        mov rax, rbx
        shr rax, 16
        and eax, 0xFF               // enc

        test eax, eax
        jz .op_ok
        cmp eax, tbl.ENC_OPREG
        je .e_opreg
        cmp eax, tbl.ENC_OPREG_D64
        je .e_opreg
        cmp eax, tbl.ENC_AX_OPREG
        je .e_ax_opreg
        cmp eax, tbl.ENC_AL_IMM8
        je .e_al_imm8
        cmp eax, tbl.ENC_AX_IMMZ
        je .e_ax_immz
        cmp eax, tbl.ENC_AX_IMM8
        je .e_ax_imm8
        cmp eax, tbl.ENC_IMM8
        je .e_imm8
        cmp eax, tbl.ENC_IMM16
        je .e_imm16
        cmp eax, tbl.ENC_IMMZ
        je .e_immz
        cmp eax, tbl.ENC_IMM16_IMM8
        je .e_imm16_imm8
        cmp eax, tbl.ENC_OPREG8_IMM8
        je .e_opreg8_imm8
        cmp eax, tbl.ENC_OPREG_IMMV
        je .e_opreg_immv
        cmp eax, tbl.ENC_REL8
        je .e_rel8
        cmp eax, tbl.ENC_RELZ
        je .e_relz
        cmp eax, tbl.ENC_PTR16Z
        je .e_ptr16z
        cmp eax, tbl.ENC_AL_MOFFS
        je .e_al_moffs
        cmp eax, tbl.ENC_AX_MOFFS
        je .e_ax_moffs
        cmp eax, tbl.ENC_MOFFS_AL
        je .e_moffs_al
        cmp eax, tbl.ENC_MOFFS_AX
        je .e_moffs_ax
        cmp eax, tbl.ENC_AL_DX
        je .e_al_dx
        cmp eax, tbl.ENC_AX_DX
        je .e_ax_dx
        cmp eax, tbl.ENC_DX_AL
        je .e_dx_al
        cmp eax, tbl.ENC_DX_AX
        je .e_dx_ax
        cmp eax, tbl.ENC_IMM8_AL
        je .e_imm8_al
        cmp eax, tbl.ENC_IMM8_AX
        je .e_imm8_ax
        cmp eax, tbl.ENC_SEG_ES
        jb .dec_ops_modrm
        cmp eax, tbl.ENC_SEG_GS
        jbe .e_seg_imp

    .dec_ops_modrm:
        cmp eax, tbl.ENC_RM8_R8
        je .e_rm8_r8
        cmp eax, tbl.ENC_RMV_RV
        je .e_rmv_rv
        cmp eax, tbl.ENC_R8_RM8
        je .e_r8_rm8
        cmp eax, tbl.ENC_RV_RMV
        je .e_rv_rmv
        cmp eax, tbl.ENC_RM8_IMM8
        je .e_rm8_imm8
        cmp eax, tbl.ENC_RMV_IMMZ
        je .e_rmv_immz
        cmp eax, tbl.ENC_RMV_IMM8
        je .e_rmv_imm8
        cmp eax, tbl.ENC_RM8
        je .e_rm8
        cmp eax, tbl.ENC_RMV
        je .e_rmv
        cmp eax, tbl.ENC_RMV_D64
        je .e_rmv
        cmp eax, tbl.ENC_RM8_1
        je .e_rm8_1
        cmp eax, tbl.ENC_RM8_CL
        je .e_rm8_cl
        cmp eax, tbl.ENC_RMV_1
        je .e_rmv_1
        cmp eax, tbl.ENC_RMV_CL
        je .e_rmv_cl
        cmp eax, tbl.ENC_RV_RMV_IMM8
        je .e_rv_rmv_imm8
        cmp eax, tbl.ENC_RV_RMV_IMMZ
        je .e_rv_rmv_immz
        cmp eax, tbl.ENC_RMV_RV_IMM8
        je .e_rmv_rv_imm8
        cmp eax, tbl.ENC_RMV_RV_CL
        je .e_rmv_rv_cl
        cmp eax, tbl.ENC_RV_M
        je .e_rv_m
        cmp eax, tbl.ENC_RV_RM8
        je .e_rv_rm8
        cmp eax, tbl.ENC_RV_RM16
        je .e_rv_rm16
        cmp eax, tbl.ENC_R64_RM32
        je .e_r64_rm32
        cmp eax, tbl.ENC_RM16_SREG
        je .e_rm16_sreg
        cmp eax, tbl.ENC_SREG_RM16
        je .e_sreg_rm16
        cmp eax, tbl.ENC_M_ONLY
        je .e_m_only
        cmp eax, tbl.ENC_M16
        je .e_m16
        cmp eax, tbl.ENC_M_FAR
        je .e_m_far
        cmp eax, tbl.ENC_RV_MFAR
        je .e_rv_m
        cmp eax, tbl.ENC_CR_RM
        je .e_cr_rm
        cmp eax, tbl.ENC_RM_CR
        je .e_rm_cr
        cmp eax, tbl.ENC_DR_RM
        je .e_dr_rm
        cmp eax, tbl.ENC_RM_DR
        je .e_rm_dr
        cmp eax, tbl.ENC_RM32_R32
        je .e_rmv_rv
        cmp eax, tbl.ENC_RM16_R16
        je .e_rm16_r16
        cmp eax, tbl.ENC_R32_RM8
        je .e_r32_rm8
        cmp eax, tbl.ENC_R32_RMV
        je .e_r32_rmv
        cmp eax, tbl.ENC_M32
        je .e_m32
        cmp eax, tbl.ENC_M64
        je .e_m64
        cmp eax, tbl.ENC_BMI_R_V_RM
        je .e_bmi_r_v_rm
        cmp eax, tbl.ENC_BMI_R_RM_V
        je .e_bmi_r_rm_v
        cmp eax, tbl.ENC_BMI_V_RM
        je .e_bmi_v_rm
        cmp eax, tbl.ENC_BMI_R_RM_IMM8
        je .e_bmi_r_rm_imm8
        cmp eax, tbl.ENC_NOP_RM
        je .e_nop_rm

        // SIMD / AVX / AVX-512 / MMX / x87
        cmp eax, tbl.ENC_V_VM
        je .e_v_vm
        cmp eax, tbl.ENC_V_VM_2OP
        je .e_v_vm_2op
        cmp eax, tbl.ENC_VM_V
        je .e_vm_v
        cmp eax, tbl.ENC_V_VM_IMM8
        je .e_v_vm_imm8
        cmp eax, tbl.ENC_V_VM_2OP_IMM8
        je .e_v_vm_2op_imm8
        cmp eax, tbl.ENC_VM_V_IMM8
        je .e_vm_v_imm8
        cmp eax, tbl.ENC_V_RM32
        je .e_v_rm32
        cmp eax, tbl.ENC_V_V_RM32
        je .e_v_v_rm32
        cmp eax, tbl.ENC_RM32_V
        je .e_rm32_v
        cmp eax, tbl.ENC_R32_VM
        je .e_r32_vm
        cmp eax, tbl.ENC_R32_VM_IMM8
        je .e_r32_vm_imm8
        cmp eax, tbl.ENC_V_RM32_IMM8
        je .e_v_rm32_imm8
        cmp eax, tbl.ENC_RM32_V_IMM8
        je .e_rm32_v_imm8
        cmp eax, tbl.ENC_V_SHIFT_IMM8
        je .e_v_shift_imm8
        cmp eax, tbl.ENC_V_VM_V4
        je .e_v_vm_v4
        cmp eax, tbl.ENC_MM_MMM
        je .e_mm_mmm
        cmp eax, tbl.ENC_MMM_MM
        je .e_mmm_mm
        cmp eax, tbl.ENC_MM_MMM_IMM8
        je .e_mm_mmm_imm8
        cmp eax, tbl.ENC_MM_RM32
        je .e_mm_rm32
        cmp eax, tbl.ENC_RM32_MM
        je .e_rm32_mm
        cmp eax, tbl.ENC_MM_SHIFT_IMM8
        je .e_mm_shift_imm8
        cmp eax, tbl.ENC_V_VSIB
        je .e_v_vsib
        cmp eax, tbl.ENC_VSIB_V
        je .e_vsib_v
        cmp eax, tbl.ENC_K_K_KM
        je .e_k_k_km
        cmp eax, tbl.ENC_K_KM
        je .e_k_km
        cmp eax, tbl.ENC_KM_K
        je .e_km_k
        cmp eax, tbl.ENC_K_R
        je .e_k_r
        cmp eax, tbl.ENC_R_K
        je .e_r_k
        cmp eax, tbl.ENC_K_K_IMM8
        je .e_k_k_imm8
        cmp eax, tbl.ENC_K_VM_IMM8
        je .e_k_vm_imm8
        cmp eax, tbl.ENC_K_VM
        je .e_k_vm
        cmp eax, tbl.ENC_V_VM_3OP_M
        je .e_v_vm_3op_m

        // x87
        cmp eax, tbl.ENC_X87_M32
        je .e_x87_m32
        cmp eax, tbl.ENC_X87_M64
        je .e_x87_m64
        cmp eax, tbl.ENC_X87_M16
        je .e_x87_m16
        cmp eax, tbl.ENC_X87_M80
        je .e_x87_m80
        cmp eax, tbl.ENC_X87_MENV
        je .e_m_only
        cmp eax, tbl.ENC_X87_ST0_STI
        je .e_x87_st0_sti
        cmp eax, tbl.ENC_X87_STI_ST0
        je .e_x87_sti_st0
        cmp eax, tbl.ENC_X87_STI
        je .e_x87_sti
        cmp eax, tbl.ENC_X87_AX
        je .e_x87_ax
        cmp eax, tbl.ENC_IMM8_SEXT
        je .e_imm8_sext
        cmp eax, tbl.ENC_V_XMM_M8
        je .e_v_xmm_m8
        cmp eax, tbl.ENC_V_XMM_M16
        je .e_v_xmm_m16
        cmp eax, tbl.ENC_V_XMM_M32
        je .e_v_xmm_m32
        cmp eax, tbl.ENC_V_XMM_M64
        je .e_v_xmm_m64
        cmp eax, tbl.ENC_V_M128
        je .e_v_m128
        cmp eax, tbl.ENC_V_M256
        je .e_v_m256
        cmp eax, tbl.ENC_V_V_XMM_M128_IMM8
        je .e_v_v_xmm_m128_imm8
        cmp eax, tbl.ENC_XMM_M128_V_IMM8
        je .e_xmm_m128_v_imm8
        cmp eax, tbl.ENC_V_V_YMM_M256_IMM8
        je .e_v_v_ymm_m256_imm8
        cmp eax, tbl.ENC_YMM_M256_V_IMM8
        je .e_ymm_m256_v_imm8
        cmp eax, tbl.ENC_V_HALF
        je .e_v_half
        cmp eax, tbl.ENC_HALF_V
        je .e_half_v
        cmp eax, tbl.ENC_HALF_V_IMM8
        je .e_half_v_imm8
        cmp eax, tbl.ENC_V_QUART
        je .e_v_quart
        cmp eax, tbl.ENC_QUART_V
        je .e_quart_v
        cmp eax, tbl.ENC_V_EIGHTH
        je .e_v_eighth
        cmp eax, tbl.ENC_EIGHTH_V
        je .e_eighth_v
        cmp eax, tbl.ENC_K_VM_2OP_IMM8
        je .e_k_vm_2op_imm8
        cmp eax, tbl.ENC_V_GP
        je .e_v_gp
        cmp eax, tbl.ENC_V_K
        je .e_v_k
        cmp eax, tbl.ENC_K_V
        je .e_k_v
        cmp eax, tbl.ENC_V_SHIFT_V
        je .e_v_shift_v
        cmp eax, tbl.ENC_V_EVEX_SHIFT_IMM8
        je .e_v_evex_shift_imm8
        cmp eax, tbl.ENC_TMM_TMM_TMM
        je .e_tmm_tmm_tmm
        cmp eax, tbl.ENC_TMM_SIBMEM
        je .e_tmm_sibmem
        cmp eax, tbl.ENC_SIBMEM_TMM
        je .e_sibmem_tmm
        cmp eax, tbl.ENC_TMM_ONLY
        je .e_tmm_only
        cmp eax, tbl.ENC_M512
        je .e_m512
        cmp eax, tbl.ENC_3DNOW
        je .e_3dnow
        cmp eax, tbl.ENC_V_RM16
        je .e_v_rm16
        cmp eax, tbl.ENC_RM16_V
        je .e_rm16_v
        cmp eax, tbl.ENC_V_SH_M16
        je .e_v_sh_m16
        cmp eax, tbl.ENC_SH_M16_V
        je .e_sh_m16_v
        cmp eax, tbl.ENC_V_V_M64
        je .e_v_v_m64
        cmp eax, tbl.ENC_M64_V
        je .e_m64_v
        cmp eax, tbl.ENC_V_VM_3OP_M_V
        je .e_v_vm_3op_m_v
        cmp eax, tbl.ENC_K_K
        je .e_k_k
        cmp eax, tbl.ENC_V_VSIB_D
        je .e_v_vsib_d
        cmp eax, tbl.ENC_V_VSIB_Q
        je .e_v_vsib_q
        cmp eax, tbl.ENC_VSIB_V_D
        je .e_vsib_v_d
        cmp eax, tbl.ENC_VSIB_V_Q
        je .e_vsib_v_q
        cmp eax, tbl.ENC_V_VM_XMM0
        je .e_v_vm_xmm0
        cmp eax, tbl.ENC_TR_RM
        je .e_tr_rm
        cmp eax, tbl.ENC_RM_TR
        je .e_rm_tr
        mov edx, t.X86_ERR_UNKNOWN
        ret

    // ---- Non-ModRM Operand Encodings ----
    .e_opreg:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_opreg
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_ax_opreg:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        xor eax, eax
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_opreg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_al_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        mov ecx, 1
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_ax_immz:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_immz_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_ax_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp ecx, 8
        jne .e_ax_i8_s
        mov ecx, 4
    .e_ax_i8_s:
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_imm16:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 2
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_immz:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_immz_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_imm16_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 2
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_opreg8_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        call _dec_set_opreg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_opreg_immv:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_opreg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp ecx, 8
        je .e_imm64
        cmp ecx, 2
        je .e_imm16_2
        call _dec_read_u32
        test edx, edx
        jnz .op_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 4
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_imm16_2:
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 2
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_imm64:
        call _dec_read_u64
        test edx, edx
        jnz .op_ret
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 8
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rel8:
        call _dec_read_u8
        test edx, edx
        jnz .op_ret
        movsx rax, al
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REL
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_relz:
        cmp byte [r15 + t.X86Insn.osize], 2
        je .e_rel16
        call _dec_read_u32
        test edx, edx
        jnz .op_ret
        movsxd rax, eax
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REL
        mov byte [rdi + t.X86Operand.size], 4
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret
    .e_rel16:
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        movsx rax, ax
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REL
        mov byte [rdi + t.X86Operand.size], 2
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_ptr16z:
        cmp byte [r15 + t.X86Insn.osize], 2
        je .e_ptr16_16
        call _dec_read_u32
        test edx, edx
        jnz .op_ret
        mov r8, rax
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        shl rax, 32
        or rax, r8
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_PTR
        mov byte [rdi + t.X86Operand.size], 6
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret
    .e_ptr16_16:
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        mov r8, rax
        call _dec_read_u16
        test edx, edx
        jnz .op_ret
        shl rax, 32
        or rax, r8
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_PTR
        mov byte [rdi + t.X86Operand.size], 4
        mov qword [rdi + t.X86Operand.imm_or_disp], rax
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_al_moffs:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        mov ecx, 1
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 1
        call _dec_read_moffs_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_ax_moffs:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_read_moffs_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_moffs_al:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        call _dec_read_moffs_op
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        mov ecx, 1
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_moffs_ax:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_read_moffs_op
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_al_dx:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        mov ecx, 1
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov eax, 2
        mov ecx, 2
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_ax_dx:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp ecx, 8
        jne .e_axd_1
        mov ecx, 4
    .e_axd_1: call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov eax, 2
        mov ecx, 2
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_dx_al:
        lea rdi, [r15 + t.X86Insn.operands]
        mov eax, 2
        mov ecx, 2
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        mov ecx, 1
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_dx_ax:
        lea rdi, [r15 + t.X86Insn.operands]
        mov eax, 2
        mov ecx, 2
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp ecx, 8
        jne .e_dxa_1
        mov ecx, 4
    .e_dxa_1: call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_imm8_al:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        mov ecx, 1
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e_imm8_ax:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        movzx ecx, byte [r15 + t.X86Insn.osize]
        cmp ecx, 8
        jne .e_i8a_1
        mov ecx, 4
    .e_i8a_1: call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_seg_imp:
        sub eax, tbl.ENC_SEG_ES
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 2
        mov byte [rdi + t.X86Operand.reg_class], t.RC_SEG
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    // ---- ModRM GP Integer Encodings ----
    .e_rm8_r8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 1
        call _dec_set_modrm_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rmv_rv:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r8_rm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rv_rmv:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm8_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rmv_immz:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_immz_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rmv_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_sext_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_rmv:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_rm8_1:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], 1
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm8_cl:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov eax, 1
        mov ecx, 1
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rmv_1:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov byte [rdi + t.X86Operand.kind], t.OP_IMM
        mov byte [rdi + t.X86Operand.size], 1
        mov qword [rdi + t.X86Operand.imm_or_disp], 1
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rmv_cl:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov eax, 1
        mov ecx, 1
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rv_rmv_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_sext_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_rv_rmv_immz:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_immz_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_rmv_rv_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_rmv_rv_cl:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov eax, 1
        mov ecx, 1
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_rv_m:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 0xC0
        cmp eax, 0xC0
        je .op_inv
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor ecx, ecx
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_NO_SZ
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rv_rm8:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rv_rm16:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 2
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r64_rm32:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 4
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm16_sreg:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 2
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        cmp eax, 5
        ja .op_inv
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 2
        mov byte [rdi + t.X86Operand.reg_class], t.RC_SEG
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_sreg_rm16:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        cmp eax, 5
        ja .op_inv
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 2
        mov byte [rdi + t.X86Operand.reg_class], t.RC_SEG
        mov byte [rdi + t.X86Operand.reg_id], al
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 2
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_m_far:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 0xC0
        cmp eax, 0xC0
        je .op_inv
    .e_m_only:
        lea rdi, [r15 + t.X86Insn.operands]
        xor ecx, ecx
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        or byte [rdi + t.X86Operand.mem_flags], t.MEM_NO_SZ
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_m16:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 2
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_m32:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 4
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_m64:
        mov ecx, 8
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
        jz .e_m64_1
        mov ecx, 16
    .e_m64_1:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_cr_rm:
        mov esi, t.RC_CR
        jmp .e_sys_rm
    .e_dr_rm:
        mov esi, t.RC_DR
        jmp .e_sys_rm
    .e_tr_rm:
        mov esi, t.RC_TR
    .e_sys_rm:
        mov ecx, 4
        cmp ebp, 64
        jne .e_sr1
        mov ecx, 8
    .e_sr1:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
        jz .e_sr2
        or eax, 8
    .e_sr2:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_B
        jz .e_sr3
        or eax, 8
    .e_sr3:
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm_cr:
        mov esi, t.RC_CR
        jmp .e_rm_sys
    .e_rm_dr:
        mov esi, t.RC_DR
        jmp .e_rm_sys
    .e_rm_tr:
        mov esi, t.RC_TR
    .e_rm_sys:
        mov ecx, 4
        cmp ebp, 64
        jne .e_rs1
        mov ecx, 8
    .e_rs1:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_B
        jz .e_rs2
        or eax, 8
    .e_rs2:
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_R
        jz .e_rs3
        or eax, 8
    .e_rs3:
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm16_r16:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 2
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 2
        call _dec_set_modrm_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r32_rm8:
        mov ecx, 4
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
        jz .e_r32_8_1
        mov ecx, 8
    .e_r32_8_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 1
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r32_rmv:
        mov ecx, 4
        test dword [r15 + t.X86Insn.prefixes], t.PFX_REX_W
        jz .e_r32_v_1
        mov ecx, 8
    .e_r32_v_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // BMI1/2 GP VEX encodings (32-bit if W=0, 64-bit if W=1)
    .e_bmi_r_v_rm:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .eb1_1
        mov ecx, 8
    .eb1_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_bmi_r_rm_v:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .eb2_1
        mov ecx, 8
    .eb2_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_bmi_v_rm:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .eb3_1
        mov ecx, 8
    .eb3_1:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        call _dec_set_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_bmi_r_rm_imm8:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .eb4_1
        mov ecx, 8
    .eb4_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_nop_rm:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx ecx, byte [r15 + t.X86Insn.osize]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    // ---- SIMD / AVX / AVX-512 / MMX Encodings ----
    .e_v_vm:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .e_vvm_2op
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret
    .e_vvm_2op:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_vm_2op:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_vm_3op_m:
        // vmovss/vmovsd: 2-op if mem, 3-op if reg-reg
        call _dec_get_vec_shape
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 6
        cmp al, 3
        je .e_v_vm
        jmp .e_v_vm_2op

    .e_vm_v:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_vm_imm8:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .e_vvmi_2
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 96]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 4
        xor edx, edx
        ret
    .e_vvmi_2:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_v_vm_2op_imm8:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_vm_v_imm8:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_v_rm32:
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evr_1
        mov ecx, 8
    .evr_1:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_v_rm32:
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .evvr_2
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evvr_3
        mov ecx, 8
    .evvr_3:
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret
    .evvr_2:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evvr_4
        mov ecx, 8
    .evvr_4:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm32_v:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .erv_1
        mov ecx, 8
    .erv_1:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r32_vm:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ervm_1
        mov ecx, 8
    .ervm_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r32_vm_imm8:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ervmi_1
        mov ecx, 8
    .ervmi_1:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_gp_reg
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_v_rm32_imm8:
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .evri_2
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evri_3
        mov ecx, 8
    .evri_3:
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 96]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 4
        xor edx, edx
        ret
    .evri_2:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evri_4
        mov ecx, 8
    .evri_4:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_rm32_v_imm8:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ervi_1
        mov ecx, 8
    .ervi_1:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_v_shift_imm8:
        call _dec_get_vec_shape
        test dword [r15 + t.X86Insn.prefixes], t.PFX_VEX2 | t.PFX_VEX3 | t.PFX_EVEX
        jz .evsi_2
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret
    .evsi_2:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_vm_v4:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_read_u8
        test edx, edx
        jnz .op_ret
        shr eax, 4
        cmp ebp, 64
        je .ev4_1
        and eax, 7
    .ev4_1:
        lea rdi, [r15 + t.X86Insn.operands + 96]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], cl
        mov byte [rdi + t.X86Operand.reg_class], sil
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 4
        xor edx, edx
        ret

    // MMX
    .e_mm_mmm:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_mm_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 8
        mov esi, t.RC_MM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_mmm_mm:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 8
        mov esi, t.RC_MM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_mm_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_mm_mmm_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_mm_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 8
        mov esi, t.RC_MM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_mm_rm32:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_mm_reg
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .emr_1
        mov ecx, 8
    .emr_1:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        // 0F C4 (pinsrw mm, r32/m16, imm8): word mem size + imm8 operand
        cmp byte [r15 + t.X86Insn.opcode_map], t.MAP_0F
        jne .emr_2op
        cmp byte [r15 + t.X86Insn.opcode], 0xC4
        jne .emr_2op
        cmp byte [rdi + t.X86Operand.kind], t.OP_MEM
        jne .emr_pinsrw_i8
        mov byte [rdi + t.X86Operand.size], 2
    .emr_pinsrw_i8:
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret
    .emr_2op:
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm32_mm:
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .erm_1
        mov ecx, 8
    .erm_1:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_mm_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_mm_shift_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 8
        mov esi, t.RC_MM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // VSIB Gather / Scatter
    .e_v_vsib:
        call _dec_get_vec_shape
        mov al, t.MEM_VSIB_XMM
        cmp esi, t.RC_YMM
        jne .evs_1
        mov al, t.MEM_VSIB_YMM
    .evs_1:
        cmp esi, t.RC_ZMM
        jne .evs_2
        mov al, t.MEM_VSIB_ZMM
    .evs_2:
        mov byte [r15 + t.X86Insn.operands + 32 + t.X86Operand.mem_flags], al
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        test dword [r15 + t.X86Insn.prefixes], t.PFX_EVEX
        jnz .evs_evex
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_set_vvvv_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret
    .evs_evex:
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_vsib_v:
        call _dec_get_vec_shape
        mov al, t.MEM_VSIB_XMM
        cmp esi, t.RC_YMM
        jne .evsv_1
        mov al, t.MEM_VSIB_YMM
    .evsv_1:
        cmp esi, t.RC_ZMM
        jne .evsv_2
        mov al, t.MEM_VSIB_ZMM
    .evsv_2:
        mov byte [r15 + t.X86Insn.operands + t.X86Operand.mem_flags], al
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // AVX-512 Opmask k0..k7 encodings
    .e_k_k_km:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        and eax, 7
        call _dec_set_k_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov ecx, 2
        mov esi, t.RC_K
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_k_km:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 2
        mov esi, t.RC_K
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_km_k:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 2
        mov esi, t.RC_K
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_k_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_k_r:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .ekr_1
        mov ecx, 8
    .ekr_1:
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_r_k:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .erk_1
        mov ecx, 8
    .erk_1:
        call _dec_set_modrm_gp_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 2
        mov esi, t.RC_K
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_k_k_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 2
        mov esi, t.RC_K
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_k_vm_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 96]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 4
        xor edx, edx
        ret

    .e_k_vm:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    // x87 Encodings
    .e_x87_m32: mov ecx, 4
    jmp .e_x87_m
    .e_x87_m64: mov ecx, 8
    jmp .e_x87_m
    .e_x87_m16: mov ecx, 2
    jmp .e_x87_m
    .e_x87_m80: mov ecx, 10
    .e_x87_m:
        lea rdi, [r15 + t.X86Insn.operands]
        mov esi, t.RC_ST
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_x87_st0_sti:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        call _dec_set_st_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 7
        call _dec_set_st_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_x87_sti_st0:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 7
        call _dec_set_st_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor eax, eax
        call _dec_set_st_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_x87_sti:
        lea rdi, [r15 + t.X86Insn.operands]
        movzx eax, byte [r15 + t.X86Insn.modrm]
        and eax, 7
        call _dec_set_st_reg
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_x87_ax:
        lea rdi, [r15 + t.X86Insn.operands]
        xor eax, eax
        mov ecx, 2
        call _dec_set_gp_reg
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_imm8_sext:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_read_imm8_sext_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_v_xmm_m8:
        mov r9d, 1
        jmp .e_v_xmm_mn
    .e_v_xmm_m16:
        mov r9d, 2
        jmp .e_v_xmm_mn
    .e_v_xmm_m32:
        mov r9d, 4
        jmp .e_v_xmm_mn
    .e_v_xmm_m64:
        mov r9d, 8
    .e_v_xmm_mn:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, r9d
        mov esi, t.RC_XMM
        cmp byte [r15 + t.X86Insn.modrm], 0xC0
        jb .e_v_xmm_mn_go
        mov ecx, 16
    .e_v_xmm_mn_go:
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_m128:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_m256:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 32
        mov esi, t.RC_YMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_v_xmm_m128_imm8:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 96]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 4
        xor edx, edx
        ret

    .e_xmm_m128_v_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 16
        mov esi, t.RC_XMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_v_v_ymm_m256_imm8:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov ecx, 32
        mov esi, t.RC_YMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 96]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 4
        xor edx, edx
        ret

    .e_ymm_m256_v_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 32
        mov esi, t.RC_YMM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    // Half-width source (ZMM->YMM/m256, YMM->XMM/m128, XMM->XMM/m64)
    .e_v_half:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        shr ecx, 1                  // half mem size: 32, 16, or 8
        cmp esi, t.RC_ZMM
        je .evh_z
        mov esi, t.RC_XMM
        jmp .evh_go
    .evh_z:
        mov esi, t.RC_YMM
    .evh_go:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // Half-width dest (modrm.reg = half if V->V convert like vcvtpd2ps, or modrm.rm = half if vpmov* store)
    // Note: if EX_MEM_W set -> dst is rm (half), src is reg (full) (e.g. vpmovwb/dw/qd, vcvtps2ph)
    //       else             -> dst is reg (half), src is rm (full) (e.g. vcvtpd2ps/dq, vcvtneps2bf16)
    .e_half_v:
        mov rax, rbx
        shr rax, 40
        test al, t.EX_MEM_W
        jnz .ehv_store
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        shr ecx, 1
        cmp esi, t.RC_ZMM
        je .ehv_rz
        mov esi, t.RC_XMM
        jmp .ehv_rgo
    .ehv_rz:
        mov esi, t.RC_YMM
    .ehv_rgo:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .ehv_store:
        call _dec_get_vec_shape
        shr ecx, 1
        cmp esi, t.RC_ZMM
        je .ehv_sz
        mov esi, t.RC_XMM
        jmp .ehv_sgo
    .ehv_sz:
        mov esi, t.RC_YMM
    .ehv_sgo:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_half_v_imm8:
        call _dec_get_vec_shape
        shr ecx, 1
        cmp esi, t.RC_ZMM
        je .ehvi_z
        mov esi, t.RC_XMM
        jmp .ehvi_go
    .ehvi_z:
        mov esi, t.RC_YMM
    .ehvi_go:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    // Quarter-width source (ZMM->XMM/m128, YMM->XMM/m64, XMM->XMM/m32)
    .e_v_quart:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        shr ecx, 2
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_quart_v:
        mov rax, rbx
        shr rax, 40
        test al, t.EX_MEM_W
        jnz .eqv_store
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .eqv_store:
        call _dec_get_vec_shape
        shr ecx, 2
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // Eighth-width source/dest (ZMM->XMM/m64, YMM->XMM/m32, XMM->XMM/m16)
    .e_v_eighth:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        shr ecx, 3
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_eighth_v:
        call _dec_get_vec_shape
        shr ecx, 3
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // vfpclass*: k(reg), V/m(rm), imm8
    .e_k_vm_2op_imm8:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    // vpbroadcastb/w/d/q V, r32/r64
    .e_v_gp:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evg_1
        mov ecx, 8
    .evg_1:
        mov esi, t.RC_GP
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // vpmovm2*: V(reg), k(rm)
    .e_v_k:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov ecx, 2
        mov esi, t.RC_K
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // vpmov*2m: k(reg), V(rm)
    .e_k_v:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // EVEX/AVX shift by xmm/m128 count: V(reg), V(vvvv), xmm/m128(rm)
    .e_v_shift_v:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        mov ecx, 16
        mov esi, t.RC_XMM
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    // EVEX shift/rotate by imm8: V(vvvv), V/m(rm), imm8
    .e_v_evex_shift_imm8:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_read_imm8_op
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    // AMX encodings
    .e_tmm_tmm_tmm:
        // op0 = tmm(reg), op1 = tmm(rm), op2 = tmm(vvvv)
        movzx eax, byte [r15 + t.X86Insn.modrm]
        mov ecx, eax
        shr eax, 3
        and eax, 7
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], al
        and ecx, 7
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], cl
        movzx eax, byte [r15 + t.X86Insn.vex_vvvv]
        and eax, 7
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_tmm_sibmem:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], al
        lea rdi, [r15 + t.X86Insn.operands + 32]
        xor ecx, ecx
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        or byte [r15 + t.X86Insn.operands + 32 + t.X86Operand.mem_flags], t.MEM_NO_SZ
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_sibmem_tmm:
        lea rdi, [r15 + t.X86Insn.operands]
        xor ecx, ecx
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        or byte [r15 + t.X86Insn.operands + t.X86Operand.mem_flags], t.MEM_NO_SZ
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_tmm_only:
        movzx eax, byte [r15 + t.X86Insn.modrm]
        shr eax, 3
        and eax, 7
        lea rdi, [r15 + t.X86Insn.operands]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 0
        mov byte [rdi + t.X86Operand.reg_class], t.RC_TMM
        mov byte [rdi + t.X86Operand.reg_id], al
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    .e_m512:
        lea rdi, [r15 + t.X86Insn.operands]
        mov ecx, 64
        mov esi, t.RC_GP
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        or byte [r15 + t.X86Insn.operands + t.X86Operand.mem_flags], t.MEM_NO_SZ
        mov byte [r15 + t.X86Insn.op_count], 1
        xor edx, edx
        ret

    // 3DNow! 0F 0F /r [sib] [disp] ib_opcode
    .e_3dnow:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_mm_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        mov ecx, 8
        mov esi, t.RC_MM
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_read_u8
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.opcode_map], t.MAP_3DNOW
        mov byte [r15 + t.X86Insn.opcode], al
        lea r8, [rel tbl.tbl_3dnow]
        movzx ecx, word [r8 + rax*2]
        test ecx, ecx
        jz .e3dn_unk
        mov word [r15 + t.X86Insn.mnemonic], cx
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret
    .e3dn_unk:
        mov edx, t.X86_ERR_UNKNOWN
        ret

    // vmovw xmm, r32/m16 and r32/m16, xmm
    .e_v_rm16:
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov ecx, 2
        cmp byte [r15 + t.X86Insn.modrm], 0xC0
        jb .evr16_go
        mov ecx, 4
    .evr16_go:
        mov esi, t.RC_GP
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_rm16_v:
        mov ecx, 2
        cmp byte [r15 + t.X86Insn.modrm], 0xC0
        jb .er16v_go
        mov ecx, 4
    .er16v_go:
        mov esi, t.RC_GP
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // vmovsh load/reg and store/reg
    .e_v_sh_m16:
        mov esi, t.RC_XMM
        mov ecx, 2
        cmp byte [r15 + t.X86Insn.modrm], 0xC0
        jae .e_v_vm
        jmp .e_v_vm_2op

    .e_sh_m16_v:
    .e_v_vm_3op_m_v:
        call _dec_get_vec_shape
        cmp byte [r15 + t.X86Insn.modrm], 0xC0
        jb .e_vm_v
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_v_v_m64:
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_vvvv_vec_reg
        mov ecx, 8
        lea rdi, [r15 + t.X86Insn.operands + 64]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

    .e_m64_v:
        mov esi, t.RC_XMM
        mov ecx, 8
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_k_k:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_k_reg
        mov ecx, 2
        mov esi, t.RC_K
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    // EVEX VSIB Gather/Scatter with exact element size (4 if W=0, 8 if W=1) & index vector width
    .e_v_vsib_d:
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        // 32-bit indices: if W=0 (dd/dps), index reg == data reg; if W=1 (dq/dpd), index reg is half width
        mov al, t.MEM_VSIB_XMM
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .evsd_w1
        cmp esi, t.RC_YMM
        jne .evsd_0a
        mov al, t.MEM_VSIB_YMM
    .evsd_0a:
        cmp esi, t.RC_ZMM
        jne .evsd_go
        mov al, t.MEM_VSIB_ZMM
        jmp .evsd_go
    .evsd_w1:
        cmp esi, t.RC_ZMM
        jne .evsd_go
        mov al, t.MEM_VSIB_YMM
    .evsd_go:
        mov byte [r15 + t.X86Insn.operands + 32 + t.X86Operand.mem_flags], al
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evsd_sz
        mov ecx, 8
    .evsd_sz:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_vsib_q:
        call _dec_get_vec_shape
        // 64-bit indices: if W=1 (qq/qpd), data reg == VL, idx reg == VL;
        // if W=0 (qd/qps), data reg is half of VL (ZMM->YMM, YMM->XMM, XMM->XMM), idx reg == VL!
        mov al, t.MEM_VSIB_XMM
        cmp esi, t.RC_YMM
        jne .evsq_0a
        mov al, t.MEM_VSIB_YMM
    .evsq_0a:
        cmp esi, t.RC_ZMM
        jne .evsq_0b
        mov al, t.MEM_VSIB_ZMM
    .evsq_0b:
        mov byte [r15 + t.X86Insn.operands + 32 + t.X86Operand.mem_flags], al
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .evsq_dst
        shr ecx, 1
        cmp esi, t.RC_ZMM
        je .evsq_dz
        mov esi, t.RC_XMM
        jmp .evsq_dst
    .evsq_dz:
        mov esi, t.RC_YMM
    .evsq_dst:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .evsq_sz
        mov ecx, 8
    .evsq_sz:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_vsib_v_d:
        call _dec_get_vec_shape
        mov al, t.MEM_VSIB_XMM
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .esvd_w1
        cmp esi, t.RC_YMM
        jne .esvd_0a
        mov al, t.MEM_VSIB_YMM
    .esvd_0a:
        cmp esi, t.RC_ZMM
        jne .esvd_go
        mov al, t.MEM_VSIB_ZMM
        jmp .esvd_go
    .esvd_w1:
        cmp esi, t.RC_ZMM
        jne .esvd_go
        mov al, t.MEM_VSIB_YMM
    .esvd_go:
        mov byte [r15 + t.X86Insn.operands + t.X86Operand.mem_flags], al
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .esvd_sz
        mov ecx, 8
    .esvd_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_vsib_v_q:
        call _dec_get_vec_shape
        mov al, t.MEM_VSIB_XMM
        cmp esi, t.RC_YMM
        jne .esvq_0a
        mov al, t.MEM_VSIB_YMM
    .esvq_0a:
        cmp esi, t.RC_ZMM
        jne .esvq_0b
        mov al, t.MEM_VSIB_ZMM
    .esvq_0b:
        mov byte [r15 + t.X86Insn.operands + t.X86Operand.mem_flags], al
        mov ecx, 4
        cmp byte [r15 + t.X86Insn.vex_w], 0
        je .esvq_sz
        mov ecx, 8
    .esvq_sz:
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        call _dec_get_vec_shape
        cmp byte [r15 + t.X86Insn.vex_w], 0
        jne .esvq_src
        shr ecx, 1
        cmp esi, t.RC_ZMM
        je .esvq_sz2
        mov esi, t.RC_XMM
        jmp .esvq_src
    .esvq_sz2:
        mov esi, t.RC_YMM
    .esvq_src:
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_set_modrm_vec_reg
        mov byte [r15 + t.X86Insn.op_count], 2
        xor edx, edx
        ret

    .e_v_vm_xmm0:
        mov esi, t.RC_XMM
        mov ecx, 16
        lea rdi, [r15 + t.X86Insn.operands]
        call _dec_set_modrm_vec_reg
        lea rdi, [r15 + t.X86Insn.operands + 32]
        call _dec_decode_modrm_rm
        test edx, edx
        jnz .op_ret
        lea rdi, [r15 + t.X86Insn.operands + 64]
        mov byte [rdi + t.X86Operand.kind], t.OP_REG
        mov byte [rdi + t.X86Operand.size], 16
        mov byte [rdi + t.X86Operand.reg_class], t.RC_XMM
        mov byte [rdi + t.X86Operand.reg_id], 0
        mov byte [r15 + t.X86Insn.op_count], 3
        xor edx, edx
        ret

        // =====================================================================
    .op_ok:
        xor edx, edx
        ret
    .op_inv:
        mov edx, t.X86_ERR_INVALID
    .op_ret:
        ret

end
end
