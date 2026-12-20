// std/storage/zip.asm — Layer 1: ZIP Archive Container Codec (Local Header / CD / EOCD)
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Composes cleanly with std/hash/crc32.asm and std/compress/deflate.asm.
// Regions: text

module_version 1, 0, 0

SIG_LOCAL      = 0x04034b50
SIG_CD         = 0x02014b50
SIG_EOCD       = 0x06054b50
METHOD_STORE   = 0
METHOD_DEFLATE = 8

LOCAL_HDR_SIZE = 30
CD_HDR_SIZE    = 46
EOCD_SIZE      = 22
MAX_EOCD_SCAN  = 65557

_ZIP_VER_20    = 20

struct ZipEocd, layout=c
	cd_off:        u32
	cd_size:       u32
	total_entries: u16
	disk_entries:  u16
	comment_len:   u16
	_pad:          u16
	eocd_off:      u64
end
assert ZipEocd.SIZE == 24
assert ZipEocd.cd_off == 0
assert ZipEocd.cd_size == 4
assert ZipEocd.total_entries == 8
assert ZipEocd.disk_entries == 10
assert ZipEocd.comment_len == 12
assert ZipEocd.eocd_off == 16

struct ZipEntry, layout=c
	name_ptr:      ptr
	name_len:      u64
	data_ptr:      ptr
	comp_size:     u64
	uncomp_size:   u64
	local_hdr_off: u64
	next_cd_off:   u64
	crc32:         u32
	method:        u16
	flags:         u16
	dos_time:      u16
	dos_date:      u16
	_pad:          u32
end
assert ZipEntry.SIZE == 72
assert ZipEntry.name_ptr == 0
assert ZipEntry.name_len == 8
assert ZipEntry.data_ptr == 16
assert ZipEntry.comp_size == 24
assert ZipEntry.uncomp_size == 32
assert ZipEntry.local_hdr_off == 40
assert ZipEntry.next_cd_off == 48
assert ZipEntry.crc32 == 56
assert ZipEntry.method == 60
assert ZipEntry.flags == 62
assert ZipEntry.dos_time == 64
assert ZipEntry.dos_date == 66

// hydro: function find_eocd(buf: *const u8, len: usize, out: *ZipEocd): bool
contract find_eocd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function next_cd_entry(buf: *const u8, len: usize, cd_off: usize, out: *ZipEntry): bool
contract next_cd_entry
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function write_local_header(dst: *u8, dst_cap: usize, entry: *const ZipEntry): (usize, bool)
contract write_local_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_cd_header(dst: *u8, dst_cap: usize, entry: *const ZipEntry): (usize, bool)
contract write_cd_header
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_eocd(dst: *u8, dst_cap: usize, eocd: *const ZipEocd): (usize, bool)
contract write_eocd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

find_eocd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let p_buf @ abi.s0, p_len @ abi.s1, p_out @ abi.s2, min_off @ abi.s3, p_cur @ abi.s4
			let pos @ abi.arg3

			if a0 == 0 then
				r0 = 0
				goto .done
			end
			if a2 == 0 then
				r0 = 0
				goto .done
			end
			if a1 <u EOCD_SIZE then
				r0 = 0
				goto .done
			end

			p_buf = a0
			p_len = a1
			p_out = a2

			movi @t0, MAX_EOCD_SCAN
			if p_len >u t0 then
				min_off = p_len
				min_off -= t0
			else
				min_off = 0
			end

			pos = p_len
			pos -= EOCD_SIZE
			.scan_loop:
			p_cur = p_buf
			p_cur += pos
			t0 = mem32[p_cur]
			movi @t1, SIG_EOCD
			if t0 == t1 then
				// Validate comment_len matches tail
				t0 = mem16[p_cur + 20]
				t1 = pos
				t1 += EOCD_SIZE
				t1 += t0
				if t1 == p_len then
					// Validate cd_off + cd_size <= eocd_off (u32 + u32 in u64, cannot overflow)
					a0 = mem32[p_cur + 16]
					a1 = mem32[p_cur + 12]
					t1 = a0
					t1 += a1
					if t1 <=u pos then
						// Reject multi-disk ZIP archives (disk_num == 0, cd_disk == 0, disk_entries == total_entries)
						t1 = mem16[p_cur + 4]
						if t1 == 0 then
							t1 = mem16[p_cur + 6]
							if t1 == 0 then
								t1 = mem16[p_cur + 8]
								a2 = mem16[p_cur + 10]
								if t1 == a2 then
									mem32[p_out + ZipEocd.cd_off] = a0
									mem32[p_out + ZipEocd.cd_size] = a1
									mem16[p_out + ZipEocd.total_entries] = a2
									mem16[p_out + ZipEocd.disk_entries] = t1
									mem16[p_out + ZipEocd.comment_len] = t0
									t1 = 0
									mem16[p_out + ZipEocd._pad] = t1
									mem64[p_out + ZipEocd.eocd_off] = pos
									r0 = 1
									goto .done
								end
							end
						end
					end
				end
			end
			if pos == min_off then
				r0 = 0
				goto .done
			end
			pos -= 1
			goto .scan_loop

			.done:
		end
		ret
	end

next_cd_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let p_buf @ abi.s0, p_len @ abi.s1, p_cd @ abi.s2, p_out @ abi.s3, p_lh @ abi.s4

			if a0 == 0 then
				r0 = 0
				goto .done
			end
			if a3 == 0 then
				r0 = 0
				goto .done
			end
			if a2 >u a1 then
				r0 = 0
				goto .done
			end
			t0 = a1
			t0 -= a2
			if t0 <u CD_HDR_SIZE then
				r0 = 0
				goto .done
			end

			p_buf = a0
			p_len = a1
			p_out = a3
			p_cd = p_buf
			p_cd += a2

			// Verify Central Directory header signature
			t0 = mem32[p_cd]
			movi @t1, SIG_CD
			if t0 ~= t1 then
				r0 = 0
				goto .done
			end

			// Compute total CD entry length and validate bounds
			t0 = mem16[p_cd + 28]
			t1 = mem16[p_cd + 30]
			a0 = mem16[p_cd + 32]
			t1 += CD_HDR_SIZE
			t1 += t0
			t1 += a0
			a1 = p_len
			a1 -= a2
			if t1 >u a1 then
				r0 = 0
				goto .done
			end
			a1 = a2
			a1 += t1
			mem64[p_out + ZipEntry.next_cd_off] = a1
			mem64[p_out + ZipEntry.name_len] = t0
			t1 = p_cd
			t1 += CD_HDR_SIZE
			mem64[p_out + ZipEntry.name_ptr] = t1

			// Validate Local File Header at local_hdr_off
			a0 = mem32[p_cd + 42]
			if a0 >u p_len then
				r0 = 0
				goto .done
			end
			t0 = p_len
			t0 -= a0
			if t0 <u LOCAL_HDR_SIZE then
				r0 = 0
				goto .done
			end
			p_lh = p_buf
			p_lh += a0
			t0 = mem32[p_lh]
			movi @t1, SIG_LOCAL
			if t0 ~= t1 then
				r0 = 0
				goto .done
			end

			// Compute data_off = local_hdr_off + 30 + lh_name_len + lh_extra_len
			t0 = mem16[p_lh + 26]
			t1 = mem16[p_lh + 28]
			t0 += LOCAL_HDR_SIZE
			t0 += t1
			t1 = p_len
			t1 -= a0
			if t0 >u t1 then
				r0 = 0
				goto .done
			end
			t0 += a0

			// Validate data_off + comp_size <= len
			t1 = mem32[p_cd + 20]
			a1 = p_len
			a1 -= t0
			if t1 >u a1 then
				r0 = 0
				goto .done
			end

			// Populate remaining ZipEntry fields
			mem64[p_out + ZipEntry.local_hdr_off] = a0
			a1 = p_buf
			a1 += t0
			mem64[p_out + ZipEntry.data_ptr] = a1
			mem64[p_out + ZipEntry.comp_size] = t1
			t0 = mem32[p_cd + 24]
			mem64[p_out + ZipEntry.uncomp_size] = t0
			t0 = mem32[p_cd + 16]
			mem32[p_out + ZipEntry.crc32] = t0
			t0 = mem16[p_cd + 10]
			mem16[p_out + ZipEntry.method] = t0
			t0 = mem16[p_cd + 8]
			mem16[p_out + ZipEntry.flags] = t0
			t0 = mem16[p_cd + 12]
			mem16[p_out + ZipEntry.dos_time] = t0
			t0 = mem16[p_cd + 14]
			mem16[p_out + ZipEntry.dos_date] = t0
			t0 = 0
			mem32[p_out + ZipEntry._pad] = t0

			r0 = 1
			.done:
		end
		ret
	end

write_local_header:
	do
		let dst @ abi.arg0, cap @ abi.arg1, ent @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dst == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if ent == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		t0 = mem64[ent + ZipEntry.name_len]
		movi @t1, 0xffff
		if t0 >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		if t0 ~= 0 then
			t1 = mem64[ent + ZipEntry.name_ptr]
			if t1 == 0 then
				r0 = 0
				r1 = 0
				ret
			end
		end

		movi @t1, 0xffffffff
		idx = mem64[ent + ZipEntry.comp_size]
		if idx >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		idx = mem64[ent + ZipEntry.uncomp_size]
		if idx >u t1 then
			r0 = 0
			r1 = 0
			ret
		end

		t1 = t0
		t1 += LOCAL_HDR_SIZE
		if cap <u t1 then
			r0 = 0
			r1 = 0
			ret
		end

		// Write 30-byte Local File Header
		movi @idx, SIG_LOCAL
		mem32[dst] = idx
		idx = _ZIP_VER_20
		mem16[dst + 4] = idx
		idx = mem16[ent + ZipEntry.flags]
		mem16[dst + 6] = idx
		idx = mem16[ent + ZipEntry.method]
		mem16[dst + 8] = idx
		idx = mem16[ent + ZipEntry.dos_time]
		mem16[dst + 10] = idx
		idx = mem16[ent + ZipEntry.dos_date]
		mem16[dst + 12] = idx
		idx = mem32[ent + ZipEntry.crc32]
		mem32[dst + 14] = idx
		idx = mem64[ent + ZipEntry.comp_size]
		mem32[dst + 18] = idx
		idx = mem64[ent + ZipEntry.uncomp_size]
		mem32[dst + 22] = idx
		mem16[dst + 26] = t0
		idx = 0
		mem16[dst + 28] = idx

		// Copy filename bytes
		cap = mem64[ent + ZipEntry.name_ptr]
		dst += LOCAL_HDR_SIZE
		idx = 0
		while idx <u t0 do
			ent = mem8[cap + idx]
			mem8[dst + idx] = ent
			idx += 1
		end

		r0 = t1
		r1 = 1
		ret
	end

write_cd_header:
	do
		let dst @ abi.arg0, cap @ abi.arg1, ent @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dst == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if ent == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		t0 = mem64[ent + ZipEntry.name_len]
		movi @t1, 0xffff
		if t0 >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		if t0 ~= 0 then
			t1 = mem64[ent + ZipEntry.name_ptr]
			if t1 == 0 then
				r0 = 0
				r1 = 0
				ret
			end
		end

		movi @t1, 0xffffffff
		idx = mem64[ent + ZipEntry.comp_size]
		if idx >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		idx = mem64[ent + ZipEntry.uncomp_size]
		if idx >u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		idx = mem64[ent + ZipEntry.local_hdr_off]
		if idx >u t1 then
			r0 = 0
			r1 = 0
			ret
		end

		t1 = t0
		t1 += CD_HDR_SIZE
		if cap <u t1 then
			r0 = 0
			r1 = 0
			ret
		end

		// Write 46-byte Central Directory Header
		movi @idx, SIG_CD
		mem32[dst] = idx
		idx = _ZIP_VER_20
		mem16[dst + 4] = idx
		mem16[dst + 6] = idx
		idx = mem16[ent + ZipEntry.flags]
		mem16[dst + 8] = idx
		idx = mem16[ent + ZipEntry.method]
		mem16[dst + 10] = idx
		idx = mem16[ent + ZipEntry.dos_time]
		mem16[dst + 12] = idx
		idx = mem16[ent + ZipEntry.dos_date]
		mem16[dst + 14] = idx
		idx = mem32[ent + ZipEntry.crc32]
		mem32[dst + 16] = idx
		idx = mem64[ent + ZipEntry.comp_size]
		mem32[dst + 20] = idx
		idx = mem64[ent + ZipEntry.uncomp_size]
		mem32[dst + 24] = idx
		mem16[dst + 28] = t0
		idx = 0
		mem16[dst + 30] = idx
		mem16[dst + 32] = idx
		mem16[dst + 34] = idx
		mem16[dst + 36] = idx
		mem32[dst + 38] = idx
		idx = mem64[ent + ZipEntry.local_hdr_off]
		mem32[dst + 42] = idx

		// Copy filename bytes
		cap = mem64[ent + ZipEntry.name_ptr]
		dst += CD_HDR_SIZE
		idx = 0
		while idx <u t0 do
			ent = mem8[cap + idx]
			mem8[dst + idx] = ent
			idx += 1
		end

		r0 = t1
		r1 = 1
		ret
	end

write_eocd:
	do
		let dst @ abi.arg0, cap @ abi.arg1, eocd @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dst == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if eocd == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if cap <u EOCD_SIZE then
			r0 = 0
			r1 = 0
			ret
		end

		t0 = mem16[eocd + ZipEocd.disk_entries]
		t1 = mem16[eocd + ZipEocd.total_entries]
		if t0 ~= t1 then
			r0 = 0
			r1 = 0
			ret
		end

		movi @t0, SIG_EOCD
		mem32[dst] = t0
		t0 = 0
		mem16[dst + 4] = t0
		mem16[dst + 6] = t0
		mem16[dst + 8] = t1
		mem16[dst + 10] = t1
		t1 = mem32[eocd + ZipEocd.cd_size]
		mem32[dst + 12] = t1
		t1 = mem32[eocd + ZipEocd.cd_off]
		mem32[dst + 16] = t1
		mem16[dst + 20] = t0

		r0 = EOCD_SIZE
		r1 = 1
		ret
	end

end
