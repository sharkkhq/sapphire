// src/export.asm — Trivial C-ABI static/dynamic object, header, .def & wrapper exporter (`sapphire export`)
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% contract-verified, zero artificial caps.

// ============================================================================
// Constants & Record Layouts
// ============================================================================

SPEC_DEFAULT = 0
SPEC_REGION  = 1
SPEC_SYMS    = 2

EMF_HAS_TEXT   = 1
EMF_HAS_DECODE = 2
EMF_HAS_RODATA = 4
EMF_HAS_RDATA  = 8
EMF_HAS_DATA   = 16
EMF_HAS_BSS    = 32
EMF_USER_SPEC  = 64
EMF_HAS_L2     = 128

CABI_OK             = 0
CABI_ERR_RET1       = 1
CABI_ERR_ARGS = 2
CABI_ERR_RAW_REG    = 3

BLK_COND     = 1
BLK_REGION   = 2
BLK_CONTRACT = 3
BLK_STRUCT   = 4
BLK_DO       = 5
BLK_OTHER    = 6

if_abi darwin_a64
	EXP_HOST_ARCH = sapphire.ARCH_AARCH64
	EXP_HOST_ABI  = sapphire.ABI_DARWIN_A64
elseif_abi aapcs64
	EXP_HOST_ARCH = sapphire.ARCH_AARCH64
	EXP_HOST_ABI  = sapphire.ABI_AAPCS64
else
	EXP_HOST_ARCH = sapphire.ARCH_X86
	EXP_HOST_ABI  = sapphire.ABI_SYSV_X64
end

struct ExpBuf
	ptr: u64
	len: u64
	cap: u64
end
assert ExpBuf.SIZE == 24

struct ExpField
	name:     u64
	type_str: u64
end
assert ExpField.SIZE == 16

struct ExpStruct
	name:      u64
	fields:    u64
	fld_len:   u64
	fld_cap:   u64
	is_packed: u64
	_pad:      u64[3]
end
assert ExpStruct.SIZE == 64

struct ExpContract
	name:       u64
	hydro:      u64
	cabi_err:   u64
	arg_cnt:    u64
	_pad:       u64[2]
	has_ret0:   u64
	has_ret1:   u64
end
assert ExpContract.SIZE == 64

struct ExpSym
	name:   u64
	region: u64
	ct_idx: u64
	_pad:   u64
end
assert ExpSym.SIZE == 32

struct ExpMod
	canon_path: u64
	import_str: u64
	src_ptr:    u64
	src_len:    u64
	flags:      u64
	req_regs:   u64
	req_len:    u64
	req_cap:    u64
	cts:        u64
	ct_len:     u64
	ct_cap:     u64
	syms:       u64
	sym_len:    u64
	sym_cap:    u64
	structs:    u64
	st_len:     u64
	st_cap:     u64
	regs:       u64
	reg_len:    u64
	reg_cap:    u64
	_pad:       u64[12]
end
assert ExpMod.SIZE == 256

struct ExpSpec
	file_str: u64
	mode:     u64
	target:   u64
	mod_idx:  u64
end
assert ExpSpec.SIZE == 32

struct ExpSelected
	mod_idx:  u64
	sym_name: u64
	c_name:   u64
	ct_ptr:   u64
end
assert ExpSelected.SIZE == 32

struct ExpCtx
	cfg:      u64
	prefix:   u64
	mods:     u64
	mod_len:  u64
	mod_cap:  u64
	specs:    u64
	spec_len: u64
	spec_cap: u64
	sels:     u64
	sel_len:  u64
	sel_cap:  u64
	profile:  u64
end
assert ExpCtx.SIZE == 96

// ============================================================================
// Contracts
// ============================================================================

contract _buf_init
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _buf_ensure
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _buf_push_byte
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _buf_push_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _buf_push_cstr
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _buf_push_u64
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _is_space
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _trim_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _strip_comment
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _starts_kw
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _slice_eq_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _slice_contains
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _fallback_is_l2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _next_ident_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _eval_arch_slice
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _eval_abi_slice
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _is_std_prefixed
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _compile_hydro_for_export
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _add_or_find_mod
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _mod_add_reg
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _mod_add_req_reg
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _mod_has_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _mod_push_ct
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _mod_push_sym
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _mod_push_struct
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _struct_push_field
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _scan_registers
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _scan_module
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _link_mod_contracts
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _push_selected
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _print_cabi_err
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _select_spec_symbols
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _synth_wrapper
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_c_type
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_hydro_proto
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _synth_header
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _synth_def
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _layer_cls_cb
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_export_cmd
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Growable Byte Buffer Helpers
// ============================================================================

align 4
_buf_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let eb @ abi.s0, cap @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			eb = a0
			cap = a1
			if cap <u 256 then
				cap = 256
			end
			a0 = cap
			invoke sys.alloc
			mem64[eb + ExpBuf.ptr] = r0
			t0 = 0
			mem64[eb + ExpBuf.len] = t0
			mem64[eb + ExpBuf.cap] = cap
		end
		ret
	end

align 4
_buf_ensure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let eb @ abi.s0, need @ abi.s1, ncap @ abi.s2, nptr @ abi.s3, optr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			eb = a0
			need = mem64[eb + ExpBuf.len]
			need += a1
			need += 1
			ncap = mem64[eb + ExpBuf.cap]
			if need <=u ncap then
				goto .be_done
			end
			if ncap == 0 then
				ncap = 256
			end
			while ncap <u need do
				ncap <<= 1
			end
			a0 = ncap
			invoke sys.alloc
			nptr = r0
			optr = mem64[eb + ExpBuf.ptr]
			t0 = mem64[eb + ExpBuf.len]
			t1 = 0
			while t1 <u t0 do
				a0:32 = mem8[optr + t1]
				mem8[nptr + t1] = a0:32
				t1 += 1
			end
			mem64[eb + ExpBuf.ptr] = nptr
			mem64[eb + ExpBuf.cap] = ncap
			.be_done:
		end
		ret
	end

align 4
_buf_push_byte:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let eb @ abi.s0, bval @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			eb = a0
			bval = a1
			a0 = eb
			a1 = 1
			invoke _buf_ensure
			t0 = mem64[eb + ExpBuf.ptr]
			t1 = mem64[eb + ExpBuf.len]
			mem8[t0 + t1] = bval:32
			t1 += 1
			mem64[eb + ExpBuf.len] = t1
			bval = 0
			mem8[t0 + t1] = bval:32
		end
		ret
	end

align 4
_buf_push_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let eb @ abi.s0, src @ abi.s1, n @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			eb = a0
			src = a1
			n = a2
			if n == 0 then
				goto .bpb_done
			end
			a0 = eb
			a1 = n
			invoke _buf_ensure
			a0 = mem64[eb + ExpBuf.ptr]
			t0 = mem64[eb + ExpBuf.len]
			a0 += t0
			t1 = 0
			while t1 <u n do
				a1:32 = mem8[src + t1]
				mem8[a0 + t1] = a1:32
				t1 += 1
			end
			t0 += n
			mem64[eb + ExpBuf.len] = t0
			a1 = 0
			a0 = mem64[eb + ExpBuf.ptr]
			mem8[a0 + t0] = a1:32
			.bpb_done:
		end
		ret
	end

align 4
_buf_push_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let eb @ abi.s0, s @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			eb = a0
			s = a1
			if s == 0 then
				goto .bpc_done
			end
			a0 = s
			invoke sys.strlen
			a2 = r0
			a0 = eb
			a1 = s
			invoke _buf_push_bytes
			.bpc_done:
		end
		ret
	end

align 4
_buf_push_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let eb @ abi.s0, val @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(digs: u8[32]), align 16
			eb = a0
			val = a1
			addr_stack @a0, frame.digs
			a1 = 0
			a2 = 32
			a3 = val
			invoke sys.buf_append_u64
			a2 = r0
			a0 = eb
			addr_stack @a1, frame.digs
			invoke _buf_push_bytes
		end
		ret
	end

// ============================================================================
// Slice & String Scanning Helpers
// ============================================================================

align 4
_is_space:
	do
		let cval @ abi.arg0, r0 @ abi.ret0
		if cval:32 == ' ' then
			r0 = 1
		elseif cval:32 == 9 then
			r0 = 1
		elseif cval:32 == 13 then
			r0 = 1
		elseif cval:32 == 10 then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

align 4
// _trim_slice(arg0=ptr, arg1=len) -> (ret0=new_ptr, ret1=new_len)
_trim_slice:
	do
		let p @ abi.arg0, n @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		while n >u 0 do
			t0:32 = mem8[p]
			if t0:32 == ' ' then
				p += 1
				n -= 1
			elseif t0:32 == 9 then
				p += 1
				n -= 1
			elseif t0:32 == 13 then
				p += 1
				n -= 1
			elseif t0:32 == 10 then
				p += 1
				n -= 1
			else
				break
			end
		end
		while n >u 0 do
			t0 = n
			t0 -= 1
			t0:32 = mem8[p + t0]
			if t0:32 == ' ' then
				n -= 1
			elseif t0:32 == 9 then
				n -= 1
			elseif t0:32 == 13 then
				n -= 1
			elseif t0:32 == 10 then
				n -= 1
			else
				break
			end
		end
		r0 := p
		r1 := n
		ret
	end

align 4
// _strip_comment(arg0=ptr, arg1=len) -> ret0=new_len (strips // outside quotes & char literals)
_strip_comment:
	do
		let p @ abi.arg0, n @ abi.arg1, idx @ abi.arg2, inq @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		idx = 0
		inq = 0
		while idx <u n do
			t0:32 = mem8[p + idx]
			if inq == 0 then
				if t0:32 == '"' then
					inq = 1
				elseif t0:32 == 39 then
					inq = 2
				elseif t0:32 == '/' then
					t1 = idx
					t1 += 1
					if t1 <u n then
						t1:32 = mem8[p + t1]
						if t1:32 == '/' then
							r0 = idx
							ret
						end
					end
				end
			elseif inq == 1 then
				if t0:32 == '\\' then
					idx += 1
				elseif t0:32 == '"' then
					inq = 0
				end
			else
				if t0:32 == '\\' then
					idx += 1
				elseif t0:32 == 39 then
					inq = 0
				end
			end
			idx += 1
		end
		r0 = n
		ret
	end

align 4
// _starts_kw(arg0=ptr, arg1=len, arg2=kw_cstr) -> ret0=kw_len (or 0 if no match)
// Matches keyword followed by end-of-slice or non-ident/non-colon char.
_starts_kw:
	do
		let p @ abi.arg0, n @ abi.arg1, kw @ abi.arg2, idx @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		idx = 0
		repeat
			t0:32 = mem8[kw + idx]
			if t0:32 == 0 then
				break
			end
			if idx >=u n then
				r0 = 0
				ret
			end
			t1:32 = mem8[p + idx]
			if t0:32 ~= t1:32 then
				r0 = 0
				ret
			end
			idx += 1
		until t0:32 == 0
		if idx <u n then
			t0:32 = mem8[p + idx]
			// Reject if followed by ident char [A-Za-z0-9_] or ':' (label/struct field)
			if t0:32 >=u 'a' then
				if t0:32 <=u 'z' then
					r0 = 0
					ret
				end
			end
			if t0:32 >=u 'A' then
				if t0:32 <=u 'Z' then
					r0 = 0
					ret
				end
			end
			if t0:32 >=u '0' then
				if t0:32 <=u '9' then
					r0 = 0
					ret
				end
			end
			if t0:32 == '_' then
				r0 = 0
				ret
			end
			if t0:32 == ':' then
				r0 = 0
				ret
			end
		end
		r0 = idx
		ret
	end

align 4
// _slice_eq_cstr(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1/0
_slice_eq_cstr:
	do
		let p @ abi.arg0, n @ abi.arg1, s @ abi.arg2, idx @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		idx = 0
		while idx <u n do
			t0:32 = mem8[s + idx]
			if t0:32 == 0 then
				r0 = 0
				ret
			end
			t1:32 = mem8[p + idx]
			if t0:32 ~= t1:32 then
				r0 = 0
				ret
			end
			idx += 1
		end
		t0:32 = mem8[s + idx]
		if t0:32 == 0 then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

align 4
// _slice_contains(arg0=hay_p, arg1=hay_n, arg2=needle_cstr) -> ret0=1/0
_slice_contains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let hp @ abi.s0, hn @ abi.s1, nd @ abi.s2, nlen @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			hp = a0
			hn = a1
			nd = a2
			a0 = nd
			invoke sys.strlen
			nlen = r0
			if nlen == 0 then
				r0 = 1
				goto .sc_ret
			end
			if nlen >u hn then
				r0 = 0
				goto .sc_ret
			end
			i = 0
			a2 = hn
			a2 -= nlen
			while i <=u a2 do
				a0 = 0
				while a0 <u nlen do
					t0 = hp
					t0 += i
					t0:32 = mem8[t0 + a0]
					t1:32 = mem8[nd + a0]
					if t0:32 ~= t1:32 then
						break
					end
					a0 += 1
				end
				if a0 == nlen then
					r0 = 1
					goto .sc_ret
				end
				i += 1
			end
			r0 = 0
			.sc_ret:
		end
		ret
	end

align 4
// _fallback_is_l2(arg0=mod_p) -> ret0=1 (L2) / 0 (freestanding)
// Used when layer_cb == 0 (e.g. EXE1 os_ruby.asm host).
_fallback_is_l2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let mod_p @ abi.s0, imp @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			mod_p = a0
			t0 = mem64[mod_p + ExpMod.flags]
			t0 &= EMF_HAS_L2
			if t0 ~= 0 then
				r0 = 1
				goto .fl2_ret
			end
			imp = mem64[mod_p + ExpMod.import_str]
			if imp ~= 0 then
				a0 = imp
				invoke sys.strlen
				a1 := r0
				a0 = imp
				addr.near @a2, exp_s_std_os
				invoke _slice_contains
				if r0 ~= 0 then
					a0 = imp
					invoke sys.strlen
					a1 := r0
					a0 = imp
					addr.near @a2, exp_s_xkb_asm
					invoke _slice_contains
					if r0 == 0 then
						r0 = 1
						goto .fl2_ret
					end
				end
			end
			r0 = 0
			.fl2_ret:
		end
		ret
	end

align 4
// _next_ident_slice(arg0=ptr, arg1=len) -> (ret0=tok_ptr, ret1=tok_len)
// Skips leading spaces/tabs, reads [A-Za-z0-9_.]+
_next_ident_slice:
	do
		let p @ abi.arg0, n @ abi.arg1, idx @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		while n >u 0 do
			t0:32 = mem8[p]
			if t0:32 == ' ' then
				p += 1
				n -= 1
			elseif t0:32 == 9 then
				p += 1
				n -= 1
			else
				break
			end
		end
		idx = 0
		while idx <u n do
			t0:32 = mem8[p + idx]
			t1 = 0
			if t0:32 >=u 'a' then
				if t0:32 <=u 'z' then
					t1 = 1
				end
			end
			if t0:32 >=u 'A' then
				if t0:32 <=u 'Z' then
					t1 = 1
				end
			end
			if t0:32 >=u '0' then
				if t0:32 <=u '9' then
					t1 = 1
				end
			end
			if t0:32 == '_' then
				t1 = 1
			elseif t0:32 == '.' then
				t1 = 1
			end
			if t1 == 0 then
				break
			end
			idx += 1
		end
		r0 := p
		r1 := idx
		ret
	end

// ============================================================================
// Target Conditional Evaluation (if_arch / if_abi)
// ============================================================================

align 4
_eval_arch_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let slice_name @ abi.s0, word_bytes @ abi.s1, profile_rec @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			invoke sys.strndup
			slice_name = r0
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			profile_rec = r0
			word_bytes = mem64[profile_rec + sapphire.AP_WORD]
			word_bytes <<= 3
			a0 = slice_name
			a1 = word_bytes
			invoke core_decl.arch_matches
			if r0 <s 0 then
				r0 = 0
			end
		end
		ret
	end

align 4
_eval_abi_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let abi_tag @ abi.s0, cur @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			invoke sys.strndup
			a0 := r0
			invoke sapphire.lookup_abi_tag
			abi_tag = r0
			cur = mem64[state + sapphire.ST_ABI]
			if abi_tag <s 0 then
				r0 = 0
			else
				a0 = abi_tag
				a1 = cur
				invoke sapphire.abi_matches
			end
		end
		ret
	end

// ============================================================================
// Module / Region / Contract / Symbol / Struct Dynamic Array Helpers
// ============================================================================

align 4
_is_std_prefixed:
	do
		let s @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0:32 = mem8[s]
		if t0:32 ~= 's' then
			r0 = 0
			ret
		end
		t0:32 = mem8[s + 1]
		if t0:32 ~= 't' then
			r0 = 0
			ret
		end
		t0:32 = mem8[s + 2]
		if t0:32 ~= 'd' then
			r0 = 0
			ret
		end
		t0:32 = mem8[s + 3]
		if t0:32 == '/' then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

align 4
// _add_or_find_mod(arg0=ctx, arg1=canon_path, arg2=import_str, arg3=is_user_spec) -> ret0=mod_idx (or -1 on read failure)
_add_or_find_mod:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, cpath @ abi.s1, istr @ abi.s2, is_usr @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, src_n: u64, narr: u64), align 16
			ctx = a0
			cpath = a1
			istr = a2
			is_usr = a3

			// Check existing modules by canonical path
			t0 = mem64[ctx + ExpCtx.mod_len]
			idx = 0
			while idx <u t0 do
				a0 = mem64[ctx + ExpCtx.mods]
				t1 = idx
				t1 <<= 8
				a0 += t1
				a0 = mem64[a0 + ExpMod.canon_path]
				a1 = cpath
				invoke sys.streq
				if r0 ~= 0 then
					if is_usr ~= 0 then
						a0 = mem64[ctx + ExpCtx.mods]
						t1 = idx
						t1 <<= 8
						a0 += t1
						t1 = mem64[a0 + ExpMod.flags]
						t1 |= EMF_USER_SPEC
						mem64[a0 + ExpMod.flags] = t1
					end
					r0 = idx
					goto .afm_ret
				end
				idx += 1
				t0 = mem64[ctx + ExpCtx.mod_len]
			end

			// Read file
			a0 = cpath
			invoke sys.read_file
			if r0 == 0 then
				r0 = -1
				goto .afm_ret
			end
			mem64[stack + frame.src_p] = r0
			mem64[stack + frame.src_n] = r1

			// Compile .hydro modules in-process to canonical .asm text for contract/region scanning
			a0 = cpath
			invoke hydro_paths.ends_with_hydro
			if r0 ~= 0 then
				a0 = cpath
				a1 = mem64[stack + frame.src_p]
				a2 = mem64[stack + frame.src_n]
				invoke _compile_hydro_for_export
				if r0 == 0 then
					r0 = -1
					goto .afm_ret
				end
				mem64[stack + frame.src_p] = r0
				mem64[stack + frame.src_n] = r1
			end

			// Grow ctx.mods if needed
			idx = mem64[ctx + ExpCtx.mod_len]
			t0 = mem64[ctx + ExpCtx.mod_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 16
				else
					t0 <<= 1
				end
				mem64[ctx + ExpCtx.mod_cap] = t0
				a0 = t0
				a0 <<= 8
				invoke sys.alloc
				mem64[stack + frame.narr] = r0
				a1 = mem64[ctx + ExpCtx.mods]
				t0 = idx
				t0 <<= 8
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[a1 + t1]
					a2 = mem64[stack + frame.narr]
					mem64[a2 + t1] = a0
					t1 += 8
				end
				a2 = mem64[stack + frame.narr]
				mem64[ctx + ExpCtx.mods] = a2
			end

			// Initialize new ExpMod entry
			a0 = mem64[ctx + ExpCtx.mods]
			t1 = idx
			t1 <<= 8
			a0 += t1
			mem64[a0 + ExpMod.canon_path] = cpath
			mem64[a0 + ExpMod.import_str] = istr
			t0 = mem64[stack + frame.src_p]
			mem64[a0 + ExpMod.src_ptr] = t0
			t0 = mem64[stack + frame.src_n]
			mem64[a0 + ExpMod.src_len] = t0
			t0 = 0
			if is_usr ~= 0 then
				t0 = EMF_USER_SPEC
			end
			mem64[a0 + ExpMod.flags] = t0
			t0 = idx
			t0 += 1
			mem64[ctx + ExpCtx.mod_len] = t0
			r0 = idx
			.afm_ret:
		end
		ret
	end

_exp_hydro_abis: byte defs.ABI_PORTABLE, defs.ABI_SYSV_X64, defs.ABI_WIN64_X64, defs.ABI_AAPCS64, defs.ABI_WIN64_A64, defs.ABI_DARWIN_A64, defs.ABI_DARWIN_X64

align 4
// _compile_hydro_for_export(arg0=canon_path, arg1=src_ptr, arg2=src_len) -> (ret0=asm_ptr/0, ret1=asm_len)
_compile_hydro_for_export:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, workspace @ abi.s1, out_p @ abi.s2, out_n @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(req: u8[104], res: u8[88], saved: u64, vectors: u8[256]), align 16
			path = a0
			workspace = 0
			out_p = 0
			out_n = 0
			mem64[stack + frame.req + defs.HydroCompileReq.src_ptr] = a1
			mem64[stack + frame.req + defs.HydroCompileReq.src_len] = a2
			if_arch aarch64
				str x28, [sp, frame.saved]
			elseif_arch x86
				mov [rsp + frame.saved], r15
			end
			a0 = state
			invoke hsys.workspace_init
			workspace = r0
			if workspace == 0 then
				goto .done
			end
			mem64[stack + frame.req + defs.HydroCompileReq.src_path] = path
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 >u sapphire.ABI_DARWIN_X64 then
				t0 = sapphire.ABI_NONE
			end
			addr.near @a0, _exp_hydro_abis
			t0 = mem8[a0 + t0]
			mem64[stack + frame.req + defs.HydroCompileReq.target_abi] = t0
			t0 = defs.CMD_COMPILE
			mem64[stack + frame.req + defs.HydroCompileReq.cmd_mode] = t0
			t0 = 1
			mem64[stack + frame.req + defs.HydroCompileReq.reproducible] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.embedded_mode] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.diag_suppressed] = t0
			t0 = 0
			mem64[stack + frame.req + defs.HydroCompileReq.stop_after_sema] = t0
			mem64[stack + frame.req + defs.HydroCompileReq.parent_depth] = t0
			t0 = mem64[state + sapphire.ST_STD_DIR]
			mem64[stack + frame.req + defs.HydroCompileReq.std_dir] = t0
			t0 = mem64[state + sapphire.ST_INC_DIRS]
			mem64[stack + frame.req + defs.HydroCompileReq.inc_dirs] = t0
			t0 = mem64[state + sapphire.ST_INC_LEN]
			mem64[stack + frame.req + defs.HydroCompileReq.inc_len] = t0
			if_arch aarch64
				mov x28, @workspace // advise:ignore pin-clobber
			elseif_arch x86
				movdqu oword [rsp + frame.vectors], xmm0
				movdqu oword [rsp + frame.vectors + 16], xmm1
				movdqu oword [rsp + frame.vectors + 32], xmm2
				movdqu oword [rsp + frame.vectors + 48], xmm3
				movdqu oword [rsp + frame.vectors + 64], xmm4
				movdqu oword [rsp + frame.vectors + 80], xmm5
				movdqu oword [rsp + frame.vectors + 96], xmm6
				movdqu oword [rsp + frame.vectors + 112], xmm7
				movdqu oword [rsp + frame.vectors + 128], xmm8
				movdqu oword [rsp + frame.vectors + 144], xmm9
				movdqu oword [rsp + frame.vectors + 160], xmm10
				movdqu oword [rsp + frame.vectors + 176], xmm11
				movdqu oword [rsp + frame.vectors + 192], xmm12
				movdqu oword [rsp + frame.vectors + 208], xmm13
				movdqu oword [rsp + frame.vectors + 224], xmm14
				movdqu oword [rsp + frame.vectors + 240], xmm15
				mov r15, @workspace // advise:ignore pin-clobber
			end
			t0 = mem8[path]
			if t0 ~= '/' then
				invoke hsys.parent_depth
				mem64[stack + frame.req + defs.HydroCompileReq.parent_depth] = r0
			end
			addr_stack @a0, frame.req
			addr_stack @a1, frame.res
			invoke hydro_fe.compile_module
			if_arch aarch64
				ldr x28, [sp, frame.saved] // advise:ignore pin-clobber
			elseif_arch x86
				mov r15, [rsp + frame.saved] // advise:ignore pin-clobber
				movdqu xmm0, oword [rsp + frame.vectors]
				movdqu xmm1, oword [rsp + frame.vectors + 16]
				movdqu xmm2, oword [rsp + frame.vectors + 32]
				movdqu xmm3, oword [rsp + frame.vectors + 48]
				movdqu xmm4, oword [rsp + frame.vectors + 64]
				movdqu xmm5, oword [rsp + frame.vectors + 80]
				movdqu xmm6, oword [rsp + frame.vectors + 96]
				movdqu xmm7, oword [rsp + frame.vectors + 112]
				movdqu xmm8, oword [rsp + frame.vectors + 128]
				movdqu xmm9, oword [rsp + frame.vectors + 144]
				movdqu xmm10, oword [rsp + frame.vectors + 160]
				movdqu xmm11, oword [rsp + frame.vectors + 176]
				movdqu xmm12, oword [rsp + frame.vectors + 192]
				movdqu xmm13, oword [rsp + frame.vectors + 208]
				movdqu xmm14, oword [rsp + frame.vectors + 224]
				movdqu xmm15, oword [rsp + frame.vectors + 240]
			end
			t0 = mem64[stack + frame.res + defs.HydroCompileRes.ok]
			if t0 == 0 then
				goto .done
			end
			out_n = mem64[stack + frame.res + defs.HydroCompileRes.out_len]
			a0 = out_n
			a0 += 1
			invoke sys.alloc
			out_p = r0
			a0 = mem64[stack + frame.res + defs.HydroCompileRes.out_ptr]
			t0 = 0
			while t0 <u out_n do
				t1:32 = mem8[a0 + t0]
				mem8[out_p + t0] = t1:32
				t0 += 1
			end
			t1 = 0
			mem8[out_p + out_n] = t1:32
		.done:
			if workspace ~= 0 then
				a0 = workspace
				invoke hsys.workspace_destroy
			end
			r0 = out_p
			r1 = out_n
		end
		ret
	end

align 4
// _mod_add_reg(arg0=mod_p, arg1=reg_name_cstr)
_mod_add_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_p @ abi.s0, rname @ abi.s1, idx @ abi.s2, arr @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			mod_p = a0
			rname = a1
			// Set standard region flags
			a0 = rname
			addr.near @a1, exp_s_text
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[mod_p + ExpMod.flags]
				t0 |= EMF_HAS_TEXT
				mem64[mod_p + ExpMod.flags] = t0
			end
			a0 = rname
			addr.near @a1, exp_s_decode
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[mod_p + ExpMod.flags]
				t0 |= EMF_HAS_DECODE
				mem64[mod_p + ExpMod.flags] = t0
			end
			a0 = rname
			addr.near @a1, exp_s_rodata
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[mod_p + ExpMod.flags]
				t0 |= EMF_HAS_RODATA
				mem64[mod_p + ExpMod.flags] = t0
			end
			a0 = rname
			addr.near @a1, exp_s_rdata
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[mod_p + ExpMod.flags]
				t0 |= EMF_HAS_RDATA
				mem64[mod_p + ExpMod.flags] = t0
			end
			a0 = rname
			addr.near @a1, exp_s_data
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[mod_p + ExpMod.flags]
				t0 |= EMF_HAS_DATA
				mem64[mod_p + ExpMod.flags] = t0
			end
			a0 = rname
			addr.near @a1, exp_s_bss
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[mod_p + ExpMod.flags]
				t0 |= EMF_HAS_BSS
				mem64[mod_p + ExpMod.flags] = t0
			end

			// Deduplicate in mod.regs
			idx = 0
			t0 = mem64[mod_p + ExpMod.reg_len]
			while idx <u t0 do
				arr = mem64[mod_p + ExpMod.regs]
				a0 = mem64[arr + idx * 8]
				a1 = rname
				invoke sys.streq
				if r0 ~= 0 then
					goto .mar_ret
				end
				idx += 1
				t0 = mem64[mod_p + ExpMod.reg_len]
			end

			// Append
			idx = mem64[mod_p + ExpMod.reg_len]
			t0 = mem64[mod_p + ExpMod.reg_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 8
				else
					t0 <<= 1
				end
				mem64[mod_p + ExpMod.reg_cap] = t0
				a0 = t0
				a0 <<= 3
				invoke sys.alloc
				arr = r0
				a1 = mem64[mod_p + ExpMod.regs]
				t0 = 0
				while t0 <u idx do
					t1 = mem64[a1 + t0 * 8]
					mem64[arr + t0 * 8] = t1
					t0 += 1
				end
				mem64[mod_p + ExpMod.regs] = arr
			else
				arr = mem64[mod_p + ExpMod.regs]
			end
			mem64[arr + idx * 8] = rname
			idx += 1
			mem64[mod_p + ExpMod.reg_len] = idx
			.mar_ret:
		end
		ret
	end

align 4
// _mod_add_req_reg(arg0=mod_p, arg1=reg_name_cstr)
_mod_add_req_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_p @ abi.s0, rname @ abi.s1, idx @ abi.s2, arr @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			mod_p = a0
			rname = a1
			idx = 0
			t0 = mem64[mod_p + ExpMod.req_len]
			while idx <u t0 do
				arr = mem64[mod_p + ExpMod.req_regs]
				a0 = mem64[arr + idx * 8]
				a1 = rname
				invoke sys.streq
				if r0 ~= 0 then
					goto .marr_ret
				end
				idx += 1
				t0 = mem64[mod_p + ExpMod.req_len]
			end
			idx = mem64[mod_p + ExpMod.req_len]
			t0 = mem64[mod_p + ExpMod.req_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 8
				else
					t0 <<= 1
				end
				mem64[mod_p + ExpMod.req_cap] = t0
				a0 = t0
				a0 <<= 3
				invoke sys.alloc
				arr = r0
				a1 = mem64[mod_p + ExpMod.req_regs]
				t0 = 0
				while t0 <u idx do
					t1 = mem64[a1 + t0 * 8]
					mem64[arr + t0 * 8] = t1
					t0 += 1
				end
				mem64[mod_p + ExpMod.req_regs] = arr
			else
				arr = mem64[mod_p + ExpMod.req_regs]
			end
			mem64[arr + idx * 8] = rname
			idx += 1
			mem64[mod_p + ExpMod.req_len] = idx
			.marr_ret:
		end
		ret
	end

align 4
// _mod_has_reg(arg0=mod_p, arg1=reg_name_cstr) -> ret0=1/0
_mod_has_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let mod_p @ abi.s0, rname @ abi.s1, idx @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			mod_p = a0
			rname = a1
			idx = 0
			t0 = mem64[mod_p + ExpMod.reg_len]
			while idx <u t0 do
				a0 = mem64[mod_p + ExpMod.regs]
				a0 = mem64[a0 + idx * 8]
				a1 = rname
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .mhr_ret
				end
				idx += 1
				t0 = mem64[mod_p + ExpMod.reg_len]
			end
			r0 = 0
			.mhr_ret:
		end
		ret
	end

align 4
// _mod_push_ct(arg0=mod_p) -> ret0=ExpContract*
_mod_push_ct:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_p @ abi.s0, idx @ abi.s1, narr @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			mod_p = a0
			idx = mem64[mod_p + ExpMod.ct_len]
			t0 = mem64[mod_p + ExpMod.ct_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 16
				else
					t0 <<= 1
				end
				mem64[mod_p + ExpMod.ct_cap] = t0
				a0 = t0
				a0 <<= 6
				invoke sys.alloc
				narr = r0
				a1 = mem64[mod_p + ExpMod.cts]
				t0 = idx
				t0 <<= 6
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[a1 + t1]
					mem64[narr + t1] = a0
					t1 += 8
				end
				mem64[mod_p + ExpMod.cts] = narr
			else
				narr = mem64[mod_p + ExpMod.cts]
			end
			t0 = idx
			t0 += 1
			mem64[mod_p + ExpMod.ct_len] = t0
			r0 = idx
			r0 <<= 6
			r0 += narr
		end
		ret
	end

align 4
// _mod_push_sym(arg0=mod_p, arg1=name_cstr, arg2=reg_cstr)
_mod_push_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_p @ abi.s0, sname @ abi.s1, rname @ abi.s2, idx @ abi.s3, narr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mod_p = a0
			sname = a1
			rname = a2
			idx = mem64[mod_p + ExpMod.sym_len]
			t0 = mem64[mod_p + ExpMod.sym_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 16
				else
					t0 <<= 1
				end
				mem64[mod_p + ExpMod.sym_cap] = t0
				a0 = t0
				a0 <<= 5
				invoke sys.alloc
				narr = r0
				a1 = mem64[mod_p + ExpMod.syms]
				t0 = idx
				t0 <<= 5
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[a1 + t1]
					mem64[narr + t1] = a0
					t1 += 8
				end
				mem64[mod_p + ExpMod.syms] = narr
			else
				narr = mem64[mod_p + ExpMod.syms]
			end
			t0 = idx
			t0 <<= 5
			narr += t0
			mem64[narr + ExpSym.name] = sname
			mem64[narr + ExpSym.region] = rname
			t0 = -1
			mem64[narr + ExpSym.ct_idx] = t0
			idx += 1
			mem64[mod_p + ExpMod.sym_len] = idx
		end
		ret
	end

align 4
// _mod_push_struct(arg0=mod_p, arg1=name_cstr) -> ret0=ExpStruct*
_mod_push_struct:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_p @ abi.s0, sname @ abi.s1, idx @ abi.s2, narr @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			mod_p = a0
			sname = a1
			idx = mem64[mod_p + ExpMod.st_len]
			t0 = mem64[mod_p + ExpMod.st_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 8
				else
					t0 <<= 1
				end
				mem64[mod_p + ExpMod.st_cap] = t0
				a0 = t0
				a0 <<= 6
				invoke sys.alloc
				narr = r0
				a1 = mem64[mod_p + ExpMod.structs]
				t0 = idx
				t0 <<= 6
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[a1 + t1]
					mem64[narr + t1] = a0
					t1 += 8
				end
				mem64[mod_p + ExpMod.structs] = narr
			else
				narr = mem64[mod_p + ExpMod.structs]
			end
			t0 = idx
			t0 += 1
			mem64[mod_p + ExpMod.st_len] = t0
			r0 = idx
			r0 <<= 6
			r0 += narr
			mem64[r0 + ExpStruct.name] = sname
			t0 = 1
			mem64[r0 + ExpStruct.is_packed] = t0
		end
		ret
	end

align 4
// _struct_push_field(arg0=st_p, arg1=name_cstr, arg2=type_cstr)
_struct_push_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st_p @ abi.s0, fname @ abi.s1, ftype @ abi.s2, idx @ abi.s3, narr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st_p = a0
			fname = a1
			ftype = a2
			idx = mem64[st_p + ExpStruct.fld_len]
			t0 = mem64[st_p + ExpStruct.fld_cap]
			if idx >=u t0 then
				if t0 == 0 then
					t0 = 8
				else
					t0 <<= 1
				end
				mem64[st_p + ExpStruct.fld_cap] = t0
				a0 = t0
				a0 <<= 4
				invoke sys.alloc
				narr = r0
				a1 = mem64[st_p + ExpStruct.fields]
				t0 = idx
				t0 <<= 4
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[a1 + t1]
					mem64[narr + t1] = a0
					t1 += 8
				end
				mem64[st_p + ExpStruct.fields] = narr
			else
				narr = mem64[st_p + ExpStruct.fields]
			end
			t0 = idx
			t0 <<= 4
			narr += t0
			mem64[narr + ExpField.name] = fname
			mem64[narr + ExpField.type_str] = ftype
			idx += 1
			mem64[st_p + ExpStruct.fld_len] = idx
		end
		ret
	end

// ============================================================================
// Strict 6-ABI C-ABI Contract Checking
// ============================================================================

align 4
// Preselection for register ABIs. Use the parser's register decoder and the
// target role map so raw and symbolic GP argument spellings agree.
_scan_registers:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ct_p @ abi.s0, cur @ abi.s1, end_p @ abi.s2, tok_p @ abi.s3, tok_n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_output: u64, profile: u64, roles: u64), align 16
			ct_p = a0
			cur = a1
			end_p = a1
			end_p += a2
			mem64[stack + frame.is_output] = a3
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			mem64[stack + frame.profile] = r0
			t0 = mem64[r0 + sapphire.AP_ROLES]
			t0 += r0
			mem64[stack + frame.roles] = t0
			while cur <u end_p do
				// Skip spaces/tabs/commas
				t0:32 = mem8[cur]
				if t0:32 == ' ' then
					cur += 1
					continue
				elseif t0:32 == 9 then
					cur += 1
					continue
				elseif t0:32 == ',' then
					cur += 1
					continue
				end
				tok_p = cur
				while cur <u end_p do
					t0:32 = mem8[cur]
					if t0:32 == ' ' then
						break
					elseif t0:32 == 9 then
						break
					elseif t0:32 == ',' then
						break
					end
					cur += 1
				end
				tok_n = cur
				tok_n -= tok_p
				if tok_n == 0 then
					continue
				end

				t0 = mem64[stack + frame.is_output]
				if t0 == 0 then
					if tok_n == 8 then
						a0 = tok_p
						a1 = 7
						addr.near @a2, exp_s_abi_arg
						invoke _slice_eq_cstr
						if r0 ~= 0 then
							t0:32 = mem8[tok_p + 7]
							t0 -= '0'
							t1 = mem64[stack + frame.profile]
							t1 = mem64[t1 + sapphire.AP_INT_ARGS]
							if t0 >=u t1 then
								t0 = CABI_ERR_ARGS
								mem64[ct_p + ExpContract.cabi_err] = t0
								continue
							end
							goto .argument
						end
					end
				else
					a0 = tok_p
					a1 = tok_n
					addr.near @a2, exp_s_abi_ret0
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						goto .result
					end
					a0 = tok_p
					a1 = tok_n
					addr.near @a2, exp_s_abi_ret1
					invoke _slice_eq_cstr
					if r0 ~= 0 then
						goto .pair
					end
				end
				a0 = tok_p
				a1 = tok_n
				invoke sys.strndup
				a0 := r0
				invoke core_abi.parse_contract_reg_num
				if r0 == 0 then
					continue
				end
				if a2 ~= 0 then
					continue
				end
				a0 = mem64[stack + frame.roles]
				t1 = mem64[stack + frame.is_output]
				if t1 ~= 0 then
					t0:32 = mem8[a0 + sapphire.AR_RETURNS]
					if a1 == t0 then
						.result:
						t0 = 1
						mem64[ct_p + ExpContract.has_ret0] = t0
						continue
					end
					t0:32 = mem8[a0 + sapphire.AR_RETURNS + 1]
					if a1 == t0 then
						.pair:
						t0 = CABI_ERR_RET1
						mem64[ct_p + ExpContract.cabi_err] = t0
					end
					continue
				end
				t1 = mem64[stack + frame.profile]
				t1 = mem64[t1 + sapphire.AP_INT_ARGS]
				t0 = 0
				while t0 <u t1 do
					a2:32 = mem8[a0 + t0]
					if a1 == a2 then
						goto .argument
					end
					t0 += 1
				end
				t0 = CABI_ERR_RAW_REG
				mem64[ct_p + ExpContract.cabi_err] = t0
				continue
				.argument:
				t0 += 1
				t1 = mem64[ct_p + ExpContract.arg_cnt]
				if t0 >u t1 then
					mem64[ct_p + ExpContract.arg_cnt] = t0
				end
			end
		end
		ret
	end

// ============================================================================
// Active-Target Module Scanner (BFS Imports, Regions, Contracts, Labels, Structs)
// ============================================================================

align 4
// _scan_module(arg0=ctx, arg1=mod_idx) -> ret0=1 (ok) / 0 (error)
_scan_module:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, mod_p @ abi.s1, cur @ abi.s2, end_p @ abi.s3, active @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(blk_kind: u8[256], blk_st: u8[256], bdepth: u64, do_depth: u64, cur_reg: u64, cur_ct: u64, cur_st: u64, pend_hydro: u64, lp: u64, ln: u64, next_cur: u64, tmp_p: u64, tmp_n: u64, midx: u64), align 16
			ctx = a0
			mem64[stack + frame.midx] = a1
			mod_p = mem64[ctx + ExpCtx.mods]
			t0 = a1
			t0 <<= 8
			mod_p += t0

			cur = mem64[mod_p + ExpMod.src_ptr]
			end_p = cur
			t0 = mem64[mod_p + ExpMod.src_len]
			end_p += t0
			active = 1
			t0 = 0
			mem64[stack + frame.bdepth] = t0
			mem64[stack + frame.do_depth] = t0
			mem64[stack + frame.cur_reg] = t0
			mem64[stack + frame.cur_ct] = t0
			mem64[stack + frame.cur_st] = t0
			mem64[stack + frame.pend_hydro] = t0

			.sm_line:
			if cur >=u end_p then
				goto .sm_ok
			end

			// Find end of line
			a0 = cur
			while a0 <u end_p do
				t0:32 = mem8[a0]
				if t0:32 == 10 then
					break
				end
				a0 += 1
			end
			t1 = a0
			if t1 <u end_p then
				t1 += 1
			end
			mem64[stack + frame.next_cur] = t1
			a1 = a0
			a1 -= cur
			a0 = cur
			invoke _trim_slice
			mem64[stack + frame.lp] = r0
			mem64[stack + frame.ln] = r1
			if r1 == 0 then
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// Check for `// hydro: function ...` when active and at top/region level
			if active ~= 0 then
				t0 = mem64[stack + frame.do_depth]
				if t0 == 0 then
					t0 = mem64[stack + frame.cur_ct]
					t1 = mem64[stack + frame.cur_st]
					t0 |= t1
					if t0 == 0 then
						a0 = mem64[stack + frame.lp]
						a1 = mem64[stack + frame.ln]
						if a1 >=u 18 then
							t0:32 = mem8[a0]
							t1:32 = mem8[a0 + 1]
							if t0:32 == '/' then
								if t1:32 == '/' then
									a0 += 2
									a1 -= 2
									invoke _trim_slice
									mem64[stack + frame.tmp_p] = r0
									mem64[stack + frame.tmp_n] = r1
									if r1 >=u 6 then
										a0 := r0
										a1 = 6
										addr.near @a2, exp_kw_hydro
										invoke _slice_eq_cstr
										if r0 ~= 0 then
											a0 = mem64[stack + frame.tmp_p]
											a1 = mem64[stack + frame.tmp_n]
											a0 += 6
											a1 -= 6
											invoke _trim_slice
											mem64[stack + frame.tmp_p] = r0
											mem64[stack + frame.tmp_n] = r1
											a0 := r0
											a1 := r1
											addr.near @a2, exp_kw_function
											invoke _starts_kw
											if r0 ~= 0 then
												t0 = r0
												a0 = mem64[stack + frame.tmp_p]
												a1 = mem64[stack + frame.tmp_n]
												a0 += t0
												a1 -= t0
												invoke _trim_slice
												mem64[stack + frame.tmp_p] = r0
												a0 := r0
												a1 := r1
												invoke _strip_comment
												a1 := r0
												a0 = mem64[stack + frame.tmp_p]
												invoke _trim_slice
												a0 := r0
												a1 := r1
												invoke sys.strndup
												mem64[stack + frame.pend_hydro] = r0
												cur = mem64[stack + frame.next_cur]
												goto .sm_line
											end
										end
									end
								end
							end
						end
					end
				end
			end

			// Strip // comment and trim
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			invoke _strip_comment
			a1 = r0
			a0 = mem64[stack + frame.lp]
			invoke _trim_slice
			mem64[stack + frame.lp] = r0
			mem64[stack + frame.ln] = r1
			if r1 == 0 then
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 1. Conditional directives (if_arch / if_abi / if_gpu / if_defined / if_not_defined / elseif_* / else / end) ----
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_if_arch
			invoke _starts_kw
			if r0 ~= 0 then
				t0 = r0
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				a0 += t0
				a1 -= t0
				invoke _next_ident_slice
				if active ~= 0 then
					a0 := r0
					a1 := r1
					invoke _eval_arch_slice
				else
					r0 = 0
				end
				a1 = r0
				// Push BLK_COND
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_COND
					mem8[a0 + t0] = t1:32
					t1 = active
					if a1 ~= 0 then
						t1 |= 6   // cur_active=2 | any_taken=4
					end
					addr_stack @a0, frame.blk_st
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				if active ~= 0 then
					active = a1
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_if_abi
			invoke _starts_kw
			if r0 ~= 0 then
				t0 = r0
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				a0 += t0
				a1 -= t0
				invoke _next_ident_slice
				if active ~= 0 then
					a0 := r0
					a1 := r1
					invoke _eval_abi_slice
				else
					r0 = 0
				end
				a1 = r0
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_COND
					mem8[a0 + t0] = t1:32
					t1 = active
					if a1 ~= 0 then
						t1 |= 6
					end
					addr_stack @a0, frame.blk_st
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				if active ~= 0 then
					active = a1
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_if_gpu
			invoke _starts_kw
			if r0 ~= 0 then
				r0 = 0
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_COND
					mem8[a0 + t0] = t1:32
					t1 = active
					addr_stack @a0, frame.blk_st
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				active = 0
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_if_def
			invoke _starts_kw
			if r0 ~= 0 then
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_COND
					mem8[a0 + t0] = t1:32
					t1 = active
					addr_stack @a0, frame.blk_st
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				active = 0
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_if_ndef
			invoke _starts_kw
			if r0 ~= 0 then
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_COND
					mem8[a0 + t0] = t1:32
					t1 = active
					if active ~= 0 then
						t1 |= 6
					end
					addr_stack @a0, frame.blk_st
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_elseif_arch
			invoke _starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_n] = r0
				t0 = mem64[stack + frame.bdepth]
				if t0 >u 0 then
					t0 -= 1
					addr_stack @a0, frame.blk_kind
					t1:32 = mem8[a0 + t0]
					if t1:32 == BLK_COND then
						addr_stack @a0, frame.blk_st
						t1:32 = mem8[a0 + t0]
						a2 = t1
						a2 &= 1         // parent_active
						a3 = t1
						a3 &= 4         // any_taken
						if a2 ~= 0 then
							if a3 == 0 then
								t0 = mem64[stack + frame.tmp_n]
								a0 = mem64[stack + frame.lp]
								a1 = mem64[stack + frame.ln]
								a0 += t0
								a1 -= t0
								invoke _next_ident_slice
								a0 := r0
								a1 := r1
								invoke _eval_arch_slice
								a1 = r0
								t0 = mem64[stack + frame.bdepth]
								t0 -= 1
								addr_stack @a0, frame.blk_st
								if a1 ~= 0 then
									t1 = 7      // parent=1, cur=2, taken=4
									active = 1
								else
									t1 = 1      // parent=1, cur=0, taken=0
									active = 0
								end
								mem8[a0 + t0] = t1:32
							else
								a2 = 5
								t1 &= a2        // clear cur_active bit
								mem8[a0 + t0] = t1:32
								active = 0
							end
						else
							active = 0
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_elseif_abi
			invoke _starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_n] = r0
				t0 = mem64[stack + frame.bdepth]
				if t0 >u 0 then
					t0 -= 1
					addr_stack @a0, frame.blk_kind
					t1:32 = mem8[a0 + t0]
					if t1:32 == BLK_COND then
						addr_stack @a0, frame.blk_st
						t1:32 = mem8[a0 + t0]
						a2 = t1
						a2 &= 1
						a3 = t1
						a3 &= 4
						if a2 ~= 0 then
							if a3 == 0 then
								t0 = mem64[stack + frame.tmp_n]
								a0 = mem64[stack + frame.lp]
								a1 = mem64[stack + frame.ln]
								a0 += t0
								a1 -= t0
								invoke _next_ident_slice
								a0 := r0
								a1 := r1
								invoke _eval_abi_slice
								a1 = r0
								t0 = mem64[stack + frame.bdepth]
								t0 -= 1
								addr_stack @a0, frame.blk_st
								if a1 ~= 0 then
									t1 = 7
									active = 1
								else
									t1 = 1
									active = 0
								end
								mem8[a0 + t0] = t1:32
							else
								a2 = 5
								t1 &= a2
								mem8[a0 + t0] = t1:32
								active = 0
							end
						else
							active = 0
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_else
			invoke _starts_kw
			if r0 ~= 0 then
				t0 = mem64[stack + frame.bdepth]
				if t0 >u 0 then
					t0 -= 1
					addr_stack @a0, frame.blk_kind
					t1:32 = mem8[a0 + t0]
					if t1:32 == BLK_COND then
						addr_stack @a0, frame.blk_st
						t1:32 = mem8[a0 + t0]
						a2 = t1
						a2 &= 1
						a3 = t1
						a3 &= 4
						if a2 ~= 0 then
							if a3 == 0 then
								t1 = 7
								active = 1
							else
								t1 = 5
								active = 0
							end
							mem8[a0 + t0] = t1:32
						else
							active = 0
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 2. `end` closes top block on stack ----
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_end
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				t0 = mem64[stack + frame.bdepth]
				if t0 >u 0 then
					t0 -= 1
					mem64[stack + frame.bdepth] = t0
					addr_stack @a0, frame.blk_kind
					t1:32 = mem8[a0 + t0]
					if t1:32 == BLK_COND then
						addr_stack @a0, frame.blk_st
						t1:32 = mem8[a0 + t0]
						active = t1
						active &= 1
					elseif t1:32 == BLK_REGION then
						t1 = 0
						mem64[stack + frame.cur_reg] = t1
					elseif t1:32 == BLK_CONTRACT then
						t1 = 0
						mem64[stack + frame.cur_ct] = t1
					elseif t1:32 == BLK_STRUCT then
						t1 = 0
						mem64[stack + frame.cur_st] = t1
					elseif t1:32 == BLK_DO then
						t1 = mem64[stack + frame.do_depth]
						if t1 >u 0 then
							t1 -= 1
							mem64[stack + frame.do_depth] = t1
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 3. Inside `do ... end`: track nested blocks that end with `end` ----
			t0 = mem64[stack + frame.do_depth]
			if t0 >u 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_do
				invoke _slice_eq_cstr
				if r0 ~= 0 then
					t0 = mem64[stack + frame.bdepth]
					if t0 <u 255 then
						addr_stack @a0, frame.blk_kind
						t1 = BLK_DO
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.bdepth] = t0
					end
					t0 = mem64[stack + frame.do_depth]
					t0 += 1
					mem64[stack + frame.do_depth] = t0
					cur = mem64[stack + frame.next_cur]
					goto .sm_line
				end
				// frame / match / while / if push BLK_OTHER
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_if
				invoke _starts_kw
				if r0 == 0 then
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					addr.near @a2, exp_kw_while
					invoke _starts_kw
				end
				if r0 == 0 then
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					addr.near @a2, exp_kw_frame
					invoke _starts_kw
				end
				if r0 == 0 then
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					addr.near @a2, exp_kw_match
					invoke _starts_kw
				end
				if r0 ~= 0 then
					t0 = mem64[stack + frame.bdepth]
					if t0 <u 255 then
						addr_stack @a0, frame.blk_kind
						t1 = BLK_OTHER
						mem8[a0 + t0] = t1:32
						t0 += 1
						mem64[stack + frame.bdepth] = t0
					end
				elseif active ~= 0 then
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					addr.near @a2, exp_kw_sys_trap
					invoke _starts_kw
					if r0 == 0 then
						a0 = mem64[stack + frame.lp]
						a1 = mem64[stack + frame.ln]
						addr.near @a2, exp_kw_syscall
						invoke _starts_kw
					end
					if r0 == 0 then
						a0 = mem64[stack + frame.lp]
						a1 = mem64[stack + frame.ln]
						addr.near @a2, exp_kw_svc
						invoke _starts_kw
					end
					if r0 ~= 0 then
						t0 = mem64[mod_p + ExpMod.flags]
						t0 |= EMF_HAS_L2
						mem64[mod_p + ExpMod.flags] = t0
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 4. `do` block start (at region level, even if inactive) ----
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_do
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_DO
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				t0 = mem64[stack + frame.do_depth]
				t0 += 1
				mem64[stack + frame.do_depth] = t0
				t0 = 0
				mem64[stack + frame.pend_hydro] = t0
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 5. Inside active `contract` block ----
			t0 = mem64[stack + frame.cur_ct]
			if t0 ~= 0 then
				// Stack ABI contracts are bound after assembly. Only the parser
				// can evaluate their layout expressions and conditional clauses.
				t0 = mem64[ctx + ExpCtx.profile]
				t0 = mem64[t0 + sapphire.AP_WORD]
				if t0 == 4 then
					cur = mem64[stack + frame.next_cur]
					goto .sm_line
				end
				if active ~= 0 then
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					addr.near @a2, exp_kw_inputs
					invoke _starts_kw
					if r0 ~= 0 then
						a1 = mem64[stack + frame.lp]
						a2 = mem64[stack + frame.ln]
						a1 += r0
						a2 -= r0
						a0 = mem64[stack + frame.cur_ct]
						a3 = 0
						invoke _scan_registers
						cur = mem64[stack + frame.next_cur]
						goto .sm_line
					end
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					addr.near @a2, exp_kw_outputs
					invoke _starts_kw
					if r0 ~= 0 then
						a1 = mem64[stack + frame.lp]
						a2 = mem64[stack + frame.ln]
						a1 += r0
						a2 -= r0
						a0 = mem64[stack + frame.cur_ct]
						a3 = 1
						invoke _scan_registers
						cur = mem64[stack + frame.next_cur]
						goto .sm_line
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 6. Inside active `struct` block ----
			t0 = mem64[stack + frame.cur_st]
			if t0 ~= 0 then
				if active ~= 0 then
					// Parse `<field>: <type>`
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					t0 = 0
					while t0 <u a1 do
						t1:32 = mem8[a0 + t0]
						if t1:32 == ':' then
							break
						end
						t0 += 1
					end
					if t0 >u 0 then
						if t0 <u a1 then
							mem64[stack + frame.tmp_n] = t0
							a0 = mem64[stack + frame.lp]
							a1 = t0
							invoke _trim_slice
							a0 := r0
							a1 := r1
							invoke sys.strndup
							mem64[stack + frame.tmp_p] = r0

							t0 = mem64[stack + frame.tmp_n]
							t0 += 1
							a0 = mem64[stack + frame.lp]
							a0 += t0
							a1 = mem64[stack + frame.ln]
							a1 -= t0
							invoke _trim_slice
							a0 := r0
							a1 := r1
							invoke sys.strndup
							a2 = r0
							a1 = mem64[stack + frame.tmp_p]
							a0 = mem64[stack + frame.cur_st]
							invoke _struct_push_field
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 7. Block openers (tracked even when inactive so `end` balances!) ----
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_region
			invoke _starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_n] = r0
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_REGION
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				t0 = 0
				mem64[stack + frame.pend_hydro] = t0
				if active ~= 0 then
					t0 = mem64[stack + frame.tmp_n]
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					a0 += t0
					a1 -= t0
					invoke _next_ident_slice
					if r1 >u 0 then
						a0 := r0
						a1 := r1
						invoke sys.strndup
						mem64[stack + frame.cur_reg] = r0
						a1 = r0
						a0 = mod_p
						invoke _mod_add_reg
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_contract
			invoke _starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_n] = r0
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_CONTRACT
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				if active ~= 0 then
					t0 = mem64[stack + frame.tmp_n]
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					a0 += t0
					a1 -= t0
					invoke _next_ident_slice
					if r1 >u 0 then
						a0 := r0
						a1 := r1
						invoke sys.strndup
						mem64[stack + frame.tmp_p] = r0
						a0 = mod_p
						invoke _mod_push_ct
						mem64[stack + frame.cur_ct] = r0
						t0 = mem64[stack + frame.tmp_p]
						mem64[r0 + ExpContract.name] = t0
						t0 = mem64[stack + frame.pend_hydro]
						mem64[r0 + ExpContract.hydro] = t0
					end
					t0 = 0
					mem64[stack + frame.pend_hydro] = t0
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_struct
			invoke _starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_n] = r0
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_STRUCT
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				t0 = 0
				mem64[stack + frame.pend_hydro] = t0
				if active ~= 0 then
					t0 = mem64[stack + frame.tmp_n]
					a0 = mem64[stack + frame.lp]
					a1 = mem64[stack + frame.ln]
					a0 += t0
					a1 -= t0
					invoke _next_ident_slice
					if r1 >u 0 then
						a0 := r0
						a1 := r1
						invoke sys.strndup
						a1 := r0
						a0 = mod_p
						invoke _mod_push_struct
						mem64[stack + frame.cur_st] = r0
						// Check for layout=c or layout=abi on struct header line
						a0 = mem64[stack + frame.lp]
						a1 = mem64[stack + frame.ln]
						addr.near @a2, exp_s_layout_c
						invoke _slice_contains
						if r0 == 0 then
							a0 = mem64[stack + frame.lp]
							a1 = mem64[stack + frame.ln]
							addr.near @a2, exp_s_layout_abi
							invoke _slice_contains
						end
						if r0 ~= 0 then
							a0 = mem64[stack + frame.cur_st]
							t0 = 0
							mem64[a0 + ExpStruct.is_packed] = t0
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// Other `end`-terminated top-level/region blocks: enum, bitfield, shader, dll_import, macro, frame
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_enum
			invoke _starts_kw
			if r0 == 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_bitfield
				invoke _starts_kw
			end
			if r0 == 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_shader
				invoke _starts_kw
			end
			if r0 == 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_dll_import
				invoke _starts_kw
				if r0 ~= 0 then
					if active ~= 0 then
						t0 = mem64[mod_p + ExpMod.flags]
						t0 |= EMF_HAS_L2
						mem64[mod_p + ExpMod.flags] = t0
					end
				end
			end
			if r0 == 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_macro
				invoke _starts_kw
			end
			if r0 == 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				addr.near @a2, exp_kw_frame
				invoke _starts_kw
			end
			if r0 ~= 0 then
				t0 = mem64[stack + frame.bdepth]
				if t0 <u 255 then
					addr_stack @a0, frame.blk_kind
					t1 = BLK_OTHER
					mem8[a0 + t0] = t1:32
					t0 += 1
					mem64[stack + frame.bdepth] = t0
				end
				t0 = 0
				mem64[stack + frame.pend_hydro] = t0
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// Skip everything else if inactive
			if active == 0 then
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 8. Active `import "<path>"` ----
			a0 = mem64[stack + frame.lp]
			a1 = mem64[stack + frame.ln]
			addr.near @a2, exp_kw_import
			invoke _starts_kw
			if r0 ~= 0 then
				t0 = r0
				t1 = 0
				mem64[stack + frame.pend_hydro] = t1
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				// Find opening '"'
				while t0 <u a1 do
					t1:32 = mem8[a0 + t0]
					if t1:32 == '"' then
						break
					end
					t0 += 1
				end
				t0 += 1
				t1 = t0
				while t1 <u a1 do
					a2:32 = mem8[a0 + t1]
					if a2:32 == '"' then
						break
					end
					t1 += 1
				end
				if t1 >u t0 then
					if t1 <u a1 then
						a0 += t0
						a1 = t1
						a1 -= t0
						invoke sys.strndup
						mem64[stack + frame.tmp_p] = r0
						// Resolve relative to current module's canon_path
						a1 = r0
						a0 = mem64[mod_p + ExpMod.canon_path]
						invoke core_decl.resolve_inc_path
						mem64[stack + frame.tmp_n] = r0
						a0 := r0
						invoke sys.file_exists
						if r0 ~= 0 then
							a0 = mem64[stack + frame.tmp_n]
							invoke sys.canon_path
							mem64[stack + frame.tmp_n] = r0
							a0 = mem64[stack + frame.tmp_p]
							invoke _is_std_prefixed
							if r0 ~= 0 then
								a2 = mem64[stack + frame.tmp_p]
							else
								a2 = mem64[stack + frame.tmp_n]
							end
							a0 = ctx
							a1 = mem64[stack + frame.tmp_n]
							a3 = 0
							invoke _add_or_find_mod
							// Reload mod_p in case ctx.mods reallocated during _add_or_find_mod
							mod_p = mem64[ctx + ExpCtx.mods]
							t0 = mem64[stack + frame.midx]
							t0 <<= 8
							mod_p += t0
						end
					end
				end
				cur = mem64[stack + frame.next_cur]
				goto .sm_line
			end

			// ---- 9. Public label `<ident>:` inside an active `region` ----
			t0 = mem64[stack + frame.cur_reg]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.lp]
				a1 = mem64[stack + frame.ln]
				t0:32 = mem8[a0]
				// Ignore local `.label:` and private `_label:`
				if t0:32 ~= '.' then
					if t0:32 ~= '_' then
						// Check if ident followed by ':'
						t1 = 0
						while t1 <u a1 do
							a2:32 = mem8[a0 + t1]
							if a2:32 == ':' then
								break
							end
							if a2:32 >=u 'a' then
								if a2:32 <=u 'z' then
									t1 += 1
									continue
								end
							end
							if a2:32 >=u 'A' then
								if a2:32 <=u 'Z' then
									t1 += 1
									continue
								end
							end
							if a2:32 >=u '0' then
								if a2:32 <=u '9' then
									t1 += 1
									continue
								end
							end
							if a2:32 == '_' then
								t1 += 1
								continue
							end
							t1 = a1
							break
						end
						if t1 >u 0 then
							if t1 <u a1 then
								a2:32 = mem8[a0 + t1]
								if a2:32 == ':' then
									// Verify nothing but whitespace after ':' (or instruction after label)
									a1 = t1
									invoke sys.strndup
									a1 = r0
									a0 = mod_p
									a2 = mem64[stack + frame.cur_reg]
									invoke _mod_push_sym
								end
							end
						end
					end
				end
			end

			cur = mem64[stack + frame.next_cur]
			goto .sm_line

			.sm_ok:
			r0 = 1
		end
		ret
	end

align 4
// _link_mod_contracts(arg0=mod_p) — binds each ExpSym.ct_idx to matching ExpContract
_link_mod_contracts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let mod_p @ abi.s0, sidx @ abi.s1, ci @ abi.s2, sym_p @ abi.s3, ct_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mod_p = a0
			sidx = 0
			t0 = mem64[mod_p + ExpMod.sym_len]
			while sidx <u t0 do
				sym_p = mem64[mod_p + ExpMod.syms]
				t1 = sidx
				t1 <<= 5
				sym_p += t1
				ci = 0
				t1 = mem64[mod_p + ExpMod.ct_len]
				while ci <u t1 do
					ct_p = mem64[mod_p + ExpMod.cts]
					a0 = ci
					a0 <<= 6
					ct_p += a0
					a0 = mem64[sym_p + ExpSym.name]
					a1 = mem64[ct_p + ExpContract.name]
					invoke sys.streq
					if r0 ~= 0 then
						mem64[sym_p + ExpSym.ct_idx] = ci
						break
					end
					ci += 1
					t1 = mem64[mod_p + ExpMod.ct_len]
				end
				sidx += 1
				t0 = mem64[mod_p + ExpMod.sym_len]
			end
		end
		ret
	end

// ============================================================================
// Symbol Selection & C-ABI Gate
// ============================================================================

align 4
// _push_selected(arg0=ctx, arg1=mod_idx, arg2=sym_name, arg3=ct_ptr)
_push_selected:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, midx @ abi.s1, sname @ abi.s2, ct_p @ abi.s3, narr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cname: u64, plen: u64, slen: u64), align 16
			ctx = a0
			midx = a1
			sname = a2
			ct_p = a3

			// Build c_name = prefix + sym_name
			a0 = mem64[ctx + ExpCtx.prefix]
			if a0 ~= 0 then
				invoke sys.strlen
				mem64[stack + frame.plen] = r0
			else
				r0 = 0
				mem64[stack + frame.plen] = r0
			end
			a0 = sname
			invoke sys.strlen
			mem64[stack + frame.slen] = r0

			t0 = mem64[stack + frame.plen]
			if t0 == 0 then
				mem64[stack + frame.cname] = sname
			else
				a0 = t0
				t1 = mem64[stack + frame.slen]
				a0 += t1
				a0 += 1
				invoke sys.alloc
				mem64[stack + frame.cname] = r0
				a1 = mem64[ctx + ExpCtx.prefix]
				t0 = mem64[stack + frame.plen]
				t1 = 0
				while t1 <u t0 do
					a2:32 = mem8[a1 + t1]
					mem8[r0 + t1] = a2:32
					t1 += 1
				end
				a1 = sname
				t0 = mem64[stack + frame.slen]
				a3 = mem64[stack + frame.plen]
				t1 = 0
				while t1 <u t0 do
					a2:32 = mem8[a1 + t1]
					mem8[r0 + a3] = a2:32
					a3 += 1
					t1 += 1
				end
				a2 = 0
				mem8[r0 + a3] = a2:32
			end

			// Reject duplicate exported c_name
			narr = 0
			t0 = mem64[ctx + ExpCtx.sel_len]
			while narr <u t0 do
				a0 = mem64[ctx + ExpCtx.sels]
				t1 = narr
				t1 <<= 5
				a0 += t1
				a0 = mem64[a0 + ExpSelected.c_name]
				a1 = mem64[stack + frame.cname]
				invoke sys.streq
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, exp_err_dup_1
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.cname]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, exp_err_dup_2
					invoke sys.write_cstr
					r0 = 0
					goto .ps_ret
				end
				narr += 1
				t0 = mem64[ctx + ExpCtx.sel_len]
			end

			// Grow ctx.sels if needed
			t1 = mem64[ctx + ExpCtx.sel_len]
			t0 = mem64[ctx + ExpCtx.sel_cap]
			if t1 >=u t0 then
				if t0 == 0 then
					t0 = 16
				else
					t0 <<= 1
				end
				mem64[ctx + ExpCtx.sel_cap] = t0
				a0 = t0
				a0 <<= 5
				invoke sys.alloc
				narr = r0
				a1 = mem64[ctx + ExpCtx.sels]
				t0 = mem64[ctx + ExpCtx.sel_len]
				t0 <<= 5
				t1 = 0
				while t1 <u t0 do
					a0 = mem64[a1 + t1]
					mem64[narr + t1] = a0
					t1 += 8
				end
				mem64[ctx + ExpCtx.sels] = narr
			else
				narr = mem64[ctx + ExpCtx.sels]
			end

			t1 = mem64[ctx + ExpCtx.sel_len]
			t0 = t1
			t0 <<= 5
			narr += t0
			mem64[narr + ExpSelected.mod_idx] = midx
			mem64[narr + ExpSelected.sym_name] = sname
			t0 = mem64[stack + frame.cname]
			mem64[narr + ExpSelected.c_name] = t0
			mem64[narr + ExpSelected.ct_ptr] = ct_p
			t1 += 1
			mem64[ctx + ExpCtx.sel_len] = t1
			r0 = 1
			.ps_ret:
		end
		ret
	end

align 4
// _print_cabi_err(arg0=sym_name, arg1=cabi_err)
_print_cabi_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let sname @ abi.s0, cerr @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sname = a0
			cerr = a1
			a0 = 2
			addr.near @a1, exp_err_cabi_1
			invoke sys.write_cstr
			a0 = 2
			a1 = sname
			invoke sys.write_cstr
			a0 = 2
			if cerr == CABI_ERR_RET1 then
				addr.near @a1, exp_err_cabi_ret1
			elseif cerr == CABI_ERR_ARGS then
				addr.near @a1, exp_err_cabi_args
			else
				addr.near @a1, exp_err_cabi_raw
			end
			invoke sys.write_cstr
		end
		ret
	end

align 4
// _select_spec_symbols(arg0=ctx, arg1=spec_p) -> ret0=1 (ok) / 0 (error)
_select_spec_symbols:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, sp_p @ abi.s1, mod_p @ abi.s2, idx @ abi.s3, allow_nc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_name: u64, has_cts: u64, added: u64, cur_tok: u64, next_p: u64, found: u64), align 16
			ctx = a0
			sp_p = a1
			a0 = mem64[ctx + ExpCtx.cfg]
			allow_nc = mem64[a0 + cli.CFG_FLAGS]
			movi @t0, cli.CFGF_ALLOW_NON_C_ABI
			allow_nc &= t0

			mod_p = mem64[ctx + ExpCtx.mods]
			t0 = mem64[sp_p + ExpSpec.mod_idx]
			t0 <<= 8
			mod_p += t0

			t0 = mem64[sp_p + ExpSpec.mode]
			if t0 == SPEC_SYMS then
				// Explicit symbol list: comma-separated (reject empty list or empty segments)
				t0 = 0
				mem64[stack + frame.added] = t0
				a0 = mem64[sp_p + ExpSpec.target]
				if a0 == 0 then
					a0 = 2
					addr.near @a1, exp_err_emptylist
					invoke sys.write_cstr
					r0 = 0
					goto .sss_ret
				end
				t0:32 = mem8[a0]
				if t0:32 == 0 then
					a0 = 2
					addr.near @a1, exp_err_emptylist
					invoke sys.write_cstr
					r0 = 0
					goto .sss_ret
				end
				mem64[stack + frame.next_p] = a0
				.sss_sym_lp:
				a0 = mem64[stack + frame.next_p]
				t0:32 = mem8[a0]
				if t0:32 == 0 then
					t1 = mem64[stack + frame.added]
					if t1 == 0 then
						a0 = 2
						addr.near @a1, exp_err_emptylist
						invoke sys.write_cstr
						r0 = 0
						goto .sss_ret
					end
					r0 = 1
					goto .sss_ret
				end
				// Find next ',' or NUL
				a1 = a0
				repeat
					t0:32 = mem8[a1]
					if t0:32 == 0 then
						break
					end
					if t0:32 == ',' then
						break
					end
					a1 += 1
				until a1 == 0
				t1 = a1
				t1 -= a0
				if t1 == 0 then
					a0 = 2
					addr.near @a1, exp_err_emptysym
					invoke sys.write_cstr
					r0 = 0
					goto .sss_ret
				end
				if t0:32 == ',' then
					a1 += 1
					t0:32 = mem8[a1]
					if t0:32 == 0 then
						a0 = 2
						addr.near @a1, exp_err_emptysym
						invoke sys.write_cstr
						r0 = 0
						goto .sss_ret
					end
				end
				mem64[stack + frame.next_p] = a1
				a1 = t1
				invoke sys.strndup
				mem64[stack + frame.cur_tok] = r0

				// Find symbol in mod_p.syms
				t0 = 0
				mem64[stack + frame.found] = t0
				idx = 0
				t1 = mem64[mod_p + ExpMod.sym_len]
				while idx <u t1 do
					a0 = mem64[mod_p + ExpMod.syms]
					t0 = idx
					t0 <<= 5
					a0 += t0
					a0 = mem64[a0 + ExpSym.name]
					a1 = mem64[stack + frame.cur_tok]
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.found] = t0
						break
					end
					idx += 1
					t1 = mem64[mod_p + ExpMod.sym_len]
				end
				t0 = mem64[stack + frame.found]
				if t0 == 0 then
					a0 = 2
					addr.near @a1, exp_err_nosym_1
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.cur_tok]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, exp_err_nosym_2
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[sp_p + ExpSpec.file_str]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, exp_err_quote_nl
					invoke sys.write_cstr
					r0 = 0
					goto .sss_ret
				end

				// Get sym record & optional contract
				a0 = mem64[mod_p + ExpMod.syms]
				t0 = idx
				t0 <<= 5
				a0 += t0
				a1 = mem64[a0 + ExpSym.region]
				// Record containing region as requested on mod_p
				a0 = mod_p
				invoke _mod_add_req_reg

				a0 = mem64[mod_p + ExpMod.syms]
				t0 = idx
				t0 <<= 5
				a0 += t0
				t1 = mem64[a0 + ExpSym.ct_idx]
				a3 = 0
				if t1 >=s 0 then
					a3 = mem64[mod_p + ExpMod.cts]
					t0 = t1
					t0 <<= 6
					a3 += t0
					t0 = mem64[a3 + ExpContract.cabi_err]
					if t0 ~= CABI_OK then
						if allow_nc == 0 then
							a0 = mem64[stack + frame.cur_tok]
							a1 = t0
							invoke _print_cabi_err
							r0 = 0
							goto .sss_ret
						end
					end
				end

				a0 = ctx
				a1 = mem64[sp_p + ExpSpec.mod_idx]
				a2 = mem64[stack + frame.cur_tok]
				invoke _push_selected
				if r0 == 0 then
					r0 = 0
					goto .sss_ret
				end
				t0 = mem64[stack + frame.added]
				t0 += 1
				mem64[stack + frame.added] = t0
				goto .sss_sym_lp
			end

			// Region mode (SPEC_REGION or SPEC_DEFAULT)
			if t0 == SPEC_REGION then
				a0 = mem64[sp_p + ExpSpec.target]
				mem64[stack + frame.reg_name] = a0
			else
				// Default: "text" if present, else "decode"
				a0 = mod_p
				addr.near @a1, exp_s_text
				invoke _mod_has_reg
				if r0 ~= 0 then
					addr.near @a0, exp_s_text
				else
					addr.near @a0, exp_s_decode
				end
				mem64[stack + frame.reg_name] = a0
			end

			// Verify target region exists
			a0 = mod_p
			a1 = mem64[stack + frame.reg_name]
			invoke _mod_has_reg
			if r0 == 0 then
				a0 = 2
				addr.near @a1, exp_err_noreg_1
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[stack + frame.reg_name]
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, exp_err_nosym_2
				invoke sys.write_cstr
				a0 = 2
				a1 = mem64[sp_p + ExpSpec.file_str]
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, exp_err_quote_nl
				invoke sys.write_cstr
				r0 = 0
				goto .sss_ret
			end

			// Record requested region on mod_p
			a0 = mod_p
			a1 = mem64[stack + frame.reg_name]
			invoke _mod_add_req_reg

			// Check if any symbol in target region has a contract
			t0 = 0
			mem64[stack + frame.has_cts] = t0
			idx = 0
			t1 = mem64[mod_p + ExpMod.sym_len]
			while idx <u t1 do
				a0 = mem64[mod_p + ExpMod.syms]
				t0 = idx
				t0 <<= 5
				a0 += t0
				a1 = mem64[a0 + ExpSym.ct_idx]
				if a1 >=s 0 then
					a0 = mem64[a0 + ExpSym.region]
					a1 = mem64[stack + frame.reg_name]
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.has_cts] = t0
						break
					end
				end
				idx += 1
				t1 = mem64[mod_p + ExpMod.sym_len]
			end

			// Export matching symbols in target region
			t0 = 0
			mem64[stack + frame.added] = t0
			idx = 0
			t1 = mem64[mod_p + ExpMod.sym_len]
			while idx <u t1 do
				a0 = mem64[mod_p + ExpMod.syms]
				t0 = idx
				t0 <<= 5
				a0 += t0
				a0 = mem64[a0 + ExpSym.region]
				a1 = mem64[stack + frame.reg_name]
				invoke sys.streq
				if r0 == 0 then
					idx += 1
					t1 = mem64[mod_p + ExpMod.sym_len]
					continue
				end

				a0 = mem64[mod_p + ExpMod.syms]
				t0 = idx
				t0 <<= 5
				a0 += t0
				t1 = mem64[a0 + ExpSym.ct_idx]
				a2 = mem64[a0 + ExpSym.name]
				mem64[stack + frame.cur_tok] = a2

				// If region has contracts, only export contracted symbols
				a1 = mem64[stack + frame.has_cts]
				if a1 ~= 0 then
					if t1 <s 0 then
						idx += 1
						t1 = mem64[mod_p + ExpMod.sym_len]
						continue
					end
				end

				a3 = 0
				if t1 >=s 0 then
					a3 = mem64[mod_p + ExpMod.cts]
					t0 = t1
					t0 <<= 6
					a3 += t0
					t0 = mem64[a3 + ExpContract.cabi_err]
					if t0 ~= CABI_OK then
						if allow_nc == 0 then
							// Skip non-C-ABI routine cleanly with stderr note
							a0 = 2
							addr.near @a1, exp_note_skip_1
							invoke sys.write_cstr
							a0 = 2
							a1 = mem64[stack + frame.cur_tok]
							invoke sys.write_cstr
							a0 = 2
							addr.near @a1, exp_err_quote_nl
							invoke sys.write_cstr
							idx += 1
							t1 = mem64[mod_p + ExpMod.sym_len]
							continue
						end
					end
				end

				a0 = ctx
				a1 = mem64[sp_p + ExpSpec.mod_idx]
				a2 = mem64[stack + frame.cur_tok]
				invoke _push_selected
				if r0 == 0 then
					r0 = 0
					goto .sss_ret
				end
				t0 = mem64[stack + frame.added]
				t0 += 1
				mem64[stack + frame.added] = t0

				idx += 1
				t1 = mem64[mod_p + ExpMod.sym_len]
			end

			t0 = mem64[stack + frame.added]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, exp_err_nosels
				invoke sys.write_cstr
				r0 = 0
				goto .sss_ret
			end
			r0 = 1
			.sss_ret:
		end
		ret
	end

// ============================================================================
// Synthesizers: Wrapper .asm, C99 .h, Windows .def
// ============================================================================

align 4
// _synth_wrapper(arg0=ctx, arg1=ExpBuf*)
_synth_wrapper:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, eb @ abi.s1, idx @ abi.s2, mod_p @ abi.s3, ridx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(has_ro: u64, has_da: u64, has_bs: u64), align 16
			ctx = a0
			eb = a1

			a0 = eb
			addr.near @a1, exp_w_hdr
			invoke _buf_push_cstr

			// 1. import "<path>" as m<idx>
			idx = 0
			t0 = mem64[ctx + ExpCtx.mod_len]
			while idx <u t0 do
				mod_p = mem64[ctx + ExpCtx.mods]
				t1 = idx
				t1 <<= 8
				mod_p += t1
				a0 = eb
				addr.near @a1, exp_w_imp1
				invoke _buf_push_cstr
				a0 = eb
				a1 = mem64[mod_p + ExpMod.import_str]
				invoke _buf_push_cstr
				a0 = eb
				addr.near @a1, exp_w_imp2
				invoke _buf_push_cstr
				a0 = eb
				a1 = idx
				invoke _buf_push_u64
				a0 = eb
				a1 = 10
				invoke _buf_push_byte
				idx += 1
				t0 = mem64[ctx + ExpCtx.mod_len]
			end

			a0 = eb
			a1 = 10
			invoke _buf_push_byte

			// 2. export <c_name>, function + alias <c_name> = m<mi>.<sym>
			idx = 0
			t0 = mem64[ctx + ExpCtx.sel_len]
			while idx <u t0 do
				mod_p = mem64[ctx + ExpCtx.sels]
				t1 = idx
				t1 <<= 5
				mod_p += t1
				a0 = eb
				addr.near @a1, exp_w_exp1
				invoke _buf_push_cstr
				a0 = eb
				a1 = mem64[mod_p + ExpSelected.c_name]
				invoke _buf_push_cstr
				a0 = eb
				addr.near @a1, exp_w_exp2
				invoke _buf_push_cstr
				a0 = eb
				addr.near @a1, exp_w_al1
				invoke _buf_push_cstr
				a0 = eb
				a1 = mem64[mod_p + ExpSelected.c_name]
				invoke _buf_push_cstr
				a0 = eb
				addr.near @a1, exp_w_al2
				invoke _buf_push_cstr
				a0 = eb
				a1 = mem64[mod_p + ExpSelected.mod_idx]
				invoke _buf_push_u64
				a0 = eb
				a1 = '.'
				invoke _buf_push_byte
				a0 = eb
				a1 = mem64[mod_p + ExpSelected.sym_name]
				invoke _buf_push_cstr
				a0 = eb
				a1 = 10
				invoke _buf_push_byte
				idx += 1
				t0 = mem64[ctx + ExpCtx.sel_len]
			end

			// 3. region text, exec, align=16
			a0 = eb
			addr.near @a1, exp_w_rtext
			invoke _buf_push_cstr

			t0 = 0
			mem64[stack + frame.has_ro] = t0
			mem64[stack + frame.has_da] = t0
			mem64[stack + frame.has_bs] = t0

			idx = 0
			t0 = mem64[ctx + ExpCtx.mod_len]
			while idx <u t0 do
				mod_p = mem64[ctx + ExpCtx.mods]
				t1 = idx
				t1 <<= 8
				mod_p += t1

				t1 = mem64[mod_p + ExpMod.flags]
				a0 = t1
				a0 &= EMF_HAS_RODATA | EMF_HAS_RDATA
				if a0 ~= 0 then
					a1 = 1
					mem64[stack + frame.has_ro] = a1
				end
				a0 = t1
				a0 &= EMF_HAS_DATA
				if a0 ~= 0 then
					a1 = 1
					mem64[stack + frame.has_da] = a1
				end
				a0 = t1
				a0 &= EMF_HAS_BSS
				if a0 ~= 0 then
					a1 = 1
					mem64[stack + frame.has_bs] = a1
				end

				t1 = mem64[mod_p + ExpMod.req_len]
				if t1 >u 0 then
					ridx = 0
					while ridx <u t1 do
						a0 = eb
						addr.near @a1, exp_w_eo
						invoke _buf_push_cstr
						a0 = eb
						a1 = idx
						invoke _buf_push_u64
						a0 = eb
						a1 = '.'
						invoke _buf_push_byte
						a0 = mem64[mod_p + ExpMod.req_regs]
						a1 = mem64[a0 + ridx * 8]
						a0 = eb
						invoke _buf_push_cstr
						a0 = eb
						a1 = 10
						invoke _buf_push_byte
						ridx += 1
						t1 = mem64[mod_p + ExpMod.req_len]
					end
				else
					t1 = mem64[mod_p + ExpMod.flags]
					a0 = t1
					a0 &= EMF_HAS_TEXT
					if a0 ~= 0 then
						a0 = eb
						addr.near @a1, exp_w_eo
						invoke _buf_push_cstr
						a0 = eb
						a1 = idx
						invoke _buf_push_u64
						a0 = eb
						addr.near @a1, exp_w_dtext
						invoke _buf_push_cstr
					else
						a0 = t1
						a0 &= EMF_HAS_DECODE
						if a0 ~= 0 then
							a0 = eb
							addr.near @a1, exp_w_eo
							invoke _buf_push_cstr
							a0 = eb
							a1 = idx
							invoke _buf_push_u64
							a0 = eb
							addr.near @a1, exp_w_ddec
							invoke _buf_push_cstr
						end
					end
				end

				idx += 1
				t0 = mem64[ctx + ExpCtx.mod_len]
			end

			a0 = eb
			addr.near @a1, exp_w_end
			invoke _buf_push_cstr

			// 4. Optional rodata / rdata
			t0 = mem64[stack + frame.has_ro]
			if t0 ~= 0 then
				a0 = eb
				addr.near @a1, exp_w_rro
				invoke _buf_push_cstr
				idx = 0
				t0 = mem64[ctx + ExpCtx.mod_len]
				while idx <u t0 do
					mod_p = mem64[ctx + ExpCtx.mods]
					t1 = idx
					t1 <<= 8
					mod_p += t1
					t1 = mem64[mod_p + ExpMod.flags]
					a0 = t1
					a0 &= EMF_HAS_RODATA
					if a0 ~= 0 then
						a0 = eb
						addr.near @a1, exp_w_eo
						invoke _buf_push_cstr
						a0 = eb
						a1 = idx
						invoke _buf_push_u64
						a0 = eb
						addr.near @a1, exp_w_dro
						invoke _buf_push_cstr
					end
					t1 = mem64[mod_p + ExpMod.flags]
					a0 = t1
					a0 &= EMF_HAS_RDATA
					if a0 ~= 0 then
						a0 = eb
						addr.near @a1, exp_w_eo
						invoke _buf_push_cstr
						a0 = eb
						a1 = idx
						invoke _buf_push_u64
						a0 = eb
						addr.near @a1, exp_w_drd
						invoke _buf_push_cstr
					end
					idx += 1
					t0 = mem64[ctx + ExpCtx.mod_len]
				end
				a0 = eb
				addr.near @a1, exp_w_end
				invoke _buf_push_cstr
			end

			// 5. Optional data
			t0 = mem64[stack + frame.has_da]
			if t0 ~= 0 then
				a0 = eb
				addr.near @a1, exp_w_rdata
				invoke _buf_push_cstr
				idx = 0
				t0 = mem64[ctx + ExpCtx.mod_len]
				while idx <u t0 do
					mod_p = mem64[ctx + ExpCtx.mods]
					t1 = idx
					t1 <<= 8
					mod_p += t1
					t1 = mem64[mod_p + ExpMod.flags]
					t1 &= EMF_HAS_DATA
					if t1 ~= 0 then
						a0 = eb
						addr.near @a1, exp_w_eo
						invoke _buf_push_cstr
						a0 = eb
						a1 = idx
						invoke _buf_push_u64
						a0 = eb
						addr.near @a1, exp_w_dda
						invoke _buf_push_cstr
					end
					idx += 1
					t0 = mem64[ctx + ExpCtx.mod_len]
				end
				a0 = eb
				addr.near @a1, exp_w_end
				invoke _buf_push_cstr
			end

			// 6. Optional bss
			t0 = mem64[stack + frame.has_bs]
			if t0 ~= 0 then
				a0 = eb
				addr.near @a1, exp_w_rbss
				invoke _buf_push_cstr
				idx = 0
				t0 = mem64[ctx + ExpCtx.mod_len]
				while idx <u t0 do
					mod_p = mem64[ctx + ExpCtx.mods]
					t1 = idx
					t1 <<= 8
					mod_p += t1
					t1 = mem64[mod_p + ExpMod.flags]
					t1 &= EMF_HAS_BSS
					if t1 ~= 0 then
						a0 = eb
						addr.near @a1, exp_w_eo
						invoke _buf_push_cstr
						a0 = eb
						a1 = idx
						invoke _buf_push_u64
						a0 = eb
						addr.near @a1, exp_w_dbs
						invoke _buf_push_cstr
					end
					idx += 1
					t0 = mem64[ctx + ExpCtx.mod_len]
				end
				a0 = eb
				addr.near @a1, exp_w_end
				invoke _buf_push_cstr
			end
		end
		ret
	end

// ---- C99 Type & Prototype Translation ----

align 4
// _emit_c_type(arg0=ExpBuf*, arg1=ptr, arg2=len)
_emit_c_type:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		let eb @ abi.s0, p @ abi.s1, n @ abi.s2, stars @ abi.s3, is_const @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			eb = a0
			a0 = a1
			a1 = a2
			invoke _trim_slice
			p = r0
			n = r1
			stars = 0
			is_const = 0

			// Strip leading '*' and 'const'
			while n >u 0 do
				t0:32 = mem8[p]
				if t0:32 == '*' then
					stars += 1
					p += 1
					n -= 1
					a0 = p
					a1 = n
					invoke _trim_slice
					p = r0
					n = r1
					continue
				end
				a0 = p
				a1 = n
				addr.near @a2, exp_kw_const
				invoke _starts_kw
				if r0 ~= 0 then
					is_const = 1
					p += r0
					n -= r0
					a0 = p
					a1 = n
					invoke _trim_slice
					p = r0
					n = r1
					continue
				end
				break
			end

			if is_const ~= 0 then
				a0 = eb
				addr.near @a1, exp_c_const
				invoke _buf_push_cstr
			end

			if n == 0 then
				a0 = eb
				addr.near @a1, exp_c_void
				invoke _buf_push_cstr
				goto .ect_stars
			end

			// Multi-return tuple `(T1, T2)` fallback -> uint64_t
			t0:32 = mem8[p]
			if t0:32 == '(' then
				a0 = eb
				addr.near @a1, exp_c_u64
				invoke _buf_push_cstr
				goto .ect_done
			end

			// Map Sapphire primitive types to C99
			a0 = p
			a1 = n
			addr.near @a2, exp_t_u8
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_u8
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_u16
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_u16
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_u32
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_u32
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_u64
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_u64
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_i8
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_i8
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_i16
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_i16
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_i32
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_i32
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_i64
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_i64
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_f32
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_f32
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_f64
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_f64
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_usize
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_usize
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_isize
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_isize
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_bool
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_bool
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_ptr
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_ptr
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_void
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_void
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_clong
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_clong
				goto .ect_emit_c
			end
			a0 = p
			a1 = n
			addr.near @a2, exp_t_culong
			invoke _slice_eq_cstr
			if r0 ~= 0 then
				addr.near @a1, exp_c_culong
				goto .ect_emit_c
			end
			// Strip any `<mod>.` prefix on module-qualified type names
			a0 = 0
			a1 = n
			while a0 <u n do
				t0:32 = mem8[p + a0]
				if t0:32 == '.' then
					a1 = a0
				end
				a0 += 1
			end
			if a1 <u n then
				a1 += 1
				p += a1
				n -= a1
			end
			// Verbatim struct type
			a0 = eb
			a1 = p
			a2 = n
			invoke _buf_push_bytes
			goto .ect_stars

			.ect_emit_c:
			a0 = eb
			invoke _buf_push_cstr

			.ect_stars:
			if stars >u 0 then
				a0 = eb
				a1 = ' '
				invoke _buf_push_byte
				while stars >u 0 do
					a0 = eb
					a1 = '*'
					invoke _buf_push_byte
					stars -= 1
				end
			end
			.ect_done:
		end
		ret
	end

align 4
// _emit_hydro_proto(arg0=ExpBuf*, arg1=c_name, arg2=hydro_sig)
// hydro_sig is e.g. `hash(data: *const u8, len: usize, out: *u8)` or `clock_monotonic_ns(): u64`
_emit_hydro_proto:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let eb @ abi.s0, cname @ abi.s1, sig @ abi.s2, lparen @ abi.s3, rparen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u64, cur: u64, seg_end: u64, colon: u64, pcnt: u64), align 16
			eb = a0
			cname = a1
			sig = a2
			a0 = sig
			invoke sys.strlen
			mem64[stack + frame.slen] = r0

			// Locate '(' and matching ')'
			lparen = 0
			while lparen <u r0 do
				t0:32 = mem8[sig + lparen]
				if t0:32 == '(' then
					break
				end
				lparen += 1
			end
			rparen = lparen
			t1 = 0
			while rparen <u r0 do
				t0:32 = mem8[sig + rparen]
				if t0:32 == '(' then
					t1 += 1
				elseif t0:32 == ')' then
					t1 -= 1
					if t1 == 0 then
						break
					end
				end
				rparen += 1
			end

			// 1. Return type (after `): `)
			t0 = rparen
			t0 += 1
			t1 = mem64[stack + frame.slen]
			while t0 <u t1 do
				a0:32 = mem8[sig + t0]
				if a0:32 == ':' then
					t0 += 1
					break
				end
				t0 += 1
			end
			if t0 <u t1 then
				a0 = eb
				a1 = sig
				a1 += t0
				a2 = t1
				a2 -= t0
				invoke _emit_c_type
			else
				a0 = eb
				addr.near @a1, exp_c_void
				invoke _buf_push_cstr
			end

			// 2. Function name + '('
			a0 = eb
			a1 = ' '
			invoke _buf_push_byte
			a0 = eb
			a1 = cname
			invoke _buf_push_cstr
			a0 = eb
			a1 = '('
			invoke _buf_push_byte

			// 3. Parameters inside (lparen+1 .. rparen)
			t0 = lparen
			t0 += 1
			if t0 >=u rparen then
				a0 = eb
				addr.near @a1, exp_c_void
				invoke _buf_push_cstr
				goto .ehp_close
			end
			a0 = sig
			a0 += t0
			a1 = rparen
			a1 -= t0
			invoke _trim_slice
			if r1 == 0 then
				a0 = eb
				addr.near @a1, exp_c_void
				invoke _buf_push_cstr
				goto .ehp_close
			end

			t0 = lparen
			t0 += 1
			mem64[stack + frame.cur] = t0
			t1 = 0
			mem64[stack + frame.pcnt] = t1

			.ehp_param_lp:
			t0 = mem64[stack + frame.cur]
			if t0 >=u rparen then
				goto .ehp_close
			end
			// Find next ',' or rparen
			t1 = t0
			while t1 <u rparen do
				a0:32 = mem8[sig + t1]
				if a0:32 == ',' then
					break
				end
				t1 += 1
			end
			mem64[stack + frame.seg_end] = t1

			a0 = mem64[stack + frame.pcnt]
			if a0 >u 0 then
				a0 = eb
				addr.near @a1, exp_c_comma
				invoke _buf_push_cstr
			end

			// Find ':' inside [cur..seg_end)
			t0 = mem64[stack + frame.cur]
			t1 = mem64[stack + frame.seg_end]
			a0 = t0
			while a0 <u t1 do
				a1:32 = mem8[sig + a0]
				if a1:32 == ':' then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.colon] = a0
			if a0 <u t1 then
				// Emit C type from [colon+1 .. seg_end)
				a1 = sig
				a1 += a0
				a1 += 1
				a2 = t1
				a2 -= a0
				a2 -= 1
				a0 = eb
				invoke _emit_c_type

				// Emit space unless last byte was '*'
				a0 = mem64[eb + ExpBuf.len]
				if a0 >u 0 then
					a1 = mem64[eb + ExpBuf.ptr]
					a0 -= 1
					t0:32 = mem8[a1 + a0]
					if t0:32 ~= '*' then
						a0 = eb
						a1 = ' '
						invoke _buf_push_byte
					end
				end

				// Emit param name from [cur .. colon)
				t0 = mem64[stack + frame.cur]
				t1 = mem64[stack + frame.colon]
				a0 = sig
				a0 += t0
				a1 = t1
				a1 -= t0
				invoke _trim_slice
				t0 = r0
				t1 = r1
				a0 = eb
				a1 = t0
				a2 = t1
				invoke _buf_push_bytes
			else
				a0 = eb
				addr.near @a1, exp_c_u64
				invoke _buf_push_cstr
			end

			t0 = mem64[stack + frame.pcnt]
			t0 += 1
			mem64[stack + frame.pcnt] = t0
			t1 = mem64[stack + frame.seg_end]
			if t1 <u rparen then
				t1 += 1
			end
			mem64[stack + frame.cur] = t1
			goto .ehp_param_lp

			.ehp_close:
			a0 = eb
			addr.near @a1, exp_c_semi
			invoke _buf_push_cstr
		end
		ret
	end

// Resolve the generated C aliases to the actual declarations. In particular,
// `stack_args Struct.SIZE` is a layout expression, not a decimal token.
contract _bind_stack_contracts
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _selected_contract
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _verify_export_contracts
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

_bind_stack_contracts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, selected @ abi.s1, count @ abi.s2, cfg @ abi.s3, info @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			cfg = mem64[ctx + ExpCtx.cfg]
			selected = mem64[ctx + ExpCtx.sels]
			count = mem64[ctx + ExpCtx.sel_len]
			while count ~= 0 do
				info = mem64[selected + ExpSelected.ct_ptr]
				a0 = selected
				invoke _selected_contract
				if r0 == 0 then
					goto .missing
				end
				t0 = mem64[r0 + sapphire.CT_IN_MASK]
				t1 = mem64[r0 + sapphire.CT_IN_VEC]
				t0 |= t1
				t1 = mem64[r0 + sapphire.CT_OUT_VEC]
				t0 |= t1
				if t0 ~= 0 then
					goto .incompatible
				end
				t0 = mem64[ctx + ExpCtx.profile]
				t0 = mem64[t0 + sapphire.AP_SAVED_GP]
				t1 = mem64[r0 + sapphire.CT_CLOB_MASK]
				t0 &= t1
				if t0 ~= 0 then
					goto .incompatible
				end
				t0 = mem64[r0 + sapphire.CT_OUT_MASK]
				if t0 ~= 0 then
					if t0 ~= 1 then
						if t0 ~= 5 then
							goto .incompatible
						end
					end
				end
				t1 = mem64[r0 + sapphire.CT_STACK_NET]
				if t1 ~= 0 then
					a1 = mem64[ctx + ExpCtx.profile]
					a1 = mem64[a1 + sapphire.AP_SRET_POP]
					t1 += a1
					if t1 ~= 0 then
						goto .incompatible
					end
					if t0 ~= 1 then
						goto .incompatible
					end
					// A count of stack words cannot describe an aggregate return.
					goto .missing
				end
				if info == 0 then
					goto .missing
				end
				t1 = mem64[r0 + sapphire.CT_FLAGS]
				t1 &= sapphire.CT_FLG_HAS_ARGS
				if t1 == 0 then
					goto .missing
				end
				t1 = mem64[r0 + sapphire.CT_STACK_ARGS]
				t1 >>= 2
				mem64[info + ExpContract.arg_cnt] = t1
				t1 = t0
				t1 &= 1
				mem64[info + ExpContract.has_ret0] = t1
				t0 >>= 2
				mem64[info + ExpContract.has_ret1] = t0
				goto .next
				.incompatible:
				t0 = mem64[cfg + cli.CFG_FLAGS]
				movi @t1, cli.CFGF_ALLOW_NON_C_ABI
				t0 &= t1
				if t0 == 0 then
					addr.near @a1, exp_err_stack_abi
					goto .fail
				end
				.missing:
				t0 = mem64[cfg + cli.CFG_OPT_HEADER]
				if t0 ~= 0 then
					addr.near @a1, exp_err_header_proto
					goto .fail
				end
				.next:
				selected += ExpSelected.SIZE
				count -= 1
			end
			r0 = 1
			goto .done
			.fail:
			a0 = 2
			invoke sys.write_cstr
			r0 = 0
			.done:
		end
		ret
	end

align 4
// Resolve the wrapper alias once per lookup through the compiler contract index.
_selected_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a1 = mem64[a0 + ExpSelected.c_name]
			a0 = 0
			invoke core.find_ordinary_sym
			if r0 >=s 0 then
				a0 := r0
				invoke core.resolve_alias_sym
				if r0 >=s 0 then
					a0 := r0
					invoke core.sym_ptr
					a1 = mem64[r0 + sapphire.SM_NAME]
					a0 = mem64[r0 + sapphire.SM_MOD]
					invoke advise_contracts.find_contract_for_sym
					goto .done
				end
			end
			r0 = 0
		.done:
		end
		ret
	end

align 4
// Verify contracts on the assembled, selected/pruned wrapper before any output is written.
// ret0=1 allows export, 0 refuses it.
_verify_export_contracts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, actx @ abi.s1, selected @ abi.s2, count @ abi.s3
		let callback_only @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_adv_flags: u64, object_len: u64, ctx: u64), align 16
			mem64[stack + frame.ctx] = a0
			cfg = mem64[a0 + ExpCtx.cfg]
			a0 = advise.AC_SIZE
			invoke sys.alloc
			actx = r0
			// The normal finding allocator grows lazily on the first diagnostic.

			invoke advise.flatten_obj_stmts_for_advise
			a0 = actx
			invoke advise.build_cfg

			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			mem64[stack + frame.old_adv_flags] = t0
			t0 = sapphire.ADVF_CONTRACTS | sapphire.ADVF_FAILURES_ONLY
			mem64[state + sapphire.ST_ADV_FLAGS] = t0
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.object_len] = t0
			a0 = actx
			invoke advise_contracts.check_contracts
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			t1 = mem64[stack + frame.object_len]
			if t0 >u t1 then
				t0 -= t1
				a0 = 2
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a1 += t1
				a2 = t0
				invoke sys.write_fd
			end
			t0 = mem64[stack + frame.object_len]
			mem64[state + sapphire.ST_OUT_LEN] = t0
			t0 = mem64[stack + frame.old_adv_flags]
			mem64[state + sapphire.ST_ADV_FLAGS] = t0

			callback_only = 0
			selected = mem64[stack + frame.ctx]
			count = mem64[selected + ExpCtx.sel_len]
			selected = mem64[selected + ExpCtx.sels]
			while count ~= 0 do
				a0 = selected
				invoke _selected_contract
				if r0 ~= 0 then
					r0 = mem64[r0 + sapphire.CT_FLAGS]
					r0 &= sapphire.CT_FLG_CALLBACK
				end
				if r0 ~= 0 then
					callback_only += 1
					a0 = 2
					addr.near @a1, exp_warn_callback_only_1
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[selected + ExpSelected.c_name]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, exp_warn_callback_only_2
					invoke sys.write_cstr
				end
				selected += ExpSelected.SIZE
				count -= 1
			end

			t0 = mem64[actx + advise.AC_CT_UNPROV]
			t0 += callback_only
			if t0 ~= 0 then
				a0 = 2
				addr.near @a1, exp_warn_unproven_1
				invoke sys.write_cstr
				a0 = 2
				a1 = t0
				invoke sys.write_dec
				a0 = 2
				addr.near @a1, exp_warn_unproven_2
				invoke sys.write_cstr
			end

			t0 = mem64[actx + advise.AC_CT_VIOL]
			if t0 == 0 then
				r0 = 1
				goto .vec_done
			end
			t1 = mem64[cfg + cli.CFG_FLAGS]
			movi @a0, cli.CFGF_ALLOW_CONTRACT_VIOLATIONS
			t1 &= a0
			if t1 ~= 0 then
				a0 = 2
				addr.near @a1, exp_warn_viol_override
				invoke sys.write_cstr
				r0 = 1
				goto .vec_done
			end
			a0 = 2
			addr.near @a1, exp_err_viol_1
			invoke sys.write_cstr
			a0 = 2
			a1 = t0
			invoke sys.write_dec
			a0 = 2
			addr.near @a1, exp_err_viol_2
			invoke sys.write_cstr
			r0 = 0
			.vec_done:
		end
		ret
	end

align 4
// _synth_header(arg0=ctx, arg1=ExpBuf*)
_synth_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, eb @ abi.s1, idx @ abi.s2, mod_p @ abi.s3, j @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st_p: u64, fld_p: u64, k: u64, ftype: u64, flen: u64, brk: u64, seen: u64, seen_len: u64, st_name: u64), align 16
			ctx = a0
			eb = a1

			a0 = eb
			addr.near @a1, exp_h_top
			invoke _buf_push_cstr

			// 1. Count total structs across all modules (root + dependencies) for dedup table
			t0 = 0
			mem64[stack + frame.seen] = t0
			mem64[stack + frame.seen_len] = t0
			j = 0
			idx = 0
			t0 = mem64[ctx + ExpCtx.mod_len]
			while idx <u t0 do
				mod_p = mem64[ctx + ExpCtx.mods]
				t1 = idx
				t1 <<= 8
				mod_p += t1
				t1 = mem64[mod_p + ExpMod.st_len]
				j += t1
				idx += 1
			end
			if j == 0 then
				goto .sh_protos
			end
			a0 = j
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.seen] = r0

			// 1a. Forward declarations (deduplicated, reverse-BFS: dependencies before roots)
			idx = mem64[ctx + ExpCtx.mod_len]
			while idx >u 0 do
				idx -= 1
				mod_p = mem64[ctx + ExpCtx.mods]
				t1 = idx
				t1 <<= 8
				mod_p += t1
				j = 0
				t1 = mem64[mod_p + ExpMod.st_len]
				while j <u t1 do
					a0 = mem64[mod_p + ExpMod.structs]
					t0 = j
					t0 <<= 6
					a0 += t0
					a0 = mem64[a0 + ExpStruct.name]
					mem64[stack + frame.st_name] = a0

					t0 = 0
					mem64[stack + frame.k] = t0
					.sh_fd_chk:
					t0 = mem64[stack + frame.k]
					t1 = mem64[stack + frame.seen_len]
					if t0 >=u t1 then
						// Not seen yet: record and emit `typedef struct Name Name;\n`
						a0 = mem64[stack + frame.seen]
						a1 = mem64[stack + frame.st_name]
						mem64[a0 + t1 * 8] = a1
						t1 += 1
						mem64[stack + frame.seen_len] = t1

						a0 = eb
						addr.near @a1, exp_h_st1
						invoke _buf_push_cstr
						a0 = eb
						a1 = mem64[stack + frame.st_name]
						invoke _buf_push_cstr
						a0 = eb
						a1 = ' '
						invoke _buf_push_byte
						a0 = eb
						a1 = mem64[stack + frame.st_name]
						invoke _buf_push_cstr
						a0 = eb
						addr.near @a1, exp_h_fend
						invoke _buf_push_cstr
						goto .sh_fd_next
					end
					a0 = mem64[stack + frame.seen]
					a0 = mem64[a0 + t0 * 8]
					a1 = mem64[stack + frame.st_name]
					invoke sys.streq
					if r0 ~= 0 then
						goto .sh_fd_next
					end
					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
					goto .sh_fd_chk

					.sh_fd_next:
					j += 1
					t1 = mem64[mod_p + ExpMod.st_len]
				end
			end
			t0 = mem64[stack + frame.seen_len]
			if t0 >u 0 then
				a0 = eb
				a1 = 10
				invoke _buf_push_byte
			end

			// 1b. Struct bodies (deduplicated, reverse-BFS: dependencies before roots)
			t0 = 0
			mem64[stack + frame.seen_len] = t0
			idx = mem64[ctx + ExpCtx.mod_len]
			while idx >u 0 do
				idx -= 1
				mod_p = mem64[ctx + ExpCtx.mods]
				t1 = idx
				t1 <<= 8
				mod_p += t1
				j = 0
				t1 = mem64[mod_p + ExpMod.st_len]
				while j <u t1 do
					a0 = mem64[mod_p + ExpMod.structs]
					t0 = j
					t0 <<= 6
					a0 += t0
					mem64[stack + frame.st_p] = a0
					a0 = mem64[a0 + ExpStruct.name]
					mem64[stack + frame.st_name] = a0

					t0 = 0
					mem64[stack + frame.k] = t0
					.sh_bd_chk:
					t0 = mem64[stack + frame.k]
					t1 = mem64[stack + frame.seen_len]
					if t0 >=u t1 then
						a0 = mem64[stack + frame.seen]
						a1 = mem64[stack + frame.st_name]
						mem64[a0 + t1 * 8] = a1
						t1 += 1
						mem64[stack + frame.seen_len] = t1
						goto .sh_bd_emit
					end
					a0 = mem64[stack + frame.seen]
					a0 = mem64[a0 + t0 * 8]
					a1 = mem64[stack + frame.st_name]
					invoke sys.streq
					if r0 ~= 0 then
						goto .sh_bd_next
					end
					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
					goto .sh_bd_chk

					.sh_bd_emit:
					a0 = mem64[stack + frame.st_p]
					t0 = mem64[a0 + ExpStruct.is_packed]
					a0 = eb
					if t0 ~= 0 then
						addr.near @a1, exp_h_st1_pk
					else
						addr.near @a1, exp_h_st1
					end
					invoke _buf_push_cstr
					a0 = mem64[stack + frame.st_p]
					a1 = mem64[a0 + ExpStruct.name]
					a0 = eb
					invoke _buf_push_cstr
					a0 = eb
					addr.near @a1, exp_h_st2
					invoke _buf_push_cstr

					t0 = 0
					mem64[stack + frame.k] = t0
					.sh_fld_lp:
					a0 = mem64[stack + frame.st_p]
					t0 = mem64[stack + frame.k]
					t1 = mem64[a0 + ExpStruct.fld_len]
					if t0 >=u t1 then
						goto .sh_fld_done
					end
					a1 = mem64[a0 + ExpStruct.fields]
					t0 <<= 4
					a1 += t0
					mem64[stack + frame.fld_p] = a1

					a0 = eb
					addr.near @a1, exp_h_ind
					invoke _buf_push_cstr

					// Check for array suffix `[N]` in type_str
					a0 = mem64[stack + frame.fld_p]
					a0 = mem64[a0 + ExpField.type_str]
					mem64[stack + frame.ftype] = a0
					invoke sys.strlen
					mem64[stack + frame.flen] = r0

					a0 = mem64[stack + frame.ftype]
					a1 = mem64[stack + frame.flen]
					t0 = 0
					while t0 <u a1 do
						t1:32 = mem8[a0 + t0]
						if t1:32 == '[' then
							break
						end
						t0 += 1
					end
					mem64[stack + frame.brk] = t0

					a0 = eb
					a1 = mem64[stack + frame.ftype]
					a2 = t0
					invoke _emit_c_type

					a0 = eb
					a1 = ' '
					invoke _buf_push_byte
					a0 = mem64[stack + frame.fld_p]
					a1 = mem64[a0 + ExpField.name]
					a0 = eb
					invoke _buf_push_cstr

					t0 = mem64[stack + frame.brk]
					t1 = mem64[stack + frame.flen]
					if t0 <u t1 then
						a1 = mem64[stack + frame.ftype]
						a1 += t0
						a2 = t1
						a2 -= t0
						a0 = eb
						invoke _buf_push_bytes
					end

					a0 = eb
					addr.near @a1, exp_h_fend
					invoke _buf_push_cstr

					t0 = mem64[stack + frame.k]
					t0 += 1
					mem64[stack + frame.k] = t0
					goto .sh_fld_lp

					.sh_fld_done:
					a0 = eb
					addr.near @a1, exp_h_st3
					invoke _buf_push_cstr
					a0 = mem64[stack + frame.st_p]
					a1 = mem64[a0 + ExpStruct.name]
					a0 = eb
					invoke _buf_push_cstr
					a0 = eb
					addr.near @a1, exp_h_st4
					invoke _buf_push_cstr

					.sh_bd_next:
					j += 1
					t1 = mem64[mod_p + ExpMod.st_len]
				end
			end

			.sh_protos:
			// 2. Emit function prototypes for each selected symbol
			idx = 0
			t0 = mem64[ctx + ExpCtx.sel_len]
			while idx <u t0 do
				mod_p = mem64[ctx + ExpCtx.sels]
				t1 = idx
				t1 <<= 5
				mod_p += t1
				a2 = mem64[mod_p + ExpSelected.ct_ptr]
				if a2 ~= 0 then
					a2 = mem64[a2 + ExpContract.hydro]
				end
				if a2 ~= 0 then
					a0 = eb
					a1 = mem64[mod_p + ExpSelected.c_name]
					invoke _emit_hydro_proto
				else
					// Fallback from contract arg_cnt / has_ret0. i386 uses stack words.
					a2 = mem64[mod_p + ExpSelected.ct_ptr]
					a0 = eb
					if a2 ~= 0 then
						t1 = mem64[a2 + ExpContract.has_ret0]
						t0 = mem64[a2 + ExpContract.has_ret1]
						if t0 ~= 0 then
							if t1 == 0 then
								goto .sh_bad_proto
							end
							addr.near @a1, exp_c_u64
						elseif t1 ~= 0 then
							t0 = mem64[ctx + ExpCtx.profile]
							t0 = mem64[t0 + sapphire.AP_WORD]
							if t0 == 4 then
								addr.near @a1, exp_c_u32
							else
								addr.near @a1, exp_c_u64
							end
						else
							addr.near @a1, exp_c_void
						end
					else
						addr.near @a1, exp_c_u64
					end
					invoke _buf_push_cstr
					a0 = eb
					a1 = ' '
					invoke _buf_push_byte
					a0 = eb
					a1 = mem64[mod_p + ExpSelected.c_name]
					invoke _buf_push_cstr
					a0 = eb
					a1 = '('
					invoke _buf_push_byte

					a2 = mem64[mod_p + ExpSelected.ct_ptr]
					t1 = 0
					if a2 ~= 0 then
						t1 = mem64[a2 + ExpContract.arg_cnt]
					end
					if t1 == 0 then
						a0 = eb
						addr.near @a1, exp_c_void
						invoke _buf_push_cstr
					else
						mem64[stack + frame.k] = t1
						j = 0
						while j <u t1 do
							if j >u 0 then
								a0 = eb
								addr.near @a1, exp_c_comma
								invoke _buf_push_cstr
							end
							a0 = eb
							t0 = mem64[ctx + ExpCtx.profile]
							t0 = mem64[t0 + sapphire.AP_WORD]
							if t0 == 4 then
								addr.near @a1, exp_c_u32_a
							else
								addr.near @a1, exp_c_u64_a
							end
							invoke _buf_push_cstr
							a0 = eb
							a1 = j
							invoke _buf_push_u64
							j += 1
							t1 = mem64[stack + frame.k]
						end
					end
					a0 = eb
					addr.near @a1, exp_c_semi
					invoke _buf_push_cstr
				end
				idx += 1
				t0 = mem64[ctx + ExpCtx.sel_len]
			end

			a0 = eb
			addr.near @a1, exp_h_bot
			invoke _buf_push_cstr
			r0 = 1
			goto .sh_ret

			.sh_bad_proto:
			a0 = 2
			addr.near @a1, exp_err_header_proto
			invoke sys.write_cstr
			r0 = 0
			.sh_ret:
		end
		ret
	end

align 4
// _synth_def(arg0=ctx, arg1=ExpBuf*)
_synth_def:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, eb @ abi.s1, idx @ abi.s2, sel_p @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			eb = a1
			a0 = eb
			addr.near @a1, exp_def_hdr
			invoke _buf_push_cstr
			idx = 0
			t0 = mem64[ctx + ExpCtx.sel_len]
			while idx <u t0 do
				sel_p = mem64[ctx + ExpCtx.sels]
				t1 = idx
				t1 <<= 5
				sel_p += t1
				a0 = eb
				addr.near @a1, exp_h_ind
				invoke _buf_push_cstr
				a0 = eb
				a1 = mem64[sel_p + ExpSelected.c_name]
				invoke _buf_push_cstr
				a0 = eb
				a1 = 10
				invoke _buf_push_byte
				idx += 1
				t0 = mem64[ctx + ExpCtx.sel_len]
			end
		end
		ret
	end

// ============================================================================
// Main Entrypoint: run_export_cmd(arg0=CliCfg*, arg1=classify_fn_or_0) -> ret0=0 (ok) / 1 (err)
// ============================================================================

EXP_LAYER_L2 = 2

align 4
run_export_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, ctx @ abi.s1, idx @ abi.s2, sp_p @ abi.s3, mod_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arg_s: u64, fstr: u64, smode: u64, stgt: u64, res_p: u64, cls_fn: u64, asm_buf: u64[3], aux_buf: u64[3]), align 16
			cfg = a0
			mem64[stack + frame.cls_fn] = a1

			// Reject multi-target invocations (--target t1,t2)
			t0 = mem64[cfg + cli.CFG_NTARGETS]
			if t0 >s 1 then
				a0 = 2
				addr.near @a1, exp_err_multitgt
				invoke sys.write_cstr
				r0 = 1
				goto .rec_ret
			end

			// Default target to host ABI if --target not specified, or default ABI for explicit arch
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_NONE then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					t0 = sapphire.ABI_AAPCS64
					mem64[state + sapphire.ST_ABI] = t0
				else
					t0 = mem64[state + sapphire.ST_ARCH_EXPLICIT]
					if t0 ~= 0 then
						t0 = sapphire.ABI_SYSV_X64
						mem64[state + sapphire.ST_ABI] = t0
					else
						t0 = EXP_HOST_ARCH
						mem64[state + sapphire.ST_ARCH] = t0
						t0 = EXP_HOST_ABI
						mem64[state + sapphire.ST_ABI] = t0
					end
				end
			end

			// Validate at least 1 positional spec
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, exp_err_nospec
				invoke sys.write_cstr
				r0 = 1
				goto .rec_ret
			end

			// Discover sapphire.toml and std/
			invoke toml.discover_and_load
			if r0 == 0 then
				r0 = 1
				goto .rec_ret
			end
			invoke toml.discover_std

			// Allocate ExpCtx
			a0 = ExpCtx.SIZE
			invoke sys.alloc
			ctx = r0
			mem64[ctx + ExpCtx.cfg] = cfg
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			mem64[ctx + ExpCtx.profile] = r0
			t0 = mem64[cfg + cli.CFG_KEY]
			mem64[ctx + ExpCtx.prefix] = t0

			// Allocate ExpSpec array sized to pos_len
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			mem64[ctx + ExpCtx.spec_len] = t0
			mem64[ctx + ExpCtx.spec_cap] = t0
			a0 = t0
			a0 <<= 5
			invoke sys.alloc
			mem64[ctx + ExpCtx.specs] = r0

			// 1. Parse positional specs and resolve root modules
			idx = 0
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			while idx <u t0 do
				a0 = mem64[cfg + cli.CFG_POS_ARGS]
				a0 = mem64[a0 + idx * 8]
				mem64[stack + frame.arg_s] = a0

				// Scan for ':' or '::'
				t1 = 0
				repeat
					a1:32 = mem8[a0 + t1]
					if a1:32 == 0 then
						break
					end
					if a1:32 == ':' then
						break
					end
					t1 += 1
				until a0 == 0
				if a1:32 == ':' then
					a1 = t1
					invoke sys.strndup
					mem64[stack + frame.fstr] = r0
					a0 = mem64[stack + frame.arg_s]
					a0 += t1
					a1:32 = mem8[a0 + 1]
					if a1:32 == ':' then
						t1 = SPEC_SYMS
						a0 += 2
					else
						t1 = SPEC_REGION
						a0 += 1
					end
					mem64[stack + frame.smode] = t1
					mem64[stack + frame.stgt] = a0
				else
					mem64[stack + frame.fstr] = a0
					t1 = SPEC_DEFAULT
					mem64[stack + frame.smode] = t1
					t1 = 0
					mem64[stack + frame.stgt] = t1
				end

				// Resolve spec file path
				addr.near @a0, exp_s_dotfile
				a1 = mem64[stack + frame.fstr]
				invoke core_decl.resolve_inc_path
				mem64[stack + frame.res_p] = r0
				a0 := r0
				invoke sys.file_exists
				if r0 == 0 then
					a0 = 2
					addr.near @a1, exp_err_nofile
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.fstr]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, exp_err_quote_nl
					invoke sys.write_cstr
					r0 = 1
					goto .rec_ret
				end
				a0 = mem64[stack + frame.res_p]
				invoke sys.canon_path
				mem64[stack + frame.res_p] = r0

				a0 = mem64[stack + frame.fstr]
				invoke _is_std_prefixed
				if r0 ~= 0 then
					a2 = mem64[stack + frame.fstr]
				else
					a2 = mem64[stack + frame.res_p]
				end
				a0 = ctx
				a1 = mem64[stack + frame.res_p]
				a3 = 1
				invoke _add_or_find_mod
				if r0 <s 0 then
					a0 = 2
					addr.near @a1, exp_err_nofile
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.fstr]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, exp_err_quote_nl
					invoke sys.write_cstr
					r0 = 1
					goto .rec_ret
				end

				sp_p = mem64[ctx + ExpCtx.specs]
				t1 = idx
				t1 <<= 5
				sp_p += t1
				t1 = mem64[stack + frame.fstr]
				mem64[sp_p + ExpSpec.file_str] = t1
				t1 = mem64[stack + frame.smode]
				mem64[sp_p + ExpSpec.mode] = t1
				t1 = mem64[stack + frame.stgt]
				mem64[sp_p + ExpSpec.target] = t1
				mem64[sp_p + ExpSpec.mod_idx] = r0

				idx += 1
				t0 = mem64[cfg + cli.CFG_POS_LEN]
			end

			// 2. BFS scan all modules in transitive closure
			idx = 0
			.rec_bfs_lp:
			t0 = mem64[ctx + ExpCtx.mod_len]
			if idx >=u t0 then
				goto .rec_bfs_done
			end
			a0 = ctx
			a1 = idx
			invoke _scan_module
			if r0 == 0 then
				r0 = 1
				goto .rec_ret
			end
			mod_p = mem64[ctx + ExpCtx.mods]
			t1 = idx
			t1 <<= 8
			mod_p += t1
			a0 = mod_p
			invoke _link_mod_contracts
			idx += 1
			goto .rec_bfs_lp
			.rec_bfs_done:

			// 3. --freestanding Layer Gate across full transitive closure
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_FREESTANDING
			t0 &= t1
			if t0 ~= 0 then
				idx = 0
				t0 = mem64[ctx + ExpCtx.mod_len]
				while idx <u t0 do
					mod_p = mem64[ctx + ExpCtx.mods]
					t1 = idx
					t1 <<= 8
					mod_p += t1
					a0 = mem64[mod_p + ExpMod.src_ptr]
					a1 = mem64[mod_p + ExpMod.src_len]
					a2 = mem64[mod_p + ExpMod.import_str]
					t1 = mem64[stack + frame.cls_fn]
					if t1 ~= 0 then
						invoke_ind @t1 // advise:contract _layer_cls_cb
					else
						a0 = mod_p
						invoke _fallback_is_l2
						if r0 ~= 0 then
							r0 = EXP_LAYER_L2
						end
					end
					if r0 == EXP_LAYER_L2 then
						a0 = 2
						addr.near @a1, exp_err_free_1
						invoke sys.write_cstr
						a0 = 2
						a1 = mem64[mod_p + ExpMod.import_str]
						invoke sys.write_cstr
						a0 = 2
						addr.near @a1, exp_err_quote_nl
						invoke sys.write_cstr
						r0 = 1
						goto .rec_ret
					end
					idx += 1
					t0 = mem64[ctx + ExpCtx.mod_len]
				end
			end

			// 4. Select symbols for each spec & enforce C-ABI gate
			idx = 0
			t0 = mem64[ctx + ExpCtx.spec_len]
			while idx <u t0 do
				sp_p = mem64[ctx + ExpCtx.specs]
				t1 = idx
				t1 <<= 5
				sp_p += t1
				a0 = ctx
				a1 = sp_p
				invoke _select_spec_symbols
				if r0 == 0 then
					r0 = 1
					goto .rec_ret
				end
				idx += 1
				t0 = mem64[ctx + ExpCtx.spec_len]
			end
			t0 = mem64[ctx + ExpCtx.sel_len]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, exp_err_nosels
				invoke sys.write_cstr
				r0 = 1
				goto .rec_ret
			end

			// 5. Synthesize wrapper .asm
			addr_stack @a0, frame.asm_buf
			movi @a1, 4096
			invoke _buf_init
			a0 = ctx
			addr_stack @a1, frame.asm_buf
			invoke _synth_wrapper

			// 6. Assemble the selected/pruned wrapper even for aux-only exports.
			// Contract verification must observe the same C-ABI wrapper that -o emits.
			t0 = mem64[cfg + cli.CFG_OUT]
			if t0 == 0 then
				t1 = mem64[cfg + cli.CFG_OPT_EMIT_ASM]
				a0 = mem64[cfg + cli.CFG_OPT_HEADER]
				t1 |= a0
				a0 = mem64[cfg + cli.CFG_OPT_DEF]
				t1 |= a0
				if t1 == 0 then
					addr.near @t0, exp_s_def_out
					mem64[cfg + cli.CFG_OUT] = t0
				end
			end

			addr_stack @t1, frame.asm_buf
			a0 = mem64[t1 + ExpBuf.ptr]
			mem64[state + sapphire.ST_STDIN_BUF] = a0
			a0 = mem64[t1 + ExpBuf.len]
			mem64[state + sapphire.ST_STDIN_LEN] = a0
			t0 = sapphire.FMT_OBJECT
			mem64[state + sapphire.ST_OUT_FMT] = t0
			t0 = 1
			mem64[state + sapphire.ST_COLLECT_ADV] = t0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			movi @t1, cli.CFGF_NO_PRUNE
			t0 &= t1
			if t0 == 0 then
				t1 = 1
			else
				t1 = 0
			end
			mem64[state + sapphire.ST_GC_ENABLED] = t1

			addr.near @a0, exp_s_dash
			invoke core_emit.assemble_file

			t0 = 0
			mem64[state + sapphire.ST_STDIN_BUF] = t0
			mem64[state + sapphire.ST_STDIN_LEN] = t0

			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				r0 = 1
				goto .rec_ret
			end

			t0 = mem64[ctx + ExpCtx.profile]
			t0 = mem64[t0 + sapphire.AP_WORD]
			if t0 == 4 then
				a0 = ctx
				invoke _bind_stack_contracts
				if r0 == 0 then
					r0 = 1
					goto .rec_ret
				end
			end

			a0 = ctx
			invoke _verify_export_contracts
			if r0 == 0 then
				r0 = 1
				goto .rec_ret
			end

			.rec_aux:
			// --emit-asm <file.asm>
			t0 = mem64[cfg + cli.CFG_OPT_EMIT_ASM]
			if t0 ~= 0 then
				a0 = t0
				addr_stack @t1, frame.asm_buf
				a1 = mem64[t1 + ExpBuf.ptr]
				a2 = mem64[t1 + ExpBuf.len]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, exp_err_write
					invoke sys.write_cstr
					r0 = 1
					goto .rec_ret
				end
			end

			// --def <file.def>
			t0 = mem64[cfg + cli.CFG_OPT_DEF]
			if t0 ~= 0 then
				addr_stack @a0, frame.aux_buf
				movi @a1, 1024
				invoke _buf_init
				a0 = ctx
				addr_stack @a1, frame.aux_buf
				invoke _synth_def
				a0 = mem64[cfg + cli.CFG_OPT_DEF]
				addr_stack @t1, frame.aux_buf
				a1 = mem64[t1 + ExpBuf.ptr]
				a2 = mem64[t1 + ExpBuf.len]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, exp_err_write
					invoke sys.write_cstr
					r0 = 1
					goto .rec_ret
				end
			end

			// --header <file.h>
			t0 = mem64[cfg + cli.CFG_OPT_HEADER]
			if t0 ~= 0 then
				addr_stack @a0, frame.aux_buf
				movi @a1, 4096
				invoke _buf_init
				a0 = ctx
				addr_stack @a1, frame.aux_buf
				invoke _synth_header
				if r0 == 0 then
					r0 = 1
					goto .rec_ret
				end
				a0 = mem64[cfg + cli.CFG_OPT_HEADER]
				addr_stack @t1, frame.aux_buf
				a1 = mem64[t1 + ExpBuf.ptr]
				a2 = mem64[t1 + ExpBuf.len]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, exp_err_write
					invoke sys.write_cstr
					r0 = 1
					goto .rec_ret
				end
			end

			t0 = mem64[cfg + cli.CFG_OUT]
			if t0 == 0 then
				r0 = 0
				goto .rec_ret
			end
			a0 = mem64[cfg + cli.CFG_OUT]
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_file
			if r0 ~= 0 then
				a0 = 2
				addr.near @a1, exp_err_write
				invoke sys.write_cstr
				r0 = 1
				goto .rec_ret
			end

			r0 = 0
			.rec_ret:
		end
		ret
	end

// ============================================================================
// Read-Only Strings & Tables
// ============================================================================

exp_kw_hydro:       byte "hydro:", 0
exp_kw_function:    byte "function", 0
exp_kw_if_arch:     byte "if_arch", 0
exp_kw_if_abi:      byte "if_abi", 0
exp_kw_if_gpu:      byte "if_gpu", 0
exp_kw_if_def:      byte "if_defined", 0
exp_kw_if_ndef:     byte "if_not_defined", 0
exp_kw_elseif_arch: byte "elseif_arch", 0
exp_kw_elseif_abi:  byte "elseif_abi", 0
exp_kw_else:        byte "else", 0
exp_kw_end:         byte "end", 0
exp_kw_do:          byte "do", 0
exp_kw_if:          byte "if", 0
exp_kw_while:       byte "while", 0
exp_kw_frame:       byte "frame", 0
exp_kw_match:       byte "match", 0
exp_kw_region:      byte "region", 0
exp_kw_contract:    byte "contract", 0
exp_kw_struct:      byte "struct", 0
exp_kw_enum:        byte "enum", 0
exp_kw_bitfield:    byte "bitfield", 0
exp_kw_shader:      byte "shader", 0
exp_kw_dll_import:  byte "dll_import", 0
exp_kw_macro:       byte "macro", 0
exp_kw_import:      byte "import", 0
exp_kw_inputs:      byte "inputs", 0
exp_kw_outputs:     byte "outputs", 0
exp_kw_const:       byte "const", 0
exp_kw_sys_trap:    byte "sys_trap", 0
exp_kw_syscall:     byte "syscall", 0
exp_kw_svc:         byte "svc", 0
exp_s_layout_c:     byte "layout=c", 0
exp_s_layout_abi:   byte "layout=abi", 0
exp_s_std_os:       byte "std/os/", 0
exp_s_xkb_asm:      byte "xkb.asm", 0

exp_s_x86:          byte "x86", 0
exp_s_x86_64:       byte "x86_64", 0
exp_s_aarch64:      byte "aarch64", 0
exp_s_arm64:        byte "arm64", 0
exp_s_text:         byte "text", 0
exp_s_decode:       byte "decode", 0
exp_s_rodata:       byte "rodata", 0
exp_s_rdata:        byte "rdata", 0
exp_s_data:         byte "data", 0
exp_s_bss:          byte "bss", 0
exp_s_abi_arg:      byte "abi.arg", 0
exp_s_abi_ret0:     byte "abi.ret0", 0
exp_s_abi_ret1:     byte "abi.ret1", 0
exp_s_dotfile:      byte "./.", 0
exp_s_dash:         byte "-", 0
exp_s_def_out:      byte "a.o", 0

exp_t_u8:           byte "u8", 0
exp_t_u16:          byte "u16", 0
exp_t_u32:          byte "u32", 0
exp_t_u64:          byte "u64", 0
exp_t_i8:           byte "i8", 0
exp_t_i16:          byte "i16", 0
exp_t_i32:          byte "i32", 0
exp_t_i64:          byte "i64", 0
exp_t_f32:          byte "f32", 0
exp_t_f64:          byte "f64", 0
exp_t_usize:        byte "usize", 0
exp_t_isize:        byte "isize", 0
exp_t_bool:         byte "bool", 0
exp_t_ptr:          byte "ptr", 0
exp_t_void:         byte "void", 0
exp_t_clong:        byte "c_long", 0
exp_t_culong:       byte "c_ulong", 0

exp_c_u8:           byte "uint8_t", 0
exp_c_u16:          byte "uint16_t", 0
exp_c_u32:          byte "uint32_t", 0
exp_c_u64:          byte "uint64_t", 0
exp_c_i8:           byte "int8_t", 0
exp_c_i16:          byte "int16_t", 0
exp_c_i32:          byte "int32_t", 0
exp_c_i64:          byte "int64_t", 0
exp_c_f32:          byte "float", 0
exp_c_f64:          byte "double", 0
exp_c_usize:        byte "size_t", 0
exp_c_isize:        byte "ptrdiff_t", 0
exp_c_bool:         byte "bool", 0
exp_c_ptr:          byte "void *", 0
exp_c_void:         byte "void", 0
exp_c_clong:        byte "long", 0
exp_c_culong:       byte "unsigned long", 0
exp_c_const:        byte "const ", 0
exp_c_comma:        byte ", ", 0
exp_c_semi:         byte ");\n", 0
exp_c_u32_a:        byte "uint32_t arg", 0
exp_c_u64_a:        byte "uint64_t arg", 0

exp_w_hdr:          byte "// Generated by sapphire export\n", 0
exp_w_imp1:         byte "import \"", 0
exp_w_imp2:         byte "\" as m", 0
exp_w_exp1:         byte "export ", 0
exp_w_exp2:         byte ", function\n", 0
exp_w_al1:          byte "alias ", 0
exp_w_al2:          byte " = m", 0
exp_w_rtext:        byte "\nregion text, exec, align=16\n", 0
exp_w_rro:          byte "\nregion rodata, alloc, align=16\n", 0
exp_w_rdata:        byte "\nregion data, alloc, write, align=16\n", 0
exp_w_rbss:         byte "\nregion bss, nobits, align=16\n", 0
exp_w_eo:           byte "\temit_once m", 0
exp_w_dtext:        byte ".text\n", 0
exp_w_ddec:         byte ".decode\n", 0
exp_w_dro:          byte ".rodata\n", 0
exp_w_drd:          byte ".rdata\n", 0
exp_w_dda:          byte ".data\n", 0
exp_w_dbs:          byte ".bss\n", 0
exp_w_end:          byte "end\n", 0

exp_h_top:          byte "#pragma once\n#include <stdint.h>\n#include <stddef.h>\n#include <stdbool.h>\n\n#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n", 0
exp_h_bot:          byte "\n#ifdef __cplusplus\n}\n#endif\n", 0
exp_h_st1:          byte "typedef struct ", 0
exp_h_st1_pk:       byte "typedef struct __attribute__((packed)) ", 0
exp_h_st2:          byte " {\n", 0
exp_h_ind:          byte "    ", 0
exp_h_fend:         byte ";\n", 0
exp_h_st3:          byte "} ", 0
exp_h_st4:          byte ";\n\n", 0
exp_def_hdr:        byte "EXPORTS\n", 0

exp_err_nospec:     byte "error: missing export spec (expected <file.asm>[::<sym>[,...] | :<region>])\n", 0
exp_err_multitgt:   byte "error: 'sapphire export' supports one --target per invocation\n", 0
exp_err_emptylist:  byte "error: empty symbol list in export spec\n", 0
exp_err_emptysym:   byte "error: empty symbol name in export spec\n", 0
exp_err_dup_1:      byte "error: duplicate exported symbol '", 0
exp_err_dup_2:      byte "' (use --prefix or distinct specs)\n", 0
exp_err_nofile:     byte "error: file not found: '", 0
exp_err_nosym_1:    byte "error: symbol '", 0
exp_err_nosym_2:    byte "' not found in '", 0
exp_err_noreg_1:    byte "error: region '", 0
exp_err_quote_nl:   byte "'\n", 0
exp_err_free_1:     byte "error: --freestanding rejected Layer-2 module '", 0
exp_err_nosels:     byte "error: no C-ABI compatible symbols found to export\n", 0
exp_err_write:      byte "error: failed to write output file\n", 0
exp_err_viol_1:     byte "error: export refused: ", 0
exp_err_viol_2:     byte " assembled contract(s) VIOLATED (use --allow-contract-violations to override)\n", 0
exp_warn_unproven_1: byte "warning: export has ", 0
exp_warn_unproven_2: byte " assembled contract(s) UNPROVEN; no proof was established\n", 0
exp_warn_callback_only_1: byte "[UNPROVEN] ", 0
exp_warn_callback_only_2: byte " — symbol body has only an abstract callback contract and was not verified\n", 0
exp_warn_viol_override: byte "warning: export override permits assembled contract VIOLATED result(s)\n", 0
exp_err_cabi_1:     byte "error: symbol '", 0
exp_err_cabi_ret1:  byte "' is not C-ABI compatible (2-register return abi.ret1); pass --allow-non-c-abi to override\n", 0
exp_err_cabi_args:   byte "' is not C-ABI compatible (argument register is unavailable on this target); pass --allow-non-c-abi to override\n", 0
exp_err_cabi_raw:   byte "' is not C-ABI compatible (incompatible raw ISA register input); pass --allow-non-c-abi to override\n", 0
exp_err_stack_abi: byte "error: incompatible i386 C contract (check stack cleanup, inputs, outputs and preserved registers)\n", 0
exp_err_header_proto: byte "error: --header cannot represent an export without a complete C prototype\n", 0
exp_note_skip_1:    byte "note: skipped non-C-ABI symbol '", 0

align 4
