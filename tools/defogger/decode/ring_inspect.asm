// tools/defogger/decode/ring_inspect.asm — Portable DMA & Descriptor Ring Buffer Inspector
// Targets: sysv_x64, aapcs64, darwin_a64. Zero OS dependencies, 0 bytes emitted on import.
// Decodes: VirtIO 1.x split virtqueue, Intel e1000e/igb/igc & Realtek r8169/r8125 NIC rings,
// NVMe SQ/CQ rings, and xHCI Command/Event/Transfer TRB rings.
// Regions: text, rodata

import "defogger/decode/hw_events.asm" as hwe

// ---- VirtIO 1.x Split Virtqueue ----
VIRTQ_DESC_F_NEXT     = 1
VIRTQ_DESC_F_WRITE    = 2
VIRTQ_DESC_F_INDIRECT = 4

struct VirtqDesc
	addr:  u64
	len:   u32
	flags: u16
	next:  u16
end
assert VirtqDesc.SIZE == 16

struct VirtqUsedElem
	id:  u32
	len: u32
end
assert VirtqUsedElem.SIZE == 8

// ---- Intel e1000e/igb/igc 16-byte Descriptor ----
INTEL_DESC_DD  = 1 << 0
INTEL_DESC_EOP = 1 << 1

struct IntelNicDesc
	addr:    u64
	len:     u16
	csum:    u16
	status:  u8
	errors:  u8
	special: u16
end
assert IntelNicDesc.SIZE == 16

// ---- Realtek r8169/r8125 16-byte Descriptor ----
RTK_DESC_OWN = 1 << 31
RTK_DESC_EOR = 1 << 30
RTK_DESC_FS  = 1 << 29
RTK_DESC_LS  = 1 << 28

struct RealtekNicDesc
	opts1: u32
	opts2: u32
	addr:  u64
end
assert RealtekNicDesc.SIZE == 16

// ---- NVMe Submission & Completion Queue Entries ----
struct NvmeSqe
	cdw0:  u32
	nsid:  u32
	rsvd:  u64
	mptr:  u64
	prp1:  u64
	prp2:  u64
	cdw10: u32
	cdw11: u32
	cdw12: u32
	cdw13: u32
	cdw14: u32
	cdw15: u32
end
assert NvmeSqe.SIZE == 64

struct NvmeCqe
	dw0:          u32
	dw1:          u32
	sq_head:      u16
	sq_id:        u16
	cid:          u16
	status_phase: u16
end
assert NvmeCqe.SIZE == 16

// ---- xHCI 16-byte TRB ----
struct XhciTrb
	param:  u64
	status: u32
	ctrl:   u32
end
assert XhciTrb.SIZE == 16

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract inspect_virtio
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract inspect_nic
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract inspect_nvme
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract inspect_xhci
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// inspect_virtio(buf=arg0, len=arg1, qsize=arg2, out_buf=arg3, out_cap=arg4) -> ret0=written
inspect_virtio:
	do
		let buf @ abi.s0, qsize @ abi.s1, ob @ abi.s2
		let avail_ptr @ abi.s3, used_ptr @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(obuf: hwe.OutBuf, avail_idx: u64, used_idx: u64, cur_i: u64, desc_idx: u64, hops: u64), align 16
			buf := a0
			qsize := a2
			addr_stack @ob, frame.obuf
			mem64[ob + hwe.OutBuf.buf] = a3
			mem64[ob + hwe.OutBuf.cap] = a4
			t0 = 0
			mem64[ob + hwe.OutBuf.len] = t0

			if buf == 0 then
				rv = 0
				goto .done
			end
			if qsize == 0 then
				a0 := ob
				addr.near @a1, s_vq_bad
				invoke hwe.put_cstr
				goto .ret_len
			end
			movi @t0, 32768
			if qsize >u t0 then
				a0 := ob
				addr.near @a1, s_vq_bad
				invoke hwe.put_cstr
				goto .ret_len
			end

			// Compute offsets: desc_sz = qsize*16, avail_sz = 4 + qsize*2 (align 4), used_sz = 4 + qsize*8
			t0 = qsize
			t0 <<= 4                        // desc_sz
			t1 = qsize
			t1 <<= 1
			t1 += 4                         // avail_sz
			t1 += 3
			t1 &= ~3                        // avail_sz aligned to 4
			a0 = qsize
			a0 <<= 3
			a0 += 4                         // used_sz
			a0 += t0
			a0 += t1                        // total required
			if a1 <u a0 then
				a0 := ob
				addr.near @a1, s_vq_bad
				invoke hwe.put_cstr
				goto .ret_len
			end

			avail_ptr = buf
			avail_ptr += t0
			used_ptr = avail_ptr
			used_ptr += t1

			t0 = mem16[avail_ptr + 2]
			mem64[stack + frame.avail_idx] = t0
			t1 = mem16[used_ptr + 2]
			mem64[stack + frame.used_idx] = t1

			// Summary line
			a0 := ob
			addr.near @a1, s_vq_hdr
			invoke hwe.put_cstr
			a0 := ob
			a1 := qsize
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_vq_avail
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.avail_idx]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_vq_used
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.used_idx]
			invoke hwe.put_dec
			a0 := ob
			a1 = 10
			invoke hwe.put_byte

			// Walk available ring entries (capped at qsize)
			t0 = 0
			mem64[stack + frame.cur_i] = t0
.avail_lp:
			t0 = mem64[stack + frame.cur_i]
			t1 = mem64[stack + frame.avail_idx]
			if t0 >=u t1 then
				goto .used_sec
			end
			if t0 >=u qsize then
				goto .used_sec
			end
			a0 = t0
			a0 <<= 1
			a0 += 4
			t1 = mem16[avail_ptr + a0]      // head descriptor index
			mem64[stack + frame.desc_idx] = t1

			a0 := ob
			addr.near @a1, s_vq_chain
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.cur_i]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_vq_head
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.desc_idx]
			invoke hwe.put_dec
			a0 := ob
			a1 = 58                         // ':'
			invoke hwe.put_byte

			t0 = 0
			mem64[stack + frame.hops] = t0
.hop_lp:
			t0 = mem64[stack + frame.hops]
			if t0 >=u qsize then
				goto .hop_done
			end
			t1 = mem64[stack + frame.desc_idx]
			if t1 >=u qsize then
				goto .hop_done
			end
			// Descriptor pointer = buf + desc_idx * 16
			a0 = t1
			a0 <<= 4
			a0 += buf
			// Print " [d<idx> addr=0x.. len=.. flags=..]"
			a0 := ob
			addr.near @a1, s_vq_dopen
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.desc_idx]
			invoke hwe.put_dec

			a0 := ob
			addr.near @a1, s_addr_eq
			invoke hwe.put_cstr
			t1 = mem64[stack + frame.desc_idx]
			t1 <<= 4
			t1 += buf
			a0 := ob
			a1 = mem64[t1 + VirtqDesc.addr]
			invoke hwe.put_hex

			a0 := ob
			addr.near @a1, s_len_eq
			invoke hwe.put_cstr
			t1 = mem64[stack + frame.desc_idx]
			t1 <<= 4
			t1 += buf
			a0 := ob
			a1:32 = mem32[t1 + VirtqDesc.len]
			invoke hwe.put_dec

			a0 := ob
			addr.near @a1, s_fl_eq
			invoke hwe.put_cstr
			t1 = mem64[stack + frame.desc_idx]
			t1 <<= 4
			t1 += buf
			t0 = mem16[t1 + VirtqDesc.flags]
			a1 = t0
			a1 &= VIRTQ_DESC_F_WRITE
			if a1 ~= 0 then
				a0 := ob
				a1 = 87                     // 'W'
				invoke hwe.put_byte
			else
				a0 := ob
				a1 = 82                     // 'R'
				invoke hwe.put_byte
			end
			t1 = mem64[stack + frame.desc_idx]
			t1 <<= 4
			t1 += buf
			t0 = mem16[t1 + VirtqDesc.flags]
			a1 = t0
			a1 &= VIRTQ_DESC_F_NEXT
			if a1 ~= 0 then
				a0 := ob
				a1 = 78                     // 'N'
				invoke hwe.put_byte
			end
			a0 := ob
			a1 = 93                         // ']'
			invoke hwe.put_byte

			t1 = mem64[stack + frame.desc_idx]
			t1 <<= 4
			t1 += buf
			t0 = mem16[t1 + VirtqDesc.flags]
			t0 &= VIRTQ_DESC_F_NEXT
			if t0 == 0 then
				goto .hop_done
			end
			t0 = mem16[t1 + VirtqDesc.next]
			mem64[stack + frame.desc_idx] = t0
			t0 = mem64[stack + frame.hops]
			t0 += 1
			mem64[stack + frame.hops] = t0
			goto .hop_lp

.hop_done:
			a0 := ob
			a1 = 10
			invoke hwe.put_byte
			t0 = mem64[stack + frame.cur_i]
			t0 += 1
			mem64[stack + frame.cur_i] = t0
			goto .avail_lp

.used_sec:
			t0 = 0
			mem64[stack + frame.cur_i] = t0
.used_lp:
			t0 = mem64[stack + frame.cur_i]
			t1 = mem64[stack + frame.used_idx]
			if t0 >=u t1 then
				goto .ret_len
			end
			if t0 >=u qsize then
				goto .ret_len
			end
			a0 := ob
			addr.near @a1, s_vq_used_e
			invoke hwe.put_cstr
			a0 := ob
			a1 = mem64[stack + frame.cur_i]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_vq_uid
			invoke hwe.put_cstr
			t0 = mem64[stack + frame.cur_i]
			t0 <<= 3
			t0 += 4
			a0 := ob
			a1:32 = mem32[used_ptr + t0]
			invoke hwe.put_dec
			a0 := ob
			addr.near @a1, s_len_eq
			invoke hwe.put_cstr
			t0 = mem64[stack + frame.cur_i]
			t0 <<= 3
			t0 += 8
			a0 := ob
			a1:32 = mem32[used_ptr + t0]
			invoke hwe.put_dec
			a0 := ob
			a1 = 10
			invoke hwe.put_byte

			t0 = mem64[stack + frame.cur_i]
			t0 += 1
			mem64[stack + frame.cur_i] = t0
			goto .used_lp

.ret_len:
			rv = mem64[ob + hwe.OutBuf.len]
.done:
		end
		ret
	end

// inspect_nic(buf=arg0, len=arg1, is_realtek=arg2, out_buf=arg3, out_cap=arg4) -> ret0=written
inspect_nic:
	do
		let cur @ abi.s0, cnt @ abi.s1, ob @ abi.s2, is_rtk @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(obuf: hwe.OutBuf), align 16
			cur := a0
			cnt = a1
			cnt >>= 4                       // 16-byte descriptors
			is_rtk := a2
			addr_stack @ob, frame.obuf
			mem64[ob + hwe.OutBuf.buf] = a3
			mem64[ob + hwe.OutBuf.cap] = a4
			t0 = 0
			mem64[ob + hwe.OutBuf.len] = t0

			a0 := ob
			if is_rtk ~= 0 then
				addr.near @a1, s_rtk_hdr
			else
				addr.near @a1, s_intel_hdr
			end
			invoke hwe.put_cstr
			a0 := ob
			a1 := cnt
			invoke hwe.put_dec
			a0 := ob
			a1 = 10
			invoke hwe.put_byte

			idx = 0
			while idx <u cnt do
				if is_rtk ~= 0 then
					// Realtek descriptor: skip if addr==0 and opts1==0
					t0 = mem64[cur + RealtekNicDesc.addr]
					a0:32 = mem32[cur + RealtekNicDesc.opts1]
					t0 |= a0
					if t0 ~= 0 then
						a0 := ob
						addr.near @a1, s_desc_pfx
						invoke hwe.put_cstr
						a0 := ob
						a1 := idx
						invoke hwe.put_dec
						a0 := ob
						a1 = 93             // ']'
						invoke hwe.put_byte
						a0 := ob
						addr.near @a1, s_addr_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem64[cur + RealtekNicDesc.addr]
						invoke hwe.put_hex
						a0 := ob
						addr.near @a1, s_len_eq
						invoke hwe.put_cstr
						a0 := ob
						a1:32 = mem32[cur + RealtekNicDesc.opts1]
						a1 &= 0x3fff
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_fl_eq
						invoke hwe.put_cstr
						t0:32 = mem32[cur + RealtekNicDesc.opts1]
						a1 = t0
						a1 >>= 31
						a1 &= 1
						if a1 ~= 0 then
							a0 := ob
							addr.near @a1, s_f_own
							invoke hwe.put_cstr
						end
						t0:32 = mem32[cur + RealtekNicDesc.opts1]
						a1 = t0
						a1 >>= 30
						a1 &= 1
						if a1 ~= 0 then
							a0 := ob
							addr.near @a1, s_f_eor
							invoke hwe.put_cstr
						end
						t0:32 = mem32[cur + RealtekNicDesc.opts1]
						a1 = t0
						a1 >>= 29
						a1 &= 1
						if a1 ~= 0 then
							a0 := ob
							addr.near @a1, s_f_fs
							invoke hwe.put_cstr
						end
						t0:32 = mem32[cur + RealtekNicDesc.opts1]
						a1 = t0
						a1 >>= 28
						a1 &= 1
						if a1 ~= 0 then
							a0 := ob
							addr.near @a1, s_f_ls
							invoke hwe.put_cstr
						end
						a0 := ob
						a1 = 10
						invoke hwe.put_byte
					end
				else
					// Intel descriptor: skip if addr==0 and len==0 and status==0
					t0 = mem64[cur + IntelNicDesc.addr]
					a0 = mem16[cur + IntelNicDesc.len]
					t0 |= a0
					a0 = mem8[cur + IntelNicDesc.status]
					t0 |= a0
					if t0 ~= 0 then
						a0 := ob
						addr.near @a1, s_desc_pfx
						invoke hwe.put_cstr
						a0 := ob
						a1 := idx
						invoke hwe.put_dec
						a0 := ob
						a1 = 93             // ']'
						invoke hwe.put_byte
						a0 := ob
						addr.near @a1, s_addr_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem64[cur + IntelNicDesc.addr]
						invoke hwe.put_hex
						a0 := ob
						addr.near @a1, s_len_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem16[cur + IntelNicDesc.len]
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_sts_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem8[cur + IntelNicDesc.status]
						invoke hwe.put_hex
						t0 = mem8[cur + IntelNicDesc.status]
						a1 = t0
						a1 &= INTEL_DESC_DD
						if a1 ~= 0 then
							a0 := ob
							addr.near @a1, s_f_dd
							invoke hwe.put_cstr
						end
						t0 = mem8[cur + IntelNicDesc.status]
						a1 = t0
						a1 &= INTEL_DESC_EOP
						if a1 ~= 0 then
							a0 := ob
							addr.near @a1, s_f_eop
							invoke hwe.put_cstr
						end
						a0 := ob
						a1 = 10
						invoke hwe.put_byte
					end
				end
				cur += 16
				idx += 1
			end

			rv = mem64[ob + hwe.OutBuf.len]
		end
		ret
	end

// inspect_nvme(buf=arg0, len=arg1, is_cq=arg2, out_buf=arg3, out_cap=arg4) -> ret0=written
inspect_nvme:
	do
		let cur @ abi.s0, cnt @ abi.s1, ob @ abi.s2, is_cq @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(obuf: hwe.OutBuf), align 16
			cur := a0
			is_cq := a2
			cnt = a1
			if is_cq ~= 0 then
				cnt >>= 4                   // 16-byte CQE
			else
				cnt >>= 6                   // 64-byte SQE
			end
			addr_stack @ob, frame.obuf
			mem64[ob + hwe.OutBuf.buf] = a3
			mem64[ob + hwe.OutBuf.cap] = a4
			t0 = 0
			mem64[ob + hwe.OutBuf.len] = t0

			a0 := ob
			if is_cq ~= 0 then
				addr.near @a1, s_nvme_cq_hdr
			else
				addr.near @a1, s_nvme_sq_hdr
			end
			invoke hwe.put_cstr
			a0 := ob
			a1 := cnt
			invoke hwe.put_dec
			a0 := ob
			a1 = 10
			invoke hwe.put_byte

			idx = 0
			while idx <u cnt do
				if is_cq ~= 0 then
					// CQE: sq_id, cid, phase, sc
					t0:32 = mem32[cur + NvmeCqe.dw0]
					a0 = mem16[cur + NvmeCqe.cid]
					t0 |= a0
					a0 = mem16[cur + NvmeCqe.status_phase]
					t0 |= a0
					if t0 ~= 0 then
						a0 := ob
						addr.near @a1, s_cqe_pfx
						invoke hwe.put_cstr
						a0 := ob
						a1 := idx
						invoke hwe.put_dec
						a0 := ob
						a1 = 93             // ']'
						invoke hwe.put_byte
						a0 := ob
						addr.near @a1, s_cid_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem16[cur + NvmeCqe.cid]
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_sqid_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem16[cur + NvmeCqe.sq_id]
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_phase_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem16[cur + NvmeCqe.status_phase]
						a1 &= 1
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_sc_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem16[cur + NvmeCqe.status_phase]
						a1 >>= 1
						a1 &= 0xff
						invoke hwe.put_hex
						a0 := ob
						a1 = 10
						invoke hwe.put_byte
					end
					cur += NvmeCqe.SIZE
				else
					// SQE: opcode, cid, nsid, prp1
					t0:32 = mem32[cur + NvmeSqe.cdw0]
					a0 = mem64[cur + NvmeSqe.prp1]
					t0 |= a0
					if t0 ~= 0 then
						a0 := ob
						addr.near @a1, s_sqe_pfx
						invoke hwe.put_cstr
						a0 := ob
						a1 := idx
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_op_eq
						invoke hwe.put_cstr
						t0:32 = mem32[cur + NvmeSqe.cdw0]
						t0 &= 0xff
						a0 := ob
						match t0
							when 0x00 then
								addr.near @a1, s_nvop_flush
							when 0x01 then
								addr.near @a1, s_nvop_write
							when 0x02 then
								addr.near @a1, s_nvop_read
							when 0x06 then
								addr.near @a1, s_nvop_ident
							else
								addr.near @a1, s_nvop_other
						end
						invoke hwe.put_cstr
						a0 := ob
						addr.near @a1, s_cid_eq
						invoke hwe.put_cstr
						a0 := ob
						a1:32 = mem32[cur + NvmeSqe.cdw0]
						a1 >>= 16
						a1 &= 0xffff
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_nsid_eq
						invoke hwe.put_cstr
						a0 := ob
						a1:32 = mem32[cur + NvmeSqe.nsid]
						invoke hwe.put_dec
						a0 := ob
						addr.near @a1, s_prp1_eq
						invoke hwe.put_cstr
						a0 := ob
						a1 = mem64[cur + NvmeSqe.prp1]
						invoke hwe.put_hex
						a0 := ob
						a1 = 10
						invoke hwe.put_byte
					end
					cur += NvmeSqe.SIZE
				end
				idx += 1
			end

			rv = mem64[ob + hwe.OutBuf.len]
		end
		ret
	end

// inspect_xhci(buf=arg0, len=arg1, out_buf=arg2, out_cap=arg3) -> ret0=written
inspect_xhci:
	do
		let cur @ abi.s0, cnt @ abi.s1, ob @ abi.s2, idx @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, locals(obuf: hwe.OutBuf), align 16
			cur := a0
			cnt = a1
			cnt >>= 4                       // 16-byte TRBs
			addr_stack @ob, frame.obuf
			mem64[ob + hwe.OutBuf.buf] = a2
			mem64[ob + hwe.OutBuf.cap] = a3
			t0 = 0
			mem64[ob + hwe.OutBuf.len] = t0

			a0 := ob
			addr.near @a1, s_xhci_hdr
			invoke hwe.put_cstr
			a0 := ob
			a1 := cnt
			invoke hwe.put_dec
			a0 := ob
			a1 = 10
			invoke hwe.put_byte

			idx = 0
			while idx <u cnt do
				t0:32 = mem32[cur + XhciTrb.ctrl]
				a0 = mem64[cur + XhciTrb.param]
				t0 |= a0
				if t0 ~= 0 then
					a0 := ob
					addr.near @a1, s_trb_pfx
					invoke hwe.put_cstr
					a0 := ob
					a1 := idx
					invoke hwe.put_dec
					a0 := ob
					addr.near @a1, s_type_eq
					invoke hwe.put_cstr
					t0:32 = mem32[cur + XhciTrb.ctrl]
					t0 >>= 10
					t0 &= 0x3f
					a0 := ob
					match t0
						when 1 then
							addr.near @a1, s_trb_norm
						when 2 then
							addr.near @a1, s_trb_setup
						when 3 then
							addr.near @a1, s_trb_data
						when 4 then
							addr.near @a1, s_trb_stat
						when 6 then
							addr.near @a1, s_trb_link
						when 9 then
							addr.near @a1, s_trb_eslot
						when 11 then
							addr.near @a1, s_trb_adev
						when 12 then
							addr.near @a1, s_trb_cep
						when 32 then
							addr.near @a1, s_trb_xevt
						when 33 then
							addr.near @a1, s_trb_cevt
						when 34 then
							addr.near @a1, s_trb_pevt
						else
							addr.near @a1, s_trb_unk
					end
					invoke hwe.put_cstr

					a0 := ob
					addr.near @a1, s_cyc_eq
					invoke hwe.put_cstr
					a0 := ob
					a1:32 = mem32[cur + XhciTrb.ctrl]
					a1 &= 1
					invoke hwe.put_dec

					a0 := ob
					addr.near @a1, s_cc_eq
					invoke hwe.put_cstr
					a0 := ob
					a1:32 = mem32[cur + XhciTrb.status]
					a1 >>= 24
					a1 &= 0xff
					invoke hwe.put_dec

					a0 := ob
					addr.near @a1, s_slot_eq
					invoke hwe.put_cstr
					a0 := ob
					a1:32 = mem32[cur + XhciTrb.ctrl]
					a1 >>= 24
					a1 &= 0xff
					invoke hwe.put_dec

					a0 := ob
					addr.near @a1, s_param_eq
					invoke hwe.put_cstr
					a0 := ob
					a1 = mem64[cur + XhciTrb.param]
					invoke hwe.put_hex

					a0 := ob
					a1 = 10
					invoke hwe.put_byte
				end
				cur += XhciTrb.SIZE
				idx += 1
			end

			rv = mem64[ob + hwe.OutBuf.len]
		end
		ret
	end

end

region rodata, align=8
s_vq_bad:      byte "error: invalid VirtIO split virtqueue buffer\n", 0
s_vq_hdr:      byte "VirtIO split vq: qsize=", 0
s_vq_avail:    byte " avail.idx=", 0
s_vq_used:     byte " used.idx=", 0
s_vq_chain:    byte "  avail[", 0
s_vq_head:     byte "] head=", 0
s_vq_dopen:    byte " [d", 0
s_vq_used_e:   byte "  used[", 0
s_vq_uid:      byte "] id=", 0
s_intel_hdr:   byte "Intel NIC ring: entries=", 0
s_rtk_hdr:     byte "Realtek NIC ring: entries=", 0
s_desc_pfx:    byte "  desc[", 0
s_addr_eq:     byte " addr=", 0
s_len_eq:      byte " len=", 0
s_fl_eq:       byte " flags=", 0
s_sts_eq:      byte " status=", 0
s_f_dd:        byte " DD", 0
s_f_eop:       byte " EOP", 0
s_f_own:       byte "OWN,", 0
s_f_eor:       byte "EOR,", 0
s_f_fs:        byte "FS,", 0
s_f_ls:        byte "LS,", 0
s_nvme_sq_hdr: byte "NVMe SQ ring: entries=", 0
s_nvme_cq_hdr: byte "NVMe CQ ring: entries=", 0
s_sqe_pfx:     byte "  sqe[", 0
s_cqe_pfx:     byte "  cqe[", 0
s_op_eq:       byte "] op=", 0
s_cid_eq:      byte " cid=", 0
s_nsid_eq:     byte " nsid=", 0
s_prp1_eq:     byte " prp1=", 0
s_sqid_eq:     byte " sq_id=", 0
s_phase_eq:    byte " phase=", 0
s_sc_eq:       byte " sc=", 0
s_nvop_flush:  byte "FLUSH", 0
s_nvop_write:  byte "WRITE", 0
s_nvop_read:   byte "READ", 0
s_nvop_ident:  byte "IDENTIFY", 0
s_nvop_other:  byte "OTHER", 0
s_xhci_hdr:    byte "xHCI TRB ring: entries=", 0
s_trb_pfx:     byte "  trb[", 0
s_type_eq:     byte "] type=", 0
s_cyc_eq:      byte " C=", 0
s_cc_eq:       byte " cc=", 0
s_slot_eq:     byte " slot=", 0
s_param_eq:    byte " param=", 0
s_trb_norm:    byte "NORMAL", 0
s_trb_setup:   byte "SETUP", 0
s_trb_data:    byte "DATA", 0
s_trb_stat:    byte "STATUS", 0
s_trb_link:    byte "LINK", 0
s_trb_eslot:   byte "ENABLE_SLOT", 0
s_trb_adev:    byte "ADDRESS_DEV", 0
s_trb_cep:     byte "CONFIG_EP", 0
s_trb_xevt:    byte "TRANSFER_EVT", 0
s_trb_cevt:    byte "CMD_COMPLETION", 0
s_trb_pevt:    byte "PORT_STATUS_CHG", 0
s_trb_unk:     byte "OTHER", 0
end
