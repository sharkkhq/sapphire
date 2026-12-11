// std/hw/virtio_gpu.asm — Layer 0/1: VirtIO-GPU 1.x 2D & EDID Wire Structs, Constants & Command Initializers
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- Feature Bits & Config Events (VirtIO 1.2 §5.7.3-5.7.4) ----
// Bit indices match std/hw/virtio.asm and <linux/virtio_gpu.h>; *_MASK are bitmasks.
F_VIRGL      = 0
F_EDID       = 1
F_VIRGL_MASK = 1 << 0
F_EDID_MASK  = 1 << 1

EVENT_DISPLAY = 1 << 0

MAX_SCANOUTS = 16

// ---- Control Header Flags ----
FLAG_FENCE         = 1 << 0
FLAG_INFO_RING_IDX = 1 << 1

// ---- 2D & EDID Command Types (VirtIO 1.2 §5.7.6.7) ----
CMD_GET_DISPLAY_INFO        = 0x0100 // advise:ignore enum-opportunity
CMD_RESOURCE_CREATE_2D      = 0x0101
CMD_RESOURCE_UNREF          = 0x0102
CMD_SET_SCANOUT             = 0x0103
CMD_RESOURCE_FLUSH          = 0x0104
CMD_TRANSFER_TO_HOST_2D     = 0x0105
CMD_RESOURCE_ATTACH_BACKING = 0x0106
CMD_RESOURCE_DETACH_BACKING = 0x0107
CMD_GET_CAPSET_INFO         = 0x0108
CMD_GET_CAPSET              = 0x0109
CMD_GET_EDID                = 0x010a

// ---- Response Types (VirtIO 1.2 §5.7.6.7) ----
RESP_OK_NODATA       = 0x1100 // advise:ignore enum-opportunity
RESP_OK_DISPLAY_INFO = 0x1101
RESP_OK_CAPSET_INFO  = 0x1102
RESP_OK_CAPSET       = 0x1103
RESP_OK_EDID         = 0x1104

RESP_ERR_UNSPEC              = 0x1200 // advise:ignore enum-opportunity
RESP_ERR_OUT_OF_MEMORY       = 0x1201
RESP_ERR_INVALID_SCANOUT_ID  = 0x1202
RESP_ERR_INVALID_RESOURCE_ID = 0x1203
RESP_ERR_INVALID_CONTEXT_ID  = 0x1204
RESP_ERR_INVALID_PARAMETER   = 0x1205

// ---- Pixel Formats (VirtIO 1.2 §5.7.6.8) ----
FORMAT_B8G8R8A8_UNORM = 1 // advise:ignore enum-opportunity
FORMAT_B8G8R8X8_UNORM = 2
FORMAT_A8R8G8B8_UNORM = 3
FORMAT_X8R8G8B8_UNORM = 4
FORMAT_R8G8B8A8_UNORM = 67
FORMAT_X8B8G8R8_UNORM = 68
FORMAT_A8B8G8R8_UNORM = 121
FORMAT_R8G8B8X8_UNORM = 134

// ---- Wire-Packed VirtIO-GPU Structures ----
struct GpuConfig
	events_read:  u32
	events_clear: u32
	num_scanouts: u32
	num_capsets:  u32
end
assert GpuConfig.SIZE == 16

struct GpuCtrlHdr
	req_type: u32
	flags:    u32
	fence_id: u64
	ctx_id:   u32
	ring_idx: u8
	padding:  u8[3]
end
assert GpuCtrlHdr.SIZE == 24

struct GpuRect
	x:      u32
	y:      u32
	width:  u32
	height: u32
end
assert GpuRect.SIZE == 16

struct GpuDisplayOne
	r:       GpuRect
	enabled: u32
	flags:   u32
end
assert GpuDisplayOne.SIZE == 24

struct GpuRespDisplayInfo
	hdr:    GpuCtrlHdr
	pmodes: GpuDisplayOne[MAX_SCANOUTS]
end
assert GpuRespDisplayInfo.SIZE == 408

struct GpuResourceCreate2d
	hdr:         GpuCtrlHdr
	resource_id: u32
	format:      u32
	width:       u32
	height:      u32
end
assert GpuResourceCreate2d.SIZE == 40

struct GpuResourceUnref
	hdr:         GpuCtrlHdr
	resource_id: u32
	padding:     u32
end
assert GpuResourceUnref.SIZE == 32

struct GpuSetScanout
	hdr:         GpuCtrlHdr
	r:           GpuRect
	scanout_id:  u32
	resource_id: u32
end
assert GpuSetScanout.SIZE == 48

struct GpuResourceFlush
	hdr:         GpuCtrlHdr
	r:           GpuRect
	resource_id: u32
	padding:     u32
end
assert GpuResourceFlush.SIZE == 48

struct GpuTransferToHost2d
	hdr:         GpuCtrlHdr
	r:           GpuRect
	offset:      u64
	resource_id: u32
	padding:     u32
end
assert GpuTransferToHost2d.SIZE == 56

struct GpuResourceAttachBacking
	hdr:         GpuCtrlHdr
	resource_id: u32
	nr_entries:  u32
end
assert GpuResourceAttachBacking.SIZE == 32

struct GpuResourceDetachBacking
	hdr:         GpuCtrlHdr
	resource_id: u32
	padding:     u32
end
assert GpuResourceDetachBacking.SIZE == 32

struct GpuMemEntry
	addr:    u64
	length:  u32
	padding: u32
end
assert GpuMemEntry.SIZE == 16

struct GpuGetEdid
	hdr:     GpuCtrlHdr
	scanout: u32
	padding: u32
end
assert GpuGetEdid.SIZE == 32

struct GpuRespEdid
	hdr:     GpuCtrlHdr
	size:    u32
	padding: u32
	edid:    u8[1024]
end
assert GpuRespEdid.SIZE == 1056

// ---- Public Contracts ----

// hydro: function init_get_display_info(dst: *GpuCtrlHdr)
contract init_get_display_info
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_resource_create_2d(dst: *GpuResourceCreate2d, res_id: u32, fmt: u32, width: u32, height: u32)
contract init_resource_create_2d
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_set_scanout(dst: *GpuSetScanout, scanout_id: u32, res_id: u32, width: u32, height: u32)
contract init_set_scanout
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_transfer_to_host_2d(dst: *GpuTransferToHost2d, res_id: u32, rect: *const GpuRect, offset: u64)
contract init_transfer_to_host_2d
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_resource_flush(dst: *GpuResourceFlush, res_id: u32, rect: *const GpuRect)
contract init_resource_flush
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function init_get_edid(dst: *GpuGetEdid, scanout_id: u32)
contract init_get_edid
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function resp_is_ok(hdr: *const GpuCtrlHdr): bool
contract resp_is_ok
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

init_get_display_info:
	do
		let dst @ abi.arg0, tmp @ abi.t0

		if dst == 0 then
			ret
		end
		tmp = 0
		mem64[dst + 0] = tmp
		mem64[dst + 8] = tmp
		mem64[dst + 16] = tmp
		tmp = CMD_GET_DISPLAY_INFO
		mem32[dst + GpuCtrlHdr.req_type] = tmp
		ret
	end

init_resource_create_2d:
	do
		let dst @ abi.arg0, res_id @ abi.arg1, fmt @ abi.arg2, width @ abi.arg3, height @ abi.arg4
		let tmp @ abi.t0

		if dst == 0 then
			ret
		end
		tmp = 0
		mem64[dst + 0] = tmp
		mem64[dst + 8] = tmp
		mem64[dst + 16] = tmp
		tmp = CMD_RESOURCE_CREATE_2D
		mem32[dst + GpuCtrlHdr.req_type] = tmp
		mem32[dst + GpuResourceCreate2d.resource_id] = res_id
		mem32[dst + GpuResourceCreate2d.format] = fmt
		mem32[dst + GpuResourceCreate2d.width] = width
		mem32[dst + GpuResourceCreate2d.height] = height
		ret
	end

init_set_scanout:
	do
		let dst @ abi.arg0, scanout_id @ abi.arg1, res_id @ abi.arg2, width @ abi.arg3, height @ abi.arg4
		let tmp @ abi.t0

		if dst == 0 then
			ret
		end
		tmp = 0
		mem64[dst + 0] = tmp
		mem64[dst + 8] = tmp
		mem64[dst + 16] = tmp
		mem64[dst + GpuSetScanout.r] = tmp
		tmp = CMD_SET_SCANOUT
		mem32[dst + GpuCtrlHdr.req_type] = tmp
		mem32[dst + GpuSetScanout.r + GpuRect.width] = width
		mem32[dst + GpuSetScanout.r + GpuRect.height] = height
		mem32[dst + GpuSetScanout.scanout_id] = scanout_id
		mem32[dst + GpuSetScanout.resource_id] = res_id
		ret
	end

init_transfer_to_host_2d:
	do
		let dst @ abi.arg0, res_id @ abi.arg1, rect @ abi.arg2, offset @ abi.arg3
		let tmp @ abi.t0

		if dst == 0 then
			ret
		end
		tmp = 0
		mem64[dst + 0] = tmp
		mem64[dst + 8] = tmp
		mem64[dst + 16] = tmp
		tmp = CMD_TRANSFER_TO_HOST_2D
		mem32[dst + GpuCtrlHdr.req_type] = tmp
		if rect ~= 0 then
			tmp = mem32[rect + GpuRect.x]
			mem32[dst + GpuTransferToHost2d.r + GpuRect.x] = tmp
			tmp = mem32[rect + GpuRect.y]
			mem32[dst + GpuTransferToHost2d.r + GpuRect.y] = tmp
			tmp = mem32[rect + GpuRect.width]
			mem32[dst + GpuTransferToHost2d.r + GpuRect.width] = tmp
			tmp = mem32[rect + GpuRect.height]
			mem32[dst + GpuTransferToHost2d.r + GpuRect.height] = tmp
		else
			tmp = 0
			mem64[dst + GpuTransferToHost2d.r + 0] = tmp
			mem64[dst + GpuTransferToHost2d.r + 8] = tmp
		end
		mem64[dst + GpuTransferToHost2d.offset] = offset
		mem32[dst + GpuTransferToHost2d.resource_id] = res_id
		tmp = 0
		mem32[dst + GpuTransferToHost2d.padding] = tmp
		ret
	end

init_resource_flush:
	do
		let dst @ abi.arg0, res_id @ abi.arg1, rect @ abi.arg2
		let tmp @ abi.t0

		if dst == 0 then
			ret
		end
		tmp = 0
		mem64[dst + 0] = tmp
		mem64[dst + 8] = tmp
		mem64[dst + 16] = tmp
		tmp = CMD_RESOURCE_FLUSH
		mem32[dst + GpuCtrlHdr.req_type] = tmp
		if rect ~= 0 then
			tmp = mem32[rect + GpuRect.x]
			mem32[dst + GpuResourceFlush.r + GpuRect.x] = tmp
			tmp = mem32[rect + GpuRect.y]
			mem32[dst + GpuResourceFlush.r + GpuRect.y] = tmp
			tmp = mem32[rect + GpuRect.width]
			mem32[dst + GpuResourceFlush.r + GpuRect.width] = tmp
			tmp = mem32[rect + GpuRect.height]
			mem32[dst + GpuResourceFlush.r + GpuRect.height] = tmp
		else
			tmp = 0
			mem64[dst + GpuResourceFlush.r + 0] = tmp
			mem64[dst + GpuResourceFlush.r + 8] = tmp
		end
		mem32[dst + GpuResourceFlush.resource_id] = res_id
		tmp = 0
		mem32[dst + GpuResourceFlush.padding] = tmp
		ret
	end

init_get_edid:
	do
		let dst @ abi.arg0, scanout_id @ abi.arg1
		let tmp @ abi.t0

		if dst == 0 then
			ret
		end
		tmp = 0
		mem64[dst + 0] = tmp
		mem64[dst + 8] = tmp
		mem64[dst + 16] = tmp
		tmp = CMD_GET_EDID
		mem32[dst + GpuCtrlHdr.req_type] = tmp
		mem32[dst + GpuGetEdid.scanout] = scanout_id
		tmp = 0
		mem32[dst + GpuGetEdid.padding] = tmp
		ret
	end

resp_is_ok:
	do
		let hdr @ abi.arg0, out @ abi.ret0, kind @ abi.t0, lim @ abi.t1

		if hdr == 0 then
			out = 0
			ret
		end
		kind = mem32[hdr + GpuCtrlHdr.req_type]
		movi @lim, RESP_OK_NODATA
		if kind <u lim then
			out = 0
			ret
		end
		movi @lim, RESP_OK_EDID
		if kind >u lim then
			out = 0
			ret
		end
		out = 1
		ret
	end
end
