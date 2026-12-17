// std/enc/fse.asm — Layer 1: Freestanding tANS / FSE (Finite State Entropy) Codec
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`).
// RFC 8878-style general-purpose byte FSE codec:
//   Parameterized table_log in 5..12 (32..4096 states, up to 256 symbols).
//   Self-framing wire format:
//     - Empty input (src_len == 0) encodes to 0 bytes.
//     - Non-empty input encodes to LEB128(src_len) followed by an RFC 8878-style
//       LSB-first bitstream terminated with a mandatory sentinel '1' bit.
//   Decoder validates header bounds, sentinel bit, and exact bit consumption.
// Regions: text

module_version 1, 0, 0

MIN_TABLE_LOG = 5
MAX_TABLE_LOG = 12
MAX_TABLE_SIZE = 4096
MAX_SYMS = 256

// ============================================================================
// Caller-Owned Structs
// ============================================================================

struct FseNorm, layout=c
	norm: i16[256]
	max_sym: u32
	table_log: u32
end

assert FseNorm.SIZE == 520
assert FseNorm.ALIGN == 4
assert FseNorm.norm == 0
assert FseNorm.max_sym == 512
assert FseNorm.table_log == 516

struct FseDTable, layout=c
	table_log: u32
	max_sym: u32
	entries: u32[4096]
end

assert FseDTable.SIZE == 16392
assert FseDTable.ALIGN == 4
assert FseDTable.table_log == 0
assert FseDTable.max_sym == 4
assert FseDTable.entries == 8

struct FseCTable, layout=c
	table_log: u32
	max_sym: u32
	delta_nb_bits: u32[256]
	delta_find_state: i32[256]
	state_table: u16[4096]
end

assert FseCTable.SIZE == 10248
assert FseCTable.ALIGN == 4
assert FseCTable.table_log == 0
assert FseCTable.max_sym == 4
assert FseCTable.delta_nb_bits == 8
assert FseCTable.delta_find_state == 1032
assert FseCTable.state_table == 2056

struct FseParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	table: ptr
end

assert FseParams.SIZE == 40
assert FseParams.ALIGN == 8
assert FseParams.src == 0
assert FseParams.src_len == 8
assert FseParams.dst == 16
assert FseParams.dst_cap == 24
assert FseParams.table == 32

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function normalize_counts(counts: *const u32, max_sym: u32, table_log: u32, out_norm: *FseNorm): bool
contract normalize_counts
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function build_dtable(norm: *const FseNorm, out_dt: *FseDTable): bool
contract build_dtable
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function build_ctable(norm: *const FseNorm, out_ct: *FseCTable): bool
contract build_ctable
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1200
	stack_net 0
end

// hydro: function encode(p: *const FseParams): (usize, bool)
contract encode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function decode(p: *const FseParams): (usize, bool)
contract decode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

normalize_counts:
	do
		let counts_in @ abi.arg0, maxs_in @ abi.arg1, tlog_in @ abi.arg2, out_in @ abi.arg3
		let counts @ abi.s0, maxs @ abi.s1, tsize @ abi.s2, out @ abi.s3, total @ abi.s4
		let idx @ abi.t0, val @ abi.t1, ptr_w @ abi.arg1, best_i @ abi.arg2, best_v @ abi.arg3
		let quo @ abi.ret0
		let res @ abi.ret0

		maxs_in <<= 32
		maxs_in >>= 32
		tlog_in <<= 32
		tlog_in >>= 32
		if counts_in == 0 then
			res = 0
			ret
		end
		if out_in == 0 then
			res = 0
			ret
		end
		if maxs_in >=u MAX_SYMS then
			res = 0
			ret
		end
		if tlog_in <u MIN_TABLE_LOG then
			res = 0
			ret
		end
		if tlog_in >u MAX_TABLE_LOG then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tlog: u64, nsum: u64, nz: u64, best_idx: u64), align 16
			counts := counts_in
			maxs := maxs_in
			out := out_in
			mem64[stack + frame.tlog] = tlog_in

			// table_size = 1 << table_log
			tsize = 1
			val := tlog_in
			if_arch x86_64
				mov rcx, @val
				shl @tsize, cl
			elseif_arch aarch64
				lsl @tsize, @tsize, @val
			end

			// Zero out_norm (520 bytes = 65 * 8)
			idx = 0
			val = 0
			while idx <u FseNorm.SIZE do
				mem64[out + idx] = val
				idx += 8
			end

			// Compute total count, nonzero symbol count, and max-count symbol
			total = 0
			best_i = 0
			best_v = 0
			idx = 0
			val = 0
			mem64[stack + frame.nz] = val
			while idx <=u maxs do
				ptr_w := idx
				ptr_w <<= 2
				val = mem32[counts + ptr_w]
				if val >u 0 then
					total += val
					ptr_w = mem64[stack + frame.nz]
					ptr_w += 1
					mem64[stack + frame.nz] = ptr_w
					if val >u best_v then
						best_v := val
						best_i := idx
					end
				end
				idx += 1
			end
			mem64[stack + frame.best_idx] = best_i

			val = mem64[stack + frame.nz]
			if total == 0 then
				res = 0
			elseif val >u tsize then
				res = 0
			else
				// Initial scaling: norm[s] = -1 if (count * tsize) / total == 0 else quotient
				val = 0
				mem64[stack + frame.nsum] = val
				idx = 0
				while idx <=u maxs do
					ptr_w := idx
					ptr_w <<= 2
					val = mem32[counts + ptr_w]
					if val >u 0 then
						ptr_w = mem64[stack + frame.tlog]
						if_arch x86_64
							mov rcx, @ptr_w
							shl @val, cl
						elseif_arch aarch64
							lsl @val, @val, @ptr_w
						end
						if_arch x86_64
							mov rax, @val
							xor edx, edx
							div @total
						elseif_arch aarch64
							udiv @quo, @val, @total
						end
						ptr_w := idx
						ptr_w <<= 1
						if quo == 0 then
							val = 0xFFFF
							mem16[out + ptr_w] = val
							val = mem64[stack + frame.nsum]
							val += 1
							mem64[stack + frame.nsum] = val
						else
							mem16[out + ptr_w] = quo
							val = mem64[stack + frame.nsum]
							val += quo
							mem64[stack + frame.nsum] = val
						end
					end
					idx += 1
				end

				// Adjust sum to exact table_size
				val = mem64[stack + frame.nsum]
				if val <u tsize then
					best_i = mem64[stack + frame.best_idx]
					ptr_w := best_i
					ptr_w <<= 1
					quo = mem16[out + ptr_w]
					best_v := tsize
					best_v -= val
					val = 0xFFFF
					if quo == val then
						quo = 1
					end
					quo += best_v
					mem16[out + ptr_w] = quo
				else
					while val >u tsize do
						best_i = 0
						best_v = 0
						idx = 0
						while idx <=u maxs do
							ptr_w := idx
							ptr_w <<= 1
							quo = mem16[out + ptr_w]
							ptr_w = 0xFFFF
							if quo ~= ptr_w then
								if quo >u 1 then
									if quo >u best_v then
										best_v := quo
										best_i := idx
									end
								end
							end
							idx += 1
						end
						ptr_w := best_i
						ptr_w <<= 1
						quo = mem16[out + ptr_w]
						quo -= 1
						mem16[out + ptr_w] = quo
						val -= 1
					end
				end

				mem32[out + FseNorm.max_sym] = maxs
				val = mem64[stack + frame.tlog]
				mem32[out + FseNorm.table_log] = val
				res = 1
			end
		end
		ret
	end

build_dtable:
	do
		let norm_in @ abi.arg0, dt_in @ abi.arg1
		let norm @ abi.s0, dt @ abi.s1, tsize @ abi.s2, maxs @ abi.s3, snext @ abi.s4
		let idx @ abi.t0, val @ abi.t1, pos @ abi.arg1, hi_thr @ abi.arg2, step @ abi.arg3
		let res @ abi.ret0

		if norm_in == 0 then
			res = 0
			ret
		end
		if dt_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym_next: u16[256], tlog: u64, ok: u64, tmask: u64, total: u64), align 16
			norm := norm_in
			dt := dt_in
			maxs = mem32[norm + FseNorm.max_sym]
			val = mem32[norm + FseNorm.table_log]
			mem64[stack + frame.tlog] = val

			if maxs >=u MAX_SYMS then
				res = 0
			elseif val <u MIN_TABLE_LOG then
				res = 0
			elseif val >u MAX_TABLE_LOG then
				res = 0
			else
				// table_size = 1 << table_log
				tsize = 1
				if_arch x86_64
					mov rcx, @val
					shl @tsize, cl
				elseif_arch aarch64
					lsl @tsize, @tsize, @val
				end
				val := tsize
				val -= 1
				mem64[stack + frame.tmask] = val

				addr_stack @snext, frame.sym_next
				// Zero sym_next (512 bytes = 64 * 8)
				idx = 0
				val = 0
				while idx <u 512 do
					mem64[snext + idx] = val
					idx += 8
				end

				// Pass 1: validate norm, sum == tsize, place -1 symbols at high end of dt.entries
				hi_thr := tsize
				hi_thr -= 1
				val = 0
				mem64[stack + frame.total] = val
				val = 1
				mem64[stack + frame.ok] = val

				idx = 0
				while idx <=u maxs do
					pos := idx
					pos <<= 1
					val = mem16[norm + pos]
					res = 0xFFFF
					if val == res then
						// Low-probability symbol (-1): occupies 1 slot at high_threshold
						step = mem64[stack + frame.total]
						step += 1
						mem64[stack + frame.total] = step
						if step >u tsize then
							val = 0
							mem64[stack + frame.ok] = val
							break
						end
						step := hi_thr
						step <<= 2
						step += dt
						mem32[step + FseDTable.entries] = idx
						hi_thr -= 1
						val = 1
						mem16[snext + pos] = val
					elseif val >u 0 then
						if val >u tsize then
							val = 0
							mem64[stack + frame.ok] = val
							break
						end
						step = mem64[stack + frame.total]
						step += val
						mem64[stack + frame.total] = step
						if step >u tsize then
							val = 0
							mem64[stack + frame.ok] = val
							break
						end
						mem16[snext + pos] = val
					end
					idx += 1
				end

				val = mem64[stack + frame.ok]
				step = mem64[stack + frame.total]
				if val == 0 then
					res = 0
				elseif step ~= tsize then
					res = 0
				else
					// Pass 2: spread positive-norm symbols with step = (tsize >> 1) + (tsize >> 3) + 3
					step := tsize
					step >>= 1
					val := tsize
					val >>= 3
					step += val
					step += 3

					pos = 0
					idx = 0
					while idx <=u maxs do
						val := idx
						val <<= 1
						val = mem16[norm + val]
						res = 0xFFFF
						if val ~= res then
							while val >u 0 do
								res := pos
								res <<= 2
								res += dt
								mem32[res + FseDTable.entries] = idx
								pos += step
								res = mem64[stack + frame.tmask]
								pos &= res
								while pos >u hi_thr do
									pos += step
									pos &= res
								end
								val -= 1
							end
						end
						idx += 1
					end

					if pos ~= 0 then
						res = 0
					else
						// Pass 3: compute (new_state_base << 16) | (nb_bits << 8) | sym
						idx = 0
						while idx <u tsize do
							pos := idx
							pos <<= 2
							pos += dt
							val = mem32[pos + FseDTable.entries]
							// val = sym; next_state = sym_next[sym]++
							step := val
							step <<= 1
							hi_thr = mem16[snext + step]
							res := hi_thr
							res += 1
							mem16[snext + step] = res

							// hb = floor(log2(next_state))
							step = 0
							res := hi_thr
							res >>= 1
							while res >u 0 do
								step += 1
								res >>= 1
							end

							// nb_bits = table_log - hb
							res = mem64[stack + frame.tlog]
							res -= step
							step := res

							// new_state_base = (next_state << nb_bits) - table_size
							res := hi_thr
							if_arch x86_64
								if_abi win64_x64
									mov rcx, @step
								else
								end
								shl @res, cl
							elseif_arch aarch64
								lsl @res, @res, @step
							end
							res -= tsize

							// Pack entry: (new_state_base << 16) | (nb_bits << 8) | sym
							res <<= 16
							step <<= 8
							res |= step
							res |= val
							mem32[pos + FseDTable.entries] = res

							idx += 1
						end

						val = mem64[stack + frame.tlog]
						mem32[dt + FseDTable.table_log] = val
						mem32[dt + FseDTable.max_sym] = maxs
						res = 1
					end
				end
			end
		end
		ret
	end

build_ctable:
	do
		let norm_in @ abi.arg0, ct_in @ abi.arg1
		let norm @ abi.s0, ct @ abi.s1, tsize @ abi.s2, maxs @ abi.s3, gap @ abi.s4
		let idx @ abi.t0, val @ abi.t1, pos @ abi.arg1, hi_thr @ abi.arg2, step @ abi.arg3
		let res @ abi.ret0

		if norm_in == 0 then
			res = 0
			ret
		end
		if ct_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cumul: u16[256], pos_sym: u16[256], tlog: u64, tmask: u64, ok: u64, total: u64, sl_base: u64, sl_cnt: u64), align 16
			norm := norm_in
			ct := ct_in
			maxs = mem32[norm + FseNorm.max_sym]
			val = mem32[norm + FseNorm.table_log]
			mem64[stack + frame.tlog] = val

			if maxs >=u MAX_SYMS then
				res = 0
			elseif val <u MIN_TABLE_LOG then
				res = 0
			elseif val >u MAX_TABLE_LOG then
				res = 0
			else
				// table_size = 1 << table_log
				tsize = 1
				if_arch x86_64
					mov rcx, @val
					shl @tsize, cl
				elseif_arch aarch64
					lsl @tsize, @tsize, @val
				end
				val := tsize
				val -= 1
				mem64[stack + frame.tmask] = val

				// Pass 1: validate norm, build cumul[] & pos_sym[], place -1 symbols
				hi_thr := tsize
				hi_thr -= 1
				val = 0
				mem64[stack + frame.total] = val
				val = 1
				mem64[stack + frame.ok] = val

				idx = 0
				while idx <=u maxs do
					step = mem64[stack + frame.total]
					res := idx
					res <<= 1
					addr_stack @pos, frame.cumul
					mem16[pos + res] = step
					addr_stack @pos, frame.pos_sym
					mem16[pos + res] = step

					val = mem16[norm + res]
					step = 0xFFFF
					if val == step then
						step = mem64[stack + frame.total]
						step += 1
						mem64[stack + frame.total] = step
						if step >u tsize then
							val = 0
							mem64[stack + frame.ok] = val
							break
						end
						// Write tsize + hi_thr directly to state_table[pos_sym[idx]++]
						val = mem16[pos + res]
						step := val
						step += 1
						mem16[pos + res] = step
						val <<= 1
						val += ct
						step := tsize
						step += hi_thr
						mem16[val + FseCTable.state_table] = step
						hi_thr -= 1
					elseif val >u 0 then
						if val >u tsize then
							val = 0
							mem64[stack + frame.ok] = val
							break
						end
						step = mem64[stack + frame.total]
						step += val
						mem64[stack + frame.total] = step
						if step >u tsize then
							val = 0
							mem64[stack + frame.ok] = val
							break
						end
					end
					idx += 1
				end

				val = mem64[stack + frame.ok]
				step = mem64[stack + frame.total]
				if val == 0 then
					res = 0
				elseif step ~= tsize then
					res = 0
				else
					// Pass 2: spread positive-norm symbols directly into state_table[pos_sym[s]++]
					step := tsize
					step >>= 1
					val := tsize
					val >>= 3
					step += val
					step += 3

					pos = 0
					idx = 0
					while idx <=u maxs do
						val := idx
						val <<= 1
						val = mem16[norm + val]
						res = 0xFFFF
						if val ~= res then
							while val >u 0 do
								addr_stack @gap, frame.pos_sym
								res := idx
								res <<= 1
								gap += res
								res = mem16[gap]
								res += 1
								mem16[gap] = res
								res -= 1
								res <<= 1
								res += ct
								gap := tsize
								gap += pos
								mem16[res + FseCTable.state_table] = gap

								pos += step
								res = mem64[stack + frame.tmask]
								pos &= res
								while pos >u hi_thr do
									pos += step
									pos &= res
								end
								val -= 1
							end
						end
						idx += 1
					end

					if pos ~= 0 then
						res = 0
					else
						// Pass 3: in-place Shell sort each symbol's state_table slice in ascending order
						idx = 0
						while idx <=u maxs do
							res := idx
							res <<= 1
							addr_stack @pos, frame.cumul
							hi_thr = mem16[pos + res]
							addr_stack @pos, frame.pos_sym
							step = mem16[pos + res]
							step -= hi_thr
							if step >u 1 then
								// sl_base = ct + FseCTable.state_table + hi_thr * 2
								hi_thr <<= 1
								hi_thr += ct
								hi_thr += FseCTable.state_table
								mem64[stack + frame.sl_base] = hi_thr
								mem64[stack + frame.sl_cnt] = step

								gap := step
								gap >>= 1
								while gap >u 0 do
									pos := gap
									step = mem64[stack + frame.sl_cnt]
									while pos <u step do
										hi_thr = mem64[stack + frame.sl_base]
										res := pos
										res <<= 1
										val = mem16[hi_thr + res]
										// j = pos (in res)
										res := pos
										while res >=u gap do
											step := res
											step -= gap
											step <<= 1
											step = mem16[hi_thr + step]
											if step <=u val then
												break
											end
											// a[res] = step
											hi_thr = mem64[stack + frame.sl_base]
											res <<= 1
											mem16[hi_thr + res] = step
											res >>= 1
											res -= gap
										end
										res <<= 1
										mem16[hi_thr + res] = val
										pos += 1
										step = mem64[stack + frame.sl_cnt]
									end
									gap >>= 1
								end
							end
							idx += 1
						end

						// Pass 4: compute delta_nb_bits[s] and delta_find_state[s] for 0..255
						idx = 0
						while idx <u MAX_SYMS do
							if idx >u maxs then
								val = 0
							else
								val := idx
								val <<= 1
								val = mem16[norm + val]
							end

							if val == 0 then
								// Sentinel 0xFFFFFFFF marks absent symbol
								movi @res, 0xFFFFFFFF
								step := idx
								step <<= 2
								step += ct
								mem32[step + FseCTable.delta_nb_bits] = res
								res = 0
								mem32[step + FseCTable.delta_find_state] = res
							else
								step = 0xFFFF
								if val == step then
									// norm == -1 (effective count 1)
									res = mem64[stack + frame.tlog]
									res <<= 16
									res -= tsize
									step := idx
									step <<= 2
									step += ct
									mem32[step + FseCTable.delta_nb_bits] = res

									addr_stack @pos, frame.cumul
									hi_thr := idx
									hi_thr <<= 1
									res = mem16[pos + hi_thr]
									res -= 1
									mem32[step + FseCTable.delta_find_state] = res
								elseif val == 1 then
									// norm == 1
									res = mem64[stack + frame.tlog]
									res <<= 16
									res -= tsize
									step := idx
									step <<= 2
									step += ct
									mem32[step + FseCTable.delta_nb_bits] = res

									addr_stack @pos, frame.cumul
									hi_thr := idx
									hi_thr <<= 1
									res = mem16[pos + hi_thr]
									res -= 1
									mem32[step + FseCTable.delta_find_state] = res
								else
									// norm >= 2:
									// max_bits_out = table_log - highbit(norm - 1)
									// min_state_plus = norm << max_bits_out
									// delta_nb_bits = (max_bits_out << 16) - min_state_plus
									// delta_find_state = cumul[s] - norm
									step = 0
									res := val
									res -= 1
									res >>= 1
									while res >u 0 do
										step += 1
										res >>= 1
									end
									hi_thr = mem64[stack + frame.tlog]
									hi_thr -= step

									res := val
									if_arch x86_64
										mov rcx, @hi_thr
										shl @res, cl
									elseif_arch aarch64
										lsl @res, @res, @hi_thr
									end

									hi_thr <<= 16
									hi_thr -= res

									step := idx
									step <<= 2
									step += ct
									mem32[step + FseCTable.delta_nb_bits] = hi_thr

									addr_stack @pos, frame.cumul
									hi_thr := idx
									hi_thr <<= 1
									res = mem16[pos + hi_thr]
									res -= val
									mem32[step + FseCTable.delta_find_state] = res
								end
							end
							idx += 1
						end

						val = mem64[stack + frame.tlog]
						mem32[ct + FseCTable.table_log] = val
						mem32[ct + FseCTable.max_sym] = maxs
						res = 1
					end
				end
			end
		end
		ret
	end

encode:
	do
		let p_in @ abi.arg0
		let ct @ abi.s0, bbuf @ abi.s1, bcnt @ abi.s2, opos @ abi.s3, idx @ abi.s4
		let state @ abi.t0, tmp @ abi.t1, val @ abi.arg1, nb @ abi.arg2, mask @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_ptr: u64, dst_ptr: u64, dcap: u64, tlog: u64, tsize: u64, ok: u64), align 16
			ct := p_in
			idx = mem64[ct + FseParams.src_len]
			tmp = mem64[ct + FseParams.src]
			mem64[stack + frame.src_ptr] = tmp
			tmp = mem64[ct + FseParams.dst]
			mem64[stack + frame.dst_ptr] = tmp
			tmp = mem64[ct + FseParams.dst_cap]
			mem64[stack + frame.dcap] = tmp
			ct = mem64[ct + FseParams.table]

			if ct == 0 then
				r0 = 0
				r1 = 0
			elseif idx == 0 then
				r0 = 0
				r1 = 1
			else
				tmp = mem32[ct + FseCTable.table_log]
				mem64[stack + frame.tlog] = tmp
				state = mem64[stack + frame.src_ptr]
				val = mem64[stack + frame.dst_ptr]
				if state == 0 then
					r0 = 0
					r1 = 0
				elseif val == 0 then
					r0 = 0
					r1 = 0
				elseif tmp <u MIN_TABLE_LOG then
					r0 = 0
					r1 = 0
				elseif tmp >u MAX_TABLE_LOG then
					r0 = 0
					r1 = 0
				else
					// tsize = 1 << table_log
					state = 1
					if_arch x86_64
						mov rcx, @tmp
						shl @state, cl
					elseif_arch aarch64
						lsl @state, @state, @tmp
					end
					mem64[stack + frame.tsize] = state

					// 1. Write LEB128(src_len) header
					opos = 0
					tmp = 1
					mem64[stack + frame.ok] = tmp
					state := idx
					while state >u 0 do
						tmp = mem64[stack + frame.dcap]
						if opos >=u tmp then
							tmp = 0
							mem64[stack + frame.ok] = tmp
							break
						end
						val := state
						val &= 0x7F
						state >>= 7
						if state >u 0 then
							val |= 0x80
						end
						tmp = mem64[stack + frame.dst_ptr]
						mem8[tmp + opos] = val
						opos += 1
					end

					tmp = mem64[stack + frame.ok]
					if tmp == 0 then
						r0 = 0
						r1 = 0
					else
						// 2. Initialize state from last symbol src[src_len - 1]
						idx -= 1
						tmp = mem64[stack + frame.src_ptr]
						val = mem8[tmp + idx]
						tmp := val
						tmp <<= 2
						tmp += ct
						nb = mem32[tmp + FseCTable.delta_nb_bits]
						movi @mask, 0xFFFFFFFF
						if nb == mask then
							r0 = 0
							r1 = 0
						else
							state = mem64[stack + frame.tsize]
							nb += state
							nb >>= 16
							if_arch x86_64
								mov rcx, @nb
								shr @state, cl
							elseif_arch aarch64
								lsr @state, @state, @nb
							end
							mask = mem32[tmp + FseCTable.delta_find_state]
							state += mask
							state <<= 32
							state >>= 32
							state <<= 1
							state += ct
							state = mem16[state + FseCTable.state_table]

							bbuf = 0
							bcnt = 0

							// 3. Encode src[src_len - 2] down to src[0]
							while idx >u 0 do
								idx -= 1
								tmp = mem64[stack + frame.src_ptr]
								val = mem8[tmp + idx]
								tmp := val
								tmp <<= 2
								tmp += ct
								nb = mem32[tmp + FseCTable.delta_nb_bits]
								movi @mask, 0xFFFFFFFF
								if nb == mask then
									tmp = 0
									mem64[stack + frame.ok] = tmp
									break
								end

								// nb_bits_out = (state + delta_nb_bits[s]) >> 16
								nb += state
								nb >>= 16

								// Emit low nb bits of state (LSB-first)
								if nb >u 0 then
									r0 = 1
									if_arch x86_64
										mov rcx, @nb
										shl @r0, cl
									elseif_arch aarch64
										lsl @r0, @r0, @nb
									end
									r0 -= 1
									r0 &= state
									if_arch x86_64
										mov rcx, @bcnt
										shl @r0, cl
									elseif_arch aarch64
										lsl @r0, @r0, @bcnt
									end
									bbuf |= r0
									bcnt += nb

									while bcnt >=u 8 do
										r0 = mem64[stack + frame.dcap]
										if opos >=u r0 then
											r0 = 0
											mem64[stack + frame.ok] = r0
											break
										end
										r0 = mem64[stack + frame.dst_ptr]
										mem8[r0 + opos] = bbuf
										opos += 1
										bbuf >>= 8
										bcnt -= 8
									end
									r0 = mem64[stack + frame.ok]
									if r0 == 0 then
										break
									end
								end

								// state = state_table[(state >> nb) + delta_find_state[s]]
								if_arch x86_64
									mov rcx, @nb
									shr @state, cl
								elseif_arch aarch64
									lsr @state, @state, @nb
								end
								mask = mem32[tmp + FseCTable.delta_find_state]
								state += mask
								state <<= 32
								state >>= 32
								state <<= 1
								state += ct
								state = mem16[state + FseCTable.state_table]
							end

							tmp = mem64[stack + frame.ok]
							if tmp == 0 then
								r0 = 0
								r1 = 0
							else
								// 4. Write final state (state - table_size, table_log bits) + sentinel '1' bit
								tmp = mem64[stack + frame.tsize]
								state -= tmp
								nb = mem64[stack + frame.tlog]
								// Append sentinel '1' bit at bit position nb
								r0 = 1
								if_arch x86_64
									mov rcx, @nb
									shl @r0, cl
								elseif_arch aarch64
									lsl @r0, @r0, @nb
								end
								state |= r0
								nb += 1

								if_arch x86_64
									mov rcx, @bcnt
									shl @state, cl
								elseif_arch aarch64
									lsl @state, @state, @bcnt
								end
								bbuf |= state
								bcnt += nb

								while bcnt >=u 8 do
									r0 = mem64[stack + frame.dcap]
									if opos >=u r0 then
										r0 = 0
										mem64[stack + frame.ok] = r0
										break
									end
									r0 = mem64[stack + frame.dst_ptr]
									mem8[r0 + opos] = bbuf
									opos += 1
									bbuf >>= 8
									bcnt -= 8
								end

								tmp = mem64[stack + frame.ok]
								if tmp == 0 then
									r0 = 0
									r1 = 0
								else
									if bcnt >u 0 then
										r0 = mem64[stack + frame.dcap]
										if opos >=u r0 then
											tmp = 0
											mem64[stack + frame.ok] = tmp
										else
											r0 = mem64[stack + frame.dst_ptr]
											mem8[r0 + opos] = bbuf
											opos += 1
										end
									end
									tmp = mem64[stack + frame.ok]
									if tmp == 0 then
										r0 = 0
										r1 = 0
									else
										r0 := opos
										r1 = 1
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

decode:
	do
		let p_in @ abi.arg0
		let dt @ abi.s0, bbuf @ abi.s1, bcnt @ abi.s2, bpos @ abi.s3, idx @ abi.s4
		let state @ abi.t0, tmp @ abi.t1, val @ abi.arg1, nb @ abi.arg2, entry @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_ptr: u64, slen: u64, dst_ptr: u64, dcap: u64, hdr_len: u64, orig_len: u64, tlog: u64, ok: u64), align 16
			dt := p_in
			tmp = mem64[dt + FseParams.src]
			mem64[stack + frame.src_ptr] = tmp
			bpos = mem64[dt + FseParams.src_len]
			mem64[stack + frame.slen] = bpos
			tmp = mem64[dt + FseParams.dst]
			mem64[stack + frame.dst_ptr] = tmp
			tmp = mem64[dt + FseParams.dst_cap]
			mem64[stack + frame.dcap] = tmp
			dt = mem64[dt + FseParams.table]

			if dt == 0 then
				r0 = 0
				r1 = 0
			elseif bpos == 0 then
				r0 = 0
				r1 = 1
			else
				tmp = mem32[dt + FseDTable.table_log]
				mem64[stack + frame.tlog] = tmp
				state = mem64[stack + frame.src_ptr]
				val = mem64[stack + frame.dst_ptr]
				if state == 0 then
					r0 = 0
					r1 = 0
				elseif val == 0 then
					r0 = 0
					r1 = 0
				elseif tmp <u MIN_TABLE_LOG then
					r0 = 0
					r1 = 0
				elseif tmp >u MAX_TABLE_LOG then
					r0 = 0
					r1 = 0
				else
					// 1. Decode LEB128(orig_len) header
					idx = 0
					bbuf = 0
					bcnt = 0
					tmp = 1
					mem64[stack + frame.ok] = tmp
					while idx <u bpos do
						state = mem64[stack + frame.src_ptr]
						val = mem8[state + idx]
						idx += 1
						if bcnt >u 63 then
							tmp = 0
							mem64[stack + frame.ok] = tmp
							break
						end
						if bcnt == 63 then
							if val >u 1 then
								tmp = 0
								mem64[stack + frame.ok] = tmp
								break
							end
						end
						tmp := val
						tmp &= 0x7F
						if_arch x86_64
							mov rcx, @bcnt
							shl @tmp, cl
						elseif_arch aarch64
							lsl @tmp, @tmp, @bcnt
						end
						bbuf |= tmp
						val &= 0x80
						if val == 0 then
							break
						end
						bcnt += 7
						if idx >=u bpos then
							// Unterminated varint
							tmp = 0
							mem64[stack + frame.ok] = tmp
							break
						end
					end

					mem64[stack + frame.hdr_len] = idx
					mem64[stack + frame.orig_len] = bbuf
					tmp = mem64[stack + frame.ok]
					val = mem64[stack + frame.dcap]
					if tmp == 0 then
						r0 = 0
						r1 = 0
					elseif bbuf == 0 then
						r0 = 0
						r1 = 0
					elseif bbuf >u val then
						r0 = 0
						r1 = 0
					elseif idx >=u bpos then
						r0 = 0
						r1 = 0
					else
						// 2. Initialize backward bit reader from last byte & find sentinel '1' bit
						bpos -= 1
						state = mem64[stack + frame.src_ptr]
						val = mem8[state + bpos]
						if val == 0 then
							r0 = 0
							r1 = 0
						else
							// Find highest set bit h in val (0..7)
							bcnt = 0
							tmp := val
							tmp >>= 1
							while tmp >u 0 do
								bcnt += 1
								tmp >>= 1
							end
							// Strip sentinel bit: bbuf = val & ((1 << bcnt) - 1)
							tmp = 1
							if_arch x86_64
								mov rcx, @bcnt
								shl @tmp, cl
							elseif_arch aarch64
								lsl @tmp, @tmp, @bcnt
							end
							tmp -= 1
							bbuf := val
							bbuf &= tmp

							// 3. Read initial state (table_log bits)
							nb = mem64[stack + frame.tlog]
							while bcnt <u nb do
								tmp = mem64[stack + frame.hdr_len]
								if bpos <=u tmp then
									tmp = 0
									mem64[stack + frame.ok] = tmp
									break
								end
								bpos -= 1
								tmp = mem64[stack + frame.src_ptr]
								val = mem8[tmp + bpos]
								bbuf <<= 8
								bbuf |= val
								bcnt += 8
							end

							tmp = mem64[stack + frame.ok]
							if tmp == 0 then
								r0 = 0
								r1 = 0
							else
								bcnt -= nb
								state := bbuf
								if_arch x86_64
									mov rcx, @bcnt
									shr @state, cl
								elseif_arch aarch64
									lsr @state, @state, @bcnt
								end
								tmp = 1
								if_arch x86_64
									mov rcx, @nb
									shl @tmp, cl
								elseif_arch aarch64
									lsl @tmp, @tmp, @nb
								end
								tmp -= 1
								state &= tmp

								// 4. Decode orig_len - 1 symbols with state transitions
								idx = 0
								val = mem64[stack + frame.orig_len]
								val -= 1
								while idx <u val do
									tmp := state
									tmp <<= 2
									tmp += dt
									entry = mem32[tmp + FseDTable.entries]

									// Emit sym = entry & 0xFF
									tmp := entry
									tmp &= 0xFF
									r0 = mem64[stack + frame.dst_ptr]
									mem8[r0 + idx] = tmp

									// nb = (entry >> 8) & 0xFF; state = new_state_base = entry >> 16
									nb := entry
									nb >>= 8
									nb &= 0xFF
									state := entry
									state >>= 16

									if nb >u 0 then
										while bcnt <u nb do
											tmp = mem64[stack + frame.hdr_len]
											if bpos <=u tmp then
												tmp = 0
												mem64[stack + frame.ok] = tmp
												break
											end
											bpos -= 1
											tmp = mem64[stack + frame.src_ptr]
											r0 = mem8[tmp + bpos]
											bbuf <<= 8
											bbuf |= r0
											bcnt += 8
										end
										tmp = mem64[stack + frame.ok]
										if tmp == 0 then
											break
										end
										bcnt -= nb
										tmp := bbuf
										if_arch x86_64
											mov rcx, @bcnt
											shr @tmp, cl
										elseif_arch aarch64
											lsr @tmp, @tmp, @bcnt
										end
										r0 = 1
										if_arch x86_64
											mov rcx, @nb
											shl @r0, cl
										elseif_arch aarch64
											lsl @r0, @r0, @nb
										end
										r0 -= 1
										tmp &= r0
										state += tmp
									end

									idx += 1
									val = mem64[stack + frame.orig_len]
									val -= 1
								end

								tmp = mem64[stack + frame.ok]
								if tmp == 0 then
									r0 = 0
									r1 = 0
								else
									// 5. Emit final symbol at idx == orig_len - 1 (no bits read)
									tmp := state
									tmp <<= 2
									tmp += dt
									entry = mem32[tmp + FseDTable.entries]
									entry &= 0xFF
									r0 = mem64[stack + frame.dst_ptr]
									mem8[r0 + idx] = entry

									// 6. Verify exact bitstream consumption (bpos == hdr_len && bcnt == 0)
									tmp = mem64[stack + frame.hdr_len]
									if bpos ~= tmp then
										r0 = 0
										r1 = 0
									elseif bcnt ~= 0 then
										r0 = 0
										r1 = 0
									else
										r0 = mem64[stack + frame.orig_len]
										r1 = 1
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

end
