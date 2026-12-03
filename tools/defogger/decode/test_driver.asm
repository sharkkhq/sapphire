// tools/defogger/decode/test_driver.asm — Native x86-64 Kyogre ELF Test Driver & Offline PM4 Decoder CLI
// Compiles cleanly with `./kyogre build --target sysv_x64 -I <khd_dir> tools/defogger/decode/test_driver.asm -o khd_driver`.
// Zero GPU/DRM/device access. 100% offline.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/fmt.asm" as fmt
import "tools/defogger/desc/schema.asm" as khd
import "tools/defogger/desc/lookup.asm" as klook
import "tools/defogger/decode/pm4.asm" as dec

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ============================================================================
// Entry Point (_start)
// ============================================================================
_start:
    // Linux x86-64 initial stack: [rsp]=argc, [rsp+8]=argv[0], [rsp+16]=argv[1]...
    mov rbx, [rsp]                          // argc
    mov r12, [rsp + 16]                     // argv[1] (valid when argc >= 2)
    and rsp, -16

    cmp rbx, 2
    jb .run_selftest

    // Compare argv[1] against mode strings
    mov rdi, r12
    lea rsi, [m_selftest]
    call streq
    test eax, eax
    jnz .run_selftest

    mov rdi, r12
    lea rsi, [m_amd_all]
    call streq
    test eax, eax
    jnz .mode_amd_all

    mov rdi, r12
    lea rsi, [m_amd_sym]
    call streq
    test eax, eax
    jnz .mode_amd_sym

    mov rdi, r12
    lea rsi, [m_amd_bits]
    call streq
    test eax, eax
    jnz .mode_amd_bits

    mov rdi, r12
    lea rsi, [m_amd_raw]
    call streq
    test eax, eax
    jnz .mode_amd_raw

    mov rdi, r12
    lea rsi, [m_amd_gfx11]
    call streq
    test eax, eax
    jnz .mode_amd_gfx11

    mov rdi, r12
    lea rsi, [m_adr_all]
    call streq
    test eax, eax
    jnz .mode_adr_all

    mov rdi, r12
    lea rsi, [m_adr_sym]
    call streq
    test eax, eax
    jnz .mode_adr_sym

    mov rdi, r12
    lea rsi, [m_adr_bits]
    call streq
    test eax, eax
    jnz .mode_adr_bits

    mov rdi, r12
    lea rsi, [m_adr_raw]
    call streq
    test eax, eax
    jnz .mode_adr_raw

    lea rdi, [err_usage]
    call print_cstr
    mov edi, 2
    call linux.exit

.mode_amd_all:
    mov edi, khd.KHD_VENDOR_AMD
    mov esi, khd.KHD_GEN_AMD_GFX103
    mov edx, dec.PM4_VIEW_ALL
    jmp .decode_stdin
.mode_amd_sym:
    mov edi, khd.KHD_VENDOR_AMD
    mov esi, khd.KHD_GEN_AMD_GFX103
    mov edx, dec.PM4_VIEW_SYMBOLIC
    jmp .decode_stdin
.mode_amd_bits:
    mov edi, khd.KHD_VENDOR_AMD
    mov esi, khd.KHD_GEN_AMD_GFX103
    mov edx, dec.PM4_VIEW_BITFIELD
    jmp .decode_stdin
.mode_amd_raw:
    mov edi, khd.KHD_VENDOR_AMD
    mov esi, khd.KHD_GEN_AMD_GFX103
    mov edx, dec.PM4_VIEW_RAW
    jmp .decode_stdin
.mode_amd_gfx11:
    mov edi, khd.KHD_VENDOR_AMD
    mov esi, khd.KHD_GEN_AMD_GFX11
    mov edx, dec.PM4_VIEW_SYMBOLIC
    jmp .decode_stdin
.mode_adr_all:
    mov edi, khd.KHD_VENDOR_QCOM
    mov esi, khd.KHD_GEN_ADRENO_A7XX
    mov edx, dec.PM4_VIEW_ALL
    jmp .decode_stdin
.mode_adr_sym:
    mov edi, khd.KHD_VENDOR_QCOM
    mov esi, khd.KHD_GEN_ADRENO_A7XX
    mov edx, dec.PM4_VIEW_SYMBOLIC
    jmp .decode_stdin
.mode_adr_bits:
    mov edi, khd.KHD_VENDOR_QCOM
    mov esi, khd.KHD_GEN_ADRENO_A7XX
    mov edx, dec.PM4_VIEW_BITFIELD
    jmp .decode_stdin
.mode_adr_raw:
    mov edi, khd.KHD_VENDOR_QCOM
    mov esi, khd.KHD_GEN_ADRENO_A7XX
    mov edx, dec.PM4_VIEW_RAW
    // fall through to .decode_stdin

.decode_stdin:
    push rdi
    push rsi
    push rdx
    // Read all stdin into in_buf (cap 65536)
    xor r13d, r13d
.rd_loop:
    mov edx, 65536
    sub rdx, r13
    jz .rd_done
    xor edi, edi                            // fd = 0 (stdin)
    lea rsi, [in_buf]
    add rsi, r13
    call linux.read
    test rax, rax
    jle .rd_done
    add r13, rax
    jmp .rd_loop
.rd_done:
    pop rdx                                 // view_mask
    pop rsi                                 // gen_mask
    pop rdi                                 // vendor

    lea rbx, [opts_buf]
    cmp edi, khd.KHD_VENDOR_QCOM
    je .use_adr_khd
    lea rax, [amd_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov rax, amd_khd_end - amd_khd_bin
    mov [rbx + dec.Pm4DecodeOpts.khd_len], rax
    jmp .khd_set
.use_adr_khd:
    lea rax, [adreno_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov rax, adreno_khd_end - adreno_khd_bin
    mov [rbx + dec.Pm4DecodeOpts.khd_len], rax
.khd_set:
    mov [rbx + dec.Pm4DecodeOpts.vendor], edi
    mov [rbx + dec.Pm4DecodeOpts.gen_mask], esi
    mov [rbx + dec.Pm4DecodeOpts.view_mask], edx
    mov dword [rbx + dec.Pm4DecodeOpts.max_ib_depth], 4
    mov qword [rbx + dec.Pm4DecodeOpts.ib_resolver], 0
    mov qword [rbx + dec.Pm4DecodeOpts.ib_ctx], 0
    mov qword [rbx + dec.Pm4DecodeOpts.reserved], 0

    mov rdi, rbx
    lea rsi, [in_buf]
    mov rdx, r13
    lea rcx, [out_buf]
    mov r8d, 262144
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp rax, 0
    jl .cli_fail

    // Write decoded output to stdout
    mov edi, 1
    lea rsi, [out_buf]
    mov rdx, [stats_buf + dec.Pm4DecodeStats.bytes_written]
    call linux.write_all
    xor edi, edi
    call linux.exit
.cli_fail:
    lea rdi, [err_decode]
    call print_cstr
    mov edi, 1
    call linux.exit

// ============================================================================
// Self-Test & Deterministic Fuzz Suite
// ============================================================================
.run_selftest:
    // --- Test 1: Validate compiled AMD & Adreno KHD tables ---
    lea rdi, [amd_khd_bin]
    mov rsi, amd_khd_end - amd_khd_bin
    call klook.khd_validate
    test eax, eax
    jnz .fail_t1
    lea rdi, [adreno_khd_bin]
    mov rsi, adreno_khd_end - adreno_khd_bin
    call klook.khd_validate
    test eax, eax
    jnz .fail_t1
    // Negative validation checks
    xor edi, edi
    mov esi, 64
    call klook.khd_validate
    cmp eax, khd.KHD_ERR_NULL
    jne .fail_t1
    lea rdi, [bad_magic_khd]
    mov esi, 32
    call klook.khd_validate
    cmp eax, khd.KHD_ERR_BAD_MAGIC
    jne .fail_t1
    lea rdi, [p_t1]
    call print_cstr

    // --- Test 2: O(log n) register & opcode lookups + generation guards ---
    // AMD SH COMPUTE_PGM_RSRC1 @ 0xb848
    lea rdi, [amd_khd_bin]
    mov esi, khd.KHD_SPACE_AMD_SH
    mov edx, 0xb848
    mov ecx, khd.KHD_GEN_AMD_GFX103
    call klook.khd_find_reg
    test rax, rax
    jz .fail_t2
    // AMD CONTEXT CB_COLOR0_BASE @ 0x28c60
    lea rdi, [amd_khd_bin]
    mov esi, khd.KHD_SPACE_AMD_CONTEXT
    mov edx, 0x28c60
    mov ecx, khd.KHD_GEN_AMD_GFX103
    call klook.khd_find_reg
    test rax, rax
    jz .fail_t2
    // AMD unknown register @ 0xbeef -> 0
    lea rdi, [amd_khd_bin]
    mov esi, khd.KHD_SPACE_AMD_SH
    mov edx, 0xbeef
    mov ecx, khd.KHD_GEN_AMD_GFX103
    call klook.khd_find_reg
    test rax, rax
    jnz .fail_t2
    // Adreno SP_CS_CNTL_0 @ 0xa9b0
    lea rdi, [adreno_khd_bin]
    mov esi, khd.KHD_SPACE_ADRENO_REG
    mov edx, 0xa9b0
    mov ecx, khd.KHD_GEN_ADRENO_A7XX
    call klook.khd_find_reg
    test rax, rax
    jz .fail_t2
    // Generation guard: PKT3_SET_CONTEXT_REG_PAIRS (0xb8) is gfx11-only!
    lea rdi, [amd_khd_bin]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, 0xb8
    mov ecx, khd.KHD_GEN_AMD_GFX103
    call klook.khd_find_opcode
    test rax, rax
    jnz .fail_t2                            // must NOT match gfx10.3
    lea rdi, [amd_khd_bin]
    mov esi, khd.KHD_FAM_AMD_TYPE3
    mov edx, 0xb8
    mov ecx, khd.KHD_GEN_AMD_GFX11
    call klook.khd_find_opcode
    test rax, rax
    jz .fail_t2                             // MUST match gfx11
    lea rdi, [p_t2]
    call print_cstr

    // --- Test 3: Nested IB resolution (depth 2: root -> IB1 -> IB2) ---
    lea rbx, [opts_buf]
    lea rax, [amd_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov rax, amd_khd_end - amd_khd_bin
    mov [rbx + dec.Pm4DecodeOpts.khd_len], rax
    mov dword [rbx + dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_AMD
    mov dword [rbx + dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_AMD_GFX103
    mov dword [rbx + dec.Pm4DecodeOpts.view_mask], dec.PM4_VIEW_ALL
    mov dword [rbx + dec.Pm4DecodeOpts.max_ib_depth], 4
    lea rax, [test_ib_resolver]
    mov [rbx + dec.Pm4DecodeOpts.ib_resolver], rax
    mov qword [rbx + dec.Pm4DecodeOpts.ib_ctx], 0

    mov rdi, rbx
    lea rsi, [ib_root_stream]
    mov edx, ib_root_stream_end - ib_root_stream
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    test eax, eax
    jnz .fail_t3
    cmp dword [stats_buf + dec.Pm4DecodeStats.ib_followed], 2
    jne .fail_t3
    cmp dword [stats_buf + dec.Pm4DecodeStats.ib_cycles], 0
    jne .fail_t3
    lea rdi, [p_t3]
    call print_cstr

    // --- Test 4: IB cycle detection (root -> IB_CYCLE -> IB_CYCLE) ---
    mov rdi, rbx
    lea rsi, [ib_cycle_root]
    mov edx, ib_cycle_root_end - ib_cycle_root
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t4
    cmp dword [stats_buf + dec.Pm4DecodeStats.ib_cycles], 1
    jne .fail_t4
    lea rdi, [p_t4]
    call print_cstr

    // --- Test 5: IB max depth limit (max_ib_depth=1 on depth-2 chain) ---
    mov dword [rbx + dec.Pm4DecodeOpts.max_ib_depth], 1
    mov rdi, rbx
    lea rsi, [ib_root_stream]
    mov edx, ib_root_stream_end - ib_root_stream
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t5
    cmp dword [stats_buf + dec.Pm4DecodeStats.ib_depth_hits], 1
    jne .fail_t5
    lea rdi, [p_t5]
    call print_cstr

    // --- Test 6: Unknown opcode + undescribed register + Type-2 filler + Type-1 error ---
    mov dword [rbx + dec.Pm4DecodeOpts.max_ib_depth], 4
    mov qword [rbx + dec.Pm4DecodeOpts.ib_resolver], 0
    mov rdi, rbx
    lea rsi, [amd_edge_stream]
    mov edx, amd_edge_stream_end - amd_edge_stream
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t6
    cmp dword [stats_buf + dec.Pm4DecodeStats.undescribed_ops], 1
    jne .fail_t6
    cmp dword [stats_buf + dec.Pm4DecodeStats.undescribed_regs], 1
    jne .fail_t6
    cmp dword [stats_buf + dec.Pm4DecodeStats.packets_err], 1
    jne .fail_t6
    lea rdi, [p_t6]
    call print_cstr

    // --- Test 7: Adreno parity & reserved-bit error detection (6 distinct error forms) ---
    lea rax, [adreno_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov rax, adreno_khd_end - adreno_khd_bin
    mov [rbx + dec.Pm4DecodeOpts.khd_len], rax
    mov dword [rbx + dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_QCOM
    mov dword [rbx + dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_ADRENO_A7XX
    mov dword [rbx + dec.Pm4DecodeOpts.view_mask], dec.PM4_VIEW_ALL

    mov rdi, rbx
    lea rsi, [adreno_bad_parity_stream]
    mov edx, adreno_bad_parity_stream_end - adreno_bad_parity_stream
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t7
    cmp dword [stats_buf + dec.Pm4DecodeStats.parity_errs], 6
    jne .fail_t7
    lea rdi, [p_t7]
    call print_cstr

    // --- Test 8: Truncated packet & unaligned tail (zero over-read) ---
    mov rdi, rbx
    lea rsi, [trunc_stream]
    mov edx, 7                              // 1 header claiming 4 dwords + 3 unaligned bytes
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t8
    cmp dword [stats_buf + dec.Pm4DecodeStats.packets_err], 1
    jne .fail_t8
    lea rdi, [p_t8]
    call print_cstr

    // --- Test 9: Deterministic PRNG malformed fuzz suite (256 AMD + 256 Adreno) ---
    // xorshift64 seed = 0x517cc1b727220a95
    mov r12, 0x517cc1b727220a95
    xor r13d, r13d                          // iter = 0..511
.fuzz_loop:
    cmp r13d, 512
    jae .fuzz_done
    // Pick length in [0, 128]
    mov rax, r12
    mov rcx, rax
    shl rcx, 13
    xor rax, rcx
    mov rcx, rax
    shr rcx, 7
    xor rax, rcx
    mov rcx, rax
    shl rcx, 17
    xor rax, rcx
    mov r12, rax
    and eax, 127                            // len = 0..127
    mov r14, rax                            // fuzz_len

    // Fill fuzz_buf[0..127] with deterministic pseudo-random bytes
    xor ecx, ecx
.fill_loop:
    cmp ecx, 128
    jae .fill_done
    mov rax, r12
    mov rdx, rax
    shl rdx, 13
    xor rax, rdx
    mov rdx, rax
    shr rdx, 7
    xor rax, rdx
    mov rdx, rax
    shl rdx, 17
    xor rax, rdx
    mov r12, rax
    lea rdx, [fuzz_buf]
    mov [rdx + rcx], rax
    add ecx, 8
    jmp .fill_loop
.fill_done:
    // First 256 iterations: AMD, next 256: Adreno
    lea rbx, [opts_buf]
    cmp r13d, 256
    jae .fuzz_adreno
    lea rax, [amd_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov rax, amd_khd_end - amd_khd_bin
    mov [rbx + dec.Pm4DecodeOpts.khd_len], rax
    mov dword [rbx + dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_AMD
    mov dword [rbx + dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_AMD_GFX103
    jmp .fuzz_run
.fuzz_adreno:
    lea rax, [adreno_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov rax, adreno_khd_end - adreno_khd_bin
    mov [rbx + dec.Pm4DecodeOpts.khd_len], rax
    mov dword [rbx + dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_QCOM
    mov dword [rbx + dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_ADRENO_A7XX
.fuzz_run:
    mov dword [rbx + dec.Pm4DecodeOpts.view_mask], dec.PM4_VIEW_ALL
    mov dword [rbx + dec.Pm4DecodeOpts.max_ib_depth], 2
    mov qword [rbx + dec.Pm4DecodeOpts.ib_resolver], 0

    // Decode into small 512-byte output buffer to also stress output truncation safety!
    mov rdi, rbx
    lea rsi, [fuzz_buf]
    mov rdx, r14
    lea rcx, [out_buf]
    mov r8d, 512
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp rax, 0
    jl .fail_t9
    cmp qword [stats_buf + dec.Pm4DecodeStats.bytes_written], 512
    ja .fail_t9

    inc r13d
    jmp .fuzz_loop
.fuzz_done:
    lea rdi, [p_t9]
    call print_cstr

    // ---- Test 10: Stateful protocol checking v0 (valid & violating AMD + Adreno streams) ----
    // 10a: Valid AMD compute stream (CONTEXT_CONTROL -> ACQUIRE_MEM -> SET_SH_REG -> DISPATCH -> RELEASE_MEM)
    lea rax, [amd_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov qword [rbx + dec.Pm4DecodeOpts.khd_len], amd_khd_end - amd_khd_bin
    mov dword [rbx + dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_AMD
    mov dword [rbx + dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_AMD_GFX103
    mov dword [rbx + dec.Pm4DecodeOpts.view_mask], dec.PM4_VIEW_SYMBOLIC | dec.PM4_VIEW_PROTOCOL
    mov dword [rbx + dec.Pm4DecodeOpts.max_ib_depth], 2
    mov qword [rbx + dec.Pm4DecodeOpts.ib_resolver], 0
    mov rdi, rbx
    lea rsi, [amd_proto_valid]
    mov edx, amd_proto_valid_end - amd_proto_valid
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    test eax, eax
    jnz .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 0
    jne .fail_t10

    // 10b: Valid AMD IB chain (CONTEXT_CONTROL -> INDIRECT_BUFFER -> RELEASE_MEM)
    mov rdi, rbx
    lea rsi, [amd_proto_valid_ib]
    mov edx, amd_proto_valid_ib_end - amd_proto_valid_ib
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    test eax, eax
    jnz .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 0
    jne .fail_t10

    // 10c: Violating AMD #1 (DISPATCH + RELEASE_MEM from idle state 0 => 2 proto_errs)
    mov rdi, rbx
    lea rsi, [amd_proto_bad1]
    mov edx, amd_proto_bad1_end - amd_proto_bad1
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 2
    jne .fail_t10

    // 10d: Violating AMD #2 (CLEAR_STATE after DISPATCH + missing RELEASE_MEM at EOF => 2 proto_errs)
    mov rdi, rbx
    lea rsi, [amd_proto_bad2]
    mov edx, amd_proto_bad2_end - amd_proto_bad2
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 2
    jne .fail_t10

    // 10e: Violating AMD #3 (INDIRECT_BUFFER from idle state 0 without preamble/acquire => 1 proto_err)
    mov rdi, rbx
    lea rsi, [amd_proto_bad3]
    mov edx, amd_proto_bad3_end - amd_proto_bad3
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 1
    jne .fail_t10

    // 10f: Valid Adreno A7xx compute sequence (LOAD_STATE6 -> EXEC_CS -> WAIT_FOR_IDLE -> EVENT_WRITE7)
    lea rax, [adreno_khd_bin]
    mov [rbx + dec.Pm4DecodeOpts.khd_base], rax
    mov qword [rbx + dec.Pm4DecodeOpts.khd_len], adreno_khd_end - adreno_khd_bin
    mov dword [rbx + dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_QCOM
    mov dword [rbx + dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_ADRENO_A7XX
    mov rdi, rbx
    lea rsi, [adr_proto_valid]
    mov edx, adr_proto_valid_end - adr_proto_valid
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    test eax, eax
    jnz .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 0
    jne .fail_t10

    // 10g: Violating Adreno A7xx (CP_EXEC_CS from idle state 0 => 1 proto_err)
    mov rdi, rbx
    lea rsi, [adr_proto_bad]
    mov edx, adr_proto_bad_end - adr_proto_bad
    lea rcx, [out_buf]
    mov r8d, 65536
    lea r9, [stats_buf]
    call dec.pm4_decode_stream
    cmp eax, dec.PM4_DEC_HAS_ERRORS
    jne .fail_t10
    cmp dword [stats_buf + dec.Pm4DecodeStats.proto_errs], 1
    jne .fail_t10

    lea rdi, [p_t10]
    call print_cstr

    lea rdi, [p_all_ok]
    call print_cstr
    xor edi, edi
    call linux.exit

.fail_t1: lea rdi, [f_t1]
    jmp .do_fail
.fail_t2: lea rdi, [f_t2]
    jmp .do_fail
.fail_t3: lea rdi, [f_t3]
    jmp .do_fail
.fail_t4: lea rdi, [f_t4]
    jmp .do_fail
.fail_t5: lea rdi, [f_t5]
    jmp .do_fail
.fail_t6: lea rdi, [f_t6]
    jmp .do_fail
.fail_t7: lea rdi, [f_t7]
    jmp .do_fail
.fail_t8: lea rdi, [f_t8]
    jmp .do_fail
.fail_t9: lea rdi, [f_t9]
    jmp .do_fail
.fail_t10: lea rdi, [f_t10]
.do_fail:
    call print_cstr
    mov edi, 1
    call linux.exit

// ============================================================================
// Test IB Resolver Callback: (rdi=ctx, rsi=gpu_va, rdx=size_bytes, rcx=Pm4IbSpan*) -> rax=1/0
// ============================================================================
test_ib_resolver:
    cmp rsi, 0x0000000020001000
    je .ib1
    cmp rsi, 0x0000000020002000
    je .ib2
    cmp rsi, 0x0000000020009000
    je .ib_cyc
    xor eax, eax
    ret
.ib1:
    lea rax, [ib_level1_stream]
    mov [rcx + dec.Pm4IbSpan.ptr], rax
    mov qword [rcx + dec.Pm4IbSpan.len], ib_level1_stream_end - ib_level1_stream
    mov eax, 1
    ret
.ib2:
    lea rax, [ib_level2_stream]
    mov [rcx + dec.Pm4IbSpan.ptr], rax
    mov qword [rcx + dec.Pm4IbSpan.len], ib_level2_stream_end - ib_level2_stream
    mov eax, 1
    ret
.ib_cyc:
    lea rax, [ib_cycle_self]
    mov [rcx + dec.Pm4IbSpan.ptr], rax
    mov qword [rcx + dec.Pm4IbSpan.len], ib_cycle_self_end - ib_cycle_self
    mov eax, 1
    ret

// ---- Tiny helpers ----
streq:
.loop:
    movzx eax, byte [rdi]
    movzx ecx, byte [rsi]
    cmp eax, ecx
    jne .no
    test eax, eax
    jz .yes
    inc rdi
    inc rsi
    jmp .loop
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

print_cstr:
    push rbx
    mov rbx, rdi
    xor edx, edx
.len_loop:
    cmp byte [rbx + rdx], 0
    je .do_write
    inc rdx
    jmp .len_loop
.do_write:
    mov edi, 1
    mov rsi, rbx
    call linux.write_all
    pop rbx
    ret

emit klook.text
emit dec.text
emit fmt.text
emit linux.text

// ============================================================================
// Read-only Test Data & Embedded Compiled KHD Binary Tables
// ============================================================================
bad_magic_khd:
    byte "BAD!", 0, 0, 0, 0
    fill 24, 0

// Nested IB test streams (AMD PM4 Type-3):
// root -> PKT3_INDIRECT_BUFFER (0x3f, 3 payload dw) -> 0x20001000 (4 dw)
ib_root_stream:
    dword 0xc0023f00, 0x20001000, 0x00000000, 0x00800004
ib_root_stream_end:

// IB1 -> PKT3_INDIRECT_BUFFER -> 0x20002000 (1 dw)
ib_level1_stream:
    dword 0xc0023f00, 0x20002000, 0x00000000, 0x00800001
ib_level1_stream_end:

// IB2 -> special header-only NOP
ib_level2_stream:
    dword 0xffff1000
ib_level2_stream_end:

// Cycle IB test: root -> 0x20009000 -> 0x20009000
ib_cycle_root:
    dword 0xc0023f00, 0x20009000, 0x00000000, 0x00800004
ib_cycle_root_end:

ib_cycle_self:
    dword 0xc0023f00, 0x20009000, 0x00000000, 0x00800004
ib_cycle_self_end:

// AMD edge cases:
// 1. Unknown opcode 0xfe (1 payload dw)
// 2. SET_SH_REG to undescribed offset 0x3c0 (0xb000 + 0x3c0*4 = 0xbf00)
// 3. AMD Type-2 filler (0x80000000)
// 4. AMD Type-1 reserved/error (0x40000000)
amd_edge_stream:
    dword 0xc000fe00, 0x12345678
    dword 0xc0017602, 0x000003c0, 0xdeadbeef
    dword 0x80000000
    dword 0x40000000
amd_edge_stream_end:

// Adreno parity & reserved-bit error test (6 malformed headers):
// Valid PKT4(reg=0xa9b0, cnt=1) = 0x40a9b001 (odd_parity(1)=0, odd_parity(0xa9b0)=0)
// Valid PKT7(op=0x10, cnt=0)    = 0x70108000 (odd_parity(0)=1, odd_parity(0x10)=0)
adreno_bad_parity_stream:
    dword 0x40a9b081                        // 1. PKT4 bad count parity (bit 7 flipped)
    dword 0x48a9b001                        // 2. PKT4 bad reg parity (bit 27 flipped)
    dword 0x44a9b001                        // 3. PKT4 reserved bit 26 set
    dword 0x70100000                        // 4. PKT7 bad count parity (bit 15 flipped)
    dword 0x70908000                        // 5. PKT7 bad opcode parity (bit 23 flipped)
    dword 0x71108000                        // 6. PKT7 reserved bit 24 set
adreno_bad_parity_stream_end:

// Truncated Adreno Type-7 CP_NOP claiming 4 payload dwords (cnt=4, odd_parity(4)=0 -> 0x70100004)
trunc_stream:
    dword 0x70100004
    byte  0xaa, 0xbb, 0xcc

// Protocol v0 synthetic test streams (AMD & Adreno)
align 4
amd_proto_valid:
    dword 0xc0012800, 0x80000000, 0x80000000                                    // CONTEXT_CONTROL (0->1)
    dword 0xc0065802, 0, 0xffffffff, 0xff, 0, 0, 0xa, 0xc301                    // ACQUIRE_MEM (1->2)
    dword 0xc0017602, 0x20c, 0x00100000                                         // SET_SH_REG (2->3)
    dword 0xc0031502, 64, 1, 1, 0x8005                                          // DISPATCH_DIRECT (3->4)
    dword 0xc0064900, 0x00201528, 0x60000000, 0x10003000, 0, 0, 0, 0            // RELEASE_MEM (4->0)
amd_proto_valid_end:

amd_proto_valid_ib:
    dword 0xc0012800, 0x80000000, 0x80000000                                    // CONTEXT_CONTROL (0->1)
    dword 0xc0023f00, 0x20001000, 0, 0x00800004                                 // INDIRECT_BUFFER (1->1)
    dword 0xc0064900, 0x00201528, 0x60000000, 0x10003000, 0, 0, 0, 0            // RELEASE_MEM (1->0)
amd_proto_valid_ib_end:

amd_proto_bad1:
    dword 0xc0031502, 64, 1, 1, 0x8005                                          // DISPATCH_DIRECT in state 0 (ERR)
    dword 0xc0064900, 0x00201528, 0x60000000, 0x10003000, 0, 0, 0, 0            // RELEASE_MEM in state 0 (ERR)
amd_proto_bad1_end:

amd_proto_bad2:
    dword 0xc0065802, 0, 0xffffffff, 0xff, 0, 0, 0xa, 0xc301                    // ACQUIRE_MEM (0->2)
    dword 0xc0017602, 0x20c, 0x00100000                                         // SET_SH_REG (2->3)
    dword 0xc0031502, 64, 1, 1, 0x8005                                          // DISPATCH_DIRECT (3->4)
    dword 0xc0001200, 0                                                         // CLEAR_STATE in state 4 (ERR)
    // EOF in state 4 without RELEASE_MEM (ERR)
amd_proto_bad2_end:

amd_proto_bad3:
    dword 0xc0023f00, 0x20001000, 0, 0x00800004                                 // INDIRECT_BUFFER in state 0 (ERR)
amd_proto_bad3_end:

// Adreno Type-7 headers:
//   CP_LOAD_STATE6 (0x36, cnt=3): odd(3)=1 -> bit15=1, odd(0x36=0b0110110, pop=4)=1 -> bit23=1 => 0x70b68003
//   CP_EXEC_CS     (0x33, cnt=4): 0x70b30004
//   CP_WAIT_FOR_IDLE (0x26, cnt=0): 0x70268000
//   CP_EVENT_WRITE7 (0x46, cnt=4): 0x70460004
adr_proto_valid:
    dword 0x70b68003, 0x00000000, 0x10000000, 0x00000000                        // CP_LOAD_STATE6 (0->1)
    dword 0x70b30004, 0, 16, 4, 1                                               // CP_EXEC_CS (1->2)
    dword 0x70268000                                                            // CP_WAIT_FOR_IDLE (2->3)
    dword 0x70460004, 0x08000004, 0x10005000, 0, 0x42                           // CP_EVENT_WRITE7 (3->0)
adr_proto_valid_end:

adr_proto_bad:
    dword 0x70b30004, 0, 16, 4, 1                                               // CP_EXEC_CS in state 0 (ERR)
adr_proto_bad_end:

m_selftest:     byte "selftest", 0
m_amd_all:      byte "amd-all", 0
m_amd_sym:      byte "amd-sym", 0
m_amd_bits:     byte "amd-bits", 0
m_amd_raw:      byte "amd-raw", 0
m_amd_gfx11:    byte "amd-gfx11", 0
m_adr_all:      byte "adreno-all", 0
m_adr_sym:      byte "adreno-sym", 0
m_adr_bits:     byte "adreno-bits", 0
m_adr_raw:      byte "adreno-raw", 0

err_usage:      byte "usage: khd_driver <selftest|amd-all|amd-sym|amd-bits|amd-raw|amd-gfx11|adreno-all|adreno-sym|adreno-bits|adreno-raw>", 10, 0
err_decode:     byte "error: pm4_decode_stream failed", 10, 0

p_t1:           byte "PASS: khd_validate (AMD + Adreno + negative checks)", 10, 0
p_t2:           byte "PASS: khd O(log n) lookup + gfx10.3 vs gfx11 gen guards", 10, 0
p_t3:           byte "PASS: nested IB traversal (depth 2 via caller resolver)", 10, 0
p_t4:           byte "PASS: IB cycle detection", 10, 0
p_t5:           byte "PASS: IB max depth limit enforcement", 10, 0
p_t6:           byte "PASS: undescribed opcode/register + Type-2 filler + Type-1 error", 10, 0
p_t7:           byte "PASS: Adreno Type-4/Type-7 parity & reserved-bit errors (6/6)", 10, 0
p_t8:           byte "PASS: truncated packet & unaligned tail (zero over-read)", 10, 0
p_t9:           byte "PASS: deterministic fuzz suite (512 malformed AMD/Adreno streams)", 10, 0
p_t10:          byte "PASS: stateful protocol checker v0 (valid & violating AMD/Adreno streams)", 10, 0
p_all_ok:       byte "ALL KHD/PM4 SELFTESTS PASSED", 10, 0

f_t1:           byte "FAIL: t1 khd_validate", 10, 0
f_t2:           byte "FAIL: t2 khd lookup / gen guards", 10, 0
f_t3:           byte "FAIL: t3 nested IB", 10, 0
f_t4:           byte "FAIL: t4 IB cycle", 10, 0
f_t5:           byte "FAIL: t5 IB depth limit", 10, 0
f_t6:           byte "FAIL: t6 undescribed/edge cases", 10, 0
f_t7:           byte "FAIL: t7 Adreno parity errors", 10, 0
f_t8:           byte "FAIL: t8 truncated/unaligned", 10, 0
f_t9:           byte "FAIL: t9 fuzz suite", 10, 0
f_t10:          byte "FAIL: t10 stateful protocol checker v0", 10, 0

align 8
amd_khd_bin:
    incbin "amd_pm4.khd"
amd_khd_end:

align 8
adreno_khd_bin:
    incbin "adreno_a7xx.khd"
adreno_khd_end:

align 4096
text_end:

rw_start:
    qword 0
file_end:
opts_buf:
    fill 64, 0
stats_buf:
    fill 64, 0
fuzz_buf:
    fill 256, 0
in_buf:
    fill 65536, 0
out_buf:
    fill 262144, 0
mem_end:
