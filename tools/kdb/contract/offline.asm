// tools/kdb/contract/offline.asm — Layer 2: Offline KTR v1 Trace Runtime Contract Validator
// Validates KTR v1 header + CRC32C chunks, replays KTR_CHUNK_REG_IMAGE snapshots against
// KDBG v1 + optional binary image for exact stack_max, GP/SIMD/flags preservation,
// output definedness, and CPU tier checks.
// Dependencies: contract/{types,engine}.asm, provenance/kdbg.asm, trace/{format,crc}.asm,
//               platform/linux/io.asm, std/mem.asm
// Regions: text, bss

import "types.asm" as ct
import "engine.asm" as eng
import "../provenance/kdbg.asm" as kdbg
import "../trace/format.asm" as kfmt
import "../trace/crc.asm" as kcrc
import "../platform/linux/io.asm" as io
import "std/mem.asm" as mem

if_arch x86
    bits 64
end

OFF_KTR_MAX = 4194304           // 4 MiB offline trace buffer

if_arch x86_64
    contract ct_offline_run
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 3104
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// ct_offline_run(rdi=ContractEngine*, rsi=KdbgView*, rdx=ktr_path, rcx=bin_buf_or_0, r8=bin_len, r9=ContractOpts*) -> rax=0_ok_or_-1
// opts.work_buf must point to a caller-owned OFF_KTR_MAX-byte buffer.
ct_offline_run:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 624
    // Stack layout:
    //   [rsp+0..127]   temp header copy for CRC check (128B)
    //   [rsp+128..207] EntryParams (80B)
    //   [rsp+208..279] ExitParams (72B)
    //   [rsp+280]      bin_buf
    //   [rsp+288]      bin_len
    //   [rsp+296]      opts*
    //   [rsp+304]      last_rip
    //   [rsp+312]      ktr_len
    //   [rsp+320]      cur_off
    //   [rsp+328]      chunk_end
    //   [rsp+336]      ktr_buf
    //   [rsp+352..607] gp_a64 (256B: x0..x30 + sp)

    mov rbx, rdi                // ContractEngine*
    mov r12, rsi                // KdbgView*
    mov qword [rsp + 280], rcx  // bin_buf
    mov qword [rsp + 288], r8   // bin_len
    mov qword [rsp + 296], r9   // opts*
    mov qword [rsp + 304], 0    // last_rip

    mov rax, qword [r9 + ct.ContractOpts.work_buf]
    test rax, rax
    jz .or_err
    mov qword [rsp + 336], rax  // ktr_buf

    mov dword [rbx + ct.ContractEngine.mode_exact], 1
    mov rax, qword [r9 + ct.ContractOpts.load_bias]
    mov qword [rbx + ct.ContractEngine.load_bias], rax

    // Read KTR file into ktr_buf
    mov rdi, rdx                // ktr_path
    mov rsi, qword [rsp + 336]
    mov edx, OFF_KTR_MAX
    call io.read_file
    test rdx, rdx
    jz .or_err
    cmp rax, kfmt.KtrFileHeader.SIZE
    jb .or_err
    mov qword [rsp + 312], rax  // ktr_len

    // Validate KtrFileHeader magic, version, header_bytes, CRC32C
    mov rsi, qword [rsp + 336]
    cmp dword [rsi + kfmt.KtrFileHeader.magic], kfmt.KTR_FILE_MAGIC
    jne .or_err
    cmp word  [rsi + kfmt.KtrFileHeader.version_major], kfmt.KTR_VERSION_MAJOR
    jne .or_err
    cmp dword [rsi + kfmt.KtrFileHeader.header_bytes], kfmt.KtrFileHeader.SIZE
    jne .or_err

    // Verify header CRC32C
    mov rdi, rsp
    mov edx, kfmt.KtrFileHeader.SIZE
    call mem.copy
    mov r14d, dword [rsp + kfmt.KtrFileHeader.header_crc32c]
    mov dword [rsp + kfmt.KtrFileHeader.header_crc32c], 0
    xor edi, edi
    mov rsi, rsp
    mov edx, kfmt.KtrFileHeader.SIZE
    call kcrc.crc32c
    cmp eax, r14d
    jne .or_err

    mov qword [rsp + 320], kfmt.KtrFileHeader.SIZE // cur_off = 128

    // ---- Chunk Loop ----
.or_chunk_lp:
    mov rax, qword [rsp + 320]
    lea rcx, [rax + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    cmp rcx, qword [rsp + 312]
    ja .or_eof

    mov r13, qword [rsp + 336]
    add r13, rax                // r13 = KtrChunkHeader*
    cmp dword [r13 + kfmt.KtrChunkHeader.magic], kfmt.KTR_CHUNK_MAGIC
    jne .or_eof
    cmp word  [r13 + kfmt.KtrChunkHeader.header_bytes], kfmt.KtrChunkHeader.SIZE
    jne .or_eof

    // Compute aligned payload + total_chunk_bytes
    mov r14, qword [r13 + kfmt.KtrChunkHeader.stored_bytes]
    lea r15, [r14 + 7]
    and r15, -8                 // aligned_stored
    lea rcx, [r15 + kfmt.KtrChunkHeader.SIZE + kfmt.KtrChunkTrailer.SIZE]
    mov rdx, qword [rsp + 320]
    add rdx, rcx
    cmp rdx, qword [rsp + 312]
    ja .or_eof

    // Validate payload CRC32C and trailer magic
    lea rdi, [r13 + kfmt.KtrChunkHeader.SIZE + r15] // KtrChunkTrailer*
    cmp dword [rdi + kfmt.KtrChunkTrailer.trailer_magic], kfmt.KTR_TRAILER_MAGIC
    jne .or_eof
    mov eax, dword [r13 + kfmt.KtrChunkHeader.payload_crc32c]
    cmp dword [rdi + kfmt.KtrChunkTrailer.payload_crc32c], eax
    jne .or_eof

    push rdx                    // next_chunk_off
    push r14                    // stored_bytes
    xor edi, edi
    lea rsi, [r13 + kfmt.KtrChunkHeader.SIZE]
    mov rdx, r14
    call kcrc.crc32c
    pop r14
    pop rdx
    cmp eax, dword [r13 + kfmt.KtrChunkHeader.payload_crc32c]
    jne .or_eof

    // Advance cur_off for next iteration
    mov qword [rsp + 320], rdx

    // Only process KTR_CHUNK_REG_IMAGE
    movzx eax, word [r13 + kfmt.KtrChunkHeader.kind]
    cmp eax, kfmt.KTR_CHUNK_REG_IMAGE
    jne .or_chunk_lp

    // Iterate over KtrRegSnapX64 records in payload
    lea r15, [r13 + kfmt.KtrChunkHeader.SIZE]
    lea rax, [r15 + r14]
    mov qword [rsp + 328], rax  // payload_end
    mov r13, r15                // snap_ptr

.or_snap_lp:
    lea rax, [r13 + 4]
    cmp rax, qword [rsp + 328]
    ja .or_chunk_lp

    cmp dword [r13 + 0], ct.KTR_REG_A64_MAGIC
    je .or_snap_a64

    lea rax, [r13 + ct.KtrRegSnapX64.SIZE]
    cmp rax, qword [rsp + 328]
    ja .or_chunk_lp

    cmp dword [r13 + ct.KtrRegSnapX64.magic], ct.KTR_REG_X64_MAGIC
    jne .or_snap_nx

    mov r14, qword [r13 + ct.KtrRegSnapX64.rip]
    mov r15, qword [r13 + ct.KtrRegSnapX64.gp + 4*8] // rsp
    mov qword [rsp + 304], r14  // last_rip

    // 1. Check return address match first (even when stack_net != 0!)
.or_chk_ret:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_find_matching_act
    test rax, rax
    js .or_chk_unwind

    push rax                    // act_slot
    lea rdi, [rsp + 208 + 8]    // ExitParams
    mov esi, eng.ExitParams.SIZE
    call mem.zero
    mov qword [rsp + 208 + 8 + eng.ExitParams.exit_pc], r14
    mov rax, qword [r13 + ct.KtrRegSnapX64.rflags]
    mov qword [rsp + 208 + 8 + eng.ExitParams.rflags], rax
    lea rax, [r13 + ct.KtrRegSnapX64.gp]
    mov qword [rsp + 208 + 8 + eng.ExitParams.gp_ptr], rax
    test dword [r13 + ct.KtrRegSnapX64.flags], 1
    jz .or_do_exit
    lea rax, [r13 + ct.KtrRegSnapX64.xmm]
    mov qword [rsp + 208 + 8 + eng.ExitParams.xmm_raw_ptr], rax
.or_do_exit:
    pop rsi                     // act_slot
    mov rdi, rbx
    lea rdx, [rsp + 208]
    call eng.ct_on_exit
    jmp .or_chk_ret

    // 2. Check stack unwind / longjmp
.or_chk_unwind:
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r14
    call eng.ct_on_unwind

    // 3. Check contracted symbol entry
.or_chk_entry:
    mov rdi, r12                // KdbgView*
    xor esi, esi                // section_id = 0
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .or_do_step
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    cmp qword [rax + kdbg.SYM_ADDR], rcx
    jne .or_do_step

    mov rcx, rax                // sym*
    mov rdi, r12
    mov rsi, rcx
    push rcx
    call kdbg.contract_by_sym
    pop rcx
    test rax, rax
    jz .or_do_step

    push rax                    // [rsp] = contract_ptr
    mov rax, rcx
    sub rax, qword [r12 + kdbg.KdbgView.syms_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_SYM_SZ
    div rcx
    mov r8, rax                 // sym_id

    mov rcx, qword [rsp + 296 + 8]
    mov edx, dword [rcx + ct.ContractOpts.filter_sym]
    cmp edx, kdbg.KDBG_NONE
    je .or_en_ok
    cmp r8d, edx
    je .or_en_ok
    pop rax
    jmp .or_do_step

.or_en_ok:
    mov rax, qword [rsp]        // contract_ptr
    sub rax, qword [r12 + kdbg.KdbgView.contracts_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_CONTRACT_SZ
    div rcx
    mov r9, rax                 // contract_idx

    push r8
    push r9
    lea rdi, [rsp + 128 + 24]
    mov esi, eng.EntryParams.SIZE
    call mem.zero
    pop r9
    pop r8
    pop rax                     // contract_ptr

    mov dword [rsp + 128 + eng.EntryParams.sym_id], r8d
    mov dword [rsp + 128 + eng.EntryParams.contract_idx], r9d
    mov qword [rsp + 128 + eng.EntryParams.contract_ptr], rax
    mov qword [rsp + 128 + eng.EntryParams.entry_va], r14
    mov rax, qword [r13 + ct.KtrRegSnapX64.ret_addr]
    mov qword [rsp + 128 + eng.EntryParams.ret_addr], rax
    mov rax, qword [r13 + ct.KtrRegSnapX64.rflags]
    mov qword [rsp + 128 + eng.EntryParams.rflags], rax
    lea rax, [r13 + ct.KtrRegSnapX64.gp]
    mov qword [rsp + 128 + eng.EntryParams.gp_ptr], rax
    test dword [r13 + ct.KtrRegSnapX64.flags], 1
    jz .or_call_en
    lea rax, [r13 + ct.KtrRegSnapX64.xmm]
    mov qword [rsp + 128 + eng.EntryParams.xmm_raw_ptr], rax
.or_call_en:
    mov rdi, rbx
    lea rsi, [rsp + 128]
    call eng.ct_on_entry

    // 4. Step active activations (exact min_rsp + decode instruction)
.or_do_step:
    mov rax, qword [rsp + 280]  // bin_buf
    test rax, rax
    jz .or_no_bytes
    mov rdi, r12
    xor esi, esi                // section_id = 0
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.addr_to_range
    test rax, rax
    jz .or_no_bytes
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    sub rcx, qword [rax + kdbg.RNG_ADDR]
    add rcx, qword [rax + kdbg.RNG_FOFF]
    cmp rcx, qword [rsp + 288]  // bin_len
    jae .or_no_bytes
    mov r8, qword [rsp + 288]
    sub r8, rcx
    cmp r8, 15
    jbe .or_ptr_ok
    mov r8d, 15
.or_ptr_ok:
    add rcx, qword [rsp + 280]
    jmp .or_call_step
.or_no_bytes:
    xor ecx, ecx
    xor r8d, r8d

.or_call_step:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_on_step

.or_snap_nx:
    add r13, ct.KtrRegSnapX64.SIZE
    jmp .or_snap_lp

.or_snap_a64:
    lea rax, [r13 + ct.KtrRegSnapA64.SIZE]
    cmp rax, qword [rsp + 328]
    ja .or_chunk_lp

    mov dword [rbx + ct.ContractEngine.arch], ct.CT_ARCH_AARCH64
    // Build gp_a64[0..30] = snap.x[0..30], gp_a64[31] = snap.sp at [rsp+352]
    lea rdi, [rsp + 352]
    lea rsi, [r13 + ct.KtrRegSnapA64.x]
    mov edx, 248
    call mem.copy
    mov r14, qword [r13 + ct.KtrRegSnapA64.pc]
    mov r15, qword [r13 + ct.KtrRegSnapA64.sp]
    mov qword [rsp + 352 + 31*8], r15
    mov qword [rsp + 304], r14  // last_rip

    // 1. Check return address match
.or_a64_chk_ret:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_find_matching_act
    test rax, rax
    js .or_a64_chk_unwind

    push rax                    // act_slot
    lea rdi, [rsp + 208 + 8]    // ExitParams
    mov esi, eng.ExitParams.SIZE
    call mem.zero
    mov qword [rsp + 208 + 8 + eng.ExitParams.exit_pc], r14
    mov rax, qword [r13 + ct.KtrRegSnapA64.cpsr]
    mov qword [rsp + 208 + 8 + eng.ExitParams.rflags], rax
    lea rax, [rsp + 352 + 8]    // &gp_a64
    mov qword [rsp + 208 + 8 + eng.ExitParams.gp_ptr], rax
    pop rsi                     // act_slot
    mov rdi, rbx
    lea rdx, [rsp + 208]
    call eng.ct_on_exit
    jmp .or_a64_chk_ret

    // 2. Check stack unwind / longjmp
.or_a64_chk_unwind:
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r14
    call eng.ct_on_unwind

    // 3. Check contracted symbol entry
    mov rdi, r12                // KdbgView*
    xor esi, esi                // section_id = 0
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.find_sym_by_addr
    test rax, rax
    jz .or_a64_step
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    cmp qword [rax + kdbg.SYM_ADDR], rcx
    jne .or_a64_step

    mov rcx, rax                // sym*
    mov rdi, r12
    mov rsi, rcx
    push rcx
    call kdbg.contract_by_sym
    pop rcx
    test rax, rax
    jz .or_a64_step

    push rax                    // [rsp] = contract_ptr
    mov rax, rcx
    sub rax, qword [r12 + kdbg.KdbgView.syms_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_SYM_SZ
    div rcx
    mov r8, rax                 // sym_id

    mov rcx, qword [rsp + 296 + 8]
    mov edx, dword [rcx + ct.ContractOpts.filter_sym]
    cmp edx, kdbg.KDBG_NONE
    je .or_a64_en_ok
    cmp r8d, edx
    je .or_a64_en_ok
    pop rax
    jmp .or_a64_step

.or_a64_en_ok:
    mov rax, qword [rsp]        // contract_ptr
    sub rax, qword [r12 + kdbg.KdbgView.contracts_ptr]
    xor edx, edx
    mov ecx, kdbg.KDBG_CONTRACT_SZ
    div rcx
    mov r9, rax                 // contract_idx

    push r8
    push r9
    lea rdi, [rsp + 128 + 24]
    mov esi, eng.EntryParams.SIZE
    call mem.zero
    pop r9
    pop r8
    pop rax                     // contract_ptr

    mov dword [rsp + 128 + eng.EntryParams.sym_id], r8d
    mov dword [rsp + 128 + eng.EntryParams.contract_idx], r9d
    mov qword [rsp + 128 + eng.EntryParams.contract_ptr], rax
    mov qword [rsp + 128 + eng.EntryParams.entry_va], r14
    mov rax, qword [r13 + ct.KtrRegSnapA64.x + 30*8] // x30 (LR)
    mov qword [rsp + 128 + eng.EntryParams.ret_addr], rax
    mov rax, qword [r13 + ct.KtrRegSnapA64.cpsr]
    mov qword [rsp + 128 + eng.EntryParams.rflags], rax
    lea rax, [rsp + 352]        // &gp_a64
    mov qword [rsp + 128 + eng.EntryParams.gp_ptr], rax
    mov rdi, rbx
    lea rsi, [rsp + 128]
    call eng.ct_on_entry

    // 4. Step active activations (exact min_rsp + A64 decode for tier & output dataflow)
.or_a64_step:
    mov rax, qword [rsp + 280]  // bin_buf
    test rax, rax
    jz .or_a64_nobytes
    mov rdi, r12
    xor esi, esi
    mov rdx, r14
    sub rdx, qword [rbx + ct.ContractEngine.load_bias]
    call kdbg.addr_to_range
    test rax, rax
    jz .or_a64_nobytes
    mov rcx, r14
    sub rcx, qword [rbx + ct.ContractEngine.load_bias]
    sub rcx, qword [rax + kdbg.RNG_ADDR]
    add rcx, qword [rax + kdbg.RNG_FOFF]
    lea rdx, [rcx + 4]
    cmp rdx, qword [rsp + 288]
    ja .or_a64_nobytes
    add rcx, qword [rsp + 280]
    mov r8d, 4
    jmp .or_a64_call_step
.or_a64_nobytes:
    xor ecx, ecx
    xor r8d, r8d
.or_a64_call_step:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call eng.ct_on_step

    add r13, ct.KtrRegSnapA64.SIZE
    jmp .or_snap_lp

.or_eof:
    mov rdi, rbx
    mov esi, 1
    mov rdx, qword [rsp + 304]
    call eng.ct_finalize
    xor eax, eax
    jmp .or_ret

.or_err:
    mov rax, -1
.or_ret:
    add rsp, 624
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
