// std/abi/dxg.asm — Layer 0: WSL2 /dev/dxg (WDDM d3dkmthk.h) ABI Structs & IOCTLs (0 bytes emitted)
// Dependencies: none (strictly Layer 0, verified against Linux 6.18 <misc/d3dkmthk.h>)
// All structs carry explicit interior and tail padding matching LP64 C ABI.

// ---- Linux Generic ioctl Constants (self-contained Layer 0) ----
IOC_READWRITE = 3
IOC_TYPESHIFT = 8
IOC_SIZESHIFT = 16
IOC_DIRSHIFT  = 30

DXG_IOCTL_TYPE = 0x47  // 'G'

// ---- Limits & Constants ----
D3DDDI_MAX_WRITTEN_PRIMARIES  = 16
D3DDDI_MAX_BROADCAST_CONTEXT  = 64
D3DDDI_MAX_OBJECT_WAITED_ON   = 32
D3DDDI_MAX_OBJECT_SIGNALED    = 32
D3DKMT_ADAPTERS_MAX           = 64

// ---- EnumAdapters3 Filter Bits ----
ENUMADAPTERS_INCLUDE_COMPUTE_ONLY = 1 << 0
ENUMADAPTERS_INCLUDE_DISPLAY_ONLY = 1 << 1

// ---- AdapterType Bitflags (d3dkmt_adaptertype) ----
ADAPTERTYPE_RENDER_SUPPORTED   = 1 << 0
ADAPTERTYPE_DISPLAY_SUPPORTED  = 1 << 1
ADAPTERTYPE_SOFTWARE_DEVICE    = 1 << 2
ADAPTERTYPE_HYBRID_DISCRETE    = 1 << 4
ADAPTERTYPE_HYBRID_INTEGRATED  = 1 << 5
ADAPTERTYPE_PARAVIRTUALIZED    = 1 << 7
ADAPTERTYPE_COMPUTE_ONLY       = 1 << 11

// ---- QueryAdapterInfo Types ----
KMTQAITYPE_UMDRIVERPRIVATE     = 0
KMTQAITYPE_ADAPTERTYPE         = 15
KMTQAITYPE_ADAPTERTYPE_RENDER  = 57

// ---- Memory Segment Groups ----
D3DKMT_MEMORY_SEGMENT_GROUP_LOCAL     = 0
D3DKMT_MEMORY_SEGMENT_GROUP_NON_LOCAL = 1

// ---- Feature IDs (dxgk_feature_id) ----
DXGK_FEATURE_HWSCH                     = 0
DXGK_FEATURE_PAGE_BASED_MEMORY_MANAGER = 32
DXGK_FEATURE_KERNEL_MODE_TESTING       = 33
DXGK_FEATURE_NATIVE_FENCE              = 36

// ---- Feature Result Bits (u16 at result + 2) ----
DXGK_FEATURE_ENABLED            = 1 << 0
DXGK_FEATURE_KNOWN              = 1 << 1
DXGK_FEATURE_SUPPORTED_BY_DRV   = 1 << 2
DXGK_FEATURE_SUPPORTED_ON_CFG   = 1 << 3

// ---- QueryStatistics Types ----
D3DKMT_QUERYSTATISTICS_ADAPTER          = 0
D3DKMT_QUERYSTATISTICS_SEGMENT          = 3
D3DKMT_QUERYSTATISTICS_NODE             = 5
D3DKMT_QUERYSTATISTICS_PHYSICAL_ADAPTER = 10

// ---- Device State Types & Execution States ----
D3DKMT_DEVICESTATE_EXECUTION  = 1
D3DKMT_DEVICESTATE_RESET      = 3
D3DKMT_DEVICESTATE_PAGE_FAULT = 5

D3DKMT_DEVICEEXECUTION_ACTIVE             = 1
D3DKMT_DEVICEEXECUTION_RESET              = 2
D3DKMT_DEVICEEXECUTION_HUNG               = 3
D3DKMT_DEVICEEXECUTION_STOPPED            = 4
D3DKMT_DEVICEEXECUTION_ERROR_OUTOFMEMORY  = 5
D3DKMT_DEVICEEXECUTION_ERROR_DMAFAULT     = 6
D3DKMT_DEVICEEXECUTION_ERROR_DMAPAGEFAULT = 7

// ---- Client Hints & Context / Paging / Sync / Alloc Constants ----
D3DKMT_CLIENTHINT_UNKNOWN = 0
D3DKMT_CLIENTHINT_DX10    = 10

D3DDDI_PAGINGQUEUE_PRIORITY_NORMAL = 0

D3DDDI_SYNCHRONIZATION_MONITORED_FENCE = 5

D3DKMT_CREATEALLOC_CREATE_RESOURCE       = 1 << 0
D3DKMT_CREATEALLOC_EXISTING_SYSMEM       = 1 << 5
D3DKMT_CREATEALLOC_CREATE_WRITE_COMBINED = 1 << 8
D3DKMT_CREATEALLOC_CREATE_CACHED         = 1 << 9
D3DKMT_CREATEALLOC_STANDARD_ALLOCATION   = 1 << 16

D3DKMT_STANDARDALLOCATIONTYPE_EXISTINGHEAP = 1

D3DDDI_GPUVA_PROT_WRITE   = 1 << 0
D3DDDI_GPUVA_PROT_EXECUTE = 1 << 1

D3DKMT_SUBMITCMD_NULL_RENDERING = 1 << 0

D3DKMT_ESCAPE_DRIVERPRIVATE = 0
D3DDDI_DRIVERESCAPETYPE_BUILDTESTCOMMANDBUFFER = 3

// ---- Common NTSTATUS / WSL2 Positive Return Values ----
STATUS_SUCCESS = 0
STATUS_PENDING = 0x00000103

// ============================================================================
// Structs (Explicit Padding Verified Against Linux 6.18 <misc/d3dkmthk.h>)
// ============================================================================

struct WinLuid
    a: u32
    b: u32
end
assert WinLuid.SIZE == 8

struct D3dkmtAdapterInfo
    adapter_handle:                 u32
    luid_a:                         u32
    luid_b:                         u32
    num_sources:                    u32
    present_move_regions_preferred: u32
end
assert D3dkmtAdapterInfo.SIZE == 20
assert D3dkmtAdapterInfo.luid_a == 4
assert D3dkmtAdapterInfo.num_sources == 12

struct D3dkmtEnumAdapters3
    filter:        u64
    adapter_count: u32
    reserved:      u32
    adapters:      u64
end
assert D3dkmtEnumAdapters3.SIZE == 24
assert D3dkmtEnumAdapters3.adapter_count == 8
assert D3dkmtEnumAdapters3.adapters == 16

struct D3dkmtOpenAdapterFromLuid
    luid_a:         u32
    luid_b:         u32
    adapter_handle: u32
end
assert D3dkmtOpenAdapterFromLuid.SIZE == 12
assert D3dkmtOpenAdapterFromLuid.adapter_handle == 8

struct D3dkmtCloseAdapter
    adapter_handle: u32
end
assert D3dkmtCloseAdapter.SIZE == 4

struct D3dkmtQueryAdapterInfo
    adapter:           u32
    type:              u32
    private_data:      u64
    private_data_size: u32
    _pad0:             u32
end
assert D3dkmtQueryAdapterInfo.SIZE == 24
assert D3dkmtQueryAdapterInfo.private_data == 8
assert D3dkmtQueryAdapterInfo.private_data_size == 16

struct D3dkmtQueryVideoMemoryInfo
    process:                   u64
    adapter:                   u32
    memory_segment_group:      u32
    budget:                    u64
    current_usage:             u64
    current_reservation:       u64
    available_for_reservation: u64
    physical_adapter_index:    u32
    _pad0:                     u32
end
assert D3dkmtQueryVideoMemoryInfo.SIZE == 56
assert D3dkmtQueryVideoMemoryInfo.budget == 16
assert D3dkmtQueryVideoMemoryInfo.physical_adapter_index == 48

// NOTE: #pragma pack(push, 1) in kernel header! clock_data sits at offset 12.
struct D3dkmtQueryClockCalibration
    adapter:                u32
    node_ordinal:           u32
    physical_adapter_index: u32
    gpu_frequency:          u64
    gpu_clock_counter:      u64
    cpu_clock_counter:      u64
    flags:                  u32
end
assert D3dkmtQueryClockCalibration.SIZE == 40
assert D3dkmtQueryClockCalibration.gpu_frequency == 12
assert D3dkmtQueryClockCalibration.gpu_clock_counter == 20
assert D3dkmtQueryClockCalibration.cpu_clock_counter == 28
assert D3dkmtQueryClockCalibration.flags == 36

struct D3dkmtIsFeatureEnabled
    adapter:    u32
    feature_id: u32
    version:    u16
    flags:      u16
end
assert D3dkmtIsFeatureEnabled.SIZE == 12
assert D3dkmtIsFeatureEnabled.version == 8
assert D3dkmtIsFeatureEnabled.flags == 10

struct D3dkmtQueryStatistics
    type:    u32
    luid_a:  u32
    luid_b:  u32
    _pad0:   u32
    process: u64
    result:  u8[0x308]
    _pad1:   u8[8]
end
assert D3dkmtQueryStatistics.SIZE == 808
assert D3dkmtQueryStatistics.process == 16
assert D3dkmtQueryStatistics.result == 24

struct D3dkmtCreateDevice
    adapter:                  u32
    reserved3:                u32
    flags:                    u32
    device:                   u32
    command_buffer:           u64
    command_buffer_size:      u32
    reserved:                 u32
    allocation_list:          u64
    allocation_list_size:     u32
    reserved1:                u32
    patch_location_list:      u64
    patch_location_list_size: u32
    reserved2:                u32
end
assert D3dkmtCreateDevice.SIZE == 64
assert D3dkmtCreateDevice.flags == 8
assert D3dkmtCreateDevice.device == 12

struct D3dkmtDestroyDevice
    device: u32
end
assert D3dkmtDestroyDevice.SIZE == 4

struct D3dkmtCreateContextVirtual
    device:             u32
    node_ordinal:       u32
    engine_affinity:    u32
    flags:              u32
    priv_drv_data:      u64
    priv_drv_data_size: u32
    client_hint:        u32
    context:            u32
    _pad0:              u32
end
assert D3dkmtCreateContextVirtual.SIZE == 40
assert D3dkmtCreateContextVirtual.priv_drv_data == 16
assert D3dkmtCreateContextVirtual.context == 32

struct D3dkmtDestroyContext
    context: u32
end
assert D3dkmtDestroyContext.SIZE == 4

struct D3dkmtCreatePagingQueue
    device:                    u32
    priority:                  i32
    paging_queue:              u32
    sync_object:               u32
    fence_cpu_virtual_address: u64
    physical_adapter_index:    u32
    _pad0:                     u32
end
assert D3dkmtCreatePagingQueue.SIZE == 32
assert D3dkmtCreatePagingQueue.paging_queue == 8
assert D3dkmtCreatePagingQueue.fence_cpu_virtual_address == 16

struct D3dddiDestroyPagingQueue
    paging_queue: u32
end
assert D3dddiDestroyPagingQueue.SIZE == 4

struct D3dkmtCreateStandardAllocation
    type:      u32
    reserved:  u32
    heap_size: u64
    flags:     u32
    reserved1: u32
end
assert D3dkmtCreateStandardAllocation.SIZE == 24

struct D3dddiAllocationInfo2
    allocation:          u32
    _pad0:               u32
    sysmem:              u64
    priv_drv_data:       u64
    priv_drv_data_size:  u32
    vidpn_source_id:     u32
    flags:               u32
    _pad1:               u32
    gpu_virtual_address: u64
    priority_unused:     u64
    reserved:            u64[5]
end
assert D3dddiAllocationInfo2.SIZE == 96
assert D3dddiAllocationInfo2.sysmem == 8
assert D3dddiAllocationInfo2.priv_drv_data == 16
assert D3dddiAllocationInfo2.flags == 32
assert D3dddiAllocationInfo2.gpu_virtual_address == 40
assert D3dddiAllocationInfo2.reserved == 56

struct D3dkmtCreateAllocation
    device:                          u32
    resource:                        u32
    global_share:                    u32
    reserved:                        u32
    private_runtime_data:            u64
    private_runtime_data_size:       u32
    reserved1:                       u32
    priv_drv_data:                   u64
    priv_drv_data_size:              u32
    alloc_count:                     u32
    allocation_info:                 u64
    flags:                           u32
    reserved2:                       u32
    private_runtime_resource_handle: u64
end
assert D3dkmtCreateAllocation.SIZE == 72
assert D3dkmtCreateAllocation.priv_drv_data == 32
assert D3dkmtCreateAllocation.allocation_info == 48
assert D3dkmtCreateAllocation.flags == 56
assert D3dkmtCreateAllocation.private_runtime_resource_handle == 64

struct D3dkmtDestroyAllocation2
    device:      u32
    resource:    u32
    allocations: u64
    alloc_count: u32
    flags:       u32
end
assert D3dkmtDestroyAllocation2.SIZE == 24

struct D3dkmtLock2
    device:     u32
    allocation: u32
    flags:      u32
    reserved:   u32
    data:       u64
end
assert D3dkmtLock2.SIZE == 24
assert D3dkmtLock2.data == 16

struct D3dkmtUnlock2
    device:     u32
    allocation: u32
end
assert D3dkmtUnlock2.SIZE == 8

struct D3dddiMakeResident
    paging_queue:       u32
    alloc_count:        u32
    allocation_list:    u64
    priority_list:      u64
    flags:              u32
    _pad0:              u32
    paging_fence_value: u64
    num_bytes_to_trim:  u64
end
assert D3dddiMakeResident.SIZE == 48
assert D3dddiMakeResident.flags == 24
assert D3dddiMakeResident.paging_fence_value == 32

struct D3dddiMapGpuVirtualAddress
    paging_queue:       u32
    _pad0:              u32
    base_address:       u64
    minimum_address:    u64
    maximum_address:    u64
    allocation:         u32
    _pad1:              u32
    offset_in_pages:    u64
    size_in_pages:      u64
    protection:         u64
    driver_protection:  u64
    reserved0:          u32
    _pad2:              u32
    reserved1:          u64
    virtual_address:    u64
    paging_fence_value: u64
end
assert D3dddiMapGpuVirtualAddress.SIZE == 104
assert D3dddiMapGpuVirtualAddress.allocation == 32
assert D3dddiMapGpuVirtualAddress.offset_in_pages == 40
assert D3dddiMapGpuVirtualAddress.protection == 56
assert D3dddiMapGpuVirtualAddress.virtual_address == 88
assert D3dddiMapGpuVirtualAddress.paging_fence_value == 96

struct D3dkmtCreateSynchronizationObject2
    device:              u32
    reserved:            u32
    info_type:           u32
    info_flags:          u32
    initial_fence_value: u64
    fence_cpu_va:        u64
    fence_gpu_va:        u64
    engine_affinity:     u32
    _union_pad:          u8[36]
    shared_handle:       u32
    _info_tail_pad:      u32
    sync_object:         u32
    reserved1:           u32
end
assert D3dkmtCreateSynchronizationObject2.SIZE == 96
assert D3dkmtCreateSynchronizationObject2.info_type == 8
assert D3dkmtCreateSynchronizationObject2.initial_fence_value == 16
assert D3dkmtCreateSynchronizationObject2.fence_cpu_va == 24
assert D3dkmtCreateSynchronizationObject2.fence_gpu_va == 32
assert D3dkmtCreateSynchronizationObject2.engine_affinity == 40
assert D3dkmtCreateSynchronizationObject2.shared_handle == 80
assert D3dkmtCreateSynchronizationObject2.sync_object == 88

struct D3dkmtDestroySynchronizationObject
    sync_object: u32
end
assert D3dkmtDestroySynchronizationObject.SIZE == 4

struct D3dkmtSubmitCommand
    command_buffer:          u64
    command_length:          u32
    flags:                   u32
    present_history_token:   u64
    broadcast_context_count: u32
    broadcast_context:       u32[64]
    reserved:                u32
    priv_drv_data:           u64
    priv_drv_data_size:      u32
    num_primaries:           u32
    written_primaries:       u32[16]
    num_history_buffers:     u32
    reserved1:               u32
    history_buffer_array:    u64
end
assert D3dkmtSubmitCommand.SIZE == 384
assert D3dkmtSubmitCommand.broadcast_context == 28
assert D3dkmtSubmitCommand.priv_drv_data == 288
assert D3dkmtSubmitCommand.priv_drv_data_size == 296
assert D3dkmtSubmitCommand.written_primaries == 304
assert D3dkmtSubmitCommand.history_buffer_array == 376

struct D3dkmtSignalSynchronizationObjectFromGpu2
    object_count:           u32
    reserved1:              u32
    objects:                u64
    flags:                  u32
    context_count:          u32
    contexts:               u64
    monitored_fence_values: u64
    _union_pad:             u64[7]
end
assert D3dkmtSignalSynchronizationObjectFromGpu2.SIZE == 96
assert D3dkmtSignalSynchronizationObjectFromGpu2.contexts == 24
assert D3dkmtSignalSynchronizationObjectFromGpu2.monitored_fence_values == 32

struct D3dkmtWaitForSynchronizationObjectFromCpu
    device:       u32
    object_count: u32
    objects:      u64
    fence_values: u64
    async_event:  u64
    flags:        u32
    _pad0:        u32
end
assert D3dkmtWaitForSynchronizationObjectFromCpu.SIZE == 40
assert D3dkmtWaitForSynchronizationObjectFromCpu.fence_values == 16
assert D3dkmtWaitForSynchronizationObjectFromCpu.flags == 32

struct D3dkmtGetDeviceState
    device:     u32
    state_type: u32
    state_data: u8[48]
end
assert D3dkmtGetDeviceState.SIZE == 56
assert D3dkmtGetDeviceState.state_data == 8

struct D3dkmtEscape
    adapter:            u32
    device:             u32
    type:               u32
    flags:              u32
    priv_drv_data:      u64
    priv_drv_data_size: u32
    context:            u32
end
assert D3dkmtEscape.SIZE == 32
assert D3dkmtEscape.priv_drv_data == 16
assert D3dkmtEscape.context == 28

struct D3dkmtInvalidateCache
    device:     u32
    allocation: u32
    offset:     u64
    length:     u64
end
assert D3dkmtInvalidateCache.SIZE == 24

struct D3dkmtEvict
    device:            u32
    alloc_count:       u32
    allocations:       u64
    flags:             u32
    reserved:          u32
    num_bytes_to_trim: u64
end
assert D3dkmtEvict.SIZE == 32
assert D3dkmtEvict.allocations == 8
assert D3dkmtEvict.flags == 16
assert D3dkmtEvict.num_bytes_to_trim == 24

struct D3dkmtFreeGpuVirtualAddress
    adapter:      u32
    reserved:     u32
    base_address: u64
    size:         u64
end
assert D3dkmtFreeGpuVirtualAddress.SIZE == 24
assert D3dkmtFreeGpuVirtualAddress.base_address == 8
assert D3dkmtFreeGpuVirtualAddress.size == 16

// ============================================================================
// WSL2 /dev/dxg IOCTL Codes
// ============================================================================

LX_DXOPENADAPTERFROMLUID                 = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtOpenAdapterFromLuid.SIZE                 << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x01
LX_DXCREATEDEVICE                        = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtCreateDevice.SIZE                        << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x02
LX_DXCREATECONTEXTVIRTUAL                = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtCreateContextVirtual.SIZE                << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x04
LX_DXDESTROYCONTEXT                      = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtDestroyContext.SIZE                      << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x05
LX_DXCREATEALLOCATION                    = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtCreateAllocation.SIZE                    << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x06
LX_DXCREATEPAGINGQUEUE                   = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtCreatePagingQueue.SIZE                   << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x07
LX_DXQUERYADAPTERINFO                    = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtQueryAdapterInfo.SIZE                    << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x09
LX_DXQUERYVIDEOMEMORYINFO                = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtQueryVideoMemoryInfo.SIZE                << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x0a
LX_DXMAKERESIDENT                        = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dddiMakeResident.SIZE                        << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x0b
LX_DXMAPGPUVIRTUALADDRESS                = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dddiMapGpuVirtualAddress.SIZE                << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x0c
LX_DXESCAPE                              = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtEscape.SIZE                              << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x0d
LX_DXGETDEVICESTATE                      = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtGetDeviceState.SIZE                      << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x0e
LX_DXSUBMITCOMMAND                       = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtSubmitCommand.SIZE                       << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x0f
LX_DXCREATESYNCHRONIZATIONOBJECT         = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtCreateSynchronizationObject2.SIZE        << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x10
LX_DXDESTROYALLOCATION2                  = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtDestroyAllocation2.SIZE                  << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x13
LX_DXCLOSEADAPTER                        = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtCloseAdapter.SIZE                        << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x15
LX_DXDESTROYDEVICE                       = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtDestroyDevice.SIZE                       << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x19
LX_DXDESTROYPAGINGQUEUE                  = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dddiDestroyPagingQueue.SIZE                  << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x1c
LX_DXDESTROYSYNCHRONIZATIONOBJECT        = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtDestroySynchronizationObject.SIZE        << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x1d
LX_DXEVICT                               = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtEvict.SIZE                               << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x1e
LX_DXFREEGPUVIRTUALADDRESS               = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtFreeGpuVirtualAddress.SIZE               << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x20
LX_DXINVALIDATECACHE                     = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtInvalidateCache.SIZE                     << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x24
LX_DXLOCK2                               = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtLock2.SIZE                               << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x25
LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2 = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtSignalSynchronizationObjectFromGpu2.SIZE << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x33
LX_DXUNLOCK2                             = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtUnlock2.SIZE                             << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x37
LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtWaitForSynchronizationObjectFromCpu.SIZE << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x3a
LX_DXQUERYCLOCKCALIBRATION               = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtQueryClockCalibration.SIZE               << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x3d
LX_DXENUMADAPTERS3                       = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtEnumAdapters3.SIZE                       << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x3e
LX_DXQUERYSTATISTICS                     = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtQueryStatistics.SIZE                     << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x43
LX_ISFEATUREENABLED                      = (IOC_READWRITE << IOC_DIRSHIFT) | (D3dkmtIsFeatureEnabled.SIZE                    << IOC_SIZESHIFT) | (DXG_IOCTL_TYPE << IOC_TYPESHIFT) | 0x49

assert LX_DXOPENADAPTERFROMLUID                 == 0xc00c4701
assert LX_DXCREATEDEVICE                        == 0xc0404702
assert LX_DXCREATECONTEXTVIRTUAL                == 0xc0284704
assert LX_DXDESTROYCONTEXT                      == 0xc0044705
assert LX_DXCREATEALLOCATION                    == 0xc0484706
assert LX_DXCREATEPAGINGQUEUE                   == 0xc0204707
assert LX_DXQUERYADAPTERINFO                    == 0xc0184709
assert LX_DXQUERYVIDEOMEMORYINFO                == 0xc038470a
assert LX_DXMAKERESIDENT                        == 0xc030470b
assert LX_DXMAPGPUVIRTUALADDRESS                == 0xc068470c
assert LX_DXESCAPE                              == 0xc020470d
assert LX_DXGETDEVICESTATE                      == 0xc038470e
assert LX_DXSUBMITCOMMAND                       == 0xc180470f
assert LX_DXCREATESYNCHRONIZATIONOBJECT         == 0xc0604710
assert LX_DXDESTROYALLOCATION2                  == 0xc0184713
assert LX_DXCLOSEADAPTER                        == 0xc0044715
assert LX_DXDESTROYDEVICE                       == 0xc0044719
assert LX_DXDESTROYPAGINGQUEUE                  == 0xc004471c
assert LX_DXDESTROYSYNCHRONIZATIONOBJECT        == 0xc004471d
assert LX_DXEVICT                               == 0xc020471e
assert LX_DXFREEGPUVIRTUALADDRESS               == 0xc0184720
assert LX_DXINVALIDATECACHE                     == 0xc0184724
assert LX_DXLOCK2                               == 0xc0184725
assert LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2 == 0xc0604733
assert LX_DXUNLOCK2                             == 0xc0084737
assert LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU == 0xc028473a
assert LX_DXQUERYCLOCKCALIBRATION               == 0xc028473d
assert LX_DXENUMADAPTERS3                       == 0xc018473e
assert LX_DXQUERYSTATISTICS                     == 0xc3284743
assert LX_ISFEATUREENABLED                      == 0xc00c4749
