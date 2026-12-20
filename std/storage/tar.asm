// std/storage/tar.asm — Layer 1: POSIX ustar / GNU Tar Archive Reader & Writer
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

BLOCK_SIZE        = 512
TYPE_FILE         = '0'
TYPE_HARDLINK     = '1'
TYPE_SYMLINK      = '2'
TYPE_DIR          = '5'
TYPE_PAX          = 'x'
TYPE_GNU_LONGNAME = 'L'

_HDR_NAME_OFF     = 0
_HDR_NAME_LEN     = 100
_HDR_MODE_OFF     = 100
_HDR_MODE_LEN     = 8
_HDR_UID_OFF      = 108
_HDR_UID_LEN      = 8
_HDR_GID_OFF      = 116
_HDR_GID_LEN      = 8
_HDR_SIZE_OFF     = 124
_HDR_SIZE_LEN     = 12
_HDR_MTIME_OFF    = 136
_HDR_MTIME_LEN    = 12
_HDR_CHKSUM_OFF   = 148
_HDR_CHKSUM_LEN   = 8
_HDR_TYPEFLAG_OFF = 156
_HDR_LINK_OFF     = 157
_HDR_LINK_LEN     = 100
_HDR_MAGIC_OFF    = 257
_HDR_VERSION_OFF  = 263
_HDR_PREFIX_OFF   = 345
_HDR_PREFIX_LEN   = 155

_OCTAL_MAX_7      = 0x1fffff
_OCTAL_MAX_11     = 0x1ffffffff

struct TarEntry, layout=c
	name_ptr:   ptr
	name_len:   u64
	prefix_ptr: ptr
	prefix_len: u64
	link_ptr:   ptr
	link_len:   u64
	data_ptr:   ptr
	data_len:   u64
	mode:       u32
	uid:        u32
	gid:        u32
	typeflag:   u8
	_pad:       u8[3]
	mtime:      i64
	next_off:   u64
end
assert TarEntry.SIZE == 96
assert TarEntry.name_ptr == 0
assert TarEntry.name_len == 8
assert TarEntry.prefix_ptr == 16
assert TarEntry.prefix_len == 24
assert TarEntry.link_ptr == 32
assert TarEntry.link_len == 40
assert TarEntry.data_ptr == 48
assert TarEntry.data_len == 56
assert TarEntry.mode == 64
assert TarEntry.uid == 68
assert TarEntry.gid == 72
assert TarEntry.typeflag == 76
assert TarEntry.mtime == 80
assert TarEntry.next_off == 88

// hydro: function is_zero_block(blk: *const u8): bool
contract is_zero_block
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function header_checksum(hdr: *const u8): (u32, i32)
contract header_checksum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function parse_octal(ptr: *const u8, len: usize): (u64, bool)
contract parse_octal
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function next_entry(archive: *const u8, archive_len: usize, off: usize, out: *TarEntry): i64
contract next_entry
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function write_header(hdr_out: *u8, entry: *const TarEntry): bool
contract write_header
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function write_eof(dst: *u8, dst_cap: usize): (usize, bool)
contract write_eof
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _strnlen
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _write_octal
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

is_zero_block:
	do
		let blk @ abi.arg0, idx @ abi.t0, acc @ abi.t1, val @ abi.arg1, out @ abi.ret0

		if blk == 0 then
			out = 0
			ret
		end
		idx = 0
		acc = 0
		while idx <u BLOCK_SIZE do
			val = mem64[blk + idx]
			acc |= val
			idx += 8
		end
		if acc == 0 then
			out = 1
		else
			out = 0
		end
		ret
	end

header_checksum:
	do
		let hdr @ abi.arg0, idx @ abi.arg1, b @ abi.arg2, tmp @ abi.arg3
		let usum @ abi.t0, ssum @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if hdr == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		usum = 0
		ssum = 0
		idx = 0
		while idx <u BLOCK_SIZE do
			if idx >=u _HDR_CHKSUM_OFF then
				if idx <u _HDR_CHKSUM_OFF + _HDR_CHKSUM_LEN then
					b = 0x20
					goto .accum
				end
			end
			b = mem8[hdr + idx]
			.accum:
			usum += b
			ssum += b
			if b >=u 128 then
				tmp = 256
				ssum -= tmp
			end
			idx += 1
		end
		usum:32 = usum:32
		r0 = usum
		r1 = ssum
		ret
	end

parse_octal:
	do
		let p @ abi.arg0, n @ abi.arg1, idx @ abi.arg2, b @ abi.arg3
		let acc @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if n == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		// Check GNU base-256 binary encoding (MSB of byte 0 is set)
		b = mem8[p]
		tmp = b
		tmp &= 0x80
		if tmp ~= 0 then
			tmp = b
			tmp &= 0x40
			if tmp == 0 then
				// Positive base-256
				acc = b
				acc &= 0x7f
				idx = 1
				while idx <u n do
					tmp = acc
					tmp >>= 56
					if tmp ~= 0 then
						r0 = 0
						r1 = 0
						ret
					end
					acc <<= 8
					b = mem8[p + idx]
					acc |= b
					idx += 1
				end
				r0 = acc
				r1 = 1
				ret
			else
				// Negative base-256 (two's complement sign-extended)
				acc = b
				tmp = 256
				acc -= tmp
				idx = 1
				while idx <u n do
					tmp = acc
					tmp >>= 55
					if tmp ~= 0x1ff then
						r0 = 0
						r1 = 0
						ret
					end
					acc <<= 8
					b = mem8[p + idx]
					acc |= b
					idx += 1
				end
				r0 = acc
				r1 = 1
				ret
			end
		end

		// Standard POSIX octal: skip leading spaces
		idx = 0
		while idx <u n do
			b = mem8[p + idx]
			if b ~= 0x20 then
				goto .parse_digits
			end
			idx += 1
		end
		// All spaces => value 0
		r0 = 0
		r1 = 1
		ret

		.parse_digits:
		acc = 0
		while idx <u n do
			b = mem8[p + idx]
			if b == 0 then
				goto .octal_ok
			end
			if b == 0x20 then
				goto .octal_ok
			end
			if b <u '0' then
				r0 = 0
				r1 = 0
				ret
			end
			if b >u '7' then
				r0 = 0
				r1 = 0
				ret
			end
			tmp = acc
			tmp >>= 61
			if tmp ~= 0 then
				r0 = 0
				r1 = 0
				ret
			end
			acc <<= 3
			b -= '0'
			acc |= b
			idx += 1
		end

		.octal_ok:
		r0 = acc
		r1 = 1
		ret
	end

_strnlen:
	do
		let p @ abi.arg0, maxn @ abi.arg1, idx @ abi.t0, b @ abi.t1, out @ abi.ret0

		idx = 0
		while idx <u maxn do
			b = mem8[p + idx]
			if b == 0 then
				out = idx
				ret
			end
			idx += 1
		end
		out = maxn
		ret
	end

_write_octal:
	do
		let dst @ abi.arg0, width @ abi.arg1, val @ abi.arg2
		let pos @ abi.t0, dig @ abi.t1, out @ abi.ret0

		if width == 0 then
			out = 0
			ret
		end
		pos = width
		pos -= 1
		dig = 0
		mem8[dst + pos] = dig
		while pos ~= 0 do
			pos -= 1
			dig = val
			dig &= 7
			dig += '0'
			mem8[dst + pos] = dig
			val >>= 3
		end
		out = 1
		ret
	end

next_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_chksum: u64), align 16
			let p_arch @ abi.s0, p_len @ abi.s1, p_off @ abi.s2, p_out @ abi.s3, p_hdr @ abi.s4

			if a0 == 0 then
				r0 = -1
				goto .done
			end
			if a3 == 0 then
				r0 = -1
				goto .done
			end
			if a2 >=u a1 then
				r0 = 0
				goto .done
			end

			p_arch = a0
			p_len = a1
			p_off = a2
			p_out = a3

			// Need at least one full 512-byte header block
			t0 = p_len
			t0 -= p_off
			if t0 <u BLOCK_SIZE then
				r0 = -1
				goto .done
			end

			p_hdr = p_arch
			p_hdr += p_off

			// Check for zero block (EOF marker)
			a0 = p_hdr
			invoke is_zero_block
			if r0 ~= 0 then
				r0 = 0
				goto .done
			end

			// Parse stored checksum at +148 (8 bytes); require at least one octal digit
			a0 = p_hdr
			a0 += _HDR_CHKSUM_OFF
			a1 = 0
			t1 = 0
			while a1 <u _HDR_CHKSUM_LEN do
				t0 = mem8[a0 + a1]
				if t0 >=u '0' then
					if t0 <=u '7' then
						t1 = 1
						break
					end
				end
				a1 += 1
			end
			if t1 == 0 then
				r0 = -1
				goto .done
			end
			a1 = _HDR_CHKSUM_LEN
			invoke parse_octal
			if r1 == 0 then
				r0 = -1
				goto .done
			end
			mem64[stack + frame.v_chksum] = r0

			// Compute unsigned & signed header checksums
			a0 = p_hdr
			invoke header_checksum
			t0 = mem64[stack + frame.v_chksum]
			if t0 ~= r0 then
				if t0 ~= r1 then
					r0 = -1
					goto .done
				end
			end

			// Parse mode (+100, 8)
			a0 = p_hdr
			a0 += _HDR_MODE_OFF
			a1 = _HDR_MODE_LEN
			invoke parse_octal
			if r1 == 0 then
				r0 = -1
				goto .done
			end
			movi @t0, 0xffffffff
			if r0 >u t0 then
				r0 = -1
				goto .done
			end
			mem32[p_out + TarEntry.mode] = r0

			// Parse uid (+108, 8)
			a0 = p_hdr
			a0 += _HDR_UID_OFF
			a1 = _HDR_UID_LEN
			invoke parse_octal
			if r1 == 0 then
				r0 = -1
				goto .done
			end
			movi @t0, 0xffffffff
			if r0 >u t0 then
				r0 = -1
				goto .done
			end
			mem32[p_out + TarEntry.uid] = r0

			// Parse gid (+116, 8)
			a0 = p_hdr
			a0 += _HDR_GID_OFF
			a1 = _HDR_GID_LEN
			invoke parse_octal
			if r1 == 0 then
				r0 = -1
				goto .done
			end
			movi @t0, 0xffffffff
			if r0 >u t0 then
				r0 = -1
				goto .done
			end
			mem32[p_out + TarEntry.gid] = r0

			// Parse size (+124, 12)
			a0 = p_hdr
			a0 += _HDR_SIZE_OFF
			a1 = _HDR_SIZE_LEN
			invoke parse_octal
			if r1 == 0 then
				r0 = -1
				goto .done
			end

			// Validate data_off + size <= archive_len without overflow
			t0 = p_off
			t0 += BLOCK_SIZE
			t1 = p_len
			t1 -= t0
			if r0 >u t1 then
				r0 = -1
				goto .done
			end

			// Compute aligned_size = align_up(size, 512) with overflow check
			movi @t1, 0xfffffffffffffe00
			if r0 >u t1 then
				r0 = -1
				goto .done
			end
			t1 = r0
			t1 += 511
			t1 &= -512

			// next_off = data_off + aligned_size with overflow check
			t1 += t0
			if t1 <u t0 then
				r0 = -1
				goto .done
			end
			mem64[p_out + TarEntry.next_off] = t1
			mem64[p_out + TarEntry.data_len] = r0
			t0 = p_hdr
			t0 += BLOCK_SIZE
			mem64[p_out + TarEntry.data_ptr] = t0

			// Parse mtime (+136, 12)
			a0 = p_hdr
			a0 += _HDR_MTIME_OFF
			a1 = _HDR_MTIME_LEN
			invoke parse_octal
			if r1 == 0 then
				r0 = -1
				goto .done
			end
			mem64[p_out + TarEntry.mtime] = r0

			// Typeflag (+156) and zero pad
			t0 = mem8[p_hdr + _HDR_TYPEFLAG_OFF]
			mem8[p_out + TarEntry.typeflag] = t0
			t0 = 0
			mem8[p_out + TarEntry._pad] = t0
			mem8[p_out + TarEntry._pad + 1] = t0
			mem8[p_out + TarEntry._pad + 2] = t0

			// Name (+0, 100)
			mem64[p_out + TarEntry.name_ptr] = p_hdr
			a0 = p_hdr
			a1 = _HDR_NAME_LEN
			invoke _strnlen
			mem64[p_out + TarEntry.name_len] = r0

			// Linkname (+157, 100)
			a0 = p_hdr
			a0 += _HDR_LINK_OFF
			mem64[p_out + TarEntry.link_ptr] = a0
			a1 = _HDR_LINK_LEN
			invoke _strnlen
			mem64[p_out + TarEntry.link_len] = r0

			// Prefix (+345, 155) — only populated when ustar magic is present
			t0 = mem8[p_hdr + _HDR_MAGIC_OFF]
			if t0 ~= 'u' then
				goto .no_prefix
			end
			t0 = mem8[p_hdr + _HDR_MAGIC_OFF + 1]
			if t0 ~= 's' then
				goto .no_prefix
			end
			t0 = mem8[p_hdr + _HDR_MAGIC_OFF + 2]
			if t0 ~= 't' then
				goto .no_prefix
			end
			t0 = mem8[p_hdr + _HDR_MAGIC_OFF + 3]
			if t0 ~= 'a' then
				goto .no_prefix
			end
			t0 = mem8[p_hdr + _HDR_MAGIC_OFF + 4]
			if t0 ~= 'r' then
				goto .no_prefix
			end
			t0 = mem8[p_hdr + _HDR_MAGIC_OFF + 5]
			if t0 ~= 0 then
				goto .no_prefix
			end
			a0 = p_hdr
			a0 += _HDR_PREFIX_OFF
			mem64[p_out + TarEntry.prefix_ptr] = a0
			a1 = _HDR_PREFIX_LEN
			invoke _strnlen
			mem64[p_out + TarEntry.prefix_len] = r0
			goto .entry_ok

			.no_prefix:
			t0 = 0
			mem64[p_out + TarEntry.prefix_ptr] = t0
			mem64[p_out + TarEntry.prefix_len] = t0

			.entry_ok:
			r0 = 1
			.done:
		end
		ret
	end

write_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let p_hdr @ abi.s0, p_ent @ abi.s1, idx @ abi.s2

			if a0 == 0 then
				r0 = 0
				goto .done
			end
			if a1 == 0 then
				r0 = 0
				goto .done
			end
			p_hdr = a0
			p_ent = a1

			// Validate string lengths & non-null pointers
			t0 = mem64[p_ent + TarEntry.name_len]
			if t0 >u _HDR_NAME_LEN then
				r0 = 0
				goto .done
			end
			if t0 ~= 0 then
				t1 = mem64[p_ent + TarEntry.name_ptr]
				if t1 == 0 then
					r0 = 0
					goto .done
				end
			end

			t0 = mem64[p_ent + TarEntry.prefix_len]
			if t0 >u _HDR_PREFIX_LEN then
				r0 = 0
				goto .done
			end
			if t0 ~= 0 then
				t1 = mem64[p_ent + TarEntry.prefix_ptr]
				if t1 == 0 then
					r0 = 0
					goto .done
				end
			end

			t0 = mem64[p_ent + TarEntry.link_len]
			if t0 >u _HDR_LINK_LEN then
				r0 = 0
				goto .done
			end
			if t0 ~= 0 then
				t1 = mem64[p_ent + TarEntry.link_ptr]
				if t1 == 0 then
					r0 = 0
					goto .done
				end
			end

			// Validate ustar octal numeric ranges
			movi @t1, _OCTAL_MAX_7
			t0 = mem32[p_ent + TarEntry.mode]
			if t0 >u t1 then
				r0 = 0
				goto .done
			end
			t0 = mem32[p_ent + TarEntry.uid]
			if t0 >u t1 then
				r0 = 0
				goto .done
			end
			t0 = mem32[p_ent + TarEntry.gid]
			if t0 >u t1 then
				r0 = 0
				goto .done
			end

			movi @t1, _OCTAL_MAX_11
			t0 = mem64[p_ent + TarEntry.data_len]
			if t0 >u t1 then
				r0 = 0
				goto .done
			end
			t0 = mem64[p_ent + TarEntry.mtime]
			if t0 <s 0 then
				r0 = 0
				goto .done
			end
			if t0 >u t1 then
				r0 = 0
				goto .done
			end

			// Zero 512-byte header block
			idx = 0
			t0 = 0
			while idx <u BLOCK_SIZE do
				mem64[p_hdr + idx] = t0
				idx += 8
			end

			// Copy name (+0)
			t0 = mem64[p_ent + TarEntry.name_len]
			t1 = mem64[p_ent + TarEntry.name_ptr]
			idx = 0
			while idx <u t0 do
				a0 = mem8[t1 + idx]
				mem8[p_hdr + idx] = a0
				idx += 1
			end

			// Write octal mode, uid, gid, size, mtime
			a0 = p_hdr
			a0 += _HDR_MODE_OFF
			a1 = _HDR_MODE_LEN
			a2 = mem32[p_ent + TarEntry.mode]
			invoke _write_octal

			a0 = p_hdr
			a0 += _HDR_UID_OFF
			a1 = _HDR_UID_LEN
			a2 = mem32[p_ent + TarEntry.uid]
			invoke _write_octal

			a0 = p_hdr
			a0 += _HDR_GID_OFF
			a1 = _HDR_GID_LEN
			a2 = mem32[p_ent + TarEntry.gid]
			invoke _write_octal

			a0 = p_hdr
			a0 += _HDR_SIZE_OFF
			a1 = _HDR_SIZE_LEN
			a2 = mem64[p_ent + TarEntry.data_len]
			invoke _write_octal

			a0 = p_hdr
			a0 += _HDR_MTIME_OFF
			a1 = _HDR_MTIME_LEN
			a2 = mem64[p_ent + TarEntry.mtime]
			invoke _write_octal

			// Typeflag (+156), default to TYPE_FILE if 0
			t0 = mem8[p_ent + TarEntry.typeflag]
			if t0 == 0 then
				t0 = TYPE_FILE
			end
			mem8[p_hdr + _HDR_TYPEFLAG_OFF] = t0

			// Copy linkname (+157)
			t0 = mem64[p_ent + TarEntry.link_len]
			t1 = mem64[p_ent + TarEntry.link_ptr]
			a1 = p_hdr
			a1 += _HDR_LINK_OFF
			idx = 0
			while idx <u t0 do
				a0 = mem8[t1 + idx]
				mem8[a1 + idx] = a0
				idx += 1
			end

			// POSIX ustar magic "ustar\0" (+257) and version "00" (+263)
			t0 = 'u'
			mem8[p_hdr + _HDR_MAGIC_OFF] = t0
			t0 = 's'
			mem8[p_hdr + _HDR_MAGIC_OFF + 1] = t0
			t0 = 't'
			mem8[p_hdr + _HDR_MAGIC_OFF + 2] = t0
			t0 = 'a'
			mem8[p_hdr + _HDR_MAGIC_OFF + 3] = t0
			t0 = 'r'
			mem8[p_hdr + _HDR_MAGIC_OFF + 4] = t0
			t0 = 0
			mem8[p_hdr + _HDR_MAGIC_OFF + 5] = t0
			t0 = '0'
			mem8[p_hdr + _HDR_VERSION_OFF] = t0
			mem8[p_hdr + _HDR_VERSION_OFF + 1] = t0

			// Copy prefix (+345)
			t0 = mem64[p_ent + TarEntry.prefix_len]
			t1 = mem64[p_ent + TarEntry.prefix_ptr]
			a1 = p_hdr
			a1 += _HDR_PREFIX_OFF
			idx = 0
			while idx <u t0 do
				a0 = mem8[t1 + idx]
				mem8[a1 + idx] = a0
				idx += 1
			end

			// Compute unsigned checksum and format as 6 octal digits + '\0' + ' '
			a0 = p_hdr
			invoke header_checksum
			a2 = r0
			a0 = p_hdr
			a0 += _HDR_CHKSUM_OFF
			a1 = 7
			invoke _write_octal
			t0 = 0x20
			mem8[p_hdr + _HDR_CHKSUM_OFF + 7] = t0

			r0 = 1
			.done:
		end
		ret
	end

write_eof:
	do
		let dst @ abi.arg0, cap @ abi.arg1, idx @ abi.t0, zero @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dst == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if cap <u 1024 then
			r0 = 0
			r1 = 0
			ret
		end
		idx = 0
		zero = 0
		while idx <u 1024 do
			mem64[dst + idx] = zero
			idx += 8
		end
		r0 = 1024
		r1 = 1
		ret
	end

end
