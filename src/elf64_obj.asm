// Isolated ELF64 Relocatable Object (ET_REL) Serializer (portable assembly)
// Matches src/elf64_obj.c byte-for-byte.

// Standard ELF64 AArch64 relocation types
R_AARCH64_NONE                  = 0
R_AARCH64_ABS64                 = 257
R_AARCH64_ABS32                 = 258
R_AARCH64_PREL32                = 261
R_AARCH64_LD_PREL_LO19          = 273
R_AARCH64_ADR_PREL_LO21         = 274
R_AARCH64_ADR_PREL_PG_HI21      = 275
R_AARCH64_ADD_ABS_LO12_NC       = 277
R_AARCH64_LDST8_ABS_LO12_NC     = 278
R_AARCH64_TSTBR14               = 279
R_AARCH64_CONDBR19              = 280
R_AARCH64_JUMP26                = 282
R_AARCH64_CALL26                = 283
R_AARCH64_LDST16_ABS_LO12_NC    = 284
R_AARCH64_LDST32_ABS_LO12_NC    = 285
R_AARCH64_LDST64_ABS_LO12_NC    = 286
R_AARCH64_LDST128_ABS_LO12_NC   = 299
R_AARCH64_ADR_GOT_PAGE          = 311
R_AARCH64_LD64_GOT_LO12_NC      = 312
R_AARCH64_TLSLE_ADD_TPREL_HI12  = 549
R_AARCH64_TLSLE_ADD_TPREL_LO12_NC = 551

// Standard ELF64 x86-64 relocation types
R_X86_64_NONE     = 0
R_X86_64_64       = 1
R_X86_64_PC32     = 2
R_X86_64_PLT32    = 4
R_X86_64_GOTPCREL = 9
R_X86_64_32       = 10
R_X86_64_32S      = 11
R_X86_64_TPOFF32  = 23

// Standard ELF32 i386 relocation types
R_386_NONE   = 0
R_386_32     = 1
R_386_PC32   = 2
R_386_GOT32  = 3
R_386_PLT32  = 4
R_386_GOTOFF = 9
R_386_GOTPC  = 10

// Internal ELF constants
ET_REL       = 1
ELFCLASS32   = 1
ELFCLASS64   = 2
EM_386       = 3
EM_X86_64    = 62
EM_AARCH64   = 183

SHT_NULL     = 0
SHT_PROGBITS = 1
SHT_SYMTAB   = 2
SHT_STRTAB   = 3
SHT_RELA     = 4
SHT_NOBITS   = 8
SHT_REL      = 9

SHF_WRITE     = 1
SHF_ALLOC     = 2
SHF_EXECINSTR = 4
SHF_INFO_LINK = 0x40

SHN_UNDEF = 0
SHN_ABS   = 0xfff1

STB_LOCAL  = 0
STB_GLOBAL = 1
STB_WEAK   = 2

STT_NOTYPE  = 0
STT_OBJECT  = 1
STT_FUNC    = 2
STT_SECTION = 3

STV_DEFAULT = 0
STV_HIDDEN  = 2

// ElfSec layout (96 bytes)
ES_NAME    = 0
ES_TYPE    = 8
ES_FLAGS   = 16
ES_ADDR    = 24
ES_OFFSET  = 32
ES_SIZE_B  = 40
ES_LINK    = 48
ES_INFO    = 56
ES_ALIGN   = 64
ES_ENTSIZE = 72
ES_DATA    = 80
ES_DLEN    = 88
ES_STRUCT_SIZE = 96

// Simple growable buffer header (24 bytes): [0]=ptr, [8]=len, [16]=cap
BB_PTR  = 0
BB_LEN  = 8
BB_CAP  = 16
BB_SIZE = 24

// PushSymArgs layout (48 bytes): caller-owned parameter record for push_sym(bb*, args*)
PSA_NAME  = 0
PSA_INFO  = 8
PSA_OTHER = 16
PSA_SHNDX = 24
PSA_VALUE = 32
PSA_SIZE  = 40
PSA_STRUCT_SIZE = 48

// Rel32Args layout (48 bytes): caller-owned parameter record for rel32_write(args*)
RA_DEST = 0
RA_SEC  = 8
RA_OFF  = 16
RA_TYPE = 24
RA_SYM  = 32
RA_ADD  = 40
RA_SIZE = 48

contract bb_init
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 144
	stack_net 0
end
contract bb_grow
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 96
	stack_net 0
end
contract bb_ensure
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 96
	stack_net 0
end
contract bb_push_u8
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract bb_push_u16
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 144
	stack_net 0
end
contract bb_push_u32
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 144
	stack_net 0
end
contract bb_push_u64
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 144
	stack_net 0
end
contract strtab_add
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 144
	stack_net 0
end
contract strtab_add_dot
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
	stack_max 160
	stack_net 0
end
contract push_sym
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 192
	stack_net 0
end
contract push_sym32
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 192
	stack_net 0
end
contract rel32_write
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract fits_dword
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg1, flags
	stack_max 0
	stack_net 0
end
contract secs_ensure
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
	stack_max 96
	stack_net 0
end
contract out_align
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
contract meta_to_info
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract write_object
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

align 4
// bb_init(bb*, cap)
bb_init:
	do
		let bb_in @ abi.arg0, cap_in @ abi.arg1
		let bb @ abi.s0, cap @ abi.s1
		let a0 @ abi.arg0, r0 @ abi.ret0
		let zero @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			cap = cap_in
			a0 = cap
			invoke sys.alloc
			mem64[bb + BB_PTR] = r0
			zero = 0
			mem64[bb + BB_LEN] = zero
			mem64[bb + BB_CAP] = cap
		end
		ret
	end

// bb_grow(bb*, need) — slow path: doubles cap until >= len + need, allocates & copies
bb_grow:
	do
		let bb_in @ abi.arg0, need_in @ abi.arg1
		let a0 @ abi.arg0, r0 @ abi.ret0
		let src @ abi.arg1, dst @ abi.arg2, rem @ abi.arg3, tmp @ abi.arg4
		let bb @ abi.s0, new_cap @ abi.s1, old_ptr @ abi.s2, old_len @ abi.s3
		assert_distinct r0, src
		assert_distinct r0, dst
		assert_distinct r0, rem
		assert_distinct r0, tmp
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			bb = bb_in
			old_ptr = mem64[bb + BB_PTR]
			old_len = mem64[bb + BB_LEN]
			new_cap = mem64[bb + BB_CAP]
			if new_cap == 0 then
				new_cap = 64
			end
			tmp = old_len
			tmp += need_in
			while new_cap <u tmp do
				new_cap <<= 1
			end
			a0 = new_cap
			invoke sys.alloc
			// Copy old_len bytes from old_ptr to r0 (8 bytes at a time + tail)
			src = old_ptr
			dst = r0
			rem = old_len
			while rem >=u 8 do
				tmp = mem64[src]
				mem64[dst] = tmp
				src += 8
				dst += 8
				rem -= 8
			end
			while rem ~= 0 do
				tmp:32 = mem8[src]
				mem8[dst] = tmp:32
				src += 1
				dst += 1
				rem -= 1
			end
			mem64[bb + BB_PTR] = r0
			mem64[bb + BB_CAP] = new_cap
		end
		ret
	end

// bb_ensure(bb*, need) — ensures len + need <= cap, growing buffer if needed
bb_ensure:
	do
		let bb_in @ abi.arg0, need_in @ abi.arg1
		let len @ abi.arg2, cap @ abi.arg3, req @ abi.arg4
		len = mem64[bb_in + BB_LEN]
		cap = mem64[bb_in + BB_CAP]
		req = len
		req += need_in
		if req <=u cap then
			ret
		end
		tail_invoke bb_grow
	end

// bb_push_u8(bb*, val) — callers ensure capacity via bb_ensure
bb_push_u8:
	do
		let bb @ abi.arg0, val @ abi.arg1
		let ptr @ abi.arg2, len @ abi.arg3
		ptr = mem64[bb + BB_PTR]
		len = mem64[bb + BB_LEN]
		mem8[ptr + len] = val:32
		len += 1
		mem64[bb + BB_LEN] = len
		ret
	end

// bb_push_u16(bb*, val)
bb_push_u16:
	do
		let bb_in @ abi.arg0, val_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ptr @ abi.arg2, len @ abi.arg3
		let bb @ abi.s0, val @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			val = val_in
			a0 = bb
			a1 = 2
			invoke bb_ensure
			ptr = mem64[bb + BB_PTR]
			len = mem64[bb + BB_LEN]
			mem8[ptr + len] = val:32
			val >>= 8
			len += 1
			mem8[ptr + len] = val:32
			len += 1
			mem64[bb + BB_LEN] = len
		end
		ret
	end

// bb_push_u32(bb*, val)
bb_push_u32:
	do
		let bb_in @ abi.arg0, val_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ptr @ abi.arg2, len @ abi.arg3, cnt @ abi.arg4
		let bb @ abi.s0, val @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			val = val_in
			a0 = bb
			a1 = 4
			invoke bb_ensure
			ptr = mem64[bb + BB_PTR]
			len = mem64[bb + BB_LEN]
			cnt = 4
			repeat
				mem8[ptr + len] = val:32
				val >>= 8
				len += 1
				cnt -= 1
			until cnt == 0
			mem64[bb + BB_LEN] = len
		end
		ret
	end

// bb_push_u64(bb*, val)
bb_push_u64:
	do
		let bb_in @ abi.arg0, val_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ptr @ abi.arg2, len @ abi.arg3, cnt @ abi.arg4
		let bb @ abi.s0, val @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			val = val_in
			a0 = bb
			a1 = 8
			invoke bb_ensure
			ptr = mem64[bb + BB_PTR]
			len = mem64[bb + BB_LEN]
			cnt = 8
			repeat
				mem8[ptr + len] = val:32
				val >>= 8
				len += 1
				cnt -= 1
			until cnt == 0
			mem64[bb + BB_LEN] = len
		end
		ret
	end

// strtab_add(bb*, cstr) -> offset
strtab_add:
	do
		let bb_in @ abi.arg0, str_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let bv @ abi.arg2, ptr @ abi.arg3, len @ abi.arg4, start @ abi.arg5
		let res @ abi.ret0
		let bb @ abi.s0, str_p @ abi.s1
		assert_distinct res, start
		if str_in == 0 then
			res = 0
			ret
		end
		bv:32 = mem8[str_in]
		if bv:32 == 0 then
			res = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			str_p = str_in
			a1 = 1
			ptr = str_p
			bv:32 = mem8[ptr]
			while bv:32 ~= 0 do
				a1 += 1
				ptr += 1
				bv:32 = mem8[ptr]
			end
			a0 = bb
			invoke bb_ensure
			ptr = mem64[bb + BB_PTR]
			len = mem64[bb + BB_LEN]
			start = len
			repeat
				bv:32 = mem8[str_p]
				str_p += 1
				mem8[ptr + len] = bv:32
				len += 1
			until bv:32 == 0
			mem64[bb + BB_LEN] = len
			res = start
		end
		ret
	end

// strtab_add_dot(bb*, prefix_cstr, name_cstr) -> offset
strtab_add_dot:
	do
		let bb_in @ abi.arg0, pfx_in @ abi.arg1, name_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let ptr @ abi.arg3, len @ abi.arg4, start @ abi.arg5
		let bv @ abi.t0
		let res @ abi.ret0
		let bb @ abi.s0, pfx @ abi.s1, name @ abi.s2
		assert_distinct res, start
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			bb = bb_in
			pfx = pfx_in
			name = name_in
			a1 = 1
			ptr = pfx
			bv:32 = mem8[ptr]
			while bv:32 ~= 0 do
				a1 += 1
				ptr += 1
				bv:32 = mem8[ptr]
			end
			ptr = name
			bv:32 = mem8[ptr]
			while bv:32 ~= 0 do
				a1 += 1
				ptr += 1
				bv:32 = mem8[ptr]
			end
			a0 = bb
			invoke bb_ensure
			ptr = mem64[bb + BB_PTR]
			len = mem64[bb + BB_LEN]
			start = len
			bv:32 = mem8[pfx]
			while bv:32 ~= 0 do
				mem8[ptr + len] = bv:32
				len += 1
				pfx += 1
				bv:32 = mem8[pfx]
			end
			repeat
				bv:32 = mem8[name]
				name += 1
				mem8[ptr + len] = bv:32
				len += 1
			until bv:32 == 0
			mem64[bb + BB_LEN] = len
			res = start
		end
		ret
	end

// push_sym(bb*, PushSymArgs*)
push_sym:
	do
		let bb_in @ abi.arg0, args_in @ abi.arg1
		let bb @ abi.s0, args @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			args = args_in
			a0 = bb
			a1 = 24
			invoke bb_ensure
			a0 = bb
			a1 = mem64[args + PSA_NAME]
			invoke bb_push_u32
			a0 = bb
			a1 = mem64[args + PSA_INFO]
			invoke bb_push_u8
			a0 = bb
			a1 = mem64[args + PSA_OTHER]
			invoke bb_push_u8
			a0 = bb
			a1 = mem64[args + PSA_SHNDX]
			invoke bb_push_u16
			a0 = bb
			a1 = mem64[args + PSA_VALUE]
			invoke bb_push_u64
			a0 = bb
			a1 = mem64[args + PSA_SIZE]
			invoke bb_push_u64
		end
		ret
	end

// push_sym32(bb*, PushSymArgs*) — 16-byte ELF32 symbol (name, value, size, info, other, shndx)
push_sym32:
	do
		let bb_in @ abi.arg0, args_in @ abi.arg1
		let bb @ abi.s0, args @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			args = args_in
			a0 = bb
			a1 = 16
			invoke bb_ensure
			a0 = bb
			a1 = mem64[args + PSA_NAME]
			invoke bb_push_u32
			a0 = bb
			a1 = mem64[args + PSA_VALUE]
			invoke bb_push_u32
			a0 = bb
			a1 = mem64[args + PSA_SIZE]
			invoke bb_push_u32
			a0 = bb
			a1 = mem64[args + PSA_INFO]
			invoke bb_push_u8
			a0 = bb
			a1 = mem64[args + PSA_OTHER]
			invoke bb_push_u8
			a0 = bb
			a1 = mem64[args + PSA_SHNDX]
			invoke bb_push_u16
		end
		ret
	end

// Both ELF32 REL and COFF i386 store addends in the actual operand.
// Like `dword`, permit signed or unsigned values without losing high bits.
fits_dword:
	do
		let value @ abi.arg0, result @ abi.ret0, narrowed @ abi.arg1
		if value <s 0 then
			narrowed = sext32(value)
		else
			narrowed:32 = value:32
		end
		if narrowed == value then
			result = 1
		else
			result = 0
		end
		ret
	end

// rel32_write(Rel32Args*) -> 1 if a valid R_386-style REL entry was emitted and
// its addend applied to the target section data in place; 0 on type/symbol/offset
// range or section-bounds failure.
rel32_write:
	do
		let args @ abi.arg0, res @ abi.ret0
		let sec @ abi.arg1, off @ abi.arg2, dlen @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[args + RA_TYPE]
		t1 = t0
		t1 >>= 8
		if t1 ~= 0 then
			res = 0
			ret
		end
		t1 = mem64[args + RA_SYM]
		off = t1
		off >>= 24
		if off ~= 0 then
			res = 0
			ret
		end
		off = mem64[args + RA_OFF]
		dlen = off
		dlen >>= 32
		if dlen ~= 0 then
			res = 0
			ret
		end
		sec = mem64[args + RA_SEC]
		dlen = mem64[sec + ES_TYPE]
		if dlen == SHT_NOBITS then
			res = 0
			ret
		end
		dlen = mem64[sec + ES_DLEN]
		if off >u dlen then
			res = 0
			ret
		end
		dlen -= off
		if dlen <u 4 then
			res = 0
			ret
		end
		// r_info = (st_sym << 8) | r_type
		t1 <<= 8
		t1 |= t0
		dlen = mem64[args + RA_DEST]
		mem32[dlen] = off:32
		mem32[dlen + 4] = t1:32
		// Apply the REL addend to the relocation target field in place.
		dlen = mem64[args + RA_SEC]
		dlen = mem64[dlen + ES_DATA]
		dlen += off
		t0 = mem64[args + RA_ADD]
		mem32[dlen] = t0:32
		res = 1
		ret
	end

// secs_ensure(secs_ptr, sec_len, sec_cap, need) -> (ret0=secs_ptr, ret1=sec_cap)
secs_ensure:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1, cap_in @ abi.arg2, need_in @ abi.arg3
		let a0 @ abi.arg0, src @ abi.arg1, dst @ abi.arg2, rem @ abi.arg3, tmp @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let old_ptr @ abi.s0, old_len @ abi.s1, new_cap @ abi.s2
		assert_distinct r0, src
		assert_distinct r0, dst
		assert_distinct r0, rem
		assert_distinct r0, tmp
		tmp = len_in
		tmp += need_in
		if tmp <=u cap_in then
			r0 := ptr_in
			r1 := cap_in
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			old_ptr = ptr_in
			old_len = len_in
			new_cap = cap_in
			if new_cap == 0 then
				new_cap = 512
			end
			while new_cap <u tmp do
				new_cap <<= 1
			end
			a0 = new_cap
			tmp = ES_STRUCT_SIZE
			a0 *= tmp
			invoke sys.alloc
			rem = old_len
			tmp = ES_STRUCT_SIZE
			rem *= tmp
			src = old_ptr
			dst = r0
			while rem ~= 0 do
				tmp = mem64[src]
				mem64[dst] = tmp
				src += 8
				dst += 8
				rem -= 8
			end
			r1 = new_cap
		end
		ret
	end

// out_align(align)
out_align:
	do
		let aln @ abi.arg0
		let out_len @ abi.arg1, mask @ abi.arg2, rem @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, align 16
			if aln >s 1 then
				out_len = mem64[state + sapphire.ST_OUT_LEN]
				mask = aln
				mask -= 1
				rem = out_len
				rem &= mask
				if rem ~= 0 then
					a1 = aln
					a1 -= rem
					a0 = 0
					invoke sys.out_fill
				end
			end
		end
		ret
	end

// meta_to_info(obj_meta, force_local) -> (st_info, st_other)
meta_to_info:
	do
		let meta @ abi.arg0, force_local @ abi.arg1
		let sym_type @ abi.arg2, bind @ abi.arg3
		let info @ abi.t0, other @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		assert_distinct r0, other
		assert_distinct r0, r1
		// obj_meta: bit0=exported, bits1..2=bind, bit3=vis, bits4..5=sym_type
		sym_type = meta
		sym_type >>= 4
		sym_type &= 3
		bind = STB_LOCAL
		if force_local == 0 then
			bind = meta
			bind >>= 1
			bind &= 3
		end
		info = bind
		info <<= 4
		info |= sym_type
		other = STV_DEFAULT
		if force_local == 0 then
			bind = meta
			bind &= 8
			if bind ~= 0 then
				other = STV_HIDDEN
			end
		end
		r0 = info
		r1 = other
		ret
	end

// ---- Main Serializer: write_object() -> ok(1/0) (writes ELF64 ET_REL into ST_OUT_BUF) ----
write_object:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t3 @ abi.arg3, t4 @ abi.arg4, t5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(shstr_ptr: u64, shstr_len: u64, shstr_cap: u64, str_ptr: u64, str_len: u64, str_cap: u64, sym_ptr: u64, sym_len: u64, sym_cap: u64, secs_ptr: u64, sec_len: u64, sec_cap: u64, reg_to_shndx: u64, reg_sec_sym: u64, sym_to_elf: u64, symtab_shndx: u64, sym_count: u64, first_nonlocal: u64, reg_len: u64, total_syms: u64, ok: u64, cur_ri: u64, cur_shndx: u64, cur_val: u64, cur_sz: u64, cur_rbuf: u64, cur_roff: u64, cur_rlen: u64, cur_rel: u64, psa_name: u64, psa_info: u64, psa_other: u64, psa_shndx: u64, psa_value: u64, psa_size: u64, ela_secs: u64, ela_sec_len: u64, ela_r2s: u64, ela_reg_len: u64, ela_shstr: u64, ela_shoff: u64, ela_totlen: u64, is_elf32: u64, rw_dest: u64, rw_sec: u64, rw_off: u64, rw_type: u64, rw_sym: u64, rw_add: u64), align 16
			t0 = 1
			mem64[stack + frame.ok] = t0

			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t1 = mem64[r0 + sapphire.AP_WORD]
			t0 = 0
			if t1 == 4 then
				t0 = 1
			end
			mem64[stack + frame.is_elf32] = t0

			addr_stack @a0, frame.shstr_ptr
			movi @a1, 65536
			invoke bb_init
			addr_stack @a0, frame.str_ptr
			movi @a1, 262144
			invoke bb_init
			addr_stack @a0, frame.sym_ptr
			movi @a1, 524288
			invoke bb_init

			// Leading NUL byte in shstrtab and strtab
			addr_stack @a0, frame.shstr_ptr
			a1 = 1
			invoke bb_ensure
			addr_stack @a0, frame.shstr_ptr
			a1 = 0
			invoke bb_push_u8
			addr_stack @a0, frame.str_ptr
			a1 = 1
			invoke bb_ensure
			addr_stack @a0, frame.str_ptr
			a1 = 0
			invoke bb_push_u8

			// Allocate secs array (initial 512 * 96, grows dynamically via secs_ensure)
			movi @a0, 512 * ES_STRUCT_SIZE
			invoke sys.alloc
			mem64[stack + frame.secs_ptr] = r0
			movi @t0, 512
			mem64[stack + frame.sec_cap] = t0
			t0 = 1                      // sec 0 = SHT_NULL (already zeroed by sys.alloc)
			mem64[stack + frame.sec_len] = t0

			// Allocate index maps
			sv0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reg_len] = sv0
			a0 = sv0
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.reg_to_shndx] = r0
			t0 = 0
			t1 = -1
			while t0 <s sv0 do
				mem64[r0 + t0 * 8] = t1
				t0 += 1
			end

			a0 = sv0
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.reg_sec_sym] = r0

			sv1 = mem64[state + sapphire.ST_SYM_LEN]
			mem64[stack + frame.total_syms] = sv1
			a0 = sv1
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.sym_to_elf] = r0

			// ==== 1. User emitted regions -> ELF sections ====
			sv2 = 0                      // ri
			while sv2 <s sv0 do
				a0 = sv2
				invoke core.reg_ptr
				sv3 = r0                 // RegRec*
				t0 = mem64[sv3 + sapphire.RG_EMITTED]
				if t0 == 1 then
					// Section name: r->name if starts with '.', else "." + r->name
					a2 = mem64[sv3 + sapphire.RG_NAME]
					t0:32 = mem8[a2]
					if t0:32 == '.' then
						addr_stack @a0, frame.shstr_ptr
						a1 = a2
						invoke strtab_add
					else
						addr_stack @a0, frame.shstr_ptr
						addr.near @a1, s_dot
						invoke strtab_add_dot
					end
					sv4 = r0             // sh_name

					a0 = mem64[stack + frame.secs_ptr]
					a1 = mem64[stack + frame.sec_len]
					a2 = mem64[stack + frame.sec_cap]
					t3 = 1
					invoke secs_ensure
					mem64[stack + frame.secs_ptr] = r0
					mem64[stack + frame.sec_cap] = r1

					// Map explicit region attributes -> sh_flags (never infer from names!).
					// In Sapphire region semantics, exec and nobits imply SHF_ALLOC (matching --emit exe).
					t0 = mem64[sv3 + sapphire.RG_ATTRS]
					t1 = 0              // sh_flags
					t3 = t0
					t3 &= 2             // REG_ATTR_WRITE = 2
					if t3 ~= 0 then
						t1 |= SHF_WRITE
					end
					t3 = t0
					t3 &= 1             // REG_ATTR_ALLOC = 1
					if t3 ~= 0 then
						t1 |= SHF_ALLOC
					end
					t3 = t0
					t3 &= 4             // REG_ATTR_EXEC = 4
					if t3 ~= 0 then
						t1 |= SHF_EXECINSTR
						t1 |= SHF_ALLOC
					end
					t4 = SHT_PROGBITS
					t3 = t0
					t3 &= sapphire.REG_ATTR_NOBITS
					if t3 ~= 0 then
						t4 = SHT_NOBITS
						t1 |= SHF_ALLOC
					end

					// Append ElfSec
					t5 = mem64[stack + frame.sec_len]
					t3 = t5
					t3 += 1
					mem64[stack + frame.sec_len] = t3
					t3 = mem64[stack + frame.reg_to_shndx]
					mem64[t3 + sv2 * 8] = t5

					t3 = t5
					t0 = ES_STRUCT_SIZE
					t3 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					t3 += t0            // &secs[shndx]
					mem64[t3 + ES_NAME] = sv4
					mem64[t3 + ES_TYPE] = t4
					mem64[t3 + ES_FLAGS] = t1
					t0 = mem64[sv3 + sapphire.RG_DATA_LEN]
					mem64[t3 + ES_SIZE_B] = t0
					mem64[t3 + ES_DLEN] = t0
					t0 = mem64[sv3 + sapphire.RG_ALIGN]
					if t0 == 0 then
						t0 = 1
					end
					mem64[t3 + ES_ALIGN] = t0
					t0 = mem64[sv3 + sapphire.RG_DATA_BUF]
					mem64[t3 + ES_DATA] = t0
				end
				sv2 += 1
			end

			// ==== 2. .note.GNU-stack ====
			a0 = mem64[stack + frame.secs_ptr]
			a1 = mem64[stack + frame.sec_len]
			a2 = mem64[stack + frame.sec_cap]
			t3 = 1
			invoke secs_ensure
			mem64[stack + frame.secs_ptr] = r0
			mem64[stack + frame.sec_cap] = r1
			addr_stack @a0, frame.shstr_ptr
			addr.near @a1, s_gnu_stack
			invoke strtab_add
			t5 = mem64[stack + frame.sec_len]
			t3 = t5
			t3 += 1
			mem64[stack + frame.sec_len] = t3
			t3 = t5
			t0 = ES_STRUCT_SIZE
			t3 *= t0
			t0 = mem64[stack + frame.secs_ptr]
			t3 += t0
			mem64[t3 + ES_NAME] = r0
			t0 = SHT_PROGBITS
			mem64[t3 + ES_TYPE] = t0
			t0 = 1
			mem64[t3 + ES_ALIGN] = t0

			// ==== 3. Build .symtab ====
			// Symbol 0: STN_UNDEF
			t0 = 0
			mem64[stack + frame.psa_name] = t0
			mem64[stack + frame.psa_info] = t0
			mem64[stack + frame.psa_other] = t0
			mem64[stack + frame.psa_shndx] = t0
			mem64[stack + frame.psa_value] = t0
			mem64[stack + frame.psa_size] = t0
			t0 = mem64[stack + frame.is_elf32]
			if t0 == 0 then
				addr_stack @a0, frame.sym_ptr
				addr_stack @a1, frame.psa_name
				invoke push_sym
			else
				addr_stack @a0, frame.sym_ptr
				addr_stack @a1, frame.psa_name
				invoke push_sym32
			end
			sv4 = 1                      // sym_count = 1

			// Local STT_SECTION symbols for each emitted region
			sv2 = 0
			while sv2 <s sv0 do
				t3 = mem64[stack + frame.reg_to_shndx]
				t4 = mem64[t3 + sv2 * 8] // shndx
				if t4 >=s 0 then
					t3 = mem64[stack + frame.reg_sec_sym]
					mem64[t3 + sv2 * 8] = sv4
					sv4 += 1
					t0 = 0
					mem64[stack + frame.psa_name] = t0
					t1 = (STB_LOCAL << 4) | STT_SECTION
					mem64[stack + frame.psa_info] = t1
					t1 = STV_DEFAULT
					mem64[stack + frame.psa_other] = t1
					mem64[stack + frame.psa_shndx] = t4
					mem64[stack + frame.psa_value] = t0
					mem64[stack + frame.psa_size] = t0
					t0 = mem64[stack + frame.is_elf32]
					if t0 == 0 then
						addr_stack @a0, frame.sym_ptr
						addr_stack @a1, frame.psa_name
						invoke push_sym
					else
						addr_stack @a0, frame.sym_ptr
						addr_stack @a1, frame.psa_name
						invoke push_sym32
					end
				end
				sv2 += 1
			end

			// Local defined ordinary labels (non-exported SYM_LABEL in emitted regions)
			sv2 = 0                      // si
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0                 // Symbol*
				t0 = mem64[sv3 + sapphire.SM_KIND]
				if t0 == 0 then         // SYM_LABEL == 0
					t0 = mem64[sv3 + sapphire.SM_OBJ_META]
					t0 &= 1
					if t0 == 0 then     // non-exported
						t0 = mem64[sv3 + sapphire.SM_REG_IDX]
						if t0 >=s 0 then
							t3 = mem64[stack + frame.reg_to_shndx]
							t4 = mem64[t3 + t0 * 8]
							if t4 >=s 0 then
								mem64[stack + frame.cur_shndx] = t4
								addr_stack @a0, frame.str_ptr
								a1 = mem64[sv3 + sapphire.SM_NAME]
								invoke strtab_add
								mem64[stack + frame.psa_name] = r0
								a0 = mem64[sv3 + sapphire.SM_OBJ_META]
								a1 = 1  // force_local
								invoke meta_to_info
								mem64[stack + frame.psa_info] = r0
								mem64[stack + frame.psa_other] = r1
								t4 = mem64[stack + frame.cur_shndx]
								mem64[stack + frame.psa_shndx] = t4
								t0 = mem64[sv3 + sapphire.SM_ADDR]
								mem64[stack + frame.psa_value] = t0
								t0 = mem64[sv3 + sapphire.SM_SYM_SIZE]
								mem64[stack + frame.psa_size] = t0
								t0 = mem64[stack + frame.is_elf32]
								if t0 == 0 then
									addr_stack @a0, frame.sym_ptr
									addr_stack @a1, frame.psa_name
									invoke push_sym
								else
									addr_stack @a0, frame.sym_ptr
									addr_stack @a1, frame.psa_name
									invoke push_sym32
								end
								t3 = mem64[stack + frame.sym_to_elf]
								mem64[t3 + sv2 * 8] = sv4
								sv4 += 1
							end
						end
					end
				end
				sv2 += 1
			end

			mem64[stack + frame.first_nonlocal] = sv4

			// Exported defined symbols (SYM_LABEL, SYM_CONST, or SYM_ALIAS)
			sv2 = 0
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0                 // Symbol*
				t0 = mem64[sv3 + sapphire.SM_OBJ_META]
				t0 &= 1
				if t0 ~= 0 then
					t1 = 0              // do_emit = 0
					t0 = mem64[sv3 + sapphire.SM_KIND]
					if t0 == sapphire.SYM_CONST then
						t4 = SHN_ABS
						mem64[stack + frame.cur_shndx] = t4
						t4 = mem64[sv3 + sapphire.SM_CACHE_LO]
						mem64[stack + frame.cur_val] = t4
						t4 = 0
						mem64[stack + frame.cur_sz] = t4
						t1 = 1
					else
						if t0 == 0 then // SYM_LABEL == 0
							t4 = mem64[sv3 + sapphire.SM_REG_IDX]
							if t4 >=s 0 then
								t3 = mem64[stack + frame.reg_to_shndx]
								t5 = mem64[t3 + t4 * 8]
								if t5 >=s 0 then
									mem64[stack + frame.cur_shndx] = t5
									t4 = mem64[sv3 + sapphire.SM_ADDR]
									mem64[stack + frame.cur_val] = t4
									t4 = mem64[sv3 + sapphire.SM_SYM_SIZE]
									mem64[stack + frame.cur_sz] = t4
									t1 = 1
								end
							end
						else
							if t0 == sapphire.SYM_ALIAS then
								a0 = sv2
								invoke core.resolve_alias_sym
								t0 = r0
								t1 = 0
								if t0 >=s 0 then
									a0 = t0
									invoke core.sym_ptr
									t3 = r0 // target Symbol*
									t1 = 0
									t0 = mem64[t3 + sapphire.SM_KIND]
									if t0 == sapphire.SYM_CONST then
										t4 = SHN_ABS
										mem64[stack + frame.cur_shndx] = t4
										t4 = mem64[t3 + sapphire.SM_CACHE_LO]
										mem64[stack + frame.cur_val] = t4
										t4 = 0
										mem64[stack + frame.cur_sz] = t4
										t1 = 1
									else
										if t0 == 0 then
											t4 = mem64[t3 + sapphire.SM_REG_IDX]
											if t4 >=s 0 then
												t5 = mem64[stack + frame.reg_to_shndx]
												t5 = mem64[t5 + t4 * 8]
												if t5 >=s 0 then
													mem64[stack + frame.cur_shndx] = t5
													t4 = mem64[t3 + sapphire.SM_ADDR]
													mem64[stack + frame.cur_val] = t4
													t4 = mem64[t3 + sapphire.SM_SYM_SIZE]
													mem64[stack + frame.cur_sz] = t4
													t1 = 1
												end
											end
										end
									end
								end
							end
						end
					end

					if t1 ~= 0 then
						addr_stack @a0, frame.str_ptr
						a1 = mem64[sv3 + sapphire.SM_NAME]
						invoke strtab_add
						mem64[stack + frame.psa_name] = r0
						a0 = mem64[sv3 + sapphire.SM_OBJ_META]
						a1 = 0
						invoke meta_to_info
						mem64[stack + frame.psa_info] = r0
						mem64[stack + frame.psa_other] = r1
						t0 = mem64[stack + frame.cur_shndx]
						mem64[stack + frame.psa_shndx] = t0
						t0 = mem64[stack + frame.cur_val]
						mem64[stack + frame.psa_value] = t0
						t0 = mem64[stack + frame.cur_sz]
						mem64[stack + frame.psa_size] = t0
						t0 = mem64[stack + frame.is_elf32]
						if t0 == 0 then
							addr_stack @a0, frame.sym_ptr
							addr_stack @a1, frame.psa_name
							invoke push_sym
						else
							addr_stack @a0, frame.sym_ptr
							addr_stack @a1, frame.psa_name
							invoke push_sym32
						end
						t3 = mem64[stack + frame.sym_to_elf]
						mem64[t3 + sv2 * 8] = sv4
						sv4 += 1
					end
				end
				sv2 += 1
			end

			// External undefined symbols (SYM_EXTERN), deduplicated by name across modules
			sv2 = 0
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_EXTERN then
					// Reuse earlier ELF symbol index if another module already declared the same extern name
					t0 = 0
					mem64[stack + frame.cur_val] = t0
					t0 = -1
					mem64[stack + frame.cur_shndx] = t0
					t0 = mem64[stack + frame.cur_val]
					while t0 <s sv2 do
						a0 = t0
						invoke core.sym_ptr
						t0 = mem64[r0 + sapphire.SM_KIND]
						if t0 == sapphire.SYM_EXTERN then
							a0 = mem64[r0 + sapphire.SM_NAME]
							a1 = mem64[sv3 + sapphire.SM_NAME]
							invoke sys.streq
							if r0 ~= 0 then
								t0 = mem64[stack + frame.cur_val]
								t3 = mem64[stack + frame.sym_to_elf]
								t0 = mem64[t3 + t0 * 8]
								mem64[stack + frame.cur_shndx] = t0
								break
							end
						end
						t0 = mem64[stack + frame.cur_val]
						t0 += 1
						mem64[stack + frame.cur_val] = t0
					end
					t0 = mem64[stack + frame.cur_shndx]
					if t0 >=s 0 then
						t3 = mem64[stack + frame.sym_to_elf]
						mem64[t3 + sv2 * 8] = t0
					else
						addr_stack @a0, frame.str_ptr
						a1 = mem64[sv3 + sapphire.SM_NAME]
						invoke strtab_add
						mem64[stack + frame.psa_name] = r0
						a0 = mem64[sv3 + sapphire.SM_OBJ_META]
						a1 = 0
						invoke meta_to_info
						mem64[stack + frame.psa_info] = r0
						t0 = STV_DEFAULT
						mem64[stack + frame.psa_other] = t0
						t0 = SHN_UNDEF
						mem64[stack + frame.psa_shndx] = t0
						t0 = 0
						mem64[stack + frame.psa_value] = t0
						mem64[stack + frame.psa_size] = t0
						t0 = mem64[stack + frame.is_elf32]
						if t0 == 0 then
							addr_stack @a0, frame.sym_ptr
							addr_stack @a1, frame.psa_name
							invoke push_sym
						else
							addr_stack @a0, frame.sym_ptr
							addr_stack @a1, frame.psa_name
							invoke push_sym32
						end
						t3 = mem64[stack + frame.sym_to_elf]
						mem64[t3 + sv2 * 8] = sv4
						sv4 += 1
					end
				end
				sv2 += 1
			end

			// Reserve .symtab and .strtab section headers
			a0 = mem64[stack + frame.secs_ptr]
			a1 = mem64[stack + frame.sec_len]
			a2 = mem64[stack + frame.sec_cap]
			t3 = 2
			invoke secs_ensure
			mem64[stack + frame.secs_ptr] = r0
			mem64[stack + frame.sec_cap] = r1
			sv2 = mem64[stack + frame.sec_len] // symtab_shndx
			mem64[stack + frame.symtab_shndx] = sv2
			sv3 = sv2
			sv3 += 1                     // strtab_shndx
			t0 = sv2
			t0 += 2
			mem64[stack + frame.sec_len] = t0

			addr_stack @a0, frame.shstr_ptr
			addr.near @a1, s_symtab
			invoke strtab_add
			t3 = sv2
			t0 = ES_STRUCT_SIZE
			t3 *= t0
			t0 = mem64[stack + frame.secs_ptr]
			t3 += t0
			mem64[t3 + ES_NAME] = r0
			t0 = SHT_SYMTAB
			mem64[t3 + ES_TYPE] = t0
			t0 = mem64[stack + frame.sym_len]
			mem64[t3 + ES_SIZE_B] = t0
			mem64[t3 + ES_DLEN] = t0
			t0 = mem64[stack + frame.sym_ptr]
			mem64[t3 + ES_DATA] = t0
			mem64[t3 + ES_LINK] = sv3
			t0 = mem64[stack + frame.first_nonlocal]
			mem64[t3 + ES_INFO] = t0
			t0 = 8
			t1 = mem64[stack + frame.is_elf32]
			if t1 ~= 0 then
				t0 = 4
			end
			mem64[t3 + ES_ALIGN] = t0
			t0 = 24
			t1 = mem64[stack + frame.is_elf32]
			if t1 ~= 0 then
				t0 = 16
			end
			mem64[t3 + ES_ENTSIZE] = t0

			addr_stack @a0, frame.shstr_ptr
			addr.near @a1, s_strtab
			invoke strtab_add
			t3 = sv3
			t0 = ES_STRUCT_SIZE
			t3 *= t0
			t0 = mem64[stack + frame.secs_ptr]
			t3 += t0
			mem64[t3 + ES_NAME] = r0
			t0 = SHT_STRTAB
			mem64[t3 + ES_TYPE] = t0
			t0 = mem64[stack + frame.str_len]
			mem64[t3 + ES_SIZE_B] = t0
			mem64[t3 + ES_DLEN] = t0
			t0 = mem64[stack + frame.str_ptr]
			mem64[t3 + ES_DATA] = t0
			t0 = 1
			mem64[t3 + ES_ALIGN] = t0

			// ==== 4. .rela.<sec> sections ====
			sv1 = 0                      // ri
			while sv1 <s sv0 do
				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					sv1 = sv0             // break outer loop on error
				else
					a0 = sv1
					invoke core.reg_ptr
					sv2 = r0             // RegRec*
					t0 = mem64[sv2 + sapphire.RG_EMITTED]
					if t0 == 1 then
						t1 = mem64[sv2 + sapphire.RG_RELOC_LEN]
						if t1 ~= 0 then
							mem64[stack + frame.cur_rlen] = t1
							a0 = t1
							t0 = 24
							t1 = mem64[stack + frame.is_elf32]
							if t1 ~= 0 then
								t0 = 8
							end
							a0 *= t0
							invoke sys.alloc
							mem64[stack + frame.cur_rbuf] = r0
							t0 = 0
							mem64[stack + frame.cur_roff] = t0
							sv3 = 0      // k
							sv4 = mem64[stack + frame.cur_rlen]
							while sv3 <s sv4 do
								t0 = mem64[sv2 + sapphire.RG_RELOCS]
								t1 = sapphire.OR_SIZE
								t3 = sv3
								t3 *= t1
								t3 += t0
								mem64[stack + frame.cur_rel] = t3 // ObjReloc*
								a0 = mem64[t3 + sapphire.OR_SYM]
								mem64[stack + frame.cur_sz] = a0
								invoke core.sym_ptr
								t5 = r0
								t0 = mem64[t5 + sapphire.SM_KIND]
								if t0 == sapphire.SYM_ALIAS then
									t1 = mem64[t5 + sapphire.SM_OBJ_META]
									t1 &= 1
									if t1 == 0 then
										a0 = mem64[stack + frame.cur_sz]
										invoke core.resolve_alias_sym
										if r0 <s 0 then
											goto .unplaced
										end
										mem64[stack + frame.cur_sz] = r0
										a0 := r0
										invoke core.sym_ptr
										t5 = r0
									end
								end
								// Resolve once for both REL and RELA. Local labels normally become
								// section + offset. GOT entries require the original symbol identity.
								t3 = mem64[stack + frame.cur_rel]
								t4 = mem64[t3 + sapphire.OR_ADDEND]
								t0 = mem64[stack + frame.is_elf32]
								if t0 ~= 0 then
									t0 = mem64[t3 + sapphire.OR_TYPE]
									if t0 == R_386_GOT32 then
										goto .named_symbol
									elseif t0 == R_386_GOTPC then
										// Linker computes GOT + A - P. Supply A = P - saved_PC + addend.
										t0 = mem64[t5 + sapphire.SM_KIND]
										if t0 == sapphire.SYM_EXTERN then
											goto .bad_base
										end
										t0 = mem64[t5 + sapphire.SM_REG_IDX]
										if t0 ~= sv1 then
											goto .bad_base
										end
										t0 = mem64[t3 + sapphire.OR_OFFSET]
										t4 += t0
										t0 = mem64[t5 + sapphire.SM_ADDR]
										t4 -= t0
										t0 = sv1
										goto .section_symbol
									end
								end
								t0 = mem64[t5 + sapphire.SM_KIND]
								if t0 == sapphire.SYM_EXTERN then
									goto .named_symbol
								end
								t0 = mem64[t5 + sapphire.SM_OBJ_META]
								t0 &= 1
								if t0 ~= 0 then
									.named_symbol:
									t0 = mem64[stack + frame.cur_sz]
									t1 = mem64[stack + frame.sym_to_elf]
									t1 = mem64[t1 + t0 * 8]
								else
									t0 = mem64[t5 + sapphire.SM_ADDR]
									t4 += t0
									t0 = mem64[t5 + sapphire.SM_REG_IDX]
									if t0 <s 0 then
										goto .unplaced
									end
									.section_symbol:
									t1 = mem64[stack + frame.reg_sec_sym]
									t1 = mem64[t1 + t0 * 8]
								end
								if t1 == 0 then
									goto .unplaced
								end
								t0 = mem64[t3 + sapphire.OR_OFFSET]
								t5 = mem64[t3 + sapphire.OR_TYPE]
								a0 = mem64[stack + frame.cur_rbuf]
								a1 = mem64[stack + frame.cur_roff]
								a0 += a1
								a2 = mem64[stack + frame.is_elf32]
								if a2 == 0 then
									t1 <<= 32
									t5 |= t1
									mem64[a0] = t0
									mem64[a0 + 8] = t5
									mem64[a0 + 16] = t4
									a1 += 24
								else
									mem64[stack + frame.rw_dest] = a0
									mem64[stack + frame.rw_off] = t0
									mem64[stack + frame.rw_type] = t5
									mem64[stack + frame.rw_sym] = t1
									mem64[stack + frame.rw_add] = t4
									a0 = t4
									invoke fits_dword
									if r0 == 0 then
										addr.near @t1, m_rel_bounds
										goto .rel_error
									end
									a0 = mem64[stack + frame.reg_to_shndx]
									a0 = mem64[a0 + sv1 * 8]
									t0 = ES_STRUCT_SIZE
									a0 *= t0
									t0 = mem64[stack + frame.secs_ptr]
									a0 += t0
									mem64[stack + frame.rw_sec] = a0
									addr_stack @a0, frame.rw_dest
									invoke rel32_write
									if r0 == 0 then
										addr.near @t1, m_rel_bounds
										goto .rel_error
									end
									a1 = mem64[stack + frame.cur_roff]
									a1 += 8
								end
								mem64[stack + frame.cur_roff] = a1
								sv3 += 1
								continue
								.bad_base:
								addr.near @t1, m_got_base
								goto .rel_error
								.unplaced:
								addr.near @t1, m_unpl_rel
								.rel_error:
								mem64[stack + frame.cur_val] = t1
								a0 = mem64[stack + frame.cur_sz]
								invoke core.sym_ptr
								a1 = mem64[r0 + sapphire.SM_LINE]
								a0 = mem64[r0 + sapphire.SM_FILE]
								a2 = mem64[stack + frame.cur_val]
								invoke sys.diag_err
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end

							t0 = mem64[stack + frame.ok]
							if t0 ~= 0 then
								a0 = mem64[stack + frame.secs_ptr]
								a1 = mem64[stack + frame.sec_len]
								a2 = mem64[stack + frame.sec_cap]
								t3 = 1
								invoke secs_ensure
								mem64[stack + frame.secs_ptr] = r0
								mem64[stack + frame.sec_cap] = r1
								// Section name: ".rela"/".rel" + name if name[0]=='.', else prefix + "." + name
								a2 = mem64[sv2 + sapphire.RG_NAME]
								t0:32 = mem8[a2]
								if t0:32 == '.' then
									addr.near @a1, s_rela
									t1 = mem64[stack + frame.is_elf32]
									if t1 ~= 0 then
										addr.near @a1, s_rel
									end
								else
									addr.near @a1, s_rela_dot
									t1 = mem64[stack + frame.is_elf32]
									if t1 ~= 0 then
										addr.near @a1, s_rel_dot
									end
								end
								addr_stack @a0, frame.shstr_ptr
								invoke strtab_add_dot
								t5 = mem64[stack + frame.sec_len]
								t3 = t5
								t3 += 1
								mem64[stack + frame.sec_len] = t3
								t3 = t5
								t0 = ES_STRUCT_SIZE
								t3 *= t0
								t0 = mem64[stack + frame.secs_ptr]
								t3 += t0
								mem64[t3 + ES_NAME] = r0
								t0 = SHT_RELA
								t1 = mem64[stack + frame.is_elf32]
								if t1 ~= 0 then
									t0 = SHT_REL
								end
								mem64[t3 + ES_TYPE] = t0
								t0 = SHF_INFO_LINK
								mem64[t3 + ES_FLAGS] = t0
								t0 = mem64[stack + frame.cur_roff]
								mem64[t3 + ES_SIZE_B] = t0
								mem64[t3 + ES_DLEN] = t0
								t0 = mem64[stack + frame.cur_rbuf]
								mem64[t3 + ES_DATA] = t0
								t0 = mem64[stack + frame.symtab_shndx]
								mem64[t3 + ES_LINK] = t0
								t0 = mem64[stack + frame.reg_to_shndx]
								t0 = mem64[t0 + sv1 * 8]
								mem64[t3 + ES_INFO] = t0
								t0 = 8
								t1 = mem64[stack + frame.is_elf32]
								if t1 ~= 0 then
									t0 = 4
								end
								mem64[t3 + ES_ALIGN] = t0
								t0 = 24
								t1 = mem64[stack + frame.is_elf32]
								if t1 ~= 0 then
									t0 = 8
								end
								mem64[t3 + ES_ENTSIZE] = t0
							end
						end
					end
					sv1 += 1
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// ==== 5. .shstrtab ====
				a0 = mem64[stack + frame.secs_ptr]
				a1 = mem64[stack + frame.sec_len]
				a2 = mem64[stack + frame.sec_cap]
				t3 = 1
				invoke secs_ensure
				mem64[stack + frame.secs_ptr] = r0
				mem64[stack + frame.sec_cap] = r1
				sv4 = mem64[stack + frame.sec_len] // shstrtab_shndx
				t0 = sv4
				t0 += 1
				mem64[stack + frame.sec_len] = t0
				addr_stack @a0, frame.shstr_ptr
				addr.near @a1, s_shstrtab
				invoke strtab_add
				t3 = sv4
				t0 = ES_STRUCT_SIZE
				t3 *= t0
				t0 = mem64[stack + frame.secs_ptr]
				t3 += t0
				mem64[t3 + ES_NAME] = r0
				t0 = SHT_STRTAB
				mem64[t3 + ES_TYPE] = t0
				t0 = mem64[stack + frame.shstr_len]
				mem64[t3 + ES_SIZE_B] = t0
				mem64[t3 + ES_DLEN] = t0
				t0 = mem64[stack + frame.shstr_ptr]
				mem64[t3 + ES_DATA] = t0
				t0 = 1
				mem64[t3 + ES_ALIGN] = t0

				// ==== 6. Emit ELF Header into ST_OUT_BUF ====
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				t1 = mem64[stack + frame.is_elf32]
				if t1 ~= 0 then
					// ELF32 header (52 bytes)
					t0 = mem64[stack + frame.sec_len]
					movi @t1, 0xff00 // SHN_LORESERVE: extended section indices required
					if t0 >=u t1 then
						goto .overflow
					end
					addr.near @a0, elf_ident32
					a1 = 16
					invoke sys.out_bytes
					a0 = ET_REL
					invoke sys.out_push_u16
					a0 = EM_386
					invoke sys.out_push_u16
					a0 = 1              // e_version
					invoke sys.out_push_u32
					a0 = 0              // e_entry
					invoke sys.out_push_u32
					a0 = 0              // e_phoff
					invoke sys.out_push_u32
					a0 = 0              // e_shoff (patched below)
					invoke sys.out_push_u32
					a0 = 0              // e_flags
					invoke sys.out_push_u32
					a0 = 52             // e_ehsize
					invoke sys.out_push_u16
					a0 = 0              // e_phentsize
					invoke sys.out_push_u16
					a0 = 0              // e_phnum
					invoke sys.out_push_u16
					a0 = 40             // e_shentsize
					invoke sys.out_push_u16
					a0 = mem64[stack + frame.sec_len] // e_shnum
					invoke sys.out_push_u16
					a0 = sv4            // e_shstrndx
					invoke sys.out_push_u16
				else
					// ELF64 header (64 bytes)
					addr.near @a0, elf_ident
					a1 = 16
					invoke sys.out_bytes
					a0 = ET_REL
					invoke sys.out_push_u16
					t0 = mem64[state + sapphire.ST_ARCH]
					if t0 == sapphire.ARCH_AARCH64 then
						a0 = EM_AARCH64
					else
						a0 = EM_X86_64
					end
					invoke sys.out_push_u16
					a0 = 1                  // e_version
					invoke sys.out_push_u32
					a0 = 0                  // e_entry
					invoke sys.out_push_u64
					a0 = 0                  // e_phoff
					invoke sys.out_push_u64
					a0 = 0                  // e_shoff (patched below)
					invoke sys.out_push_u64
					a0 = 0                  // e_flags
					invoke sys.out_push_u32
					a0 = 64                 // e_ehsize
					invoke sys.out_push_u16
					a0 = 0                  // e_phentsize
					invoke sys.out_push_u16
					a0 = 0                  // e_phnum
					invoke sys.out_push_u16
					a0 = 64                 // e_shentsize
					invoke sys.out_push_u16
					a0 = mem64[stack + frame.sec_len] // e_shnum
					invoke sys.out_push_u16
					a0 = sv4                 // e_shstrndx
					invoke sys.out_push_u16
				end

				// ==== 7. Emit Section Payloads ====
				sv0 = mem64[stack + frame.sec_len]
				sv1 = 1
				while sv1 <s sv0 do
					sv2 = sv1
					t0 = ES_STRUCT_SIZE
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0            // ElfSec*
					t0 = mem64[stack + frame.is_elf32]
					if t0 ~= 0 then
						t0 = mem64[sv2 + ES_SIZE_B]
						t1 = mem64[sv2 + ES_ALIGN]
						t0 |= t1
						t0 >>= 32
						if t0 ~= 0 then
							goto .overflow
						end
					end
					t0 = mem64[sv2 + ES_TYPE]
					if t0 == SHT_NOBITS then
						t0 = mem64[stack + frame.is_elf32]
						if t0 ~= 0 then
							a0 = mem64[sv2 + ES_ALIGN]
							invoke out_align
						end
						t1 = mem64[state + sapphire.ST_OUT_LEN]
						mem64[sv2 + ES_OFFSET] = t1
					else
						a0 = mem64[sv2 + ES_ALIGN]
						invoke out_align
						t1 = mem64[state + sapphire.ST_OUT_LEN]
						mem64[sv2 + ES_OFFSET] = t1
						a1 = mem64[sv2 + ES_DLEN]
						if a1 ~= 0 then
							a0 = mem64[sv2 + ES_DATA]
							invoke sys.out_bytes
						end
					end
					sv1 += 1
				end

				// ==== 8. Align & Patch e_shoff, then write Section Header Table ====
				t1 = mem64[stack + frame.is_elf32]
				a0 = 8
				if t1 ~= 0 then
					a0 = 4
				end
				invoke out_align
				t0 = mem64[state + sapphire.ST_OUT_LEN] // shoff
				t1 = mem64[state + sapphire.ST_OUT_BUF]
				a0 = mem64[stack + frame.is_elf32]
				if a0 == 0 then
					mem64[t1 + 40] = t0     // little-endian u64 patch at e_shoff
				else
					a0 = t0
					a0 >>= 32
					if a0 ~= 0 then
						goto .overflow
					end
					mem32[t1 + 32] = t0:32  // little-endian u32 patch at e_shoff
				end

				sv1 = 0
				t1 = mem64[stack + frame.is_elf32]
				if t1 == 0 then
					while sv1 <s sv0 do
						sv2 = sv1
						t0 = ES_STRUCT_SIZE
						sv2 *= t0
						t0 = mem64[stack + frame.secs_ptr]
						sv2 += t0
						a0 = mem64[sv2 + ES_NAME]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_TYPE]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_FLAGS]
						invoke sys.out_push_u64
						a0 = mem64[sv2 + ES_ADDR]
						invoke sys.out_push_u64
						a0 = mem64[sv2 + ES_OFFSET]
						invoke sys.out_push_u64
						a0 = mem64[sv2 + ES_SIZE_B]
						invoke sys.out_push_u64
						a0 = mem64[sv2 + ES_LINK]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_INFO]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_ALIGN]
						invoke sys.out_push_u64
						a0 = mem64[sv2 + ES_ENTSIZE]
						invoke sys.out_push_u64
						sv1 += 1
					end
				else
					while sv1 <s sv0 do
						sv2 = sv1
						t0 = ES_STRUCT_SIZE
						sv2 *= t0
						t0 = mem64[stack + frame.secs_ptr]
						sv2 += t0
						a0 = mem64[sv2 + ES_NAME]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_TYPE]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_FLAGS]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_ADDR]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_OFFSET]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_SIZE_B]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_LINK]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_INFO]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_ALIGN]
						invoke sys.out_push_u32
						a0 = mem64[sv2 + ES_ENTSIZE]
						invoke sys.out_push_u32
						sv1 += 1
					end
				end

				t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
				if t0 ~= 0 then
					t0 = mem64[stack + frame.secs_ptr]
					mem64[stack + frame.ela_secs] = t0
					t0 = mem64[stack + frame.sec_len]
					mem64[stack + frame.ela_sec_len] = t0
					t0 = mem64[stack + frame.reg_to_shndx]
					mem64[stack + frame.ela_r2s] = t0
					t0 = mem64[state + sapphire.ST_REG_LEN]
					mem64[stack + frame.ela_reg_len] = t0
					t0 = mem64[stack + frame.shstr_ptr]
					mem64[stack + frame.ela_shstr] = t0
					t0 = mem64[state + sapphire.ST_OUT_BUF]
					t1 = mem64[stack + frame.is_elf32]
					if t1 == 0 then
						t0 = mem64[t0 + 40] // e_shoff
					else
						t0 = mem32[t0 + 32] // e_shoff
					end
					mem64[stack + frame.ela_shoff] = t0
					t0 = mem64[state + sapphire.ST_OUT_LEN]
					mem64[stack + frame.ela_totlen] = t0
					addr_stack @a0, frame.ela_secs
					invoke debug_info.record_elf_layout
				end
			end

			r0 = mem64[stack + frame.ok]
			goto .done
			.overflow:
			a0 = 0
			a1 = 0
			addr.near @a2, m_overflow
			invoke sys.diag_err
			r0 = 0
			.done:
		end
		ret
	end

elf_ident:
	byte 0x7f, 'E', 'L', 'F', 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0
elf_ident32:
	byte 0x7f, 'E', 'L', 'F', 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0
s_dot:       byte ".",0
s_gnu_stack: byte ".note.GNU-stack",0
s_symtab:    byte ".symtab",0
s_strtab:    byte ".strtab",0
s_shstrtab:  byte ".shstrtab",0
s_rela:      byte ".rela",0
s_rela_dot:  byte ".rela.",0
s_rel:       byte ".rel",0
s_rel_dot:   byte ".rel.",0
m_unpl_rel:  byte "relocation references unplaced symbol",0
m_got_base: byte "gotpc requires a saved-PC label in the same section",0
m_rel_bounds: byte "ELF32 relocation out of range or target bounds",0
m_overflow: byte "section layout exceeds ELF32 representation",0
