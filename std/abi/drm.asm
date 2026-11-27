// std/abi/drm.asm — Layer 0: Linux DRM + MSM (Adreno) / AMDGPU / Intel Xe uAPI (0 bytes emitted)
// Dependencies: none (strictly Layer 0, verified against /usr/include/drm/*.h)

// ---- Linux Generic ioctl Constants (self-contained Layer 0) ----
IOC_WRITE     = 1
IOC_READ      = 2
IOC_READWRITE = 3
IOC_TYPESHIFT = 8
IOC_SIZESHIFT = 16
IOC_DIRSHIFT  = 30

DRM_IOCTL_BASE      = 0x64   // 'd'
DRM_COMMAND_BASE    = 0x40
DRM_COMMAND_END     = 0xa0

// ============================================================================
// Core DRM Structs & IOCTLs (<drm/drm.h>)
// ============================================================================

struct DrmVersion
    version_major: i32
    version_minor: i32
    version_patch: i32
    _pad0:         u32
    name_len:      u64
    name:          u64
    date_len:      u64
    date:          u64
    desc_len:      u64
    desc:          u64
end
assert DrmVersion.SIZE == 64
assert DrmVersion.name_len == 16
assert DrmVersion.desc == 56

struct DrmGetCap
    capability: u64
    value:      u64
end
assert DrmGetCap.SIZE == 16

struct DrmGemClose
    handle: u32
    pad:    u32
end
assert DrmGemClose.SIZE == 8

struct DrmSyncobjCreate
    handle: u32
    flags:  u32
end
assert DrmSyncobjCreate.SIZE == 8

struct DrmSyncobjDestroy
    handle: u32
    pad:    u32
end
assert DrmSyncobjDestroy.SIZE == 8

struct DrmSyncobjWait
    handles:          u64
    timeout_nsec:     i64
    count_handles:    u32
    flags:            u32
    first_signaled:   u32
    pad:              u32
    deadline_nsec:    u64
end
assert DrmSyncobjWait.SIZE == 40

DRM_SYNCOBJ_CREATE_SIGNALED = 1
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_ALL        = 1
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_FOR_SUBMIT = 2
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_AVAILABLE  = 4

DRM_IOCTL_VERSION         = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmVersion.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x00
DRM_IOCTL_GEM_CLOSE       = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmGemClose.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x09
DRM_IOCTL_GET_CAP         = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmGetCap.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x0c
DRM_IOCTL_SYNCOBJ_CREATE  = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjCreate.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xbf
DRM_IOCTL_SYNCOBJ_DESTROY = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjDestroy.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xc0
DRM_IOCTL_SYNCOBJ_WAIT    = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjWait.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xc3

assert DRM_IOCTL_VERSION         == 0xc0406400
assert DRM_IOCTL_GEM_CLOSE       == 0x40086409
assert DRM_IOCTL_GET_CAP         == 0xc010640c
assert DRM_IOCTL_SYNCOBJ_CREATE  == 0xc00864bf
assert DRM_IOCTL_SYNCOBJ_DESTROY == 0xc00864c0
assert DRM_IOCTL_SYNCOBJ_WAIT    == 0xc02864c3

// ============================================================================
// Qualcomm Adreno MSM DRM uAPI (<drm/msm_drm.h>)
// ============================================================================

MSM_PIPE_NONE = 0x00
MSM_PIPE_2D0  = 0x01
MSM_PIPE_2D1  = 0x02
MSM_PIPE_3D0  = 0x10

MSM_PARAM_GPU_ID           = 0x01
MSM_PARAM_GMEM_SIZE        = 0x02
MSM_PARAM_CHIP_ID          = 0x03
MSM_PARAM_MAX_FREQ         = 0x04
MSM_PARAM_TIMESTAMP        = 0x05
MSM_PARAM_GMEM_BASE        = 0x06
MSM_PARAM_PRIORITIES       = 0x07
MSM_PARAM_FAULTS           = 0x09
MSM_PARAM_VA_START         = 0x0e
MSM_PARAM_VA_SIZE          = 0x0f
MSM_PARAM_HIGHEST_BANK_BIT = 0x10
MSM_PARAM_RAYTRACING       = 0x11
MSM_PARAM_EN_VM_BIND       = 0x16

MSM_BO_GPU_READONLY = 0x00000002
MSM_BO_CACHED       = 0x00010000
MSM_BO_WC           = 0x00020000
MSM_BO_UNCACHED     = 0x00040000

MSM_INFO_GET_OFFSET = 0
MSM_INFO_GET_IOVA   = 1
MSM_INFO_SET_NAME   = 2
MSM_INFO_GET_NAME   = 3
MSM_INFO_SET_IOVA   = 4

MSM_SUBMIT_BO_READ  = 0x0001
MSM_SUBMIT_BO_WRITE = 0x0002
MSM_SUBMIT_CMD_BUF  = 0x0001
MSM_SUBMIT_CMD_IB_TARGET_BUF = 0x0002

struct DrmMsmParam
    pipe:  u32
    param: u32
    value: u64
    len:   u32
    pad:   u32
end
assert DrmMsmParam.SIZE == 24
assert DrmMsmParam.value == 8
assert DrmMsmParam.len == 16

struct DrmMsmGemNew
    size:   u64
    flags:  u32
    handle: u32
end
assert DrmMsmGemNew.SIZE == 16

struct DrmMsmGemInfo
    handle: u32
    info:   u32
    value:  u64
    len:    u32
    pad:    u32
end
assert DrmMsmGemInfo.SIZE == 24

struct DrmMsmGemSubmitBo
    flags:    u32
    handle:   u32
    presumed: u64
end
assert DrmMsmGemSubmitBo.SIZE == 16

struct DrmMsmGemSubmitCmd
    type:          u32
    submit_idx:    u32
    submit_offset: u32
    size:          u32
    pad:           u32
    nr_relocs:     u32
    relocs:        u64
end
assert DrmMsmGemSubmitCmd.SIZE == 32

struct DrmMsmGemSubmit
    flags:          u32
    fence:          u32
    nr_bos:         u32
    nr_cmds:        u32
    bos:            u64
    cmds:           u64
    fence_fd:       i32
    queueid:        u32
    in_syncobjs:    u64
    out_syncobjs:   u64
    nr_in_syncobjs: u32
    nr_out_syncobjs: u32
    syncobj_stride: u32
    _pad0:          u32
end
assert DrmMsmGemSubmit.SIZE == 72
assert DrmMsmGemSubmit.bos == 16
assert DrmMsmGemSubmit.cmds == 24
assert DrmMsmGemSubmit.queueid == 36
assert DrmMsmGemSubmit.syncobj_stride == 64

struct DrmMsmWaitFence
    fence:   u32
    flags:   u32
    tv_sec:  i64
    tv_nsec: i64
    queueid: u32
    _pad0:   u32
end
assert DrmMsmWaitFence.SIZE == 32

struct DrmMsmSubmitqueue
    flags: u32
    prio:  u32
    id:    u32
end
assert DrmMsmSubmitqueue.SIZE == 12

DRM_IOCTL_MSM_GET_PARAM         = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmMsmParam.SIZE       << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x00)
DRM_IOCTL_MSM_GEM_NEW           = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmMsmGemNew.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x02)
DRM_IOCTL_MSM_GEM_INFO          = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmMsmGemInfo.SIZE     << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x03)
DRM_IOCTL_MSM_GEM_SUBMIT        = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmMsmGemSubmit.SIZE   << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x06)
DRM_IOCTL_MSM_WAIT_FENCE        = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmMsmWaitFence.SIZE   << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x07)
DRM_IOCTL_MSM_SUBMITQUEUE_NEW   = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmMsmSubmitqueue.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x0a)
DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE = (IOC_WRITE     << IOC_DIRSHIFT) | (4                      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x0b)

assert DRM_IOCTL_MSM_GET_PARAM         == 0xc0186440
assert DRM_IOCTL_MSM_GEM_NEW           == 0xc0106442
assert DRM_IOCTL_MSM_GEM_INFO          == 0xc0186443
assert DRM_IOCTL_MSM_GEM_SUBMIT        == 0xc0486446
assert DRM_IOCTL_MSM_WAIT_FENCE        == 0x40206447
assert DRM_IOCTL_MSM_SUBMITQUEUE_NEW   == 0xc00c644a
assert DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE == 0x4004644b

// ============================================================================
// AMD AMDGPU DRM uAPI (<drm/amdgpu_drm.h>)
// ============================================================================

AMDGPU_GEM_DOMAIN_CPU  = 0x1
AMDGPU_GEM_DOMAIN_GTT  = 0x2
AMDGPU_GEM_DOMAIN_VRAM = 0x4
AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED = 1
AMDGPU_VA_OP_MAP       = 1
AMDGPU_VA_OP_UNMAP     = 2
AMDGPU_VM_PAGE_READABLE   = 1 << 1
AMDGPU_VM_PAGE_WRITEABLE  = 1 << 2
AMDGPU_VM_PAGE_EXECUTABLE = 1 << 3
AMDGPU_CTX_OP_ALLOC_CTX   = 1
AMDGPU_CTX_OP_FREE_CTX    = 2
AMDGPU_CHUNK_ID_IB        = 0x01
AMDGPU_HW_IP_GFX          = 0
AMDGPU_HW_IP_COMPUTE      = 1
AMDGPU_HW_IP_DMA          = 2

struct DrmAmdgpuGemCreateIn
    bo_size:        u64
    alignment:      u64
    domains:        u64
    domain_flags:   u64
end
assert DrmAmdgpuGemCreateIn.SIZE == 32

struct DrmAmdgpuGemVa
    handle:          u32
    _pad:            u32
    operation:       u32
    flags:           u32
    va_address:      u64
    offset_in_bo:    u64
    map_size:        u64
    vm_timeline_point: u64
    vm_timeline_syncobj_out: u32
    num_syncobj_handles:     u32
    input_fence_syncobj_handles: u64
end
assert DrmAmdgpuGemVa.SIZE == 64

struct DrmAmdgpuCsChunk
    chunk_id:   u32
    length_dw:  u32
    chunk_data: u64
end
assert DrmAmdgpuCsChunk.SIZE == 16

struct DrmAmdgpuCsChunkIb
    _pad:        u32
    flags:       u32
    va_start:    u64
    ib_bytes:    u32
    ip_type:     u32
    ip_instance: u32
    ring:        u32
end
assert DrmAmdgpuCsChunkIb.SIZE == 32

DRM_IOCTL_AMDGPU_GEM_CREATE = (IOC_READWRITE << IOC_DIRSHIFT) | (32 << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x00)
DRM_IOCTL_AMDGPU_GEM_MMAP   = (IOC_READWRITE << IOC_DIRSHIFT) | (8  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x01)
DRM_IOCTL_AMDGPU_CTX        = (IOC_READWRITE << IOC_DIRSHIFT) | (16 << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x02)
DRM_IOCTL_AMDGPU_CS         = (IOC_READWRITE << IOC_DIRSHIFT) | (24 << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x04)
DRM_IOCTL_AMDGPU_INFO       = (IOC_WRITE     << IOC_DIRSHIFT) | (32 << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x05)
DRM_IOCTL_AMDGPU_GEM_VA     = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmAmdgpuGemVa.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x08)

assert DRM_IOCTL_AMDGPU_GEM_CREATE == 0xc0206440
assert DRM_IOCTL_AMDGPU_GEM_MMAP   == 0xc0086441
assert DRM_IOCTL_AMDGPU_CTX        == 0xc0106442
assert DRM_IOCTL_AMDGPU_CS         == 0xc0186444
assert DRM_IOCTL_AMDGPU_INFO       == 0x40206445
assert DRM_IOCTL_AMDGPU_GEM_VA     == 0x40406448

// ============================================================================
// Intel Xe DRM uAPI (<drm/xe_drm.h>)
// ============================================================================

DRM_IOCTL_XE_DEVICE_QUERY       = (IOC_READWRITE << IOC_DIRSHIFT) | (40  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x00)
DRM_IOCTL_XE_GEM_CREATE         = (IOC_READWRITE << IOC_DIRSHIFT) | (56  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x01)
DRM_IOCTL_XE_GEM_MMAP_OFFSET    = (IOC_READWRITE << IOC_DIRSHIFT) | (40  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x02)
DRM_IOCTL_XE_VM_CREATE          = (IOC_READWRITE << IOC_DIRSHIFT) | (32  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x03)
DRM_IOCTL_XE_VM_DESTROY         = (IOC_WRITE     << IOC_DIRSHIFT) | (24  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x04)
DRM_IOCTL_XE_VM_BIND            = (IOC_WRITE     << IOC_DIRSHIFT) | (136 << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x05)
DRM_IOCTL_XE_EXEC_QUEUE_CREATE  = (IOC_READWRITE << IOC_DIRSHIFT) | (48  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x06)
DRM_IOCTL_XE_EXEC_QUEUE_DESTROY = (IOC_WRITE     << IOC_DIRSHIFT) | (24  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x07)
DRM_IOCTL_XE_EXEC               = (IOC_WRITE     << IOC_DIRSHIFT) | (56  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x09)

assert DRM_IOCTL_XE_DEVICE_QUERY       == 0xc0286440
assert DRM_IOCTL_XE_GEM_CREATE         == 0xc0386441
assert DRM_IOCTL_XE_GEM_MMAP_OFFSET    == 0xc0286442
assert DRM_IOCTL_XE_VM_CREATE          == 0xc0206443
assert DRM_IOCTL_XE_VM_DESTROY         == 0x40186444
assert DRM_IOCTL_XE_VM_BIND            == 0x40886445
assert DRM_IOCTL_XE_EXEC_QUEUE_CREATE  == 0xc0306446
assert DRM_IOCTL_XE_EXEC_QUEUE_DESTROY == 0x40186447
assert DRM_IOCTL_XE_EXEC               == 0x40386449
