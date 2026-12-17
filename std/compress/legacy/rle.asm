// std/compress/legacy/rle.asm — Layer 1: Classic RLE Codecs (6-ABI Portable)
// Formats: Apple PackBits / TIFF / PSD / Amiga ByteRun1, PCX RLE, TGA RLE (1..4 bpp)
// Dependencies: none (zero OS/syscall references, zero scratch, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- TGA Multi-BPP Parameter Descriptor (40 bytes) ----
struct TgaRleParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	bpp: u32
	_pad: u32
end

assert TgaRleParams.src == 0
assert TgaRleParams.src_len == 8
assert TgaRleParams.dst == 16
assert TgaRleParams.dst_cap == 24
assert TgaRleParams.bpp == 32
assert TgaRleParams.SIZE == 40
assert TgaRleParams.ALIGN == 8

// ============================================================================
// Contracts (6-ABI Portable, <= 4 Register Args, Pin-Safe)
// ============================================================================

// hydro: function packbits_compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract packbits_compress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function packbits_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract packbits_decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function pcx_compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract pcx_compress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function pcx_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract pcx_decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function tga_compress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract tga_compress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function tga_decompress(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (usize, bool)
contract tga_decompress
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function tga_compress_bpp(p: *const TgaRleParams): (usize, bool)
contract tga_compress_bpp
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function tga_decompress_bpp(p: *const TgaRleParams): (usize, bool)
contract tga_decompress_bpp
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- Apple PackBits / TIFF / PSD / Amiga ByteRun1 ----

packbits_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_ip @ abi.s4

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64, lit_start: u64), align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			s_dcap := a3
			s_ip = 0
			t0 = 0
			mem64[stack + frame.op] = t0

			while s_ip <u s_slen do
				// Measure run of identical bytes starting at s_ip (max 128)
				a0 = mem8[s_src + s_ip]
				a1 = 1
				while a1 <u 128 do
					t0 := s_ip
					t0 += a1
					if t0 >=u s_slen then
						break
					end
					t1 = mem8[s_src + t0]
					if t1 ~= a0 then
						break
					end
					a1 += 1
				end

				if a1 >=u 2 then
					// Replicate packet: header = (257 - run_len), followed by byte
					a2 = mem64[stack + frame.op]
					t0 := a2
					t0 += 2
					if t0 >u s_dcap then
						goto .pb_c_err
					end
					t1 = 257
					t1 -= a1
					mem8[s_dst + a2] = t1
					a2 += 1
					mem8[s_dst + a2] = a0
					a2 += 1
					mem64[stack + frame.op] = a2
					s_ip += a1
				else
					// Literal packet: accumulate up to 128 bytes, stopping before a run >= 3
					// (or a run >= 2 if it reaches end of input)
					mem64[stack + frame.lit_start] = s_ip
					a1 = 1
					s_ip += 1
					while a1 <u 128 do
						if s_ip >=u s_slen then
							break
						end
						// Check if a run starts at s_ip
						a0 = mem8[s_src + s_ip]
						t0 := s_ip
						t0 += 1
						if t0 <u s_slen then
							t1 = mem8[s_src + t0]
							if t1 == a0 then
								t0 += 1
								if t0 >=u s_slen then
									// 2-byte run at exact EOF: break to emit replicate
									break
								end
								t1 = mem8[s_src + t0]
								if t1 == a0 then
									// >= 3-byte run: break to emit replicate
									break
								end
							end
						end
						a1 += 1
						s_ip += 1
					end

					// Emit literal packet: header = (lit_len - 1), then lit_len bytes
					a2 = mem64[stack + frame.op]
					t0 := a2
					t0 += 1
					t0 += a1
					if t0 >u s_dcap then
						goto .pb_c_err
					end
					t1 := a1
					t1 -= 1
					mem8[s_dst + a2] = t1
					a2 += 1
					a3 = mem64[stack + frame.lit_start]
					t0 = 0
					while t0 <u a1 do
						t1 = mem8[s_src + a3]
						mem8[s_dst + a2] = t1
						a3 += 1
						a2 += 1
						t0 += 1
					end
					mem64[stack + frame.op] = a2
				end
			end

			r0 = mem64[stack + frame.op]
			r1 = 1
			goto .pb_c_done

			.pb_c_err:
			r0 = 0
			r1 = 0

			.pb_c_done:
		end
		ret
	end

packbits_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_op @ abi.s4

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			s_dcap := a3
			s_op = 0
			a0 = 0

			while a0 <u s_slen do
				t0 = mem8[s_src + a0]
				a0 += 1
				if t0 == 128 then
					// 0x80 = PackBits NOP
					continue
				end
				if t0 <u 128 then
					// Literal run of (t0 + 1) bytes
					a1 := t0
					a1 += 1
					t1 := a0
					t1 += a1
					if t1 >u s_slen then
						goto .pb_d_err
					end
					t1 := s_op
					t1 += a1
					if t1 >u s_dcap then
						goto .pb_d_err
					end
					if s_dst == 0 then
						goto .pb_d_err
					end
					a2 = 0
					while a2 <u a1 do
						t1 = mem8[s_src + a0]
						mem8[s_dst + s_op] = t1
						a0 += 1
						s_op += 1
						a2 += 1
					end
				else
					// Replicate run of (257 - t0) copies of next byte
					if a0 >=u s_slen then
						goto .pb_d_err
					end
					a1 = 257
					a1 -= t0
					t0 = mem8[s_src + a0]
					a0 += 1
					t1 := s_op
					t1 += a1
					if t1 >u s_dcap then
						goto .pb_d_err
					end
					if s_dst == 0 then
						goto .pb_d_err
					end
					a2 = 0
					while a2 <u a1 do
						mem8[s_dst + s_op] = t0
						s_op += 1
						a2 += 1
					end
				end
			end

			r0 := s_op
			r1 = 1
			goto .pb_d_done

			.pb_d_err:
			r0 = 0
			r1 = 0

			.pb_d_done:
		end
		ret
	end

// ---- PCX RLE (top 2 bits 0xC0 = run length 1..63) ----

pcx_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_op @ abi.s4

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			s_dcap := a3
			s_op = 0
			a0 = 0

			while a0 <u s_slen do
				a1 = mem8[s_src + a0]
				a2 = 1
				while a2 <u 63 do
					t0 := a0
					t0 += a2
					if t0 >=u s_slen then
						break
					end
					t1 = mem8[s_src + t0]
					if t1 ~= a1 then
						break
					end
					a2 += 1
				end

				t0 := a1
				t0 &= 0xC0
				if a2 >u 1 then
					t1 := s_op
					t1 += 2
					if t1 >u s_dcap then
						goto .pcx_c_err
					end
					t0 := a2
					t0 |= 0xC0
					mem8[s_dst + s_op] = t0
					s_op += 1
					mem8[s_dst + s_op] = a1
					s_op += 1
				elseif t0 == 0xC0 then
					t1 := s_op
					t1 += 2
					if t1 >u s_dcap then
						goto .pcx_c_err
					end
					t0 = 0xC1
					mem8[s_dst + s_op] = t0
					s_op += 1
					mem8[s_dst + s_op] = a1
					s_op += 1
				else
					if s_op >=u s_dcap then
						goto .pcx_c_err
					end
					mem8[s_dst + s_op] = a1
					s_op += 1
				end
				a0 += a2
			end

			r0 := s_op
			r1 = 1
			goto .pcx_c_done

			.pcx_c_err:
			r0 = 0
			r1 = 0

			.pcx_c_done:
		end
		ret
	end

pcx_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_op @ abi.s4

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_src := a0
			s_slen := a1
			s_dst := a2
			s_dcap := a3
			s_op = 0
			a0 = 0

			while a0 <u s_slen do
				t0 = mem8[s_src + a0]
				a0 += 1
				t1 := t0
				t1 &= 0xC0
				if t1 == 0xC0 then
					a1 := t0
					a1 &= 0x3F
					if a0 >=u s_slen then
						goto .pcx_d_err
					end
					t0 = mem8[s_src + a0]
					a0 += 1
					if a1 >u 0 then
						t1 := s_op
						t1 += a1
						if t1 >u s_dcap then
							goto .pcx_d_err
						end
						if s_dst == 0 then
							goto .pcx_d_err
						end
						a2 = 0
						while a2 <u a1 do
							mem8[s_dst + s_op] = t0
							s_op += 1
							a2 += 1
						end
					end
				else
					if s_op >=u s_dcap then
						goto .pcx_d_err
					end
					if s_dst == 0 then
						goto .pcx_d_err
					end
					mem8[s_dst + s_op] = t0
					s_op += 1
				end
			end

			r0 := s_op
			r1 = 1
			goto .pcx_d_done

			.pcx_d_err:
			r0 = 0
			r1 = 0

			.pcx_d_done:
		end
		ret
	end

// ---- TGA RLE (1..4 bytes per pixel) ----

tga_compress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, locals(params: TgaRleParams), align 16
			mem64[stack + frame.params + TgaRleParams.src] = a0
			mem64[stack + frame.params + TgaRleParams.src_len] = a1
			mem64[stack + frame.params + TgaRleParams.dst] = a2
			mem64[stack + frame.params + TgaRleParams.dst_cap] = a3
			t0 = 1
			mem32[stack + frame.params + TgaRleParams.bpp] = t0
			t0 = 0
			mem32[stack + frame.params + TgaRleParams._pad] = t0
			addr_stack @a0, frame.params
			invoke tga_compress_bpp
		end
		ret
	end

tga_decompress:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, locals(params: TgaRleParams), align 16
			mem64[stack + frame.params + TgaRleParams.src] = a0
			mem64[stack + frame.params + TgaRleParams.src_len] = a1
			mem64[stack + frame.params + TgaRleParams.dst] = a2
			mem64[stack + frame.params + TgaRleParams.dst_cap] = a3
			t0 = 1
			mem32[stack + frame.params + TgaRleParams.bpp] = t0
			t0 = 0
			mem32[stack + frame.params + TgaRleParams._pad] = t0
			addr_stack @a0, frame.params
			invoke tga_decompress_bpp
		end
		ret
	end

tga_compress_bpp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_bpp @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ip: u64, op: u64, lit_start: u64, run_cnt: u64), align 16
			s_src = mem64[a0 + TgaRleParams.src]
			s_slen = mem64[a0 + TgaRleParams.src_len]
			s_dst = mem64[a0 + TgaRleParams.dst]
			s_dcap = mem64[a0 + TgaRleParams.dst_cap]
			s_bpp = mem32[a0 + TgaRleParams.bpp]

			if s_bpp <u 1 then
				goto .tga_c_err
			end
			if s_bpp >u 4 then
				goto .tga_c_err
			end
			if s_slen == 0 then
				r0 = 0
				r1 = 1
				goto .tga_c_done
			end
			if s_src == 0 then
				goto .tga_c_err
			end
			if s_dst == 0 then
				goto .tga_c_err
			end
			// Validate src_len is a multiple of bpp
			if s_bpp == 2 then
				t0 := s_slen
				t0 &= 1
				if t0 ~= 0 then
					goto .tga_c_err
				end
			elseif s_bpp == 4 then
				t0 := s_slen
				t0 &= 3
				if t0 ~= 0 then
					goto .tga_c_err
				end
			elseif s_bpp == 3 then
				// Exact mod-3 check for all u64: (x * inv3) <=u floor(UINT64_MAX / 3)
				t0 := s_slen
				movi @t1, 0xAAAAAAAAAAAAAAAB
				t0 *= t1
				movi @t1, 0x5555555555555555
				if t0 >u t1 then
					goto .tga_c_err
				end
			end

			t0 = 0
			mem64[stack + frame.ip] = t0
			mem64[stack + frame.op] = t0

			.tga_c_loop:
			a0 = mem64[stack + frame.ip]
			if a0 >=u s_slen then
				goto .tga_c_ok
			end

			// Count run of identical pixels starting at ip (max 128)
			a1 = 1
			a2 := a0
			a2 += s_bpp
			while a1 <u 128 do
				if a2 >=u s_slen then
					break
				end
				// Compare pixel at a0 and a2
				a3 = 0
				while a3 <u s_bpp do
					t0 := a0
					t0 += a3
					t0 = mem8[s_src + t0]
					t1 := a2
					t1 += a3
					t1 = mem8[s_src + t1]
					if t0 ~= t1 then
						break
					end
					a3 += 1
				end
				if a3 <u s_bpp then
					break
				end
				a1 += 1
				a2 += s_bpp
			end

			if a1 >=u 2 then
				// RLE packet: header = 0x80 | (run_cnt - 1), then 1 pixel (s_bpp bytes)
				mem64[stack + frame.run_cnt] = a1
				a2 = mem64[stack + frame.op]
				t0 := a2
				t0 += 1
				t0 += s_bpp
				if t0 >u s_dcap then
					goto .tga_c_err
				end
				t1 := a1
				t1 -= 1
				t1 |= 0x80
				mem8[s_dst + a2] = t1
				a2 += 1
				a3 = 0
				while a3 <u s_bpp do
					t0 := a0
					t0 += a3
					t0 = mem8[s_src + t0]
					mem8[s_dst + a2] = t0
					a2 += 1
					a3 += 1
				end
				mem64[stack + frame.op] = a2
				a1 = mem64[stack + frame.run_cnt]
				a1 *= s_bpp
				a0 += a1
				mem64[stack + frame.ip] = a0
			else
				// Raw packet: accumulate up to 128 pixels, stopping before a 2-pixel run
				mem64[stack + frame.lit_start] = a0
				a1 = 1
				a0 += s_bpp
				while a1 <u 128 do
					if a0 >=u s_slen then
						break
					end
					a2 := a0
					a2 += s_bpp
					if a2 <u s_slen then
						a3 = 0
						while a3 <u s_bpp do
							t0 := a0
							t0 += a3
							t0 = mem8[s_src + t0]
							t1 := a2
							t1 += a3
							t1 = mem8[s_src + t1]
							if t0 ~= t1 then
								break
							end
							a3 += 1
						end
						if a3 == s_bpp then
							// Found >= 2 identical pixels -> stop raw packet
							break
						end
					end
					a1 += 1
					a0 += s_bpp
				end
				mem64[stack + frame.ip] = a0

				// Emit raw packet: header = (raw_cnt - 1), then raw_cnt * s_bpp bytes
				a3 := a1
				a3 *= s_bpp
				a2 = mem64[stack + frame.op]
				t0 := a2
				t0 += 1
				t0 += a3
				if t0 >u s_dcap then
					goto .tga_c_err
				end
				t1 := a1
				t1 -= 1
				mem8[s_dst + a2] = t1
				a2 += 1
				a0 = mem64[stack + frame.lit_start]
				t0 = 0
				while t0 <u a3 do
					t1 = mem8[s_src + a0]
					mem8[s_dst + a2] = t1
					a0 += 1
					a2 += 1
					t0 += 1
				end
				mem64[stack + frame.op] = a2
			end
			goto .tga_c_loop

			.tga_c_ok:
			r0 = mem64[stack + frame.op]
			r1 = 1
			goto .tga_c_done

			.tga_c_err:
			r0 = 0
			r1 = 0

			.tga_c_done:
		end
		ret
	end

tga_decompress_bpp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_src @ abi.s0, s_slen @ abi.s1, s_dst @ abi.s2, s_dcap @ abi.s3, s_bpp @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64), align 16
			s_src = mem64[a0 + TgaRleParams.src]
			s_slen = mem64[a0 + TgaRleParams.src_len]
			s_dst = mem64[a0 + TgaRleParams.dst]
			s_dcap = mem64[a0 + TgaRleParams.dst_cap]
			s_bpp = mem32[a0 + TgaRleParams.bpp]

			if s_bpp <u 1 then
				goto .tga_d_err
			end
			if s_bpp >u 4 then
				goto .tga_d_err
			end
			if s_slen == 0 then
				r0 = 0
				r1 = 1
				goto .tga_d_done
			end
			if s_src == 0 then
				goto .tga_d_err
			end
			if s_dst == 0 then
				goto .tga_d_err
			end

			t0 = 0
			mem64[stack + frame.op] = t0
			a0 = 0

			while a0 <u s_slen do
				t0 = mem8[s_src + a0]
				a0 += 1
				a1 := t0
				a1 &= 0x7F
				a1 += 1
				t1 := t0
				t1 &= 0x80
				if t1 ~= 0 then
					// RLE packet: 1 pixel (s_bpp bytes) repeated a1 times
					t0 := a0
					t0 += s_bpp
					if t0 >u s_slen then
						goto .tga_d_err
					end
					t0 := a1
					t0 *= s_bpp
					a2 = mem64[stack + frame.op]
					t1 := a2
					t1 += t0
					if t1 >u s_dcap then
						goto .tga_d_err
					end
					// Repeat a1 times
					while a1 >u 0 do
						a3 = 0
						while a3 <u s_bpp do
							t0 := a0
							t0 += a3
							t1 = mem8[s_src + t0]
							mem8[s_dst + a2] = t1
							a2 += 1
							a3 += 1
						end
						a1 -= 1
					end
					mem64[stack + frame.op] = a2
					a0 += s_bpp
				else
					// Raw packet: a1 * s_bpp bytes
					a1 *= s_bpp
					t0 := a0
					t0 += a1
					if t0 >u s_slen then
						goto .tga_d_err
					end
					a2 = mem64[stack + frame.op]
					t1 := a2
					t1 += a1
					if t1 >u s_dcap then
						goto .tga_d_err
					end
					a3 = 0
					while a3 <u a1 do
						t1 = mem8[s_src + a0]
						mem8[s_dst + a2] = t1
						a0 += 1
						a2 += 1
						a3 += 1
					end
					mem64[stack + frame.op] = a2
				end
			end

			r0 = mem64[stack + frame.op]
			r1 = 1
			goto .tga_d_done

			.tga_d_err:
			r0 = 0
			r1 = 0

			.tga_d_done:
		end
		ret
	end
end
