// tests/defogger/fixtures/shaderprov/harness.asm — Pure-assembly x86-64 GPU Shader Provenance Verifier
// Usage:
//   harness <binary> <sidecar.defogger>
//   harness --check-reject <corrupt.defogger>
//   harness --dump <binary> <sidecar.defogger>
//
// Verifies that EVERY decoded GPU instruction (via native RDNA2/RDNA3/ir3/SPIR-V decoders)
// of EVERY emitted shader in <sidecar.defogger> maps via sidecar.gpu_addr_to_origin to an exact
// (byte_off, byte_len) entry with either a valid (file_id, line) or explicit GENERATED flag,
// and exercises shader_by_name, shader_by_host_addr, origin_to_gpu_offsets, and gpu_reg_lookup.

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "tools/defogger/provenance/sidecar.asm" as sidecar
import "tools/defogger/arch/gpu/rdna/types.asm" as rt
import "tools/defogger/arch/gpu/rdna/tables.asm" as rtbl
import "tools/defogger/arch/gpu/rdna/decode.asm" as rd
import "tools/defogger/arch/gpu/ir3/types.asm" as it
import "tools/defogger/arch/gpu/ir3/tables.asm" as itbl
import "tools/defogger/arch/gpu/ir3/decode.asm" as id
import "tools/defogger/arch/gpu/spirv/types.asm" as st
import "tools/defogger/arch/gpu/spirv/tables.asm" as stbl
import "tools/defogger/arch/gpu/spirv/decode.asm" as sd

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ---- Contracts ----

contract mmap_file
    inputs    rdi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 160
    stack_net 0
end

contract write_cstr
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
    stack_max 0
    stack_net 0
end

contract write_u64_dec
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, r11, flags
    stack_max 48
    stack_net 0
end

contract verify_shader
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 200
    stack_net 0
end

// ---- Entry Point ----

align 16
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv

    cmp r12, 3
    jb .usage_err

    mov rax, qword [r13 + 8]        // argv[1]
    cmp byte [rax], '-'
    jne .mode_verify
    cmp byte [rax + 1], '-'
    jne .usage_err
    cmp byte [rax + 2], 'c'         // --check-reject <dfg>
    je .mode_reject
    cmp byte [rax + 2], 'd'         // --dump <bin> <dfg>
    je .mode_dump
    jmp .usage_err

.mode_reject:
    mov rdi, qword [r13 + 16]
    call mmap_file
    test rax, rax
    jz .io_err
    lea rdi, [rel g_view]
    mov rsi, rax
    call sidecar.parse
    test eax, eax
    jz .fail_reject                 // expected error, got DFG_OK!
    mov edi, 1
    lea rsi, [rel s_rej_ok]
    call write_cstr
    jmp .exit_ok

.mode_dump:
    cmp r12, 4
    jb .usage_err
    mov dword [rel g_dump], 1
    mov r14, qword [r13 + 16]       // bin_path
    mov r15, qword [r13 + 24]       // dfg_path
    jmp .do_verify

.mode_verify:
    mov dword [rel g_dump], 0
    mov r14, qword [r13 + 8]        // bin_path
    mov r15, qword [r13 + 16]       // dfg_path

.do_verify:
    mov rdi, r14
    call mmap_file
    test rax, rax
    jz .io_err
    mov qword [rel g_bin_ptr], rax
    mov qword [rel g_bin_len], rdx

    mov rdi, r15
    call mmap_file
    test rax, rax
    jz .io_err
    mov qword [rel g_dfg_ptr], rax
    mov qword [rel g_dfg_len], rdx

    lea rdi, [rel g_view]
    mov rsi, qword [rel g_dfg_ptr]
    mov rdx, qword [rel g_dfg_len]
    call sidecar.parse
    test eax, eax
    jnz .fail_parse

    mov qword [rel g_tot_insns], 0
    mov qword [rel g_tot_mapped], 0
    mov qword [rel g_tot_gen], 0
    mov qword [rel g_tot_regs], 0

    // Verify every shader in DFGR
    mov r14, qword [rel g_view + sidecar.DefoggerView.shaders_cnt]
    xor r15d, r15d                  // sid = 0
.sh_lp:
    cmp r15, r14
    jae .all_ok
    lea rdi, [rel g_view]
    mov rsi, r15
    mov rdx, qword [rel g_bin_ptr]
    mov rcx, qword [rel g_bin_len]
    call verify_shader
    test eax, eax
    jnz .fail_shader
    inc r15
    jmp .sh_lp

.all_ok:
    mov edi, 1
    lea rsi, [rel s_ok_sh]
    call write_cstr
    mov edi, 1
    mov rsi, qword [rel g_view + sidecar.DefoggerView.shaders_cnt]
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_ok_in]
    call write_cstr
    mov edi, 1
    mov rsi, qword [rel g_tot_insns]
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_ok_mp]
    call write_cstr
    mov edi, 1
    mov rsi, qword [rel g_tot_mapped]
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_ok_gn]
    call write_cstr
    mov edi, 1
    mov rsi, qword [rel g_tot_gen]
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_ok_rg]
    call write_cstr
    mov edi, 1
    mov rsi, qword [rel g_tot_regs]
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_nl]
    call write_cstr

.exit_ok:
    mov eax, sys.SYS_EXIT
    xor edi, edi
    syscall

.usage_err:
    mov edi, 2
    lea rsi, [rel s_usage]
    call write_cstr
    mov eax, sys.SYS_EXIT
    mov edi, 2
    syscall

.io_err:
    mov edi, 2
    lea rsi, [rel s_io_err]
    call write_cstr
    mov eax, sys.SYS_EXIT
    mov edi, 3
    syscall

.fail_parse:
    mov edi, 2
    lea rsi, [rel s_parse_err]
    call write_cstr
    mov eax, sys.SYS_EXIT
    mov edi, 4
    syscall

.fail_reject:
    mov edi, 2
    lea rsi, [rel s_rej_fail]
    call write_cstr
    mov eax, sys.SYS_EXIT
    mov edi, 5
    syscall

.fail_shader:
    mov r12d, eax
    mov edi, 2
    lea rsi, [rel s_sh_fail]
    call write_cstr
    mov edi, 2
    mov rsi, r12
    call write_u64_dec
    mov edi, 2
    lea rsi, [rel s_nl]
    call write_cstr
    mov eax, sys.SYS_EXIT
    mov edi, 6
    syscall

// ============================================================================
// verify_shader(rdi=DefoggerView*, rsi=sid, rdx=bin_ptr, rcx=bin_len) -> eax=0 ok / err_code
// ============================================================================
align 16
verify_shader:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                    // view*
    mov r13, rsi                    // sid
    mov r14, rdx                    // bin_ptr
    mov r15, rcx                    // bin_len

    // 1. shader_get
    mov rdi, r12
    mov rsi, r13
    call sidecar.shader_get
    test rax, rax
    jz .vs_e1
    mov rbx, rax                    // Shader*

    // 2. shader_by_name round-trip
    mov rdi, r12
    mov esi, dword [rbx + sidecar.SH_NAME_STR]
    call sidecar.get_string
    test rax, rax
    jz .vs_e2
    mov rdi, r12
    mov rsi, rax
    call sidecar.shader_by_name
    test rax, rax
    jz .vs_e2

    // 3. host_range_idx & shader_by_host_addr
    mov eax, dword [rbx + sidecar.SH_HOST_RNG]
    cmp rax, qword [r12 + sidecar.DefoggerView.ranges_cnt]
    jae .vs_e3
    imul rax, rax, sidecar.DFG_RANGE_SZ
    add rax, qword [r12 + sidecar.DefoggerView.ranges_ptr] // host Range*
    mov rbp, rax
    mov eax, dword [rbp + sidecar.RNG_SIZE]
    cmp eax, dword [rbx + sidecar.SH_CODE_SIZE]
    jne .vs_e3
    mov r8, qword [rbp + sidecar.RNG_FOFF]
    mov r9d, dword [rbx + sidecar.SH_CODE_SIZE]
    mov r10, r8
    add r10, r9
    jc .vs_e3
    cmp r10, r15
    ja .vs_e3

    // Verify shader_by_host_addr resolves this shader
    mov rdi, r12
    mov esi, dword [rbp + sidecar.RNG_SEC_ID]
    mov rdx, qword [rbp + sidecar.RNG_ADDR]
    call sidecar.shader_by_host_addr
    test rax, rax
    jz .vs_e4

    // Compute blob_ptr = bin_ptr + host_range.foff, blob_len = code_size
    add r14, qword [rbp + sidecar.RNG_FOFF]    // r14 = blob_ptr
    mov r15d, dword [rbx + sidecar.SH_CODE_SIZE] // r15 = blob_len

    // Track reg count
    mov eax, dword [rbx + sidecar.SH_REG_COUNT]
    add qword [rel g_tot_regs], rax

    // Optional dump header
    cmp dword [rel g_dump], 0
    je .vs_no_dump_hdr
    mov edi, 1
    lea rsi, [rel s_sh_pfx]
    call write_cstr
    mov rdi, r12
    mov esi, dword [rbx + sidecar.SH_NAME_STR]
    call sidecar.get_string
    mov edi, 1
    mov rsi, rax
    call write_cstr
    mov edi, 1
    lea rsi, [rel s_sp_tgt]
    call write_cstr
    mov edi, 1
    movzx esi, byte [rbx + sidecar.SH_GPU_TARGET]
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_sp_sz]
    call write_cstr
    mov edi, 1
    mov rsi, r15
    call write_u64_dec
    mov edi, 1
    lea rsi, [rel s_nl]
    call write_cstr
.vs_no_dump_hdr:

    // Clear first-mapped tracking for origin_to_gpu_offsets check
    mov dword [rel g_first_fid], sidecar.DFG_NONE
    mov dword [rel g_first_line], 0
    mov dword [rel g_first_off], 0

    // Dispatch decoder by gpu_target
    movzx eax, byte [rbx + sidecar.SH_GPU_TARGET]
    cmp eax, sidecar.DFG_GPU_RDNA2
    je .vs_rdna2
    cmp eax, sidecar.DFG_GPU_RDNA3
    je .vs_rdna3
    cmp eax, sidecar.DFG_GPU_IR3
    je .vs_ir3
    cmp eax, sidecar.DFG_GPU_SPIRV10
    je .vs_spirv
    cmp eax, sidecar.DFG_GPU_SHADER_IR
    je .vs_sh_ir
    jmp .vs_e5

.vs_rdna2:
    mov dword [rel g_rarch], rt.RDNA_ARCH_GFX1030
    jmp .vs_rdna_go
.vs_rdna3:
    mov dword [rel g_rarch], rt.RDNA_ARCH_GFX1100
.vs_rdna_go:
    xor ebp, ebp                    // off = 0
.vs_rd_lp:
    cmp rbp, r15
    jae .vs_check_rev
    lea rdi, [rel g_rctx]
    lea rax, [r14 + rbp]
    mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
    mov rax, r15
    sub rax, rbp
    mov qword [rdi + rt.RdnaDecodeCtx.avail], rax
    mov qword [rdi + rt.RdnaDecodeCtx.address], rbp
    mov eax, dword [rel g_rarch]
    mov dword [rdi + rt.RdnaDecodeCtx.arch], eax
    mov dword [rdi + rt.RdnaDecodeCtx.flags], 0
    lea rsi, [rel g_rinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .vs_e10
    movzx r8d, byte [rel g_rinsn + rt.RdnaInsn.length]
    test r8d, r8d
    jz .vs_e10
    // Lookup provenance at (sid, off)
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbp
    call sidecar.gpu_addr_to_origin
    test rax, rax
    jz .vs_e11
    movzx r8d, byte [rel g_rinsn + rt.RdnaInsn.length]
    cmp dword [rax + sidecar.SHRNG_BYTE_OFF], ebp
    jne .vs_e12
    cmp dword [rax + sidecar.SHRNG_BYTE_LEN], r8d
    jne .vs_e13
    // Validate origin or GENERATED
    mov r9d, dword [rax + sidecar.SHRNG_FLAGS]
    test r9d, sidecar.SHRNG_FLG_GENERATED
    jnz .vs_rd_gen
    mov r10d, dword [rax + sidecar.SHRNG_FILE_ID]
    cmp r10, qword [r12 + sidecar.DefoggerView.files_cnt]
    jae .vs_e14
    mov r11d, dword [rax + sidecar.SHRNG_LINE]
    test r11d, r11d
    jz .vs_e14
    inc qword [rel g_tot_mapped]
    cmp dword [rel g_first_fid], sidecar.DFG_NONE
    jne .vs_rd_nx
    mov dword [rel g_first_fid], r10d
    mov dword [rel g_first_line], r11d
    mov dword [rel g_first_off], ebp
    jmp .vs_rd_nx
.vs_rd_gen:
    inc qword [rel g_tot_gen]
.vs_rd_nx:
    inc qword [rel g_tot_insns]
    add rbp, r8
    jmp .vs_rd_lp

.vs_ir3:
    xor ebp, ebp                    // off = 0
.vs_i3_lp:
    cmp rbp, r15
    jae .vs_check_rev
    lea rdi, [rel g_ictx]
    lea rax, [r14 + rbp]
    mov qword [rdi + it.Ir3DecodeCtx.bytes], rax
    mov rax, r15
    sub rax, rbp
    mov qword [rdi + it.Ir3DecodeCtx.avail], rax
    mov qword [rdi + it.Ir3DecodeCtx.address], rbp
    mov dword [rdi + it.Ir3DecodeCtx.flags], 0
    lea rsi, [rel g_iinsn]
    call id.ir3_decode
    test eax, eax
    jnz .vs_e20
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbp
    call sidecar.gpu_addr_to_origin
    test rax, rax
    jz .vs_e21
    cmp dword [rax + sidecar.SHRNG_BYTE_OFF], ebp
    jne .vs_e22
    cmp dword [rax + sidecar.SHRNG_BYTE_LEN], 8
    jne .vs_e23
    mov r9d, dword [rax + sidecar.SHRNG_FLAGS]
    test r9d, sidecar.SHRNG_FLG_GENERATED
    jnz .vs_i3_gen
    mov r10d, dword [rax + sidecar.SHRNG_FILE_ID]
    cmp r10, qword [r12 + sidecar.DefoggerView.files_cnt]
    jae .vs_e24
    mov r11d, dword [rax + sidecar.SHRNG_LINE]
    test r11d, r11d
    jz .vs_e24
    inc qword [rel g_tot_mapped]
    cmp dword [rel g_first_fid], sidecar.DFG_NONE
    jne .vs_i3_nx
    mov dword [rel g_first_fid], r10d
    mov dword [rel g_first_line], r11d
    mov dword [rel g_first_off], ebp
    jmp .vs_i3_nx
.vs_i3_gen:
    inc qword [rel g_tot_gen]
.vs_i3_nx:
    inc qword [rel g_tot_insns]
    add rbp, 8
    jmp .vs_i3_lp

.vs_spirv:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel g_smod]
    call sd.spv_parse_header
    test eax, eax
    jnz .vs_e30
    // Verify 20-byte header at offset 0 is GENERATED
    mov rdi, r12
    mov rsi, r13
    xor edx, edx
    call sidecar.gpu_addr_to_origin
    test rax, rax
    jz .vs_e31
    cmp dword [rax + sidecar.SHRNG_BYTE_OFF], 0
    jne .vs_e31
    cmp dword [rax + sidecar.SHRNG_BYTE_LEN], 20
    jne .vs_e31
    test dword [rax + sidecar.SHRNG_FLAGS], sidecar.SHRNG_FLG_GENERATED
    jz .vs_e31
    inc qword [rel g_tot_gen]
.vs_spv_lp:
    lea rdi, [rel g_smod]
    lea rsi, [rel g_sinsn]
    call sd.spv_next_insn
    cmp eax, st.SPV_EOF
    je .vs_check_rev
    test eax, eax
    jnz .vs_e32
    mov rbp, qword [rel g_sinsn + st.SpvInsn.word_offset]
    shl rbp, 2                      // byte_off
    movzx r8d, word [rel g_sinsn + st.SpvInsn.word_count]
    shl r8d, 2                      // byte_len
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbp
    call sidecar.gpu_addr_to_origin
    test rax, rax
    jz .vs_e33
    movzx r8d, word [rel g_sinsn + st.SpvInsn.word_count]
    shl r8d, 2
    cmp dword [rax + sidecar.SHRNG_BYTE_OFF], ebp
    jne .vs_e34
    cmp dword [rax + sidecar.SHRNG_BYTE_LEN], r8d
    jne .vs_e35
    mov r9d, dword [rax + sidecar.SHRNG_FLAGS]
    test r9d, sidecar.SHRNG_FLG_GENERATED
    jnz .vs_spv_gen
    mov r10d, dword [rax + sidecar.SHRNG_FILE_ID]
    cmp r10, qword [r12 + sidecar.DefoggerView.files_cnt]
    jae .vs_e36
    mov r11d, dword [rax + sidecar.SHRNG_LINE]
    test r11d, r11d
    jz .vs_e36
    inc qword [rel g_tot_mapped]
    cmp dword [rel g_first_fid], sidecar.DFG_NONE
    jne .vs_spv_nx
    mov dword [rel g_first_fid], r10d
    mov dword [rel g_first_line], r11d
    mov dword [rel g_first_off], ebp
    jmp .vs_spv_nx
.vs_spv_gen:
    inc qword [rel g_tot_gen]
.vs_spv_nx:
    inc qword [rel g_tot_insns]
    jmp .vs_spv_lp

.vs_sh_ir:
    xor ebp, ebp
.vs_ir_lp:
    cmp rbp, r15
    jae .vs_check_rev
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbp
    call sidecar.gpu_addr_to_origin
    test rax, rax
    jz .vs_e40
    cmp dword [rax + sidecar.SHRNG_BYTE_OFF], ebp
    jne .vs_e40
    cmp dword [rax + sidecar.SHRNG_BYTE_LEN], 8
    jne .vs_e40
    mov r10d, dword [rax + sidecar.SHRNG_FILE_ID]
    cmp r10, qword [r12 + sidecar.DefoggerView.files_cnt]
    jae .vs_e40
    mov r11d, dword [rax + sidecar.SHRNG_LINE]
    test r11d, r11d
    jz .vs_e40
    inc qword [rel g_tot_mapped]
    inc qword [rel g_tot_insns]
    cmp dword [rel g_first_fid], sidecar.DFG_NONE
    jne .vs_ir_nx
    mov dword [rel g_first_fid], r10d
    mov dword [rel g_first_line], r11d
    mov dword [rel g_first_off], ebp
.vs_ir_nx:
    add rbp, 8
    jmp .vs_ir_lp

.vs_check_rev:
    // Verify origin_to_gpu_offsets finds g_first_off for (g_first_fid, g_first_line)
    mov edx, dword [rel g_first_fid]
    cmp edx, sidecar.DFG_NONE
    je .vs_chk_reg
    mov rdi, r12
    mov rsi, r13
    mov ecx, dword [rel g_first_line]
    lea r8, [rel g_offs]
    mov r9d, 256
    call sidecar.origin_to_gpu_offsets
    test rax, rax
    jz .vs_e50
    // Scan g_offs[0..rax) for g_first_off
    mov r8d, dword [rel g_first_off]
    xor ecx, ecx
    lea r9, [rel g_offs]
.vs_rev_lp:
    cmp rcx, rax
    jae .vs_e51
    cmp dword [r9 + rcx * 4], r8d
    je .vs_chk_reg
    inc rcx
    jmp .vs_rev_lp

.vs_chk_reg:
    // If shader has regs, check gpu_reg_lookup(view, sid, probe_off, 0)
    mov eax, dword [rbx + sidecar.SH_REG_COUNT]
    test eax, eax
    jz .vs_ok
    xor edx, edx
    cmp byte [rbx + sidecar.SH_GPU_TARGET], sidecar.DFG_GPU_SPIRV10
    jne .vs_reg_go
    mov edx, 20
.vs_reg_go:
    mov rdi, r12
    mov rsi, r13
    xor ecx, ecx                    // vreg 0
    call sidecar.gpu_reg_lookup
    test rax, rax
    jz .vs_e52

.vs_ok:
    xor eax, eax
    jmp .vs_ret

.vs_e1:  mov eax, 1
    jmp .vs_ret
.vs_e2:  mov eax, 2
    jmp .vs_ret
.vs_e3:  mov eax, 3
    jmp .vs_ret
.vs_e4:  mov eax, 4
    jmp .vs_ret
.vs_e5:  mov eax, 5
    jmp .vs_ret
.vs_e10: mov eax, 10
    jmp .vs_ret
.vs_e11: mov eax, 11
    jmp .vs_ret
.vs_e12: mov eax, 12
    jmp .vs_ret
.vs_e13: mov eax, 13
    jmp .vs_ret
.vs_e14: mov eax, 14
    jmp .vs_ret
.vs_e20: mov eax, 20
    jmp .vs_ret
.vs_e21: mov eax, 21
    jmp .vs_ret
.vs_e22: mov eax, 22
    jmp .vs_ret
.vs_e23: mov eax, 23
    jmp .vs_ret
.vs_e24: mov eax, 24
    jmp .vs_ret
.vs_e30: mov eax, 30
    jmp .vs_ret
.vs_e31: mov eax, 31
    jmp .vs_ret
.vs_e32: mov eax, 32
    jmp .vs_ret
.vs_e33: mov eax, 33
    jmp .vs_ret
.vs_e34: mov eax, 34
    jmp .vs_ret
.vs_e35: mov eax, 35
    jmp .vs_ret
.vs_e36: mov eax, 36
    jmp .vs_ret
.vs_e40: mov eax, 40
    jmp .vs_ret
.vs_e50: mov eax, 50
    jmp .vs_ret
.vs_e51: mov eax, 51
    jmp .vs_ret
.vs_e52: mov eax, 52
.vs_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// mmap_file(rdi=path_cstr) -> (rax=ptr or 0, rdx=size)
// ============================================================================
align 16
mmap_file:
    sub rsp, 152
    // openat(AT_FDCWD, path, O_RDONLY, 0)
    mov eax, sys.SYS_OPENAT
    mov rsi, rdi
    mov edi, -100
    xor edx, edx
    xor r10d, r10d
    syscall
    test rax, rax
    js .mf_fail
    mov r8, rax                     // fd

    // fstat(fd, rsp)
    mov eax, sys.SYS_FSTAT
    mov rdi, r8
    mov rsi, rsp
    syscall
    test rax, rax
    js .mf_close_fail
    mov r9, qword [rsp + 48]        // st_size
    test r9, r9
    jz .mf_close_fail

    // mmap(0, size, PROT_READ, MAP_PRIVATE, fd, 0)
    mov eax, sys.SYS_MMAP
    xor edi, edi
    mov rsi, r9
    mov edx, 1                      // PROT_READ
    mov r10d, 2                     // MAP_PRIVATE
    xor r9d, r9d                    // offset = 0 (r8 still holds fd!)
    syscall
    push rax
    mov eax, sys.SYS_CLOSE
    mov rdi, r8
    syscall
    pop rax
    mov rdx, qword [rsp + 48]       // st_size
    cmp rax, -4096
    jae .mf_fail
    add rsp, 152
    ret

.mf_close_fail:
    mov eax, sys.SYS_CLOSE
    mov rdi, r8
    syscall
.mf_fail:
    xor eax, eax
    xor edx, edx
    add rsp, 152
    ret

// ============================================================================
// write_cstr(rdi=fd, rsi=cstr)
// ============================================================================
align 16
write_cstr:
    xor edx, edx
.wc_len:
    cmp byte [rsi + rdx], 0
    je .wc_go
    inc rdx
    jmp .wc_len
.wc_go:
    test rdx, rdx
    jz .wc_ret
    mov eax, sys.SYS_WRITE
    syscall
.wc_ret:
    ret

// ============================================================================
// write_u64_dec(rdi=fd, rsi=val)
// ============================================================================
align 16
write_u64_dec:
    sub rsp, 40
    mov r8, rdi                     // fd
    mov rax, rsi                    // val
    lea r9, [rsp + 32]
    mov byte [r9], 0
    mov ecx, 10
    test rax, rax
    jnz .wd_lp
    dec r9
    mov byte [r9], '0'
    jmp .wd_wr
.wd_lp:
    test rax, rax
    jz .wd_wr
    xor edx, edx
    div rcx
    add dl, '0'
    dec r9
    mov byte [r9], dl
    jmp .wd_lp
.wd_wr:
    lea rdx, [rsp + 32]
    sub rdx, r9
    mov rdi, r8
    mov rsi, r9
    mov eax, sys.SYS_WRITE
    syscall
    add rsp, 40
    ret

// ---- Emitted Library Regions ----
emit sidecar.text
emit rtbl.rodata
emit rd.text
emit itbl.rodata
emit id.text
emit stbl.rodata
emit sd.text

s_usage:     byte "usage: harness <bin> <dfg> | --check-reject <dfg> | --dump <bin> <dfg>", 10, 0
s_io_err:    byte "error: failed to open/mmap input file", 10, 0
s_parse_err: byte "error: sidecar.parse failed", 10, 0
s_rej_ok:    byte "REJECTED_OK", 10, 0
s_rej_fail:  byte "error: corrupt dfg was unexpectedly accepted", 10, 0
s_sh_fail:   byte "error: verify_shader failed code=", 0
s_ok_sh:     byte "OK shaders=", 0
s_ok_in:     byte " insns=", 0
s_ok_mp:     byte " mapped=", 0
s_ok_gn:     byte " generated=", 0
s_ok_rg:     byte " regs=", 0
s_sh_pfx:    byte "SHADER ", 0
s_sp_tgt:    byte " target=", 0
s_sp_sz:     byte " size=", 0
s_nl:        byte 10, 0

align 16
text_end:

align 4096
rw_start:
align 16
g_view:       fill sidecar.DefoggerView.SIZE, 0
g_rctx:       fill rt.RdnaDecodeCtx.SIZE, 0
g_rinsn:      fill rt.RdnaInsn.SIZE, 0
g_ictx:       fill it.Ir3DecodeCtx.SIZE, 0
g_iinsn:      fill it.Ir3Insn.SIZE, 0
g_smod:       fill st.SpvModule.SIZE, 0
g_sinsn:      fill st.SpvInsn.SIZE, 0
g_bin_ptr:    qword 0
g_bin_len:    qword 0
g_dfg_ptr:   qword 0
g_dfg_len:   qword 0
g_tot_insns:  qword 0
g_tot_mapped: qword 0
g_tot_gen:    qword 0
g_tot_regs:   qword 0
g_dump:       dword 0
g_rarch:      dword 0
g_first_fid:  dword 0
g_first_line: dword 0
g_first_off:  dword 0
g_offs:       fill 1024, 0
file_end:
mem_end:
