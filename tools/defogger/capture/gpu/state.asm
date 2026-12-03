// tools/defogger/capture/gpu/state.asm — Layer 1: Pure freestanding GPU capture state & VA/BO/IB/calibration model
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Dependencies: std/abi/drm.asm, tools/defogger/target/linux/drm_abi.asm, tools/defogger/decode/pm4.asm.

if_arch x86
    bits 64
end

import "../../../../std/abi/drm.asm" as drm
import "../../target/linux/drm_abi.asm" as dabi
import "../../decode/pm4.asm" as pm4

// ---- Table Capacities ----
GPU_MAX_BOS     = 256
GPU_MAX_VAS     = 512
GPU_MAX_CTXS    = 32
GPU_MAX_SUBMITS = 256
GPU_MAX_IBS     = 512
GPU_MAX_CALS    = 64
GPU_MAX_DRM_FDS = 16
GPU_MAX_TIDS    = 32
GPU_MAX_KFD_NODES = 8

// ---- BO Flags ----
GPU_BO_F_ACTIVE      = 1 << 0
GPU_BO_F_CPU_VISIBLE = 1 << 1
GPU_BO_F_CPU_MAPPED  = 1 << 2
GPU_BO_F_CLOSED      = 1 << 3
GPU_BO_F_UNAVAILABLE = 1 << 4
GPU_BO_F_HAS_SNAP    = 1 << 5

// ---- Tracked Buffer Object (64 bytes) ----
struct GpuBoEntry
    handle:       u32           // +0  GEM handle
    flags:        u32           // +4  GPU_BO_F_*
    size:         u64           // +8  BO size in bytes
    domains:      u64           // +16 AMDGPU_GEM_DOMAIN_*
    domain_flags: u64           // +24 AMDGPU_GEM_CREATE_*
    mmap_offset:  u64           // +32 DRM mmap offset from GEM_MMAP
    cpu_va:       u64           // +40 tracee CPU virtual address from mmap()
    cpu_len:      u64           // +48 tracee CPU mmap length
    snap_off:     u32           // +56 byte offset in session bo_pool
    snap_len:     u32           // +60 captured bytes in session bo_pool
end
assert GpuBoEntry.SIZE == 64

// ---- Tracked GPU VA Mapping (40 bytes) ----
struct GpuVaEntry
    gpu_va:       u64           // +0  GPU virtual address
    size:         u64           // +8  mapping size in bytes
    bo_offset:    u64           // +16 offset within BO
    bo_handle:    u32           // +24 backing GEM handle
    vm_flags:     u32           // +28 AMDGPU_VM_PAGE_*
    active:       u32           // +32 1=mapped, 0=unmapped
    _pad0:        u32           // +36
end
assert GpuVaEntry.SIZE == 40

// ---- Tracked GPU Context (16 bytes) ----
struct GpuCtxEntry
    ctx_id:       u32           // +0
    priority:     i32           // +4
    active:       u32           // +8  1=live, 0=freed
    _pad0:        u32           // +12
end
assert GpuCtxEntry.SIZE == 16

// ---- Captured Indirect Buffer Reference (48 bytes) ----
struct GpuIbRef
    va_start:     u64           // +0  IB GPU VA
    ib_bytes:     u32           // +8  IB length in bytes
    ip_type:      u32           // +12 AMDGPU_HW_IP_*
    ip_instance:  u32           // +16
    ring:         u32           // +20
    ib_flags:     u32           // +24 AMDGPU_IB_FLAG_*
    cap_status:   u32           // +28 GPU_CAP_EXACT / UNAVAILABLE / TRUNCATED
    pool_off:     u32           // +32 byte offset in session ib_pool
    pool_len:     u32           // +36 captured byte length in session ib_pool
    submit_idx:   u32           // +40 owning submit index
    _pad0:        u32           // +44
end
assert GpuIbRef.SIZE == 48

// ---- Captured Command Submission (112 bytes) ----
struct GpuSubmitEntry
    submit_id:       u32        // +0  0-based submit index
    ctx_id:          u32        // +4
    seq:             u64        // +8  kernel fence sequence returned by CS
    ip_type:         u32        // +16 primary IB IP type
    ip_instance:     u32        // +20 primary IB IP instance
    ring:            u32        // +24 primary IB ring
    bo_list_handle:  u32        // +28
    first_ib:        u32        // +32 index into ibs[]
    num_ibs:         u32        // +36
    num_syncobj_in:  u32        // +40
    num_syncobj_out: u32        // +44
    num_bo_handles:  u32        // +48
    fence_status:    u32        // +52 GPU_FENCE_*
    cpu_enter_ns:    u64        // +56 CLOCK_MONOTONIC ns at CS ioctl enter
    cpu_exit_ns:     u64        // +64 CLOCK_MONOTONIC ns at CS ioctl exit
    fence_done_ns:   u64        // +72 CLOCK_MONOTONIC ns when fence signaled (0 if unobserved)
    gpu_eop_va:      u64        // +80 GPU VA of RELEASE_MEM EOP timestamp (0 if none)
    gpu_eop_ts:      u64        // +88 raw 64-bit GPU EOP timestamp (0 if unavailable)
    gpu_eop_valid:   u32        // +96 1 if gpu_eop_ts was read after fence completion
    cs_errno:        i32        // +100 0 on success, negative errno on failure
    _pad0:           u64        // +104
end
assert GpuSubmitEntry.SIZE == 112

// ---- CPU <-> GPU Clock Calibration Sample (48 bytes) ----
struct GpuCalSample
    cpu_before_ns: u64          // +0  CLOCK_MONOTONIC before query
    cpu_after_ns:  u64          // +8  CLOCK_MONOTONIC after query
    gpu_tick:      u64          // +16 raw GPU timestamp counter
    half_err_ns:   u64          // +24 (cpu_after_ns - cpu_before_ns + 1) / 2
    freq_khz:      u32          // +32 GPU counter frequency in kHz
    method:        u32          // +36 GPU_CAL_METHOD_*
    _pad0:         u64          // +40
end
assert GpuCalSample.SIZE == 48

// ---- Tracked Tracee DRM File Descriptor (24 bytes) ----
struct GpuFdEntry
    tracee_fd:    i32           // +0  fd number in tracee
    tracer_fd:    i32           // +4  duplicated fd in tracer via pidfd_getfd (-1 if unavailable)
    driver_kind:  u32           // +8  GPU_DRV_*
    active:       u32           // +12 1=open
    open_ns:      u64           // +16
end
assert GpuFdEntry.SIZE == 24

// ---- Per-TID Syscall-Stop Tracking (128 bytes) ----
struct GpuTidState
    tid:          i32           // +0
    in_syscall:   u32           // +4  0=next is enter, 1=next is exit
    syscall_nr:   u64           // +8
    enter_ns:     u64           // +16
    arg0:         u64           // +24 rdi
    arg1:         u64           // +32 rsi
    arg2:         u64           // +40 rdx
    arg3:         u64           // +48 r10
    arg4:         u64           // +56 r8
    arg5:         u64           // +64 r9
    pending_kind: u32           // +72 0=none, 1=open, 2=mmap, 3=ioctl
    pending_sub:  u32           // +76 sub-index (e.g. submit_idx or bo_idx)
    saved_in0:    u64           // +80 saved pre-ioctl union words (48 bytes)
    saved_in1:    u64           // +88
    saved_in2:    u64           // +96
    saved_in3:    u64           // +104
    saved_in4:    u64           // +112
    saved_in5:    u64           // +120
end
assert GpuTidState.SIZE == 128

// ---- Master GPU Capture Session (caller-owned) ----
struct GpuCapSession
    enabled:          u32       // +0  1=capture active
    driver_kind:      u32       // +4  GPU_DRV_*
    child_pid:        i32       // +8
    child_exit_code:  i32       // +12
    device_id:        u32       // +16 AMDGPU device_id
    family:           u32       // +20 AMDGPU family
    gpu_freq_khz:     u32       // +24 AMDGPU gpu_counter_freq (kHz)
    cu_active:        u32       // +28
    vendor_id:        u32       // +32 KHD_VENDOR_*
    gen_mask:         u32       // +36 KHD_GEN_*

    // Table counts
    bo_cnt:           u32       // +40
    va_cnt:           u32       // +44
    ctx_cnt:          u32       // +48
    submit_cnt:       u32       // +52
    ib_cnt:           u32       // +56
    cal_cnt:          u32       // +60
    fd_cnt:           u32       // +64
    tid_cnt:          u32       // +68

    // Stats counters
    ioctl_total:      u64       // +72
    wait_cs_cnt:      u64       // +80
    syncobj_wait_cnt: u64       // +88
    info_query_cnt:   u64       // +96
    ktr_seq:          u64       // +104

    // Caller-provided backing pools & KHD/KTR pointers
    ib_pool_ptr:      u64       // +112
    ib_pool_cap:      u64       // +120
    ib_pool_used:     u64       // +128
    bo_pool_ptr:      u64       // +136
    bo_pool_cap:      u64       // +144
    bo_pool_used:     u64       // +152
    khd_base:         u64       // +160
    khd_len:          u64       // +168
    ktr_writer:       u64       // +176 KtrWriter* (nullable)
    hooks:            u64       // +184 GpuDriverHooks* (nullable)
    cal_offset_ns:    i64       // +192 interval-intersection fitted offset (cpu_ns - gpu_ns)
    cal_half_err_ns:  u64       // +200 measured half-width uncertainty (ns)
    cal_fit_valid:    u32       // +208 1 if interval-intersection fit is valid
    kfd_obs_complete: u32       // +212 1 iff traced since before first /dev/kfd open
    kfd_acq_count:    u32       // +216 number of distinct gpu_ids with observed ACQUIRE_VM == 0
    kfd_acq_fail_cnt: u32       // +220 number of observed failed ACQUIRE_VM ioctls
    kfd_acq_gpu_ids:  u32[GPU_MAX_KFD_NODES]  // +224 observed gpu_ids with ACQUIRE_VM == 0 (32 B)

    // Embedded fixed tables
    bos:              GpuBoEntry[GPU_MAX_BOS]         // +256
    vas:              GpuVaEntry[GPU_MAX_VAS]
    ctxs:             GpuCtxEntry[GPU_MAX_CTXS]
    submits:          GpuSubmitEntry[GPU_MAX_SUBMITS]
    ibs:              GpuIbRef[GPU_MAX_IBS]
    cals:             GpuCalSample[GPU_MAX_CALS]
    fds:              GpuFdEntry[GPU_MAX_DRM_FDS]
    tids:             GpuTidState[GPU_MAX_TIDS]
end

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================
if_arch x86_64
    contract gpu_state_init
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 8
        stack_net 0
    end
    contract gpu_bo_find
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_bo_create
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_bo_set_mmap_off
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 16
        stack_net 0
    end
    contract gpu_bo_bind_cpu_map
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_bo_unbind_cpu_map
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_bo_close
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 16
        stack_net 0
    end
    contract gpu_va_map
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_va_unmap
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_va_lookup
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_ctx_alloc
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_ctx_free
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_submit_alloc
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_ib_alloc
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_pool_append_ib
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_pool_append_bo
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_submit_mark_fence_done
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_cal_add_sample
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_kfd_record_acquire_vm
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_cal_get_best
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_cal_fit
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract gpu_cal_gpu_to_cpu_ns
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_ib_resolver
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract gpu_scan_ib_for_eop_ts
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // gpu_state_init(rdi=GpuCapSession*, rsi=ib_pool_ptr, rdx=ib_pool_cap, rcx=bo_pool_ptr, r8=bo_pool_cap)
    gpu_state_init:
        xor eax, eax
        push rcx
        mov ecx, GpuCapSession.SIZE >> 3
    .si_z:
        mov qword [rdi + rcx*8 - 8], rax
        dec ecx
        jnz .si_z
        pop rcx
        mov qword [rdi + GpuCapSession.ib_pool_ptr], rsi
        mov qword [rdi + GpuCapSession.ib_pool_cap], rdx
        mov qword [rdi + GpuCapSession.bo_pool_ptr], rcx
        mov qword [rdi + GpuCapSession.bo_pool_cap], r8
        mov dword [rdi + GpuCapSession.driver_kind], dabi.GPU_DRV_AMDGPU
        mov dword [rdi + GpuCapSession.vendor_id], 0x1002
        mov dword [rdi + GpuCapSession.gen_mask], 1
        ret

    // gpu_bo_find(rdi=session, esi=handle) -> rax=GpuBoEntry* or 0
    // Prefers active BO; falls back to closed BO for post-exit inspection.
    gpu_bo_find:
        mov ecx, dword [rdi + GpuCapSession.bo_cnt]
        test ecx, ecx
        jz .bf_none
        lea rax, [rdi + GpuCapSession.bos]
        xor edx, edx                // fallback closed match
    .bf_lp:
        cmp dword [rax + GpuBoEntry.handle], esi
        jne .bf_nx
        test dword [rax + GpuBoEntry.flags], GPU_BO_F_ACTIVE
        jnz .bf_ret
        mov rdx, rax
    .bf_nx:
        add rax, GpuBoEntry.SIZE
        dec ecx
        jnz .bf_lp
        mov rax, rdx
        ret
    .bf_none:
        xor eax, eax
    .bf_ret:
        ret

    // gpu_bo_create(rdi=session, esi=handle, rdx=size, rcx=domains, r8=domain_flags) -> rax=GpuBoEntry* or 0
    gpu_bo_create:
        // Reuse slot if same handle already exists (e.g. handle recycled after close)
        mov r9d, dword [rdi + GpuCapSession.bo_cnt]
        xor r10d, r10d
        lea rax, [rdi + GpuCapSession.bos]
    .bc_scan:
        cmp r10d, r9d
        jae .bc_new
        cmp dword [rax + GpuBoEntry.handle], esi
        je .bc_fill
        add rax, GpuBoEntry.SIZE
        inc r10d
        jmp .bc_scan
    .bc_new:
        cmp r9d, GPU_MAX_BOS
        jae .bc_full
        inc dword [rdi + GpuCapSession.bo_cnt]
    .bc_fill:
        mov dword [rax + GpuBoEntry.handle], esi
        mov qword [rax + GpuBoEntry.size], rdx
        mov qword [rax + GpuBoEntry.domains], rcx
        mov qword [rax + GpuBoEntry.domain_flags], r8
        mov qword [rax + GpuBoEntry.mmap_offset], 0
        mov qword [rax + GpuBoEntry.cpu_va], 0
        mov qword [rax + GpuBoEntry.cpu_len], 0
        mov dword [rax + GpuBoEntry.snap_off], 0
        mov dword [rax + GpuBoEntry.snap_len], 0
        // Determine CPU visibility from domain_flags
        mov r10d, GPU_BO_F_ACTIVE | GPU_BO_F_CPU_VISIBLE
        test r8, drm.AMDGPU_GEM_CREATE_NO_CPU_ACCESS
        jz .bc_setfl
        mov r10d, GPU_BO_F_ACTIVE | GPU_BO_F_UNAVAILABLE
    .bc_setfl:
        mov dword [rax + GpuBoEntry.flags], r10d
        ret
    .bc_full:
        xor eax, eax
        ret

    // gpu_bo_set_mmap_off(rdi=session, esi=handle, rdx=mmap_offset) -> rax=GpuBoEntry* or 0
    gpu_bo_set_mmap_off:
        push rdx
        call gpu_bo_find
        pop rdx
        test rax, rax
        jz .bmo_done
        mov qword [rax + GpuBoEntry.mmap_offset], rdx
    .bmo_done:
        ret

    // gpu_bo_bind_cpu_map(rdi=session, rsi=mmap_offset, rdx=cpu_va, rcx=cpu_len) -> rax=GpuBoEntry* or 0
    gpu_bo_bind_cpu_map:
        mov r8d, dword [rdi + GpuCapSession.bo_cnt]
        test r8d, r8d
        jz .bm_none
        lea rax, [rdi + GpuCapSession.bos]
    .bm_lp:
        test dword [rax + GpuBoEntry.flags], GPU_BO_F_ACTIVE
        jz .bm_nx
        cmp qword [rax + GpuBoEntry.mmap_offset], rsi
        jne .bm_nx
        test rsi, rsi
        jz .bm_nx
        mov qword [rax + GpuBoEntry.cpu_va], rdx
        mov qword [rax + GpuBoEntry.cpu_len], rcx
        or dword [rax + GpuBoEntry.flags], GPU_BO_F_CPU_MAPPED | GPU_BO_F_CPU_VISIBLE
        and dword [rax + GpuBoEntry.flags], ~GPU_BO_F_UNAVAILABLE
        ret
    .bm_nx:
        add rax, GpuBoEntry.SIZE
        dec r8d
        jnz .bm_lp
    .bm_none:
        xor eax, eax
        ret

    // gpu_bo_unbind_cpu_map(rdi=session, rsi=cpu_va) -> rax=1 if unbound, 0 otherwise
    gpu_bo_unbind_cpu_map:
        mov ecx, dword [rdi + GpuCapSession.bo_cnt]
        test ecx, ecx
        jz .bu_none
        lea rdx, [rdi + GpuCapSession.bos]
    .bu_lp:
        test dword [rdx + GpuBoEntry.flags], GPU_BO_F_CPU_MAPPED
        jz .bu_nx
        cmp qword [rdx + GpuBoEntry.cpu_va], rsi
        jne .bu_nx
        mov qword [rdx + GpuBoEntry.cpu_va], 0
        mov qword [rdx + GpuBoEntry.cpu_len], 0
        and dword [rdx + GpuBoEntry.flags], ~GPU_BO_F_CPU_MAPPED
        mov eax, 1
        ret
    .bu_nx:
        add rdx, GpuBoEntry.SIZE
        dec ecx
        jnz .bu_lp
    .bu_none:
        xor eax, eax
        ret

    // gpu_bo_close(rdi=session, esi=handle) -> rax=1 if found, 0 otherwise
    gpu_bo_close:
        call gpu_bo_find
        test rax, rax
        jz .bcl_done
        or dword [rax + GpuBoEntry.flags], GPU_BO_F_CLOSED
        and dword [rax + GpuBoEntry.flags], ~GPU_BO_F_ACTIVE
        mov eax, 1
    .bcl_done:
        ret

    // gpu_va_map(rdi=session, rsi=gpu_va, rdx=size, ecx=bo_handle, r8=bo_offset, r9d=vm_flags) -> rax=GpuVaEntry* or 0
    gpu_va_map:
        mov r10d, dword [rdi + GpuCapSession.va_cnt]
        xor r11d, r11d
        lea rax, [rdi + GpuCapSession.vas]
    .vm_scan:
        cmp r11d, r10d
        jae .vm_new
        cmp dword [rax + GpuVaEntry.active], 0
        je .vm_fill
        cmp qword [rax + GpuVaEntry.gpu_va], rsi
        je .vm_fill
        add rax, GpuVaEntry.SIZE
        inc r11d
        jmp .vm_scan
    .vm_new:
        cmp r10d, GPU_MAX_VAS
        jae .vm_full
        inc dword [rdi + GpuCapSession.va_cnt]
    .vm_fill:
        mov qword [rax + GpuVaEntry.gpu_va], rsi
        mov qword [rax + GpuVaEntry.size], rdx
        mov qword [rax + GpuVaEntry.bo_offset], r8
        mov dword [rax + GpuVaEntry.bo_handle], ecx
        mov dword [rax + GpuVaEntry.vm_flags], r9d
        mov dword [rax + GpuVaEntry.active], 1
        ret
    .vm_full:
        xor eax, eax
        ret

    // gpu_va_unmap(rdi=session, rsi=gpu_va, rdx=size) -> rax=count unmapped
    gpu_va_unmap:
        xor eax, eax
        mov ecx, dword [rdi + GpuCapSession.va_cnt]
        test ecx, ecx
        jz .vu_done
        lea r8, [rdi + GpuCapSession.vas]
    .vu_lp:
        cmp dword [r8 + GpuVaEntry.active], 0
        je .vu_nx
        mov r9, qword [r8 + GpuVaEntry.gpu_va]
        cmp r9, rsi
        jne .vu_nx
        mov dword [r8 + GpuVaEntry.active], 0
        inc eax
    .vu_nx:
        add r8, GpuVaEntry.SIZE
        dec ecx
        jnz .vu_lp
    .vu_done:
        ret

    // gpu_va_lookup(rdi=session, rsi=gpu_va) -> rax=GpuVaEntry* or 0
    // Finds active VA range containing gpu_va (va <= gpu_va < va + size).
    // Falls back to most recent inactive range if no active range matches (post-exit inspection).
    gpu_va_lookup:
        mov ecx, dword [rdi + GpuCapSession.va_cnt]
        test ecx, ecx
        jz .vl_none
        lea rdx, [rdi + GpuCapSession.vas]
        xor r9d, r9d                // fallback inactive match
    .vl_lp:
        mov r8, qword [rdx + GpuVaEntry.gpu_va]
        cmp rsi, r8
        jb .vl_nx
        add r8, qword [rdx + GpuVaEntry.size]
        cmp rsi, r8
        jae .vl_nx
        cmp dword [rdx + GpuVaEntry.active], 0
        jne .vl_hit
        mov r9, rdx
    .vl_nx:
        add rdx, GpuVaEntry.SIZE
        dec ecx
        jnz .vl_lp
        mov rax, r9
        ret
    .vl_hit:
        mov rax, rdx
        ret
    .vl_none:
        xor eax, eax
        ret

    // gpu_ctx_alloc(rdi=session, esi=ctx_id, edx=priority) -> rax=GpuCtxEntry* or 0
    gpu_ctx_alloc:
        mov ecx, dword [rdi + GpuCapSession.ctx_cnt]
        cmp ecx, GPU_MAX_CTXS
        jae .ca_full
        mov eax, ecx
        shl eax, 4                  // * 16 (GpuCtxEntry.SIZE)
        lea r8, [rdi + GpuCapSession.ctxs]
        add rax, r8
        mov dword [rax + GpuCtxEntry.ctx_id], esi
        mov dword [rax + GpuCtxEntry.priority], edx
        mov dword [rax + GpuCtxEntry.active], 1
        inc dword [rdi + GpuCapSession.ctx_cnt]
        ret
    .ca_full:
        xor eax, eax
        ret

    // gpu_ctx_free(rdi=session, esi=ctx_id) -> rax=1 if found, 0 otherwise
    gpu_ctx_free:
        mov ecx, dword [rdi + GpuCapSession.ctx_cnt]
        test ecx, ecx
        jz .cf_none
        lea rdx, [rdi + GpuCapSession.ctxs]
    .cf_lp:
        cmp dword [rdx + GpuCtxEntry.active], 0
        je .cf_nx
        cmp dword [rdx + GpuCtxEntry.ctx_id], esi
        jne .cf_nx
        mov dword [rdx + GpuCtxEntry.active], 0
        mov eax, 1
        ret
    .cf_nx:
        add rdx, GpuCtxEntry.SIZE
        dec ecx
        jnz .cf_lp
    .cf_none:
        xor eax, eax
        ret

    // gpu_submit_alloc(rdi=session, esi=ctx_id, rdx=cpu_enter_ns) -> rax=GpuSubmitEntry* or 0
    gpu_submit_alloc:
        mov ecx, dword [rdi + GpuCapSession.submit_cnt]
        cmp ecx, GPU_MAX_SUBMITS
        jae .sa_full
        imul rax, rcx, GpuSubmitEntry.SIZE
        lea r8, [rdi + GpuCapSession.submits]
        add rax, r8
        mov dword [rax + GpuSubmitEntry.submit_id], ecx
        mov dword [rax + GpuSubmitEntry.ctx_id], esi
        mov qword [rax + GpuSubmitEntry.seq], 0
        mov dword [rax + GpuSubmitEntry.ip_type], 0
        mov dword [rax + GpuSubmitEntry.ip_instance], 0
        mov dword [rax + GpuSubmitEntry.ring], 0
        mov dword [rax + GpuSubmitEntry.bo_list_handle], 0
        mov r9d, dword [rdi + GpuCapSession.ib_cnt]
        mov dword [rax + GpuSubmitEntry.first_ib], r9d
        mov dword [rax + GpuSubmitEntry.num_ibs], 0
        mov dword [rax + GpuSubmitEntry.num_syncobj_in], 0
        mov dword [rax + GpuSubmitEntry.num_syncobj_out], 0
        mov dword [rax + GpuSubmitEntry.num_bo_handles], 0
        mov dword [rax + GpuSubmitEntry.fence_status], dabi.GPU_FENCE_PENDING
        mov qword [rax + GpuSubmitEntry.cpu_enter_ns], rdx
        mov qword [rax + GpuSubmitEntry.cpu_exit_ns], rdx
        mov qword [rax + GpuSubmitEntry.fence_done_ns], 0
        mov qword [rax + GpuSubmitEntry.gpu_eop_va], 0
        mov qword [rax + GpuSubmitEntry.gpu_eop_ts], 0
        mov dword [rax + GpuSubmitEntry.gpu_eop_valid], 0
        mov dword [rax + GpuSubmitEntry.cs_errno], 0
        inc dword [rdi + GpuCapSession.submit_cnt]
        ret
    .sa_full:
        xor eax, eax
        ret

    // gpu_ib_alloc(rdi=session, esi=submit_idx) -> rax=GpuIbRef* or 0
    gpu_ib_alloc:
        mov ecx, dword [rdi + GpuCapSession.ib_cnt]
        cmp ecx, GPU_MAX_IBS
        jae .ia_full
        imul rax, rcx, GpuIbRef.SIZE
        lea r8, [rdi + GpuCapSession.ibs]
        add rax, r8
        mov qword [rax + GpuIbRef.va_start], 0
        mov dword [rax + GpuIbRef.ib_bytes], 0
        mov dword [rax + GpuIbRef.ip_type], 0
        mov dword [rax + GpuIbRef.ip_instance], 0
        mov dword [rax + GpuIbRef.ring], 0
        mov dword [rax + GpuIbRef.ib_flags], 0
        mov dword [rax + GpuIbRef.cap_status], dabi.GPU_CAP_UNAVAILABLE
        mov dword [rax + GpuIbRef.pool_off], 0
        mov dword [rax + GpuIbRef.pool_len], 0
        mov dword [rax + GpuIbRef.submit_idx], esi
        inc dword [rdi + GpuCapSession.ib_cnt]
        ret
    .ia_full:
        xor eax, eax
        ret

    // gpu_pool_append_ib(rdi=session, rsi=src_ptr, rdx=len) -> rax=offset or -1
    gpu_pool_append_ib:
        mov r8, qword [rdi + GpuCapSession.ib_pool_ptr]
        test r8, r8
        jz .pai_fail
        mov r9, qword [rdi + GpuCapSession.ib_pool_used]
        lea rax, [r9 + rdx]
        cmp rax, qword [rdi + GpuCapSession.ib_pool_cap]
        ja .pai_fail
        mov qword [rdi + GpuCapSession.ib_pool_used], rax
        lea rdi, [r8 + r9]
        mov rcx, rdx
        rep movsb
        mov rax, r9
        ret
    .pai_fail:
        mov rax, -1
        ret

    // gpu_pool_append_bo(rdi=session, rsi=src_ptr, rdx=len) -> rax=offset or -1
    gpu_pool_append_bo:
        mov r8, qword [rdi + GpuCapSession.bo_pool_ptr]
        test r8, r8
        jz .pab_fail
        mov r9, qword [rdi + GpuCapSession.bo_pool_used]
        lea rax, [r9 + rdx]
        cmp rax, qword [rdi + GpuCapSession.bo_pool_cap]
        ja .pab_fail
        mov qword [rdi + GpuCapSession.bo_pool_used], rax
        lea rdi, [r8 + r9]
        mov rcx, rdx
        rep movsb
        mov rax, r9
        ret
    .pab_fail:
        mov rax, -1
        ret

    // gpu_submit_mark_fence_done(rdi=session, esi=ctx_id, edx=ip_type, ecx=ring, r8=seq, r9=done_ns) -> rax=GpuSubmitEntry* or 0
    gpu_submit_mark_fence_done:
        mov r10d, dword [rdi + GpuCapSession.submit_cnt]
        test r10d, r10d
        jz .mf_none
        lea rax, [rdi + GpuCapSession.submits]
    .mf_lp:
        cmp dword [rax + GpuSubmitEntry.ctx_id], esi
        jne .mf_nx
        cmp dword [rax + GpuSubmitEntry.ip_type], edx
        jne .mf_nx
        cmp dword [rax + GpuSubmitEntry.ring], ecx
        jne .mf_nx
        cmp qword [rax + GpuSubmitEntry.seq], r8
        jne .mf_nx
        cmp dword [rax + GpuSubmitEntry.fence_status], dabi.GPU_FENCE_SIGNALED
        je .mf_ret
        mov dword [rax + GpuSubmitEntry.fence_status], dabi.GPU_FENCE_SIGNALED
        mov qword [rax + GpuSubmitEntry.fence_done_ns], r9
    .mf_ret:
        ret
    .mf_nx:
        add rax, GpuSubmitEntry.SIZE
        dec r10d
        jnz .mf_lp
    .mf_none:
        xor eax, eax
        ret

    // gpu_cal_add_sample(rdi=session, rsi=c0_ns, rdx=c1_ns, rcx=gpu_tick, r8d=freq_khz, r9d=method) -> rax=GpuCalSample* or 0
    gpu_cal_add_sample:
        mov r10d, dword [rdi + GpuCapSession.cal_cnt]
        cmp r10d, GPU_MAX_CALS
        jae .cs_full
        imul rax, r10, GpuCalSample.SIZE
        lea r11, [rdi + GpuCapSession.cals]
        add rax, r11
        mov qword [rax + GpuCalSample.cpu_before_ns], rsi
        mov qword [rax + GpuCalSample.cpu_after_ns], rdx
        mov qword [rax + GpuCalSample.gpu_tick], rcx
        mov r11, rdx
        sub r11, rsi
        jns .cs_pos
        xor r11d, r11d
    .cs_pos:
        inc r11
        shr r11, 1                  // half_err_ns = ceil((c1 - c0) / 2)
        mov qword [rax + GpuCalSample.half_err_ns], r11
        mov dword [rax + GpuCalSample.freq_khz], r8d
        mov dword [rax + GpuCalSample.method], r9d
        inc dword [rdi + GpuCapSession.cal_cnt]
        ret
    .cs_full:
        xor eax, eax
        ret

    // gpu_cal_get_best(rdi=session, rsi=out_GpuCalSample* or 0) -> rax=GpuCalSample* (narrowest bracket) or 0
    gpu_cal_get_best:
        mov ecx, dword [rdi + GpuCapSession.cal_cnt]
        test ecx, ecx
        jz .cb_none
        lea rdx, [rdi + GpuCapSession.cals]
        mov rax, rdx
        mov r8, qword [rdx + GpuCalSample.half_err_ns]
        dec ecx
        jz .cb_copy
    .cb_lp:
        add rdx, GpuCalSample.SIZE
        mov r9, qword [rdx + GpuCalSample.half_err_ns]
        cmp r9, r8
        jae .cb_nx
        mov r8, r9
        mov rax, rdx
    .cb_nx:
        dec ecx
        jnz .cb_lp
    .cb_copy:
        test rsi, rsi
        jz .cb_ret
        mov r9, qword [rax + 0]
        mov qword [rsi + 0], r9
        mov r9, qword [rax + 8]
        mov qword [rsi + 8], r9
        mov r9, qword [rax + 16]
        mov qword [rsi + 16], r9
        mov r9, qword [rax + 24]
        mov qword [rsi + 24], r9
        mov r9, qword [rax + 32]
        mov qword [rsi + 32], r9
        mov r9, qword [rax + 40]
        mov qword [rsi + 40], r9
    .cb_ret:
        ret
    .cb_none:
        xor eax, eax
        ret

    // gpu_cal_fit(rdi=session) -> rax=1 if valid fit, 0 otherwise
    // Interval-intersection calibration (gpu-live.md §3):
    //   For each sample i with freq_khz > 0:
    //     gpu_ns = (gpu_tick * 1_000_000) / freq_khz
    //     lo_i   = cpu_before_ns - gpu_ns
    //     hi_i   = cpu_after_ns  - gpu_ns
    //   Intersect [lo, hi] across all samples; if lo <= hi:
    //     cal_offset_ns   = lo + (hi - lo) / 2
    //     cal_half_err_ns = (hi - lo + 1) / 2
    //   Otherwise fall back to narrowest single bracket.
    gpu_cal_fit:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi                // session
        mov dword [rbx + GpuCapSession.cal_fit_valid], 0
        mov ecx, dword [rbx + GpuCapSession.cal_cnt]
        test ecx, ecx
        jz .cf_none

        mov r12, 0x8000000000000000 // lo = INT64_MIN
        mov r13, 0x7fffffffffffffff // hi = INT64_MAX
        xor r14d, r14d              // valid_samples = 0
        lea r15, [rbx + GpuCapSession.cals]
    .cf_lp:
        mov r8d, dword [r15 + GpuCalSample.freq_khz]
        test r8d, r8d
        jnz .cf_have_f
        mov r8d, dword [rbx + GpuCapSession.gpu_freq_khz]
        test r8d, r8d
        jz .cf_nx
    .cf_have_f:
        // gpu_ns = (gpu_tick * 1_000_000) / freq_khz (unsigned 128-bit)
        mov rax, qword [r15 + GpuCalSample.gpu_tick]
        mov r9d, 1000000
        mul r9                      // rdx:rax = gpu_tick * 1_000_000
        div r8                      // rax = gpu_ns
        mov r9, qword [r15 + GpuCalSample.cpu_before_ns]
        sub r9, rax                 // lo_i
        mov r10, qword [r15 + GpuCalSample.cpu_after_ns]
        sub r10, rax                // hi_i
        cmp r9, r12
        jle .cf_no_lo
        mov r12, r9
    .cf_no_lo:
        cmp r10, r13
        jge .cf_no_hi
        mov r13, r10
    .cf_no_hi:
        inc r14d
    .cf_nx:
        add r15, GpuCalSample.SIZE
        dec ecx
        jnz .cf_lp

        test r14d, r14d
        jz .cf_none
        cmp r12, r13
        jg .cf_fallback

        // Intersection nonempty: offset = lo + (hi - lo)/2, half_err = (hi - lo + 1)/2
        mov rax, r13
        sub rax, r12                // span = hi - lo >= 0
        mov rdx, rax
        shr rdx, 1
        add rdx, r12                // offset_ns
        mov qword [rbx + GpuCapSession.cal_offset_ns], rdx
        inc rax
        shr rax, 1                  // half_err_ns
        mov qword [rbx + GpuCapSession.cal_half_err_ns], rax
        mov dword [rbx + GpuCapSession.cal_fit_valid], 1
        mov eax, 1
        jmp .cf_ret

    .cf_fallback:
        // Disjoint brackets -> use narrowest single bracket (rdi still holds session)
        xor esi, esi
        call gpu_cal_get_best
        test rax, rax
        jz .cf_none
        mov r8d, dword [rax + GpuCalSample.freq_khz]
        test r8d, r8d
        jnz .cf_fb_f
        mov r8d, dword [rbx + GpuCapSession.gpu_freq_khz]
        test r8d, r8d
        jz .cf_none
    .cf_fb_f:
        mov r9, qword [rax + GpuCalSample.cpu_before_ns]
        add r9, qword [rax + GpuCalSample.cpu_after_ns]
        shr r9, 1                   // mid_ns
        mov r10, qword [rax + GpuCalSample.half_err_ns]
        mov rax, qword [rax + GpuCalSample.gpu_tick]
        mov r11d, 1000000
        mul r11
        div r8
        sub r9, rax                 // offset_ns = mid_ns - gpu_ns
        mov qword [rbx + GpuCapSession.cal_offset_ns], r9
        mov qword [rbx + GpuCapSession.cal_half_err_ns], r10
        mov dword [rbx + GpuCapSession.cal_fit_valid], 1
        mov eax, 1
        jmp .cf_ret

    .cf_none:
        xor eax, eax
    .cf_ret:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_cal_gpu_to_cpu_ns(rdi=GpuCalSample*, rsi=gpu_ts) -> rax=estimated cpu_ns (0 if freq_khz==0)
    // Uses integer rational math: cpu_ns = mid_ns + ((gpu_ts - cal_gpu_tick) * 1_000_000) / freq_khz
    gpu_cal_gpu_to_cpu_ns:
        mov r8d, dword [rdi + GpuCalSample.freq_khz]
        test r8d, r8d
        jz .gtc_zero
        mov r9, qword [rdi + GpuCalSample.cpu_before_ns]
        add r9, qword [rdi + GpuCalSample.cpu_after_ns]
        shr r9, 1                   // mid_ns = (c0 + c1) / 2
        mov rax, rsi
        sub rax, qword [rdi + GpuCalSample.gpu_tick]
        mov ecx, 1000000
        imul rcx                    // signed 128-bit rdx:rax = delta_ticks * 1_000_000
        idiv r8                     // rax = delta_ns
        add rax, r9
        ret
    .gtc_zero:
        xor eax, eax
        ret

    // gpu_kfd_record_acquire_vm(rdi=GpuCapSession*, esi=gpu_id, rdx=ioctl_ret) -> rax=1 if recorded ok, 0 if failed/ignored
    // Records positive ptrace syscall-exit evidence of AMDKFD_IOC_ACQUIRE_VM (ret == 0) per gpu_id.
    gpu_kfd_record_acquire_vm:
        test rdx, rdx
        jnz .kfd_acq_fail
        test esi, esi
        jz .kfd_acq_zero
        mov ecx, dword [rdi + GpuCapSession.kfd_acq_count]
        xor r8d, r8d
    .kfd_acq_dup:
        cmp r8d, ecx
        jae .kfd_acq_add
        cmp dword [rdi + GpuCapSession.kfd_acq_gpu_ids + r8 * 4], esi
        je .kfd_acq_ok
        inc r8d
        jmp .kfd_acq_dup
    .kfd_acq_add:
        cmp ecx, GPU_MAX_KFD_NODES
        jae .kfd_acq_ok
        mov dword [rdi + GpuCapSession.kfd_acq_gpu_ids + rcx * 4], esi
        inc ecx
        mov dword [rdi + GpuCapSession.kfd_acq_count], ecx
    .kfd_acq_ok:
        mov eax, 1
        ret
    .kfd_acq_fail:
        inc dword [rdi + GpuCapSession.kfd_acq_fail_cnt]
    .kfd_acq_zero:
        xor eax, eax
        ret

    // gpu_ib_resolver(rdi=GpuCapSession*, rsi=gpu_va, rdx=size_bytes, rcx=Pm4IbSpan*) -> rax=1/0
    // Callback for pm4_decode_stream to follow INDIRECT_BUFFER chains through captured VA map + BO/IB pools.
    gpu_ib_resolver:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi                // session
        mov r12, rsi                // gpu_va
        mov r13, rdx                // size_bytes
        mov r14, rcx                // Pm4IbSpan*

        // 1. First check captured IB refs directly (exact VA match or inside captured IB span)
        mov ecx, dword [rbx + GpuCapSession.ib_cnt]
        test ecx, ecx
        jz .res_try_bo
        lea r8, [rbx + GpuCapSession.ibs]
    .res_ib_lp:
        cmp dword [r8 + GpuIbRef.cap_status], dabi.GPU_CAP_UNAVAILABLE
        je .res_ib_nx
        mov r9, qword [r8 + GpuIbRef.va_start]
        cmp r12, r9
        jb .res_ib_nx
        mov r10, r12
        sub r10, r9                 // off inside IB
        mov eax, dword [r8 + GpuIbRef.pool_len]
        cmp r10, rax
        jae .res_ib_nx
        sub rax, r10                // remaining bytes in captured IB
        mov r11d, dword [r8 + GpuIbRef.pool_off]
        add r11, qword [rbx + GpuCapSession.ib_pool_ptr]
        add r11, r10
        mov qword [r14 + pm4.Pm4IbSpan.ptr], r11
        mov qword [r14 + pm4.Pm4IbSpan.len], rax
        mov eax, 1
        jmp .res_done
    .res_ib_nx:
        add r8, GpuIbRef.SIZE
        dec ecx
        jnz .res_ib_lp

    .res_try_bo:
        // 2. Lookup gpu_va in VA map -> BO -> captured BO snapshot pool
        mov rdi, rbx
        mov rsi, r12
        call gpu_va_lookup
        test rax, rax
        jz .res_fail
        mov r9, r12
        sub r9, qword [rax + GpuVaEntry.gpu_va]
        add r9, qword [rax + GpuVaEntry.bo_offset]   // byte offset in BO
        mov esi, dword [rax + GpuVaEntry.bo_handle]
        mov rdi, rbx
        call gpu_bo_find
        test rax, rax
        jz .res_fail
        test dword [rax + GpuBoEntry.flags], GPU_BO_F_HAS_SNAP
        jz .res_fail
        mov ecx, dword [rax + GpuBoEntry.snap_len]
        cmp r9, rcx
        jae .res_fail
        sub rcx, r9                 // available bytes
        mov edx, dword [rax + GpuBoEntry.snap_off]
        add rdx, qword [rbx + GpuCapSession.bo_pool_ptr]
        add rdx, r9
        mov qword [r14 + pm4.Pm4IbSpan.ptr], rdx
        mov qword [r14 + pm4.Pm4IbSpan.len], rcx
        mov eax, 1
        jmp .res_done

    .res_fail:
        xor eax, eax
    .res_done:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_scan_ib_for_eop_ts(rdi=ib_bytes_ptr, rsi=ib_bytes_len) -> rax=gpu_va or 0
    // Scans AMD PM4 Type-3 stream for PKT3_RELEASE_MEM (opcode 0x49) with data_sel==3 (timestamp, bits 31:29 of word 1).
    // Returns the last EOP timestamp destination GPU VA found (word2=addr_lo, word3=addr_hi).
    gpu_scan_ib_for_eop_ts:
        xor eax, eax
        test rdi, rdi
        jz .sc_done
        xor ecx, ecx                // byte offset = 0
    .sc_lp:
        lea r10, [rcx + 4]
        cmp r10, rsi
        ja .sc_done
        mov edx, dword [rdi + rcx]
        mov r8d, edx
        shr r8d, 30
        cmp r8d, 2
        je .sc_t2
        cmp r8d, 3
        jne .sc_done
        // Type-3: header-only NOP check
        cmp edx, 0xffff1000
        je .sc_t2
        mov r9d, edx
        shr r9d, 16
        and r9d, 0x3fff
        inc r9d                     // payload dwords = count + 1
        lea r10, [rcx + r9*4 + 4]   // next byte offset
        cmp r10, rsi
        ja .sc_done
        // Check opcode == 0x49 (PKT3_RELEASE_MEM) and payload >= 6 dwords
        mov r8d, edx
        shr r8d, 8
        and r8d, 0xff
        cmp r8d, 0x49
        jne .sc_next
        cmp r9d, 6
        jb .sc_next
        // word 1 (payload[1] = ib[off+8]): bits 31:29 == data_sel (3 = SEND_GPU_CLOCK_COUNTER)
        mov r8d, dword [rdi + rcx + 8]
        shr r8d, 29
        cmp r8d, 3
        jne .sc_next
        // word 2 (ib[off+12]) = addr_lo, word 3 (ib[off+16]) = addr_hi
        mov eax, dword [rdi + rcx + 12]
        mov edx, dword [rdi + rcx + 16]
        shl rdx, 32
        or rax, rdx
    .sc_next:
        mov rcx, r10
        jmp .sc_lp
    .sc_t2:
        add rcx, 4
        jmp .sc_lp
    .sc_done:
        ret
end
end
