// tools/defogger/script/pred_stub.asm — Layer 1: Compact KSP1 bare-metal stub predicate compiler, verifier & evaluator
// Dependencies: tools/defogger/script/types.asm, tools/defogger/script/verifier.asm
// Zero OS calls, zero dynamic allocation, <=256B bytecode, <=32 stack cells.
// Regions: rodata, text

import "defogger/script/types.asm" as ks
import "defogger/script/verifier.asm" as ver

if_arch x86
    bits 64
end

if_arch x86_64
    contract ks_pred_compile_stub
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2560
        stack_net 0
    end
    contract ks_pred_verify_stub
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract ks_pred_eval
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1216
        stack_net 0
    end
end

// KSP1 opcode metadata: 3 bytes per opcode [imm_bytes: u8, min_in: u8, delta: i8]
region rodata, align=8
ksp_op_info:
    byte 0, 1,  0   // 0x00 KSP_OP_RET
    byte 1, 0,  1   // 0x01 KSP_OP_PUSH_U8
    byte 4, 0,  1   // 0x02 KSP_OP_PUSH_U32
    byte 8, 0,  1   // 0x03 KSP_OP_PUSH_U64
    byte 8, 0,  1   // 0x04 KSP_OP_PUSH_I64
    byte 1, 0,  1   // 0x05 KSP_OP_PUSH_BOOL
    byte 1, 0,  1   // 0x06 KSP_OP_PUSH_UNK
    byte 2, 0,  1   // 0x07 KSP_OP_REG
    byte 0, 1,  0   // 0x08 KSP_OP_MEM8
    byte 0, 1,  0   // 0x09 KSP_OP_MEM16
    byte 0, 1,  0   // 0x0a KSP_OP_MEM32
    byte 0, 1,  0   // 0x0b KSP_OP_MEM64
    byte 0, 1,  1   // 0x0c KSP_OP_DUP
    byte 0, 1, -1   // 0x0d KSP_OP_DROP
    byte 0, 2,  0   // 0x0e KSP_OP_SWAP
    byte 0, 2,  1   // 0x0f KSP_OP_OVER
    byte 0, 2, -1   // 0x10 KSP_OP_ADD
    byte 0, 2, -1   // 0x11 KSP_OP_SUB
    byte 0, 2, -1   // 0x12 KSP_OP_MUL
    byte 0, 2, -1   // 0x13 KSP_OP_UDIV
    byte 0, 2, -1   // 0x14 KSP_OP_SDIV
    byte 0, 2, -1   // 0x15 KSP_OP_UMOD
    byte 0, 2, -1   // 0x16 KSP_OP_SMOD
    byte 0, 1,  0   // 0x17 KSP_OP_NEG
    byte 0, 2, -1   // 0x18 KSP_OP_BIT_AND
    byte 0, 2, -1   // 0x19 KSP_OP_BIT_OR
    byte 0, 2, -1   // 0x1a KSP_OP_BIT_XOR
    byte 0, 2, -1   // 0x1b KSP_OP_SHL
    byte 0, 2, -1   // 0x1c KSP_OP_SHR
    byte 0, 2, -1   // 0x1d KSP_OP_SAR
    byte 0, 2, -1   // 0x1e KSP_OP_EQ
    byte 0, 2, -1   // 0x1f KSP_OP_NE
    byte 0, 2, -1   // 0x20 KSP_OP_ULT
    byte 0, 2, -1   // 0x21 KSP_OP_ULE
    byte 0, 2, -1   // 0x22 KSP_OP_UGT
    byte 0, 2, -1   // 0x23 KSP_OP_UGE
    byte 0, 2, -1   // 0x24 KSP_OP_SLT
    byte 0, 2, -1   // 0x25 KSP_OP_SLE
    byte 0, 2, -1   // 0x26 KSP_OP_SGT
    byte 0, 2, -1   // 0x27 KSP_OP_SGE
    byte 0, 2, -1   // 0x28 KSP_OP_LAND
    byte 0, 2, -1   // 0x29 KSP_OP_LOR
    byte 0, 1,  0   // 0x2a KSP_OP_LNOT
    byte 0, 1,  0   // 0x2b KSP_OP_KNOWN
    byte 1, 1,  0   // 0x2c KSP_OP_CAST

ksp_eval_dispatch:
    qword ksp_ev_ret        // 0x00
    qword ksp_ev_push_u8    // 0x01
    qword ksp_ev_push_u32   // 0x02
    qword ksp_ev_push_u64   // 0x03
    qword ksp_ev_push_i64   // 0x04
    qword ksp_ev_push_bool  // 0x05
    qword ksp_ev_push_unk   // 0x06
    qword ksp_ev_reg        // 0x07
    qword ksp_ev_mem8       // 0x08
    qword ksp_ev_mem16      // 0x09
    qword ksp_ev_mem32      // 0x0a
    qword ksp_ev_mem64      // 0x0b
    qword ksp_ev_dup        // 0x0c
    qword ksp_ev_drop       // 0x0d
    qword ksp_ev_swap       // 0x0e
    qword ksp_ev_over       // 0x0f
    qword ksp_ev_add        // 0x10
    qword ksp_ev_sub        // 0x11
    qword ksp_ev_mul        // 0x12
    qword ksp_ev_udiv       // 0x13
    qword ksp_ev_sdiv       // 0x14
    qword ksp_ev_umod       // 0x15
    qword ksp_ev_smod       // 0x16
    qword ksp_ev_neg        // 0x17
    qword ksp_ev_bit_and    // 0x18
    qword ksp_ev_bit_or     // 0x19
    qword ksp_ev_bit_xor    // 0x1a
    qword ksp_ev_shl        // 0x1b
    qword ksp_ev_shr        // 0x1c
    qword ksp_ev_sar        // 0x1d
    qword ksp_ev_eq         // 0x1e
    qword ksp_ev_ne         // 0x1f
    qword ksp_ev_ult        // 0x20
    qword ksp_ev_ule        // 0x21
    qword ksp_ev_ugt        // 0x22
    qword ksp_ev_uge        // 0x23
    qword ksp_ev_slt        // 0x24
    qword ksp_ev_sle        // 0x25
    qword ksp_ev_sgt        // 0x26
    qword ksp_ev_sge        // 0x27
    qword ksp_ev_land       // 0x28
    qword ksp_ev_lor        // 0x29
    qword ksp_ev_lnot       // 0x2a
    qword ksp_ev_known      // 0x2b
    qword ksp_ev_cast       // 0x2c
end

// Inline call stack frame for ks_pred_compile_stub (200 bytes)
PC_STK_BASE = 0     // 8 x 16 bytes (cur_ptr, end_ptr) = 128
PC_IMG      = 128
PC_WTBL     = 136
PC_CODE     = 144
PC_CONST    = 152
PC_OUT      = 160
PC_CAP      = 168
PC_DEPTH    = 176
PC_PEAK     = 180
PC_CUR_STK  = 184
PC_FRAME    = 200   // 6 pushes (48) + 8 ret + 200 = 256 (16B aligned)

// Evaluator stack frame (584 bytes: 6 pushes 48 + 8 ret + 584 = 640, 16B aligned)
PE_STK      = 0     // KsVal[32] = 512 bytes
PE_BIND     = 512
PE_MR_MAX   = 520
PE_MB_MAX   = 524
PE_MR_USED  = 528
PE_MB_USED  = 532
PE_END      = 536
PE_FRAME    = 584

region text, align=16
if_arch x86_64

// ============================================================================
// ks_pred_verify_stub(rdi=ksp_ptr, rsi=ksp_len) -> rax = KS_OK or negative KS_ERR_*
// ============================================================================
ks_pred_verify_stub:
    test rdi, rdi
    jz .pv_bad_img
    cmp rsi, ks.KspHeader.SIZE
    jb .pv_bad_img
    cmp rsi, ks.KS_MAX_KSP_BYTES
    ja .pv_bad_img

    mov eax, [rdi + ks.KspHeader.magic]
    cmp eax, ks.KSP_MAGIC
    jne .pv_bad_magic
    movzx eax, byte [rdi + ks.KspHeader.version]
    cmp eax, ks.KSP_VERSION
    jne .pv_bad_ver
    movzx r8d, byte [rdi + ks.KspHeader.max_stack]
    cmp r8d, ks.KS_MAX_STACK_PRED
    ja .pv_bad_img
    movzx r9d, word [rdi + ks.KspHeader.code_len]
    test r9d, r9d
    jz .pv_bad_img
    lea rax, [r9 + ks.KspHeader.SIZE]
    cmp rax, rsi
    ja .pv_bad_img

    // Walk bytecode [8 .. 8 + code_len)
    xor ecx, ecx                            // offset within code
    xor edx, edx                            // current stack depth
    xor r10d, r10d                          // peak stack depth
    lea r11, [ksp_op_info]
.pv_loop:
    cmp ecx, r9d
    jae .pv_no_ret
    movzx eax, byte [rdi + ks.KspHeader.SIZE + rcx]
    cmp eax, ks.KSP_OP_COUNT
    jae .pv_bad_op
    inc ecx

    // Load [imm_bytes, min_in, delta]
    lea rsi, [rax + rax*2]                  // eax * 3
    movzx r8d, byte [r11 + rsi]             // imm_bytes
    add ecx, r8d
    cmp ecx, r9d
    ja .pv_bad_img

    movzx r8d, byte [r11 + rsi + 1]         // min_in
    cmp edx, r8d
    jl .pv_underflow
    movsx r8d, byte [r11 + rsi + 2]         // delta
    add edx, r8d
    test edx, edx
    js .pv_underflow
    cmp edx, ks.KS_MAX_STACK_PRED
    jg .pv_overflow
    cmp edx, r10d
    cmovg r10d, edx

    // Validate CAST tag
    cmp eax, ks.KSP_OP_CAST
    jne .pv_chk_ret
    movzx esi, byte [rdi + ks.KspHeader.SIZE + rcx - 1]
    cmp esi, ks.KS_VAL_BOOL
    ja .pv_bad_img

.pv_chk_ret:
    test eax, eax
    jnz .pv_loop
    // Must be at exact end with depth == 1
    cmp ecx, r9d
    jne .pv_bad_img
    cmp edx, 1
    jne .pv_bad_stack
    xor eax, eax
    ret

.pv_bad_magic:
    mov eax, ks.KS_ERR_BAD_MAGIC
    ret
.pv_bad_ver:
    mov eax, ks.KS_ERR_BAD_VERSION
    ret
.pv_bad_op:
    mov eax, ks.KS_ERR_BAD_OPCODE
    ret
.pv_underflow:
    mov eax, ks.KS_ERR_STACK_UNDERFLOW
    ret
.pv_overflow:
    mov eax, ks.KS_ERR_STACK_OVERFLOW
    ret
.pv_bad_stack:
    mov eax, ks.KS_ERR_STACK_EFFECT
    ret
.pv_no_ret:
.pv_bad_img:
    mov eax, ks.KS_ERR_BAD_IMAGE
    ret

// ============================================================================
// ks_pred_compile_stub(rdi=img_ptr, rsi=img_len, rdx=word_idx, rcx=out_buf, r8=out_cap) -> rax
// ============================================================================
ks_pred_compile_stub:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, PC_FRAME

    mov [rsp + PC_IMG], rdi
    mov [rsp + PC_OUT], rcx
    mov [rsp + PC_CAP], r8
    mov r12, rdx                            // word_idx

    // Verify source KSC1 image first
    xor edx, edx
    call ver.ks_verify
    test eax, eax
    js .pc_done

    mov rbx, [rsp + PC_IMG]
    cmp r12d, [rbx + ks.KsImageHeader.word_count]
    jae .pc_undef

    // Cap output to min(out_cap, KS_MAX_KSP_BYTES)
    mov rax, [rsp + PC_CAP]
    cmp rax, ks.KspHeader.SIZE
    jb .pc_buf_small
    cmp rax, ks.KS_MAX_KSP_BYTES
    jbe .pc_cap_ok
    mov eax, ks.KS_MAX_KSP_BYTES
.pc_cap_ok:
    mov [rsp + PC_CAP], rax

    // Resolve section pointers
    mov eax, [rbx + ks.KsImageHeader.word_table_off]
    lea rax, [rbx + rax]
    mov [rsp + PC_WTBL], rax
    mov eax, [rbx + ks.KsImageHeader.code_off]
    lea rax, [rbx + rax]
    mov [rsp + PC_CODE], rax
    mov eax, [rbx + ks.KsImageHeader.const_off]
    lea rax, [rbx + rax]
    mov [rsp + PC_CONST], rax

    // Check word_idx has in_arity == 0 and out_arity == 1
    imul rax, r12, ks.KsWordDesc.SIZE
    add rax, [rsp + PC_WTBL]
    cmp byte [rax + ks.KsWordDesc.in_arity], 0
    jne .pc_not_pure
    cmp byte [rax + ks.KsWordDesc.out_arity], 1
    jne .pc_not_pure

    // Init inline frame 0
    mov ecx, [rax + ks.KsWordDesc.code_off]
    mov edx, [rax + ks.KsWordDesc.code_len]
    shl rcx, 3
    shl rdx, 3
    add rcx, [rsp + PC_CODE]
    lea rdx, [rcx + rdx]
    mov r13, rcx                            // r13 = cur_insn_ptr
    mov r14, rdx                            // r14 = cur_end_ptr
    mov dword [rsp + PC_DEPTH], 0
    mov dword [rsp + PC_PEAK], 0
    mov dword [rsp + PC_CUR_STK], 0

    // Output write cursor: r15 = byte offset in out_buf (starts after 8-byte header)
    mov rbp, [rsp + PC_OUT]
    mov r15d, ks.KspHeader.SIZE

.pc_loop:
    cmp r13, r14
    jae .pc_not_pure
    movzx eax, byte [r13 + ks.KsInsn.op]
    movzx esi, byte [r13 + ks.KsInsn.flags]
    movzx edx, word [r13 + ks.KsInsn.imm16]
    mov ecx, [r13 + ks.KsInsn.imm32]
    add r13, 8

    test eax, eax
    jz .pc_loop
    cmp eax, ks.OP_HALT
    je .pc_ret_op
    cmp eax, ks.OP_RET
    je .pc_ret_op
    cmp eax, ks.OP_CALL
    je .pc_inline_call
    cmp eax, ks.OP_PUSH_I32
    je .pc_push_i32
    cmp eax, ks.OP_PUSH_CONST
    je .pc_push_const
    cmp eax, ks.OP_REG_READ
    je .pc_reg_read
    cmp eax, ks.OP_PC
    je .pc_pc
    cmp eax, ks.OP_MEM_READ
    je .pc_mem_read
    cmp eax, ks.OP_CAST
    je .pc_cast

    // Direct 1-byte mappings:
    // OP_DUP(6)..OP_OVER(9) -> KSP_OP_DUP(0x0c)..KSP_OP_OVER(0x0f)
    cmp eax, ks.OP_DUP
    jb .pc_not_pure
    cmp eax, ks.OP_OVER
    jbe .pc_map_stack
    // OP_ADD(12)..OP_KNOWN(39) -> KSP_OP_ADD(0x10)..KSP_OP_KNOWN(0x2b)
    cmp eax, ks.OP_ADD
    jb .pc_not_pure
    cmp eax, ks.OP_KNOWN
    jbe .pc_map_alu
    jmp .pc_not_pure

.pc_map_stack:
    add eax, ks.KSP_OP_DUP - ks.OP_DUP
    jmp .pc_emit1

.pc_map_alu:
    add eax, ks.KSP_OP_ADD - ks.OP_ADD

.pc_emit1:
    cmp r15, [rsp + PC_CAP]
    jae .pc_buf_small
    mov byte [rbp + r15], al
    inc r15
    jmp .pc_loop

.pc_ret_op:
    mov eax, [rsp + PC_DEPTH]
    test eax, eax
    jz .pc_emit_final_ret
    // Pop inline call frame
    dec eax
    mov [rsp + PC_DEPTH], eax
    shl eax, 4
    mov r13, [rsp + PC_STK_BASE + rax]
    mov r14, [rsp + PC_STK_BASE + rax + 8]
    jmp .pc_loop

.pc_emit_final_ret:
    cmp r15, [rsp + PC_CAP]
    jae .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_RET
    inc r15
    // Fill KspHeader
    mov dword [rbp + ks.KspHeader.magic], ks.KSP_MAGIC
    mov byte  [rbp + ks.KspHeader.version], ks.KSP_VERSION
    mov byte  [rbp + ks.KspHeader.max_stack], ks.KS_MAX_STACK_PRED
    mov eax, r15d
    sub eax, ks.KspHeader.SIZE
    mov word  [rbp + ks.KspHeader.code_len], ax
    // Verify generated KSP1
    mov rdi, rbp
    mov rsi, r15
    call ks_pred_verify_stub
    test eax, eax
    js .pc_done
    mov rax, r15
    jmp .pc_done

.pc_inline_call:
    mov eax, [rsp + PC_DEPTH]
    cmp eax, 8
    jae .pc_limit
    shl eax, 4
    mov [rsp + PC_STK_BASE + rax], r13
    mov [rsp + PC_STK_BASE + rax + 8], r14
    inc dword [rsp + PC_DEPTH]
    imul rcx, rcx, ks.KsWordDesc.SIZE
    add rcx, [rsp + PC_WTBL]
    mov eax, [rcx + ks.KsWordDesc.code_off]
    mov edx, [rcx + ks.KsWordDesc.code_len]
    shl rax, 3
    shl rdx, 3
    add rax, [rsp + PC_CODE]
    mov r13, rax
    lea r14, [rax + rdx]
    jmp .pc_loop

.pc_push_i32:
    cmp esi, ks.KS_VAL_BOOL
    je .pc_pi_bool
    cmp esi, ks.KS_VAL_UNKNOWN
    je .pc_pi_unk
    cmp esi, ks.KS_VAL_I64
    je .pc_pi_i64
    cmp ecx, 255
    ja .pc_pi_u32
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_U8
    mov byte [rbp + r15 + 1], cl
    add r15, 2
    jmp .pc_loop
.pc_pi_u32:
    lea rax, [r15 + 5]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_U32
    mov dword [rbp + r15 + 1], ecx
    add r15, 5
    jmp .pc_loop
.pc_pi_i64:
    lea rax, [r15 + 9]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_I64
    movsxd rcx, ecx
    mov qword [rbp + r15 + 1], rcx
    add r15, 9
    jmp .pc_loop
.pc_pi_bool:
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_BOOL
    test ecx, ecx
    setne cl
    mov byte [rbp + r15 + 1], cl
    add r15, 2
    jmp .pc_loop
.pc_pi_unk:
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_UNK
    mov byte [rbp + r15 + 1], dl
    add r15, 2
    jmp .pc_loop

.pc_push_const:
    shl rcx, 4
    add rcx, [rsp + PC_CONST]
    mov eax, [rcx + ks.KsVal.tag]
    mov r8,  [rcx + ks.KsVal.val]
    cmp eax, ks.KS_VAL_I64
    je .pc_c_i64
    cmp eax, ks.KS_VAL_BOOL
    je .pc_c_bool
    cmp eax, ks.KS_VAL_UNKNOWN
    je .pc_c_unk
    cmp eax, ks.KS_VAL_U32
    ja .pc_not_pure
    cmp r8, 255
    ja .pc_c_chk32
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_U8
    mov byte [rbp + r15 + 1], r8b
    add r15, 2
    jmp .pc_loop
.pc_c_chk32:
    mov r9d, 0xffffffff
    cmp r8, r9
    ja .pc_c_u64
    lea rax, [r15 + 5]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_U32
    mov dword [rbp + r15 + 1], r8d
    add r15, 5
    jmp .pc_loop
.pc_c_u64:
    lea rax, [r15 + 9]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_U64
    mov qword [rbp + r15 + 1], r8
    add r15, 9
    jmp .pc_loop
.pc_c_i64:
    lea rax, [r15 + 9]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_I64
    mov qword [rbp + r15 + 1], r8
    add r15, 9
    jmp .pc_loop
.pc_c_bool:
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_BOOL
    test r8, r8
    setne r8b
    mov byte [rbp + r15 + 1], r8b
    add r15, 2
    jmp .pc_loop
.pc_c_unk:
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_PUSH_UNK
    mov eax, [rcx + ks.KsVal.aux]
    mov byte [rbp + r15 + 1], al
    add r15, 2
    jmp .pc_loop

.pc_reg_read:
    cmp edx, ks.KS_REG_NAMED
    je .pc_not_pure
    lea rax, [r15 + 3]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_REG
    mov word [rbp + r15 + 1], dx
    add r15, 3
    jmp .pc_loop

.pc_pc:
    mov edx, ks.KS_REG_RIP
    jmp .pc_reg_read

.pc_mem_read:
    cmp esi, 1
    je .pc_m8
    cmp esi, 2
    je .pc_m16
    cmp esi, 4
    je .pc_m32
    cmp esi, 8
    je .pc_m64
    jmp .pc_not_pure
.pc_m8:
    mov eax, ks.KSP_OP_MEM8
    jmp .pc_emit1
.pc_m16:
    mov eax, ks.KSP_OP_MEM16
    jmp .pc_emit1
.pc_m32:
    mov eax, ks.KSP_OP_MEM32
    jmp .pc_emit1
.pc_m64:
    mov eax, ks.KSP_OP_MEM64
    jmp .pc_emit1

.pc_cast:
    lea rax, [r15 + 2]
    cmp rax, [rsp + PC_CAP]
    ja .pc_buf_small
    mov byte [rbp + r15], ks.KSP_OP_CAST
    mov byte [rbp + r15 + 1], sil
    add r15, 2
    jmp .pc_loop

.pc_undef:
    mov eax, ks.KS_ERR_UNDEF_WORD
    jmp .pc_done
.pc_buf_small:
    mov eax, ks.KS_ERR_BUF_SMALL
    jmp .pc_done
.pc_limit:
    mov eax, ks.KS_ERR_LIMIT
    jmp .pc_done
.pc_not_pure:
    mov eax, ks.KS_ERR_NOT_PURE_PRED
.pc_done:
    add rsp, PC_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// ks_pred_eval(rdi=ksp_ptr, rsi=ksp_len, rdx=bindings, rcx=budget) -> rax (KSP_RES_*)
// ============================================================================
ks_pred_eval:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, PE_FRAME

    mov r14, rsp                            // r14 = eval frame
    mov [r14 + PE_BIND], rdx
    mov dword [r14 + PE_MR_USED], 0
    mov dword [r14 + PE_MB_USED], 0

    // Default: 0 mem reads unless budget permits (per architecture §7.1)
    test rcx, rcx
    jz .pe_no_budget
    mov eax, [rcx + ks.KsBudget.mem_reads_max]
    mov [r14 + PE_MR_MAX], eax
    mov eax, [rcx + ks.KsBudget.mem_bytes_max]
    mov [r14 + PE_MB_MAX], eax
    jmp .pe_start
.pe_no_budget:
    mov dword [r14 + PE_MR_MAX], 0
    mov dword [r14 + PE_MB_MAX], 0

.pe_start:
    lea rbx, [rdi + ks.KspHeader.SIZE]      // rbx = ip
    mov rbp, r14                            // rbp = sp
    lea r13, [ksp_eval_dispatch]

ksp_ev_next:
    movzx eax, byte [rbx]
    inc rbx
    jmp [r13 + rax*8]  // advise:jumptable ksp_eval_dispatch

ksp_ev_ret:
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je .pe_ret_unk
    cmp eax, ks.KS_VAL_BYTES
    je ksp_ev_err
    cmp qword [rbp - 16 + ks.KsVal.val], 0
    setne al
    movzx eax, al                           // KSP_RES_FALSE(0) or KSP_RES_TRUE(1)
    jmp ksp_ev_exit
.pe_ret_unk:
    mov eax, ks.KSP_RES_UNKNOWN
    jmp ksp_ev_exit
ksp_ev_err:
    mov eax, ks.KSP_RES_ERROR
ksp_ev_exit:
    add rsp, PE_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

ksp_ev_push_u8:
    movzx eax, byte [rbx]
    inc rbx
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp + ks.KsVal.aux], 0
    mov [rbp + ks.KsVal.val], rax
    add rbp, 16
    movzx eax, byte [rbx]
    inc rbx
    jmp [r13 + rax*8]  // advise:jumptable ksp_eval_dispatch

ksp_ev_push_u32:
    mov eax, [rbx]
    add rbx, 4
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp + ks.KsVal.aux], 0
    mov [rbp + ks.KsVal.val], rax
    add rbp, 16
    movzx eax, byte [rbx]
    inc rbx
    jmp [r13 + rax*8]  // advise:jumptable ksp_eval_dispatch

ksp_ev_push_u64:
    mov rax, [rbx]
    add rbx, 8
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp + ks.KsVal.aux], 0
    mov [rbp + ks.KsVal.val], rax
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_push_i64:
    mov rax, [rbx]
    add rbx, 8
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp + ks.KsVal.aux], 0
    mov [rbp + ks.KsVal.val], rax
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_push_bool:
    movzx eax, byte [rbx]
    inc rbx
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp + ks.KsVal.aux], 0
    mov [rbp + ks.KsVal.val], rax
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_push_unk:
    movzx eax, byte [rbx]
    inc rbx
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov [rbp + ks.KsVal.aux], eax
    mov qword [rbp + ks.KsVal.val], 0
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_reg:
    movzx esi, word [rbx]
    add rbx, 2
    mov r10, [r14 + PE_BIND]
    test r10, r10
    jz .pe_reg_unk
    mov r11, [r10 + ks.KsBindings.reg_read]
    test r11, r11
    jz .pe_reg_unk
    mov rdi, [r10 + ks.KsBindings.ctx]
    xor edx, edx
    xor ecx, ecx
    mov r8, rbp
    call r11  // advise:contract ks.ks_cb_reg_read
    test rax, rax
    js ksp_ev_err
    add rbp, 16
    jmp ksp_ev_next
.pe_reg_unk:
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
    mov qword [rbp + ks.KsVal.val], 0
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_mem8:
    mov ecx, 1
    jmp ksp_ev_mem_do
ksp_ev_mem16:
    mov ecx, 2
    jmp ksp_ev_mem_do
ksp_ev_mem32:
    mov ecx, 4
    jmp ksp_ev_mem_do
ksp_ev_mem64:
    mov ecx, 8
ksp_ev_mem_do:
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp eax, ks.KS_VAL_ADDR
    je .pe_m_addr
    cmp eax, ks.KS_VAL_U32
    ja ksp_ev_err
    xor esi, esi
    jmp .pe_m_bud
.pe_m_addr:
    mov esi, [rbp - 16 + ks.KsVal.aux]
.pe_m_bud:
    mov eax, [r14 + PE_MR_USED]
    inc eax
    cmp eax, [r14 + PE_MR_MAX]
    ja ksp_ev_err
    mov edx, [r14 + PE_MB_USED]
    add edx, ecx
    cmp edx, [r14 + PE_MB_MAX]
    ja ksp_ev_err
    mov [r14 + PE_MR_USED], eax
    mov [r14 + PE_MB_USED], edx
    mov r10, [r14 + PE_BIND]
    test r10, r10
    jz .pe_m_unk
    mov r11, [r10 + ks.KsBindings.mem_read]
    test r11, r11
    jz .pe_m_unk
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov rdx, [rbp - 16 + ks.KsVal.val]
    lea r8, [rbp - 16]
    call r11  // advise:contract ks.ks_cb_mem_read
    test rax, rax
    js ksp_ev_err
    jmp ksp_ev_next
.pe_m_unk:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp - 16 + ks.KsVal.aux], ks.KS_UNK_UNREADABLE
    mov qword [rbp - 16 + ks.KsVal.val], 0
    jmp ksp_ev_next

ksp_ev_dup:
    mov rax, [rbp - 16]
    mov rcx, [rbp - 8]
    mov [rbp], rax
    mov [rbp + 8], rcx
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_drop:
    sub rbp, 16
    jmp ksp_ev_next

ksp_ev_swap:
    mov rax, [rbp - 32]
    mov rcx, [rbp - 24]
    mov rdx, [rbp - 16]
    mov r8,  [rbp - 8]
    mov [rbp - 32], rdx
    mov [rbp - 24], r8
    mov [rbp - 16], rax
    mov [rbp - 8], rcx
    jmp ksp_ev_next

ksp_ev_over:
    mov rax, [rbp - 32]
    mov rcx, [rbp - 24]
    mov [rbp], rax
    mov [rbp + 8], rcx
    add rbp, 16
    jmp ksp_ev_next

ksp_ev_prop_b:
    mov rax, [rbp]
    mov rcx, [rbp + 8]
    mov [rbp - 16], rax
    mov [rbp - 8], rcx
    jmp ksp_ev_next

ksp_ev_add:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    add r8, [rbp + ks.KsVal.val]
    mov [rbp - 16 + ks.KsVal.val], r8
    cmp eax, ks.KS_VAL_ADDR
    je ksp_ev_next
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ksp_ev_next

ksp_ev_sub:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    sub r8, [rbp + ks.KsVal.val]
    mov [rbp - 16 + ks.KsVal.val], r8
    cmp eax, ks.KS_VAL_ADDR
    jne .pes_u64
    cmp ecx, ks.KS_VAL_ADDR
    jne ksp_ev_next
.pes_u64:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ksp_ev_next

ksp_ev_mul:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    imul r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

ksp_ev_udiv:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ksp_ev_err
    mov rax, [rbp - 16 + ks.KsVal.val]
    xor edx, edx
    div r9
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_sdiv:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ksp_ev_err
    mov rax, [rbp - 16 + ks.KsVal.val]
    mov r8, 0x8000000000000000
    cmp rax, r8
    jne .pesd_ok
    cmp r9, -1
    je .pesd_st
.pesd_ok:
    mov rdx, rax
    sar rdx, 63
    idiv r9
.pesd_st:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_umod:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ksp_ev_err
    mov rax, [rbp - 16 + ks.KsVal.val]
    xor edx, edx
    div r9
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rdx
    jmp ksp_ev_next

ksp_ev_smod:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ksp_ev_err
    mov rax, [rbp - 16 + ks.KsVal.val]
    mov r8, 0x8000000000000000
    cmp rax, r8
    jne .pesm_ok
    cmp r9, -1
    jne .pesm_ok
    xor edx, edx
    jmp .pesm_st
.pesm_ok:
    mov rdx, rax
    sar rdx, 63
    idiv r9
.pesm_st:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rdx
    jmp ksp_ev_next

ksp_ev_neg:
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    mov r8, [rbp - 16 + ks.KsVal.val]
    neg r8
    mov [rbp - 16 + ks.KsVal.val], r8
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ksp_ev_next

ksp_ev_bit_and:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    and r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    movzx eax, byte [rbx]
    inc rbx
    jmp [r13 + rax*8]  // advise:jumptable ksp_eval_dispatch

ksp_ev_bit_or:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    or r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

ksp_ev_bit_xor:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    xor r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

ksp_ev_shl:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov cl, byte [rbp + ks.KsVal.val]
    shl r8, cl
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

ksp_ev_shr:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov cl, byte [rbp + ks.KsVal.val]
    shr r8, cl
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

ksp_ev_sar:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov cl, byte [rbp + ks.KsVal.val]
    sar r8, cl
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

ksp_ev_eq:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    sete al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_ne:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setne al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_ult:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setb al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_ule:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setbe al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_ugt:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    seta al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_uge:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setae al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_slt:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setl al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_sle:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setle al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_sgt:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setg al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_sge:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setge al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_land:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    xor eax, eax
    cmp qword [rbp - 16 + ks.KsVal.val], 0
    je .pela_st
    cmp qword [rbp + ks.KsVal.val], 0
    setne al
.pela_st:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_lor:
    sub rbp, 16
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_prop_b
    mov rax, [rbp - 16 + ks.KsVal.val]
    or rax, [rbp + ks.KsVal.val]
    test rax, rax
    setne al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_lnot:
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    cmp qword [rbp - 16 + ks.KsVal.val], 0
    sete al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_known:
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    setne al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ksp_ev_next

ksp_ev_cast:
    movzx esi, byte [rbx]
    inc rbx
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    je ksp_ev_next
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp esi, ks.KS_VAL_U8
    je .pec_u8
    cmp esi, ks.KS_VAL_U16
    je .pec_u16
    cmp esi, ks.KS_VAL_U32
    je .pec_u32
    cmp esi, ks.KS_VAL_BOOL
    je .pec_bool
    jmp .pec_st
.pec_u8:
    and r8, 0xff
    jmp .pec_st
.pec_u16:
    and r8, 0xffff
    jmp .pec_st
.pec_u32:
    mov r8d, r8d
    jmp .pec_st
.pec_bool:
    test r8, r8
    setne r8b
    movzx r8d, r8b
.pec_st:
    mov [rbp - 16 + ks.KsVal.tag], esi
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ksp_ev_next

end
end
