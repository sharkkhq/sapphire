// tools/defogger/target/linux/drm_abi.asm — Layer 0: Linux DRM/AMDGPU/MSM/DXG capture ABI & driver hooks
// Zero bytes emitted on import. Dependencies: std/abi/drm.asm.

import "../../../../std/abi/drm.asm" as drm

// ---- Linux x86-64 Syscall Numbers (for ptrace syscall-stop dispatch) ----
SYS_OPEN             = 2
SYS_CLOSE            = 3
SYS_MMAP             = 9
SYS_MUNMAP           = 11
SYS_IOCTL            = 16
SYS_DUP              = 32
SYS_DUP2             = 33
SYS_FCNTL            = 72
SYS_CLOCK_GETTIME    = 228
SYS_OPENAT           = 257
SYS_DUP3             = 292
SYS_PIDFD_OPEN       = 434
SYS_PIDFD_GETFD      = 438

// ---- ptrace Syscall Tracing ----
PTRACE_SYSCALL       = 24
CLOCK_MONOTONIC      = 1

// ---- Additional DRM / AMDGPU ioctl Numbers ----
// Legacy 40-byte GEM_VA ioctl encoding (older kernels/userspace)
DRM_IOCTL_AMDGPU_GEM_VA_40 = (drm.IOC_WRITE << drm.IOC_DIRSHIFT) | (40 << drm.IOC_SIZESHIFT) | (drm.DRM_IOCTL_BASE << drm.IOC_TYPESHIFT) | (drm.DRM_COMMAND_BASE + 0x08)
assert DRM_IOCTL_AMDGPU_GEM_VA_40 == 0x40286448

// PRIME dma-buf ioctls
DRM_IOCTL_PRIME_HANDLE_TO_FD = (drm.IOC_READWRITE << drm.IOC_DIRSHIFT) | (12 << drm.IOC_SIZESHIFT) | (drm.DRM_IOCTL_BASE << drm.IOC_TYPESHIFT) | 0x2d
DRM_IOCTL_PRIME_FD_TO_HANDLE = (drm.IOC_READWRITE << drm.IOC_DIRSHIFT) | (12 << drm.IOC_SIZESHIFT) | (drm.DRM_IOCTL_BASE << drm.IOC_TYPESHIFT) | 0x2e
assert DRM_IOCTL_PRIME_HANDLE_TO_FD == 0xc00c642d
assert DRM_IOCTL_PRIME_FD_TO_HANDLE == 0xc00c642e

// Additional AMDGPU CS chunk IDs (upstream UAPI)
AMDGPU_CHUNK_ID_SYNCOBJ_TIMELINE_WAIT   = 0x09
AMDGPU_CHUNK_ID_SYNCOBJ_TIMELINE_SIGNAL = 0x0a

// AMDGPU CS fence chunk (16 bytes: handle u32, offset u32, ...)
struct DrmAmdgpuCsChunkFence
    handle: u32
    offset: u32
end
assert DrmAmdgpuCsChunkFence.SIZE == 8

// Linux timespec (16 bytes)
struct Timespec
    tv_sec:  i64
    tv_nsec: i64
end
assert Timespec.SIZE == 16

// Linux iovec (16 bytes) for process_vm_readv
struct Iovec
    iov_base: u64
    iov_len:  u64
end
assert Iovec.SIZE == 16

// ---- Portable GPU Driver Kind ----
GPU_DRV_UNKNOWN = 0
GPU_DRV_AMDGPU  = 1
GPU_DRV_MSM     = 2
GPU_DRV_DXG     = 3
GPU_DRV_KFD     = 4

// ---- Portable Driver Hook Vtable (design hooks for amdgpu, msm/Adreno, dxg) ----
// Each backend implements:
//   on_ioctl_enter(session=rdi, tid_slot=rsi, req=rdx, arg_ptr=rcx, enter_ns=r8) -> rax (0=ok, <0=err)
//   on_ioctl_exit(session=rdi, tid_slot=rsi, ret_val=rdx, exit_ns=rcx) -> rax
//   poll_fence(session=rdi, submit_idx=rsi, now_ns=rdx) -> rax (1=signaled, 0=busy, <0=unavail)
//   query_timestamp(session=rdi, out_c0=rsi, out_c1=rdx, out_gpu_ts=rcx) -> rax (0=ok, <0=unavail)
struct GpuDriverHooks
    driver_kind:     u32        // +0  GPU_DRV_*
    vendor_id:       u32        // +4  KHD_VENDOR_*
    default_gen:     u32        // +8  KHD_GEN_*
    flags:           u32        // +12
    on_ioctl_enter:  u64        // +16 fn pointer
    on_ioctl_exit:   u64        // +24 fn pointer
    poll_fence:      u64        // +32 fn pointer
    query_timestamp: u64        // +40 fn pointer
end
assert GpuDriverHooks.SIZE == 48

// ---- KTR Clock & Source Constants for GPU Capture ----
GPU_KTR_SOURCE_ID     = 0x00004750      // 'GP'
GPU_KTR_CLOCK_MONO    = 1               // CLOCK_MONOTONIC (ns)
GPU_KTR_CLOCK_GPU_TS  = 2               // GPU hardware timestamp counter (ticks)
GPU_CAL_METHOD_INFO_TS = 1              // AMDGPU_INFO_TIMESTAMP bracketed by CLOCK_MONOTONIC
GPU_CAL_METHOD_TRACEE  = 2              // Observed tracee AMDGPU_INFO_TIMESTAMP ioctl

// ---- Evidence / Capture Status ----
GPU_CAP_EXACT         = 0               // Captured directly from tracee CPU mapping
GPU_CAP_UNAVAILABLE   = 1               // BO not CPU-visible (NO_CPU_ACCESS or unmapped)
GPU_CAP_TRUNCATED     = 2               // Clamped to IB/BO capture pool limit

GPU_FENCE_PENDING     = 0
GPU_FENCE_SIGNALED    = 1               // Confirmed via WAIT_CS status=0 or SYNCOBJ_WAIT
GPU_FENCE_UNOBSERVED  = 2               // Trace ended without observing fence completion

// ---- Offline Ioctl Transcript Binary Format ("KGPU" v1) ----
// Header (16 bytes): magic="KGPU" (0x5550474b), version=1, driver_kind, record_count
// Each record: GpuTranscriptRec (64 bytes) + payload_bytes (optional)
GPU_TRANSCRIPT_MAGIC  = 0x5550474b      // "KGPU"
GPU_TRANSCRIPT_VER    = 1

TREC_OPEN             = 1               // arg0=fd, arg1=driver_kind
TREC_CTX              = 2               // arg0=op, arg1=ctx_id, arg2=priority
TREC_GEM_CREATE       = 3               // arg0=handle, arg1=size, arg2=domains, arg3=domain_flags
TREC_GEM_MMAP         = 4               // arg0=handle, arg1=mmap_offset
TREC_MMAP             = 5               // arg0=mmap_offset, arg1=cpu_va, arg2=len
TREC_GEM_VA           = 6               // arg0=handle, arg1=op, arg2=gpu_va, arg3=size, arg4=bo_off, arg5=flags
TREC_CS_SUBMIT        = 7               // arg0=ctx_id, arg1=seq, arg2=ip_type, arg3=ring, arg4=ib_va, arg5=ib_bytes; payload=IB dwords
TREC_WAIT_CS          = 8               // arg0=ctx_id, arg1=seq, arg2=ip_type, arg3=ring, arg4=status(0=done,1=busy)
TREC_INFO_DEV         = 9               // arg0=device_id, arg1=family, arg2=gpu_counter_freq_khz, arg3=cu_active
TREC_INFO_TS          = 10              // arg0=gpu_ts, arg1=enter_ns, arg2=exit_ns
TREC_BO_DATA          = 11              // arg0=handle, arg1=bo_offset; payload=BO bytes (for offline nested IB / EOP TS)
TREC_GEM_CLOSE        = 12              // arg0=handle
TREC_SYNCOBJ_WAIT     = 13              // arg0=handle, arg1=flags, arg2=ret_val
TREC_RAW_IOCTL        = 14              // arg0=ioctl_req, arg1=ret_val, arg2=enter_len, arg3=exit_len, arg4=arg_va; payload=enter+exit+subbufs

struct GpuTranscriptHdr
    magic:        u32                   // +0  GPU_TRANSCRIPT_MAGIC
    version:      u32                   // +4  1
    driver_kind:  u32                   // +8  GPU_DRV_*
    rec_count:    u32                   // +12
end
assert GpuTranscriptHdr.SIZE == 16

struct GpuTranscriptRec
    rec_type:     u32                   // +0  TREC_*
    payload_len:  u32                   // +4  trailing byte length
    enter_ns:     u64                   // +8  CLOCK_MONOTONIC ns at entry
    exit_ns:      u64                   // +16 CLOCK_MONOTONIC ns at exit
    arg0:         u64                   // +24
    arg1:         u64                   // +32
    arg2:         u64                   // +40
    arg3:         u64                   // +48
    arg4:         u64                   // +56
    arg5:         u64                   // +64
end
assert GpuTranscriptRec.SIZE == 72

// Offline memory context passed via GpuTidState.arg4 when tid == 0 (64 bytes)
struct GpuOfflineMemCtx
    arg_va:       u64                   // +0  synthetic tracee pointer for ioctl arg struct
    enter_ptr:    u64                   // +8  local pointer to enter struct bytes
    enter_len:    u64                   // +16 byte length of enter struct
    exit_ptr:     u64                   // +24 local pointer to exit struct bytes
    exit_len:     u64                   // +32 byte length of exit struct
    aux_ptr:      u64                   // +40 local pointer to GpuRawSubBuf stream
    aux_len:      u64                   // +48 byte length of GpuRawSubBuf stream
    is_exit:      u32                   // +56 0=enter phase, 1=exit phase
    _pad0:        u32                   // +60
end
assert GpuOfflineMemCtx.SIZE == 64

// Sub-buffer header inside TREC_RAW_IOCTL trailing aux region (16 bytes)
struct GpuRawSubBuf
    remote_va:    u64                   // +0  synthetic tracee pointer address
    byte_len:     u32                   // +8  data length immediately following this header
    _pad0:        u32                   // +12
end
assert GpuRawSubBuf.SIZE == 16
