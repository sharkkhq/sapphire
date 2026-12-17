// std/compress/lzo.asm — Layer 1: Standard LZO1X-1 Block Codec (6-ABI Portable)
// Dependencies: none (genuinely freestanding, caller-owned 16 KiB scratch, zero global state)
// Regions: text

module_version 1, 0, 0

SCRATCH_BYTES = 16384     // 4096 * u32 hash table
M2_MAX_OFFSET = 2048
M3_MAX_OFFSET = 16384
M4_MAX_OFFSET = 49151

// ---- 6-ABI LZO1X-1 Compression Descriptor (40 bytes) ----
struct LzoParams, layout=c
	src:     u64
	src_len: u64
	dst:     u64
	dst_cap: u64
	scratch: u64
end
assert LzoParams.src == 0
assert LzoParams.src_len == 8
assert LzoParams.dst == 16
assert LzoParams.dst_cap == 24
assert LzoParams.scratch == 32
assert LzoParams.SIZE == 40

// hydro: function scratch_size(): usize
contract scratch_size
	inputs    none
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function compress_bound(src_len: usize): usize
contract compress_bound
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const LzoParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract decompress
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16

scratch_size:
	do
		let r0 @ abi.ret0
		movi @r0, SCRATCH_BYTES
		ret
	end

compress_bound:
	do
		let src_len @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp = src_len
		tmp >>= 4
		res := src_len
		res += tmp
		res += 67
		ret
	end

// compress(p: *const LzoParams) -> (out_len, ok)
compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_ip @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_scr @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_len: u64, dst_base: u64, anchor: u64, ip_limit: u64, match_off: u64, match_len: u64, last_state_ptr: u64), align 16
			if a0 == 0 then
				goto .lc_err
			end
			s_src = mem64[a0 + LzoParams.src]
			a1 = mem64[a0 + LzoParams.src_len]
			s_op = mem64[a0 + LzoParams.dst]
			a2 = mem64[a0 + LzoParams.dst_cap]
			s_scr = mem64[a0 + LzoParams.scratch]

			if s_op == 0 then
				goto .lc_err
			end
			t0 = a1
			t0 >>= 32
			if t0 ~= 0 then
				goto .lc_err
			end
			s_oend = s_op
			s_oend += a2
			if s_oend <u s_op then
				goto .lc_err
			end
			mem64[stack + frame.dst_base] = s_op
			mem64[stack + frame.src_len] = a1
			t0 = 0
			mem64[stack + frame.anchor] = t0
			mem64[stack + frame.last_state_ptr] = t0

			// Empty input -> 3-byte EOF marker (17, 0, 0)
			if a1 == 0 then
				goto .lc_eof
			end
			if s_src == 0 then
				goto .lc_err
			end
			if s_scr == 0 then
				goto .lc_err
			end

			// Zero 16 KiB hash table (2048 qwords)
			t1 = 2048
			a0 = s_scr
			while t1 ~= 0 do
				mem64[a0] = t0
				a0 += 8
				t1 -= 1
			end

			// Short inputs (< 14 bytes) emit as pure literals + EOF
			if a1 <u 14 then
				goto .lc_tail
			end

			t0 = a1
			t0 -= 8
			mem64[stack + frame.ip_limit] = t0

			// Hash position 0, begin scanning at ip = 1
			a0 = mem32[s_src]
			movi @t1, 0x1824429d
			a0:32 *= t1:32
			a0:32 >>= 20
			t0 = 0
			mem32[s_scr + a0 * 4] = t0:32

			s_ip = 1
			a3 = 0

			.lc_loop:
			t0 = mem64[stack + frame.ip_limit]
			if s_ip >u t0 then
				goto .lc_tail
			end

			a0 = mem32[s_src + s_ip]
			movi @t1, 0x1824429d
			a1:32 = a0:32
			a1:32 *= t1:32
			a1:32 >>= 20
			a2 = mem32[s_scr + a1 * 4]
			mem32[s_scr + a1 * 4] = s_ip:32

			if s_ip <=u a2 then
				goto .lc_miss
			end
			t0 = s_ip
			t0 -= a2
			movi @t1, M4_MAX_OFFSET
			if t0 >u t1 then
				goto .lc_miss
			end
			t1 = mem32[s_src + a2]
			if a0:32 ~= t1:32 then
				goto .lc_miss
			end

			// Match found! Extend from 4 bytes
			mem64[stack + frame.match_off] = t0
			a3 = 4
			a1 = mem64[stack + frame.src_len]
			a1 -= s_ip
			a1 -= 4
			a0 = s_src
			a0 += s_ip
			a0 += 4
			a2 += s_src
			a2 += 4

			while a1 >=u 8 do
				t0 = mem64[a0]
				t1 = mem64[a2]
				if t0 ~= t1 then
					t0 ~= t1
					if_arch aarch64
						rbit @t0, @t0
						clz @t0, @t0
					elseif_arch x86_64
						bsf @t0, @t0
					end
					t0 >>= 3
					a3 += t0
					goto .lc_emit
				end
				a0 += 8
				a2 += 8
				a3 += 8
				a1 -= 8
			end
			while a1 ~= 0 do
				t0 = mem8[a0]
				t1 = mem8[a2]
				if t0 ~= t1 then
					goto .lc_emit
				end
				a0 += 1
				a2 += 1
				a3 += 1
				a1 -= 1
			end
			goto .lc_emit

			.lc_miss:
			a3 += 1
			t0 = a3
			t0 >>= 5
			t0 += 1
			s_ip += t0
			goto .lc_loop

			.lc_emit:
			mem64[stack + frame.match_len] = a3

			// Flush pending literals [anchor .. s_ip)
			a0 = s_ip
			t0 = mem64[stack + frame.anchor]
			a0 -= t0
			if a0 ~= 0 then
				t1 = mem64[stack + frame.dst_base]
				if s_op == t1 then
					if a0 <=u 238 then
						if s_op >=u s_oend then
							goto .lc_err
						end
						t0 = a0
						t0 += 17
						mem8[s_op] = t0:32
						s_op += 1
						goto .lc_copy_lits
					end
				end
				if a0 <=u 3 then
					t0 = mem64[stack + frame.last_state_ptr]
					if t0 ~= 0 then
						t1 = mem8[t0]
						t1 |= a0
						mem8[t0] = t1:32
						goto .lc_copy_lits
					end
				end
				// Standard literal run header (lit >= 4)
				if a0 <=u 18 then
					if s_op >=u s_oend then
						goto .lc_err
					end
					t0 = a0
					t0 -= 3
					mem8[s_op] = t0:32
					s_op += 1
				else
					if s_op >=u s_oend then
						goto .lc_err
					end
					t0 = 0
					mem8[s_op] = t0:32
					s_op += 1
					a1 = a0
					a1 -= 18
					while a1 >u 255 do
						if s_op >=u s_oend then
							goto .lc_err
						end
						mem8[s_op] = t0:32
						s_op += 1
						a1 -= 255
					end
					if s_op >=u s_oend then
						goto .lc_err
					end
					mem8[s_op] = a1:32
					s_op += 1
				end

				.lc_copy_lits:
				t0 = s_oend
				t0 -= s_op
				if a0 >u t0 then
					goto .lc_err
				end
				a2 = mem64[stack + frame.anchor]
				a2 += s_src
				a1 = a0
				while a1 >=u 8 do
					t0 = mem64[a2]
					mem64[s_op] = t0
					a2 += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[a2]
					mem8[s_op] = t0:32
					a2 += 1
					s_op += 1
					a1 -= 1
				end
			end

			// Emit LZO1X match: M2 / M3 / M4
			a0 = mem64[stack + frame.match_off]
			a1 = mem64[stack + frame.match_len]

			movi @t0, M2_MAX_OFFSET
			if a0 <=u t0 then
				if a1 <=u 8 then
					// M2: 2 bytes
					t0 = s_oend
					t0 -= s_op
					if t0 <u 2 then
						goto .lc_err
					end
					a0 -= 1
					t0 = a1
					t0 -= 1
					t0 <<= 5
					t1 = a0
					t1 &= 7
					t1 <<= 2
					t0 |= t1
					mem8[s_op] = t0:32
					mem64[stack + frame.last_state_ptr] = s_op
					a0 >>= 3
					mem8[s_op + 1] = a0:32
					s_op += 2
					goto .lc_match_done
				end
			end

			movi @t0, M3_MAX_OFFSET
			if a0 <=u t0 then
				// M3: tag 32 + len_ext + 2-byte LE ((off - 1) << 2)
				a2 = a1
				a2 -= 2
				if a2 <=u 31 then
					if s_op >=u s_oend then
						goto .lc_err
					end
					t0 = a2
					t0 |= 32
					mem8[s_op] = t0:32
					s_op += 1
				else
					if s_op >=u s_oend then
						goto .lc_err
					end
					t0 = 32
					mem8[s_op] = t0:32
					s_op += 1
					a2 -= 31
					t0 = 0
					while a2 >u 255 do
						if s_op >=u s_oend then
							goto .lc_err
						end
						mem8[s_op] = t0:32
						s_op += 1
						a2 -= 255
					end
					if s_op >=u s_oend then
						goto .lc_err
					end
					mem8[s_op] = a2:32
					s_op += 1
				end
				t0 = s_oend
				t0 -= s_op
				if t0 <u 2 then
					goto .lc_err
				end
				a0 -= 1
				a0 <<= 2
				mem16[s_op] = a0:32
				mem64[stack + frame.last_state_ptr] = s_op
				s_op += 2
			else
				// M4: offset in 16385..49151
				movi @t0, M3_MAX_OFFSET
				a0 -= t0
				a3 = a0
				a3 &= 0x4000
				a3 >>= 11
				a3 |= 16
				a2 = a1
				a2 -= 2
				if a2 <=u 7 then
					if s_op >=u s_oend then
						goto .lc_err
					end
					a3 |= a2
					mem8[s_op] = a3:32
					s_op += 1
				else
					if s_op >=u s_oend then
						goto .lc_err
					end
					mem8[s_op] = a3:32
					s_op += 1
					a2 -= 7
					t0 = 0
					while a2 >u 255 do
						if s_op >=u s_oend then
							goto .lc_err
						end
						mem8[s_op] = t0:32
						s_op += 1
						a2 -= 255
					end
					if s_op >=u s_oend then
						goto .lc_err
					end
					mem8[s_op] = a2:32
					s_op += 1
				end
				t0 = s_oend
				t0 -= s_op
				if t0 <u 2 then
					goto .lc_err
				end
				a0 &= 0x3fff
				a0 <<= 2
				mem16[s_op] = a0:32
				mem64[stack + frame.last_state_ptr] = s_op
				s_op += 2
			end

			.lc_match_done:
			t0 = mem64[stack + frame.match_len]
			s_ip += t0
			mem64[stack + frame.anchor] = s_ip
			a3 = 0
			goto .lc_loop

			.lc_tail:
			// Flush final literals [anchor .. src_len)
			a0 = mem64[stack + frame.src_len]
			t0 = mem64[stack + frame.anchor]
			a0 -= t0
			if a0 ~= 0 then
				t1 = mem64[stack + frame.dst_base]
				if s_op == t1 then
					if a0 <=u 238 then
						if s_op >=u s_oend then
							goto .lc_err
						end
						t0 = a0
						t0 += 17
						mem8[s_op] = t0:32
						s_op += 1
						goto .lc_tail_copy
					end
				end
				if a0 <=u 3 then
					t0 = mem64[stack + frame.last_state_ptr]
					if t0 ~= 0 then
						t1 = mem8[t0]
						t1 |= a0
						mem8[t0] = t1:32
						goto .lc_tail_copy
					end
				end
				if a0 <=u 18 then
					if s_op >=u s_oend then
						goto .lc_err
					end
					t0 = a0
					t0 -= 3
					mem8[s_op] = t0:32
					s_op += 1
				else
					if s_op >=u s_oend then
						goto .lc_err
					end
					t0 = 0
					mem8[s_op] = t0:32
					s_op += 1
					a1 = a0
					a1 -= 18
					while a1 >u 255 do
						if s_op >=u s_oend then
							goto .lc_err
						end
						mem8[s_op] = t0:32
						s_op += 1
						a1 -= 255
					end
					if s_op >=u s_oend then
						goto .lc_err
					end
					mem8[s_op] = a1:32
					s_op += 1
				end

				.lc_tail_copy:
				t0 = s_oend
				t0 -= s_op
				if a0 >u t0 then
					goto .lc_err
				end
				a2 = mem64[stack + frame.anchor]
				a2 += s_src
				a1 = a0
				while a1 >=u 8 do
					t0 = mem64[a2]
					mem64[s_op] = t0
					a2 += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[a2]
					mem8[s_op] = t0:32
					a2 += 1
					s_op += 1
					a1 -= 1
				end
			end

			.lc_eof:
			// Emit 3-byte LZO1X EOF marker: 17, 0, 0
			t0 = s_oend
			t0 -= s_op
			if t0 <u 3 then
				goto .lc_err
			end
			t0 = 17
			mem8[s_op] = t0:32
			t0 = 0
			mem16[s_op + 1] = t0:32
			s_op += 3

			r0 = s_op
			t0 = mem64[stack + frame.dst_base]
			r0 -= t0
			r1 = 1
			goto .lc_ret

			.lc_err:
			r0 = 0
			r1 = 0
			.lc_ret:
		end
		ret
	end

// decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize) -> (out_len, ok)
decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_ip @ abi.s0, s_iend @ abi.s1, s_op @ abi.s2, s_oend @ abi.s3, s_dst_base @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(state: u64), align 16
			if a0 == 0 then
				goto .ld_err
			end
			if a1 <u 3 then
				goto .ld_err
			end
			s_ip = a0
			s_iend = a0
			s_iend += a1
			if s_iend <u s_ip then
				goto .ld_err
			end
			s_op = a2
			s_dst_base = a2
			if a3 ~= 0 then
				if a2 == 0 then
					goto .ld_err
				end
			end
			s_oend = a2
			s_oend += a3
			if s_oend <u s_op then
				goto .ld_err
			end

			// Read first byte
			a0 = mem8[s_ip]
			s_ip += 1
			if a0 >u 17 then
				a1 = a0
				a1 -= 17
				t0 = s_iend
				t0 -= s_ip
				if a1 >u t0 then
					goto .ld_err
				end
				t0 = s_oend
				t0 -= s_op
				if a1 >u t0 then
					goto .ld_err
				end
				a2 = a1
				while a1 >=u 8 do
					t0 = mem64[s_ip]
					mem64[s_op] = t0
					s_ip += 8
					s_op += 8
					a1 -= 8
				end
				while a1 ~= 0 do
					t0 = mem8[s_ip]
					mem8[s_op] = t0:32
					s_ip += 1
					s_op += 1
					a1 -= 1
				end
				if a2 <u 4 then
					goto .ld_match_next
				end
				goto .ld_first_lit_run
			end
			goto .ld_main_have_t

			.ld_main_loop:
			if s_ip >=u s_iend then
				goto .ld_err
			end
			a0 = mem8[s_ip]
			s_ip += 1

			.ld_main_have_t:
			if a0 >=u 16 then
				goto .ld_match
			end

			// Literal run (a0 < 16)
			if a0 == 0 then
				t1 = s_oend
				t1 -= s_op
				.ld_lit_ext:
				if s_ip >=u s_iend then
					goto .ld_err
				end
				t0 = mem8[s_ip]
				s_ip += 1
				if t0 == 0 then
					a0 += 255
					if a0 >u t1 then
						goto .ld_err
					end
					goto .ld_lit_ext
				end
				a0 += 15
				a0 += t0
			end
			a0 += 3

			t0 = s_iend
			t0 -= s_ip
			if a0 >u t0 then
				goto .ld_err
			end
			t0 = s_oend
			t0 -= s_op
			if a0 >u t0 then
				goto .ld_err
			end
			while a0 >=u 8 do
				t0 = mem64[s_ip]
				mem64[s_op] = t0
				s_ip += 8
				s_op += 8
				a0 -= 8
			end
			while a0 ~= 0 do
				t0 = mem8[s_ip]
				mem8[s_op] = t0:32
				s_ip += 1
				s_op += 1
				a0 -= 1
			end

			.ld_first_lit_run:
			if s_ip >=u s_iend then
				goto .ld_err
			end
			a0 = mem8[s_ip]
			s_ip += 1
			if a0 >=u 16 then
				goto .ld_match
			end

			// M1 match after literal run of >= 4: offset = 1 + 0x0800 + (t>>2) + (*ip++ << 2), len = 3
			if s_ip >=u s_iend then
				goto .ld_err
			end
			t0 = a0
			t0 &= 3
			mem64[stack + frame.state] = t0
			a2 = a0
			a2 >>= 2
			t1 = mem8[s_ip]
			s_ip += 1
			t1 <<= 2
			a2 += t1
			a2 += 2049
			a1 = 3
			goto .ld_copy_match

			.ld_match:
			if a0 >=u 64 then
				// M2: offset = 1 + ((t>>2)&7) + (*ip++ << 3), len = (t>>5) + 1
				if s_ip >=u s_iend then
					goto .ld_err
				end
				t0 = a0
				t0 &= 3
				mem64[stack + frame.state] = t0
				a1 = a0
				a1 >>= 5
				a1 += 1
				a2 = a0
				a2 >>= 2
				a2 &= 7
				t1 = mem8[s_ip]
				s_ip += 1
				t1 <<= 3
				a2 += t1
				a2 += 1
				goto .ld_copy_match
			elseif a0 >=u 32 then
				// M3: len = (t&31) + ext + 2, offset = 1 + (v>>2), state = v&3
				a0 &= 31
				if a0 == 0 then
					t1 = s_oend
					t1 -= s_op
					.ld_m3_ext:
					if s_ip >=u s_iend then
						goto .ld_err
					end
					t0 = mem8[s_ip]
					s_ip += 1
					if t0 == 0 then
						a0 += 255
						if a0 >u t1 then
							goto .ld_err
						end
						goto .ld_m3_ext
					end
					a0 += 31
					a0 += t0
				end
				a1 = a0
				a1 += 2
				t0 = s_iend
				t0 -= s_ip
				if t0 <u 2 then
					goto .ld_err
				end
				t0 = mem16[s_ip]
				s_ip += 2
				t1 = t0
				t1 &= 3
				mem64[stack + frame.state] = t1
				a2 = t0
				a2 >>= 2
				a2 += 1
				goto .ld_copy_match
			elseif a0 >=u 16 then
				// M4 or EOF
				a3 = a0
				a3 &= 8
				a3 <<= 11
				a0 &= 7
				if a0 == 0 then
					t1 = s_oend
					t1 -= s_op
					.ld_m4_ext:
					if s_ip >=u s_iend then
						goto .ld_err
					end
					t0 = mem8[s_ip]
					s_ip += 1
					if t0 == 0 then
						a0 += 255
						if a0 >u t1 then
							goto .ld_err
						end
						goto .ld_m4_ext
					end
					a0 += 7
					a0 += t0
				end
				a1 = a0
				a1 += 2
				t0 = s_iend
				t0 -= s_ip
				if t0 <u 2 then
					goto .ld_err
				end
				t0 = mem16[s_ip]
				s_ip += 2
				t1 = t0
				t1 &= 3
				mem64[stack + frame.state] = t1
				a2 = t0
				a2 >>= 2
				a2 += a3
				if a2 == 0 then
					// EOF marker: requires a1 == 3 (t == 1) and v == 0
					if a1 ~= 3 then
						goto .ld_err
					end
					if t1 ~= 0 then
						goto .ld_err
					end
					goto .ld_done
				end
				movi @t0, M3_MAX_OFFSET
				a2 += t0
				goto .ld_copy_match
			else
				// M1 (after 1..3 trailing literals): offset = 1 + (t>>2) + (*ip++ << 2), len = 2
				if s_ip >=u s_iend then
					goto .ld_err
				end
				t0 = a0
				t0 &= 3
				mem64[stack + frame.state] = t0
				a2 = a0
				a2 >>= 2
				t1 = mem8[s_ip]
				s_ip += 1
				t1 <<= 2
				a2 += t1
				a2 += 1
				a1 = 2
			end

			.ld_copy_match:
			// a2 = offset, a1 = match_len
			if a2 == 0 then
				goto .ld_err
			end
			t0 = s_op
			t0 -= s_dst_base
			if a2 >u t0 then
				goto .ld_err
			end
			t0 = s_oend
			t0 -= s_op
			if a1 >u t0 then
				goto .ld_err
			end

			a3 = s_op
			a3 -= a2
			if a2 >=u 8 then
				while a1 >=u 8 do
					t0 = mem64[a3]
					mem64[s_op] = t0
					a3 += 8
					s_op += 8
					a1 -= 8
				end
			end
			while a1 ~= 0 do
				t0 = mem8[a3]
				mem8[s_op] = t0:32
				a3 += 1
				s_op += 1
				a1 -= 1
			end

			// Copy trailing literals from state (0..3)
			a1 = mem64[stack + frame.state]
			if a1 == 0 then
				goto .ld_main_loop
			end
			t0 = s_iend
			t0 -= s_ip
			if a1 >u t0 then
				goto .ld_err
			end
			t0 = s_oend
			t0 -= s_op
			if a1 >u t0 then
				goto .ld_err
			end
			while a1 ~= 0 do
				t0 = mem8[s_ip]
				mem8[s_op] = t0:32
				s_ip += 1
				s_op += 1
				a1 -= 1
			end

			.ld_match_next:
			if s_ip >=u s_iend then
				goto .ld_err
			end
			a0 = mem8[s_ip]
			s_ip += 1
			goto .ld_match

			.ld_done:
			r0 = s_op
			r0 -= s_dst_base
			r1 = 1
			goto .ld_ret

			.ld_err:
			r0 = 0
			r1 = 0
			.ld_ret:
		end
		ret
	end
end
