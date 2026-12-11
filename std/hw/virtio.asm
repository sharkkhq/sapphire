// std/hw/virtio.asm — Layer 1: VirtIO 1.x PCI/MMIO v2 Definitions, Device Headers & Split Virtqueue Manager
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

VENDOR_ID  = 0x1af4
MMIO_MAGIC = 0x74726976 // "virt"

// ---- VirtIO 1.x Device IDs ----
DEV_NET     = 1 // advise:ignore enum-opportunity
DEV_BLK     = 2
DEV_CONSOLE = 3
DEV_RNG     = 4
DEV_BALLOON = 5
DEV_SCSI    = 8
DEV_9P      = 9
DEV_GPU     = 16
DEV_INPUT   = 18
DEV_VSOCK   = 19
DEV_SOUND   = 25

// ---- Device Status Bits ----
STATUS_ACKNOWLEDGE = 1
STATUS_DRIVER      = 2
STATUS_DRIVER_OK   = 4
STATUS_FEATURES_OK = 8
STATUS_NEEDS_RESET = 64
STATUS_FAILED      = 128

// ---- Transport Feature Bit Indices ----
F_RING_INDIRECT_DESC = 28
F_RING_EVENT_IDX     = 29
F_VERSION_1          = 32

// ---- VirtIO PCI Vendor-Specific Capability Config Types ----
PCI_CAP_COMMON_CFG = 1 // advise:ignore enum-opportunity
PCI_CAP_NOTIFY_CFG = 2
PCI_CAP_ISR_CFG    = 3
PCI_CAP_DEVICE_CFG = 4
PCI_CAP_PCI_CFG    = 5

// ---- VirtIO MMIO v2 Register Offsets ----
MMIO_MAGIC_VALUE    = 0x000
MMIO_VERSION        = 0x004
MMIO_DEVICE_ID      = 0x008
MMIO_VENDOR_ID      = 0x00c
MMIO_DEV_FEATURES   = 0x010
MMIO_DEV_FEAT_SEL   = 0x014
MMIO_DRV_FEATURES   = 0x020
MMIO_DRV_FEAT_SEL   = 0x024
MMIO_QUEUE_SEL      = 0x030
MMIO_QUEUE_NUM_MAX  = 0x034
MMIO_QUEUE_NUM      = 0x038
MMIO_QUEUE_READY    = 0x044
MMIO_QUEUE_NOTIFY   = 0x050
MMIO_INT_STATUS     = 0x060
MMIO_INT_ACK        = 0x064
MMIO_STATUS         = 0x070
MMIO_QUEUE_DESC_LO  = 0x080
MMIO_QUEUE_DESC_HI  = 0x084
MMIO_QUEUE_DRV_LO   = 0x090
MMIO_QUEUE_DRV_HI   = 0x094
MMIO_QUEUE_DEV_LO   = 0x0a0
MMIO_QUEUE_DEV_HI   = 0x0a4
MMIO_CONFIG_GEN     = 0x0fc
MMIO_CONFIG         = 0x100

// ---- Split Virtqueue Descriptor Flags ----
DESC_F_NEXT     = 1
DESC_F_WRITE    = 2
DESC_F_INDIRECT = 4

// ---- VirtIO Block Request Types & Status ----
BLK_T_IN      = 0 // advise:ignore enum-opportunity
BLK_T_OUT     = 1
BLK_T_FLUSH   = 4
BLK_T_DISCARD = 11

BLK_S_OK     = 0 // advise:ignore enum-opportunity
BLK_S_IOERR  = 1
BLK_S_UNSUPP = 2

// ---- Wire-Packed VirtIO Structures ----
struct PciCommonCfg
	device_feature_select: u32
	device_feature:        u32
	driver_feature_select: u32
	driver_feature:        u32
	msix_config:           u16
	num_queues:            u16
	device_status:         u8
	config_generation:     u8
	queue_select:          u16
	queue_size:            u16
	queue_msix_vector:     u16
	queue_enable:          u16
	queue_notify_off:      u16
	queue_desc:            u64
	queue_driver:          u64
	queue_device:          u64
end
assert PciCommonCfg.SIZE == 56

struct VirtqDesc
	addr:  u64
	len:   u32
	flags: u16
	next:  u16
end
assert VirtqDesc.SIZE == 16

struct VirtqAvailHeader
	flags: u16
	idx:   u16
end
assert VirtqAvailHeader.SIZE == 4

struct VirtqUsedElem
	id:  u32
	len: u32
end
assert VirtqUsedElem.SIZE == 8

struct VirtqUsedHeader
	flags: u16
	idx:   u16
end
assert VirtqUsedHeader.SIZE == 4

struct BlkReqHeader
	req_type: u32
	reserved: u32
	sector:   u64
end
assert BlkReqHeader.SIZE == 16

struct NetHeader
	flags:       u8
	gso_type:    u8
	hdr_len:     u16
	gso_size:    u16
	csum_start:  u16
	csum_offset: u16
	num_buffers: u16
end
assert NetHeader.SIZE == 12

struct GpuCtrlHeader
	req_type: u32
	flags:    u32
	fence_id: u64
	ctx_id:   u32
	ring_idx: u8
	padding:  u8[3]
end
assert GpuCtrlHeader.SIZE == 24

struct InputEvent
	ev_type: u16
	code:    u16
	value:   u32
end
assert InputEvent.SIZE == 8

struct SoundPcmXfer
	stream_id: u32
	reserved:  u32
end
assert SoundPcmXfer.SIZE == 8

struct SoundPcmStatus
	status:        u32
	latency_bytes: u32
end
assert SoundPcmStatus.SIZE == 8

struct SplitQueue, layout=c
	desc_ptr:      u64
	avail_ptr:     u64
	used_ptr:      u64
	queue_size:    u16
	free_head:     u16
	num_free:      u16
	last_used_idx: u16
	avail_idx:     u16
	_pad:          u16[3]
end
assert SplitQueue.SIZE == 40

// hydro: function queue_init(q: *SplitQueue, desc: *VirtqDesc, avail: *u8, used: *u8, queue_size: u16): bool
contract queue_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function alloc_desc(q: *SplitQueue): i32
contract alloc_desc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function free_desc(q: *SplitQueue, head: u16): bool
contract free_desc
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function submit_chain(q: *SplitQueue, head: u16): bool
contract submit_chain
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function poll_used(q: *SplitQueue, out_elem: *VirtqUsedElem): bool
contract poll_used
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

queue_init:
	do
		let q @ abi.arg0, desc @ abi.arg1, avail @ abi.arg2, used @ abi.arg3, qsize @ abi.arg4
		let idx @ abi.arg5, tmp @ abi.t0, ptr @ abi.t1, out @ abi.ret0

		qsize &= 0xffff
		if q == 0 then
			out = 0
			ret
		end
		if desc == 0 then
			out = 0
			ret
		end
		if avail == 0 then
			out = 0
			ret
		end
		if used == 0 then
			out = 0
			ret
		end
		if qsize <u 2 then
			out = 0
			ret
		end
		movi @tmp, 32768
		if qsize >u tmp then
			out = 0
			ret
		end
		// Require power-of-two queue size
		tmp = qsize
		tmp -= 1
		tmp &= qsize
		if tmp ~= 0 then
			out = 0
			ret
		end

		mem64[q + SplitQueue.desc_ptr] = desc
		mem64[q + SplitQueue.avail_ptr] = avail
		mem64[q + SplitQueue.used_ptr] = used
		mem16[q + SplitQueue.queue_size] = qsize
		tmp = 0
		mem16[q + SplitQueue.free_head] = tmp
		mem16[q + SplitQueue.num_free] = qsize
		mem16[q + SplitQueue.last_used_idx] = tmp
		mem16[q + SplitQueue.avail_idx] = tmp

		// Zero avail & used headers
		mem32[avail] = tmp
		mem32[used] = tmp

		// Build free descriptor chain: desc[i].next = i + 1
		idx = 0
		ptr = desc
		while idx <u qsize do
			tmp = 0
			mem64[ptr + VirtqDesc.addr] = tmp
			mem32[ptr + VirtqDesc.len] = tmp
			mem16[ptr + VirtqDesc.flags] = tmp
			tmp = idx
			tmp += 1
			mem16[ptr + VirtqDesc.next] = tmp
			ptr += VirtqDesc.SIZE
			idx += 1
		end
		out = 1
		ret
	end

alloc_desc:
	do
		let q @ abi.arg0, nfree @ abi.arg1, head @ abi.arg2
		let desc @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		if q == 0 then
			out = -1
			ret
		end
		nfree = mem16[q + SplitQueue.num_free]
		if nfree == 0 then
			out = -1
			ret
		end
		head = mem16[q + SplitQueue.free_head]
		tmp = mem16[q + SplitQueue.queue_size]
		if head >=u tmp then
			out = -1
			ret
		end

		desc = mem64[q + SplitQueue.desc_ptr]
		tmp = head
		tmp <<= 4
		desc += tmp
		tmp = mem16[desc + VirtqDesc.next]
		mem16[q + SplitQueue.free_head] = tmp
		nfree -= 1
		mem16[q + SplitQueue.num_free] = nfree
		out = head
		ret
	end

free_desc:
	do
		let q @ abi.arg0, head @ abi.arg1
		let qsize @ abi.arg2, slow @ abi.arg3, fast @ abi.arg4, dflags @ abi.arg5
		let desc @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let base @ abi.s0, max_len @ abi.s1, fsteps @ abi.s2, nfree @ abi.s3

			head &= 0xffff
			if q == 0 then
				out = 0
				goto .done
			end
			qsize = mem16[q + SplitQueue.queue_size]
			if qsize == 0 then
				out = 0
				goto .done
			end
			if head >=u qsize then
				out = 0
				goto .done
			end
			nfree = mem16[q + SplitQueue.num_free]
			if nfree >=u qsize then
				out = 0
				goto .done
			end
			max_len = qsize
			max_len -= nfree
			base = mem64[q + SplitQueue.desc_ptr]

			// Read-only Floyd tortoise-and-hare pre-validation pass (zero mutations on error)
			slow = head
			fast = head
			fsteps = 1
			.validate_loop:
			// Fast step 1
			desc = fast
			desc <<= 4
			desc += base
			dflags = mem16[desc + VirtqDesc.flags]
			dflags &= DESC_F_NEXT
			if dflags == 0 then
				goto .chain_valid
			end
			fast = mem16[desc + VirtqDesc.next]
			if fast >=u qsize then
				out = 0
				goto .done
			end
			fsteps += 1
			if fsteps >u max_len then
				out = 0
				goto .done
			end

			// Fast step 2
			desc = fast
			desc <<= 4
			desc += base
			dflags = mem16[desc + VirtqDesc.flags]
			dflags &= DESC_F_NEXT
			if dflags == 0 then
				goto .chain_valid
			end
			fast = mem16[desc + VirtqDesc.next]
			if fast >=u qsize then
				out = 0
				goto .done
			end
			fsteps += 1
			if fsteps >u max_len then
				out = 0
				goto .done
			end

			// Slow step 1 (guaranteed in-bounds by fast)
			desc = slow
			desc <<= 4
			desc += base
			slow = mem16[desc + VirtqDesc.next]
			if slow == fast then
				out = 0
				goto .done
			end
			goto .validate_loop

			.chain_valid:
			// Chain is proven acyclic, in-bounds, and chain_len + num_free <= queue_size
			.free_loop:
			desc = head
			desc <<= 4
			desc += base
			dflags = mem16[desc + VirtqDesc.flags]
			tmp = mem16[desc + VirtqDesc.next]

			slow = mem16[q + SplitQueue.free_head]
			mem16[desc + VirtqDesc.next] = slow
			slow = 0
			mem16[desc + VirtqDesc.flags] = slow
			mem16[q + SplitQueue.free_head] = head
			nfree += 1
			mem16[q + SplitQueue.num_free] = nfree

			dflags &= DESC_F_NEXT
			if dflags == 0 then
				out = 1
				goto .done
			end
			head = tmp
			goto .free_loop
			.done:
		end
		ret
	end

submit_chain:
	do
		let q @ abi.arg0, head @ abi.arg1
		let qsize @ abi.arg2, aidx @ abi.arg3
		let avail @ abi.t0, slot @ abi.t1, out @ abi.ret0

		head &= 0xffff
		if q == 0 then
			out = 0
			ret
		end
		qsize = mem16[q + SplitQueue.queue_size]
		if qsize == 0 then
			out = 0
			ret
		end
		if head >=u qsize then
			out = 0
			ret
		end

		aidx = mem16[q + SplitQueue.avail_idx]
		slot = qsize
		slot -= 1
		slot &= aidx
		slot <<= 1
		avail = mem64[q + SplitQueue.avail_ptr]
		avail += VirtqAvailHeader.SIZE
		mem16[avail + slot] = head

		aidx += 1
		aidx &= 0xffff
		mem16[q + SplitQueue.avail_idx] = aidx
		avail = mem64[q + SplitQueue.avail_ptr]
		mem16[avail + VirtqAvailHeader.idx] = aidx
		out = 1
		ret
	end

poll_used:
	do
		let q @ abi.arg0, elem @ abi.arg1
		let qsize @ abi.arg2, lidx @ abi.arg3
		let used @ abi.t0, slot @ abi.t1, out @ abi.ret0

		if q == 0 then
			out = 0
			ret
		end
		if elem == 0 then
			out = 0
			ret
		end
		qsize = mem16[q + SplitQueue.queue_size]
		if qsize == 0 then
			out = 0
			ret
		end
		used = mem64[q + SplitQueue.used_ptr]
		lidx = mem16[q + SplitQueue.last_used_idx]
		slot = mem16[used + VirtqUsedHeader.idx]
		if lidx == slot then
			out = 0
			ret
		end

		slot = qsize
		slot -= 1
		slot &= lidx
		slot <<= 3
		used += VirtqUsedHeader.SIZE
		used += slot
		slot = mem64[used]
		mem64[elem] = slot

		lidx += 1
		lidx &= 0xffff
		mem16[q + SplitQueue.last_used_idx] = lidx
		out = 1
		ret
	end
end
