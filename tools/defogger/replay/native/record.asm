// tools/defogger/replay/native/record.asm — Deterministic native rr-style recorder
// Dependencies: std/abi/linux.asm, std/str.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               tools/defogger/platform/linux/{sys,io}.asm, tools/defogger/trace/{format,writer,linux_io}.asm,
//               abi.asm, sys.asm, mem.asm, perf.asm, syscalls.asm, trace_io.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/os/linux_fs.asm" as lfs
import "std/str.asm" as str
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as pio
import "defogger/trace/format.asm" as fmt
import "defogger/trace/writer.asm" as wr
import "defogger/trace/linux_io.asm" as lio
import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/sys.asm" as rsys
import "defogger/replay/native/mem.asm" as rmem
import "defogger/replay/native/perf.asm" as perf
import "defogger/replay/native/syscalls.asm" as sc
import "defogger/replay/native/iouring.asm" as iour
import "defogger/replay/native/trace_io.asm" as tio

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
    base_rcb:       u64
    thread_count:   u32
    alive_threads:  u32
    cur_tidx:       u32
    preempt_armed:  u32
    cur_sc_fd_kind: u32
    cur_sc_rseq:    u32
    cur_sc_iouring: u64
    threads:        u8[2048]        // 16 * RrThread (128B each)
    fd_kinds:       u8[1024]        // 16 * 64 per-task FD_KIND_* bytes
    blk_args:       u8[768]         // 16 * RrBlkArgs (48B each)
    iourings:       u8[4608]        // 4 * RrIoUring (1152B each)
    argv_buf:       u8[4096]
    path_buf:       u8[304]
end

if_arch x86_64
    contract _rec_fd_get
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_fd_set
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_fd_copy
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_check_rseq_abort
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract _rec_fill_xstate_tid
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2864
        stack_net 0
    end
    contract _rec_save_cur_thr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_load_thr
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_arm_preempt
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract _rec_disarm_preempt
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract _rec_pick_next_runnable
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_find_tidx_by_tid
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _rec_collect_blocked_exit
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5000
        stack_net 0
    end
    contract _rec_poll_blocked
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5064
        stack_net 0
    end
    contract rr_record
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5248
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
    // _rec_fd_get(state=rdi, tidx=rsi, fd=rdx) -> rax=FD_KIND_* (0 if out of range)
    _rec_fd_get:
        test edx, edx
        js .fg_ext
        cmp edx, abi.RR_MAX_OWNED_FDS
        jae .fg_ext
        mov rcx, rsi
        shl rcx, 6                      // tidx * 64
        add rcx, rdx
        movzx eax, byte [rdi + RrRecState.fd_kinds + rcx]
        ret
    .fg_ext:
        xor eax, eax
        ret

    // _rec_fd_set(state=rdi, tidx=rsi, fd=rdx, kind=rcx)
    // Sets FD kind for tidx and all alive threads sharing the same tgid.
    _rec_fd_set:
        test edx, edx
        js .fs_done
        cmp edx, abi.RR_MAX_OWNED_FDS
        jae .fs_done
        mov rax, rsi
        shl rax, 7
        mov r8, qword [rdi + RrRecState.threads + rax + abi.RrThread.tgid]
        xor r9d, r9d
    .fs_lp:
        cmp r9d, dword [rdi + RrRecState.thread_count]
        jae .fs_done
        mov rax, r9
        shl rax, 7
        cmp dword [rdi + RrRecState.threads + rax + abi.RrThread.alive], 0
        je .fs_next
        cmp qword [rdi + RrRecState.threads + rax + abi.RrThread.tgid], r8
        jne .fs_next
        mov r10, r9
        shl r10, 6
        add r10, rdx
        mov byte [rdi + RrRecState.fd_kinds + r10], cl
    .fs_next:
        inc r9d
        jmp .fs_lp
    .fs_done:
        ret

    // _rec_fd_copy(state=rdi, dst_tidx=rsi, src_tidx=rdx)
    _rec_fd_copy:
        mov r8, rsi
        shl r8, 6
        lea r8, [rdi + RrRecState.fd_kinds + r8]
        mov r9, rdx
        shl r9, 6
        lea r9, [rdi + RrRecState.fd_kinds + r9]
        xor ecx, ecx
    .fc_lp:
        mov rax, qword [r9 + rcx]
        mov qword [r8 + rcx], rax
        add rcx, 8
        cmp rcx, 64
        jb .fc_lp
        ret

    // _rec_check_rseq_abort(state=rdi, tid=rsi, regs=rdx) -> rax=pre_abort_rip (0 if no abort)
    // If cur task has an active rseq_cs containing regs.rip, clears rseq_cs and aborts to abort_ip.
    _rec_check_rseq_abort:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 56                     // [rsp+0..32)=rseq_cs, [rsp+32]=rseq_cs_ptr, [rsp+40]=zero
        mov rbx, rdi                    // state
        mov r12, rsi                    // tid
        mov r13, rdx                    // regs

        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        mov r14, qword [rbx + RrRecState.threads + rax + abi.RrThread.rseq_addr]
        test r14, r14
        jz .ra_none

        // Read *(u64*)(rseq_addr + 8) = rseq_cs_ptr
        mov rdi, r12
        lea rsi, [r14 + 8]
        lea rdx, [rsp + 32]
        mov ecx, 8
        call rmem.read_tracee_mem
        cmp rax, 8
        jne .ra_none
        mov rsi, qword [rsp + 32]
        test rsi, rsi
        jz .ra_none

        // Read 32-byte struct rseq_cs: +8=start_ip, +16=post_commit_offset, +24=abort_ip
        mov rdi, r12
        mov rdx, rsp
        mov ecx, 32
        call rmem.read_tracee_mem
        cmp rax, 32
        jne .ra_none

        mov rax, qword [r13 + pt.UserRegsX64.rip]
        mov rcx, qword [rsp + 8]        // start_ip
        cmp rax, rcx
        jb .ra_none
        add rcx, qword [rsp + 16]       // start_ip + post_commit_offset
        cmp rax, rcx
        jae .ra_none

        // Inside critical section! Clear rseq_cs pointer and jump to abort_ip!
        push rax                        // save pre_abort_rip
        mov qword [rsp + 48], 0         // zero (shifted by +8 due to push)
        mov rdi, r12
        lea rsi, [r14 + 8]
        lea rdx, [rsp + 48]
        mov ecx, 8
        call rmem.write_tracee_mem
        mov rcx, qword [rsp + 32]       // abort_ip (shifted by +8 due to push)
        mov qword [r13 + pt.UserRegsX64.rip], rcx
        mov rdi, r12
        mov rsi, r13
        call rmem.set_regs
        pop rax                         // return pre_abort_rip
        jmp .ra_ret
    .ra_none:
        xor eax, eax
    .ra_ret:
        add rsp, 56
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _rec_fill_xstate_tid(state=rdi, tid=rsi)
    // Populates rec_hdr.xstate_crc32c, rec_hdr.mxcsr, rec_hdr.tid, and zeroes stream_chunks.
    _rec_fill_xstate_tid:
        push rbx
        push r12
        sub rsp, 24
        mov rbx, rdi
        mov r12, rsi
        mov dword [rsp], 0
        mov rdi, r12
        mov rsi, rsp
        call rmem.hash_xstate
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.xstate_crc32c], eax
        mov eax, dword [rsp]
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mxcsr], eax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.tid], r12d
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.stream_chunks], 0
        add rsp, 24
        pop r12
        pop rbx
        ret

    // _rec_save_cur_thr(state=rdi)
    _rec_save_cur_thr:
        mov eax, dword [rdi + RrRecState.cur_tidx]
        shl rax, 7                      // * RrThread.SIZE (128)
        lea rcx, [rdi + RrRecState.threads + rax]
        mov rdx, qword [rdi + RrRecState.perf_fd]
        mov qword [rcx + abi.RrThread.perf_fd], rdx
        mov rdx, qword [rdi + RrRecState.base_rcb]
        mov qword [rcx + abi.RrThread.base_rcb], rdx
        mov rdx, qword [rdi + RrRecState.cur_rcb]
        mov qword [rcx + abi.RrThread.cur_rcb], rdx
        mov edx, dword [rdi + RrRecState.in_syscall]
        mov dword [rcx + abi.RrThread.in_syscall], edx
        mov edx, dword [rdi + RrRecState.sig_to_deliver]
        mov dword [rcx + abi.RrThread.sig_to_deliver], edx
        mov edx, dword [rdi + RrRecState.cur_sc_class]
        mov dword [rcx + abi.RrThread.cur_sc_class], edx
        mov edx, dword [rdi + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        mov dword [rcx + abi.RrThread.cur_sc_nr], edx
        ret

    // _rec_load_thr(state=rdi, tidx=rsi) -> rax=tid
    _rec_load_thr:
        mov dword [rdi + RrRecState.cur_tidx], esi
        mov rax, rsi
        shl rax, 7
        lea rcx, [rdi + RrRecState.threads + rax]
        mov rdx, qword [rcx + abi.RrThread.perf_fd]
        mov qword [rdi + RrRecState.perf_fd], rdx
        mov rdx, qword [rcx + abi.RrThread.base_rcb]
        mov qword [rdi + RrRecState.base_rcb], rdx
        mov rdx, qword [rcx + abi.RrThread.cur_rcb]
        mov qword [rdi + RrRecState.cur_rcb], rdx
        mov edx, dword [rcx + abi.RrThread.in_syscall]
        mov dword [rdi + RrRecState.in_syscall], edx
        test edx, edx
        jz .lt_no_sc
        movsxd rdx, dword [rcx + abi.RrThread.cur_sc_nr]
        mov qword [rdi + RrRecState.entry_regs + pt.UserRegsX64.orig_rax], rdx
    .lt_no_sc:
        mov edx, dword [rcx + abi.RrThread.sig_to_deliver]
        mov dword [rdi + RrRecState.sig_to_deliver], edx
        mov edx, dword [rcx + abi.RrThread.cur_sc_class]
        mov dword [rdi + RrRecState.cur_sc_class], edx
        mov rax, qword [rcx + abi.RrThread.tid]
        ret

    // _rec_pick_next_runnable(state=rdi) -> rax=next_tidx (or -1 if none)
    _rec_pick_next_runnable:
        mov ecx, dword [rdi + RrRecState.cur_tidx]
        mov edx, dword [rdi + RrRecState.thread_count]
        xor r8d, r8d                    // tried = 0
    .pn_lp:
        cmp r8d, edx
        jae .pn_none
        inc ecx
        cmp ecx, edx
        jb .pn_chk
        xor ecx, ecx
    .pn_chk:
        mov rax, rcx
        shl rax, 7
        cmp dword [rdi + RrRecState.threads + rax + abi.RrThread.alive], 0
        je .pn_next
        cmp dword [rdi + RrRecState.threads + rax + abi.RrThread.blocked], 0
        jne .pn_next
        mov eax, ecx
        ret
    .pn_next:
        inc r8d
        jmp .pn_lp
    .pn_none:
        mov rax, -1
        ret

    // _rec_find_tidx_by_tid(state=rdi, tid=rsi) -> rax=tidx or -1
    _rec_find_tidx_by_tid:
        xor ecx, ecx
    .ft_lp:
        cmp ecx, dword [rdi + RrRecState.thread_count]
        jae .ft_none
        mov rax, rcx
        shl rax, 7
        cmp qword [rdi + RrRecState.threads + rax + abi.RrThread.tid], rsi
        je .ft_found
        inc ecx
        jmp .ft_lp
    .ft_found:
        mov eax, ecx
        ret
    .ft_none:
        mov rax, -1
        ret

    // _rec_collect_blocked_exit(state=rdi, tidx=rsi) -> rax=0 or -1
    // Called after wait4() collected the syscall-exit stop of a blocked task (FUTEX/IPC_READ/WAIT4/WAITID).
    _rec_collect_blocked_exit:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 8
        mov rbx, rdi                    // state
        mov r12, rsi                    // tidx
        mov rax, r12
        shl rax, 7
        lea r13, [rbx + RrRecState.threads + rax]
        mov dword [r13 + abi.RrThread.blocked], abi.BLOCK_NONE
        mov dword [r13 + abi.RrThread.in_syscall], 0
        mov r14, qword [r13 + abi.RrThread.tid]

        // Read RCB count
        mov rdi, qword [r13 + abi.RrThread.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .cbe_err
        add rax, qword [r13 + abi.RrThread.base_rcb]
        mov qword [r13 + abi.RrThread.cur_rcb], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax

        // Read exit regs
        mov rdi, r14
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .cbe_err

        // Recover saved entry args from blk_args[tidx]
        imul rax, r12, abi.RrBlkArgs.SIZE
        lea r15, [rbx + RrRecState.blk_args + rax]
        mov rcx, qword [r15 + abi.RrBlkArgs.orig_rax]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], rcx
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SYSCALL
        mov rax, qword [r15 + abi.RrBlkArgs.sc_flags]
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], eax
        mov rax, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax

        // Capture output buffer for WAIT4 (4B wstatus at rsi) / WAITID (128B siginfo at rdx);
        // INTERNAL_IPC read and FUTEX have mem_len = 0 (data delivered by kernel re-execution!).
        xor r8d, r8d                    // mem_addr
        xor r9d, r9d                    // mem_len
        cmp rcx, abi.SYS_WAIT4
        je .cbe_wait4
        cmp rcx, abi.SYS_WAITID
        je .cbe_waitid
        jmp .cbe_mem_done
    .cbe_wait4:
        test rax, rax
        jle .cbe_mem_done
        mov r8, qword [r15 + abi.RrBlkArgs.rsi]
        test r8, r8
        jz .cbe_mem_done
        mov r9d, 4
        jmp .cbe_read_mem
    .cbe_waitid:
        test rax, rax
        jnz .cbe_mem_done
        mov r8, qword [r15 + abi.RrBlkArgs.rdx]
        test r8, r8
        jz .cbe_mem_done
        mov r9d, 128
    .cbe_read_mem:
        push r8
        push r9
        mov rdi, r14
        mov rsi, r8
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, r9
        call rmem.read_tracee_mem
        pop r9
        pop r8
        cmp rax, r9
        jne .cbe_err

    .cbe_mem_done:
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], r8
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], r9
        xor ecx, ecx
    .cbe_cp_regs:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .cbe_cp_regs
        mov rdi, rbx
        mov rsi, r14
        call _rec_fill_xstate_tid

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r14
        call tio.rr_emit_event
        test rax, rax
        js .cbe_err
        inc qword [rbx + RrRecState.ev_index]
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.syscall_count]
        xor eax, eax
        jmp .cbe_ret
    .cbe_err:
        mov rax, -1
    .cbe_ret:
        add rsp, 8
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _rec_poll_blocked(state=rdi) -> rax=unblocked_tidx (>=0) or -1 if none ready
    _rec_poll_blocked:
        push rbx
        push r12
        sub rsp, 24
        mov rbx, rdi
        xor r12d, r12d
    .pb_lp:
        cmp r12d, dword [rbx + RrRecState.thread_count]
        jae .pb_none
        mov rax, r12
        shl rax, 7
        cmp dword [rbx + RrRecState.threads + rax + abi.RrThread.alive], 0
        je .pb_next
        mov ecx, dword [rbx + RrRecState.threads + rax + abi.RrThread.blocked]
        test ecx, ecx
        jz .pb_next
        cmp ecx, abi.BLOCK_VFORK
        je .pb_next
        mov rdi, qword [rbx + RrRecState.threads + rax + abi.RrThread.tid]
        mov rsi, rsp
        mov edx, pt.__WALL | pt.WNOHANG
        xor ecx, ecx
        call psys.wait4
        test rax, rax
        jle .pb_next
        // Task r12 completed its blocking syscall!
        mov rdi, rbx
        mov rsi, r12
        call _rec_collect_blocked_exit
        test rax, rax
        js .pb_err
        mov eax, r12d
        jmp .pb_ret
    .pb_next:
        inc r12d
        jmp .pb_lp
    .pb_none:
        mov rax, -1
        jmp .pb_ret
    .pb_err:
        mov rax, -2
    .pb_ret:
        add rsp, 24
        pop r12
        pop rbx
        ret

    // _rec_arm_preempt(state=rdi) -> rax=0 or -1
    // Arms PMU overflow preemption (RR_PREEMPT_QUANTUM) on current thread when another thread is runnable.
    _rec_arm_preempt:
        push rbx
        push r12
        sub rsp, 8
        mov rbx, rdi
        cmp dword [rbx + RrRecState.preempt_armed], 0
        jne .ap_ok
        cmp dword [rbx + RrRecState.alive_threads], 1
        jbe .ap_ok
        // Verify at least one other thread is runnable
        mov rdi, rbx
        call _rec_pick_next_runnable
        test rax, rax
        js .ap_ok
        cmp eax, dword [rbx + RrRecState.cur_tidx]
        je .ap_ok

        // Fold current counting fd into base_rcb and close it
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_disable
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .ap_err
        add qword [rbx + RrRecState.base_rcb], rax
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call linux.close

        // Get cur_tid
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        mov r12, qword [rbx + RrRecState.threads + rax + abi.RrThread.tid]

        // Open sigtrap=1 perf counter with RR_PREEMPT_QUANTUM
        mov rdi, r12
        mov esi, abi.RR_PREEMPT_QUANTUM
        mov edx, 1
        call perf.perf_open_rcb
        test rax, rax
        js .ap_err
        mov qword [rbx + RrRecState.perf_fd], rax
        mov rdi, rax
        call perf.perf_reset
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_enable
        test rax, rax
        js .ap_err
        mov dword [rbx + RrRecState.preempt_armed], 1
    .ap_ok:
        xor eax, eax
        jmp .ap_ret
    .ap_err:
        mov rax, -1
    .ap_ret:
        add rsp, 8
        pop r12
        pop rbx
        ret

    // _rec_disarm_preempt(state=rdi) -> rax=0 or -1
    _rec_disarm_preempt:
        push rbx
        push r12
        sub rsp, 8
        mov rbx, rdi
        cmp dword [rbx + RrRecState.preempt_armed], 0
        je .dp_ok
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_disable
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .dp_err
        add qword [rbx + RrRecState.base_rcb], rax
        mov rax, qword [rbx + RrRecState.base_rcb]
        mov qword [rbx + RrRecState.cur_rcb], rax
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call linux.close

        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        mov r12, qword [rbx + RrRecState.threads + rax + abi.RrThread.tid]

        mov rdi, r12
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        test rax, rax
        js .dp_err
        mov qword [rbx + RrRecState.perf_fd], rax
        mov rdi, rax
        call perf.perf_reset
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_enable
        test rax, rax
        js .dp_err
        mov dword [rbx + RrRecState.preempt_armed], 0
    .dp_ok:
        xor eax, eax
        jmp .dp_ret
    .dp_err:
        mov rax, -1
    .dp_ret:
        add rsp, 8
        pop r12
        pop rbx
        ret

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
        mov qword [rbx + RrRecState.base_rcb], 0
        mov dword [rbx + RrRecState.thread_count], 0
        mov dword [rbx + RrRecState.alive_threads], 0
        mov dword [rbx + RrRecState.cur_tidx], 0
        mov dword [rbx + RrRecState.preempt_armed], 0
        mov dword [rbx + RrRecState.cur_sc_fd_kind], 0
        mov dword [rbx + RrRecState.cur_sc_rseq], 0
        mov qword [rbx + RrRecState.cur_sc_iouring], 0

        // Zero threads[] (2048B) + fd_kinds[] (1024B) + blk_args[] (768B) + iourings[] (4608B) = 8448B = 1056 qwords
        xor eax, eax
        mov ecx, 1056
        lea rdi, [rbx + RrRecState.threads]
    .rec_zthr:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .rec_zthr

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
        call lfs.mkdirat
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
        mov rax, 0x525242444B000001
        mov qword [rdi + wr.KtrWriterCfg.session_id_lo], rax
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

        // Set ptrace options: TRACESYSGOOD | EXITKILL | TRACEEXEC | TRACECLONE | TRACEFORK | TRACEVFORK | TRACEVFORKDONE
        mov edi, pt.PTRACE_SETOPTIONS
        mov rsi, r15
        xor edx, edx
        mov ecx, pt.PTRACE_O_TRACESYSGOOD | pt.PTRACE_O_EXITKILL | pt.PTRACE_O_TRACEEXEC | pt.PTRACE_O_TRACECLONE | pt.PTRACE_O_TRACEFORK | pt.PTRACE_O_TRACEVFORK | abi.PTRACE_O_TRACEVFORKDONE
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

        // At _start (after execve exit):
        // 1. Re-arm CPUID faulting via injected arch_prctl(ARCH_SET_CPUID, 0) (cleared by kernel flush_thread on execve!)
        mov rdi, r15
        call rmem.inject_arch_set_cpuid
        test rax, rax
        jnz .rec_after_cpuid_inj
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.cpuid_faulting], 1
    .rec_after_cpuid_inj:

        // 2. Capture initial regs
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail
        mov rax, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rip]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.initial_rip], rax
        mov rax, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rsp]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.initial_rsp], rax

        // 3. Patch vDSO __vdso_clock_gettime/gettimeofday/time/getcpu to syscalls (private COW page)
        mov rdi, r15
        mov rsi, rax                    // initial_rsp
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov ecx, RR_MEM_CAP
        call rmem.patch_vdso_clock_gettime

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

        // Register thread 0 (root process) in threads[]
        mov qword [rbx + RrRecState.threads + abi.RrThread.tid], r15
        mov qword [rbx + RrRecState.threads + abi.RrThread.rec_tid], r15
        mov qword [rbx + RrRecState.threads + abi.RrThread.tgid], r15
        mov qword [rbx + RrRecState.threads + abi.RrThread.rec_tgid], r15
        mov dword [rbx + RrRecState.threads + abi.RrThread.parent_tidx], -1
        mov rax, qword [rbx + RrRecState.perf_fd]
        mov qword [rbx + RrRecState.threads + abi.RrThread.perf_fd], rax
        mov dword [rbx + RrRecState.threads + abi.RrThread.alive], 1
        mov dword [rbx + RrRecState.thread_count], 1
        mov dword [rbx + RrRecState.alive_threads], 1
        mov dword [rbx + RrRecState.cur_tidx], 0
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.proc_count], 1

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
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]

        // ---- Main Record Loop (serialized single-active-thread rr scheduler) ----
    .rec_loop:
        // Arm PMU overflow preemption when >1 thread is runnable and not inside a syscall
        cmp dword [rbx + RrRecState.in_syscall], 0
        jne .rec_resume_go
        mov rdi, rbx
        call _rec_arm_preempt
        test rax, rax
        js .rec_perf_fail

    .rec_resume_go:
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

        // Read RCB counter (base_rcb + current fd count)
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_read_rcb
        test rdx, rdx
        jnz .rec_perf_fail
        add rax, qword [rbx + RrRecState.base_rcb]
        mov qword [rbx + RrRecState.cur_rcb], rax

        // Decode wait4 status
        mov eax, dword [rsp + 0]
        mov ecx, eax
        and ecx, 0xff
        cmp ecx, 0x7f
        je .rec_stopped

        // Current task exited or was killed by signal: emit RR_EV_EXIT for THIS task!
        mov ecx, eax
        and ecx, 0x7f
        test ecx, ecx
        jnz .rec_task_killed
        shr eax, 8
        and eax, 0xff
        mov r8d, eax                    // exit_status
        xor r9d, r9d                    // exit_signal = 0
        jmp .rec_task_emit_exit
    .rec_task_killed:
        mov r8d, -1
        mov r9d, ecx
    .rec_task_emit_exit:
        // If root task (cur_tidx == 0), record manifest exit status & final_rcb
        cmp dword [rbx + RrRecState.cur_tidx], 0
        jne .rec_te_not_root
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.exit_status], r8d
        mov dword [rbx + RrRecState.manifest + abi.RrManifest.exit_signal], r9d
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.manifest + abi.RrManifest.final_rcb], rax
    .rec_te_not_root:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_EXIT
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], 0
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        movsxd rax, r8d
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax
        movsxd rax, r9d
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.tid], r15d
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.stream_chunks], 0
        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]

        // Close task's perf_fd, mark dead, unblock vfork parent if any
        mov dword [rbx + RrRecState.preempt_armed], 0
        mov rdi, qword [rbx + RrRecState.perf_fd]
        test rdi, rdi
        js .rec_te_no_pfd
        call linux.close
    .rec_te_no_pfd:
        mov qword [rbx + RrRecState.perf_fd], -1
        mov rdi, rbx
        call _rec_save_cur_thr
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        lea rcx, [rbx + RrRecState.threads + rax]
        mov dword [rcx + abi.RrThread.alive], 0
        cmp dword [rcx + abi.RrThread.is_vfork_child], 0
        je .rec_te_no_vf
        mov dword [rcx + abi.RrThread.is_vfork_child], 0
        mov edx, dword [rcx + abi.RrThread.parent_tidx]
        test edx, edx
        js .rec_te_no_vf
        shl rdx, 7
        mov dword [rbx + RrRecState.threads + rdx + abi.RrThread.blocked], abi.BLOCK_NONE
    .rec_te_no_vf:
        dec dword [rbx + RrRecState.alive_threads]
        cmp dword [rbx + RrRecState.alive_threads], 0
        je .rec_finish
        jmp .rec_switch_thread

    .rec_stopped:
        mov ecx, eax
        shr ecx, 8
        and ecx, 0xff                   // stop_signal
        mov edx, eax
        shr edx, 16                     // ptrace_event
        cmp edx, pt.PTRACE_EVENT_CLONE
        je .rec_ev_new_task
        cmp edx, pt.PTRACE_EVENT_FORK
        je .rec_ev_new_task
        cmp edx, pt.PTRACE_EVENT_VFORK
        je .rec_ev_new_task
        cmp edx, pt.PTRACE_EVENT_EXEC
        je .rec_ev_child_exec
        test edx, edx
        jnz .rec_loop                   // ignore PTRACE_EVENT_VFORK_DONE / others

        cmp ecx, pt.SIGTRAP | 0x80
        je .rec_syscall_stop

        // Check for PMU overflow preemption SIGTRAP when preempt_armed != 0
        cmp ecx, pt.SIGTRAP
        jne .rec_chk_sigsegv
        cmp dword [rbx + RrRecState.preempt_armed], 0
        jne .rec_preempt_stop

    .rec_chk_sigsegv:
        // Signal-delivery stop! Check SIGSEGV for RDTSC/RDTSCP/CPUID trap first
        cmp ecx, pt.SIGSEGV
        je .rec_chk_trap_insn
        jmp .rec_real_signal

    .rec_ev_child_exec:
        // Child process completed execve(): consume execve syscall-exit stop, re-arm CPUID & vDSO, reset RCB!
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rec_fork_fail
    .rec_cex_w:
        mov rdi, r15
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rec_cex_w
        cmp rax, r15
        jne .rec_fork_fail

        mov dword [rbx + RrRecState.in_syscall], 0
        mov rdi, r15
        call rmem.inject_arch_set_cpuid
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rsp]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov ecx, RR_MEM_CAP
        call rmem.patch_vdso_clock_gettime

        // Reset RCB counter cleanly for new exec image
        mov rdi, qword [rbx + RrRecState.perf_fd]
        call perf.perf_reset
        mov qword [rbx + RrRecState.base_rcb], 0
        mov qword [rbx + RrRecState.cur_rcb], 0

        // Clear rseq_addr and unblock vfork parent if this was a vfork child
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        lea rcx, [rbx + RrRecState.threads + rax]
        mov qword [rcx + abi.RrThread.rseq_addr], 0
        cmp dword [rcx + abi.RrThread.is_vfork_child], 0
        je .rec_cex_emit
        mov dword [rcx + abi.RrThread.is_vfork_child], 0
        mov edx, dword [rcx + abi.RrThread.parent_tidx]
        test edx, edx
        js .rec_cex_emit
        shl rdx, 7
        mov dword [rbx + RrRecState.threads + rdx + abi.RrThread.blocked], abi.BLOCK_NONE

    .rec_cex_emit:
        // Emit RR_EV_EXEC for this child process
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_EXEC
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rcex:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rcex
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid
        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]
        jmp .rec_loop

    .rec_ev_new_task:
        // edx = PTRACE_EVENT_CLONE | PTRACE_EVENT_FORK | PTRACE_EVENT_VFORK
        push rdx
        mov qword [rsp + 16], 0
        mov edi, pt.PTRACE_GETEVENTMSG
        mov rsi, r15
        xor edx, edx
        lea rcx, [rsp + 16]
        call psys.ptrace
        mov r8, qword [rsp + 16]        // new_tid
        pop rdx
        test r8, r8
        jz .rec_loop
        // Wait for new_tid's initial SIGSTOP
        push rdx
        push r8
        mov rdi, r8
        lea rsi, [rsp + 16]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        pop r8
        pop rdx

        mov eax, dword [rbx + RrRecState.thread_count]
        cmp eax, abi.RR_MAX_THREADS
        jae .rec_loop
        push rdx                        // ptrace_event
        push rax                        // new_idx
        push r8                         // new_tid
        mov rdi, r8
        xor esi, esi
        xor edx, edx
        call perf.perf_open_rcb
        mov r9, rax                     // new perf_fd
        test r9, r9
        js .rec_clone_pfail
        mov rdi, r9
        call perf.perf_reset
        mov rdi, r9
        call perf.perf_enable
        pop r8                          // new_tid
        pop rax                         // new_idx
        pop rdx                         // ptrace_event

        // Determine if this is a thread (CLONE_THREAD) or new process (FORK/VFORK/non-thread CLONE/CLONE3)
        push rax                        // save new_idx
        mov r10, r8                     // default tgid = new_tid (new process)
        cmp edx, pt.PTRACE_EVENT_CLONE
        jne .rec_nt_is_proc
        mov rcx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rcx, abi.SYS_CLONE
        jne .rec_nt_chk_cl3
        test qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi], abi.CLONE_THREAD
        jz .rec_nt_is_proc
        jmp .rec_nt_is_thr
    .rec_nt_chk_cl3:
        cmp rcx, abi.SYS_CLONE3
        jne .rec_nt_is_proc
        // Read cl_args->flags (u64 at rdi)
        push rdx
        push r8
        push r9
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        lea rdx, [rsp + 40]
        mov ecx, 8
        call rmem.read_tracee_mem
        pop r9
        pop r8
        pop rdx
        test qword [rsp + 16], abi.CLONE_THREAD
        jz .rec_nt_is_proc
    .rec_nt_is_thr:
        mov ecx, dword [rbx + RrRecState.cur_tidx]
        shl rcx, 7
        mov r10, qword [rbx + RrRecState.threads + rcx + abi.RrThread.tgid]
        jmp .rec_nt_fill
    .rec_nt_is_proc:
        mov r10, r8
        inc dword [rbx + RrRecState.manifest + abi.RrManifest.proc_count]
    .rec_nt_fill:
        pop rax                         // new_idx
        push rdx                        // ptrace_event
        push rax                        // new_idx
        shl rax, 7
        lea rcx, [rbx + RrRecState.threads + rax]
        mov qword [rcx + abi.RrThread.tid], r8
        mov qword [rcx + abi.RrThread.rec_tid], r8
        mov qword [rcx + abi.RrThread.tgid], r10
        mov qword [rcx + abi.RrThread.rec_tgid], r10
        mov qword [rcx + abi.RrThread.perf_fd], r9
        mov qword [rcx + abi.RrThread.base_rcb], 0
        mov qword [rcx + abi.RrThread.cur_rcb], 0
        mov dword [rcx + abi.RrThread.alive], 1
        mov dword [rcx + abi.RrThread.in_syscall], 0
        mov dword [rcx + abi.RrThread.blocked], abi.BLOCK_NONE
        mov dword [rcx + abi.RrThread.sig_to_deliver], 0
        mov qword [rcx + abi.RrThread.rseq_addr], 0
        mov edx, dword [rbx + RrRecState.cur_tidx]
        mov dword [rcx + abi.RrThread.parent_tidx], edx
        mov dword [rcx + abi.RrThread.is_vfork_child], 0
        inc dword [rbx + RrRecState.thread_count]
        inc dword [rbx + RrRecState.alive_threads]

        // Copy parent's fd_kinds[] to new_idx
        pop rax                         // new_idx
        push rax
        mov rdi, rbx
        mov rsi, rax
        mov edx, dword [rbx + RrRecState.cur_tidx]
        call _rec_fd_copy
        pop rax                         // new_idx
        pop rdx                         // ptrace_event

        // If PTRACE_EVENT_VFORK: emit RR_EV_VFORK_START, park parent (BLOCK_VFORK), switch to child!
        cmp edx, pt.PTRACE_EVENT_VFORK
        jne .rec_loop

        push rax                        // save new_idx
        shl rax, 7
        mov dword [rbx + RrRecState.threads + rax + abi.RrThread.is_vfork_child], 1
        mov r8, qword [rbx + RrRecState.threads + rax + abi.RrThread.tid]
        push r8
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        pop r8
        test rax, rax
        js .rec_vfork_err

        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_VFORK_START
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], 0
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], abi.SYS_VFORK
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], r8
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rvf:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rvf
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid
        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_vfork_io_err
        inc qword [rbx + RrRecState.ev_index]

        // Park parent in BLOCK_VFORK (keep in_syscall=1) and switch directly to vfork child!
        mov rdi, rbx
        call _rec_disarm_preempt
        mov rdi, rbx
        call _rec_save_cur_thr
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        mov dword [rbx + RrRecState.threads + rax + abi.RrThread.blocked], abi.BLOCK_VFORK
        pop rsi                         // new_idx
        mov rdi, rbx
        call _rec_load_thr
        mov r15, rax
        jmp .rec_loop
    .rec_vfork_err:
        pop rax
        jmp .rec_fork_fail
    .rec_vfork_io_err:
        pop rax
        jmp .rec_io_fail
    .rec_clone_pfail:
        pop r8
        pop rax
        pop rdx
        jmp .rec_perf_fail

    .rec_preempt_stop:
        // PMU overflow preemption: disarm overflow counter to get exact cur_rcb, check rseq abort, emit RR_EV_SCHED, switch!
        mov rdi, rbx
        call _rec_disarm_preempt
        test rax, rax
        js .rec_perf_fail
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail

        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rbx + RrRecState.exit_regs]
        call _rec_check_rseq_abort
        mov r8, rax                     // pre_abort_rip (0 if no abort)
        xor r9d, r9d
        test r8, r8
        jz .rec_ps_no_ra
        mov r9d, abi.RR_FLAG_RSEQ_ABORT
    .rec_ps_no_ra:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SCHED
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], r9d
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], r8
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rsched:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rsched
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid

        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        test rax, rax
        js .rec_io_fail
        inc qword [rbx + RrRecState.ev_index]

    .rec_switch_thread:
        mov rdi, rbx
        call _rec_disarm_preempt
        mov rdi, rbx
        call _rec_save_cur_thr

        // First poll any blocked tasks (FUTEX/IPC_READ/WAIT4) whose syscalls completed
        mov rdi, rbx
        call _rec_poll_blocked
        cmp rax, -2
        je .rec_io_fail
        test rax, rax
        jns .rec_sw_load

        // Pick next runnable task
        mov rdi, rbx
        call _rec_pick_next_runnable
        test rax, rax
        jns .rec_sw_load

        // No runnable task left! If alive_threads == 0, finish; else wait4(-1) for any blocked task!
        cmp dword [rbx + RrRecState.alive_threads], 0
        je .rec_finish
    .rec_wait_any_blk:
        mov rdi, -1
        lea rsi, [rsp + 0]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rec_wait_any_blk
        test rax, rax
        jle .rec_finish
        mov rdi, rbx
        mov rsi, rax
        call _rec_find_tidx_by_tid
        test rax, rax
        js .rec_wait_any_blk
        push rax
        mov rdi, rbx
        mov rsi, rax
        call _rec_collect_blocked_exit
        pop rcx                         // unblocked tidx
        test rax, rax
        js .rec_io_fail
        mov rax, rcx
    .rec_sw_load:
        mov rdi, rbx
        mov rsi, rax
        call _rec_load_thr
        mov r15, rax                    // switch active tid!
        jmp .rec_loop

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
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid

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
        // Check deterministic rseq abort before signal delivery!
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rbx + RrRecState.exit_regs]
        call _rec_check_rseq_abort
        mov r8, rax                     // pre_abort_rip (0 if none)
        pop rcx

        xor r9d, r9d
        test r8, r8
        jz .rec_rs_no_ra
        mov r9d, abi.RR_FLAG_RSEQ_ABORT
    .rec_rs_no_ra:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SIGNAL
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], r9d
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], rcx
        movsxd rax, dword [rbx + RrRecState.siginfo + pt.SIGINFO_CODE]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], r8
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rsig:
        mov rax, qword [rbx + RrRecState.exit_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rsig
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid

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

        mov dword [rbx + RrRecState.cur_sc_fd_kind], 0
        mov dword [rbx + RrRecState.cur_sc_rseq], 0
        mov qword [rbx + RrRecState.cur_sc_iouring], 0

        // Determine fd_kind for FD-taking syscalls
        xor edx, edx
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rdi, abi.SYS_MMAP
        je .rec_fd_from_r8
        test rdi, rdi                   // SYS_READ == 0
        jz .rec_fd_from_rdi
        cmp rdi, abi.SYS_WRITE
        je .rec_fd_from_rdi
        cmp rdi, abi.SYS_CLOSE
        je .rec_fd_from_rdi
        cmp rdi, abi.SYS_DUP
        je .rec_fd_from_rdi
        cmp rdi, abi.SYS_DUP2
        je .rec_fd_from_rdi
        cmp rdi, abi.SYS_DUP3
        je .rec_fd_from_rdi
        cmp rdi, abi.SYS_FTRUNCATE
        je .rec_fd_from_rdi
        jmp .rec_do_classify
    .rec_fd_from_r8:
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r8]
        jmp .rec_fd_lookup
    .rec_fd_from_rdi:
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
    .rec_fd_lookup:
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        call _rec_fd_get
        mov dword [rbx + RrRecState.cur_sc_fd_kind], eax
        mov rdx, rax
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]

    .rec_do_classify:
        lea rsi, [rbx + RrRecState.entry_regs]
        call sc.syscall_classify
        cmp rax, abi.SYSCALL_REFUSE
        je .rec_refuse_syscall
        mov dword [rbx + RrRecState.cur_sc_class], eax

        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]

        // Special check: io_uring_setup -> refuse SQPOLL / IOPOLL!
        cmp rdi, abi.SYS_IO_URING_SETUP
        jne .rec_chk_iour_enter
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        add rsi, 8                      // offsetof(io_uring_params, flags)
        lea rdx, [rsp + 8]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .rec_refuse_syscall
        test dword [rsp + 8], abi.IORING_SETUP_SQPOLL | abi.IORING_SETUP_IOPOLL
        jnz .rec_refuse_syscall
        jmp .rec_sc_enter_norm

    .rec_chk_iour_enter:
        cmp rdi, abi.SYS_IO_URING_ENTER
        jne .rec_chk_rseq_ent
        lea rdi, [rbx + RrRecState.iourings]
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        call iour.iouring_find
        mov qword [rbx + RrRecState.cur_sc_iouring], rax
        test rax, rax
        jz .rec_sc_enter_norm
        mov rdi, rax
        mov rsi, r15
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        call iour.iouring_enter_pre
        jmp .rec_sc_enter_norm

    .rec_chk_rseq_ent:
        // Emulate SYS_RSEQ in tracer: skip in real kernel by setting orig_rax = -1!
        cmp rdi, abi.SYS_RSEQ
        jne .rec_chk_execve_ent
        mov qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax], -1
        mov rdi, r15
        lea rsi, [rbx + RrRecState.entry_regs]
        call rmem.set_regs
        test rax, rax
        js .rec_fork_fail
        mov qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax], abi.SYS_RSEQ
        mov dword [rbx + RrRecState.cur_sc_rseq], 1
        jmp .rec_sc_enter_norm

    .rec_chk_execve_ent:
        // Child execve(): emit RR_EV_SYSCALL at entry (PTRACE_EVENT_EXEC emits RR_EV_EXEC after!)
        cmp rdi, abi.SYS_EXECVE
        je .rec_sc_execve_now

        // Special handling for exit / exit_group (never return from kernel!)
        cmp rdi, abi.SYS_EXIT
        je .rec_sc_exit_now
        cmp rdi, abi.SYS_EXIT_GROUP
        je .rec_sc_exit_now

        // Blocking syscalls when >1 task is alive: park task in kernel and switch!
        cmp dword [rbx + RrRecState.alive_threads], 1
        jbe .rec_sc_enter_norm

        cmp rdi, abi.SYS_FUTEX
        je .rec_chk_blk_futex
        test rdi, rdi                   // SYS_READ == 0
        jz .rec_chk_blk_ipc_read
        cmp rdi, abi.SYS_WAIT4
        je .rec_chk_blk_wait4
        cmp rdi, abi.SYS_WAITID
        je .rec_chk_blk_waitid
        jmp .rec_sc_enter_norm

    .rec_chk_blk_futex:
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        and eax, abi.FUTEX_CMD_MASK
        cmp eax, abi.FUTEX_WAIT
        jne .rec_sc_enter_norm
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        lea rdx, [rsp + 8]
        mov ecx, 4
        call rmem.read_tracee_mem
        cmp rax, 4
        jne .rec_sc_enter_norm
        mov eax, dword [rsp + 8]
        cmp eax, dword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdx]
        jne .rec_sc_enter_norm
        mov ecx, abi.BLOCK_FUTEX
        xor edx, edx                    // sc_flags = 0
        jmp .rec_park_blocked

    .rec_chk_blk_ipc_read:
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_INTERNAL_IPC
        jne .rec_sc_enter_norm
        mov ecx, abi.BLOCK_IPC_READ
        mov edx, abi.RR_FLAG_EXEC_SYSCALL | abi.RR_FLAG_IPC_FD
        jmp .rec_park_blocked

    .rec_chk_blk_wait4:
        test qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdx], pt.WNOHANG
        jnz .rec_sc_enter_norm
        mov ecx, abi.BLOCK_WAIT
        xor edx, edx
        jmp .rec_park_blocked

    .rec_chk_blk_waitid:
        test qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r10], pt.WNOHANG
        jnz .rec_sc_enter_norm
        mov ecx, abi.BLOCK_WAIT
        xor edx, edx

    .rec_park_blocked:
        // Save blk_args[cur_tidx], disarm preempt, mark blocked=ecx, resume into kernel, switch!
        push rcx
        mov eax, dword [rbx + RrRecState.cur_tidx]
        imul rax, rax, abi.RrBlkArgs.SIZE
        lea r8, [rbx + RrRecState.blk_args + rax]
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        mov qword [r8 + abi.RrBlkArgs.orig_rax], rax
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        mov qword [r8 + abi.RrBlkArgs.rdi], rax
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        mov qword [r8 + abi.RrBlkArgs.rsi], rax
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdx]
        mov qword [r8 + abi.RrBlkArgs.rdx], rax
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r10]
        mov qword [r8 + abi.RrBlkArgs.r10], rax
        mov qword [r8 + abi.RrBlkArgs.sc_flags], rdx

        mov rdi, rbx
        call _rec_disarm_preempt
        mov dword [rbx + RrRecState.in_syscall], 1
        mov rdi, rbx
        call _rec_save_cur_thr
        pop rcx
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        mov dword [rbx + RrRecState.threads + rax + abi.RrThread.blocked], ecx
        mov edi, abi.PTRACE_SYSCALL
        mov rsi, r15
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        jmp .rec_switch_thread

    .rec_sc_enter_norm:
        mov dword [rbx + RrRecState.in_syscall], 1
        jmp .rec_loop

    .rec_sc_execve_now:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SYSCALL
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.flags], abi.RR_FLAG_EXEC_SYSCALL
        mov rax, qword [rbx + RrRecState.cur_rcb]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.rcb_count], rax
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.syscall_nr], abi.SYS_EXECVE
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux0], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.aux1], 0
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.mem_len], 0
        xor ecx, ecx
    .rec_cp_rexec:
        mov rax, qword [rbx + RrRecState.entry_regs + rcx * 8]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.regs + rcx * 8], rax
        inc ecx
        cmp ecx, 27
        jb .rec_cp_rexec
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid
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
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid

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
        // If exit_group with sibling threads in the SAME tgid, mark those siblings dead
        cmp qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax], abi.SYS_EXIT_GROUP
        jne .rec_loop
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        mov r8, qword [rbx + RrRecState.threads + rax + abi.RrThread.tgid]
        xor ecx, ecx
    .rec_eg_sib:
        cmp ecx, dword [rbx + RrRecState.thread_count]
        jae .rec_loop
        cmp ecx, dword [rbx + RrRecState.cur_tidx]
        je .rec_eg_n
        mov rax, rcx
        shl rax, 7
        cmp dword [rbx + RrRecState.threads + rax + abi.RrThread.alive], 0
        je .rec_eg_n
        cmp qword [rbx + RrRecState.threads + rax + abi.RrThread.tgid], r8
        jne .rec_eg_n
        mov dword [rbx + RrRecState.threads + rax + abi.RrThread.alive], 0
        dec dword [rbx + RrRecState.alive_threads]
    .rec_eg_n:
        inc ecx
        jmp .rec_eg_sib

    .rec_syscall_exit:
        mov dword [rbx + RrRecState.in_syscall], 0
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.get_regs
        test rax, rax
        js .rec_fork_fail

        // Complete emulated SYS_RSEQ (skipped in kernel!)
        cmp dword [rbx + RrRecState.cur_sc_rseq], 0
        je .rec_not_rseq_exit
        mov dword [rbx + RrRecState.cur_sc_rseq], 0
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.orig_rax], abi.SYS_RSEQ
        mov rcx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdx]   // flags
        mov r8, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]    // rseq_ptr
        mov r9, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]    // rseq_len
        mov eax, dword [rbx + RrRecState.cur_tidx]
        shl rax, 7
        lea r10, [rbx + RrRecState.threads + rax]
        test rcx, rcx
        jnz .rec_rseq_unreg
        // Validate rseq_len >= 32 and 32-byte alignment
        cmp r9, 32
        jb .rec_rseq_einval
        test r8, 31
        jnz .rec_rseq_einval
        cmp qword [r10 + abi.RrThread.rseq_addr], 0
        jne .rec_rseq_ebusy
        mov qword [r10 + abi.RrThread.rseq_addr], r8
        mov eax, dword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r10]
        mov dword [r10 + abi.RrThread.rseq_sig], eax
        // Write deterministic virtual CPU 0 (32 zero bytes) into tracee's struct rseq
        mov rdi, qword [rbx + RrRecState.mem_buf]
        mov qword [rdi + 0], 0
        mov qword [rdi + 8], 0
        mov qword [rdi + 16], 0
        mov qword [rdi + 24], 0
        mov rdx, rdi
        mov rdi, r15
        mov rsi, r8
        mov ecx, 32
        call rmem.write_tracee_mem
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], 0
        jmp .rec_rseq_setregs
    .rec_rseq_unreg:
        mov qword [r10 + abi.RrThread.rseq_addr], 0
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], 0
        jmp .rec_rseq_setregs
    .rec_rseq_einval:
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], -sys.EINVAL
        jmp .rec_rseq_setregs
    .rec_rseq_ebusy:
        mov qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], -16   // -EBUSY
    .rec_rseq_setregs:
        mov rdi, r15
        lea rsi, [rbx + RrRecState.exit_regs]
        call rmem.set_regs
        test rax, rax
        js .rec_fork_fail
    .rec_not_rseq_exit:

        // Track FD classifications (openat O_CREAT|O_EXCL, memfd_create, pipe/pipe2, socketpair, io_uring_setup, dup*, close)
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        mov rcx, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax]
        cmp rax, abi.SYS_OPENAT
        je .rec_trk_openat
        cmp rax, abi.SYS_MEMFD_CREATE
        je .rec_trk_memfd
        cmp rax, abi.SYS_PIPE
        je .rec_trk_pipe
        cmp rax, abi.SYS_PIPE2
        je .rec_trk_pipe
        cmp rax, abi.SYS_SOCKETPAIR
        je .rec_trk_sockpair
        cmp rax, abi.SYS_IO_URING_SETUP
        je .rec_trk_iour_setup
        cmp rax, abi.SYS_DUP
        je .rec_trk_dup
        cmp rax, abi.SYS_DUP2
        je .rec_trk_dup
        cmp rax, abi.SYS_DUP3
        je .rec_trk_dup
        cmp rax, abi.SYS_CLOSE
        je .rec_trk_close
        jmp .rec_trk_done
    .rec_trk_openat:
        test rcx, rcx
        js .rec_trk_done
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdx]
        and edx, sys.O_CREAT | abi.O_EXCL
        cmp edx, sys.O_CREAT | abi.O_EXCL
        jne .rec_trk_done
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        mov rdx, rcx
        mov ecx, abi.FD_KIND_EXCL_FILE
        call _rec_fd_set
        jmp .rec_trk_done
    .rec_trk_memfd:
        test rcx, rcx
        js .rec_trk_done
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        mov rdx, rcx
        mov ecx, abi.FD_KIND_EXCL_MEMFD
        call _rec_fd_set
        jmp .rec_trk_done
    .rec_trk_pipe:
        test rcx, rcx
        jnz .rec_trk_done
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        lea rdx, [rsp + 8]
        mov ecx, 8
        call rmem.read_tracee_mem
        cmp rax, 8
        jne .rec_trk_done
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        movsxd rdx, dword [rsp + 8]
        mov ecx, abi.FD_KIND_INTERNAL_IPC
        call _rec_fd_set
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        movsxd rdx, dword [rsp + 12]
        mov ecx, abi.FD_KIND_INTERNAL_IPC
        call _rec_fd_set
        jmp .rec_trk_done
    .rec_trk_sockpair:
        test rcx, rcx
        jnz .rec_trk_done
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r10]
        lea rdx, [rsp + 8]
        mov ecx, 8
        call rmem.read_tracee_mem
        cmp rax, 8
        jne .rec_trk_done
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        movsxd rdx, dword [rsp + 8]
        mov ecx, abi.FD_KIND_INTERNAL_IPC
        call _rec_fd_set
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        movsxd rdx, dword [rsp + 12]
        mov ecx, abi.FD_KIND_INTERNAL_IPC
        call _rec_fd_set
        jmp .rec_trk_done
    .rec_trk_iour_setup:
        test rcx, rcx
        js .rec_trk_done
        push rcx
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        mov rdx, rcx
        mov ecx, abi.FD_KIND_IO_URING
        call _rec_fd_set
        // Read 120-byte io_uring_params into mem_buf and register ring!
        mov rdi, r15
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov ecx, abi.IORING_PARAMS_SIZE
        call rmem.read_tracee_mem
        pop rcx
        cmp rax, abi.IORING_PARAMS_SIZE
        jne .rec_trk_done
        lea rdi, [rbx + RrRecState.iourings]
        mov rsi, rcx
        mov edx, dword [rbx + RrRecState.cur_tidx]
        mov rcx, qword [rbx + RrRecState.mem_buf]
        call iour.iouring_register_setup
        jmp .rec_trk_done
    .rec_trk_dup:
        test rcx, rcx
        js .rec_trk_done
        push rcx
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        call _rec_fd_get
        pop rdx                         // new_fd
        mov rcx, rax                    // kind
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        call _rec_fd_set
        jmp .rec_trk_done
    .rec_trk_close:
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_IO_URING
        jne .rec_trk_cls_fd
        lea rdi, [rbx + RrRecState.iourings]
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        call iour.iouring_on_close
    .rec_trk_cls_fd:
        mov rdi, rbx
        mov esi, dword [rbx + RrRecState.cur_tidx]
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rdi]
        xor ecx, ecx                    // FD_KIND_EXTERNAL
        call _rec_fd_set
    .rec_trk_done:

        // Track io_uring ring mmap addresses
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rax, abi.SYS_MMAP
        jne .rec_chk_iour_post
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_IO_URING
        jne .rec_chk_iour_post
        mov rcx, qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax]
        cmp rcx, -4095
        jae .rec_chk_iour_post
        lea rdi, [rbx + RrRecState.iourings]
        mov rsi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r8]
        mov rdx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r9]
        mov r8, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        call iour.iouring_on_mmap

    .rec_chk_iour_post:
        // Special output capture for SYS_IO_URING_ENTER: pack SQ head, CQEs, READ bufs, CQ tail
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rax, abi.SYS_IO_URING_ENTER
        jne .rec_normal_ob
        cmp qword [rbx + RrRecState.cur_sc_iouring], 0
        je .rec_normal_ob
        mov rdi, qword [rbx + RrRecState.cur_sc_iouring]
        mov rsi, r15
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov ecx, RR_MEM_CAP
        call iour.iouring_enter_post
        test rax, rax
        js .rec_refuse_memcap
        xor r8d, r8d                    // aux1 = 0 (addresses are inside packed patch list)
        mov r9, rax                     // mem_len = packed_bytes
        xor r10d, r10d                  // streamed = 0
        jmp .rec_sc_no_mem

    .rec_normal_ob:
        // Compute output memory buffer written by kernel
        mov rdi, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        // Skip payload capture for internal-IPC / memfd READ (delivered by re-execution!)
        // and for memfd-backed MMAP (memfd itself is re-executed!)
        test rdi, rdi                   // SYS_READ == 0
        jnz .rec_ob_chk_mm
        cmp dword [rbx + RrRecState.cur_sc_class], abi.SYSCALL_EXEC_REPLAY
        jne .rec_ob_call
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        jmp .rec_sc_no_mem
    .rec_ob_chk_mm:
        cmp rdi, abi.SYS_MMAP
        jne .rec_ob_call
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_EXCL_MEMFD
        jne .rec_ob_call
        xor r8d, r8d
        xor r9d, r9d
        xor r10d, r10d
        jmp .rec_sc_no_mem
    .rec_ob_call:
        lea rsi, [rbx + RrRecState.entry_regs]
        lea rdx, [rbx + RrRecState.exit_regs]
        call sc.syscall_output_buf
        // rax = remote_addr, rdx = byte_len
        mov r8, rax                     // mem_addr
        mov r9, rdx                     // mem_len
        xor r10d, r10d                  // streamed = 0
        test r9, r9
        jz .rec_sc_no_mem
        cmp r9, RR_MEM_CAP
        ja .rec_sc_streamed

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
        xor r10d, r10d
        jmp .rec_sc_no_mem

    .rec_sc_streamed:
        mov r10d, 1                     // will stream into KTR_CHUNK_BLOBs after header!

    .rec_sc_no_mem:
        mov rax, qword [rbx + RrRecState.ev_index]
        mov qword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_index], rax
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.ev_type], abi.RR_EV_SYSCALL
        xor ecx, ecx
        cmp dword [rbx + RrRecState.cur_sc_class], abi.SYSCALL_EXEC_REPLAY
        jne .rec_sc_f0
        or ecx, abi.RR_FLAG_EXEC_SYSCALL
    .rec_sc_f0:
        test r10d, r10d
        jz .rec_sc_f_iour
        or ecx, abi.RR_FLAG_MEM_STREAMED
    .rec_sc_f_iour:
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        cmp rax, abi.SYS_IO_URING_ENTER
        jne .rec_sc_f_ipc
        cmp qword [rbx + RrRecState.cur_sc_iouring], 0
        je .rec_sc_f_ipc
        or ecx, abi.RR_FLAG_IO_URING_ENTER
    .rec_sc_f_ipc:
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_INTERNAL_IPC
        je .rec_sc_set_ipc
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_EXCL_MEMFD
        jne .rec_sc_f_mm
    .rec_sc_set_ipc:
        or ecx, abi.RR_FLAG_IPC_FD
    .rec_sc_f_mm:
        cmp rax, abi.SYS_MMAP
        jne .rec_sc_f1
        test qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.r10], sys.MAP_SHARED
        jz .rec_sc_f_mf
        or ecx, abi.RR_FLAG_MMAP_SHARED
    .rec_sc_f_mf:
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_EXCL_MEMFD
        jne .rec_sc_f_mf2
        or ecx, abi.RR_FLAG_MMAP_MEMFD
        jmp .rec_sc_f1
    .rec_sc_f_mf2:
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
        push r8
        push r9
        push r10
        mov rdi, rbx
        mov rsi, r15
        call _rec_fill_xstate_tid
        pop r10
        pop r9
        pop r8

        // If streamed, compute stream_chunks = (mem_len + RR_MEM_CAP - 1) / RR_MEM_CAP
        test r10d, r10d
        jz .rec_sc_emit
        lea rax, [r9 + RR_MEM_CAP - 1]
        shr rax, 18                     // / 262144
        mov dword [rbx + RrRecState.rec_hdr + abi.RrRecordHdr.stream_chunks], eax

    .rec_sc_emit:
        push r8
        push r9
        push r10
        lea rdi, [rbx + RrRecState.writer]
        lea rsi, [rbx + RrRecState.rec_hdr]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        mov rcx, qword [rbx + RrRecState.pack_buf]
        mov r8, r15
        call tio.rr_emit_event
        pop r10
        pop r9
        pop r8
        test rax, rax
        js .rec_io_fail

        // Stream >256 KiB payload in 256 KiB KTR_CHUNK_BLOB chunks
        test r10d, r10d
        jz .rec_sc_done_emit
        xor r11d, r11d                  // off = 0
    .rec_str_lp:
        cmp r11, r9
        jae .rec_sc_done_emit
        mov rcx, r9
        sub rcx, r11
        cmp rcx, RR_MEM_CAP
        jbe .rec_str_sz
        mov ecx, RR_MEM_CAP
    .rec_str_sz:
        push r8
        push r9
        push r11
        push rcx
        mov rdi, r15
        lea rsi, [r8 + r11]
        mov rdx, qword [rbx + RrRecState.mem_buf]
        call rmem.read_tracee_mem
        mov rdx, qword [rsp]            // chunk len
        cmp rax, rdx
        jne .rec_str_fail
        lea rdi, [rbx + RrRecState.writer]
        mov rsi, qword [rbx + RrRecState.mem_buf]
        call tio.rr_emit_blob_chunk
        test rax, rax
        js .rec_str_fail
        pop rcx
        pop r11
        pop r9
        pop r8
        add r11, rcx
        jmp .rec_str_lp
    .rec_str_fail:
        add rsp, 32
        jmp .rec_io_fail

    .rec_sc_done_emit:
        inc qword [rbx + RrRecState.ev_index]
        inc qword [rbx + RrRecState.manifest + abi.RrManifest.syscall_count]

        // Post-syscall scheduling hooks for multi-task tracees:
        cmp dword [rbx + RrRecState.alive_threads], 1
        jbe .rec_loop
        mov rax, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.orig_rax]
        // 1. sched_yield -> switch to next runnable task!
        cmp rax, abi.SYS_SCHED_YIELD
        je .rec_switch_thread
        // 2. Internal IPC write/close or FUTEX_WAKE -> poll any woken blocked tasks!
        cmp rax, abi.SYS_WRITE
        je .rec_chk_wake_ipc
        cmp rax, abi.SYS_CLOSE
        je .rec_chk_wake_ipc
        cmp rax, abi.SYS_FUTEX
        jne .rec_loop
        mov rcx, qword [rbx + RrRecState.entry_regs + pt.UserRegsX64.rsi]
        and ecx, abi.FUTEX_CMD_MASK
        cmp ecx, abi.FUTEX_WAKE
        jne .rec_loop
        cmp qword [rbx + RrRecState.exit_regs + pt.UserRegsX64.rax], 0
        jle .rec_loop
        jmp .rec_switch_thread
    .rec_chk_wake_ipc:
        cmp dword [rbx + RrRecState.cur_sc_fd_kind], abi.FD_KIND_INTERNAL_IPC
        jne .rec_loop
        jmp .rec_switch_thread

    .rec_finish:
        // Finalize KTR writer & close events.ktr
        lea rdi, [rbx + RrRecState.writer]
        call wr.ktr_writer_finish
        mov rdi, qword [rbx + RrRecState.kfile + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close

        // Close any remaining task perf fds
        mov rdi, rbx
        call _rec_save_cur_thr
        xor r14d, r14d
    .rec_cls_pfd:
        cmp r14d, dword [rbx + RrRecState.thread_count]
        jae .rec_cls_done
        mov rax, r14
        shl rax, 7
        mov rdi, qword [rbx + RrRecState.threads + rax + abi.RrThread.perf_fd]
        test rdi, rdi
        js .rec_cls_n
        call linux.close
    .rec_cls_n:
        inc r14d
        jmp .rec_cls_pfd
    .rec_cls_done:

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
        call linux.close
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
        call linux.close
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
        call linux.getpid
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
