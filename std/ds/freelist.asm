// std/ds/freelist.asm — Layer 1: Freestanding caller-backed coalescing extent/interval allocator
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`sysv_x64`, `aapcs64`, `darwin_a64`), pin-safe, `--no-simd` compatible.
// Regions: text

module_version 1, 0, 0

struct Extent, layout=c
	base: u64
	size: u64
end
assert Extent.SIZE == 16
assert Extent.ALIGN == 8
assert Extent.base == 0
assert Extent.size == 8

struct FreeList, layout=c
	extents: ptr
	cap: u64
	count: u64
	avail: u64
end
assert FreeList.SIZE == 32
assert FreeList.ALIGN == 8
assert FreeList.extents == 0
assert FreeList.cap == 8
assert FreeList.count == 16
assert FreeList.avail == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function init(fl: *FreeList, extents: *Extent, cap: usize)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.t0
	stack_max 0
	stack_net 0
end

// hydro: function available(fl: *const FreeList): u64
contract available
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function extent_count(fl: *const FreeList): usize
contract extent_count
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// Frees [base, base + size); requires size > 0 and base + size <= 0xffffffffffffffff (no wrap).
// hydro: function free(fl: *FreeList, base: u64, size: u64): bool
contract free
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// Allocates size bytes aligned to align (0 -> 1, power of 2) with exclusive upper bound
// aligned + size <= max_addr (max_addr == 0 means unbounded up to 0xffffffffffffffff).
// hydro: function alloc(fl: *FreeList, size: u64, align: u64, max_addr: u64): (u64, bool)
contract alloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

init:
	do
		let fl @ abi.arg0, extents @ abi.arg1, cap @ abi.arg2
		let zero @ abi.t0
		zero = 0
		mem64[fl + FreeList.extents] = extents
		mem64[fl + FreeList.cap] = cap
		mem64[fl + FreeList.count] = zero
		mem64[fl + FreeList.avail] = zero
		ret
	end

available:
	do
		let fl @ abi.arg0, res @ abi.ret0
		res = mem64[fl + FreeList.avail]
		ret
	end

extent_count:
	do
		let fl @ abi.arg0, res @ abi.ret0
		res = mem64[fl + FreeList.count]
		ret
	end

free:
	do
		let arg_fl @ abi.arg0, base @ abi.arg1, size @ abi.arg2
		let end_addr @ abi.arg3, merge_left @ abi.arg4, merge_right @ abi.arg5
		let ep @ abi.t0, tmp @ abi.t1, res @ abi.ret0
		let fl @ abi.s0, extents @ abi.s1, count @ abi.s2, idx @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			fl = arg_fl
			if fl == 0 then
				res = 0
				goto .done
			end
			if size == 0 then
				res = 0
				goto .done
			end
			end_addr = base
			end_addr += size
			if end_addr <=u base then
				res = 0
				goto .done
			end
			extents = mem64[fl + FreeList.extents]
			if extents == 0 then
				res = 0
				goto .done
			end
			count = mem64[fl + FreeList.count]
			idx = 0
			while idx <u count do
				ep = idx
				ep <<= 4
				ep += extents
				tmp = mem64[ep + Extent.base]
				if tmp >=u base then
					break
				end
				idx += 1
			end
			merge_left = 0
			if idx >u 0 then
				ep = idx
				ep -= 1
				ep <<= 4
				ep += extents
				tmp = mem64[ep + Extent.base]
				merge_right = mem64[ep + Extent.size]
				tmp += merge_right
				if tmp >u base then
					res = 0
					goto .done
				end
				if tmp == base then
					merge_left = 1
				end
			end
			merge_right = 0
			if idx <u count then
				ep = idx
				ep <<= 4
				ep += extents
				tmp = mem64[ep + Extent.base]
				if end_addr >u tmp then
					res = 0
					goto .done
				end
				if end_addr == tmp then
					merge_right = 1
				end
			end
			if merge_left ~= 0 then
				if merge_right ~= 0 then
					ep = idx
					ep <<= 4
					ep += extents
					tmp = mem64[ep + Extent.size]
					ep -= 16
					end_addr = mem64[ep + Extent.size]
					end_addr += size
					end_addr += tmp
					mem64[ep + Extent.size] = end_addr
					merge_left = idx
					merge_left += 1
					while merge_left <u count do
						ep = merge_left
						ep <<= 4
						ep += extents
						merge_right = ep
						merge_right -= 16
						tmp = mem64[ep + Extent.base]
						mem64[merge_right + Extent.base] = tmp
						tmp = mem64[ep + Extent.size]
						mem64[merge_right + Extent.size] = tmp
						merge_left += 1
					end
					count -= 1
					mem64[fl + FreeList.count] = count
				else
					ep = idx
					ep -= 1
					ep <<= 4
					ep += extents
					tmp = mem64[ep + Extent.size]
					tmp += size
					mem64[ep + Extent.size] = tmp
				end
			else
				if merge_right ~= 0 then
					ep = idx
					ep <<= 4
					ep += extents
					tmp = mem64[ep + Extent.size]
					tmp += size
					mem64[ep + Extent.base] = base
					mem64[ep + Extent.size] = tmp
				else
					ep = mem64[fl + FreeList.cap]
					if count >=u ep then
						res = 0
						goto .done
					end
					merge_left = count
					while merge_left >u idx do
						ep = merge_left
						ep <<= 4
						ep += extents
						merge_right = ep
						merge_right -= 16
						tmp = mem64[merge_right + Extent.base]
						mem64[ep + Extent.base] = tmp
						tmp = mem64[merge_right + Extent.size]
						mem64[ep + Extent.size] = tmp
						merge_left -= 1
					end
					ep = idx
					ep <<= 4
					ep += extents
					mem64[ep + Extent.base] = base
					mem64[ep + Extent.size] = size
					count += 1
					mem64[fl + FreeList.count] = count
				end
			end
			ep = mem64[fl + FreeList.avail]
			ep += size
			mem64[fl + FreeList.avail] = ep
			res = 1
			.done:
		end
		ret
	end

alloc:
	do
		let i @ abi.arg0, ep @ abi.arg1, ebase @ abi.arg2, front @ abi.arg3
		let back @ abi.arg4, aligned @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let ret_base @ abi.ret0, ret_ok @ abi.ret1
		let fl @ abi.s0, size @ abi.s1, align_mask @ abi.s2, extents @ abi.s3, count @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(limit: u64, align_val: u64), align 16
			fl = i
			size = ep
			if fl == 0 then
				goto .fail
			end
			if size == 0 then
				goto .fail
			end
			if ebase == 0 then
				ebase = 1
			end
			align_mask = ebase
			align_mask -= 1
			t0 = ebase
			t0 &= align_mask
			if t0 ~= 0 then
				goto .fail
			end
			mem64[stack + frame.align_val] = ebase
			if front == 0 then
				t0 = -1
			else
				t0 = front
			end
			mem64[stack + frame.limit] = t0
			t0 = mem64[fl + FreeList.avail]
			if size >u t0 then
				goto .fail
			end
			extents = mem64[fl + FreeList.extents]
			count = mem64[fl + FreeList.count]
			i = 0
			while i <u count do
				ep = i
				ep <<= 4
				ep += extents
				ebase = mem64[ep + Extent.base]
				t0 = mem64[stack + frame.limit]
				if ebase >=u t0 then
					break
				end
				front = mem64[ep + Extent.size]
				back = ebase
				back += front
				t1 = ebase
				t1 &= align_mask
				if t1 == 0 then
					aligned = ebase
				else
					t0 = mem64[stack + frame.align_val]
					t0 -= t1
					aligned = ebase
					aligned += t0
					if aligned <u ebase then
						break
					end
				end
				t0 = aligned
				t0 += size
				if t0 <=u aligned then
					i += 1
					continue
				end
				if t0 >u back then
					i += 1
					continue
				end
				t1 = mem64[stack + frame.limit]
				if t0 >u t1 then
					i += 1
					continue
				end
				front = aligned
				front -= ebase
				back -= t0
				if front == 0 then
					if back == 0 then
						ebase = i
						ebase += 1
						while ebase <u count do
							t0 = ebase
							t0 <<= 4
							t0 += extents
							front = t0
							front -= 16
							t1 = mem64[t0 + Extent.base]
							mem64[front + Extent.base] = t1
							t1 = mem64[t0 + Extent.size]
							mem64[front + Extent.size] = t1
							ebase += 1
						end
						count -= 1
						mem64[fl + FreeList.count] = count
						goto .commit
					else
						mem64[ep + Extent.base] = t0
						mem64[ep + Extent.size] = back
						goto .commit
					end
				else
					if back == 0 then
						mem64[ep + Extent.size] = front
						goto .commit
					else
						t1 = mem64[fl + FreeList.cap]
						if count >=u t1 then
							i += 1
							continue
						end
						mem64[ep + Extent.size] = front
						mem64[stack + frame.limit] = t0
						i += 1
						ebase = count
						while ebase >u i do
							t0 = ebase
							t0 <<= 4
							t0 += extents
							front = t0
							front -= 16
							t1 = mem64[front + Extent.base]
							mem64[t0 + Extent.base] = t1
							t1 = mem64[front + Extent.size]
							mem64[t0 + Extent.size] = t1
							ebase -= 1
						end
						t0 = mem64[stack + frame.limit]
						ep += 16
						mem64[ep + Extent.base] = t0
						mem64[ep + Extent.size] = back
						count += 1
						mem64[fl + FreeList.count] = count
						goto .commit
					end
				end
			end
			.fail:
			ret_base = 0
			ret_ok = 0
			goto .done
			.commit:
			t0 = mem64[fl + FreeList.avail]
			t0 -= size
			mem64[fl + FreeList.avail] = t0
			ret_base := aligned
			ret_ok = 1
			.done:
		end
		ret
	end

end
