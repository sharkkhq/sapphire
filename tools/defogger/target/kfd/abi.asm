// tools/defogger/target/kfd/abi.asm — Linux AMDKFD 1.23 UAPI & GFX10.3 CWSR ABI (0 bytes emitted)
// Sources:
//   - Linux 7.2.15 include/uapi/linux/kfd_ioctl.h (KFD_IOCTL_MAJOR_VERSION=1, MINOR=23)
//   - Linux 7.2.15 include/uapi/linux/kfd_sysfs.h
//   - Linux drivers/gpu/drm/amd/amdkfd/cwsr_trap_handler_gfx10.asm (CHIP_SIENNA_CICHLID / GFX10.3)
//   - ROCm/ROCdbgapi src/architecture.cpp (gfx10_architecture_t::cwsr_record_t) & src/queue.cpp

import "std/abi/linux.asm" as sys

if_arch x86
    bits 64
end

// ---- KFD ioctl encoding ('K' = 0x4B) ----
AMDKFD_IOCTL_BASE = 0x4B

// Exact verified ioctl request numbers for KFD 1.23 (x86-64 Linux)
AMDKFD_IOC_GET_VERSION               = 0x80084B01 // _IOR('K', 0x01, 8)
AMDKFD_IOC_CREATE_QUEUE              = 0xC0604B02 // _IOWR('K', 0x02, 96)
AMDKFD_IOC_DESTROY_QUEUE             = 0xC0084B03 // _IOWR('K', 0x03, 8)
AMDKFD_IOC_SET_MEMORY_POLICY         = 0x40204B04 // _IOW('K', 0x04, 32)
AMDKFD_IOC_GET_CLOCK_COUNTERS        = 0xC0284B05 // _IOWR('K', 0x05, 40)
AMDKFD_IOC_SET_TRAP_HANDLER          = 0x40184B13 // _IOW('K', 0x13, 24)
AMDKFD_IOC_GET_PROCESS_APERTURES_NEW = 0xC0104B14 // _IOWR('K', 0x14, 16)
AMDKFD_IOC_ACQUIRE_VM                = 0x40084B15 // _IOW('K', 0x15, 8)
AMDKFD_IOC_ALLOC_MEMORY_OF_GPU       = 0xC0284B16 // _IOWR('K', 0x16, 40)
AMDKFD_IOC_FREE_MEMORY_OF_GPU        = 0x40084B17 // _IOW('K', 0x17, 8)
AMDKFD_IOC_MAP_MEMORY_TO_GPU         = 0xC0184B18 // _IOWR('K', 0x18, 24)
AMDKFD_IOC_UNMAP_MEMORY_FROM_GPU     = 0xC0184B19 // _IOWR('K', 0x19, 24)
AMDKFD_IOC_GET_QUEUE_WAVE_STATE      = 0xC0184B1B // _IOWR('K', 0x1B, 24)
AMDKFD_IOC_RUNTIME_ENABLE            = 0xC0104B25 // _IOWR('K', 0x25, 16)
AMDKFD_IOC_DBG_TRAP                  = 0xC0204B26 // _IOWR('K', 0x26, 32)
AMDKFD_IOC_PROFILER                  = 0xC0104B28 // _IOWR('K', 0x28, 16)

// ---- Queue types ----
KFD_IOC_QUEUE_TYPE_COMPUTE          = 0
KFD_IOC_QUEUE_TYPE_SDMA             = 1
KFD_IOC_QUEUE_TYPE_COMPUTE_AQL      = 2

KFD_MAX_QUEUE_PERCENTAGE            = 100
KFD_MAX_QUEUE_PRIORITY              = 15
KFD_MIN_QUEUE_RING_SIZE             = 1024

// ---- Memory allocation flags ----
KFD_IOC_ALLOC_MEM_FLAGS_VRAM          = 1 << 0
KFD_IOC_ALLOC_MEM_FLAGS_GTT           = 1 << 1
KFD_IOC_ALLOC_MEM_FLAGS_USERPTR       = 1 << 2
KFD_IOC_ALLOC_MEM_FLAGS_DOORBELL      = 1 << 3
KFD_IOC_ALLOC_MEM_FLAGS_MMIO_REMAP    = 1 << 4
KFD_IOC_ALLOC_MEM_FLAGS_WRITABLE      = 1 << 31
KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE    = 1 << 30
KFD_IOC_ALLOC_MEM_FLAGS_PUBLIC        = 1 << 29
KFD_IOC_ALLOC_MEM_FLAGS_NO_SUBSTITUTE = 1 << 28
KFD_IOC_ALLOC_MEM_FLAGS_AQL_QUEUE_MEM = 1 << 27
KFD_IOC_ALLOC_MEM_FLAGS_COHERENT      = 1 << 26
KFD_IOC_ALLOC_MEM_FLAGS_UNCACHED      = 1 << 25
KFD_IOC_ALLOC_MEM_FLAGS_EXT_COHERENT  = 1 << 24
KFD_IOC_ALLOC_MEM_FLAGS_CONTIGUOUS    = 1 << 23

// ---- Runtime enable modes & states ----
KFD_RUNTIME_ENABLE_MODE_ENABLE_MASK    = 1
KFD_RUNTIME_ENABLE_MODE_TTMP_SAVE_MASK = 2

DEBUG_RUNTIME_STATE_DISABLED        = 0
DEBUG_RUNTIME_STATE_ENABLED         = 1
DEBUG_RUNTIME_STATE_ENABLED_BUSY    = 2
DEBUG_RUNTIME_STATE_ENABLED_ERROR   = 3

// ---- DBG_TRAP operations ----
KFD_IOC_DBG_TRAP_ENABLE                    = 0
KFD_IOC_DBG_TRAP_DISABLE                   = 1
KFD_IOC_DBG_TRAP_SEND_RUNTIME_EVENT        = 2
KFD_IOC_DBG_TRAP_SET_EXCEPTIONS_ENABLED    = 3
KFD_IOC_DBG_TRAP_SET_WAVE_LAUNCH_OVERRIDE  = 4
KFD_IOC_DBG_TRAP_SET_WAVE_LAUNCH_MODE      = 5
KFD_IOC_DBG_TRAP_SUSPEND_QUEUES            = 6
KFD_IOC_DBG_TRAP_RESUME_QUEUES             = 7
KFD_IOC_DBG_TRAP_SET_NODE_ADDRESS_WATCH    = 8
KFD_IOC_DBG_TRAP_CLEAR_NODE_ADDRESS_WATCH  = 9
KFD_IOC_DBG_TRAP_SET_FLAGS                 = 10
KFD_IOC_DBG_TRAP_QUERY_DEBUG_EVENT         = 11
KFD_IOC_DBG_TRAP_QUERY_EXCEPTION_INFO      = 12
KFD_IOC_DBG_TRAP_GET_QUEUE_SNAPSHOT        = 13
KFD_IOC_DBG_TRAP_GET_DEVICE_SNAPSHOT       = 14

// ---- Wave launch modes & overrides ----
KFD_DBG_TRAP_WAVE_LAUNCH_MODE_NORMAL = 0
KFD_DBG_TRAP_WAVE_LAUNCH_MODE_HALT   = 1
KFD_DBG_TRAP_WAVE_LAUNCH_MODE_DEBUG  = 3

KFD_DBG_TRAP_OVERRIDE_OR             = 0
KFD_DBG_TRAP_OVERRIDE_REPLACE        = 1

KFD_DBG_TRAP_MASK_TRAP_ON_WAVE_START = 1 << 30
KFD_DBG_TRAP_MASK_TRAP_ON_WAVE_END   = 1 << 31

// ---- Queue status bits in suspend/resume arrays ----
KFD_DBG_QUEUE_ERROR_MASK             = 1 << 30
KFD_DBG_QUEUE_INVALID_MASK           = 1 << 31

// ---- Exception codes (enum kfd_dbg_trap_exception_code) ----
EC_NONE                              = 0
EC_QUEUE_WAVE_ABORT                  = 1
EC_QUEUE_WAVE_TRAP                   = 2
EC_QUEUE_WAVE_MATH_ERROR             = 3
EC_QUEUE_WAVE_ILLEGAL_INSTRUCTION    = 4
EC_QUEUE_WAVE_MEMORY_VIOLATION       = 5
EC_QUEUE_WAVE_APERTURE_VIOLATION     = 6
EC_QUEUE_PREEMPTION_ERROR            = 30
EC_QUEUE_NEW                         = 31
EC_DEVICE_QUEUE_DELETE               = 32
EC_DEVICE_MEMORY_VIOLATION           = 33
EC_DEVICE_RAS_ERROR                  = 34
EC_DEVICE_FATAL_HALT                 = 35
EC_DEVICE_NEW                        = 36
EC_PROCESS_RUNTIME                   = 48
EC_PROCESS_DEVICE_REMOVE             = 49

// Exception bitmasks: KFD_EC_MASK(ecode) = 1ULL << (ecode - 1)
KFD_EC_MASK_WAVE_ABORT               = 1 << 0
KFD_EC_MASK_WAVE_TRAP                = 1 << 1
KFD_EC_MASK_WAVE_MATH_ERROR          = 1 << 2
KFD_EC_MASK_WAVE_ILLEGAL_INST        = 1 << 3
KFD_EC_MASK_WAVE_MEM_VIOL            = 1 << 4
KFD_EC_MASK_WAVE_APERTURE_VIOL       = 1 << 5
KFD_EC_MASK_QUEUE_PREEMPT_ERR        = 1 << 29
KFD_EC_MASK_QUEUE_NEW                = 1 << 30
KFD_EC_MASK_DEVICE_QUEUE_DELETE      = 1 << 31
KFD_EC_MASK_DEVICE_MEM_VIOL          = 1 << 32
KFD_EC_MASK_DEVICE_RAS_ERR           = 1 << 33
KFD_EC_MASK_DEVICE_FATAL_HALT        = 1 << 34
KFD_EC_MASK_DEVICE_NEW               = 1 << 35
KFD_EC_MASK_PROCESS_RUNTIME          = 1 << 47
KFD_EC_MASK_PROCESS_DEVICE_REMOVE    = 1 << 48

KFD_EC_MASK_DEFAULT = KFD_EC_MASK_WAVE_ABORT | KFD_EC_MASK_WAVE_TRAP | KFD_EC_MASK_WAVE_ILLEGAL_INST | KFD_EC_MASK_WAVE_MEM_VIOL | KFD_EC_MASK_QUEUE_NEW | KFD_EC_MASK_DEVICE_QUEUE_DELETE | KFD_EC_MASK_PROCESS_RUNTIME

// ---- Capability bits (kfd_sysfs.h) ----
HSA_CAP_TRAP_DEBUG_SUPPORT                              = 0x00008000
HSA_CAP_TRAP_DEBUG_WAVE_LAUNCH_TRAP_OVERRIDE_SUPPORTED  = 0x00010000
HSA_CAP_TRAP_DEBUG_WAVE_LAUNCH_MODE_SUPPORTED           = 0x00020000
HSA_CAP_TRAP_DEBUG_PRECISE_MEMORY_OPERATIONS_SUPPORTED  = 0x00040000
HSA_CAP_TRAP_DEBUG_FIRMWARE_SUPPORTED                   = 0x20000000
HSA_CAP_TRAP_DEBUG_PRECISE_ALU_OPERATIONS_SUPPORTED     = 0x40000000

// ============================================================================
// KFD UAPI Structures (verified against Linux 7.2.15 kfd_ioctl.h)
// ============================================================================

struct KfdVersionArgs
    major_version: u32          // +0
    minor_version: u32          // +4
end
assert KfdVersionArgs.SIZE == 8

struct KfdRuntimeInfo
    r_debug:       u64          // +0
    runtime_state: u32          // +8
    ttmp_setup:    u32          // +12
end
assert KfdRuntimeInfo.SIZE == 16

struct KfdRuntimeEnableArgs
    r_debug:           u64      // +0
    mode_mask:         u32      // +8
    capabilities_mask: u32      // +12
end
assert KfdRuntimeEnableArgs.SIZE == 16

struct KfdAcquireVmArgs
    drm_fd: u32                 // +0
    gpu_id: u32                 // +4
end
assert KfdAcquireVmArgs.SIZE == 8

struct KfdAllocMemArgs
    va_addr:     u64            // +0
    size:        u64            // +8
    handle:      u64            // +16
    mmap_offset: u64            // +24
    gpu_id:      u32            // +32
    flags:       u32            // +36
end
assert KfdAllocMemArgs.SIZE == 40

struct KfdFreeMemArgs
    handle: u64                 // +0
end
assert KfdFreeMemArgs.SIZE == 8

struct KfdMapMemArgs
    handle:               u64   // +0
    device_ids_array_ptr: u64   // +8
    n_devices:            u32   // +16
    n_success:            u32   // +20
end
assert KfdMapMemArgs.SIZE == 24

struct KfdProcessDeviceApertures
    lds_base:      u64          // +0
    lds_limit:     u64          // +8
    scratch_base:  u64          // +16
    scratch_limit: u64          // +24
    gpuvm_base:    u64          // +32
    gpuvm_limit:   u64          // +40
    gpu_id:        u32          // +48
    pad:           u32          // +52
end
assert KfdProcessDeviceApertures.SIZE == 56

struct KfdGetProcessAperturesNewArgs
    apertures_ptr: u64          // +0
    num_of_nodes:  u32          // +8
    pad:           u32          // +12
end
assert KfdGetProcessAperturesNewArgs.SIZE == 16

struct KfdCreateQueueArgs
    ring_base_address:        u64 // +0
    write_pointer_address:    u64 // +8
    read_pointer_address:     u64 // +16
    doorbell_offset:          u64 // +24
    ring_size:                u32 // +32
    gpu_id:                   u32 // +36
    queue_type:               u32 // +40
    queue_percentage:         u32 // +44
    queue_priority:           u32 // +48
    queue_id:                 u32 // +52
    eop_buffer_address:       u64 // +56
    eop_buffer_size:          u64 // +64
    ctx_save_restore_address: u64 // +72
    ctx_save_restore_size:    u32 // +80
    ctl_stack_size:           u32 // +84
    sdma_engine_id:           u32 // +88
    metadata_ring_size:       u32 // +92
end
assert KfdCreateQueueArgs.SIZE == 96
assert KfdCreateQueueArgs.doorbell_offset == 24
assert KfdCreateQueueArgs.queue_id == 52
assert KfdCreateQueueArgs.ctx_save_restore_address == 72

struct KfdDestroyQueueArgs
    queue_id: u32               // +0
    pad:      u32               // +4
end
assert KfdDestroyQueueArgs.SIZE == 8

struct KfdSetTrapHandlerArgs
    tba_addr: u64               // +0
    tma_addr: u64               // +8
    gpu_id:   u32               // +16
    pad:      u32               // +20
end
assert KfdSetTrapHandlerArgs.SIZE == 24

// Unified 32-byte kfd_ioctl_dbg_trap_args envelope
// Header: pid:u32@0, op:u32@4; union payload: 24 bytes @ 8..31
struct KfdDbgTrapArgs
    pid:   u32                  // +0
    op:    u32                  // +4
    u0:    u64                  // +8
    u1:    u64                  // +16
    u2_lo: u32                  // +24
    u2_hi: u32                  // +28
end
assert KfdDbgTrapArgs.SIZE == 32
assert KfdDbgTrapArgs.u0 == 8
assert KfdDbgTrapArgs.u1 == 16
assert KfdDbgTrapArgs.u2_lo == 24
assert KfdDbgTrapArgs.u2_hi == 28

struct KfdDbgDeviceInfoEntry
    exception_status:       u64 // +0
    lds_base:               u64 // +8
    lds_limit:              u64 // +16
    scratch_base:           u64 // +24
    scratch_limit:          u64 // +32
    gpuvm_base:             u64 // +40
    gpuvm_limit:            u64 // +48
    gpu_id:                 u32 // +56
    location_id:            u32 // +60
    vendor_id:              u32 // +64
    device_id:              u32 // +68
    revision_id:            u32 // +72
    subsystem_vendor_id:    u32 // +76
    subsystem_device_id:    u32 // +80
    fw_version:             u32 // +84
    gfx_target_version:     u32 // +88
    simd_count:             u32 // +92
    max_waves_per_simd:     u32 // +96
    array_count:            u32 // +100
    simd_arrays_per_engine: u32 // +104
    num_xcc:                u32 // +108
    capability:             u32 // +112
    debug_prop:             u32 // +116
    capability2:            u32 // +120
    pad:                    u32 // +124
end
assert KfdDbgDeviceInfoEntry.SIZE == 128
assert KfdDbgDeviceInfoEntry.gpu_id == 56
assert KfdDbgDeviceInfoEntry.gfx_target_version == 88
assert KfdDbgDeviceInfoEntry.capability == 112
assert KfdDbgDeviceInfoEntry.debug_prop == 116

struct KfdQueueSnapshotEntry
    exception_status:           u64 // +0
    ring_base_address:          u64 // +8
    write_pointer_address:      u64 // +16
    read_pointer_address:       u64 // +24
    ctx_save_restore_address:   u64 // +32
    queue_id:                   u32 // +40
    gpu_id:                     u32 // +44
    ring_size:                  u32 // +48
    queue_type:                 u32 // +52
    ctx_save_restore_area_size: u32 // +56
    reserved:                   u32 // +60
end
assert KfdQueueSnapshotEntry.SIZE == 64
assert KfdQueueSnapshotEntry.ctx_save_restore_address == 32
assert KfdQueueSnapshotEntry.queue_id == 40
assert KfdQueueSnapshotEntry.ctx_save_restore_area_size == 56

// ---- Context Save Area Header (struct kfd_context_save_area_header, 40 bytes) ----
struct KfdCwsrHeader
    control_stack_offset: u32   // +0
    control_stack_size:   u32   // +4
    wave_state_offset:    u32   // +8
    wave_state_size:      u32   // +12
    debug_offset:         u32   // +16
    debug_size:           u32   // +20
    err_payload_addr:     u64   // +24
    err_event_id:         u32   // +32
    reserved1:            u32   // +36
end
assert KfdCwsrHeader.SIZE == 40
assert KfdCwsrHeader.wave_state_offset == 8
assert KfdCwsrHeader.err_payload_addr == 24

// ============================================================================
// GFX10.3 CWSR Layout Constants (cwsr_trap_handler_gfx10.asm + ROCdbgapi)
// ============================================================================
CWSR_GFX10_HWREG_BYTES = 128
CWSR_GFX10_SGPR_BYTES  = 512
CWSR_GFX10_SGPR_COUNT  = 128

CWSR_HWREG_M0              = 0x00
CWSR_HWREG_PC_LO           = 0x04
CWSR_HWREG_PC_HI           = 0x08
CWSR_HWREG_EXEC_LO         = 0x0C
CWSR_HWREG_EXEC_HI         = 0x10
CWSR_HWREG_STATUS          = 0x14
CWSR_HWREG_TRAPSTS         = 0x18
CWSR_HWREG_XNACK_MASK      = 0x1C
CWSR_HWREG_MODE            = 0x20
CWSR_HWREG_FLAT_SCRATCH_LO = 0x24
CWSR_HWREG_FLAT_SCRATCH_HI = 0x28
CWSR_TTMP_BASE             = 0x40

CWSR_RELAUNCH_EVENT_BIT    = 30
CWSR_RELAUNCH_STATE_BIT    = 31

// Parsed CWSR wave descriptor (128 bytes)
struct KfdWaveInfo
    wave_id:           u32      // +0
    queue_id:          u32      // +4
    gpu_id:            u32      // +8
    se_id:             u32      // +12
    scoreboard_id:     u32      // +16
    lane_count:        u32      // +20
    vgpr_count:        u32      // +24
    shared_vgpr_count: u32      // +28
    sgpr_count:        u32      // +32
    lds_size:          u32      // +36
    flags:             u32      // +40  bit0=first_wave, bit1=last_wave, bit2=regs_loaded
    _pad0:             u32      // +44
    hwregs_va:         u64      // +48
    sgprs_va:          u64      // +56
    vgprs_va:          u64      // +64
    pc:                u64      // +72
    exec_mask:         u64      // +80
    status:            u32      // +88
    trapsts:           u32      // +92
    mode:              u32      // +96
    m0:                u32      // +100
    flat_scratch:      u64      // +104
    vcc:               u64      // +112
    relaunch_wave:     u32      // +120
    relaunch_state:    u32      // +124
end
assert KfdWaveInfo.SIZE == 128
assert KfdWaveInfo.pc == 72
assert KfdWaveInfo.exec_mask == 80
assert KfdWaveInfo.status == 88

CWSR_OK                = 0
CWSR_ERR_BAD_ARG       = 1
CWSR_ERR_BAD_HEADER    = 2
CWSR_ERR_TRUNCATED     = 3
CWSR_ERR_CORRUPT_STACK = 4
CWSR_ERR_OVERFLOW      = 5
