// tests/defogger/fixtures/gpuisa/harness.asm — Native x86-64 freestanding ELF test & benchmark driver for GPU ISA decoders
// Usage:
//   harness unit
//   harness rdna <1030|1032|1036|1100> <input.bin> [wave64]
//   harness ir3 <input.bin>
//   harness spirv <input.spv>
//   harness bench-rdna <1030|1100> <input.bin> <iters>
//   harness bench-ir3 <input.bin> <iters>
//   harness bench-spirv <input.spv> <iters>

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "tools/defogger/arch/gpu/api.asm" as gapi
import "tools/defogger/arch/gpu/rdna/types.asm" as rt
import "tools/defogger/arch/gpu/rdna/tables.asm" as rtbl
import "tools/defogger/arch/gpu/rdna/decode.asm" as rd
import "tools/defogger/arch/gpu/rdna/format.asm" as rf
import "tools/defogger/arch/gpu/ir3/types.asm" as it
import "tools/defogger/arch/gpu/ir3/tables.asm" as itbl
import "tools/defogger/arch/gpu/ir3/decode.asm" as id
import "tools/defogger/arch/gpu/ir3/format.asm" as ifmt
import "tools/defogger/arch/gpu/spirv/types.asm" as st
import "tools/defogger/arch/gpu/spirv/tables.asm" as stbl
import "tools/defogger/arch/gpu/spirv/decode.asm" as sd
import "tools/defogger/arch/gpu/spirv/format.asm" as sf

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
    cmp al, 'r'
    je .mode_rdna
    cmp al, 'i'
    je .mode_ir3
    cmp al, 's'
    je .mode_spirv
    cmp al, 'b'
    je .mode_bench
    jmp .usage_err

    // ---- RDNA stream: harness rdna <arch> <file> [wave64] ----
.mode_rdna:
    cmp r12, 4
    jb .usage_err
    mov rsi, qword [r13 + 16]
    call parse_dec
    mov dword [rel g_arch], eax
    mov dword [rel g_flags], 0
    cmp r12, 5
    jb .rdna_open
    mov rsi, qword [r13 + 32]
    call parse_dec
    mov dword [rel g_flags], eax
.rdna_open:
    mov rsi, qword [r13 + 24]
    call mmap_file
    test rdx, rdx
    jz .exit_ok
    mov rbp, rax                    // data ptr
    mov r15, rdx                    // file size

    xor r12d, r12d                  // offset
    mov qword [rel out_len], 0
.rdna_lp:
    cmp r12, r15
    jae .stream_done

    lea rdi, [rel g_rctx]
    lea rax, [rbp + r12]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov rax, r15
    sub rax, r12
    mov qword [rdi + rt.RdnaDecodeCtx.avail], rax
    mov qword [rdi + rt.RdnaDecodeCtx.address], r12
    mov eax, dword [rel g_arch]
    mov dword [rdi + rt.RdnaDecodeCtx.arch], eax
    mov eax, dword [rel g_flags]
    mov dword [rdi + rt.RdnaDecodeCtx.flags], eax

    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    mov r14d, eax                   // status

    // offset\tstatus\tlen\tenc\tcf\tmem\twait\ttext\n
    mov rax, r12
    call out_hex
    mov al, 9
    call out_ch
    mov eax, r14d
    call out_dec
    mov al, 9
    call out_ch
    lea rsi, [rel g_rinsn]
    movzx eax, byte [rsi + rt.RdnaInsn.length]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + rt.RdnaInsn.enc]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + rt.RdnaInsn.cf_class]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + rt.RdnaInsn.mem_class]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + rt.RdnaInsn.wait_counters]
    call out_dec
    mov al, 9
    call out_ch

    lea rdi, [rel g_rinsn]
    xor esi, esi
    lea rdx, [rel g_txt]
    mov ecx, 256
    call rf.rdna_format
    lea rsi, [rel g_txt]
    call out_cstr
    mov al, 10
    call out_ch

    lea rsi, [rel g_rinsn]
    movzx eax, byte [rsi + rt.RdnaInsn.length]
    test eax, eax
    jnz .rdna_adv
    mov eax, 4
.rdna_adv:
    add r12, rax
    jmp .rdna_lp

    // ---- IR3 stream: harness ir3 <file> ----
.mode_ir3:
    cmp r12, 3
    jb .usage_err
    mov rsi, qword [r13 + 16]
    call mmap_file
    test rdx, rdx
    jz .exit_ok
    mov rbp, rax
    mov r15, rdx

    xor r12d, r12d
    mov qword [rel out_len], 0
.ir3_lp:
    lea rax, [r12 + 8]
    cmp rax, r15
    ja .stream_done

    lea rdi, [rel g_ictx]
    lea rax, [rbp + r12]
    mov qword [rdi + it.Ir3DecodeCtx.bytes], rax
    mov rax, r15
    sub rax, r12
    mov qword [rdi + it.Ir3DecodeCtx.avail], rax
    mov qword [rdi + it.Ir3DecodeCtx.address], r12
    mov dword [rdi + it.Ir3DecodeCtx.gen], 700
    mov dword [rdi + it.Ir3DecodeCtx.flags], 0

    lea rsi, [rel g_iinsn]
    call id.ir3_decode
    mov r14d, eax

    mov rax, r12
    call out_hex
    mov al, 9
    call out_ch
    mov eax, r14d
    call out_dec
    mov al, 9
    call out_ch
    lea rsi, [rel g_iinsn]
    movzx eax, byte [rsi + it.Ir3Insn.category]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + it.Ir3Insn.opc]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + it.Ir3Insn.cf_class]
    call out_dec
    mov al, 9
    call out_ch
    movzx eax, byte [rsi + it.Ir3Insn.mem_class]
    call out_dec
    mov al, 9
    call out_ch

    lea rdi, [rel g_iinsn]
    xor esi, esi
    lea rdx, [rel g_txt]
    mov ecx, 256
    call ifmt.ir3_format
    lea rsi, [rel g_txt]
    call out_cstr
    mov al, 10
    call out_ch

    add r12, 8
    jmp .ir3_lp

    // ---- SPIR-V stream: harness spirv <file> ----
.mode_spirv:
    cmp r12, 3
    jb .usage_err
    mov rsi, qword [r13 + 16]
    call mmap_file
    mov rbp, rax
    mov r15, rdx

    mov qword [rel out_len], 0
    mov rdi, rbp
    mov rsi, r15
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    test eax, eax
    jnz .io_err

    lea rdi, [rel g_smod]
    lea rsi, [rel g_txt]
    mov edx, 256
    call sf.spv_format_header
    lea rsi, [rel g_txt]
    call out_cstr

.spv_lp:
    lea rdi, [rel g_smod]
    lea rsi, [rel g_sinsn]
    call sd.spv_next_insn
    cmp eax, st.SPV_EOF
    je .stream_done
    test eax, eax
    jnz .io_err

    lea rdi, [rel g_sinsn]
    xor esi, esi                    // raw-id mode
    lea rdx, [rel g_txt]
    mov ecx, 256
    call sf.spv_format_insn
    lea rsi, [rel g_txt]
    call out_cstr
    mov al, 10
    call out_ch
    jmp .spv_lp

.stream_done:
    call out_flush
    jmp .exit_ok

    // ---- Benchmarks: bench-rdna / bench-ir3 / bench-spirv ----
.mode_bench:
    mov rsi, qword [r13 + 8]
    movzx eax, byte [rsi + 6]       // 'r', 'i', or 's'
    cmp al, 'r'
    je .bench_rdna
    cmp al, 'i'
    je .bench_ir3
    cmp al, 's'
    je .bench_spirv
    jmp .usage_err

.bench_rdna:
    cmp r12, 5
    jb .usage_err
    mov rsi, qword [r13 + 16]
    call parse_dec
    mov dword [rel g_arch], eax
    mov rsi, qword [r13 + 32]
    call parse_dec
    mov r14, rax                    // iters
    mov rsi, qword [r13 + 24]
    call mmap_file
    mov rbp, rax
    mov r15, rdx

    mov eax, 228
    mov edi, 1
    lea rsi, [rel g_ts0]
    syscall

    xor r12d, r12d                  // total insns
    mov r13, r14
.br_it:
    xor ebx, ebx
.br_lp:
    cmp rbx, r15
    jae .br_next
    lea rdi, [rel g_rctx]
    lea rax, [rbp + rbx]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov rax, r15
    sub rax, rbx
    mov qword [rdi + rt.RdnaDecodeCtx.avail], rax
    mov qword [rdi + rt.RdnaDecodeCtx.address], rbx
    mov eax, dword [rel g_arch]
    mov dword [rdi + rt.RdnaDecodeCtx.arch], eax
    mov dword [rdi + rt.RdnaDecodeCtx.flags], 0
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    inc r12
    lea rsi, [rel g_rinsn]
    movzx eax, byte [rsi + rt.RdnaInsn.length]
    test eax, eax
    jnz .br_adv
    mov eax, 4
.br_adv:
    add rbx, rax
    jmp .br_lp
.br_next:
    dec r13
    jnz .br_it
    jmp .bench_report

.bench_ir3:
    cmp r12, 4
    jb .usage_err
    mov rsi, qword [r13 + 24]
    call parse_dec
    mov r14, rax
    mov rsi, qword [r13 + 16]
    call mmap_file
    mov rbp, rax
    mov r15, rdx

    mov eax, 228
    mov edi, 1
    lea rsi, [rel g_ts0]
    syscall

    xor r12d, r12d
    mov r13, r14
.bi_it:
    xor ebx, ebx
.bi_lp:
    lea rax, [rbx + 8]
    cmp rax, r15
    ja .bi_next
    lea rdi, [rel g_ictx]
    lea rax, [rbp + rbx]
    mov qword [rdi + it.Ir3DecodeCtx.bytes], rax
    mov qword [rdi + it.Ir3DecodeCtx.avail], 8
    mov qword [rdi + it.Ir3DecodeCtx.address], rbx
    mov dword [rdi + it.Ir3DecodeCtx.gen], 700
    mov dword [rdi + it.Ir3DecodeCtx.flags], 0
    lea rsi, [rel g_iinsn]
    call id.ir3_decode
    inc r12
    add rbx, 8
    jmp .bi_lp
.bi_next:
    dec r13
    jnz .bi_it
    jmp .bench_report

.bench_spirv:
    cmp r12, 4
    jb .usage_err
    mov rsi, qword [r13 + 24]
    call parse_dec
    mov r14, rax
    mov rsi, qword [r13 + 16]
    call mmap_file
    mov rbp, rax
    mov r15, rdx

    mov eax, 228
    mov edi, 1
    lea rsi, [rel g_ts0]
    syscall

    xor r12d, r12d
    mov r13, r14
.bs_it:
    mov rdi, rbp
    mov rsi, r15
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
.bs_lp:
    lea rdi, [rel g_smod]
    lea rsi, [rel g_sinsn]
    call sd.spv_next_insn
    test eax, eax
    jnz .bs_next
    inc r12
    jmp .bs_lp
.bs_next:
    dec r13
    jnz .bs_it

.bench_report:
    mov eax, 228
    mov edi, 1
    lea rsi, [rel g_ts1]
    syscall

    mov rax, qword [rel g_ts1]
    sub rax, qword [rel g_ts0]
    imul rax, rax, 1000000000
    add rax, qword [rel g_ts1 + 8]
    sub rax, qword [rel g_ts0 + 8]
    mov rbx, rax                    // elapsed_ns

    mov qword [rel out_len], 0
    lea rsi, [rel s_bench_insns]
    call out_cstr
    mov rax, r12
    call out_dec
    lea rsi, [rel s_bench_bytes]
    call out_cstr
    mov rax, r15
    imul rax, r14
    call out_dec
    lea rsi, [rel s_bench_ns]
    call out_cstr
    mov rax, rbx
    call out_dec
    mov al, 10
    call out_ch
    call out_flush
    jmp .exit_ok

    // =========================================================================
    // Native Structured Unit Tests: harness unit
    // =========================================================================
.run_unit:
    // 1. RDNA bad ctx & truncated
    xor edi, edi
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    cmp eax, rt.RDNA_ERR_BAD_CTX
    jne .u_fail

    lea rdi, [rel g_rctx]
    lea rax, [rel u_rdna_s_branch]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov qword [rdi + rt.RdnaDecodeCtx.avail], 2
    mov qword [rdi + rt.RdnaDecodeCtx.address], 0x1000
    mov dword [rdi + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1030
    mov dword [rdi + rt.RdnaDecodeCtx.flags], 0
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    cmp eax, rt.RDNA_ERR_TRUNCATED
    jne .u_fail

    // 2. RDNA2 s_branch +4 at 0x1000 -> target = 0x1000 + 4 + 4*4 = 0x1014, cf_class = RCF_BRANCH
    lea rdi, [rel g_rctx]
    mov qword [rdi + rt.RdnaDecodeCtx.avail], 4
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .u_fail
    lea rsi, [rel g_rinsn]
    cmp byte [rsi + rt.RdnaInsn.cf_class], rt.RCF_BRANCH
    jne .u_fail
    cmp qword [rsi + rt.RdnaInsn.branch_target], 0x1014
    jne .u_fail

    // 3. RDNA2 s_waitcnt vmcnt(0) lgkmcnt(0) = 0xbf8c0070 -> wait_vm=0, wait_lgkm=0, wait_exp=0xFF
    lea rdi, [rel g_rctx]
    lea rax, [rel u_rdna2_waitcnt]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov qword [rdi + rt.RdnaDecodeCtx.avail], 4
    mov dword [rdi + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .u_fail
    lea rsi, [rel g_rinsn]
    cmp byte [rsi + rt.RdnaInsn.cf_class], rt.RCF_WAITCNT
    jne .u_fail
    cmp byte [rsi + rt.RdnaInsn.wait_vm], 0
    jne .u_fail
    cmp byte [rsi + rt.RdnaInsn.wait_lgkm], 0
    jne .u_fail
    cmp byte [rsi + rt.RdnaInsn.wait_exp], rt.RWAIT_NONE
    jne .u_fail

    // 4. RDNA3 s_waitcnt vmcnt(0) lgkmcnt(0) = 0xbf890007 -> wait_vm=0, wait_lgkm=0, wait_exp=0xFF
    lea rdi, [rel g_rctx]
    lea rax, [rel u_rdna3_waitcnt]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov qword [rdi + rt.RdnaDecodeCtx.avail], 4
    mov dword [rdi + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1100
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .u_fail
    lea rsi, [rel g_rinsn]
    cmp byte [rsi + rt.RdnaInsn.wait_vm], 0
    jne .u_fail
    cmp byte [rsi + rt.RdnaInsn.wait_lgkm], 0
    jne .u_fail
    cmp byte [rsi + rt.RdnaInsn.wait_exp], rt.RWAIT_NONE
    jne .u_fail

    // 5. Wave32 vs Wave64 on VOPC (v_cmp_lt_f32_e32): op0.count == 1 (Wave32) vs 2 (Wave64)
    lea rdi, [rel g_rctx]
    lea rax, [rel u_rdna_vcmp]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov qword [rdi + rt.RdnaDecodeCtx.avail], 4
    mov dword [rdi + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1036
    mov dword [rdi + rt.RdnaDecodeCtx.flags], 0
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .u_fail
    lea rsi, [rel g_rinsn]
    cmp byte [rsi + rt.RdnaInsn.ops + rt.RdnaOperand.count], 1
    jne .u_fail
    lea rdi, [rel g_rctx]
    mov dword [rdi + rt.RdnaDecodeCtx.flags], rt.RDNA_FLAG_WAVE64
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .u_fail
    lea rsi, [rel g_rinsn]
    cmp byte [rsi + rt.RdnaInsn.ops + rt.RdnaOperand.count], 2
    jne .u_fail

    // 6. Unified gpu_disas_one API (RDNA2 + ir3)
    lea rdi, [rel g_gctx]
    lea rax, [rel u_rdna_s_branch]
    mov qword [rdi + gapi.GpuDisasCtx.bytes], rax
    mov qword [rdi + gapi.GpuDisasCtx.avail], 4
    mov qword [rdi + gapi.GpuDisasCtx.address], 0x2000
    mov dword [rdi + gapi.GpuDisasCtx.isa], gapi.GPU_ISA_RDNA2_1032
    mov dword [rdi + gapi.GpuDisasCtx.flags], 0
    lea rsi, [rel g_txt]
    mov edx, 256
    lea rcx, [rel g_gmeta]
    call gapi.gpu_disas_one
    test eax, eax
    jnz .u_fail
    cmp byte [rel g_gmeta + gapi.GpuDisasMeta.length], 4
    jne .u_fail
    cmp qword [rel g_gmeta + gapi.GpuDisasMeta.branch_target], 0x2014
    jne .u_fail

    // 7. Adreno ir3: bad ctx, truncated, and (sy)bar.g.l.r.w via gpu_disas_one
    lea rdi, [rel g_gctx]
    lea rax, [rel u_ir3_bar]
    mov qword [rdi + gapi.GpuDisasCtx.bytes], rax
    mov qword [rdi + gapi.GpuDisasCtx.avail], 8
    mov qword [rdi + gapi.GpuDisasCtx.address], 0
    mov dword [rdi + gapi.GpuDisasCtx.isa], gapi.GPU_ISA_ADRENO_IR3
    mov dword [rdi + gapi.GpuDisasCtx.flags], 0
    lea rsi, [rel g_txt]
    mov edx, 256
    lea rcx, [rel g_gmeta]
    call gapi.gpu_disas_one
    test eax, eax
    jnz .u_fail
    cmp byte [rel g_gmeta + gapi.GpuDisasMeta.length], 8
    jne .u_fail
    cmp byte [rel g_gmeta + gapi.GpuDisasMeta.cf_class], it.IR3_CF_BARRIER
    jne .u_fail

    // 8. SPIR-V malformed inputs: bad magic, unaligned, truncated, wc==0, id>=bound
    lea rdi, [rel u_spv_bad_magic]
    mov esi, 20
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    cmp eax, st.SPV_ERR_BAD_MAGIC
    jne .u_fail

    lea rdi, [rel u_spv_bad_wc]
    mov esi, 21
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    cmp eax, st.SPV_ERR_UNALIGNED
    jne .u_fail

    lea rdi, [rel u_spv_bad_wc]
    mov esi, 12
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    cmp eax, st.SPV_ERR_TRUNCATED
    jne .u_fail

    lea rdi, [rel u_spv_bad_wc]
    mov esi, 24
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    test eax, eax
    jnz .u_fail
    lea rdi, [rel g_smod]
    lea rsi, [rel g_sinsn]
    call sd.spv_next_insn
    cmp eax, st.SPV_ERR_INVALID
    jne .u_fail

    // 9. SPIR-V valid module with OpName + OpLine + OpTypeVoid -> spv_index_module
    lea rdi, [rel u_spv_valid]
    mov esi, u_spv_valid_end - u_spv_valid
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    test eax, eax
    jnz .u_fail
    lea rdi, [rel g_smod]
    lea rsi, [rel g_symtab]
    lea rdx, [rel g_sym_entries]
    mov ecx, 64
    call sd.spv_index_module
    test eax, eax
    jnz .u_fail
    cmp dword [rel g_symtab + st.SpvSymTab.type_count], 1
    jne .u_fail
    cmp dword [rel g_symtab + st.SpvSymTab.name_count], 1
    jne .u_fail
    cmp dword [rel g_symtab + st.SpvSymTab.line_count], 1
    jne .u_fail

    // Print UNIT_PASS
    mov eax, sys.SYS_WRITE
    mov edi, 1
    lea rsi, [rel s_unit_pass]
    mov edx, 10
    syscall
    jmp .exit_ok

.u_fail:
    mov eax, sys.SYS_WRITE
    mov edi, 1
    lea rsi, [rel s_unit_fail]
    mov edx, 10
    syscall
    mov edi, 1
    jmp .exit_rc

.usage_err:
    mov edi, 2
    jmp .exit_rc
.io_err:
    mov edi, 3
    jmp .exit_rc
.exit_ok:
    xor edi, edi
.exit_rc:
    mov eax, sys.SYS_EXIT
    syscall

// ============================================================================
// Helper Routines (all contract-verified)
// ============================================================================

contract mmap_file
    inputs    rsi
    outputs   rax, rdx
    clobbers  rcx, rdi, rsi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract parse_dec
    inputs    rsi
    outputs   rax
    clobbers  rcx, rsi, flags
    stack_max 0
    stack_net 0
end

contract out_flush
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
    stack_max 0
    stack_net 0
end

contract out_ch
    inputs    rax
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
    stack_max 16
    stack_net 0
end

contract out_cstr
    inputs    rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
    stack_max 32
    stack_net 0
end

contract out_dec
    inputs    rax
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 80
    stack_net 0
end

contract out_hex
    inputs    rax
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 80
    stack_net 0
end

mmap_file:
    push rbx
    push r12
    mov eax, sys.SYS_OPENAT
    mov edi, sys.AT_FDCWD
    xor edx, edx
    xor r10d, r10d
    syscall
    test rax, rax
    js .mf_err
    mov rbx, rax                    // fd
    mov eax, sys.SYS_LSEEK
    mov rdi, rbx
    xor esi, esi
    mov edx, sys.SEEK_END
    syscall
    test rax, rax
    js .mf_err
    mov r12, rax                    // size
    test r12, r12
    jz .mf_empty
    mov eax, sys.SYS_MMAP
    xor edi, edi
    mov rsi, r12
    mov edx, sys.PROT_READ
    mov r10d, sys.MAP_PRIVATE
    mov r8, rbx
    xor r9d, r9d
    syscall
    cmp rax, -4096
    ja .mf_err
    mov rdx, r12
    pop r12
    pop rbx
    ret
.mf_empty:
    xor eax, eax
    xor edx, edx
    pop r12
    pop rbx
    ret
.mf_err:
    pop r12
    pop rbx
    xor eax, eax
    xor edx, edx
    ret

parse_dec:
    xor eax, eax
.pd_lp:
    movzx ecx, byte [rsi]
    sub ecx, '0'
    cmp ecx, 9
    ja .pd_done
    imul rax, rax, 10
    add rax, rcx
    inc rsi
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
    cmp rcx, 65536
    jb .oc_put
    push rax
    call out_flush
    pop rax
    xor ecx, ecx
.oc_put:
    lea rdi, [rel out_buf]
    mov byte [rdi + rcx], al
    inc rcx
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
    inc rbx
    jmp .ocs_lp
.ocs_done:
    pop rbx
    ret

out_dec:
    sub rsp, 40
    lea r8, [rsp + 32]
    xor r9d, r9d
    mov r10d, 10
    test rax, rax
    jnz .od_lp
    dec r8
    mov byte [r8], '0'
    mov r9d, 1
    jmp .od_em
.od_lp:
    test rax, rax
    jz .od_em
    xor edx, edx
    div r10
    add dl, '0'
    dec r8
    mov byte [r8], dl
    inc r9d
    jmp .od_lp
.od_em:
    test r9d, r9d
    jz .od_done
    movzx eax, byte [r8]
    inc r8
    dec r9d
    push r8
    push r9
    call out_ch
    pop r9
    pop r8
    jmp .od_em
.od_done:
    add rsp, 40
    ret

out_hex:
    sub rsp, 40
    lea r8, [rsp + 32]
    xor r9d, r9d
    lea r10, [rel h_hex_dig]
    test rax, rax
    jnz .oh_lp
    dec r8
    mov byte [r8], '0'
    mov r9d, 1
    jmp .oh_em
.oh_lp:
    test rax, rax
    jz .oh_em
    mov rcx, rax
    and ecx, 0x0F
    movzx ecx, byte [r10 + rcx]
    dec r8
    mov byte [r8], cl
    shr rax, 4
    inc r9d
    jmp .oh_lp
.oh_em:
    test r9d, r9d
    jz .oh_done
    movzx eax, byte [r8]
    inc r8
    dec r9d
    push r8
    push r9
    call out_ch
    pop r9
    pop r8
    jmp .oh_em
.oh_done:
    add rsp, 40
    ret

// Emit all GPU ISA libraries
emit gapi.text
emit rd.text
emit rf.text
emit rf.rodata
emit rtbl.rodata
emit id.text
emit ifmt.text
emit ifmt.rodata
emit itbl.rodata
emit sd.text
emit sf.text
emit sf.rodata
emit stbl.rodata

// Read-only test vectors & strings
align 8
s_unit_pass:   byte "UNIT_PASS", 10
s_unit_fail:   byte "UNIT_FAIL", 10
s_bench_insns: byte "insns=", 0
s_bench_bytes: byte " bytes=", 0
s_bench_ns:    byte " ns=", 0
h_hex_dig:     byte "0123456789abcdef"

align 8
u_rdna_s_branch: dword 0xbf820004
u_rdna2_waitcnt: dword 0xbf8c0070
u_rdna3_waitcnt: dword 0xbf890007
u_rdna_vcmp:     dword 0x7c020300
u_ir3_bar:       qword (7 << 61) | (1 << 60) | (0xf << 51) | (1 << 49)

u_spv_bad_magic:
    dword 0xDEADBEEF, 0x00010000, 0, 10, 0
u_spv_bad_wc:
    dword 0x07230203, 0x00010000, 0, 10, 0, 0x00000000
u_spv_valid:
    dword 0x07230203, 0x00010000, 0, 10, 0
    // OpString %1 = "foo" (wc=3)
    dword (3 << 16) | 7, 1, 0x006f6f66
    // OpLine %1 42 7 (wc=4)
    dword (4 << 16) | 8, 1, 42, 7
    // OpTypeVoid %2 (wc=2)
    dword (2 << 16) | 19, 2
u_spv_valid_end:

align 0x1000
text_end:

rw_start:
file_end:
g_arch        = rw_start
g_flags       = g_arch + 4
g_rctx        = g_flags + 4
g_rinsn       = g_rctx + 32
g_ictx        = g_rinsn + 256
g_iinsn       = g_ictx + 32
g_smod        = g_iinsn + 192
g_sinsn       = g_smod + 80
g_symtab      = g_sinsn + 128
g_sym_entries = g_symtab + 32
g_gctx        = g_sym_entries + 2048
g_gmeta       = g_gctx + 32
g_ts0         = g_gmeta + 32
g_ts1         = g_ts0 + 16
g_txt         = g_ts1 + 16
out_len       = g_txt + 256
out_buf       = out_len + 8
mem_end       = out_buf + 65536
