// tests/defogger/fixtures/a64dec/harness.asm — Native x86-64 freestanding ELF test & benchmark driver
// Usage:
//   harness unit
//   harness stream <input.bin> [base_hex]
//   harness bench <input.bin> <iters>

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "tools/defogger/arch/a64/types.asm" as t
import "tools/defogger/arch/a64/tables.asm" as tbl
import "tools/defogger/arch/a64/decode.asm" as a64d
import "tools/defogger/arch/a64/format.asm" as a64f

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv

    cmp r12, 2
    jb .usage_err

    mov rsi, qword [r13 + 8]        // argv[1]
    movzx eax, byte [rsi]
    cmp al, 'u'
    je .run_unit

    cmp r12, 3
    jb .usage_err

    mov bl, al                      // 's' = stream, 'b' = bench

    // openat(AT_FDCWD, argv[2], O_RDONLY, 0)
    mov eax, sys.SYS_OPENAT
    mov edi, sys.AT_FDCWD
    mov rsi, qword [r13 + 16]
    xor edx, edx
    xor r10d, r10d
    syscall
    test rax, rax
    js .io_err
    mov r14, rax                    // fd

    // size = lseek(fd, 0, SEEK_END)
    mov eax, sys.SYS_LSEEK
    mov rdi, r14
    xor esi, esi
    mov edx, sys.SEEK_END
    syscall
    test rax, rax
    js .io_err
    mov r15, rax                    // file_size

    test r15, r15
    jz .exit_ok

    // ptr = mmap(0, file_size, PROT_READ, MAP_PRIVATE, fd, 0)
    mov eax, sys.SYS_MMAP
    xor edi, edi
    mov rsi, r15
    mov edx, sys.PROT_READ
    mov r10d, sys.MAP_PRIVATE
    mov r8, r14
    xor r9d, r9d
    syscall
    cmp rax, -4096
    ja .io_err
    mov rbp, rax                    // data_ptr

    cmp bl, 'b'
    je .run_bench

    // Optional base address (hex) in argv[3]
    xor r14d, r14d                  // base_addr = 0
    cmp r12, 4
    jb .stream_go
    mov rsi, qword [r13 + 24]
    call parse_hex
    mov r14, rax

.stream_go:
    xor r12d, r12d                  // offset = 0
    mov qword [rel out_len], 0
.ds_lp:
    lea rax, [r12 + 4]
    cmp rax, r15
    ja .ds_done

    lea rdi, [rel g_ctx]
    lea rax, [rbp + r12]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov rax, r15
    sub rax, r12
    mov qword [rdi + t.A64DecodeCtx.avail], rax
    lea rax, [r14 + r12]
    mov qword [rdi + t.A64DecodeCtx.address], rax
    mov qword [rdi + t.A64DecodeCtx.features], 0

    lea rsi, [rel g_insn]
    call a64d.a64_decode
    mov r13d, eax                   // status

    // Emit address (hex)
    lea rax, [r14 + r12]
    call out_hex
    mov al, 9
    call out_ch

    // Status
    mov eax, r13d
    call out_dec
    mov al, 9
    call out_ch

    // Raw 32-bit word (8 hex digits)
    mov eax, dword [rbp + r12]
    call out_hex32
    mov al, 9
    call out_ch

    // CF class
    lea rsi, [rel g_insn]
    movzx eax, byte [rsi + t.A64Insn.cf_class]
    call out_dec
    mov al, 9
    call out_ch

    // Format text
    lea rdi, [rel g_insn]
    xor esi, esi
    lea rdx, [rel g_txt]
    mov ecx, 160
    call a64f.a64_format
    lea rsi, [rel g_txt]
    call out_cstr
    mov al, 10
    call out_ch

    add r12, 4
    jmp .ds_lp

.ds_done:
    call out_flush
    jmp .exit_ok

    // =========================================================================
    // Benchmark mode: harness bench <input.bin> <iters>
    // =========================================================================
.run_bench:
    mov r14d, 100
    cmp r12, 4
    jb .bench_go
    mov rsi, qword [r13 + 24]
    call parse_dec
    test rax, rax
    jz .bench_go
    mov r14, rax                    // iters
.bench_go:
    // clock_gettime(CLOCK_MONOTONIC=1, &ts0)
    mov eax, 228
    mov edi, 1
    lea rsi, [rel g_ts0]
    syscall

    xor r12d, r12d                  // total_insns = 0
    mov r13, r14                    // iter countdown
.b_iter:
    xor ebx, ebx                    // offset = 0
.b_word:
    lea rax, [rbx + 4]
    cmp rax, r15
    ja .b_next_iter
    lea rdi, [rel g_ctx]
    lea rax, [rbp + rbx]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    mov qword [rdi + t.A64DecodeCtx.address], rbx
    mov qword [rdi + t.A64DecodeCtx.features], 0
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    add r12, 1
    add rbx, 4
    jmp .b_word
.b_next_iter:
    sub r13, 1
    jnz .b_iter

    // clock_gettime(CLOCK_MONOTONIC=1, &ts1)
    mov eax, 228
    mov edi, 1
    lea rsi, [rel g_ts1]
    syscall

    // elapsed_ns = (ts1.sec - ts0.sec)*1e9 + (ts1.nsec - ts0.nsec)
    mov rax, qword [rel g_ts1]
    sub rax, qword [rel g_ts0]
    imul rax, rax, 1000000000
    add rax, qword [rel g_ts1 + 8]
    sub rax, qword [rel g_ts0 + 8]
    test rax, rax
    jnz .b_nz
    mov eax, 1
.b_nz:
    mov r13, rax                    // ns

    mov qword [rel out_len], 0
    lea rsi, [rel s_bench_insns]
    call out_cstr
    mov rax, r12
    call out_dec
    lea rsi, [rel s_bench_ns]
    call out_cstr
    mov rax, r13
    call out_dec
    mov al, 10
    call out_ch
    call out_flush
    jmp .exit_ok

    // =========================================================================
    // Structured Unit Tests: verify status, CF, target, mem_size/rw/attr, feature, operands
    // =========================================================================
.run_unit:
    // 1. BAD_CTX: null ctx
    xor edi, edi
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    cmp eax, t.A64_ERR_BAD_CTX
    jne .unit_fail

    // 2. TRUNCATED: avail == 3
    lea rdi, [rel g_ctx]
    lea rax, [rel u_nop]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 3
    mov qword [rdi + t.A64DecodeCtx.address], 0x1000
    mov qword [rdi + t.A64DecodeCtx.features], 0
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    cmp eax, t.A64_ERR_TRUNCATED
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.length], 0
    jne .unit_fail

    // 3. RESERVED vs UNKNOWN: 0x00010000 -> RESERVED, 0x02000000 -> UNKNOWN
    lea rdi, [rel g_ctx]
    lea rax, [rel u_res]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    cmp eax, t.A64_ERR_RESERVED
    jne .unit_fail

    lea rdi, [rel g_ctx]
    lea rax, [rel u_unk]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    cmp eax, t.A64_ERR_UNKNOWN
    jne .unit_fail

    // 4. UDF #0x1234 -> OK, CF_UDF, imm=0x1234
    lea rdi, [rel g_ctx]
    lea rax, [rel u_udf]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    test eax, eax
    jnz .unit_fail
    cmp byte [rel g_insn + t.A64Insn.cf_class], t.CF_UDF
    jne .unit_fail
    cmp qword [rel g_insn + t.A64Insn.operands + t.A64Operand.imm], 0x1234
    jne .unit_fail

    // 5. BL +0x100 from 0x401000 -> CF_BL, branch_target == 0x401100
    lea rdi, [rel g_ctx]
    lea rax, [rel u_bl]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    mov qword [rdi + t.A64DecodeCtx.address], 0x401000
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    test eax, eax
    jnz .unit_fail
    cmp byte [rel g_insn + t.A64Insn.cf_class], t.CF_BL
    jne .unit_fail
    cmp qword [rel g_insn + t.A64Insn.branch_target], 0x401100
    jne .unit_fail

    // 6. STP x29, x30, [sp, #-0x10]! -> mem_size=16, ACC_WRITE, MA_PAIR, MEM_PRE
    lea rdi, [rel g_ctx]
    lea rax, [rel u_stp]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    test eax, eax
    jnz .unit_fail
    cmp byte [rel g_insn + t.A64Insn.mem_size], 16
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.mem_rw], t.ACC_WRITE
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.mem_attr], t.MA_PAIR
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.operands + 64 + t.A64Operand.mem_mode], t.MEM_PRE
    jne .unit_fail

    // 7. LDADDAL x1, x2, [x3] -> FEAT_LSE, mem_size=8, ACC_RW, MA_ATOMIC|MA_ACQ|MA_REL
    lea rdi, [rel g_ctx]
    lea rax, [rel u_ldaddal]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    test eax, eax
    jnz .unit_fail
    cmp qword [rel g_insn + t.A64Insn.feature], t.FEAT_LSE
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.mem_size], 8
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.mem_rw], t.ACC_RW
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.mem_attr], t.MA_ATOMIC | t.MA_ACQ | t.MA_REL
    jne .unit_fail

    // 8. MRS x0, tpidr_el0 -> OP_SYSREG
    lea rdi, [rel g_ctx]
    lea rax, [rel u_mrs]
    mov qword [rdi + t.A64DecodeCtx.bytes], rax
    mov qword [rdi + t.A64DecodeCtx.avail], 4
    lea rsi, [rel g_insn]
    call a64d.a64_decode
    test eax, eax
    jnz .unit_fail
    cmp word [rel g_insn + t.A64Insn.mnemonic], tbl.MN_MRS
    jne .unit_fail
    cmp byte [rel g_insn + t.A64Insn.operands + 32 + t.A64Operand.kind], t.OP_SYSREG
    jne .unit_fail

    // All passed
    mov eax, sys.SYS_WRITE
    mov edi, 1
    lea rsi, [rel s_unit_pass]
    mov edx, 10
    syscall
    jmp .exit_ok

.unit_fail:
    mov eax, sys.SYS_WRITE
    mov edi, 1
    lea rsi, [rel s_unit_fail]
    mov edx, 10
    syscall
    mov edi, 1
    jmp .do_exit

.usage_err:
    mov edi, 2
    jmp .do_exit
.io_err:
    mov edi, 3
    jmp .do_exit
.exit_ok:
    xor edi, edi
.do_exit:
    mov eax, sys.SYS_EXIT
    syscall

// ---- Helper routines ----
parse_hex:
    xor eax, eax
    cmp byte [rsi], '0'
    jne .ph_lp
    cmp byte [rsi + 1], 'x'
    jne .ph_lp
    add rsi, 2
.ph_lp:
    movzx ecx, byte [rsi]
    test cl, cl
    jz .ph_done
    shl rax, 4
    cmp cl, '9'
    jbe .ph_dig
    or cl, 0x20
    sub cl, 'a' - 10
    jmp .ph_add
.ph_dig:
    sub cl, '0'
.ph_add:
    movzx ecx, cl
    or rax, rcx
    add rsi, 1
    jmp .ph_lp
.ph_done:
    ret

parse_dec:
    xor eax, eax
.pd_lp:
    movzx ecx, byte [rsi]
    cmp cl, '0'
    jb .pd_done
    cmp cl, '9'
    ja .pd_done
    imul rax, rax, 10
    sub cl, '0'
    movzx ecx, cl
    add rax, rcx
    add rsi, 1
    jmp .pd_lp
.pd_done:
    ret

out_flush:
    mov rdx, qword [rel out_len]
    test rdx, rdx
    jz .of_done
    mov eax, sys.SYS_WRITE
    mov edi, 1
    lea rsi, [rel out_buf]
    syscall
    mov qword [rel out_len], 0
.of_done:
    ret

out_ch:
    mov rcx, qword [rel out_len]
    cmp rcx, 65500
    jb .oc_put
    push rax
    call out_flush
    pop rax
    xor ecx, ecx
.oc_put:
    lea rdx, [rel out_buf]
    mov byte [rdx + rcx], al
    add rcx, 1
    mov qword [rel out_len], rcx
    ret

out_cstr:
    push rbx
    mov rbx, rsi
.ocs_lp:
    movzx eax, byte [rbx]
    test al, al
    jz .ocs_done
    call out_ch
    add rbx, 1
    jmp .ocs_lp
.ocs_done:
    pop rbx
    ret

out_hex:
    push rbx
    sub rsp, 24
    lea r8, [rel h_hex]
    xor ecx, ecx
    test rax, rax
    jnz .oh_lp
    mov byte [rsp], '0'
    mov ecx, 1
    jmp .oh_out
.oh_lp:
    test rax, rax
    jz .oh_out
    mov rdx, rax
    and edx, 15
    movzx edx, byte [r8 + rdx]
    mov byte [rsp + rcx], dl
    add ecx, 1
    shr rax, 4
    jmp .oh_lp
.oh_out:
    mov ebx, ecx
.oh_olp:
    sub ebx, 1
    js .oh_done
    movzx eax, byte [rsp + rbx]
    call out_ch
    jmp .oh_olp
.oh_done:
    add rsp, 24
    pop rbx
    ret

out_hex32:
    push rbx
    push r12
    mov ebx, eax
    mov r12d, 28
.oh32_lp:
    mov eax, ebx
    mov ecx, r12d
    shr eax, cl
    and eax, 15
    lea r8, [rel h_hex]
    movzx eax, byte [r8 + rax]
    call out_ch
    sub r12d, 4
    jns .oh32_lp
    pop r12
    pop rbx
    ret

out_dec:
    push rbx
    sub rsp, 24
    xor ecx, ecx
    test rax, rax
    jnz .od_lp
    mov byte [rsp], '0'
    mov ecx, 1
    jmp .od_out
.od_lp:
    test rax, rax
    jz .od_out
    xor edx, edx
    mov r8d, 10
    div r8
    add dl, '0'
    mov byte [rsp + rcx], dl
    add ecx, 1
    jmp .od_lp
.od_out:
    mov ebx, ecx
.od_olp:
    sub ebx, 1
    js .od_done
    movzx eax, byte [rsp + rbx]
    call out_ch
    jmp .od_olp
.od_done:
    add rsp, 24
    pop rbx
    ret

emit a64d.text
emit a64f.text
emit a64f.rodata
emit tbl.rodata

h_hex:         byte "0123456789abcdef"
s_unit_pass:   byte "UNIT_PASS", 10
s_unit_fail:   byte "UNIT_FAIL", 10
s_bench_insns: byte "BENCH insns=", 0
s_bench_ns:    byte " ns=", 0

align 4
u_nop:     dword 0xD503201F
u_res:     dword 0x00010000
u_unk:     dword 0x02000000
u_udf:     dword 0x00001234
u_bl:      dword 0x94000040         // bl +0x100
u_stp:     dword 0xA9BF7BFD         // stp x29, x30, [sp, #-0x10]!
u_ldaddal: dword 0xF8E10062         // ldaddal x1, x2, [x3]
u_mrs:     dword 0xD53BD040         // mrs x0, tpidr_el0

align 0x1000
text_end:

region bss, nobits
g_ctx:   reserve u8[32]
g_insn:  reserve u8[256]
g_txt:   reserve u8[160]
g_ts0:   reserve u8[16]
g_ts1:   reserve u8[16]
out_len: reserve u64
out_buf: reserve u8[65536]
end

rw_start:
file_end:
emit bss
mem_end:
