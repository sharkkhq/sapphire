// COFF/PE32+ Relocatable Object (.obj) Serializer (win64_x64, win64_a64, i386)

IMAGE_FILE_MACHINE_I386  = 0x014c
IMAGE_FILE_MACHINE_AMD64 = 0x8664
IMAGE_FILE_MACHINE_ARM64 = 0xaa64

IMAGE_SCN_LNK_NRELOC_OVFL = 0x01000000
CHAR_NOBITS               = 0xc0000080
CHAR_EXEC                 = 0x60000020
CHAR_WRITE                = 0xc0000040
CHAR_RODATA               = 0x40000040
CHAR_DRECTVE              = 0x00100a00
DRECTVE_NAME_LE           = 0x657674636572642e

IMAGE_SYM_UNDEFINED      = 0
IMAGE_SYM_ABSOLUTE       = 0xffff
IMAGE_SYM_TYPE_FUNC      = 0x20
IMAGE_SYM_CLASS_EXTERNAL = 2
IMAGE_SYM_CLASS_STATIC   = 3

// COFF I386 relocation types
IMAGE_REL_I386_DIR32 = 0x0006
IMAGE_REL_I386_REL32 = 0x0014

// COFF AMD64 relocation types
IMAGE_REL_AMD64_ADDR64 = 1
IMAGE_REL_AMD64_ADDR32 = 2
IMAGE_REL_AMD64_REL32  = 4

// COFF ARM64 relocation types
IMAGE_REL_ARM64_ADDR32         = 1
IMAGE_REL_ARM64_ADDR64         = 2
IMAGE_REL_ARM64_BRANCH26       = 3
IMAGE_REL_ARM64_PAGEBASE_REL21 = 4
IMAGE_REL_ARM64_REL21          = 5
IMAGE_REL_ARM64_PAGEOFFSET_12A = 6
IMAGE_REL_ARM64_PAGEOFFSET_12L = 7
IMAGE_REL_ARM64_BRANCH19       = 12
IMAGE_REL_ARM64_BRANCH14       = 13

// CoffSec layout (80 bytes)
CS_NAME        = 0
CS_SIZE        = 8
CS_RAW_OFF     = 16
CS_REL_OFF     = 24
CS_NRELOC      = 32
CS_CHAR        = 40
CS_REG_IDX     = 48
CS_IS_NOBITS   = 56
CS_ALIGN       = 64
CS_REL_BUF_O   = 72
CS_STRUCT_SIZE = 80

// CoffSymArgs layout (56 bytes)
CSA_NAME        = 0
CSA_VAL         = 8
CSA_SEC         = 16
CSA_TYPE        = 24
CSA_CLASS       = 32
CSA_MANGLE      = 40   // 0=raw, 1=C external (prefix _), 2=extern (__imp_ / stdcall aware)
CSA_STDCALL     = 48   // stdcall byte count + 1 for __imp_ externs (0=none)
CSA_STRUCT_SIZE = 56

contract format_dec_into
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end
contract emit_coff_sym
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end
contract drectve_push_export
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
contract write_object
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1152
	stack_net 0
end

align 4
// format_dec_into(dst, prefix_cstr, u64_val) — writes NUL-terminated "<prefix><decimal val>" into dst
format_dec_into:
	do
		let dst @ abi.arg0, pfx @ abi.arg1, val @ abi.arg2
		let q @ abi.arg3, rem @ abi.arg4, ten @ abi.arg5
		let ptr @ abi.t0, bv @ abi.t1
		frame locals(dbuf: u64[4]), align 16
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
			if pfx ~= 0 then
				bv:32 = mem8[pfx]
				while bv:32 ~= 0 do
					mem8[dst] = bv:32
					dst += 1
					pfx += 1
					bv:32 = mem8[pfx]
				end
			end
			repeat
				bv:32 = mem8[ptr]
				mem8[dst] = bv:32
				dst += 1
				ptr += 1
			until bv:32 == 0
		end
		ret
	end

align 4
// emit_coff_sym(sym_bb*, str_bb*, CoffSymArgs*) — appends 18-byte IMAGE_SYMBOL
emit_coff_sym:
	do
		let sbb_in @ abi.arg0, strbb_in @ abi.arg1, args_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sbb @ abi.s0, strbb @ abi.s1, args @ abi.s2, nm @ abi.s3, len @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sfx: u64[4], total: u64, has_us: u64, sfx_p: u64, sfx_len: u64, mangle: u64, stdcall: u64, is_imp: u64, str_start: u64), align 16
			sbb = sbb_in
			strbb = strbb_in
			args = args_in
			nm = mem64[args + CSA_NAME]
			t0 = mem64[args + CSA_MANGLE]
			mem64[stack + frame.mangle] = t0
			t0 = mem64[args + CSA_STDCALL]
			mem64[stack + frame.stdcall] = t0
			t0 = 0
			mem64[stack + frame.has_us] = t0
			mem64[stack + frame.sfx_len] = t0
			mem64[stack + frame.sfx_p] = t0
			mem64[stack + frame.is_imp] = t0
			mem64[stack + frame.str_start] = t0

			a0 = nm
			invoke sys.strlen
			len = r0

			// i386 name decoration: C external -> "_name";
			// extern __imp_* -> raw for cdecl, "__imp_name@N" for stdcall.
			t0 = mem64[stack + frame.mangle]
			if t0 ~= 0 then
				if t0 == 2 then
					if len >=u 6 then
						t1 = 1
						t0:32 = mem8[nm]
						if t0:32 ~= '_' then
							t1 = 0
						end
						t0:32 = mem8[nm + 1]
						if t0:32 ~= '_' then
							t1 = 0
						end
						t0:32 = mem8[nm + 2]
						if t0:32 ~= 'i' then
							t1 = 0
						end
						t0:32 = mem8[nm + 3]
						if t0:32 ~= 'm' then
							t1 = 0
						end
						t0:32 = mem8[nm + 4]
						if t0:32 ~= 'p' then
							t1 = 0
						end
						t0:32 = mem8[nm + 5]
						if t0:32 ~= '_' then
							t1 = 0
						end
						mem64[stack + frame.is_imp] = t1
					end
				end
				t0 = mem64[stack + frame.is_imp]
				if t0 ~= 0 then
					t0 = mem64[stack + frame.stdcall]
					if t0 ~= 0 then
						addr_stack @a0, frame.sfx
						addr.near @a1, s_at
						a2 = t0
						a2 -= 1
						invoke format_dec_into
						addr_stack @t0, frame.sfx
						mem64[stack + frame.sfx_p] = t0
						a0 = t0
						invoke sys.strlen
						mem64[stack + frame.sfx_len] = r0
					end
				else
					t0 = 1
					mem64[stack + frame.has_us] = t0
				end
			end

			t0 = len
			t1 = mem64[stack + frame.has_us]
			t0 += t1
			t1 = mem64[stack + frame.sfx_len]
			t0 += t1
			mem64[stack + frame.total] = t0

			a0 = sbb
			a1 = 18
			invoke elf64_obj.bb_ensure

			t0 = mem64[stack + frame.total]
			if t0 <=u 8 then
				t1 = mem64[stack + frame.has_us]
				if t1 ~= 0 then
					a0 = sbb
					a1 = '_'
					invoke elf64_obj.bb_push_u8
				end
				t0 = 0
				while t0 <u len do
					a0 = sbb
					a1:32 = mem8[nm + t0]
					invoke elf64_obj.bb_push_u8
					t0 += 1
				end
				t1 = mem64[stack + frame.sfx_len]
				if t1 ~= 0 then
					t0 = 0
					while t0 <u t1 do
						a2 = mem64[stack + frame.sfx_p]
						a0 = sbb
						a1:32 = mem8[a2 + t0]
						invoke elf64_obj.bb_push_u8
						t0 += 1
					end
				end
				t0 = mem64[stack + frame.total]
				while t0 <u 8 do
					a0 = sbb
					a1 = 0
					invoke elf64_obj.bb_push_u8
					t0 += 1
				end
			else
				t0 = mem64[stack + frame.total]
				a0 = strbb
				a1 = t0
				a1 += 1
				invoke elf64_obj.bb_ensure
				t0 = mem64[strbb + elf64_obj.BB_LEN]
				mem64[stack + frame.str_start] = t0
				t1 = mem64[stack + frame.has_us]
				if t1 ~= 0 then
					a0 = strbb
					a1 = '_'
					invoke elf64_obj.bb_push_u8
				end
				t0 = 0
				while t0 <u len do
					a0 = strbb
					a1:32 = mem8[nm + t0]
					invoke elf64_obj.bb_push_u8
					t0 += 1
				end
				t1 = mem64[stack + frame.sfx_len]
				if t1 ~= 0 then
					t0 = 0
					while t0 <u t1 do
						a2 = mem64[stack + frame.sfx_p]
						a0 = strbb
						a1:32 = mem8[a2 + t0]
						invoke elf64_obj.bb_push_u8
						t0 += 1
					end
				end
				a0 = strbb
				a1 = 0
				invoke elf64_obj.bb_push_u8
				a0 = sbb
				a1 = 0
				invoke elf64_obj.bb_push_u32
				a0 = sbb
				a1 = mem64[stack + frame.str_start]
				invoke elf64_obj.bb_push_u32
			end

			a0 = sbb
			a1 = mem64[args + CSA_VAL]
			invoke elf64_obj.bb_push_u32
			a0 = sbb
			a1 = mem64[args + CSA_SEC]
			invoke elf64_obj.bb_push_u16
			a0 = sbb
			a1 = mem64[args + CSA_TYPE]
			invoke elf64_obj.bb_push_u16
			a0 = sbb
			a1 = mem64[args + CSA_CLASS]
			invoke elf64_obj.bb_push_u8
			a0 = sbb
			a1 = 0                     // NumberOfAuxSymbols = 0
			invoke elf64_obj.bb_push_u8
		end
		ret
	end

align 4
// drectve_push_export(bb*, sym_name_cstr, is_data, underscore) — appends " /EXPORT:[_]<sym_name>[,DATA]" (no NUL)
drectve_push_export:
	do
		let bb_in @ abi.arg0, nm_in @ abi.arg1, data_in @ abi.arg2, us_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, t3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let bb @ abi.s0, nm @ abi.s1, len @ abi.s2, is_data @ abi.s3, us @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			bb = bb_in
			nm = nm_in
			is_data = data_in
			us = us_in
			a0 = nm
			invoke sys.strlen
			len = r0
			a0 = bb
			a1 = len
			a1 += 9
			if us ~= 0 then
				a1 += 1
			end
			if is_data ~= 0 then
				a1 += 5
			end
			invoke elf64_obj.bb_ensure
			t0 = mem64[bb + elf64_obj.BB_PTR]
			t1 = mem64[bb + elf64_obj.BB_LEN]
			t0 += t1
			addr.near @a0, s_export_pfx
			a1 = 0
			while a1 <u 9 do
				t3:32 = mem8[a0 + a1]
				mem8[t0 + a1] = t3:32
				a1 += 1
			end
			t0 += 9
			t1 += 9
			if us ~= 0 then
				a1 = '_'
				mem8[t0] = a1:32
				t0 += 1
				t1 += 1
			end
			a1 = 0
			while a1 <u len do
				t3:32 = mem8[nm + a1]
				mem8[t0 + a1] = t3:32
				a1 += 1
			end
			t0 += len
			t1 += len
			if is_data ~= 0 then
				addr.near @a0, s_export_data
				a1 = 0
				while a1 <u 5 do
					t3:32 = mem8[a0 + a1]
					mem8[t0 + a1] = t3:32
					a1 += 1
				end
				t1 += 5
			end
			mem64[bb + elf64_obj.BB_LEN] = t1
		end
		ret
	end

align 4
// ---- Main Serializer: write_object() -> ok(1/0) ----
write_object:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t3 @ abi.arg3, t4 @ abi.arg4, t5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(str_ptr: u64, str_len: u64, str_cap: u64, sym_ptr: u64, sym_len: u64, sym_cap: u64, secs_ptr: u64, secs_len: u64, secs_cap: u64, rel_ptr: u64, rel_len: u64, rel_cap: u64, drectve_ptr: u64, drectve_len: u64, drectve_cap: u64, reg_to_sec: u64, sym_ref: u64, sym_to_idx: u64, reg_len: u64, total_syms: u64, nsects: u64, nsyms: u64, symtab_off: u64, is_a64: u64, is_i386: u64, ok: u64, cur_sec: u64, cur_val: u64, cur_rel: u64, cur_si: u64, cur_add: u64, cur_rtype: u64, csa_rec: u64[7], tmp_name: u64[4]), align 16
			t0 = 1
			mem64[stack + frame.ok] = t0
			t0 = 0
			mem64[stack + frame.nsects] = t0
			mem64[stack + frame.nsyms] = t0
			t0 = mem64[state + sapphire.ST_ARCH]
			t1 = 0
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = 1
			end
			mem64[stack + frame.is_a64] = t1
			a0 = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			t0 = mem64[r0 + sapphire.AP_WORD]
			t1 = 0
			if t0 == 4 then
				t1 = 1
			end
			mem64[stack + frame.is_i386] = t1

			// Initialize growable buffers
			addr_stack @a0, frame.str_ptr
			movi @a1, 65536
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.sym_ptr
			movi @a1, 65536
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.secs_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			addr_stack @a0, frame.rel_ptr
			movi @a1, 4096
			invoke elf64_obj.bb_init
			t0 = 0
			mem64[stack + frame.drectve_ptr] = t0
			mem64[stack + frame.drectve_len] = t0
			mem64[stack + frame.drectve_cap] = t0
			t0 = mem64[state + sapphire.ST_DLLEXPORT]
			if t0 ~= 0 then
				addr_stack @a0, frame.drectve_ptr
				movi @a1, 1024
				invoke elf64_obj.bb_init
			end

			// COFF string table begins with 4-byte total size placeholder
			addr_stack @a0, frame.str_ptr
			a1 = 4
			invoke elf64_obj.bb_push_u32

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

			// ==== 2. Map emitted regions -> COFF sections ====
			sv2 = 0
			while sv2 <s sv0 do
				a0 = sv2
				invoke core.reg_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.RG_EMITTED]
				if t0 == 1 then
					addr_stack @a0, frame.secs_ptr
					a1 = CS_STRUCT_SIZE
					invoke elf64_obj.bb_ensure
					t0 = mem64[stack + frame.secs_ptr]
					t1 = mem64[stack + frame.secs_len]
					sv4 = t0
					sv4 += t1              // CoffSec*
					t1 += CS_STRUCT_SIZE
					mem64[stack + frame.secs_len] = t1

					t0 = mem64[stack + frame.nsects]
					t0 += 1
					mem64[stack + frame.nsects] = t0
					t1 = mem64[stack + frame.reg_to_sec]
					mem64[t1 + sv2 * 8] = t0
					mem64[sv4 + CS_REG_IDX] = sv2

					// bare = name + 1 if name[0] == '.' else name
					t3 = mem64[sv3 + sapphire.RG_NAME]
					t0:32 = mem8[t3]
					if t0:32 == '.' then
						t3 += 1
					end
					mem64[stack + frame.cur_rel] = t3

					// Section name: ".rdata" if bare == "rodata", else "." + bare
					t0 = 0
					mem64[sv4 + CS_NAME] = t0
					a0 = t3
					addr.near @a1, s_rodata
					invoke sys.streq
					if r0 ~= 0 then
						addr.near @t3, s_dot_rdata
						t0 = 0
						while t0 <u 6 do
							t1:32 = mem8[t3 + t0]
							mem8[sv4 + t0] = t1:32
							t0 += 1
						end
					else
						a0 = mem64[stack + frame.cur_rel]
						invoke sys.strlen
						if r0 <=u 7 then
							t0 = '.'
							mem8[sv4] = t0:32
							t3 = mem64[stack + frame.cur_rel]
							t4 = sv4
							t4 += 1
							t0 = 0
							while t0 <u r0 do
								t1:32 = mem8[t3 + t0]
								mem8[t4 + t0] = t1:32
								t0 += 1
							end
						else
							addr_stack @a0, frame.str_ptr
							addr.near @a1, s_dot
							a2 = mem64[stack + frame.cur_rel]
							invoke elf64_obj.strtab_add_dot
							a2 = r0
							addr_stack @a0, frame.tmp_name
							addr.near @a1, s_slash
							invoke format_dec_into
							addr_stack @t3, frame.tmp_name
							t0 = 0
							while t0 <u 8 do
								t1:32 = mem8[t3 + t0]
								if t1:32 == 0 then
									break
								end
								mem8[sv4 + t0] = t1:32
								t0 += 1
							end
						end
					end

					// Characteristics & alignment
					t4 = mem64[sv3 + sapphire.RG_ATTRS]
					t0 = 0
					mem64[sv4 + CS_IS_NOBITS] = t0
					t0 = t4
					t0 &= sapphire.REG_ATTR_NOBITS
					if t0 ~= 0 then
						movi @t5, CHAR_NOBITS
						t0 = 1
						mem64[sv4 + CS_IS_NOBITS] = t0
					else
						t1 = 0
						t0 = t4
						t0 &= sapphire.REG_ATTR_EXEC
						if t0 ~= 0 then
							t1 = 1
						else
							if t4 == 0 then
								a0 = mem64[stack + frame.cur_rel]
								addr.near @a1, s_text
								invoke sys.streq
								if r0 ~= 0 then
									t1 = 1
								end
							end
						end
						if t1 ~= 0 then
							movi @t5, CHAR_EXEC
						else
							t0 = t4
							t0 &= sapphire.REG_ATTR_WRITE
							if t0 ~= 0 then
								movi @t5, CHAR_WRITE
							else
								movi @t5, CHAR_RODATA
							end
						end
					end

					a0 = mem64[sv3 + sapphire.RG_ALIGN]
					if a0 == 0 then
						a0 = 1
					end
					t0 = mem64[stack + frame.is_a64]
					if t0 ~= 0 then
						movi @t1, CHAR_EXEC
						if t5 == t1 then
							if a0 <u 4 then
								a0 = 4
							end
						end
					end
					mem64[sv4 + CS_ALIGN] = a0
					invoke macho64_obj.align_log2
					if r0 >u 13 then
						r0 = 13
					end
					r0 += 1
					r0 <<= 20
					t5 |= r0
					mem64[sv4 + CS_CHAR] = t5

					t0 = mem64[sv3 + sapphire.RG_DATA_LEN]
					mem64[sv4 + CS_SIZE] = t0
					t0 = 0
					mem64[sv4 + CS_RAW_OFF] = t0
					mem64[sv4 + CS_REL_OFF] = t0
					mem64[sv4 + CS_NRELOC] = t0
					mem64[sv4 + CS_REL_BUF_O] = t0
				end
				sv2 += 1
			end

			// ==== 3. Build COFF Symbol Table ====
			// 3a. Local non-exported SYM_LABEL and reloc-referenced LOCAL/PRIVATE labels
			sv2 = 0
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.SM_OBJ_META]
				t0 &= 1
				if t0 == 0 then
					t0 = mem64[sv3 + sapphire.SM_KIND]
					t5 = 0                 // 0=skip, 1=SM_NAME, 2=.L<si>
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
								addr_stack @sv4, frame.csa_rec
								if t5 == 1 then
									t0 = mem64[sv3 + sapphire.SM_NAME]
									mem64[sv4 + CSA_NAME] = t0
								else
									addr_stack @a0, frame.tmp_name
									addr.near @a1, s_dot_l
									a2 = sv2
									invoke format_dec_into
									addr_stack @t0, frame.tmp_name
									mem64[sv4 + CSA_NAME] = t0
								end
								t0 = mem64[sv3 + sapphire.SM_ADDR]
								mem64[sv4 + CSA_VAL] = t0
								t3 = mem64[stack + frame.cur_sec]
								mem64[sv4 + CSA_SEC] = t3
								t0 = mem64[sv3 + sapphire.SM_OBJ_META]
								t0 >>= 4
								t0 &= 3
								t1 = 0
								if t0 == sapphire.SYM_TYPE_FUNC then
									t1 = IMAGE_SYM_TYPE_FUNC
								end
								mem64[sv4 + CSA_TYPE] = t1
								t0 = 0
								mem64[sv4 + CSA_MANGLE] = t0
								mem64[sv4 + CSA_STDCALL] = t0
								t0 = IMAGE_SYM_CLASS_STATIC
								mem64[sv4 + CSA_CLASS] = t0
								addr_stack @a0, frame.sym_ptr
								addr_stack @a1, frame.str_ptr
								a2 = sv4
								invoke emit_coff_sym
								t0 = mem64[stack + frame.nsyms]
								t1 = mem64[stack + frame.sym_to_idx]
								mem64[t1 + sv2 * 8] = t0
								t0 += 1
								mem64[stack + frame.nsyms] = t0
							end
						end
					end
				end
				sv2 += 1
			end

			// 3b. Exported defined symbols (SYM_CONST, SYM_LABEL, SYM_ALIAS)
			sv2 = 0
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.SM_OBJ_META]
				t0 &= 1
				if t0 ~= 0 then
					t5 = 0
					t0 = mem64[sv3 + sapphire.SM_KIND]
					if t0 == sapphire.SYM_CONST then
						t4 = IMAGE_SYM_ABSOLUTE
						mem64[stack + frame.cur_sec] = t4
						t4 = mem64[sv3 + sapphire.SM_CACHE_LO]
						mem64[stack + frame.cur_val] = t4
						t5 = 1
					else
						if t0 == 0 then
							t4 = mem64[sv3 + sapphire.SM_REG_IDX]
							if t4 >=s 0 then
								t3 = mem64[stack + frame.reg_to_sec]
								t3 = mem64[t3 + t4 * 8]
								if t3 >u 0 then
									mem64[stack + frame.cur_sec] = t3
									t4 = mem64[sv3 + sapphire.SM_ADDR]
									mem64[stack + frame.cur_val] = t4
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
										t4 = IMAGE_SYM_ABSOLUTE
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
													t4 = mem64[t3 + sapphire.SM_ADDR]
													mem64[stack + frame.cur_val] = t4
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
						addr_stack @sv4, frame.csa_rec
						t0 = mem64[sv3 + sapphire.SM_NAME]
						mem64[sv4 + CSA_NAME] = t0
						t0 = mem64[stack + frame.cur_val]
						mem64[sv4 + CSA_VAL] = t0
						t0 = mem64[stack + frame.cur_sec]
						mem64[sv4 + CSA_SEC] = t0
						t0 = mem64[sv3 + sapphire.SM_OBJ_META]
						t0 >>= 4
						t0 &= 3
						t1 = 0
						if t0 == sapphire.SYM_TYPE_FUNC then
							t1 = IMAGE_SYM_TYPE_FUNC
						end
						mem64[sv4 + CSA_TYPE] = t1
						t0 = mem64[stack + frame.is_i386]
						mem64[sv4 + CSA_MANGLE] = t0
						t0 = 0
						mem64[sv4 + CSA_STDCALL] = t0
						t0 = IMAGE_SYM_CLASS_EXTERNAL
						mem64[sv4 + CSA_CLASS] = t0
						addr_stack @a0, frame.sym_ptr
						addr_stack @a1, frame.str_ptr
						a2 = sv4
						invoke emit_coff_sym
						t0 = mem64[stack + frame.nsyms]
						t1 = mem64[stack + frame.sym_to_idx]
						mem64[t1 + sv2 * 8] = t0
						t0 += 1
						mem64[stack + frame.nsyms] = t0
						t0 = mem64[state + sapphire.ST_DLLEXPORT]
						if t0 ~= 0 then
							t0 = mem64[stack + frame.cur_sec]
							movi @t1, IMAGE_SYM_ABSOLUTE
							if t0 ~= t1 then
								t0 = mem64[sv3 + sapphire.SM_OBJ_META]
								t1 = t0
								t0 &= 8
								if t0 == 0 then
									t1 >>= 4
									t1 &= 3
									a2 = 0
									if t1 == sapphire.SYM_TYPE_OBJECT then
										a2 = 1
									elseif t1 == 0 then
										// Untyped export (or alias): infer DATA if target section is non-executable
										t0 = mem64[stack + frame.cur_sec]
										t0 -= 1
										t1 = CS_STRUCT_SIZE
										t0 *= t1
										t1 = mem64[stack + frame.secs_ptr]
										t0 += t1
										t0 = mem64[t0 + CS_CHAR]
										movi @t1, 0x20000000
										t0 &= t1
										if t0 == 0 then
											a2 = 1
										end
									end
									addr_stack @a0, frame.drectve_ptr
									a1 = mem64[sv3 + sapphire.SM_NAME]
									a3 = mem64[stack + frame.is_i386]
									invoke drectve_push_export
								end
							end
						end
					end
				end
				sv2 += 1
			end

			// 3c. External undefined symbols (SYM_EXTERN), deduplicated by name across modules
			sv2 = 0
			while sv2 <s sv1 do
				a0 = sv2
				invoke core.sym_ptr
				sv3 = r0
				t0 = mem64[sv3 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_EXTERN then
					// Reuse earlier COFF symbol index if another module already declared the same extern name
					sv4 = 0
					t0 = -1
					mem64[stack + frame.cur_si] = t0
					while sv4 <s sv2 do
						a0 = sv4
						invoke core.sym_ptr
						t0 = mem64[r0 + sapphire.SM_KIND]
						if t0 == sapphire.SYM_EXTERN then
							a0 = mem64[r0 + sapphire.SM_NAME]
							a1 = mem64[sv3 + sapphire.SM_NAME]
							invoke sys.streq
							if r0 ~= 0 then
								t0 = 1
								mem64[stack + frame.cur_val] = t0
								t0 = mem64[stack + frame.is_i386]
								if t0 ~= 0 then
									a0 = sv4
									invoke core.sym_ptr
									t0 = mem64[r0 + sapphire.SM_STDCALL]
									t1 = mem64[sv3 + sapphire.SM_STDCALL]
									if t0 ~= t1 then
										t0 = 0
										mem64[stack + frame.cur_val] = t0
									end
								end
								t0 = mem64[stack + frame.cur_val]
								if t0 ~= 0 then
									t1 = mem64[stack + frame.sym_to_idx]
									t0 = mem64[t1 + sv4 * 8]
									mem64[stack + frame.cur_si] = t0
									break
								end
							end
						end
						sv4 += 1
					end
					t0 = mem64[stack + frame.cur_si]
					if t0 >=s 0 then
						t1 = mem64[stack + frame.sym_to_idx]
						mem64[t1 + sv2 * 8] = t0
					else
						addr_stack @sv4, frame.csa_rec
						t0 = mem64[sv3 + sapphire.SM_NAME]
						mem64[sv4 + CSA_NAME] = t0
						t0 = 0
						mem64[sv4 + CSA_VAL] = t0
						t0 = IMAGE_SYM_UNDEFINED
						mem64[sv4 + CSA_SEC] = t0
						t0 = mem64[sv3 + sapphire.SM_OBJ_META]
						t0 >>= 4
						t0 &= 3
						t1 = 0
						if t0 == sapphire.SYM_TYPE_FUNC then
							t1 = IMAGE_SYM_TYPE_FUNC
						end
						mem64[sv4 + CSA_TYPE] = t1
						t0 = mem64[stack + frame.is_i386]
						if t0 ~= 0 then
							t0 = 2
						end
						mem64[sv4 + CSA_MANGLE] = t0
						t0 = 0
						t1 = mem64[stack + frame.is_i386]
						if t1 ~= 0 then
							t0 = mem64[sv3 + sapphire.SM_STDCALL]
						end
						mem64[sv4 + CSA_STDCALL] = t0
						t0 = IMAGE_SYM_CLASS_EXTERNAL
						mem64[sv4 + CSA_CLASS] = t0
						addr_stack @a0, frame.sym_ptr
						addr_stack @a1, frame.str_ptr
						a2 = sv4
						invoke emit_coff_sym
						t0 = mem64[stack + frame.nsyms]
						t1 = mem64[stack + frame.sym_to_idx]
						mem64[t1 + sv2 * 8] = t0
						t0 += 1
						mem64[stack + frame.nsyms] = t0
					end
				end
				sv2 += 1
			end

			// COFF i386: emit @feat.00 absolute SafeSEH marker (value 1) so
			// lld-link's default /safeseh accepts objects without handlers.
			t0 = mem64[stack + frame.is_i386]
			if t0 ~= 0 then
				addr_stack @sv4, frame.csa_rec
				addr.near @t0, s_feat00
				mem64[sv4 + CSA_NAME] = t0
				t0 = 1
				mem64[sv4 + CSA_VAL] = t0
				movi @t0, IMAGE_SYM_ABSOLUTE
				mem64[sv4 + CSA_SEC] = t0
				t0 = 0
				mem64[sv4 + CSA_TYPE] = t0
				mem64[sv4 + CSA_MANGLE] = t0
				mem64[sv4 + CSA_STDCALL] = t0
				t0 = IMAGE_SYM_CLASS_STATIC
				mem64[sv4 + CSA_CLASS] = t0
				addr_stack @a0, frame.sym_ptr
				addr_stack @a1, frame.str_ptr
				a2 = sv4
				invoke emit_coff_sym
				t0 = mem64[stack + frame.nsyms]
				t0 += 1
				mem64[stack + frame.nsyms] = t0
			end

			// Patch COFF string table 4-byte total length at offset 0
			t0 = mem64[stack + frame.str_ptr]
			t1 = mem64[stack + frame.str_len]
			mem32[t0] = t1:32

			// Append .drectve section if --dllexport produced /EXPORT directives
			t0 = mem64[stack + frame.drectve_len]
			if t0 ~= 0 then
				addr_stack @a0, frame.secs_ptr
				a1 = CS_STRUCT_SIZE
				invoke elf64_obj.bb_ensure
				t0 = mem64[stack + frame.secs_ptr]
				t1 = mem64[stack + frame.secs_len]
				sv4 = t0
				sv4 += t1                  // CoffSec*
				t1 += CS_STRUCT_SIZE
				mem64[stack + frame.secs_len] = t1

				t0 = mem64[stack + frame.nsects]
				t0 += 1
				mem64[stack + frame.nsects] = t0

				movi @t0, DRECTVE_NAME_LE
				mem64[sv4 + CS_NAME] = t0
				t0 = mem64[stack + frame.drectve_len]
				mem64[sv4 + CS_SIZE] = t0
				t0 = 0
				mem64[sv4 + CS_RAW_OFF] = t0
				mem64[sv4 + CS_REL_OFF] = t0
				mem64[sv4 + CS_NRELOC] = t0
				mem64[sv4 + CS_IS_NOBITS] = t0
				mem64[sv4 + CS_REL_BUF_O] = t0
				t0 = 1
				mem64[sv4 + CS_ALIGN] = t0
				movi @t0, CHAR_DRECTVE
				mem64[sv4 + CS_CHAR] = t0
				t0 = -1
				mem64[sv4 + CS_REG_IDX] = t0
			end

			// ==== 4. Convert relocations & patch section payloads in-place ====
			sv0 = mem64[stack + frame.nsects]
			sv1 = 0
			while sv1 <u sv0 do
				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					break
				end
				t0 = CS_STRUCT_SIZE
				sv2 = sv1
				sv2 *= t0
				t0 = mem64[stack + frame.secs_ptr]
				sv2 += t0                  // CoffSec*
				a0 = mem64[sv2 + CS_REG_IDX]
				if a0 <s 0 then
					sv1 += 1
					continue
				end
				invoke core.reg_ptr
				sv3 = r0                   // RegRec*
				t0 = mem64[sv3 + sapphire.RG_RELOC_LEN]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.rel_len]
					mem64[sv2 + CS_REL_BUF_O] = t1
					mem64[sv2 + CS_NRELOC] = t0
					// Handle >= 65535 relocations via IMAGE_SCN_LNK_NRELOC_OVFL
					movi @t1, 65535
					if t0 >=u t1 then
						t1 = mem64[sv2 + CS_CHAR]
						movi @t3, IMAGE_SCN_LNK_NRELOC_OVFL
						t1 |= t3
						mem64[sv2 + CS_CHAR] = t1
						addr_stack @a0, frame.rel_ptr
						a1 = t0
						a1 += 1
						invoke elf64_obj.bb_push_u32
						addr_stack @a0, frame.rel_ptr
						a1 = 0
						invoke elf64_obj.bb_push_u32
						addr_stack @a0, frame.rel_ptr
						a1 = 0
						invoke elf64_obj.bb_push_u16
					end

					sv4 = 0
					t0 = mem64[sv3 + sapphire.RG_RELOC_LEN]
					while sv4 <s t0 do
						t0 = mem64[stack + frame.ok]
						if t0 == 0 then
							break
						end
						t0 = mem64[sv3 + sapphire.RG_RELOCS]
						t1 = sapphire.OR_SIZE
						t3 = sv4
						t3 *= t1
						t3 += t0
						mem64[stack + frame.cur_rel] = t3

						// Resolve target symbol -> COFF sym index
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
						t4 = mem64[t1 + t0 * 8]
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
						mem64[stack + frame.cur_si] = t4

						t3 = mem64[stack + frame.cur_rel]
						t0 = mem64[t3 + sapphire.OR_OFFSET]
						mem64[stack + frame.cur_val] = t0
						t0 = mem64[t3 + sapphire.OR_ADDEND]
						mem64[stack + frame.cur_add] = t0
						t1 = mem64[t3 + sapphire.OR_TYPE]

						t3 = mem64[sv3 + sapphire.RG_DATA_BUF]
						t5 = mem64[stack + frame.cur_val] // off
						a2 = mem64[stack + frame.cur_add] // addend
						// Every supported COFF fixup writes a dword except ADDR64.
						// Validate by subtraction so off + width cannot wrap.
						a0 = mem64[sv3 + sapphire.RG_DATA_LEN]
						if t3 == 0 then
							goto .bad_field
						end
						if t5 >u a0 then
							goto .bad_field
						end
						a0 -= t5
						a1 = 4
						t0 = mem64[stack + frame.is_i386]
						if t0 == 0 then
							t0 = mem64[stack + frame.is_a64]
							if t0 ~= 0 then
								if t1 == elf64_obj.R_AARCH64_ABS64 then
									a1 = 8
								end
							elseif t1 == elf64_obj.R_X86_64_64 then
								a1 = 8
							end
						end
						if a0 <u a1 then
							.bad_field:
							a0 = 0
							a1 = 0
							addr.near @a2, m_rel_bounds
							invoke sys.diag_err
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end

						t0 = mem64[stack + frame.is_i386]
						if t0 ~= 0 then
							// ---- COFF I386 relocations ----
							if t1 == elf64_obj.R_386_32 then
								mem32[t3 + t5] = a2:32
								t0 = IMAGE_REL_I386_DIR32
								mem64[stack + frame.cur_rtype] = t0
							elseif t1 == elf64_obj.R_386_PC32 then
								a2 += 4
								mem32[t3 + t5] = a2:32
								t0 = IMAGE_REL_I386_REL32
								mem64[stack + frame.cur_rtype] = t0
							elseif t1 == elf64_obj.R_386_PLT32 then
								a2 += 4
								mem32[t3 + t5] = a2:32
								t0 = IMAGE_REL_I386_REL32
								mem64[stack + frame.cur_rtype] = t0
							else
								a0 = 0
								a1 = 0
								addr.near @a2, m_unsup_rel
								invoke sys.diag_err
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
						else
							t0 = mem64[stack + frame.is_a64]
							if t0 == 0 then
								// ---- COFF AMD64 relocations ----
								if t1 == elf64_obj.R_X86_64_64 then
									mem64[t3 + t5] = a2
									t0 = IMAGE_REL_AMD64_ADDR64
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_X86_64_32 then
									mem32[t3 + t5] = a2:32
									t0 = IMAGE_REL_AMD64_ADDR32
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_X86_64_32S then
									mem32[t3 + t5] = a2:32
									t0 = IMAGE_REL_AMD64_ADDR32
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_X86_64_PLT32 then
									a2 += 4
									mem32[t3 + t5] = a2:32
									t0 = IMAGE_REL_AMD64_REL32
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_X86_64_PC32 then
									a2 += 4
									mem32[t3 + t5] = a2:32
									t0 = IMAGE_REL_AMD64_REL32
									mem64[stack + frame.cur_rtype] = t0
								else
									a0 = 0
									a1 = 0
									addr.near @a2, m_unsup_rel
									invoke sys.diag_err
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
							else
								// ---- COFF ARM64 relocations ----
								if t1 == elf64_obj.R_AARCH64_ABS64 then
									mem64[t3 + t5] = a2
									t0 = IMAGE_REL_ARM64_ADDR64
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_ABS32 then
									mem32[t3 + t5] = a2:32
									t0 = IMAGE_REL_ARM64_ADDR32
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_JUMP26 then
									t0:32 = mem32[t3 + t5]
									a2 >>= 2
									a2 &= 0x3ffffff
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_BRANCH26
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_CALL26 then
									t0:32 = mem32[t3 + t5]
									a2 >>= 2
									a2 &= 0x3ffffff
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_BRANCH26
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_ADR_PREL_PG_HI21 then
									// Unshifted byte addend in ADRP immlo[30:29] | immhi[23:5]
									t0:32 = mem32[t3 + t5]
									t4 = a2
									t4 &= 3
									t4 <<= 29
									t0:32 |= t4:32
									a2 >>= 2
									a2 &= 0x7ffff
									a2 <<= 5
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEBASE_REL21
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_ADR_PREL_LO21 then
									t0:32 = mem32[t3 + t5]
									t4 = a2
									t4 &= 3
									t4 <<= 29
									t0:32 |= t4:32
									a2 >>= 2
									a2 &= 0x7ffff
									a2 <<= 5
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_REL21
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_ADD_ABS_LO12_NC then
									t0:32 = mem32[t3 + t5]
									a2 &= 0xfff
									a2 <<= 10
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEOFFSET_12A
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC then
									t0:32 = mem32[t3 + t5]
									a2 &= 0xfff
									a2 <<= 10
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEOFFSET_12L
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC then
									t0:32 = mem32[t3 + t5]
									a2 &= 0xfff
									a2 >>= 1
									a2 <<= 10
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEOFFSET_12L
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC then
									t0:32 = mem32[t3 + t5]
									a2 &= 0xfff
									a2 >>= 2
									a2 <<= 10
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEOFFSET_12L
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC then
									t0:32 = mem32[t3 + t5]
									a2 &= 0xfff
									a2 >>= 3
									a2 <<= 10
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEOFFSET_12L
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_LDST128_ABS_LO12_NC then
									t0:32 = mem32[t3 + t5]
									a2 &= 0xfff
									a2 >>= 4
									a2 <<= 10
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_PAGEOFFSET_12L
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_CONDBR19 then
									t0:32 = mem32[t3 + t5]
									a2 >>= 2
									a2 &= 0x7ffff
									a2 <<= 5
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_BRANCH19
									mem64[stack + frame.cur_rtype] = t0
								elseif t1 == elf64_obj.R_AARCH64_TSTBR14 then
									t0:32 = mem32[t3 + t5]
									a2 >>= 2
									a2 &= 0x3fff
									a2 <<= 5
									t0:32 |= a2:32
									mem32[t3 + t5] = t0:32
									t0 = IMAGE_REL_ARM64_BRANCH14
									mem64[stack + frame.cur_rtype] = t0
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

						// Emit 10-byte IMAGE_RELOCATION
						addr_stack @a0, frame.rel_ptr
						a1 = mem64[stack + frame.cur_val]
						invoke elf64_obj.bb_push_u32
						addr_stack @a0, frame.rel_ptr
						a1 = mem64[stack + frame.cur_si]
						invoke elf64_obj.bb_push_u32
						addr_stack @a0, frame.rel_ptr
						a1 = mem64[stack + frame.cur_rtype]
						invoke elf64_obj.bb_push_u16

						sv4 += 1
						t0 = mem64[sv3 + sapphire.RG_RELOC_LEN]
					end
				end
				sv1 += 1
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// ==== 5. Emit COFF/PE32+ .obj into ST_OUT_BUF ====
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				sv0 = mem64[stack + frame.nsects]

				// IMAGE_FILE_HEADER (20 bytes)
				t0 = mem64[stack + frame.is_i386]
				if t0 ~= 0 then
					a0 = IMAGE_FILE_MACHINE_I386
				else
					t0 = mem64[stack + frame.is_a64]
					if t0 ~= 0 then
						a0 = IMAGE_FILE_MACHINE_ARM64
					else
						a0 = IMAGE_FILE_MACHINE_AMD64
					end
				end
				invoke sys.out_push_u16
				a0 = sv0                   // NumberOfSections
				invoke sys.out_push_u16
				a0 = 0                     // TimeDateStamp
				invoke sys.out_push_u32
				a0 = 0                     // PointerToSymbolTable (patched below)
				invoke sys.out_push_u32
				a0 = mem64[stack + frame.nsyms] // NumberOfSymbols
				invoke sys.out_push_u32
				a0 = 0                     // SizeOfOptionalHeader
				invoke sys.out_push_u16
				a0 = 0                     // Characteristics
				invoke sys.out_push_u16

				// Reserve IMAGE_SECTION_HEADER[nsects] (40 bytes each, patched below)
				a0 = 0
				a1 = sv0
				t0 = 40
				a1 *= t0
				invoke sys.out_fill

				// Emit each section's raw data and relocation table
				sv1 = 0
				while sv1 <u sv0 do
					t0 = CS_STRUCT_SIZE
					sv2 = sv1
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0
					t0 = mem64[sv2 + CS_IS_NOBITS]
					if t0 == 0 then
						a1 = mem64[sv2 + CS_SIZE]
						if a1 ~= 0 then
							a0 = 4
							invoke elf64_obj.out_align
							t1 = mem64[state + sapphire.ST_OUT_LEN]
							mem64[sv2 + CS_RAW_OFF] = t1
							a0 = mem64[sv2 + CS_REG_IDX]
							if a0 <s 0 then
								a0 = mem64[stack + frame.drectve_ptr]
							else
								invoke core.reg_ptr
								a0 = mem64[r0 + sapphire.RG_DATA_BUF]
							end
							a1 = mem64[sv2 + CS_SIZE]
							invoke sys.out_bytes
						end
					end
					t0 = mem64[sv2 + CS_NRELOC]
					if t0 ~= 0 then
						t1 = mem64[state + sapphire.ST_OUT_LEN]
						mem64[sv2 + CS_REL_OFF] = t1
						a1 = t0
						movi @t1, 65535
						if t0 >=u t1 then
							a1 += 1        // include overflow header entry
						end
						t1 = 10
						a1 *= t1
						a0 = mem64[stack + frame.rel_ptr]
						t1 = mem64[sv2 + CS_REL_BUF_O]
						a0 += t1
						invoke sys.out_bytes
					end
					sv1 += 1
				end

				// Emit Symbol Table + String Table
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.symtab_off] = t0
				a1 = mem64[stack + frame.sym_len]
				if a1 ~= 0 then
					a0 = mem64[stack + frame.sym_ptr]
					invoke sys.out_bytes
				end
				a0 = mem64[stack + frame.str_ptr]
				a1 = mem64[stack + frame.str_len]
				invoke sys.out_bytes

				// Patch PointerToSymbolTable in IMAGE_FILE_HEADER (offset 8)
				sv3 = mem64[state + sapphire.ST_OUT_BUF]
				t0 = mem64[stack + frame.symtab_off]
				mem32[sv3 + 8] = t0:32

				// Patch IMAGE_SECTION_HEADER[nsects] starting at offset 20
				sv3 += 20
				sv1 = 0
				while sv1 <u sv0 do
					t0 = CS_STRUCT_SIZE
					sv2 = sv1
					sv2 *= t0
					t0 = mem64[stack + frame.secs_ptr]
					sv2 += t0
					t0 = mem64[sv2 + CS_NAME]
					mem64[sv3 + 0] = t0
					// VirtualSize=0, VirtualAddress=0 already zero
					t0 = mem64[sv2 + CS_SIZE]
					mem32[sv3 + 16] = t0:32
					t0 = mem64[sv2 + CS_RAW_OFF]
					mem32[sv3 + 20] = t0:32
					t0 = mem64[sv2 + CS_REL_OFF]
					mem32[sv3 + 24] = t0:32
					t0 = mem64[sv2 + CS_NRELOC]
					movi @t1, 65535
					if t0 >=u t1 then
						t0 = 0xffff
					end
					mem16[sv3 + 32] = t0:32
					t0 = mem64[sv2 + CS_CHAR]
					mem32[sv3 + 36] = t0:32
					sv3 += 40
					sv1 += 1
				end
			end

			r0 = mem64[stack + frame.ok]
		end
		ret
	end

s_dot:       byte ".", 0
s_dot_l:     byte ".L", 0
s_dot_rdata: byte ".rdata", 0
s_slash:     byte "/", 0
s_rodata:    byte "rodata", 0
s_text:       byte "text", 0
s_export_pfx:  byte " /EXPORT:", 0
s_export_data: byte ",DATA", 0
s_at:          byte "@", 0
s_feat00:      byte "@feat.00", 0
m_unpl_rel:  byte "relocation references unplaced symbol", 0
m_unsup_rel: byte "unsupported COFF relocation type", 0
m_rel_bounds: byte "COFF relocation falls outside section data", 0
