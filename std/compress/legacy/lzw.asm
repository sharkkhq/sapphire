// std/compress/legacy/lzw.asm — Layer 1: Multi-Variant LZW Codec (6-ABI Portable)
// Variants:
//   0 = UNIX compress (.Z): 0x1F 0x9D magic, maxbits 9..16, block mode 0x80 clear=256, LSB, 8-code group align
//   1 = GIF LZW: min_code_size 2..8, LSB, clear=1<<min, EOI=clear+1, max 12 bits
//   2 = TIFF LZW: MSB, clear=256, EOI=257, early_change=1, max 12 bits
//   3 = PDF LZW: MSB, clear=256, EOI=257, early_change=(param!=0), max 12 bits
// Dependencies: std/enc/bitstream.asm (zero OS/syscall references, caller-owned scratch, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/enc/bitstream.asm" as bs

enum Variant
	UNIX = 0
	GIF = 1
	TIFF = 2
	PDF = 3
end

HASH_SLOTS = 131072
HASH_MASK = 131071
MAX_CODES = 65536
SCRATCH_BYTES = 786432 // 131072*4 (keys) + 131072*2 (vals) = 768 KiB (decoder uses 256 KiB)
CODE_NONE = 0xFFFFFFFF

// ---- LZW Variant Configuration (32 bytes) ----
struct LzwConfig, layout=c
	min_code_size: u32
	max_bits: u32
	clear_code: u32
	eoi_code: u32
	first_free: u32
	msb_first: u32
	early_change: u32
	unix_mode: u32
end

assert LzwConfig.SIZE == 32
assert LzwConfig.ALIGN == 4

// ---- 6-ABI Parameter Descriptor (56 bytes) ----
struct LzwParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	variant: u32
	param: u32
end

assert LzwParams.src == 0
assert LzwParams.src_len == 8
assert LzwParams.dst == 16
assert LzwParams.dst_cap == 24
assert LzwParams.scratch == 32
assert LzwParams.scratch_len == 40
assert LzwParams.variant == 48
assert LzwParams.param == 52
assert LzwParams.SIZE == 56
assert LzwParams.ALIGN == 8

// ============================================================================
// Contracts (6-ABI Portable, <= 4 Register Args, Pin-Safe)
// ============================================================================

// hydro: function scratch_size(): usize
contract scratch_size
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const LzwParams): (usize, bool)
contract compress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function decompress(p: *const LzwParams): (usize, bool)
contract decompress
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// Internal helpers
contract _init_config
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _clear_hash
	inputs abi.arg0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _write_code
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _read_code
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

scratch_size:
	do
		let r0 @ abi.ret0
		movi @r0, SCRATCH_BYTES
		ret
	end

// _init_config(variant, param, out_cfg) -> bool (1=ok, 0=invalid)
_init_config:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if a2 == 0 then
			r0 = 0
			ret
		end
		if a0 == Variant.UNIX then
			t0 = 8
			mem32[a2 + LzwConfig.min_code_size] = t0
			// param == 0 -> max_bits=16, block_mode=1
			if a1 == 0 then
				t0 = 16
				t1 = 1
			else
				t0 := a1
				t0 &= 0x1F
				if t0 <u 9 then
					r0 = 0
					ret
				end
				if t0 >u 16 then
					r0 = 0
					ret
				end
				t1 := a1
				t1 &= 0x100
				if t1 ~= 0 then
					t1 = 0
				else
					t1 = 1
				end
			end
			mem32[a2 + LzwConfig.max_bits] = t0
			if t1 ~= 0 then
				t0 = 256
				mem32[a2 + LzwConfig.clear_code] = t0
				t0 = 257
				mem32[a2 + LzwConfig.first_free] = t0
			else
				movi @t0, CODE_NONE
				mem32[a2 + LzwConfig.clear_code] = t0
				t0 = 256
				mem32[a2 + LzwConfig.first_free] = t0
			end
			movi @t0, CODE_NONE
			mem32[a2 + LzwConfig.eoi_code] = t0
			t0 = 0
			mem32[a2 + LzwConfig.msb_first] = t0
			mem32[a2 + LzwConfig.early_change] = t0
			t0 = 1
			mem32[a2 + LzwConfig.unix_mode] = t0
			r0 = 1
			ret
		elseif a0 == Variant.GIF then
			if a1 == 0 then
				t0 = 8
			else
				t0 := a1
			end
			if t0 <u 2 then
				r0 = 0
				ret
			end
			if t0 >u 8 then
				r0 = 0
				ret
			end
			mem32[a2 + LzwConfig.min_code_size] = t0
			t1 = 12
			mem32[a2 + LzwConfig.max_bits] = t1
			// clear = 1 << min_code_size
			t1 = 1
			while t0 >u 0 do
				t1 <<= 1
				t0 -= 1
			end
			mem32[a2 + LzwConfig.clear_code] = t1
			t1 += 1
			mem32[a2 + LzwConfig.eoi_code] = t1
			t1 += 1
			mem32[a2 + LzwConfig.first_free] = t1
			t0 = 0
			mem32[a2 + LzwConfig.msb_first] = t0
			mem32[a2 + LzwConfig.early_change] = t0
			mem32[a2 + LzwConfig.unix_mode] = t0
			r0 = 1
			ret
		elseif a0 == Variant.TIFF then
			t0 = 8
			mem32[a2 + LzwConfig.min_code_size] = t0
			t0 = 12
			mem32[a2 + LzwConfig.max_bits] = t0
			t0 = 256
			mem32[a2 + LzwConfig.clear_code] = t0
			t0 = 257
			mem32[a2 + LzwConfig.eoi_code] = t0
			t0 = 258
			mem32[a2 + LzwConfig.first_free] = t0
			t0 = 1
			mem32[a2 + LzwConfig.msb_first] = t0
			mem32[a2 + LzwConfig.early_change] = t0
			t0 = 0
			mem32[a2 + LzwConfig.unix_mode] = t0
			r0 = 1
			ret
		elseif a0 == Variant.PDF then
			t0 = 8
			mem32[a2 + LzwConfig.min_code_size] = t0
			t0 = 12
			mem32[a2 + LzwConfig.max_bits] = t0
			t0 = 256
			mem32[a2 + LzwConfig.clear_code] = t0
			t0 = 257
			mem32[a2 + LzwConfig.eoi_code] = t0
			t0 = 258
			mem32[a2 + LzwConfig.first_free] = t0
			t0 = 1
			mem32[a2 + LzwConfig.msb_first] = t0
			if a1 ~= 0 then
				t0 = 1
			else
				t0 = 0
			end
			mem32[a2 + LzwConfig.early_change] = t0
			t0 = 0
			mem32[a2 + LzwConfig.unix_mode] = t0
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

// _clear_hash(scratch): fills keys[0..131071] (512 KiB) with 0xFFFFFFFF
_clear_hash:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1

		movi @t0, 0xFFFFFFFFFFFFFFFF
		movi @t1, 65536
		while t1 >u 0 do
			mem64[a0] = t0
			a0 += 8
			t1 -= 1
		end
		ret
	end

// _write_code(bw, code, nbits, msb_first) -> bool
_write_code:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.lr, align 16
			if a3 ~= 0 then
				invoke bs.write_msb
			else
				invoke bs.write_lsb
			end
		end
		ret
	end

// _read_code(br, nbits, msb_first) -> (u32, bool)
_read_code:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.lr, align 16
			if a2 ~= 0 then
				invoke bs.read_msb
			else
				invoke bs.read_lsb
			end
		end
		ret
	end

// ---- LZW Compressor ----
// Scratch layout (768 KiB):
//   [0 .. 524287]:       u32 keys[131072]  ((parent << 8) | ch, or 0xFFFFFFFF = empty)
//   [524288 .. 786431]:  u16 vals[131072]  (assigned code)

compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_keys @ abi.s2, s_vals @ abi.s3, s_cur @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: LzwConfig, bw: bs.BitWriter, ip: u64, next_code: u64, cur_bits: u64, max_table: u64, hdr_len: u64, grp_codes: u64, ch_val: u64), align 16
			s_src = mem64[a0 + LzwParams.src]
			s_slen = mem64[a0 + LzwParams.src_len]
			s_keys = mem64[a0 + LzwParams.scratch]
			t0 = mem64[a0 + LzwParams.scratch_len]
			movi @t1, SCRATCH_BYTES
			if s_keys == 0 then
				goto .lzw_c_err
			end
			if t0 <u t1 then
				goto .lzw_c_err
			end

			// Validate dst
			a2 = mem64[a0 + LzwParams.dst]
			a3 = mem64[a0 + LzwParams.dst_cap]
			if a2 == 0 then
				goto .lzw_c_err
			end
			if s_slen >u 0 then
				if s_src == 0 then
					goto .lzw_c_err
				end
			end

			// Save dst/dst_cap temporarily in locals before calling _init_config
			mem64[stack + frame.ip] = a2
			mem64[stack + frame.max_table] = a3

			// Initialize variant config
			a1 = mem32[a0 + LzwParams.param]
			a0 = mem32[a0 + LzwParams.variant]
			addr_stack @a2, frame.cfg
			invoke _init_config
			if r0 == 0 then
				goto .lzw_c_err
			end

			// Compute vals pointer = s_keys + 524288
			movi @t0, 524288
			s_vals := s_keys
			s_vals += t0

			// Restore dst / dst_cap
			a2 = mem64[stack + frame.ip]
			a3 = mem64[stack + frame.max_table]

			// Write UNIX .Z 3-byte header if unix_mode
			t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
			if t0 ~= 0 then
				if a3 <u 3 then
					goto .lzw_c_err
				end
				t0 = 0x1F
				mem8[a2 + 0] = t0
				t0 = 0x9D
				mem8[a2 + 1] = t0
				t0 = mem32[stack + frame.cfg + LzwConfig.max_bits]
				t1 = mem32[stack + frame.cfg + LzwConfig.clear_code]
				movi @a0, CODE_NONE
				if t1 ~= a0 then
					t0 |= 0x80
				end
				mem8[a2 + 2] = t0
				a2 += 3
				a3 -= 3
				t0 = 3
				mem64[stack + frame.hdr_len] = t0
				if s_slen == 0 then
					r0 = 3
					r1 = 1
					goto .lzw_c_done
				end
			else
				t0 = 0
				mem64[stack + frame.hdr_len] = t0
			end

			// Initialize BitWriter
			addr_stack @a0, frame.bw
			a1 := a2
			a2 := a3
			invoke bs.writer_init

			// Compute max_table = (1 << max_bits)
			t0 = mem32[stack + frame.cfg + LzwConfig.max_bits]
			t1 = 1
			while t0 >u 0 do
				t1 <<= 1
				t0 -= 1
			end
			mem64[stack + frame.max_table] = t1

			// cur_bits = min_code_size + 1, next_code = first_free, grp_codes = 0
			t0 = mem32[stack + frame.cfg + LzwConfig.min_code_size]
			t0 += 1
			mem64[stack + frame.cur_bits] = t0
			t0 = mem32[stack + frame.cfg + LzwConfig.first_free]
			mem64[stack + frame.next_code] = t0
			t0 = 0
			mem64[stack + frame.grp_codes] = t0

			// Clear hash table
			a0 := s_keys
			invoke _clear_hash

			// For GIF / TIFF / PDF (non-UNIX), emit initial CLEAR code
			t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
			if t0 == 0 then
				addr_stack @a0, frame.bw
				a1 = mem32[stack + frame.cfg + LzwConfig.clear_code]
				a2 = mem64[stack + frame.cur_bits]
				a3 = mem32[stack + frame.cfg + LzwConfig.msb_first]
				invoke _write_code
				if r0 == 0 then
					goto .lzw_c_err
				end
			end

			// Empty input for GIF/TIFF/PDF: just emit EOI and flush
			if s_slen == 0 then
				goto .lzw_c_finish_stream
			end

			// First symbol
			s_cur = mem8[s_src + 0]
			// For GIF with min_code_size < 8, verify symbol < clear_code
			t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
			if t0 == 0 then
				t1 = mem32[stack + frame.cfg + LzwConfig.clear_code]
				if s_cur >=u t1 then
					goto .lzw_c_err
				end
			end

			t0 = 1
			mem64[stack + frame.ip] = t0

			.lzw_c_loop:
			a0 = mem64[stack + frame.ip]
			if a0 >=u s_slen then
				goto .lzw_c_emit_last
			end
			a1 = mem8[s_src + a0]
			a0 += 1
			mem64[stack + frame.ip] = a0
			mem64[stack + frame.ch_val] = a1

			// Validate symbol range for GIF min_code_size < 8
			t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
			if t0 == 0 then
				t1 = mem32[stack + frame.cfg + LzwConfig.clear_code]
				if a1 >=u t1 then
					goto .lzw_c_err
				end
			end

			// Lookup key = (s_cur << 8) | ch in open-addressing hash table
			a2 := s_cur
			a2 <<= 8
			a2 |= a1
			// Hash: ((key * 2654435761) >> 15) & HASH_MASK
			t0 := a2
			movi @t1, 2654435761
			t0 *= t1
			t0 >>= 15
			movi @t1, HASH_MASK
			t0 &= t1
			a3 := t0

			.lzw_c_probe:
			t0 = mem32[s_keys + a3 * 4]
			movi @t1, 0xFFFFFFFF
			if t0 == t1 then
				goto .lzw_c_miss
			end
			if t0 == a2 then
				// Found! s_cur = vals[a3]
				s_cur = mem16[s_vals + a3 * 2]
				goto .lzw_c_loop
			end
			a3 += 1
			movi @t1, HASH_MASK
			a3 &= t1
			goto .lzw_c_probe

			.lzw_c_miss:
			// Emit s_cur at cur_bits (save slot a3 & key a2? We'll re-insert at a3 if space; save a3 in ch_val? No, save a3 after emit? Better: insert BEFORE emit if next_code < max_table? Wait: emit first or insert first? Key a2 is not needed for emit, and we can insert right now before clobbering a2/a3!)
			t0 = mem64[stack + frame.next_code]
			t1 = mem64[stack + frame.max_table]
			if t0 <u t1 then
				mem32[s_keys + a3 * 4] = a2
				mem16[s_vals + a3 * 2] = t0
			end

			// Emit s_cur
			addr_stack @a0, frame.bw
			a1 := s_cur
			a2 = mem64[stack + frame.cur_bits]
			a3 = mem32[stack + frame.cfg + LzwConfig.msb_first]
			invoke _write_code
			if r0 == 0 then
				goto .lzw_c_err
			end

			// Track 8-code group count for UNIX .Z
			t0 = mem64[stack + frame.grp_codes]
			t0 += 1
			t0 &= 7
			mem64[stack + frame.grp_codes] = t0

			// Advance next_code and check bit-width bump / table reset
			a0 = mem64[stack + frame.next_code]
			a1 = mem64[stack + frame.max_table]
			if a0 <u a1 then
				a0 += 1
				mem64[stack + frame.next_code] = a0
			end

			// Check early-change / standard width bump:
			// limit = (1 << cur_bits) - early_change
			// bump if next_code > limit (and cur_bits < max_bits)
			a2 = mem64[stack + frame.cur_bits]
			t0 := a2
			t1 = 1
			while t0 >u 0 do
				t1 <<= 1
				t0 -= 1
			end
			t0 = mem32[stack + frame.cfg + LzwConfig.early_change]
			t1 -= t0

			if a0 >u t1 then
				t0 = mem32[stack + frame.cfg + LzwConfig.max_bits]
				if a2 <u t0 then
					// UNIX .Z: pad remainder of 8-code group before bumping width
					t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
					if t0 ~= 0 then
						t1 = mem64[stack + frame.grp_codes]
						if t1 ~= 0 then
							a3 = 8
							a3 -= t1
							a3 *= a2
							while a3 >u 0 do
								if a3 >u 32 then
									a2 = 32
								else
									a2 := a3
								end
								a3 -= a2
								// Save remaining a3 in grp_codes temporarily
								mem64[stack + frame.grp_codes] = a3
								addr_stack @a0, frame.bw
								a1 = 0
								a3 = 0
								invoke _write_code
								if r0 == 0 then
									goto .lzw_c_err
								end
								a3 = mem64[stack + frame.grp_codes]
							end
							t0 = 0
							mem64[stack + frame.grp_codes] = t0
						end
					end
					a2 = mem64[stack + frame.cur_bits]
					a2 += 1
					mem64[stack + frame.cur_bits] = a2
				end
			end

			// Check if table is full -> emit CLEAR and reset
			a0 = mem64[stack + frame.next_code]
			a1 = mem64[stack + frame.max_table]
			t0 = mem32[stack + frame.cfg + LzwConfig.early_change]
			a1 -= t0
			if a0 >=u a1 then
				a1 = mem32[stack + frame.cfg + LzwConfig.clear_code]
				movi @t0, CODE_NONE
				if a1 ~= t0 then
					addr_stack @a0, frame.bw
					a2 = mem64[stack + frame.cur_bits]
					a3 = mem32[stack + frame.cfg + LzwConfig.msb_first]
					invoke _write_code
					if r0 == 0 then
						goto .lzw_c_err
					end
					// UNIX .Z: align 8-code group after CLEAR code
					t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
					if t0 ~= 0 then
						t1 = mem64[stack + frame.grp_codes]
						t1 += 1
						t1 &= 7
						if t1 ~= 0 then
							a2 = mem64[stack + frame.cur_bits]
							a3 = 8
							a3 -= t1
							a3 *= a2
							while a3 >u 0 do
								if a3 >u 32 then
									a2 = 32
								else
									a2 := a3
								end
								a3 -= a2
								mem64[stack + frame.grp_codes] = a3
								addr_stack @a0, frame.bw
								a1 = 0
								a3 = 0
								invoke _write_code
								if r0 == 0 then
									goto .lzw_c_err
								end
								a3 = mem64[stack + frame.grp_codes]
							end
						end
						t0 = 0
						mem64[stack + frame.grp_codes] = t0
					end
					// Reset dictionary & width
					a0 := s_keys
					invoke _clear_hash
					t0 = mem32[stack + frame.cfg + LzwConfig.first_free]
					mem64[stack + frame.next_code] = t0
					t0 = mem32[stack + frame.cfg + LzwConfig.min_code_size]
					t0 += 1
					mem64[stack + frame.cur_bits] = t0
				end
			end

			s_cur = mem64[stack + frame.ch_val]
			goto .lzw_c_loop

			.lzw_c_emit_last:
			addr_stack @a0, frame.bw
			a1 := s_cur
			a2 = mem64[stack + frame.cur_bits]
			a3 = mem32[stack + frame.cfg + LzwConfig.msb_first]
			invoke _write_code
			if r0 == 0 then
				goto .lzw_c_err
			end

			.lzw_c_finish_stream:
			// Emit EOI code if variant has one (GIF / TIFF / PDF)
			a1 = mem32[stack + frame.cfg + LzwConfig.eoi_code]
			movi @t0, CODE_NONE
			if a1 ~= t0 then
				addr_stack @a0, frame.bw
				a2 = mem64[stack + frame.cur_bits]
				a3 = mem32[stack + frame.cfg + LzwConfig.msb_first]
				invoke _write_code
				if r0 == 0 then
					goto .lzw_c_err
				end
			end

			// Flush bitstream
			t0 = mem32[stack + frame.cfg + LzwConfig.msb_first]
			addr_stack @a0, frame.bw
			if t0 ~= 0 then
				invoke bs.flush_msb
			else
				invoke bs.flush_lsb
			end
			t0 = mem32[stack + frame.bw + bs.BitWriter.overflow]
			if t0 ~= 0 then
				goto .lzw_c_err
			end
			t1 = mem64[stack + frame.hdr_len]
			r0 += t1
			r1 = 1
			goto .lzw_c_done

			.lzw_c_err:
			r0 = 0
			r1 = 0

			.lzw_c_done:
		end
		ret
	end

// ---- LZW Decompressor ----
// Scratch layout (256 KiB):
//   [0 .. 131071]:       u16 prefix[65536]
//   [131072 .. 196607]:  u8  suffix[65536]
//   [196608 .. 262143]:  u8  out_stk[65536]

decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_dst @ abi.s0, s_dcap @ abi.s1, s_pfx @ abi.s2, s_sfx @ abi.s3, s_op @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: LzwConfig, br: bs.BitReader, stk_ptr: u64, next_code: u64, cur_bits: u64, max_table: u64, prev_code: u64, first_ch: u64, grp_codes: u64, cur_code: u64), align 16
			s_dst = mem64[a0 + LzwParams.dst]
			s_dcap = mem64[a0 + LzwParams.dst_cap]
			s_pfx = mem64[a0 + LzwParams.scratch]
			t0 = mem64[a0 + LzwParams.scratch_len]
			movi @t1, 262144
			if s_pfx == 0 then
				goto .lzw_d_err
			end
			if t0 <u t1 then
				goto .lzw_d_err
			end

			a2 = mem64[a0 + LzwParams.src]
			a3 = mem64[a0 + LzwParams.src_len]
			if a2 == 0 then
				goto .lzw_d_err
			end

			// Save src / src_len in locals temporarily
			mem64[stack + frame.prev_code] = a2
			mem64[stack + frame.max_table] = a3

			// Init config
			a1 = mem32[a0 + LzwParams.param]
			a0 = mem32[a0 + LzwParams.variant]
			addr_stack @a2, frame.cfg
			invoke _init_config
			if r0 == 0 then
				goto .lzw_d_err
			end

			// Compute sfx and stk pointers
			movi @t0, 131072
			s_sfx := s_pfx
			s_sfx += t0
			movi @t0, 65536
			a0 := s_sfx
			a0 += t0
			mem64[stack + frame.stk_ptr] = a0

			// Restore src / src_len
			a2 = mem64[stack + frame.prev_code]
			a3 = mem64[stack + frame.max_table]

			// Parse UNIX .Z 3-byte header if unix_mode
			t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
			if t0 ~= 0 then
				if a3 <u 3 then
					goto .lzw_d_err
				end
				t0 = mem8[a2 + 0]
				if t0 ~= 0x1F then
					goto .lzw_d_err
				end
				t0 = mem8[a2 + 1]
				if t0 ~= 0x9D then
					goto .lzw_d_err
				end
				t0 = mem8[a2 + 2]
				t1 := t0
				t1 &= 0x60
				if t1 ~= 0 then
					goto .lzw_d_err
				end
				t1 := t0
				t1 &= 0x1F
				if t1 <u 9 then
					goto .lzw_d_err
				end
				if t1 >u 16 then
					goto .lzw_d_err
				end
				mem32[stack + frame.cfg + LzwConfig.max_bits] = t1
				t0 &= 0x80
				if t0 ~= 0 then
					t1 = 256
					mem32[stack + frame.cfg + LzwConfig.clear_code] = t1
					t1 = 257
					mem32[stack + frame.cfg + LzwConfig.first_free] = t1
				else
					movi @t1, CODE_NONE
					mem32[stack + frame.cfg + LzwConfig.clear_code] = t1
					t1 = 256
					mem32[stack + frame.cfg + LzwConfig.first_free] = t1
				end
				a2 += 3
				a3 -= 3
				if a3 == 0 then
					r0 = 0
					r1 = 1
					goto .lzw_d_done
				end
			else
				if a3 == 0 then
					goto .lzw_d_err
				end
			end

			// Init BitReader
			addr_stack @a0, frame.br
			a1 := a2
			a2 := a3
			invoke bs.reader_init

			// Compute max_table = (1 << max_bits)
			t0 = mem32[stack + frame.cfg + LzwConfig.max_bits]
			t1 = 1
			while t0 >u 0 do
				t1 <<= 1
				t0 -= 1
			end
			mem64[stack + frame.max_table] = t1

			// Init initial literal dictionary entries 0..255
			t0 = 0
			while t0 <u 256 do
				mem16[s_pfx + t0 * 2] = t0
				mem8[s_sfx + t0] = t0
				t0 += 1
			end

			// Initial state
			t0 = mem32[stack + frame.cfg + LzwConfig.first_free]
			mem64[stack + frame.next_code] = t0
			t0 = mem32[stack + frame.cfg + LzwConfig.min_code_size]
			t0 += 1
			mem64[stack + frame.cur_bits] = t0
			movi @t0, CODE_NONE
			mem64[stack + frame.prev_code] = t0
			t0 = 0
			mem64[stack + frame.first_ch] = t0
			mem64[stack + frame.grp_codes] = t0
			s_op = 0

			.lzw_d_loop:
			addr_stack @a0, frame.br
			a1 = mem64[stack + frame.cur_bits]
			a2 = mem32[stack + frame.cfg + LzwConfig.msb_first]
			invoke _read_code
			// Save r1 (ok) into a3, r0 (code) into a2
			a3 := r1
			a2 := r0
			if a3 == 0 then
				// EOF: clean only in UNIX .Z mode; truncated in GIF/TIFF/PDF!
				t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
				if t0 ~= 0 then
					goto .lzw_d_ok
				end
				goto .lzw_d_err
			end
			mem64[stack + frame.cur_code] = a2

			// Track 8-code group count for UNIX .Z
			t0 = mem64[stack + frame.grp_codes]
			t0 += 1
			t0 &= 7
			mem64[stack + frame.grp_codes] = t0

			// Check EOI code
			t0 = mem32[stack + frame.cfg + LzwConfig.eoi_code]
			if a2 == t0 then
				goto .lzw_d_ok
			end

			// Check CLEAR code
			t0 = mem32[stack + frame.cfg + LzwConfig.clear_code]
			if a2 == t0 then
				// UNIX .Z: skip remaining bits of 8-code group
				t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.grp_codes]
					if t1 ~= 0 then
						a3 = 8
						a3 -= t1
						t0 = mem64[stack + frame.cur_bits]
						a3 *= t0
						addr_stack @a0, frame.br
						a1 := a3
						invoke bs.skip_lsb
						if r0 == 0 then
							goto .lzw_d_ok
						end
					end
					t0 = 0
					mem64[stack + frame.grp_codes] = t0
				end
				t0 = mem32[stack + frame.cfg + LzwConfig.first_free]
				mem64[stack + frame.next_code] = t0
				t0 = mem32[stack + frame.cfg + LzwConfig.min_code_size]
				t0 += 1
				mem64[stack + frame.cur_bits] = t0
				movi @t0, CODE_NONE
				mem64[stack + frame.prev_code] = t0
				goto .lzw_d_loop
			end

			// Decode code a2 into out_stk (reversed)
			a0 = mem64[stack + frame.next_code]
			a1 = mem64[stack + frame.prev_code]
			a3 = mem64[stack + frame.stk_ptr]
			t0 = 0 // stack len

			if a2 >u a0 then
				goto .lzw_d_err
			end
			if a2 == a0 then
				// KwKwK special case: valid only if prev_code != CODE_NONE
				movi @t1, CODE_NONE
				if a1 == t1 then
					goto .lzw_d_err
				end
				t1 = mem64[stack + frame.first_ch]
				mem8[a3 + t0] = t1
				t0 += 1
				a2 := a1
			end

			// Walk prefix chain until code < literal_limit (256 for 8-bit, or clear_code for GIF < 8)
			t1 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
			if t1 ~= 0 then
				a1 = 256
			else
				a1 = mem32[stack + frame.cfg + LzwConfig.clear_code]
			end

			while a2 >=u a1 do
				// Guard against corrupt cyclic dictionary
				movi @t1, MAX_CODES
				if t0 >=u t1 then
					goto .lzw_d_err
				end
				t1 = mem8[s_sfx + a2]
				mem8[a3 + t0] = t1
				t0 += 1
				a2 = mem16[s_pfx + a2 * 2]
			end
			// Root literal byte a2
			mem64[stack + frame.first_ch] = a2
			mem8[a3 + t0] = a2
			t0 += 1

			// Output t0 bytes in reverse order to s_dst
			t1 := s_op
			t1 += t0
			if t1 >u s_dcap then
				goto .lzw_d_err
			end
			if s_dst == 0 then
				goto .lzw_d_err
			end
			while t0 >u 0 do
				t0 -= 1
				t1 = mem8[a3 + t0]
				mem8[s_dst + s_op] = t1
				s_op += 1
			end

			// Add new dictionary entry (prev_code, first_ch) if prev_code != CODE_NONE
			a1 = mem64[stack + frame.prev_code]
			movi @t0, CODE_NONE
			if a1 ~= t0 then
				a0 = mem64[stack + frame.next_code]
				t1 = mem64[stack + frame.max_table]
				if a0 <u t1 then
					mem16[s_pfx + a0 * 2] = a1
					t0 = mem64[stack + frame.first_ch]
					mem8[s_sfx + a0] = t0
					a0 += 1
					mem64[stack + frame.next_code] = a0

					// Check bit-width bump: next_code >= (1 << cur_bits) - early_change
					a2 = mem64[stack + frame.cur_bits]
					t0 := a2
					t1 = 1
					while t0 >u 0 do
						t1 <<= 1
						t0 -= 1
					end
					t0 = mem32[stack + frame.cfg + LzwConfig.early_change]
					t1 -= t0
					if a0 >=u t1 then
						t0 = mem32[stack + frame.cfg + LzwConfig.max_bits]
						if a2 <u t0 then
							// UNIX .Z: skip remaining bits of 8-code group before bumping width
							t0 = mem32[stack + frame.cfg + LzwConfig.unix_mode]
							if t0 ~= 0 then
								t1 = mem64[stack + frame.grp_codes]
								if t1 ~= 0 then
									a3 = 8
									a3 -= t1
									a3 *= a2
									addr_stack @a0, frame.br
									a1 := a3
									invoke bs.skip_lsb
									if r0 == 0 then
										goto .lzw_d_ok
									end
									t0 = 0
									mem64[stack + frame.grp_codes] = t0
								end
							end
							a2 = mem64[stack + frame.cur_bits]
							a2 += 1
							mem64[stack + frame.cur_bits] = a2
						end
					end
				end
			end

			a2 = mem64[stack + frame.cur_code]
			mem64[stack + frame.prev_code] = a2
			goto .lzw_d_loop

			.lzw_d_ok:
			r0 := s_op
			r1 = 1
			goto .lzw_d_done

			.lzw_d_err:
			r0 = 0
			r1 = 0

			.lzw_d_done:
		end
		ret
	end
end
