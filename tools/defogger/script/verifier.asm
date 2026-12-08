// tools/defogger/script/verifier.asm — Layer 1: KSC1 bytecode image verifier (x86-64)
// Dependencies: tools/defogger/script/types.asm, tools/defogger/trace/crc.asm
// Zero OS calls, zero global mutable state, deterministic.
// Regions: rodata, text

import "defogger/script/types.asm" as ks
import "defogger/trace/crc.asm" as crc

if_arch x86
    bits 64
end

KS_VERIFY_MAX_WORD_INSNS = 1024

if_arch x86_64
    contract ks_verify_ws
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract ks_verify
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2304
        stack_net 0
    end
end

// Static stack-effect table: 2 bytes per opcode [min_in: u8, delta: i8]
// Special sentinels: delta = 127 means dynamic (OP_CALL, OP_CMD)
region rodata, align=8
ks_zero4:
    dword 0

ks_op_stack_tbl:
    byte 0,  0    // 0  OP_NOP
    byte 0,  0    // 1  OP_HALT
    byte 0,  0    // 2  OP_RET
    byte 0,  1    // 3  OP_PUSH_CONST
    byte 0,  1    // 4  OP_PUSH_I32
    byte 0,  1    // 5  OP_PUSH_STR
    byte 1,  1    // 6  OP_DUP
    byte 1, -1    // 7  OP_DROP
    byte 2,  0    // 8  OP_SWAP
    byte 2,  1    // 9  OP_OVER
    byte 3,  0    // 10 OP_ROT
    byte 2, -1    // 11 OP_NIP
    byte 2, -1    // 12 OP_ADD
    byte 2, -1    // 13 OP_SUB
    byte 2, -1    // 14 OP_MUL
    byte 2, -1    // 15 OP_UDIV
    byte 2, -1    // 16 OP_SDIV
    byte 2, -1    // 17 OP_UMOD
    byte 2, -1    // 18 OP_SMOD
    byte 1,  0    // 19 OP_NEG
    byte 2, -1    // 20 OP_BIT_AND
    byte 2, -1    // 21 OP_BIT_OR
    byte 2, -1    // 22 OP_BIT_XOR
    byte 2, -1    // 23 OP_SHL
    byte 2, -1    // 24 OP_SHR
    byte 2, -1    // 25 OP_SAR
    byte 2, -1    // 26 OP_EQ
    byte 2, -1    // 27 OP_NE
    byte 2, -1    // 28 OP_ULT
    byte 2, -1    // 29 OP_ULE
    byte 2, -1    // 30 OP_UGT
    byte 2, -1    // 31 OP_UGE
    byte 2, -1    // 32 OP_SLT
    byte 2, -1    // 33 OP_SLE
    byte 2, -1    // 34 OP_SGT
    byte 2, -1    // 35 OP_SGE
    byte 2, -1    // 36 OP_LAND
    byte 2, -1    // 37 OP_LOR
    byte 1,  0    // 38 OP_LNOT
    byte 1,  0    // 39 OP_KNOWN
    byte 1,  0    // 40 OP_CAST
    byte 2, -1    // 41 OP_MK_ADDR
    byte 0,  1    // 42 OP_REG_READ
    byte 1,  0    // 43 OP_REG_DYN
    byte 1,  0    // 44 OP_MEM_READ
    byte 2, -1    // 45 OP_MEM_DYN
    byte 1,  0    // 46 OP_SYM
    byte 0,  1    // 47 OP_PC
    byte 0,  1    // 48 OP_THREAD
    byte 0,  1    // 49 OP_EVENT_FIELD
    byte 0,  127  // 50 OP_CALL (dynamic: -in_arity + out_arity)
    byte 0,  0    // 51 OP_JMP
    byte 1, -1    // 52 OP_JZ
    byte 1, -1    // 53 OP_LOOP_BEGIN
    byte 0,  0    // 54 OP_LOOP_END
    byte 1, -1    // 55 OP_QUERY_BEGIN
    byte 0,  0    // 56 OP_QUERY_END
    byte 1, -1    // 57 OP_EMIT
    byte 1, -1    // 58 OP_ASSERT
    byte 2, -2    // 59 OP_ASSERT_DYN
    byte 0,  127  // 60 OP_CMD (dynamic: -flags)

// Allowed-in-predicate-profile bitmap (1 = allowed, 0 = forbidden in KS_PROFILE_PREDICATE)
ks_op_pred_ok:
    byte 1, 1, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1   // 0..11  (no PUSH_STR)
    byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1   // 12..23 (arith/bit)
    byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1   // 24..35 (shifts/cmps)
    byte 1, 1, 1, 1, 1, 1, 1, 0, 1, 0, 0, 1   // 36..47 (logic/known/cast/addr/reg/mem/pc)
    byte 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 48..59 (thread only; no calls/jumps/loops/io/assert)
    byte 0                                     // 60     (no OP_CMD)
end

// Stack frame layout for ks_verify_ws (total sub rsp = 184 bytes; 6 pushes 48 + 8 ret + 184 = 240, 16B aligned):
//   [rsp + 0 .. 63]       loop_stk: 8 entries x 8 bytes = { begin_idx:u16, end_idx:u16, saved_depth:i16, kind:u16 }
//   [rsp + 64]            err_out: u64
//   [rsp + 72]            img_len: u64
//   [rsp + 80]            word_tbl_ptr: u64
//   [rsp + 88]            code_ptr: u64
//   [rsp + 96]            const_ptr: u64
//   [rsp + 104]           word_count: u32
//   [rsp + 108]           insn_count: u32
//   [rsp + 112]           const_count: u32
//   [rsp + 116]           str_bytes: u32
//   [rsp + 120]           profile: u32
//   [rsp + 124]           max_stack_cap: u32
//   [rsp + 128]           cur_word: u32
//   [rsp + 132]           cur_code_len: u32
//   [rsp + 136]           cur_out_arity: u32
//   [rsp + 140]           loop_sp: u32
//   [rsp + 144]           word_code_base: u64
//   [rsp + 152]           total_bytes: u32
//   [rsp + 156]           depths_cap: u32
//   [rsp + 160]           depths_ptr: u64

V_LOOP_STK   = 0
V_ERR_OUT    = 64
V_IMG_LEN    = 72
V_WORD_TBL   = 80
V_CODE_PTR   = 88
V_CONST_PTR  = 96
V_WORD_CNT   = 104
V_INSN_CNT   = 108
V_CONST_CNT  = 112
V_STR_BYTES  = 116
V_PROFILE    = 120
V_MAX_STK    = 124
V_CUR_WORD   = 128
V_CUR_CLEN   = 132
V_CUR_OUT    = 136
V_LOOP_SP    = 140
V_WCODE_BASE = 144
V_TOTAL_B    = 152
V_DEPTHS_CAP = 156
V_DEPTHS_PTR = 160
V_FRAME      = 184

region text, align=16
if_arch x86_64

// ks_verify(rdi=img_ptr, rsi=img_len, rdx=err_out) -> rax = KS_OK or negative KS_ERR_*
// Convenience wrapper using a 2 KiB stack depths buffer (supports up to 1024 insns/word).
ks_verify:
    sub rsp, 2056
    mov rcx, rsp
    mov r8d, KS_VERIFY_MAX_WORD_INSNS
    call ks_verify_ws
    add rsp, 2056
    ret

// ks_verify_ws(rdi=img_ptr, rsi=img_len, rdx=err_out, rcx=depths_buf, r8d=depths_cap) -> rax = KS_OK or <0
ks_verify_ws:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, V_FRAME

    mov rbx, rdi                            // rbx = img_ptr
    mov [rsp + V_IMG_LEN], rsi
    mov [rsp + V_ERR_OUT], rdx
    mov [rsp + V_DEPTHS_PTR], rcx
    mov [rsp + V_DEPTHS_CAP], r8d

    // Basic pointer & size check
    test rbx, rbx
    jz .err_bad_img_0
    test rcx, rcx
    jz .err_bad_img_0
    cmp rsi, ks.KsImageHeader.SIZE
    jb .err_bad_img_0

    // Magic & version
    mov eax, [rbx + ks.KsImageHeader.magic]
    cmp eax, ks.KS_IMG_MAGIC
    jne .err_bad_magic
    movzx eax, word [rbx + ks.KsImageHeader.version]
    cmp eax, ks.KS_IMG_VERSION
    jne .err_bad_version

    // Profile & reserved
    movzx eax, word [rbx + ks.KsImageHeader.profile]
    cmp eax, ks.KS_PROFILE_PREDICATE
    ja .err_profile
    mov [rsp + V_PROFILE], eax

    mov ecx, [rbx + ks.KsImageHeader.reserved]
    test ecx, ecx
    jnz .err_bad_img_0

    // total_bytes bounds
    mov eax, [rbx + ks.KsImageHeader.total_bytes]
    cmp eax, ks.KsImageHeader.SIZE
    jb .err_bad_img_0
    mov ecx, eax                            // zero-extend
    cmp rcx, rsi
    ja .err_bad_img_0
    mov [rsp + V_TOTAL_B], eax

    // Verify CRC32C over [0..56) + zero4 + [60..total_bytes)
    xor edi, edi
    mov rsi, rbx
    mov edx, 56
    call crc.crc32c_sw
    mov edi, eax
    lea rsi, [ks_zero4]
    mov edx, 4
    call crc.crc32c_sw
    mov edi, eax
    lea rsi, [rbx + 60]
    mov edx, [rsp + V_TOTAL_B]
    sub edx, 60
    call crc.crc32c_sw
    cmp eax, [rbx + ks.KsImageHeader.crc32c]
    jne .err_bad_crc

    // Validate counts
    mov eax, [rbx + ks.KsImageHeader.word_count]
    test eax, eax
    jz .err_bad_img_0
    cmp eax, ks.KS_MAX_WORDS
    ja .err_bad_img_0
    mov [rsp + V_WORD_CNT], eax

    mov ecx, [rbx + ks.KsImageHeader.entry_word]
    cmp ecx, eax
    jae .err_bad_img_0

    mov eax, [rbx + ks.KsImageHeader.insn_count]
    test eax, eax
    jz .err_bad_img_0
    cmp eax, ks.KS_MAX_INSNS
    ja .err_bad_img_0
    mov [rsp + V_INSN_CNT], eax

    mov eax, [rbx + ks.KsImageHeader.const_count]
    cmp eax, ks.KS_MAX_CONSTS
    ja .err_bad_img_0
    mov [rsp + V_CONST_CNT], eax

    mov eax, [rbx + ks.KsImageHeader.str_bytes]
    cmp eax, ks.KS_MAX_STR_BYTES
    ja .err_bad_img_0
    mov [rsp + V_STR_BYTES], eax

    // Profile limits
    mov eax, [rsp + V_PROFILE]
    cmp eax, ks.KS_PROFILE_PREDICATE
    jne .host_limits
    mov eax, [rsp + V_INSN_CNT]
    cmp eax, ks.KS_MAX_PRED_INSNS
    ja .err_profile
    mov dword [rsp + V_MAX_STK], ks.KS_MAX_STACK_PRED
    jmp .check_sections
.host_limits:
    mov dword [rsp + V_MAX_STK], ks.KS_MAX_STACK_HOST

.check_sections:
    mov r12d, [rsp + V_TOTAL_B]             // r12 = total_bytes (u64)

    // word_table_off + word_count * 24 <= total_bytes
    mov eax, [rbx + ks.KsImageHeader.word_table_off]
    cmp rax, ks.KsImageHeader.SIZE
    jb .err_bad_img_0
    mov ecx, [rsp + V_WORD_CNT]
    imul rcx, rcx, ks.KsWordDesc.SIZE
    lea rdx, [rax + rcx]
    cmp rdx, r12
    ja .err_bad_img_0
    lea rdx, [rbx + rax]
    mov [rsp + V_WORD_TBL], rdx

    // code_off + insn_count * 8 <= total_bytes
    mov eax, [rbx + ks.KsImageHeader.code_off]
    cmp rax, ks.KsImageHeader.SIZE
    jb .err_bad_img_0
    mov ecx, [rsp + V_INSN_CNT]
    shl rcx, 3
    lea rdx, [rax + rcx]
    cmp rdx, r12
    ja .err_bad_img_0
    lea rdx, [rbx + rax]
    mov [rsp + V_CODE_PTR], rdx

    // const_off + const_count * 16 <= total_bytes
    mov eax, [rbx + ks.KsImageHeader.const_off]
    cmp rax, ks.KsImageHeader.SIZE
    jb .err_bad_img_0
    mov ecx, [rsp + V_CONST_CNT]
    shl rcx, 4
    lea rdx, [rax + rcx]
    cmp rdx, r12
    ja .err_bad_img_0
    lea rdx, [rbx + rax]
    mov [rsp + V_CONST_PTR], rdx

    // str_off + str_bytes <= total_bytes
    mov eax, [rbx + ks.KsImageHeader.str_off]
    cmp rax, ks.KsImageHeader.SIZE
    jb .err_bad_img_0
    mov ecx, [rsp + V_STR_BYTES]
    lea rdx, [rax + rcx]
    cmp rdx, r12
    ja .err_bad_img_0

    // Validate constant pool entries
    xor r13d, r13d
    mov r14, [rsp + V_CONST_PTR]
    mov r15d, [rsp + V_CONST_CNT]
.const_loop:
    cmp r13d, r15d
    jae .const_done
    mov eax, [r14 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_TAG_COUNT
    jae .err_bad_img_0
    cmp eax, ks.KS_VAL_BYTES
    jne .const_next
    mov rax, [r14 + ks.KsVal.val]
    mov ecx, [r14 + ks.KsVal.aux]
    cmp rax, ks.KS_MAX_STR_BYTES
    ja .err_bad_img_0
    add rax, rcx
    mov edx, [rsp + V_STR_BYTES]
    cmp rax, rdx
    ja .err_bad_img_0
.const_next:
    add r14, ks.KsVal.SIZE
    inc r13d
    jmp .const_loop
.const_done:

    // Validate each word w = 0 .. word_count - 1
    mov dword [rsp + V_CUR_WORD], 0
.word_loop:
    mov r12d, [rsp + V_CUR_WORD]
    cmp r12d, [rsp + V_WORD_CNT]
    jae .verify_ok

    // rbp = &word_table[w]
    imul rax, r12, ks.KsWordDesc.SIZE
    add rax, [rsp + V_WORD_TBL]
    mov rbp, rax

    // Check word name bounds in string pool
    mov eax, [rbp + ks.KsWordDesc.name_off]
    movzx ecx, word [rbp + ks.KsWordDesc.name_len]
    add rax, rcx
    mov edx, [rsp + V_STR_BYTES]
    cmp rax, rdx
    ja .err_bad_img_w

    // Check code_off + code_len <= insn_count, 1 <= code_len <= depths_cap
    mov eax, [rbp + ks.KsWordDesc.code_off]
    mov ecx, [rbp + ks.KsWordDesc.code_len]
    test ecx, ecx
    jz .err_bad_img_w
    cmp ecx, [rsp + V_DEPTHS_CAP]
    ja .err_limit_w
    lea rdx, [rax + rcx]
    mov r8d, [rsp + V_INSN_CNT]
    cmp rdx, r8
    ja .err_bad_img_w

    mov [rsp + V_CUR_CLEN], ecx
    shl rax, 3
    add rax, [rsp + V_CODE_PTR]
    mov [rsp + V_WCODE_BASE], rax

    // Check arities <= max_stack_cap
    movzx eax, byte [rbp + ks.KsWordDesc.in_arity]
    cmp eax, [rsp + V_MAX_STK]
    ja .err_stack_w
    movzx edx, byte [rbp + ks.KsWordDesc.out_arity]
    cmp edx, [rsp + V_MAX_STK]
    ja .err_stack_w
    mov [rsp + V_CUR_OUT], edx

    // rbp = depths_ptr (i16[depths_cap]) for this word
    mov rbp, [rsp + V_DEPTHS_PTR]

    // Initialize depths[0..code_len-1] = -1
    mov ecx, [rsp + V_CUR_CLEN]
    xor edx, edx
.init_depths:
    mov word [rbp + rdx*2], -1
    inc edx
    cmp edx, ecx
    jb .init_depths

    // depths[0] = in_arity, loop_sp = 0
    mov word [rbp], ax
    mov dword [rsp + V_LOOP_SP], 0

    // Walk instructions i = 0 .. code_len - 1
    xor r13d, r13d                          // r13d = i (insn index within word)
    mov r14, [rsp + V_WCODE_BASE]
.insn_loop:
    cmp r13d, [rsp + V_CUR_CLEN]
    jae .word_insns_done

    // d = depths[i]; if d < 0 -> unreachable code error
    movsx r15d, word [rbp + r13*2]          // r15d = current stack depth
    test r15d, r15d
    js .err_bad_jump_wi

    // Load instruction at r14 + r13*8
    lea rcx, [r14 + r13*8]
    movzx eax, byte [rcx + ks.KsInsn.op]    // eax = op
    cmp eax, ks.OP_COUNT
    jae .err_bad_op_wi

    // Profile check
    cmp dword [rsp + V_PROFILE], ks.KS_PROFILE_PREDICATE
    jne .op_profile_ok
    lea rdx, [ks_op_pred_ok]
    cmp byte [rdx + rax], 0
    je .err_profile_wi
.op_profile_ok:

    // Compute min_in (r8d) and delta (r9d)
    lea rdx, [ks_op_stack_tbl]
    movzx r8d, byte [rdx + rax*2]           // min_in
    movsx r9d, byte [rdx + rax*2 + 1]       // delta (or 127 for CALL/CMD)

    // Per-opcode operand validation and dynamic stack effects
    cmp eax, ks.OP_PUSH_CONST
    je .chk_push_const
    cmp eax, ks.OP_PUSH_I32
    je .chk_push_i32
    cmp eax, ks.OP_PUSH_STR
    je .chk_push_str
    cmp eax, ks.OP_CAST
    je .chk_cast
    cmp eax, ks.OP_REG_READ
    je .chk_reg_read
    cmp eax, ks.OP_MEM_READ
    je .chk_mem_read
    cmp eax, ks.OP_EVENT_FIELD
    je .chk_ev_field
    cmp eax, ks.OP_CALL
    je .chk_call
    cmp eax, ks.OP_ASSERT
    je .chk_assert
    cmp eax, ks.OP_CMD
    je .chk_cmd
    jmp .apply_stack

.chk_push_const:
    mov edx, [rcx + ks.KsInsn.imm32]
    cmp edx, [rsp + V_CONST_CNT]
    jae .err_bad_img_wi
    jmp .apply_stack

.chk_push_i32:
    movzx edx, byte [rcx + ks.KsInsn.flags]
    cmp edx, ks.KS_VAL_TAG_COUNT
    jae .err_bad_img_wi
    cmp edx, ks.KS_VAL_BYTES
    je .err_bad_img_wi
    jmp .apply_stack

.chk_push_str:
    mov edx, [rcx + ks.KsInsn.imm32]
    movzx r10d, word [rcx + ks.KsInsn.imm16]
    add rdx, r10
    mov r11d, [rsp + V_STR_BYTES]
    cmp rdx, r11
    ja .err_bad_img_wi
    jmp .apply_stack

.chk_cast:
    movzx edx, byte [rcx + ks.KsInsn.flags]
    cmp edx, ks.KS_VAL_BOOL
    ja .err_bad_img_wi
    jmp .apply_stack

.chk_reg_read:
    movzx edx, word [rcx + ks.KsInsn.imm16]
    cmp edx, ks.KS_REG_NAMED
    jne .apply_stack
    mov edx, [rcx + ks.KsInsn.imm32]
    movzx r10d, byte [rcx + ks.KsInsn.flags]
    add rdx, r10
    mov r11d, [rsp + V_STR_BYTES]
    cmp rdx, r11
    ja .err_bad_img_wi
    jmp .apply_stack

.chk_mem_read:
    movzx edx, byte [rcx + ks.KsInsn.flags]
    cmp edx, 1
    je .apply_stack
    cmp edx, 2
    je .apply_stack
    cmp edx, 4
    je .apply_stack
    cmp edx, 8
    je .apply_stack
    jmp .err_bad_img_wi

.chk_ev_field:
    movzx edx, word [rcx + ks.KsInsn.imm16]
    cmp edx, ks.KS_EV_NAMED
    jne .apply_stack
    mov edx, [rcx + ks.KsInsn.imm32]
    movzx r10d, byte [rcx + ks.KsInsn.flags]
    add rdx, r10
    mov r11d, [rsp + V_STR_BYTES]
    cmp rdx, r11
    ja .err_bad_img_wi
    jmp .apply_stack

.chk_call:
    mov edx, [rcx + ks.KsInsn.imm32]
    cmp edx, [rsp + V_WORD_CNT]
    jae .err_undef_wi
    cmp edx, [rsp + V_CUR_WORD]
    jae .err_recursion_wi                   // strict DAG: callee < caller
    imul rdx, rdx, ks.KsWordDesc.SIZE
    add rdx, [rsp + V_WORD_TBL]
    movzx r8d, byte [rdx + ks.KsWordDesc.in_arity]
    movzx r9d, byte [rdx + ks.KsWordDesc.out_arity]
    sub r9d, r8d                            // delta = out_arity - in_arity
    jmp .apply_stack

.chk_assert:
    mov edx, [rcx + ks.KsInsn.imm32]
    movzx r10d, word [rcx + ks.KsInsn.imm16]
    add rdx, r10
    mov r11d, [rsp + V_STR_BYTES]
    cmp rdx, r11
    ja .err_bad_img_wi
    jmp .apply_stack

.chk_cmd:
    movzx r8d, byte [rcx + ks.KsInsn.flags]
    cmp r8d, ks.KS_MAX_CMD_ARGS
    ja .err_bad_img_wi
    mov r9d, r8d
    neg r9d                                 // delta = -arg_count

.apply_stack:
    // Check underflow: r15d >= r8d
    cmp r15d, r8d
    jl .err_underflow_wi
    // d_after = r15d + r9d
    add r15d, r9d
    test r15d, r15d
    js .err_underflow_wi
    cmp r15d, [rsp + V_MAX_STK]
    jg .err_overflow_wi

    // Control-flow transitions
    cmp eax, ks.OP_RET
    je .cf_ret
    cmp eax, ks.OP_HALT
    je .cf_ret
    cmp eax, ks.OP_JMP
    je .cf_jmp
    cmp eax, ks.OP_JZ
    je .cf_jz
    cmp eax, ks.OP_LOOP_BEGIN
    je .cf_loop_begin
    cmp eax, ks.OP_LOOP_END
    je .cf_loop_end
    cmp eax, ks.OP_QUERY_BEGIN
    je .cf_query_begin
    cmp eax, ks.OP_QUERY_END
    je .cf_query_end

    // Normal fallthrough to i + 1
    lea edx, [r13d + 1]
    cmp edx, [rsp + V_CUR_CLEN]
    jae .err_bad_img_wi                     // must end with RET/HALT
    movsx r8d, word [rbp + rdx*2]
    cmp r8d, -1
    jne .ft_check_match
    mov word [rbp + rdx*2], r15w
    jmp .next_insn
.ft_check_match:
    cmp r8d, r15d
    jne .err_stack_wi
    jmp .next_insn

.cf_ret:
    cmp dword [rsp + V_LOOP_SP], 0
    jne .err_bad_jump_wi
    cmp r15d, [rsp + V_CUR_OUT]
    jne .err_stack_wi
    jmp .next_insn

.cf_jmp:
    mov edx, [rcx + ks.KsInsn.imm32]
    cmp edx, r13d
    jbe .err_bad_jump_wi                    // must be strictly forward
    cmp edx, [rsp + V_CUR_CLEN]
    jae .err_bad_jump_wi
    movsx r8d, word [rbp + rdx*2]
    cmp r8d, -1
    jne .jmp_check_match
    mov word [rbp + rdx*2], r15w
    jmp .next_insn
.jmp_check_match:
    cmp r8d, r15d
    jne .err_stack_wi
    jmp .next_insn

.cf_jz:
    mov edx, [rcx + ks.KsInsn.imm32]
    cmp edx, r13d
    jbe .err_bad_jump_wi
    cmp edx, [rsp + V_CUR_CLEN]
    jae .err_bad_jump_wi
    // Merge target
    movsx r8d, word [rbp + rdx*2]
    cmp r8d, -1
    jne .jz_tgt_chk
    mov word [rbp + rdx*2], r15w
    jmp .jz_ft
.jz_tgt_chk:
    cmp r8d, r15d
    jne .err_stack_wi
.jz_ft:
    // Merge fallthrough i + 1
    lea edx, [r13d + 1]
    cmp edx, [rsp + V_CUR_CLEN]
    jae .err_bad_img_wi
    movsx r8d, word [rbp + rdx*2]
    cmp r8d, -1
    jne .jz_ft_chk
    mov word [rbp + rdx*2], r15w
    jmp .next_insn
.jz_ft_chk:
    cmp r8d, r15d
    jne .err_stack_wi
    jmp .next_insn

.cf_loop_begin:
    xor r10d, r10d                          // kind 0 = LOOP
    jmp .cf_loop_common
.cf_query_begin:
    mov r10d, 1                             // kind 1 = QUERY
.cf_loop_common:
    mov edx, [rcx + ks.KsInsn.imm32]        // end_idx
    cmp edx, r13d
    jbe .err_bad_jump_wi
    lea r8d, [edx + 1]                      // exit target = end_idx + 1
    cmp r8d, [rsp + V_CUR_CLEN]
    jae .err_bad_jump_wi
    // Push onto loop_stk
    mov r9d, [rsp + V_LOOP_SP]
    cmp r9d, ks.KS_MAX_LOOP_DEPTH
    jae .err_limit_wi
    lea r11, [rsp + V_LOOP_STK + r9*8]
    mov word [r11 + 0], r13w                // begin_idx
    mov word [r11 + 2], dx                  // end_idx
    mov word [r11 + 4], r15w                // saved_depth
    mov word [r11 + 6], r10w                // kind
    inc r9d
    mov [rsp + V_LOOP_SP], r9d
    // Merge exit target (end_idx + 1)
    movsx r9d, word [rbp + r8*2]
    cmp r9d, -1
    jne .lb_exit_chk
    mov word [rbp + r8*2], r15w
    jmp .lb_ft
.lb_exit_chk:
    cmp r9d, r15d
    jne .err_stack_wi
.lb_ft:
    // Fallthrough into loop body i + 1
    lea edx, [r13d + 1]
    movsx r9d, word [rbp + rdx*2]
    cmp r9d, -1
    jne .lb_ft_chk
    mov word [rbp + rdx*2], r15w
    jmp .next_insn
.lb_ft_chk:
    cmp r9d, r15d
    jne .err_stack_wi
    jmp .next_insn

.cf_loop_end:
    xor r10d, r10d
    jmp .cf_lend_common
.cf_query_end:
    mov r10d, 1
.cf_lend_common:
    mov r9d, [rsp + V_LOOP_SP]
    test r9d, r9d
    jz .err_bad_jump_wi
    dec r9d
    lea r11, [rsp + V_LOOP_STK + r9*8]
    movzx edx, word [r11 + 0]               // expected begin_idx
    cmp edx, [rcx + ks.KsInsn.imm32]
    jne .err_bad_jump_wi
    movzx edx, word [r11 + 2]               // expected end_idx
    cmp edx, r13d
    jne .err_bad_jump_wi
    movzx edx, word [r11 + 6]               // expected kind
    cmp edx, r10d
    jne .err_bad_jump_wi
    movsx edx, word [r11 + 4]               // saved_depth
    cmp edx, r15d
    jne .err_stack_wi                       // loop body net effect must be 0
    mov [rsp + V_LOOP_SP], r9d
    // Fallthrough to i + 1
    lea edx, [r13d + 1]
    cmp edx, [rsp + V_CUR_CLEN]
    jae .err_bad_img_wi
    movsx r8d, word [rbp + rdx*2]
    cmp r8d, -1
    jne .le_ft_chk
    mov word [rbp + rdx*2], r15w
    jmp .next_insn
.le_ft_chk:
    cmp r8d, r15d
    jne .err_stack_wi

.next_insn:
    inc r13d
    jmp .insn_loop

.word_insns_done:
    cmp dword [rsp + V_LOOP_SP], 0
    jne .err_bad_jump_w
    inc dword [rsp + V_CUR_WORD]
    jmp .word_loop

.verify_ok:
    xor eax, eax
    jmp .done

// ---- Error Reporting Paths ----
.err_bad_magic:
    mov eax, ks.KS_ERR_BAD_MAGIC
    jmp .fail0
.err_bad_version:
    mov eax, ks.KS_ERR_BAD_VERSION
    jmp .fail0
.err_bad_crc:
    mov eax, ks.KS_ERR_BAD_CRC
    jmp .fail0
.err_profile:
    mov eax, ks.KS_ERR_PROFILE
    jmp .fail0
.err_bad_img_0:
    mov eax, ks.KS_ERR_BAD_IMAGE
.fail0:
    xor r12d, r12d
    xor r13d, r13d
    jmp .record_err

.err_bad_img_w:
    mov eax, ks.KS_ERR_BAD_IMAGE
    xor r13d, r13d
    jmp .record_err
.err_limit_w:
    mov eax, ks.KS_ERR_LIMIT
    xor r13d, r13d
    jmp .record_err
.err_stack_w:
    mov eax, ks.KS_ERR_STACK_EFFECT
    xor r13d, r13d
    jmp .record_err
.err_bad_jump_w:
    mov eax, ks.KS_ERR_BAD_JUMP
    xor r13d, r13d
    jmp .record_err

.err_bad_img_wi:
    mov eax, ks.KS_ERR_BAD_IMAGE
    jmp .record_err
.err_bad_op_wi:
    mov eax, ks.KS_ERR_BAD_OPCODE
    jmp .record_err
.err_profile_wi:
    mov eax, ks.KS_ERR_PROFILE
    jmp .record_err
.err_undef_wi:
    mov eax, ks.KS_ERR_UNDEF_WORD
    jmp .record_err
.err_recursion_wi:
    mov eax, ks.KS_ERR_RECURSION
    jmp .record_err
.err_underflow_wi:
    mov eax, ks.KS_ERR_STACK_UNDERFLOW
    jmp .record_err
.err_overflow_wi:
    mov eax, ks.KS_ERR_STACK_OVERFLOW
    jmp .record_err
.err_stack_wi:
    mov eax, ks.KS_ERR_STACK_EFFECT
    jmp .record_err
.err_bad_jump_wi:
    mov eax, ks.KS_ERR_BAD_JUMP
    jmp .record_err
.err_limit_wi:
    mov eax, ks.KS_ERR_LIMIT

.record_err:
    mov rdx, [rsp + V_ERR_OUT]
    test rdx, rdx
    jz .done
    mov [rdx + ks.KsError.code], eax
    mov [rdx + ks.KsError.line], r12d       // word index
    mov [rdx + ks.KsError.col], r13d        // insn index
    mov dword [rdx + ks.KsError.offset], 0
    mov qword [rdx + ks.KsError.detail], 0

.done:
    add rsp, V_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

end
end
