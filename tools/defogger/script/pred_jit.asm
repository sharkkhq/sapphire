// tools/defogger/script/pred_jit.asm — Layer 1: Optional host-side native x86-64 codegen for KSP1 predicates
// Dependencies: tools/defogger/script/types.asm, tools/defogger/script/pred_stub.asm
// Zero OS calls: writes machine code into a caller-supplied buffer (caller handles W^X mprotect).
// Generated ABI: fn(rdi=KsBindings*, rsi=KsBudget*) -> rax (KSP_RES_FALSE/TRUE/UNKNOWN/ERROR)
// Regions: rodata, text

import "defogger/script/types.asm" as ks
import "defogger/script/pred_stub.asm" as pstub

if_arch x86
    bits 64
end

if_arch x86_64
    contract ks_pred_compile_x64
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 480
        stack_net 0
    end
    contract jit_emit4
        inputs    rax, r13, r14, r15
        outputs   rax, r15
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract jit_emit_bytes
        inputs    rsi, rcx, r13, r14, r15
        outputs   rax, r15
        clobbers  rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract jit_emit_err_rel32
        inputs    rbx, r13, r14, r15
        outputs   rax, r15
        clobbers  rcx, flags
        stack_max 8
        stack_net 0
    end
    contract jit_mov_m32_imm32
        inputs    rdx, rsi, r13, r14, r15
        outputs   rax, r15
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract jit_load_rax
        inputs    rdx, r13, r14, r15
        outputs   rax, r15
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract jit_load_rcx
        inputs    rdx, r13, r14, r15
        outputs   rax, r15
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract jit_store_rax
        inputs    rdx, r13, r14, r15
        outputs   rax, r15
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract jit_store_rcx
        inputs    rdx, r13, r14, r15
        outputs   rax, r15
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract jit_bin_unk_prefix
        inputs    rbx, r13, r14, r15
        outputs   rax, r15
        clobbers  rdx, flags
        stack_max 8
        stack_net 0
    end
    contract jit_bin_unk_finish
        inputs    rbx, r14, r15
        outputs   none
        clobbers  rax, rcx, flags
        stack_max 0
        stack_net 0
    end
end

// Codegen state frame (392 bytes: 6 pushes 48 + 8 ret + 392 = 448, 16B aligned)
//   [rsp + 0 .. 255]  err_patches: u32[64] (byte offsets of rel32 fields jumping to err_epilogue)
//   [rsp + 256]       ksp_ptr: u64
//   [rsp + 264]       ksp_end: u64
//   [rsp + 272]       out_buf: u64
//   [rsp + 280]       out_cap: u64
//   [rsp + 288]       err_patch_cnt: u32
//   [rsp + 292]       stack_depth: u32
//   [rsp + 296]       patch_a_unk: u32
//   [rsp + 300]       patch_b_unk: u32
//   [rsp + 304]       cur_off_a: u32
//   [rsp + 308]       cur_off_b: u32
//   [rsp + 312]       cur_op: u32
J_PATCHES    = 0
J_KSP_PTR    = 256
J_KSP_END    = 264
J_OUT_BUF    = 272
J_OUT_CAP    = 280
J_PATCH_CNT  = 288
J_DEPTH      = 292
J_PATCH_A    = 296
J_PATCH_B    = 300
J_OFF_A      = 304
J_OFF_B      = 308
J_CUR_OP     = 312
J_FRAME      = 392

region rodata, align=8
// Map KSP_OP_EQ(0x1e)..KSP_OP_SGE(0x27) to x86-64 SETcc second opcode byte (0F <cc> C0)
jit_setcc_tbl:
    byte 0x94   // EQ  sete
    byte 0x95   // NE  setne
    byte 0x92   // ULT setb
    byte 0x96   // ULE setbe
    byte 0x97   // UGT seta
    byte 0x93   // UGE setae
    byte 0x9c   // SLT setl
    byte 0x9e   // SLE setle
    byte 0x9f   // SGT setg
    byte 0x9d   // SGE setge

// Generated prologue bytes (27 bytes):
//   53                   push rbx
//   41 54                push r12
//   41 55                push r13
//   41 56                push r14
//   41 57                push r15
//   48 81 EC 20 02 00 00 sub rsp, 544      (32*16 = 512 + 32 scratch; 544+48=592, 16B aligned!)
//   49 89 FC             mov r12, rdi      (bindings)
//   49 89 F5             mov r13, rsi      (budget)
//   45 31 F6             xor r14d, r14d    (mem_reads_used)
//   45 31 FF             xor r15d, r15d    (mem_bytes_used)
jit_prologue:
    byte 0x53, 0x41, 0x54, 0x41, 0x55, 0x41, 0x56, 0x41, 0x57
    byte 0x48, 0x81, 0xec, 0x20, 0x02, 0x00, 0x00
    byte 0x49, 0x89, 0xfc
    byte 0x49, 0x89, 0xf5
    byte 0x45, 0x31, 0xf6
    byte 0x45, 0x31, 0xff
JIT_PROLOGUE_LEN = 28

// Generated epilogue bytes (17 bytes):
//   48 81 C4 20 02 00 00 add rsp, 544
//   41 5F 41 5E 41 5D 41 5C 5B C3  pop r15..r12, rbx; ret
jit_epilogue:
    byte 0x48, 0x81, 0xc4, 0x20, 0x02, 0x00, 0x00
    byte 0x41, 0x5f, 0x41, 0x5e, 0x41, 0x5d, 0x41, 0x5c, 0x5b, 0xc3
JIT_EPILOGUE_LEN = 17
end

region text, align=16
if_arch x86_64

// Internal helpers (caller has r14 = out_buf, r15 = out_pos, r13 = out_cap)
// Emit 1 byte in al
jit_emit1:
    cmp r15, r13
    jae .je_ovf
    mov byte [r14 + r15], al
    inc r15
    xor eax, eax
    ret
.je_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit 4 bytes in eax
jit_emit4:
    lea rcx, [r15 + 4]
    cmp rcx, r13
    ja .je4_ovf
    mov dword [r14 + r15], eax
    add r15, 4
    xor eax, eax
    ret
.je4_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit 8 bytes in rax
jit_emit8:
    lea rcx, [r15 + 8]
    cmp rcx, r13
    ja .je8_ovf
    mov qword [r14 + r15], rax
    add r15, 8
    xor eax, eax
    ret
.je8_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit buffer (rsi = ptr, ecx = len)
jit_emit_bytes:
    lea rax, [r15 + rcx]
    cmp rax, r13
    ja .jeb_ovf
    lea r8, [r14 + r15]
    xor edx, edx
.jeb_loop:
    cmp edx, ecx
    jae .jeb_ok
    mov al, byte [rsi + rdx]
    mov byte [r8 + rdx], al
    inc edx
    jmp .jeb_loop
.jeb_ok:
    add r15, rcx
    xor eax, eax
    ret
.jeb_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Record an error-jump rel32 patch site (current r15) and emit placeholder 0
// Uses rbx = frame_ptr (rsp of ks_pred_compile_x64)
jit_emit_err_rel32:
    mov eax, [rbx + J_PATCH_CNT]
    cmp eax, 64
    jae .jer_lim
    mov dword [rbx + J_PATCHES + rax*4], r15d
    inc eax
    mov [rbx + J_PATCH_CNT], eax
    xor eax, eax
    jmp jit_emit4
.jer_lim:
    mov eax, ks.KS_ERR_LIMIT
    ret

// Emit `mov dword [rsp + edx], esi` (11 bytes: C7 84 24 <edx> <esi>)
jit_mov_m32_imm32:
    lea rax, [r15 + 11]
    cmp rax, r13
    ja .jm32_ovf
    mov byte  [r14 + r15 + 0], 0xc7
    mov byte  [r14 + r15 + 1], 0x84
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov dword [r14 + r15 + 7], esi
    add r15, 11
    xor eax, eax
    ret
.jm32_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit `mov rax, [rsp + edx]` (8 bytes: 48 8B 84 24 <edx>)
jit_load_rax:
    lea rax, [r15 + 8]
    cmp rax, r13
    ja .jl_ovf
    mov dword [r14 + r15 + 0], 0x24848b48
    mov dword [r14 + r15 + 4], edx
    add r15, 8
    xor eax, eax
    ret
.jl_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit `mov rcx, [rsp + edx]` (8 bytes: 48 8B 8C 24 <edx>)
jit_load_rcx:
    lea rax, [r15 + 8]
    cmp rax, r13
    ja .jlc_ovf
    mov dword [r14 + r15 + 0], 0x248c8b48
    mov dword [r14 + r15 + 4], edx
    add r15, 8
    xor eax, eax
    ret
.jlc_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit `mov [rsp + edx], rax` (8 bytes: 48 89 84 24 <edx>)
jit_store_rax:
    lea rax, [r15 + 8]
    cmp rax, r13
    ja .jsa_ovf
    mov dword [r14 + r15 + 0], 0x24848948
    mov dword [r14 + r15 + 4], edx
    add r15, 8
    xor eax, eax
    ret
.jsa_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit `mov [rsp + edx], rcx` (8 bytes: 48 89 8C 24 <edx>)
jit_store_rcx:
    lea rax, [r15 + 8]
    cmp rax, r13
    ja .jsc_ovf
    mov dword [r14 + r15 + 0], 0x248c8948
    mov dword [r14 + r15 + 4], edx
    add r15, 8
    xor eax, eax
    ret
.jsc_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Emit binary-op UNKNOWN propagation prefix for slotA=[rbx+J_OFF_A], slotB=[rbx+J_OFF_B]
// Saves patch sites in [rbx+J_PATCH_A] and [rbx+J_PATCH_B]
jit_bin_unk_prefix:
    lea rax, [r15 + 64]
    cmp rax, r13
    ja .jbu_ovf
    mov edx, [rbx + J_OFF_A]
    // cmp dword [rsp + offA], 8  (8 bytes: 83 BC 24 <offA> 08)
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    // je rel32 (6 bytes: 0F 84 <patch_a>)
    mov byte  [r14 + r15 + 8], 0x0f
    mov byte  [r14 + r15 + 9], 0x84
    lea eax, [r15d + 10]
    mov [rbx + J_PATCH_A], eax
    mov dword [r14 + r15 + 10], 0
    add r15, 14

    // cmp dword [rsp + offB], 8 (8 bytes)
    mov edx, [rbx + J_OFF_B]
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    // jne +37 (2 bytes: 75 25) -> skips 32B copy + 5B jmp
    mov byte  [r14 + r15 + 8], 0x75
    mov byte  [r14 + r15 + 9], 37
    add r15, 10

    // Copy 16B from slotB to slotA (32 bytes)
    mov edx, [rbx + J_OFF_B]
    call jit_load_rax
    mov edx, [rbx + J_OFF_B]
    add edx, 8
    call jit_load_rcx
    mov edx, [rbx + J_OFF_A]
    call jit_store_rax
    mov edx, [rbx + J_OFF_A]
    add edx, 8
    call jit_store_rcx
    // jmp rel32 (5 bytes: E9 <patch_b>)
    mov byte  [r14 + r15], 0xe9
    lea eax, [r15d + 1]
    mov [rbx + J_PATCH_B], eax
    mov dword [r14 + r15 + 1], 0
    add r15, 5

    // Load A.val -> rax, B.val -> rcx
    mov edx, [rbx + J_OFF_A]
    add edx, 8
    call jit_load_rax
    mov edx, [rbx + J_OFF_B]
    add edx, 8
    call jit_load_rcx
    xor eax, eax
    ret
.jbu_ovf:
    mov eax, ks.KS_ERR_BUF_SMALL
    ret

// Patch J_PATCH_A and J_PATCH_B to current r15
jit_bin_unk_finish:
    mov eax, [rbx + J_PATCH_A]
    mov ecx, r15d
    sub ecx, eax
    sub ecx, 4
    mov dword [r14 + rax], ecx
    mov eax, [rbx + J_PATCH_B]
    mov ecx, r15d
    sub ecx, eax
    sub ecx, 4
    mov dword [r14 + rax], ecx
    ret

// ============================================================================
// ks_pred_compile_x64(rdi=ksp_ptr, rsi=ksp_len, rdx=code_buf, rcx=code_cap) -> rax
// ============================================================================
ks_pred_compile_x64:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, J_FRAME

    mov rbx, rsp                            // rbx = codegen frame
    mov [rbx + J_KSP_PTR], rdi
    mov [rbx + J_OUT_BUF], rdx
    mov [rbx + J_OUT_CAP], rcx
    mov dword [rbx + J_PATCH_CNT], 0
    mov dword [rbx + J_DEPTH], 0

    // Verify KSP1 bytecode first
    call pstub.ks_pred_verify_stub
    test eax, eax
    js .j_done

    mov r14, [rbx + J_OUT_BUF]
    mov r13, [rbx + J_OUT_CAP]
    test r14, r14
    jz .j_buf_small
    xor r15d, r15d                          // r15 = output cursor

    // Emit prologue
    lea rsi, [jit_prologue]
    mov ecx, JIT_PROLOGUE_LEN
    call jit_emit_bytes
    test eax, eax
    js .j_done

    mov r12, [rbx + J_KSP_PTR]
    movzx eax, word [r12 + ks.KspHeader.code_len]
    add r12, ks.KspHeader.SIZE              // r12 = ksp ip
    lea rbp, [r12 + rax]                    // rbp = ksp end

.j_loop:
    cmp r12, rbp
    jae .j_bad_img
    movzx eax, byte [r12]
    inc r12
    mov [rbx + J_CUR_OP], eax

    test eax, eax
    jz .j_ret
    cmp eax, ks.KSP_OP_PUSH_U8
    je .j_push_u8
    cmp eax, ks.KSP_OP_PUSH_U32
    je .j_push_u32
    cmp eax, ks.KSP_OP_PUSH_U64
    je .j_push_u64
    cmp eax, ks.KSP_OP_PUSH_I64
    je .j_push_i64
    cmp eax, ks.KSP_OP_PUSH_BOOL
    je .j_push_bool
    cmp eax, ks.KSP_OP_PUSH_UNK
    je .j_push_unk
    cmp eax, ks.KSP_OP_REG
    je .j_reg
    cmp eax, ks.KSP_OP_MEM8
    je .j_mem8
    cmp eax, ks.KSP_OP_MEM16
    je .j_mem16
    cmp eax, ks.KSP_OP_MEM32
    je .j_mem32
    cmp eax, ks.KSP_OP_MEM64
    je .j_mem64
    cmp eax, ks.KSP_OP_DUP
    je .j_dup
    cmp eax, ks.KSP_OP_DROP
    je .j_drop
    cmp eax, ks.KSP_OP_SWAP
    je .j_swap
    cmp eax, ks.KSP_OP_OVER
    je .j_over
    cmp eax, ks.KSP_OP_NEG
    je .j_neg
    cmp eax, ks.KSP_OP_LNOT
    je .j_lnot
    cmp eax, ks.KSP_OP_KNOWN
    je .j_known
    cmp eax, ks.KSP_OP_CAST
    je .j_cast

    // Binary ops: 0x10 .. 0x29 (excluding NEG=0x17)
    // Pop B (depth-1), operate on A (depth-2)
    mov ecx, [rbx + J_DEPTH]
    dec ecx
    mov [rbx + J_DEPTH], ecx
    mov edx, ecx
    shl edx, 4
    mov [rbx + J_OFF_B], edx
    sub edx, 16
    mov [rbx + J_OFF_A], edx

    call jit_bin_unk_prefix
    test eax, eax
    js .j_done

    mov eax, [rbx + J_CUR_OP]
    cmp eax, ks.KSP_OP_ADD
    je .j_add
    cmp eax, ks.KSP_OP_SUB
    je .j_sub
    cmp eax, ks.KSP_OP_MUL
    je .j_mul
    cmp eax, ks.KSP_OP_UDIV
    je .j_udiv
    cmp eax, ks.KSP_OP_SDIV
    je .j_sdiv
    cmp eax, ks.KSP_OP_UMOD
    je .j_umod
    cmp eax, ks.KSP_OP_SMOD
    je .j_smod
    cmp eax, ks.KSP_OP_BIT_AND
    je .j_bit_and
    cmp eax, ks.KSP_OP_BIT_OR
    je .j_bit_or
    cmp eax, ks.KSP_OP_BIT_XOR
    je .j_bit_xor
    cmp eax, ks.KSP_OP_SHL
    je .j_shl
    cmp eax, ks.KSP_OP_SHR
    je .j_shr
    cmp eax, ks.KSP_OP_SAR
    je .j_sar
    cmp eax, ks.KSP_OP_LAND
    je .j_land
    cmp eax, ks.KSP_OP_LOR
    je .j_lor
    // Comparisons: KSP_OP_EQ(0x1e) .. KSP_OP_SGE(0x27)
    cmp eax, ks.KSP_OP_EQ
    jb .j_bad_img
    cmp eax, ks.KSP_OP_SGE
    jbe .j_cmp
    jmp .j_bad_img

// ---- Push Immediates ----
.j_push_u8:
    movzx esi, byte [r12]
    inc r12
    mov eax, ks.KS_VAL_U64
    jmp .j_push_imm64_from_esi
.j_push_u32:
    mov esi, [r12]
    add r12, 4
    mov eax, ks.KS_VAL_U64
    jmp .j_push_imm64_from_esi
.j_push_bool:
    movzx esi, byte [r12]
    inc r12
    mov eax, ks.KS_VAL_BOOL
.j_push_imm64_from_esi:
    // eax = tag, rsi = zero-extended value
    mov edx, [rbx + J_DEPTH]
    inc dword [rbx + J_DEPTH]
    shl edx, 4
    push rsi
    push rdx
    mov esi, eax                            // tag
    call jit_mov_m32_imm32
    test eax, eax
    js .j_pop2_err
    pop rdx
    push rdx
    add edx, 4
    xor esi, esi                            // aux = 0
    call jit_mov_m32_imm32
    test eax, eax
    js .j_pop2_err
    pop rdx
    pop rsi
    // movabs rax, rsi (48 B8 <imm64>); mov [rsp + edx + 8], rax
    lea rcx, [r15 + 18]
    cmp rcx, r13
    ja .j_buf_small
    mov byte [r14 + r15], 0x48
    mov byte [r14 + r15 + 1], 0xb8
    mov qword [r14 + r15 + 2], rsi
    add r15, 10
    add edx, 8
    call jit_store_rax
    test eax, eax
    js .j_done
    jmp .j_loop

.j_push_u64:
    mov rsi, [r12]
    add r12, 8
    mov eax, ks.KS_VAL_U64
    jmp .j_push_imm64_from_esi
.j_push_i64:
    mov rsi, [r12]
    add r12, 8
    mov eax, ks.KS_VAL_I64
    jmp .j_push_imm64_from_esi

.j_push_unk:
    movzx esi, byte [r12]                   // reason
    inc r12
    mov edx, [rbx + J_DEPTH]
    inc dword [rbx + J_DEPTH]
    shl edx, 4
    push rsi
    push rdx
    mov esi, ks.KS_VAL_UNKNOWN
    call jit_mov_m32_imm32
    test eax, eax
    js .j_pop2_err
    pop rdx
    pop rsi
    push rdx
    add edx, 4
    call jit_mov_m32_imm32                  // aux = reason
    test eax, eax
    js .j_pop1_err
    pop rdx
    add edx, 8
    // xor eax, eax (31 C0); mov [rsp + edx], rax
    lea rcx, [r15 + 10]
    cmp rcx, r13
    ja .j_buf_small
    mov word [r14 + r15], 0xc031
    add r15, 2
    call jit_store_rax
    test eax, eax
    js .j_done
    jmp .j_loop

.j_pop2_err:
    pop rdx
.j_pop1_err:
    pop rsi
    jmp .j_done

// ---- REG Read ----
.j_reg:
    movzx ecx, word [r12]                   // reg_id
    add r12, 2
    mov edx, [rbx + J_DEPTH]
    inc dword [rbx + J_DEPTH]
    shl edx, 4
    // Need ~72 bytes
    lea rax, [r15 + 80]
    cmp rax, r13
    ja .j_buf_small
    // test r12, r12 (4D 85 E4); jz .reg_unk (+?)
    // mov rax, [r12 + 8] (49 8B 44 24 08); test rax, rax (48 85 C0); jz .reg_unk
    // mov rdi, [r12] (49 8B 3C 24); mov esi, reg_id (BE <u32>); xor edx,edx (31 D2); xor ecx,ecx (31 C9)
    // lea r8, [rsp + off] (4C 8D 84 24 <off>); call rax (FF D0); test rax, rax (48 85 C0); js err_epilogue
    mov byte  [r14 + r15 + 0], 0x4d
    mov byte  [r14 + r15 + 1], 0x85
    mov byte  [r14 + r15 + 2], 0xe4         // test r12, r12
    mov byte  [r14 + r15 + 3], 0x74
    mov byte  [r14 + r15 + 4], 39           // jz .reg_unk (skips 39B)
    mov byte  [r14 + r15 + 5], 0x49
    mov byte  [r14 + r15 + 6], 0x8b
    mov byte  [r14 + r15 + 7], 0x44
    mov byte  [r14 + r15 + 8], 0x24
    mov byte  [r14 + r15 + 9], 0x08         // mov rax, [r12 + 8] (reg_read)
    mov byte  [r14 + r15 + 10], 0x48
    mov byte  [r14 + r15 + 11], 0x85
    mov byte  [r14 + r15 + 12], 0xc0        // test rax, rax
    mov byte  [r14 + r15 + 13], 0x74
    mov byte  [r14 + r15 + 14], 29          // jz .reg_unk (skips 29B)
    mov byte  [r14 + r15 + 15], 0x49
    mov byte  [r14 + r15 + 16], 0x8b
    mov byte  [r14 + r15 + 17], 0x3c
    mov byte  [r14 + r15 + 18], 0x24        // mov rdi, [r12] (ctx)
    mov byte  [r14 + r15 + 19], 0xbe
    mov dword [r14 + r15 + 20], ecx         // mov esi, reg_id
    mov word  [r14 + r15 + 24], 0xd231      // xor edx, edx
    mov word  [r14 + r15 + 26], 0xc931      // xor ecx, ecx
    mov byte  [r14 + r15 + 28], 0x4c
    mov byte  [r14 + r15 + 29], 0x8d
    mov byte  [r14 + r15 + 30], 0x84
    mov byte  [r14 + r15 + 31], 0x24
    mov dword [r14 + r15 + 32], edx         // lea r8, [rsp + off]
    mov word  [r14 + r15 + 36], 0xd0ff      // call rax
    mov byte  [r14 + r15 + 38], 0x48
    mov byte  [r14 + r15 + 39], 0x85
    mov byte  [r14 + r15 + 40], 0xc0        // test rax, rax
    mov byte  [r14 + r15 + 41], 0x0f
    mov byte  [r14 + r15 + 42], 0x88        // js err_epilogue
    add r15, 43
    push rdx
    call jit_emit_err_rel32
    test eax, eax
    js .j_pop1_err
    pop rdx
    // jmp .reg_done (+27B: 11B tag + 11B aux + 5B? No: 22B + 10B = 32B)
    mov byte [r14 + r15], 0xeb
    mov byte [r14 + r15 + 1], 32
    add r15, 2
    // Wait: fix the jz displacements above!
    // From byte +5 to .reg_unk: bytes 5..48 = 44 bytes! Let's compute exact offsets:
    // +3: jz rel8 -> next ip is +5. .reg_unk is at +49 (43+4+2 = 49). 49 - 5 = 44!
    // +13: jz rel8 -> next ip is +15. .reg_unk is at +49. 49 - 15 = 34!
    mov byte [r14 + r15 - 45], 44
    mov byte [r14 + r15 - 35], 34
    // .reg_unk: (32 bytes: 11B tag + 11B aux + 2B xor + 8B store)
    push rdx
    mov esi, ks.KS_VAL_UNKNOWN
    call jit_mov_m32_imm32
    pop rdx
    push rdx
    add edx, 4
    mov esi, ks.KS_UNK_UNAVAIL_REG
    call jit_mov_m32_imm32
    pop rdx
    add edx, 8
    mov word [r14 + r15], 0xc031
    add r15, 2
    call jit_store_rax
    jmp .j_loop

// ---- MEM Read (1/2/4/8) ----
.j_mem8:
    mov ecx, 1
    jmp .j_mem_do
.j_mem16:
    mov ecx, 2
    jmp .j_mem_do
.j_mem32:
    mov ecx, 4
    jmp .j_mem_do
.j_mem64:
    mov ecx, 8
.j_mem_do:
    mov edx, [rbx + J_DEPTH]
    dec edx
    shl edx, 4                              // off of TOS
    lea rax, [r15 + 160]
    cmp rax, r13
    ja .j_buf_small
    // If TOS.tag == UNKNOWN -> skip to .mem_done
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    mov byte  [r14 + r15 + 8], 0x0f
    mov byte  [r14 + r15 + 9], 0x84         // je .mem_done (patch later)
    lea eax, [r15d + 10]
    mov [rbx + J_PATCH_A], eax
    mov dword [r14 + r15 + 10], 0
    add r15, 14

    // Check budget != NULL (test r13, r13; jz err_epilogue)
    mov byte [r14 + r15 + 0], 0x4d
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xed          // test r13, r13
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x84          // jz err_epilogue
    add r15, 5
    push rcx
    push rdx
    call jit_emit_err_rel32
    test eax, eax
    js .j_pop2_err
    pop rdx
    pop rcx

    // inc r14d (41 FF C6); cmp r14d, [r13 + 8] (45 3B 75 08); ja err_epilogue (0F 87 rel32)
    mov byte [r14 + r15 + 0], 0x41
    mov byte [r14 + r15 + 1], 0xff
    mov byte [r14 + r15 + 2], 0xc6
    mov byte [r14 + r15 + 3], 0x45
    mov byte [r14 + r15 + 4], 0x3b
    mov byte [r14 + r15 + 5], 0x75
    mov byte [r14 + r15 + 6], 0x08
    mov byte [r14 + r15 + 7], 0x0f
    mov byte [r14 + r15 + 8], 0x87
    add r15, 9
    push rcx
    push rdx
    call jit_emit_err_rel32
    test eax, eax
    js .j_pop2_err
    pop rdx
    pop rcx

    // add r15d, size (41 83 C7 <size>); cmp r15d, [r13 + 12] (45 3B 7D 0C); ja err_epilogue
    mov byte [r14 + r15 + 0], 0x41
    mov byte [r14 + r15 + 1], 0x83
    mov byte [r14 + r15 + 2], 0xc7
    mov byte [r14 + r15 + 3], cl
    mov byte [r14 + r15 + 4], 0x45
    mov byte [r14 + r15 + 5], 0x3b
    mov byte [r14 + r15 + 6], 0x7d
    mov byte [r14 + r15 + 7], 0x0c
    mov byte [r14 + r15 + 8], 0x0f
    mov byte [r14 + r15 + 9], 0x87
    add r15, 10
    push rcx
    push rdx
    call jit_emit_err_rel32
    test eax, eax
    js .j_pop2_err
    pop rdx
    pop rcx

    // Load space_id: xor esi, esi (31 F6); cmp dword [rsp+off], ADDR(7); jne +7; mov esi, [rsp+off+4] (8B B4 24 <off+4>)
    mov word  [r14 + r15 + 0], 0xf631
    mov byte  [r14 + r15 + 2], 0x83
    mov byte  [r14 + r15 + 3], 0xbc
    mov byte  [r14 + r15 + 4], 0x24
    mov dword [r14 + r15 + 5], edx
    mov byte  [r14 + r15 + 9], ks.KS_VAL_ADDR
    mov byte  [r14 + r15 + 10], 0x75
    mov byte  [r14 + r15 + 11], 7
    mov byte  [r14 + r15 + 12], 0x8b
    mov byte  [r14 + r15 + 13], 0xb4
    mov byte  [r14 + r15 + 14], 0x24
    lea eax, [edx + 4]
    mov dword [r14 + r15 + 15], eax
    add r15, 19

    // Call bindings.mem_read(ctx, space_id, addr, size, &TOS)
    // test r12, r12; jz .m_unk; mov rax, [r12+16]; test rax, rax; jz .m_unk
    mov byte  [r14 + r15 + 0], 0x4d
    mov byte  [r14 + r15 + 1], 0x85
    mov byte  [r14 + r15 + 2], 0xe4
    mov byte  [r14 + r15 + 3], 0x0f
    mov byte  [r14 + r15 + 4], 0x84         // jz .m_unk
    mov eax, r15d
    add eax, 5
    push rax                                // save patch1
    mov dword [r14 + r15 + 5], 0
    mov byte  [r14 + r15 + 9], 0x49
    mov byte  [r14 + r15 + 10], 0x8b
    mov byte  [r14 + r15 + 11], 0x44
    mov byte  [r14 + r15 + 12], 0x24
    mov byte  [r14 + r15 + 13], 0x10        // mov rax, [r12 + 16] (mem_read)
    mov byte  [r14 + r15 + 14], 0x48
    mov byte  [r14 + r15 + 15], 0x85
    mov byte  [r14 + r15 + 16], 0xc0
    mov byte  [r14 + r15 + 17], 0x0f
    mov byte  [r14 + r15 + 18], 0x84        // jz .m_unk
    lea eax, [r15d + 19]
    push rax                                // save patch2
    mov dword [r14 + r15 + 19], 0
    add r15, 23

    // mov rdi, [r12] (49 8B 3C 24)
    // mov rdx, [rsp + off + 8] (48 8B 94 24 <off+8>)
    // mov ecx, size (B9 <size>)
    // lea r8, [rsp + off] (4C 8D 84 24 <off>)
    // call rax (FF D0); test rax, rax; js err_epilogue
    mov dword [r14 + r15 + 0], 0x243c8b49
    mov dword [r14 + r15 + 4], 0x24948b48
    lea eax, [edx + 8]
    mov dword [r14 + r15 + 8], eax
    mov byte  [r14 + r15 + 12], 0xb9
    mov dword [r14 + r15 + 13], ecx
    mov dword [r14 + r15 + 17], 0x24848d4c
    mov dword [r14 + r15 + 21], edx
    mov word  [r14 + r15 + 25], 0xd0ff
    mov byte  [r14 + r15 + 27], 0x48
    mov byte  [r14 + r15 + 28], 0x85
    mov byte  [r14 + r15 + 29], 0xc0
    mov byte  [r14 + r15 + 30], 0x0f
    mov byte  [r14 + r15 + 31], 0x88
    add r15, 32
    push rdx
    call jit_emit_err_rel32
    pop rdx
    test eax, eax
    js .j_pop2_err

    // jmp .mem_done (+32B)
    mov byte [r14 + r15], 0xeb
    mov byte [r14 + r15 + 1], 32
    add r15, 2

    // Patch .m_unk targets (patch2, patch1)
    pop rax
    mov ecx, r15d
    sub ecx, eax
    sub ecx, 4
    mov dword [r14 + rax], ecx
    pop rax
    mov ecx, r15d
    sub ecx, eax
    sub ecx, 4
    mov dword [r14 + rax], ecx

    // .m_unk: 32 bytes
    push rdx
    mov esi, ks.KS_VAL_UNKNOWN
    call jit_mov_m32_imm32
    pop rdx
    push rdx
    add edx, 4
    mov esi, ks.KS_UNK_UNREADABLE
    call jit_mov_m32_imm32
    pop rdx
    add edx, 8
    mov word [r14 + r15], 0xc031
    add r15, 2
    call jit_store_rax

    // Patch .mem_done (J_PATCH_A)
    mov eax, [rbx + J_PATCH_A]
    mov ecx, r15d
    sub ecx, eax
    sub ecx, 4
    mov dword [r14 + rax], ecx
    jmp .j_loop

// ---- Stack Ops ----
.j_dup:
    mov ecx, [rbx + J_DEPTH]
    inc dword [rbx + J_DEPTH]
    mov edx, ecx
    shl edx, 4                              // dst = depth*16
    sub edx, 16                             // src = (depth-1)*16
    push rdx
    call jit_load_rax
    test eax, eax
    js .j_pop1_err
    pop rdx
    push rdx
    add edx, 8
    call jit_load_rcx
    pop rdx
    push rdx
    add edx, 16
    call jit_store_rax
    pop rdx
    add edx, 24
    call jit_store_rcx
    test eax, eax
    js .j_done
    jmp .j_loop

.j_drop:
    dec dword [rbx + J_DEPTH]
    jmp .j_loop

.j_swap:
    mov edx, [rbx + J_DEPTH]
    sub edx, 2
    shl edx, 4                              // offA
    lea rax, [r15 + 72]
    cmp rax, r13
    ja .j_buf_small
    // Swap low qwords (offA, offB) via rax/rcx, then high qwords (offA+8, offB+8)
    push rdx
    call jit_load_rax
    pop rdx
    push rdx
    add edx, 16
    call jit_load_rcx
    pop rdx
    push rdx
    call jit_store_rcx
    pop rdx
    push rdx
    add edx, 16
    call jit_store_rax
    pop rdx
    push rdx
    add edx, 8
    call jit_load_rax
    pop rdx
    push rdx
    add edx, 24
    call jit_load_rcx
    pop rdx
    push rdx
    add edx, 8
    call jit_store_rcx
    pop rdx
    add edx, 24
    call jit_store_rax
    jmp .j_loop

.j_over:
    mov ecx, [rbx + J_DEPTH]
    inc dword [rbx + J_DEPTH]
    mov edx, ecx
    sub edx, 2
    shl edx, 4                              // src = (depth-2)*16, dst = depth*16 (src+32)
    push rdx
    call jit_load_rax
    test eax, eax
    js .j_pop1_err
    pop rdx
    push rdx
    add edx, 8
    call jit_load_rcx
    pop rdx
    push rdx
    add edx, 32
    call jit_store_rax
    pop rdx
    add edx, 40
    call jit_store_rcx
    test eax, eax
    js .j_done
    jmp .j_loop

// ---- Unary Ops ----
.j_neg:
    mov edx, [rbx + J_DEPTH]
    dec edx
    shl edx, 4
    lea rax, [r15 + 48]
    cmp rax, r13
    ja .j_buf_small
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    mov byte  [r14 + r15 + 8], 0x74
    mov byte  [r14 + r15 + 9], 30           // je +30 (8B neg + 11B tag + 11B aux)
    add r15, 10
    // neg qword [rsp + off + 8] (8 bytes: 48 F7 9C 24 <off+8>)
    mov dword [r14 + r15 + 0], 0x249cf748
    lea eax, [edx + 8]
    mov dword [r14 + r15 + 4], eax
    add r15, 8
    push rdx
    mov esi, ks.KS_VAL_I64
    call jit_mov_m32_imm32
    pop rdx
    add edx, 4
    xor esi, esi
    call jit_mov_m32_imm32
    jmp .j_loop

.j_lnot:
    mov edx, [rbx + J_DEPTH]
    dec edx
    shl edx, 4
    lea rax, [r15 + 64]
    cmp rax, r13
    ja .j_buf_small
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    mov byte  [r14 + r15 + 8], 0x74
    mov byte  [r14 + r15 + 9], 47           // je +47 (8+3+3+3+8+11+11 = 47)
    add r15, 10
    push rdx
    add edx, 8
    call jit_load_rax
    // test rax, rax (48 85 C0); sete al (0F 94 C0); movzx eax, al (0F B6 C0)
    mov byte  [r14 + r15 + 0], 0x48
    mov byte  [r14 + r15 + 1], 0x85
    mov byte  [r14 + r15 + 2], 0xc0
    mov byte  [r14 + r15 + 3], 0x0f
    mov byte  [r14 + r15 + 4], 0x94
    mov byte  [r14 + r15 + 5], 0xc0
    mov byte  [r14 + r15 + 6], 0x0f
    mov byte  [r14 + r15 + 7], 0xb6
    mov byte  [r14 + r15 + 8], 0xc0
    add r15, 9
    pop rdx
    push rdx
    add edx, 8
    call jit_store_rax
    pop rdx
    push rdx
    mov esi, ks.KS_VAL_BOOL
    call jit_mov_m32_imm32
    pop rdx
    add edx, 4
    xor esi, esi
    call jit_mov_m32_imm32
    jmp .j_loop

.j_known:
    mov edx, [rbx + J_DEPTH]
    dec edx
    shl edx, 4
    lea rax, [r15 + 56]
    cmp rax, r13
    ja .j_buf_small
    // cmp dword [rsp + off], 8; setne al; movzx eax, al; store val/tag/aux
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    mov byte  [r14 + r15 + 8], 0x0f
    mov byte  [r14 + r15 + 9], 0x95
    mov byte  [r14 + r15 + 10], 0xc0
    mov byte  [r14 + r15 + 11], 0x0f
    mov byte  [r14 + r15 + 12], 0xb6
    mov byte  [r14 + r15 + 13], 0xc0
    add r15, 14
    push rdx
    add edx, 8
    call jit_store_rax
    pop rdx
    push rdx
    mov esi, ks.KS_VAL_BOOL
    call jit_mov_m32_imm32
    pop rdx
    add edx, 4
    xor esi, esi
    call jit_mov_m32_imm32
    jmp .j_loop

.j_cast:
    movzx ecx, byte [r12]                   // target_tag
    inc r12
    mov edx, [rbx + J_DEPTH]
    dec edx
    shl edx, 4
    lea rax, [r15 + 64]
    cmp rax, r13
    ja .j_buf_small
    mov byte  [r14 + r15 + 0], 0x83
    mov byte  [r14 + r15 + 1], 0xbc
    mov byte  [r14 + r15 + 2], 0x24
    mov dword [r14 + r15 + 3], edx
    mov byte  [r14 + r15 + 7], ks.KS_VAL_UNKNOWN
    mov byte  [r14 + r15 + 8], 0x0f
    mov byte  [r14 + r15 + 9], 0x84
    lea eax, [r15d + 10]
    mov [rbx + J_PATCH_A], eax
    mov dword [r14 + r15 + 10], 0
    add r15, 14

    push rcx
    push rdx
    add edx, 8
    call jit_load_rax
    pop rdx
    pop rcx
    cmp ecx, ks.KS_VAL_U8
    je .jc_u8
    cmp ecx, ks.KS_VAL_U16
    je .jc_u16
    cmp ecx, ks.KS_VAL_U32
    je .jc_u32
    cmp ecx, ks.KS_VAL_BOOL
    je .jc_bool
    jmp .jc_store
.jc_u8:
    // movzx eax, al (0F B6 C0)
    mov byte [r14 + r15 + 0], 0x0f
    mov byte [r14 + r15 + 1], 0xb6
    mov byte [r14 + r15 + 2], 0xc0
    add r15, 3
    jmp .jc_store
.jc_u16:
    // movzx eax, ax (0F B7 C0)
    mov byte [r14 + r15 + 0], 0x0f
    mov byte [r14 + r15 + 1], 0xb7
    mov byte [r14 + r15 + 2], 0xc0
    add r15, 3
    jmp .jc_store
.jc_u32:
    // mov eax, eax (89 C0)
    mov word [r14 + r15], 0xc089
    add r15, 2
    jmp .jc_store
.jc_bool:
    // test rax, rax; setne al; movzx eax, al
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xc0
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x95
    mov byte [r14 + r15 + 5], 0xc0
    mov byte [r14 + r15 + 6], 0x0f
    mov byte [r14 + r15 + 7], 0xb6
    mov byte [r14 + r15 + 8], 0xc0
    add r15, 9
.jc_store:
    push rcx
    push rdx
    add edx, 8
    call jit_store_rax
    pop rdx
    pop rcx
    push rdx
    mov esi, ecx
    call jit_mov_m32_imm32
    pop rdx
    add edx, 4
    xor esi, esi
    call jit_mov_m32_imm32
    mov eax, [rbx + J_PATCH_A]
    mov ecx, r15d
    sub ecx, eax
    sub ecx, 4
    mov dword [r14 + rax], ecx
    jmp .j_loop

// ---- Binary Op Bodies (rax = A.val, rcx = B.val) ----
.j_add:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x01
    mov byte [r14 + r15 + 2], 0xc8          // add rax, rcx
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_sub:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x29
    mov byte [r14 + r15 + 2], 0xc8          // sub rax, rcx
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_mul:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov dword [r14 + r15], 0xc1af0f48       // imul rax, rcx
    add r15, 4
    xor esi, esi
    jmp .j_bin_store_tag

.j_udiv:
    lea rdx, [r15 + 48]
    cmp rdx, r13
    ja .j_buf_small
    // test rcx, rcx (48 85 C9); jz err_epilogue (0F 84 rel32); xor edx, edx (31 D2); div rcx (48 F7 F1)
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xc9
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x84
    add r15, 5
    call jit_emit_err_rel32
    test eax, eax
    js .j_done
    mov word [r14 + r15 + 0], 0xd231
    mov byte [r14 + r15 + 2], 0x48
    mov byte [r14 + r15 + 3], 0xf7
    mov byte [r14 + r15 + 4], 0xf1
    add r15, 5
    xor esi, esi
    jmp .j_bin_store_tag

.j_umod:
    lea rdx, [r15 + 48]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xc9
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x84
    add r15, 5
    call jit_emit_err_rel32
    test eax, eax
    js .j_done
    mov word [r14 + r15 + 0], 0xd231
    mov byte [r14 + r15 + 2], 0x48
    mov byte [r14 + r15 + 3], 0xf7
    mov byte [r14 + r15 + 4], 0xf1          // div rcx
    mov byte [r14 + r15 + 5], 0x48
    mov byte [r14 + r15 + 6], 0x89
    mov byte [r14 + r15 + 7], 0xd0          // mov rax, rdx
    add r15, 8
    xor esi, esi
    jmp .j_bin_store_tag

.j_sdiv:
    lea rdx, [r15 + 72]
    cmp rdx, r13
    ja .j_buf_small
    // test rcx, rcx; jz err_epilogue
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xc9
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x84
    add r15, 5
    call jit_emit_err_rel32
    test eax, eax
    js .j_done
    // Guard INT64_MIN / -1:
    // mov r8, 0x8000000000000000 (49 B8 <8B>); cmp rax, r8 (4C 39 C0); jne +11 (75 0B)
    // cmp rcx, -1 (48 83 F9 FF); je +5 (74 05)
    // cqo (48 99); idiv rcx (48 F7 F9)
    mov byte  [r14 + r15 + 0], 0x49
    mov byte  [r14 + r15 + 1], 0xb8
    mov r8, 0x8000000000000000
    mov qword [r14 + r15 + 2], r8
    mov byte  [r14 + r15 + 10], 0x4c
    mov byte  [r14 + r15 + 11], 0x39
    mov byte  [r14 + r15 + 12], 0xc0
    mov byte  [r14 + r15 + 13], 0x75
    mov byte  [r14 + r15 + 14], 6           // skip cmp rcx,-1 (4B) + je +5 (2B)
    mov dword [r14 + r15 + 15], 0xfff98348  // cmp rcx, -1
    mov byte  [r14 + r15 + 19], 0x74
    mov byte  [r14 + r15 + 20], 5           // skip cqo (2B) + idiv rcx (3B)
    mov word  [r14 + r15 + 21], 0x9948      // cqo
    mov byte  [r14 + r15 + 23], 0x48
    mov byte  [r14 + r15 + 24], 0xf7
    mov byte  [r14 + r15 + 25], 0xf9        // idiv rcx
    add r15, 26
    mov esi, ks.KS_VAL_I64
    jmp .j_bin_store_tag

.j_smod:
    lea rdx, [r15 + 80]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xc9
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x84
    add r15, 5
    call jit_emit_err_rel32
    test eax, eax
    js .j_done
    mov byte  [r14 + r15 + 0], 0x49
    mov byte  [r14 + r15 + 1], 0xb8
    mov r8, 0x8000000000000000
    mov qword [r14 + r15 + 2], r8
    mov byte  [r14 + r15 + 10], 0x4c
    mov byte  [r14 + r15 + 11], 0x39
    mov byte  [r14 + r15 + 12], 0xc0
    mov byte  [r14 + r15 + 13], 0x75
    mov byte  [r14 + r15 + 14], 10          // skip cmp(4)+jne(2)+xor eax,eax(2)+jmp(2)
    mov dword [r14 + r15 + 15], 0xfff98348  // cmp rcx, -1
    mov byte  [r14 + r15 + 19], 0x75
    mov byte  [r14 + r15 + 20], 4           // skip xor(2)+jmp(2)
    mov word  [r14 + r15 + 21], 0xc031      // xor eax, eax
    mov byte  [r14 + r15 + 23], 0xeb
    mov byte  [r14 + r15 + 24], 8           // skip cqo(2)+idiv(3)+mov rax,rdx(3)
    mov word  [r14 + r15 + 25], 0x9948      // cqo
    mov byte  [r14 + r15 + 27], 0x48
    mov byte  [r14 + r15 + 28], 0xf7
    mov byte  [r14 + r15 + 29], 0xf9        // idiv rcx
    mov byte  [r14 + r15 + 30], 0x48
    mov byte  [r14 + r15 + 31], 0x89
    mov byte  [r14 + r15 + 32], 0xd0        // mov rax, rdx
    add r15, 33
    mov esi, ks.KS_VAL_I64
    jmp .j_bin_store_tag

.j_bit_and:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x21
    mov byte [r14 + r15 + 2], 0xc8          // and rax, rcx
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_bit_or:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x09
    mov byte [r14 + r15 + 2], 0xc8          // or rax, rcx
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_bit_xor:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x31
    mov byte [r14 + r15 + 2], 0xc8          // xor rax, rcx
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_shl:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0xd3
    mov byte [r14 + r15 + 2], 0xe0          // shl rax, cl
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_shr:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0xd3
    mov byte [r14 + r15 + 2], 0xe8          // shr rax, cl
    add r15, 3
    xor esi, esi
    jmp .j_bin_store_tag

.j_sar:
    lea rdx, [r15 + 36]
    cmp rdx, r13
    ja .j_buf_small
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0xd3
    mov byte [r14 + r15 + 2], 0xf8          // sar rax, cl
    add r15, 3
    mov esi, ks.KS_VAL_I64
    jmp .j_bin_store_tag

.j_cmp:
    lea rdx, [r15 + 48]
    cmp rdx, r13
    ja .j_buf_small
    sub eax, ks.KSP_OP_EQ
    lea r8, [jit_setcc_tbl]
    movzx r8d, byte [r8 + rax]
    // cmp rax, rcx (48 39 C8); setcc al (0F <r8b> C0); movzx eax, al (0F B6 C0)
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x39
    mov byte [r14 + r15 + 2], 0xc8
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], r8b
    mov byte [r14 + r15 + 5], 0xc0
    mov byte [r14 + r15 + 6], 0x0f
    mov byte [r14 + r15 + 7], 0xb6
    mov byte [r14 + r15 + 8], 0xc0
    add r15, 9
    mov esi, ks.KS_VAL_BOOL
    jmp .j_bin_store_tag

.j_land:
    lea rdx, [r15 + 56]
    cmp rdx, r13
    ja .j_buf_small
    // test rax, rax (48 85 C0); setne al (0F 95 C0); test rcx, rcx (48 85 C9); setne cl (0F 95 C1)
    // and al, cl (20 C8); movzx eax, al (0F B6 C0)
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x85
    mov byte [r14 + r15 + 2], 0xc0
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x95
    mov byte [r14 + r15 + 5], 0xc0
    mov byte [r14 + r15 + 6], 0x48
    mov byte [r14 + r15 + 7], 0x85
    mov byte [r14 + r15 + 8], 0xc9
    mov byte [r14 + r15 + 9], 0x0f
    mov byte [r14 + r15 + 10], 0x95
    mov byte [r14 + r15 + 11], 0xc1
    mov word [r14 + r15 + 12], 0xc820
    mov byte [r14 + r15 + 14], 0x0f
    mov byte [r14 + r15 + 15], 0xb6
    mov byte [r14 + r15 + 16], 0xc0
    add r15, 17
    mov esi, ks.KS_VAL_BOOL
    jmp .j_bin_store_tag

.j_lor:
    lea rdx, [r15 + 48]
    cmp rdx, r13
    ja .j_buf_small
    // or rax, rcx (48 09 C8); setne al (0F 95 C0); movzx eax, al (0F B6 C0)
    mov byte [r14 + r15 + 0], 0x48
    mov byte [r14 + r15 + 1], 0x09
    mov byte [r14 + r15 + 2], 0xc8
    mov byte [r14 + r15 + 3], 0x0f
    mov byte [r14 + r15 + 4], 0x95
    mov byte [r14 + r15 + 5], 0xc0
    mov byte [r14 + r15 + 6], 0x0f
    mov byte [r14 + r15 + 7], 0xb6
    mov byte [r14 + r15 + 8], 0xc0
    add r15, 9
    mov esi, ks.KS_VAL_BOOL

.j_bin_store_tag:
    // Store rax into slotA.val, esi into slotA.tag, 0 into slotA.aux, then patch unk jumps
    push rsi
    mov edx, [rbx + J_OFF_A]
    add edx, 8
    call jit_store_rax
    pop rsi
    mov edx, [rbx + J_OFF_A]
    call jit_mov_m32_imm32
    mov edx, [rbx + J_OFF_A]
    add edx, 4
    xor esi, esi
    call jit_mov_m32_imm32
    call jit_bin_unk_finish
    jmp .j_loop

// ---- RET & Error Epilogue ----
.j_ret:
    lea rax, [r15 + 64]
    cmp rax, r13
    ja .j_buf_small
    // Slot 0 is at [rsp + 0]:
    // cmp dword [rsp], 8 (83 3C 24 08); jne +7 (75 07); mov eax, 2 (B8 02 00 00 00); jmp +11 (EB 0B)
    // cmp qword [rsp + 8], 0 (48 83 7C 24 08 00); setne al (0F 95 C0); movzx eax, al (0F B6 C0)
    mov dword [r14 + r15 + 0], 0x08243c83
    mov byte  [r14 + r15 + 4], 0x75
    mov byte  [r14 + r15 + 5], 7
    mov byte  [r14 + r15 + 6], 0xb8
    mov dword [r14 + r15 + 7], ks.KSP_RES_UNKNOWN
    mov byte  [r14 + r15 + 11], 0xeb
    mov byte  [r14 + r15 + 12], 12          // skip cmp(6)+setne(3)+movzx(3) = 12B
    mov dword [r14 + r15 + 13], 0x247c8348
    mov byte  [r14 + r15 + 17], 0x08
    mov byte  [r14 + r15 + 18], 0x00
    mov byte  [r14 + r15 + 19], 0x0f
    mov byte  [r14 + r15 + 20], 0x95
    mov byte  [r14 + r15 + 21], 0xc0
    mov byte  [r14 + r15 + 22], 0x0f
    mov byte  [r14 + r15 + 23], 0xb6
    mov byte  [r14 + r15 + 24], 0xc0
    add r15, 25

    // Emit normal epilogue
    lea rsi, [jit_epilogue]
    mov ecx, JIT_EPILOGUE_LEN
    call jit_emit_bytes
    test eax, eax
    js .j_done

    // Patch all error jumps to current r15 (err_epilogue)
    mov ecx, [rbx + J_PATCH_CNT]
    xor edx, edx
.j_patch_err:
    cmp edx, ecx
    jae .j_emit_err_epi
    mov eax, [rbx + J_PATCHES + rdx*4]
    mov esi, r15d
    sub esi, eax
    sub esi, 4
    mov dword [r14 + rax], esi
    inc edx
    jmp .j_patch_err

.j_emit_err_epi:
    test ecx, ecx
    jz .j_ok                                // no error paths needed
    lea rax, [r15 + 24]
    cmp rax, r13
    ja .j_buf_small
    // mov eax, KSP_RES_ERROR (3)
    mov byte  [r14 + r15], 0xb8
    mov dword [r14 + r15 + 1], ks.KSP_RES_ERROR
    add r15, 5
    lea rsi, [jit_epilogue]
    mov ecx, JIT_EPILOGUE_LEN
    call jit_emit_bytes
    test eax, eax
    js .j_done

.j_ok:
    mov rax, r15
    jmp .j_done

.j_bad_img:
    mov eax, ks.KS_ERR_BAD_IMAGE
    jmp .j_done
.j_buf_small:
    mov eax, ks.KS_ERR_BUF_SMALL
.j_done:
    add rsp, J_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

end
end
