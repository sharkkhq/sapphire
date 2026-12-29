// Mach-O 64-bit Relocatable Object (MH_OBJECT) Serializer (darwin_a64, darwin_x64)

MH_MAGIC_64            = 0xfeedfacf
CPU_TYPE_X86_64        = 0x01000007
CPU_SUBTYPE_X86_64_ALL = 3
CPU_TYPE_ARM64         = 0x0100000c
CPU_SUBTYPE_ARM64_ALL  = 0
MH_OBJECT              = 1

LC_SYMTAB        = 0x02
LC_DYSYMTAB      = 0x0b
LC_SEGMENT_64    = 0x19
LC_BUILD_VERSION = 0x32
PLATFORM_MACOS   = 1
MACOS_MINOS_11   = 0x000b0000

S_REGULAR   = 0
S_ZEROFILL  = 1
S_ATTR_CODE = 0x80000400

N_UNDF     = 0x00
N_ABS      = 0x02
N_SECT     = 0x0e
N_EXT      = 0x01
N_PEXT     = 0x10
N_WEAK_REF = 0x0040
N_WEAK_DEF = 0x0080

// Mach-O x86-64 relocation types
X86_64_RELOC_UNSIGNED = 0
X86_64_RELOC_SIGNED   = 1
X86_64_RELOC_BRANCH   = 2
X86_64_RELOC_GOT_LOAD = 3
X86_64_RELOC_GOT      = 4
X86_64_RELOC_SIGNED_1 = 6
X86_64_RELOC_SIGNED_2 = 7
X86_64_RELOC_SIGNED_4 = 8

// Mach-O ARM64 relocation types
ARM64_RELOC_UNSIGNED           = 0
ARM64_RELOC_BRANCH26           = 2
ARM64_RELOC_PAGE21             = 3
ARM64_RELOC_PAGEOFF12          = 4
ARM64_RELOC_GOT_LOAD_PAGE21    = 5
ARM64_RELOC_GOT_LOAD_PAGEOFF12 = 6
ARM64_RELOC_ADDEND             = 10

// MachSec layout (96 bytes)
MS_SECTNAME    = 0
MS_SEGNAME     = 16
MS_ADDR        = 32
MS_SIZE        = 40
MS_OFFSET      = 48
MS_ALIGN_P2    = 56
MS_RELOFF      = 64
MS_NRELOC      = 72
MS_FLAGS       = 80
MS_REG_IDX     = 88
MS_STRUCT_SIZE = 96

// MachSym layout (48 bytes)
MY_ORIG_SI     = 0
MY_STRX        = 8
MY_TYPE        = 16
MY_SECT        = 24
MY_DESC        = 32
MY_VALUE       = 40
MY_STRUCT_SIZE = 48

contract cstr_cmp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract align_log2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract copy_name16
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract strtab_add_synth
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract swap_mach_sym
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract sort_syms
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract push_mach_sym
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 144
	stack_net 0
end
contract emit_nlist
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
	stack_max 192
	stack_net 0
end
contract write_object
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

align 4
// cstr_cmp(a, b) -> signed diff
cstr_cmp:
	do
		let pa @ abi.arg0, pb @ abi.arg1
		let ca @ abi.arg2, cb @ abi.arg3
		let res @ abi.ret0
		repeat
			ca:32 = mem8[pa]
			cb:32 = mem8[pb]
			if ca:32 ~= cb:32 then
				res = ca
				res -= cb
				ret
			end
			if ca:32 == 0 then
				res = 0
				ret
			end
			pa += 1
			pb += 1
		until ca:32 == 0
		res = 0
		ret
	end

align 4
// align_log2(val) -> smallest p >= 0 such that (1 << p) >= val
align_log2:
	do
		let val_in @ abi.arg0, cur @ abi.arg1, val @ abi.arg2
		let p @ abi.ret0
		assert_distinct p, cur
		assert_distinct p, val
		val = val_in
		if val <=u 1 then
			p = 0
			ret
		end
		p = 0
		cur = 1
		while cur <u val do
			cur <<= 1
			p += 1
		end
		ret
	end

align 4
// copy_name16(dst16, prefix_cstr, name_cstr)
copy_name16:
	do
		let dst @ abi.arg0, pfx @ abi.arg1, nm @ abi.arg2
		let idx @ abi.arg3, bv @ abi.t0
		bv = 0
		mem64[dst] = bv
		mem64[dst + 8] = bv
		idx = 0
		if pfx ~= 0 then
			while idx <u 16 do
				bv:32 = mem8[pfx]
				if bv:32 == 0 then
					break
				end
				mem8[dst + idx] = bv:32
				pfx += 1
				idx += 1
			end
		end
		if nm ~= 0 then
			while idx <u 16 do
				bv:32 = mem8[nm]
				if bv:32 == 0 then
					break
				end
				mem8[dst + idx] = bv:32
				nm += 1
				idx += 1
			end
		end
		ret
	end

align 4
// strtab_add_synth(bb*, prefix_cstr, u64_val) -> offset
strtab_add_synth:
	do
		let bb_in @ abi.arg0, pfx_in @ abi.arg1, val_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let q @ abi.arg3, rem @ abi.arg4, ten @ abi.arg5
		let ptr @ abi.t0, bv @ abi.t1
		let bb @ abi.s0, pfx @ abi.s1, val @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dbuf: u64[4]), align 16
			bb = bb_in
			pfx = pfx_in
			val = val_in
			addr_stack @ptr, frame.dbuf
			ptr += 31
			bv = 0
			mem8[ptr] = bv:32
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
					mov @q, rax
					mov @rem, rdx
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem:32
				val = q
			until val == 0
			a0 = bb
			a1 = pfx
			a2 = ptr
			invoke elf64_obj.strtab_add_dot
		end
		ret
	end

align 4
// swap_mach_sym(p_a, p_b) — swaps two 48-byte MachSym records
swap_mach_sym:
	do
		let pa @ abi.arg0, pb @ abi.arg1
		let va @ abi.arg2, vb @ abi.arg3, off @ abi.t0
		off = 0
		while off <u MY_STRUCT_SIZE do
			va = mem64[pa + off]
			vb = mem64[pb + off]
			mem64[pa + off] = vb
			mem64[pb + off] = va
			off += 8
		end
		ret
	end

align 4
// sort_syms(arr_ptr, count, strtab_ptr) — in-place heapsort by symbol name
sort_syms:
	do
		let arr_in @ abi.arg0, cnt_in @ abi.arg1, st_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let arr @ abi.s0, strtab @ abi.s1, root @ abi.s2, end_i @ abi.s3, child @ abi.s4
		if cnt_in <=u 1 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start_i: u64, heap_n: u64, best: u64), align 16
			arr = arr_in
			strtab = st_in
			mem64[stack + frame.heap_n] = cnt_in

			// Phase 1: build max-heap
			t0 = cnt_in
			t0 >>= 1
			mem64[stack + frame.start_i] = t0
			while t0 >u 0 do
				t0 -= 1
				mem64[stack + frame.start_i] = t0
				root = t0
				end_i = mem64[stack + frame.heap_n]
				while root <u end_i do
					child = root
					child <<= 1
					child += 1
					if child >=u end_i then
						break
					end
					mem64[stack + frame.best] = root
					// Compare arr[best] vs arr[child]
					t0 = MY_STRUCT_SIZE
					a0 = root
					a0 *= t0
					a0 += arr
					a0 = mem64[a0 + MY_STRX]
					a0 += strtab
					a1 = child
					a1 *= t0
					a1 += arr
					a1 = mem64[a1 + MY_STRX]
					a1 += strtab
					invoke cstr_cmp
					if r0 <s 0 then
						mem64[stack + frame.best] = child
					end
					t1 = child
					t1 += 1
					if t1 <u end_i then
						t0 = MY_STRUCT_SIZE
						a0 = mem64[stack + frame.best]
						a0 *= t0
						a0 += arr
						a0 = mem64[a0 + MY_STRX]
						a0 += strtab
						a1 = t1
						a1 *= t0
						a1 += arr
						a1 = mem64[a1 + MY_STRX]
						a1 += strtab
						invoke cstr_cmp
						if r0 <s 0 then
							t1 = child
							t1 += 1
							mem64[stack + frame.best] = t1
						end
					end
					t1 = mem64[stack + frame.best]
					if t1 == root then
						break
					end
					t0 = MY_STRUCT_SIZE
					a0 = root
					a0 *= t0
					a0 += arr
					a1 = t1
					a1 *= t0
					a1 += arr
					invoke swap_mach_sym
					root = mem64[stack + frame.best]
				end
				t0 = mem64[stack + frame.start_i]
			end

			// Phase 2: extract max repeatedly
			end_i = mem64[stack + frame.heap_n]
			while end_i >u 1 do
				end_i -= 1
				t0 = MY_STRUCT_SIZE
				a0 = arr
				a1 = end_i
				a1 *= t0
				a1 += arr
				invoke swap_mach_sym
				root = 0
				while root <u end_i do
					child = root
					child <<= 1
					child += 1
					if child >=u end_i then
						break
					end
					mem64[stack + frame.best] = root
					t0 = MY_STRUCT_SIZE
					a0 = root
					a0 *= t0
					a0 += arr
					a0 = mem64[a0 + MY_STRX]
					a0 += strtab
					a1 = child
					a1 *= t0
					a1 += arr
					a1 = mem64[a1 + MY_STRX]
					a1 += strtab
					invoke cstr_cmp
					if r0 <s 0 then
						mem64[stack + frame.best] = child
					end
					t1 = child
					t1 += 1
					if t1 <u end_i then
						t0 = MY_STRUCT_SIZE
						a0 = mem64[stack + frame.best]
						a0 *= t0
						a0 += arr
						a0 = mem64[a0 + MY_STRX]
						a0 += strtab
						a1 = t1
						a1 *= t0
						a1 += arr
						a1 = mem64[a1 + MY_STRX]
						a1 += strtab
						invoke cstr_cmp
						if r0 <s 0 then
							t1 = child
							t1 += 1
							mem64[stack + frame.best] = t1
						end
					end
					t1 = mem64[stack + frame.best]
					if t1 == root then
						break
					end
					t0 = MY_STRUCT_SIZE
					a0 = root
					a0 *= t0
					a0 += arr
					a1 = t1
					a1 *= t0
					a1 += arr
					invoke swap_mach_sym
					root = mem64[stack + frame.best]
				end
			end
		end
		ret
	end

align 4
// push_mach_sym(bb*, rec_ptr) — appends 48-byte MachSym record
push_mach_sym:
	do
		let bb_in @ abi.arg0, rec_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let dst @ abi.arg2, len @ abi.arg3, tmp @ abi.arg4
		let bb @ abi.s0, rec @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			rec = rec_in
			a0 = bb
			a1 = MY_STRUCT_SIZE
			invoke elf64_obj.bb_ensure
			dst = mem64[bb + elf64_obj.BB_PTR]
			len = mem64[bb + elf64_obj.BB_LEN]
			dst += len
			tmp = mem64[rec + 0]
			mem64[dst + 0] = tmp
			tmp = mem64[rec + 8]
			mem64[dst + 8] = tmp
			tmp = mem64[rec + 16]
			mem64[dst + 16] = tmp
			tmp = mem64[rec + 24]
			mem64[dst + 24] = tmp
			tmp = mem64[rec + 32]
			mem64[dst + 32] = tmp
			tmp = mem64[rec + 40]
			mem64[dst + 40] = tmp
			len += MY_STRUCT_SIZE
			mem64[bb + elf64_obj.BB_LEN] = len
		end
		ret
	end

align 4
// emit_nlist(bb*, MachSym*) — appends 16-byte nlist_64
emit_nlist:
	do
		let bb_in @ abi.arg0, rec_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let bb @ abi.s0, rec @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			bb = bb_in
			rec = rec_in
			a0 = bb
			a1 = 16
			invoke elf64_obj.bb_ensure
			a0 = bb
			a1 = mem64[rec + MY_STRX]
			invoke elf64_obj.bb_push_u32
			a0 = bb
			a1 = mem64[rec + MY_TYPE]
			invoke elf64_obj.bb_push_u8
			a0 = bb
			a1 = mem64[rec + MY_SECT]
			invoke elf64_obj.bb_push_u8
			a0 = bb
			a1 = mem64[rec + MY_DESC]
			invoke elf64_obj.bb_push_u16
			a0 = bb
			a1 = mem64[rec + MY_VALUE]
			invoke elf64_obj.bb_push_u64
		end
		ret
	end

align 4
// ---- Main Serializer: write_object() -> ok(1/0) ----
write_object:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t3 @ abi.arg3, t4 @ abi.arg4, t5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(str_ptr: u64, str_len: u64, str_cap: u64, secs_ptr: u64, secs_len: u64, secs_cap: u64, loc_ptr: u64, loc_len: u64, loc_cap: u64, ext_ptr: u64, ext_len: u64, ext_cap: u64, und_ptr: u64, und_len: u64, und_cap: u64, nlist_ptr: u64, nlist_len: u64, nlist_cap: u64, rel_ptr: u64, rel_len: u64, rel_cap: u64, reg_to_sec: u64, sym_ref: u64, sym_to_idx: u64, reg_len: u64, total_syms: u64, nsects: u64, cur_vm: u64, seg_fileoff: u64, seg_filesize: u64, sizeofcmds: u64, nlocals: u64, nextdefs: u64, nundefs: u64, nsyms: u64, symoff: u64, stroff: u64, is_a64: u64, ok: u64, cur_sec: u64, cur_val: u64, cur_type: u64, cur_desc: u64, cur_rel: u64, cur_add: u64, cur_si: u64, rel_base_off: u64, my_rec: u64[6]), align 16
			t0 = 1
			mem64[stack + frame.ok] = t0
			t0 = 0
			mem64[stack + frame.cur_vm] = t0
			mem64[stack + frame.nsects] = t0
			t0 = mem64[state + sapphire.ST_ARCH]
			t1 = 0
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = 1
			end
			mem64[stack + frame.is_a64] = t1

			// Initialize growable buffers
			addr_stack @a0, frame.str_ptr
			movi @a1, 65536
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.secs_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.loc_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.ext_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.und_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.nlist_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.rel_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init

			// Leading NUL byte in Mach-O string table (n_strx = 0 -> "")
			addr_stack @a0, frame.str_ptr
			a1 = 1
			invoke elf64_obj.bb_ensure
			addr_stack @a0, frame.str_ptr
			a1 = 0
			invoke elf64_obj.bb_push_u8

			// Allocate maps
			sv0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reg_len] = sv0
			a0 = sv0
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.reg_to_sec] = r0

			sv1 = mem64[state + sapphire.ST_SYM_LEN]
			mem64[stack + frame.total_syms] = sv1
			a0 = sv1
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.sym_ref] = r0

			a0 = sv1
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.sym_to_idx] = r0
			t0 = 0
			t1 = -1
			while t0 <s sv1 do
				mem64[r0 + t0 * 8] = t1
				t0 += 1
			end

			// ==== 1. Pre-scan ObjReloc entries to mark referenced non-exported labels ====
			sv2 = 0
			while sv2 <s sv0 do
				a0 = sv2
				invoke core.reg_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.RG_EMITTED]
				if t0 == 1 then
					sv4 = mem64[sv3 + sapphire.RG_RELOC_LEN]
					t4 = 0
					while t4 <s sv4 do
						mem64[stack + frame.cur_si] = t4
						t0 = mem64[sv3 + sapphire.RG_RELOCS]
						t1 = sapphire.OR_SIZE
						t3 = t4
						t3 *= t1
						t3 += t0
						a0 = mem64[t3 + sapphire.OR_SYM]
						mem64[stack + frame.cur_rel] = a0
						t1 = mem64[stack + frame.sym_ref]
						t0 = 1
						mem8[t1 + a0] = t0:32
						invoke core.sym_ptr
						t0 = mem64[r0 + sapphire.SM_KIND]
						if t0 == sapphire.SYM_ALIAS then
							t0 = mem64[r0 + sapphire.SM_OBJ_META]
							t0 &= 1
							if t0 == 0 then
								a0 = mem64[stack + frame.cur_rel]
								invoke core.resolve_alias_sym
								if r0 >=s 0 then
									t1 = mem64[stack + frame.sym_ref]
									t0 = 1
									mem8[t1 + r0] = t0:32
								end
							end
						end
						t4 = mem64[stack + frame.cur_si]
						t4 += 1
					end
				end
				sv2 += 1
			end

			// ==== 2. Map emitted regions -> Mach-O sections ====
			sv2 = 0
			while sv2 <s sv0 do
				a0 = sv2
				invoke core.reg_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.RG_EMITTED]
				if t0 == 1 then
					addr_stack @a0, frame.secs_ptr
					a1 = MS_STRUCT_SIZE
					invoke elf64_obj.bb_ensure
					t0 = mem64[stack + frame.secs_ptr]
					t1 = mem64[stack + frame.secs_len]
					sv4 = t0
					sv4 += t1              // MachSec*
					t1 += MS_STRUCT_SIZE
					mem64[stack + frame.secs_len] = t1

					// 1-based section index
					t0 = mem64[stack + frame.nsects]
					t0 += 1
					mem64[stack + frame.nsects] = t0
					t1 = mem64[stack + frame.reg_to_sec]
					mem64[t1 + sv2 * 8] = t0
					mem64[sv4 + MS_REG_IDX] = sv2

					// bare = name + 1 if name[0] == '.' else name
					t3 = mem64[sv3 + sapphire.RG_NAME]
					t0:32 = mem8[t3]
					if t0:32 == '.' then
						t3 += 1
					end
					mem64[stack + frame.cur_rel] = t3 // bare

					// Determine segname, sectname, flags
					t4 = mem64[sv3 + sapphire.RG_ATTRS]
					t0 = t4
					t0 &= sapphire.REG_ATTR_NOBITS
					if t0 ~= 0 then
						// NOBITS -> (__DATA, __bss or __<bare>, S_ZEROFILL)
						a0 = sv4
						a0 += MS_SEGNAME
						addr.near @a1, s_seg_data
						a2 = 0
						invoke copy_name16
						a0 = mem64[stack + frame.cur_rel]
						t0:32 = mem8[a0]
						if t0:32 == 0 then
							a0 = sv4
							addr.near @a1, s_sec_bss
							a2 = 0
							invoke copy_name16
						else
							t0:32 = mem8[a0]
							t1:32 = mem8[a0 + 1]
							if t0:32 == '_' then
								if t1:32 == '_' then
									a2 = a0
									a0 = sv4
									a1 = 0
									invoke copy_name16
								else
									a2 = a0
									a0 = sv4
									addr.near @a1, s_dunder
									invoke copy_name16
								end
							else
								a2 = a0
								a0 = sv4
								addr.near @a1, s_dunder
								invoke copy_name16
							end
						end
						t0 = S_ZEROFILL
						mem64[sv4 + MS_FLAGS] = t0
					else
						// Check EXEC or (attrs == 0 && bare == "text")
						t5 = 0
						t0 = t4
						t0 &= sapphire.REG_ATTR_EXEC
						if t0 ~= 0 then
							t5 = 1
						else
							if t4 == 0 then
								a0 = mem64[stack + frame.cur_rel]
								addr.near @a1, s_text
								invoke sys.streq
								if r0 ~= 0 then
									t5 = 1
								end
							end
						end
						if t5 ~= 0 then
							// EXEC -> (__TEXT, __text or __<bare>, S_ATTR_CODE)
							a0 = sv4
							a0 += MS_SEGNAME
							addr.near @a1, s_seg_text
							a2 = 0
							invoke copy_name16
							a0 = mem64[stack + frame.cur_rel]
							t0:32 = mem8[a0]
							t1:32 = mem8[a0 + 1]
							if t0:32 == '_' then
								if t1:32 == '_' then
									a2 = a0
									a0 = sv4
									a1 = 0
									invoke copy_name16
								else
									a2 = a0
									a0 = sv4
									addr.near @a1, s_dunder
									invoke copy_name16
								end
							else
								a2 = a0
								a0 = sv4
								addr.near @a1, s_dunder
								invoke copy_name16
							end
							movi @t0, S_ATTR_CODE
							mem64[sv4 + MS_FLAGS] = t0
						else
							t0 = t4
							t0 &= sapphire.REG_ATTR_WRITE
							if t0 ~= 0 then
								// WRITE -> (__DATA, __data or __<bare>, S_REGULAR)
								a0 = sv4
								a0 += MS_SEGNAME
								addr.near @a1, s_seg_data
								a2 = 0
								invoke copy_name16
								a0 = mem64[stack + frame.cur_rel]
								t0:32 = mem8[a0]
								t1:32 = mem8[a0 + 1]
								if t0:32 == '_' then
									if t1:32 == '_' then
										a2 = a0
										a0 = sv4
										a1 = 0
										invoke copy_name16
									else
										a2 = a0
										a0 = sv4
										addr.near @a1, s_dunder
										invoke copy_name16
									end
								else
									a2 = a0
									a0 = sv4
									addr.near @a1, s_dunder
									invoke copy_name16
								end
								t0 = S_REGULAR
								mem64[sv4 + MS_FLAGS] = t0
							else
								// rodata/const -> (__TEXT, __const if rodata/rdata/const else __<bare>, S_REGULAR)
								a0 = sv4
								a0 += MS_SEGNAME
								addr.near @a1, s_seg_text
								a2 = 0
								invoke copy_name16
								t5 = 0
								a0 = mem64[stack + frame.cur_rel]
								addr.near @a1, s_rodata
								invoke sys.streq
								if r0 ~= 0 then
									t5 = 1
								else
									a0 = mem64[stack + frame.cur_rel]
									addr.near @a1, s_rdata
									invoke sys.streq
									if r0 ~= 0 then
										t5 = 1
									else
										a0 = mem64[stack + frame.cur_rel]
										addr.near @a1, s_const
										invoke sys.streq
										if r0 ~= 0 then
											t5 = 1
										end
									end
								end
								if t5 ~= 0 then
									a0 = sv4
									addr.near @a1, s_sec_const
									a2 = 0
									invoke copy_name16
								else
									a0 = mem64[stack + frame.cur_rel]
									t0:32 = mem8[a0]
									t1:32 = mem8[a0 + 1]
									if t0:32 == '_' then
										if t1:32 == '_' then
											a2 = a0
											a0 = sv4
											a1 = 0
											invoke copy_name16
										else
											a2 = a0
											a0 = sv4
											addr.near @a1, s_dunder
											invoke copy_name16
										end
									else
										a2 = a0
										a0 = sv4
										addr.near @a1, s_dunder
										invoke copy_name16
									end
								end
								t0 = S_REGULAR
								mem64[sv4 + MS_FLAGS] = t0
							end
						end
					end

					// Alignment & monotonic vmaddr
					a0 = mem64[sv3 + sapphire.RG_ALIGN]
					if a0 == 0 then
						a0 = 1
					end
					t0 = mem64[stack + frame.is_a64]
					if t0 ~= 0 then
						t1 = mem64[sv4 + MS_FLAGS]
						movi @t3, S_ATTR_CODE
						if t1 == t3 then
							if a0 <u 4 then
								a0 = 4
							end
						end
					end
					invoke align_log2
					mem64[sv4 + MS_ALIGN_P2] = r0
					t0 = 1
					t3 = r0
					while t3 >u 0 do
						t0 <<= 1
						t3 -= 1
					end                    // eff_align
					t1 = mem64[stack + frame.cur_vm]
					t3 = t0
					t3 -= 1
					t1 += t3
					t3 = ~t3
					t1 &= t3
					mem64[sv4 + MS_ADDR] = t1
					t4 = mem64[sv3 + sapphire.RG_DATA_LEN]
					mem64[sv4 + MS_SIZE] = t4
					t1 += t4
					mem64[stack + frame.cur_vm] = t1
					t0 = 0
					mem64[sv4 + MS_OFFSET] = t0
					mem64[sv4 + MS_RELOFF] = t0
					mem64[sv4 + MS_NRELOC] = t0
				end
				sv2 += 1
			end

			// ==== 3. Collect symbols into [locals], [extdefs], [undefs] ====
			sv2 = 0
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.SM_KIND]
				t1 = mem64[sv3 + sapphire.SM_OBJ_META]

				if t0 == sapphire.SYM_EXTERN then
					// Undefined external symbol
					addr_stack @a0, frame.str_ptr
					addr.near @a1, s_under
					a2 = mem64[sv3 + sapphire.SM_NAME]
					invoke elf64_obj.strtab_add_dot
					addr_stack @sv4, frame.my_rec
					mem64[sv4 + MY_ORIG_SI] = sv2
					mem64[sv4 + MY_STRX] = r0
					t0 = N_UNDF | N_EXT
					mem64[sv4 + MY_TYPE] = t0
					t0 = 0
					mem64[sv4 + MY_SECT] = t0
					mem64[sv4 + MY_VALUE] = t0
					t1 = mem64[sv3 + sapphire.SM_OBJ_META]
					t1 >>= 1
					t1 &= 3
					t0 = 0
					if t1 == sapphire.SYM_BIND_WEAK then
						t0 = N_WEAK_REF
					end
					mem64[sv4 + MY_DESC] = t0
					addr_stack @a0, frame.und_ptr
					a1 = sv4
					invoke push_mach_sym
				else
					t3 = t1
					t3 &= 1
					if t3 ~= 0 then
						// Exported defined symbol (SYM_CONST, SYM_LABEL, or SYM_ALIAS)
						t5 = 0             // do_emit
						if t0 == sapphire.SYM_CONST then
							t4 = N_ABS | N_EXT
							mem64[stack + frame.cur_type] = t4
							t4 = 0
							mem64[stack + frame.cur_sec] = t4
							t4 = mem64[sv3 + sapphire.SM_CACHE_LO]
							mem64[stack + frame.cur_val] = t4
							t5 = 1
						else
							if t0 == 0 then
								// SYM_LABEL
								t4 = mem64[sv3 + sapphire.SM_REG_IDX]
								if t4 >=s 0 then
									t3 = mem64[stack + frame.reg_to_sec]
									t3 = mem64[t3 + t4 * 8]
									if t3 >u 0 then
										mem64[stack + frame.cur_sec] = t3
										t4 = t3
										t4 -= 1
										t0 = MS_STRUCT_SIZE
										t4 *= t0
										t0 = mem64[stack + frame.secs_ptr]
										t4 += t0
										t4 = mem64[t4 + MS_ADDR]
										t0 = mem64[sv3 + sapphire.SM_ADDR]
										t4 += t0
										mem64[stack + frame.cur_val] = t4
										t4 = N_SECT | N_EXT
										mem64[stack + frame.cur_type] = t4
										t5 = 1
									end
								end
							else
								if t0 == sapphire.SYM_ALIAS then
									a0 = sv2
									invoke core.resolve_alias_sym
									t5 = 0
									if r0 >=s 0 then
										a0 := r0
										invoke core.sym_ptr
										t3 = r0
										t0 = mem64[t3 + sapphire.SM_KIND]
										if t0 == sapphire.SYM_CONST then
											t4 = N_ABS | N_EXT
											mem64[stack + frame.cur_type] = t4
											t4 = 0
											mem64[stack + frame.cur_sec] = t4
											t4 = mem64[t3 + sapphire.SM_CACHE_LO]
											mem64[stack + frame.cur_val] = t4
											t5 = 1
										else
											if t0 == 0 then
												t4 = mem64[t3 + sapphire.SM_REG_IDX]
												if t4 >=s 0 then
													t0 = mem64[stack + frame.reg_to_sec]
													t0 = mem64[t0 + t4 * 8]
													if t0 >u 0 then
														mem64[stack + frame.cur_sec] = t0
														t4 = t0
														t4 -= 1
														t1 = MS_STRUCT_SIZE
														t4 *= t1
														t1 = mem64[stack + frame.secs_ptr]
														t4 += t1
														t4 = mem64[t4 + MS_ADDR]
														t1 = mem64[t3 + sapphire.SM_ADDR]
														t4 += t1
														mem64[stack + frame.cur_val] = t4
														t4 = N_SECT | N_EXT
														mem64[stack + frame.cur_type] = t4
														t5 = 1
													end
												end
											end
										end
									end
								end
							end
						end
						if t5 ~= 0 then
							addr_stack @a0, frame.str_ptr
							addr.near @a1, s_under
							a2 = mem64[sv3 + sapphire.SM_NAME]
							invoke elf64_obj.strtab_add_dot
							addr_stack @sv4, frame.my_rec
							mem64[sv4 + MY_ORIG_SI] = sv2
							mem64[sv4 + MY_STRX] = r0
							t0 = mem64[stack + frame.cur_type]
							t1 = mem64[sv3 + sapphire.SM_OBJ_META]
							t3 = t1
							t3 &= 8        // SYM_VIS_HIDDEN
							if t3 ~= 0 then
								t0 |= N_PEXT
							end
							mem64[sv4 + MY_TYPE] = t0
							t0 = mem64[stack + frame.cur_sec]
							mem64[sv4 + MY_SECT] = t0
							t0 = mem64[stack + frame.cur_val]
							mem64[sv4 + MY_VALUE] = t0
							t1 >>= 1
							t1 &= 3
							t0 = 0
							if t1 == sapphire.SYM_BIND_WEAK then
								t0 = N_WEAK_DEF
							end
							mem64[sv4 + MY_DESC] = t0
							addr_stack @a0, frame.ext_ptr
							a1 = sv4
							invoke push_mach_sym
						end
					else
						// Non-exported local symbol: emit SYM_LABEL, or reloc-referenced LOCAL/PRIVATE label
						t5 = 0             // 0=skip, 1=use SM_NAME, 2=use synthetic l_loc_<si>
						if t0 == 0 then
							t5 = 1
						else
							if t0 == sapphire.SYM_LOCAL_LABEL then
								t3 = mem64[stack + frame.sym_ref]
								t3:32 = mem8[t3 + sv2]
								if t3:32 ~= 0 then
									t5 = 2
								end
							else
								if t0 == sapphire.SYM_PRIVATE_LABEL then
									t3 = mem64[stack + frame.sym_ref]
									t3:32 = mem8[t3 + sv2]
									if t3:32 ~= 0 then
										t5 = 2
									end
								end
							end
						end
						if t5 ~= 0 then
							t4 = mem64[sv3 + sapphire.SM_REG_IDX]
							if t4 >=s 0 then
								t3 = mem64[stack + frame.reg_to_sec]
								t3 = mem64[t3 + t4 * 8]
								if t3 >u 0 then
									mem64[stack + frame.cur_sec] = t3
									t4 = t3
									t4 -= 1
									t0 = MS_STRUCT_SIZE
									t4 *= t0
									t0 = mem64[stack + frame.secs_ptr]
									t4 += t0
									t4 = mem64[t4 + MS_ADDR]
									t0 = mem64[sv3 + sapphire.SM_ADDR]
									t4 += t0
									mem64[stack + frame.cur_val] = t4
									if t5 == 1 then
										addr_stack @a0, frame.str_ptr
										a1 = mem64[sv3 + sapphire.SM_NAME]
										invoke elf64_obj.strtab_add
									else
										addr_stack @a0, frame.str_ptr
										addr.near @a1, s_loc_pfx
										a2 = sv2
										invoke strtab_add_synth
									end
									addr_stack @sv4, frame.my_rec
									mem64[sv4 + MY_ORIG_SI] = sv2
									mem64[sv4 + MY_STRX] = r0
									t0 = N_SECT
									mem64[sv4 + MY_TYPE] = t0
									t0 = mem64[stack + frame.cur_sec]
									mem64[sv4 + MY_SECT] = t0
									t0 = 0
									mem64[sv4 + MY_DESC] = t0
									t0 = mem64[stack + frame.cur_val]
									mem64[sv4 + MY_VALUE] = t0
									addr_stack @a0, frame.loc_ptr
									a1 = sv4
									invoke push_mach_sym
								end
							end
						end
					end
				end
				sv2 += 1
			end

			// Compute counts & sort extdefs and undefs alphabetically
			// Divide byte length by MY_STRUCT_SIZE (48 = 3 * 16)
			t0 = mem64[stack + frame.loc_len]
			t1 = MY_STRUCT_SIZE
			if_arch aarch64
				udiv @t0, @t0, @t1
			elseif_arch x86
				mov rax, @t0
				xor edx, edx
				div @t1
				mov @t0, rax
			end
			mem64[stack + frame.nlocals] = t0

			t0 = mem64[stack + frame.ext_len]
			t1 = MY_STRUCT_SIZE
			if_arch aarch64
				udiv @t0, @t0, @t1
			elseif_arch x86
				mov rax, @t0
				xor edx, edx
				div @t1
				mov @t0, rax
			end
			mem64[stack + frame.nextdefs] = t0

			t0 = mem64[stack + frame.und_len]
			t1 = MY_STRUCT_SIZE
			if_arch aarch64
				udiv @t0, @t0, @t1
			elseif_arch x86
				mov rax, @t0
				xor edx, edx
				div @t1
				mov @t0, rax
			end
			mem64[stack + frame.nundefs] = t0

			a0 = mem64[stack + frame.ext_ptr]
			a1 = mem64[stack + frame.nextdefs]
			a2 = mem64[stack + frame.str_ptr]
			invoke sort_syms

			a0 = mem64[stack + frame.und_ptr]
			a1 = mem64[stack + frame.nundefs]
			a2 = mem64[stack + frame.str_ptr]
			invoke sort_syms

			// Assign final Mach-O symbol indices & emit nlist_64 table
			sv4 = 0                        // final sym index
			// Locals
			sv2 = 0
			sv3 = mem64[stack + frame.nlocals]
			while sv2 <u sv3 do
				t0 = MY_STRUCT_SIZE
				a1 = sv2
				a1 *= t0
				t0 = mem64[stack + frame.loc_ptr]
				a1 += t0
				t1 = mem64[a1 + MY_ORIG_SI]
				t3 = mem64[stack + frame.sym_to_idx]
				mem64[t3 + t1 * 8] = sv4
				addr_stack @a0, frame.nlist_ptr
				invoke emit_nlist
				sv4 += 1
				sv2 += 1
			end
			// Extdefs
			sv2 = 0
			sv3 = mem64[stack + frame.nextdefs]
			while sv2 <u sv3 do
				t0 = MY_STRUCT_SIZE
				a1 = sv2
				a1 *= t0
				t0 = mem64[stack + frame.ext_ptr]
				a1 += t0
				t1 = mem64[a1 + MY_ORIG_SI]
				t3 = mem64[stack + frame.sym_to_idx]
				mem64[t3 + t1 * 8] = sv4
				addr_stack @a0, frame.nlist_ptr
				invoke emit_nlist
				sv4 += 1
				sv2 += 1
			end
			// Undefs (deduplicated by sorted name across modules)
			sv2 = 0
			sv3 = mem64[stack + frame.nundefs]
			t0 = 0
			mem64[stack + frame.cur_val] = t0 // emitted undef count
			mem64[stack + frame.cur_sec] = t0 // prev strx
			while sv2 <u sv3 do
				t0 = MY_STRUCT_SIZE
				a1 = sv2
				a1 *= t0
				t0 = mem64[stack + frame.und_ptr]
				a1 += t0
				t0 = 0
				mem64[stack + frame.cur_type] = t0 // is_dup
				t0 = mem64[stack + frame.cur_val]
				if t0 ~= 0 then
					t1 = mem64[a1 + MY_STRX]
					a0 = mem64[stack + frame.str_ptr]
					a2 = a0
					a0 += t1
					t1 = mem64[stack + frame.cur_sec]
					a1 = a2
					a1 += t1
					invoke sys.streq
					if r0 ~= 0 then
						t0 = 1
						mem64[stack + frame.cur_type] = t0
					end
					// Reload a1 = &und_ptr[sv2]
					t0 = MY_STRUCT_SIZE
					a1 = sv2
					a1 *= t0
					t0 = mem64[stack + frame.und_ptr]
					a1 += t0
				end
				t1 = mem64[a1 + MY_ORIG_SI]
				t3 = mem64[stack + frame.sym_to_idx]
				t0 = mem64[stack + frame.cur_type]
				if t0 ~= 0 then
					t0 = sv4
					t0 -= 1
					mem64[t3 + t1 * 8] = t0
				else
					t0 = mem64[a1 + MY_STRX]
					mem64[stack + frame.cur_sec] = t0
					mem64[t3 + t1 * 8] = sv4
					addr_stack @a0, frame.nlist_ptr
					invoke emit_nlist
					sv4 += 1
					t0 = mem64[stack + frame.cur_val]
					t0 += 1
					mem64[stack + frame.cur_val] = t0
				end
				sv2 += 1
			end
			t0 = mem64[stack + frame.cur_val]
			mem64[stack + frame.nundefs] = t0
			mem64[stack + frame.nsyms] = sv4

			// Pad string table to 4-byte alignment
			t0 = mem64[stack + frame.str_len]
			t0 &= 3
			if t0 ~= 0 then
				sv2 = 4
				sv2 -= t0
				while sv2 >u 0 do
					addr_stack @a0, frame.str_ptr
					a1 = 1
					invoke elf64_obj.bb_ensure
					addr_stack @a0, frame.str_ptr
					a1 = 0
					invoke elf64_obj.bb_push_u8
					sv2 -= 1
				end
			end

			// ==== 4. Convert relocations & patch section payloads in-place ====
			sv0 = mem64[stack + frame.nsects]
			sv1 = 0                        // sec idx (0-based)
			while sv1 <u sv0 do
				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					break
				end
				t0 = MS_STRUCT_SIZE
				sv2 = sv1
				sv2 *= t0
				t0 = mem64[stack + frame.secs_ptr]
				sv2 += t0                  // MachSec*
				a0 = mem64[sv2 + MS_REG_IDX]
				invoke core.reg_ptr
				sv3 = r0                   // RegRec*
				t0 = mem64[sv3 + sapphire.RG_RELOC_LEN]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.rel_len]
					mem64[sv2 + MS_RELOFF] = t1 // temporary byte offset within rel_buf
					sv4 = t0               // iterate k from reloc_len-1 down to 0
					while sv4 >s 0 do
						t0 = mem64[stack + frame.ok]
						if t0 == 0 then
							break
						end
						sv4 -= 1
						t0 = mem64[sv3 + sapphire.RG_RELOCS]
						t1 = sapphire.OR_SIZE
						t3 = sv4
						t3 *= t1
						t3 += t0
						mem64[stack + frame.cur_rel] = t3

						// Resolve target symbol -> Mach-O sym index
						a0 = mem64[t3 + sapphire.OR_SYM]
						mem64[stack + frame.cur_si] = a0
						invoke core.sym_ptr
						t5 = r0
						t0 = mem64[t5 + sapphire.SM_KIND]
						if t0 == sapphire.SYM_ALIAS then
							t0 = mem64[t5 + sapphire.SM_OBJ_META]
							t0 &= 1
							if t0 == 0 then
								a0 = mem64[stack + frame.cur_si]
								invoke core.resolve_alias_sym
								if r0 >=s 0 then
									mem64[stack + frame.cur_si] = r0
								end
							end
						end
						t0 = mem64[stack + frame.cur_si]
						t1 = mem64[stack + frame.sym_to_idx]
						t4 = mem64[t1 + t0 * 8] // macho_sym_idx
						if t4 <s 0 then
							a0 = mem64[stack + frame.cur_si]
							invoke core.sym_ptr
							t5 = r0
							a0 = mem64[t5 + sapphire.SM_FILE]
							a1 = mem64[t5 + sapphire.SM_LINE]
							addr.near @a2, m_unpl_rel
							invoke sys.diag_err
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						mem64[stack + frame.cur_si] = t4 // save macho_sym_idx

						t3 = mem64[stack + frame.cur_rel]
						t0 = mem64[t3 + sapphire.OR_OFFSET]
						mem64[stack + frame.cur_val] = t0 // off
						t0 = mem64[t3 + sapphire.OR_ADDEND]
						mem64[stack + frame.cur_add] = t0 // addend
						t1 = mem64[t3 + sapphire.OR_TYPE]

						t0 = mem64[stack + frame.is_a64]
						if t0 == 0 then
							// ---- x86-64 Mach-O relocations ----
							t3 = mem64[sv3 + sapphire.RG_DATA_BUF]
							t5 = mem64[stack + frame.cur_val] // off
							a2 = mem64[stack + frame.cur_add] // addend
							if t1 == elf64_obj.R_X86_64_64 then
								mem64[t3 + t5] = a2
								// UNSIGNED, pcrel=0, len=3, ext=1
								t0 = mem64[stack + frame.cur_si]
								t0 &= 0xffffff
								movi @t4, (3 << 25) | (1 << 27) | (X86_64_RELOC_UNSIGNED << 28)
								t0 |= t4
								mem64[stack + frame.cur_type] = t0
							else
								if t1 == elf64_obj.R_X86_64_32 then
									mem32[t3 + t5] = a2:32
									t0 = mem64[stack + frame.cur_si]
									t0 &= 0xffffff
									movi @t4, (2 << 25) | (1 << 27) | (X86_64_RELOC_UNSIGNED << 28)
									t0 |= t4
									mem64[stack + frame.cur_type] = t0
								else
									if t1 == elf64_obj.R_X86_64_32S then
										mem32[t3 + t5] = a2:32
										t0 = mem64[stack + frame.cur_si]
										t0 &= 0xffffff
										movi @t4, (2 << 25) | (1 << 27) | (X86_64_RELOC_UNSIGNED << 28)
										t0 |= t4
										mem64[stack + frame.cur_type] = t0
									else
										if t1 == elf64_obj.R_X86_64_PLT32 then
											a2 += 4
											mem32[t3 + t5] = a2:32
											t0 = mem64[stack + frame.cur_si]
											t0 &= 0xffffff
											movi @t4, (1 << 24) | (2 << 25) | (1 << 27) | (X86_64_RELOC_BRANCH << 28)
											t0 |= t4
											mem64[stack + frame.cur_type] = t0
										else
											if t1 == elf64_obj.R_X86_64_PC32 then
												a2 += 4
												mem32[t3 + t5] = a2:32
												t4 = X86_64_RELOC_SIGNED
												t0 = -1
												if a2 == t0 then
													t4 = X86_64_RELOC_SIGNED_1
												else
													t0 = -2
													if a2 == t0 then
														t4 = X86_64_RELOC_SIGNED_2
													else
														t0 = -3
														if a2 == t0 then
															t4 = X86_64_RELOC_SIGNED_4
														else
															t0 = -4
															if a2 == t0 then
																t4 = X86_64_RELOC_SIGNED_4
															end
														end
													end
												end
												t4 <<= 28
												t0 = mem64[stack + frame.cur_si]
												t0 &= 0xffffff
												movi @t1, (1 << 24) | (2 << 25) | (1 << 27)
												t0 |= t1
												t0 |= t4
												mem64[stack + frame.cur_type] = t0
											else
												if t1 == elf64_obj.R_X86_64_GOTPCREL then
													a2 += 4
													mem32[t3 + t5] = a2:32
													t4 = X86_64_RELOC_GOT
													if t5 >=u 2 then
														t0 = t3
														t0 += t5
														t0:32 = mem8[t0 - 2]
														if t0:32 == 0x8b then
															t4 = X86_64_RELOC_GOT_LOAD
														end
													end
													t4 <<= 28
													t0 = mem64[stack + frame.cur_si]
													t0 &= 0xffffff
													movi @t1, (1 << 24) | (2 << 25) | (1 << 27)
													t0 |= t1
													t0 |= t4
													mem64[stack + frame.cur_type] = t0
												else
													a0 = 0
													a1 = 0
													addr.near @a2, m_unsup_rel
													invoke sys.diag_err
													t0 = 0
													mem64[stack + frame.ok] = t0
													break
												end
											end
										end
									end
								end
							end
							// Emit 8-byte relocation_info
							addr_stack @a0, frame.rel_ptr
							a1 = mem64[stack + frame.cur_val]
							invoke elf64_obj.bb_push_u32
							addr_stack @a0, frame.rel_ptr
							a1 = mem64[stack + frame.cur_type]
							invoke elf64_obj.bb_push_u32
							t0 = mem64[sv2 + MS_NRELOC]
							t0 += 1
							mem64[sv2 + MS_NRELOC] = t0
						else
							// ---- AArch64 Mach-O relocations ----
							t3 = mem64[sv3 + sapphire.RG_DATA_BUF]
							t5 = mem64[stack + frame.cur_val] // off
							a2 = mem64[stack + frame.cur_add] // addend
							t4 = 0         // need_addend = 0
							if t1 == elf64_obj.R_AARCH64_ABS64 then
								mem64[t3 + t5] = a2
								t0 = mem64[stack + frame.cur_si]
								t0 &= 0xffffff
								movi @t1, (3 << 25) | (1 << 27) | (ARM64_RELOC_UNSIGNED << 28)
								t0 |= t1
								mem64[stack + frame.cur_type] = t0
							else
								if t1 == elf64_obj.R_AARCH64_ABS32 then
									mem32[t3 + t5] = a2:32
									t0 = mem64[stack + frame.cur_si]
									t0 &= 0xffffff
									movi @t1, (2 << 25) | (1 << 27) | (ARM64_RELOC_UNSIGNED << 28)
									t0 |= t1
									mem64[stack + frame.cur_type] = t0
								else
									if t1 == elf64_obj.R_AARCH64_JUMP26 then
										t4 = 1
										t0 = mem64[stack + frame.cur_si]
										t0 &= 0xffffff
										movi @t1, (1 << 24) | (2 << 25) | (1 << 27) | (ARM64_RELOC_BRANCH26 << 28)
										t0 |= t1
										mem64[stack + frame.cur_type] = t0
									else
										if t1 == elf64_obj.R_AARCH64_CALL26 then
											t4 = 1
											t0 = mem64[stack + frame.cur_si]
											t0 &= 0xffffff
											movi @t1, (1 << 24) | (2 << 25) | (1 << 27) | (ARM64_RELOC_BRANCH26 << 28)
											t0 |= t1
											mem64[stack + frame.cur_type] = t0
										else
											if t1 == elf64_obj.R_AARCH64_ADR_PREL_PG_HI21 then
												t4 = 1
												t0 = mem64[stack + frame.cur_si]
												t0 &= 0xffffff
												movi @t1, (1 << 24) | (2 << 25) | (1 << 27) | (ARM64_RELOC_PAGE21 << 28)
												t0 |= t1
												mem64[stack + frame.cur_type] = t0
											else
												if t1 == elf64_obj.R_AARCH64_ADR_GOT_PAGE then
													t0 = mem64[stack + frame.cur_si]
													t0 &= 0xffffff
													movi @t1, (1 << 24) | (2 << 25) | (1 << 27) | (ARM64_RELOC_GOT_LOAD_PAGE21 << 28)
													t0 |= t1
													mem64[stack + frame.cur_type] = t0
												else
													if t1 == elf64_obj.R_AARCH64_LD64_GOT_LO12_NC then
														t0 = mem64[stack + frame.cur_si]
														t0 &= 0xffffff
														movi @t1, (2 << 25) | (1 << 27) | (ARM64_RELOC_GOT_LOAD_PAGEOFF12 << 28)
														t0 |= t1
														mem64[stack + frame.cur_type] = t0
													else
														// Check all PAGEOFF12 variants
														t0 = 0
														if t1 == elf64_obj.R_AARCH64_ADD_ABS_LO12_NC then
															t0 = 1
														elseif t1 == elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC then
															t0 = 1
														elseif t1 == elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC then
															t0 = 1
														elseif t1 == elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC then
															t0 = 1
														elseif t1 == elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC then
															t0 = 1
														elseif t1 == elf64_obj.R_AARCH64_LDST128_ABS_LO12_NC then
															t0 = 1
														end
														if t0 ~= 0 then
															t4 = 1
															t0 = mem64[stack + frame.cur_si]
															t0 &= 0xffffff
															movi @t1, (2 << 25) | (1 << 27) | (ARM64_RELOC_PAGEOFF12 << 28)
															t0 |= t1
															mem64[stack + frame.cur_type] = t0
														else
															a0 = 0
															a1 = 0
															addr.near @a2, m_unsup_rel
															invoke sys.diag_err
															t0 = 0
															mem64[stack + frame.ok] = t0
															break
														end
													end
												end
											end
										end
									end
								end
							end

							// Emit optional ARM64_RELOC_ADDEND immediately before the paired reloc
							if t4 ~= 0 then
								a2 = mem64[stack + frame.cur_add]
								if a2 ~= 0 then
									movi @t0, -0x800000
									movi @t1, 0x7fffff
									if a2 <s t0 then
										a0 = 0
										a1 = 0
										addr.near @a2, m_add_rng
										invoke sys.diag_err
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									if a2 >s t1 then
										a0 = 0
										a1 = 0
										addr.near @a2, m_add_rng
										invoke sys.diag_err
										t0 = 0
										mem64[stack + frame.ok] = t0
										break
									end
									addr_stack @a0, frame.rel_ptr
									a1 = mem64[stack + frame.cur_val]
									invoke elf64_obj.bb_push_u32
									a1 = mem64[stack + frame.cur_add]
									a1 &= 0xffffff
									movi @t0, (2 << 25) | (ARM64_RELOC_ADDEND << 28)
									a1 |= t0
									addr_stack @a0, frame.rel_ptr
									invoke elf64_obj.bb_push_u32
									t0 = mem64[sv2 + MS_NRELOC]
									t0 += 1
									mem64[sv2 + MS_NRELOC] = t0
								end
							end
							// Emit main 8-byte relocation_info
							addr_stack @a0, frame.rel_ptr
							a1 = mem64[stack + frame.cur_val]
							invoke elf64_obj.bb_push_u32
							addr_stack @a0, frame.rel_ptr
							a1 = mem64[stack + frame.cur_type]
							invoke elf64_obj.bb_push_u32
							t0 = mem64[sv2 + MS_NRELOC]
							t0 += 1
							mem64[sv2 + MS_NRELOC] = t0
						end
					end
				end
				sv1 += 1
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// ==== 5. Compute file layout and emit Mach-O 64 image into ST_OUT_BUF ====
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0

				sv0 = mem64[stack + frame.nsects]
				// sizeofcmds = (72 + nsects*80) + 24 + 24 + 80 = 200 + nsects*80
				t0 = sv0
				t1 = 80
				t0 *= t1
				t0 += 200
				mem64[stack + frame.sizeofcmds] = t0

				// Emit mach_header_64 (32 bytes)
				movi @a0, MH_MAGIC_64
				invoke sys.out_push_u32
				t0 = mem64[stack + frame.is_a64]
				if t0 ~= 0 then
					movi @a0, CPU_TYPE_ARM64
				else
					movi @a0, CPU_TYPE_X86_64
				end
				invoke sys.out_push_u32
				t0 = mem64[stack + frame.is_a64]
				if t0 ~= 0 then
					a0 = CPU_SUBTYPE_ARM64_ALL
				else
					a0 = CPU_SUBTYPE_X86_64_ALL
				end
				invoke sys.out_push_u32
				a0 = MH_OBJECT
				invoke sys.out_push_u32
				a0 = 4                     // ncmds
				invoke sys.out_push_u32
				a0 = mem64[stack + frame.sizeofcmds]
				invoke sys.out_push_u32
				a0 = 0                     // flags
				invoke sys.out_push_u32
				a0 = 0                     // reserved
				invoke sys.out_push_u32

				// Reserve space for all load commands (sizeofcmds bytes, zero-filled, patched after layout)
				a0 = 0
				a1 = mem64[stack + frame.sizeofcmds]
				invoke sys.out_fill

				// Align seg_fileoff to max alignment across non-zerofill sections so filesize <= vmsize always holds
				t4 = 1                     // max_align
				sv1 = 0
				while sv1 <u sv0 do
					t0 = MS_STRUCT_SIZE
					sv2 = sv1
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0
					t0 = mem64[sv2 + MS_FLAGS]
					if t0 ~= S_ZEROFILL then
						t1 = mem64[sv2 + MS_ALIGN_P2]
						t3 = 1
						while t1 >u 0 do
							t3 <<= 1
							t1 -= 1
						end
						if t3 >u t4 then
							t4 = t3
						end
					end
					sv1 += 1
				end
				a0 = t4
				invoke elf64_obj.out_align
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.seg_fileoff] = t0

				// Emit section payloads
				sv1 = 0
				while sv1 <u sv0 do
					t0 = MS_STRUCT_SIZE
					sv2 = sv1
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0
					t0 = mem64[sv2 + MS_FLAGS]
					if t0 == S_ZEROFILL then
						t1 = 0
						mem64[sv2 + MS_OFFSET] = t1
					else
						t1 = mem64[sv2 + MS_ALIGN_P2]
						a0 = 1
						while t1 >u 0 do
							a0 <<= 1
							t1 -= 1
						end
						invoke elf64_obj.out_align
						t1 = mem64[state + sapphire.ST_OUT_LEN]
						mem64[sv2 + MS_OFFSET] = t1
						a1 = mem64[sv2 + MS_SIZE]
						if a1 ~= 0 then
							a0 = mem64[sv2 + MS_REG_IDX]
							invoke core.reg_ptr
							a0 = mem64[r0 + sapphire.RG_DATA_BUF]
							a1 = mem64[sv2 + MS_SIZE]
							invoke sys.out_bytes
						end
					end
					sv1 += 1
				end

				t0 = mem64[state + sapphire.ST_OUT_LEN]
				t1 = mem64[stack + frame.seg_fileoff]
				t0 -= t1
				mem64[stack + frame.seg_filesize] = t0

				// Emit relocations (4-byte aligned)
				a0 = 4
				invoke elf64_obj.out_align
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.rel_base_off] = t0
				a1 = mem64[stack + frame.rel_len]
				if a1 ~= 0 then
					a0 = mem64[stack + frame.rel_ptr]
					invoke sys.out_bytes
				end
				// Fixup each section's MS_RELOFF to absolute file offset
				sv1 = 0
				while sv1 <u sv0 do
					t0 = MS_STRUCT_SIZE
					sv2 = sv1
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0
					t1 = mem64[sv2 + MS_NRELOC]
					if t1 ~= 0 then
						t0 = mem64[sv2 + MS_RELOFF]
						t1 = mem64[stack + frame.rel_base_off]
						t0 += t1
						mem64[sv2 + MS_RELOFF] = t0
					else
						t0 = 0
						mem64[sv2 + MS_RELOFF] = t0
					end
					sv1 += 1
				end

				// Emit symbol table (8-byte aligned)
				a0 = 8
				invoke elf64_obj.out_align
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.symoff] = t0
				a1 = mem64[stack + frame.nlist_len]
				if a1 ~= 0 then
					a0 = mem64[stack + frame.nlist_ptr]
					invoke sys.out_bytes
				end

				// Emit string table
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.stroff] = t0
				a1 = mem64[stack + frame.str_len]
				if a1 ~= 0 then
					a0 = mem64[stack + frame.str_ptr]
					invoke sys.out_bytes
				end

				// ==== 6. Patch load commands directly into ST_OUT_BUF starting at offset 32 ====
				sv3 = mem64[state + sapphire.ST_OUT_BUF]
				sv3 += 32

				// LC_SEGMENT_64 (72 + nsects*80)
				t0 = LC_SEGMENT_64
				mem32[sv3 + 0] = t0:32
				t0 = sv0
				t1 = 80
				t0 *= t1
				t0 += 72
				mem32[sv3 + 4] = t0:32
				// segname[16] already zero
				// vmaddr = 0 already zero
				t0 = mem64[stack + frame.cur_vm]
				mem64[sv3 + 32] = t0       // vmsize
				t0 = mem64[stack + frame.seg_fileoff]
				mem64[sv3 + 40] = t0       // fileoff
				t0 = mem64[stack + frame.seg_filesize]
				mem64[sv3 + 48] = t0       // filesize
				t0 = 7
				mem32[sv3 + 56] = t0:32    // maxprot
				mem32[sv3 + 60] = t0:32    // initprot
				mem32[sv3 + 64] = sv0:32   // nsects
				sv3 += 72

				// section_64[nsects] (80 bytes each)
				sv1 = 0
				while sv1 <u sv0 do
					t0 = MS_STRUCT_SIZE
					sv2 = sv1
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0
					// sectname[16] + segname[16]
					t0 = mem64[sv2 + 0]
					mem64[sv3 + 0] = t0
					t0 = mem64[sv2 + 8]
					mem64[sv3 + 8] = t0
					t0 = mem64[sv2 + 16]
					mem64[sv3 + 16] = t0
					t0 = mem64[sv2 + 24]
					mem64[sv3 + 24] = t0
					t0 = mem64[sv2 + MS_ADDR]
					mem64[sv3 + 32] = t0
					t0 = mem64[sv2 + MS_SIZE]
					mem64[sv3 + 40] = t0
					t0 = mem64[sv2 + MS_OFFSET]
					mem32[sv3 + 48] = t0:32
					t0 = mem64[sv2 + MS_ALIGN_P2]
					mem32[sv3 + 52] = t0:32
					t0 = mem64[sv2 + MS_RELOFF]
					mem32[sv3 + 56] = t0:32
					t0 = mem64[sv2 + MS_NRELOC]
					mem32[sv3 + 60] = t0:32
					t0 = mem64[sv2 + MS_FLAGS]
					mem32[sv3 + 64] = t0:32
					sv3 += 80
					sv1 += 1
				end

				// LC_BUILD_VERSION (24 bytes)
				t0 = LC_BUILD_VERSION
				mem32[sv3 + 0] = t0:32
				t0 = 24
				mem32[sv3 + 4] = t0:32
				t0 = PLATFORM_MACOS
				mem32[sv3 + 8] = t0:32
				movi @t0, MACOS_MINOS_11
				mem32[sv3 + 12] = t0:32
				// sdk=0, ntools=0 already zero
				sv3 += 24

				// LC_SYMTAB (24 bytes)
				t0 = LC_SYMTAB
				mem32[sv3 + 0] = t0:32
				t0 = 24
				mem32[sv3 + 4] = t0:32
				t0 = mem64[stack + frame.symoff]
				mem32[sv3 + 8] = t0:32
				t0 = mem64[stack + frame.nsyms]
				mem32[sv3 + 12] = t0:32
				t0 = mem64[stack + frame.stroff]
				mem32[sv3 + 16] = t0:32
				t0 = mem64[stack + frame.str_len]
				mem32[sv3 + 20] = t0:32
				sv3 += 24

				// LC_DYSYMTAB (80 bytes)
				t0 = LC_DYSYMTAB
				mem32[sv3 + 0] = t0:32
				t0 = 80
				mem32[sv3 + 4] = t0:32
				// ilocalsym = 0 already zero
				t0 = mem64[stack + frame.nlocals]
				mem32[sv3 + 12] = t0:32    // nlocalsym
				mem32[sv3 + 16] = t0:32    // iextdefsym = nlocals
				t1 = mem64[stack + frame.nextdefs]
				mem32[sv3 + 20] = t1:32    // nextdefsym
				t0 += t1
				mem32[sv3 + 24] = t0:32    // iundefsym = nlocals + nextdefs
				t1 = mem64[stack + frame.nundefs]
				mem32[sv3 + 28] = t1:32    // nundefsym
			end

			r0 = mem64[stack + frame.ok]
		end
		ret
	end

s_seg_text:  byte "__TEXT", 0
s_seg_data:  byte "__DATA", 0
s_sec_bss:   byte "__bss", 0
s_sec_const: byte "__const", 0
s_dunder:    byte "__", 0
s_under:     byte "_", 0
s_loc_pfx:   byte "l_loc_", 0
s_text:      byte "text", 0
s_rodata:    byte "rodata", 0
s_rdata:     byte "rdata", 0
s_const:     byte "const", 0
m_unpl_rel:  byte "relocation references unplaced symbol", 0
m_unsup_rel: byte "unsupported Mach-O relocation type", 0
m_add_rng:   byte "Mach-O ARM64 relocation addend out of signed 24-bit range", 0
