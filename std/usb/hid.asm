// std/usb/hid.asm — Layer 1: USB HID 1.11 Report Descriptor Parser, Boot Structs & Evdev Map
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Note: Per-(report_id, kind) bit_offset starts at 0 for each report's payload (excluding
// the leading report_id byte when report_id != 0, matching Linux hid-core convention).
// Regions: rodata, text

module_version 1, 0, 0

// Field Kinds (Main Item Types)
KIND_INPUT = 0
KIND_OUTPUT = 1
KIND_FEATURE = 2

// Main Item Data Flags (USB HID 1.11 Section 6.2.2.5)
FLAG_CONSTANT = 0x001
FLAG_VARIABLE = 0x002
FLAG_RELATIVE = 0x004
FLAG_WRAP = 0x008
FLAG_NONLINEAR = 0x010
FLAG_NO_PREFERRED = 0x020
FLAG_NULL_STATE = 0x040
FLAG_VOLATILE = 0x080
FLAG_BUFFERED_BYTES = 0x100

// Common HID Usage Pages
PAGE_GENERIC_DESKTOP = 0x01
PAGE_KEYBOARD = 0x07
PAGE_LED = 0x08
PAGE_BUTTON = 0x09
PAGE_CONSUMER = 0x0C
PAGE_DIGITIZER = 0x0D

// Boot Protocol Wire Reports
struct BootKeyboardReport
	modifiers: u8
	reserved: u8
	keys: u8[6]
end
assert BootKeyboardReport.SIZE == 8

struct BootMouseReport
	buttons: u8
	dx: i8
	dy: i8
	wheel: i8
end
assert BootMouseReport.SIZE == 4

// Parsed HID Report Field
struct HidField, layout=c
	report_id: u8
	kind: u8
	_pad: u16
	flags: u32
	usage_page: u16
	_pad2: u16
	usage_min: u32
	usage_max: u32
	bit_offset: u32
	bit_size: u32
	report_count: u32
	logical_min: i32
	logical_max: i32
	physical_min: i32
	physical_max: i32
end
assert HidField.SIZE == 48

// Internal Global State Snapshot (40 bytes)
struct _GlobalState, layout=c
	usage_page: u32
	logical_min: i32
	logical_max: i32
	physical_min: i32
	physical_max: i32
	report_size: u32
	report_id: u32
	report_count: u32
	_pad0: u32
	_pad1: u32
end
assert _GlobalState.SIZE == 40

// Internal Per-(ReportID, Kind) Bit-Offset Entry (8 bytes)
struct _OffsetEntry, layout=c
	key: u32
	bit_off: u32
end
assert _OffsetEntry.SIZE == 8

_MAX_PUSH_DEPTH = 8
_MAX_OFFSET_KEYS = 32

// hydro: function parse_report_desc(desc: *const u8, len: usize, out_fields: *HidField, max_fields: usize, out_count: *usize): bool
contract parse_report_desc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// hydro: function extract_field_u64(report: *const u8, report_len: usize, bit_off: u32, bit_size: u32): u64
contract extract_field_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function extract_field_i64(report: *const u8, report_len: usize, bit_off: u32, bit_size: u32): i64
contract extract_field_i64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function usage_to_evdev(hid_usage: u8): u16
contract usage_to_evdev
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region rodata, align=8

// USB HID Usage Page 0x07 (0x00..0xE7) -> Linux input-event-codes.h KEY_* table (232 * u16)
_evdev_table:
	// 0x00..0x07: Reserved(0..3), A(30), B(48), C(46), D(32)
	word 0, 0, 0, 0, 30, 48, 46, 32
	// 0x08..0x0F: E(18), F(33), G(34), H(35), I(23), J(36), K(37), L(38)
	word 18, 33, 34, 35, 23, 36, 37, 38
	// 0x10..0x17: M(50), N(49), O(24), P(25), Q(16), R(19), S(31), T(20)
	word 50, 49, 24, 25, 16, 19, 31, 20
	// 0x18..0x1F: U(22), V(47), W(17), X(45), Y(21), Z(44), 1(2), 2(3)
	word 22, 47, 17, 45, 21, 44, 2, 3
	// 0x20..0x27: 3(4), 4(5), 5(6), 6(7), 7(8), 8(9), 9(10), 0(11)
	word 4, 5, 6, 7, 8, 9, 10, 11
	// 0x28..0x2F: Enter(28), Esc(1), Bksp(14), Tab(15), Space(57), -(12), =(13), [(26)
	word 28, 1, 14, 15, 57, 12, 13, 26
	// 0x30..0x37: ](27), \(43), #(43), ;(39), '(40), `(41), ,(51), .(52)
	word 27, 43, 43, 39, 40, 41, 51, 52
	// 0x38..0x3F: /(53), Caps(58), F1(59), F2(60), F3(61), F4(62), F5(63), F6(64)
	word 53, 58, 59, 60, 61, 62, 63, 64
	// 0x40..0x47: F7(65), F8(66), F9(67), F10(68), F11(87), F12(88), SysRq(99), Scroll(70)
	word 65, 66, 67, 68, 87, 88, 99, 70
	// 0x48..0x4F: Pause(119), Ins(110), Home(102), PgUp(104), Del(111), End(107), PgDn(109), Right(106)
	word 119, 110, 102, 104, 111, 107, 109, 106
	// 0x50..0x57: Left(105), Down(108), Up(103), NumLock(69), KP/(98), KP*(55), KP-(74), KP+(78)
	word 105, 108, 103, 69, 98, 55, 74, 78
	// 0x58..0x5F: KPEnter(96), KP1(79), KP2(80), KP3(81), KP4(75), KP5(76), KP6(77), KP7(71)
	word 96, 79, 80, 81, 75, 76, 77, 71
	// 0x60..0x67: KP8(72), KP9(73), KP0(82), KP.(83), 102nd(86), Compose(127), Power(116), KP=(117)
	word 72, 73, 82, 83, 86, 127, 116, 117
	// 0x68..0xDF: Unmapped / extended keys (120 entries = 15 rows of 8)
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	word 0, 0, 0, 0, 0, 0, 0, 0
	// 0xE0..0xE7: LCtrl(29), LShift(42), LAlt(56), LMeta(125), RCtrl(97), RShift(54), RAlt(100), RMeta(126)
	word 29, 42, 56, 125, 97, 54, 100, 126

end

region text, align=16

usage_to_evdev:
	do
		let code @ abi.arg0, tbl @ abi.arg1, val @ abi.arg2
		let res @ abi.ret0
		code &= 0xFF
		if code >u 0xE7 then
			res = 0
			ret
		end
		addr.near @tbl, _evdev_table
		val = mem16[tbl + code * 2]
		res := val
		ret
	end

extract_field_u64:
	do
		let report @ abi.arg0, report_len @ abi.arg1, bit_off @ abi.arg2, bit_size @ abi.arg3
		let acc @ abi.arg4, idx @ abi.arg5
		let cur @ abi.t0, bval @ abi.t1
		let rep_s @ abi.s0, off_s @ abi.s1, sz_s @ abi.s2
		let res @ abi.ret0
		bit_off <<= 32
		bit_off >>= 32
		bit_size <<= 32
		bit_size >>= 32
		if report == 0 then
			res = 0
			ret
		end
		if bit_size == 0 then
			res = 0
			ret
		end
		if bit_size >u 64 then
			res = 0
			ret
		end
		cur = bit_off
		cur += bit_size
		cur -= 1
		cur >>= 3
		if cur >=u report_len then
			res = 0
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, align 16
			rep_s := report
			off_s := bit_off
			sz_s := bit_size
			acc = 0
			idx = 0
			while idx <u sz_s do
				cur = off_s
				cur += idx
				bit_size = cur
				bit_size &= 7
				cur >>= 3
				bval = mem8[rep_s + cur]
				if_arch x86
					shr @bval, cl
				elseif_arch aarch64
					lsr @bval, @bval, @bit_size
				end
				bval &= 1
				bit_size := idx
				if_arch x86
					shl @bval, cl
				elseif_arch aarch64
					lsl @bval, @bval, @bit_size
				end
				acc |= bval
				idx += 1
			end
			res := acc
		end
		ret
	end

extract_field_i64:
	do
		let report @ abi.arg0, report_len @ abi.arg1, bit_off @ abi.arg2, bit_size @ abi.arg3
		let sz_s @ abi.s0
		let val @ abi.ret0
		bit_size <<= 32
		bit_size >>= 32
		if bit_size == 0 then
			val = 0
			ret
		end
		if bit_size >u 64 then
			val = 0
			ret
		end
		frame save abi.lr, abi.s0, align 16
			sz_s := bit_size
			invoke extract_field_u64
			if sz_s <u 64 then
				bit_size = 64
				bit_size -= sz_s
				if_arch x86
					shl @val, cl
					sar @val, cl
				elseif_arch aarch64
					lsl @val, @val, @bit_size
					asr @val, @val, @bit_size
				end
			end
		end
		ret
	end

parse_report_desc:
	do
		let desc_p @ abi.arg0, desc_len @ abi.arg1, out_fields @ abi.arg2, max_fields @ abi.arg3
		let out_count @ abi.arg4
		let pos @ abi.s0, dptr @ abi.s1, dlen @ abi.s2, fcount @ abi.s3, ptr_tmp @ abi.s4
		let prefix @ abi.arg5, tag @ abi.t0, itype @ abi.t1
		let uval @ abi.arg0, sval @ abi.arg1, data_len @ abi.arg2, tmp @ abi.arg3
		let res @ abi.ret0
		if desc_p == 0 then
			if desc_len ~= 0 then
				res = 0
				ret
			end
		end
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(gcur: u8[40], gstack: u8[320], offs: u8[256], sv_out: u64, sv_max: u64, sv_cnt: u64, gdepth: u64, off_cnt: u64, l_umin: u64, l_umax: u64, l_has_rng: u64, l_ucnt: u64, l_ufirst: u64, l_ulast: u64), align 16
			dptr := desc_p
			dlen := desc_len
			mem64[stack + frame.sv_out] = out_fields
			mem64[stack + frame.sv_max] = max_fields
			mem64[stack + frame.sv_cnt] = out_count
			// Zero global state (40 bytes)
			addr_stack @ptr_tmp, frame.gcur
			tmp = 0
			mem64[ptr_tmp + 0] = tmp
			mem64[ptr_tmp + 8] = tmp
			mem64[ptr_tmp + 16] = tmp
			mem64[ptr_tmp + 24] = tmp
			mem64[ptr_tmp + 32] = tmp
			mem64[stack + frame.gdepth] = tmp
			mem64[stack + frame.off_cnt] = tmp
			mem64[stack + frame.l_umin] = tmp
			mem64[stack + frame.l_umax] = tmp
			mem64[stack + frame.l_has_rng] = tmp
			mem64[stack + frame.l_ucnt] = tmp
			mem64[stack + frame.l_ufirst] = tmp
			mem64[stack + frame.l_ulast] = tmp
			pos = 0
			fcount = 0
			while pos <u dlen do
				prefix = mem8[dptr + pos]
				if prefix == 0xFE then
					// Long item: 0xFE, bDataSize, bLongItemTag, data[bDataSize]
					tmp = dlen
					tmp -= pos
					if tmp <u 3 then
						res = 0
						goto .done
					end
					uval = dptr
					uval += pos
					data_len = mem8[uval + 1]
					data_len += 3
					if data_len >u tmp then
						res = 0
						goto .done
					end
					pos += data_len
					continue
				end
				// Short item: size code in bits 0..1 (3 -> 4 bytes)
				data_len = prefix
				data_len &= 3
				if data_len == 3 then
					data_len = 4
				end
				tmp = dlen
				tmp -= pos
				tmp -= 1
				if data_len >u tmp then
					res = 0
					goto .done
				end
				pos += 1
				// Read little-endian unsigned & sign-extended data value
				uval = 0
				sval = 0
				match data_len
					when 1 then
						uval = mem8[dptr + pos]
						sval = sext8(uval)
					when 2 then
						uval = mem16[dptr + pos]
						sval = sext16(uval)
					when 4 then
						uval:32 = mem32[dptr + pos]
						sval = sext32(uval)
				end
				pos += data_len
				itype = prefix
				itype >>= 2
				itype &= 3
				tag = prefix
				tag >>= 4
				tag &= 0x0F
				match itype
					when 0 then
						// Main items
						if tag == 8 then
							data_len = KIND_INPUT
							goto .emit_field
						elseif tag == 9 then
							data_len = KIND_OUTPUT
							goto .emit_field
						elseif tag == 11 then
							data_len = KIND_FEATURE
							goto .emit_field
						end
						// Collection (10), EndCollection (12), or other Main: reset locals
						goto .reset_local
						.emit_field:
						// data_len = kind, uval = flags
						// Lookup or insert per-(report_id, kind) bit offset
						addr_stack @ptr_tmp, frame.gcur
						tmp:32 = mem32[ptr_tmp + _GlobalState.report_id]
						tmp <<= 2
						tmp |= data_len
						// Scan offs[0..off_cnt]
						addr_stack @sval, frame.offs
						prefix = mem64[stack + frame.off_cnt]
						itype = 0
						while itype <u prefix do
							tag:32 = mem32[sval + _OffsetEntry.key]
							if tag == tmp then
								goto .found_off
							end
							sval += _OffsetEntry.SIZE
							itype += 1
						end
						// Not found: append if space available
						if prefix >=u _MAX_OFFSET_KEYS then
							res = 0
							goto .done
						end
						mem32[sval + _OffsetEntry.key] = tmp
						tag = 0
						mem32[sval + _OffsetEntry.bit_off] = tag
						prefix += 1
						mem64[stack + frame.off_cnt] = prefix
						.found_off:
						// sval points to _OffsetEntry; tag = cur bit_off
						tag:32 = mem32[sval + _OffsetEntry.bit_off]
						// Emit HidField if out_fields != 0 && fcount < max_fields
						prefix = mem64[stack + frame.sv_out]
						tmp = mem64[stack + frame.sv_max]
						if prefix ~= 0 then
							if fcount <u tmp then
								// Compute dst = out_fields + fcount * 48 (48 = 32 + 16)
								tmp = fcount
								tmp <<= 5
								prefix += tmp
								tmp = fcount
								tmp <<= 4
								prefix += tmp
								// report_id, kind, _pad, flags
								tmp:32 = mem32[ptr_tmp + _GlobalState.report_id]
								mem8[prefix + HidField.report_id] = tmp
								mem8[prefix + HidField.kind] = data_len
								tmp = 0
								mem16[prefix + HidField._pad] = tmp
								mem32[prefix + HidField.flags] = uval
								// usage_page, _pad2
								tmp:32 = mem32[ptr_tmp + _GlobalState.usage_page]
								mem16[prefix + HidField.usage_page] = tmp
								tmp = 0
								mem16[prefix + HidField._pad2] = tmp
								// usage_min, usage_max
								tmp = mem64[stack + frame.l_has_rng]
								if tmp ~= 0 then
									tmp = mem64[stack + frame.l_umin]
									mem32[prefix + HidField.usage_min] = tmp
									tmp = mem64[stack + frame.l_umax]
									mem32[prefix + HidField.usage_max] = tmp
								else
									tmp = mem64[stack + frame.l_ufirst]
									mem32[prefix + HidField.usage_min] = tmp
									tmp = mem64[stack + frame.l_ulast]
									mem32[prefix + HidField.usage_max] = tmp
								end
								// bit_offset, bit_size, report_count
								mem32[prefix + HidField.bit_offset] = tag
								tmp:32 = mem32[ptr_tmp + _GlobalState.report_size]
								mem32[prefix + HidField.bit_size] = tmp
								tmp:32 = mem32[ptr_tmp + _GlobalState.report_count]
								mem32[prefix + HidField.report_count] = tmp
								// logical_min/max, physical_min/max
								tmp:32 = mem32[ptr_tmp + _GlobalState.logical_min]
								mem32[prefix + HidField.logical_min] = tmp
								tmp:32 = mem32[ptr_tmp + _GlobalState.logical_max]
								mem32[prefix + HidField.logical_max] = tmp
								tmp:32 = mem32[ptr_tmp + _GlobalState.physical_min]
								mem32[prefix + HidField.physical_min] = tmp
								tmp:32 = mem32[ptr_tmp + _GlobalState.physical_max]
								mem32[prefix + HidField.physical_max] = tmp
								fcount += 1
							end
						end
						// Advance bit_off += report_size * report_count
						tmp:32 = mem32[ptr_tmp + _GlobalState.report_size]
						prefix:32 = mem32[ptr_tmp + _GlobalState.report_count]
						tmp *= prefix
						tag += tmp
						mem32[sval + _OffsetEntry.bit_off] = tag
						.reset_local:
						tmp = 0
						mem64[stack + frame.l_umin] = tmp
						mem64[stack + frame.l_umax] = tmp
						mem64[stack + frame.l_has_rng] = tmp
						mem64[stack + frame.l_ucnt] = tmp
						mem64[stack + frame.l_ufirst] = tmp
						mem64[stack + frame.l_ulast] = tmp
					when 1 then
						// Global items
						addr_stack @ptr_tmp, frame.gcur
						match tag
							when 0 then
								mem32[ptr_tmp + _GlobalState.usage_page] = uval
							when 1 then
								mem32[ptr_tmp + _GlobalState.logical_min] = sval
							when 2 then
								mem32[ptr_tmp + _GlobalState.logical_max] = sval
							when 3 then
								mem32[ptr_tmp + _GlobalState.physical_min] = sval
							when 4 then
								mem32[ptr_tmp + _GlobalState.physical_max] = sval
							when 7 then
								mem32[ptr_tmp + _GlobalState.report_size] = uval
							when 8 then
								mem32[ptr_tmp + _GlobalState.report_id] = uval
							when 9 then
								mem32[ptr_tmp + _GlobalState.report_count] = uval
							when 10 then
								// Push global state (depth 8)
								tmp = mem64[stack + frame.gdepth]
								if tmp >=u _MAX_PUSH_DEPTH then
									res = 0
									goto .done
								end
								addr_stack @sval, frame.gstack
								// offset = tmp * 40 = tmp * 32 + tmp * 8
								uval = tmp
								uval <<= 5
								sval += uval
								uval = tmp
								uval <<= 3
								sval += uval
								uval = mem64[ptr_tmp + 0]
								mem64[sval + 0] = uval
								uval = mem64[ptr_tmp + 8]
								mem64[sval + 8] = uval
								uval = mem64[ptr_tmp + 16]
								mem64[sval + 16] = uval
								uval = mem64[ptr_tmp + 24]
								mem64[sval + 24] = uval
								uval = mem64[ptr_tmp + 32]
								mem64[sval + 32] = uval
								tmp += 1
								mem64[stack + frame.gdepth] = tmp
							when 11 then
								// Pop global state
								tmp = mem64[stack + frame.gdepth]
								if tmp == 0 then
									res = 0
									goto .done
								end
								tmp -= 1
								mem64[stack + frame.gdepth] = tmp
								addr_stack @sval, frame.gstack
								uval = tmp
								uval <<= 5
								sval += uval
								uval = tmp
								uval <<= 3
								sval += uval
								uval = mem64[sval + 0]
								mem64[ptr_tmp + 0] = uval
								uval = mem64[sval + 8]
								mem64[ptr_tmp + 8] = uval
								uval = mem64[sval + 16]
								mem64[ptr_tmp + 16] = uval
								uval = mem64[sval + 24]
								mem64[ptr_tmp + 24] = uval
								uval = mem64[sval + 32]
								mem64[ptr_tmp + 32] = uval
						end
					when 2 then
						// Local items
						match tag
							when 0 then
								tmp = mem64[stack + frame.l_ucnt]
								if tmp == 0 then
									mem64[stack + frame.l_ufirst] = uval
								end
								mem64[stack + frame.l_ulast] = uval
								tmp += 1
								mem64[stack + frame.l_ucnt] = tmp
							when 1 then
								mem64[stack + frame.l_umin] = uval
								tmp = 1
								mem64[stack + frame.l_has_rng] = tmp
							when 2 then
								mem64[stack + frame.l_umax] = uval
								tmp = 1
								mem64[stack + frame.l_has_rng] = tmp
						end
				end
			end
			// Reject unbalanced Push/Pop
			tmp = mem64[stack + frame.gdepth]
			if tmp ~= 0 then
				res = 0
				goto .done
			end
			tmp = mem64[stack + frame.sv_cnt]
			if tmp ~= 0 then
				mem64[tmp] = fcount
			end
			res = 1
			.done:
		end
		ret
	end

end
