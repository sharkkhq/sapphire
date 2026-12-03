// tests/defogger/fixtures/x86dec/harness.asm — Native x86-64 freestanding ELF test & benchmark driver
// Usage:
//   harness unit
//   harness <16|32|64> <input.bin>
//   harness <16|32|64> <input.bin> bench <iters>

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "tools/defogger/arch/x86/types.asm" as t
import "tools/defogger/arch/x86/tables.asm" as tbl
import "tools/defogger/arch/x86/decode.asm" as x86d
import "tools/defogger/arch/x86/format.asm" as x86f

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

    // Parse mode: "16", "32", or "64"
    movzx ecx, byte [rsi + 1]
    cmp al, '6'
    jne .chk_m32
    cmp cl, '4'
    jne .usage_err
    mov ebp, 64
    jmp .open_file
.chk_m32:
    cmp al, '3'
    jne .chk_m16
    cmp cl, '2'
    jne .usage_err
    mov ebp, 32
    jmp .open_file
.chk_m16:
    cmp al, '1'
    jne .usage_err
    cmp cl, '6'
    jne .usage_err
    mov ebp, 16

.open_file:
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
    mov rbx, rax                    // data_ptr

    // Check if argv[3] == "bench"
    cmp r12, 5
    jb .decode_stream
    mov rsi, qword [r13 + 24]
    cmp byte [rsi], 'b'
    je .run_bench

    // =========================================================================
    // Stream Decode Mode: emit "<hex_addr>\t<len>\t<hex_bytes>\t<cf>\t<text>\n"
    // =========================================================================
.decode_stream:
    xor r12d, r12d                  // offset = 0
    mov qword [rel out_len], 0
.ds_lp:
    cmp r12, r15
    jae .ds_done

    lea rdi, [rel g_ctx]
    lea rax, [rbx + r12]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov rax, r15
    sub rax, r12
    mov qword [rdi + t.X86DecodeCtx.avail], rax
    mov qword [rdi + t.X86DecodeCtx.address], r12
    mov byte [rdi + t.X86DecodeCtx.mode], bpl
    mov byte [rdi + t.X86DecodeCtx.flags], 0

    lea rsi, [rel g_insn]
    call x86d.x86_decode
    mov r13d, eax                   // status

    // Emit address (hex)
    mov rax, r12
    call out_hex
    mov al, 9                       // '\t'
    call out_ch

    // Length & bytes
    test r13d, r13d
    jnz .ds_err_line

    lea rsi, [rel g_insn]
    movzx eax, byte [rsi + t.X86Insn.length]
    mov r14, rax                    // insn_len (reuse r14)
    call out_dec
    mov al, 9
    call out_ch

    // Emit hex bytes
    lea r9, [rbx + r12]
    xor r8d, r8d
.ds_hex_lp:
    cmp r8, r14
    jae .ds_hex_done
    movzx eax, byte [r9 + r8]
    push r8
    push r9
    call out_byte_hex
    pop r9
    pop r8
    add r8, 1
    jmp .ds_hex_lp
.ds_hex_done:
    mov al, 9
    call out_ch

    // Emit CF class name
    lea rsi, [rel g_insn]
    movzx eax, byte [rsi + t.X86Insn.cf_class]
    cmp eax, 9
    jbe .ds_cf_ok
    xor eax, eax
.ds_cf_ok:
    shl eax, 3
    lea rdx, [rel tbl_cf_names]
    lea rsi, [rdx + rax]
    call out_cstr
    mov al, 9
    call out_ch

    // Format text
    lea rdi, [rel g_insn]
    xor esi, esi
    lea rdx, [rel g_txt]
    mov ecx, 128
    call x86f.x86_format
    lea rsi, [rel g_txt]
    call out_cstr
    mov al, 10                      // '\n'
    call out_ch

    add r12, r14
    jmp .ds_lp

.ds_err_line:
    xor eax, eax
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rbx + r12]
    call out_byte_hex
    mov al, 9
    call out_ch
    lea rsi, [rel s_err_pfx]
    call out_cstr
    mov eax, r13d
    call out_dec
    mov al, 9
    call out_ch
    lea rdi, [rel g_insn]
    xor esi, esi
    lea rdx, [rel g_txt]
    mov ecx, 128
    call x86f.x86_format
    lea rsi, [rel g_txt]
    call out_cstr
    mov al, 10
    call out_ch
    add r12, 1
    jmp .ds_lp

.ds_done:
    call out_flush
    jmp .exit_ok

    // =========================================================================
    // Benchmark Mode: harness <mode> <file> bench <iters>
    // =========================================================================
.run_bench:
    // Parse decimal iters from argv[4]
    mov rsi, qword [r13 + 32]
    xor eax, eax
.pb_lp:
    movzx ecx, byte [rsi]
    sub cl, '0'
    cmp cl, 9
    ja .pb_done
    imul rax, rax, 10
    movzx ecx, cl
    add rax, rcx
    add rsi, 1
    jmp .pb_lp
.pb_done:
    test rax, rax
    jnz .pb_ok
    mov eax, 1
.pb_ok:
    mov qword [rel b_iters], rax

    // t0 = clock_gettime(CLOCK_MONOTONIC)
    mov eax, sys.SYS_CLOCK_GETTIME
    mov edi, sys.CLOCK_MONOTONIC
    lea rsi, [rel b_ts0]
    syscall

    xor r13d, r13d                  // total_insns
    mov r14, qword [rel b_iters]
.b_iter_lp:
    xor r12d, r12d                  // offset = 0
.b_off_lp:
    cmp r12, r15
    jae .b_iter_next
    lea rdi, [rel g_ctx]
    lea rax, [rbx + r12]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov rax, r15
    sub rax, r12
    mov qword [rdi + t.X86DecodeCtx.avail], rax
    mov qword [rdi + t.X86DecodeCtx.address], r12
    mov byte [rdi + t.X86DecodeCtx.mode], bpl
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .b_adv1
    lea rsi, [rel g_insn]
    movzx eax, byte [rsi + t.X86Insn.length]
    add r12, rax
    add r13, 1
    jmp .b_off_lp
.b_adv1:
    add r12, 1
    jmp .b_off_lp
.b_iter_next:
    sub r14, 1
    jnz .b_iter_lp

    // t1 = clock_gettime(CLOCK_MONOTONIC)
    mov eax, sys.SYS_CLOCK_GETTIME
    mov edi, sys.CLOCK_MONOTONIC
    lea rsi, [rel b_ts1]
    syscall

    // elapsed_ns = (ts1.sec - ts0.sec) * 1e9 + (ts1.nsec - ts0.nsec)
    mov rax, qword [rel b_ts1]
    sub rax, qword [rel b_ts0]
    imul rax, rax, 1000000000
    add rax, qword [rel b_ts1 + 8]
    sub rax, qword [rel b_ts0 + 8]
    mov r14, rax                    // ns

    mov qword [rel out_len], 0
    lea rsi, [rel s_bench1]
    call out_cstr
    mov rax, r13
    call out_dec
    lea rsi, [rel s_bench2]
    call out_cstr
    mov rax, r15
    mov rcx, qword [rel b_iters]
    mul rcx
    call out_dec
    lea rsi, [rel s_bench3]
    call out_cstr
    mov rax, r14
    call out_dec
    mov al, 10
    call out_ch
    call out_flush
    jmp .exit_ok

    // =========================================================================
    // Unit Tests: structured fields, RIP-relative, branch targets, errors
    // =========================================================================
.run_unit:
    // Test 1: RIP-relative LEA: 48 8d 05 10 00 00 00 at 0x1000 -> lea rax, [rip + 0x10], rip_target = 0x1017
    lea rdi, [rel g_ctx]
    lea rax, [rel u_rip_lea]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 7
    mov qword [rdi + t.X86DecodeCtx.address], 0x1000
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail1
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.length], 7
    jne .u_fail1
    cmp byte [rsi + t.X86Insn.op_count], 2
    jne .u_fail1
    cmp qword [rsi + t.X86Insn.operands + 32 + t.X86Operand.rip_target], 0x1017
    jne .u_fail1

    // Test 2: Direct CALL rel32: e8 00 01 00 00 at 0x2000 -> cf=CF_CALL, target=0x2105
    lea rdi, [rel g_ctx]
    lea rax, [rel u_call_rel]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 5
    mov qword [rdi + t.X86DecodeCtx.address], 0x2000
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail2
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.cf_class], t.CF_CALL
    jne .u_fail2
    cmp qword [rsi + t.X86Insn.branch_target], 0x2105
    jne .u_fail2

    // Test 3: Truncated instruction (only 3 bytes of 7-byte LEA) -> X86_ERR_TRUNCATED
    lea rdi, [rel g_ctx]
    lea rax, [rel u_rip_lea]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 3
    mov qword [rdi + t.X86DecodeCtx.address], 0x1000
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    cmp eax, t.X86_ERR_TRUNCATED
    jne .u_fail3

    // Test 4: >15 byte instruction (16 x 0x66 prefix) -> X86_ERR_INVALID
    lea rdi, [rel g_ctx]
    lea rax, [rel u_over15]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 16
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    cmp eax, t.X86_ERR_INVALID
    jne .u_fail4

    // Test 5: Unknown/illegal in 64-bit mode (0x06 = push es) -> X86_ERR_UNKNOWN
    lea rdi, [rel g_ctx]
    lea rax, [rel u_push_es]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 1
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    cmp eax, t.X86_ERR_UNKNOWN
    jne .u_fail5

    // Test 6: Same 0x06 in 16-bit mode -> OK, len=1!
    lea rdi, [rel g_ctx]
    mov byte [rdi + t.X86DecodeCtx.mode], 16
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail6
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.length], 1
    jne .u_fail6

    // Test 7: Bad context (mode=24) -> X86_ERR_BAD_CTX
    lea rdi, [rel g_ctx]
    mov byte [rdi + t.X86DecodeCtx.mode], 24
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    cmp eax, t.X86_ERR_BAD_CTX
    jne .u_fail7

    // Test 8: FMA3 vfmadd231ps ymm0, ymm1, ymm2 -> c4 e2 75 b8 c2 (5B, FEAT_FMA3, 3 ops)
    lea rdi, [rel g_ctx]
    lea rax, [rel u_fma3]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 5
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail8
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.length], 5
    jne .u_fail8
    cmp byte [rsi + t.X86Insn.op_count], 3
    jne .u_fail8
    test dword [rsi + t.X86Insn.feature], t.FEAT_FMA3
    jz .u_fail8

    // Test 9: EVEX vaddps zmm0{k1}{z}, zmm1, zmm2 -> 62 f1 74 c9 58 c2 (6B, FEAT_AVX512F, evex_aaa=1, PFX_EVEX_Z)
    lea rdi, [rel g_ctx]
    lea rax, [rel u_evex_vaddps]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 6
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail9
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.length], 6
    jne .u_fail9
    cmp byte [rsi + t.X86Insn.evex_aaa], 1
    jne .u_fail9
    test dword [rsi + t.X86Insn.feature], t.FEAT_AVX512F
    jz .u_fail9
    test dword [rsi + t.X86Insn.prefixes], t.PFX_EVEX_Z
    jz .u_fail9

    // Test 10: SYSCALL 0f 05 -> cf=CF_SYSCALL, FEAT_SYSCALL
    lea rdi, [rel g_ctx]
    lea rax, [rel u_syscall]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 2
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail10
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.cf_class], t.CF_SYSCALL
    jne .u_fail10
    test dword [rsi + t.X86Insn.feature], t.FEAT_SYSCALL
    jz .u_fail10

    // Test 11: EVEX disp8*N Full Vector (62 f1 74 48 58 40 01 -> vaddps zmm0, zmm1, [rax+0x40])
    lea rdi, [rel g_ctx]
    lea rax, [rel u_evex_d8_fv]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 7
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail11
    lea rsi, [rel g_insn]
    cmp qword [rsi + t.X86Insn.operands + 64 + t.X86Operand.imm_or_disp], 0x40
    jne .u_fail11

    // Test 12: EVEX disp8*N Broadcast (62 f1 74 d9 58 40 01 -> vaddps zmm0{k1}{z}, zmm1, dword [rax+4]{1to16})
    lea rdi, [rel g_ctx]
    lea rax, [rel u_evex_d8_bcst]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 7
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail12
    lea rsi, [rel g_insn]
    cmp qword [rsi + t.X86Insn.operands + 64 + t.X86Operand.imm_or_disp], 4
    jne .u_fail12
    cmp byte [rsi + t.X86Insn.operands + 64 + t.X86Operand.size], 4
    jne .u_fail12
    cmp byte [rsi + t.X86Insn.evex_bcast], 16
    jne .u_fail12

    // Test 13: EVEX negative disp8*N FVM (62 a1 7e 28 6f 44 02 fe -> vmovdqu32 ymm16, [rdx+r8-0x40])
    lea rdi, [rel g_ctx]
    lea rax, [rel u_evex_d8_neg]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 8
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail13
    lea rsi, [rel g_insn]
    cmp qword [rsi + t.X86Insn.operands + 32 + t.X86Operand.imm_or_disp], -64
    jne .u_fail13

    // Test 14: EVEX rounding {rn-sae} + 512-bit override (62 f1 74 18 58 c2 -> vaddps zmm0, zmm1, zmm2{rn-sae})
    lea rdi, [rel g_ctx]
    lea rax, [rel u_evex_rn]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 6
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail14
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.evex_rc], t.EVEX_RC_RN
    jne .u_fail14
    cmp byte [rsi + t.X86Insn.operands + 64 + t.X86Operand.reg_class], t.RC_ZMM
    jne .u_fail14

    // Test 15: AVX512-FP16 map 5 broadcast disp8*2 (62 f5 74 58 58 40 01 -> vaddph zmm0, zmm1, word [rax+2]{1to32})
    lea rdi, [rel g_ctx]
    lea rax, [rel u_evex_fp16]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 7
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail15
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.opcode_map], t.MAP_EVEX_M5
    jne .u_fail15
    cmp qword [rsi + t.X86Insn.operands + 64 + t.X86Operand.imm_or_disp], 2
    jne .u_fail15
    cmp byte [rsi + t.X86Insn.evex_bcast], 32
    jne .u_fail15

    // Test 16: AMX tdpbssd tmm0, tmm1, tmm2 (c4 e2 6b 5e c1) & 3DNow! pfadd mm0, mm1 (0f 0f c1 9e)
    lea rdi, [rel g_ctx]
    lea rax, [rel u_amx_tdp]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 5
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail16
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.operands + t.X86Operand.reg_class], t.RC_TMM
    jne .u_fail16
    cmp byte [rsi + t.X86Insn.operands + 32 + t.X86Operand.reg_id], 1
    jne .u_fail16
    cmp byte [rsi + t.X86Insn.operands + 64 + t.X86Operand.reg_id], 2
    jne .u_fail16

    lea rdi, [rel g_ctx]
    lea rax, [rel u_3dnow_pfadd]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov qword [rdi + t.X86DecodeCtx.avail], 4
    mov qword [rdi + t.X86DecodeCtx.address], 0
    mov byte [rdi + t.X86DecodeCtx.mode], 64
    lea rsi, [rel g_insn]
    call x86d.x86_decode
    test eax, eax
    jnz .u_fail16
    lea rsi, [rel g_insn]
    cmp byte [rsi + t.X86Insn.opcode_map], t.MAP_3DNOW
    jne .u_fail16
    cmp byte [rsi + t.X86Insn.opcode], 0x9E
    jne .u_fail16

    mov qword [rel out_len], 0
    lea rsi, [rel s_unit_pass]
    call out_cstr
    call out_flush
    jmp .exit_ok

.u_fail1:  mov eax, 1
    jmp .u_fail
.u_fail2:  mov eax, 2
    jmp .u_fail
.u_fail3:  mov eax, 3
    jmp .u_fail
.u_fail4:  mov eax, 4
    jmp .u_fail
.u_fail5:  mov eax, 5
    jmp .u_fail
.u_fail6:  mov eax, 6
    jmp .u_fail
.u_fail7:  mov eax, 7
    jmp .u_fail
.u_fail8:  mov eax, 8
    jmp .u_fail
.u_fail9:  mov eax, 9
    jmp .u_fail
.u_fail10: mov eax, 10
    jmp .u_fail
.u_fail11: mov eax, 11
    jmp .u_fail
.u_fail12: mov eax, 12
    jmp .u_fail
.u_fail13: mov eax, 13
    jmp .u_fail
.u_fail14: mov eax, 14
    jmp .u_fail
.u_fail15: mov eax, 15
    jmp .u_fail
.u_fail16: mov eax, 16
.u_fail:
    push rax
    mov qword [rel out_len], 0
    lea rsi, [rel s_unit_fail]
    call out_cstr
    pop rax
    push rax
    call out_dec
    mov al, 10
    call out_ch
    call out_flush
    pop rdi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

.usage_err:
    mov edi, 2
    mov eax, sys.SYS_EXIT_GROUP
    syscall
.io_err:
    mov edi, 3
    mov eax, sys.SYS_EXIT_GROUP
    syscall
.exit_ok:
    xor edi, edi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

// ---- Buffered Output Helpers ----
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
    push rsi
.ocs_lp:
    movzx eax, byte [rsi]
    test al, al
    jz .ocs_done
    call out_ch
    add rsi, 1
    jmp .ocs_lp
.ocs_done:
    pop rsi
    ret

out_byte_hex:
    push rax
    shr eax, 4
    and eax, 15
    lea rdx, [rel hex_dig]
    movzx eax, byte [rdx + rax]
    call out_ch
    pop rax
    and eax, 15
    lea rdx, [rel hex_dig]
    movzx eax, byte [rdx + rax]
    call out_ch
    ret

out_hex:
    sub rsp, 24
    test rax, rax
    jnz .oh_nz
    mov al, '0'
    call out_ch
    add rsp, 24
    ret
.oh_nz:
    lea r8, [rsp + 24]
    mov r9, r8
    lea r10, [rel hex_dig]
.oh_gen:
    mov rdx, rax
    and edx, 15
    movzx ecx, byte [r10 + rdx]
    sub r9, 1
    mov byte [r9], cl
    shr rax, 4
    jnz .oh_gen
.oh_cpy:
    cmp r9, r8
    jae .oh_done
    movzx eax, byte [r9]
    push r8
    push r9
    call out_ch
    pop r9
    pop r8
    add r9, 1
    jmp .oh_cpy
.oh_done:
    add rsp, 24
    ret

out_dec:
    sub rsp, 24
    lea r8, [rsp + 24]
    mov r9, r8
    mov r10d, 10
.od_gen:
    xor edx, edx
    div r10
    add dl, '0'
    sub r9, 1
    mov byte [r9], dl
    test rax, rax
    jnz .od_gen
.od_cpy:
    cmp r9, r8
    jae .od_done
    movzx eax, byte [r9]
    push r8
    push r9
    call out_ch
    pop r9
    pop r8
    add r9, 1
    jmp .od_cpy
.od_done:
    add rsp, 24
    ret

out_flush:
    mov rdx, qword [rel out_len]
    test rdx, rdx
    jz .of_ret
    push rcx
    push rdx
    push rsi
    push rdi
    push r11
    mov eax, sys.SYS_WRITE
    mov edi, sys.STDOUT
    lea rsi, [rel out_buf]
    syscall
    mov qword [rel out_len], 0
    pop r11
    pop rdi
    pop rsi
    pop rdx
    pop rcx
.of_ret:
    ret

// ---- Library Regions ----
emit x86d.text
emit x86f.text
emit x86f.rodata
emit tbl.rodata

// ---- Harness Read-Only Data ----
hex_dig:     byte "0123456789abcdef"
s_err_pfx:   byte "ERR:", 0
s_bench1:    byte "BENCH insns=", 0
s_bench2:    byte " bytes=", 0
s_bench3:    byte " ns=", 0
s_unit_pass: byte "UNIT_PASS", 10, 0
s_unit_fail: byte "UNIT_FAIL ", 0

tbl_cf_names:
    byte "NONE",0,0,0,0
    byte "JMP",0,0,0,0,0
    byte "JCC",0,0,0,0,0
    byte "CALL",0,0,0,0
    byte "RET",0,0,0,0,0
    byte "SYSCALL",0
    byte "INT",0,0,0,0,0
    byte "IRET",0,0,0,0
    byte "TRAP",0,0,0,0
    byte "LOOP",0,0,0,0

// Unit test byte vectors
u_rip_lea:     byte 0x48, 0x8d, 0x05, 0x10, 0x00, 0x00, 0x00
u_call_rel:    byte 0xe8, 0x00, 0x01, 0x00, 0x00
u_over15:      fill 16, 0x66
u_push_es:     byte 0x06
u_fma3:        byte 0xc4, 0xe2, 0x75, 0xb8, 0xc2
u_evex_vaddps: byte 0x62, 0xf1, 0x74, 0xc9, 0x58, 0xc2
u_syscall:     byte 0x0f, 0x05
u_evex_d8_fv:  byte 0x62, 0xf1, 0x74, 0x48, 0x58, 0x40, 0x01
u_evex_d8_bcst:byte 0x62, 0xf1, 0x74, 0xd9, 0x58, 0x40, 0x01
u_evex_d8_neg: byte 0x62, 0xa1, 0x7e, 0x28, 0x6f, 0x44, 0x02, 0xfe
u_evex_rn:     byte 0x62, 0xf1, 0x74, 0x18, 0x58, 0xc2
u_evex_fp16:   byte 0x62, 0xf5, 0x74, 0x58, 0x58, 0x40, 0x01
u_amx_tdp:     byte 0xc4, 0xe2, 0x6b, 0x5e, 0xc1
u_3dnow_pfadd: byte 0x0f, 0x0f, 0xc1, 0x9e

align 0x1000
text_end:

// ---- Read-Write Data & BSS (zero-initialized by ELF PT_LOAD memsz) ----
region bss, nobits
g_ctx:   reserve u8[32]
g_insn:  reserve u8[192]
g_txt:   reserve u8[128]
b_iters: reserve u64
b_ts0:   reserve u8[16]
b_ts1:   reserve u8[16]
out_len: reserve u64
out_buf: reserve u8[65536]
end

rw_start:
file_end:
emit bss
mem_end:
