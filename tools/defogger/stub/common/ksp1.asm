// tools/defogger/stub/common/ksp1.asm — Dual-arch (x86-64 + AArch64) KSP1 in-stub predicate verifier & evaluator
// Ported from tools/defogger/script/pred_stub.asm for freestanding bare-metal KDP stubs.
// Zero OS calls, zero dynamic allocation, <=256B bytecode, <=32 stack cells, hard fuel & mem budgets.
// Dependencies: none
// Regions: rodata, text

if_arch x86
    bits 64
end

KSP_MAGIC           = 0x3150534B    // "KSP1"
KSP_VERSION         = 1
KSP_HDR_SIZE        = 8
KSP_MAX_BYTES       = 256
KSP_MAX_STACK       = 32
KSP_OP_COUNT        = 0x2D

KSP_MAX_FUEL        = 256           // max opcodes evaluated per hit
KSP_MAX_MEM_READS   = 16            // max fault-safe memory reads per hit

// Value tags (matching tools/defogger/script/types.asm)
KSP_VAL_U64         = 0
KSP_VAL_I64         = 1
KSP_VAL_U8          = 2
KSP_VAL_U16         = 3
KSP_VAL_U32         = 4
KSP_VAL_BOOL        = 5
KSP_VAL_ADDR        = 7
KSP_VAL_UNKNOWN     = 8

// Result codes
KSP_RES_FALSE       = 0
KSP_RES_TRUE        = 1
KSP_RES_UNKNOWN     = 2
KSP_RES_ERROR       = 3

if_arch x86_64
    contract cb_read_mem
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract ksp_verify
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract ksp_eval
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
elseif_arch aarch64
    contract cb_read_mem
        callback
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 0
        stack_net 0
    end
    contract ksp_verify
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x18, flags
        stack_max 0
        stack_net 0
    end
    contract ksp_eval
        inputs    x0, x1, x2, x3, x4
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 672
        stack_net 0
    end
end

// Shared 3-byte-per-opcode metadata: [imm_bytes: u8, min_in: u8, delta: i8]
region rodata, align=8
ksp_op_info:
    byte 0, 1,  0   // 0x00 RET
    byte 1, 0,  1   // 0x01 PUSH_U8
    byte 4, 0,  1   // 0x02 PUSH_U32
    byte 8, 0,  1   // 0x03 PUSH_U64
    byte 8, 0,  1   // 0x04 PUSH_I64
    byte 1, 0,  1   // 0x05 PUSH_BOOL
    byte 1, 0,  1   // 0x06 PUSH_UNK
    byte 2, 0,  1   // 0x07 REG
    byte 0, 1,  0   // 0x08 MEM8
    byte 0, 1,  0   // 0x09 MEM16
    byte 0, 1,  0   // 0x0A MEM32
    byte 0, 1,  0   // 0x0B MEM64
    byte 0, 1,  1   // 0x0C DUP
    byte 0, 1, -1   // 0x0D DROP
    byte 0, 2,  0   // 0x0E SWAP
    byte 0, 2,  1   // 0x0F OVER
    byte 0, 2, -1   // 0x10 ADD
    byte 0, 2, -1   // 0x11 SUB
    byte 0, 2, -1   // 0x12 MUL
    byte 0, 2, -1   // 0x13 UDIV
    byte 0, 2, -1   // 0x14 SDIV
    byte 0, 2, -1   // 0x15 UMOD
    byte 0, 2, -1   // 0x16 SMOD
    byte 0, 1,  0   // 0x17 NEG
    byte 0, 2, -1   // 0x18 BIT_AND
    byte 0, 2, -1   // 0x19 BIT_OR
    byte 0, 2, -1   // 0x1A BIT_XOR
    byte 0, 2, -1   // 0x1B SHL
    byte 0, 2, -1   // 0x1C SHR
    byte 0, 2, -1   // 0x1D SAR
    byte 0, 2, -1   // 0x1E EQ
    byte 0, 2, -1   // 0x1F NE
    byte 0, 2, -1   // 0x20 ULT
    byte 0, 2, -1   // 0x21 ULE
    byte 0, 2, -1   // 0x22 UGT
    byte 0, 2, -1   // 0x23 UGE
    byte 0, 2, -1   // 0x24 SLT
    byte 0, 2, -1   // 0x25 SLE
    byte 0, 2, -1   // 0x26 SGT
    byte 0, 2, -1   // 0x27 SGE
    byte 0, 2, -1   // 0x28 LAND
    byte 0, 2, -1   // 0x29 LOR
    byte 0, 1,  0   // 0x2A LNOT
    byte 0, 1,  0   // 0x2B KNOWN
    byte 1, 1,  0   // 0x2C CAST
end

region text, align=16
if_arch x86_64
    // ksp_verify(rdi=ksp_ptr, rsi=ksp_len) -> rax (0=OK, -1=err)
    ksp_verify:
        test rdi, rdi
        jz .bad
        cmp rsi, KSP_HDR_SIZE
        jb .bad
        cmp rsi, KSP_MAX_BYTES
        ja .bad
        cmp dword [rdi + 0], KSP_MAGIC
        jne .bad
        cmp byte [rdi + 4], KSP_VERSION
        jne .bad
        cmp byte [rdi + 5], KSP_MAX_STACK
        ja .bad
        movzx r9d, word [rdi + 6]       // code_len
        test r9d, r9d
        jz .bad
        lea rax, [r9 + KSP_HDR_SIZE]
        cmp rax, rsi
        ja .bad

        xor ecx, ecx                    // offset
        xor edx, edx                    // stack depth
        lea r11, [rel ksp_op_info]
    .lp:
        cmp ecx, r9d
        jae .bad
        movzx eax, byte [rdi + KSP_HDR_SIZE + rcx]
        cmp eax, KSP_OP_COUNT
        jae .bad
        inc ecx
        lea r10, [rax + rax * 2]
        movzx r8d, byte [r11 + r10]     // imm_bytes
        add ecx, r8d
        cmp ecx, r9d
        ja .bad
        movzx r8d, byte [r11 + r10 + 1] // min_in
        cmp edx, r8d
        jl .bad
        movsx r8d, byte [r11 + r10 + 2] // delta
        add edx, r8d
        test edx, edx
        js .bad
        cmp edx, KSP_MAX_STACK
        jg .bad
        cmp eax, 0x2C                   // CAST
        jne .chk_ret
        movzx r8d, byte [rdi + KSP_HDR_SIZE + rcx - 1]
        cmp r8d, KSP_VAL_BOOL
        ja .bad
    .chk_ret:
        test eax, eax
        jnz .lp
        cmp ecx, r9d
        jne .bad
        cmp edx, 1
        jne .bad
        xor eax, eax
        ret
    .bad:
        mov rax, -1
        ret

    // ksp_eval(rdi=ksp_ptr, rsi=ksp_len, rdx=regs_ptr, ecx=reg_count, r8=fn_read_mem) -> rax (KSP_RES_*)
    // Stack layout:
    //   [rsp + 0..511]   : 32 * 16B stack cells (tag:u32, aux:u32, val:u64)
    //   [rsp + 512]      : regs_ptr (u64)
    //   [rsp + 520]      : fn_read_mem (u64)
    //   [rsp + 528]      : reg_count (u32)
    //   [rsp + 532]      : mem_reads_left (u32)
    //   [rsp + 536]      : mem_tmp (u64)
    //   [rsp + 544]      : fault_tmp (u32)
    //   [rsp + 548]      : fuel_left (u32)
    ksp_eval:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 568

        mov qword [rsp + 512], rdx      // regs_ptr
        mov qword [rsp + 520], r8       // fn_read_mem
        mov dword [rsp + 528], ecx      // reg_count
        mov dword [rsp + 532], KSP_MAX_MEM_READS
        mov dword [rsp + 548], KSP_MAX_FUEL

        movzx eax, word [rdi + 6]       // code_len
        lea r12, [rdi + KSP_HDR_SIZE]   // pc
        lea r13, [r12 + rax]            // end
        xor r14d, r14d                  // sp (cell index 0..32)

    .step:
        cmp r12, r13
        jae .res_err
        dec dword [rsp + 548]
        js .res_err
        movzx eax, byte [r12]
        inc r12

        // 0x00 RET
        test eax, eax
        jz .op_ret
        // 0x01..0x07 pushes & reg
        cmp eax, 0x01
        je .op_push_u8
        cmp eax, 0x02
        je .op_push_u32
        cmp eax, 0x03
        je .op_push_u64
        cmp eax, 0x04
        je .op_push_i64
        cmp eax, 0x05
        je .op_push_bool
        cmp eax, 0x06
        je .op_push_unk
        cmp eax, 0x07
        je .op_reg
        // 0x08..0x0B MEM
        cmp eax, 0x0B
        jbe .op_mem
        // 0x0C..0x0F stack ops
        cmp eax, 0x0C
        je .op_dup
        cmp eax, 0x0D
        je .op_drop
        cmp eax, 0x0E
        je .op_swap
        cmp eax, 0x0F
        je .op_over
        // 0x17 NEG, 0x2A LNOT, 0x2B KNOWN, 0x2C CAST (unary)
        cmp eax, 0x17
        je .op_neg
        cmp eax, 0x2A
        je .op_lnot
        cmp eax, 0x2B
        je .op_known
        cmp eax, 0x2C
        je .op_cast
        // Binary ops: pop b (top), a (second)
        cmp r14d, 2
        jb .res_err
        dec r14d
        mov ecx, r14d
        shl ecx, 4
        lea rbx, [rsp + rcx]            // &b
        lea rbp, [rbx - 16]             // &a
        // Unknown propagation
        cmp dword [rbp + 0], KSP_VAL_UNKNOWN
        je .step                        // a is already UNKNOWN
        cmp dword [rbx + 0], KSP_VAL_UNKNOWN
        jne .bin_known
        mov dword [rbp + 0], KSP_VAL_UNKNOWN
        mov ecx, dword [rbx + 4]
        mov dword [rbp + 4], ecx
        mov qword [rbp + 8], 0
        jmp .step

    .bin_known:
        mov r8, qword [rbp + 8]         // a.val
        mov r9, qword [rbx + 8]         // b.val
        mov r10d, eax                   // op

        cmp r10d, 0x10
        je .b_add
        cmp r10d, 0x11
        je .b_sub
        cmp r10d, 0x12
        je .b_mul
        cmp r10d, 0x13
        je .b_udiv
        cmp r10d, 0x14
        je .b_sdiv
        cmp r10d, 0x15
        je .b_umod
        cmp r10d, 0x16
        je .b_smod
        cmp r10d, 0x18
        je .b_and
        cmp r10d, 0x19
        je .b_or
        cmp r10d, 0x1A
        je .b_xor
        cmp r10d, 0x1B
        je .b_shl
        cmp r10d, 0x1C
        je .b_shr
        cmp r10d, 0x1D
        je .b_sar
        cmp r10d, 0x28
        je .b_land
        cmp r10d, 0x29
        je .b_lor
        // Comparisons 0x1E..0x27
        xor eax, eax
        cmp r8, r9
        cmp r10d, 0x1E
        je .c_eq
        cmp r10d, 0x1F
        je .c_ne
        cmp r10d, 0x20
        je .c_ult
        cmp r10d, 0x21
        je .c_ule
        cmp r10d, 0x22
        je .c_ugt
        cmp r10d, 0x23
        je .c_uge
        cmp r10d, 0x24
        je .c_slt
        cmp r10d, 0x25
        je .c_sle
        cmp r10d, 0x26
        je .c_sgt
        cmp r10d, 0x27
        je .c_sge
        jmp .res_err

    .c_eq:  cmp r8, r9
            sete al
            jmp .store_bool
    .c_ne:  cmp r8, r9
            setne al
            jmp .store_bool
    .c_ult: cmp r8, r9
            setb al
            jmp .store_bool
    .c_ule: cmp r8, r9
            setbe al
            jmp .store_bool
    .c_ugt: cmp r8, r9
            seta al
            jmp .store_bool
    .c_uge: cmp r8, r9
            setae al
            jmp .store_bool
    .c_slt: cmp r8, r9
            setl al
            jmp .store_bool
    .c_sle: cmp r8, r9
            setle al
            jmp .store_bool
    .c_sgt: cmp r8, r9
            setg al
            jmp .store_bool
    .c_sge: cmp r8, r9
            setge al
            jmp .store_bool

    .b_land:
        xor eax, eax
        test r8, r8
        jz .store_bool
        test r9, r9
        setne al
        jmp .store_bool
    .b_lor:
        or r8, r9
        xor eax, eax
        test r8, r8
        setne al
    .store_bool:
        mov dword [rbp + 0], KSP_VAL_BOOL
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], rax
        jmp .step

    .b_add:
        add r8, r9
        jmp .store_u64
    .b_sub:
        sub r8, r9
        jmp .store_u64
    .b_mul:
        imul r8, r9
        jmp .store_u64
    .b_udiv:
        test r9, r9
        jz .res_err
        mov rax, r8
        xor edx, edx
        div r9
        mov r8, rax
        jmp .store_u64
    .b_umod:
        test r9, r9
        jz .res_err
        mov rax, r8
        xor edx, edx
        div r9
        mov r8, rdx
        jmp .store_u64
    .b_sdiv:
        test r9, r9
        jz .res_err
        mov rax, 0x8000000000000000
        cmp r8, rax
        jne .sdiv_ok
        cmp r9, -1
        je .store_i64
    .sdiv_ok:
        mov rax, r8
        mov rdx, rax
        sar rdx, 63
        idiv r9
        mov r8, rax
        jmp .store_i64
    .b_smod:
        test r9, r9
        jz .res_err
        mov rax, 0x8000000000000000
        cmp r8, rax
        jne .smod_ok
        cmp r9, -1
        jne .smod_ok
        xor r8d, r8d
        jmp .store_i64
    .smod_ok:
        mov rax, r8
        mov rdx, rax
        sar rdx, 63
        idiv r9
        mov r8, rdx
    .store_i64:
        mov dword [rbp + 0], KSP_VAL_I64
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], r8
        jmp .step
    .b_and:
        and r8, r9
        jmp .store_u64
    .b_or:
        or r8, r9
        jmp .store_u64
    .b_xor:
        xor r8, r9
        jmp .store_u64
    .b_shl:
        mov ecx, r9d
        and ecx, 63
        shl r8, cl
        jmp .store_u64
    .b_shr:
        mov ecx, r9d
        and ecx, 63
        shr r8, cl
        jmp .store_u64
    .b_sar:
        mov ecx, r9d
        and ecx, 63
        sar r8, cl
        jmp .store_i64
    .store_u64:
        mov dword [rbp + 0], KSP_VAL_U64
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], r8
        jmp .step

    // Push helpers
    .op_push_u8:
        movzx rax, byte [r12]
        inc r12
        mov ecx, KSP_VAL_U8
        jmp .push_val
    .op_push_u32:
        mov eax, dword [r12]
        add r12, 4
        mov ecx, KSP_VAL_U32
        jmp .push_val
    .op_push_u64:
        mov rax, qword [r12]
        add r12, 8
        xor ecx, ecx                    // KSP_VAL_U64 == 0
        jmp .push_val
    .op_push_i64:
        mov rax, qword [r12]
        add r12, 8
        mov ecx, KSP_VAL_I64
        jmp .push_val
    .op_push_bool:
        movzx rax, byte [r12]
        inc r12
        test eax, eax
        setne al
        mov ecx, KSP_VAL_BOOL
        jmp .push_val
    .op_push_unk:
        movzx edx, byte [r12]
        inc r12
        cmp r14d, KSP_MAX_STACK
        jae .res_err
        mov ecx, r14d
        shl ecx, 4
        mov dword [rsp + rcx + 0], KSP_VAL_UNKNOWN
        mov dword [rsp + rcx + 4], edx
        mov qword [rsp + rcx + 8], 0
        inc r14d
        jmp .step
    .op_reg:
        movzx eax, word [r12]
        add r12, 2
        cmp eax, dword [rsp + 528]
        jae .reg_unk
        mov rdx, qword [rsp + 512]
        mov rax, qword [rdx + rax * 8]
        xor ecx, ecx                    // KSP_VAL_U64 == 0
        jmp .push_val
    .reg_unk:
        cmp r14d, KSP_MAX_STACK
        jae .res_err
        mov ecx, r14d
        shl ecx, 4
        mov dword [rsp + rcx + 0], KSP_VAL_UNKNOWN
        mov dword [rsp + rcx + 4], 2    // KS_UNK_UNAVAIL_REG
        mov qword [rsp + rcx + 8], 0
        inc r14d
        jmp .step
    .push_val:
        cmp r14d, KSP_MAX_STACK
        jae .res_err
        mov edx, r14d
        shl edx, 4
        mov dword [rsp + rdx + 0], ecx
        mov dword [rsp + rdx + 4], 0
        mov qword [rsp + rdx + 8], rax
        inc r14d
        jmp .step

    // Memory read (eax = 0x08..0x0B -> size 1, 2, 4, 8)
    .op_mem:
        cmp r14d, 1
        jb .res_err
        mov ecx, r14d
        dec ecx
        shl ecx, 4
        lea rbp, [rsp + rcx]
        cmp dword [rbp + 0], KSP_VAL_UNKNOWN
        je .step
        dec dword [rsp + 532]
        js .res_err
        sub eax, 0x08
        mov r15d, 1
        mov ecx, eax
        shl r15d, cl                    // len = 1 << (op - 0x08)
        mov rax, qword [rsp + 520]      // fn_read_mem
        test rax, rax
        jz .mem_unk
        mov qword [rsp + 536], 0
        mov dword [rsp + 544], 0
        mov rdi, qword [rbp + 8]        // addr
        lea rsi, [rsp + 536]            // dst
        mov edx, r15d                   // len
        lea rcx, [rsp + 544]            // out_fault
        call rax                        // advise:contract cb_read_mem
        cmp dword [rsp + 544], 0
        jne .mem_unk
        cmp eax, r15d
        jne .mem_unk
        mov rax, qword [rsp + 536]
        mov dword [rbp + 0], KSP_VAL_U64
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], rax
        jmp .step
    .mem_unk:
        mov dword [rbp + 0], KSP_VAL_UNKNOWN
        mov dword [rbp + 4], 1          // KS_UNK_UNREADABLE
        mov qword [rbp + 8], 0
        jmp .step

    // Stack ops
    .op_dup:
        cmp r14d, 1
        jb .res_err
        cmp r14d, KSP_MAX_STACK
        jae .res_err
        mov ecx, r14d
        shl ecx, 4
        mov rax, qword [rsp + rcx - 16]
        mov rdx, qword [rsp + rcx - 8]
        mov qword [rsp + rcx + 0], rax
        mov qword [rsp + rcx + 8], rdx
        inc r14d
        jmp .step
    .op_drop:
        cmp r14d, 1
        jb .res_err
        dec r14d
        jmp .step
    .op_swap:
        cmp r14d, 2
        jb .res_err
        mov ecx, r14d
        shl ecx, 4
        mov rax, qword [rsp + rcx - 32]
        mov rdx, qword [rsp + rcx - 24]
        mov r8,  qword [rsp + rcx - 16]
        mov r9,  qword [rsp + rcx - 8]
        mov qword [rsp + rcx - 32], r8
        mov qword [rsp + rcx - 24], r9
        mov qword [rsp + rcx - 16], rax
        mov qword [rsp + rcx - 8],  rdx
        jmp .step
    .op_over:
        cmp r14d, 2
        jb .res_err
        cmp r14d, KSP_MAX_STACK
        jae .res_err
        mov ecx, r14d
        shl ecx, 4
        mov rax, qword [rsp + rcx - 32]
        mov rdx, qword [rsp + rcx - 24]
        mov qword [rsp + rcx + 0], rax
        mov qword [rsp + rcx + 8], rdx
        inc r14d
        jmp .step

    // Unary ops
    .op_neg:
        cmp r14d, 1
        jb .res_err
        mov ecx, r14d
        dec ecx
        shl ecx, 4
        lea rbp, [rsp + rcx]
        cmp dword [rbp + 0], KSP_VAL_UNKNOWN
        je .step
        mov rax, qword [rbp + 8]
        neg rax
        mov qword [rbp + 8], rax
        mov dword [rbp + 0], KSP_VAL_I64
        jmp .step
    .op_lnot:
        cmp r14d, 1
        jb .res_err
        mov ecx, r14d
        dec ecx
        shl ecx, 4
        lea rbp, [rsp + rcx]
        cmp dword [rbp + 0], KSP_VAL_UNKNOWN
        je .step
        xor eax, eax
        cmp qword [rbp + 8], 0
        sete al
        mov dword [rbp + 0], KSP_VAL_BOOL
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], rax
        jmp .step
    .op_known:
        cmp r14d, 1
        jb .res_err
        mov ecx, r14d
        dec ecx
        shl ecx, 4
        lea rbp, [rsp + rcx]
        xor eax, eax
        cmp dword [rbp + 0], KSP_VAL_UNKNOWN
        setne al
        mov dword [rbp + 0], KSP_VAL_BOOL
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], rax
        jmp .step
    .op_cast:
        movzx edx, byte [r12]
        inc r12
        cmp r14d, 1
        jb .res_err
        mov ecx, r14d
        dec ecx
        shl ecx, 4
        lea rbp, [rsp + rcx]
        cmp dword [rbp + 0], KSP_VAL_UNKNOWN
        je .step
        mov rax, qword [rbp + 8]
        cmp edx, KSP_VAL_U8
        jne .c_u16
        and eax, 0xFF
        jmp .c_set
    .c_u16:
        cmp edx, KSP_VAL_U16
        jne .c_u32
        and eax, 0xFFFF
        jmp .c_set
    .c_u32:
        cmp edx, KSP_VAL_U32
        jne .c_bool
        mov eax, eax
        jmp .c_set
    .c_bool:
        cmp edx, KSP_VAL_BOOL
        jne .c_set
        test rax, rax
        setne al
        movzx eax, al
    .c_set:
        mov dword [rbp + 0], edx
        mov dword [rbp + 4], 0
        mov qword [rbp + 8], rax
        jmp .step

    .op_ret:
        cmp r14d, 1
        jne .res_err
        cmp dword [rsp + 0], KSP_VAL_UNKNOWN
        je .res_unk
        cmp qword [rsp + 8], 0
        je .res_false
        mov eax, KSP_RES_TRUE
        jmp .out
    .res_false:
        xor eax, eax                    // KSP_RES_FALSE == 0
        jmp .out
    .res_unk:
        mov eax, KSP_RES_UNKNOWN
        jmp .out
    .res_err:
        mov eax, KSP_RES_ERROR
    .out:
        add rsp, 568
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

elseif_arch aarch64
    // ksp_verify(x0=ksp_ptr, x1=ksp_len) -> x0 (0=OK, -1=err)
    ksp_verify:
        cbz  x0, .bad
        cmp  x1, #KSP_HDR_SIZE
        b.lo .bad
        cmp  x1, #KSP_MAX_BYTES
        b.hi .bad
        ldr  w2, [x0, #0]
        movz w3, #0x534B
        movk w3, #0x3150, lsl #16
        cmp  w2, w3
        b.ne .bad
        ldrb w2, [x0, #4]
        cmp  w2, #KSP_VERSION
        b.ne .bad
        ldrb w2, [x0, #5]
        cmp  w2, #KSP_MAX_STACK
        b.hi .bad
        ldrh w9, [x0, #6]               // code_len
        cbz  w9, .bad
        add  x2, x9, #KSP_HDR_SIZE
        cmp  x2, x1
        b.hi .bad

        mov  w4, #0                     // offset
        mov  w5, #0                     // stack depth
        adr  x11, ksp_op_info
    .lp:
        cmp  w4, w9
        b.hs .bad
        add  x6, x0, #KSP_HDR_SIZE
        ldrb w7, [x6, x4]               // op
        cmp  w7, #KSP_OP_COUNT
        b.hs .bad
        add  w4, w4, #1
        add  x10, x7, x7, lsl #1        // op * 3
        ldrb w8, [x11, x10]             // imm_bytes
        add  w4, w4, w8
        cmp  w4, w9
        b.hi .bad
        add  x12, x11, x10
        ldrb w8, [x12, #1]              // min_in
        cmp  w5, w8
        b.lt .bad
        ldrsb w8, [x12, #2]             // delta
        add  w5, w5, w8
        cmp  w5, #0
        b.lt .bad
        cmp  w5, #KSP_MAX_STACK
        b.gt .bad
        cmp  w7, #0x2C                  // CAST
        b.ne .chk_ret
        sub  w8, w4, #1
        ldrb w8, [x6, x8]
        cmp  w8, #KSP_VAL_BOOL
        b.hi .bad
    .chk_ret:
        cbnz w7, .lp
        cmp  w4, w9
        b.ne .bad
        cmp  w5, #1
        b.ne .bad
        mov  x0, #0
        ret
    .bad:
        mov  x0, #-1
        ret

    // ksp_eval(x0=ksp_ptr, x1=ksp_len, x2=regs_ptr, w3=reg_count, x4=fn_read_mem) -> x0 (KSP_RES_*)
    // Frame (672 bytes):
    //   [sp + 0..79]     : saved x29, x30, x19..x26
    //   [sp + 80..591]   : 32 * 16B stack cells (512 bytes)
    //   [sp + 592]       : mem_tmp (u64)
    //   [sp + 600]       : fault_tmp (u32)
    //   x19 = pc, x20 = end, w21 = sp_idx, x22 = regs_ptr, w23 = reg_count, x24 = fn_read_mem,
    //   w25 = fuel_left, w26 = mem_reads_left
    ksp_eval:
        sub  sp, sp, #672
        stp  x29, x30, [sp, #0]
        stp  x19, x20, [sp, #16]
        stp  x21, x22, [sp, #32]
        stp  x23, x24, [sp, #48]
        stp  x25, x26, [sp, #64]

        ldrh w5, [x0, #6]
        add  x19, x0, #KSP_HDR_SIZE
        add  x20, x19, x5
        mov  w21, #0
        mov  x22, x2
        mov  w23, w3
        mov  x24, x4
        mov  w25, #KSP_MAX_FUEL
        mov  w26, #KSP_MAX_MEM_READS

    .step:
        cmp  x19, x20
        b.hs .res_err
        subs w25, w25, #1
        b.lt .res_err
        ldrb w0, [x19], #1

        cbz  w0, .op_ret
        cmp  w0, #0x01
        b.eq .op_push_u8
        cmp  w0, #0x02
        b.eq .op_push_u32
        cmp  w0, #0x03
        b.eq .op_push_u64
        cmp  w0, #0x04
        b.eq .op_push_i64
        cmp  w0, #0x05
        b.eq .op_push_bool
        cmp  w0, #0x06
        b.eq .op_push_unk
        cmp  w0, #0x07
        b.eq .op_reg
        cmp  w0, #0x0B
        b.ls .op_mem
        cmp  w0, #0x0C
        b.eq .op_dup
        cmp  w0, #0x0D
        b.eq .op_drop
        cmp  w0, #0x0E
        b.eq .op_swap
        cmp  w0, #0x0F
        b.eq .op_over
        cmp  w0, #0x17
        b.eq .op_neg
        cmp  w0, #0x2A
        b.eq .op_lnot
        cmp  w0, #0x2B
        b.eq .op_known
        cmp  w0, #0x2C
        b.eq .op_cast

        // Binary op
        cmp  w21, #2
        b.lo .res_err
        sub  w21, w21, #1
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4        // &b
        sub  x7, x6, #16                // &a
        ldr  w8, [x7, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.eq .step
        ldr  w8, [x6, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.ne .bin_known
        mov  w8, #KSP_VAL_UNKNOWN
        str  w8, [x7, #0]
        ldr  w8, [x6, #4]
        str  w8, [x7, #4]
        str  xzr, [x7, #8]
        b    .step

    .bin_known:
        ldr  x8, [x7, #8]               // a
        ldr  x9, [x6, #8]               // b
        cmp  w0, #0x10
        b.eq .b_add
        cmp  w0, #0x11
        b.eq .b_sub
        cmp  w0, #0x12
        b.eq .b_mul
        cmp  w0, #0x13
        b.eq .b_udiv
        cmp  w0, #0x14
        b.eq .b_sdiv
        cmp  w0, #0x15
        b.eq .b_umod
        cmp  w0, #0x16
        b.eq .b_smod
        cmp  w0, #0x18
        b.eq .b_and
        cmp  w0, #0x19
        b.eq .b_or
        cmp  w0, #0x1A
        b.eq .b_xor
        cmp  w0, #0x1B
        b.eq .b_shl
        cmp  w0, #0x1C
        b.eq .b_shr
        cmp  w0, #0x1D
        b.eq .b_sar
        cmp  w0, #0x28
        b.eq .b_land
        cmp  w0, #0x29
        b.eq .b_lor
        cmp  w0, #0x1E
        b.eq .c_eq
        cmp  w0, #0x1F
        b.eq .c_ne
        cmp  w0, #0x20
        b.eq .c_ult
        cmp  w0, #0x21
        b.eq .c_ule
        cmp  w0, #0x22
        b.eq .c_ugt
        cmp  w0, #0x23
        b.eq .c_uge
        cmp  w0, #0x24
        b.eq .c_slt
        cmp  w0, #0x25
        b.eq .c_sle
        cmp  w0, #0x26
        b.eq .c_sgt
        cmp  w0, #0x27
        b.eq .c_sge
        b    .res_err

    .c_eq:  cmp x8, x9
            cset x10, eq
            b   .store_bool
    .c_ne:  cmp x8, x9
            cset x10, ne
            b   .store_bool
    .c_ult: cmp x8, x9
            cset x10, lo
            b   .store_bool
    .c_ule: cmp x8, x9
            cset x10, ls
            b   .store_bool
    .c_ugt: cmp x8, x9
            cset x10, hi
            b   .store_bool
    .c_uge: cmp x8, x9
            cset x10, hs
            b   .store_bool
    .c_slt: cmp x8, x9
            cset x10, lt
            b   .store_bool
    .c_sle: cmp x8, x9
            cset x10, le
            b   .store_bool
    .c_sgt: cmp x8, x9
            cset x10, gt
            b   .store_bool
    .c_sge: cmp x8, x9
            cset x10, ge
            b   .store_bool
    .b_land:
        mov  x10, #0
        cbz  x8, .store_bool
        cmp  x9, #0
        cset x10, ne
        b    .store_bool
    .b_lor:
        orr  x8, x8, x9
        cmp  x8, #0
        cset x10, ne
    .store_bool:
        mov  w11, #KSP_VAL_BOOL
        str  w11, [x7, #0]
        str  wzr, [x7, #4]
        str  x10, [x7, #8]
        b    .step

    .b_add: add x8, x8, x9
            b   .store_u64
    .b_sub: sub x8, x8, x9
            b   .store_u64
    .b_mul: mul x8, x8, x9
            b   .store_u64
    .b_udiv:
        cbz  x9, .res_err
        udiv x8, x8, x9
        b    .store_u64
    .b_umod:
        cbz  x9, .res_err
        udiv x10, x8, x9
        msub x8, x10, x9, x8
        b    .store_u64
    .b_sdiv:
        cbz  x9, .res_err
        sdiv x8, x8, x9
        b    .store_i64
    .b_smod:
        cbz  x9, .res_err
        sdiv x10, x8, x9
        msub x8, x10, x9, x8
    .store_i64:
        mov  w11, #KSP_VAL_I64
        str  w11, [x7, #0]
        str  wzr, [x7, #4]
        str  x8,  [x7, #8]
        b    .step
    .b_and: and x8, x8, x9
            b   .store_u64
    .b_or:  orr x8, x8, x9
            b   .store_u64
    .b_xor: eor x8, x8, x9
            b   .store_u64
    .b_shl: and x9, x9, #63
            lsl x8, x8, x9
            b   .store_u64
    .b_shr: and x9, x9, #63
            lsr x8, x8, x9
            b   .store_u64
    .b_sar: and x9, x9, #63
            asr x8, x8, x9
            b   .store_i64
    .store_u64:
        mov  w11, #KSP_VAL_U64
        str  w11, [x7, #0]
        str  wzr, [x7, #4]
        str  x8,  [x7, #8]
        b    .step

    // Push helpers
    .op_push_u8:
        ldrb w8, [x19], #1
        mov  w9, #KSP_VAL_U8
        b    .push_val
    .op_push_u32:
        ldr  w8, [x19], #4
        mov  w9, #KSP_VAL_U32
        b    .push_val
    .op_push_u64:
        ldr  x8, [x19], #8
        mov  w9, #KSP_VAL_U64
        b    .push_val
    .op_push_i64:
        ldr  x8, [x19], #8
        mov  w9, #KSP_VAL_I64
        b    .push_val
    .op_push_bool:
        ldrb w8, [x19], #1
        cmp  w8, #0
        cset x8, ne
        mov  w9, #KSP_VAL_BOOL
        b    .push_val
    .op_push_unk:
        ldrb w10, [x19], #1
        cmp  w21, #KSP_MAX_STACK
        b.hs .res_err
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4
        mov  w9, #KSP_VAL_UNKNOWN
        str  w9,  [x6, #0]
        str  w10, [x6, #4]
        str  xzr, [x6, #8]
        add  w21, w21, #1
        b    .step
    .op_reg:
        ldrh w8, [x19], #2
        cmp  w8, w23
        b.hs .reg_unk
        ldr  x8, [x22, x8, lsl #3]
        mov  w9, #KSP_VAL_U64
        b    .push_val
    .reg_unk:
        cmp  w21, #KSP_MAX_STACK
        b.hs .res_err
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4
        mov  w9, #KSP_VAL_UNKNOWN
        mov  w10, #2
        str  w9,  [x6, #0]
        str  w10, [x6, #4]
        str  xzr, [x6, #8]
        add  w21, w21, #1
        b    .step
    .push_val:
        cmp  w21, #KSP_MAX_STACK
        b.hs .res_err
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4
        str  w9,  [x6, #0]
        str  wzr, [x6, #4]
        str  x8,  [x6, #8]
        add  w21, w21, #1
        b    .step

    // Memory read (w0 = 0x08..0x0B)
    .op_mem:
        cmp  w21, #1
        b.lo .res_err
        sub  w5, w21, #1
        add  x6, sp, #80
        add  x7, x6, x5, lsl #4
        ldr  w8, [x7, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.eq .step
        subs w26, w26, #1
        b.lt .res_err
        cbz  x24, .mem_unk
        sub  w8, w0, #0x08
        mov  w9, #1
        lsl  w9, w9, w8                 // len = 1,2,4,8
        str  xzr, [sp, #592]
        str  wzr, [sp, #600]
        // Save x7 & w9 across blr x24 (not callee-saved)
        str  x7,  [sp, #608]
        str  w9,  [sp, #616]
        ldr  x0,  [x7, #8]              // addr
        add  x1,  sp, #592              // dst
        mov  w2,  w9                    // len
        add  x3,  sp, #600              // out_fault
        blr  x24                        // advise:contract cb_read_mem
        ldr  x7,  [sp, #608]
        ldr  w9,  [sp, #616]
        ldr  w10, [sp, #600]
        cbnz w10, .mem_unk
        cmp  w0, w9
        b.ne .mem_unk
        ldr  x8, [sp, #592]
        mov  w11, #KSP_VAL_U64
        str  w11, [x7, #0]
        str  wzr, [x7, #4]
        str  x8,  [x7, #8]
        b    .step
    .mem_unk:
        mov  w11, #KSP_VAL_UNKNOWN
        mov  w10, #1
        str  w11, [x7, #0]
        str  w10, [x7, #4]
        str  xzr, [x7, #8]
        b    .step

    // Stack ops
    .op_dup:
        cmp  w21, #1
        b.lo .res_err
        cmp  w21, #KSP_MAX_STACK
        b.hs .res_err
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4
        ldp  x8, x9, [x6, #-16]
        stp  x8, x9, [x6, #0]
        add  w21, w21, #1
        b    .step
    .op_drop:
        cmp  w21, #1
        b.lo .res_err
        sub  w21, w21, #1
        b    .step
    .op_swap:
        cmp  w21, #2
        b.lo .res_err
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4
        ldp  x8, x9,   [x6, #-32]
        ldp  x10, x11, [x6, #-16]
        stp  x10, x11, [x6, #-32]
        stp  x8, x9,   [x6, #-16]
        b    .step
    .op_over:
        cmp  w21, #2
        b.lo .res_err
        cmp  w21, #KSP_MAX_STACK
        b.hs .res_err
        add  x5, sp, #80
        add  x6, x5, x21, lsl #4
        ldp  x8, x9, [x6, #-32]
        stp  x8, x9, [x6, #0]
        add  w21, w21, #1
        b    .step

    // Unary ops
    .op_neg:
        cmp  w21, #1
        b.lo .res_err
        sub  w5, w21, #1
        add  x6, sp, #80
        add  x7, x6, x5, lsl #4
        ldr  w8, [x7, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.eq .step
        ldr  x8, [x7, #8]
        neg  x8, x8
        mov  w9, #KSP_VAL_I64
        str  w9, [x7, #0]
        str  x8, [x7, #8]
        b    .step
    .op_lnot:
        cmp  w21, #1
        b.lo .res_err
        sub  w5, w21, #1
        add  x6, sp, #80
        add  x7, x6, x5, lsl #4
        ldr  w8, [x7, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.eq .step
        ldr  x8, [x7, #8]
        cmp  x8, #0
        cset x8, eq
        mov  w9, #KSP_VAL_BOOL
        str  w9,  [x7, #0]
        str  wzr, [x7, #4]
        str  x8,  [x7, #8]
        b    .step
    .op_known:
        cmp  w21, #1
        b.lo .res_err
        sub  w5, w21, #1
        add  x6, sp, #80
        add  x7, x6, x5, lsl #4
        ldr  w8, [x7, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        cset x8, ne
        mov  w9, #KSP_VAL_BOOL
        str  w9,  [x7, #0]
        str  wzr, [x7, #4]
        str  x8,  [x7, #8]
        b    .step
    .op_cast:
        ldrb w9, [x19], #1
        cmp  w21, #1
        b.lo .res_err
        sub  w5, w21, #1
        add  x6, sp, #80
        add  x7, x6, x5, lsl #4
        ldr  w8, [x7, #0]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.eq .step
        ldr  x8, [x7, #8]
        cmp  w9, #KSP_VAL_U8
        b.ne .c_u16
        and  x8, x8, #0xFF
        b    .c_set
    .c_u16:
        cmp  w9, #KSP_VAL_U16
        b.ne .c_u32
        and  x8, x8, #0xFFFF
        b    .c_set
    .c_u32:
        cmp  w9, #KSP_VAL_U32
        b.ne .c_bool
        mov  w8, w8
        b    .c_set
    .c_bool:
        cmp  w9, #KSP_VAL_BOOL
        b.ne .c_set
        cmp  x8, #0
        cset x8, ne
    .c_set:
        str  w9,  [x7, #0]
        str  wzr, [x7, #4]
        str  x8,  [x7, #8]
        b    .step

    .op_ret:
        cmp  w21, #1
        b.ne .res_err
        ldr  w8, [sp, #80]
        cmp  w8, #KSP_VAL_UNKNOWN
        b.eq .res_unk
        ldr  x8, [sp, #88]
        cbz  x8, .res_false
        mov  x0, #KSP_RES_TRUE
        b    .out
    .res_false:
        mov  x0, #KSP_RES_FALSE
        b    .out
    .res_unk:
        mov  x0, #KSP_RES_UNKNOWN
        b    .out
    .res_err:
        mov  x0, #KSP_RES_ERROR
    .out:
        ldp  x25, x26, [sp, #64]
        ldp  x23, x24, [sp, #48]
        ldp  x21, x22, [sp, #32]
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp, #0]
        add  sp, sp, #672
        ret
end
end
