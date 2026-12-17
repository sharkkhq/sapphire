// std/hash/crc.asm — Layer 1: Parameterized CRC-8/16/32/64 Engine & Standard Presets
// Dependencies: none (genuinely freestanding, zero global mutable state)
// Regions: rodata, text

module_version 1, 0, 0

struct CrcSpec, layout=c
	poly: u64
	init: u64
	xor_out: u64
	width: u8
	ref_in: u8
	ref_out: u8
	_pad: u8[5]
end
assert CrcSpec.SIZE == 32

struct CrcState, layout=c
	spec: CrcSpec
	table: u64[256]
end
assert CrcState.SIZE == 2080

// Internal barrel-shift helpers (shift count in 0..63, zero variable-shift ISA ops)
contract _shl
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _shr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function init(st: *CrcState, spec: *const CrcSpec)
contract init
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.ret0, flags
	stack_max 64
	stack_net 0
end

// hydro: function update(st: *const CrcState, crc: u64, src: *const u8, len: usize): u64
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function finish(st: *const CrcState, crc: u64): u64
contract finish
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

// hydro: function hash(st: *const CrcState, src: *const u8, len: usize): u64
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function compute(spec: *const CrcSpec, src: *const u8, len: usize): u64
contract compute
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc8_smbus(src: *const u8, len: usize): u8
contract crc8_smbus
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc8_maxim(src: *const u8, len: usize): u8
contract crc8_maxim
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc16_ccitt(src: *const u8, len: usize): u16
contract crc16_ccitt
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc16_ibm(src: *const u8, len: usize): u16
contract crc16_ibm
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc16_modbus(src: *const u8, len: usize): u16
contract crc16_modbus
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc16_kermit(src: *const u8, len: usize): u16
contract crc16_kermit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc32_ieee(src: *const u8, len: usize): u32
contract crc32_ieee
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc32_bzip2(src: *const u8, len: usize): u32
contract crc32_bzip2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc32_mpeg2(src: *const u8, len: usize): u32
contract crc32_mpeg2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc32_posix(src: *const u8, len: usize): u32
contract crc32_posix
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc32c(src: *const u8, len: usize): u32
contract crc32c
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc64_ecma(src: *const u8, len: usize): u64
contract crc64_ecma
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc64_iso(src: *const u8, len: usize): u64
contract crc64_iso
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc64_xz(src: *const u8, len: usize): u64
contract crc64_xz
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function crc64_nvme(src: *const u8, len: usize): u64
contract crc64_nvme
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

region rodata, align=8
_spec_crc8_smbus:
	qword 0x07, 0x00, 0x00
	byte 8, 0, 0, 0, 0, 0, 0, 0

_spec_crc8_maxim:
	qword 0x31, 0x00, 0x00
	byte 8, 1, 1, 0, 0, 0, 0, 0

_spec_crc16_ccitt:
	qword 0x1021, 0x0000, 0x0000
	byte 16, 0, 0, 0, 0, 0, 0, 0

_spec_crc16_ibm:
	qword 0x8005, 0x0000, 0x0000
	byte 16, 1, 1, 0, 0, 0, 0, 0

_spec_crc16_modbus:
	qword 0x8005, 0xffff, 0x0000
	byte 16, 1, 1, 0, 0, 0, 0, 0

_spec_crc16_kermit:
	qword 0x1021, 0x0000, 0x0000
	byte 16, 1, 1, 0, 0, 0, 0, 0

_spec_crc32_ieee:
	qword 0x04c11db7, 0xffffffff, 0xffffffff
	byte 32, 1, 1, 0, 0, 0, 0, 0

_spec_crc32_bzip2:
	qword 0x04c11db7, 0xffffffff, 0xffffffff
	byte 32, 0, 0, 0, 0, 0, 0, 0

_spec_crc32_mpeg2:
	qword 0x04c11db7, 0xffffffff, 0x00000000
	byte 32, 0, 0, 0, 0, 0, 0, 0

_spec_crc32_posix:
	qword 0x04c11db7, 0x00000000, 0xffffffff
	byte 32, 0, 0, 0, 0, 0, 0, 0

_spec_crc32c:
	qword 0x1edc6f41, 0xffffffff, 0xffffffff
	byte 32, 1, 1, 0, 0, 0, 0, 0

_spec_crc64_ecma:
	qword 0x42f0e1eba9ea3693, 0x0000000000000000, 0x0000000000000000
	byte 64, 0, 0, 0, 0, 0, 0, 0

_spec_crc64_iso:
	qword 0x000000000000001b, 0xffffffffffffffff, 0xffffffffffffffff
	byte 64, 1, 1, 0, 0, 0, 0, 0

_spec_crc64_xz:
	qword 0x42f0e1eba9ea3693, 0xffffffffffffffff, 0xffffffffffffffff
	byte 64, 1, 1, 0, 0, 0, 0, 0

_spec_crc64_nvme:
	qword 0xad93d23594c93659, 0xffffffffffffffff, 0xffffffffffffffff
	byte 64, 1, 1, 0, 0, 0, 0, 0
end

region text, align=16
_shl:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let bit @ abi.t0, rv @ abi.ret0

		rv := val
		bit = sh
		bit &= 1
		if bit ~= 0 then
			rv <<= 1
		end
		bit = sh
		bit &= 2
		if bit ~= 0 then
			rv <<= 2
		end
		bit = sh
		bit &= 4
		if bit ~= 0 then
			rv <<= 4
		end
		bit = sh
		bit &= 8
		if bit ~= 0 then
			rv <<= 8
		end
		bit = sh
		bit &= 16
		if bit ~= 0 then
			rv <<= 16
		end
		bit = sh
		bit &= 32
		if bit ~= 0 then
			rv <<= 32
		end
		ret
	end

_shr:
	do
		let val @ abi.arg0, sh @ abi.arg1
		let bit @ abi.t0, rv @ abi.ret0

		rv := val
		bit = sh
		bit &= 1
		if bit ~= 0 then
			rv >>= 1
		end
		bit = sh
		bit &= 2
		if bit ~= 0 then
			rv >>= 2
		end
		bit = sh
		bit &= 4
		if bit ~= 0 then
			rv >>= 4
		end
		bit = sh
		bit &= 8
		if bit ~= 0 then
			rv >>= 8
		end
		bit = sh
		bit &= 16
		if bit ~= 0 then
			rv >>= 16
		end
		bit = sh
		bit &= 32
		if bit ~= 0 then
			rv >>= 32
		end
		ret
	end

init:
	frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr align 16
		do
			let in_st @ abi.arg0, in_spec @ abi.arg1
			let st @ abi.s0, poly @ abi.s1, tbl @ abi.s2, sh @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, idx @ abi.arg2, bit @ abi.arg3
			let cur @ abi.t0, tmp @ abi.t1
			let rv @ abi.ret0

			st = in_st
			// Copy 32-byte CrcSpec into st.spec
			cur = mem64[in_spec + 0]
			mem64[st + 0] = cur
			cur = mem64[in_spec + 8]
			mem64[st + 8] = cur
			cur = mem64[in_spec + 16]
			mem64[st + 16] = cur
			cur = mem64[in_spec + 24]
			mem64[st + 24] = cur

			poly = mem64[st + CrcSpec.poly]
			sh = mem8[st + CrcSpec.width]
			if sh == 0 then
				goto .init_done
			end
			if sh >u 64 then
				goto .init_done
			end
			bit = mem8[st + CrcSpec.ref_in]

			tbl = st
			tbl += CrcState.table

			if bit ~= 0 then
				// Reflected (LSB-first): reflect low `width` bits of poly
				cur = 0
				idx = sh
				while idx >u 0 do
					cur <<= 1
					tmp = poly
					tmp &= 1
					cur |= tmp
					poly >>= 1
					idx -= 1
				end
				poly = cur

				idx = 0
				while idx <u 256 do
					cur = idx
					bit = 8
					repeat
						tmp = cur
						tmp &= 1
						cur >>= 1
						if tmp ~= 0 then
							cur ~= poly
						end
						bit -= 1
					until bit == 0
					mem64[tbl + idx * 8] = cur
					idx += 1
				end
			else
				// Normal (MSB-first): store left-aligned at bit 63 (poly_top = poly << (64 - width))
				a0 = poly
				a1 = 64
				a1 -= sh
				invoke _shl
				poly = rv

				idx = 0
				while idx <u 256 do
					cur = idx
					cur <<= 56
					bit = 8
					repeat
						tmp = cur
						tmp >>= 63
						cur <<= 1
						if tmp ~= 0 then
							cur ~= poly
						end
						bit -= 1
					until bit == 0
					mem64[tbl + idx * 8] = cur
					idx += 1
				end
			end
			.init_done:
		end
	end
	ret

update:
	frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr align 16
		do
			let in_st @ abi.arg0, in_crc @ abi.arg1, in_src @ abi.arg2, in_len @ abi.arg3
			let tbl @ abi.s0, crc @ abi.s1, src @ abi.s2, len @ abi.s3, sh @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1
			let tmp @ abi.t0, idx @ abi.t1
			let rv @ abi.ret0

			crc = in_crc
			src = in_src
			len = in_len
			tbl = in_st
			tbl += CrcState.table

			sh = mem8[in_st + CrcSpec.width]
			if sh == 0 then
				rv = 0
				goto .upd_done
			end
			if sh >u 64 then
				rv = 0
				goto .upd_done
			end
			tmp = mem8[in_st + CrcSpec.ref_in]

			if tmp ~= 0 then
				while len >u 0 do
					idx = mem8[src]
					idx ~= crc
					idx &= 0xff
					crc >>= 8
					tmp = mem64[tbl + idx * 8]
					crc ~= tmp
					src += 1
					len -= 1
				end
			else
				// Left-align crc at bit 63: crc_top = crc << (64 - width)
				a1 = 64
				a1 -= sh
				sh = a1
				a0 = crc
				invoke _shl
				crc = rv

				while len >u 0 do
					idx = crc
					idx >>= 56
					tmp = mem8[src]
					idx ~= tmp
					crc <<= 8
					tmp = mem64[tbl + idx * 8]
					crc ~= tmp
					src += 1
					len -= 1
				end

				// Right-align back to width bits: crc = crc_top >> (64 - width)
				a0 = crc
				a1 = sh
				invoke _shr
				crc = rv
			end

			rv = crc
			.upd_done:
		end
	end
	ret

finish:
	frame save abi.s0, abi.s1, abi.s2, abi.lr align 16
		do
			let in_st @ abi.arg0, in_crc @ abi.arg1
			let st @ abi.s0, crc @ abi.s1, width @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, ref_in @ abi.arg2, ref_out @ abi.arg3
			let tmp @ abi.t0, res @ abi.t1
			let rv @ abi.ret0

			st = in_st
			crc = in_crc
			width = mem8[st + CrcSpec.width]
			if width == 0 then
				rv = 0
				goto .fin_done
			end
			if width >u 64 then
				rv = 0
				goto .fin_done
			end
			ref_in = mem8[st + CrcSpec.ref_in]
			ref_out = mem8[st + CrcSpec.ref_out]

			if ref_in ~= 0 then
				ref_in = 1
			end
			if ref_out ~= 0 then
				ref_out = 1
			end

			if ref_in ~= ref_out then
				res = 0
				tmp = width
				while tmp >u 0 do
					res <<= 1
					ref_in = crc
					ref_in &= 1
					res |= ref_in
					crc >>= 1
					tmp -= 1
				end
				crc = res
			end

			tmp = mem64[st + CrcSpec.xor_out]
			crc ~= tmp

			// Mask to width bits via (~0) >> (64 - width)
			a0 = 0
			a0 -= 1
			a1 = 64
			a1 -= width
			invoke _shr
			crc &= rv

			rv = crc
			.fin_done:
		end
	end
	ret

hash:
	frame save abi.s0, abi.s1, abi.s2, abi.lr align 16
		do
			let in_st @ abi.arg0, in_src @ abi.arg1, in_len @ abi.arg2
			let st @ abi.s0, src @ abi.s1, len @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let tmp @ abi.t0, res @ abi.t1
			let rv @ abi.ret0

			st = in_st
			src = in_src
			len = in_len

			res = mem64[st + CrcSpec.init]
			tmp = mem8[st + CrcSpec.width]
			if tmp == 0 then
				rv = 0
				goto .hash_done
			end
			if tmp >u 64 then
				rv = 0
				goto .hash_done
			end
			a3 = mem8[st + CrcSpec.ref_in]

			if a3 ~= 0 then
				a1 = 0
				while tmp >u 0 do
					a1 <<= 1
					a2 = res
					a2 &= 1
					a1 |= a2
					res >>= 1
					tmp -= 1
				end
			else
				// Mask init to width bits: init & ((~0) >> (64 - width))
				a0 = 0
				a0 -= 1
				a1 = 64
				a1 -= tmp
				invoke _shr
				a1 = mem64[st + CrcSpec.init]
				a1 &= rv
			end

			a0 = st
			a2 = src
			a3 = len
			invoke update

			a1 = rv
			a0 = st
			invoke finish
			.hash_done:
		end
	end
	ret

compute:
	frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr align 16
		do
			let in_spec @ abi.arg0, in_src @ abi.arg1, in_len @ abi.arg2
			let spec @ abi.s0, src @ abi.s1, len @ abi.s2, crc @ abi.s3, poly @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, r_in @ abi.arg2, r_out @ abi.arg3
			let tmp @ abi.t0, bit @ abi.t1
			let rv @ abi.ret0

			spec = in_spec
			src = in_src
			len = in_len

			poly = mem64[spec + CrcSpec.poly]
			crc = mem64[spec + CrcSpec.init]
			tmp = mem8[spec + CrcSpec.width]
			if tmp == 0 then
				rv = 0
				goto .comp_done
			end
			if tmp >u 64 then
				rv = 0
				goto .comp_done
			end
			bit = mem8[spec + CrcSpec.ref_in]

			if bit ~= 0 then
				// Reflect low `width` bits of poly
				r_in = 0
				r_out = tmp
				while r_out >u 0 do
					r_in <<= 1
					rv = poly
					rv &= 1
					r_in |= rv
					poly >>= 1
					r_out -= 1
				end
				poly = r_in

				// Reflect low `width` bits of init
				r_in = 0
				r_out = tmp
				while r_out >u 0 do
					r_in <<= 1
					rv = crc
					rv &= 1
					r_in |= rv
					crc >>= 1
					r_out -= 1
				end
				crc = r_in

				while len >u 0 do
					rv = mem8[src]
					crc ~= rv
					bit = 8
					repeat
						rv = crc
						rv &= 1
						crc >>= 1
						if rv ~= 0 then
							crc ~= poly
						end
						bit -= 1
					until bit == 0
					src += 1
					len -= 1
				end
			else
				// Normal (MSB-first): left-align poly and crc at bit 63
				a0 = poly
				a1 = 64
				a1 -= tmp
				invoke _shl
				poly = rv

				a0 = crc
				a1 = 64
				tmp = mem8[spec + CrcSpec.width]
				a1 -= tmp
				invoke _shl
				crc = rv

				while len >u 0 do
					rv = mem8[src]
					rv <<= 56
					crc ~= rv
					bit = 8
					repeat
						rv = crc
						rv >>= 63
						crc <<= 1
						if rv ~= 0 then
							crc ~= poly
						end
						bit -= 1
					until bit == 0
					src += 1
					len -= 1
				end

				// Right-align back to width bits
				a0 = crc
				a1 = 64
				tmp = mem8[spec + CrcSpec.width]
				a1 -= tmp
				invoke _shr
				crc = rv
			end

			// Finish: reflect if ref_in != ref_out, then xor_out & mask
			tmp = mem8[spec + CrcSpec.width]
			r_in = mem8[spec + CrcSpec.ref_in]
			r_out = mem8[spec + CrcSpec.ref_out]
			if r_in ~= 0 then
				r_in = 1
			end
			if r_out ~= 0 then
				r_out = 1
			end
			if r_in ~= r_out then
				bit = 0
				r_in = tmp
				while r_in >u 0 do
					bit <<= 1
					rv = crc
					rv &= 1
					bit |= rv
					crc >>= 1
					r_in -= 1
				end
				crc = bit
			end

			rv = mem64[spec + CrcSpec.xor_out]
			crc ~= rv

			a0 = 0
			a0 -= 1
			a1 = 64
			tmp = mem8[spec + CrcSpec.width]
			a1 -= tmp
			invoke _shr
			crc &= rv

			rv = crc
			.comp_done:
		end
	end
	ret

crc8_smbus:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc8_smbus
		tail_invoke compute
	end

crc8_maxim:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc8_maxim
		tail_invoke compute
	end

crc16_ccitt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc16_ccitt
		tail_invoke compute
	end

crc16_ibm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc16_ibm
		tail_invoke compute
	end

crc16_modbus:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc16_modbus
		tail_invoke compute
	end

crc16_kermit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc16_kermit
		tail_invoke compute
	end

crc32_ieee:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc32_ieee
		tail_invoke compute
	end

crc32_bzip2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc32_bzip2
		tail_invoke compute
	end

crc32_mpeg2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc32_mpeg2
		tail_invoke compute
	end

crc32_posix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc32_posix
		tail_invoke compute
	end

crc32c:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc32c
		tail_invoke compute
	end

crc64_ecma:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc64_ecma
		tail_invoke compute
	end

crc64_iso:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc64_iso
		tail_invoke compute
	end

crc64_xz:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc64_xz
		tail_invoke compute
	end

crc64_nvme:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		addr.near @a0, _spec_crc64_nvme
		tail_invoke compute
	end
end
