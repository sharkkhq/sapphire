// tools/kdb/replay/native/record.asm — Deterministic native rr-style recorder
// Dependencies: std/abi/linux.asm, std/str.asm, tools/kdb/target/linux/abi/ptrace_x64.asm,
//               tools/kdb/platform/linux/{sys,io}.asm, tools/kdb/trace/{format,writer,linux_io}.asm,
//               abi.asm, sys.asm, mem.asm, perf.asm, syscalls.asm, trace_io.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/str.asm" as str
import "../../target/linux/abi/ptrace_x64.asm" as pt
import "../../platform/linux/sys.asm" as psys
import "../../platform/linux/io.asm" as pio
import "../../trace/format.asm" as fmt
import "../../trace/writer.asm" as wr
import "../../trace/linux_io.asm" as lio
import "abi.asm" as abi
import "sys.asm" as rsys
import "mem.asm" as rmem
import "perf.asm" as perf
import "syscalls.asm" as sc
import "trace_io.asm" as tio

if_arch x86
    bits 64
end

// Recorder workspace (allocated via mmap_anon in caller or static BSS)
RR_EV_CAP        = 256
RR_ENC_CAP       = 524288          // 512 KiB KTR encode buffer
RR_MEM_CAP       = 262144          // 256 KiB per-syscall memory capture buffer
RR_PACK_CAP      = 262656          // 288 + 256 KiB pack buffer

struct RrRecState
    writer:         u8[128]         // KtrWriter (128B)
    kfile:          u8[16]          // KtrLinuxFile (16B)
    manifest:       u8[448]         // RrManifest (448B)
    entry_regs:     u8[216]         // UserRegsX64 (216B)
    exit_regs:      u8[216]         // UserRegsX64 (216B)
    rec_hdr:        u8[288]         // RrRecordHdr (288B)
    siginfo:        u8[128]         // siginfo_t (128B)
    ev_buf:         u64             // pointer to KtrEvent[RR_EV_CAP]
    enc_buf:        u64             // pointer to encode buffer
    mem_buf:        u64             // pointer to syscall mem capture buffer
    pack_buf:       u64             // pointer to pack buffer
    child_pid:      i64
    perf_fd:        i64
    ev_index:       u64
    in_syscall:     u32
    exiting:        u32
    sig_to_deliver: i32
    cur_sc_class:   i32
    start_ns:       u64
    cur_rcb:        u64
    argv_buf:       u8[4096]
    path_buf:       u8[304]
end

if_arch x86_64
    contract rr_record
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5120
        stack_net 0
    end
end

region rodata, align=8
s_rec_ok:       byte "[RR_RECORD] ok events=", 0
s_rec_sys:      byte " syscalls=", 0
s_rec_sig:      byte " signals=", 0
s_rec_rdtsc:    byte " rdtsc=", 0
s_rec_cpuid:    byte " cpuid=", 0
s_rec_rcb:      byte " rcb=", 0
s_rec_exit:     byte " exit=", 0
s_rec_ns:       byte " time_ns=", 0
s_ref_pfx:      byte "[RR_REFUSE] syscall=", 0
s_ref_reason:   byte " reason=", 0
s_err_perf:     byte "[RR_ERROR] perf_event_open or RCB read failed (multiplexed or unavailable)\n", 0
s_err_io:       byte "[RR_ERROR] trace I/O or mkdir failed\n", 0
s_err_fork:     byte "[RR_ERROR] fork or exec setup failed\n", 0
s_err_memcap:   byte "[RR_REFUSE] syscall output buffer exceeds 256 KiB capture limit\n", 0
align 8
empty_envp:     qword 0
end

region text, align=16
if_arch x86_64
    // rr_record(state=rdi, trace_dir=rsi, prog_argv=rdx, prog_argc=rcx) -> rax=0(ok), 1(err), 2(refused)
    // prog_argv[0] is program path; prog_argv[prog_argc] must be NULL.
    rr_record:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 88                     // local scratch: wstatus(8) + KtrWriterCfg(64) + align(16)
        mov rbx, rdi                    // RrRecState*
        mov r12, rsi                    // trace_dir cstr
        mov r13, rdx                    // prog_argv (char**)
        mov r14, rcx                    // prog_argc

        // Start timer
        call lio.ktr_linux_now_ns
        mov qword [rbx + RrRecState.start_ns], rax

        // Initialize scalar state
        mov qword [rbx + RrRecState.child_pid], -1
        mov qword [rbx + RrRecState.perf_fd], -1
        mov qword [rbx + RrRecState.ev_index], 0
        mov dword [rbx + RrRecState.in_syscall], 0
        mov dword [rbx + RrRecState.exiting], 0
        mov dword [rbx + RrRecState.sig_to_deliver], 0
        mov qword [rbx + RrRecState.cur_rcb], 0

        // Zero RrManifest (448 bytes = 56 qwords)
        xor eax, eax
        mov ecx, 56
        lea rdi, [rbx + RrRecState.manifest]
    .rec_zm:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .rec_zm

        // Populate manifest header basics
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.magic], abi.RR_MANIFEST_MAGIC
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.version], abi.RR_MANIFEST_VERSION
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.rcb_config], abi.PERF_RCB_CONFIG

        // Probe CPUID faulting availability (ARCH_SET_CPUID, 1 is a read-only probe when enabled)
        mov edi, abi.ARCH_SET_CPUID
        mov esi, 1
        call rsys.arch_prctl
        xor ecx, ecx
        test rax, rax
        jnz .rec_no_cpuid_f
        mov ecx, 1
    .rec_no_cpuid_f:
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.cpuid_faulting], ecx

        // Copy prog_path (prog_argv[0]) into manifest.prog_path
        mov rsi, qword [r13]
        lea rdi, [rbx + RrRecState.manifest + abi.RrManifest.prog_path]
        xor ecx, ecx
    .rec_cp_prog:
        cmp ecx, abi.RR_MAX_PATH - 1
        jae .rec_cp_prog_done
        mov al, byte [rsi + rcx]
        mov byte [rdi + rcx], al
        test al, al
        jz .rec_cp_prog_done
        inc ecx
        jmp .rec_cp_prog
    .rec_cp_prog_done:
        mov byte [rdi + rcx], 0
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.prog_path_len], ecx

        // Hash binary SHA-256
        mov rdi, qword [r13]
        lea rsi, [rbx + RrRecState.manifest + abi.RrManifest.bin_sha256]
        call pio.sha256_file
        test rax, rax
        js .rec_io_fail

        // Serialize argv into state.argv_buf (NUL-separated)
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.argc], r14d
        lea rdi, [rbx + RrRecState.argv_buf]
        xor r8d, r8d                    // byte offset
        xor r9d, r9d                    // arg idx
    .rec_ser_arg:
        cmp r9, r14
        jae .rec_ser_done
        mov rsi, qword [r13 + r9 * 8]
        xor ecx, ecx
    .rec_ser_ch:
        cmp r8d, abi.RR_MAX_ARGV_BYTES - 1
        jae .rec_io_fail
        mov al, byte [rsi + rcx]
        mov byte [rdi + r8], al
        inc r8
        inc rcx
        test al, al
        jnz .rec_ser_ch
        inc r9
        jmp .rec_ser_arg
    .rec_ser_done:
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.argv_bytes], r8d

        // Create trace_dir (ignore -EEXIST)
        mov rdi, sys.AT_FDCWD
        mov rsi, r12
        mov edx, 0x1ed                  // 0755
        call rsys.mkdirat
        test rax, rax
        jns .rec_dir_ok
        cmp rax, -sys.EEXIST
        jne .rec_io_fail
    .rec_dir_ok:

        // Open "<trace_dir>/events.ktr"
        mov rdi, r12
        lea rsi, [rel tio.s_events_name]
        lea rdx, [rbx + RrRecState.path_buf]
        call tio.join_path
        lea rdi, [rbx + RrRecState.path_buf]
        mov esi, 1                      // create_trunc
        call lio.ktr_linux_open
        test rax, rax
        js .rec_io_fail
        mov qword [rbx + RrRecState.kfile + lio.KtrLinuxFile.fd], rax
        mov qword [rbx + RrRecState.kfile + lio.KtrLinuxFile.write_pos], 0

        // Init KtrWriterCfg at [rsp + 16 .. rsp + 80)
        lea rdi, [rsp + 16]
        lea rax, [rel lio.ktr_linux_io_vtable]
        mov qword [rdi + wr.KtrWriterCfg.io_vtable], rax
        lea rax, [rbx + RrRecState.kfile]
        mov qword [rdi + wr.KtrWriterCfg.io_ctx], rax
        mov rax, qword [rbx + RrRecState.ev_buf]
        mov qword [rdi + wr.KtrWriterCfg.ev_buf], rax
        mov rax, qword [rbx + RrRecState.enc_buf]
        mov qword [rdi + wr.KtrWriterCfg.enc_buf], rax
        mov qword [rdi + wr.KtrWriterCfg.enc_cap], RR_ENC_CAP
        mov qword [rdi + wr.KtrWriterCfg.session_id_lo], 0x525242444B000001
        mov qword [rdi + wr.KtrWriterCfg.session_id_hi], 0
        mov dword [rdi + wr.KtrWriterCfg.ev_cap], RR_EV_CAP
        mov dword [rdi + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rsp + 16]
        call wr.ktr_writer_init
        test rax, rax
        js .rec_io_fail

        // Fork tracee child
        call psys.fork
        test rax, rax
        js .rec_fork_fail
        jz .rec_child

        // ---- Parent ----
        mov qword [rbx + RrRecState.child_pid], rax
        mov r15, rax                    // r15 = child_pid

        // Wait for initial SIGSTOP from child
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, r15
        jne .rec_fork_fail

        // Set ptrace options: TRACESYSGOOD | EXITKILL | TRACEEXEC
        mov edi, pt.PTRACE_SETOPTIONS
        mov rsi, r15
        xor edx, edx
        mov ecx, pt.PTRACE_O_TRACESYSGOOD | pt.PTRACE_O_EXITKILL | pt.PTRACE_O_TRACEEXEC
        call psys.ptrace
        test rax, rax
        js .rec_fork_fail

        // Continue child into execve()
        mov edi, pt.PTRACE_CONT
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rec_fork_fail

        // Wait for PTRACE_EVENT_EXEC
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, r15
        jne .rec_fork_fail
        mov eax, dword [rsp + 0]
        shr eax, 16
        cmp eax, pt.PTRACE_EVENT_EXEC
        jne .rec_fork_fail

        // Consume the syscall-exit stop of execve() so the tracee is cleanly at _start
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rec_fork_fail
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, r15
        jne .rec_fork_fail

        // At _start (after execve exit): capture initial regs & /proc/<pid>/maps hash
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail
        mov rax, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rip]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.initial_rip], rax
        mov rax, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rsp]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.initial_rsp], rax

        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.mem_buf]
        mov edx, RR_MEM_CAP
        call rmem.hash_proc_maps
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.maps_crc32c], eax

        // Open pinned RCB counter on child TID (counting mode, sample_period=0)
        mov rdi, r15
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        test rax, rax
        js .rec_perf_fail
        mov qword [rbx + RrRecState.perf_fd], rax

        mov rdi, rax
        call perf.perf_reset
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_enable
        test rax, rax
        js .rec_perf_fail

        // Emit RR_EV_EXEC (event 0, rcb=0)
        lea rdi, [rbx + RrRecState.rec_hdr]
        xor eax, eax
        mov ecx, 36                     // 288 / 8
    .rec_zh0:
        mov qword [rdi + rcx * 8 - 8], rax
        dec ecx
        jnz .rec_zh0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], 0
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_EXEC
        // Copy exit_regs (216B = 27 qwords) into rec_hdr.regs
        xor ecx, ecx
    .rec_cp_r0:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_r0

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]

        // ---- Main Record Loop ----
    .rec_loop:
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRecState.sig_to_deliver]
        mov dword [rbx + RrRecState.sig_to_deliver], 0
        call psys.ptrace
        test rax, rax
        js .rec_fork_fail

    .rec_wait:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rec_wait
        cmp rax, r15
        jne .rec_fork_fail

        // Read RCB counter
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rec_perf_fail
        mov qword [rbx + RrRecState.cur_rcb], rax

        // Decode wait4 status
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        je .rec_stopped

        // Process exited or was killed by signal
        mov ecx, eax
        and ecx, 0x7f
        test ecx, ecx
        jnz .rec_killed
        // Normal exit: code = (status >> 8) & 0xff
        shr eax, 8
        and eax, 0xff
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.exit_status], eax
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.exit_signal], 0
        jmp .rec_finish
    .rec_killed:
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.exit_status], -1
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.exit_signal], ecx
        jmp .rec_finish

    .rec_stopped:
        mov ecx, eax
        shr ecx, 8
        and ecx, 0xff                   // stop_signal
        mov edx, eax
        shr edx, 16                     // ptrace_event
        test edx, edx
        jnz .rec_loop                   // ignore unexpected ptrace event

        cmp ecx, pt.SIGTRAP | 0x80
        je .rec_syscall_stop

        // Signal-delivery stop! Check SIGSEGV for RDTSC/RDTSCP/CPUID trap first
        cmp ecx, pt.SIGSEGV
        je .rec_chk_trap_insn
        jmp .rec_real_signal

    .rec_chk_trap_insn:
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail

        // Peek 4 bytes at RIP
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rip]
        lea rdx, [rsp + 8]
        mov qword [rsp + 8], 0
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 2
        jb .rec_real_sigsegv

        movzx eax, byte [rsp + 8]
        cmp eax, 0x0f
        jne .rec_real_sigsegv
        movzx eax, byte [rsp + 9]
        cmp eax, 0x31                   // 0F 31 = RDTSC
        je .rec_emul_rdtsc
        cmp eax, 0xa2                   // 0F A2 = CPUID
        je .rec_emul_cpuid
        cmp eax, 0x01
        jne .rec_real_sigsegv
        movzx eax, byte [rsp + 10]
        cmp eax, 0xf9                   // 0F 01 F9 = RDTSCP
        je .rec_emul_rdtscp
        jmp .rec_real_sigsegv

    .rec_emul_rdtsc:
        xor eax, eax
        xor edx, edx
        rdtsc                           // eax=lo, edx=hi
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], rax
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rdx], rdx
        add qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rip], 2
        shl rdx, 32
        or rax, rdx
        mov r8, rax                     // aux0 = full 64-bit tsc
        xor r9d, r9d
        mov r10d, abi.RR_EV_RDTSC
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.rdtsc_count]
        jmp .rec_emit_trap

    .rec_emul_rdtscp:
        xor eax, eax
        xor edx, edx
        xor ecx, ecx
        rdtscp                          // eax=lo, edx=hi, ecx=aux
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], rax
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rdx], rdx
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rcx], rcx
        add qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rip], 3
        shl rdx, 32
        or rax, rdx
        mov r8, rax                     // aux0 = tsc
        mov r9, rcx                     // aux1 = tsc_aux
        mov r10d, abi.RR_EV_RDTSCP
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.rdtsc_count]
        jmp .rec_emit_trap

    .rec_emul_cpuid:
        // Save rbx (callee-saved & state ptr) around cpuid!
        push rbx
        mov eax, dword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax]
        mov ecx, dword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rcx]
        xor edx, edx
        cpuid
        mov r8d, eax
        mov r9d, ebx
        mov r10d, ecx
        mov r11d, edx
        pop rbx
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], r8
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rbx], r9
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rcx], r10
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rdx], r11
        add qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rip], 2
        shl r9, 32
        or r8, r9                       // aux0 = (ebx << 32) | eax
        shl r11, 32
        or r10, r11
        mov r9, r10                     // aux1 = (edx << 32) | ecx
        mov r10d, abi.RR_EV_CPUID
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.cpuid_count]

    .rec_emit_trap:
        // Save r8/r9/r10 across set_regs
        push r8
        push r9
        push r10
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.set_regs
        pop r10
        pop r9
        pop r8
        test rax, rax
        js .rec_fork_fail

        // Populate rec_hdr and emit
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], r10d
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], 0
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], r8
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], r9
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rt:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rt

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]
        // Suppress SIGSEGV
        mov dword [rbx + RrRecState.sig_to_deliver], 0
        jmp .rec_loop

    .rec_real_sigsegv:
        mov ecx, pt.SIGSEGV
    .rec_real_signal:
        // ecx = signal number
        mov dword [rbx + RrRecState.sig_to_deliver], ecx
        push rcx
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        mov rdi, r15
        lea rsi, [rbx + RrRecState.siginfo]
        call rmem.get_siginfo
        pop rcx

        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SIGNAL
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], 0
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], rcx
        movsxd rax, dword [rbx + RrRecState.siginfo + pt.SIGINFO_CODE]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rsig:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rsig

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.signal_count]
        jmp .rec_loop

    .rec_syscall_stop:
        cmp dword [rbx + RrRecState.in_syscall], 0
        jne .rec_syscall_exit

        // ---- Syscall Entry ----
        mov rdi, r15
        lea rsi, [rbx + RrRecState.entry_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail

        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        lea rsi, [rbx + RrRecState.entry_regs]
        call sc.syscall_classify
        cmp rax, abi.SYSCALL_REFUSE
        je .rec_refuse_syscall
        mov dword [rbx + RrRecState.cur_sc_class], eax

        // Special handling for exit / exit_group (never return from kernel!)
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rdi, abi.SYS_EXIT
        je .rec_sc_exit_now
        cmp rdi, abi.SYS_EXIT_GROUP
        je .rec_sc_exit_now

        mov dword [rbx + RrRecState.in_syscall], 1
        jmp .rec_loop

    .rec_sc_exit_now:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SYSCALL
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], abi.RR_FLAG_EXEC_SYSCALL
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], rdi
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_re:
        mov rax, qword [rbx + RrRecState.entry_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_re

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.syscall_count]
        mov dword [rbx + RrRecState.exiting], 1
        jmp .rec_loop

    .rec_syscall_exit:
        mov dword [rbx + RrRecState.in_syscall], 0
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail

        // Compute output memory buffer written by kernel
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        lea rsi, [rbx + RrRecState.entry_regs]
        lea rdx, [rbx + RrRecState.exit_regs]
        call sc.syscall_output_buf
        // rax = remote_addr, rdx = byte_len
        mov r8, rax                     // mem_addr
        mov r9, rdx                     // mem_len
        test r9, r9
        jz .rec_sc_no_mem
        cmp r9, RR_MEM_CAP
        ja .rec_refuse_memcap

        push r8
        push r9
        mov rdi, r15
        mov rsi, r8
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, r9
        call rmem.read_tracee_mem
        pop r9
        pop r8
        cmp rax, r9
        jne .rec_fork_fail

    .rec_sc_no_mem:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SYSCALL
        xor ecx, ecx
        cmp dword [rbx + RrRecState.cur_sc_class], abi.SYSCALL_EXEC_REPLAY
        jne .rec_sc_f0
        or ecx, abi.RR_FLAG_EXEC_SYSCALL
    .rec_sc_f0:
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rax, abi.SYS_MMAP
        jne .rec_sc_f1
        test r9, r9
        jz .rec_sc_f1
        or ecx, abi.RR_FLAG_MMAP_FILE
    .rec_sc_f1:
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], ecx
        mov rdx, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rdx
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], rax
        mov rax, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], r8
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], r9
        xor ecx, ecx
    .rec_cp_rx:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rx

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.syscall_count]
        jmp .rec_loop

    .rec_finish:
        // Emit RR_EV_EXIT
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_EXIT
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], 0
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.final_rcb], rax
        movsxd rax, dword [rbx + RrRecState.manifest + abi.RrManifest.exit_status]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax
        movsxd rax, dword [rbx + RrRecState.manifest + abi.RrManifest.exit_signal]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]

        // Finalize KTR writer & close events.ktr
        lea rdi, [rbx + RrRecState.writer]
        call wr.ktr_writer_finish
        mov rdi, qword [rbx + RrRecState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close

        // Close perf fd
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call rsys.sys_close

        // Record duration & total_events in manifest and write manifest.bin
        call lio.ktr_linux_now_ns
        sub rax, qword [rbx + RrRecState.start_ns]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.record_ns], rax
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.total_events], rax

        mov rdi, r12
        lea rsi, [rbx + RrRecState.manifest]
        lea rdx, [rbx + RrRecState.argv_buf]
        mov ecx, dword [rbx + RrRecState.manifest + abi.RrManifest.argv_bytes]
        call tio.write_manifest
        test rax, rax
        js .rec_io_fail

        // Print summary line
        lea rdi, [rel s_rec_ok]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.total_events]
        call pio.write_dec64
        lea rdi, [rel s_rec_sys]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.syscall_count]
        call pio.write_dec64
        lea rdi, [rel s_rec_sig]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.signal_count]
        call pio.write_dec64
        lea rdi, [rel s_rec_rdtsc]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.rdtsc_count]
        call pio.write_dec64
        lea rdi, [rel s_rec_cpuid]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.cpuid_count]
        call pio.write_dec64
        lea rdi, [rel s_rec_rcb]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.final_rcb]
        call pio.write_dec64
        lea rdi, [rel s_rec_exit]
        call pio.write_cstr
        movsxd rdi, dword [rbx + RrRecState.manifest + abi.RrManifest.exit_status]
        call pio.write_i64
        lea rdi, [rel s_rec_ns]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.manifest + abi.RrManifest.record_ns]
        call pio.write_dec64
        call pio.write_nl

        xor eax, eax
        jmp .rec_ret

    .rec_refuse_syscall:
        // Print explicit refusal diagnostic, kill child, return 2
        lea rdi, [rel s_ref_pfx]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        call pio.write_dec64
        lea rdi, [rel s_ref_reason]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        lea rsi, [rbx + RrRecState.entry_regs]
        call sc.syscall_refuse_reason
        mov rdi, rax
        call pio.write_cstr
        call pio.write_nl
        mov rdi, r15
        mov esi, pt.SIGKILL
        call psys.kill
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        mov rdi, qword [rbx + RrRecState.perf_fd]
        test rdi, rdi
        js .rec_ref_ret
        call rsys.sys_close
    .rec_ref_ret:
        mov rdi, qword [rbx + RrRecState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close
        mov eax, 2
        jmp .rec_ret

    .rec_refuse_memcap:
        lea rdi, [rel s_err_memcap]
        call pio.write_cstr
        mov rdi, r15
        mov esi, pt.SIGKILL
        call psys.kill
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call rsys.sys_close
        mov rdi, qword [rbx + RrRecState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close
        mov eax, 2
        jmp .rec_ret

    .rec_perf_fail:
        lea rdi, [rel s_err_perf]
        call pio.write_cstr
        jmp .rec_cleanup_err
    .rec_io_fail:
        lea rdi, [rel s_err_io]
        call pio.write_cstr
        jmp .rec_cleanup_err
    .rec_fork_fail:
        lea rdi, [rel s_err_fork]
        call pio.write_cstr
    .rec_cleanup_err:
        mov rdi, qword [rbx + RrRecState.child_pid]
        test rdi, rdi
        js .rec_err_ret
        mov esi, pt.SIGKILL
        call psys.kill
        mov rdi, qword [rbx + RrRecState.child_pid]
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
    .rec_err_ret:
        mov eax, 1
    .rec_ret:
        add rsp, 88
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ---- Child setup before execve ----
    .rec_child:
        // Disable ASLR
        mov edi, abi.ADDR_NO_RANDOMIZE
        call rsys.personality
        // Trap RDTSC/RDTSCP via SIGSEGV
        mov edi, abi.PR_SET_TSC
        mov esi, abi.PR_TSC_SIGSEGV
        xor edx, edx
        xor ecx, ecx
        xor r8d, r8d
        call rsys.prctl
        // Trap CPUID via SIGSEGV if supported
        mov edi, abi.ARCH_SET_CPUID
        xor esi, esi
        call rsys.arch_prctl
        // Elect ptrace (PTRACE_TRACEME = 0)
        xor edi, edi
        xor esi, esi
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        // Stop self so parent can set PTRACE_O_TRACESYSGOOD|EXITKILL|TRACEEXEC before execve
        call rsys.getpid
        mov rdi, rax
        mov esi, pt.SIGSTOP
        call psys.kill
        // execve(prog_argv[0], prog_argv, empty_envp)
        mov rdi, qword [r13]
        mov rsi, r13
        lea rdx, [rel empty_envp]
        call psys.execve
        mov edi, 127
        call linux.exit
end
end
