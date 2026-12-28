// tools/defogger/decode/hw_events.asm — Portable EVT_MMIO, EVT_DMA, EVT_PCIE_TLP & KHD Register Decoder
// Targets: sysv_x64, aapcs64, darwin_a64. Zero OS dependencies, 0 bytes emitted on import.
// Regions: text, rodata

import "std/fmt.hydro" as fmt
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "defogger/api/event.asm" as ev
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup_portable.asm" as klook

struct OutBuf, layout=c
	buf: u64
	cap: u64
	len: u64
end
assert OutBuf.SIZE == 24

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract format_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

contract decode_event
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

contract _extract_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _ob_put_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ob_put_cstr
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _ob_put_byte
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _ob_put_hex
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ob_put_dec
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ob_put_bdf
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _ob_put_reg_flags
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ob_put_reg_fields
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// Public zero-byte aliases for sibling decoder modules (pcap_inspect, ring_inspect)
alias put_byte  = _ob_put_byte
alias put_bytes = _ob_put_bytes
alias put_cstr  = _ob_put_cstr
alias put_hex   = _ob_put_hex
alias put_dec   = _ob_put_dec

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _extract_bits(val=arg0, lsb=arg1, width=arg2) -> ret0=(val >> lsb) & ((1 << width) - 1)
_extract_bits:
	do
		let val @ abi.arg0, lsb @ abi.arg1, width @ abi.arg2
		let mask @ abi.t0, rv @ abi.ret0

		if width == 0 then
			rv = 0
			ret
		end
		if lsb >=u 64 then
			rv = 0
			ret
		end
		while lsb >u 0 do
			val >>= 1
			lsb -= 1
		end
		if width <u 64 then
			mask = 0
			while width >u 0 do
				mask <<= 1
				mask |= 1
				width -= 1
			end
			val &= mask
		end
		rv := val
		ret
	end

_ob_put_byte:
	do
		let ob @ abi.arg0, byte_val @ abi.arg1
		let cur_len @ abi.t0, cap @ abi.t1
		cur_len = mem64[ob + OutBuf.len]
		cap = mem64[ob + OutBuf.cap]
		if cur_len <u cap then
			cap = mem64[ob + OutBuf.buf]
			mem8[cap + cur_len] = byte_val:32
			cur_len += 1
			mem64[ob + OutBuf.len] = cur_len
		end
		ret
	end

_ob_put_bytes:
	do
		let ob @ abi.s0, src @ abi.s1, slen @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cur_len @ abi.t0, rem @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			ob := a0
			src := a1
			slen := a2
			if slen == 0 then
				goto .done
			end
			cur_len = mem64[ob + OutBuf.len]
			rem = mem64[ob + OutBuf.cap]
			if cur_len >=u rem then
				goto .done
			end
			rem -= cur_len
			if slen >u rem then
				slen := rem
			end
			a0 = mem64[ob + OutBuf.buf]
			a0 += cur_len
			a1 := src
			a2 := slen
			invoke mem.copy
			cur_len = mem64[ob + OutBuf.len]
			cur_len += slen
			mem64[ob + OutBuf.len] = cur_len
.done:
		end
		ret
	end

_ob_put_cstr:
	do
		let ob @ abi.s0, zstr @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			ob := a0
			zstr := a1
			if zstr == 0 then
				goto .done
			end
			a0 := zstr
			invoke str.len
			a2 := rv
			a0 := ob
			a1 := zstr
			invoke _ob_put_bytes
.done:
		end
		ret
	end

_ob_put_hex:
	do
		let ob @ abi.s0, val @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, locals(tmp: u8[24]), align 16
			ob := a0
			val := a1
			a0 := ob
			a1 = 48
			invoke _ob_put_byte
			a0 := ob
			a1 = 120
			invoke _ob_put_byte
			addr_stack @a0, frame.tmp
			a1 = 24
			a2 := val
			invoke fmt.u64_hex
			a2 := rv
			a0 := ob
			addr_stack @a1, frame.tmp
			invoke _ob_put_bytes
		end
		ret
	end

_ob_put_dec:
	do
		let ob @ abi.s0, val @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, locals(tmp: u8[24]), align 16
			ob := a0
			val := a1
			addr_stack @a0, frame.tmp
			a1 = 24
			a2 := val
			invoke fmt.u64_dec
			a2 := rv
			a0 := ob
			addr_stack @a1, frame.tmp
			invoke _ob_put_bytes
		end
		ret
	end

_ob_put_bdf:
	do
		let ob @ abi.s0, bdf @ abi.s1, tbl @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let nib @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			ob := a0
			bdf := a1
			addr.near @tbl, s_hex_digits
			// Bus (bits 15:8) as 2 hex digits
			nib = bdf
			nib >>= 12
			nib &= 15
			a0 := ob
			a1 = mem8[tbl + nib]
			invoke _ob_put_byte
			nib = bdf
			nib >>= 8
			nib &= 15
			a0 := ob
			a1 = mem8[tbl + nib]
			invoke _ob_put_byte
			a0 := ob
			a1 = 58                     // ':'
			invoke _ob_put_byte
			// Dev (bits 7:3) as 2 hex digits
			nib = bdf
			nib >>= 7
			nib &= 1
			a0 := ob
			a1 = mem8[tbl + nib]
			invoke _ob_put_byte
			nib = bdf
			nib >>= 3
			nib &= 15
			a0 := ob
			a1 = mem8[tbl + nib]
			invoke _ob_put_byte
			a0 := ob
			a1 = 46                     // '.'
			invoke _ob_put_byte
			// Func (bits 2:0) as 1 hex digit
			nib = bdf
			nib &= 7
			a0 := ob
			a1 = mem8[tbl + nib]
			invoke _ob_put_byte
		end
		ret
	end

_ob_put_reg_flags:
	do
		let ob @ abi.s0, fl @ abi.s1, need_sep @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			ob := a0
			fl := a1
			need_sep = 0

			t0 = fl
			t0 &= khd.REG_R
			if t0 ~= 0 then
				a0 := ob
				addr.near @a1, s_fl_r
				invoke _ob_put_cstr
				need_sep = 1
			end

			t0 = fl
			t0 &= khd.REG_W
			if t0 ~= 0 then
				if need_sep ~= 0 then
					a0 := ob
					a1 = 124                // '|'
					invoke _ob_put_byte
				end
				a0 := ob
				addr.near @a1, s_fl_w
				invoke _ob_put_cstr
				need_sep = 1
			end

			t0 = fl
			t0 &= khd.REG_RC
			if t0 ~= 0 then
				if need_sep ~= 0 then
					a0 := ob
					a1 = 124
					invoke _ob_put_byte
				end
				a0 := ob
				addr.near @a1, s_fl_rc
				invoke _ob_put_cstr
				need_sep = 1
			end

			t0 = fl
			t0 &= khd.REG_W1C
			if t0 ~= 0 then
				if need_sep ~= 0 then
					a0 := ob
					a1 = 124
					invoke _ob_put_byte
				end
				a0 := ob
				addr.near @a1, s_fl_w1c
				invoke _ob_put_cstr
				need_sep = 1
			end

			t0 = fl
			t0 &= khd.REG_READ_SAFE
			if t0 ~= 0 then
				if need_sep ~= 0 then
					a0 := ob
					a1 = 124
					invoke _ob_put_byte
				end
				a0 := ob
				addr.near @a1, s_fl_rsafe
				invoke _ob_put_cstr
			end
		end
		ret
	end

// _ob_put_reg_fields(ob=arg0, khd_base=arg1, reg_ptr=arg2, val=arg3)
_ob_put_reg_fields:
	do
		let ob @ abi.s0, kbase @ abi.s1, fld @ abi.s2, rem @ abi.s3, val @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			ob := a0
			kbase := a1
			val := a3
			rem:32 = mem32[a2 + khd.KhdReg.field_count]
			if rem == 0 then
				goto .done
			end
			t0:32 = mem32[a2 + khd.KhdReg.field_off]
			fld = kbase
			fld += t0

			a0 := ob
			addr.near @a1, s_lbrack
			invoke _ob_put_cstr

			while rem >u 0 do
				a0 := kbase
				a1:32 = mem32[fld + khd.KhdField.name_off]
				invoke klook.str_ptr
				if rv ~= 0 then
					a1 := rv
					a0 := ob
					invoke _ob_put_cstr
					a0 := ob
					a1 = 61                 // '='
					invoke _ob_put_byte
					a0 := val
					a1 = mem8[fld + khd.KhdField.lsb]
					a2 = mem8[fld + khd.KhdField.width]
					invoke _extract_bits
					a1 := rv
					t0 = mem16[fld + khd.KhdField.flags]
					t0 &= khd.FLD_HEX
					a0 := ob
					if t0 ~= 0 then
						invoke _ob_put_hex
					else
						invoke _ob_put_dec
					end
					if rem >u 1 then
						a0 := ob
						a1 = 32             // ' '
						invoke _ob_put_byte
					end
				end
				fld += khd.KhdField.SIZE
				rem -= 1
			end

			a0 := ob
			a1 = 93                         // ']'
			invoke _ob_put_byte
.done:
		end
		ret
	end

// format_reg(khd_base=arg0, reg_ptr=arg1, val=arg2, has_val=arg3, out_buf=arg4, out_cap=arg5) -> ret0=written
format_reg:
	do
		let kbase @ abi.s0, reg @ abi.s1, val @ abi.s2, has_val @ abi.s3, ob @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(obuf: OutBuf), align 16
			kbase := a0
			reg := a1
			val := a2
			has_val := a3
			addr_stack @ob, frame.obuf
			mem64[ob + OutBuf.buf] = a4
			mem64[ob + OutBuf.cap] = a5
			a0 = 0
			mem64[ob + OutBuf.len] = a0

			if reg == 0 then
				rv = 0
				goto .done
			end

			a0 := kbase
			a1:32 = mem32[reg + khd.KhdReg.name_off]
			invoke klook.str_ptr
			if rv ~= 0 then
				a1 := rv
				a0 := ob
				invoke _ob_put_cstr
			end

			a0 := ob
			addr.near @a1, s_off_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[reg + khd.KhdReg.offset]
			invoke _ob_put_hex

			a0 := ob
			addr.near @a1, s_comma_sp
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem16[reg + khd.KhdReg.width_bits]
			invoke _ob_put_dec
			a0 := ob
			addr.near @a1, s_bits_flags
			invoke _ob_put_cstr

			a0 := ob
			a1 = mem16[reg + khd.KhdReg.access_flags]
			invoke _ob_put_reg_flags

			a0 := ob
			a1 = 41                         // ')'
			invoke _ob_put_byte

			if has_val ~= 0 then
				a0 := ob
				addr.near @a1, s_eq_sp
				invoke _ob_put_cstr
				a0 := ob
				a1 := val
				invoke _ob_put_hex
				a0 := ob
				a1 := kbase
				a2 := reg
				a3 := val
				invoke _ob_put_reg_fields
			end

			a0 := ob
			a1 = 10                         // '\n'
			invoke _ob_put_byte

			rv = mem64[ob + OutBuf.len]
.done:
		end
		ret
	end

// decode_event(ev_ptr=arg0, khd_base=arg1, out_buf=arg2, out_cap=arg3) -> ret0=written
decode_event:
	do
		let evp @ abi.s0, kbase @ abi.s1, ob @ abi.s2
		let tmp0 @ abi.s3, tmp1 @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(obuf: OutBuf, sp_id: u64), align 16
			evp := a0
			kbase := a1
			addr_stack @ob, frame.obuf
			mem64[ob + OutBuf.buf] = a2
			mem64[ob + OutBuf.cap] = a3
			t0 = 0
			mem64[ob + OutBuf.len] = t0

			if evp == 0 then
				rv = 0
				goto .done
			end

			t0 = mem16[evp + ev.KtrEvent.kind]
			match t0
				when ev.EVT_MMIO goto .do_mmio
				when ev.EVT_DMA goto .do_dma
				when ev.EVT_PCIE_TLP goto .do_tlp
				else goto .do_other
			end

.do_mmio:
			a0 := ob
			addr.near @a1, s_mmio_pfx
			invoke _ob_put_cstr
			t0 = mem16[evp + ev.KtrEvent.evidence_flags]
			t0 &= ev.EVID_MEM_WRITE
			a0 := ob
			if t0 ~= 0 then
				a1 = 87                     // 'W'
			else
				a1 = 82                     // 'R'
			end
			invoke _ob_put_byte
			// Access width in low 32 bits of aux
			t0:32 = mem32[evp + ev.KtrEvent.aux]
			if t0 == 0 then
				t0 = 4
			end
			a0 := ob
			a1 := t0
			invoke _ob_put_dec

			// Space ID in high 32 bits of aux
			t0 = mem64[evp + ev.KtrEvent.aux]
			t0 >>= 32
			mem64[stack + frame.sp_id] = t0
			tmp0 = 0                        // found KhdReg*
			if kbase ~= 0 then
				if t0 ~= 0 then
					a0 := kbase
					a1 := t0
					invoke klook.find_space
					if rv ~= 0 then
						a1:32 = mem32[rv + khd.KhdSpace.name_off]
						a0 := kbase
						invoke klook.str_ptr
						if rv ~= 0 then
							tmp1 := rv
							a0 := ob
							addr.near @a1, s_lbrack
							invoke _ob_put_cstr
							a0 := ob
							a1 := tmp1
							invoke _ob_put_cstr
							a0 := ob
							a1 = 93         // ']'
							invoke _ob_put_byte
						end
					end
					a0 := kbase
					a1 = mem64[stack + frame.sp_id]
					a2 = mem64[evp + ev.KtrEvent.addr]
					movi @a3, khd.GEN_ALL
					invoke klook.find_reg
					tmp0 := rv
				end
			end

			a0 := ob
			a1 = 32
			invoke _ob_put_byte

			if tmp0 ~= 0 then
				a0 := kbase
				a1:32 = mem32[tmp0 + khd.KhdReg.name_off]
				invoke klook.str_ptr
				if rv ~= 0 then
					a1 := rv
					a0 := ob
					invoke _ob_put_cstr
				end
				a0 := ob
				a1 = 40                     // '('
				invoke _ob_put_byte
				a0 := ob
				a1 = mem64[evp + ev.KtrEvent.addr]
				invoke _ob_put_hex
				a0 := ob
				a1 = 41                     // ')'
				invoke _ob_put_byte
			else
				a0 := ob
				a1 = mem64[evp + ev.KtrEvent.addr]
				invoke _ob_put_hex
			end

			a0 := ob
			addr.near @a1, s_eq_sp
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.value]
			invoke _ob_put_hex

			if tmp0 ~= 0 then
				a0 := ob
				a1 := kbase
				a2 := tmp0
				a3 = mem64[evp + ev.KtrEvent.value]
				invoke _ob_put_reg_fields
			end

			a0 := ob
			a1 = 10
			invoke _ob_put_byte
			goto .ret_len

.do_dma:
			a0 := ob
			addr.near @a1, s_dma_pfx
			invoke _ob_put_cstr
			t0 = mem16[evp + ev.KtrEvent.evidence_flags]
			t0 &= ev.EVID_MEM_WRITE
			a0 := ob
			if t0 ~= 0 then
				addr.near @a1, s_dma_d2m
			else
				addr.near @a1, s_dma_m2d
			end
			invoke _ob_put_cstr

			a0 := ob
			addr.near @a1, s_bdf_eq
			invoke _ob_put_cstr
			a0 := ob
			a1:32 = mem32[evp + ev.KtrEvent.actor_id]
			a1 &= 0xffff
			invoke _ob_put_bdf

			a0 := ob
			addr.near @a1, s_iova_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.addr]
			invoke _ob_put_hex

			a0 := ob
			addr.near @a1, s_len_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.value]
			invoke _ob_put_dec

			a0 := ob
			addr.near @a1, s_aux_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.aux]
			invoke _ob_put_hex

			a0 := ob
			a1 = 10
			invoke _ob_put_byte
			goto .ret_len

.do_tlp:
			a0 := ob
			addr.near @a1, s_tlp_pfx
			invoke _ob_put_cstr

			// DW0 in ev.pc: fmt=[31:29], type=[28:24], len=[9:0]
			tmp0 = mem64[evp + ev.KtrEvent.pc]
			// Compute (fmt << 5) | type in t0 (bits [31:24])
			t0 = tmp0
			t0 >>= 24
			t0 &= 0xff

			a0 := ob
			match t0
				when 0x00 then
					addr.near @a1, s_tlp_mrd32
				when 0x20 then
					addr.near @a1, s_tlp_mrd64
				when 0x40 then
					addr.near @a1, s_tlp_mwr32
				when 0x60 then
					addr.near @a1, s_tlp_mwr64
				when 0x02 then
					addr.near @a1, s_tlp_iord
				when 0x42 then
					addr.near @a1, s_tlp_iowr
				when 0x04 then
					addr.near @a1, s_tlp_cfgrd0
				when 0x44 then
					addr.near @a1, s_tlp_cfgwr0
				when 0x05 then
					addr.near @a1, s_tlp_cfgrd1
				when 0x45 then
					addr.near @a1, s_tlp_cfgwr1
				when 0x0a then
					addr.near @a1, s_tlp_cpl
				when 0x4a then
					addr.near @a1, s_tlp_cpld
				else
					addr.near @a1, s_tlp_unk
			end
			invoke _ob_put_cstr

			// DW1 in ev.actor_id: req_bdf=[31:16], tag=[15:8], be=[7:0]
			tmp1:32 = mem32[evp + ev.KtrEvent.actor_id]
			a0 := ob
			addr.near @a1, s_req_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = tmp1
			a1 >>= 16
			a1 &= 0xffff
			invoke _ob_put_bdf

			a0 := ob
			addr.near @a1, s_tag_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = tmp1
			a1 >>= 8
			a1 &= 0xff
			invoke _ob_put_hex

			a0 := ob
			addr.near @a1, s_addr_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.addr]
			invoke _ob_put_hex

			a0 := ob
			addr.near @a1, s_len_eq
			invoke _ob_put_cstr
			t0 = tmp0
			t0 &= 0x3ff
			if t0 == 0 then
				t0 = 1024
			end
			tmp1 := t0
			a0 := ob
			a1 := tmp1
			invoke _ob_put_dec
			a0 := ob
			addr.near @a1, s_dw_open
			invoke _ob_put_cstr
			a0 := ob
			a1 = tmp1
			a1 <<= 2
			invoke _ob_put_dec
			a0 := ob
			addr.near @a1, s_bytes_close
			invoke _ob_put_cstr

			a0 := ob
			addr.near @a1, s_data_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.value]
			invoke _ob_put_hex

			a0 := ob
			a1 = 10
			invoke _ob_put_byte
			goto .ret_len

.do_other:
			a0 := ob
			addr.near @a1, s_evt_pfx
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem16[evp + ev.KtrEvent.kind]
			invoke _ob_put_dec
			a0 := ob
			addr.near @a1, s_addr_eq
			invoke _ob_put_cstr
			a0 := ob
			a1 = mem64[evp + ev.KtrEvent.addr]
			invoke _ob_put_hex
			a0 := ob
			a1 = 10
			invoke _ob_put_byte

.ret_len:
			rv = mem64[ob + OutBuf.len]
.done:
		end
		ret
	end

end

region rodata, align=8
s_hex_digits:  byte "0123456789abcdef", 0
s_fl_r:        byte "R", 0
s_fl_w:        byte "W", 0
s_fl_rc:       byte "RC", 0
s_fl_w1c:      byte "W1C", 0
s_fl_rsafe:    byte "READ_SAFE", 0
s_lbrack:      byte " [", 0
s_off_eq:      byte " (off=", 0
s_comma_sp:    byte ", ", 0
s_bits_flags:  byte "b, flags=", 0
s_eq_sp:       byte " = ", 0
s_mmio_pfx:    byte "MMIO ", 0
s_dma_pfx:     byte "DMA ", 0
s_dma_d2m:     byte "DEV->MEM", 0
s_dma_m2d:     byte "MEM->DEV", 0
s_bdf_eq:      byte " bdf=", 0
s_iova_eq:     byte " iova=", 0
s_len_eq:      byte " len=", 0
s_aux_eq:      byte " aux=", 0
s_tlp_pfx:     byte "PCIE_TLP ", 0
s_tlp_mrd32:   byte "MRd32", 0
s_tlp_mrd64:   byte "MRd64", 0
s_tlp_mwr32:   byte "MWr32", 0
s_tlp_mwr64:   byte "MWr64", 0
s_tlp_iord:    byte "IORd", 0
s_tlp_iowr:    byte "IOWr", 0
s_tlp_cfgrd0:  byte "CfgRd0", 0
s_tlp_cfgwr0:  byte "CfgWr0", 0
s_tlp_cfgrd1:  byte "CfgRd1", 0
s_tlp_cfgwr1:  byte "CfgWr1", 0
s_tlp_cpl:     byte "Cpl", 0
s_tlp_cpld:    byte "CplD", 0
s_tlp_unk:     byte "OTHER", 0
s_req_eq:      byte " req=", 0
s_tag_eq:      byte " tag=", 0
s_addr_eq:     byte " addr=", 0
s_dw_open:     byte "dw (", 0
s_bytes_close: byte "B)", 0
s_data_eq:     byte " data=", 0
s_evt_pfx:     byte "EVT kind=", 0
end
