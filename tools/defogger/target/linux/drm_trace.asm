// tools/defogger/target/linux/drm_trace.asm — Layer 2: Linux ptrace syscall-stop DRM capture & transcript replay
// Supports live amdgpu ptrace capture, CLOCK_MONOTONIC <-> AMDGPU_INFO_TIMESTAMP calibration,
// WAIT_CS(timeout=0) fence polling, RELEASE_MEM EOP timestamp readback, and offline KGPU transcript replay.
// Includes design hooks for msm/Adreno and dxg.
// Zero global mutable state, 0 bytes emitted on import.

if_arch x86
    bits 64
end

import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/api/event.asm" as ev
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/ktr_emit.asm" as gktr
import "defogger/capture/gpu/msm.asm" as msm
import "defogger/capture/gpu/dxg.asm" as dxgcap
import "defogger/replay/gpu/schema.asm" as rsch

// Pending syscall kind tags for GpuTidState.pending_kind
PEND_NONE   = 0
PEND_OPEN   = 1
PEND_MMAP   = 2
PEND_IOCTL  = 3
PEND_CLOSE      = 4
PEND_DUP        = 5
PEND_MUNMAP     = 6
PEND_KFD_OPEN   = 7
PEND_KFD_ACQ_VM = 8

AMDKFD_IOC_ACQUIRE_VM = 0x40084b15

// Max single BO snapshot size captured at submit time (for nested IB / gpu bo inspection)
GPU_BO_SNAP_MAX = 16384
GPU_IB_CAP_MAX  = 65536

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================
if_arch x86_64
    contract sys_clock_monotonic_ns
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 32
        stack_net 0
    end
    contract sys_ioctl_raw
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_close_raw
        inputs    rdi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_pidfd_open
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract sys_pidfd_getfd
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract drm_read_tracee_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract drm_fd_find
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract drm_fd_add
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract drm_fd_first_tracer
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract drm_tid_get
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract drm_is_render_node_path
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, flags
        stack_max 0
        stack_net 0
    end
    contract drm_is_kfd_path
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, flags
        stack_max 0
        stack_net 0
    end
    contract drm_read_gpu_va_from_tracee
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end
    contract drm_trace_calibrate_fd
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5600
        stack_net 0
    end
    contract drm_trace_poll_fences
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 14080
        stack_net 0
    end
    contract drm_emit_all_bo_snaps
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 13824
        stack_net 0
    end
    contract drm_snapshot_bo_for_va
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract amdgpu_on_ioctl_enter
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 14336
        stack_net 0
    end
    contract amdgpu_on_ioctl_exit
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 14592
        stack_net 0
    end
    contract msm_on_ioctl_stub
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract dxg_on_ioctl_stub
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract drm_init_amdgpu_hooks
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract drm_init_msm_hooks
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract drm_init_dxg_hooks
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract drm_trace_spawn
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract drm_trace_run_loop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 15104
        stack_net 0
    end
    contract drm_trace_replay_transcript
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 15104
        stack_net 0
    end
end

region rodata, align=8
s_render_prefix: byte "/dev/dri/renderD", 0
s_kfd_path:      byte "/dev/kfd", 0
end

region text, align=16
if_arch x86_64
    // sys_clock_monotonic_ns() -> rax = CLOCK_MONOTONIC nanoseconds
    sys_clock_monotonic_ns:
        sub rsp, 24
        mov edi, dabi.CLOCK_MONOTONIC
        mov rsi, rsp
        mov eax, dabi.SYS_CLOCK_GETTIME
        syscall
        mov rax, qword [rsp + dabi.Timespec.tv_sec]
        imul rax, rax, 1000000000
        add rax, qword [rsp + dabi.Timespec.tv_nsec]
        add rsp, 24
        ret

    // sys_ioctl_raw(rdi=fd, rsi=req, rdx=arg) -> rax
    sys_ioctl_raw:
        mov eax, dabi.SYS_IOCTL
        syscall
        ret

    // sys_close_raw(rdi=fd) -> rax
    sys_close_raw:
        mov eax, dabi.SYS_CLOSE
        syscall
        ret

    // sys_pidfd_open(rdi=pid, rsi=flags) -> rax
    sys_pidfd_open:
        mov eax, dabi.SYS_PIDFD_OPEN
        syscall
        ret

    // sys_pidfd_getfd(rdi=pidfd, rsi=targetfd, rdx=flags) -> rax
    sys_pidfd_getfd:
        mov eax, dabi.SYS_PIDFD_GETFD
        syscall
        ret

    // drm_read_tracee_mem(edi=pid, rsi=remote_addr, rdx=local_buf, rcx=len) -> rax=bytes_read or <0
    // Fast path: process_vm_readv (normal stack/heap memory).
    // Fallback: PTRACE_PEEKDATA (required for GEM VM_IO/PFNMAP CPU mappings where process_vm_readv returns EFAULT).
    drm_read_tracee_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48                 // [rsp+0..15]=liov, [rsp+16..31]=riov, [rsp+32..39]=peek_word
        mov r12d, edi               // pid
        mov r13, rsi                // remote_addr
        mov r14, rdx                // local_buf
        mov r15, rcx                // len
        test r15, r15
        jz .rtm_zero

        mov qword [rsp + 0], r14    // local iov_base
        mov qword [rsp + 8], r15    // local iov_len
        mov qword [rsp + 16], r13   // remote iov_base
        mov qword [rsp + 24], r15   // remote iov_len
        // process_vm_readv(pid=rdi, liov=rsi, liovcnt=1, riov=rcx, riovcnt=1, flags=0)
        lea rsi, [rsp + 0]
        mov edx, 1
        lea rcx, [rsp + 16]
        mov r8d, 1
        xor r9d, r9d
        call psys.process_vm_readv
        cmp rax, r15
        je .rtm_done

        // Fallback to PTRACE_PEEKDATA (handles GEM VM_IO/PFNMAP mappings)
        xor ebx, ebx                // bytes copied so far
    .rtm_peek_lp:
        cmp rbx, r15
        jae .rtm_peek_ok
        lea rax, [r13 + rbx]
        mov r8, rax
        and r8, -8                  // aligned 8-byte remote addr
        and eax, 7                  // byte offset inside 8-byte word (0..7)
        push rax                    // save lane offset
        mov edi, pt.PTRACE_PEEKDATA
        mov esi, r12d
        mov rdx, r8
        lea rcx, [rsp + 40]         // &peek_word ([rsp+32] + 8 push)
        call psys.ptrace
        pop r9                      // lane offset
        test rax, rax
        js .rtm_peek_err
        mov r8, qword [rsp + 32]    // 8 bytes read
        // Copy min(8 - r9, r15 - rbx) bytes
        mov ecx, 8
        sub rcx, r9
        mov rax, r15
        sub rax, rbx
        cmp rcx, rax
        jbe .rtm_cp_ok
        mov rcx, rax
    .rtm_cp_ok:
        // Shift r8 right by r9*8
        push rcx
        mov rcx, r9
        shl ecx, 3
        shr r8, cl
        pop rcx
    .rtm_byte_lp:
        mov byte [r14 + rbx], r8b
        shr r8, 8
        inc rbx
        dec rcx
        jnz .rtm_byte_lp
        jmp .rtm_peek_lp

    .rtm_peek_ok:
        mov rax, rbx
        jmp .rtm_done
    .rtm_peek_err:
        test rbx, rbx
        jnz .rtm_peek_ok            // return partial count if >0
        jmp .rtm_done               // return -errno
    .rtm_zero:
        xor eax, eax
    .rtm_done:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_fd_find(rdi=session, esi=tracee_fd) -> rax=GpuFdEntry* or 0
    drm_fd_find:
        mov ecx, dword [rdi + gst.GpuCapSession.fd_cnt]
        test ecx, ecx
        jz .fdf_none
        lea rax, [rdi + gst.GpuCapSession.fds]
    .fdf_lp:
        cmp dword [rax + gst.GpuFdEntry.active], 0
        je .fdf_nx
        cmp dword [rax + gst.GpuFdEntry.tracee_fd], esi
        je .fdf_ret
    .fdf_nx:
        add rax, gst.GpuFdEntry.SIZE
        dec ecx
        jnz .fdf_lp
    .fdf_none:
        xor eax, eax
    .fdf_ret:
        ret

    // drm_fd_add(rdi=session, esi=tracee_fd, edx=tracer_fd, ecx=driver_kind, r8=open_ns) -> rax=GpuFdEntry* or 0
    drm_fd_add:
        mov r9d, dword [rdi + gst.GpuCapSession.fd_cnt]
        xor r10d, r10d
        lea rax, [rdi + gst.GpuCapSession.fds]
    .fda_scan:
        cmp r10d, r9d
        jae .fda_new
        cmp dword [rax + gst.GpuFdEntry.active], 0
        je .fda_fill
        cmp dword [rax + gst.GpuFdEntry.tracee_fd], esi
        je .fda_fill
        add rax, gst.GpuFdEntry.SIZE
        inc r10d
        jmp .fda_scan
    .fda_new:
        cmp r9d, gst.GPU_MAX_DRM_FDS
        jae .fda_full
        inc dword [rdi + gst.GpuCapSession.fd_cnt]
    .fda_fill:
        mov dword [rax + gst.GpuFdEntry.tracee_fd], esi
        mov dword [rax + gst.GpuFdEntry.tracer_fd], edx
        mov dword [rax + gst.GpuFdEntry.driver_kind], ecx
        mov dword [rax + gst.GpuFdEntry.active], 1
        mov qword [rax + gst.GpuFdEntry.open_ns], r8
        ret
    .fda_full:
        xor eax, eax
        ret

    // drm_fd_first_tracer(rdi=session) -> rax=tracer_fd or -1
    drm_fd_first_tracer:
        mov ecx, dword [rdi + gst.GpuCapSession.fd_cnt]
        test ecx, ecx
        jz .fft_none
        lea rdx, [rdi + gst.GpuCapSession.fds]
    .fft_lp:
        cmp dword [rdx + gst.GpuFdEntry.active], 0
        je .fft_nx
        mov eax, dword [rdx + gst.GpuFdEntry.tracer_fd]
        test eax, eax
        jns .fft_ret
    .fft_nx:
        add rdx, gst.GpuFdEntry.SIZE
        dec ecx
        jnz .fft_lp
    .fft_none:
        mov rax, -1
        ret
    .fft_ret:
        movsxd rax, eax
        ret

    // drm_tid_get(rdi=session, esi=tid) -> rax=GpuTidState* or 0
    drm_tid_get:
        mov ecx, dword [rdi + gst.GpuCapSession.tid_cnt]
        xor edx, edx
        lea rax, [rdi + gst.GpuCapSession.tids]
    .tg_scan:
        cmp edx, ecx
        jae .tg_new
        cmp dword [rax + gst.GpuTidState.tid], esi
        je .tg_ret
        add rax, gst.GpuTidState.SIZE
        inc edx
        jmp .tg_scan
    .tg_new:
        cmp ecx, gst.GPU_MAX_TIDS
        jae .tg_full
        inc dword [rdi + gst.GpuCapSession.tid_cnt]
        mov dword [rax + gst.GpuTidState.tid], esi
        mov dword [rax + gst.GpuTidState.in_syscall], 0
        mov dword [rax + gst.GpuTidState.pending_kind], PEND_NONE
    .tg_ret:
        ret
    .tg_full:
        xor eax, eax
        ret

    // drm_is_render_node_path(rdi=cstr) -> rax=1 if starts with "/dev/dri/renderD", else 0
    drm_is_render_node_path:
        lea rsi, [rel s_render_prefix]
        xor ecx, ecx
    .rn_lp:
        mov al, byte [rsi + rcx]
        test al, al
        jz .rn_yes
        mov dl, byte [rdi + rcx]
        cmp dl, al
        jne .rn_no
        inc ecx
        jmp .rn_lp
    .rn_yes:
        mov eax, 1
        ret
    .rn_no:
        xor eax, eax
        ret

    // drm_read_gpu_va_from_tracee(rdi=session, esi=tid, rdx=gpu_va, rcx=local_buf, r8=len) -> rax=bytes_read or <0
    // Translates gpu_va -> VA entry -> BO -> tracee CPU VA, then reads via process_vm_readv.
    // Returns -1 if BO is not CPU-visible / unmapped (never fabricates).
    drm_read_gpu_va_from_tracee:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                // session
        mov r12d, esi               // tid
        mov r13, rdx                // gpu_va
        mov r14, rcx                // local_buf
        mov r15, r8                 // len

        mov rdi, rbx
        mov rsi, r13
        call gst.gpu_va_lookup
        test rax, rax
        jz .rgv_unavail

        // bo_off = (gpu_va - va.gpu_va) + va.bo_offset
        mov r9, r13
        sub r9, qword [rax + gst.GpuVaEntry.gpu_va]
        add r9, qword [rax + gst.GpuVaEntry.bo_offset]
        push r9                     // save bo_off

        mov esi, dword [rax + gst.GpuVaEntry.bo_handle]
        mov rdi, rbx
        call gst.gpu_bo_find
        pop r9
        test rax, rax
        jz .rgv_unavail

        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_CPU_MAPPED
        jz .rgv_unavail
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_UNAVAILABLE
        jnz .rgv_unavail

        mov rsi, qword [rax + gst.GpuBoEntry.cpu_va]
        test rsi, rsi
        jz .rgv_unavail
        mov rcx, qword [rax + gst.GpuBoEntry.cpu_len]
        cmp r9, rcx
        jae .rgv_unavail
        sub rcx, r9                 // max readable bytes in mapping
        cmp r15, rcx
        jbe .rgv_len_ok
        mov r15, rcx
    .rgv_len_ok:
        add rsi, r9                 // remote CPU VA
        mov edi, r12d
        mov rdx, r14
        mov rcx, r15
        call drm_read_tracee_mem
        jmp .rgv_done

    .rgv_unavail:
        mov rax, -1
    .rgv_done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_trace_calibrate_fd(rdi=session, esi=tracer_fd) -> rax=0 on success, -1 on failure
    // Queries AMDGPU_INFO_DEV_INFO (for gpu_counter_freq) and 3 bracketed AMDGPU_INFO_TIMESTAMP pairs.
    drm_trace_calibrate_fd:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 512                // [rsp+0..31]=DrmAmdgpuInfo, [rsp+32..39]=u64 ts, [rsp+48..487]=DrmAmdgpuInfoDevice(440B)
        mov rbx, rdi                // session
        mov r12d, esi               // tracer_fd
        test r12d, r12d
        js .cal_fail

        // 1. Query AMDGPU_INFO_DEV_INFO if gpu_freq_khz == 0
        cmp dword [rbx + gst.GpuCapSession.gpu_freq_khz], 0
        jne .cal_ts_loop_init
        xor eax, eax
        mov qword [rsp + 0], rax
        mov qword [rsp + 8], rax
        mov qword [rsp + 16], rax
        mov qword [rsp + 24], rax
        lea rax, [rsp + 48]
        mov qword [rsp + drm.DrmAmdgpuInfo.return_pointer], rax
        mov dword [rsp + drm.DrmAmdgpuInfo.return_size], 440
        mov dword [rsp + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_DEV_INFO
        mov edi, r12d
        mov esi, drm.DRM_IOCTL_AMDGPU_INFO
        mov rdx, rsp
        call sys_ioctl_raw
        test rax, rax
        js .cal_ts_loop_init
        mov eax, dword [rsp + 48 + drm.DrmAmdgpuInfoDevice.device_id]
        mov dword [rbx + gst.GpuCapSession.device_id], eax
        mov eax, dword [rsp + 48 + drm.DrmAmdgpuInfoDevice.family]
        mov dword [rbx + gst.GpuCapSession.family], eax
        mov eax, dword [rsp + 48 + drm.DrmAmdgpuInfoDevice.gpu_counter_freq]
        mov dword [rbx + gst.GpuCapSession.gpu_freq_khz], eax
        mov eax, dword [rsp + 48 + drm.DrmAmdgpuInfoDevice.cu_active_number]
        mov dword [rbx + gst.GpuCapSession.cu_active], eax
        mov rdi, rbx
        call gktr.gpu_ktr_emit_kgrp_device

    .cal_ts_loop_init:
        mov r13d, 16                // 16 bracketed calibration pairs for interval-intersection fit
        xor r15d, r15d              // success count
    .cal_ts_lp:
        xor eax, eax
        mov qword [rsp + 0], rax
        mov qword [rsp + 8], rax
        mov qword [rsp + 16], rax
        mov qword [rsp + 24], rax
        mov qword [rsp + 32], rax
        lea rax, [rsp + 32]
        mov qword [rsp + drm.DrmAmdgpuInfo.return_pointer], rax
        mov dword [rsp + drm.DrmAmdgpuInfo.return_size], 8
        mov dword [rsp + drm.DrmAmdgpuInfo.query], drm.AMDGPU_INFO_TIMESTAMP

        call sys_clock_monotonic_ns
        mov r14, rax                // c0

        mov edi, r12d
        mov esi, drm.DRM_IOCTL_AMDGPU_INFO
        mov rdx, rsp
        call sys_ioctl_raw
        test rax, rax
        js .cal_ts_nx

        call sys_clock_monotonic_ns
        mov rdx, rax                // c1
        mov rdi, rbx
        mov rsi, r14                // c0
        mov rcx, qword [rsp + 32]   // gpu_tick
        mov r8d, dword [rbx + gst.GpuCapSession.gpu_freq_khz]
        mov r9d, dabi.GPU_CAL_METHOD_INFO_TS
        call gst.gpu_cal_add_sample
        test rax, rax
        jz .cal_ts_nx
        inc r15d
        mov rdi, rbx
        mov rsi, rax
        call gktr.gpu_ktr_emit_clock_cal
    .cal_ts_nx:
        dec r13d
        jnz .cal_ts_lp

        test r15d, r15d
        jz .cal_fail
        mov rdi, rbx
        call gst.gpu_cal_fit
        xor eax, eax
        jmp .cal_done
    .cal_fail:
        mov rax, -1
    .cal_done:
        add rsp, 512
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_trace_poll_fences(rdi=session, rsi=now_ns) -> rax=newly_signaled_count
    // Polls pending submits with WAIT_CS(timeout=0) using the duplicated tracer DRM fd.
    drm_trace_poll_fences:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48                 // [rsp+0..31]=DrmAmdgpuWaitCsIn, [rsp+32..39]=u64 eop_ts
        mov rbx, rdi                // session
        mov r12, rsi                // now_ns
        xor r15d, r15d              // newly signaled count

        mov rdi, rbx
        call drm_fd_first_tracer
        test rax, rax
        js .pf_done
        mov r13d, eax               // tracer_fd

        mov r14d, dword [rbx + gst.GpuCapSession.submit_cnt]
        test r14d, r14d
        jz .pf_done
        xor ecx, ecx                // idx
    .pf_lp:
        cmp ecx, r14d
        jae .pf_done
        push rcx
        imul r8, rcx, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add r8, r9
        cmp dword [r8 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_PENDING
        jne .pf_nx
        cmp qword [r8 + gst.GpuSubmitEntry.seq], 0
        je .pf_nx

        // Fill DrmAmdgpuWaitCsIn with timeout = 0 (non-blocking poll)
        mov rax, qword [r8 + gst.GpuSubmitEntry.seq]
        mov qword [rsp + 8 + drm.DrmAmdgpuWaitCsIn.handle], rax
        mov qword [rsp + 8 + drm.DrmAmdgpuWaitCsIn.timeout], 0
        mov eax, dword [r8 + gst.GpuSubmitEntry.ip_type]
        mov dword [rsp + 8 + drm.DrmAmdgpuWaitCsIn.ip_type], eax
        mov eax, dword [r8 + gst.GpuSubmitEntry.ip_instance]
        mov dword [rsp + 8 + drm.DrmAmdgpuWaitCsIn.ip_instance], eax
        mov eax, dword [r8 + gst.GpuSubmitEntry.ring]
        mov dword [rsp + 8 + drm.DrmAmdgpuWaitCsIn.ring], eax
        mov eax, dword [r8 + gst.GpuSubmitEntry.ctx_id]
        mov dword [rsp + 8 + drm.DrmAmdgpuWaitCsIn.ctx_id], eax

        push r8
        mov edi, r13d
        mov esi, drm.DRM_IOCTL_AMDGPU_WAIT_CS
        lea rdx, [rsp + 16]
        call sys_ioctl_raw
        pop r8
        test rax, rax
        js .pf_nx
        cmp qword [rsp + 8 + drm.DrmAmdgpuWaitCsOut.status], 0
        jne .pf_nx                  // still busy

        // Fence signaled!
        mov dword [r8 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_SIGNALED
        mov qword [r8 + gst.GpuSubmitEntry.fence_done_ns], r12
        inc r15d

        // Read EOP GPU timestamp if RELEASE_MEM VA was detected
        mov rdx, qword [r8 + gst.GpuSubmitEntry.gpu_eop_va]
        test rdx, rdx
        jz .pf_emit
        push r8
        mov rdi, rbx
        mov esi, dword [rbx + gst.GpuCapSession.child_pid]
        lea rcx, [rsp + 48]         // [rsp+32] before 2 pushes = rsp+48
        mov r8d, 8
        call drm_read_gpu_va_from_tracee
        pop r8
        cmp rax, 8
        jne .pf_emit
        mov rax, qword [rsp + 40]   // [rsp+32] before 1 push = rsp+40
        mov qword [r8 + gst.GpuSubmitEntry.gpu_eop_ts], rax
        mov dword [r8 + gst.GpuSubmitEntry.gpu_eop_valid], 1

    .pf_emit:
        // Capture post-submit BO snapshots on fence completion
        push r8
        mov rdi, rbx
        mov esi, dword [rbx + gst.GpuCapSession.child_pid]
        mov edx, dword [r8 + gst.GpuSubmitEntry.submit_id]
        mov ecx, 1
        call drm_emit_all_bo_snaps
        pop r8

        mov esi, dword [r8 + gst.GpuSubmitEntry.ip_type]
        shl esi, 8
        or esi, dword [r8 + gst.GpuSubmitEntry.ring]
        mov rdi, rbx
        mov rdx, r12
        mov rcx, qword [r8 + gst.GpuSubmitEntry.seq]
        mov r8d, gktr.GPU_SYNC_POLL_DONE
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync

    .pf_nx:
        pop rcx
        inc ecx
        jmp .pf_lp
    .pf_done:
        mov eax, r15d
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_emit_all_bo_snaps(rdi=session, esi=tid, edx=submit_id, ecx=is_post) -> rax=count_emitted
    // Emits KGRP_REC_BO_PRE (is_post=0) or KGRP_REC_BO_POST (is_post=1) for every active BO.
    // Reads tracee BO memory in 4 KiB slices (capped at 256 KiB per BO); emits GPU_CAP_UNAVAILABLE if not CPU-mapped.
    drm_emit_all_bo_snaps:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 4168               // [rsp+0..23]=KgrpBoDataRec, [rsp+24..31]=bo_i, [rsp+32..39]=submit_id/is_post, [rsp+40..47]=emitted, [rsp+48..4143]=page_buf(4096)
        mov rbx, rdi                // session
        mov r12d, esi               // tid
        mov dword [rsp + 32], edx   // submit_id
        mov dword [rsp + 36], ecx   // is_post
        mov qword [rsp + 40], 0     // emitted count

        cmp qword [rbx + gst.GpuCapSession.ktr_writer], 0
        je .eabs_done

        mov dword [rsp + 24], 0     // bo_i
    .eabs_bo_lp:
        mov eax, dword [rsp + 24]
        cmp eax, dword [rbx + gst.GpuCapSession.bo_cnt]
        jae .eabs_done
        imul r13, rax, gst.GpuBoEntry.SIZE
        lea r14, [rbx + gst.GpuCapSession.bos]
        add r13, r14                // r13 = GpuBoEntry*

        test dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_ACTIVE
        jz .eabs_bo_nx

        // Check if CPU-mapped and not marked unavailable
        test dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_CPU_MAPPED
        jz .eabs_unavail
        test dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_UNAVAILABLE
        jnz .eabs_unavail
        cmp qword [r13 + gst.GpuBoEntry.cpu_va], 0
        je .eabs_unavail

        // Determine readable byte length (min(size, cpu_len, 262144))
        mov r14, qword [r13 + gst.GpuBoEntry.size]
        cmp r14, qword [r13 + gst.GpuBoEntry.cpu_len]
        jbe .eabs_sz1
        mov r14, qword [r13 + gst.GpuBoEntry.cpu_len]
    .eabs_sz1:
        cmp r14, 262144
        jbe .eabs_sz2
        mov r14d, 262144
    .eabs_sz2:
        test r14, r14
        jz .eabs_unavail

        // Stream in 4096-byte slices
        xor r15d, r15d              // off = 0
    .eabs_sl_lp:
        cmp r15, r14
        jae .eabs_bo_nx
        mov rcx, r14
        sub rcx, r15
        cmp rcx, 4096
        jbe .eabs_sl_len
        mov ecx, 4096
    .eabs_sl_len:
        push rcx
        mov edi, r12d
        mov rsi, qword [r13 + gst.GpuBoEntry.cpu_va]
        add rsi, r15
        lea rdx, [rsp + 56]         // [rsp+48] + 8 pushed
        call drm_read_tracee_mem
        pop rcx
        test rax, rax
        jle .eabs_unavail

        mov edx, dword [r13 + gst.GpuBoEntry.handle]
        mov dword [rsp + rsch.KgrpBoDataRec.bo_handle], edx
        mov dword [rsp + rsch.KgrpBoDataRec.cap_status], dabi.GPU_CAP_EXACT
        mov qword [rsp + rsch.KgrpBoDataRec.bo_offset], r15
        mov dword [rsp + rsch.KgrpBoDataRec.byte_len], eax
        mov edx, dword [r13 + gst.GpuBoEntry.size]
        mov dword [rsp + rsch.KgrpBoDataRec.total_size], edx

        push rax
        mov rdi, rbx
        mov rsi, rsp
        add rsi, 8                  // &KgrpBoDataRec
        mov edx, dword [rsp + 40]   // submit_id (32+8)
        mov ecx, dword [rsp + 44]   // is_post (36+8)
        lea r8, [rsp + 56]          // page_buf (48+8)
        mov r9d, eax
        call gktr.gpu_ktr_emit_kgrp_bo_slice
        pop rax
        inc qword [rsp + 40]
        add r15, rax
        jmp .eabs_sl_lp

    .eabs_unavail:
        // Explicitly record BO as unavailable at this submit boundary
        mov edx, dword [r13 + gst.GpuBoEntry.handle]
        mov dword [rsp + rsch.KgrpBoDataRec.bo_handle], edx
        mov dword [rsp + rsch.KgrpBoDataRec.cap_status], dabi.GPU_CAP_UNAVAILABLE
        mov qword [rsp + rsch.KgrpBoDataRec.bo_offset], 0
        mov dword [rsp + rsch.KgrpBoDataRec.byte_len], 0
        mov edx, dword [r13 + gst.GpuBoEntry.size]
        mov dword [rsp + rsch.KgrpBoDataRec.total_size], edx

        mov rdi, rbx
        mov rsi, rsp
        mov edx, dword [rsp + 32]   // submit_id
        mov ecx, dword [rsp + 36]   // is_post
        xor r8d, r8d
        xor r9d, r9d
        call gktr.gpu_ktr_emit_kgrp_bo_slice

    .eabs_bo_nx:
        inc dword [rsp + 24]
        jmp .eabs_bo_lp

    .eabs_done:
        mov rax, qword [rsp + 40]
        add rsp, 4168
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_snapshot_bo_for_va(rdi=session, esi=tid, rdx=gpu_va) -> rax=1 if captured/present, 0 otherwise
    // Snapshots up to GPU_BO_SNAP_MAX bytes of the BO backing gpu_va into bo_pool (if CPU-mapped and not yet snapped).
    drm_snapshot_bo_for_va:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 24
        mov rbx, rdi
        mov r12d, esi
        mov rdi, rbx
        mov rsi, rdx
        call gst.gpu_va_lookup
        test rax, rax
        jz .sb_fail
        mov esi, dword [rax + gst.GpuVaEntry.bo_handle]
        mov rdi, rbx
        call gst.gpu_bo_find
        test rax, rax
        jz .sb_fail
        mov r13, rax                // GpuBoEntry*
        test dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jnz .sb_ok
        test dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_CPU_MAPPED
        jz .sb_fail
        test dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_UNAVAILABLE
        jnz .sb_fail
        mov r14, qword [r13 + gst.GpuBoEntry.cpu_len]
        test r14, r14
        jz .sb_fail
        cmp r14, GPU_BO_SNAP_MAX
        jbe .sb_cap_ok
        mov r14d, GPU_BO_SNAP_MAX
    .sb_cap_ok:
        // Check bo_pool space
        mov r8, qword [rbx + gst.GpuCapSession.bo_pool_ptr]
        test r8, r8
        jz .sb_fail
        mov r9, qword [rbx + gst.GpuCapSession.bo_pool_used]
        lea rax, [r9 + r14]
        cmp rax, qword [rbx + gst.GpuCapSession.bo_pool_cap]
        ja .sb_fail
        lea rdx, [r8 + r9]          // local_buf in bo_pool
        mov qword [rsp + 0], r9     // save pool offset
        mov edi, r12d
        mov rsi, qword [r13 + gst.GpuBoEntry.cpu_va]
        mov rcx, r14
        call drm_read_tracee_mem
        test rax, rax
        jle .sb_fail
        mov r9, qword [rsp + 0]
        mov dword [r13 + gst.GpuBoEntry.snap_off], r9d
        mov dword [r13 + gst.GpuBoEntry.snap_len], eax
        or dword [r13 + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        add r9, rax
        mov qword [rbx + gst.GpuCapSession.bo_pool_used], r9
    .sb_ok:
        mov eax, 1
        jmp .sb_done
    .sb_fail:
        xor eax, eax
    .sb_done:
        add rsp, 24
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // amdgpu_on_ioctl_enter(rdi=session, rsi=GpuTidState*, rdx=ioctl_req, rcx=arg_ptr, r8=enter_ns) -> rax=0
    amdgpu_on_ioctl_enter:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 240                // [rsp+0..63]=ioctl struct buf, [rsp+64..191]=chunk_ptrs[16], [rsp+192..223]=CsChunkIb/CsChunk
        mov rbx, rdi                // session
        mov r12, rsi                // tid_state
        mov r13d, edx               // ioctl_req (32-bit unsigned)
        mov r14, rcx                // remote arg_ptr
        mov r15, r8                 // enter_ns
        inc qword [rbx + gst.GpuCapSession.ioctl_total]

        // Dispatch by ioctl request number
        cmp r13d, drm.DRM_IOCTL_AMDGPU_CTX
        je .ent_ctx
        cmp r13d, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
        je .ent_gem_create
        cmp r13d, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
        je .ent_gem_mmap
        cmp r13d, drm.DRM_IOCTL_AMDGPU_GEM_VA
        je .ent_gem_va
        cmp r13d, dabi.DRM_IOCTL_AMDGPU_GEM_VA_40
        je .ent_gem_va40
        cmp r13d, drm.DRM_IOCTL_AMDGPU_CS
        je .ent_cs
        cmp r13d, drm.DRM_IOCTL_AMDGPU_WAIT_CS
        je .ent_wait_cs
        cmp r13d, drm.DRM_IOCTL_SYNCOBJ_WAIT
        je .ent_syncobj_wait
        cmp r13d, drm.DRM_IOCTL_AMDGPU_INFO
        je .ent_info
        cmp r13d, drm.DRM_IOCTL_GEM_CLOSE
        je .ent_gem_close
        jmp .ent_ok

    .ent_ctx:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuCtxIn.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuCtxIn.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 8]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .ent_ok

    .ent_gem_create:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuGemCreateIn.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuGemCreateIn.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 8]
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov rax, qword [rsp + 16]
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        mov rax, qword [rsp + 24]
        mov qword [r12 + gst.GpuTidState.saved_in3], rax
        jmp .ent_ok

    .ent_gem_mmap:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuGemMmapIn.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuGemMmapIn.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .ent_ok

    .ent_gem_va:
        mov ecx, drm.DrmAmdgpuGemVa.SIZE
        jmp .ent_gem_va_rd
    .ent_gem_va40:
        mov ecx, 40
    .ent_gem_va_rd:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        call drm_read_tracee_mem
        cmp rax, 40
        jb .ent_ok
        mov rax, qword [rsp + 0]    // handle, _pad
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 8]    // operation, flags
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov rax, qword [rsp + 16]   // va_address
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        mov rax, qword [rsp + 24]   // offset_in_bo
        mov qword [r12 + gst.GpuTidState.saved_in3], rax
        mov rax, qword [rsp + 32]   // map_size
        mov qword [r12 + gst.GpuTidState.saved_in4], rax
        jmp .ent_ok

    .ent_wait_cs:
        inc qword [rbx + gst.GpuCapSession.wait_cs_cnt]
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuWaitCsIn.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuWaitCsIn.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]    // handle (seq)
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 8]    // timeout
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov rax, qword [rsp + 16]   // ip_type, ip_instance
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        mov rax, qword [rsp + 24]   // ring, ctx_id
        mov qword [r12 + gst.GpuTidState.saved_in3], rax
        jmp .ent_ok

    .ent_syncobj_wait:
        inc qword [rbx + gst.GpuCapSession.syncobj_wait_cnt]
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmSyncobjWait.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmSyncobjWait.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]    // handles ptr
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 16]   // count_handles, flags
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        jmp .ent_ok

    .ent_info:
        inc qword [rbx + gst.GpuCapSession.info_query_cnt]
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuInfo.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuInfo.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]    // return_pointer
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        mov rax, qword [rsp + 8]    // return_size, query
        mov qword [r12 + gst.GpuTidState.saved_in1], rax
        mov rax, qword [rsp + 16]   // param0, param1
        mov qword [r12 + gst.GpuTidState.saved_in2], rax
        jmp .ent_ok

    .ent_gem_close:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmGemClose.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmGemClose.SIZE
        jne .ent_ok
        mov rax, qword [rsp + 0]
        mov qword [r12 + gst.GpuTidState.saved_in0], rax
        jmp .ent_ok

    .ent_cs:
        // Read DrmAmdgpuCsIn (24 bytes) before kernel overwrites union with seq
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, r14
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuCsIn.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuCsIn.SIZE
        jne .ent_ok

        // Allocate GpuSubmitEntry
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmAmdgpuCsIn.ctx_id]
        mov rdx, r15                // enter_ns
        call gst.gpu_submit_alloc
        test rax, rax
        jz .ent_ok
        mov qword [rsp + 224], rax  // save GpuSubmitEntry*
        mov ecx, dword [rax + gst.GpuSubmitEntry.submit_id]
        mov dword [r12 + gst.GpuTidState.pending_sub], ecx
        mov edx, dword [rsp + drm.DrmAmdgpuCsIn.bo_list_handle]
        mov dword [rax + gst.GpuSubmitEntry.bo_list_handle], edx

        // Snapshot all active BOs into KGRP_REC_BO_PRE before GPU executes this submit
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.tid]
        mov edx, ecx                // submit_id
        xor ecx, ecx                // is_post = 0
        call drm_emit_all_bo_snaps

        // Read chunks pointer array (cap at 16 chunks)
        mov ecx, dword [rsp + drm.DrmAmdgpuCsIn.num_chunks]
        test ecx, ecx
        jz .ent_ok
        cmp ecx, 16
        jbe .cs_nc_ok
        mov ecx, 16
    .cs_nc_ok:
        mov dword [rsp + 232], ecx  // num_chunks
        mov rdx, rcx
        shl rdx, 3                  // bytes = num_chunks * 8
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [rsp + drm.DrmAmdgpuCsIn.chunks]
        lea rdx, [rsp + 64]
        mov rcx, rdx                // temp
        mov ecx, dword [rsp + 232]
        shl rcx, 3
        call drm_read_tracee_mem
        test rax, rax
        jle .ent_ok

        // Iterate chunks[0..num_chunks-1]
        mov dword [rsp + 236], 0    // chunk index i
    .cs_ch_lp:
        mov eax, dword [rsp + 236]
        cmp eax, dword [rsp + 232]
        jae .ent_ok
        mov rsi, qword [rsp + 64 + rax*8]   // remote DrmAmdgpuCsChunk*
        mov edi, dword [r12 + gst.GpuTidState.tid]
        lea rdx, [rsp + 192]        // local DrmAmdgpuCsChunk (16B)
        mov ecx, drm.DrmAmdgpuCsChunk.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuCsChunk.SIZE
        jne .cs_ch_nx

        mov eax, dword [rsp + 192 + drm.DrmAmdgpuCsChunk.chunk_id]
        cmp eax, drm.AMDGPU_CHUNK_ID_IB
        je .cs_ch_ib
        cmp eax, drm.AMDGPU_CHUNK_ID_SYNCOBJ_IN
        je .cs_ch_sin
        cmp eax, drm.AMDGPU_CHUNK_ID_SYNCOBJ_OUT
        je .cs_ch_sout
        cmp eax, drm.AMDGPU_CHUNK_ID_BO_HANDLES
        je .cs_ch_bo
        jmp .cs_ch_nx

    .cs_ch_sin:
        mov rax, qword [rsp + 224]
        inc dword [rax + gst.GpuSubmitEntry.num_syncobj_in]
        jmp .cs_ch_nx
    .cs_ch_sout:
        mov rax, qword [rsp + 224]
        inc dword [rax + gst.GpuSubmitEntry.num_syncobj_out]
        jmp .cs_ch_nx
    .cs_ch_bo:
        mov rax, qword [rsp + 224]
        inc dword [rax + gst.GpuSubmitEntry.num_bo_handles]
        jmp .cs_ch_nx

    .cs_ch_ib:
        // Read DrmAmdgpuCsChunkIb (32 bytes) into [rsp+192..223]
        mov rsi, qword [rsp + 192 + drm.DrmAmdgpuCsChunk.chunk_data]
        mov edi, dword [r12 + gst.GpuTidState.tid]
        lea rdx, [rsp + 192]
        mov ecx, drm.DrmAmdgpuCsChunkIb.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuCsChunkIb.SIZE
        jne .cs_ch_nx

        // Allocate GpuIbRef
        mov rdi, rbx
        mov rax, qword [rsp + 224]
        mov esi, dword [rax + gst.GpuSubmitEntry.submit_id]
        call gst.gpu_ib_alloc
        test rax, rax
        jz .cs_ch_nx
        mov r8, rax                 // GpuIbRef*

        mov rdx, qword [rsp + 192 + drm.DrmAmdgpuCsChunkIb.va_start]
        mov qword [r8 + gst.GpuIbRef.va_start], rdx
        mov ecx, dword [rsp + 192 + drm.DrmAmdgpuCsChunkIb.ib_bytes]
        mov dword [r8 + gst.GpuIbRef.ib_bytes], ecx
        mov eax, dword [rsp + 192 + drm.DrmAmdgpuCsChunkIb.ip_type]
        mov dword [r8 + gst.GpuIbRef.ip_type], eax
        mov eax, dword [rsp + 192 + drm.DrmAmdgpuCsChunkIb.ip_instance]
        mov dword [r8 + gst.GpuIbRef.ip_instance], eax
        mov eax, dword [rsp + 192 + drm.DrmAmdgpuCsChunkIb.ring]
        mov dword [r8 + gst.GpuIbRef.ring], eax
        mov eax, dword [rsp + 192 + drm.DrmAmdgpuCsChunkIb.flags]
        mov dword [r8 + gst.GpuIbRef.ib_flags], eax

        // Record primary IB IP/ring on submit if first IB
        mov r9, qword [rsp + 224]
        cmp dword [r9 + gst.GpuSubmitEntry.num_ibs], 0
        jne .cs_ib_inc
        mov eax, dword [r8 + gst.GpuIbRef.ip_type]
        mov dword [r9 + gst.GpuSubmitEntry.ip_type], eax
        mov eax, dword [r8 + gst.GpuIbRef.ip_instance]
        mov dword [r9 + gst.GpuSubmitEntry.ip_instance], eax
        mov eax, dword [r8 + gst.GpuIbRef.ring]
        mov dword [r9 + gst.GpuSubmitEntry.ring], eax
    .cs_ib_inc:
        inc dword [r9 + gst.GpuSubmitEntry.num_ibs]

        // Capture IB dwords from tracee CPU mapping into session ib_pool
        mov r10d, dword [r8 + gst.GpuIbRef.ib_bytes]
        test r10d, r10d
        jz .cs_ib_emit
        xor r11d, r11d              // GPU_CAP_EXACT (0)
        cmp r10d, GPU_IB_CAP_MAX
        jbe .cs_ib_sz_ok
        mov r10d, GPU_IB_CAP_MAX
        mov r11d, dabi.GPU_CAP_TRUNCATED
    .cs_ib_sz_ok:
        mov rcx, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        test rcx, rcx
        jz .cs_ib_emit
        mov rdx, qword [rbx + gst.GpuCapSession.ib_pool_used]
        lea rax, [rdx + r10]
        cmp rax, qword [rbx + gst.GpuCapSession.ib_pool_cap]
        ja .cs_ib_emit

        // Read directly into ib_pool[used..]
        push r8
        push rdx                    // pool_off
        push r11                    // expected cap_status
        add rcx, rdx                // local_buf = ib_pool + used
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.tid]
        mov rdx, qword [r8 + gst.GpuIbRef.va_start]
        mov r8, r10                 // len
        call drm_read_gpu_va_from_tracee
        pop r11
        pop rdx                     // pool_off
        pop r8                      // GpuIbRef*
        test rax, rax
        jle .cs_ib_emit             // remains GPU_CAP_UNAVAILABLE!

        mov dword [r8 + gst.GpuIbRef.pool_off], edx
        mov dword [r8 + gst.GpuIbRef.pool_len], eax
        mov dword [r8 + gst.GpuIbRef.cap_status], r11d
        add rdx, rax
        mov qword [rbx + gst.GpuCapSession.ib_pool_used], rdx

        // Scan captured IB for RELEASE_MEM EOP timestamp VA
        push r8
        mov edi, dword [r8 + gst.GpuIbRef.pool_off]
        add rdi, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        mov esi, dword [r8 + gst.GpuIbRef.pool_len]
        call gst.gpu_scan_ib_for_eop_ts
        pop r8
        test rax, rax
        jz .cs_ib_snap_bo
        mov r9, qword [rsp + 224]
        mov qword [r9 + gst.GpuSubmitEntry.gpu_eop_va], rax

    .cs_ib_snap_bo:
        // Snapshot the BO backing the IB (useful for gpu bo <va> & nested IB chains)
        push r8
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.tid]
        mov rdx, qword [r8 + gst.GpuIbRef.va_start]
        call drm_snapshot_bo_for_va
        pop r8

    .cs_ib_emit:
        push r8
        mov rdi, rbx
        mov rsi, r8
        mov rdx, r15
        call gktr.gpu_ktr_emit_ib
        pop r8
        mov r9, qword [rsp + 224]
        mov edx, dword [r9 + gst.GpuSubmitEntry.submit_id]
        mov rdi, rbx
        mov rsi, r8
        call gktr.gpu_ktr_emit_kgrp_ib

    .cs_ch_nx:
        inc dword [rsp + 236]
        jmp .cs_ch_lp

    .ent_ok:
        xor eax, eax
        add rsp, 240
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // amdgpu_on_ioctl_exit(rdi=session, rsi=GpuTidState*, rdx=ret_val, rcx=exit_ns) -> rax=0
    amdgpu_on_ioctl_exit:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 464                // [rsp+0..447]=output struct read buf (up to DrmAmdgpuInfoDevice 440B)
        mov rbx, rdi                // session
        mov r12, rsi                // tid_state
        mov r13, rdx                // ret_val
        mov r14, rcx                // exit_ns
        mov r15d, dword [r12 + gst.GpuTidState.arg1]    // ioctl_req

        cmp r15d, drm.DRM_IOCTL_AMDGPU_CTX
        je .ex_ctx
        cmp r15d, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
        je .ex_gem_create
        cmp r15d, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
        je .ex_gem_mmap
        cmp r15d, drm.DRM_IOCTL_AMDGPU_GEM_VA
        je .ex_gem_va
        cmp r15d, dabi.DRM_IOCTL_AMDGPU_GEM_VA_40
        je .ex_gem_va
        cmp r15d, drm.DRM_IOCTL_AMDGPU_CS
        je .ex_cs
        cmp r15d, drm.DRM_IOCTL_AMDGPU_WAIT_CS
        je .ex_wait_cs
        cmp r15d, drm.DRM_IOCTL_SYNCOBJ_WAIT
        je .ex_syncobj_wait
        cmp r15d, drm.DRM_IOCTL_AMDGPU_INFO
        je .ex_info
        cmp r15d, drm.DRM_IOCTL_GEM_CLOSE
        je .ex_gem_close
        jmp .ex_ok

    .ex_ctx:
        test r13, r13
        js .ex_ok
        mov eax, dword [r12 + gst.GpuTidState.saved_in0]    // op
        cmp eax, drm.AMDGPU_CTX_OP_ALLOC_CTX
        je .ex_ctx_alloc
        cmp eax, drm.AMDGPU_CTX_OP_FREE_CTX
        je .ex_ctx_free
        jmp .ex_ok
    .ex_ctx_alloc:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuCtxAllocOut.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuCtxAllocOut.SIZE
        jne .ex_ok
        mov esi, dword [rsp + drm.DrmAmdgpuCtxAllocOut.ctx_id]
        mov edx, dword [r12 + gst.GpuTidState.saved_in1 + 4]    // priority
        mov rdi, rbx
        call gst.gpu_ctx_alloc
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmAmdgpuCtxAllocOut.ctx_id]
        xor edx, edx
        mov rcx, r14
        call gktr.gpu_ktr_emit_queue
        jmp .ex_ok
    .ex_ctx_free:
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in1]        // ctx_id
        call gst.gpu_ctx_free
        jmp .ex_ok

    .ex_gem_create:
        test r13, r13
        js .ex_ok
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuGemCreateOut.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuGemCreateOut.SIZE
        jne .ex_ok
        mov rdi, rbx
        mov esi, dword [rsp + drm.DrmAmdgpuGemCreateOut.handle]
        mov rdx, qword [r12 + gst.GpuTidState.saved_in0]        // bo_size
        mov rcx, qword [r12 + gst.GpuTidState.saved_in2]        // domains
        mov r8, qword [r12 + gst.GpuTidState.saved_in3]         // domain_flags
        call gst.gpu_bo_create
        test rax, rax
        jz .ex_ok
        mov rdi, rbx
        mov rsi, rax
        call gktr.gpu_ktr_emit_kgrp_bo
        jmp .ex_ok

    .ex_gem_mmap:
        test r13, r13
        js .ex_ok
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuGemMmapOut.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuGemMmapOut.SIZE
        jne .ex_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]        // handle
        mov rdx, qword [rsp + drm.DrmAmdgpuGemMmapOut.addr_ptr] // mmap_offset
        call gst.gpu_bo_set_mmap_off
        jmp .ex_ok

    .ex_gem_va:
        test r13, r13
        js .ex_ok
        mov eax, dword [r12 + gst.GpuTidState.saved_in1]        // operation
        cmp eax, drm.AMDGPU_VA_OP_MAP
        je .ex_va_map
        cmp eax, drm.AMDGPU_VA_OP_REPLACE
        je .ex_va_map
        cmp eax, drm.AMDGPU_VA_OP_UNMAP
        je .ex_va_unmap
        cmp eax, drm.AMDGPU_VA_OP_CLEAR
        je .ex_va_unmap
        jmp .ex_ok
    .ex_va_map:
        mov rdi, rbx
        mov rsi, qword [r12 + gst.GpuTidState.saved_in2]        // va_address
        mov rdx, qword [r12 + gst.GpuTidState.saved_in4]        // map_size
        mov ecx, dword [r12 + gst.GpuTidState.saved_in0]        // handle
        mov r8, qword [r12 + gst.GpuTidState.saved_in3]         // offset_in_bo
        mov r9d, dword [r12 + gst.GpuTidState.saved_in1 + 4]    // flags
        call gst.gpu_va_map
        test rax, rax
        jz .ex_ok
        mov rdi, rbx
        mov rsi, rax
        mov edx, dword [r12 + gst.GpuTidState.saved_in1]        // op
        call gktr.gpu_ktr_emit_kgrp_va
        jmp .ex_ok
    .ex_va_unmap:
        mov rdi, rbx
        mov rsi, qword [r12 + gst.GpuTidState.saved_in2]        // va_address
        mov rdx, qword [r12 + gst.GpuTidState.saved_in4]        // map_size
        call gst.gpu_va_unmap
        jmp .ex_ok

    .ex_cs:
        mov eax, dword [r12 + gst.GpuTidState.pending_sub]
        cmp eax, dword [rbx + gst.GpuCapSession.submit_cnt]
        jae .ex_ok
        imul r8, rax, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add r8, r9                  // GpuSubmitEntry*
        mov qword [r8 + gst.GpuSubmitEntry.cpu_exit_ns], r14
        test r13, r13
        jns .ex_cs_ok
        mov dword [r8 + gst.GpuSubmitEntry.cs_errno], r13d
        jmp .ex_ok
    .ex_cs_ok:
        push r8
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        lea rdx, [rsp + 8]
        mov ecx, drm.DrmAmdgpuCsOut.SIZE
        call drm_read_tracee_mem
        pop r8
        cmp rax, drm.DrmAmdgpuCsOut.SIZE
        jne .ex_ok
        mov rax, qword [rsp + drm.DrmAmdgpuCsOut.handle]
        mov qword [r8 + gst.GpuSubmitEntry.seq], rax
        mov rdi, rbx
        mov rsi, r8
        call gktr.gpu_ktr_emit_submit
        // Poll any earlier pending fences
        mov rdi, rbx
        mov rsi, r14
        call drm_trace_poll_fences
        jmp .ex_ok

    .ex_wait_cs:
        test r13, r13
        js .ex_ok
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.arg2]
        mov rdx, rsp
        mov ecx, drm.DrmAmdgpuWaitCsOut.SIZE
        call drm_read_tracee_mem
        cmp rax, drm.DrmAmdgpuWaitCsOut.SIZE
        jne .ex_ok
        // status == 0 means fence signaled!
        cmp qword [rsp + drm.DrmAmdgpuWaitCsOut.status], 0
        jne .ex_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in3 + 4]    // ctx_id
        mov edx, dword [r12 + gst.GpuTidState.saved_in2]        // ip_type
        mov ecx, dword [r12 + gst.GpuTidState.saved_in3]        // ring
        mov r8, qword [r12 + gst.GpuTidState.saved_in0]         // seq
        mov r9, r14                                             // exit_ns
        call gst.gpu_submit_mark_fence_done
        test rax, rax
        jz .ex_wc_sync
        mov r8, rax
        // Read EOP GPU timestamp if RELEASE_MEM VA was detected
        mov rdx, qword [r8 + gst.GpuSubmitEntry.gpu_eop_va]
        test rdx, rdx
        jz .ex_wc_emit
        push r8
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.tid]
        lea rcx, [rsp + 16]
        mov r8d, 8
        call drm_read_gpu_va_from_tracee
        pop r8
        cmp rax, 8
        jne .ex_wc_emit
        mov rax, qword [rsp + 8]
        mov qword [r8 + gst.GpuSubmitEntry.gpu_eop_ts], rax
        mov dword [r8 + gst.GpuSubmitEntry.gpu_eop_valid], 1
    .ex_wc_emit:
        // Capture post-submit BO snapshots after fence completion
        test r8, r8
        jz .ex_wc_sync
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.tid]
        mov edx, dword [r8 + gst.GpuSubmitEntry.submit_id]
        mov ecx, 1
        call drm_emit_all_bo_snaps
    .ex_wc_sync:
        mov esi, dword [r12 + gst.GpuTidState.saved_in2]        // ip_type
        shl esi, 8
        or esi, dword [r12 + gst.GpuTidState.saved_in3]         // ring
        mov rdi, rbx
        mov rdx, r14
        mov rcx, qword [r12 + gst.GpuTidState.saved_in0]        // seq
        mov r8d, gktr.GPU_SYNC_SIGNALED
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync
        jmp .ex_ok

    .ex_syncobj_wait:
        test r13, r13
        js .ex_ok
        mov rdi, rbx
        xor esi, esi
        mov rdx, r14
        mov rcx, qword [r12 + gst.GpuTidState.saved_in1]
        mov r8d, gktr.GPU_SYNC_SYNCOBJ
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync
        jmp .ex_ok

    .ex_info:
        test r13, r13
        js .ex_ok
        mov eax, dword [r12 + gst.GpuTidState.saved_in1 + 4]    // query
        cmp eax, drm.AMDGPU_INFO_DEV_INFO
        je .ex_info_dev
        cmp eax, drm.AMDGPU_INFO_TIMESTAMP
        je .ex_info_ts
        jmp .ex_ok
    .ex_info_dev:
        mov ecx, dword [r12 + gst.GpuTidState.saved_in1]        // return_size
        cmp ecx, 440
        jbe .ex_id_sz
        mov ecx, 440
    .ex_id_sz:
        cmp ecx, 56
        jb .ex_ok
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.saved_in0]        // return_pointer
        mov rdx, rsp
        call drm_read_tracee_mem
        cmp rax, 56
        jb .ex_ok
        mov eax, dword [rsp + drm.DrmAmdgpuInfoDevice.device_id]
        mov dword [rbx + gst.GpuCapSession.device_id], eax
        mov eax, dword [rsp + drm.DrmAmdgpuInfoDevice.family]
        mov dword [rbx + gst.GpuCapSession.family], eax
        mov eax, dword [rsp + drm.DrmAmdgpuInfoDevice.gpu_counter_freq]
        mov dword [rbx + gst.GpuCapSession.gpu_freq_khz], eax
        mov eax, dword [rsp + drm.DrmAmdgpuInfoDevice.cu_active_number]
        mov dword [rbx + gst.GpuCapSession.cu_active], eax
        mov rdi, rbx
        call gktr.gpu_ktr_emit_kgrp_device
        jmp .ex_ok
    .ex_info_ts:
        mov edi, dword [r12 + gst.GpuTidState.tid]
        mov rsi, qword [r12 + gst.GpuTidState.saved_in0]        // return_pointer
        mov rdx, rsp
        mov ecx, 8
        call drm_read_tracee_mem
        cmp rax, 8
        jne .ex_ok
        mov rdi, rbx
        mov rsi, qword [r12 + gst.GpuTidState.enter_ns]         // c0
        mov rdx, r14                                            // c1
        mov rcx, qword [rsp + 0]                                // gpu_ts
        mov r8d, dword [rbx + gst.GpuCapSession.gpu_freq_khz]
        mov r9d, dabi.GPU_CAL_METHOD_TRACEE
        call gst.gpu_cal_add_sample
        test rax, rax
        jz .ex_ok
        mov rdi, rbx
        mov rsi, rax
        call gktr.gpu_ktr_emit_clock_cal
        jmp .ex_ok

    .ex_gem_close:
        test r13, r13
        js .ex_ok
        mov rdi, rbx
        mov esi, dword [r12 + gst.GpuTidState.saved_in0]
        call gst.gpu_bo_close

    .ex_ok:
        xor eax, eax
        add rsp, 464
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Design hook stubs for msm/Adreno and dxg (populated by future vendor decoders)
    msm_on_ioctl_stub:
        xor eax, eax
        ret

    dxg_on_ioctl_stub:
        xor eax, eax
        ret

    // drm_init_amdgpu_hooks(rdi=GpuDriverHooks*)
    drm_init_amdgpu_hooks:
        mov dword [rdi + dabi.GpuDriverHooks.driver_kind], dabi.GPU_DRV_AMDGPU
        mov dword [rdi + dabi.GpuDriverHooks.vendor_id], 0x1002
        mov dword [rdi + dabi.GpuDriverHooks.default_gen], 1
        mov dword [rdi + dabi.GpuDriverHooks.flags], 1
        lea rax, [rel amdgpu_on_ioctl_enter]
        mov qword [rdi + dabi.GpuDriverHooks.on_ioctl_enter], rax
        lea rax, [rel amdgpu_on_ioctl_exit]
        mov qword [rdi + dabi.GpuDriverHooks.on_ioctl_exit], rax
        lea rax, [rel drm_trace_poll_fences]
        mov qword [rdi + dabi.GpuDriverHooks.poll_fence], rax
        lea rax, [rel drm_trace_calibrate_fd]
        mov qword [rdi + dabi.GpuDriverHooks.query_timestamp], rax
        ret

    // drm_init_msm_hooks(rdi=GpuDriverHooks*)
    drm_init_msm_hooks:
        mov dword [rdi + dabi.GpuDriverHooks.driver_kind], dabi.GPU_DRV_MSM
        mov dword [rdi + dabi.GpuDriverHooks.vendor_id], 0x5143
        mov dword [rdi + dabi.GpuDriverHooks.default_gen], 1
        mov dword [rdi + dabi.GpuDriverHooks.flags], 1
        lea rax, [rel msm.msm_on_ioctl_enter]
        mov qword [rdi + dabi.GpuDriverHooks.on_ioctl_enter], rax
        lea rax, [rel msm.msm_on_ioctl_exit]
        mov qword [rdi + dabi.GpuDriverHooks.on_ioctl_exit], rax
        mov qword [rdi + dabi.GpuDriverHooks.poll_fence], 0
        mov qword [rdi + dabi.GpuDriverHooks.query_timestamp], 0
        ret

    // drm_init_dxg_hooks(rdi=GpuDriverHooks*)
    drm_init_dxg_hooks:
        mov dword [rdi + dabi.GpuDriverHooks.driver_kind], dabi.GPU_DRV_DXG
        mov dword [rdi + dabi.GpuDriverHooks.vendor_id], 0x5143
        mov dword [rdi + dabi.GpuDriverHooks.default_gen], 1
        mov dword [rdi + dabi.GpuDriverHooks.flags], 1
        lea rax, [rel dxgcap.dxg_on_ioctl_enter]
        mov qword [rdi + dabi.GpuDriverHooks.on_ioctl_enter], rax
        lea rax, [rel dxgcap.dxg_on_ioctl_exit]
        mov qword [rdi + dabi.GpuDriverHooks.on_ioctl_exit], rax
        mov qword [rdi + dabi.GpuDriverHooks.poll_fence], 0
        mov qword [rdi + dabi.GpuDriverHooks.query_timestamp], 0
        ret

    // drm_is_kfd_path(rdi=cstr) -> rax=1 if exact "/dev/kfd", else 0
    drm_is_kfd_path:
        lea rsi, [rel s_kfd_path]
        xor ecx, ecx
    .ikfd_lp:
        movzx edx, byte [rsi + rcx]
        movzx eax, byte [rdi + rcx]
        cmp al, dl
        jne .ikfd_no
        test dl, dl
        jz .ikfd_yes
        inc ecx
        jmp .ikfd_lp
    .ikfd_yes:
        mov eax, 1
        ret
    .ikfd_no:
        xor eax, eax
        ret

    // drm_trace_spawn(rdi=session, rsi=prog, rdx=argv, rcx=envp) -> rax=child_pid or -errno
    drm_trace_spawn:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 24                 // [rsp+0]=wstatus
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14, rcx

        call psys.fork
        test rax, rax
        js .sp_ret
        jz .sp_child

        // Parent
        mov dword [rbx + gst.GpuCapSession.child_pid], eax
        // Launched by kdb under ptrace before first /dev/kfd open -> complete VM observation
        mov dword [rbx + gst.GpuCapSession.kfd_obs_complete], 1
        mov dword [rbx + gst.GpuCapSession.kfd_acq_count], 0
        mov dword [rbx + gst.GpuCapSession.kfd_acq_fail_cnt], 0
    .sp_wait:
        mov edi, dword [rbx + gst.GpuCapSession.child_pid]
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .sp_wait
        test rax, rax
        js .sp_ret

        mov eax, dword [rsp]
        and eax, 0xff
        cmp eax, 0x7f
        jne .sp_exec_fail

        mov edi, pt.PTRACE_SETOPTIONS
        mov esi, dword [rbx + gst.GpuCapSession.child_pid]
        xor edx, edx
        mov ecx, pt.PTRACE_O_TRACESYSGOOD | pt.PTRACE_O_EXITKILL | pt.PTRACE_O_TRACECLONE | pt.PTRACE_O_TRACEFORK | pt.PTRACE_O_TRACEVFORK
        call psys.ptrace
        test rax, rax
        js .sp_ret

        mov eax, dword [rbx + gst.GpuCapSession.child_pid]
        jmp .sp_ret

    .sp_child:
        xor edi, edi                // PTRACE_TRACEME (0)
        xor esi, esi
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        mov rdi, r12
        mov rsi, r13
        mov rdx, r14
        call psys.execve
        // execve failed -> exit(127)
        mov eax, 60                 // SYS_exit
        mov edi, 127
        syscall

    .sp_exec_fail:
        mov rax, -sys.ENOENT
    .sp_ret:
        add rsp, 24
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_trace_run_loop(rdi=session, rsi=max_stops) -> rax=0 or -errno
    // Drives PTRACE_SYSCALL on child until exit (or max_stops).
    drm_trace_run_loop:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 384                // [rsp+0]=wstatus, [rsp+16..231]=UserRegsX64(216B), [rsp+240..255]=iovec, [rsp+256..383]=path_buf(128B)
        mov rbx, rdi                // session
        mov r12, rsi                // max_stops (0 => 2000000)
        test r12, r12
        jnz .rl_start
        mov r12d, 2000000
    .rl_start:
        // Kick child into first syscall-stop
        mov edi, dabi.PTRACE_SYSCALL
        mov esi, dword [rbx + gst.GpuCapSession.child_pid]
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        test rax, rax
        js .rl_ret

        xor r15d, r15d              // stop counter
    .rl_wait:
        cmp r15, r12
        jae .rl_done_ok
        mov rdi, -1
        mov rsi, rsp
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        cmp rax, -sys.EINTR
        je .rl_wait
        cmp rax, -10                // -ECHILD
        je .rl_done_ok
        test rax, rax
        js .rl_ret

        mov r13d, eax               // stopped tid
        inc r15
        mov eax, dword [rsp]        // wstatus
        mov edx, eax
        and edx, 0x7f
        jz .rl_exited
        cmp edx, 0x7f
        jne .rl_signaled

        // Stopped: check signal
        mov ecx, eax
        shr ecx, 8
        and ecx, 0xff
        cmp ecx, pt.SIGTRAP | 0x80
        je .rl_syscall_stop

        // Ptrace event stop (fork/clone/vfork) -> suppress SIGTRAP
        cmp ecx, pt.SIGTRAP
        jne .rl_fwd_sig
        xor ecx, ecx
    .rl_fwd_sig:
        mov edi, dabi.PTRACE_SYSCALL
        mov esi, r13d
        xor edx, edx
        // ecx = signal to deliver (0 if suppressed)
        call psys.ptrace
        jmp .rl_wait

    .rl_exited:
        cmp r13d, dword [rbx + gst.GpuCapSession.child_pid]
        jne .rl_wait
        shr eax, 8
        and eax, 0xff
        mov dword [rbx + gst.GpuCapSession.child_exit_code], eax
        jmp .rl_done_ok

    .rl_signaled:
        cmp r13d, dword [rbx + gst.GpuCapSession.child_pid]
        jne .rl_wait
        neg edx
        mov dword [rbx + gst.GpuCapSession.child_exit_code], edx
        jmp .rl_done_ok

    .rl_syscall_stop:
        // Read tracee registers via PTRACE_GETREGSET
        lea rax, [rsp + 16]
        mov qword [rsp + 240], rax
        mov qword [rsp + 248], pt.UserRegsX64.SIZE
        mov edi, pt.PTRACE_GETREGSET
        mov esi, r13d
        mov edx, pt.NT_PRSTATUS
        lea rcx, [rsp + 240]
        call psys.ptrace
        test rax, rax
        js .rl_cont_zero

        mov rdi, rbx
        mov esi, r13d
        call drm_tid_get
        test rax, rax
        jz .rl_cont_zero
        mov r14, rax                // GpuTidState*

        cmp dword [r14 + gst.GpuTidState.in_syscall], 0
        jne .rl_sys_exit

        // ---- Syscall ENTER ----
        mov dword [r14 + gst.GpuTidState.in_syscall], 1
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_NONE
        mov rax, qword [rsp + 16 + pt.UserRegsX64.orig_rax]
        mov qword [r14 + gst.GpuTidState.syscall_nr], rax
        mov rcx, qword [rsp + 16 + pt.UserRegsX64.rdi]
        mov qword [r14 + gst.GpuTidState.arg0], rcx
        mov rcx, qword [rsp + 16 + pt.UserRegsX64.rsi]
        mov qword [r14 + gst.GpuTidState.arg1], rcx
        mov rcx, qword [rsp + 16 + pt.UserRegsX64.rdx]
        mov qword [r14 + gst.GpuTidState.arg2], rcx
        mov rcx, qword [rsp + 16 + pt.UserRegsX64.r10]
        mov qword [r14 + gst.GpuTidState.arg3], rcx
        mov rcx, qword [rsp + 16 + pt.UserRegsX64.r8]
        mov qword [r14 + gst.GpuTidState.arg4], rcx
        mov rcx, qword [rsp + 16 + pt.UserRegsX64.r9]
        mov qword [r14 + gst.GpuTidState.arg5], rcx

        cmp rax, dabi.SYS_IOCTL
        je .rl_ent_ioctl
        cmp rax, dabi.SYS_OPENAT
        je .rl_ent_openat
        cmp rax, dabi.SYS_OPEN
        je .rl_ent_open
        cmp rax, dabi.SYS_MMAP
        je .rl_ent_mmap
        cmp rax, dabi.SYS_MUNMAP
        je .rl_ent_munmap
        cmp rax, dabi.SYS_CLOSE
        je .rl_ent_close
        cmp rax, dabi.SYS_DUP
        je .rl_ent_dup
        cmp rax, dabi.SYS_DUP2
        je .rl_ent_dup
        cmp rax, dabi.SYS_DUP3
        je .rl_ent_dup
        jmp .rl_cont_zero

    .rl_ent_openat:
        mov rsi, qword [r14 + gst.GpuTidState.arg1]     // path ptr
        jmp .rl_ent_open_chk
    .rl_ent_open:
        mov rsi, qword [r14 + gst.GpuTidState.arg0]     // path ptr
    .rl_ent_open_chk:
        mov edi, r13d
        lea rdx, [rsp + 256]
        mov ecx, 127
        call drm_read_tracee_mem
        test rax, rax
        jle .rl_cont_zero
        mov byte [rsp + 256 + rax], 0
        lea rdi, [rsp + 256]
        call drm_is_render_node_path
        test rax, rax
        jnz .rl_ent_open_drm
        lea rdi, [rsp + 256]
        call drm_is_kfd_path
        test rax, rax
        jz .rl_cont_zero
        call sys_clock_monotonic_ns
        mov qword [r14 + gst.GpuTidState.enter_ns], rax
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_KFD_OPEN
        jmp .rl_cont_zero
    .rl_ent_open_drm:
        call sys_clock_monotonic_ns
        mov qword [r14 + gst.GpuTidState.enter_ns], rax
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_OPEN
        jmp .rl_cont_zero

    .rl_ent_mmap:
        mov rdi, rbx
        mov esi, dword [r14 + gst.GpuTidState.arg4]     // fd
        call drm_fd_find
        test rax, rax
        jz .rl_cont_zero
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_MMAP
        jmp .rl_cont_zero

    .rl_ent_munmap:
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_MUNMAP
        jmp .rl_cont_zero

    .rl_ent_close:
        mov rdi, rbx
        mov esi, dword [r14 + gst.GpuTidState.arg0]
        call drm_fd_find
        test rax, rax
        jz .rl_cont_zero
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_CLOSE
        jmp .rl_cont_zero

    .rl_ent_dup:
        mov rdi, rbx
        mov esi, dword [r14 + gst.GpuTidState.arg0]
        call drm_fd_find
        test rax, rax
        jz .rl_cont_zero
        mov eax, dword [rax + gst.GpuFdEntry.driver_kind]
        mov qword [r14 + gst.GpuTidState.saved_in0], rax
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_DUP
        jmp .rl_cont_zero

    .rl_ent_ioctl:
        mov rdi, rbx
        mov esi, dword [r14 + gst.GpuTidState.arg0]     // fd
        call drm_fd_find
        test rax, rax
        jz .rl_cont_zero
        cmp dword [rax + gst.GpuFdEntry.driver_kind], dabi.GPU_DRV_KFD
        je .rl_ent_kfd_ioctl
        call sys_clock_monotonic_ns
        mov qword [r14 + gst.GpuTidState.enter_ns], rax
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_IOCTL
        mov rdi, rbx
        mov rsi, r14
        mov rdx, qword [r14 + gst.GpuTidState.arg1]     // req
        mov rcx, qword [r14 + gst.GpuTidState.arg2]     // arg_ptr
        mov r8, rax                                     // enter_ns
        cmp dword [rbx + gst.GpuCapSession.driver_kind], dabi.GPU_DRV_MSM
        je .rl_ent_msm
        cmp dword [rbx + gst.GpuCapSession.driver_kind], dabi.GPU_DRV_DXG
        je .rl_ent_dxg
        call amdgpu_on_ioctl_enter
        jmp .rl_cont_zero
    .rl_ent_kfd_ioctl:
        // Track AMDKFD_IOC_ACQUIRE_VM (0x40084b15): struct { u32 drm_fd; u32 gpu_id; }
        mov eax, dword [r14 + gst.GpuTidState.arg1]
        cmp eax, AMDKFD_IOC_ACQUIRE_VM
        jne .rl_cont_zero
        mov edi, r13d
        mov rsi, qword [r14 + gst.GpuTidState.arg2]
        lea rdx, [rsp + 256]
        mov ecx, 8
        call drm_read_tracee_mem
        cmp rax, 8
        jne .rl_cont_zero
        mov eax, dword [rsp + 260]                      // gpu_id at +4
        mov qword [r14 + gst.GpuTidState.saved_in0], rax
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_KFD_ACQ_VM
        jmp .rl_cont_zero
    .rl_ent_msm:
        call msm.msm_on_ioctl_enter
        jmp .rl_cont_zero
    .rl_ent_dxg:
        call dxgcap.dxg_on_ioctl_enter
        jmp .rl_cont_zero

        // ---- Syscall EXIT ----
    .rl_sys_exit:
        mov dword [r14 + gst.GpuTidState.in_syscall], 0
        mov eax, dword [r14 + gst.GpuTidState.pending_kind]
        mov dword [r14 + gst.GpuTidState.pending_kind], PEND_NONE
        cmp eax, PEND_IOCTL
        je .rl_ex_ioctl
        cmp eax, PEND_OPEN
        je .rl_ex_open
        cmp eax, PEND_MMAP
        je .rl_ex_mmap
        cmp eax, PEND_MUNMAP
        je .rl_ex_munmap
        cmp eax, PEND_CLOSE
        je .rl_ex_close
        cmp eax, PEND_DUP
        je .rl_ex_dup
        cmp eax, PEND_KFD_OPEN
        je .rl_ex_kfd_open
        cmp eax, PEND_KFD_ACQ_VM
        je .rl_ex_kfd_acq_vm
        jmp .rl_cont_zero

    .rl_ex_kfd_open:
        mov rsi, qword [rsp + 16 + pt.UserRegsX64.rax]  // returned fd
        test rsi, rsi
        js .rl_cont_zero
        mov rdi, rbx
        mov edx, -1
        mov ecx, dabi.GPU_DRV_KFD
        mov r8, qword [r14 + gst.GpuTidState.enter_ns]
        call drm_fd_add
        jmp .rl_cont_zero

    .rl_ex_kfd_acq_vm:
        mov rdi, rbx
        mov esi, dword [r14 + gst.GpuTidState.saved_in0] // gpu_id
        mov rdx, qword [rsp + 16 + pt.UserRegsX64.rax]   // ioctl return value
        call gst.gpu_kfd_record_acquire_vm
        jmp .rl_cont_zero

    .rl_ex_open:
        mov rdx, qword [rsp + 16 + pt.UserRegsX64.rax]  // returned fd
        test rdx, rdx
        js .rl_cont_zero
        // Try pidfd_open + pidfd_getfd so tracer can poll WAIT_CS(timeout=0) & query AMDGPU_INFO_TIMESTAMP
        push rdx
        mov edi, dword [rbx + gst.GpuCapSession.child_pid]
        xor esi, esi
        call sys_pidfd_open
        mov r8d, -1                 // default tracer_fd = -1
        test rax, rax
        js .rl_ex_open_add
        push rax                    // save pidfd
        mov edi, eax
        mov rsi, qword [rsp + 8]    // tracee_fd
        xor edx, edx
        call sys_pidfd_getfd
        mov r8d, eax                // tracer_fd (or -errno)
        pop rdi                     // pidfd
        push r8
        call sys_close_raw
        pop r8
    .rl_ex_open_add:
        pop rsi                     // tracee_fd
        mov rdi, rbx
        mov edx, r8d                // tracer_fd
        mov ecx, dabi.GPU_DRV_AMDGPU
        mov r8, qword [r14 + gst.GpuTidState.enter_ns]
        call drm_fd_add
        test rax, rax
        jz .rl_cont_zero
        mov esi, dword [rax + gst.GpuFdEntry.tracer_fd]
        test esi, esi
        js .rl_cont_zero
        mov rdi, rbx
        call drm_trace_calibrate_fd
        jmp .rl_cont_zero

    .rl_ex_mmap:
        mov rdx, qword [rsp + 16 + pt.UserRegsX64.rax]  // returned cpu_va
        cmp rdx, -4096
        jae .rl_cont_zero
        mov rdi, rbx
        mov rsi, qword [r14 + gst.GpuTidState.arg5]     // mmap_offset
        mov rcx, qword [r14 + gst.GpuTidState.arg1]     // len
        call gst.gpu_bo_bind_cpu_map
        jmp .rl_cont_zero

    .rl_ex_munmap:
        mov rdx, qword [rsp + 16 + pt.UserRegsX64.rax]
        test rdx, rdx
        js .rl_cont_zero
        mov rdi, rbx
        mov rsi, qword [r14 + gst.GpuTidState.arg0]     // cpu_va
        call gst.gpu_bo_unbind_cpu_map
        jmp .rl_cont_zero

    .rl_ex_close:
        mov rdi, rbx
        mov esi, dword [r14 + gst.GpuTidState.arg0]
        call drm_fd_find
        test rax, rax
        jz .rl_cont_zero
        mov dword [rax + gst.GpuFdEntry.active], 0
        mov edi, dword [rax + gst.GpuFdEntry.tracer_fd]
        mov dword [rax + gst.GpuFdEntry.tracer_fd], -1
        test edi, edi
        js .rl_cont_zero
        call sys_close_raw
        jmp .rl_cont_zero

    .rl_ex_dup:
        mov rsi, qword [rsp + 16 + pt.UserRegsX64.rax]  // new fd
        test rsi, rsi
        js .rl_cont_zero
        mov rdi, rbx
        mov edx, -1
        mov ecx, dword [r14 + gst.GpuTidState.saved_in0]
        xor r8d, r8d
        call drm_fd_add
        jmp .rl_cont_zero

    .rl_ex_ioctl:
        call sys_clock_monotonic_ns
        mov rcx, rax                                    // exit_ns
        mov rdi, rbx
        mov rsi, r14
        mov rdx, qword [rsp + 16 + pt.UserRegsX64.rax]  // ret_val
        cmp dword [rbx + gst.GpuCapSession.driver_kind], dabi.GPU_DRV_MSM
        je .rl_ex_msm
        cmp dword [rbx + gst.GpuCapSession.driver_kind], dabi.GPU_DRV_DXG
        je .rl_ex_dxg
        call amdgpu_on_ioctl_exit
        jmp .rl_cont_zero
    .rl_ex_msm:
        call msm.msm_on_ioctl_exit
        jmp .rl_cont_zero
    .rl_ex_dxg:
        call dxgcap.dxg_on_ioctl_exit

    .rl_cont_zero:
        mov edi, dabi.PTRACE_SYSCALL
        mov esi, r13d
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        jmp .rl_wait

    .rl_done_ok:
        // Final fence poll + close any remaining duplicated tracer fds
        call sys_clock_monotonic_ns
        mov rdi, rbx
        mov rsi, rax
        call drm_trace_poll_fences

        // Close any open tracer_fds
        mov ecx, dword [rbx + gst.GpuCapSession.fd_cnt]
        test ecx, ecx
        jz .rl_mark_unobs
        lea r14, [rbx + gst.GpuCapSession.fds]
    .rl_cl_lp:
        mov edi, dword [r14 + gst.GpuFdEntry.tracer_fd]
        test edi, edi
        js .rl_cl_nx
        push rcx
        call sys_close_raw
        pop rcx
        mov dword [r14 + gst.GpuFdEntry.tracer_fd], -1
    .rl_cl_nx:
        add r14, gst.GpuFdEntry.SIZE
        dec ecx
        jnz .rl_cl_lp

    .rl_mark_unobs:
        // Mark any still-pending submits as GPU_FENCE_UNOBSERVED
        mov ecx, dword [rbx + gst.GpuCapSession.submit_cnt]
        test ecx, ecx
        jz .rl_ret_zero
        lea r14, [rbx + gst.GpuCapSession.submits]
    .rl_mu_lp:
        cmp dword [r14 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_PENDING
        jne .rl_mu_nx
        mov dword [r14 + gst.GpuSubmitEntry.fence_status], dabi.GPU_FENCE_UNOBSERVED
    .rl_mu_nx:
        add r14, gst.GpuSubmitEntry.SIZE
        dec ecx
        jnz .rl_mu_lp

    .rl_ret_zero:
        xor eax, eax
    .rl_ret:
        add rsp, 384
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // drm_trace_replay_transcript(rdi=session, rsi=buf_ptr, rdx=buf_len) -> rax=0 or -1
    // Offline replay of a recorded KGPU v1 ioctl transcript through the exact same state & KTR pipeline.
    drm_trace_replay_transcript:
        push rbx
        push r12
        push r13
        push r14
        push r15
        // [rsp+0]       = next_cursor
        // [rsp+8]       = payload_ptr
        // [rsp+16]      = rec_ptr
        // [rsp+24..87]  = GpuOfflineMemCtx (64B)
        // [rsp+88..215] = GpuTidState (128B)
        sub rsp, 216
        mov rbx, rdi                // session
        mov r12, rsi                // buf_ptr
        mov r13, rdx                // buf_len

        cmp r13, dabi.GpuTranscriptHdr.SIZE
        jb .rp_fail
        cmp dword [r12 + dabi.GpuTranscriptHdr.magic], dabi.GPU_TRANSCRIPT_MAGIC
        jne .rp_fail
        cmp dword [r12 + dabi.GpuTranscriptHdr.version], dabi.GPU_TRANSCRIPT_VER
        jne .rp_fail
        mov eax, dword [r12 + dabi.GpuTranscriptHdr.driver_kind]
        mov dword [rbx + gst.GpuCapSession.driver_kind], eax
        cmp eax, dabi.GPU_DRV_MSM
        je .rp_set_qcom
        cmp eax, dabi.GPU_DRV_DXG
        je .rp_set_qcom
        mov dword [rbx + gst.GpuCapSession.vendor_id], 0x1002
        mov dword [rbx + gst.GpuCapSession.gen_mask], 1
        jmp .rp_drv_ok
    .rp_set_qcom:
        mov dword [rbx + gst.GpuCapSession.vendor_id], 0x5143
        mov dword [rbx + gst.GpuCapSession.gen_mask], 1
    .rp_drv_ok:
        mov r14d, dword [r12 + dabi.GpuTranscriptHdr.rec_count]
        mov r15d, dabi.GpuTranscriptHdr.SIZE    // cursor

    .rp_lp:
        test r14d, r14d
        jz .rp_ok
        lea rax, [r15 + dabi.GpuTranscriptRec.SIZE]
        cmp rax, r13
        ja .rp_fail
        lea r8, [r12 + r15]         // GpuTranscriptRec*
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        lea r9, [rax + rcx]
        cmp r9, r13
        ja .rp_fail
        mov qword [rsp + 0], r9     // next_cursor
        lea r10, [r12 + rax]        // payload_ptr
        mov qword [rsp + 8], r10
        mov qword [rsp + 16], r8    // rec_ptr

        mov eax, dword [r8 + dabi.GpuTranscriptRec.rec_type]
        cmp eax, dabi.TREC_RAW_IOCTL
        je .rp_raw_ioctl
        inc qword [rbx + gst.GpuCapSession.ioctl_total]
        cmp eax, dabi.TREC_OPEN
        je .rp_open
        cmp eax, dabi.TREC_CTX
        je .rp_ctx
        cmp eax, dabi.TREC_GEM_CREATE
        je .rp_gem_create
        cmp eax, dabi.TREC_GEM_MMAP
        je .rp_gem_mmap
        cmp eax, dabi.TREC_MMAP
        je .rp_mmap
        cmp eax, dabi.TREC_GEM_VA
        je .rp_gem_va
        cmp eax, dabi.TREC_BO_DATA
        je .rp_bo_data
        cmp eax, dabi.TREC_CS_SUBMIT
        je .rp_cs
        cmp eax, dabi.TREC_WAIT_CS
        je .rp_wait_cs
        cmp eax, dabi.TREC_INFO_DEV
        je .rp_info_dev
        cmp eax, dabi.TREC_INFO_TS
        je .rp_info_ts
        cmp eax, dabi.TREC_GEM_CLOSE
        je .rp_gem_close
        cmp eax, dabi.TREC_SYNCOBJ_WAIT
        je .rp_syncobj
        jmp .rp_next

    .rp_raw_ioctl:
        // Validate enter_len + exit_len <= payload_len
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        mov r9, qword [r8 + dabi.GpuTranscriptRec.arg2]     // enter_len
        mov r10, qword [r8 + dabi.GpuTranscriptRec.arg3]    // exit_len
        cmp r9, rcx
        ja .rp_next
        mov rax, rcx
        sub rax, r9
        cmp r10, rax
        ja .rp_next

        // Populate GpuOfflineMemCtx at [rsp+24..87]
        mov rax, qword [r8 + dabi.GpuTranscriptRec.arg4]    // arg_va
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.arg_va], rax
        mov r11, qword [rsp + 8]                            // payload_ptr
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.enter_ptr], r11
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.enter_len], r9
        lea rax, [r11 + r9]
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.exit_ptr], rax
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.exit_len], r10
        add rax, r10
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.aux_ptr], rax
        sub rcx, r9
        sub rcx, r10
        mov qword [rsp + 24 + dabi.GpuOfflineMemCtx.aux_len], rcx
        mov dword [rsp + 24 + dabi.GpuOfflineMemCtx.is_exit], 0

        // Zero GpuTidState at [rsp+88..215] (16 qwords) and populate offline fields
        xor eax, eax
        mov ecx, 16
    .rp_z_tid:
        mov qword [rsp + 88 + rcx*8 - 8], rax
        dec ecx
        jnz .rp_z_tid
        mov rax, qword [r8 + dabi.GpuTranscriptRec.arg0]    // ioctl_req
        mov qword [rsp + 88 + gst.GpuTidState.arg1], rax
        mov rax, qword [r8 + dabi.GpuTranscriptRec.arg4]    // arg_va
        mov qword [rsp + 88 + gst.GpuTidState.arg2], rax
        lea rax, [rsp + 24]
        mov qword [rsp + 88 + gst.GpuTidState.arg4], rax    // &GpuOfflineMemCtx
        mov rax, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        mov qword [rsp + 88 + gst.GpuTidState.enter_ns], rax

        // Dispatch enter/exit to vendor decoder by session.driver_kind
        cmp dword [rbx + gst.GpuCapSession.driver_kind], dabi.GPU_DRV_MSM
        je .rp_raw_msm
        cmp dword [rbx + gst.GpuCapSession.driver_kind], dabi.GPU_DRV_DXG
        je .rp_raw_dxg
        jmp .rp_next

    .rp_raw_msm:
        mov rdi, rbx
        lea rsi, [rsp + 88]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg0]    // req
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg4]    // arg_va
        mov r8, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        call msm.msm_on_ioctl_enter
        mov dword [rsp + 24 + dabi.GpuOfflineMemCtx.is_exit], 1
        mov r8, qword [rsp + 16]
        mov rdi, rbx
        lea rsi, [rsp + 88]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg1]    // ret_val
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        call msm.msm_on_ioctl_exit
        jmp .rp_next

    .rp_raw_dxg:
        mov rdi, rbx
        lea rsi, [rsp + 88]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg0]    // req
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg4]    // arg_va
        mov r8, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        call dxgcap.dxg_on_ioctl_enter
        mov dword [rsp + 24 + dabi.GpuOfflineMemCtx.is_exit], 1
        mov r8, qword [rsp + 16]
        mov rdi, rbx
        lea rsi, [rsp + 88]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg1]    // ret_val
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        call dxgcap.dxg_on_ioctl_exit
        jmp .rp_next

    .rp_open:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]
        mov edx, -1
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.arg1]
        mov r8, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        call drm_fd_add
        jmp .rp_next

    .rp_ctx:
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg0]
        cmp eax, drm.AMDGPU_CTX_OP_FREE_CTX
        je .rp_ctx_free
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg1]
        mov edx, dword [r8 + dabi.GpuTranscriptRec.arg2]
        call gst.gpu_ctx_alloc
        mov r8, qword [rsp + 16]
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg1]
        xor edx, edx
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        call gktr.gpu_ktr_emit_queue
        jmp .rp_next
    .rp_ctx_free:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg1]
        call gst.gpu_ctx_free
        jmp .rp_next

    .rp_gem_create:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg1]
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg2]
        mov r8, qword [r8 + dabi.GpuTranscriptRec.arg3]
        call gst.gpu_bo_create
        jmp .rp_next

    .rp_gem_mmap:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg1]
        call gst.gpu_bo_set_mmap_off
        jmp .rp_next

    .rp_mmap:
        mov rdi, rbx
        mov rsi, qword [r8 + dabi.GpuTranscriptRec.arg0]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg1]
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg2]
        call gst.gpu_bo_bind_cpu_map
        jmp .rp_next

    .rp_gem_va:
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg1]
        cmp eax, drm.AMDGPU_VA_OP_UNMAP
        je .rp_va_unmap
        mov rdi, rbx
        mov rsi, qword [r8 + dabi.GpuTranscriptRec.arg2]    // gpu_va
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg3]    // size
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.arg0]    // handle
        mov r9d, dword [r8 + dabi.GpuTranscriptRec.arg5]    // flags
        mov r8, qword [r8 + dabi.GpuTranscriptRec.arg4]     // bo_off
        call gst.gpu_va_map
        jmp .rp_next
    .rp_va_unmap:
        mov rdi, rbx
        mov rsi, qword [r8 + dabi.GpuTranscriptRec.arg2]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.arg3]
        call gst.gpu_va_unmap
        jmp .rp_next

    .rp_bo_data:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]    // handle
        call gst.gpu_bo_find
        test rax, rax
        jz .rp_next
        mov r8, qword [rsp + 16]                            // rec_ptr
        // If BO already has a snapshot and arg1 (bo_offset) + payload_len fits, patch in-place (e.g. GPU EOP TS writeback)
        test dword [rax + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .rp_bo_append
        mov r9, qword [r8 + dabi.GpuTranscriptRec.arg1]     // bo_offset
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        lea rdx, [r9 + rcx]
        mov r10d, dword [rax + gst.GpuBoEntry.snap_len]
        cmp rdx, r10
        ja .rp_bo_append
        mov edx, dword [rax + gst.GpuBoEntry.snap_off]
        add rdx, qword [rbx + gst.GpuCapSession.bo_pool_ptr]
        add rdx, r9
        mov rsi, qword [rsp + 8]                            // payload_ptr
        xor r10d, r10d
    .rp_bo_patch_lp:
        cmp r10, rcx
        jae .rp_next
        mov r11b, byte [rsi + r10]
        mov byte [rdx + r10], r11b
        inc r10
        jmp .rp_bo_patch_lp
    .rp_bo_append:
        push rax
        mov r8, qword [rsp + 24]                            // rec_ptr
        mov rdi, rbx
        mov rsi, qword [rsp + 16]                           // payload_ptr
        mov edx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        call gst.gpu_pool_append_bo
        pop r9                                              // GpuBoEntry*
        test rax, rax
        js .rp_next
        mov r8, qword [rsp + 16]
        mov dword [r9 + gst.GpuBoEntry.snap_off], eax
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        mov dword [r9 + gst.GpuBoEntry.snap_len], ecx
        or dword [r9 + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jmp .rp_next

    .rp_cs:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]    // ctx_id
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        call gst.gpu_submit_alloc
        test rax, rax
        jz .rp_next
        mov r9, rax                                         // GpuSubmitEntry*
        mov r8, qword [rsp + 16]
        mov rax, qword [r8 + dabi.GpuTranscriptRec.arg1]    // seq
        mov qword [r9 + gst.GpuSubmitEntry.seq], rax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg2]    // ip_type
        mov dword [r9 + gst.GpuSubmitEntry.ip_type], eax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg3]    // ring
        mov dword [r9 + gst.GpuSubmitEntry.ring], eax
        mov rax, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        mov qword [r9 + gst.GpuSubmitEntry.cpu_exit_ns], rax
        mov dword [r9 + gst.GpuSubmitEntry.num_ibs], 1

        push r9
        mov rdi, rbx
        mov esi, dword [r9 + gst.GpuSubmitEntry.submit_id]
        call gst.gpu_ib_alloc
        pop r9
        test rax, rax
        jz .rp_cs_emit
        mov r10, rax                                        // GpuIbRef*
        mov r8, qword [rsp + 16]
        mov rax, qword [r8 + dabi.GpuTranscriptRec.arg4]    // ib_va
        mov qword [r10 + gst.GpuIbRef.va_start], rax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg5]    // ib_bytes
        mov dword [r10 + gst.GpuIbRef.ib_bytes], eax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg2]
        mov dword [r10 + gst.GpuIbRef.ip_type], eax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg3]
        mov dword [r10 + gst.GpuIbRef.ring], eax

        mov edx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        test edx, edx
        jz .rp_cs_ib_emit
        push r9
        push r10
        mov rdi, rbx
        mov rsi, qword [rsp + 24]                           // payload_ptr
        call gst.gpu_pool_append_ib
        pop r10
        pop r9
        test rax, rax
        js .rp_cs_ib_emit
        mov r8, qword [rsp + 16]
        mov dword [r10 + gst.GpuIbRef.pool_off], eax
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.payload_len]
        mov dword [r10 + gst.GpuIbRef.pool_len], ecx
        mov dword [r10 + gst.GpuIbRef.cap_status], dabi.GPU_CAP_EXACT

        // Scan IB for EOP timestamp VA
        push r9
        push r10
        mov edi, dword [r10 + gst.GpuIbRef.pool_off]
        add rdi, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        mov esi, dword [r10 + gst.GpuIbRef.pool_len]
        call gst.gpu_scan_ib_for_eop_ts
        pop r10
        pop r9
        test rax, rax
        jz .rp_cs_ib_emit
        mov qword [r9 + gst.GpuSubmitEntry.gpu_eop_va], rax

    .rp_cs_ib_emit:
        push r9
        mov r8, qword [rsp + 24]
        mov rdi, rbx
        mov rsi, r10
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        call gktr.gpu_ktr_emit_ib
        pop r9
    .rp_cs_emit:
        mov rdi, rbx
        mov rsi, r9
        call gktr.gpu_ktr_emit_submit
        jmp .rp_next

    .rp_wait_cs:
        inc qword [rbx + gst.GpuCapSession.wait_cs_cnt]
        cmp qword [r8 + dabi.GpuTranscriptRec.arg4], 0      // status == 0 => done
        jne .rp_next
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]    // ctx_id
        mov edx, dword [r8 + dabi.GpuTranscriptRec.arg2]    // ip_type
        mov ecx, dword [r8 + dabi.GpuTranscriptRec.arg3]    // ring
        mov r9, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        mov r8, qword [r8 + dabi.GpuTranscriptRec.arg1]     // seq
        call gst.gpu_submit_mark_fence_done
        test rax, rax
        jz .rp_wc_emit
        // If payload has 8-byte EOP timestamp, attach it
        mov r8, qword [rsp + 16]
        cmp dword [r8 + dabi.GpuTranscriptRec.payload_len], 8
        jb .rp_wc_emit
        mov r10, qword [rsp + 8]
        mov rcx, qword [r10]
        mov qword [rax + gst.GpuSubmitEntry.gpu_eop_ts], rcx
        mov dword [rax + gst.GpuSubmitEntry.gpu_eop_valid], 1
    .rp_wc_emit:
        mov r8, qword [rsp + 16]
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg2]
        shl esi, 8
        or esi, dword [r8 + dabi.GpuTranscriptRec.arg3]
        mov rdi, rbx
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg1]
        mov r8d, gktr.GPU_SYNC_SIGNALED
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync
        jmp .rp_next

    .rp_info_dev:
        inc qword [rbx + gst.GpuCapSession.info_query_cnt]
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg0]
        mov dword [rbx + gst.GpuCapSession.device_id], eax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg1]
        mov dword [rbx + gst.GpuCapSession.family], eax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg2]
        mov dword [rbx + gst.GpuCapSession.gpu_freq_khz], eax
        mov eax, dword [r8 + dabi.GpuTranscriptRec.arg3]
        mov dword [rbx + gst.GpuCapSession.cu_active], eax
        jmp .rp_next

    .rp_info_ts:
        inc qword [rbx + gst.GpuCapSession.info_query_cnt]
        mov rdi, rbx
        mov rsi, qword [r8 + dabi.GpuTranscriptRec.enter_ns]
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg0]
        mov r8d, dword [rbx + gst.GpuCapSession.gpu_freq_khz]
        mov r9d, dabi.GPU_CAL_METHOD_INFO_TS
        call gst.gpu_cal_add_sample
        test rax, rax
        jz .rp_next
        mov rdi, rbx
        mov rsi, rax
        call gktr.gpu_ktr_emit_clock_cal
        jmp .rp_next

    .rp_gem_close:
        mov rdi, rbx
        mov esi, dword [r8 + dabi.GpuTranscriptRec.arg0]
        call gst.gpu_bo_close
        jmp .rp_next

    .rp_syncobj:
        inc qword [rbx + gst.GpuCapSession.syncobj_wait_cnt]
        mov rdi, rbx
        xor esi, esi
        mov rdx, qword [r8 + dabi.GpuTranscriptRec.exit_ns]
        mov rcx, qword [r8 + dabi.GpuTranscriptRec.arg0]
        mov r8d, gktr.GPU_SYNC_SYNCOBJ
        mov r9d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        call gktr.gpu_ktr_emit_sync

    .rp_next:
        mov r15, qword [rsp + 0]
        dec r14d
        jmp .rp_lp

    .rp_ok:
        mov rdi, rbx
        call gst.gpu_cal_fit
        xor eax, eax
        jmp .rp_done
    .rp_fail:
        mov rax, -1
    .rp_done:
        add rsp, 216
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
