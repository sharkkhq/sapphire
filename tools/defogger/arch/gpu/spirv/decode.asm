// tools/defogger/arch/gpu/spirv/decode.asm — Layer 1: Native x86-64 SPIR-V 1.x Module Parser & Indexer
// Dependencies: tools/defogger/arch/gpu/spirv/types.asm, tools/defogger/arch/gpu/spirv/tables.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "defogger/arch/gpu/spirv/types.asm" as st
import "defogger/arch/gpu/spirv/tables.asm" as stbl

bits 64

// ============================================================================
// Machine-Checkable Contracts (SysV AMD64 ABI)
// ============================================================================

contract spv_parse_header
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, flags
    stack_max 16
    stack_net 0
end

contract spv_next_insn
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 40
    stack_net 0
end

contract spv_index_module
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text
    align 16

// spv_parse_header(rdi=bytes, rsi=byte_len, rdx=SpvModule*) -> rax=status
spv_parse_header:
    test rdi, rdi
    jz .bad_ctx
    test rdx, rdx
    jz .bad_ctx

    // Zero SpvModule (80 bytes = 10 qwords)
    mov r8, rdx
    push rdi
    push rsi
    mov rdi, r8
    xor eax, eax
    mov ecx, 10
    rep stosq
    pop rsi
    pop rdi

    mov qword [r8 + st.SpvModule.bytes], rdi
    mov qword [r8 + st.SpvModule.size], rsi

    test rsi, 3
    jnz .unaligned
    cmp rsi, 20
    jb .truncated

    mov eax, dword [rdi]
    mov dword [r8 + st.SpvModule.magic], eax
    cmp eax, st.SPV_MAGIC
    jne .bad_magic

    mov eax, dword [rdi + 4]
    mov dword [r8 + st.SpvModule.version], eax
    mov eax, dword [rdi + 8]
    mov dword [r8 + st.SpvModule.generator], eax
    mov eax, dword [rdi + 12]
    mov dword [r8 + st.SpvModule.bound], eax
    test eax, eax
    jz .invalid
    mov eax, dword [rdi + 16]
    mov dword [r8 + st.SpvModule.schema], eax
    test eax, eax
    jnz .invalid

    mov rax, rsi
    shr rax, 2
    mov qword [r8 + st.SpvModule.total_words], rax
    mov qword [r8 + st.SpvModule.cursor_word], 5
    mov dword [r8 + st.SpvModule.status], st.SPV_OK
    xor eax, eax
    ret

.unaligned:
    mov dword [r8 + st.SpvModule.status], st.SPV_ERR_UNALIGNED
    mov eax, st.SPV_ERR_UNALIGNED
    ret
.truncated:
    mov dword [r8 + st.SpvModule.status], st.SPV_ERR_TRUNCATED
    mov eax, st.SPV_ERR_TRUNCATED
    ret
.bad_magic:
    mov dword [r8 + st.SpvModule.status], st.SPV_ERR_BAD_MAGIC
    mov eax, st.SPV_ERR_BAD_MAGIC
    ret
.invalid:
    mov dword [r8 + st.SpvModule.status], st.SPV_ERR_INVALID
    mov eax, st.SPV_ERR_INVALID
    ret
.bad_ctx:
    mov eax, st.SPV_ERR_BAD_CTX
    ret

// spv_next_insn(rdi=SpvModule*, rsi=SpvInsn*) -> rax=status (SPV_OK / SPV_EOF / SPV_ERR_*)
spv_next_insn:
    frame save rbx, rbp, r12, r13 align 16
        test rdi, rdi
        jz .bad_ctx
        test rsi, rsi
        jz .bad_ctx

        mov r12, rdi                    // mod
        mov r13, rsi                    // insn

        // Zero SpvInsn (128 bytes = 16 qwords)
        xor eax, eax
        mov ecx, 16
        mov rdi, r13
        rep stosq

        mov rbx, qword [r12 + st.SpvModule.cursor_word]
        mov rbp, qword [r12 + st.SpvModule.total_words]
        cmp rbx, rbp
        jae .eof

        mov r8, qword [r12 + st.SpvModule.bytes]
        test r8, r8
        jz .bad_ctx_set
        lea r9, [r8 + rbx*4]            // words_ptr
        mov qword [r13 + st.SpvInsn.word_offset], rbx
        mov qword [r13 + st.SpvInsn.words_ptr], r9

        mov eax, dword [r9]             // w0 = (wc << 16) | opcode
        mov ecx, eax
        shr ecx, 16                     // word_count
        and eax, 0xFFFF                 // opcode
        mov word [r13 + st.SpvInsn.opcode], ax
        mov word [r13 + st.SpvInsn.word_count], cx

        test ecx, ecx
        jz .invalid
        lea rdx, [rbx + rcx]
        cmp rdx, rbp
        ja .truncated

        // Advance module cursor & insn count
        mov qword [r12 + st.SpvModule.cursor_word], rdx
        inc qword [r12 + st.SpvModule.insn_count]

        // Copy up to 8 operand words (words[1..8])
        lea r10d, [ecx - 1]
        cmp r10d, 8
        jbe .cp_cnt_ok
        mov r10d, 8
.cp_cnt_ok:
        xor r11d, r11d
.cp_lp:
        cmp r11d, r10d
        jae .cp_done
        mov edx, dword [r9 + r11*4 + 4]
        mov dword [r13 + st.SpvInsn.op0 + r11*4], edx
        inc r11d
        jmp .cp_lp
.cp_done:

        // Lookup opcode descriptor in tbl_spv_ops
        xor r10d, r10d
        cmp eax, stbl.SPV_MAX_OPCODE
        jae .after_desc
        lea rdx, [rel stbl.tbl_spv_ops]
        mov r10d, dword [rdx + rax*4]
.after_desc:
        movzx edx, r10w
        mov dword [r13 + st.SpvInsn.mnem_id], edx
        mov edx, r10d
        shr edx, 16
        and edx, 0xFF
        mov byte [r13 + st.SpvInsn.op_flags], dl
        mov r11d, r10d
        shr r11d, 24
        mov byte [r13 + st.SpvInsn.category], r11b

        // Extract result_type_id / result_id and validate < bound
        mov ebp, dword [r12 + st.SpvModule.bound]
        test dl, st.SPVF_HAS_TYPE
        jz .chk_res_only
        cmp ecx, 3
        jb .invalid
        mov r8d, dword [r9 + 4]         // result_type_id
        mov r11d, dword [r9 + 8]        // result_id
        cmp r8d, ebp
        jae .invalid
        cmp r11d, ebp
        jae .invalid
        mov byte [r13 + st.SpvInsn.has_result_type], 1
        mov byte [r13 + st.SpvInsn.has_result_id], 1
        mov dword [r13 + st.SpvInsn.result_type_id], r8d
        mov dword [r13 + st.SpvInsn.result_id], r11d
        jmp .chk_cf

.chk_res_only:
        test dl, st.SPVF_HAS_RES
        jz .chk_cf
        cmp ecx, 2
        jb .invalid
        mov r11d, dword [r9 + 4]        // result_id
        cmp r11d, ebp
        jae .invalid
        mov byte [r13 + st.SpvInsn.has_result_id], 1
        mov dword [r13 + st.SpvInsn.result_id], r11d

.chk_cf:
        // Classify control-flow opcodes
        cmp eax, 248                    // OpLabel
        je .cf_lbl
        cmp eax, 249                    // OpBranch
        je .cf_br
        cmp eax, 250                    // OpBranchConditional
        je .cf_cbr
        cmp eax, 251                    // OpSwitch
        je .cf_sw
        cmp eax, 253                    // OpReturn
        je .cf_ret
        cmp eax, 254                    // OpReturnValue
        je .cf_ret
        cmp eax, 252                    // OpKill
        je .cf_kill
        cmp eax, 400                    // OpTerminateInvocation
        je .cf_kill
        cmp eax, 57                     // OpFunctionCall
        je .cf_call
        cmp eax, 246                    // OpLoopMerge
        je .cf_mrg
        cmp eax, 247                    // OpSelectionMerge
        je .cf_mrg
        cmp eax, 224                    // OpControlBarrier
        je .cf_bar
        cmp eax, 225                    // OpMemoryBarrier
        je .cf_bar
        jmp .track_line

.cf_lbl:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_LABEL
        jmp .track_line
.cf_br:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_BRANCH
        jmp .track_line
.cf_cbr:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_CBRANCH
        jmp .track_line
.cf_sw:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_SWITCH
        jmp .track_line
.cf_ret:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_RETURN
        jmp .track_line
.cf_kill:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_KILL
        jmp .track_line
.cf_call:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_CALL
        jmp .track_line
.cf_mrg:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_MERGE
        jmp .track_line
.cf_bar:
        mov byte [r13 + st.SpvInsn.cf_class], st.SPV_CF_BARRIER

.track_line:
        // Track OpLine (8): File(op0), Line(op1), Column(op2)
        cmp eax, 8
        jne .chk_noline
        cmp ecx, 4
        jb .invalid
        mov edx, dword [r9 + 4]
        mov dword [r12 + st.SpvModule.cur_line_file], edx
        mov edx, dword [r9 + 8]
        mov dword [r12 + st.SpvModule.cur_line_num], edx
        mov edx, dword [r9 + 12]
        mov dword [r12 + st.SpvModule.cur_line_col], edx
        jmp .copy_line
.chk_noline:
        // OpNoLine (317) or OpFunctionEnd (56) clears active line
        cmp eax, 317
        je .clr_line
        cmp eax, 56
        je .clr_line
        // OpExtInst (12): check NonSemantic.Shader.DebugInfo.100 DebugLine (inst == 103)
        cmp eax, 12
        jne .copy_line
        cmp ecx, 9
        jb .copy_line
        mov edx, dword [r9 + 16]        // ext instruction number
        cmp edx, 103                    // DebugLine
        jne .copy_line
        mov edx, dword [r9 + 20]        // Source ID
        mov dword [r12 + st.SpvModule.cur_line_file], edx
        mov edx, dword [r9 + 24]        // LineStart ID/literal
        mov dword [r12 + st.SpvModule.cur_line_num], edx
        mov edx, dword [r9 + 32]        // ColumnStart
        mov dword [r12 + st.SpvModule.cur_line_col], edx
        jmp .copy_line
.clr_line:
        mov dword [r12 + st.SpvModule.cur_line_file], 0
        mov dword [r12 + st.SpvModule.cur_line_num], 0
        mov dword [r12 + st.SpvModule.cur_line_col], 0

.copy_line:
        mov edx, dword [r12 + st.SpvModule.cur_line_file]
        mov dword [r13 + st.SpvInsn.line_file_id], edx
        mov edx, dword [r12 + st.SpvModule.cur_line_num]
        mov dword [r13 + st.SpvInsn.line_num], edx
        mov edx, dword [r12 + st.SpvModule.cur_line_col]
        mov dword [r13 + st.SpvInsn.line_col], edx
        xor eax, eax
        jmp .done

.eof:
        mov byte [r13 + st.SpvInsn.status], st.SPV_EOF
        mov eax, st.SPV_EOF
        jmp .done
.truncated:
        mov byte [r13 + st.SpvInsn.status], st.SPV_ERR_TRUNCATED
        mov eax, st.SPV_ERR_TRUNCATED
        jmp .done
.invalid:
        mov byte [r13 + st.SpvInsn.status], st.SPV_ERR_INVALID
        mov eax, st.SPV_ERR_INVALID
        jmp .done
.bad_ctx_set:
        mov byte [r13 + st.SpvInsn.status], st.SPV_ERR_BAD_CTX
.bad_ctx:
        mov eax, st.SPV_ERR_BAD_CTX
.done:
    end
    ret

// ============================================================================
// Single-Pass Module Indexer:
// spv_index_module(rdi=SpvModule*, rsi=SpvSymTab*, rdx=SpvIdMeta*, ecx=max_entries) -> rax=status
// Preserves mod.cursor_word (restores to 5 on completion).
// ============================================================================
spv_index_module:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        sub rsp, 128
        test rdi, rdi
        jz .bad_ctx
        test rsi, rsi
        jz .bad_ctx
        test rdx, rdx
        jz .bad_ctx

        mov r12, rdi                    // mod
        mov r13, rsi                    // symtab
        mov r14, rdx                    // entries
        mov r15d, ecx                   // max_entries

        // Init symtab header
        mov qword [r13 + st.SpvSymTab.entries], r14
        mov dword [r13 + st.SpvSymTab.max_entries], r15d
        mov eax, dword [r12 + st.SpvModule.bound]
        mov dword [r13 + st.SpvSymTab.bound], eax
        mov dword [r13 + st.SpvSymTab.type_count], 0
        mov dword [r13 + st.SpvSymTab.decor_count], 0
        mov dword [r13 + st.SpvSymTab.name_count], 0
        mov dword [r13 + st.SpvSymTab.line_count], 0

        // Zero entries array (max_entries * 32 bytes)
        mov ecx, r15d
        shl rcx, 2                      // * 4 qwords
        xor eax, eax
        mov rdi, r14
        rep stosq

        // Reset cursor to 5
        mov qword [r12 + st.SpvModule.cursor_word], 5
        mov qword [r12 + st.SpvModule.insn_count], 0

.idx_lp:
        mov rdi, r12
        mov rsi, rsp                    // local SpvInsn
        call spv_next_insn
        cmp eax, st.SPV_EOF
        je .idx_ok
        test eax, eax
        jnz .done

        movzx ebx, word [rsp + st.SpvInsn.opcode]
        // Record def_word_off & result_type_id for any result_id
        cmp byte [rsp + st.SpvInsn.has_result_id], 0
        je .chk_ops
        mov ecx, dword [rsp + st.SpvInsn.result_id]
        cmp ecx, r15d
        jae .chk_ops
        shl rcx, 5                      // * 32
        mov rax, qword [rsp + st.SpvInsn.word_offset]
        mov dword [r14 + rcx + st.SpvIdMeta.def_word_off], eax
        mov eax, dword [rsp + st.SpvInsn.result_type_id]
        mov dword [r14 + rcx + st.SpvIdMeta.result_type_id], eax
        // If category == SPVC_TYPE, store type_opc
        cmp byte [rsp + st.SpvInsn.category], st.SPVC_TYPE
        jne .chk_ops
        mov word [r14 + rcx + st.SpvIdMeta.type_opc], bx
        inc dword [r13 + st.SpvSymTab.type_count]

.chk_ops:
        // OpName (5): op0=target_id, words_ptr+8 = string
        cmp ebx, 5
        je .on_name
        // OpString (7): op0=result_id, words_ptr+8 = string
        cmp ebx, 7
        je .on_name
        // OpDecorate (71): op0=target_id, op1=decor, op2=arg
        cmp ebx, 71
        je .on_decor
        // OpMemberDecorate (72)
        cmp ebx, 72
        je .on_mdecor
        // OpLine (8)
        cmp ebx, 8
        je .on_line
        jmp .idx_lp

.on_name:
        inc dword [r13 + st.SpvSymTab.name_count]
        mov ecx, dword [rsp + st.SpvInsn.op0]
        cmp ecx, r15d
        jae .idx_lp
        shl rcx, 5
        mov rax, qword [rsp + st.SpvInsn.words_ptr]
        add rax, 8
        mov qword [r14 + rcx + st.SpvIdMeta.name_ptr], rax
        jmp .idx_lp

.on_decor:
        inc dword [r13 + st.SpvSymTab.decor_count]
        mov ecx, dword [rsp + st.SpvInsn.op0]
        cmp ecx, r15d
        jae .idx_lp
        shl rcx, 5
        movzx eax, word [r14 + rcx + st.SpvIdMeta.decor_count]
        test eax, eax
        jnz .od_inc
        mov edx, dword [rsp + st.SpvInsn.op1]
        mov dword [r14 + rcx + st.SpvIdMeta.first_decor], edx
        mov edx, dword [rsp + st.SpvInsn.op2]
        mov dword [r14 + rcx + st.SpvIdMeta.first_decor_arg], edx
.od_inc:
        inc word [r14 + rcx + st.SpvIdMeta.decor_count]
        jmp .idx_lp

.on_mdecor:
        inc dword [r13 + st.SpvSymTab.decor_count]
        jmp .idx_lp

.on_line:
        inc dword [r13 + st.SpvSymTab.line_count]
        jmp .idx_lp

.idx_ok:
        mov qword [r12 + st.SpvModule.cursor_word], 5
        mov qword [r12 + st.SpvModule.insn_count], 0
        xor eax, eax
        jmp .done
.bad_ctx:
        mov eax, st.SPV_ERR_BAD_CTX
.done:
        add rsp, 128
    end
    ret
end
