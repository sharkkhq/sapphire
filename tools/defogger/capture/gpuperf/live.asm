// tools/defogger/capture/gpuperf/live.asm — Layer 2: Live AMD RDNA2 (GFX10.3) GPU Profiler
// Pure x86-64 Linux syscalls (zero libc).
// Supports:
//   1. Own-submission compute profiling (exact per-dispatch counters, SQTT, SPM)
//      on /dev/dri/renderD* (never card*), optional context-scoped stable pstate
//      (AMDGPU_CTX_OP_SET_STABLE_PSTATE, auto-reverts on close), VMID reservation.
//   2. Tracee profiling under ptrace:
//      - Default (non-mutating): device-global sampling around tracee workload ([DEVICE-GLOBAL])
//      - Opt-in (--mutate-dispatch): intercepts DRM_IOCTL_AMDGPU_CS under ptrace, wraps each
//        CS submission with begin/end counter IBs, records every mutation in EffectLedger
//        ([EXACT PER-DISPATCH]).
//   3. KFD PROFILER ioctl probe (documents exact errno refusal when unprivileged).

import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/compute.asm" as acs
import "std/abi/drm.asm" as drm
import "defogger/core/effects.asm" as eff
import "defogger/capture/gpuperf/abi.asm" as gpabi
import "defogger/capture/gpuperf/pm4_emit.asm" as gppm4
import "defogger/capture/gpuperf/guard.asm" as gpguard

if_arch x86
    bits 64
end

// Linux x86-64 syscall numbers
GP_SYS_CLOSE         = 3
GP_SYS_MMAP          = 9
GP_SYS_MUNMAP        = 11
GP_SYS_RT_SIGACTION  = 13
GP_SYS_RT_SIGRETURN  = 15
GP_SYS_IOCTL         = 16
GP_SYS_FORK          = 57
GP_SYS_EXECVE        = 59
GP_SYS_WAIT4         = 61
GP_SYS_PTRACE        = 101
GP_SYS_CLOCK_GETTIME = 228
GP_SYS_EXIT_GROUP    = 231
GP_SYS_OPENAT        = 257

GP_SIGHUP            = 1
GP_SIGINT            = 2
GP_SIGTERM           = 15
GP_SA_RESTORER       = 0x04000000
GP_SA_RESETHAND      = 0x80000000
GP_SIG_BLOCK_MASK    = (1 << (GP_SIGHUP - 1)) | (1 << (GP_SIGINT - 1)) | (1 << (GP_SIGTERM - 1))

GP_AT_FDCWD         = -100
GP_O_RDWR_CLOEXEC   = 0x80002
GP_PROT_RW          = 3
GP_MAP_SHARED       = 1

GP_PTRACE_TRACEME    = 0
GP_PTRACE_GETREGS    = 12
GP_PTRACE_SYSCALL    = 24
GP_PTRACE_SETOPTIONS = 0x4200
GP_PTRACE_O_TRACESYSGOOD = 0x01
GP_PTRACE_O_EXITKILL     = 0x100000

// Effect ledger kind for opt-in CS wrapping
EFFECT_GPU_CS_WRAP  = 20

// Profiling BO layout (256 KiB total, 64 KiB aligned GPUVA 0x20000000):
//   +0x00000 (16 KiB): IB command buffer (4096 dwords)
//   +0x04000 (4 KiB):  GpuPerfCounterBuf (128B) + SqttInfoBlock (16B at +0x100)
//   +0x05000 (4 KiB):  Shader code blob (up to 4 KiB, 256B aligned)
//   +0x06000 (40 KiB): Workload data buffer (10240 u32s)
//   +0x10000 (64 KiB): SQTT trace buffer (64 KiB, 4 KiB aligned)
//   +0x20000 (64 KiB): SPM ring buffer (64 KiB, 64 KiB aligned)
GP_BO_SIZE          = 0x40000       // 256 KiB
GP_BO_GPUVA         = 0x20000000
GP_OFF_IB           = 0x00000
GP_OFF_CNTRS        = 0x04000
GP_OFF_SQTT_INFO    = 0x04100
GP_OFF_SHADER       = 0x05000
GP_OFF_WORK_DATA    = 0x06000
GP_OFF_SQTT_BUF     = 0x10000
GP_SQTT_BUF_SIZE    = 0x10000       // 64 KiB
GP_OFF_SPM_RING     = 0x20000
GP_SPM_RING_SIZE    = 0x10000       // 64 KiB

// Live profiling device handle (96 bytes)
struct GpuPerfLiveDev
    drm_fd:            i32          // +0
    ctx_id:            u32          // +4
    bo_handle:         u32          // +8
    vmid_reserved:     u32          // +12
    pstate_active:     u32          // +16
    _pad0:             u32          // +20
    bo_cpu:            u64          // +24
    bo_gpuva:          u64          // +32
    bo_size:           u64          // +40
    kfd_pmc_errno:     i32          // +48 recorded errno from KFD PROFILER_PMC probe
    last_rc:           i32          // +52
    submit_count:      u64          // +56
    vmid_fd:           i32          // +64 exact drm_fd on which RESERVE_VMID succeeded (-1 if none)
    active_prof_flags: u32          // +68 bit0=sqtt_active, bit1=spm_active (triggers emergency teardown)
    render_path_ptr:   u64          // +72 render node path cstr
    envp_ptr:          u64          // +80 caller envp** for KDB_GPU_PROFILING_ACK check
    sysfs_root_ptr:    u64          // +88 optional sysfs root override (0 -> /sys/class/drm)
end
assert GpuPerfLiveDev.SIZE == 96

if_arch x86_64
    contract _gp_ioctl
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r11, flags
        stack_max 0
        stack_net 0
    end
    contract _gp_clock_mono_ns
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r11, flags
        stack_max 32
        stack_net 0
    end
    contract _gp_is_render_node
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, flags
        stack_max 0
        stack_net 0
    end
    contract _gp_sig_handler
        noreturn
        inputs    rdi
        outputs   none
        clobbers  rax, rbx, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
    end
    contract gpuperf_live_install_signals
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract gpuperf_live_set_envp
        inputs    rdi, rsi
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract gpuperf_live_open
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract gpuperf_live_close
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract gpuperf_live_submit_wait
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract gpuperf_live_profile_shader
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6144
        stack_net 0
    end
    contract gpuperf_live_probe_kfd_pmc
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract gpuperf_live_trace_prog
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 608
        stack_net 0
    end
end

region rodata, align=8
s_render_prefix: byte "/dev/dri/renderD", 0
s_kfd_path:      byte "/dev/kfd", 0
gp_sig_list:     dword GP_SIGINT, GP_SIGTERM, GP_SIGHUP
end

region data, align=8
g_gp_active_dev:      qword 0
g_gp_sig_in_progress: dword 0
                      dword 0
end

region text, align=16
if_arch x86_64

// Linux x86-64 rt_sigreturn trampoline (SA_RESTORER)
_gp_sig_restorer:
    mov eax, GP_SYS_RT_SIGRETURN
    syscall

// _gp_sig_handler(edi=signum) — async-signal-safe GPU profiling teardown on SIGINT/SIGTERM/SIGHUP.
// Submits emergency SPM/SQTT stop IB & waits idle before unmapping BOs and unreserving VMID.
_gp_sig_handler:
    push rbx
    mov ebx, edi
    cmp dword [rel g_gp_sig_in_progress], 0
    jne .sh_exit
    mov dword [rel g_gp_sig_in_progress], 1
    mov rdi, qword [rel g_gp_active_dev]
    test rdi, rdi
    jz .sh_exit
    call gpuperf_live_close
.sh_exit:
    lea edi, [ebx + 128]
    mov eax, GP_SYS_EXIT_GROUP
    syscall

// gpuperf_live_install_signals(rdi=GpuPerfLiveDev*) -> rax=0 ok, <0 err
gpuperf_live_install_signals:
    push rbx
    push r12
    sub rsp, 40                     // 32B kernel_sigaction + alignment
    mov qword [rel g_gp_active_dev], rdi
    mov dword [rel g_gp_sig_in_progress], 0

    lea rax, [rel _gp_sig_handler]
    mov qword [rsp + 0], rax        // sa_handler
    mov eax, GP_SA_RESTORER | GP_SA_RESETHAND
    mov qword [rsp + 8], rax        // sa_flags
    lea rax, [rel _gp_sig_restorer]
    mov qword [rsp + 16], rax       // sa_restorer
    mov eax, GP_SIG_BLOCK_MASK
    mov qword [rsp + 24], rax       // sa_mask

    xor ebx, ebx
    lea r12, [rel gp_sig_list]
.is_lp:
    cmp ebx, 3
    jae .is_ok
    mov edi, dword [r12 + rbx*4]
    lea rsi, [rsp + 0]
    xor edx, edx
    mov r10d, 8
    mov eax, GP_SYS_RT_SIGACTION
    syscall
    test rax, rax
    js .is_ret
    inc ebx
    jmp .is_lp
.is_ok:
    xor eax, eax
.is_ret:
    add rsp, 40
    pop r12
    pop rbx
    ret

// gpuperf_live_set_envp(rdi=GpuPerfLiveDev*, rsi=envp**)
gpuperf_live_set_envp:
    mov qword [rdi + GpuPerfLiveDev.envp_ptr], rsi
    ret

// _gp_ioctl(edi=fd, rsi=req, rdx=arg) -> rax (0 or -errno)
_gp_ioctl:
    mov eax, GP_SYS_IOCTL
    syscall
    ret

// _gp_clock_mono_ns() -> rax = CLOCK_MONOTONIC nanoseconds
_gp_clock_mono_ns:
    sub rsp, 24
    mov eax, GP_SYS_CLOCK_GETTIME
    mov edi, 1                      // CLOCK_MONOTONIC
    mov rsi, rsp
    syscall
    mov rax, qword [rsp + 0]
    imul rax, rax, 1000000000
    add rax, qword [rsp + 8]
    add rsp, 24
    ret

// _gp_is_render_node(rdi=path_cstr) -> rax=1 if starts with "/dev/dri/renderD", else 0
_gp_is_render_node:
    lea rsi, [rel s_render_prefix]
    xor ecx, ecx
.irn_lp:
    mov al, byte [rsi + rcx]
    test al, al
    jz .irn_yes
    cmp byte [rdi + rcx], al
    jne .irn_no
    inc ecx
    jmp .irn_lp
.irn_yes:
    mov eax, 1
    ret
.irn_no:
    xor eax, eax
    ret

// gpuperf_live_open(rdi=GpuPerfLiveDev*, rsi=render_path_cstr, edx=stable_pstate_mode) -> rax=0 ok, <0 err
// Refuses non-render nodes (never opens card*). Sets context-scoped stable pstate if edx != 0
// (auto-reverts on close), reserves VMID, allocates and maps 256 KiB host-visible GTT BO.
gpuperf_live_open:
    push rbx
    push r12
    push r13
    sub rsp, 96                     // scratch for ioctl structs (up to 64B)
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx

    // Zero GpuPerfLiveDev
    xor eax, eax
    mov dword [rbx + GpuPerfLiveDev.drm_fd], -1
    mov dword [rbx + GpuPerfLiveDev.ctx_id], eax
    mov dword [rbx + GpuPerfLiveDev.bo_handle], eax
    mov dword [rbx + GpuPerfLiveDev.vmid_reserved], eax
    mov dword [rbx + GpuPerfLiveDev.pstate_active], eax
    mov qword [rbx + GpuPerfLiveDev.bo_cpu], rax
    mov qword [rbx + GpuPerfLiveDev.bo_gpuva], rax
    mov qword [rbx + GpuPerfLiveDev.bo_size], rax
    mov qword [rbx + GpuPerfLiveDev.submit_count], rax
    mov dword [rbx + GpuPerfLiveDev.vmid_fd], -1
    mov dword [rbx + GpuPerfLiveDev.active_prof_flags], eax
    mov qword [rbx + GpuPerfLiveDev.render_path_ptr], r12
    mov qword [rbx + GpuPerfLiveDev.envp_ptr], rax
    mov qword [rbx + GpuPerfLiveDev.sysfs_root_ptr], rax

    // Enforce render-node-only rule
    mov rdi, r12
    call _gp_is_render_node
    test eax, eax
    jz .lo_eperm

    // openat(AT_FDCWD, path, O_RDWR|O_CLOEXEC, 0)
    mov eax, GP_SYS_OPENAT
    mov edi, GP_AT_FDCWD
    mov rsi, r12
    mov edx, GP_O_RDWR_CLOEXEC
    xor r10d, r10d
    syscall
    test rax, rax
    js .lo_ret
    mov dword [rbx + GpuPerfLiveDev.drm_fd], eax

    // 1. ALLOC_CTX (op=1, flags=0, ctx_id=0, priority=0 NORMAL)
    mov dword [rsp + 0], 1
    mov dword [rsp + 4], 0
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_CTX
    mov rdx, rsp
    call _gp_ioctl
    test rax, rax
    js .lo_fail
    mov eax, dword [rsp + 0]
    mov dword [rbx + GpuPerfLiveDev.ctx_id], eax

    // 2. Optional context-scoped stable pstate (auto-reverts on ctx close)
    test r13d, r13d
    jz .lo_vmid
    mov dword [rsp + 0], gpabi.AMDGPU_CTX_OP_SET_STABLE_PSTATE
    mov dword [rsp + 4], r13d
    mov eax, dword [rbx + GpuPerfLiveDev.ctx_id]
    mov dword [rsp + 8], eax
    mov dword [rsp + 12], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_CTX
    mov rdx, rsp
    call _gp_ioctl
    test rax, rax
    js .lo_vmid                     // non-fatal if refused; leave pstate_active=0
    mov dword [rbx + GpuPerfLiveDev.pstate_active], r13d

.lo_vmid:
    // 3. Reserve VMID on THIS exact DRM fd/VM (required for kernel update_spm_vmid -> RLC_SPM_MC_CNTL)
    mov dword [rsp + 0], gpabi.AMDGPU_VM_OP_RESERVE_VMID
    mov dword [rsp + 4], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, gpabi.DRM_IOCTL_AMDGPU_VM
    mov rdx, rsp
    call _gp_ioctl
    test rax, rax
    js .lo_gem                      // discrete counters still work; live SPM/SQTT guard will refuse
    mov dword [rbx + GpuPerfLiveDev.vmid_reserved], 1
    mov eax, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov dword [rbx + GpuPerfLiveDev.vmid_fd], eax

.lo_gem:
    // 4. GEM_CREATE (256 KiB, align 4096, domain=GTT(2), flags=CPU_ACCESS(1)|VM_ALWAYS_VALID(0x40))
    mov qword [rsp + 0], GP_BO_SIZE
    mov qword [rsp + 8], 4096
    mov qword [rsp + 16], 2
    mov qword [rsp + 24], 0x41
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_CREATE
    mov rdx, rsp
    call _gp_ioctl
    test rax, rax
    js .lo_fail
    mov eax, dword [rsp + 0]
    mov dword [rbx + GpuPerfLiveDev.bo_handle], eax

    // 5. GEM_MMAP -> offset
    mov dword [rsp + 0], eax
    mov dword [rsp + 4], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_MMAP
    mov rdx, rsp
    call _gp_ioctl
    test rax, rax
    js .lo_fail
    mov r9, qword [rsp + 0]         // mmap_offset

    // 6. mmap(NULL, GP_BO_SIZE, PROT_RW, MAP_SHARED, fd, mmap_offset)
    mov eax, GP_SYS_MMAP
    xor edi, edi
    mov esi, GP_BO_SIZE
    mov edx, GP_PROT_RW
    mov r10d, GP_MAP_SHARED
    mov r8d, dword [rbx + GpuPerfLiveDev.drm_fd]
    syscall
    cmp rax, -4095
    jae .lo_fail
    mov qword [rbx + GpuPerfLiveDev.bo_cpu], rax
    mov qword [rbx + GpuPerfLiveDev.bo_size], GP_BO_SIZE

    // 7. GEM_VA MAP (64-byte struct)
    lea rdi, [rsp + 0]
    xor eax, eax
    mov ecx, 8
    rep stosq
    mov eax, dword [rbx + GpuPerfLiveDev.bo_handle]
    mov dword [rsp + 0], eax
    mov dword [rsp + 8], 1          // AMDGPU_VA_OP_MAP
    mov dword [rsp + 12], 0x0e      // READABLE|WRITEABLE|EXECUTABLE
    mov qword [rsp + 16], GP_BO_GPUVA
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], GP_BO_SIZE
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
    mov rdx, rsp
    call _gp_ioctl
    test rax, rax
    js .lo_fail
    mov qword [rbx + GpuPerfLiveDev.bo_gpuva], GP_BO_GPUVA

    xor eax, eax
    jmp .lo_ret

.lo_eperm:
    mov rax, -1
    jmp .lo_ret
.lo_fail:
    mov r12, rax
    mov rdi, rbx
    call gpuperf_live_close
    mov rax, r12
.lo_ret:
    add rsp, 96
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_live_close(rdi=GpuPerfLiveDev*)
// Guaranteed teardown order (matches Mesa radv_sqtt_stop_capturing):
//   1. If SPM/SQTT was active (e.g. signal or submit timeout): emit & wait emergency teardown IB
//      to stop SPM/SQTT and drain RLC/SQ BEFORE touching BO mappings or VMID reservation.
//   2. AMDGPU_VA_OP_UNMAP + munmap + GEM_CLOSE.
//   3. FREE_CTX (auto-reverts stable pstate).
//   4. AMDGPU_VM_OP_UNRESERVE_VMID (LAST, after GPU is idle and BOs unmapped).
//   5. close(drm_fd).
gpuperf_live_close:
    push rbx
    sub rsp, 128                    // [rsp+0..80): ioctl scratch, [rsp+80..104): AmdPm4Stream
    mov rbx, rdi
    mov eax, dword [rbx + GpuPerfLiveDev.drm_fd]
    test eax, eax
    js .lc_done

    // 1. Emergency stop & wait-idle if SPM/SQTT was still armed
    cmp dword [rbx + GpuPerfLiveDev.active_prof_flags], 0
    je .lc_va
    mov dword [rbx + GpuPerfLiveDev.active_prof_flags], 0
    cmp qword [rbx + GpuPerfLiveDev.bo_cpu], 0
    je .lc_va
    cmp qword [rbx + GpuPerfLiveDev.bo_gpuva], 0
    je .lc_va
    cmp dword [rbx + GpuPerfLiveDev.ctx_id], 0
    je .lc_va
    lea rdi, [rsp + 80]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rsp + 80]
    mov esi, 1                      // is_compute = 1
    call gppm4.gpuperf_pm4_emergency_teardown
    lea rdi, [rsp + 80]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rsp + 80]
    call apm4.amd_pm4_len_bytes
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    call gpuperf_live_submit_wait

.lc_va:
    cmp qword [rbx + GpuPerfLiveDev.bo_gpuva], 0
    je .lc_munmap
    lea rdi, [rsp + 0]
    xor eax, eax
    mov ecx, 8
    rep stosq
    mov eax, dword [rbx + GpuPerfLiveDev.bo_handle]
    mov dword [rsp + 0], eax
    mov dword [rsp + 8], 2          // AMDGPU_VA_OP_UNMAP
    mov qword [rsp + 16], GP_BO_GPUVA
    mov qword [rsp + 32], GP_BO_SIZE
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_GEM_VA
    mov rdx, rsp
    call _gp_ioctl
    mov qword [rbx + GpuPerfLiveDev.bo_gpuva], 0

.lc_munmap:
    mov rdi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    test rdi, rdi
    jz .lc_gem
    mov eax, GP_SYS_MUNMAP
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_size]
    syscall
    mov qword [rbx + GpuPerfLiveDev.bo_cpu], 0

.lc_gem:
    mov eax, dword [rbx + GpuPerfLiveDev.bo_handle]
    test eax, eax
    jz .lc_ctx
    mov dword [rsp + 0], eax
    mov dword [rsp + 4], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_GEM_CLOSE
    mov rdx, rsp
    call _gp_ioctl
    mov dword [rbx + GpuPerfLiveDev.bo_handle], 0

.lc_ctx:
    mov eax, dword [rbx + GpuPerfLiveDev.ctx_id]
    test eax, eax
    jz .lc_unres
    mov dword [rsp + 0], 2          // FREE_CTX (also auto-reverts stable pstate)
    mov dword [rsp + 4], 0
    mov dword [rsp + 8], eax
    mov dword [rsp + 12], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_CTX
    mov rdx, rsp
    call _gp_ioctl
    mov dword [rbx + GpuPerfLiveDev.ctx_id], 0

.lc_unres:
    // 4. Unreserve VMID LAST (after GPU is idle, BO unmapped, and ctx freed)
    cmp dword [rbx + GpuPerfLiveDev.vmid_reserved], 0
    je .lc_fd
    mov dword [rsp + 0], gpabi.AMDGPU_VM_OP_UNRESERVE_VMID
    mov dword [rsp + 4], 0
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, gpabi.DRM_IOCTL_AMDGPU_VM
    mov rdx, rsp
    call _gp_ioctl
    mov dword [rbx + GpuPerfLiveDev.vmid_reserved], 0
    mov dword [rbx + GpuPerfLiveDev.vmid_fd], -1

.lc_fd:
    mov eax, GP_SYS_CLOSE
    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    syscall
    mov dword [rbx + GpuPerfLiveDev.drm_fd], -1
    cmp qword [rel g_gp_active_dev], rbx
    jne .lc_done
    mov qword [rel g_gp_active_dev], 0

.lc_done:
    add rsp, 128
    pop rbx
    ret

// gpuperf_live_submit_wait(rdi=GpuPerfLiveDev*, esi=ib_bytes, edx=ip_type) -> rax=0 ok, <0 err
// Submits IB at bo_gpuva + GP_OFF_IB and waits with a 2s CLOCK_MONOTONIC deadline.
gpuperf_live_submit_wait:
    push rbx
    push r12
    push r13
    sub rsp, 128
    // [rsp+0..32):  IB chunk payload (32B)
    // [rsp+32..48): CS chunk header (16B)
    // [rsp+48..56): chunk_ptrs[1] (8B)
    // [rsp+56..80): CS ioctl arg (24B)
    // [rsp+80..112): WAIT_CS ioctl arg (32B)
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx

    sfence

    // IB chunk payload
    mov dword [rsp + 0], 0
    mov dword [rsp + 4], 0
    mov rax, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    mov qword [rsp + 8], rax
    mov dword [rsp + 16], r12d
    mov dword [rsp + 20], r13d      // ip_type (1=COMPUTE, 0=GFX)
    mov dword [rsp + 24], 0
    mov dword [rsp + 28], 0

    // Chunk header: id=1 (IB), length_dw=8, ptr=&ib_chunk
    mov dword [rsp + 32], 1
    mov dword [rsp + 36], 8
    lea rax, [rsp + 0]
    mov qword [rsp + 40], rax

    // chunk_ptrs[0] = &chunk_hdr
    lea rax, [rsp + 32]
    mov qword [rsp + 48], rax

    // CS ioctl arg
    mov eax, dword [rbx + GpuPerfLiveDev.ctx_id]
    mov dword [rsp + 56], eax
    mov dword [rsp + 60], 0         // bo_list_handle=0 (VM_ALWAYS_VALID)
    mov dword [rsp + 64], 1         // num_chunks=1
    mov dword [rsp + 68], 0
    lea rax, [rsp + 48]
    mov qword [rsp + 72], rax

    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_CS
    lea rdx, [rsp + 56]
    call _gp_ioctl
    test rax, rax
    js .sw_ret
    mov r12, qword [rsp + 56]       // returned seq
    inc qword [rbx + GpuPerfLiveDev.submit_count]

    // Bounded 2-second CLOCK_MONOTONIC deadline
    call _gp_clock_mono_ns
    add rax, 2000000000

    mov qword [rsp + 80], r12       // handle=seq
    mov qword [rsp + 88], rax       // timeout=deadline_ns
    mov dword [rsp + 96], r13d      // ip_type
    mov dword [rsp + 100], 0
    mov dword [rsp + 104], 0
    mov eax, dword [rbx + GpuPerfLiveDev.ctx_id]
    mov dword [rsp + 108], eax

    mov edi, dword [rbx + GpuPerfLiveDev.drm_fd]
    mov esi, drm.DRM_IOCTL_AMDGPU_WAIT_CS
    lea rdx, [rsp + 80]
    call _gp_ioctl
    test rax, rax
    js .sw_ret
    lfence
    mov rax, qword [rsp + 80]       // status: 0=done, 1=busy
    test rax, rax
    jz .sw_ok
    mov rax, -110                   // -ETIMEDOUT
    jmp .sw_ret
.sw_ok:
    xor eax, eax
.sw_ret:
    mov dword [rbx + GpuPerfLiveDev.last_rc], eax
    add rsp, 128
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_live_profile_shader(rdi=GpuPerfLiveDev*, rsi=shader_bytes*, edx=shader_size,
//                             ecx=grid_x, r8d=flags (bit0=sqtt, bit1=spm), r9d=vgprs) -> rax=0 ok
// Uploads shader to GP_OFF_SHADER, dispatches (grid_x,1,1) local_x=64 (Wave32) via
// std/gpu/amd/compute.asm:amd_cs_emit_dispatch, wrapped with exact per-dispatch perf counters
// (+ optional SQTT + optional SPM) in one compute IB.
gpuperf_live_profile_shader:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 192                    // [rsp+0..24): AmdPm4Stream, [rsp+32..136): AmdCsDispatchDesc (104B)
    mov rbx, rdi                    // dev
    mov r12d, ecx                   // grid_x
    mov r13d, r8d                   // flags
    mov r14d, r9d                   // vgprs (0 -> default 32)
    test r14d, r14d
    jnz .ps_vg_ok
    mov r14d, 32
.ps_vg_ok:
    mov r15, qword [rbx + GpuPerfLiveDev.bo_cpu]

    // Mandatory issue #4 fail-closed guards for ANY live SQTT (bit0) or SPM (bit1) run:
    //   (a) VMID reserved on exact same DRM fd/VM used for submission
    //   (b) Target GPU is NOT driving a connected display
    //   (c) KDB_GPU_PROFILING_ACK=issue-4-fixed in environment
    test r13d, 3
    jz .ps_guards_ok
    push rsi
    push rdx
    mov rdi, qword [rbx + GpuPerfLiveDev.render_path_ptr]
    mov rsi, qword [rbx + GpuPerfLiveDev.sysfs_root_ptr]
    mov rdx, qword [rbx + GpuPerfLiveDev.envp_ptr]
    mov ecx, dword [rbx + GpuPerfLiveDev.vmid_reserved]
    mov r8d, dword [rbx + GpuPerfLiveDev.vmid_fd]
    mov r9d, dword [rbx + GpuPerfLiveDev.drm_fd]
    call gpguard.gpuperf_guard_check_all
    pop rdx
    pop rsi
    test rax, rax
    js .ps_ret
.ps_guards_ok:

    // Copy shader blob to bo_cpu + GP_OFF_SHADER (clamp to 4096)
    cmp edx, 4096
    ja .ps_einval
    lea rdi, [r15 + GP_OFF_SHADER]
    mov ecx, edx
    rep movsb

    // Zero counter buffer (256B), SQTT info (16B), SQTT head (256B), SPM head (256B)
    lea rdi, [r15 + GP_OFF_CNTRS]
    xor eax, eax
    mov ecx, 64
    rep stosq
    lea rdi, [r15 + GP_OFF_SQTT_BUF]
    mov ecx, 32
    rep stosq
    lea rdi, [r15 + GP_OFF_SPM_RING]
    mov ecx, 32
    rep stosq

    // Initialize AmdPm4Stream at [rsp+0] pointing to bo_cpu + GP_OFF_IB (4096 dwords)
    lea rdi, [rsp + 0]
    lea rsi, [r15 + GP_OFF_IB]
    mov edx, 4096
    call apm4.amd_pm4_init

    // 1. Begin discrete perf counters
    lea rdi, [rsp + 0]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_CNTRS
    mov edx, 1                      // is_compute = 1
    call gppm4.gpuperf_pm4_counters_begin

    // 2. Optional SPM start (Mesa order: wait_idle -> inhibit_clk -> spm_reset -> setup -> start)
    test r13d, 2
    jz .ps_no_spm1
    lea rdi, [rsp + 0]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_SPM_RING
    mov edx, GP_SPM_RING_SIZE
    mov ecx, 64                     // sample_interval = 64 sclk
    mov r8d, 1
    call gppm4.gpuperf_pm4_spm_start
    test rax, rax
    js .ps_einval
.ps_no_spm1:

    // 3. Optional SQTT start (Mesa order: wait_idle -> inhibit_clk -> SPI_CONFIG_CNTL -> BUF0_SIZE/BASE -> CTRL -> ENABLE)
    test r13d, 1
    jz .ps_no_sqtt1
    lea rdi, [rsp + 0]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_SQTT_BUF
    mov edx, GP_SQTT_BUF_SIZE
    xor ecx, ecx                    // wgp_sel = 0
    mov r8d, 1                      // is_compute = 1
    call gppm4.gpuperf_pm4_sqtt_start
    test rax, rax
    js .ps_einval
.ps_no_sqtt1:

    // 4. Build AmdCsDispatchDesc at [rsp+32] and emit via std/gpu/amd/compute.asm
    lea rdi, [rsp + 32]
    xor eax, eax
    mov ecx, 13                     // 104 / 8 = 13 qwords
    rep stosq
    mov rax, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    lea rcx, [rax + GP_OFF_SHADER]
    mov qword [rsp + 32 + acs.AmdCsDispatchDesc.shader_gpu_va], rcx
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.vgprs], r14d
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.lds_blocks], 0
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.local_x], 64
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.grid_x], r12d
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.grid_z], 1
    // buf0 = bo_gpuva + 0x06000 (20 KiB), buf1 = bo_gpuva + 0x0b000 (20 KiB)
    lea rcx, [rax + GP_OFF_WORK_DATA]
    mov qword [rsp + 32 + acs.AmdCsDispatchDesc.buf_va + 0], rcx
    lea rcx, [rax + GP_OFF_WORK_DATA + 0x5000]
    mov qword [rsp + 32 + acs.AmdCsDispatchDesc.buf_va + 8], rcx
    // uniform[0] = 64 (default iteration count)
    mov dword [rsp + 32 + acs.AmdCsDispatchDesc.uniforms + 0], 64

    lea rdi, [rsp + 0]
    lea rsi, [rsp + 32]
    call acs.amd_cs_emit_dispatch
    test rax, rax
    jz .ps_einval

    // 5. End discrete perf counters (CS_PARTIAL_FLUSH + sample + read 13 counters + CP_PERFMON_CNTL=0)
    lea rdi, [rsp + 0]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_CNTRS
    mov edx, 1
    call gppm4.gpuperf_pm4_counters_end

    // 6. Optional SQTT stop & drain (wait_idle -> disable -> FINISH -> wait FINISH_DONE -> CTRL=OFF -> wait BUSY==0 -> copy info -> restore SPI/CLK)
    test r13d, 1
    jz .ps_no_sqtt2
    lea rdi, [rsp + 0]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_SQTT_INFO
    mov edx, 1
    call gppm4.gpuperf_pm4_sqtt_stop
.ps_no_sqtt2:

    // 7. Optional SPM stop & reset (wait_idle -> disable windowed -> SPM_STOP -> spm_reset -> RING_SIZE=0 -> CLK=0)
    test r13d, 2
    jz .ps_no_spm2
    lea rdi, [rsp + 0]
    mov esi, 1
    call gppm4.gpuperf_pm4_spm_stop
.ps_no_spm2:

    // Pad IB to 8 dwords (32 bytes)
    lea rdi, [rsp + 0]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align

    // Install async-signal-safe teardown handlers and arm active_prof_flags BEFORE submission
    mov eax, r13d
    and eax, 3
    test eax, eax
    jz .ps_submit
    mov dword [rbx + GpuPerfLiveDev.active_prof_flags], eax
    mov rdi, rbx
    call gpuperf_live_install_signals

.ps_submit:
    // Submit and wait on COMPUTE IP=1
    lea rdi, [rsp + 0]
    call apm4.amd_pm4_len_bytes
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    call gpuperf_live_submit_wait
    test rax, rax
    js .ps_ret
    // Clean completion: GPU has already executed stop+reset+wait_idle in the IB
    mov dword [rbx + GpuPerfLiveDev.active_prof_flags], 0
    jmp .ps_ret

.ps_einval:
    mov rax, -22
.ps_ret:
    add rsp, 192
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_live_probe_kfd_pmc(edi=gpu_id) -> rax=0 if permitted, else -errno (e.g. -1 EPERM)
gpuperf_live_probe_kfd_pmc:
    push rbx
    push r12
    sub rsp, 32
    mov r12d, edi
    mov eax, GP_SYS_OPENAT
    mov edi, GP_AT_FDCWD
    lea rsi, [rel s_kfd_path]
    mov edx, GP_O_RDWR_CLOEXEC
    xor r10d, r10d
    syscall
    test rax, rax
    js .pk_ret
    mov ebx, eax

    // Try KFD_IOC_PROFILER_PMC(op=0, gpu_id, lock=1, perfcount_enable=1)
    mov dword [rsp + 0], gpabi.KFD_IOC_PROFILER_PMC
    mov dword [rsp + 4], r12d
    mov dword [rsp + 8], 1
    mov dword [rsp + 12], 1
    mov edi, ebx
    mov esi, gpabi.AMDKFD_IOC_PROFILER
    mov rdx, rsp
    call _gp_ioctl
    mov r12, rax
    test rax, rax
    js .pk_close
    // If permitted, immediately release lock
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 0
    mov edi, ebx
    mov esi, gpabi.AMDKFD_IOC_PROFILER
    mov rdx, rsp
    call _gp_ioctl
.pk_close:
    mov eax, GP_SYS_CLOSE
    mov edi, ebx
    syscall
    mov rax, r12
.pk_ret:
    add rsp, 32
    pop r12
    pop rbx
    ret

// gpuperf_live_trace_prog(rdi=GpuPerfLiveDev*, rsi=prog_argv**, rdx=envp**,
//                         ecx=mutate_dispatch (0=device-global, 1=opt-in CS wrap),
//                         r8=EffectLedger* (may be 0), r9=GpuPerfCounterBuf* out_buf) -> rax=cs_count or <0 err
// Spawns prog under ptrace, monitors DRM_IOCTL_AMDGPU_CS.
// When mutate_dispatch==0: samples device-global counters before/after tracee run (zero tracee mutation).
// When mutate_dispatch==1: intercepts each CS ioctl entry/exit, submits begin/end counter IBs around
// the tracee's CS, and records each mutation in EffectLedger.
gpuperf_live_trace_prog:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 368
    // [rsp+0..216): user_regs_struct (216B: orig_rax@120, rdi@112, rsi@104, rdx@96, rax@80)
    // [rsp+224..248): AmdPm4Stream (24B)
    // [rsp+256]: status (u32)
    // [rsp+260]: in_cs_syscall (u32)
    // [rsp+264]: cs_count (u64)
    // [rsp+272]: prog_argv**
    // [rsp+280]: envp**
    // [rsp+288]: EffectLedger*
    // [rsp+296]: GpuPerfCounterBuf* out_buf
    mov rbx, rdi                    // dev
    mov qword [rsp + 272], rsi
    mov qword [rsp + 280], rdx
    mov r12d, ecx                   // mutate_dispatch
    mov qword [rsp + 288], r8
    mov qword [rsp + 296], r9
    mov dword [rsp + 260], 0
    mov qword [rsp + 264], 0

    // Zero counter buffer in BO
    mov rdi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    add rdi, GP_OFF_CNTRS
    xor eax, eax
    mov ecx, 16
    rep stosq

    // If non-mutating device-global mode, start global counters BEFORE spawning tracee
    test r12d, r12d
    jnz .tp_fork
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_CNTRS
    mov edx, 1
    call gppm4.gpuperf_pm4_counters_begin
    lea rdi, [rsp + 224]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rsp + 224]
    call apm4.amd_pm4_len_bytes
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    call gpuperf_live_submit_wait

.tp_fork:
    mov eax, GP_SYS_FORK
    syscall
    test rax, rax
    js .tp_ret
    jnz .tp_parent

    // Child: PTRACE_TRACEME + execve
    mov eax, GP_SYS_PTRACE
    xor edi, edi                    // GP_PTRACE_TRACEME (0)
    xor esi, esi
    xor edx, edx
    xor r10d, r10d
    syscall
    mov rsi, qword [rsp + 272]
    mov rdi, qword [rsi]
    mov rdx, qword [rsp + 280]
    mov eax, GP_SYS_EXECVE
    syscall
    mov eax, GP_SYS_EXIT_GROUP
    mov edi, 127
    syscall

.tp_parent:
    mov r13d, eax                   // child pid

    // Wait for initial exec stop
    mov eax, GP_SYS_WAIT4
    mov edi, r13d
    lea rsi, [rsp + 256]
    xor edx, edx
    xor r10d, r10d
    syscall

    // PTRACE_SETOPTIONS(TRACESYSGOOD | EXITKILL)
    mov eax, GP_SYS_PTRACE
    mov edi, GP_PTRACE_SETOPTIONS
    mov esi, r13d
    xor edx, edx
    mov r10d, GP_PTRACE_O_TRACESYSGOOD | GP_PTRACE_O_EXITKILL
    syscall

.tp_loop:
    mov eax, GP_SYS_PTRACE
    mov edi, GP_PTRACE_SYSCALL
    mov esi, r13d
    xor edx, edx
    xor r10d, r10d
    syscall

    mov eax, GP_SYS_WAIT4
    mov edi, r13d
    lea rsi, [rsp + 256]
    xor edx, edx
    xor r10d, r10d
    syscall
    test rax, rax
    js .tp_done

    mov eax, dword [rsp + 256]
    // Check exited (status & 0x7f == 0) or signaled (status & 0x7f != 0x7f)
    mov ecx, eax
    and ecx, 0x7f
    cmp ecx, 0x7f
    jne .tp_done

    // Check syscall-stop: ((status >> 8) & 0xff) == (SIGTRAP | 0x80) == 0x85
    shr eax, 8
    and eax, 0xff
    cmp eax, 0x85
    jne .tp_loop

    // Get regs
    mov eax, GP_SYS_PTRACE
    mov edi, GP_PTRACE_GETREGS
    mov esi, r13d
    xor edx, edx
    lea r10, [rsp + 0]
    syscall

    // orig_rax == 16 (ioctl) and rsi == DRM_IOCTL_AMDGPU_CS?
    cmp qword [rsp + 120], GP_SYS_IOCTL
    jne .tp_loop
    mov rax, qword [rsp + 104]      // rsi = request
    cmp eax, drm.DRM_IOCTL_AMDGPU_CS
    jne .tp_loop

    // Toggle entry/exit of CS ioctl
    cmp dword [rsp + 260], 0
    jne .tp_cs_exit
    // CS ENTRY
    mov dword [rsp + 260], 1
    inc qword [rsp + 264]
    test r12d, r12d
    jz .tp_loop

    // Opt-in mutating mode: record in EffectLedger and submit counter-begin IB
    mov rdi, qword [rsp + 288]
    test rdi, rdi
    jz .tp_wrap_begin
    mov esi, EFFECT_GPU_CS_WRAP
    mov rdx, qword [rsp + 96]       // rdx = tracee cs_arg pointer
    mov rcx, qword [rsp + 264]      // dispatch seq
    mov r8d, 1                      // begin-wrap marker
    call eff.record
.tp_wrap_begin:
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_CNTRS
    mov edx, 1
    call gppm4.gpuperf_pm4_counters_begin
    lea rdi, [rsp + 224]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rsp + 224]
    call apm4.amd_pm4_len_bytes
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    call gpuperf_live_submit_wait
    jmp .tp_loop

.tp_cs_exit:
    mov dword [rsp + 260], 0
    test r12d, r12d
    jz .tp_loop
    // Opt-in mutating mode: submit counter-end IB right after CS exit
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_CNTRS
    mov edx, 1
    call gppm4.gpuperf_pm4_counters_end
    lea rdi, [rsp + 224]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rsp + 224]
    call apm4.amd_pm4_len_bytes
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    call gpuperf_live_submit_wait
    jmp .tp_loop

.tp_done:
    // If non-mutating device-global mode, stop & read global counters AFTER tracee exit
    test r12d, r12d
    jnz .tp_copy_out
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rsp + 224]
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_gpuva]
    add rsi, GP_OFF_CNTRS
    mov edx, 1
    call gppm4.gpuperf_pm4_counters_end
    lea rdi, [rsp + 224]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rsp + 224]
    call apm4.amd_pm4_len_bytes
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    call gpuperf_live_submit_wait

.tp_copy_out:
    mov rdi, qword [rsp + 296]
    test rdi, rdi
    jz .tp_ok
    mov rsi, qword [rbx + GpuPerfLiveDev.bo_cpu]
    add rsi, GP_OFF_CNTRS
    mov ecx, 16
    rep movsq
.tp_ok:
    mov rax, qword [rsp + 264]      // cs_count
.tp_ret:
    add rsp, 368
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
