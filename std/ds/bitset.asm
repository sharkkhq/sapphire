// std/ds/bitset.asm — Layer 1: Freestanding arbitrary-size caller-backed Bitset
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`sysv_x64`, `aapcs64`, `darwin_a64`), pin-safe, `--no-simd` compatible.
// Regions: text

module_version 1, 0, 0

struct Bitset, layout=c
	words: ptr
	bit_count: u64
	word_count: u64
	set_count: u64
end
assert Bitset.SIZE == 32
assert Bitset.ALIGN == 8
assert Bitset.words == 0
assert Bitset.bit_count == 8
assert Bitset.word_count == 16
assert Bitset.set_count == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function init(bs: *Bitset, words: *u64, bit_count: usize): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function clear_all(bs: *Bitset)
contract clear_all
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function test(bs: *const Bitset, idx: usize): bool
contract test
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Returns the previous bit value (0 or 1), or 0 if idx >= bit_count.
// hydro: function set(bs: *Bitset, idx: usize): bool
contract set
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Returns the previous bit value (0 or 1), or 0 if idx >= bit_count.
// hydro: function clear(bs: *Bitset, idx: usize): bool
contract clear
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function popcount(bs: *const Bitset): usize
contract popcount
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

// hydro: function find_next_set(bs: *const Bitset, start_idx: usize): isize
contract find_next_set
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function alloc_first_zero(bs: *Bitset): isize
contract alloc_first_zero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function alloc_run(bs: *Bitset, run_len: usize): isize
contract alloc_run
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function free_run(bs: *Bitset, start_idx: usize, run_len: usize)
contract free_run
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

init:
	do
		let bs @ abi.arg0, words @ abi.arg1, bit_count @ abi.arg2
		let wc @ abi.arg3, i @ abi.arg4, zero @ abi.t0
		let res @ abi.ret0
		if bs == 0 then
			res = 0
			ret
		end
		if bit_count ~= 0 then
			if words == 0 then
				res = 0
				ret
			end
			wc = bit_count
			wc -= 1
			wc >>= 6
			wc += 1
		else
			wc = 0
		end
		zero = 0
		mem64[bs + Bitset.words] = words
		mem64[bs + Bitset.bit_count] = bit_count
		mem64[bs + Bitset.word_count] = wc
		mem64[bs + Bitset.set_count] = zero
		i = 0
		while i <u wc do
			mem64[words + i * 8] = zero
			i += 1
		end
		res = 1
		ret
	end

clear_all:
	do
		let bs @ abi.arg0, words @ abi.arg1, wc @ abi.arg2
		let i @ abi.arg3, zero @ abi.t0
		words = mem64[bs + Bitset.words]
		wc = mem64[bs + Bitset.word_count]
		zero = 0
		mem64[bs + Bitset.set_count] = zero
		i = 0
		while i <u wc do
			mem64[words + i * 8] = zero
			i += 1
		end
		ret
	end

test:
	do
		let bs @ abi.arg0, idx @ abi.arg1, wi @ abi.arg2, bo @ abi.arg3
		let words @ abi.t0, w @ abi.t1, res @ abi.ret0
		wi = mem64[bs + Bitset.bit_count]
		if idx >=u wi then
			res = 0
			ret
		end
		wi = idx
		wi >>= 6
		bo = idx
		bo &= 63
		words = mem64[bs + Bitset.words]
		w = mem64[words + wi * 8]
		if_arch x86
			shr @w, cl
		elseif_arch aarch64
			lsr @w, @w, @bo
		end
		w &= 1
		res := w
		ret
	end

set:
	do
		let bs @ abi.arg0, idx @ abi.arg1, wi @ abi.arg2, bo @ abi.arg3
		let mask @ abi.arg4, tmp @ abi.arg5
		let words @ abi.t0, w @ abi.t1, res @ abi.ret0
		wi = mem64[bs + Bitset.bit_count]
		if idx >=u wi then
			res = 0
			ret
		end
		wi = idx
		wi >>= 6
		bo = idx
		bo &= 63
		mask = 1
		if_arch x86
			shl @mask, cl
		elseif_arch aarch64
			lsl @mask, @mask, @bo
		end
		words = mem64[bs + Bitset.words]
		w = mem64[words + wi * 8]
		tmp = w
		tmp &= mask
		if tmp ~= 0 then
			res = 1
			ret
		end
		w |= mask
		mem64[words + wi * 8] = w
		words = mem64[bs + Bitset.set_count]
		words += 1
		mem64[bs + Bitset.set_count] = words
		res = 0
		ret
	end

clear:
	do
		let bs @ abi.arg0, idx @ abi.arg1, wi @ abi.arg2, bo @ abi.arg3
		let mask @ abi.arg4, tmp @ abi.arg5
		let words @ abi.t0, w @ abi.t1, res @ abi.ret0
		wi = mem64[bs + Bitset.bit_count]
		if idx >=u wi then
			res = 0
			ret
		end
		wi = idx
		wi >>= 6
		bo = idx
		bo &= 63
		mask = 1
		if_arch x86
			shl @mask, cl
		elseif_arch aarch64
			lsl @mask, @mask, @bo
		end
		words = mem64[bs + Bitset.words]
		w = mem64[words + wi * 8]
		tmp = w
		tmp &= mask
		if tmp == 0 then
			res = 0
			ret
		end
		mask = ~mask
		w &= mask
		mem64[words + wi * 8] = w
		words = mem64[bs + Bitset.set_count]
		words -= 1
		mem64[bs + Bitset.set_count] = words
		res = 1
		ret
	end

popcount:
	do
		let bs @ abi.arg0, res @ abi.ret0
		res = mem64[bs + Bitset.set_count]
		ret
	end

find_next_set:
	do
		let bs @ abi.arg0, mask @ abi.arg1, bc @ abi.arg2, bo @ abi.arg3
		let wi @ abi.arg4, wc @ abi.arg5
		let words @ abi.t0, w @ abi.t1, res @ abi.ret0
		bc = mem64[bs + Bitset.bit_count]
		if mask >=u bc then
			res = -1
			ret
		end
		wi = mask
		wi >>= 6
		bo = mask
		bo &= 63
		words = mem64[bs + Bitset.words]
		wc = mem64[bs + Bitset.word_count]
		w = mem64[words + wi * 8]
		mask = -1
		if_arch x86
			shl @mask, cl
		elseif_arch aarch64
			lsl @mask, @mask, @bo
		end
		w &= mask
		while wi <u wc do
			if w ~= 0 then
				if_arch x86
					bsf @bo, @w
				elseif_arch aarch64
					rbit @bo, @w
					clz @bo, @bo
				end
				wi <<= 6
				wi += bo
				if wi <u bc then
					res := wi
					ret
				end
				res = -1
				ret
			end
			wi += 1
			if wi >=u wc then
				break
			end
			w = mem64[words + wi * 8]
		end
		res = -1
		ret
	end

alloc_first_zero:
	do
		let bs @ abi.arg0, bc @ abi.arg1, sc @ abi.arg2, inv @ abi.arg3
		let wc @ abi.arg4, wi @ abi.arg5
		let words @ abi.t0, w @ abi.t1, res @ abi.ret0
		bc = mem64[bs + Bitset.bit_count]
		sc = mem64[bs + Bitset.set_count]
		if sc >=u bc then
			res = -1
			ret
		end
		words = mem64[bs + Bitset.words]
		wc = mem64[bs + Bitset.word_count]
		wi = 0
		while wi <u wc do
			w = mem64[words + wi * 8]
			inv = w
			inv = ~inv
			if inv ~= 0 then
				if_arch x86
					bsf @inv, @inv
				elseif_arch aarch64
					rbit @inv, @inv
					clz @inv, @inv
				end
				wc = wi
				wc <<= 6
				wc += inv
				if wc >=u bc then
					res = -1
					ret
				end
				bc = 1
				if_arch x86
					shl @bc, cl
				elseif_arch aarch64
					lsl @bc, @bc, @inv
				end
				w |= bc
				mem64[words + wi * 8] = w
				sc += 1
				mem64[bs + Bitset.set_count] = sc
				res := wc
				ret
			end
			wi += 1
		end
		res = -1
		ret
	end

alloc_run:
	do
		let cur_start @ abi.arg0, cur_run @ abi.arg1, pos @ abi.arg2, valid @ abi.arg3
		let wi @ abi.arg4, wc @ abi.arg5
		let w @ abi.t0, tmp @ abi.t1, res @ abi.ret0
		let bs @ abi.s0, run_len @ abi.s1, bc @ abi.s2, words @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			bs = cur_start
			run_len = cur_run
			bc = mem64[bs + Bitset.bit_count]
			if run_len == 0 then
				res = -1
				goto .done
			end
			if run_len >u bc then
				res = -1
				goto .done
			end
			w = bc
			tmp = mem64[bs + Bitset.set_count]
			w -= tmp
			if w <u run_len then
				res = -1
				goto .done
			end
			words = mem64[bs + Bitset.words]
			wc = mem64[bs + Bitset.word_count]
			wi = 0
			cur_start = 0
			cur_run = 0
			while wi <u wc do
				pos = wi
				pos <<= 6
				valid = bc
				valid -= pos
				if valid >u 64 then
					valid = 64
				end
				w = mem64[words + wi * 8]
				if w == 0 then
					if cur_run == 0 then
						cur_start = pos
					end
					cur_run += valid
					if cur_run >=u run_len then
						goto .mark_run
					end
					wi += 1
					continue
				end
				tmp = -1
				if w == tmp then
					cur_run = 0
					wi += 1
					continue
				end
				while valid >u 0 do
					tmp = w
					tmp &= 1
					if tmp == 0 then
						if cur_run == 0 then
							cur_start = pos
						end
						cur_run += 1
						if cur_run >=u run_len then
							goto .mark_run
						end
					else
						cur_run = 0
					end
					w >>= 1
					pos += 1
					valid -= 1
				end
				wi += 1
			end
			res = -1
			goto .done
			.mark_run:
			cur_run = cur_start
			pos = run_len
			while pos >u 0 do
				wi = cur_run
				wi >>= 6
				valid = cur_run
				valid &= 63
				w = 64
				w -= valid
				wc = pos
				if wc >u w then
					wc = w
				end
				if wc == 64 then
					tmp = -1
				else
					w = valid
					valid = wc
					tmp = 1
					if_arch x86
						shl @tmp, cl
					elseif_arch aarch64
						lsl @tmp, @tmp, @valid
					end
					tmp -= 1
					valid = w
					if_arch x86
						shl @tmp, cl
					elseif_arch aarch64
						lsl @tmp, @tmp, @valid
					end
				end
				w = mem64[words + wi * 8]
				w |= tmp
				mem64[words + wi * 8] = w
				cur_run += wc
				pos -= wc
			end
			w = mem64[bs + Bitset.set_count]
			w += run_len
			mem64[bs + Bitset.set_count] = w
			res := cur_start
			.done:
		end
		ret
	end

free_run:
	do
		let tmp @ abi.arg0, start_idx @ abi.arg1, run_len @ abi.arg2
		let bo @ abi.arg3, wi @ abi.arg4, words @ abi.arg5
		let cleared @ abi.t0, mask @ abi.t1
		let bs @ abi.s0
		frame save abi.s0, align 16
			bs = tmp
			if run_len == 0 then
				goto .done
			end
			wi = mem64[bs + Bitset.bit_count]
			if start_idx >=u wi then
				goto .done
			end
			wi -= start_idx
			if run_len >u wi then
				run_len = wi
			end
			words = mem64[bs + Bitset.words]
			cleared = 0
			while run_len >u 0 do
				wi = start_idx
				wi >>= 6
				bo = start_idx
				bo &= 63
				mask = 1
				if_arch x86
					shl @mask, cl
				elseif_arch aarch64
					lsl @mask, @mask, @bo
				end
				bo = mem64[words + wi * 8]
				tmp = bo
				tmp &= mask
				if tmp ~= 0 then
					mask = ~mask
					bo &= mask
					mem64[words + wi * 8] = bo
					cleared += 1
				end
				start_idx += 1
				run_len -= 1
			end
			if cleared ~= 0 then
				tmp = mem64[bs + Bitset.set_count]
				tmp -= cleared
				mem64[bs + Bitset.set_count] = tmp
			end
			.done:
		end
		ret
	end

end
