// tools/defogger/arch/gpu/spirv/format.asm — Layer 1: Native x86-64 SPIR-V Formatter (spirv-dis compatible)
// Dependencies: tools/defogger/arch/gpu/spirv/types.asm, tools/defogger/arch/gpu/spirv/tables.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "defogger/arch/gpu/spirv/types.asm" as st
import "defogger/arch/gpu/spirv/tables.asm" as stbl

bits 64

// ============================================================================
// Machine-Checkable Contracts (SysV AMD64 ABI)
// ============================================================================

contract spv_fmt_ch
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract spv_fmt_str
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, flags
    stack_max 0
    stack_net 0
end

contract spv_fmt_u64_dec
    inputs    rdi, rsi, rdx, rcx
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 48
    stack_net 0
end

contract spv_fmt_quoted
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rdx
    clobbers  rax, rcx, r8, r9, flags
    stack_max 16
    stack_net 0
end

contract spv_fmt_id
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rdx
    clobbers  rax, rcx, r8, r9, r10, flags
    stack_max 64
    stack_net 0
end

contract spv_format_header
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract spv_format_insn
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

// ============================================================================
// Read-only Strings
// ============================================================================

region rodata
    align 4

s_hdr_1:     byte "; SPIR-V", 10, "; Version: ", 0
s_hdr_2:     byte 10, "; Generator: ", 0
s_hdr_3:     byte 10, "; Bound: ", 0
s_hdr_4:     byte 10, "; Schema: ", 0
s_eq:        byte " = ", 0
s_op_unk:    byte "OpUnknown_", 0
s_trunc:     byte "<truncated>", 0
s_inv:       byte "<invalid>", 0
s_bad:       byte "<bad_ctx>", 0
s_eof:       byte "<eof>", 0

// Common SPIR-V enum names
s_em_vert:   byte "Vertex", 0
s_em_frag:   byte "Fragment", 0
s_em_glcomp: byte "GLCompute", 0
s_em_kern:   byte "Kernel", 0
s_am_log:    byte "Logical", 0
s_mm_glsl:   byte "GLSL450", 0
s_mm_simp:   byte "Simple", 0
s_cap_sh:    byte "Shader", 0
s_cap_mat:   byte "Matrix", 0
s_cap_f16:   byte "Float16", 0
s_sc_uc:     byte "UniformConstant", 0
s_sc_in:     byte "Input", 0
s_sc_uni:    byte "Uniform", 0
s_sc_out:    byte "Output", 0
s_sc_wg:     byte "Workgroup", 0
s_sc_priv:   byte "Private", 0
s_sc_fn:     byte "Function", 0
s_sc_pc:     byte "PushConstant", 0
s_sc_sb:     byte "StorageBuffer", 0
s_dec_blk:   byte "Block", 0
s_dec_bblk:  byte "BufferBlock", 0
s_dec_astr:  byte "ArrayStride", 0
s_dec_bi:    byte "BuiltIn", 0
s_dec_loc:   byte "Location", 0
s_dec_bind:  byte "Binding", 0
s_dec_dset:  byte "DescriptorSet", 0
s_dec_off:   byte "Offset", 0
s_exm_locsz: byte "LocalSize", 0
s_exm_oul:   byte "OriginUpperLeft", 0
end

// ============================================================================
// Implementation
// ============================================================================

region text
    align 16

spv_fmt_ch:
    lea rax, [rdx + 1]
    cmp rax, rsi
    jae .skip
    mov byte [rdi + rdx], cl
    mov rdx, rax
.skip:
    ret

spv_fmt_str:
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

spv_fmt_u64_dec:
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

// spv_fmt_quoted(rdi=buf, rsi=cap, rdx=pos, rcx=cstr, r8=max_bytes) -> rdx
spv_fmt_quoted:
    push rcx
    mov cl, '"'
    call spv_fmt_ch
    pop rcx
    xor r9d, r9d
.qlp:
    cmp r9, r8
    jae .qend
    movzx eax, byte [rcx + r9]
    test al, al
    jz .qend
    push rcx
    mov cl, al
    call spv_fmt_ch
    pop rcx
    inc r9
    jmp .qlp
.qend:
    mov cl, '"'
    call spv_fmt_ch
    ret

// spv_fmt_id(rdi=buf, rsi=cap, rdx=pos, ecx=id, r8=SpvSymTab*(nullable)) -> rdx
spv_fmt_id:
    push rcx
    mov cl, '%'
    call spv_fmt_ch
    pop rcx
    test r8, r8
    jz .raw_id
    cmp ecx, dword [r8 + st.SpvSymTab.max_entries]
    jae .raw_id
    mov rax, qword [r8 + st.SpvSymTab.entries]
    mov r9d, ecx
    shl r9, 5
    mov r9, qword [rax + r9 + st.SpvIdMeta.name_ptr]
    test r9, r9
    jz .raw_id
    cmp byte [r9], 0
    je .raw_id
    mov rcx, r9
    call spv_fmt_str
    ret
.raw_id:
    mov ecx, ecx
    call spv_fmt_u64_dec
    ret

// ============================================================================
// spv_format_header(rdi=SpvModule*, rsi=out_buf, rdx=out_cap) -> rax=len
// ============================================================================
spv_format_header:
    frame save rbx, r12 align 16
        mov r12, rdi
        mov rdi, rsi
        mov rsi, rdx
        xor edx, edx

        test rdi, rdi
        jz .ret_zero
        test rsi, rsi
        jz .ret_zero
        test r12, r12
        jz .bad

        lea rcx, [rel s_hdr_1]
        call spv_fmt_str
        mov ebx, dword [r12 + st.SpvModule.version]
        mov ecx, ebx
        shr ecx, 16
        and ecx, 0xFF
        call spv_fmt_u64_dec
        mov cl, '.'
        call spv_fmt_ch
        mov ecx, ebx
        shr ecx, 8
        and ecx, 0xFF
        call spv_fmt_u64_dec

        lea rcx, [rel s_hdr_2]
        call spv_fmt_str
        mov ecx, dword [r12 + st.SpvModule.generator]
        call spv_fmt_u64_dec

        lea rcx, [rel s_hdr_3]
        call spv_fmt_str
        mov ecx, dword [r12 + st.SpvModule.bound]
        call spv_fmt_u64_dec

        lea rcx, [rel s_hdr_4]
        call spv_fmt_str
        mov ecx, dword [r12 + st.SpvModule.schema]
        call spv_fmt_u64_dec
        mov cl, 10
        call spv_fmt_ch
        jmp .finish

.bad:
        lea rcx, [rel s_bad]
        call spv_fmt_str
.finish:
        mov byte [rdi + rdx], 0
        mov rax, rdx
        jmp .done
.ret_zero:
        xor eax, eax
.done:
    end
    ret

// ============================================================================
// spv_format_insn(rdi=SpvInsn*, rsi=SpvSymTab*(nullable), rdx=out_buf, rcx=out_cap) -> rax=len
// ============================================================================
spv_format_insn:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        mov r12, rdi                    // insn
        mov r13, rsi                    // symtab (nullable)
        mov rdi, rdx                    // buf
        mov rsi, rcx                    // cap
        xor edx, edx                    // pos = 0

        test rdi, rdi
        jz .ret_zero
        test rsi, rsi
        jz .ret_zero
        test r12, r12
        jz .fmt_bad

        movzx eax, byte [r12 + st.SpvInsn.status]
        test eax, eax
        jnz .fmt_err

        // If has_result_id: emit "%<id> = "
        cmp byte [r12 + st.SpvInsn.has_result_id], 0
        je .emit_mnem
        mov ecx, dword [r12 + st.SpvInsn.result_id]
        mov r8, r13
        call spv_fmt_id
        lea rcx, [rel s_eq]
        call spv_fmt_str

.emit_mnem:
        mov eax, dword [r12 + st.SpvInsn.mnem_id]
        test eax, eax
        jz .unk_mnem
        lea r8, [rel stbl.tbl_spv_mnem_off]
        mov eax, dword [r8 + rax*4]
        lea rcx, [rel stbl.tbl_spv_mnem_pool]
        add rcx, rax
        call spv_fmt_str
        jmp .emit_operands

.unk_mnem:
        lea rcx, [rel s_op_unk]
        call spv_fmt_str
        movzx ecx, word [r12 + st.SpvInsn.opcode]
        call spv_fmt_u64_dec

.emit_operands:
        mov r14, qword [r12 + st.SpvInsn.words_ptr]
        movzx r15d, word [r12 + st.SpvInsn.word_count]
        movzx ebx, word [r12 + st.SpvInsn.opcode]

        // Starting word index after header/type/result
        mov ebp, 1
        cmp byte [r12 + st.SpvInsn.has_result_type], 0
        je .chk_hr_only
        // Emit result type ID first: " %<type_id>"
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r12 + st.SpvInsn.result_type_id]
        mov r8, r13
        call spv_fmt_id
        mov ebp, 3
        jmp .special_ops
.chk_hr_only:
        cmp byte [r12 + st.SpvInsn.has_result_id], 0
        je .special_ops
        mov ebp, 2

.special_ops:
        // Handle common SPIR-V instructions with string/enum operands cleanly:
        // OpCapability (17): [Capability]
        cmp ebx, 17
        je .fmt_cap
        // OpMemoryModel (14): [AddressingModel, MemoryModel]
        cmp ebx, 14
        je .fmt_mm
        // OpEntryPoint (15): [ExecModel, %func, "name", %iface...]
        cmp ebx, 15
        je .fmt_entry
        // OpExecutionMode (16): [%func, ExecMode, lits...]
        cmp ebx, 16
        je .fmt_exm
        // OpDecorate (71): [%target, Decoration, lits...]
        cmp ebx, 71
        je .fmt_decor
        // OpVariable (59): [StorageClass, (%init)]
        cmp ebx, 59
        je .fmt_var
        // OpTypePointer (32): [StorageClass, %type]
        cmp ebx, 32
        je .fmt_tptr

        // String-bearing ops: SPVF_STR1 (w1), SPVF_STR2 (w2), SPVF_STR3 (w3)
        movzx eax, byte [r12 + st.SpvInsn.op_flags]
        test al, st.SPVF_STR1
        jnz .fmt_str1
        test al, st.SPVF_STR2
        jnz .fmt_str2
        test al, st.SPVF_STR3
        jnz .fmt_str3

        // Default: print remaining operand words (IDs for ALU/CF/MEM, literals for Constant/TypeInt/TypeFloat)
.def_lp:
        cmp ebp, r15d
        jae .finish
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + rbp*4]
        // OpConstant(43), OpTypeInt(21), OpTypeFloat(22), OpTypeVector(23 w3), OpLine(8 w2..3): numeric literals
        cmp ebx, 43
        je .def_lit
        cmp ebx, 21
        je .def_lit
        cmp ebx, 22
        je .def_lit
        cmp ebx, 23
        jne .def_chk_line
        cmp ebp, 3
        je .def_lit
.def_chk_line:
        cmp ebx, 8
        jne .def_id
        cmp ebp, 2
        jae .def_lit
.def_id:
        mov r8, r13
        call spv_fmt_id
        jmp .def_next
.def_lit:
        call spv_fmt_u64_dec
.def_next:
        inc ebp
        jmp .def_lp

.fmt_cap:
        cmp r15d, 2
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + 4]
        lea rcx, [rel s_cap_sh]
        cmp eax, 1
        je .fc_s
        lea rcx, [rel s_cap_mat]
        test eax, eax
        jz .fc_s
        lea rcx, [rel s_cap_f16]
        cmp eax, 9
        je .fc_s
        mov ecx, eax
        call spv_fmt_u64_dec
        jmp .finish
.fc_s:
        call spv_fmt_str
        jmp .finish

.fmt_mm:
        cmp r15d, 3
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + 4]
        test eax, eax
        jnz .fmm_a_num
        lea rcx, [rel s_am_log]
        call spv_fmt_str
        jmp .fmm_m
.fmm_a_num:
        mov ecx, eax
        call spv_fmt_u64_dec
.fmm_m:
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + 8]
        lea rcx, [rel s_mm_glsl]
        cmp eax, 1
        je .fmm_ms
        lea rcx, [rel s_mm_simp]
        test eax, eax
        jz .fmm_ms
        mov ecx, eax
        call spv_fmt_u64_dec
        jmp .finish
.fmm_ms:
        call spv_fmt_str
        jmp .finish

.fmt_entry:
        cmp r15d, 4
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + 4]
        lea rcx, [rel s_em_vert]
        test eax, eax
        jz .fe_em
        lea rcx, [rel s_em_frag]
        cmp eax, 4
        je .fe_em
        lea rcx, [rel s_em_glcomp]
        cmp eax, 5
        je .fe_em
        lea rcx, [rel s_em_kern]
        cmp eax, 6
        je .fe_em
        mov ecx, eax
        call spv_fmt_u64_dec
        jmp .fe_fn
.fe_em:
        call spv_fmt_str
.fe_fn:
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + 8]
        mov r8, r13
        call spv_fmt_id
        mov cl, ' '
        call spv_fmt_ch
        lea rcx, [r14 + 12]
        lea r8d, [r15d - 3]
        shl r8, 2
        call spv_fmt_quoted
        jmp .finish

.fmt_exm:
        cmp r15d, 3
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + 4]
        mov r8, r13
        call spv_fmt_id
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + 8]
        lea rcx, [rel s_exm_locsz]
        cmp eax, 17
        je .fexm_s
        lea rcx, [rel s_exm_oul]
        cmp eax, 7
        je .fexm_s
        mov ecx, eax
        call spv_fmt_u64_dec
        jmp .fexm_rest
.fexm_s:
        call spv_fmt_str
.fexm_rest:
        mov ebp, 3
.fexm_lp:
        cmp ebp, r15d
        jae .finish
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + rbp*4]
        call spv_fmt_u64_dec
        inc ebp
        jmp .fexm_lp

.fmt_decor:
        cmp r15d, 3
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + 4]
        mov r8, r13
        call spv_fmt_id
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + 8]
        lea rcx, [rel s_dec_blk]
        cmp eax, 2
        je .fdec_s
        lea rcx, [rel s_dec_bblk]
        cmp eax, 3
        je .fdec_s
        lea rcx, [rel s_dec_astr]
        cmp eax, 6
        je .fdec_s
        lea rcx, [rel s_dec_bi]
        cmp eax, 11
        je .fdec_s
        lea rcx, [rel s_dec_loc]
        cmp eax, 30
        je .fdec_s
        lea rcx, [rel s_dec_bind]
        cmp eax, 33
        je .fdec_s
        lea rcx, [rel s_dec_dset]
        cmp eax, 34
        je .fdec_s
        lea rcx, [rel s_dec_off]
        cmp eax, 35
        je .fdec_s
        mov ecx, eax
        call spv_fmt_u64_dec
        jmp .fexm_rest
.fdec_s:
        call spv_fmt_str
        jmp .fexm_rest

.fmt_var:
.fmt_tptr:
        cmp ebp, r15d
        jae .finish
        mov cl, ' '
        call spv_fmt_ch
        mov eax, dword [r14 + rbp*4]
        lea rcx, [rel s_sc_uc]
        test eax, eax
        jz .fsc_s
        lea rcx, [rel s_sc_in]
        cmp eax, 1
        je .fsc_s
        lea rcx, [rel s_sc_uni]
        cmp eax, 2
        je .fsc_s
        lea rcx, [rel s_sc_out]
        cmp eax, 3
        je .fsc_s
        lea rcx, [rel s_sc_wg]
        cmp eax, 4
        je .fsc_s
        lea rcx, [rel s_sc_priv]
        cmp eax, 6
        je .fsc_s
        lea rcx, [rel s_sc_fn]
        cmp eax, 7
        je .fsc_s
        lea rcx, [rel s_sc_pc]
        cmp eax, 9
        je .fsc_s
        lea rcx, [rel s_sc_sb]
        cmp eax, 12
        je .fsc_s
        mov ecx, eax
        call spv_fmt_u64_dec
        jmp .fsc_next
.fsc_s:
        call spv_fmt_str
.fsc_next:
        inc ebp
        jmp .def_lp

.fmt_str1:
        cmp r15d, 2
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        lea rcx, [r14 + 4]
        lea r8d, [r15d - 1]
        shl r8, 2
        call spv_fmt_quoted
        jmp .finish

.fmt_str2:
        cmp r15d, 3
        jb .finish
        cmp byte [r12 + st.SpvInsn.has_result_id], 0
        jne .fs2_only
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + 4]
        mov r8, r13
        call spv_fmt_id
.fs2_only:
        mov cl, ' '
        call spv_fmt_ch
        lea rcx, [r14 + 8]
        lea r8d, [r15d - 2]
        shl r8, 2
        call spv_fmt_quoted
        jmp .finish

.fmt_str3:
        cmp r15d, 4
        jb .finish
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + 4]
        mov r8, r13
        call spv_fmt_id
        mov cl, ' '
        call spv_fmt_ch
        mov ecx, dword [r14 + 8]
        call spv_fmt_u64_dec
        mov cl, ' '
        call spv_fmt_ch
        lea rcx, [r14 + 12]
        lea r8d, [r15d - 3]
        shl r8, 2
        call spv_fmt_quoted
        jmp .finish

.fmt_err:
        cmp eax, st.SPV_ERR_TRUNCATED
        je .e_trunc
        cmp eax, st.SPV_EOF
        je .e_eof
        lea rcx, [rel s_inv]
        call spv_fmt_str
        jmp .finish
.e_trunc:
        lea rcx, [rel s_trunc]
        call spv_fmt_str
        jmp .finish
.e_eof:
        lea rcx, [rel s_eof]
        call spv_fmt_str
        jmp .finish
.fmt_bad:
        lea rcx, [rel s_bad]
        call spv_fmt_str

.finish:
        mov byte [rdi + rdx], 0
        mov rax, rdx
        jmp .done
.ret_zero:
        xor eax, eax
.done:
    end
    ret
end
