// std/abi/drm.asm — Layer 0: Linux DRM + MSM (Adreno) / AMDGPU / Intel Xe / NVIDIA Nouveau uAPI (0 bytes emitted)
// Dependencies: none (strictly Layer 0, verified against /usr/include/drm/*.h)

module_version 1, 0, 0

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

struct DrmSyncobjTimelineWait
	handles:        u64
	points:         u64
	timeout_nsec:   i64
	count_handles:  u32
	flags:          u32
	first_signaled: u32
	pad:            u32
	deadline_nsec:  u64
end
assert DrmSyncobjTimelineWait.SIZE == 48
assert DrmSyncobjTimelineWait.points == 8
assert DrmSyncobjTimelineWait.timeout_nsec == 16
assert DrmSyncobjTimelineWait.deadline_nsec == 40

DRM_SYNCOBJ_CREATE_SIGNALED = 1
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_ALL        = 1
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_FOR_SUBMIT = 2
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_AVAILABLE  = 4
DRM_SYNCOBJ_WAIT_FLAGS_WAIT_DEADLINE   = 8

DRM_IOCTL_VERSION               = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmVersion.SIZE             << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x00
DRM_IOCTL_GEM_CLOSE             = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmGemClose.SIZE            << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x09
DRM_IOCTL_GET_CAP               = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmGetCap.SIZE              << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x0c
DRM_IOCTL_SYNCOBJ_CREATE        = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjCreate.SIZE       << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xbf
DRM_IOCTL_SYNCOBJ_DESTROY       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjDestroy.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xc0
DRM_IOCTL_SYNCOBJ_WAIT          = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjWait.SIZE         << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xc3
DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmSyncobjTimelineWait.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0xca

assert DRM_IOCTL_VERSION               == 0xc0406400
assert DRM_IOCTL_GEM_CLOSE             == 0x40086409
assert DRM_IOCTL_GET_CAP               == 0xc010640c
assert DRM_IOCTL_SYNCOBJ_CREATE        == 0xc00864bf
assert DRM_IOCTL_SYNCOBJ_DESTROY       == 0xc00864c0
assert DRM_IOCTL_SYNCOBJ_WAIT          == 0xc02864c3
assert DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT == 0xc03064ca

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

AMDGPU_GEM_CREATE_CPU_ACCESS_REQUIRED = 1 << 0
AMDGPU_GEM_CREATE_NO_CPU_ACCESS       = 1 << 1
AMDGPU_GEM_CREATE_CPU_GTT_USWC        = 1 << 2
AMDGPU_GEM_CREATE_VRAM_CLEARED        = 1 << 3
AMDGPU_GEM_CREATE_VRAM_CONTIGUOUS     = 1 << 5
AMDGPU_GEM_CREATE_VM_ALWAYS_VALID     = 1 << 6
AMDGPU_GEM_CREATE_EXPLICIT_SYNC       = 1 << 7
AMDGPU_GEM_CREATE_COHERENT            = 1 << 13
AMDGPU_GEM_CREATE_UNCACHED            = 1 << 14

AMDGPU_VA_OP_MAP       = 1
AMDGPU_VA_OP_UNMAP     = 2
AMDGPU_VA_OP_CLEAR     = 3
AMDGPU_VA_OP_REPLACE   = 4

AMDGPU_VM_PAGE_READABLE   = 1 << 1
AMDGPU_VM_PAGE_WRITEABLE  = 1 << 2
AMDGPU_VM_PAGE_EXECUTABLE = 1 << 3
AMDGPU_VM_MTYPE_DEFAULT   = 0 << 5
AMDGPU_VM_MTYPE_NC        = 1 << 5
AMDGPU_VM_MTYPE_WC        = 2 << 5
AMDGPU_VM_MTYPE_CC        = 3 << 5
AMDGPU_VM_MTYPE_UC        = 4 << 5

AMDGPU_CTX_OP_ALLOC_CTX    = 1
AMDGPU_CTX_OP_FREE_CTX     = 2
AMDGPU_CTX_PRIORITY_LOW    = -512
AMDGPU_CTX_PRIORITY_NORMAL = 0
AMDGPU_CTX_OP_QUERY_STATE  = 3
AMDGPU_CTX_OP_QUERY_STATE2 = 4

AMDGPU_CTX_QUERY2_FLAGS_RESET             = 1 << 0
AMDGPU_CTX_QUERY2_FLAGS_VRAMLOST          = 1 << 1
AMDGPU_CTX_QUERY2_FLAGS_GUILTY            = 1 << 2
AMDGPU_CTX_QUERY2_FLAGS_RAS_CE            = 1 << 3
AMDGPU_CTX_QUERY2_FLAGS_RAS_UE            = 1 << 4
AMDGPU_CTX_QUERY2_FLAGS_RESET_IN_PROGRESS = 1 << 5

AMDGPU_BO_LIST_OP_CREATE  = 0
AMDGPU_BO_LIST_OP_DESTROY = 1
AMDGPU_BO_LIST_OP_UPDATE  = 2

AMDGPU_CHUNK_ID_IB          = 0x01
AMDGPU_CHUNK_ID_FENCE       = 0x02
AMDGPU_CHUNK_ID_DEPENDENCIES = 0x03
AMDGPU_CHUNK_ID_SYNCOBJ_IN  = 0x04
AMDGPU_CHUNK_ID_SYNCOBJ_OUT = 0x05
AMDGPU_CHUNK_ID_BO_HANDLES  = 0x06

AMDGPU_IB_FLAG_CE                   = 1 << 0
AMDGPU_IB_FLAG_PREAMBLE             = 1 << 1
AMDGPU_IB_FLAG_PREEMPT              = 1 << 2
AMDGPU_IB_FLAG_TC_WB_NOT_INVALIDATE = 1 << 3
AMDGPU_IB_FLAG_EMIT_MEM_SYNC        = 1 << 6

AMDGPU_HW_IP_GFX          = 0
AMDGPU_HW_IP_COMPUTE      = 1
AMDGPU_HW_IP_DMA          = 2
AMDGPU_HW_IP_VCN_DEC      = 6
AMDGPU_HW_IP_VCN_ENC      = 7
AMDGPU_HW_IP_VCN_JPEG     = 8

AMDGPU_INFO_HW_IP_INFO    = 0x02
AMDGPU_INFO_HW_IP_COUNT   = 0x03
AMDGPU_INFO_TIMESTAMP     = 0x05
AMDGPU_INFO_DEV_INFO      = 0x16
AMDGPU_INFO_MEMORY        = 0x19

AMDGPU_FAMILY_NV          = 143
AMDGPU_FAMILY_GC_11_0_0   = 145
AMDGPU_FAMILY_GC_10_3_6   = 149

AMDGPU_TIMEOUT_INFINITE   = -1

struct DrmAmdgpuGemCreateIn
	bo_size:        u64
	alignment:      u64
	domains:        u64
	domain_flags:   u64
end
assert DrmAmdgpuGemCreateIn.SIZE == 32

struct DrmAmdgpuGemCreateOut
	handle: u32
	_pad:   u32
end
assert DrmAmdgpuGemCreateOut.SIZE == 8

struct DrmAmdgpuGemMmapIn
	handle: u32
	_pad:   u32
end
assert DrmAmdgpuGemMmapIn.SIZE == 8

struct DrmAmdgpuGemMmapOut
	addr_ptr: u64
end
assert DrmAmdgpuGemMmapOut.SIZE == 8

struct DrmAmdgpuCtxIn
	op:       u32
	flags:    u32
	ctx_id:   u32
	priority: i32
end
assert DrmAmdgpuCtxIn.SIZE == 16

struct DrmAmdgpuCtxAllocOut
	ctx_id: u32
	_pad:   u32
end
assert DrmAmdgpuCtxAllocOut.SIZE == 8

struct DrmAmdgpuCtxStateOut, layout=c
	flags:        u64
	hangs:        u32
	reset_status: u32
end
assert DrmAmdgpuCtxStateOut.SIZE == 16

struct DrmAmdgpuBoListIn
	operation:    u32
	list_handle:  u32
	bo_number:    u32
	bo_info_size: u32
	bo_info_ptr:  u64
end
assert DrmAmdgpuBoListIn.SIZE == 24

struct DrmAmdgpuBoListEntry
	bo_handle:   u32
	bo_priority: u32
end
assert DrmAmdgpuBoListEntry.SIZE == 8

struct DrmAmdgpuBoListOut
	list_handle: u32
	_pad:        u32
end
assert DrmAmdgpuBoListOut.SIZE == 8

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

struct DrmAmdgpuCsIn
	ctx_id:         u32
	bo_list_handle: u32
	num_chunks:     u32
	flags:          u32
	chunks:         u64
end
assert DrmAmdgpuCsIn.SIZE == 24

struct DrmAmdgpuCsOut
	handle: u64
end
assert DrmAmdgpuCsOut.SIZE == 8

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

struct DrmAmdgpuCsChunkSyncobj
	handle: u32
	flags:  u32
	point:  u64
end
assert DrmAmdgpuCsChunkSyncobj.SIZE == 16

struct DrmAmdgpuWaitCsIn
	handle:      u64
	timeout:     u64
	ip_type:     u32
	ip_instance: u32
	ring:        u32
	ctx_id:      u32
end
assert DrmAmdgpuWaitCsIn.SIZE == 32

struct DrmAmdgpuWaitCsOut
	status: u64
end
assert DrmAmdgpuWaitCsOut.SIZE == 8

struct DrmAmdgpuGemWaitIdleIn
	handle:  u32
	flags:   u32
	timeout: u64
end
assert DrmAmdgpuGemWaitIdleIn.SIZE == 16

struct DrmAmdgpuGemWaitIdleOut
	status: u32
	domain: u32
end
assert DrmAmdgpuGemWaitIdleOut.SIZE == 8

struct DrmAmdgpuInfo
	return_pointer: u64
	return_size:    u32
	query:          u32
	param0:         u32         // query_hw_ip.type / read_mmr_reg.dword_offset / etc.
	param1:         u32         // query_hw_ip.ip_instance / read_mmr_reg.count / etc.
	param2:         u32
	param3:         u32
end
assert DrmAmdgpuInfo.SIZE == 32
assert DrmAmdgpuInfo.param0 == 16
assert DrmAmdgpuInfo.param1 == 20

struct DrmAmdgpuHeapInfo
	total_heap_size:  u64
	usable_heap_size: u64
	heap_usage:       u64
	max_allocation:   u64
end
assert DrmAmdgpuHeapInfo.SIZE == 32

struct DrmAmdgpuMemoryInfo
	vram:                DrmAmdgpuHeapInfo
	cpu_accessible_vram: DrmAmdgpuHeapInfo
	gtt:                 DrmAmdgpuHeapInfo
end
assert DrmAmdgpuMemoryInfo.SIZE == 96

struct DrmAmdgpuInfoHwIp
	hw_ip_version_major:  u32
	hw_ip_version_minor:  u32
	capabilities_flags:   u64
	ib_start_alignment:   u32
	ib_size_alignment:    u32
	available_rings:      u32
	ip_discovery_version: u32
	userq_num_slots:      u32
	_pad0:                u32
end
assert DrmAmdgpuInfoHwIp.SIZE == 40
assert DrmAmdgpuInfoHwIp.ib_start_alignment == 16
assert DrmAmdgpuInfoHwIp.available_rings == 24
assert DrmAmdgpuInfoHwIp.ip_discovery_version == 28

struct DrmAmdgpuInfoDevice
	device_id:                     u32          // +0
	chip_rev:                      u32          // +4
	external_rev:                  u32          // +8
	pci_rev:                       u32          // +12
	family:                        u32          // +16
	num_shader_engines:            u32          // +20
	num_shader_arrays_per_engine:  u32          // +24
	gpu_counter_freq:              u32          // +28 (kHz)
	max_engine_clock:              u64          // +32 (kHz)
	max_memory_clock:              u64          // +40 (kHz)
	cu_active_number:              u32          // +48
	cu_ao_mask:                    u32          // +52
	cu_bitmap:                     u32[16]      // +56..119
	enabled_rb_pipes_mask:         u32          // +120
	num_rb_pipes:                  u32          // +124
	num_hw_gfx_contexts:           u32          // +128
	pcie_gen:                      u32          // +132
	ids_flags:                     u64          // +136
	virtual_address_offset:        u64          // +144
	virtual_address_max:           u64          // +152
	virtual_address_alignment:     u32          // +160
	pte_fragment_size:             u32          // +164
	gart_page_size:                u32          // +168
	ce_ram_size:                   u32          // +172
	vram_type:                     u32          // +176
	vram_bit_width:                u32          // +180
	vce_harvest_config:            u32          // +184
	gc_double_offchip_lds_buf:     u32          // +188
	prim_buf_gpu_addr:             u64          // +192
	pos_buf_gpu_addr:              u64          // +200
	cntl_sb_buf_gpu_addr:          u64          // +208
	param_buf_gpu_addr:            u64          // +216
	prim_buf_size:                 u32          // +224
	pos_buf_size:                  u32          // +228
	cntl_sb_buf_size:              u32          // +232
	param_buf_size:                u32          // +236
	wave_front_size:               u32          // +240
	num_shader_visible_vgprs:      u32          // +244
	num_cu_per_sh:                 u32          // +248
	num_tcc_blocks:                u32          // +252
	gs_vgt_table_depth:            u32          // +256
	gs_prim_buffer_depth:          u32          // +260
	max_gs_waves_per_vgt:          u32          // +264
	pcie_num_lanes:                u32          // +268
	cu_ao_bitmap:                  u32[16]      // +272..335
	high_va_offset:                u64          // +336
	high_va_max:                   u64          // +344
	pa_sc_tile_steering_override:  u32          // +352
	_pad1:                         u32          // +356
	tcc_disabled_mask:             u64          // +360
	min_engine_clock:              u64          // +368
	min_memory_clock:              u64          // +376
	tcp_cache_size:                u32          // +384
	num_sqc_per_wgp:               u32          // +388
	sqc_data_cache_size:           u32          // +392
	sqc_inst_cache_size:           u32          // +396
	gl1c_cache_size:               u32          // +400
	gl2c_cache_size:               u32          // +404
	mall_size:                     u64          // +408
	enabled_rb_pipes_mask_hi:      u32          // +416
	shadow_size:                   u32          // +420
	shadow_alignment:              u32          // +424
	csa_size:                      u32          // +428
	csa_alignment:                 u32          // +432
	userq_ip_mask:                 u32          // +436
end
assert DrmAmdgpuInfoDevice.SIZE == 440
assert DrmAmdgpuInfoDevice.family == 16
assert DrmAmdgpuInfoDevice.gpu_counter_freq == 28
assert DrmAmdgpuInfoDevice.max_engine_clock == 32
assert DrmAmdgpuInfoDevice.cu_active_number == 48
assert DrmAmdgpuInfoDevice.enabled_rb_pipes_mask == 120
assert DrmAmdgpuInfoDevice.virtual_address_offset == 144
assert DrmAmdgpuInfoDevice.virtual_address_max == 152
assert DrmAmdgpuInfoDevice.virtual_address_alignment == 160
assert DrmAmdgpuInfoDevice.wave_front_size == 240
assert DrmAmdgpuInfoDevice.num_shader_visible_vgprs == 244
assert DrmAmdgpuInfoDevice.high_va_offset == 336

DRM_IOCTL_AMDGPU_GEM_CREATE    = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuGemCreateIn.SIZE   << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x00)
DRM_IOCTL_AMDGPU_GEM_MMAP      = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuGemMmapIn.SIZE     << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x01)
DRM_IOCTL_AMDGPU_CTX           = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuCtxIn.SIZE         << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x02)
DRM_IOCTL_AMDGPU_BO_LIST       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuBoListIn.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x03)
DRM_IOCTL_AMDGPU_CS            = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuCsIn.SIZE          << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x04)
DRM_IOCTL_AMDGPU_INFO          = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmAmdgpuInfo.SIZE          << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x05)
DRM_IOCTL_AMDGPU_GEM_WAIT_IDLE = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuGemWaitIdleIn.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x07)
DRM_IOCTL_AMDGPU_GEM_VA        = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmAmdgpuGemVa.SIZE         << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x08)
DRM_IOCTL_AMDGPU_WAIT_CS       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmAmdgpuWaitCsIn.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x09)

assert DRM_IOCTL_AMDGPU_GEM_CREATE    == 0xc0206440
assert DRM_IOCTL_AMDGPU_GEM_MMAP      == 0xc0086441
assert DRM_IOCTL_AMDGPU_CTX           == 0xc0106442
assert DRM_IOCTL_AMDGPU_BO_LIST       == 0xc0186443
assert DRM_IOCTL_AMDGPU_CS            == 0xc0186444
assert DRM_IOCTL_AMDGPU_INFO          == 0x40206445
assert DRM_IOCTL_AMDGPU_GEM_WAIT_IDLE == 0xc0106447
assert DRM_IOCTL_AMDGPU_GEM_VA        == 0x40406448
assert DRM_IOCTL_AMDGPU_WAIT_CS       == 0xc0206449

// ---- DRM PRIME (DMA-BUF Export) & FourCC Formats (<drm/drm.h>, <drm/drm_fourcc.h>) ----
DRM_CLOEXEC           = 0x80000
DRM_RDWR              = 0x2
DRM_FORMAT_XRGB8888   = 0x34325258 // 'X','R','2','4'
DRM_FORMAT_ARGB8888   = 0x34325241 // 'A','R','2','4'
DRM_FORMAT_MOD_LINEAR = 0

struct DrmPrimeHandle
	handle: u32                 // +0  GEM buffer handle
	flags:  u32                 // +4  DRM_CLOEXEC | DRM_RDWR
	fd:     i32                 // +8  returned DMA-BUF file descriptor
end
assert DrmPrimeHandle.SIZE == 12
assert DrmPrimeHandle.fd == 8

DRM_IOCTL_PRIME_HANDLE_TO_FD = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmPrimeHandle.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | 0x2d
assert DRM_IOCTL_PRIME_HANDLE_TO_FD == 0xc00c642d

// ============================================================================
// Intel Xe DRM uAPI (<drm/xe_drm.h>)
// ============================================================================

enum XeDeviceQuery
	ENGINES = 0
	MEM_REGIONS = 1
	CONFIG = 2
	GT_LIST = 3
	HWCONFIG = 4
	GT_TOPOLOGY = 5
	ENGINE_CYCLES = 6
end

enum XeConfigParam
	REV_AND_DEVICE_ID = 0
	FLAGS = 1
	MIN_ALIGNMENT = 2
	VA_BITS = 3
	MAX_EXEC_QUEUE_PRIORITY = 4
end

XE_QUERY_CONFIG_FLAG_HAS_VRAM = 1

XE_GT_TYPE_MAIN  = 0
XE_GT_TYPE_MEDIA = 1

enum XeEngineClass
	RENDER = 0
	COPY = 1
	VIDEO_DECODE = 2
	VIDEO_ENHANCE = 3
	COMPUTE = 4
	VM_BIND = 5
end

XE_MEM_REGION_CLASS_SYSMEM = 0
XE_MEM_REGION_CLASS_VRAM   = 1

XE_GEM_FLAG_DEFER_BACKING      = 1 << 0
XE_GEM_FLAG_SCANOUT            = 1 << 1
XE_GEM_FLAG_NEEDS_VISIBLE_VRAM = 1 << 2
XE_GEM_FLAG_NO_COMPRESSION     = 1 << 3
XE_GEM_CPU_CACHING_WB          = 1
XE_GEM_CPU_CACHING_WC          = 2

XE_VM_FLAG_SCRATCH_PAGE = 1 << 0
XE_VM_FLAG_LR_MODE      = 1 << 1
XE_VM_FLAG_FAULT_MODE   = 1 << 2

enum XeVmBindOp
	MAP = 0
	UNMAP = 1
	MAP_USERPTR = 2
	UNMAP_ALL = 3
	PREFETCH = 4
end

XE_VM_BIND_FLAG_READONLY  = 1 << 0
XE_VM_BIND_FLAG_IMMEDIATE = 1 << 1
XE_VM_BIND_FLAG_NULL      = 1 << 2
XE_VM_BIND_FLAG_DUMPABLE  = 1 << 3

XE_SYNC_TYPE_SYNCOBJ          = 0
XE_SYNC_TYPE_TIMELINE_SYNCOBJ = 1
XE_SYNC_TYPE_USER_FENCE       = 2
XE_SYNC_FLAG_SIGNAL           = 1 << 0

enum XeUfenceOp
	EQ = 0
	NEQ = 1
	GT = 2
	GTE = 3
	LT = 4
	LTE = 5
end

XE_UFENCE_FLAG_ABSTIME = 1 << 0

struct DrmXeDeviceQuery
	extensions: u64
	query:      u32
	size:       u32
	data:       u64
	reserved:   u64[2]
end
assert DrmXeDeviceQuery.SIZE == 40
assert DrmXeDeviceQuery.query == 8
assert DrmXeDeviceQuery.data == 16

struct DrmXeQueryConfig
	num_params: u32
	pad:        u32
end
assert DrmXeQueryConfig.SIZE == 8

struct DrmXeGt
	type:             u16
	tile_id:          u16
	gt_id:            u16
	pad:              u16[3]
	reference_clock:  u32
	near_mem_regions: u64
	far_mem_regions:  u64
	ip_ver_major:     u16
	ip_ver_minor:     u16
	ip_ver_rev:       u16
	pad2:             u16
	reserved:         u64[7]
end
assert DrmXeGt.SIZE == 96
assert DrmXeGt.reference_clock == 12
assert DrmXeGt.near_mem_regions == 16
assert DrmXeGt.ip_ver_major == 32
assert DrmXeGt.ip_ver_minor == 34

struct DrmXeQueryGtList
	num_gt: u32
	pad:    u32
end
assert DrmXeQueryGtList.SIZE == 8

struct DrmXeMemRegion
	mem_class:        u16
	instance:         u16
	min_page_size:    u32
	total_size:       u64
	used:             u64
	cpu_visible_size: u64
	cpu_visible_used: u64
	reserved:         u64[6]
end
assert DrmXeMemRegion.SIZE == 88
assert DrmXeMemRegion.min_page_size == 4
assert DrmXeMemRegion.total_size == 8
assert DrmXeMemRegion.cpu_visible_size == 24

struct DrmXeQueryMemRegions
	num_mem_regions: u32
	pad:             u32
end
assert DrmXeQueryMemRegions.SIZE == 8

struct DrmXeGemCreate
	extensions:  u64
	size:        u64
	placement:   u32
	flags:       u32
	vm_id:       u32
	handle:      u32
	cpu_caching: u16
	pad:         u16[3]
	reserved:    u64[2]
end
assert DrmXeGemCreate.SIZE == 56
assert DrmXeGemCreate.placement == 16
assert DrmXeGemCreate.handle == 28
assert DrmXeGemCreate.cpu_caching == 32

struct DrmXeGemMmapOffset
	extensions: u64
	handle:     u32
	flags:      u32
	offset:     u64
	reserved:   u64[2]
end
assert DrmXeGemMmapOffset.SIZE == 40
assert DrmXeGemMmapOffset.offset == 16

struct DrmXeVmCreate
	extensions: u64
	flags:      u32
	vm_id:      u32
	reserved:   u64[2]
end
assert DrmXeVmCreate.SIZE == 32
assert DrmXeVmCreate.vm_id == 12

struct DrmXeVmDestroy
	vm_id:    u32
	pad:      u32
	reserved: u64[2]
end
assert DrmXeVmDestroy.SIZE == 24

struct DrmXeVmBindOp
	extensions:                   u64
	obj:                          u32
	pat_index:                    u16
	pad:                          u16
	obj_offset:                   u64
	range:                        u64
	addr:                         u64
	op:                           u32
	flags:                        u32
	prefetch_mem_region_instance: u32
	pad2:                         u32
	reserved:                     u64[3]
end
assert DrmXeVmBindOp.SIZE == 80
assert DrmXeVmBindOp.obj_offset == 16
assert DrmXeVmBindOp.addr == 32
assert DrmXeVmBindOp.op == 40

struct DrmXeVmBind
	extensions:    u64
	vm_id:         u32
	exec_queue_id: u32
	pad:           u32
	num_binds:     u32
	bind:          DrmXeVmBindOp
	pad2:          u32
	num_syncs:     u32
	syncs:         u64
	reserved:      u64[2]
end
assert DrmXeVmBind.SIZE == 136
assert DrmXeVmBind.bind == 24
assert DrmXeVmBind.num_syncs == 108
assert DrmXeVmBind.syncs == 112

struct DrmXeEngineClassInstance
	engine_class:    u16
	engine_instance: u16
	gt_id:           u16
	pad:             u16
end
assert DrmXeEngineClassInstance.SIZE == 8

struct DrmXeEngine
	instance: DrmXeEngineClassInstance
	reserved: u64[3]
end
assert DrmXeEngine.SIZE == 32

struct DrmXeQueryEngines
	num_engines: u32
	pad:         u32
end
assert DrmXeQueryEngines.SIZE == 8

struct DrmXeExecQueueCreate
	extensions:     u64
	width:          u16
	num_placements: u16
	vm_id:          u32
	flags:          u32
	exec_queue_id:  u32
	instances:      u64
	reserved:       u64[2]
end
assert DrmXeExecQueueCreate.SIZE == 48
assert DrmXeExecQueueCreate.exec_queue_id == 20
assert DrmXeExecQueueCreate.instances == 24

struct DrmXeExecQueueDestroy
	exec_queue_id: u32
	pad:           u32
	reserved:      u64[2]
end
assert DrmXeExecQueueDestroy.SIZE == 24

struct DrmXeExec
	extensions:       u64
	exec_queue_id:    u32
	num_syncs:        u32
	syncs:            u64
	address:          u64
	num_batch_buffer: u16
	pad:              u16[3]
	reserved:         u64[2]
end
assert DrmXeExec.SIZE == 56
assert DrmXeExec.address == 24
assert DrmXeExec.num_batch_buffer == 32

struct DrmXeWaitUserFence
	extensions:    u64
	addr:          u64
	op:            u16
	flags:         u16
	pad:           u32
	value:         u64
	mask:          u64
	timeout:       i64
	exec_queue_id: u32
	pad2:          u32
	reserved:      u64[2]
end
assert DrmXeWaitUserFence.SIZE == 72
assert DrmXeWaitUserFence.value == 24
assert DrmXeWaitUserFence.timeout == 40
assert DrmXeWaitUserFence.exec_queue_id == 48

struct DrmXeSync
	extensions:     u64
	type:           u32
	flags:          u32
	handle:         u64
	timeline_value: u64
	reserved:       u64[2]
end
assert DrmXeSync.SIZE == 48
assert DrmXeSync.type == 8
assert DrmXeSync.handle == 16
assert DrmXeSync.timeline_value == 24

DRM_IOCTL_XE_DEVICE_QUERY       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmXeDeviceQuery.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x00)
DRM_IOCTL_XE_GEM_CREATE         = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmXeGemCreate.SIZE        << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x01)
DRM_IOCTL_XE_GEM_MMAP_OFFSET    = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmXeGemMmapOffset.SIZE    << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x02)
DRM_IOCTL_XE_VM_CREATE          = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmXeVmCreate.SIZE         << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x03)
DRM_IOCTL_XE_VM_DESTROY         = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmXeVmDestroy.SIZE        << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x04)
DRM_IOCTL_XE_VM_BIND            = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmXeVmBind.SIZE           << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x05)
DRM_IOCTL_XE_EXEC_QUEUE_CREATE  = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmXeExecQueueCreate.SIZE  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x06)
DRM_IOCTL_XE_EXEC_QUEUE_DESTROY = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmXeExecQueueDestroy.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x07)
DRM_IOCTL_XE_EXEC               = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmXeExec.SIZE             << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x09)
DRM_IOCTL_XE_WAIT_USER_FENCE    = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmXeWaitUserFence.SIZE    << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x0a)

assert DRM_IOCTL_XE_DEVICE_QUERY       == 0xc0286440
assert DRM_IOCTL_XE_GEM_CREATE         == 0xc0386441
assert DRM_IOCTL_XE_GEM_MMAP_OFFSET    == 0xc0286442
assert DRM_IOCTL_XE_VM_CREATE          == 0xc0206443
assert DRM_IOCTL_XE_VM_DESTROY         == 0x40186444
assert DRM_IOCTL_XE_VM_BIND            == 0x40886445
assert DRM_IOCTL_XE_EXEC_QUEUE_CREATE  == 0xc0306446
assert DRM_IOCTL_XE_EXEC_QUEUE_DESTROY == 0x40186447
assert DRM_IOCTL_XE_EXEC               == 0x40386449
assert DRM_IOCTL_XE_WAIT_USER_FENCE    == 0xc048644a

// ============================================================================
// NVIDIA Nouveau DRM uAPI (<drm/nouveau_drm.h>)
// ============================================================================

NOUVEAU_GETPARAM_PCI_VENDOR       = 3
NOUVEAU_GETPARAM_PCI_DEVICE       = 4
NOUVEAU_GETPARAM_BUS_TYPE         = 5
NOUVEAU_GETPARAM_FB_SIZE          = 8
NOUVEAU_GETPARAM_AGP_SIZE         = 9
NOUVEAU_GETPARAM_CHIPSET_ID       = 11
NOUVEAU_GETPARAM_VM_VRAM_BASE     = 12
NOUVEAU_GETPARAM_GRAPH_UNITS      = 13
NOUVEAU_GETPARAM_PTIMER_TIME      = 14
NOUVEAU_GETPARAM_HAS_BO_USAGE     = 15
NOUVEAU_GETPARAM_HAS_PAGEFLIP     = 16
NOUVEAU_GETPARAM_EXEC_PUSH_MAX    = 17
NOUVEAU_GETPARAM_VRAM_BAR_SIZE    = 18
NOUVEAU_GETPARAM_VRAM_USED        = 19
NOUVEAU_GETPARAM_HAS_VMA_TILEMODE = 20

NOUVEAU_FIFO_ENGINE_GR            = 0x01
NOUVEAU_FIFO_ENGINE_VP            = 0x02
NOUVEAU_FIFO_ENGINE_PPP           = 0x04
NOUVEAU_FIFO_ENGINE_BSP           = 0x08
NOUVEAU_FIFO_ENGINE_CE            = 0x30
NOUVEAU_FIFO_ENGINE_NVDEC         = 0x300

NOUVEAU_GEM_DOMAIN_CPU            = 1 << 0
NOUVEAU_GEM_DOMAIN_VRAM           = 1 << 1
NOUVEAU_GEM_DOMAIN_GART           = 1 << 2
NOUVEAU_GEM_DOMAIN_MAPPABLE       = 1 << 3
NOUVEAU_GEM_DOMAIN_COHERENT       = 1 << 4
NOUVEAU_GEM_DOMAIN_NO_SHARE       = 1 << 5

NOUVEAU_GEM_CPU_PREP_NOWAIT       = 0x00000001
NOUVEAU_GEM_CPU_PREP_WRITE        = 0x00000004

DRM_NOUVEAU_SYNC_SYNCOBJ          = 0x0
DRM_NOUVEAU_SYNC_TIMELINE_SYNCOBJ = 0x1
DRM_NOUVEAU_SYNC_TYPE_MASK        = 0xf

DRM_NOUVEAU_VM_BIND_OP_MAP        = 0x0
DRM_NOUVEAU_VM_BIND_OP_UNMAP      = 0x1
DRM_NOUVEAU_VM_BIND_SPARSE        = 1 << 8
DRM_NOUVEAU_VM_BIND_RUN_ASYNC     = 0x1

DRM_NOUVEAU_EXEC_PUSH_NO_PREFETCH = 0x1

struct DrmNouveauGetParam
	param: u64
	value: u64
end
assert DrmNouveauGetParam.SIZE == 16
assert DrmNouveauGetParam.value == 8

struct DrmNouveauSubchan
	handle:  u32
	grclass: u32
end
assert DrmNouveauSubchan.SIZE == 8

struct DrmNouveauChannelAlloc
	fb_ctxdma_handle: u32
	tt_ctxdma_handle: u32
	channel:          i32
	pushbuf_domains:  u32
	notifier_handle:  u32
	subchan:          DrmNouveauSubchan[8]
	nr_subchan:       u32
end
assert DrmNouveauChannelAlloc.SIZE == 88
assert DrmNouveauChannelAlloc.channel == 8
assert DrmNouveauChannelAlloc.notifier_handle == 16
assert DrmNouveauChannelAlloc.subchan == 20
assert DrmNouveauChannelAlloc.nr_subchan == 84

struct DrmNouveauChannelFree
	channel: i32
end
assert DrmNouveauChannelFree.SIZE == 4

struct DrmNouveauGemInfo
	handle:     u32
	domain:     u32
	size:       u64
	offset:     u64
	map_handle: u64
	tile_mode:  u32
	tile_flags: u32
end
assert DrmNouveauGemInfo.SIZE == 40
assert DrmNouveauGemInfo.size == 8
assert DrmNouveauGemInfo.map_handle == 24
assert DrmNouveauGemInfo.tile_mode == 32

struct DrmNouveauGemNew
	info:         DrmNouveauGemInfo
	channel_hint: u32
	align:        u32
end
assert DrmNouveauGemNew.SIZE == 48
assert DrmNouveauGemNew.channel_hint == 40
assert DrmNouveauGemNew.align == 44

struct DrmNouveauGemCpuPrep
	handle: u32
	flags:  u32
end
assert DrmNouveauGemCpuPrep.SIZE == 8

struct DrmNouveauGemCpuFini
	handle: u32
end
assert DrmNouveauGemCpuFini.SIZE == 4

struct DrmNouveauSync
	flags:          u32
	handle:         u32
	timeline_value: u64
end
assert DrmNouveauSync.SIZE == 16
assert DrmNouveauSync.timeline_value == 8

struct DrmNouveauVmInit
	kernel_managed_addr: u64
	kernel_managed_size: u64
end
assert DrmNouveauVmInit.SIZE == 16
assert DrmNouveauVmInit.kernel_managed_size == 8

struct DrmNouveauVmBindOp
	op:        u32
	flags:     u32
	handle:    u32
	pad:       u32
	addr:      u64
	bo_offset: u64
	range:     u64
end
assert DrmNouveauVmBindOp.SIZE == 40
assert DrmNouveauVmBindOp.handle == 8
assert DrmNouveauVmBindOp.addr == 16
assert DrmNouveauVmBindOp.bo_offset == 24
assert DrmNouveauVmBindOp.range == 32

struct DrmNouveauVmBind
	op_count:   u32
	flags:      u32
	wait_count: u32
	sig_count:  u32
	wait_ptr:   u64
	sig_ptr:    u64
	op_ptr:     u64
end
assert DrmNouveauVmBind.SIZE == 40
assert DrmNouveauVmBind.wait_ptr == 16
assert DrmNouveauVmBind.sig_ptr == 24
assert DrmNouveauVmBind.op_ptr == 32

struct DrmNouveauExecPush
	va:     u64
	va_len: u32
	flags:  u32
end
assert DrmNouveauExecPush.SIZE == 16
assert DrmNouveauExecPush.va_len == 8
assert DrmNouveauExecPush.flags == 12

struct DrmNouveauExec
	channel:    u32
	push_count: u32
	wait_count: u32
	sig_count:  u32
	wait_ptr:   u64
	sig_ptr:    u64
	push_ptr:   u64
end
assert DrmNouveauExec.SIZE == 40
assert DrmNouveauExec.wait_ptr == 16
assert DrmNouveauExec.sig_ptr == 24
assert DrmNouveauExec.push_ptr == 32

DRM_IOCTL_NOUVEAU_GETPARAM      = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauGetParam.SIZE     << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x00)
DRM_IOCTL_NOUVEAU_CHANNEL_ALLOC = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauChannelAlloc.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x02)
DRM_IOCTL_NOUVEAU_CHANNEL_FREE  = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmNouveauChannelFree.SIZE  << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x03)
DRM_IOCTL_NOUVEAU_VM_INIT       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauVmInit.SIZE       << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x10)
DRM_IOCTL_NOUVEAU_VM_BIND       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauVmBind.SIZE       << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x11)
DRM_IOCTL_NOUVEAU_EXEC          = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauExec.SIZE         << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x12)
DRM_IOCTL_NOUVEAU_GEM_NEW       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauGemNew.SIZE       << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x40)
DRM_IOCTL_NOUVEAU_GEM_CPU_PREP  = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmNouveauGemCpuPrep.SIZE   << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x42)
DRM_IOCTL_NOUVEAU_GEM_CPU_FINI  = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmNouveauGemCpuFini.SIZE   << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x43)
DRM_IOCTL_NOUVEAU_GEM_INFO      = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmNouveauGemInfo.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x44)

assert DRM_IOCTL_NOUVEAU_GETPARAM      == 0xc0106440
assert DRM_IOCTL_NOUVEAU_CHANNEL_ALLOC == 0xc0586442
assert DRM_IOCTL_NOUVEAU_CHANNEL_FREE  == 0x40046443
assert DRM_IOCTL_NOUVEAU_VM_INIT       == 0xc0106450
assert DRM_IOCTL_NOUVEAU_VM_BIND       == 0xc0286451
assert DRM_IOCTL_NOUVEAU_EXEC          == 0xc0286452
assert DRM_IOCTL_NOUVEAU_GEM_NEW       == 0xc0306480
assert DRM_IOCTL_NOUVEAU_GEM_CPU_PREP  == 0x40086482
assert DRM_IOCTL_NOUVEAU_GEM_CPU_FINI  == 0x40046483
assert DRM_IOCTL_NOUVEAU_GEM_INFO      == 0xc0286484

// ============================================================================
// Intel i915 DRM uAPI (<drm/i915_drm.h>, Gen8 Broadwell .. Gen12.7 MTL/DG2)
// ============================================================================

I915_PARAM_CHIPSET_ID             = 4
I915_PARAM_HAS_ALIASING_PPGTT     = 18
I915_PARAM_MMAP_VERSION           = 30
I915_PARAM_HAS_EXEC_SOFTPIN       = 37
I915_PARAM_MMAP_GTT_VERSION       = 40
I915_PARAM_HAS_EXEC_BATCH_FIRST   = 48
I915_PARAM_HAS_CONTEXT_ISOLATION  = 50
I915_PARAM_CS_TIMESTAMP_FREQUENCY = 51

I915_MEMORY_CLASS_SYSTEM = 0
I915_MEMORY_CLASS_DEVICE = 1

I915_GEM_CREATE_EXT_MEMORY_REGIONS = 0
I915_GEM_CREATE_EXT_FLAG_NEEDS_CPU_ACCESS = 1 << 0

I915_MMAP_WC = 1

I915_MMAP_OFFSET_GTT   = 0
I915_MMAP_OFFSET_WC    = 1
I915_MMAP_OFFSET_WB    = 2
I915_MMAP_OFFSET_UC    = 3
I915_MMAP_OFFSET_FIXED = 4

I915_CACHING_NONE    = 0
I915_CACHING_CACHED  = 1
I915_CACHING_DISPLAY = 2

EXEC_OBJECT_WRITE                = 1 << 2
EXEC_OBJECT_SUPPORTS_48B_ADDRESS = 1 << 3
EXEC_OBJECT_PINNED               = 1 << 4
EXEC_OBJECT_ASYNC                = 1 << 6

I915_EXEC_DEFAULT        = 0
I915_EXEC_RENDER         = 1
I915_EXEC_NO_RELOC       = 1 << 11
I915_EXEC_BATCH_FIRST    = 1 << 18
I915_EXEC_FENCE_ARRAY    = 1 << 19
I915_EXEC_USE_EXTENSIONS = 1 << 21

I915_EXEC_FENCE_WAIT   = 1 << 0
I915_EXEC_FENCE_SIGNAL = 1 << 1

I915_CONTEXT_CREATE_FLAGS_USE_EXTENSIONS = 1 << 0
I915_CONTEXT_CREATE_EXT_SETPARAM         = 0

I915_CONTEXT_PARAM_GTT_SIZE = 3
I915_CONTEXT_PARAM_VM       = 9
I915_CONTEXT_PARAM_ENGINES  = 10

I915_ENGINE_CLASS_RENDER        = 0
I915_ENGINE_CLASS_COPY          = 1
I915_ENGINE_CLASS_VIDEO         = 2
I915_ENGINE_CLASS_VIDEO_ENHANCE = 3
I915_ENGINE_CLASS_COMPUTE       = 4

DRM_I915_QUERY_ENGINE_INFO    = 2
DRM_I915_QUERY_MEMORY_REGIONS = 4

struct DrmI915Getparam
	param: i32
	pad:   u32
	value: u64
end
assert DrmI915Getparam.SIZE == 16
assert DrmI915Getparam.value == 8

struct DrmI915UserExtension
	next_extension: u64
	name:           u32
	flags:          u32
	rsvd:           u32[4]
end
assert DrmI915UserExtension.SIZE == 32
assert DrmI915UserExtension.name == 8
assert DrmI915UserExtension.flags == 12

struct DrmI915GemCreate
	size:   u64
	handle: u32
	pad:    u32
end
assert DrmI915GemCreate.SIZE == 16
assert DrmI915GemCreate.handle == 8

struct DrmI915GemMemoryClassInstance
	memory_class:    u16
	memory_instance: u16
end
assert DrmI915GemMemoryClassInstance.SIZE == 4

struct DrmI915GemCreateExt
	size:       u64
	handle:     u32
	flags:      u32
	extensions: u64
end
assert DrmI915GemCreateExt.SIZE == 24
assert DrmI915GemCreateExt.handle == 8
assert DrmI915GemCreateExt.extensions == 16

struct DrmI915GemCreateExtMemoryRegions
	base:        DrmI915UserExtension
	pad:         u32
	num_regions: u32
	regions:     u64
end
assert DrmI915GemCreateExtMemoryRegions.SIZE == 48
assert DrmI915GemCreateExtMemoryRegions.num_regions == 36
assert DrmI915GemCreateExtMemoryRegions.regions == 40

struct DrmI915GemMmap
	handle:   u32
	pad:      u32
	offset:   u64
	size:     u64
	addr_ptr: u64
	flags:    u64
end
assert DrmI915GemMmap.SIZE == 40
assert DrmI915GemMmap.addr_ptr == 24

struct DrmI915GemMmapGtt
	handle: u32
	pad:    u32
	offset: u64
end
assert DrmI915GemMmapGtt.SIZE == 16
assert DrmI915GemMmapGtt.offset == 8

struct DrmI915GemMmapOffset
	handle:     u32
	pad:        u32
	offset:     u64
	flags:      u64
	extensions: u64
end
assert DrmI915GemMmapOffset.SIZE == 32
assert DrmI915GemMmapOffset.offset == 8
assert DrmI915GemMmapOffset.flags == 16

struct DrmI915GemCaching
	handle:  u32
	caching: u32
end
assert DrmI915GemCaching.SIZE == 8

struct DrmI915GemExecObject2
	handle:           u32
	relocation_count: u32
	relocs_ptr:       u64
	alignment:        u64
	offset:           u64
	flags:            u64
	rsvd1:            u64
	rsvd2:            u64
end
assert DrmI915GemExecObject2.SIZE == 56
assert DrmI915GemExecObject2.offset == 24
assert DrmI915GemExecObject2.flags == 32

struct DrmI915GemExecFence
	handle: u32
	flags:  u32
end
assert DrmI915GemExecFence.SIZE == 8

struct DrmI915GemExecbuffer2
	buffers_ptr:        u64
	buffer_count:       u32
	batch_start_offset: u32
	batch_len:          u32
	dr1:                u32
	dr4:                u32
	num_cliprects:      u32
	cliprects_ptr:      u64
	flags:              u64
	rsvd1:              u64
	rsvd2:              u64
end
assert DrmI915GemExecbuffer2.SIZE == 64
assert DrmI915GemExecbuffer2.buffer_count == 8
assert DrmI915GemExecbuffer2.cliprects_ptr == 32
assert DrmI915GemExecbuffer2.flags == 40
assert DrmI915GemExecbuffer2.rsvd1 == 48

struct DrmI915GemWait
	bo_handle:  u32
	flags:      u32
	timeout_ns: i64
end
assert DrmI915GemWait.SIZE == 16
assert DrmI915GemWait.timeout_ns == 8

struct DrmI915GemContextCreate
	ctx_id: u32
	pad:    u32
end
assert DrmI915GemContextCreate.SIZE == 8

struct DrmI915GemContextCreateExt
	ctx_id:     u32
	flags:      u32
	extensions: u64
end
assert DrmI915GemContextCreateExt.SIZE == 16
assert DrmI915GemContextCreateExt.extensions == 8

struct DrmI915GemContextDestroy
	ctx_id: u32
	pad:    u32
end
assert DrmI915GemContextDestroy.SIZE == 8

struct DrmI915GemContextParam
	ctx_id: u32
	size:   u32
	param:  u64
	value:  u64
end
assert DrmI915GemContextParam.SIZE == 24
assert DrmI915GemContextParam.param == 8
assert DrmI915GemContextParam.value == 16

struct DrmI915GemContextCreateExtSetparam
	base:  DrmI915UserExtension
	param: DrmI915GemContextParam
end
assert DrmI915GemContextCreateExtSetparam.SIZE == 56
assert DrmI915GemContextCreateExtSetparam.param == 32

struct DrmI915GemVmControl
	extensions: u64
	flags:      u32
	vm_id:      u32
end
assert DrmI915GemVmControl.SIZE == 16
assert DrmI915GemVmControl.vm_id == 12

struct DrmI915QueryItem
	query_id: u64
	length:   i32
	flags:    u32
	data_ptr: u64
end
assert DrmI915QueryItem.SIZE == 24
assert DrmI915QueryItem.data_ptr == 16

struct DrmI915Query
	num_items: u32
	flags:     u32
	items_ptr: u64
end
assert DrmI915Query.SIZE == 16
assert DrmI915Query.items_ptr == 8

struct DrmI915EngineClassInstance
	engine_class:    u16
	engine_instance: u16
end
assert DrmI915EngineClassInstance.SIZE == 4

struct DrmI915EngineInfo
	engine:           DrmI915EngineClassInstance
	rsvd0:            u32
	flags:            u64
	capabilities:     u64
	logical_instance: u16
	rsvd1:            u16[3]
	rsvd2:            u64[3]
end
assert DrmI915EngineInfo.SIZE == 56

struct DrmI915QueryEngineInfo
	num_engines: u32
	rsvd:        u32[3]
end
assert DrmI915QueryEngineInfo.SIZE == 16

struct DrmI915MemoryRegionInfo
	region:                       DrmI915GemMemoryClassInstance
	rsvd0:                        u32
	probed_size:                  u64
	unallocated_size:             u64
	probed_cpu_visible_size:      u64
	unallocated_cpu_visible_size: u64
	rsvd1:                        u64[6]
	end
	assert DrmI915MemoryRegionInfo.SIZE == 88
	assert DrmI915MemoryRegionInfo.probed_size == 8
	assert DrmI915MemoryRegionInfo.probed_cpu_visible_size == 24

	struct DrmI915QueryMemoryRegions
		num_regions: u32
		rsvd:        u32[3]
	end
	assert DrmI915QueryMemoryRegions.SIZE == 16

	DRM_IOCTL_I915_GETPARAM            = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915Getparam.SIZE            << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x06)
	DRM_IOCTL_I915_GEM_CREATE          = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemCreate.SIZE           << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x1b)
	DRM_IOCTL_I915_GEM_MMAP            = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemMmap.SIZE             << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x1e)
	DRM_IOCTL_I915_GEM_MMAP_GTT        = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemMmapGtt.SIZE          << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x24)
	DRM_IOCTL_I915_GEM_MMAP_OFFSET     = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemMmapOffset.SIZE       << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x24)
	DRM_IOCTL_I915_GEM_EXECBUFFER2     = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmI915GemExecbuffer2.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x29)
	DRM_IOCTL_I915_GEM_EXECBUFFER2_WR  = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemExecbuffer2.SIZE      << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x29)
	DRM_IOCTL_I915_GEM_WAIT            = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemWait.SIZE             << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x2c)
	DRM_IOCTL_I915_GEM_CONTEXT_CREATE  = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemContextCreate.SIZE    << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x2d)
	DRM_IOCTL_I915_GEM_CONTEXT_CREATE_EXT = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemContextCreateExt.SIZE << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x2d)
	DRM_IOCTL_I915_GEM_CONTEXT_DESTROY = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmI915GemContextDestroy.SIZE   << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x2e)
	DRM_IOCTL_I915_GEM_SET_CACHING     = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmI915GemCaching.SIZE          << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x2f)
	DRM_IOCTL_I915_GEM_CONTEXT_GETPARAM = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemContextParam.SIZE    << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x34)
	DRM_IOCTL_I915_GEM_CONTEXT_SETPARAM = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemContextParam.SIZE    << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x35)
	DRM_IOCTL_I915_QUERY               = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915Query.SIZE               << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x39)
	DRM_IOCTL_I915_GEM_VM_CREATE       = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemVmControl.SIZE        << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x3a)
	DRM_IOCTL_I915_GEM_VM_DESTROY      = (IOC_WRITE     << IOC_DIRSHIFT) | (DrmI915GemVmControl.SIZE        << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x3b)
	DRM_IOCTL_I915_GEM_CREATE_EXT      = (IOC_READWRITE << IOC_DIRSHIFT) | (DrmI915GemCreateExt.SIZE        << IOC_SIZESHIFT) | (DRM_IOCTL_BASE << IOC_TYPESHIFT) | (DRM_COMMAND_BASE + 0x3c)

	assert DRM_IOCTL_I915_GETPARAM               == 0xc0106446
	assert DRM_IOCTL_I915_GEM_CREATE             == 0xc010645b
	assert DRM_IOCTL_I915_GEM_MMAP               == 0xc028645e
	assert DRM_IOCTL_I915_GEM_MMAP_GTT           == 0xc0106464
	assert DRM_IOCTL_I915_GEM_MMAP_OFFSET        == 0xc0206464
	assert DRM_IOCTL_I915_GEM_EXECBUFFER2        == 0x40406469
	assert DRM_IOCTL_I915_GEM_EXECBUFFER2_WR     == 0xc0406469
	assert DRM_IOCTL_I915_GEM_WAIT               == 0xc010646c
	assert DRM_IOCTL_I915_GEM_CONTEXT_CREATE     == 0xc008646d
	assert DRM_IOCTL_I915_GEM_CONTEXT_CREATE_EXT == 0xc010646d
	assert DRM_IOCTL_I915_GEM_CONTEXT_DESTROY    == 0x4008646e
	assert DRM_IOCTL_I915_GEM_SET_CACHING        == 0x4008646f
	assert DRM_IOCTL_I915_GEM_CONTEXT_GETPARAM   == 0xc0186474
	assert DRM_IOCTL_I915_GEM_CONTEXT_SETPARAM   == 0xc0186475
	assert DRM_IOCTL_I915_QUERY                  == 0xc0106479
	assert DRM_IOCTL_I915_GEM_VM_CREATE          == 0xc010647a
	assert DRM_IOCTL_I915_GEM_VM_DESTROY         == 0x4010647b
	assert DRM_IOCTL_I915_GEM_CREATE_EXT         == 0xc018647c
