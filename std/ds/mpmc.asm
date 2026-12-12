// std/ds/mpmc.asm — Layer 1: Lock-Free Bounded Vyukov Sequence-Counter MPMC Ring Queue
// Dependencies: Layer 1 (std/atomic.asm) — 100% freestanding, zero OS references
// Portable across all 6 ABIs (`sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`).
// Regions: text (0 bytes emitted on import; callers emit atom.text and mpmc.text)

module_version 1, 0, 0

import "../atomic.asm" as atom

struct MpmcSlot, layout=c
	seq: u64    // +0  atomic sequence counter
	val: u64    // +8  user u64 payload
end
assert MpmcSlot.SIZE == 16
assert MpmcSlot.ALIGN == 8
assert MpmcSlot.seq == 0
assert MpmcSlot.val == 8

struct MpmcRing, layout=c
	enq_pos: u64       // +0   atomic producer ticket (cache line 0)
	_pad0:   u8[56]    // +8
	deq_pos: u64       // +64  atomic consumer ticket (cache line 1)
	_pad1:   u8[56]    // +72
	slots:   u64       // +128 *MpmcSlot[cap_pow2] (cache line 2)
	mask:    u64       // +136 cap_pow2 - 1
	cap:     u64       // +144 cap_pow2 (>= 2, power of 2)
	_pad2:   u8[40]    // +152
end
assert MpmcRing.SIZE == 192
assert MpmcRing.ALIGN == 8
assert MpmcRing.enq_pos == 0
assert MpmcRing.deq_pos == 64
assert MpmcRing.slots == 128
assert MpmcRing.mask == 136
assert MpmcRing.cap == 144

// ============================================================================
// Routine Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function init(ring: *MpmcRing, slots: *MpmcSlot, cap_pow2: usize): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function try_push(ring: *MpmcRing, val: u64): bool
contract try_push
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret1, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// hydro: function try_pop(ring: *MpmcRing): (u64, bool)
contract try_pop
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

// hydro: function len(ring: *const MpmcRing): usize
contract len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 64
	stack_net 0
end

// hydro: function capacity(ring: *const MpmcRing): usize
contract capacity
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding core)
// ============================================================================
region text, align=16

// init(arg0=ring, arg1=slots, arg2=cap_pow2) -> ret0=bool
init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let ring_s @ abi.s0, slots_s @ abi.s1, cap_s @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1
		let out @ abi.ret0

		if a0 == 0 then
			out = 0
			ret
		end
		t0 = a0
		t0 &= 7
		if t0 ~= 0 then
			out = 0
			ret
		end
		if a1 == 0 then
			out = 0
			ret
		end
		t0 = a1
		t0 &= 7
		if t0 ~= 0 then
			out = 0
			ret
		end
		if a2 <u 2 then
			out = 0
			ret
		end
		t0 = a2
		t0 -= 1
		t1 = a2
		t1 &= t0
		if t1 ~= 0 then
			out = 0
			ret
		end
		// Reject cap_pow2 >= 2^60 so cap_pow2 * 16 cannot overflow 64-bit
		t0 = a2
		t0 >>= 60
		if t0 ~= 0 then
			out = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			ring_s = a0
			slots_s = a1
			cap_s = a2

			// Initialize slots[i].seq = i, slots[i].val = 0
			t0 = 0
			t1 = slots_s
			while t0 <u cap_s do
				mem64[t1 + MpmcSlot.seq] = t0
				a1 = 0
				mem64[t1 + MpmcSlot.val] = a1
				t1 += MpmcSlot.SIZE
				t0 += 1
			end

			mem64[ring_s + MpmcRing.slots] = slots_s
			t0 = cap_s
			t0 -= 1
			mem64[ring_s + MpmcRing.mask] = t0
			mem64[ring_s + MpmcRing.cap] = cap_s

			// Publish enq_pos = 0 and deq_pos = 0 with release semantics
			a0 = ring_s
			a1 = 0
			invoke atom.store_release_u64 // advise:ignore alias-clobber

			a0 = ring_s
			a0 += MpmcRing.deq_pos
			a1 = 0
			invoke atom.store_release_u64 // advise:ignore alias-clobber

			out = 1
		end
		ret
	end

// try_push(arg0=ring, arg1=val) -> ret0=bool
try_push:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let ring_s @ abi.s0, val_s @ abi.s1, pos_s @ abi.s2, slot_s @ abi.s3, slots_s @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ring_s = a0
			val_s = a1
			slots_s = mem64[ring_s + MpmcRing.slots]

			a0 = ring_s
			invoke atom.load_acquire_u64
			pos_s = r0

			while pos_s >=u 0 do
				// slot = &slots[pos & mask]
				t0 = mem64[ring_s + MpmcRing.mask]
				t0 &= pos_s
				t0 <<= 4
				slot_s = slots_s
				slot_s += t0

				// seq = load_acquire_u64(&slot.seq)
				a0 = slot_s
				invoke atom.load_acquire_u64

				// diff = (i64)(seq - pos)
				t0 = r0
				t0 -= pos_s
				if t0 == 0 then
					// Claim ticket via CAS(enq_pos, pos, pos + 1)
					a0 = ring_s
					a1 = pos_s
					a2 = pos_s
					a2 += 1
					invoke atom.compare_exchange_u64 // advise:ignore alias-clobber
					if r1 ~= 0 then
						mem64[slot_s + MpmcSlot.val] = val_s
						a0 = slot_s
						a1 = pos_s
						a1 += 1
						invoke atom.store_release_u64 // advise:ignore alias-clobber
						r0 = 1
						break
					end
					pos_s = r0
				elseif t0 <s 0 then
					// Queue is full
					r0 = 0
					break
				else
					// Another producer claimed pos; reload enq_pos
					invoke atom.spin_hint
					a0 = ring_s
					invoke atom.load_acquire_u64
					pos_s = r0
				end
			end
		end
		ret
	end

// try_pop(arg0=ring) -> (ret0=val, ret1=bool)
try_pop:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let ring_s @ abi.s0, pos_s @ abi.s1, slot_s @ abi.s2, slots_s @ abi.s3, val_s @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ring_s = a0
			slots_s = mem64[ring_s + MpmcRing.slots]

			a0 = ring_s
			a0 += MpmcRing.deq_pos
			invoke atom.load_acquire_u64
			pos_s = r0
			r1 = 0

			while pos_s >=u 0 do
				// slot = &slots[pos & mask]
				t0 = mem64[ring_s + MpmcRing.mask]
				t0 &= pos_s
				t0 <<= 4
				slot_s = slots_s
				slot_s += t0

				// seq = load_acquire_u64(&slot.seq)
				a0 = slot_s
				invoke atom.load_acquire_u64

				// diff = (i64)(seq - (pos + 1))
				t1 = pos_s
				t1 += 1
				t0 = r0
				t0 -= t1
				if t0 == 0 then
					// Claim ticket via CAS(deq_pos, pos, pos + 1)
					a0 = ring_s
					a0 += MpmcRing.deq_pos
					a1 = pos_s
					a2 = pos_s
					a2 += 1
					invoke atom.compare_exchange_u64 // advise:ignore alias-clobber
					if r1 ~= 0 then
						val_s = mem64[slot_s + MpmcSlot.val]
						a0 = slot_s
						a1 = pos_s
						t0 = mem64[ring_s + MpmcRing.cap]
						a1 += t0
						invoke atom.store_release_u64 // advise:ignore alias-clobber
						r0 = val_s
						r1 = 1
						break
					end
					pos_s = r0
				elseif t0 <s 0 then
					// Queue is empty
					r0 = 0
					r1 = 0
					break
				else
					// Another consumer claimed pos; reload deq_pos
					invoke atom.spin_hint
					a0 = ring_s
					a0 += MpmcRing.deq_pos
					invoke atom.load_acquire_u64
					pos_s = r0
				end
			end
		end
		ret
	end

// len(arg0=ring) -> ret0=usize (approximate snapshot under contention)
len:
	do
		let a0 @ abi.arg0
		let ring_s @ abi.s0, deq_s @ abi.s1
		let t0 @ abi.t0
		let r0 @ abi.ret0

		if a0 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			ring_s = a0
			a0 = ring_s
			a0 += MpmcRing.deq_pos
			invoke atom.load_acquire_u64
			deq_s = r0

			a0 = ring_s
			invoke atom.load_acquire_u64
			r0 -= deq_s
			if r0 <=s 0 then
				r0 = 0
			else
				t0 = mem64[ring_s + MpmcRing.cap]
				if r0 >u t0 then
					r0 = t0
				end
			end
		end
		ret
	end

// capacity(arg0=ring) -> ret0=usize
capacity:
	do
		let a0 @ abi.arg0
		let r0 @ abi.ret0

		if a0 == 0 then
			r0 = 0
			ret
		end
		r0 = mem64[a0 + MpmcRing.cap]
		ret
	end
end
