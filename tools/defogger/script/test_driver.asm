// tools/defogger/script/test_driver.asm — Native x86-64 Kscript Test & Benchmark Driver
// Freestanding ELF64 built with `./sapphire build --target sysv_x64 --prune tools/defogger/script/test_driver.asm -o kscript_test`.
// Zero GPU/DRM/display access. Deterministic.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/fmt.hydro" as fmt
import "defogger/trace/crc.asm" as crc
import "defogger/script/types.asm" as ks
import "defogger/script/verifier.asm" as ver
import "defogger/script/vm.asm" as vm
import "defogger/script/compiler.asm" as comp
import "defogger/script/pred_stub.asm" as pstub
import "defogger/script/pred_jit.asm" as pjit

SYS_MPROTECT      = 10
SYS_CLOCK_GETTIME = 228
CLOCK_MONOTONIC   = 1

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ============================================================================
// Entry Point
// ============================================================================
_start:
    mov rbx, [rsp]                          // argc
    lea r12, [rsp + 8]                      // argv
    and rsp, -16

    // Optional arg: --fixtures <dir>
    mov qword [g_fix_dir], 0
    cmp rbx, 3
    jb .start_tests
    mov rdi, [r12 + 8]
    lea rsi, [s_arg_fix]
    call cstr_eq
    test eax, eax
    jz .start_tests
    mov rax, [r12 + 16]
    mov [g_fix_dir], rax

.start_tests:
    // Allocate 4 KiB W^X buffer for native x64 predicate codegen
    xor edi, edi
    mov esi, 4096
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, 9                              // SYS_MMAP
    syscall
    test rax, rax
    js .fail_mmap
    mov [g_jit_buf], rax

    call init_mock_target

    call test_arith_overflow
    call test_unknown_propagation
    call test_words_loops_verify
    call test_budgets
    call test_malformed_fuzz
    call test_determinism
    call test_pred_equiv_random
    call test_sample_scripts
    call test_arena_and_limits
    call run_benchmark

    lea rdi, [msg_all_pass]
    call print_cstr
    xor edi, edi
    call linux.exit

.fail_mmap:
    lea rdi, [msg_mmap_err]
    call print_cstr
    mov edi, 1
    call linux.exit

// ============================================================================
// Print & Assertion Helpers
// ============================================================================
print_cstr:
    push rdi
    xor edx, edx
.pc_len:
    cmp byte [rdi + rdx], 0
    je .pc_wr
    inc rdx
    jmp .pc_len
.pc_wr:
    pop rsi
    mov edi, sys.STDOUT
    call linux.write_all
    ret

print_u64:
    sub rsp, 40
    mov rdx, rdi
    lea rdi, [rsp]
    mov esi, 32
    call fmt.u64_dec
    mov rdx, rax
    lea rsi, [rsp]
    mov edi, sys.STDOUT
    call linux.write_all
    add rsp, 40
    ret

print_i64:
    sub rsp, 40
    mov rdx, rdi
    lea rdi, [rsp]
    mov esi, 32
    call fmt.i64_dec
    mov rdx, rax
    lea rsi, [rsp]
    mov edi, sys.STDOUT
    call linux.write_all
    add rsp, 40
    ret

cstr_eq:
    xor ecx, ecx
.ceq_lp:
    mov al, byte [rdi + rcx]
    cmp al, byte [rsi + rcx]
    jne .ceq_no
    test al, al
    jz .ceq_yes
    inc ecx
    jmp .ceq_lp
.ceq_yes:
    mov eax, 1
    ret
.ceq_no:
    xor eax, eax
    ret

// fail_test(rdi=msg_cstr, rsi=got, rdx=want)
fail_test:
    push rdx
    push rsi
    push rdi
    lea rdi, [msg_fail_pfx]
    call print_cstr
    pop rdi
    call print_cstr
    lea rdi, [msg_got]
    call print_cstr
    pop rdi
    call print_i64
    lea rdi, [msg_want]
    call print_cstr
    pop rdi
    call print_i64
    lea rdi, [msg_nl]
    call print_cstr
    mov edi, 1
    call linux.exit

// get_time_ns() -> rax (monotonic nanoseconds)
get_time_ns:
    sub rsp, 24
    mov edi, CLOCK_MONOTONIC
    mov rsi, rsp
    mov eax, SYS_CLOCK_GETTIME
    syscall
    mov rax, [rsp]                          // tv_sec
    imul rax, rax, 1000000000
    add rax, [rsp + 8]                      // tv_nsec
    add rsp, 24
    ret

// mprotect_jit(edi=prot)
mprotect_jit:
    mov edx, edi
    mov rdi, [g_jit_buf]
    mov esi, 4096
    mov eax, SYS_MPROTECT
    syscall
    ret

// Deterministic xorshift64 PRNG using [g_rng_state]
rng_next:
    mov rax, [g_rng_state]
    mov rcx, rax
    shl rcx, 13
    xor rax, rcx
    mov rcx, rax
    shr rcx, 7
    xor rax, rcx
    mov rcx, rax
    shl rcx, 17
    xor rax, rcx
    mov [g_rng_state], rax
    ret

// ============================================================================
// Mock Target Implementation (Registers, Readable+Unreadable Memory, Symbols, Events)
// ============================================================================
init_mock_target:
    // Registers: 18 x 8 bytes
    mov qword [g_mock_regs + ks.KS_REG_RAX * 8], 0x1234
    mov qword [g_mock_regs + ks.KS_REG_RBX * 8], 0x5678
    mov qword [g_mock_regs + ks.KS_REG_RCX * 8], 0x200
    mov qword [g_mock_regs + ks.KS_REG_RDX * 8], 0
    mov qword [g_mock_regs + ks.KS_REG_RSI * 8], 0x10000
    mov qword [g_mock_regs + ks.KS_REG_RDI * 8], 0x10001
    mov qword [g_mock_regs + ks.KS_REG_RBP * 8], 0x7fff0000
    mov qword [g_mock_regs + ks.KS_REG_RSP * 8], 0x7fff0008
    mov qword [g_mock_regs + ks.KS_REG_R8  * 8], 42
    mov qword [g_mock_regs + ks.KS_REG_R9  * 8], -1
    mov rax, 0x8000000000000000
    mov qword [g_mock_regs + ks.KS_REG_R10 * 8], rax
    mov qword [g_mock_regs + ks.KS_REG_R11 * 8], 0  // marked UNAVAILABLE
    mov qword [g_mock_regs + ks.KS_REG_R12 * 8], 0x10000
    mov eax, 0xdeadbeef
    mov qword [g_mock_regs + ks.KS_REG_R13 * 8], rax
    mov qword [g_mock_regs + ks.KS_REG_R14 * 8], 100
    mov qword [g_mock_regs + ks.KS_REG_R15 * 8], 7
    mov qword [g_mock_regs + ks.KS_REG_RIP * 8], 0x401000
    mov qword [g_mock_regs + ks.KS_REG_RFLAGS * 8], 0x202

    // Memory [0x10000 .. 0x10100): 256 bytes readable
    // [0x10000] = u64(55) (symbol "result")
    mov qword [g_mock_mem + 0], 55
    mov rax, 0x0102030405060708
    mov qword [g_mock_mem + 8], rax
    mov rax, 0x1122334455667788
    mov qword [g_mock_mem + 16], rax
    mov qword [g_mock_mem + 24], -2
    mov ecx, 32
.fill_mem:
    cmp ecx, 256
    jae .fill_bind
    mov byte [abs g_mock_mem + rcx], cl
    inc ecx
    jmp .fill_mem

.fill_bind:
    mov qword [g_bindings + ks.KsBindings.ctx], 0
    lea rax, [mock_reg_read]
    mov [g_bindings + ks.KsBindings.reg_read], rax
    lea rax, [mock_mem_read]
    mov [g_bindings + ks.KsBindings.mem_read], rax
    lea rax, [mock_sym_lookup]
    mov [g_bindings + ks.KsBindings.sym_lookup], rax
    lea rax, [mock_get_pc]
    mov [g_bindings + ks.KsBindings.get_pc], rax
    lea rax, [mock_get_thread]
    mov [g_bindings + ks.KsBindings.get_thread], rax
    lea rax, [mock_event_field]
    mov [g_bindings + ks.KsBindings.event_field], rax
    lea rax, [mock_emit_cb]
    mov [g_bindings + ks.KsBindings.emit_cb], rax
    lea rax, [mock_cmd_cb]
    mov [g_bindings + ks.KsBindings.cmd_cb], rax
    lea rax, [mock_query_cb]
    mov [g_bindings + ks.KsBindings.query_cb], rax
    mov qword [g_bindings + ks.KsBindings.host_call], 0
    ret

reset_mock_io:
    mov dword [g_emit_len], 0
    mov dword [g_cmd_cnt], 0
    mov dword [g_last_cmd], 0
    mov dword [g_query_cnt], 0
    ret

// mock_reg_read(ctx=rdi, reg_id=rsi, name_ptr=rdx, name_len=rcx, out_val=r8) -> 0
mock_reg_read:
    cmp esi, ks.KS_REG_R11
    je .mrr_unk                             // R11 is deliberately unavailable
    cmp esi, 18
    jae .mrr_unk
    mov rax, [abs g_mock_regs + rsi*8]
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [r8 + ks.KsVal.aux], 0
    mov qword [r8 + ks.KsVal.val], rax
    xor eax, eax
    ret
.mrr_unk:
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [r8 + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
    mov qword [r8 + ks.KsVal.val], 0
    xor eax, eax
    ret

// mock_mem_read(ctx=rdi, space_id=rsi, addr=rdx, size=rcx, out_val=r8) -> 0
mock_mem_read:
    test esi, esi
    jnz .mmr_unk                            // only space 0 is mapped
    cmp rdx, 0x10000
    jb .mmr_unk
    lea rax, [rdx + rcx]
    cmp rax, 0x10100
    ja .mmr_unk
    sub rdx, 0x10000
    lea rsi, [abs g_mock_mem + rdx]
    cmp ecx, 1
    je .mmr_1
    cmp ecx, 2
    je .mmr_2
    cmp ecx, 4
    je .mmr_4
    mov rax, [rsi]
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U64
    jmp .mmr_ok
.mmr_1:
    movzx eax, byte [rsi]
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U8
    jmp .mmr_ok
.mmr_2:
    movzx eax, word [rsi]
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U16
    jmp .mmr_ok
.mmr_4:
    mov eax, [rsi]
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U32
.mmr_ok:
    mov dword [r8 + ks.KsVal.aux], 0
    mov qword [r8 + ks.KsVal.val], rax
    xor eax, eax
    ret
.mmr_unk:
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [r8 + ks.KsVal.aux], ks.KS_UNK_UNREADABLE
    mov qword [r8 + ks.KsVal.val], 0
    xor eax, eax
    ret

// mock_sym_lookup(ctx=rdi, name_ptr=rsi, name_len=rdx, out_val=rcx) -> 0
mock_sym_lookup:
    cmp edx, 6
    jne .msy_chk2
    cmp dword [rsi], 0x75736572             // "resu"
    jne .msy_unk
    cmp word [rsi + 4], 0x746c              // "lt"
    jne .msy_unk
    mov dword [rcx + ks.KsVal.tag], ks.KS_VAL_ADDR
    mov dword [rcx + ks.KsVal.aux], 0
    mov qword [rcx + ks.KsVal.val], 0x10000
    xor eax, eax
    ret
.msy_chk2:
    cmp edx, 9
    jne .msy_unk
    cmp dword [rsi], 0x79706f63             // "copy"
    jne .msy_unk
    mov dword [rcx + ks.KsVal.tag], ks.KS_VAL_ADDR
    mov dword [rcx + ks.KsVal.aux], 0
    mov qword [rcx + ks.KsVal.val], 0x401080
    xor eax, eax
    ret
.msy_unk:
    mov dword [rcx + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [rcx + ks.KsVal.aux], ks.KS_UNK_SYM_NOT_FOUND
    mov qword [rcx + ks.KsVal.val], 0
    xor eax, eax
    ret

mock_get_pc:
    mov dword [rsi + ks.KsVal.tag], ks.KS_VAL_ADDR
    mov dword [rsi + ks.KsVal.aux], 0
    mov qword [rsi + ks.KsVal.val], 0x401000
    xor eax, eax
    ret

mock_get_thread:
    mov dword [rsi + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [rsi + ks.KsVal.aux], 0
    mov qword [rsi + ks.KsVal.val], 7
    xor eax, eax
    ret

// mock_event_field(ctx=rdi, field_id=rsi, name_ptr=rdx, name_len=rcx, out_val=r8) -> 0
mock_event_field:
    cmp esi, ks.KS_EV_LOSSES_COUNT
    je .mef_zero
    cmp esi, ks.KS_EV_DIFF_UNMATCHED
    je .mef_zero
    cmp esi, ks.KS_EV_DIFF_DIVERGENCES
    je .mef_zero
    cmp esi, ks.KS_EV_PACKET_DECODE
    je .mef_pkt
    cmp esi, ks.KS_EV_REGS
    je .mef_regs
    cmp esi, ks.KS_EV_CONTRACT_REPORT
    je .mef_ct
    cmp esi, ks.KS_EV_SEQ
    je .mef_seq
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
    mov dword [r8 + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_FIELD
    mov qword [r8 + ks.KsVal.val], 0
    xor eax, eax
    ret
.mef_zero:
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [r8 + ks.KsVal.aux], 0
    mov qword [r8 + ks.KsVal.val], 0
    xor eax, eax
    ret
.mef_seq:
    mov eax, [g_query_cnt]
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_U64
    mov dword [r8 + ks.KsVal.aux], 0
    mov qword [r8 + ks.KsVal.val], rax
    xor eax, eax
    ret
.mef_pkt:
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_BYTES
    mov dword [r8 + ks.KsVal.aux], 7
    lea rax, [mock_s_pkt]
    mov [r8 + ks.KsVal.val], rax
    xor eax, eax
    ret
.mef_regs:
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_BYTES
    mov dword [r8 + ks.KsVal.aux], 11
    lea rax, [mock_s_regs]
    mov [r8 + ks.KsVal.val], rax
    xor eax, eax
    ret
.mef_ct:
    mov dword [r8 + ks.KsVal.tag], ks.KS_VAL_BYTES
    mov dword [r8 + ks.KsVal.aux], 12
    lea rax, [mock_s_ct]
    mov [r8 + ks.KsVal.val], rax
    xor eax, eax
    ret

// mock_emit_cb(ctx=rdi, buf=rsi, len=rdx) -> 0
mock_emit_cb:
    mov eax, [g_emit_len]
    lea ecx, [eax + edx]
    cmp ecx, 4096
    ja .mec_done
    xor r8d, r8d
.mec_lp:
    cmp r8d, edx
    jae .mec_st
    mov r9b, byte [rsi + r8]
    lea r10d, [eax + r8d]
    mov byte [abs g_emit_buf + r10], r9b
    inc r8d
    jmp .mec_lp
.mec_st:
    mov [g_emit_len], ecx
.mec_done:
    xor eax, eax
    ret

// mock_cmd_cb(ctx=rdi, cmd_id=rsi, args=rdx, argc=rcx, out_val=r8) -> 0
mock_cmd_cb:
    inc dword [g_cmd_cnt]
    mov [g_last_cmd], esi
    xor eax, eax
    ret

// mock_query_cb(ctx=rdi, filter=rsi, flen=rdx, step=rcx, out_has_more=r8) -> 0
mock_query_cb:
    cmp ecx, 3                              // yield 3 synthetic trace events
    jae .mq_done
    mov [g_query_cnt], ecx
    mov dword [r8], 1
    xor eax, eax
    ret
.mq_done:
    mov dword [r8], 0
    xor eax, eax
    ret

// Helper: td_compile(rdi..r9) -> wraps comp.ks_compile with default 64 KiB BSS workspace
td_compile:
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_DEFAULT
    jmp comp.ks_compile

// Helper: compile_and_run(rdi=src_ptr, rsi=src_len, edx=profile) -> eax=status (result in g_result)
compile_and_run:
    push rbx
    push r12
    sub rsp, 8
    mov r8d, edx
    lea rdx, [g_img_buf]
    mov ecx, 16384
    lea r9, [g_err]
    call td_compile
    test eax, eax
    js .car_done
    mov [g_img_len], eax
    mov rdi, rdx                            // g_img_buf
    lea rdi, [g_img_buf]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8,  [g_result]
    call vm.ks_run
.car_done:
    add rsp, 8
    pop r12
    pop rbx
    ret

set_default_budget:
    mov qword [g_budget + ks.KsBudget.fuel_max], 100000
    mov dword [g_budget + ks.KsBudget.mem_reads_max], 1024
    mov dword [g_budget + ks.KsBudget.mem_bytes_max], 65536
    mov dword [g_budget + ks.KsBudget.output_bytes_max], 4096
    mov dword [g_budget + ks.KsBudget.max_loop_iters], 4096
    mov qword [g_budget + ks.KsBudget.reserved], 0
    ret

// ============================================================================
// Suite 1: Arithmetic & Overflow Semantics
// ============================================================================
test_arith_overflow:
    call set_default_budget

    // 1a. u64 wrap: 0xffffffffffffffff 1 + -> 0
    lea rdi, [src_wrap]
    mov esi, src_wrap_end - src_wrap
    xor edx, edx
    call compile_and_run
    test eax, eax
    jnz .fail_s1
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 0
    jne .fail_s1

    // 1b. narrowing casts: 0x12345 u8 -> 0x45, 0x12345 u16 -> 0x2345
    lea rdi, [src_casts]
    mov esi, src_casts_end - src_casts
    xor edx, edx
    call compile_and_run
    test eax, eax
    jnz .fail_s1
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 1
    jne .fail_s1

    // 1c. signed comparison & INT64_MIN /s -1 wrapping without #DE
    lea rdi, [src_signed]
    mov esi, src_signed_end - src_signed
    xor edx, edx
    call compile_and_run
    test eax, eax
    jnz .fail_s1
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 1
    jne .fail_s1

    // 1d. division by zero -> KS_ERR_DIV_ZERO
    lea rdi, [src_div0]
    mov esi, src_div0_end - src_div0
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_DIV_ZERO
    jne .fail_s1

    // 1e. address arithmetic preserves space_id
    lea rdi, [src_addr_arith]
    mov esi, src_addr_arith_end - src_addr_arith
    xor edx, edx
    call compile_and_run
    test eax, eax
    jnz .fail_s1
    cmp dword [g_result + ks.KsResult.top_val + ks.KsVal.tag], ks.KS_VAL_ADDR
    jne .fail_s1
    cmp dword [g_result + ks.KsResult.top_val + ks.KsVal.aux], 3
    jne .fail_s1
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 0x1010
    jne .fail_s1

    lea rdi, [msg_pass_s1]
    call print_cstr
    ret
.fail_s1:
    lea rdi, [msg_fail_s1]
    movsxd rsi, eax
    xor edx, edx
    call fail_test

// ============================================================================
// Suite 2: Unknown Propagation & Inconclusive Assertions
// ============================================================================
test_unknown_propagation:
    call set_default_budget

    // 2a. unknown + 1 -> unknown; unknown = 0 -> unknown; known? -> false
    lea rdi, [src_unk_prop]
    mov esi, src_unk_prop_end - src_unk_prop
    xor edx, edx
    call compile_and_run
    test eax, eax
    jnz .fail_s2
    cmp dword [g_result + ks.KsResult.top_val + ks.KsVal.tag], ks.KS_VAL_BOOL
    jne .fail_s2
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 1
    jne .fail_s2

    // 2b. unreadable mem64(0x999999) -> unknown; assert on unknown -> KS_ERR_INCONCLUSIVE!
    lea rdi, [src_unk_assert]
    mov esi, src_unk_assert_end - src_unk_assert
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_INCONCLUSIVE
    jne .fail_s2

    // 2c. unavailable reg.r11 in assert -> KS_ERR_INCONCLUSIVE!
    lea rdi, [src_reg_unk_assert]
    mov esi, src_reg_unk_assert_end - src_reg_unk_assert
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_INCONCLUSIVE
    jne .fail_s2

    // 2d. false assertion -> KS_ERR_ASSERT_FAIL
    lea rdi, [src_assert_fail]
    mov esi, src_assert_fail_end - src_assert_fail
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_ASSERT_FAIL
    jne .fail_s2

    lea rdi, [msg_pass_s2]
    call print_cstr
    ret
.fail_s2:
    lea rdi, [msg_fail_s2]
    movsxd rsi, eax
    mov edx, ks.KS_ERR_INCONCLUSIVE
    call fail_test

// ============================================================================
// Suite 3: Named Words, Bounded Loops & Static Stack-Effect Verification
// ============================================================================
test_words_loops_verify:
    call set_default_budget

    // 3a. Valid named words + counted loop: 0 10 times { 3 + } -> 30
    lea rdi, [src_words_loop]
    mov esi, src_words_loop_end - src_words_loop
    xor edx, edx
    call compile_and_run
    test eax, eax
    jnz .fail_s3
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 35
    jne .fail_s3

    // 3b. Stack effect mismatch in word -> KS_ERR_STACK_EFFECT
    lea rdi, [src_bad_effect]
    mov esi, src_bad_effect_end - src_bad_effect
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    cmp eax, ks.KS_ERR_STACK_EFFECT
    jne .fail_s3

    // 3c. Stack underflow in word -> KS_ERR_STACK_UNDERFLOW
    lea rdi, [src_underflow]
    mov esi, src_underflow_end - src_underflow
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    cmp eax, ks.KS_ERR_STACK_UNDERFLOW
    jne .fail_s3

    // 3d. Recursion rejected (word cannot call itself)
    lea rdi, [src_recursion]
    mov esi, src_recursion_end - src_recursion
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    test eax, eax
    jns .fail_s3

    // 3e. Loop body with non-zero stack effect -> KS_ERR_STACK_EFFECT
    lea rdi, [src_bad_loop]
    mov esi, src_bad_loop_end - src_bad_loop
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    cmp eax, ks.KS_ERR_STACK_EFFECT
    jne .fail_s3

    // 3f. Predicate profile rejects emit/loops -> KS_ERR_PROFILE
    lea rdi, [src_pred_bad]
    mov esi, src_pred_bad_end - src_pred_bad
    lea rdx, [g_img_buf]
    mov ecx, 16384
    mov r8d, ks.KS_PROFILE_PREDICATE
    lea r9, [g_err]
    call td_compile
    cmp eax, ks.KS_ERR_PROFILE
    jne .fail_s3

    lea rdi, [msg_pass_s3]
    call print_cstr
    ret
.fail_s3:
    lea rdi, [msg_fail_s3]
    movsxd rsi, eax
    xor edx, edx
    call fail_test

// ============================================================================
// Suite 4: Hard Fuel, Memory & Output Budgets
// ============================================================================
test_budgets:
    // 4a. Fuel exhaustion
    call set_default_budget
    mov qword [g_budget + ks.KsBudget.fuel_max], 40
    lea rdi, [src_fuel_loop]
    mov esi, src_fuel_loop_end - src_fuel_loop
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_BUDGET_FUEL
    jne .fail_s4

    // 4b. Memory read count exhaustion
    call set_default_budget
    mov dword [g_budget + ks.KsBudget.mem_reads_max], 1
    lea rdi, [src_two_mems]
    mov esi, src_two_mems_end - src_two_mems
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_BUDGET_MEM
    jne .fail_s4

    // 4c. Output bytes exhaustion
    call set_default_budget
    mov dword [g_budget + ks.KsBudget.output_bytes_max], 4
    lea rdi, [src_big_emit]
    mov esi, src_big_emit_end - src_big_emit
    xor edx, edx
    call compile_and_run
    cmp eax, ks.KS_ERR_BUDGET_OUTPUT
    jne .fail_s4

    lea rdi, [msg_pass_s4]
    call print_cstr
    ret
.fail_s4:
    lea rdi, [msg_fail_s4]
    movsxd rsi, eax
    xor edx, edx
    call fail_test

// ============================================================================
// Suite 5: Malformed Source & Bytecode Fuzzing (Deterministic Seed)
// ============================================================================
test_malformed_fuzz:
    // 5a. Malformed source strings -> must return negative error, never crash
    lea rdi, [src_mal1]
    mov esi, src_mal1_end - src_mal1
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    test eax, eax
    jns .fail_s5

    lea rdi, [src_mal2]
    mov esi, src_mal2_end - src_mal2
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    test eax, eax
    jns .fail_s5

    // 5b. Compile a valid base KSC1 image into g_img_buf
    lea rdi, [src_words_loop]
    mov esi, src_words_loop_end - src_words_loop
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    call td_compile
    test eax, eax
    js .fail_s5
    mov r12d, eax                           // valid_len

    // Fuzz 500 deterministic mutations of KSC1 image (single bit flips & truncations)
    mov rax, 0x123456789abcdef0
    mov qword [g_rng_state], rax
    xor r13d, r13d
.fuzz_ksc:
    cmp r13d, 500
    jae .fuzz_ksp_start
    // Copy valid image to g_fuzz_buf
    xor ecx, ecx
.fk_cp:
    cmp ecx, r12d
    jae .fk_mut
    mov al, byte [abs g_img_buf + rcx]
    mov byte [abs g_fuzz_buf + rcx], al
    inc ecx
    jmp .fk_cp
.fk_mut:
    call rng_next
    test eax, 3
    jz .fk_trunc
    // Flip a random non-zero bit in [0..valid_len)
    xor edx, edx
    div r12
    // rdx = byte offset
    mov r8, rdx
    call rng_next
    and eax, 7
    mov ecx, eax
    mov al, 1
    shl al, cl
    xor byte [abs g_fuzz_buf + r8], al
    mov rsi, r12
    jmp .fk_ver
.fk_trunc:
    // Random truncation [0 .. valid_len - 1]
    xor edx, edx
    div r12
    mov rsi, rdx
.fk_ver:
    lea rdi, [g_fuzz_buf]
    lea rdx, [g_err]
    call ver.ks_verify
    test eax, eax
    jns .fail_s5                            // mutated image MUST be rejected!
    inc r13d
    jmp .fuzz_ksc

.fuzz_ksp_start:
    // Fuzz 200 deterministic random garbage/mutated KSP1 blobs (0 crashes)
    xor r13d, r13d
.fuzz_ksp:
    cmp r13d, 200
    jae .fuzz_ok
    call rng_next
    and eax, 63
    mov r14d, eax                           // len 0..63
    xor ebx, ebx
.fksp_fill:
    cmp ebx, r14d
    jae .fksp_chk
    call rng_next
    mov byte [abs g_fuzz_buf + rbx], al
    inc ebx
    jmp .fksp_fill
.fksp_chk:
    lea rdi, [g_fuzz_buf]
    mov esi, r14d
    call pstub.ks_pred_verify_stub
    // Random garbage without KSP1 magic must fail
    test eax, eax
    jns .fail_s5
    inc r13d
    jmp .fuzz_ksp

.fuzz_ok:
    lea rdi, [msg_pass_s5]
    call print_cstr
    ret
.fail_s5:
    lea rdi, [msg_fail_s5]
    movsxd rsi, eax
    xor edx, edx
    call fail_test

// ============================================================================
// Suite 6: Determinism (Byte-identical Bytecode & Identical Execution)
// ============================================================================
test_determinism:
    call set_default_budget
    lea rdi, [src_words_loop]
    mov esi, src_words_loop_end - src_words_loop
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    xor r9d, r9d
    call td_compile
    test eax, eax
    js .fail_s6
    mov r12d, eax

    lea rdi, [src_words_loop]
    mov esi, src_words_loop_end - src_words_loop
    lea rdx, [g_fuzz_buf]
    mov ecx, 16384
    xor r8d, r8d
    xor r9d, r9d
    call td_compile
    cmp eax, r12d
    jne .fail_s6

    xor ecx, ecx
.det_cmp:
    cmp ecx, r12d
    jae .det_run
    mov al, byte [abs g_img_buf + rcx]
    cmp al, byte [abs g_fuzz_buf + rcx]
    jne .fail_s6
    inc ecx
    jmp .det_cmp

.det_run:
    lea rdi, [g_img_buf]
    mov esi, r12d
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8,  [g_result]
    call vm.ks_run
    mov r13, [g_result + ks.KsResult.fuel_used]
    mov r14, [g_result + ks.KsResult.top_val + ks.KsVal.val]

    lea rdi, [g_fuzz_buf]
    mov esi, r12d
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8,  [g_result]
    call vm.ks_run
    cmp r13, [g_result + ks.KsResult.fuel_used]
    jne .fail_s6
    cmp r14, [g_result + ks.KsResult.top_val + ks.KsVal.val]
    jne .fail_s6

    lea rdi, [msg_pass_s6]
    call print_cstr
    ret
.fail_s6:
    lea rdi, [msg_fail_s6]
    movsxd rsi, eax
    xor edx, edx
    call fail_test

// ============================================================================
// Suite 7: Interpreter vs Stub vs Native x86-64 Equivalence (500 Randomized Predicates)
// ============================================================================
test_pred_equiv_random:
    call set_default_budget

    // 7a. Compile §7.2 predicate via ks_compile -> ks_pred_compile_stub -> ks_pred_compile_x64
    lea rdi, [src_bench_pred]
    mov esi, src_bench_pred_end - src_bench_pred
    lea rdx, [g_img_buf]
    mov ecx, 16384
    mov r8d, ks.KS_PROFILE_PREDICATE
    lea r9, [g_err]
    call td_compile
    test eax, eax
    js .fail_s7_comp
    mov [g_bench_img_len], eax

    // Run on full VM
    lea rdi, [g_img_buf]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8,  [g_result]
    call vm.ks_run
    test eax, eax
    jnz .fail_s7_comp
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 1
    jne .fail_s7_comp

    // Compile to KSP1 stub bytecode
    lea rdi, [g_img_buf]
    mov esi, [g_bench_img_len]
    xor edx, edx                            // entry_word = 0
    lea rcx, [g_bench_ksp]
    mov r8d, 256
    call pstub.ks_pred_compile_stub
    test eax, eax
    js .fail_s7_comp
    mov [g_bench_ksp_len], eax

    // Eval via stub interpreter
    lea rdi, [g_bench_ksp]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    call pstub.ks_pred_eval
    cmp eax, ks.KSP_RES_TRUE
    jne .fail_s7_comp

    // Compile to native x86-64
    mov edi, sys.PROT_READ | sys.PROT_WRITE
    call mprotect_jit
    lea rdi, [g_bench_ksp]
    mov esi, [g_bench_ksp_len]
    mov rdx, [g_jit_buf]
    mov ecx, 4096
    call pjit.ks_pred_compile_x64
    test eax, eax
    js .fail_s7_comp
    mov edi, sys.PROT_READ | sys.PROT_EXEC
    call mprotect_jit
    lea rdi, [g_bindings]
    lea rsi, [g_budget]
    call qword [g_jit_buf]
    cmp eax, ks.KSP_RES_TRUE
    jne .fail_s7_comp

    // 7b. 500 deterministic randomized KSP1 predicates: verify ks_pred_eval == native x86-64
    mov rax, 0xfeedfacecafebeef
    mov qword [g_rng_state], rax
    xor r12d, r12d                          // iter = 0 .. 499
.rand_pred_lp:
    cmp r12d, 500
    jae .s7_ok

    // Generate a random valid KSP1 predicate into g_ksp_tmp
    // Strategy: push 2..6 random leaf values (reg / mem / imm / unk), then reduce with random unary/binary ops until depth==1!
    mov r13d, ks.KspHeader.SIZE             // write cursor
    call rng_next
    and eax, 3
    add eax, 2
    mov r14d, eax                           // num_leaves (2..5)
    xor r15d, r15d                          // current stack depth

.gen_leaves:
    cmp r15d, r14d
    jae .gen_reduce
    call rng_next
    and eax, 7
    cmp eax, 0
    je .gl_reg
    cmp eax, 1
    je .gl_reg
    cmp eax, 2
    je .gl_mem
    cmp eax, 3
    je .gl_u8
    cmp eax, 4
    je .gl_u32
    cmp eax, 5
    je .gl_i64
    cmp eax, 6
    je .gl_unk
    jmp .gl_bool

.gl_reg:
    call rng_next
    xor edx, edx
    mov ecx, 18
    div rcx                                 // rdx = 0..17 (includes R11=unknown!)
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_REG
    mov word [abs g_ksp_tmp + r13 + 1], dx
    add r13d, 3
    inc r15d
    jmp .gen_leaves
.gl_mem:
    // Push either readable addr (0x10000 + 0..64) or unreadable addr (0x20000)
    call rng_next
    test eax, 3
    jz .gl_mem_unr
    and eax, 0x38
    add eax, 0x10000
    jmp .gl_mem_emit
.gl_mem_unr:
    mov eax, 0x20000
.gl_mem_emit:
    mov byte  [abs g_ksp_tmp + r13], ks.KSP_OP_PUSH_U32
    mov dword [abs g_ksp_tmp + r13 + 1], eax
    add r13d, 5
    call rng_next
    and eax, 3
    add eax, ks.KSP_OP_MEM8                 // MEM8/16/32/64
    mov byte [abs g_ksp_tmp + r13], al
    inc r13d
    inc r15d
    jmp .gen_leaves
.gl_u8:
    call rng_next
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_PUSH_U8
    mov byte [abs g_ksp_tmp + r13 + 1], al
    add r13d, 2
    inc r15d
    jmp .gen_leaves
.gl_u32:
    call rng_next
    mov byte  [abs g_ksp_tmp + r13], ks.KSP_OP_PUSH_U32
    mov dword [abs g_ksp_tmp + r13 + 1], eax
    add r13d, 5
    inc r15d
    jmp .gen_leaves
.gl_i64:
    call rng_next
    mov byte  [abs g_ksp_tmp + r13], ks.KSP_OP_PUSH_I64
    mov qword [abs g_ksp_tmp + r13 + 1], rax
    add r13d, 9
    inc r15d
    jmp .gen_leaves
.gl_unk:
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_PUSH_UNK
    mov byte [abs g_ksp_tmp + r13 + 1], 1
    add r13d, 2
    inc r15d
    jmp .gen_leaves
.gl_bool:
    call rng_next
    and eax, 1
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_PUSH_BOOL
    mov byte [abs g_ksp_tmp + r13 + 1], al
    add r13d, 2
    inc r15d
    jmp .gen_leaves

.gen_reduce:
    cmp r15d, 1
    jbe .gen_finish
    // Optionally apply a unary op (NEG, LNOT, KNOWN, CAST) 25% of the time
    call rng_next
    test eax, 3
    jnz .gen_bin
    shr eax, 2
    and eax, 3
    test eax, eax
    jz .gu_neg
    cmp eax, 1
    je .gu_lnot
    cmp eax, 2
    je .gu_known
    // CAST
    call rng_next
    xor edx, edx
    mov ecx, 6
    div rcx
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_CAST
    mov byte [abs g_ksp_tmp + r13 + 1], dl
    add r13d, 2
    jmp .gen_bin
.gu_neg:
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_NEG
    inc r13d
    jmp .gen_bin
.gu_lnot:
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_LNOT
    inc r13d
    jmp .gen_bin
.gu_known:
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_KNOWN
    inc r13d

.gen_bin:
    // Pick a binary op from KSP_OP_ADD(0x10) .. KSP_OP_LOR(0x29), skipping NEG(0x17)
    call rng_next
    xor edx, edx
    mov ecx, 25                             // 0x10..0x29 has 26 ops, skip NEG
    div rcx
    add edx, ks.KSP_OP_ADD
    cmp edx, ks.KSP_OP_NEG
    jb .gb_emit
    inc edx
.gb_emit:
    mov byte [abs g_ksp_tmp + r13], dl
    inc r13d
    dec r15d
    jmp .gen_reduce

.gen_finish:
    mov byte [abs g_ksp_tmp + r13], ks.KSP_OP_RET
    inc r13d
    mov dword [g_ksp_tmp + ks.KspHeader.magic], ks.KSP_MAGIC
    mov byte  [g_ksp_tmp + ks.KspHeader.version], ks.KSP_VERSION
    mov byte  [g_ksp_tmp + ks.KspHeader.max_stack], 16
    mov eax, r13d
    sub eax, ks.KspHeader.SIZE
    mov word  [g_ksp_tmp + ks.KspHeader.code_len], ax

    // Verify KSP1
    lea rdi, [g_ksp_tmp]
    mov esi, r13d
    call pstub.ks_pred_verify_stub
    test eax, eax
    js .fail_s7_comp

    // Evaluate with stub interpreter
    lea rdi, [g_ksp_tmp]
    mov esi, r13d
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    call pstub.ks_pred_eval
    mov r14d, eax                           // res_interp

    // Compile to native x86-64 (W^X: RW -> compile -> RX -> call)
    mov edi, sys.PROT_READ | sys.PROT_WRITE
    call mprotect_jit
    lea rdi, [g_ksp_tmp]
    mov esi, r13d
    mov rdx, [g_jit_buf]
    mov ecx, 4096
    call pjit.ks_pred_compile_x64
    test eax, eax
    js .fail_s7_comp
    mov edi, sys.PROT_READ | sys.PROT_EXEC
    call mprotect_jit

    lea rdi, [g_bindings]
    lea rsi, [g_budget]
    call qword [g_jit_buf]
    cmp eax, r14d
    jne .fail_s7_mismatch

    inc r12d
    jmp .rand_pred_lp

.s7_ok:
    lea rdi, [msg_pass_s7]
    call print_cstr
    ret
.fail_s7_comp:
    lea rdi, [msg_fail_s7]
    movsxd rsi, eax
    xor edx, edx
    call fail_test
.fail_s7_mismatch:
    lea rdi, [msg_fail_s7_eq]
    movsxd rsi, eax
    movsxd rdx, r14d
    call fail_test

// ============================================================================
// Suite 8: Sample Scripts from architecture.md §7.2
// ============================================================================
// Helper: run_fixture_file(rdi=filename_cstr)
run_fixture_file:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    // Build path "<g_fix_dir>/<filename>" in g_path_buf
    mov rsi, [g_fix_dir]
    lea rdi, [g_path_buf]
    xor ecx, ecx
.rf_cp1:
    mov al, byte [rsi + rcx]
    test al, al
    jz .rf_slash
    mov byte [rdi + rcx], al
    inc ecx
    jmp .rf_cp1
.rf_slash:
    mov byte [rdi + rcx], '/'
    inc ecx
    xor edx, edx
.rf_cp2:
    mov al, byte [rbx + rdx]
    mov byte [rdi + rcx], al
    inc ecx
    inc edx
    test al, al
    jnz .rf_cp2

    // Open & read fixture file
    mov edi, sys.AT_FDCWD
    lea rsi, [g_path_buf]
    xor edx, edx
    xor ecx, ecx
    call linux.openat
    test rax, rax
    js .rf_err
    mov r12, rax                            // fd
    mov rdi, r12
    lea rsi, [g_file_buf]
    mov edx, 4096
    call linux.read
    push rax
    mov rdi, r12
    call linux.close
    pop rsi                                 // bytes_read
    test rsi, rsi
    js .rf_err

    call reset_mock_io
    call set_default_budget
    lea rdi, [g_file_buf]
    xor edx, edx                            // KS_PROFILE_HOST
    call compile_and_run
    test eax, eax
    jnz .rf_err
    add rsp, 8
    pop r12
    pop rbx
    ret
.rf_err:
    lea rdi, [msg_fail_s8]
    movsxd rsi, eax
    xor edx, edx
    call fail_test

test_sample_scripts:
    cmp qword [g_fix_dir], 0
    je .s8_skip

    lea rdi, [fn_s1]
    call run_fixture_file
    cmp dword [g_result + ks.KsResult.assert_passed], 1
    jne .fail_s8_chk
    cmp dword [g_cmd_cnt], 2                // b + watch
    jne .fail_s8_chk

    lea rdi, [fn_s2]
    call run_fixture_file
    cmp dword [g_result + ks.KsResult.assert_passed], 1
    jne .fail_s8_chk
    cmp dword [g_emit_len], 21              // 3 x "PKT_OK\n" (7 bytes)
    jne .fail_s8_chk

    lea rdi, [fn_s3]
    call run_fixture_file
    cmp dword [g_emit_len], 23              // "RAX=0x1234\n" (11) + "CONTRACT_OK\n" (12)
    jne .fail_s8_chk

    lea rdi, [fn_s4]
    call run_fixture_file
    cmp dword [g_result + ks.KsResult.assert_passed], 2
    jne .fail_s8_chk

    lea rdi, [fn_s5]
    call run_fixture_file
    cmp dword [g_result + ks.KsResult.assert_passed], 1
    jne .fail_s8_chk

    lea rdi, [msg_pass_s8]
    call print_cstr
.s8_skip:
    ret
.fail_s8_chk:
    lea rdi, [msg_fail_s8]
    movsxd rsi, dword [g_emit_len]
    xor edx, edx
    call fail_test

// ============================================================================
// Suite 9: Caller-Supplied Arena, Explicit Budget Errors & Raised Limits
// ============================================================================
test_arena_and_limits:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    call set_default_budget

    // 9a. Null workspace -> KS_ERR_BUF_SMALL with detail == KS_LIM_ARENA
    lea rdi, [src_wrap]
    mov esi, src_wrap_end - src_wrap
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    xor r10d, r10d
    mov r11d, ks.KS_COMPILE_WS_DEFAULT
    call comp.ks_compile
    cmp eax, ks.KS_ERR_BUF_SMALL
    jne .fail_s9
    cmp qword [g_err + ks.KsError.detail], ks.KS_LIM_ARENA
    jne .fail_s9

    // 9b. Undersized workspace (2048 < KS_COMPILE_WS_MIN=4096) -> KS_ERR_BUF_SMALL + KS_LIM_ARENA
    lea rdi, [src_wrap]
    mov esi, src_wrap_end - src_wrap
    lea rdx, [g_img_buf]
    mov ecx, 16384
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, 2048
    call comp.ks_compile
    cmp eax, ks.KS_ERR_BUF_SMALL
    jne .fail_s9
    cmp qword [g_err + ks.KsError.detail], ks.KS_LIM_ARENA
    jne .fail_s9

    // 9c. Generate script with 80 words (> old 64 limit):
    //     `: w00 ( a -- b ) { 1 + } ... : w79 ( a -- b ) { 1 + } 0 w00 w01 ... w79`
    lea rdi, [g_big_src]
    xor ebx, ebx                            // pos = 0
    xor r12d, r12d                          // i = 0..79
.gen_w_lp:
    cmp r12d, 80
    jae .gen_w_calls
    // ": wXY ( a -- b ) { 1 + } " (25 bytes)
    mov byte [rdi + rbx + 0], ':'
    mov byte [rdi + rbx + 1], ' '
    mov byte [rdi + rbx + 2], 'w'
    mov eax, r12d
    xor edx, edx
    mov ecx, 10
    div ecx
    add al, '0'
    add dl, '0'
    mov byte [rdi + rbx + 3], al
    mov byte [rdi + rbx + 4], dl
    mov byte [rdi + rbx + 5], ' '
    mov byte [rdi + rbx + 6], '('
    mov byte [rdi + rbx + 7], ' '
    mov byte [rdi + rbx + 8], 'a'
    mov byte [rdi + rbx + 9], ' '
    mov byte [rdi + rbx + 10], '-'
    mov byte [rdi + rbx + 11], '-'
    mov byte [rdi + rbx + 12], ' '
    mov byte [rdi + rbx + 13], 'b'
    mov byte [rdi + rbx + 14], ' '
    mov byte [rdi + rbx + 15], ')'
    mov byte [rdi + rbx + 16], ' '
    mov byte [rdi + rbx + 17], '{'
    mov byte [rdi + rbx + 18], ' '
    mov byte [rdi + rbx + 19], '1'
    mov byte [rdi + rbx + 20], ' '
    mov byte [rdi + rbx + 21], '+'
    mov byte [rdi + rbx + 22], ' '
    mov byte [rdi + rbx + 23], '}'
    mov byte [rdi + rbx + 24], ' '
    add ebx, 25
    inc r12d
    jmp .gen_w_lp
.gen_w_calls:
    mov byte [rdi + rbx], '0'
    mov byte [rdi + rbx + 1], ' '
    add ebx, 2
    xor r12d, r12d
.gen_wc_lp:
    cmp r12d, 80
    jae .gen_w_done
    mov byte [rdi + rbx + 0], 'w'
    mov eax, r12d
    xor edx, edx
    mov ecx, 10
    div ecx
    add al, '0'
    add dl, '0'
    mov byte [rdi + rbx + 1], al
    mov byte [rdi + rbx + 2], dl
    mov byte [rdi + rbx + 3], ' '
    add ebx, 4
    inc r12d
    jmp .gen_wc_lp
.gen_w_done:
    // With small 4 KiB arena (words_cap=8) -> KS_ERR_LIMIT + KS_LIM_WORDS
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_MIN
    call comp.ks_compile
    cmp eax, ks.KS_ERR_LIMIT
    jne .fail_s9
    cmp qword [g_err + ks.KsError.detail], ks.KS_LIM_WORDS
    jne .fail_s9

    // With 64 KiB arena -> compiles & runs, returns 80!
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_DEFAULT
    call comp.ks_compile
    test eax, eax
    js .fail_s9
    lea rdi, [g_big_img]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8, [g_result]
    call vm.ks_run_verified
    test eax, eax
    jnz .fail_s9
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 80
    jne .fail_s9

    // 9d. Generate script with 300 64-bit constants (> old 256 limit):
    //     "0x100000001 " + 299 x "0x100000001 + " (each >32b -> const pool entry)
    lea rdi, [g_big_src]
    xor ebx, ebx
    xor r12d, r12d
.gen_k_lp:
    cmp r12d, 300
    jae .gen_k_done
    mov byte [rdi + rbx + 0], '0'
    mov byte [rdi + rbx + 1], 'x'
    mov byte [rdi + rbx + 2], '1'
    mov byte [rdi + rbx + 3], '0'
    mov byte [rdi + rbx + 4], '0'
    mov byte [rdi + rbx + 5], '0'
    mov byte [rdi + rbx + 6], '0'
    mov byte [rdi + rbx + 7], '0'
    mov byte [rdi + rbx + 8], '0'
    mov byte [rdi + rbx + 9], '0'
    mov byte [rdi + rbx + 10], '1'
    mov byte [rdi + rbx + 11], ' '
    add ebx, 12
    test r12d, r12d
    jz .gen_k_nx
    mov byte [rdi + rbx + 0], '+'
    mov byte [rdi + rbx + 1], ' '
    add ebx, 2
.gen_k_nx:
    inc r12d
    jmp .gen_k_lp
.gen_k_done:
    // Small 4 KiB arena -> KS_ERR_LIMIT (consts or main_insns)
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_MIN
    call comp.ks_compile
    cmp eax, ks.KS_ERR_LIMIT
    jne .fail_s9
    // 64 KiB arena -> compiles & runs, returns 300 * 0x100000001
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_DEFAULT
    call comp.ks_compile
    test eax, eax
    js .fail_s9
    lea rdi, [g_big_img]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8, [g_result]
    call vm.ks_run_verified
    test eax, eax
    jnz .fail_s9
    mov rax, 0x100000001
    imul rax, rax, 300
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], rax
    jne .fail_s9

    // 9e. Generate script with >2048 bytes of string pool (50 x 64-byte strings = 3200 B)
    lea rdi, [g_big_src]
    xor ebx, ebx
    xor r12d, r12d
.gen_s_lp:
    cmp r12d, 50
    jae .gen_s_done
    mov byte [rdi + rbx], 34                // '"'
    inc ebx
    xor ecx, ecx
.gen_s_ch:
    cmp ecx, 64
    jae .gen_s_endq
    mov byte [rdi + rbx], 'A'
    inc ebx
    inc ecx
    jmp .gen_s_ch
.gen_s_endq:
    mov byte [rdi + rbx + 0], 34
    mov byte [rdi + rbx + 1], ' '
    mov byte [rdi + rbx + 2], 'd'
    mov byte [rdi + rbx + 3], 'r'
    mov byte [rdi + rbx + 4], 'o'
    mov byte [rdi + rbx + 5], 'p'
    mov byte [rdi + rbx + 6], ' '
    add ebx, 7
    inc r12d
    jmp .gen_s_lp
.gen_s_done:
    // Small 4 KiB arena (strs_cap=576) -> KS_ERR_LIMIT + KS_LIM_STRS
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_MIN
    call comp.ks_compile
    cmp eax, ks.KS_ERR_LIMIT
    jne .fail_s9
    cmp qword [g_err + ks.KsError.detail], ks.KS_LIM_STRS
    jne .fail_s9
    // 64 KiB arena -> compiles & runs cleanly!
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_DEFAULT
    call comp.ks_compile
    test eax, eax
    js .fail_s9
    lea rdi, [g_big_img]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8, [g_result]
    call vm.ks_run_verified
    test eax, eax
    jnz .fail_s9

    // 9f. Generate script with >1024 instructions (1200 insns across 20 words of 60 insns each)
    lea rdi, [g_big_src]
    xor ebx, ebx
    xor r12d, r12d
.gen_i_wlp:
    cmp r12d, 20
    jae .gen_i_main
    // ": fXY ( a -- b ) { "
    mov byte [rdi + rbx + 0], ':'
    mov byte [rdi + rbx + 1], ' '
    mov byte [rdi + rbx + 2], 'f'
    mov eax, r12d
    xor edx, edx
    mov ecx, 10
    div ecx
    add al, '0'
    add dl, '0'
    mov byte [rdi + rbx + 3], al
    mov byte [rdi + rbx + 4], dl
    mov byte [rdi + rbx + 5], ' '
    mov byte [rdi + rbx + 6], '('
    mov byte [rdi + rbx + 7], ' '
    mov byte [rdi + rbx + 8], 'a'
    mov byte [rdi + rbx + 9], ' '
    mov byte [rdi + rbx + 10], '-'
    mov byte [rdi + rbx + 11], '-'
    mov byte [rdi + rbx + 12], ' '
    mov byte [rdi + rbx + 13], 'b'
    mov byte [rdi + rbx + 14], ' '
    mov byte [rdi + rbx + 15], ')'
    mov byte [rdi + rbx + 16], ' '
    mov byte [rdi + rbx + 17], '{'
    mov byte [rdi + rbx + 18], ' '
    add ebx, 19
    // 30 x "1 + " = 60 insns + 1 RET = 61 insns/word -> 20*61 = 1220 insns (> 1024!)
    xor r13d, r13d
.gen_i_body:
    cmp r13d, 30
    jae .gen_i_wend
    mov byte [rdi + rbx + 0], '1'
    mov byte [rdi + rbx + 1], ' '
    mov byte [rdi + rbx + 2], '+'
    mov byte [rdi + rbx + 3], ' '
    add ebx, 4
    inc r13d
    jmp .gen_i_body
.gen_i_wend:
    mov byte [rdi + rbx + 0], '}'
    mov byte [rdi + rbx + 1], ' '
    add ebx, 2
    inc r12d
    jmp .gen_i_wlp
.gen_i_main:
    mov byte [rdi + rbx + 0], '0'
    mov byte [rdi + rbx + 1], ' '
    add ebx, 2
    xor r12d, r12d
.gen_i_calls:
    cmp r12d, 20
    jae .gen_i_run
    mov byte [rdi + rbx + 0], 'f'
    mov eax, r12d
    xor edx, edx
    mov ecx, 10
    div ecx
    add al, '0'
    add dl, '0'
    mov byte [rdi + rbx + 1], al
    mov byte [rdi + rbx + 2], dl
    mov byte [rdi + rbx + 3], ' '
    add ebx, 4
    inc r12d
    jmp .gen_i_calls
.gen_i_run:
    // Small 4 KiB arena (insns_cap=120) -> KS_ERR_LIMIT + KS_LIM_INSNS
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_MIN
    call comp.ks_compile
    cmp eax, ks.KS_ERR_LIMIT
    jne .fail_s9
    cmp qword [g_err + ks.KsError.detail], ks.KS_LIM_INSNS
    jne .fail_s9
    // 64 KiB arena -> compiles & runs, returns 20 * 30 = 600!
    lea rdi, [g_big_src]
    mov esi, ebx
    lea rdx, [g_big_img]
    mov ecx, 65536
    xor r8d, r8d
    lea r9, [g_err]
    lea r10, [g_compile_ws]
    mov r11d, ks.KS_COMPILE_WS_DEFAULT
    call comp.ks_compile
    test eax, eax
    js .fail_s9
    lea rdi, [g_big_img]
    mov esi, eax
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8, [g_result]
    call vm.ks_run_verified
    test eax, eax
    jnz .fail_s9
    cmp qword [g_result + ks.KsResult.top_val + ks.KsVal.val], 600
    jne .fail_s9

    lea rdi, [msg_pass_s9]
    call print_cstr
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

.fail_s9:
    lea rdi, [msg_fail_s9]
    movsxd rsi, eax
    mov rdx, [g_err + ks.KsError.detail]
    call fail_test

// ============================================================================
// Suite 10: Benchmark (Predicate Evaluations/sec: Full VM, Stub VM, Native x64)
// ============================================================================
BENCH_ITERS = 1000000

run_benchmark:
    call set_default_budget
    // Recompile bench predicate into g_img_buf, g_bench_ksp, g_jit_buf
    lea rdi, [src_bench_pred]
    mov esi, src_bench_pred_end - src_bench_pred
    lea rdx, [g_img_buf]
    mov ecx, 16384
    mov r8d, ks.KS_PROFILE_PREDICATE
    xor r9d, r9d
    call td_compile
    mov [g_bench_img_len], eax

    lea rdi, [g_img_buf]
    mov esi, eax
    xor edx, edx
    lea rcx, [g_bench_ksp]
    mov r8d, 256
    call pstub.ks_pred_compile_stub
    mov [g_bench_ksp_len], eax

    mov edi, sys.PROT_READ | sys.PROT_WRITE
    call mprotect_jit
    lea rdi, [g_bench_ksp]
    mov esi, [g_bench_ksp_len]
    mov rdx, [g_jit_buf]
    mov ecx, 4096
    call pjit.ks_pred_compile_x64
    mov [g_bench_jit_len], eax
    mov edi, sys.PROT_READ | sys.PROT_EXEC
    call mprotect_jit

    // 1) Full VM benchmark (ks_run_verified)
    call get_time_ns
    mov r12, rax
    mov ebx, BENCH_ITERS
.b_vm:
    lea rdi, [g_img_buf]
    mov esi, [g_bench_img_len]
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    lea r8,  [g_result]
    call vm.ks_run_verified
    dec ebx
    jnz .b_vm
    call get_time_ns
    sub rax, r12
    mov r13, rax                            // ns_vm

    // 2) Stub predicate interpreter benchmark (ks_pred_eval)
    call get_time_ns
    mov r12, rax
    mov ebx, BENCH_ITERS
.b_stub:
    lea rdi, [g_bench_ksp]
    mov esi, [g_bench_ksp_len]
    lea rdx, [g_bindings]
    lea rcx, [g_budget]
    call pstub.ks_pred_eval
    dec ebx
    jnz .b_stub
    call get_time_ns
    sub rax, r12
    mov r14, rax                            // ns_stub

    // 3) Native x86-64 predicate benchmark
    call get_time_ns
    mov r12, rax
    mov ebx, BENCH_ITERS
    mov rbp, [g_jit_buf]
.b_jit:
    lea rdi, [g_bindings]
    lea rsi, [g_budget]
    call rbp
    dec ebx
    jnz .b_jit
    call get_time_ns
    sub rax, r12
    mov r15, rax                            // ns_jit

    // Print results (evals/sec = BENCH_ITERS * 1e9 / ns)
    lea rdi, [msg_bench_hdr]
    call print_cstr
    mov edi, [g_bench_ksp_len]
    call print_u64
    lea rdi, [msg_bench_jitb]
    call print_cstr
    mov edi, [g_bench_jit_len]
    call print_u64
    lea rdi, [msg_rparen_nl]
    call print_cstr

    // Full VM
    lea rdi, [msg_bench_vm]
    call print_cstr
    mov eax, BENCH_ITERS
    imul rax, rax, 1000000000
    xor edx, edx
    div r13
    mov rdi, rax
    call print_u64
    lea rdi, [msg_bench_unit]
    call print_cstr

    // Stub VM
    lea rdi, [msg_bench_stub]
    call print_cstr
    mov eax, BENCH_ITERS
    imul rax, rax, 1000000000
    xor edx, edx
    div r14
    mov rdi, rax
    call print_u64
    lea rdi, [msg_bench_unit]
    call print_cstr

    // Native x64
    lea rdi, [msg_bench_jit]
    call print_cstr
    mov eax, BENCH_ITERS
    imul rax, rax, 1000000000
    xor edx, edx
    div r15
    mov rdi, rax
    call print_u64
    lea rdi, [msg_bench_unit]
    call print_cstr
    ret

// ============================================================================
// Read-only Test Sources & Messages
// ============================================================================
align 8
s_arg_fix:      byte "--fixtures", 0
fn_s1:          byte "sample1_live.ks", 0
fn_s2:          byte "sample2_trace.ks", 0
fn_s3:          byte "sample3_named.ks", 0
fn_s4:          byte "sample4_diff.ks", 0
fn_s5:          byte "sample5_anchor.ks", 0

mock_s_pkt:     byte "PKT_OK", 10
mock_s_regs:    byte "RAX=0x1234", 10
mock_s_ct:      byte "CONTRACT_OK", 10

src_wrap:       byte "0xffffffffffffffff 1 +"
src_wrap_end:
src_casts:      byte "0x12345 u8 0x45 = 0x12345 u16 0x2345 = and"
src_casts_end:
src_signed:     byte "-5 2 <s -9223372036854775808 -1 /s -9223372036854775808 = and -9223372036854775808 -1 %s 0 = and"
src_signed_end:
src_div0:       byte "42 0 /u"
src_div0_end:
src_addr_arith: byte "3 0x1000 addr 0x10 +"
src_addr_arith_end:

src_unk_prop:   byte "unknown 1 + known? not unknown 0 = known? not and true unknown and known? not and 42 known? and"
src_unk_prop_end:
src_unk_assert: byte "assert { 0x999999 mem64 0 = } ", 34, "unreadable mem", 34
src_unk_assert_end:
src_reg_unk_assert: byte "assert { reg.r11 0 = } ", 34, "unavail reg", 34
src_reg_unk_assert_end:
src_assert_fail: byte "assert { 1 2 = } ", 34, "expected fail", 34
src_assert_fail_end:

src_words_loop: byte ": add3 ( a -- b ) { 3 + } : add5 ( a -- b ) { add3 2 + } 0 10 times { add3 } add5"
src_words_loop_end:
src_bad_effect: byte ": bad ( a -- a b ) { dup drop }"
src_bad_effect_end:
src_underflow:  byte ": under ( -- a ) { + }"
src_underflow_end:
src_recursion:  byte ": rec ( -- ) { rec }"
src_recursion_end:
src_bad_loop:   byte "3 times { 1 }"
src_bad_loop_end:
src_pred_bad:   byte "1 emit true"
src_pred_bad_end:

src_fuel_loop:  byte "0 1000 times { 1 + }"
src_fuel_loop_end:
src_two_mems:   byte "0x10000 mem64 0x10008 mem64 +"
src_two_mems_end:
src_big_emit:   byte 34, "0123456789", 34, " emit"
src_big_emit_end:

src_mal1:       byte ": unclosed ( a -- b ) { 1 +"
src_mal1_end:
src_mal2:       byte "assert { true } ", 34, "unterminated"
src_mal2_end:

src_bench_pred: byte "reg.rcx 0x100 >u reg.rdi 15 & 0 != and"
src_bench_pred_end:

msg_pass_s1:    byte "[PASS] suite 1: arithmetic & overflow semantics", 10, 0
msg_pass_s2:    byte "[PASS] suite 2: unknown propagation & inconclusive asserts", 10, 0
msg_pass_s3:    byte "[PASS] suite 3: named words, bounded loops & static stack verification", 10, 0
msg_pass_s4:    byte "[PASS] suite 4: hard fuel, memory & output budgets", 10, 0
msg_pass_s5:    byte "[PASS] suite 5: malformed source & 700x deterministic bytecode fuzzing", 10, 0
msg_pass_s6:    byte "[PASS] suite 6: determinism (byte-identical KSC1 + identical execution)", 10, 0
msg_pass_s7:    byte "[PASS] suite 7: 500x randomized predicate equivalence (interp == native x64)", 10, 0
msg_pass_s8:    byte "[PASS] suite 8: all 5 architecture §7.2 sample scripts", 10, 0
msg_pass_s9:    byte "[PASS] suite 9: caller-supplied arena, budget errors & raised limits (>64w/>1024i/>256k/>2KiBs)", 10, 0
msg_all_pass:   byte "[PASS] ALL KSCRIPT TESTS PASSED", 10, 0
msg_mmap_err:   byte "[FAIL] mmap failed", 10, 0
msg_fail_pfx:   byte "[FAIL] ", 0
msg_fail_s1:    byte "suite 1 arith/overflow", 0
msg_fail_s2:    byte "suite 2 unknown propagation", 0
msg_fail_s3:    byte "suite 3 words/loops/verify", 0
msg_fail_s4:    byte "suite 4 budgets", 0
msg_fail_s5:    byte "suite 5 malformed/fuzz", 0
msg_fail_s6:    byte "suite 6 determinism", 0
msg_fail_s7:    byte "suite 7 pred compile/verify", 0
msg_fail_s7_eq: byte "suite 7 interp vs native mismatch", 0
msg_fail_s8:    byte "suite 8 sample scripts", 0
msg_fail_s9:    byte "suite 9 arena & limits", 0
msg_got:        byte " got=", 0
msg_want:       byte " want=", 0
msg_nl:         byte 10, 0
msg_rparen_nl:  byte ")", 10, 0
msg_bench_hdr:  byte "[BENCH] 1,000,000x predicate eval (KSP1 bytes=", 0
msg_bench_jitb: byte ", x64 bytes=", 0
msg_bench_vm:   byte "  full KSC1 VM (threaded): ", 0
msg_bench_stub: byte "  KSP1 stub interpreter:   ", 0
msg_bench_jit:  byte "  native x86-64 codegen:   ", 0
msg_bench_unit: byte " evals/sec", 10, 0

// ============================================================================
// Emit Imported Module Code & Data
// ============================================================================
emit linux.text
emit fmt.text
emit crc.rodata
emit crc.text
emit ver.rodata
emit ver.text
emit vm.rodata
emit vm.text
emit comp.rodata
emit comp.text
emit pstub.rodata
emit pstub.text
emit pjit.rodata
emit pjit.text

align 4096
text_end:

rw_start:
    qword 0
file_end:

// BSS (caller-allocated scratch & mock state)
g_fix_dir:       fill 8, 0
g_jit_buf:       fill 8, 0
g_rng_state:     fill 8, 0
g_img_len:       fill 4, 0
g_bench_img_len: fill 4, 0
g_bench_ksp_len: fill 4, 0
g_bench_jit_len: fill 4, 0
g_emit_len:      fill 4, 0
g_cmd_cnt:       fill 4, 0
g_last_cmd:      fill 4, 0
g_query_cnt:     fill 4, 0
g_mock_regs:     fill 144, 0
g_mock_mem:      fill 256, 0
g_bindings:      fill 88, 0
g_budget:        fill 32, 0
g_result:        fill 64, 0
g_err:           fill 24, 0
g_bench_ksp:     fill 256, 0
g_ksp_tmp:       fill 256, 0
g_path_buf:      fill 512, 0
g_emit_buf:      fill 4096, 0
g_file_buf:      fill 4096, 0
g_img_buf:       fill 16384, 0
g_fuzz_buf:      fill 16384, 0
g_compile_ws:    fill 65536, 0
g_big_src:       fill 32768, 0
g_big_img:       fill 65536, 0
emit crc.bss
mem_end:
