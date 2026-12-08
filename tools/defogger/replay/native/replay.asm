// tools/defogger/replay/native/replay.asm — Deterministic native rr-style replayer, verifier & checker
// Dependencies: std/abi/linux.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               tools/defogger/target/linux/memory.asm, tools/defogger/platform/linux/{sys,io}.asm,
//               tools/defogger/trace/{format,reader,linux_io}.asm, abi.asm, sys.asm, mem.asm,
//               perf.asm, trace_io.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as pio
import "defogger/trace/format.asm" as fmt
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/linux_io.asm" as lio
import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/sys.asm" as rsys
import "defogger/replay/native/mem.asm" as rmem
import "defogger/replay/native/perf.asm" as perf
import "defogger/replay/native/iouring.asm" as iour
import "defogger/replay/native/trace_io.asm" as tio

if_arch x86
    bits 64
end

RR_RDR_SCRATCH_CAP = 524288        // 512 KiB KTR reader scratch buffer
RR_MAX_ARGV_PTRS   = 64

struct RrRepState
    reader:         u8[96]          // KtrReader (96B)
    kfile:          u8[16]          // KtrLinuxFile (16B)
    manifest:       u8[448]         // RrManifest (448B)
    chunk_hdr:      u8[96]          // KtrChunkHeader (96B)
    cur_regs:       u8[216]         // UserRegsX64 (216B)
    siginfo:        u8[128]         // siginfo_t (128B)
    skid:           u8[32]          // RrSkidStats (32B)
    scratch_buf:    u64             // pointer to 512 KiB reader scratch
    child_pid:      i64
    perf_fd:        i64
    base_rcb:       u64
    cur_rcb:        u64
    ev_replayed:    u64
    stop_at_ev:     i64             // -1 = full replay, >=0 = stop after event N
    pending_sig:    i32
    after_sysemu:   u32
    expect_sigchld: u32
    start_ns:       u64
    thread_count:   u32
    cur_tidx:       u32
    threads:        u8[2048]        // 16 * RrThread (128B each)
    fd_map:         i32[1024]       // 16 * 64 rec_fd -> live_fd (-1 = identity)
    saved_hdr:      u8[288]         // copy of current RrRecordHdr (safe across blob reads)
    cur_sha256:     u8[32]
    argv_ptrs:      u64[64]
    argv_buf:       u8[4096]
    path_buf:       u8[304]
end

if_arch x86_64
    contract _rep_fd_get
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _rep_fd_set
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _rep_fd_copy
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract report_divergence
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract verify_regs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end
    contract verify_xstate
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2880
        stack_net 0
    end
    contract next_rr_record
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract next_rr_blob
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract _rep_restore_streamed_mem
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract _rep_switch_to_rec_tid
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract rr_check
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4960
        stack_net 0
    end
    contract rr_replay
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5248
        stack_net 0
    end
end

region rodata, align=8
s_div_ev:       byte "[RR_DIVERGENCE] event=", 0
s_div_fld:      byte " field=", 0
s_div_exp:      byte " expected=0x", 0
s_div_act:      byte " actual=0x", 0

s_rep_ok:       byte "[RR_REPLAY] ok events=", 0
s_rep_rcb:      byte " rcb=", 0
s_rep_rip:      byte " rip=0x", 0
s_rep_rax:      byte " rax=0x", 0
s_rep_skid_n:   byte " skid_samples=", 0
s_rep_skid_lo:  byte " skid_min=", 0
s_rep_skid_hi:  byte " skid_max=", 0
s_rep_ns:       byte " time_ns=", 0

s_chk_ok:       byte "[RR_CHECK] ok chunks=", 0
s_chk_ev:       byte " events=", 0
s_chk_sys:      byte " syscalls=", 0
s_chk_sig:      byte " signals=", 0
s_chk_rdtsc:    byte " rdtsc=", 0
s_chk_cpuid:    byte " cpuid=", 0
s_chk_rcb:      byte " rcb=", 0
s_chk_bad_man:  byte "[RR_CHECK] FAIL invalid or corrupted manifest.bin\n", 0
s_chk_bad_sha:  byte "[RR_CHECK] FAIL binary SHA-256 mismatch (executable changed since recording)\n", 0
s_chk_bad_ktr:  byte "[RR_CHECK] FAIL corrupted or truncated events.ktr\n", 0

s_fld_rcb:      byte "rcb", 0
s_fld_overshoot: byte "rcb_overshoot", 0
s_fld_syscall:  byte "syscall_nr", 0
s_fld_stop:     byte "stop_kind", 0
s_fld_exit:     byte "exit_status", 0
s_fld_mxcsr:    byte "mxcsr", 0
s_fld_xstate:   byte "xstate", 0
s_fld_r15:      byte "r15", 0
s_fld_r14:      byte "r14", 0
s_fld_r13:      byte "r13", 0
s_fld_r12:      byte "r12", 0
s_fld_rbp:      byte "rbp", 0
s_fld_rbx:      byte "rbx", 0
s_fld_r11:      byte "r11", 0
s_fld_r10:      byte "r10", 0
s_fld_r9:       byte "r9", 0
s_fld_r8:       byte "r8", 0
s_fld_rax:      byte "rax", 0
s_fld_rcx:      byte "rcx", 0
s_fld_rdx:      byte "rdx", 0
s_fld_rsi:      byte "rsi", 0
s_fld_rdi:      byte "rdi", 0
s_fld_rip:      byte "rip", 0
s_fld_eflags:   byte "eflags", 0
s_fld_rsp:      byte "rsp", 0

align 8
reg_check_offsets:
    qword 0, 8, 16, 24, 32, 40, 48, 56, 64, 72, 80, 88, 96, 104, 112, 128, 144, 152
reg_check_names:
    qword s_fld_r15, s_fld_r14, s_fld_r13, s_fld_r12, s_fld_rbp, s_fld_rbx
    qword s_fld_r11, s_fld_r10, s_fld_r9,  s_fld_r8,  s_fld_rax, s_fld_rcx
    qword s_fld_rdx, s_fld_rsi, s_fld_rdi, s_fld_rip, s_fld_eflags, s_fld_rsp
REG_CHECK_COUNT = 18

align 8
rep_empty_envp: qword 0
end

region text, align=16
if_arch x86_64
    // report_divergence(ev_idx=rdi, field_cstr=rsi, expected=rdx, actual=rcx)
    report_divergence:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14, rcx

        lea rdi, [rel s_div_ev]
        call pio.write_cstr
        mov rdi, rbx
        call pio.write_dec64
        lea rdi, [rel s_div_fld]
        call pio.write_cstr
        mov rdi, r12
        call pio.write_cstr
        lea rdi, [rel s_div_exp]
        call pio.write_cstr
        mov rdi, r13
        call pio.write_hex64
        lea rdi, [rel s_div_act]
        call pio.write_cstr
        mov rdi, r14
        call pio.write_hex64
        call pio.write_nl

        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // verify_regs(actual=rdi, expected=rsi, skip_rax=rdx, ev_idx=rcx) -> rax=0 if match, -1 if diverged
    verify_regs:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                    // actual UserRegsX64*
        mov r12, rsi                    // expected UserRegsX64*
        mov r13, rdx                    // skip_rax flag
        mov r14, rcx                    // ev_idx
        xor r15d, r15d                  // index 0..17

    .vr_loop:
        cmp r15d, REG_CHECK_COUNT
        jae .vr_ok
        lea rax, [rel reg_check_offsets]
        mov rcx, qword [rax + r15 * 8]  // byte offset in UserRegsX64

        // Skip rax (offset 80) if skip_rax != 0
        cmp rcx, pt.UserRegsX64.rax
        jne .vr_chk_efl
        test r13, r13
        jnz .vr_next

    .vr_chk_efl:
        mov rdx, qword [r12 + rcx]      // expected
        mov r8, qword [rbx + rcx]       // actual
        cmp rcx, pt.UserRegsX64.eflags
        jne .vr_cmp
        // Mask out RF (0x10000) and TF (0x100) in eflags; compare architectural status flags
        and rdx, 0x00000DFF
        and r8,  0x00000DFF
    .vr_cmp:
        cmp rdx, r8
        je .vr_next

        // Mismatch! Report exact divergence
        mov rdi, r14
        lea rax, [rel reg_check_names]
        mov rsi, qword [rax + r15 * 8]
        mov rcx, r8                     // actual
        call report_divergence
        mov rax, -1
        jmp .vr_ret

    .vr_next:
        inc r15d
        jmp .vr_loop

    .vr_ok:
        xor eax, eax
    .vr_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // verify_xstate(tid=rdi, hdr=rsi, ev_idx=rdx) -> rax=0 if match, -1 if diverged
    // Verifies MXCSR and CRC32C of XMM/YMM/ZMM/opmask vector state at every event.
    verify_xstate:
        push rbx
        push r12
        push r13
        sub rsp, 24
        mov rbx, rdi                    // tid
        mov r12, rsi                    // RrRecordHdr*
        mov r13, rdx                    // ev_idx
        mov dword [rsp], 0
        mov rdi, rbx
        mov rsi, rsp
        call rmem.hash_xstate
        mov ecx, dword [rsp]            // actual mxcsr
        mov edx, dword [r12 + abi.RrRecordHdr.mxcsr]
        cmp ecx, edx
        jne .vx_div_mxcsr
        mov ecx, eax                    // actual xstate_crc32c
        mov edx, dword [r12 + abi.RrRecordHdr.xstate_crc32c]
        cmp ecx, edx
        jne .vx_div_xstate
        xor eax, eax
        jmp .vx_ret
    .vx_div_mxcsr:
        mov rdi, r13
        lea rsi, [rel s_fld_mxcsr]
        // rdx = expected, rcx = actual
        call report_divergence
        mov rax, -1
        jmp .vx_ret
    .vx_div_xstate:
        mov rdi, r13
        lea rsi, [rel s_fld_xstate]
        call report_divergence
        mov rax, -1
    .vx_ret:
        add rsp, 24
        pop r13
        pop r12
        pop rbx
        ret

    // next_rr_record(reader=rdi, chunk_hdr=rsi) -> rax=0(found in reader.scratch_buf), 1(EOF), <0(err)
    next_rr_record:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
    .nr_loop:
        mov rdi, rbx
        mov rsi, r12
        xor edx, edx
        xor ecx, ecx
        call rdr.ktr_reader_next_chunk
        cmp rax, fmt.KTR_ERR_EOF
        je .nr_eof
        test rax, rax
        js .nr_ret
        cmp word [r12 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_NONDET_INPUT
        jne .nr_loop
        xor eax, eax
        jmp .nr_ret
    .nr_eof:
        mov eax, 1
    .nr_ret:
        pop r12
        pop rbx
        ret

    // next_rr_blob(reader=rdi, chunk_hdr=rsi) -> rax=stored_bytes (>0) or <0 on EOF/err
    next_rr_blob:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
    .nb_loop:
        mov rdi, rbx
        mov rsi, r12
        xor edx, edx
        xor ecx, ecx
        call rdr.ktr_reader_next_chunk
        test rax, rax
        js .nb_ret
        cmp word [r12 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_BLOB
        jne .nb_loop
        mov rax, qword [r12 + fmt.KtrChunkHeader.stored_bytes]
    .nb_ret:
        pop r12
        pop rbx
        ret

    // _rep_restore_streamed_mem(state=rdi, tid=rsi, hdr=rdx) -> rax=0 or -1
    // Restores >256 KiB syscall output buffer from following KTR_CHUNK_BLOB chunks.
    _rep_restore_streamed_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                    // RrRepState*
        mov r12, rsi                    // tid
        mov r13, rdx                    // RrRecordHdr*
        mov r14, qword [r13 + abi.RrRecordHdr.aux1]     // remote_addr
        xor r15d, r15d                  // off = 0
    .rs_loop:
        cmp r15, qword [r13 + abi.RrRecordHdr.mem_len]
        jae .rs_ok
        lea rdi, [rbx + RrRepState.reader]
        lea rsi, [rbx + RrRepState.chunk_hdr]
        call next_rr_blob
        test rax, rax
        jle .rs_err
        mov rcx, rax                    // chunk len
        push rcx
        mov rdi, r12
        lea rsi, [r14 + r15]
        mov rdx, qword [rbx + RrRepState.scratch_buf]
        call rmem.write_tracee_mem
        pop rcx
        cmp rax, rcx
        jne .rs_err
        add r15, rcx
        jmp .rs_loop
    .rs_ok:
        xor eax, eax
        jmp .rs_ret
    .rs_err:
        mov rax, -1
    .rs_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _rep_fd_get(state=rdi, tidx=rsi, rec_fd=rdx) -> rax=live_fd
    _rep_fd_get:
        mov rax, rdx
        test edx, edx
        js .rfg_ret
        cmp edx, abi.RR_MAX_OWNED_FDS
        jae .rfg_ret
        mov rcx, rsi
        shl rcx, 6
        add rcx, rdx
        movsxd rcx, dword [rdi + RrRepState.fd_map + rcx * 4]
        test rcx, rcx
        js .rfg_ret
        mov rax, rcx
    .rfg_ret:
        ret

    // _rep_fd_set(state=rdi, tidx=rsi, rec_fd=rdx, live_fd=rcx)
    _rep_fd_set:
        test edx, edx
        js .rfs_done
        cmp edx, abi.RR_MAX_OWNED_FDS
        jae .rfs_done
        mov rax, rsi
        shl rax, 7
        mov r8, qword [rdi + RrRepState.threads + rax + abi.RrThread.tgid]
        xor r9d, r9d
    .rfs_lp:
        cmp r9d, dword [rdi + RrRepState.thread_count]
        jae .rfs_done
        mov rax, r9
        shl rax, 7
        cmp dword [rdi + RrRepState.threads + rax + abi.RrThread.alive], 0
        je .rfs_next
        cmp qword [rdi + RrRepState.threads + rax + abi.RrThread.tgid], r8
        jne .rfs_next
        mov r10, r9
        shl r10, 6
        add r10, rdx
        mov dword [rdi + RrRepState.fd_map + r10 * 4], ecx
    .rfs_next:
        inc r9d
        jmp .rfs_lp
    .rfs_done:
        ret

    // _rep_fd_copy(state=rdi, dst_tidx=rsi, src_tidx=rdx)
    _rep_fd_copy:
        mov r8, rsi
        shl r8, 8                       // * 256 bytes (64 * 4)
        lea r8, [rdi + RrRepState.fd_map + r8]
        mov r9, rdx
        shl r9, 8
        lea r9, [rdi + RrRepState.fd_map + r9]
        xor ecx, ecx
    .rfc_lp:
        mov rax, qword [r9 + rcx]
        mov qword [r8 + rcx], rax
        add rcx, 8
        cmp rcx, 256
        jb .rfc_lp
        ret

    // _rep_switch_to_rec_tid(state=rdi, rec_tid=rsi) -> rax=live_tid or -1
    _rep_switch_to_rec_tid:
        // Save current thread slot
        mov eax, dword [rdi + RrRepState.cur_tidx]
        shl rax, 7
        lea rcx, [rdi + RrRepState.threads + rax]
        mov rdx, qword [rdi + RrRepState.perf_fd]
        mov qword [rcx + abi.RrThread.perf_fd], rdx
        mov rdx, qword [rdi + RrRepState.base_rcb]
        mov qword [rcx + abi.RrThread.base_rcb], rdx
        mov rdx, qword [rdi + RrRepState.cur_rcb]
        mov qword [rcx + abi.RrThread.cur_rcb], rdx
        mov edx, dword [rdi + RrRepState.after_sysemu]
        mov dword [rcx + abi.RrThread.after_sysemu], edx
        mov edx, dword [rdi + RrRepState.pending_sig]
        mov dword [rcx + abi.RrThread.sig_to_deliver], edx

        // If rec_tid == 0 (legacy trace), keep thread 0
        test esi, esi
        jz .st_idx0
        xor r8d, r8d
    .st_find:
        cmp r8d, dword [rdi + RrRepState.thread_count]
        jae .st_err
        mov rax, r8
        shl rax, 7
        cmp dword [rdi + RrRepState.threads + rax + abi.RrThread.rec_tid], esi
        je .st_load
        inc r8d
        jmp .st_find
    .st_idx0:
        xor r8d, r8d
        xor eax, eax
    .st_load:
        mov dword [rdi + RrRepState.cur_tidx], r8d
        lea rcx, [rdi + RrRepState.threads + rax]
        mov rdx, qword [rcx + abi.RrThread.perf_fd]
        mov qword [rdi + RrRepState.perf_fd], rdx
        mov rdx, qword [rcx + abi.RrThread.base_rcb]
        mov qword [rdi + RrRepState.base_rcb], rdx
        mov rdx, qword [rcx + abi.RrThread.cur_rcb]
        mov qword [rdi + RrRepState.cur_rcb], rdx
        mov edx, dword [rcx + abi.RrThread.after_sysemu]
        mov dword [rdi + RrRepState.after_sysemu], edx
        mov edx, dword [rcx + abi.RrThread.sig_to_deliver]
        mov dword [rdi + RrRepState.pending_sig], edx
        mov rax, qword [rcx + abi.RrThread.tid]
        ret
    .st_err:
        mov rax, -1
        ret

    // rr_check(state=rdi, trace_dir=rsi) -> rax=0(ok), 1(invalid/corrupted)
    rr_check:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi

        // Read & verify manifest.bin
        mov rdi, r12
        lea rsi, [rbx + RrRepState.manifest]
        lea rdx, [rbx + RrRepState.argv_buf]
        mov ecx, abi.RR_MAX_ARGV_BYTES
        call tio.read_manifest
        test rax, rax
        js .chk_bad_man

        // Verify binary SHA-256 matches recorded executable
        lea rdi, [rbx + RrRepState.manifest + abi.RrManifest.prog_path]
        lea rsi, [rbx + RrRepState.cur_sha256]
        call pio.sha256_file
        test rax, rax
        js .chk_bad_sha
        xor ecx, ecx
    .chk_sha_cmp:
        mov rax, qword [rbx + RrRepState.manifest + abi.RrManifest.bin_sha256 + rcx]
        cmp rax, qword [rbx + RrRepState.cur_sha256 + rcx]
        jne .chk_bad_sha
        add rcx, 8
        cmp rcx, 32
        jb .chk_sha_cmp

        // Open and validate events.ktr
        mov rdi, r12
        lea rsi, [rel tio.s_events_name]
        lea rdx, [rbx + RrRepState.path_buf]
        call tio.join_path
        lea rdi, [rbx + RrRepState.path_buf]
        xor esi, esi                    // O_RDWR (read existing)
        call lio.ktr_linux_open
        test rax, rax
        js .chk_bad_ktr
        mov qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.fd], rax
        mov qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.write_pos], 0

        lea rdi, [rbx + RrRepState.reader]
        lea rsi, [rel lio.ktr_linux_io_vtable]
        lea rdx, [rbx + RrRepState.kfile]
        mov rcx, qword [rbx + RrRepState.scratch_buf]
        mov r8d, RR_RDR_SCRATCH_CAP
        call rdr.ktr_reader_open
        test rax, rax
        js .chk_close_ktr

        lea rdi, [rbx + RrRepState.reader]
        xor esi, esi                    // do_truncate = 0 (read-only check)
        call rdr.ktr_reader_validate_and_recover
        // Verify valid_end_off == file_size (no torn tail / corruption)
        cmp rdx, qword [rbx + RrRepState.reader + rdr.KtrReader.file_size]
        jne .chk_close_ktr

        mov rdi, qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close

        // Print summary
        lea rdi, [rel s_chk_ok]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.reader + rdr.KtrReader.valid_chunks]
        call pio.write_dec64
        lea rdi, [rel s_chk_ev]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.manifest + abi.RrManifest.total_events]
        call pio.write_dec64
        lea rdi, [rel s_chk_sys]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.manifest + abi.RrManifest.syscall_count]
        call pio.write_dec64
        lea rdi, [rel s_chk_sig]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.manifest + abi.RrManifest.signal_count]
        call pio.write_dec64
        lea rdi, [rel s_chk_rdtsc]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.manifest + abi.RrManifest.rdtsc_count]
        call pio.write_dec64
        lea rdi, [rel s_chk_cpuid]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.manifest + abi.RrManifest.cpuid_count]
        call pio.write_dec64
        lea rdi, [rel s_chk_rcb]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.manifest + abi.RrManifest.final_rcb]
        call pio.write_dec64
        call pio.write_nl

        xor eax, eax
        jmp .chk_ret

    .chk_close_ktr:
        mov rdi, qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close
    .chk_bad_ktr:
        lea rdi, [rel s_chk_bad_ktr]
        call pio.write_cstr
        mov eax, 1
        jmp .chk_ret
    .chk_bad_man:
        lea rdi, [rel s_chk_bad_man]
        call pio.write_cstr
        mov eax, 1
        jmp .chk_ret
    .chk_bad_sha:
        lea rdi, [rel s_chk_bad_sha]
        call pio.write_cstr
        mov eax, 1
    .chk_ret:
        pop r12
        pop rbx
        ret

    // rr_replay(state=rdi, trace_dir=rsi, stop_at_ev=rdx) -> rax=0(ok), 1(divergence/err)
    rr_replay:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 56                     // [rsp+0]=wstatus, [rsp+8]=insn_bytes, [rsp+16]=orig_byte, [rsp+24]=period, [rsp+32]=mmap_prot
        mov rbx, rdi                    // RrRepState*
        mov r12, rsi                    // trace_dir
        mov qword [rbx + RrRepState.stop_at_ev], rdx

        call lio.ktr_linux_now_ns
        mov qword [rbx + RrRepState.start_ns], rax

        // Init state
        mov qword [rbx + RrRepState.child_pid], -1
        mov qword [rbx + RrRepState.perf_fd], -1
        mov qword [rbx + RrRepState.base_rcb], 0
        mov qword [rbx + RrRepState.cur_rcb], 0
        mov qword [rbx + RrRepState.ev_replayed], 0
        mov dword [rbx + RrRepState.pending_sig], 0
        mov dword [rbx + RrRepState.after_sysemu], 0
        mov dword [rbx + RrRepState.expect_sigchld], 0
        mov dword [rbx + RrRepState.thread_count], 0
        mov dword [rbx + RrRepState.cur_tidx], 0
        xor eax, eax
        mov ecx, 256                    // 2048B threads[] = 256 qwords
        lea rdi, [rbx + RrRepState.threads]
    .rep_zthr:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .rep_zthr
        // Init fd_map[] = -1 (1024 i32s = 512 qwords of -1)
        mov rax, -1
        mov ecx, 512
        lea rdi, [rbx + RrRepState.fd_map]
    .rep_zfdm:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .rep_zfdm
        mov qword [rbx + RrRepState.skid + abi.RrSkidStats.samples], 0
        mov qword [rbx + RrRepState.skid + abi.RrSkidStats.min_skid], 0x7fffffff
        mov qword [rbx + RrRepState.skid + abi.RrSkidStats.max_skid], -0x7fffffff
        mov qword [rbx + RrRepState.skid + abi.RrSkidStats.sum_skid], 0

        // Read manifest.bin
        mov rdi, r12
        lea rsi, [rbx + RrRepState.manifest]
        lea rdx, [rbx + RrRepState.argv_buf]
        mov ecx, abi.RR_MAX_ARGV_BYTES
        call tio.read_manifest
        test rax, rax
        js .rep_bad_man

        // Verify binary SHA-256
        lea rdi, [rbx + RrRepState.manifest + abi.RrManifest.prog_path]
        lea rsi, [rbx + RrRepState.cur_sha256]
        call pio.sha256_file
        test rax, rax
        js .rep_bad_sha
        xor ecx, ecx
    .rep_sha_cmp:
        mov rax, qword [rbx + RrRepState.manifest + abi.RrManifest.bin_sha256 + rcx]
        cmp rax, qword [rbx + RrRepState.cur_sha256 + rcx]
        jne .rep_bad_sha
        add rcx, 8
        cmp rcx, 32
        jb .rep_sha_cmp

        // Reconstruct argv_ptrs from NUL-separated argv_buf
        mov r8d, dword [rbx + RrRepState.manifest + abi.RrManifest.argc]
        cmp r8d, RR_MAX_ARGV_PTRS - 1
        jae .rep_bad_man
        lea rsi, [rbx + RrRepState.argv_buf]
        lea rdi, [rbx + RrRepState.argv_ptrs]
        xor ecx, ecx                    // arg index
        xor edx, edx                    // byte offset
    .rep_mk_argv:
        cmp ecx, r8d
        jae .rep_mk_argv_done
        lea rax, [rsi + rdx]
        mov qword [rdi + rcx * 8], rax
    .rep_skip_nul:
        mov al, byte [rsi + rdx]
        inc rdx
        test al, al
        jnz .rep_skip_nul
        inc ecx
        jmp .rep_mk_argv
    .rep_mk_argv_done:
        mov qword [rdi + rcx * 8], 0

        // Open events.ktr
        mov rdi, r12
        lea rsi, [rel tio.s_events_name]
        lea rdx, [rbx + RrRepState.path_buf]
        call tio.join_path
        lea rdi, [rbx + RrRepState.path_buf]
        xor esi, esi
        call lio.ktr_linux_open
        test rax, rax
        js .rep_bad_ktr
        mov qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.fd], rax
        mov qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.write_pos], 0

        lea rdi, [rbx + RrRepState.reader]
        lea rsi, [rel lio.ktr_linux_io_vtable]
        lea rdx, [rbx + RrRepState.kfile]
        mov rcx, qword [rbx + RrRepState.scratch_buf]
        mov r8d, RR_RDR_SCRATCH_CAP
        call rdr.ktr_reader_open
        test rax, rax
        js .rep_close_ktr

        // Fork replay tracee
        call psys.fork
        test rax, rax
        js .rep_close_ktr
        jz .rep_child

        // ---- Parent ----
        mov qword [rbx + RrRepState.child_pid], rax
        mov r15, rax                    // r15 = child_pid

        // Wait for initial SIGSTOP
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, r15
        jne .rep_fail_kill

        // Set ptrace options (including TRACECLONE/TRACEFORK/TRACEVFORK/TRACEVFORKDONE for process trees)
        mov edi, pt.PTRACE_SETOPTIONS
        mov rsi, r15
        xor edx, edx
        mov ecx, pt.PTRACE_O_TRACESYSGOOD | pt.PTRACE_O_EXITKILL | pt.PTRACE_O_TRACEEXEC | pt.PTRACE_O_TRACECLONE | pt.PTRACE_O_TRACEFORK | pt.PTRACE_O_TRACEVFORK | abi.PTRACE_O_TRACEVFORKDONE
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

        // Continue into execve
        mov edi, pt.PTRACE_CONT
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

        // Wait for PTRACE_EVENT_EXEC
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        shr eax, 16
        cmp eax, pt.PTRACE_EVENT_EXEC
        jne .rep_fail_kill

        // Consume the syscall-exit stop of execve() so the tracee is cleanly at _start
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, r15
        jne .rep_fail_kill

        // At _start (after execve exit):
        // 1. Re-arm CPUID faulting via injected arch_prctl(ARCH_SET_CPUID, 0)
        mov rdi, r15
        call rmem.inject_arch_set_cpuid

        // 2. Patch vDSO __vdso_clock_gettime/gettimeofday/time/getcpu to syscalls (identical to record)
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rsp]
        mov rdx, qword [rbx + RrRepState.scratch_buf]
        mov ecx, RR_RDR_SCRATCH_CAP
        call rmem.patch_vdso_clock_gettime

        // Open pinned RCB counter on child TID (counting mode)
        mov rdi, r15
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        test rax, rax
        js .rep_fail_kill
        mov qword [rbx + RrRepState.perf_fd], rax
        mov rdi, rax
        call perf.perf_reset
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_enable
        test rax, rax
        js .rep_fail_kill

        // Read event 0 (RR_EV_EXEC) and verify initial state
        lea rdi, [rbx + RrRepState.reader]
        lea rsi, [rbx + RrRepState.chunk_hdr]
        call next_rr_record
        test rax, rax
        jnz .rep_fail_kill
        mov r13, qword [rbx + RrRepState.scratch_buf]   // r13 = RrRecordHdr*

        // Register thread 0 in threads[] with rec_tid = hdr0.tid
        mov qword [rbx + RrRepState.threads + abi.RrThread.tid], r15
        mov eax, dword [r13 + abi.RrRecordHdr.tid]
        mov qword [rbx + RrRepState.threads + abi.RrThread.rec_tid], rax
        mov qword [rbx + RrRepState.threads + abi.RrThread.tgid], r15
        mov qword [rbx + RrRepState.threads + abi.RrThread.rec_tgid], rax
        mov rax, qword [rbx + RrRepState.perf_fd]
        mov qword [rbx + RrRepState.threads + abi.RrThread.perf_fd], rax
        mov dword [rbx + RrRepState.threads + abi.RrThread.alive], 1
        mov dword [rbx + RrRepState.thread_count], 1
        mov dword [rbx + RrRepState.cur_tidx], 0

        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill

        // Verify initial GP regs & xstate match event 0
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        xor edx, edx
        xor ecx, ecx
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        xor edx, edx
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        inc qword [rbx + RrRepState.ev_replayed]

        // Check --to 0
        cmp qword [rbx + RrRepState.stop_at_ev], 0
        je .rep_done_ok

        // ---- Main Replay Loop: drive each recorded event ----
    .rep_loop:
        lea rdi, [rbx + RrRepState.reader]
        lea rsi, [rbx + RrRepState.chunk_hdr]
        call next_rr_record
        cmp rax, 1
        je .rep_done_ok                 // EOF
        test rax, rax
        js .rep_fail_kill

        // Copy RrRecordHdr (288B = 36 qwords) into saved_hdr so r13 stays valid across blob reads
        mov rsi, qword [rbx + RrRepState.scratch_buf]
        lea r13, [rbx + RrRepState.saved_hdr]
        xor ecx, ecx
    .rep_cp_hdr:
        mov rax, qword [rsi + rcx * 8]
        mov qword [r13 + rcx * 8], rax
        inc ecx
        cmp ecx, 36
        jb .rep_cp_hdr
        mov r14, qword [r13 + abi.RrRecordHdr.ev_index] // r14 = ev_index

        // Switch active task to the recorded event's tid (for ALL event types, including RR_EV_EXIT!)
        mov rdi, rbx
        mov esi, dword [r13 + abi.RrRecordHdr.tid]
        call _rep_switch_to_rec_tid
        test rax, rax
        js .rep_fail_kill
        mov r15, rax                    // live_tid for this event!

        mov eax, dword [r13 + abi.RrRecordHdr.ev_type]
        cmp eax, abi.RR_EV_EXIT
        je .rep_ev_exit
        cmp eax, abi.RR_EV_EXEC
        je .rep_ev_child_exec
        cmp eax, abi.RR_EV_VFORK_START
        je .rep_ev_vfork_start
        cmp eax, abi.RR_EV_SYSCALL
        je .rep_ev_syscall
        cmp eax, abi.RR_EV_RDTSC
        je .rep_ev_trap_insn
        cmp eax, abi.RR_EV_RDTSCP
        je .rep_ev_trap_insn
        cmp eax, abi.RR_EV_CPUID
        je .rep_ev_trap_insn
        cmp eax, abi.RR_EV_SIGNAL
        je .rep_ev_signal
        cmp eax, abi.RR_EV_SCHED
        je .rep_ev_signal               // exact same 2-phase PMU+INT3 landing!
        jmp .rep_fail_kill

        // ---- Replay RR_EV_EXEC (child execve post-exec state verification) ----
    .rep_ev_child_exec:
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        xor edx, edx
        mov rcx, r14
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        jmp .rep_ev_done

        // ---- Replay RR_EV_VFORK_START (parent enters vfork, spawns child, pauses at PTRACE_EVENT_VFORK) ----
    .rep_ev_vfork_start:
        cmp dword [rbx + RrRepState.after_sysemu], 0
        je .rep_vf_go
        mov dword [rbx + RrRepState.after_sysemu], 0
    .rep_vf_drain_go:
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_vf_drain:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_vf_drain
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_vf_drain_go
    .rep_vf_go:
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_vf_w1:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_vf_w1
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        mov edx, eax
        shr edx, 16
        test edx, edx
        jnz .rep_vf_chk_ev
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_vf_go                   // suppress spurious kernel SIGCHLD
        cmp eax, pt.SIGTRAP | 0x80
        jne .rep_div_stop
        // Verify RCB at vfork entry, then resume into kernel for PTRACE_EVENT_VFORK
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax
        cmp rax, qword [r13 + abi.RrRecordHdr.rcb_count]
        jne .rep_div_rcb
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
        jmp .rep_vf_w1
    .rep_vf_chk_ev:
        cmp edx, pt.PTRACE_EVENT_VFORK
        jne .rep_div_stop
        mov qword [rsp + 8], 0
        mov edi, pt.PTRACE_GETEVENTMSG
        mov rsi, r15
        xor edx, edx
        lea rcx, [rsp + 8]
        call psys.ptrace
        mov r8, qword [rsp + 8]         // live vfork child tid
        push r8
        mov rdi, r8
        lea rsi, [rsp + 8]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        pop r8
        mov eax, dword [rbx + RrRepState.thread_count]
        cmp eax, abi.RR_MAX_THREADS
        jae .rep_fail_kill
        push rax
        push r8
        mov rdi, r8
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        mov r9, rax
        test r9, r9
        js .rep_cl_pfail
        mov rdi, r9
        call perf.perf_reset
        mov rdi, r9
        call perf.perf_enable
        pop r8
        pop rax
        push rax
        shl rax, 7
        lea rcx, [rbx + RrRepState.threads + rax]
        mov qword [rcx + abi.RrThread.tid], r8
        mov rdx, qword [r13 + abi.RrRecordHdr.aux0]
        mov qword [rcx + abi.RrThread.rec_tid], rdx
        mov qword [rcx + abi.RrThread.tgid], r8
        mov qword [rcx + abi.RrThread.rec_tgid], rdx
        mov qword [rcx + abi.RrThread.perf_fd], r9
        mov qword [rcx + abi.RrThread.base_rcb], 0
        mov qword [rcx + abi.RrThread.cur_rcb], 0
        mov dword [rcx + abi.RrThread.alive], 1
        mov dword [rcx + abi.RrThread.in_syscall], 0
        mov dword [rcx + abi.RrThread.after_sysemu], 0
        mov dword [rcx + abi.RrThread.sig_to_deliver], 0
        inc dword [rbx + RrRepState.thread_count]
        pop rsi                         // new_idx
        mov rdi, rbx
        mov edx, dword [rbx + RrRepState.cur_tidx]
        call _rep_fd_copy
        // Mark parent in_syscall=1 (paused at PTRACE_EVENT_VFORK until vfork child exits/execs!)
        mov eax, dword [rbx + RrRepState.cur_tidx]
        shl rax, 7
        mov dword [rbx + RrRepState.threads + rax + abi.RrThread.in_syscall], 1
        jmp .rep_ev_done

        // ---- Replay RR_EV_SYSCALL ----
    .rep_ev_syscall:
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_EXEC_SYSCALL
        jnz .rep_sc_exec

        // Emulated syscall via PTRACE_SYSEMU (1 stop, kernel skips syscall!)
        mov dword [rbx + RrRepState.after_sysemu], 0
    .rep_sysemu_go:
        mov edi, abi.PTRACE_SYSEMU
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

    .rep_sysemu_wait:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sysemu_wait
        cmp rax, r15
        jne .rep_fail_kill

        // Must be syscall stop (SIGTRAP | 0x80); suppress spurious kernel SIGCHLD!
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        mov edx, eax
        shr edx, 16
        test edx, edx
        jnz .rep_div_stop
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        jne .rep_sysemu_chk_trap
        cmp dword [rbx + RrRepState.expect_sigchld], 0
        je .rep_sysemu_go
        mov dword [rbx + RrRepState.expect_sigchld], 0
        mov dword [rbx + RrRepState.pending_sig], pt.SIGCHLD
        jmp .rep_sysemu_go
    .rep_sysemu_chk_trap:
        mov dword [rbx + RrRepState.expect_sigchld], 0
        cmp eax, pt.SIGTRAP | 0x80
        jne .rep_div_stop

        // Check RCB count
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax
        cmp rax, qword [r13 + abi.RrRecordHdr.rcb_count]
        jne .rep_div_rcb

        // Read regs and verify orig_rax == syscall_nr
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov rax, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.orig_rax]
        cmp rax, qword [r13 + abi.RrRecordHdr.syscall_nr]
        jne .rep_div_syscall

        // Track virtual rseq_addr on replay when SYS_RSEQ succeeds
        cmp rax, abi.SYS_RSEQ
        jne .rep_sysemu_vregs
        cmp qword [r13 + abi.RrRecordHdr.aux0], 0
        jne .rep_sysemu_vregs
        mov eax, dword [rbx + RrRepState.cur_tidx]
        shl rax, 7
        cmp qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdx], 0
        jne .rep_rseq_clr
        mov rcx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdi]
        mov qword [rbx + RrRepState.threads + rax + abi.RrThread.rseq_addr], rcx
        jmp .rep_sysemu_vregs
    .rep_rseq_clr:
        mov qword [rbx + RrRepState.threads + rax + abi.RrThread.rseq_addr], 0

    .rep_sysemu_vregs:
        // Verify all GP regs (except rax, which is -ENOSYS before injection) + xstate
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        mov edx, 1                      // skip_rax = 1
        mov rcx, r14
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill

        // Write recorded kernel-output memory if mem_len > 0 (io_uring patches, inline, or streamed)
        mov rcx, qword [r13 + abi.RrRecordHdr.mem_len]
        test rcx, rcx
        jz .rep_sysemu_regs
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_IO_URING_ENTER
        jnz .rep_sysemu_iour
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_MEM_STREAMED
        jnz .rep_sysemu_stream
        mov rdi, r15
        mov rsi, qword [r13 + abi.RrRecordHdr.aux1]
        mov rdx, qword [rbx + RrRepState.scratch_buf]
        add rdx, abi.RrRecordHdr.SIZE
        call rmem.write_tracee_mem
        cmp rax, qword [r13 + abi.RrRecordHdr.mem_len]
        jne .rep_fail_kill
        jmp .rep_sysemu_regs
    .rep_sysemu_iour:
        mov rdi, r15
        mov rsi, qword [rbx + RrRepState.scratch_buf]
        add rsi, abi.RrRecordHdr.SIZE
        mov rdx, rcx
        call iour.iouring_replay_patches
        test rax, rax
        js .rep_fail_kill
        jmp .rep_sysemu_regs
    .rep_sysemu_stream:
        mov rdi, rbx
        mov rsi, r15
        mov rdx, r13
        call _rep_restore_streamed_mem
        test rax, rax
        js .rep_fail_kill

    .rep_sysemu_regs:
        // Inject recorded exit regs (including rax = recorded return value!)
        mov rdi, r15
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill
        // Update cur_regs for final summary
        xor ecx, ecx
    .rep_cp_cr:
        mov rax, qword [r13 + abi.RrRecordHdr.regs + rcx * 8]
        mov qword [rbx + RrRepState.cur_regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rep_cp_cr
        mov dword [rbx + RrRepState.after_sysemu], 1
        jmp .rep_ev_done

        // ---- Executed syscall during replay (process tree / IPC / memfd / mmap / signals / exit) ----
    .rep_sc_exec:
        // If task is already paused at PTRACE_EVENT_VFORK (in_syscall == 1), skip entry and resume directly to exit!
        mov eax, dword [rbx + RrRepState.cur_tidx]
        shl rax, 7
        cmp dword [rbx + RrRepState.threads + rax + abi.RrThread.in_syscall], 0
        je .rep_sc_exec_chk_drain
        mov dword [rbx + RrRepState.threads + rax + abi.RrThread.in_syscall], 0
        jmp .rep_sce_run

    .rep_sc_exec_chk_drain:
        // If previous stop was PTRACE_SYSEMU, resuming with PTRACE_SYSCALL first delivers
        // the skipped syscall's exit stop before executing user code. Consume it cleanly.
        cmp dword [rbx + RrRepState.after_sysemu], 0
        je .rep_sc_exec_go
        mov dword [rbx + RrRepState.after_sysemu], 0
    .rep_sce_drain_go:
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_sce_drain:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sce_drain
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_sce_drain_go
    .rep_sc_exec_go:
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

    .rep_sce_w1:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sce_w1
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        mov edx, eax
        shr edx, 16
        test edx, edx
        jnz .rep_div_stop
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        jne .rep_sce_chk_trap
        cmp dword [rbx + RrRepState.expect_sigchld], 0
        je .rep_sc_exec_go              // suppress spurious kernel SIGCHLD
        mov dword [rbx + RrRepState.expect_sigchld], 0
        mov dword [rbx + RrRepState.pending_sig], pt.SIGCHLD
        jmp .rep_sc_exec_go             // forward our injected SIGCHLD!
    .rep_sce_chk_trap:
        mov dword [rbx + RrRepState.expect_sigchld], 0
        cmp eax, pt.SIGTRAP | 0x80
        jne .rep_div_stop

        // Check RCB & orig_rax at syscall entry
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax
        cmp rax, qword [r13 + abi.RrRecordHdr.rcb_count]
        jne .rep_div_rcb

        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov rax, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.orig_rax]
        cmp rax, qword [r13 + abi.RrRecordHdr.syscall_nr]
        jne .rep_div_syscall

        // Special case: exit / exit_group — verify regs + xstate at entry (RR_EV_EXIT will wait4 exit!)
        cmp rax, abi.SYS_EXIT
        je .rep_sc_is_exit
        cmp rax, abi.SYS_EXIT_GROUP
        je .rep_sc_is_exit

        // Special case: execve — verify regs + xstate at entry, run through PTRACE_EVENT_EXEC + exit stop!
        cmp rax, abi.SYS_EXECVE
        je .rep_sc_is_execve

        // Translate rec_fd -> live_fd in rdi for RR_FLAG_IPC_FD syscalls (except mmap which uses r8!)
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_IPC_FD
        jz .rep_chk_mremap
        cmp rax, abi.SYS_MMAP
        je .rep_chk_mmap
        mov rdi, rbx
        mov esi, dword [rbx + RrRepState.cur_tidx]
        mov rdx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdi]
        call _rep_fd_get
        cmp rax, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdi]
        je .rep_sce_run
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdi], rax
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill
        jmp .rep_sce_run

    .rep_chk_mremap:
        // Special case: mremap -> force MREMAP_MAYMOVE|MREMAP_FIXED at recorded address
        cmp rax, abi.SYS_MREMAP
        jne .rep_chk_mmap
        mov rax, qword [r13 + abi.RrRecordHdr.aux0]
        cmp rax, -4095
        jae .rep_sce_run
        or qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r10], abi.MREMAP_MAYMOVE | abi.MREMAP_FIXED
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r8], rax
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill
        jmp .rep_sce_run

    .rep_chk_mmap:
        // Special case: mmap -> force MAP_FIXED at recorded address; keep live memfd if RR_FLAG_MMAP_MEMFD!
        cmp rax, abi.SYS_MMAP
        jne .rep_sce_run
        mov rax, qword [r13 + abi.RrRecordHdr.aux0]     // recorded mapped addr
        cmp rax, -4095
        jae .rep_sce_run                                // mmap failed during record
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdi], rax
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_MMAP_MEMFD
        jnz .rep_mmap_memfd
        or qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r10], sys.MAP_FIXED | sys.MAP_ANONYMOUS
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r8], -1
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r9], 0
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_MMAP_FILE
        jz .rep_mmap_set
        or qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rdx], sys.PROT_WRITE
        jmp .rep_mmap_set
    .rep_mmap_memfd:
        // Shared memfd mapping: translate rec_fd -> live_fd in r8, force MAP_FIXED (keep MAP_SHARED!)
        or qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r10], sys.MAP_FIXED
        mov rdi, rbx
        mov esi, dword [rbx + RrRepState.cur_tidx]
        mov rdx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r8]
        call _rep_fd_get
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.r8], rax
    .rep_mmap_set:
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill

    .rep_sce_run:
        // Step across syscall execution to syscall exit (handling PTRACE_EVENT_CLONE/FORK/VFORK_DONE!)
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_sce_w2:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sce_w2
        cmp rax, r15
        jne .rep_fail_kill

        // Check for PTRACE_EVENT_CLONE / FORK / VFORK_DONE during process/thread creation replay
        mov eax, dword [rsp + 0]
        shr eax, 16
        cmp eax, pt.PTRACE_EVENT_VFORK_DONE
        je .rep_sce_run
        cmp eax, pt.PTRACE_EVENT_CLONE
        je .rep_sce_new_task
        cmp eax, pt.PTRACE_EVENT_FORK
        je .rep_sce_new_task
        jmp .rep_sce_post

    .rep_sce_new_task:
        push rax                        // save ptrace_event
        mov qword [rsp + 16], 0
        mov edi, pt.PTRACE_GETEVENTMSG
        mov rsi, r15
        xor edx, edx
        lea rcx, [rsp + 16]
        call psys.ptrace
        mov r8, qword [rsp + 16]        // live_new_tid
        // Wait for live_new_tid's initial SIGSTOP
        push r8
        mov rdi, r8
        lea rsi, [rsp + 16]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        pop r8
        // Open RCB counter for live_new_tid and register in threads[]
        mov eax, dword [rbx + RrRepState.thread_count]
        cmp eax, abi.RR_MAX_THREADS
        jae .rep_sce_nt_skip
        push rax
        push r8
        mov rdi, r8
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        mov r9, rax
        test r9, r9
        js .rep_cl_pfail3
        mov rdi, r9
        call perf.perf_reset
        mov rdi, r9
        call perf.perf_enable
        pop r8                          // live_new_tid
        pop rax                         // new_idx
        pop r10                         // ptrace_event
        push rax                        // save new_idx for _rep_fd_copy
        // tgid: new process unless CLONE_THREAD
        mov r11, r8
        cmp r10d, pt.PTRACE_EVENT_CLONE
        jne .rep_nt_tgid_ok
        cmp qword [r13 + abi.RrRecordHdr.syscall_nr], abi.SYS_CLONE
        jne .rep_nt_tgid_ok
        test qword [r13 + abi.RrRecordHdr.regs + pt.UserRegsX64.rdi], abi.CLONE_THREAD
        jz .rep_nt_tgid_ok
        mov ecx, dword [rbx + RrRepState.cur_tidx]
        shl rcx, 7
        mov r11, qword [rbx + RrRepState.threads + rcx + abi.RrThread.tgid]
    .rep_nt_tgid_ok:
        shl rax, 7
        lea rcx, [rbx + RrRepState.threads + rax]
        mov qword [rcx + abi.RrThread.tid], r8
        mov rdx, qword [r13 + abi.RrRecordHdr.aux0]     // recorded child tid!
        mov qword [rcx + abi.RrThread.rec_tid], rdx
        mov qword [rcx + abi.RrThread.tgid], r11
        mov qword [rcx + abi.RrThread.rec_tgid], rdx
        mov qword [rcx + abi.RrThread.perf_fd], r9
        mov qword [rcx + abi.RrThread.base_rcb], 0
        mov qword [rcx + abi.RrThread.cur_rcb], 0
        mov dword [rcx + abi.RrThread.alive], 1
        mov dword [rcx + abi.RrThread.in_syscall], 0
        mov dword [rcx + abi.RrThread.after_sysemu], 0
        mov dword [rcx + abi.RrThread.sig_to_deliver], 0
        inc dword [rbx + RrRepState.thread_count]
        pop rsi                         // new_idx
        mov rdi, rbx
        mov edx, dword [rbx + RrRepState.cur_tidx]
        call _rep_fd_copy
        jmp .rep_sce_run                // continue to fork/clone/clone3 syscall-exit stop!
    .rep_sce_nt_skip:
        pop rax
        jmp .rep_sce_run
    .rep_cl_pfail3:
        pop r8
        pop rax
        pop r10
        jmp .rep_fail_kill
    .rep_cl_pfail:
        pop r8
        pop rax
        jmp .rep_fail_kill

    .rep_sce_post:
        // Handle PIPE/PIPE2/SOCKETPAIR FD mapping: capture live int[2], map rec_fd->live_fd, restore rec int[2]!
        mov rax, qword [r13 + abi.RrRecordHdr.syscall_nr]
        cmp rax, abi.SYS_PIPE
        je .rep_sce_pair
        cmp rax, abi.SYS_PIPE2
        je .rep_sce_pair
        cmp rax, abi.SYS_SOCKETPAIR
        je .rep_sce_pair
        jmp .rep_sce_post_mem

    .rep_sce_pair:
        cmp qword [r13 + abi.RrRecordHdr.aux0], 0
        jne .rep_sce_verify
        // Read live int[2] from remote addr = hdr.aux1
        mov rdi, r15
        mov rsi, qword [r13 + abi.RrRecordHdr.aux1]
        lea rdx, [rsp + 8]
        mov ecx, 8
        call rmem.read_tracee_mem
        cmp rax, 8
        jne .rep_fail_kill
        // Recorded int[2] is at scratch_buf + 288
        mov r8, qword [rbx + RrRepState.scratch_buf]
        movsxd rdx, dword [r8 + abi.RrRecordHdr.SIZE + 0]   // rec_fd0
        movsxd rcx, dword [rsp + 8]                         // live_fd0
        mov rdi, rbx
        mov esi, dword [rbx + RrRepState.cur_tidx]
        call _rep_fd_set
        mov r8, qword [rbx + RrRepState.scratch_buf]
        movsxd rdx, dword [r8 + abi.RrRecordHdr.SIZE + 4]   // rec_fd1
        movsxd rcx, dword [rsp + 12]                        // live_fd1
        mov rdi, rbx
        mov esi, dword [rbx + RrRepState.cur_tidx]
        call _rep_fd_set
        // Overwrite tracee's int[2] with recorded FD numbers so tracee sees exact recorded values!
        mov rdi, r15
        mov rsi, qword [r13 + abi.RrRecordHdr.aux1]
        mov rdx, qword [rbx + RrRepState.scratch_buf]
        add rdx, abi.RrRecordHdr.SIZE
        mov ecx, 8
        call rmem.write_tracee_mem
        cmp rax, 8
        jne .rep_fail_kill
        jmp .rep_sce_verify

    .rep_sce_post_mem:
        // If mmap file-backed, restore recorded page contents (inline or streamed)
        mov rcx, qword [r13 + abi.RrRecordHdr.mem_len]
        test rcx, rcx
        jz .rep_sce_verify
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_MEM_STREAMED
        jnz .rep_sce_stream
        mov rdi, r15
        mov rsi, qword [r13 + abi.RrRecordHdr.aux1]
        mov rdx, qword [rbx + RrRepState.scratch_buf]
        add rdx, abi.RrRecordHdr.SIZE
        call rmem.write_tracee_mem
        cmp rax, qword [r13 + abi.RrRecordHdr.mem_len]
        jne .rep_fail_kill
        jmp .rep_sce_verify
    .rep_sce_stream:
        mov rdi, rbx
        mov rsi, r15
        mov rdx, r13
        call _rep_restore_streamed_mem
        test rax, rax
        js .rep_fail_kill

    .rep_sce_verify:
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov rax, qword [r13 + abi.RrRecordHdr.syscall_nr]
        cmp rax, abi.SYS_MMAP
        je .rep_sce_vaddr
        cmp rax, abi.SYS_MREMAP
        je .rep_sce_vaddr
        cmp rax, abi.SYS_FORK
        je .rep_sce_vclone
        cmp rax, abi.SYS_VFORK
        je .rep_sce_vclone
        cmp rax, abi.SYS_CLONE
        je .rep_sce_vclone
        cmp rax, abi.SYS_CLONE3
        je .rep_sce_vclone
        cmp rax, abi.SYS_MEMFD_CREATE
        je .rep_sce_vnewfd
        cmp rax, abi.SYS_DUP
        je .rep_sce_vnewfd
        cmp rax, abi.SYS_DUP2
        je .rep_sce_vnewfd
        cmp rax, abi.SYS_DUP3
        je .rep_sce_vnewfd
        cmp rax, abi.SYS_CLOSE
        je .rep_sce_vclose
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_IPC_FD
        jnz .rep_sce_vipc
        jmp .rep_sce_vfull
    .rep_sce_vnewfd:
        // Map rec_fd (hdr.aux0) -> live_fd (cur_regs.rax) and inject recorded regs!
        mov rcx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rax]
        test rcx, rcx
        js .rep_sce_vclone
        mov rdi, rbx
        mov esi, dword [rbx + RrRepState.cur_tidx]
        mov rdx, qword [r13 + abi.RrRecordHdr.aux0]
        call _rep_fd_set
        jmp .rep_sce_vclone
    .rep_sce_vclose:
        mov rdi, rbx
        mov esi, dword [rbx + RrRepState.cur_tidx]
        mov rdx, qword [r13 + abi.RrRecordHdr.regs + pt.UserRegsX64.rdi]
        mov rcx, -1
        call _rep_fd_set
        jmp .rep_sce_vaddr
    .rep_sce_vipc:
        // Internal IPC read/write/ftruncate: verify live rax == recorded aux0, restore recorded regs (rdi)!
        mov rax, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rax]
        cmp rax, qword [r13 + abi.RrRecordHdr.aux0]
        jne .rep_div_rax
        jmp .rep_sce_vclone
    .rep_sce_vaddr:
        // Verify mmap/mremap/close returned exact recorded value, then restore exact recorded regs
        mov rax, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rax]
        cmp rax, qword [r13 + abi.RrRecordHdr.aux0]
        jne .rep_div_rax
        mov rdi, r15
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        call rmem.set_regs
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        jmp .rep_ev_done
    .rep_sce_vclone:
        // Inject recorded child PID/TID or FD in rax so tracee sees exact recorded value!
        mov rdi, r15
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        call rmem.set_regs
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        jmp .rep_ev_done

    .rep_sce_vfull:
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        xor edx, edx                    // verify ALL regs including rax!
        mov rcx, r14
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        jmp .rep_ev_done

    .rep_sc_is_execve:
        // Verify entry regs & xstate, run across execve (PTRACE_EVENT_EXEC + syscall-exit), re-arm CPUID & vDSO!
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        xor edx, edx
        mov rcx, r14
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_exec_w1:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_exec_w1
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        shr eax, 16
        cmp eax, pt.PTRACE_EVENT_EXEC
        jne .rep_div_stop
        // Consume execve syscall-exit stop
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_exec_w2:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_exec_w2
        cmp rax, r15
        jne .rep_fail_kill
        // Re-arm CPUID faulting, patch vDSO, reset RCB counter & rseq_addr!
        mov rdi, r15
        call rmem.inject_arch_set_cpuid
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rsp]
        mov rdx, qword [rbx + RrRepState.scratch_buf]
        mov ecx, RR_RDR_SCRATCH_CAP
        call rmem.patch_vdso_clock_gettime
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_reset
        mov qword [rbx + RrRepState.base_rcb], 0
        mov qword [rbx + RrRepState.cur_rcb], 0
        mov eax, dword [rbx + RrRepState.cur_tidx]
        shl rax, 7
        mov qword [rbx + RrRepState.threads + rax + abi.RrThread.rseq_addr], 0
        jmp .rep_ev_done

    .rep_sc_is_exit:
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        xor edx, edx
        mov rcx, r14
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        jmp .rep_ev_done

        // ---- Replay RR_EV_RDTSC / RR_EV_RDTSCP / RR_EV_CPUID ----
    .rep_ev_trap_insn:
        mov dword [rbx + RrRepState.after_sysemu], 0
    .rep_ti_go:
        mov edi, abi.PTRACE_SYSEMU
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

    .rep_ti_wait:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_ti_wait
        cmp rax, r15
        jne .rep_fail_kill

        // Must be SIGSEGV (suppress spurious kernel SIGCHLD!)
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_ti_go
        cmp eax, pt.SIGSEGV
        jne .rep_div_stop

        // Verify RCB count
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax
        cmp rax, qword [r13 + abi.RrRecordHdr.rcb_count]
        jne .rep_div_rcb

        // Verify RIP + insn_len == expected RIP
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov rax, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip]
        mov ecx, 2
        cmp dword [r13 + abi.RrRecordHdr.ev_type], abi.RR_EV_RDTSCP
        jne .rep_ti_len
        mov ecx, 3
    .rep_ti_len:
        add rax, rcx
        cmp rax, qword [r13 + abi.RrRecordHdr.regs + pt.UserRegsX64.rip]
        jne .rep_div_rip

        // Inject recorded post-instruction regs (sets rax/rdx[/rcx/rbx] and advances rip)
        mov rdi, r15
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        jmp .rep_ev_done

        // ---- Replay RR_EV_SIGNAL (PMU overflow with skid handling + INT3/SINGLESTEP) ----
    .rep_ev_signal:
        // If previous stop was PTRACE_SYSEMU, drain its skipped syscall-exit stop first so
        // signal delivery & subsequent PTRACE_SYSCALL don't collide with the stale exit stop!
        cmp dword [rbx + RrRepState.after_sysemu], 0
        je .rep_sig_ready
        mov dword [rbx + RrRepState.after_sysemu], 0
    .rep_sig_drain_go:
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_sig_drain:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sig_drain
        cmp rax, r15
        jne .rep_fail_kill
        mov eax, dword [rsp + 0]
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_sig_drain_go
    .rep_sig_ready:
        // Update cur_rcb
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax

        // Phase 1: Coarse PMU overflow run while (target_rcb - cur_rcb > RR_SKID_MARGIN)
    .rep_sig_p1:
        mov r8, qword [r13 + abi.RrRecordHdr.rcb_count]
        mov rax, qword [rbx + RrRepState.cur_rcb]
        cmp rax, r8
        ja .rep_div_overshoot
        sub r8, rax                     // remaining = target_rcb - cur_rcb
        cmp r8, abi.RR_SKID_MARGIN
        jbe .rep_sig_p2

        // Program period = remaining - RR_SKID_MARGIN
        sub r8, abi.RR_SKID_MARGIN
        mov qword [rsp + 24], r8        // save programmed period

        // Fold current counting perf_fd into base_rcb and close it
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_disable
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add qword [rbx + RrRepState.base_rcb], rax
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call rsys.sys_close

        // Open sigtrap=1 perf counter with sample_period = [rsp+24]
        mov rdi, r15
        mov rsi, qword [rsp + 24]
        mov edx, 1                      // use_sigtrap = 1
        call perf.perf_open_rcb
        test rax, rax
        js .rep_fail_kill
        mov qword [rbx + RrRepState.perf_fd], rax
        mov rdi, rax
        call perf.perf_reset
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_enable
        test rax, rax
        js .rep_fail_kill

        // Run tracee with PTRACE_SYSEMU until TRAP_PERF SIGTRAP
        mov edi, abi.PTRACE_SYSEMU
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

    .rep_sig_p1_w:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sig_p1_w
        cmp rax, r15
        jne .rep_fail_kill

        // Disable overflow counter, read exact count, compute skid
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_disable
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        mov r9, rax                     // count during overflow run
        add qword [rbx + RrRepState.base_rcb], r9
        mov rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax

        // Record skid = count - programmed_period
        mov r10, r9
        sub r10, qword [rsp + 24]
        inc qword [rbx + RrRepState.skid + abi.RrSkidStats.samples]
        add qword [rbx + RrRepState.skid + abi.RrSkidStats.sum_skid], r10
        cmp r10, qword [rbx + RrRepState.skid + abi.RrSkidStats.min_skid]
        jge .rep_sk_chk_max
        mov qword [rbx + RrRepState.skid + abi.RrSkidStats.min_skid], r10
    .rep_sk_chk_max:
        cmp r10, qword [rbx + RrRepState.skid + abi.RrSkidStats.max_skid]
        jle .rep_sk_reopen
        mov qword [rbx + RrRepState.skid + abi.RrSkidStats.max_skid], r10

    .rep_sk_reopen:
        // Close overflow fd and reopen counting-only fd
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call rsys.sys_close
        mov rdi, r15
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        test rax, rax
        js .rep_fail_kill
        mov qword [rbx + RrRepState.perf_fd], rax
        mov rdi, rax
        call perf.perf_reset
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_enable
        test rax, rax
        js .rep_fail_kill

        // Verify the stop was SIGTRAP (TRAP_PERF); suppress spurious kernel SIGCHLD!
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_sig_p1
        cmp eax, pt.SIGTRAP
        jne .rep_div_stop
        jmp .rep_sig_p1

        // Phase 2: Precise approach to (target_rcb, target_rip) using INT3 + PTRACE_SINGLESTEP
    .rep_sig_p2:
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill

    .rep_sig_p2_loop:
        mov rdi, qword [rbx + RrRepState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rep_fail_kill
        add rax, qword [rbx + RrRepState.base_rcb]
        mov qword [rbx + RrRepState.cur_rcb], rax

        mov r8, qword [r13 + abi.RrRecordHdr.rcb_count]         // target_rcb
        // If RR_FLAG_RSEQ_ABORT is set, target landing RIP is pre-abort RIP (aux1); else regs.rip!
        mov r9, qword [r13 + abi.RrRecordHdr.regs + pt.UserRegsX64.rip]
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_RSEQ_ABORT
        jz .rep_sig_tr_ok
        mov r9, qword [r13 + abi.RrRecordHdr.aux1]
    .rep_sig_tr_ok:
        mov qword [rsp + 32], r9        // save target_rip

        cmp rax, r8
        ja .rep_div_rcb
        jne .rep_sig_need_more
        // cur_rcb == target_rcb: check RIP
        cmp qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip], r9
        je .rep_sig_p3                  // EXACT LANDING!
        // Same RCB, not at target_rip yet -> single-step
        jmp .rep_sig_step1

    .rep_sig_need_more:
        // cur_rcb < target_rcb
        cmp qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip], r9
        je .rep_sig_step1               // currently sitting on target_rip: step 1 past it first

        // Plant INT3 at target_rip and run native until hit!
        mov rdi, r15
        mov rsi, r9
        mov edx, 0xcc
        call tmem.poke_byte
        test rdx, rdx
        jz .rep_fail_kill
        mov qword [rsp + 16], rax       // save orig_byte

    .rep_sig_bp_go:
        mov edi, abi.PTRACE_SYSEMU
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill

    .rep_sig_bp_w:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sig_bp_w

        // Always restore orig_byte at target_rip immediately
        mov rdi, r15
        mov rsi, qword [rsp + 32]
        mov rdx, qword [rsp + 16]
        call tmem.poke_byte

        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_sig_p2_loop             // suppress spurious kernel SIGCHLD & re-check!
        cmp eax, pt.SIGTRAP
        jne .rep_div_stop

        // Read regs and rewind RIP by 1 if we hit INT3
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        mov r9, qword [rsp + 32]
        lea rax, [r9 + 1]
        cmp qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip], rax
        jne .rep_sig_p2_loop
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip], r9
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill
        jmp .rep_sig_p2_loop

    .rep_sig_step1:
        mov edi, pt.PTRACE_SINGLESTEP
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .rep_fail_kill
    .rep_sig_s1_w:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_sig_s1_w
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        jne .rep_div_stop
        shr eax, 8
        and eax, 0xff
        cmp eax, pt.SIGCHLD
        je .rep_sig_step1               // suppress spurious kernel SIGCHLD
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.get_regs
        test rax, rax
        js .rep_fail_kill
        jmp .rep_sig_p2_loop

        // Phase 3: Apply deterministic rseq abort if RR_FLAG_RSEQ_ABORT, verify ALL GP regs + xstate, queue signal
    .rep_sig_p3:
        test dword [r13 + abi.RrRecordHdr.flags], abi.RR_FLAG_RSEQ_ABORT
        jz .rep_sig_p3_ver
        // Clear *(u64*)(rseq_addr + 8) = 0 and jump RIP to recorded abort_ip!
        mov eax, dword [rbx + RrRepState.cur_tidx]
        shl rax, 7
        mov rsi, qword [rbx + RrRepState.threads + rax + abi.RrThread.rseq_addr]
        test rsi, rsi
        jz .rep_sig_p3_rip
        add rsi, 8
        mov qword [rsp + 40], 0
        mov rdi, r15
        lea rdx, [rsp + 40]
        mov ecx, 8
        call rmem.write_tracee_mem
    .rep_sig_p3_rip:
        mov rax, qword [r13 + abi.RrRecordHdr.regs + pt.UserRegsX64.rip]
        mov qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip], rax
        mov rdi, r15
        lea rsi, [rbx + RrRepState.cur_regs]
        call rmem.set_regs
        test rax, rax
        js .rep_fail_kill
    .rep_sig_p3_ver:
        lea rdi, [rbx + RrRepState.cur_regs]
        lea rsi, [r13 + abi.RrRecordHdr.regs]
        xor edx, edx
        mov rcx, r14
        call verify_regs
        test rax, rax
        js .rep_fail_kill
        mov rdi, r15
        mov rsi, r13
        mov rdx, r14
        call verify_xstate
        test rax, rax
        js .rep_fail_kill
        cmp dword [r13 + abi.RrRecordHdr.ev_type], abi.RR_EV_SIGNAL
        jne .rep_ev_done
        mov eax, dword [r13 + abi.RrRecordHdr.syscall_nr]
        mov dword [rbx + RrRepState.pending_sig], eax
        cmp eax, pt.SIGCHLD
        jne .rep_ev_done
        mov dword [rbx + RrRepState.expect_sigchld], 1
        jmp .rep_ev_done

        // ---- Replay RR_EV_EXIT ----
    .rep_ev_exit:
        mov edi, pt.PTRACE_CONT
        mov rsi, r15
        xor edx, edx
        mov ecx, dword [rbx + RrRepState.pending_sig]
        mov dword [rbx + RrRepState.pending_sig], 0
        call psys.ptrace
    .rep_ex_w:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rep_ex_w
        cmp rax, r15
        jne .rep_fail_kill

        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0x7f
        test ecx, ecx
        jnz .rep_ex_sig
        shr eax, 8
        and eax, 0xff
        movsxd rcx, eax
        cmp rcx, qword [r13 + abi.RrRecordHdr.aux0]
        jne .rep_div_exit
        jmp .rep_ex_close
    .rep_ex_sig:
        movsxd rcx, ecx
        cmp rcx, qword [r13 + abi.RrRecordHdr.aux1]
        jne .rep_div_exit
    .rep_ex_close:
        mov rdi, qword [rbx + RrRepState.perf_fd]
        test rdi, rdi
        js .rep_ex_dead
        call rsys.sys_close
        mov qword [rbx + RrRepState.perf_fd], -1
    .rep_ex_dead:
        mov eax, dword [rbx + RrRepState.cur_tidx]
        shl rax, 7
        mov qword [rbx + RrRepState.threads + rax + abi.RrThread.perf_fd], -1
        mov dword [rbx + RrRepState.threads + rax + abi.RrThread.alive], 0

    .rep_ev_done:
        inc qword [rbx + RrRepState.ev_replayed]
        // Check --to N
        mov rax, qword [rbx + RrRepState.stop_at_ev]
        test rax, rax
        js .rep_loop                    // -1 = full replay
        cmp r14, rax
        jae .rep_done_ok
        jmp .rep_loop

        // ---- Divergence Helpers ----
    .rep_div_rcb:
        mov rdi, r14
        lea rsi, [rel s_fld_rcb]
        mov rdx, qword [r13 + abi.RrRecordHdr.rcb_count]
        mov rcx, qword [rbx + RrRepState.cur_rcb]
        call report_divergence
        jmp .rep_fail_kill
    .rep_div_overshoot:
        mov rdi, r14
        lea rsi, [rel s_fld_overshoot]
        mov rdx, qword [r13 + abi.RrRecordHdr.rcb_count]
        mov rcx, qword [rbx + RrRepState.cur_rcb]
        call report_divergence
        jmp .rep_fail_kill
    .rep_div_syscall:
        mov rdi, r14
        lea rsi, [rel s_fld_syscall]
        mov rdx, qword [r13 + abi.RrRecordHdr.syscall_nr]
        mov rcx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.orig_rax]
        call report_divergence
        jmp .rep_fail_kill
    .rep_div_rip:
        mov rdi, r14
        lea rsi, [rel s_fld_rip]
        mov rdx, qword [r13 + abi.RrRecordHdr.regs + pt.UserRegsX64.rip]
        mov rcx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip]
        call report_divergence
        jmp .rep_fail_kill
    .rep_div_rax:
        mov rdi, r14
        lea rsi, [rel s_fld_rax]
        mov rdx, qword [r13 + abi.RrRecordHdr.aux0]
        mov rcx, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rax]
        call report_divergence
        jmp .rep_fail_kill
    .rep_div_stop:
        mov rdi, r14
        lea rsi, [rel s_fld_stop]
        mov edx, dword [r13 + abi.RrRecordHdr.ev_type]
        mov ecx, dword [rsp + 0]
        call report_divergence
        jmp .rep_fail_kill
    .rep_div_exit:
        mov rdi, r14
        lea rsi, [rel s_fld_exit]
        mov rdx, qword [r13 + abi.RrRecordHdr.aux0]
        call report_divergence
        jmp .rep_fail_kill

        // ---- Clean Completion ----
    .rep_done_ok:
        // Kill & reap any still-alive tasks (e.g. --to N early stop) and close all perf fds
        xor r14d, r14d
    .rep_ok_clean:
        cmp r14d, dword [rbx + RrRepState.thread_count]
        jae .rep_ok_cl2
        mov rax, r14
        shl rax, 7
        cmp dword [rbx + RrRepState.threads + rax + abi.RrThread.alive], 0
        je .rep_ok_cpfd
        mov rdi, qword [rbx + RrRepState.threads + rax + abi.RrThread.tid]
        mov esi, pt.SIGKILL
        call psys.kill
        mov rax, r14
        shl rax, 7
        mov rdi, qword [rbx + RrRepState.threads + rax + abi.RrThread.tid]
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
    .rep_ok_cpfd:
        mov rax, r14
        shl rax, 7
        mov rdi, qword [rbx + RrRepState.threads + rax + abi.RrThread.perf_fd]
        test rdi, rdi
        js .rep_ok_cn
        call rsys.sys_close
    .rep_ok_cn:
        inc r14d
        jmp .rep_ok_clean
    .rep_ok_cl2:
        mov rdi, qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close

        call lio.ktr_linux_now_ns
        sub rax, qword [rbx + RrRepState.start_ns]
        mov r12, rax                    // elapsed_ns

        // Print replay summary
        lea rdi, [rel s_rep_ok]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.ev_replayed]
        call pio.write_dec64
        lea rdi, [rel s_rep_rcb]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.cur_rcb]
        call pio.write_dec64
        lea rdi, [rel s_rep_rip]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rip]
        call pio.write_hex64
        lea rdi, [rel s_rep_rax]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.cur_regs + pt.UserRegsX64.rax]
        call pio.write_hex64
        lea rdi, [rel s_rep_skid_n]
        call pio.write_cstr
        mov rdi, qword [rbx + RrRepState.skid + abi.RrSkidStats.samples]
        call pio.write_dec64
        lea rdi, [rel s_rep_skid_lo]
        call pio.write_cstr
        mov rax, qword [rbx + RrRepState.skid + abi.RrSkidStats.samples]
        xor edi, edi
        test rax, rax
        jz .rep_pr_slo
        mov rdi, qword [rbx + RrRepState.skid + abi.RrSkidStats.min_skid]
    .rep_pr_slo:
        call pio.write_i64
        lea rdi, [rel s_rep_skid_hi]
        call pio.write_cstr
        mov rax, qword [rbx + RrRepState.skid + abi.RrSkidStats.samples]
        xor edi, edi
        test rax, rax
        jz .rep_pr_shi
        mov rdi, qword [rbx + RrRepState.skid + abi.RrSkidStats.max_skid]
    .rep_pr_shi:
        call pio.write_i64
        lea rdi, [rel s_rep_ns]
        call pio.write_cstr
        mov rdi, r12
        call pio.write_dec64
        call pio.write_nl

        xor eax, eax
        jmp .rep_ret

    .rep_fail_kill:
        xor r14d, r14d
    .rep_fk_lp:
        cmp r14d, dword [rbx + RrRepState.thread_count]
        jae .rep_fk_root
        mov rax, r14
        shl rax, 7
        cmp dword [rbx + RrRepState.threads + rax + abi.RrThread.alive], 0
        je .rep_fk_pfd
        mov rdi, qword [rbx + RrRepState.threads + rax + abi.RrThread.tid]
        mov esi, pt.SIGKILL
        call psys.kill
        mov rax, r14
        shl rax, 7
        mov rdi, qword [rbx + RrRepState.threads + rax + abi.RrThread.tid]
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
    .rep_fk_pfd:
        mov rax, r14
        shl rax, 7
        mov rdi, qword [rbx + RrRepState.threads + rax + abi.RrThread.perf_fd]
        test rdi, rdi
        js .rep_fk_n
        call rsys.sys_close
    .rep_fk_n:
        inc r14d
        jmp .rep_fk_lp
    .rep_fk_root:
        cmp dword [rbx + RrRepState.thread_count], 0
        jne .rep_close_ktr
        mov rdi, qword [rbx + RrRepState.child_pid]
        test rdi, rdi
        js .rep_close_ktr
        mov esi, pt.SIGKILL
        call psys.kill
        mov rdi, qword [rbx + RrRepState.child_pid]
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
    .rep_close_ktr:
        mov rdi, qword [rbx + RrRepState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close
    .rep_bad_ktr:
        mov eax, 1
        jmp .rep_ret
    .rep_bad_man:
        lea rdi, [rel s_chk_bad_man]
        call pio.write_cstr
        mov eax, 1
        jmp .rep_ret
    .rep_bad_sha:
        lea rdi, [rel s_chk_bad_sha]
        call pio.write_cstr
        mov eax, 1
    .rep_ret:
        add rsp, 56
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ---- Child setup before execve ----
    .rep_child:
        mov edi, abi.ADDR_NO_RANDOMIZE
        call rsys.personality
        mov edi, abi.PR_SET_TSC
        mov esi, abi.PR_TSC_SIGSEGV
        xor edx, edx
        xor ecx, ecx
        xor r8d, r8d
        call rsys.prctl
        cmp dword [rbx + RrRepState.manifest + abi.RrManifest.cpuid_faulting], 0
        je .rep_ch_no_cpuid
        mov edi, abi.ARCH_SET_CPUID
        xor esi, esi
        call rsys.arch_prctl
    .rep_ch_no_cpuid:
        xor edi, edi                    // PTRACE_TRACEME = 0
        xor esi, esi
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        call rsys.getpid
        mov rdi, rax
        mov esi, pt.SIGSTOP
        call psys.kill
        lea rdi, [rbx + RrRepState.manifest + abi.RrManifest.prog_path]
        lea rsi, [rbx + RrRepState.argv_ptrs]
        lea rdx, [rel rep_empty_envp]
        call psys.execve
        mov edi, 127
        call linux.exit
end
end
