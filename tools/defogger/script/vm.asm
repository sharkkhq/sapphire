// tools/defogger/script/vm.asm — Layer 1: Threaded-dispatch Kscript VM (x86-64)
// Dependencies: tools/defogger/script/types.asm, tools/defogger/script/verifier.asm, std/fmt.asm
// Zero OS calls, zero global mutable state, deterministic.
// Regions: rodata, text

import "defogger/script/types.asm" as ks
import "defogger/script/verifier.asm" as ver
import "std/fmt.asm" as fmt

if_arch x86
    bits 64
end

if_arch x86_64
    contract ks_run
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4608
        stack_net 0
    end
    contract ks_run_verified
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4032
        stack_net 0
    end
end

// VM stack frame offsets (base = r14, total = 1792 bytes)
VM_VAL_STK       = 0        // KsVal[64] = 1024 bytes
VM_CALL_STK      = 1024     // 16 x 16 bytes (saved_ip, saved_wcode_base) = 256 bytes
VM_LOOP_STK      = 1280     // 8 x 24 bytes (rem_iters, filter_ptr, step_idx:u32, filter_len:u32) = 192 bytes
VM_FMT_BUF       = 1472     // 128 bytes scratch for emit formatting
VM_BINDINGS      = 1600
VM_BUDGET        = 1608
VM_RESULT        = 1616
VM_WORD_TBL      = 1624
VM_CODE_PTR      = 1632
VM_CONST_PTR     = 1640
VM_STR_PTR       = 1648
VM_WCODE_BASE    = 1656
VM_FUEL_MAX      = 1664
VM_MEM_R_MAX     = 1672
VM_MEM_B_MAX     = 1676
VM_OUT_B_MAX     = 1680
VM_LOOP_MAX      = 1684
VM_MEM_R_USED    = 1688
VM_MEM_B_USED    = 1692
VM_OUT_B_USED    = 1696
VM_ASSERT_OK     = 1700
VM_CALL_SP       = 1704
VM_LOOP_SP       = 1708
VM_MSG_OFF       = 1712
VM_MSG_LEN       = 1716
VM_TMP_HAS_MORE  = 1720
VM_TMP_SAVE      = 1728
VM_FRAME         = 1800

region rodata, align=8
ks_str_true:    byte "true"
ks_str_false:   byte "false"
ks_str_unk:     byte "<unknown>"
ks_str_hex0x:   byte "0x"
ks_str_colon:   byte ":"

ks_vm_dispatch:
    qword ks_op_nop           // 0
    qword ks_op_halt          // 1
    qword ks_op_ret           // 2
    qword ks_op_push_const    // 3
    qword ks_op_push_i32      // 4
    qword ks_op_push_str      // 5
    qword ks_op_dup           // 6
    qword ks_op_drop          // 7
    qword ks_op_swap          // 8
    qword ks_op_over          // 9
    qword ks_op_rot           // 10
    qword ks_op_nip           // 11
    qword ks_op_add           // 12
    qword ks_op_sub           // 13
    qword ks_op_mul           // 14
    qword ks_op_udiv          // 15
    qword ks_op_sdiv          // 16
    qword ks_op_umod          // 17
    qword ks_op_smod          // 18
    qword ks_op_neg           // 19
    qword ks_op_bit_and       // 20
    qword ks_op_bit_or        // 21
    qword ks_op_bit_xor       // 22
    qword ks_op_shl           // 23
    qword ks_op_shr           // 24
    qword ks_op_sar           // 25
    qword ks_op_eq            // 26
    qword ks_op_ne            // 27
    qword ks_op_ult           // 28
    qword ks_op_ule           // 29
    qword ks_op_ugt           // 30
    qword ks_op_uge           // 31
    qword ks_op_slt           // 32
    qword ks_op_sle           // 33
    qword ks_op_sgt           // 34
    qword ks_op_sge           // 35
    qword ks_op_land          // 36
    qword ks_op_lor           // 37
    qword ks_op_lnot          // 38
    qword ks_op_known         // 39
    qword ks_op_cast          // 40
    qword ks_op_mk_addr       // 41
    qword ks_op_reg_read      // 42
    qword ks_op_reg_dyn       // 43
    qword ks_op_mem_read      // 44
    qword ks_op_mem_dyn       // 45
    qword ks_op_sym           // 46
    qword ks_op_pc            // 47
    qword ks_op_thread        // 48
    qword ks_op_event_field   // 49
    qword ks_op_call          // 50
    qword ks_op_jmp           // 51
    qword ks_op_jz            // 52
    qword ks_op_loop_begin    // 53
    qword ks_op_loop_end      // 54
    qword ks_op_query_begin   // 55
    qword ks_op_query_end     // 56
    qword ks_op_emit          // 57
    qword ks_op_assert        // 58
    qword ks_op_assert_dyn    // 59
    qword ks_op_cmd           // 60
end

region text, align=16
if_arch x86_64

// ks_run(rdi=img_ptr, rsi=img_len, rdx=bindings, rcx=budget, r8=result) -> rax = status
ks_run:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    sub rsp, 8                              // align stack

    mov rbx, rdi
    mov rbp, rsi
    mov r12, rdx
    mov r13, rcx
    mov r14, r8

    xor edx, edx
    call ver.ks_verify
    test eax, eax
    js .verify_failed

    mov rdi, rbx
    mov rsi, rbp
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call ks_run_verified
    jmp .ret_out

.verify_failed:
    test r14, r14
    jz .ret_out
    mov [r14 + ks.KsResult.status], eax
    mov dword [r14 + ks.KsResult.stack_depth], 0
    mov qword [r14 + ks.KsResult.fuel_used], 0
.ret_out:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ks_run_verified(rdi=img_ptr, rsi=img_len, rdx=bindings, rcx=budget, r8=result) -> rax = status
ks_run_verified:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, VM_FRAME

    mov r14, rsp                            // r14 = vm_ctx
    mov r15, rdi                            // r15 = img_base
    mov [r14 + VM_BINDINGS], rdx
    mov [r14 + VM_BUDGET], rcx
    mov [r14 + VM_RESULT], r8

    // Zero counters
    mov dword [r14 + VM_MEM_R_USED], 0
    mov dword [r14 + VM_MEM_B_USED], 0
    mov dword [r14 + VM_OUT_B_USED], 0
    mov dword [r14 + VM_ASSERT_OK], 0
    mov dword [r14 + VM_CALL_SP], 0
    mov dword [r14 + VM_LOOP_SP], 0
    mov dword [r14 + VM_MSG_OFF], 0
    mov dword [r14 + VM_MSG_LEN], 0

    // Load budget (or defaults if rcx == 0)
    test rcx, rcx
    jz .default_budget
    mov rax, [rcx + ks.KsBudget.fuel_max]
    test rax, rax
    jnz .have_fuel
    mov eax, 100000
.have_fuel:
    mov [r14 + VM_FUEL_MAX], rax
    mov eax, [rcx + ks.KsBudget.mem_reads_max]
    mov [r14 + VM_MEM_R_MAX], eax
    mov eax, [rcx + ks.KsBudget.mem_bytes_max]
    mov [r14 + VM_MEM_B_MAX], eax
    mov eax, [rcx + ks.KsBudget.output_bytes_max]
    mov [r14 + VM_OUT_B_MAX], eax
    mov eax, [rcx + ks.KsBudget.max_loop_iters]
    test eax, eax
    jnz .have_loop_max
    mov eax, ks.KS_DEFAULT_LOOP_CAP
.have_loop_max:
    mov [r14 + VM_LOOP_MAX], eax
    jmp .init_sections

.default_budget:
    mov qword [r14 + VM_FUEL_MAX], 100000
    mov dword [r14 + VM_MEM_R_MAX], 4096
    mov dword [r14 + VM_MEM_B_MAX], 65536
    mov dword [r14 + VM_OUT_B_MAX], 65536
    mov dword [r14 + VM_LOOP_MAX], ks.KS_DEFAULT_LOOP_CAP

.init_sections:
    mov eax, [r15 + ks.KsImageHeader.word_table_off]
    lea rax, [r15 + rax]
    mov [r14 + VM_WORD_TBL], rax

    mov eax, [r15 + ks.KsImageHeader.code_off]
    lea rax, [r15 + rax]
    mov [r14 + VM_CODE_PTR], rax

    mov eax, [r15 + ks.KsImageHeader.const_off]
    lea rax, [r15 + rax]
    mov [r14 + VM_CONST_PTR], rax

    mov eax, [r15 + ks.KsImageHeader.str_off]
    lea rax, [r15 + rax]
    mov [r14 + VM_STR_PTR], rax

    // Entry word setup
    mov eax, [r15 + ks.KsImageHeader.entry_word]
    imul rax, rax, ks.KsWordDesc.SIZE
    add rax, [r14 + VM_WORD_TBL]
    mov eax, [rax + ks.KsWordDesc.code_off]
    shl rax, 3
    add rax, [r14 + VM_CODE_PTR]
    mov [r14 + VM_WCODE_BASE], rax
    mov rbx, rax                            // rbx = ip
    mov rbp, r14                            // rbp = sp (&val_stk[0])
    mov r12, [r14 + VM_FUEL_MAX]
    inc r12                                 // pre-decrement check
    lea r13, [ks_vm_dispatch]

    // Enter threaded dispatch
ks_vm_next:
    dec r12
    jz ks_vm_err_fuel
    movzx eax, byte [rbx]
    movzx esi, byte [rbx + 1]
    movzx edx, word [rbx + 2]
    mov ecx, [rbx + 4]
    add rbx, 8
    jmp [r13 + rax*8]  // advise:jumptable ks_vm_dispatch

// ---- Control & Stack Ops ----
ks_op_nop:
    dec r12
    jz ks_vm_err_fuel
    movzx eax, byte [rbx]
    movzx esi, byte [rbx + 1]
    movzx edx, word [rbx + 2]
    mov ecx, [rbx + 4]
    add rbx, 8
    jmp [r13 + rax*8]  // advise:jumptable ks_vm_dispatch

ks_op_halt:
    xor eax, eax
    jmp ks_vm_finish

ks_op_ret:
    mov eax, [r14 + VM_CALL_SP]
    test eax, eax
    jz ks_op_halt
    dec eax
    mov [r14 + VM_CALL_SP], eax
    shl eax, 4
    mov rbx, [r14 + VM_CALL_STK + rax]
    mov rcx, [r14 + VM_CALL_STK + rax + 8]
    mov [r14 + VM_WCODE_BASE], rcx
    jmp ks_vm_next

ks_op_push_const:
    shl rcx, 4
    add rcx, [r14 + VM_CONST_PTR]
    mov eax, [rcx + ks.KsVal.tag]
    mov edx, [rcx + ks.KsVal.aux]
    mov r8,  [rcx + ks.KsVal.val]
    cmp eax, ks.KS_VAL_BYTES
    jne .pc_store
    add r8, [r14 + VM_STR_PTR]              // relocate string offset to pointer
.pc_store:
    mov [rbp + ks.KsVal.tag], eax
    mov [rbp + ks.KsVal.aux], edx
    mov [rbp + ks.KsVal.val], r8
    add rbp, 16
    dec r12
    jz ks_vm_err_fuel
    movzx eax, byte [rbx]
    movzx esi, byte [rbx + 1]
    movzx edx, word [rbx + 2]
    mov ecx, [rbx + 4]
    add rbx, 8
    jmp [r13 + rax*8]  // advise:jumptable ks_vm_dispatch

ks_op_push_i32:
    mov [rbp + ks.KsVal.tag], esi
    mov [rbp + ks.KsVal.aux], edx
    cmp esi, ks.KS_VAL_I64
    je .pi_sext
    mov eax, ecx                            // zero-extend
    mov [rbp + ks.KsVal.val], rax
    jmp .pi_done
.pi_sext:
    movsxd rax, ecx
    mov [rbp + ks.KsVal.val], rax
.pi_done:
    add rbp, 16
    dec r12
    jz ks_vm_err_fuel
    movzx eax, byte [rbx]
    movzx esi, byte [rbx + 1]
    movzx edx, word [rbx + 2]
    mov ecx, [rbx + 4]
    add rbx, 8
    jmp [r13 + rax*8]  // advise:jumptable ks_vm_dispatch

ks_op_push_str:
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_BYTES
    mov [rbp + ks.KsVal.aux], edx           // len
    add rcx, [r14 + VM_STR_PTR]
    mov [rbp + ks.KsVal.val], rcx
    add rbp, 16
    jmp ks_vm_next

ks_op_dup:
    mov rax, [rbp - 16]
    mov rcx, [rbp - 8]
    mov [rbp], rax
    mov [rbp + 8], rcx
    add rbp, 16
    dec r12
    jz ks_vm_err_fuel
    movzx eax, byte [rbx]
    movzx esi, byte [rbx + 1]
    movzx edx, word [rbx + 2]
    mov ecx, [rbx + 4]
    add rbx, 8
    jmp [r13 + rax*8]  // advise:jumptable ks_vm_dispatch

ks_op_drop:
    sub rbp, 16
    jmp ks_vm_next

ks_op_swap:
    mov rax, [rbp - 32]
    mov rcx, [rbp - 24]
    mov rdx, [rbp - 16]
    mov r8,  [rbp - 8]
    mov [rbp - 32], rdx
    mov [rbp - 24], r8
    mov [rbp - 16], rax
    mov [rbp - 8], rcx
    jmp ks_vm_next

ks_op_over:
    mov rax, [rbp - 32]
    mov rcx, [rbp - 24]
    mov [rbp], rax
    mov [rbp + 8], rcx
    add rbp, 16
    jmp ks_vm_next

ks_op_rot:
    // ( a b c -- b c a )
    mov rax, [rbp - 48]
    mov rcx, [rbp - 40]
    mov rdx, [rbp - 32]
    mov r8,  [rbp - 24]
    mov r9,  [rbp - 16]
    mov r10, [rbp - 8]
    mov [rbp - 48], rdx
    mov [rbp - 40], r8
    mov [rbp - 32], r9
    mov [rbp - 24], r10
    mov [rbp - 16], rax
    mov [rbp - 8], rcx
    jmp ks_vm_next

ks_op_nip:
    mov rax, [rbp - 16]
    mov rcx, [rbp - 8]
    sub rbp, 16
    mov [rbp - 16], rax
    mov [rbp - 8], rcx
    jmp ks_vm_next

// ---- Arithmetic Ops (with UNKNOWN propagation and ADDR space preservation) ----
ks_op_add:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]      // a.tag
    mov ecx, [rbp + ks.KsVal.tag]           // b.tag
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next                           // a is already UNKNOWN
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov r9, [rbp + ks.KsVal.val]
    cmp eax, ks.KS_VAL_ADDR
    je .add_a_addr
    cmp ecx, ks.KS_VAL_ADDR
    je .add_b_addr
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    add r8, r9
    mov [rbp - 16 + ks.KsVal.val], r8
    cmp eax, ks.KS_VAL_I64
    je .add_i64
    cmp ecx, ks.KS_VAL_I64
    je .add_i64
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next
.add_i64:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next
.add_a_addr:
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    add r8, r9
    mov [rbp - 16 + ks.KsVal.val], r8       // keeps a.tag=ADDR and a.aux=space_id
    jmp ks_vm_next
.add_b_addr:
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    add r8, r9
    mov edx, [rbp + ks.KsVal.aux]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_ADDR
    mov [rbp - 16 + ks.KsVal.aux], edx
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_sub:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov r9, [rbp + ks.KsVal.val]
    cmp eax, ks.KS_VAL_ADDR
    je .sub_a_addr
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    sub r8, r9
    mov [rbp - 16 + ks.KsVal.val], r8
    cmp eax, ks.KS_VAL_I64
    je .sub_i64
    cmp ecx, ks.KS_VAL_I64
    je .sub_i64
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next
.sub_i64:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next
.sub_a_addr:
    cmp ecx, ks.KS_VAL_ADDR
    je .sub_addr_addr
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    sub r8, r9
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next
.sub_addr_addr:
    mov edx, [rbp - 16 + ks.KsVal.aux]
    cmp edx, [rbp + ks.KsVal.aux]
    jne ks_vm_err_type
    sub r8, r9
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_mul:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    imul r8, [rbp + ks.KsVal.val]
    mov [rbp - 16 + ks.KsVal.val], r8
    cmp eax, ks.KS_VAL_I64
    je .mul_i64
    cmp ecx, ks.KS_VAL_I64
    je .mul_i64
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next
.mul_i64:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next

ks_op_udiv:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ks_vm_err_div0
    mov rax, [rbp - 16 + ks.KsVal.val]
    xor edx, edx
    div r9
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_sdiv:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ks_vm_err_div0
    mov rax, [rbp - 16 + ks.KsVal.val]
    // Guard INT64_MIN / -1 against hardware #DE
    mov r8, 0x8000000000000000
    cmp rax, r8
    jne .sdiv_ok
    cmp r9, -1
    je .sdiv_store                          // wraps to INT64_MIN in rax
.sdiv_ok:
    mov rdx, rax
    sar rdx, 63
    idiv r9
.sdiv_store:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_umod:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ks_vm_err_div0
    mov rax, [rbp - 16 + ks.KsVal.val]
    xor edx, edx
    div r9
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rdx
    jmp ks_vm_next

ks_op_smod:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r9, [rbp + ks.KsVal.val]
    test r9, r9
    jz ks_vm_err_div0
    mov rax, [rbp - 16 + ks.KsVal.val]
    mov r8, 0x8000000000000000
    cmp rax, r8
    jne .smod_ok
    cmp r9, -1
    jne .smod_ok
    xor edx, edx
    jmp .smod_store
.smod_ok:
    mov rdx, rax
    sar rdx, 63
    idiv r9
.smod_store:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rdx
    jmp ks_vm_next

ks_op_neg:
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    neg r8
    mov [rbp - 16 + ks.KsVal.val], r8
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    jmp ks_vm_next

// Bitwise ops allow integers and ADDR (e.g. reg.rsp 15 &), yielding U64
ks_op_bit_and:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    and r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    dec r12
    jz ks_vm_err_fuel
    movzx eax, byte [rbx]
    movzx esi, byte [rbx + 1]
    movzx edx, word [rbx + 2]
    mov ecx, [rbx + 4]
    add rbx, 8
    jmp [r13 + rax*8]  // advise:jumptable ks_vm_dispatch

ks_op_bit_or:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    or r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_bit_xor:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    xor r8, [rbp + ks.KsVal.val]
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_shl:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov cl, byte [rbp + ks.KsVal.val]
    shl r8, cl
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_shr:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov cl, byte [rbp + ks.KsVal.val]
    shr r8, cl
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_sar:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    mov cl, byte [rbp + ks.KsVal.val]
    sar r8, cl
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_I64
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

// ---- Comparisons (propagate UNKNOWN) ----
ks_op_eq:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je .eq_bytes
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    sete al
    movzx eax, al
    // If both ADDR, space_id must also match
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_ADDR
    jne .eq_store
    cmp ecx, ks.KS_VAL_ADDR
    jne .eq_store
    mov edx, [rbp - 16 + ks.KsVal.aux]
    cmp edx, [rbp + ks.KsVal.aux]
    je .eq_store
    xor eax, eax
.eq_store:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next
.eq_bytes:
    cmp ecx, ks.KS_VAL_BYTES
    jne ks_vm_err_type
    mov edx, [rbp - 16 + ks.KsVal.aux]
    cmp edx, [rbp + ks.KsVal.aux]
    jne .eq_b_false
    mov rsi, [rbp - 16 + ks.KsVal.val]
    mov rdi, [rbp + ks.KsVal.val]
    xor r8d, r8d
.eq_b_loop:
    cmp r8d, edx
    jae .eq_b_true
    mov al, byte [rsi + r8]
    cmp al, byte [rdi + r8]
    jne .eq_b_false
    inc r8d
    jmp .eq_b_loop
.eq_b_true:
    mov eax, 1
    jmp .eq_store
.eq_b_false:
    xor eax, eax
    jmp .eq_store

ks_op_ne:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je .ne_bytes
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setne al
    movzx eax, al
    cmp dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_ADDR
    jne .ne_store
    cmp ecx, ks.KS_VAL_ADDR
    jne .ne_store
    mov edx, [rbp - 16 + ks.KsVal.aux]
    cmp edx, [rbp + ks.KsVal.aux]
    je .ne_store
    mov eax, 1
.ne_store:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next
.ne_bytes:
    cmp ecx, ks.KS_VAL_BYTES
    jne ks_vm_err_type
    mov edx, [rbp - 16 + ks.KsVal.aux]
    cmp edx, [rbp + ks.KsVal.aux]
    jne .ne_b_true
    mov rsi, [rbp - 16 + ks.KsVal.val]
    mov rdi, [rbp + ks.KsVal.val]
    xor r8d, r8d
.ne_b_loop:
    cmp r8d, edx
    jae .ne_b_false
    mov al, byte [rsi + r8]
    cmp al, byte [rdi + r8]
    jne .ne_b_true
    inc r8d
    jmp .ne_b_loop
.ne_b_true:
    mov eax, 1
    jmp .ne_store
.ne_b_false:
    xor eax, eax
    jmp .ne_store

ks_op_ult:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setb al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_ule:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setbe al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_ugt:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    seta al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_uge:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setae al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_slt:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setl al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_sle:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setle al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_sgt:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setg al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_sge:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp r8, [rbp + ks.KsVal.val]
    setge al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

// ---- Logic, Known, Cast, Addr ----
ks_op_land:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    xor eax, eax
    cmp qword [rbp - 16 + ks.KsVal.val], 0
    je .land_store
    cmp qword [rbp + ks.KsVal.val], 0
    setne al
.land_store:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_lor:
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp ecx, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov rax, [rbp - 16 + ks.KsVal.val]
    or rax, [rbp + ks.KsVal.val]
    test rax, rax
    setne al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_lnot:
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp qword [rbp - 16 + ks.KsVal.val], 0
    sete al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_known:
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    setne al
    movzx eax, al
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_BOOL
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], rax
    jmp ks_vm_next

ks_op_cast:
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    mov r8, [rbp - 16 + ks.KsVal.val]
    cmp esi, ks.KS_VAL_U8
    je .cast_u8
    cmp esi, ks.KS_VAL_U16
    je .cast_u16
    cmp esi, ks.KS_VAL_U32
    je .cast_u32
    cmp esi, ks.KS_VAL_BOOL
    je .cast_bool
    jmp .cast_store
.cast_u8:
    and r8, 0xff
    jmp .cast_store
.cast_u16:
    and r8, 0xffff
    jmp .cast_store
.cast_u32:
    mov r8d, r8d
    jmp .cast_store
.cast_bool:
    test r8, r8
    setne r8b
    movzx r8d, r8b
.cast_store:
    mov [rbp - 16 + ks.KsVal.tag], esi
    mov dword [rbp - 16 + ks.KsVal.aux], 0
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

ks_op_mk_addr:
    // ( space val -- addr )
    sub rbp, 16
    mov eax, [rbp - 16 + ks.KsVal.tag]
    mov ecx, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp ecx, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    cmp ecx, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov edx, [rbp - 16 + ks.KsVal.val]      // space_id
    mov r8,  [rbp + ks.KsVal.val]           // linear addr
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_ADDR
    mov [rbp - 16 + ks.KsVal.aux], edx
    mov [rbp - 16 + ks.KsVal.val], r8
    jmp ks_vm_next

// Helper: copy b (at [rbp]) into a (at [rbp - 16]) when b is UNKNOWN
ks_vm_prop_b_unk:
    mov rax, [rbp]
    mov rcx, [rbp + 8]
    mov [rbp - 16], rax
    mov [rbp - 8], rcx
    jmp ks_vm_next

// ---- Host Target Read Bindings ----
ks_op_reg_read:
    // edx = reg_id, ecx = str_off (if NAMED), esi = str_len (if NAMED)
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .reg_unavail
    mov rax, [r10 + ks.KsBindings.reg_read]
    test rax, rax
    jz .reg_unavail
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov r8, rbp                             // out_val*
    mov r11, rax
    mov eax, esi                            // name_len
    mov esi, edx                            // reg_id
    cmp esi, ks.KS_REG_NAMED
    je .reg_named
    xor edx, edx
    xor ecx, ecx
    jmp .reg_call
.reg_named:
    lea rdx, [rcx]
    add rdx, [r14 + VM_STR_PTR]
    mov ecx, eax
.reg_call:
    call r11  // advise:contract ks.ks_cb_reg_read
    test rax, rax
    js ks_vm_err_host
    add rbp, 16
    jmp ks_vm_next
.reg_unavail:
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
    mov qword [rbp + ks.KsVal.val], 0
    add rbp, 16
    jmp ks_vm_next

ks_op_reg_dyn:
    // ( id_or_name -- val )
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .reg_dyn_unavail
    mov r11, [r10 + ks.KsBindings.reg_read]
    test r11, r11
    jz .reg_dyn_unavail
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    mov rdi, [r10 + ks.KsBindings.ctx]
    lea r8, [rbp - 16]                      // overwrite in place
    cmp eax, ks.KS_VAL_BYTES
    je .reg_dyn_bytes
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov rsi, [rbp - 16 + ks.KsVal.val]
    xor edx, edx
    xor ecx, ecx
    call r11  // advise:contract ks.ks_cb_reg_read
    test rax, rax
    js ks_vm_err_host
    jmp ks_vm_next
.reg_dyn_bytes:
    mov esi, ks.KS_REG_NAMED
    mov rdx, [rbp - 16 + ks.KsVal.val]
    mov ecx, [rbp - 16 + ks.KsVal.aux]
    call r11  // advise:contract ks.ks_cb_reg_read
    test rax, rax
    js ks_vm_err_host
    jmp ks_vm_next
.reg_dyn_unavail:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp - 16 + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
    mov qword [rbp - 16 + ks.KsVal.val], 0
    jmp ks_vm_next

ks_op_mem_read:
    // esi = size (1/2/4/8), TOS = addr
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp eax, ks.KS_VAL_ADDR
    je .mr_addr_ok
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    xor edx, edx                            // space 0
    jmp .mr_chk_budget
.mr_addr_ok:
    mov edx, [rbp - 16 + ks.KsVal.aux]      // space_id
.mr_chk_budget:
    mov ecx, [r14 + VM_MEM_R_USED]
    inc ecx
    cmp ecx, [r14 + VM_MEM_R_MAX]
    ja ks_vm_err_budget_mem
    mov r8d, [r14 + VM_MEM_B_USED]
    add r8d, esi
    cmp r8d, [r14 + VM_MEM_B_MAX]
    ja ks_vm_err_budget_mem
    mov [r14 + VM_MEM_R_USED], ecx
    mov [r14 + VM_MEM_B_USED], r8d

    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .mr_unreadable
    mov r11, [r10 + ks.KsBindings.mem_read]
    test r11, r11
    jz .mr_unreadable
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov ecx, esi                            // size
    mov esi, edx                            // space_id
    mov rdx, [rbp - 16 + ks.KsVal.val]      // addr
    lea r8, [rbp - 16]                      // out_val*
    call r11  // advise:contract ks.ks_cb_mem_read
    test rax, rax
    js ks_vm_err_host
    jmp ks_vm_next
.mr_unreadable:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp - 16 + ks.KsVal.aux], ks.KS_UNK_UNREADABLE
    mov qword [rbp - 16 + ks.KsVal.val], 0
    jmp ks_vm_next

ks_op_mem_dyn:
    // ( addr size -- val )
    sub rbp, 16
    mov eax, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_prop_b_unk
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov rsi, [rbp + ks.KsVal.val]
    cmp rsi, 1
    je ks_op_mem_read
    cmp rsi, 2
    je ks_op_mem_read
    cmp rsi, 4
    je ks_op_mem_read
    cmp rsi, 8
    je ks_op_mem_read
    jmp ks_vm_err_type

ks_op_sym:
    // ( name_bytes -- addr_or_unknown )
    mov eax, [rbp - 16 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_next
    cmp eax, ks.KS_VAL_BYTES
    jne ks_vm_err_type
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .sym_unk
    mov r11, [r10 + ks.KsBindings.sym_lookup]
    test r11, r11
    jz .sym_unk
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov rsi, [rbp - 16 + ks.KsVal.val]
    mov edx, [rbp - 16 + ks.KsVal.aux]
    lea rcx, [rbp - 16]
    call r11  // advise:contract ks.ks_cb_sym_lookup
    test rax, rax
    js ks_vm_err_host
    jmp ks_vm_next
.sym_unk:
    mov dword [rbp - 16 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp - 16 + ks.KsVal.aux], ks.KS_UNK_SYM_NOT_FOUND
    mov qword [rbp - 16 + ks.KsVal.val], 0
    jmp ks_vm_next

ks_op_pc:
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .pc_unk
    mov r11, [r10 + ks.KsBindings.get_pc]
    test r11, r11
    jz .pc_unk
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov rsi, rbp
    call r11  // advise:contract ks.ks_cb_get_pc
    test rax, rax
    js ks_vm_err_host
    add rbp, 16
    jmp ks_vm_next
.pc_unk:
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
    mov qword [rbp + ks.KsVal.val], 0
    add rbp, 16
    jmp ks_vm_next

ks_op_thread:
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .th_unk
    mov r11, [r10 + ks.KsBindings.get_thread]
    test r11, r11
    jz .th_unk
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov rsi, rbp
    call r11  // advise:contract ks.ks_cb_get_thread
    test rax, rax
    js ks_vm_err_host
    add rbp, 16
    jmp ks_vm_next
.th_unk:
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp + ks.KsVal.aux], ks.KS_UNK_GENERIC
    mov qword [rbp + ks.KsVal.val], 0
    add rbp, 16
    jmp ks_vm_next

ks_op_event_field:
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .ev_unk
    mov r11, [r10 + ks.KsBindings.event_field]
    test r11, r11
    jz .ev_unk
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov r8, rbp
    mov eax, esi                            // name_len
    mov esi, edx                            // field_id
    cmp esi, ks.KS_EV_NAMED
    je .ev_named
    xor edx, edx
    xor ecx, ecx
    jmp .ev_call
.ev_named:
    lea rdx, [rcx]
    add rdx, [r14 + VM_STR_PTR]
    mov ecx, eax
.ev_call:
    call r11  // advise:contract ks.ks_cb_event_field
    test rax, rax
    js ks_vm_err_host
    add rbp, 16
    jmp ks_vm_next
.ev_unk:
    mov dword [rbp + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rbp + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_FIELD
    mov qword [rbp + ks.KsVal.val], 0
    add rbp, 16
    jmp ks_vm_next

// ---- Control Flow ----
ks_op_call:
    // ecx = word_idx
    mov eax, [r14 + VM_CALL_SP]
    cmp eax, ks.KS_MAX_CALL_DEPTH
    jae ks_vm_err_limit
    shl eax, 4
    mov [r14 + VM_CALL_STK + rax], rbx
    mov rdx, [r14 + VM_WCODE_BASE]
    mov [r14 + VM_CALL_STK + rax + 8], rdx
    inc dword [r14 + VM_CALL_SP]

    imul rcx, rcx, ks.KsWordDesc.SIZE
    add rcx, [r14 + VM_WORD_TBL]
    mov eax, [rcx + ks.KsWordDesc.code_off]
    shl rax, 3
    add rax, [r14 + VM_CODE_PTR]
    mov [r14 + VM_WCODE_BASE], rax
    mov rbx, rax
    jmp ks_vm_next

ks_op_jmp:
    shl rcx, 3
    add rcx, [r14 + VM_WCODE_BASE]
    mov rbx, rcx
    jmp ks_vm_next

ks_op_jz:
    // Pops cond; jumps if false/0/UNKNOWN
    sub rbp, 16
    mov eax, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je .jz_take
    cmp eax, ks.KS_VAL_BYTES
    je ks_vm_err_type
    cmp qword [rbp + ks.KsVal.val], 0
    je .jz_take
    jmp ks_vm_next
.jz_take:
    shl rcx, 3
    add rcx, [r14 + VM_WCODE_BASE]
    mov rbx, rcx
    jmp ks_vm_next

ks_op_loop_begin:
    // edx = max_bound (0 => budget.max_loop_iters), ecx = end_insn_idx
    sub rbp, 16
    mov eax, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je .lb_skip
    cmp eax, ks.KS_VAL_U32
    ja ks_vm_err_type
    mov r8, [rbp + ks.KsVal.val]            // count
    test r8, r8
    jz .lb_skip
    // Enforce loop bound
    mov eax, [r14 + VM_LOOP_MAX]
    test edx, edx
    jz .lb_use_budget
    cmp edx, eax
    cmovb eax, edx
.lb_use_budget:
    cmp r8, rax
    ja ks_vm_err_loop_bound
    // Push loop frame
    mov eax, [r14 + VM_LOOP_SP]
    imul rax, rax, 24
    mov [r14 + VM_LOOP_STK + rax + 0], r8   // rem_iters
    mov qword [r14 + VM_LOOP_STK + rax + 8], 0
    mov dword [r14 + VM_LOOP_STK + rax + 16], 0
    mov dword [r14 + VM_LOOP_STK + rax + 20], 0
    inc dword [r14 + VM_LOOP_SP]
    jmp ks_vm_next
.lb_skip:
    inc rcx
    shl rcx, 3
    add rcx, [r14 + VM_WCODE_BASE]
    mov rbx, rcx
    jmp ks_vm_next

ks_op_loop_end:
    // ecx = begin_insn_idx
    mov eax, [r14 + VM_LOOP_SP]
    dec eax
    imul rax, rax, 24
    dec qword [r14 + VM_LOOP_STK + rax]
    jz .le_done
    inc rcx
    shl rcx, 3
    add rcx, [r14 + VM_WCODE_BASE]
    mov rbx, rcx
    jmp ks_vm_next
.le_done:
    dec dword [r14 + VM_LOOP_SP]
    jmp ks_vm_next

ks_op_query_begin:
    // edx = limit, ecx = end_insn_idx; pops filter bytes
    sub rbp, 16
    mov eax, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_BYTES
    jne ks_vm_err_type
    test edx, edx
    jz .qb_skip
    mov eax, [r14 + VM_LOOP_MAX]
    cmp edx, eax
    cmova edx, eax
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz .qb_skip
    mov r11, [r10 + ks.KsBindings.query_cb]
    test r11, r11
    jz .qb_skip
    // Save loop frame before calling query_cb(ctx, filter_ptr, filter_len, 0, &has_more)
    mov eax, [r14 + VM_LOOP_SP]
    imul rax, rax, 24
    mov [r14 + VM_LOOP_STK + rax + 0], rdx  // limit
    mov r8, [rbp + ks.KsVal.val]
    mov [r14 + VM_LOOP_STK + rax + 8], r8   // filter_ptr
    mov dword [r14 + VM_LOOP_STK + rax + 16], 0 // step_idx = 0
    mov r9d, [rbp + ks.KsVal.aux]
    mov [r14 + VM_LOOP_STK + rax + 20], r9d // filter_len
    mov [r14 + VM_TMP_SAVE], rcx            // save end_insn_idx
    mov dword [r14 + VM_TMP_HAS_MORE], 0
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov rsi, r8
    mov edx, r9d
    xor ecx, ecx                            // step_idx = 0
    lea r8, [r14 + VM_TMP_HAS_MORE]
    call r11  // advise:contract ks.ks_cb_query
    mov rcx, [r14 + VM_TMP_SAVE]
    test rax, rax
    js ks_vm_err_host
    cmp dword [r14 + VM_TMP_HAS_MORE], 0
    je .qb_skip
    inc dword [r14 + VM_LOOP_SP]
    jmp ks_vm_next
.qb_skip:
    inc rcx
    shl rcx, 3
    add rcx, [r14 + VM_WCODE_BASE]
    mov rbx, rcx
    jmp ks_vm_next

ks_op_query_end:
    // ecx = begin_insn_idx
    mov eax, [r14 + VM_LOOP_SP]
    dec eax
    imul rax, rax, 24
    mov r9d, [r14 + VM_LOOP_STK + rax + 16]
    inc r9d                                 // next step_idx
    cmp r9, [r14 + VM_LOOP_STK + rax + 0]   // step_idx < limit?
    jae .qe_done
    mov [r14 + VM_LOOP_STK + rax + 16], r9d
    mov r10, [r14 + VM_BINDINGS]
    mov r11, [r10 + ks.KsBindings.query_cb]
    mov [r14 + VM_TMP_SAVE], rcx
    mov dword [r14 + VM_TMP_HAS_MORE], 0
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov rsi, [r14 + VM_LOOP_STK + rax + 8]
    mov edx, [r14 + VM_LOOP_STK + rax + 20]
    mov ecx, r9d
    lea r8, [r14 + VM_TMP_HAS_MORE]
    call r11  // advise:contract ks.ks_cb_query
    mov rcx, [r14 + VM_TMP_SAVE]
    test rax, rax
    js ks_vm_err_host
    cmp dword [r14 + VM_TMP_HAS_MORE], 0
    je .qe_done
    inc rcx
    shl rcx, 3
    add rcx, [r14 + VM_WCODE_BASE]
    mov rbx, rcx
    jmp ks_vm_next
.qe_done:
    dec dword [r14 + VM_LOOP_SP]
    jmp ks_vm_next

// ---- Output, Assertions & Commands ----
ks_op_emit:
    // ( val -- ) format deterministically and invoke bindings.emit_cb
    sub rbp, 16
    mov eax, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_BYTES
    je .emit_bytes
    cmp eax, ks.KS_VAL_BOOL
    je .emit_bool
    cmp eax, ks.KS_VAL_UNKNOWN
    je .emit_unk
    cmp eax, ks.KS_VAL_I64
    je .emit_i64
    cmp eax, ks.KS_VAL_ADDR
    je .emit_addr
    // Unsigned integer (U64/U8/U16/U32)
    lea rdi, [r14 + VM_FMT_BUF]
    mov esi, 128
    mov rdx, [rbp + ks.KsVal.val]
    call fmt.u64_dec
    lea rsi, [r14 + VM_FMT_BUF]
    mov edx, eax
    jmp .emit_send
.emit_i64:
    lea rdi, [r14 + VM_FMT_BUF]
    mov esi, 128
    mov rdx, [rbp + ks.KsVal.val]
    call fmt.i64_dec
    lea rsi, [r14 + VM_FMT_BUF]
    mov edx, eax
    jmp .emit_send
.emit_addr:
    // Format as "0x<hex>"
    mov byte [r14 + VM_FMT_BUF], '0'
    mov byte [r14 + VM_FMT_BUF + 1], 'x'
    lea rdi, [r14 + VM_FMT_BUF + 2]
    mov esi, 120
    mov rdx, [rbp + ks.KsVal.val]
    call fmt.u64_hex
    lea rsi, [r14 + VM_FMT_BUF]
    lea edx, [eax + 2]
    jmp .emit_send
.emit_bool:
    cmp qword [rbp + ks.KsVal.val], 0
    je .emit_false
    lea rsi, [ks_str_true]
    mov edx, 4
    jmp .emit_send
.emit_false:
    lea rsi, [ks_str_false]
    mov edx, 5
    jmp .emit_send
.emit_unk:
    lea rsi, [ks_str_unk]
    mov edx, 9
    jmp .emit_send
.emit_bytes:
    mov rsi, [rbp + ks.KsVal.val]
    mov edx, [rbp + ks.KsVal.aux]
.emit_send:
    // Check output budget
    mov ecx, [r14 + VM_OUT_B_USED]
    add ecx, edx
    cmp ecx, [r14 + VM_OUT_B_MAX]
    ja ks_vm_err_budget_out
    mov [r14 + VM_OUT_B_USED], ecx
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz ks_vm_next
    mov r11, [r10 + ks.KsBindings.emit_cb]
    test r11, r11
    jz ks_vm_next
    mov rdi, [r10 + ks.KsBindings.ctx]
    call r11  // advise:contract ks.ks_cb_emit
    test rax, rax
    js ks_vm_err_host
    jmp ks_vm_next

ks_op_assert:
    // edx = msg_len, ecx = msg_off; ( cond -- )
    sub rbp, 16
    mov eax, [rbp + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_assert_inconclusive
    cmp eax, ks.KS_VAL_BOOL
    jne ks_vm_err_type
    cmp qword [rbp + ks.KsVal.val], 0
    je ks_vm_assert_failed
    inc dword [r14 + VM_ASSERT_OK]
    jmp ks_vm_next
ks_vm_assert_inconclusive:
    mov [r14 + VM_MSG_OFF], ecx
    mov [r14 + VM_MSG_LEN], edx
    mov eax, ks.KS_ERR_INCONCLUSIVE
    jmp ks_vm_finish
ks_vm_assert_failed:
    mov [r14 + VM_MSG_OFF], ecx
    mov [r14 + VM_MSG_LEN], edx
    mov eax, ks.KS_ERR_ASSERT_FAIL
    jmp ks_vm_finish

ks_op_assert_dyn:
    // ( cond msg_bytes -- )
    sub rbp, 32
    mov eax, [rbp + ks.KsVal.tag]
    mov edx, [rbp + 16 + ks.KsVal.aux]      // msg_len
    xor ecx, ecx
    cmp eax, ks.KS_VAL_UNKNOWN
    je ks_vm_assert_inconclusive
    cmp eax, ks.KS_VAL_BOOL
    jne ks_vm_err_type
    cmp qword [rbp + ks.KsVal.val], 0
    je ks_vm_assert_failed
    inc dword [r14 + VM_ASSERT_OK]
    jmp ks_vm_next

ks_op_cmd:
    // edx = cmd_id, esi = arg_count (pops arg_count vals)
    mov eax, esi
    shl eax, 4
    sub rbp, rax                            // rbp points to first arg
    mov r10, [r14 + VM_BINDINGS]
    test r10, r10
    jz ks_vm_next
    mov r11, [r10 + ks.KsBindings.cmd_cb]
    test r11, r11
    jz ks_vm_next
    mov rdi, [r10 + ks.KsBindings.ctx]
    mov ecx, esi                            // arg_count
    mov esi, edx                            // cmd_id
    mov rdx, rbp                            // args_ptr
    xor r8d, r8d                            // out_val = null
    call r11  // advise:contract ks.ks_cb_cmd
    test rax, rax
    js ks_vm_err_host
    jmp ks_vm_next

// ---- Error Exits ----
ks_vm_err_fuel:
    mov eax, ks.KS_ERR_BUDGET_FUEL
    jmp ks_vm_finish
ks_vm_err_budget_mem:
    mov eax, ks.KS_ERR_BUDGET_MEM
    jmp ks_vm_finish
ks_vm_err_budget_out:
    mov eax, ks.KS_ERR_BUDGET_OUTPUT
    jmp ks_vm_finish
ks_vm_err_type:
    mov eax, ks.KS_ERR_TYPE
    jmp ks_vm_finish
ks_vm_err_div0:
    mov eax, ks.KS_ERR_DIV_ZERO
    jmp ks_vm_finish
ks_vm_err_loop_bound:
    mov eax, ks.KS_ERR_LOOP_BOUND
    jmp ks_vm_finish
ks_vm_err_host:
    mov eax, ks.KS_ERR_HOST
    jmp ks_vm_finish
ks_vm_err_limit:
    mov eax, ks.KS_ERR_LIMIT

ks_vm_finish:
    mov r8, [r14 + VM_RESULT]
    test r8, r8
    jz .no_res
    mov [r8 + ks.KsResult.status], eax
    // err_insn = (rbx - code_ptr) / 8 - 1
    mov rcx, rbx
    sub rcx, [r14 + VM_CODE_PTR]
    shr rcx, 3
    test rcx, rcx
    jz .insn0
    dec rcx
.insn0:
    mov [r8 + ks.KsResult.err_insn], ecx
    // stack_depth = (rbp - r14) / 16
    mov rcx, rbp
    sub rcx, r14
    shr rcx, 4
    mov [r8 + ks.KsResult.stack_depth], ecx
    test ecx, ecx
    jz .zero_top
    mov rdx, [rbp - 16]
    mov [r8 + ks.KsResult.top_val], rdx
    mov rdx, [rbp - 8]
    mov [r8 + ks.KsResult.top_val + 8], rdx
    jmp .fill_stats
.zero_top:
    mov qword [r8 + ks.KsResult.top_val], 0
    mov qword [r8 + ks.KsResult.top_val + 8], 0
.fill_stats:
    mov ecx, [r14 + VM_ASSERT_OK]
    mov [r8 + ks.KsResult.assert_passed], ecx
    // fuel_used = fuel_max - (r12 - 1) (clamped if r12==0)
    mov rcx, [r14 + VM_FUEL_MAX]
    test r12, r12
    jz .fuel_full
    dec r12
    sub rcx, r12
.fuel_full:
    mov [r8 + ks.KsResult.fuel_used], rcx
    mov ecx, [r14 + VM_MEM_R_USED]
    mov [r8 + ks.KsResult.mem_reads_used], ecx
    mov ecx, [r14 + VM_MEM_B_USED]
    mov [r8 + ks.KsResult.mem_bytes_used], ecx
    mov ecx, [r14 + VM_OUT_B_USED]
    mov [r8 + ks.KsResult.output_bytes_used], ecx
    mov ecx, [r14 + VM_MSG_OFF]
    mov [r8 + ks.KsResult.msg_off], ecx
    mov ecx, [r14 + VM_MSG_LEN]
    mov [r8 + ks.KsResult.msg_len], ecx
    mov dword [r8 + ks.KsResult.reserved], 0
.no_res:
    add rsp, VM_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

end
end
