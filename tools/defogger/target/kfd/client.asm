// tools/defogger/target/kfd/client.asm — AMDKFD 1.23 Debugger Session & Wave Control Client
// Pure Kyogre x86-64 assembly, zero libc, zero heap allocation, contract-verified.
// Implements gpu-live.md §6.B steps 7 and 9:
//   - GET_VERSION, DBG_TRAP ENABLE/DISABLE with notification pipe, mandatory cleanup
//   - GET_DEVICE_SNAPSHOT, GET_QUEUE_SNAPSHOT, SUSPEND_QUEUES, RESUME_QUEUES
//   - SET_WAVE_LAUNCH_MODE, SET_WAVE_LAUNCH_OVERRIDE, SEND_RUNTIME_EVENT
//   - QUERY_DEBUG_EVENT, QUERY_EXCEPTION_INFO, bounded poll on notification pipe
//   - Tracee memory read (process_vm_readv with PTRACE_PEEKDATA fallback for GEM/KFD mappings)
//   - CWSR header + control stack + HWREG/SGPR wave state extraction

import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/sys.asm" as ksys
import "defogger/target/kfd/cwsr.asm" as cwsr
import "defogger/target/kfd/hazard.asm" as haz

if_arch x86
    bits 64
end

KFD_MAX_DEVICES = 8
KFD_MAX_QUEUES  = 16
KFD_MAX_WAVES   = 64
KFD_ALL_QUEUES  = 0xFFFFFFFF

struct KfdSession
    kfd_fd:      i32                                    // +0   /dev/kfd fd (-1 if closed)
    pipe_r:      i32                                    // +4   notification pipe read end (-1)
    pipe_w:      i32                                    // +8   notification pipe write end (-1)
    pid:         u32                                    // +12  attached tracee pid
    attached:    u32                                    // +16  1 if DBG_TRAP_ENABLE active
    kfd_major:   u32                                    // +20  KFD major version
    kfd_minor:   u32                                    // +24  KFD minor version
    suspended:   u32                                    // +28  1 if queues currently suspended
    launch_mode: u32                                    // +32  current wave launch mode
    last_errno:  i32                                    // +36  last negative -errno (0 if ok)
    rinfo:       kabi.KfdRuntimeInfo                    // +40  16 bytes
    dev_count:   u32                                    // +56
    queue_count: u32                                    // +60
    wave_count:  u32                                    // +64
    susp_count:  u32                                    // +68
    susp_ids:    u32[KFD_MAX_QUEUES]                    // +72  64 bytes
    devices:     kabi.KfdDbgDeviceInfoEntry[KFD_MAX_DEVICES]  // +136 1024 bytes
    queues:      kabi.KfdQueueSnapshotEntry[KFD_MAX_QUEUES]   // +1160 1024 bytes
    waves:       kabi.KfdWaveInfo[KFD_MAX_WAVES]              // +2184 8192 bytes
    ops:         u64                                    // +10376 KfdOpsVtable* (NULL => default Linux syscalls)
    shader_base: u64                                    // +10384 runtime GPU VA of mapped shader (0 if unmapped)
    shader_size: u32                                    // +10392 shader code size in bytes (from .defogger)
    shader_id:   u32                                    // +10396 shader id in .defogger DFG_TBL_SHADERS
    shader_mapped: u32                                  // +10400 1 if shader_base/shader_id active
    _pad_sh:     u32                                    // +10404
    kernel_ver:  haz.KfdKernelVer                       // +10408 16 bytes parsed uname release
    last_hazard: u64                                    // +10424 KfdHazardRule* of most recent refusal
    unsafe_override: u32                                // +10432 one-shot interactive override flag
    kfd_obs_pid:     u32                                // +10436 PID for which VM observation is active
    kfd_obs_complete: u32                               // +10440 1 iff traced since before first /dev/kfd open
    kfd_acq_count:   u32                                // +10444 distinct gpu_ids with observed ACQUIRE_VM == 0
    kfd_acq_fail_cnt: u32                               // +10448 count of observed failed ACQUIRE_VM ioctls
    _pad_obs:        u32                                // +10452
    kfd_acq_gpu_ids: u32[KFD_MAX_DEVICES]               // +10456 32 bytes
end
assert KfdSession.rinfo == 40
assert KfdSession.devices == 136
assert KfdSession.queues == 1160
assert KfdSession.waves == 2184
assert KfdSession.ops == 10376
assert KfdSession.shader_base == 10384
assert KfdSession.kernel_ver == 10408
assert KfdSession.last_hazard == 10424
assert KfdSession.unsafe_override == 10432
assert KfdSession.kfd_obs_pid == 10436
assert KfdSession.kfd_obs_complete == 10440
assert KfdSession.kfd_acq_gpu_ids == 10456
assert KfdSession.SIZE == 10488

if_arch x86_64
    contract kfd_set_ops
        inputs    rdi, rsi
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract kfd_set_shader_map
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract kfd_set_kernel_ver
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
        stack_max 16
        stack_net 0
    end

    contract kfd_probe_kernel_ver
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 432
        stack_net 0
    end

    contract kfd_begin_vm_observation
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_record_acquire_vm
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_sync_vm_evidence
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  rax, r10, r11, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_check_kill_hazard
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8
        stack_net 0
    end

    contract kfd_check_suspend_hazard
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end

    contract kfd_session_init
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rsi, rdi, r8, flags
        stack_max 24
        stack_net 0
    end

    contract kfd_attach
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 624
        stack_net 0
    end

    contract kfd_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 272
        stack_net 0
    end

    contract kfd_refresh_devices
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end

    contract kfd_refresh_queues
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end

    contract kfd_suspend_queues
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end

    contract kfd_resume_queues
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 208
        stack_net 0
    end

    contract kfd_set_wave_launch_mode
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end

    contract kfd_set_wave_launch_override
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end

    contract kfd_send_runtime_event
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end

    contract kfd_query_debug_event
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end

    contract kfd_query_exception_info
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end

    contract kfd_poll_notify
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end

    contract kfd_read_tracee_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end

    contract kfd_read_waves
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9216
        stack_net 0
    end
end

region rodata, align=8
s_dev_kfd:      byte "/dev/kfd", 0
end

region text, align=16
if_arch x86_64

    // kfd_set_ops(sess=rdi, ops=rsi)
    kfd_set_ops:
        mov qword [rdi + KfdSession.ops], rsi
        ret

    // kfd_set_shader_map(sess=rdi, base_va=rsi, code_size=rdx, shader_id=rcx)
    kfd_set_shader_map:
        mov qword [rdi + KfdSession.shader_base], rsi
        mov dword [rdi + KfdSession.shader_size], edx
        mov dword [rdi + KfdSession.shader_id], ecx
        mov dword [rdi + KfdSession.shader_mapped], 1
        ret

    // kfd_set_kernel_ver(sess=rdi, release_cstr=rsi) -> rax = 1 if valid else 0
    kfd_set_kernel_ver:
        frame align 16
            lea rax, [rdi + KfdSession.kernel_ver]
            mov rdi, rsi
            mov rsi, rax
            call haz.kfd_parse_uname_release
        end
        ret

    // kfd_probe_kernel_ver(sess=rdi) -> rax = 1 if valid else 0
    // Calls uname(2) and parses utsname.release (at byte offset 130 = 2 * 65 on Linux x86-64).
    kfd_probe_kernel_ver:
        frame save rbx, locals(uts: u8[390]), align 16
            mov rbx, rdi
            lea rdi, [rsp + frame.uts]
            call ksys.kfd_uname
            test rax, rax
            js .fail
            lea rdi, [rsp + frame.uts + 130]
            lea rsi, [rbx + KfdSession.kernel_ver]
            call haz.kfd_parse_uname_release
            jmp .done
        .fail:
            xor eax, eax
        .done:
        end
        ret

    // kfd_begin_vm_observation(sess=rdi, pid=rsi)
    // Marks that kdb has traced pid under ptrace since before its first /dev/kfd open.
    kfd_begin_vm_observation:
        mov dword [rdi + KfdSession.kfd_obs_pid], esi
        mov dword [rdi + KfdSession.kfd_obs_complete], 1
        mov dword [rdi + KfdSession.kfd_acq_count], 0
        mov dword [rdi + KfdSession.kfd_acq_fail_cnt], 0
        xor eax, eax
        mov qword [rdi + KfdSession.kfd_acq_gpu_ids + 0], rax
        mov qword [rdi + KfdSession.kfd_acq_gpu_ids + 8], rax
        mov qword [rdi + KfdSession.kfd_acq_gpu_ids + 16], rax
        mov qword [rdi + KfdSession.kfd_acq_gpu_ids + 24], rax
        ret

    // kfd_record_acquire_vm(sess=rdi, gpu_id=rsi, ret_val=rdx) -> rax = 1 if recorded ok, 0 if failed/ignored
    // Records positive ptrace syscall-exit evidence of AMDKFD_IOC_ACQUIRE_VM (ret == 0) per gpu_id.
    kfd_record_acquire_vm:
        test rdx, rdx
        jnz .acq_fail
        test esi, esi
        jz .acq_zero
        mov ecx, dword [rdi + KfdSession.kfd_acq_count]
        xor r8d, r8d
    .acq_dup:
        cmp r8d, ecx
        jae .acq_add
        cmp dword [rdi + KfdSession.kfd_acq_gpu_ids + r8 * 4], esi
        je .acq_ok
        inc r8d
        jmp .acq_dup
    .acq_add:
        cmp ecx, KFD_MAX_DEVICES
        jae .acq_ok
        mov dword [rdi + KfdSession.kfd_acq_gpu_ids + rcx * 4], esi
        inc ecx
        mov dword [rdi + KfdSession.kfd_acq_count], ecx
    .acq_ok:
        mov eax, 1
        ret
    .acq_fail:
        inc dword [rdi + KfdSession.kfd_acq_fail_cnt]
    .acq_zero:
        xor eax, eax
        ret

    // kfd_sync_vm_evidence(sess=rdi, obs_pid=rsi, obs_complete=rdx, acq_ids_ptr=rcx, acq_count=r8, fail_cnt=r9)
    // Copies complete ptrace-observed AMDKFD_IOC_ACQUIRE_VM evidence from drm_trace GpuCapSession into KfdSession.
    kfd_sync_vm_evidence:
        test esi, esi
        jz .done
        test edx, edx
        jz .done
        mov eax, r8d
        cmp eax, KFD_MAX_DEVICES
        jbe .cnt_ok
        mov eax, KFD_MAX_DEVICES
    .cnt_ok:
        mov dword [rdi + KfdSession.kfd_obs_pid], esi
        mov dword [rdi + KfdSession.kfd_obs_complete], 1
        mov dword [rdi + KfdSession.kfd_acq_count], eax
        mov dword [rdi + KfdSession.kfd_acq_fail_cnt], r9d
        xor r10d, r10d
    .cp_lp:
        cmp r10d, eax
        jae .done
        mov r11d, dword [rcx + r10 * 4]
        mov dword [rdi + KfdSession.kfd_acq_gpu_ids + r10 * 4], r11d
        inc r10d
        jmp .cp_lp
    .done:
        ret

    // kfd_check_kill_hazard(sess=rdi) -> rax = KfdHazardRule* or 0
    kfd_check_kill_hazard:
        cmp dword [rdi + KfdSession.attached], 0
        je .none
        lea rdi, [rdi + KfdSession.kernel_ver]
        xor esi, esi
        mov edx, haz.KFD_HAZARD_OP_KILL
        call haz.kfd_check_hazard
        ret
    .none:
        xor eax, eax
        ret

    // kfd_check_suspend_hazard(sess=rdi, queue_id=rsi) -> rax = KfdHazardRule* or 0
    // Refreshes queue snapshot if kfd_fd >= 0 and evaluates the declarative hazard table
    // using positive ptrace-observed AMDKFD_IOC_ACQUIRE_VM evidence (fail closed on late attach).
    kfd_check_suspend_hazard:
        frame save rbx, r12, align 16
            mov rbx, rdi
            mov r12d, esi
            cmp dword [rbx + KfdSession.attached], 0
            je .none
            cmp dword [rbx + KfdSession.kfd_fd], 0
            jl .skip_refresh
            mov rdi, rbx
            call kfd_refresh_queues
            test rax, rax
            js .none
        .skip_refresh:
            lea rdi, [rbx + KfdSession.devices]
            mov esi, dword [rbx + KfdSession.dev_count]
            lea rdx, [rbx + KfdSession.kfd_acq_gpu_ids]
            mov ecx, dword [rbx + KfdSession.kfd_acq_count]
            mov r8d, dword [rbx + KfdSession.kfd_obs_complete]
            call haz.kfd_verify_observed_vms
            mov r9d, kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
            shl r9, 32
            mov ecx, r12d
            or r9, rcx
            test eax, eax
            jz .no_vm_bit
            mov rax, haz.KFD_HAZARD_CTX_ALL_VM_MASK
            or r9, rax
        .no_vm_bit:
            lea rdi, [rbx + KfdSession.kernel_ver]
            lea rsi, [rbx + KfdSession.devices]
            mov edx, dword [rbx + KfdSession.dev_count]
            lea rcx, [rbx + KfdSession.queues]
            mov r8d, dword [rbx + KfdSession.queue_count]
            call haz.kfd_check_session_hazard
            mov qword [rbx + KfdSession.last_hazard], rax
            jmp .done
        .none:
            xor eax, eax
        .done:
        end
        ret

    // kfd_session_init(sess=rdi)
    kfd_session_init:
        frame save rbx, align 16
            mov rbx, rdi
            mov esi, KfdSession.SIZE
            call mem.zero
            mov dword [rbx + KfdSession.kfd_fd], -1
            mov dword [rbx + KfdSession.pipe_r], -1
            mov dword [rbx + KfdSession.pipe_w], -1
            lea rax, [rel ksys.kfd_linux_ops_vtable]
            mov qword [rbx + KfdSession.ops], rax
        end
        ret

    // kfd_attach(sess=rdi, pid=rsi) -> rax = 0 or -errno
    // Preserves ptrace-observed ACQUIRE_VM evidence iff kfd_obs_pid == pid && kfd_obs_complete == 1.
    kfd_attach:
        frame save rbx, r12, locals(ver: kabi.KfdVersionArgs, pfds: u32[2], trap: kabi.KfdDbgTrapArgs, saved_obs: u8[52], has_obs: u32), align 16
            mov rbx, rdi
            mov r12d, esi
            mov dword [rsp + frame.has_obs], 0

            // Preserve complete ptrace VM observation if it belongs to this pid
            cmp dword [rbx + KfdSession.kfd_obs_complete], 1
            jne .no_save_obs
            cmp dword [rbx + KfdSession.kfd_obs_pid], r12d
            jne .no_save_obs
            lea rdi, [rsp + frame.saved_obs]
            lea rsi, [rbx + KfdSession.kfd_obs_pid]
            mov edx, 52
            call mem.copy
            mov dword [rsp + frame.has_obs], 1
        .no_save_obs:

            // If already attached, detach cleanly first
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att
            mov rdi, rbx
            call kfd_detach
        .not_att:
            mov rdi, rbx
            call kfd_session_init
            cmp dword [rsp + frame.has_obs], 0
            je .no_rest_obs
            lea rdi, [rbx + KfdSession.kfd_obs_pid]
            lea rsi, [rsp + frame.saved_obs]
            mov edx, 52
            call mem.copy
        .no_rest_obs:
            mov dword [rbx + KfdSession.pid], r12d
            mov rdi, rbx
            call kfd_probe_kernel_ver

            // 1. openat(AT_FDCWD, "/dev/kfd", O_RDWR | O_CLOEXEC, 0)
            mov edi, sys.AT_FDCWD
            lea rsi, [rel s_dev_kfd]
            mov edx, sys.O_RDWR | sys.O_CLOEXEC
            xor ecx, ecx
            call ksys.kfd_openat
            test rax, rax
            js .fail
            mov dword [rbx + KfdSession.kfd_fd], eax

            // 2. AMDKFD_IOC_GET_VERSION
            mov qword [rsp + frame.ver], 0
            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_GET_VERSION
            lea rdx, [rsp + frame.ver]
            call ksys.kfd_ioctl
            test rax, rax
            js .fail_close
            mov eax, dword [rsp + frame.ver + kabi.KfdVersionArgs.major_version]
            mov dword [rbx + KfdSession.kfd_major], eax
            mov eax, dword [rsp + frame.ver + kabi.KfdVersionArgs.minor_version]
            mov dword [rbx + KfdSession.kfd_minor], eax

            // 3. pipe2(pfds, O_NONBLOCK | O_CLOEXEC)
            lea rdi, [rsp + frame.pfds]
            mov esi, sys.O_NONBLOCK | sys.O_CLOEXEC
            call ksys.kfd_pipe2
            test rax, rax
            js .fail_close
            mov eax, dword [rsp + frame.pfds + 0]
            mov dword [rbx + KfdSession.pipe_r], eax
            mov eax, dword [rsp + frame.pfds + 4]
            mov dword [rbx + KfdSession.pipe_w], eax

            // 4. DBG_TRAP ENABLE
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], r12d
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_ENABLE
            mov rax, kabi.KFD_EC_MASK_DEFAULT
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rax
            lea rax, [rbx + KfdSession.rinfo]
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], rax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], kabi.KfdRuntimeInfo.SIZE
            mov eax, dword [rbx + KfdSession.pipe_w]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi], eax

            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_DBG_TRAP
            lea rdx, [rsp + frame.trap]
            call ksys.kfd_ioctl
            test rax, rax
            js .fail_close

            mov dword [rbx + KfdSession.attached], 1
            mov dword [rbx + KfdSession.last_errno], 0

            // 5. Populate initial device snapshot (best-effort; attach stays valid)
            mov rdi, rbx
            call kfd_refresh_devices
            xor eax, eax
            jmp .done

        .fail_close:
            mov r12, rax
            mov eax, dword [rbx + KfdSession.pipe_r]
            test eax, eax
            js .no_pr
            mov edi, eax
            call ksys.kfd_close
            mov dword [rbx + KfdSession.pipe_r], -1
        .no_pr:
            mov eax, dword [rbx + KfdSession.pipe_w]
            test eax, eax
            js .no_pw
            mov edi, eax
            call ksys.kfd_close
            mov dword [rbx + KfdSession.pipe_w], -1
        .no_pw:
            mov eax, dword [rbx + KfdSession.kfd_fd]
            test eax, eax
            js .no_kf
            mov edi, eax
            call ksys.kfd_close
            mov dword [rbx + KfdSession.kfd_fd], -1
        .no_kf:
            mov rax, r12
        .fail:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_detach(sess=rdi) -> rax = 0 or -errno
    // Mandatory cleanup: resume suspended queues, restore launch mode, DBG_TRAP DISABLE, close all fds.
    kfd_detach:
        frame save rbx, r12, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            xor r12d, r12d

            cmp dword [rbx + KfdSession.attached], 0
            je .close_fds

            // 1. Best-effort resume any suspended queues
            cmp dword [rbx + KfdSession.suspended], 0
            je .no_res
            mov rdi, rbx
            mov esi, KFD_ALL_QUEUES
            call kfd_resume_queues
        .no_res:
            // 2. Best-effort restore NORMAL wave launch mode
            cmp dword [rbx + KfdSession.launch_mode], kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_NORMAL
            je .no_mode
            mov rdi, rbx
            mov esi, kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_NORMAL
            call kfd_set_wave_launch_mode
        .no_mode:
            // 3. DBG_TRAP DISABLE
            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_DISABLE
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0
            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, dword [rbx + KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            mov r12, rax
            mov dword [rbx + KfdSession.attached], 0

        .close_fds:
            mov eax, dword [rbx + KfdSession.pipe_r]
            test eax, eax
            js .c_pw
            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, eax
            call ksys.kfd_vtable_close
            mov dword [rbx + KfdSession.pipe_r], -1
        .c_pw:
            mov eax, dword [rbx + KfdSession.pipe_w]
            test eax, eax
            js .c_kf
            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, eax
            call ksys.kfd_vtable_close
            mov dword [rbx + KfdSession.pipe_w], -1
        .c_kf:
            mov eax, dword [rbx + KfdSession.kfd_fd]
            test eax, eax
            js .c_done
            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, eax
            call ksys.kfd_vtable_close
            mov dword [rbx + KfdSession.kfd_fd], -1
        .c_done:
            mov dword [rbx + KfdSession.suspended], 0
            mov dword [rbx + KfdSession.susp_count], 0
            mov dword [rbx + KfdSession.launch_mode], 0
            mov rax, r12
        end
        ret

    // kfd_refresh_devices(sess=rdi) -> rax = 0 or -errno
    kfd_refresh_devices:
        frame save rbx, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_GET_DEVICE_SNAPSHOT
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], 0
            lea rax, [rbx + KfdSession.devices]
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], rax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], KFD_MAX_DEVICES
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi], kabi.KfdDbgDeviceInfoEntry.SIZE

            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_DBG_TRAP
            lea rdx, [rsp + frame.trap]
            call ksys.kfd_ioctl
            test rax, rax
            js .err

            mov eax, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo]
            cmp eax, KFD_MAX_DEVICES
            jbe .cnt_ok
            mov eax, KFD_MAX_DEVICES
        .cnt_ok:
            mov dword [rbx + KfdSession.dev_count], eax
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_refresh_queues(sess=rdi) -> rax = 0 or -errno
    kfd_refresh_queues:
        frame save rbx, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_GET_QUEUE_SNAPSHOT
            mov eax, kabi.KFD_EC_MASK_QUEUE_NEW
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rax
            lea rax, [rbx + KfdSession.queues]
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], rax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], KFD_MAX_QUEUES
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi], kabi.KfdQueueSnapshotEntry.SIZE

            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, dword [rbx + KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err

            mov eax, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo]
            cmp eax, KFD_MAX_QUEUES
            jbe .cnt_ok
            mov eax, KFD_MAX_QUEUES
        .cnt_ok:
            mov dword [rbx + KfdSession.queue_count], eax
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_suspend_queues(sess=rdi, queue_id=rsi, grace_period=rdx) -> rax = count suspended or -errno
    // Enforces the declarative device/kernel hazard table before issuing SUSPEND_QUEUES
    // unless sess->unsafe_override == 1 (one-shot, cleared on every call).
    kfd_suspend_queues:
        frame save rbx, r12, r13, locals(trap: kabi.KfdDbgTrapArgs, allow_unsafe: u32), align 16
            mov rbx, rdi
            mov r12d, esi
            mov r13d, edx
            mov eax, dword [rbx + KfdSession.unsafe_override]
            mov dword [rsp + frame.allow_unsafe], eax
            mov dword [rbx + KfdSession.unsafe_override], 0
            mov qword [rbx + KfdSession.last_hazard], 0
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            // Refresh queue snapshot when kfd_fd >= 0 so both hazard check and KFD_ALL_QUEUES are current
            cmp dword [rbx + KfdSession.kfd_fd], 0
            jl .skip_ref
            mov rdi, rbx
            call kfd_refresh_queues
            test rax, rax
            js .err
        .skip_ref:
            cmp dword [rsp + frame.allow_unsafe], 0
            jne .hazard_ok
            lea rdi, [rbx + KfdSession.devices]
            mov esi, dword [rbx + KfdSession.dev_count]
            lea rdx, [rbx + KfdSession.kfd_acq_gpu_ids]
            mov ecx, dword [rbx + KfdSession.kfd_acq_count]
            mov r8d, dword [rbx + KfdSession.kfd_obs_complete]
            call haz.kfd_verify_observed_vms
            mov r9d, kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
            shl r9, 32
            mov ecx, r12d
            or r9, rcx
            test eax, eax
            jz .no_vm_bit_s
            mov rax, haz.KFD_HAZARD_CTX_ALL_VM_MASK
            or r9, rax
        .no_vm_bit_s:
            lea rdi, [rbx + KfdSession.kernel_ver]
            lea rsi, [rbx + KfdSession.devices]
            mov edx, dword [rbx + KfdSession.dev_count]
            lea rcx, [rbx + KfdSession.queues]
            mov r8d, dword [rbx + KfdSession.queue_count]
            call haz.kfd_check_session_hazard
            test rax, rax
            jz .hazard_ok
            mov qword [rbx + KfdSession.last_hazard], rax
            mov rax, -sys.EPERM
            jmp .err

        .hazard_ok:
            cmp r12d, KFD_ALL_QUEUES
            jne .single_q

            mov ecx, dword [rbx + KfdSession.queue_count]
            test ecx, ecx
            jz .zero_ok
            xor edx, edx
        .cp_lp:
            mov rax, rdx
            shl rax, 6                  // * KfdQueueSnapshotEntry.SIZE (64)
            mov eax, dword [rbx + KfdSession.queues + rax + kabi.KfdQueueSnapshotEntry.queue_id]
            mov dword [rbx + KfdSession.susp_ids + rdx * 4], eax
            inc edx
            cmp edx, ecx
            jb .cp_lp
            mov dword [rbx + KfdSession.susp_count], ecx
            jmp .do_susp

        .single_q:
            mov dword [rbx + KfdSession.susp_ids], r12d
            mov dword [rbx + KfdSession.susp_count], 1
            mov ecx, 1

        .do_susp:
            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], 0
            lea rax, [rbx + KfdSession.susp_ids]
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], rax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], ecx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi], r13d

            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, dword [rbx + KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err
            mov dword [rbx + KfdSession.suspended], 1
            jmp .done

        .zero_ok:
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_resume_queues(sess=rdi, queue_id=rsi) -> rax = count resumed or -errno
    kfd_resume_queues:
        frame save rbx, r12, locals(trap: kabi.KfdDbgTrapArgs, one_q: u32), align 16
            mov rbx, rdi
            mov r12d, esi
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            cmp r12d, KFD_ALL_QUEUES
            jne .single_q
            mov ecx, dword [rbx + KfdSession.susp_count]
            test ecx, ecx
            jz .zero_ok
            lea rax, [rbx + KfdSession.susp_ids]
            jmp .do_res
        .single_q:
            mov dword [rsp + frame.one_q], r12d
            lea rax, [rsp + frame.one_q]
            mov ecx, 1
        .do_res:
            mov edx, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], edx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_RESUME_QUEUES
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], ecx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1 + 4], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, dword [rbx + KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err
            cmp r12d, KFD_ALL_QUEUES
            jne .done
            mov dword [rbx + KfdSession.suspended], 0
            mov dword [rbx + KfdSession.susp_count], 0
            jmp .done

        .zero_ok:
            mov dword [rbx + KfdSession.suspended], 0
            xor eax, eax
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_set_wave_launch_mode(sess=rdi, mode=rsi) -> rax = 0 or -errno
    kfd_set_wave_launch_mode:
        frame save rbx, r12, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            mov r12d, esi
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_SET_WAVE_LAUNCH_MODE
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], r12d
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0 + 4], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov rdi, qword [rbx + KfdSession.ops]
            mov esi, dword [rbx + KfdSession.kfd_fd]
            mov edx, kabi.AMDKFD_IOC_DBG_TRAP
            lea rcx, [rsp + frame.trap]
            call ksys.kfd_vtable_ioctl
            test rax, rax
            js .err
            mov dword [rbx + KfdSession.launch_mode], r12d
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_set_wave_launch_override(sess=rdi, mode=rsi, enable_mask=rdx, req_mask=rcx, out_prev=r8, out_supp=r9) -> rax
    kfd_set_wave_launch_override:
        frame save rbx, r12, r13, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            mov r12, r8
            mov r13, r9
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_SET_WAVE_LAUNCH_OVERRIDE
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], esi
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0 + 4], edx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], ecx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1 + 4], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_DBG_TRAP
            lea rdx, [rsp + frame.trap]
            call ksys.kfd_ioctl
            test rax, rax
            js .err

            test r12, r12
            jz .no_prev
            mov ecx, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0 + 4]
            mov dword [r12], ecx
        .no_prev:
            test r13, r13
            jz .done
            mov ecx, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1]
            mov dword [r13], ecx
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_send_runtime_event(sess=rdi, excp_mask=rsi, gpu_id=rdx, queue_id=rcx) -> rax = 0 or -errno
    kfd_send_runtime_event:
        frame save rbx, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_SEND_RUNTIME_EVENT
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rsi
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], edx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1 + 4], ecx
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_DBG_TRAP
            lea rdx, [rsp + frame.trap]
            call ksys.kfd_ioctl
            test rax, rax
            jns .done
            jmp .err
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_query_debug_event(sess=rdi, clear_mask=rsi, out_mask=rdx, out_gpu=rcx, out_qid=r8) -> rax = 0 or -errno
    kfd_query_debug_event:
        frame save rbx, r12, r13, r14, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            mov r12, rdx
            mov r13, rcx
            mov r14, r8
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_QUERY_DEBUG_EVENT
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], rsi
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], 0
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], 0

            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_DBG_TRAP
            lea rdx, [rsp + frame.trap]
            call ksys.kfd_ioctl
            test rax, rax
            js .err

            test r12, r12
            jz .no_m
            mov rcx, qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0]
            mov qword [r12], rcx
        .no_m:
            test r13, r13
            jz .no_g
            mov ecx, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1]
            mov dword [r13], ecx
        .no_g:
            test r14, r14
            jz .done
            mov ecx, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1 + 4]
            mov dword [r14], ecx
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_query_exception_info(sess=rdi, source_id=rsi, excp_code=rdx, clear=rcx, buf=r8, buf_size_io=r9) -> rax
    kfd_query_exception_info:
        frame save rbx, r12, locals(trap: kabi.KfdDbgTrapArgs), align 16
            mov rbx, rdi
            mov r12, r9
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov eax, dword [rbx + KfdSession.pid]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.pid], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.op], kabi.KFD_IOC_DBG_TRAP_QUERY_EXCEPTION_INFO
            mov qword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u0], r8
            mov eax, dword [r12]
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1], eax
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1 + 4], esi
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_lo], edx
            mov dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u2_hi], ecx

            mov edi, dword [rbx + KfdSession.kfd_fd]
            mov esi, kabi.AMDKFD_IOC_DBG_TRAP
            lea rdx, [rsp + frame.trap]
            call ksys.kfd_ioctl
            test rax, rax
            js .err
            mov ecx, dword [rsp + frame.trap + kabi.KfdDbgTrapArgs.u1]
            mov dword [r12], ecx
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret

    // kfd_poll_notify(sess=rdi, timeout_ms=rsi) -> rax = 1 ready, 0 timeout, <0 error
    kfd_poll_notify:
        frame save rbx, locals(pfd: u64, drain: u8[16]), align 16
            mov rbx, rdi
            mov eax, dword [rbx + KfdSession.pipe_r]
            test eax, eax
            js .bad_fd

            mov dword [rsp + frame.pfd + 0], eax
            mov word [rsp + frame.pfd + 4], sys.POLLIN
            mov word [rsp + frame.pfd + 6], 0

            lea rdi, [rsp + frame.pfd]
            mov rdx, rsi                // timeout_ms
            mov esi, 1                  // nfds = 1
            call ksys.kfd_poll
            cmp rax, 0
            jle .done
            // Drain notification pipe bytes (nonblocking)
            mov edi, dword [rbx + KfdSession.pipe_r]
            lea rsi, [rsp + frame.drain]
            mov edx, 16
            call ksys.kfd_read
            mov eax, 1
            jmp .done
        .bad_fd:
            mov rax, -sys.EBADF
        .done:
        end
        ret

    // kfd_read_tracee_mem(pid=rdi, va=rsi, dst=rdx, len=rcx) -> rax = bytes read (0 on fail)
    // Uses process_vm_readv first, then PTRACE_PEEKDATA fallback (proven required for GEM/KFD mappings).
    kfd_read_tracee_mem:
        frame save rbx, r12, r13, r14, r15, locals(liov: sys.Iovec, riov: sys.Iovec, word_buf: u64), align 16
            test rcx, rcx
            jz .zero
            mov r12d, edi               // pid
            mov r13, rsi                // va
            mov r14, rdx                // dst
            mov r15, rcx                // len

            // Fast path: process_vm_readv
            mov qword [rsp + frame.liov + sys.Iovec.iov_base], r14
            mov qword [rsp + frame.liov + sys.Iovec.iov_len], r15
            mov qword [rsp + frame.riov + sys.Iovec.iov_base], r13
            mov qword [rsp + frame.riov + sys.Iovec.iov_len], r15
            mov edi, r12d
            lea rsi, [rsp + frame.liov]
            mov edx, 1
            lea rcx, [rsp + frame.riov]
            mov r8d, 1
            xor r9d, r9d
            call psys.process_vm_readv
            cmp rax, r15
            je .done

            // Fallback: PTRACE_PEEKDATA word-by-word
            xor ebx, ebx                // copied = 0
        .pk_lp:
            cmp rbx, r15
            jae .pk_ok
            lea rdx, [r13 + rbx]        // addr
            mov edi, pt.PTRACE_PEEKDATA
            mov esi, r12d
            lea rcx, [rsp + frame.word_buf]
            call psys.ptrace
            test rax, rax
            js .pk_done
            mov rax, qword [rsp + frame.word_buf]
            mov rcx, r15
            sub rcx, rbx
            cmp rcx, 8
            jb .pk_tail
            mov qword [r14 + rbx], rax
            add rbx, 8
            jmp .pk_lp
        .pk_tail:
            // Copy remaining 1..7 bytes
            xor edx, edx
        .pk_tlp:
            mov byte [r14 + rbx], al
            shr rax, 8
            inc rbx
            inc rdx
            cmp rdx, rcx
            jb .pk_tlp
        .pk_ok:
            mov rax, rbx
            jmp .done
        .pk_done:
            mov rax, rbx
            jmp .done
        .zero:
            xor eax, eax
        .done:
        end
        ret

    // kfd_read_waves(sess=rdi) -> rax = total wave count or -errno
    // Reads CWSR header, control stack, HWREGs, and SGPRs for each queue in the current snapshot.
    kfd_read_waves:
        frame save rbx, r12, r13, r14, r15, locals(hdr: kabi.KfdCwsrHeader, ctl_buf: u8[8192], hw_buf: u8[128], sgpr_buf: u8[512], q_cnt: u32, w_added: u32), align 16
            mov rbx, rdi
            cmp dword [rbx + KfdSession.attached], 0
            je .not_att

            mov dword [rbx + KfdSession.wave_count], 0
            mov rdi, rbx
            call kfd_refresh_queues
            test rax, rax
            js .err

            mov eax, dword [rbx + KfdSession.queue_count]
            mov [rsp + frame.q_cnt], eax
            xor r12d, r12d              // qi = 0
            xor r13d, r13d              // total_waves = 0

        .q_lp:
            cmp r12d, [rsp + frame.q_cnt]
            jae .q_done

            // qptr = &sess->queues[qi]
            mov r14, r12
            shl r14, 6
            lea r14, [rbx + KfdSession.queues + r14]

            mov rsi, qword [r14 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_address]
            test rsi, rsi
            jz .q_next
            mov r15d, dword [r14 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_area_size]
            cmp r15d, kabi.KfdCwsrHeader.SIZE
            jb .q_next

            // Read 40-byte KfdCwsrHeader
            mov edi, dword [rbx + KfdSession.pid]
            lea rdx, [rsp + frame.hdr]
            mov ecx, kabi.KfdCwsrHeader.SIZE
            call kfd_read_tracee_mem
            cmp rax, kabi.KfdCwsrHeader.SIZE
            jne .q_next

            // Validate header
            lea rdi, [rsp + frame.hdr]
            mov rsi, r15
            call cwsr.cwsr_validate_header
            test eax, eax
            jnz .q_next

            // Read control stack if size in (8 .. 8192]
            mov ecx, dword [rsp + frame.hdr + kabi.KfdCwsrHeader.control_stack_size]
            cmp ecx, 8
            jbe .q_next
            cmp ecx, 8192
            ja .q_next

            mov edi, dword [rbx + KfdSession.pid]
            mov rsi, qword [r14 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_address]
            mov eax, dword [rsp + frame.hdr + kabi.KfdCwsrHeader.control_stack_offset]
            add rsi, rax
            lea rdx, [rsp + frame.ctl_buf]
            call kfd_read_tracee_mem
            mov ecx, dword [rsp + frame.hdr + kabi.KfdCwsrHeader.control_stack_size]
            cmp rax, rcx
            jne .q_next

            // Parse control stack into &sess->waves[total_waves]
            mov eax, KFD_MAX_WAVES
            sub eax, r13d
            jbe .q_done
            mov r8, rax                 // remaining capacity

            mov rcx, r13
            shl rcx, 7                  // * 128
            lea rcx, [rbx + KfdSession.waves + rcx]
            lea rdi, [rsp + frame.hdr]
            lea rsi, [rsp + frame.ctl_buf]
            mov rdx, qword [r14 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_address]
            lea r9, [rsp + frame.w_added]
            call cwsr.cwsr_parse_control_stack
            test eax, eax
            jnz .q_next

            // For each newly added wave, tag queue_id/gpu_id/wave_id and read HWREGs + SGPRs
            xor r15d, r15d
        .w_lp:
            cmp r15d, [rsp + frame.w_added]
            jae .w_done
            lea rax, [r13 + r15]
            mov rdx, rax
            shl rdx, 7
            lea rdx, [rbx + KfdSession.waves + rdx]

            mov dword [rdx + kabi.KfdWaveInfo.wave_id], eax
            mov eax, dword [r14 + kabi.KfdQueueSnapshotEntry.queue_id]
            mov dword [rdx + kabi.KfdWaveInfo.queue_id], eax
            mov eax, dword [r14 + kabi.KfdQueueSnapshotEntry.gpu_id]
            mov dword [rdx + kabi.KfdWaveInfo.gpu_id], eax

            // Read 128-byte HWREG block
            push rdx
            mov edi, dword [rbx + KfdSession.pid]
            mov rsi, qword [rdx + kabi.KfdWaveInfo.hwregs_va]
            lea rdx, [rsp + 8 + frame.hw_buf]
            mov ecx, kabi.CWSR_GFX10_HWREG_BYTES
            call kfd_read_tracee_mem
            pop rdx
            cmp rax, kabi.CWSR_GFX10_HWREG_BYTES
            jne .w_next

            // Read 512-byte SGPR block (optional for VCC)
            push rdx
            mov edi, dword [rbx + KfdSession.pid]
            mov rsi, qword [rdx + kabi.KfdWaveInfo.sgprs_va]
            lea rdx, [rsp + 8 + frame.sgpr_buf]
            mov ecx, kabi.CWSR_GFX10_SGPR_BYTES
            call kfd_read_tracee_mem
            pop rdx
            cmp rax, kabi.CWSR_GFX10_SGPR_BYTES
            je .dec_with_sgpr

            mov rdi, rdx
            lea rsi, [rsp + frame.hw_buf]
            xor edx, edx
            call cwsr.cwsr_decode_hwregs
            jmp .w_next

        .dec_with_sgpr:
            mov rdi, rdx
            lea rsi, [rsp + frame.hw_buf]
            lea rdx, [rsp + frame.sgpr_buf]
            call cwsr.cwsr_decode_hwregs
        .w_next:
            inc r15d
            jmp .w_lp

        .w_done:
            add r13d, [rsp + frame.w_added]
        .q_next:
            inc r12d
            jmp .q_lp

        .q_done:
            mov dword [rbx + KfdSession.wave_count], r13d
            mov rax, r13
            jmp .done
        .not_att:
            mov rax, -sys.EINVAL
        .err:
            mov dword [rbx + KfdSession.last_errno], eax
        .done:
        end
        ret
end
end
