// src/exe_emit.asm — First-class EXE1 Executable Backend (--emit exe) & EXE1 Disassembler
// Normative specification: docs/exe-v1-format.md
// Preserves whole-program --contracts, --no-simd, --prune, --map, and --defogger compatibility.

// ---- EXE1 Wire Constants (mirrors std/abi/exe.asm) ----
EXE_MAGIC         = 0x31455845
EXE_ABI_V1        = 0x00010000
EXE_PAGE_SHIFT    = 12
EXE_PAGE_SIZE     = 4096
EXE_MAX_SEGS      = 8
EXE_MAX_EXTS      = 8
EXE_HDR_SIZE      = 64
EXE_SEG_SIZE      = 32
EXE_EXT_SIZE      = 16
EXE_DBG_HDR_SIZE  = 40

EXE_ARCH_X64      = 1
EXE_ARCH_ARM64    = 2
EXE_KIND_KERNEL   = 1
EXE_KIND_USER     = 2
EXE_KIND_LIB      = 3
EXE_F_FIXED       = 1
EXE_F_PIC         = 2

EXE_SEG_RX        = 1
EXE_SEG_RO        = 2
EXE_SEG_RO_REL    = 3
EXE_SEG_RW        = 4

// Raw u32 LE ascending extension tag order: ISA0 < DBG0 < REL0 < SYM0 < DEP0
EXE_TAG_ISA0      = 0x30415349
EXE_TAG_DBG0      = 0x30474244
EXE_TAG_REL0      = 0x304C4552
EXE_TAG_SYM0      = exe.EXE_EXT_SYM0
EXE_TAG_DEP0      = exe.EXE_EXT_DEP0

EXE_REL0_MAX      = 65536

// Internal SYM0 builder structs (arena-allocated during finalize_image)
struct Sym0BuildExp
	name:          u64
	name_len:      u64
	seg_kind:      u64
	vaddr_rva:     u64
	contract_hash: u64
end
assert Sym0BuildExp.SIZE == 40

struct Sym0BuildImp
	lib_id:        u64
	lib_len:       u64
	name:          u64
	name_len:      u64
	req_ver:       u64
	slot_rva:      u64
	contract_hash: u64
end
assert Sym0BuildImp.SIZE == 56

// Internal DEP0 builder structs (arena-allocated during finalize_image)
struct Dep0BuildInput
	path:     u64               // +0   canonical logical path C-string
	path_len: u64               // +8   byte length of path
	data:     u64               // +16  raw source bytes pointer (or 0 if from @hydro-input)
	data_len: u64               // +24  raw source byte length
	kind:     u64               // +32  DEP0_KIND_* (1..5)
	flags:    u64               // +40  DEP0_IN_F_*
	ver:      u64               // +48  packed wire SemVer (major | minor<<16 | patch<<32)
	blake3:   u8[32]            // +56  BLAKE3-256 digest
end
assert Dep0BuildInput.SIZE == 88

struct Dep0BuildDef
	name:     u64               // +0   C-string
	name_len: u64               // +8
	val:      i64               // +16
end
assert Dep0BuildDef.SIZE == 24

struct Dep0BuildState
	items:        u64           // +0   Dep0BuildInput*
	count:        u64           // +8
	cap:          u64           // +16
	has_hydro:    u64           // +24
	hydro_ver:    u64           // +32  packed wire SemVer u64
	hydro_commit: u8[16]        // +40
	hydro_blake3: u8[32]        // +56
	std_abs:      u64           // +88
	root_abs:     u64           // +96
	proj_abs:     u64           // +104
	root_fs:      u64           // +112
end
assert Dep0BuildState.SIZE == 120

// Internal per-build EXE context (stored in arena, pointed to by ST_EXE_CTX)
GC_SEG_CNT        = 0               // u64: 1..4 active segments
GC_SEG_KIND       = 8               // u64[4]: SEG_* for each active segment
GC_SEG_S0         = 40              // u64[4]: start stmt index in ST_STMTS
GC_SEG_S1         = 72              // u64[4]: end stmt index (exclusive) in ST_STMTS
GC_RW_BSS_STMT    = 104             // i64: stmt index where NOBITS begins inside SEG_RW (-1 if none)
GC_ISA_REQS       = 112             // u64: union of RG_REQS across surviving emitted regions
GC_REL0_BUF       = 120             // u64*: array of u64 PIC fixup slot RVAs
GC_REL0_LEN       = 128             // u64: count of recorded REL0 fixups
GC_REL0_CAP       = 136             // u64: capacity of REL0 buffer
GC_IS_PIC         = 144             // u64: 1 if EXE_F_PIC, 0 if EXE_F_FIXED
GC_CTX_SIZE       = 160

// ---- Contracts ----
contract exe_crc32c_buf
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract exe_classify_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract prepare_stmts
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract record_pic_reloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract finalize_image
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_parse_hex32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _dep0_parse_semver
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_to_abs
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_strip_dir_prefix
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _dep0_canon_logical
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_add_input
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_scan_hydro_prov
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_read_stdlib_merkle
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_sort_inputs
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dep0_sort_defs
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract build_dep0_payload
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _sym0_find_contract
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _sym0_contract_hash
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _sym0_resolve_lib_id
	inputs    state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract build_sym0_payload
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract disassemble
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

align 4
// exe_crc32c_buf(a0=ptr, a1=len) -> r0=u32 reflected Castagnoli CRC32C (0x82F63B78)
exe_crc32c_buf:
	do
		let ptr_in @ abi.arg0, n @ abi.arg1, idx @ abi.arg2, bit @ abi.arg3, ptr @ abi.arg4
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		ptr = ptr_in
		movi @res:32, 0xffffffff
		idx = 0
		while idx <u n do
			t0:32 = mem8[ptr + idx]
			res:32 ~= t0:32
			bit = 0
			while bit <u 8 do
				t0:32 = res:32
				t0:32 &= 1
				res:32 >>= 1
				if t0:32 ~= 0 then
					movi @t1:32, 0x82f63b78
					res:32 ~= t1:32
				end
				bit += 1
			end
			idx += 1
		end
		movi @t0:32, 0xffffffff
		res:32 ~= t0:32
		ret
	end

align 4
// exe_classify_reg(a0=RegRec*) -> r0 = EXE_SEG_* (1..4), or 0 on W^X / unclassified error
exe_classify_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let reg @ abi.s0, attrs @ abi.s1, nm @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			reg = a0
			attrs = mem64[reg + sapphire.RG_ATTRS]
			nm = mem64[reg + sapphire.RG_NAME]

			// Strict W^X: reject WRITE | EXEC, EXEC | NOBITS, EXEC | RELRO
			t0 = attrs
			t0 &= sapphire.REG_ATTR_EXEC
			if t0 ~= 0 then
				movi @a0, sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_NOBITS | sapphire.REG_ATTR_RELRO
				t1 = attrs
				t1 &= a0
				if t1 ~= 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_exe_wx
					invoke sys.diag_err
					r0 = 0
					goto .gcr_ret
				end
				r0 = EXE_SEG_RX
				goto .gcr_ret
			end

			t0 = attrs
			t0 &= sapphire.REG_ATTR_RELRO
			if t0 ~= 0 then
				movi @a0, sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_NOBITS
				t1 = attrs
				t1 &= a0
				if t1 ~= 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_exe_wx
					invoke sys.diag_err
					r0 = 0
					goto .gcr_ret
				end
				r0 = EXE_SEG_RO_REL
				goto .gcr_ret
			end

			movi @a0, sapphire.REG_ATTR_WRITE | sapphire.REG_ATTR_NOBITS
			t0 = attrs
			t0 &= a0
			if t0 ~= 0 then
				r0 = EXE_SEG_RW
				goto .gcr_ret
			end

			t0 = attrs
			t0 &= sapphire.REG_ATTR_ALLOC
			if t0 ~= 0 then
				r0 = EXE_SEG_RO
				goto .gcr_ret
			end

			// Name-based defaults when explicit attributes omitted
			t0 = mem8[nm]
			if t0 == '.' then
				nm += 1
			end
			a0 = nm
			addr.near @a1, .kn_text
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = EXE_SEG_RX
				goto .gcr_ret
			end
			a0 = nm
			addr.near @a1, .kn_rodata
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = EXE_SEG_RO
				goto .gcr_ret
			end
			a0 = nm
			addr.near @a1, .kn_relro
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = nm
				addr.near @a1, .kn_ro_rel
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				r0 = EXE_SEG_RO_REL
				goto .gcr_ret
			end
			a0 = nm
			addr.near @a1, .kn_data
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = nm
				addr.near @a1, .kn_bss
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				r0 = EXE_SEG_RW
				goto .gcr_ret
			end

			a0 = 0
			a1 = 0
			addr.near @a2, .m_exe_uncls
			invoke sys.diag_err
			r0 = 0
			.gcr_ret:
		end
		ret
	end
.m_exe_wx:    byte "EXE1 strict W^X violation: region has conflicting write/exec/relro/nobits attributes", 0
.m_exe_uncls: byte "unclassified region in --emit exe (add exec, alloc, relro, write, or nobits attribute)", 0
.kn_text:     byte "text", 0
.kn_rodata:   byte "rodata", 0
.kn_relro:    byte "relro", 0
.kn_ro_rel:   byte "ro_rel", 0
.kn_data:     byte "data", 0
.kn_bss:      byte "bss", 0

align 4
// prepare_stmts() -> r0=1 ok / 0 fail
prepare_stmts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let gctx @ abi.s0, ri @ abi.s1, rlen @ abi.s2, pass_k @ abi.s3, reg @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_kinds: u64, rw_pass: u64, si: u64, slen: u64, any_in_seg: u64, s_idx: u64), align 16
			a0 = GC_CTX_SIZE
			invoke sys.alloc
			gctx = r0
			mem64[state + sapphire.ST_EXE_CTX] = gctx
			t0 = 0
			t1 = 0
			while t0 <u GC_CTX_SIZE do
				mem64[gctx + t0] = t1
				t0 += 8
			end
			t0 = -1
			mem64[gctx + GC_RW_BSS_STMT] = t0

			// Validate image_base alignment if `org` was specified
			t0 = mem64[state + sapphire.ST_HAS_ORG]
			if t0 ~= 0 then
				t1 = mem64[state + sapphire.ST_EXE_IS_LIB]
				if t1 ~= 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_lib_pic
					invoke sys.diag_err
					r0 = 0
					goto .pg_ret
				end
				t1 = mem64[state + sapphire.ST_ORG]
				movi @a0, EXE_PAGE_SIZE - 1
				t1 &= a0
				if t1 ~= 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_exe_org_al
					invoke sys.diag_err
					r0 = 0
					goto .pg_ret
				end
				t0 = 0
				mem64[gctx + GC_IS_PIC] = t0
			else
				t0 = 0
				mem64[state + sapphire.ST_ORG] = t0
				t0 = 1
				mem64[gctx + GC_IS_PIC] = t0
			end

			// EXE_KIND_LIB requires a declared root module_version
			t0 = mem64[state + sapphire.ST_EXE_IS_LIB]
			if t0 ~= 0 then
				t1 = mem64[state + sapphire.ST_MOD_LEN]
				if t1 == 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_lib_ver
					invoke sys.diag_err
					r0 = 0
					goto .pg_ret
				end
				a0 = 0
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_FLAGS]
				t0 &= sapphire.MODF_HAS_VER
				if t0 == 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_lib_ver
					invoke sys.diag_err
					r0 = 0
					goto .pg_ret
				end
			end

			invoke core_emit.apply_exports
			if r0 == 0 then
				goto .pg_ret
			end

			// Mark non-imported regions for emission & classify every emitted region
			rlen = mem64[state + sapphire.ST_REG_LEN]
			if rlen == 0 then
				a0 = 0
				a1 = 0
				addr.near @a2, .m_exe_noreg
				invoke sys.diag_err
				r0 = 0
				goto .pg_ret
			end
			a0 = rlen
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.reg_kinds] = r0
			// Pass 1: mark non-imported parameterless regions as emitted
			ri = 0
			while ri <s rlen do
				a0 = ri
				invoke core.reg_ptr
				reg = r0
				t0 = mem64[reg + sapphire.RG_PARAM_LEN]
				if t0 == 0 then
					t0 = mem64[reg + sapphire.RG_FROM_IMP]
					if t0 == 0 then
						t0 = 1
						mem64[reg + sapphire.RG_EMITTED] = t0
					end
				end
				ri += 1
			end
			// Pass 2: expand any deferred STMT_EMIT_REG inside emitted root regions before classify/GC
			ri = 0
			while ri <s rlen do
				a0 = ri
				invoke core.reg_ptr
				t0 = mem64[r0 + sapphire.RG_EMITTED]
				if t0 ~= 0 then
					a0 = ri
					invoke core_decl.expand_region_emits
				end
				ri += 1
			end
			// Pass 3: classify emitted regions
			ri = 0
			while ri <s rlen do
				a0 = ri
				invoke core.reg_ptr
				reg = r0
				t1 = 0
				t0 = mem64[reg + sapphire.RG_EMITTED]
				if t0 ~= 0 then
					t0 = mem64[reg + sapphire.RG_STMT_LEN]
					if t0 >s 0 then
						a0 = reg
						invoke exe_classify_reg
						if r0 == 0 then
							goto .pg_ret
						end
						t1 = r0
					end
				end
				a0 = mem64[stack + frame.reg_kinds]
				mem64[a0 + ri * 8] = t1
				ri += 1
			end

			// Run --prune GC across emitted regions BEFORE flattening
			t0 = mem64[state + sapphire.ST_GC_ENABLED]
			if t0 ~= 0 then
				invoke core_gc.run_gc
			end

			// Clear flat ST_STMTS and ensure ST_ACT_REG = -1 so core.add_stmt appends to ST_STMTS
			t0 = -1
			mem64[state + sapphire.ST_ACT_REG] = t0
			t0 = 0
			mem64[state + sapphire.ST_STMT_LEN] = t0
			mem64[stack + frame.s_idx] = t0

			pass_k = EXE_SEG_RX
			while pass_k <=s EXE_SEG_RW do
				t0 = 0
				mem64[stack + frame.any_in_seg] = t0
				mem64[stack + frame.rw_pass] = t0

				.pg_subpass:
				ri = 0
				while ri <s rlen do
					a0 = mem64[stack + frame.reg_kinds]
					t0 = mem64[a0 + ri * 8]
					if t0 == pass_k then
						a0 = ri
						invoke core.reg_ptr
						reg = r0
						t0 = mem64[reg + sapphire.RG_STMT_LEN]
						if t0 >s 0 then
							t1 = mem64[reg + sapphire.RG_ATTRS]
							t1 &= sapphire.REG_ATTR_NOBITS
							a1 = mem64[stack + frame.rw_pass]
							a0 = 1
							if pass_k == EXE_SEG_RW then
								if a1 == 0 then
									if t1 ~= 0 then
										a0 = 0
									end
								else
									if t1 == 0 then
										a0 = 0
									end
								end
							end
							if a0 ~= 0 then
								t0 = mem64[stack + frame.any_in_seg]
								if t0 == 0 then
									t1 = mem64[stack + frame.s_idx]
									if t1 ~= 0 then
										a0 = sapphire.STMT_ALIGN
										a1 = 0
										a2 = 0
										a3 = 0
										a4 = -1
										a5 = 64
										invoke core.add_stmt
										movi @t0, EXE_PAGE_SIZE
										mem64[r0 + sapphire.SN_ARG1] = t0
										t0 = 0
										mem64[r0 + sapphire.SN_ARG2] = t0
										t0 = -1
										mem64[r0 + sapphire.SN_SRC_REG] = t0
									end
									t1 = mem64[stack + frame.s_idx]
									a2 = mem64[state + sapphire.ST_STMT_LEN]
									a3 = gctx
									a3 += GC_SEG_KIND
									mem64[a3 + t1 * 8] = pass_k
									a3 = gctx
									a3 += GC_SEG_S0
									mem64[a3 + t1 * 8] = a2
									t0 = 1
									mem64[stack + frame.any_in_seg] = t0
								end

								if pass_k == EXE_SEG_RW then
									a1 = mem64[stack + frame.rw_pass]
									if a1 ~= 0 then
										t0 = mem64[gctx + GC_RW_BSS_STMT]
										if t0 <s 0 then
											t0 = mem64[state + sapphire.ST_STMT_LEN]
											mem64[gctx + GC_RW_BSS_STMT] = t0
										end
									end
								end

								// Union enclosing region's RG_REQS and every surviving statement's SN_SRC_REG RG_REQS
								t0 = mem64[reg + sapphire.RG_REQS]
								t1 = mem64[gctx + GC_ISA_REQS]
								t1 |= t0
								mem64[gctx + GC_ISA_REQS] = t1

								t0 = mem64[reg + sapphire.RG_STMT_LEN]
								mem64[stack + frame.slen] = t0
								t0 = 0
								mem64[stack + frame.si] = t0
								while t0 >=s 0 do
									t1 = mem64[stack + frame.slen]
									if t0 >=s t1 then
										break
									end
									a0 = t0
									a1 = sapphire.SN_SIZE
									a0 *= a1
									a1 = mem64[reg + sapphire.RG_STMTS]
									a0 += a1
									a2 = mem64[a0 + sapphire.SN_SRC_REG]
									if a2 <s 0 then
										mem64[a0 + sapphire.SN_SRC_REG] = ri
									else
										a0 = a2
										invoke core.reg_ptr
										t0 = mem64[r0 + sapphire.RG_REQS]
										t1 = mem64[gctx + GC_ISA_REQS]
										t1 |= t0
										mem64[gctx + GC_ISA_REQS] = t1
									end
									t0 = mem64[stack + frame.si]
									t0 += 1
									mem64[stack + frame.si] = t0
								end

								// Splice region's statements, align, asserts, mcases, and anchors into flat ST_STMTS
								a0 = ri
								invoke core_decl.emit_region_into_current
							end
						end
					end
					ri += 1
				end

				if pass_k == EXE_SEG_RW then
					t0 = mem64[stack + frame.rw_pass]
					if t0 == 0 then
						t0 = 1
						mem64[stack + frame.rw_pass] = t0
						goto .pg_subpass
					end
				end

				t0 = mem64[stack + frame.any_in_seg]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.s_idx]
					a2 = mem64[state + sapphire.ST_STMT_LEN]
					a3 = gctx
					a3 += GC_SEG_S1
					mem64[a3 + t1 * 8] = a2
					t1 += 1
					mem64[stack + frame.s_idx] = t1
					mem64[gctx + GC_SEG_CNT] = t1
				end
				pass_k += 1
			end

			t0 = mem64[gctx + GC_SEG_CNT]
			if t0 == 0 then
				a0 = 0
				a1 = 0
				addr.near @a2, .m_exe_noreg
				invoke sys.diag_err
				r0 = 0
				goto .pg_ret
			end
			r0 = 1
			.pg_ret:
		end
		ret
	end
.m_exe_org_al: byte "EXE1 'org' image_base must be 4096-byte page-aligned", 0
.m_exe_noreg:  byte "EXE1 requires at least one non-empty region to emit", 0
.m_lib_pic:    byte "EXE_KIND_LIB requires PIC mode (remove 'org' directive)", 0
.m_lib_ver:    byte "EXE_KIND_LIB requires a 'module_version <major>, <minor>, <patch>' declaration", 0

align 4
// record_pic_reloc(a0=cur_rva, a1=width, a2=stmt_idx, a3=Stmt*)
record_pic_reloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let gctx @ abi.s0, rva @ abi.s1, w @ abi.s2, sidx @ abi.s3, st @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			gctx = mem64[state + sapphire.ST_EXE_CTX]
			if gctx == 0 then
				goto .rpr_ret
			end
			t0 = mem64[gctx + GC_IS_PIC]
			if t0 == 0 then
				goto .rpr_ret
			end
			rva = a0
			w = a1
			sidx = a2
			st = a3

			// Find owning EXE segment of sidx
			t0 = mem64[gctx + GC_SEG_CNT]
			a0 = 0
			a1 = 0
			while a0 <u t0 do
				t1 = gctx
				t1 += GC_SEG_S0
				a2 = mem64[t1 + a0 * 8]
				t1 = gctx
				t1 += GC_SEG_S1
				a3 = mem64[t1 + a0 * 8]
				if sidx >=u a2 then
					if sidx <u a3 then
						t1 = gctx
						t1 += GC_SEG_KIND
						a1 = mem64[t1 + a0 * 8]
						break
					end
				end
				a0 += 1
			end

			if a1 ~= EXE_SEG_RO_REL then
				if a1 ~= EXE_SEG_RW then
					a0 = mem64[st + sapphire.SN_FILE]
					a1 = mem64[st + sapphire.SN_LINE]
					addr.near @a2, .m_rel0_seg
					invoke sys.diag_err
					goto .rpr_ret
				end
			end
			if w ~= 8 then
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				addr.near @a2, .m_rel0_w
				invoke sys.diag_err
				goto .rpr_ret
			end
			t0 = rva
			t0 &= 7
			if t0 ~= 0 then
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				addr.near @a2, .m_rel0_al
				invoke sys.diag_err
				goto .rpr_ret
			end

			t0 = mem64[gctx + GC_REL0_LEN]
			movi @t1, EXE_REL0_MAX
			if t0 >=u t1 then
				a0 = mem64[st + sapphire.SN_FILE]
				a1 = mem64[st + sapphire.SN_LINE]
				addr.near @a2, .m_rel0_cap
				invoke sys.diag_err
				goto .rpr_ret
			end
			t1 = mem64[gctx + GC_REL0_CAP]
			if t0 >=u t1 then
				a1 = t1
				if a1 == 0 then
					a1 = 256
				else
					a1 <<= 1
				end
				mem64[gctx + GC_REL0_CAP] = a1
				a0 = a1
				a0 <<= 3
				invoke sys.alloc
				a2 = mem64[gctx + GC_REL0_BUF]
				a3 = mem64[gctx + GC_REL0_LEN]
				t0 = 0
				while t0 <u a3 do
					t1 = mem64[a2 + t0 * 8]
					mem64[r0 + t0 * 8] = t1
					t0 += 1
				end
				mem64[gctx + GC_REL0_BUF] = r0
			end
			a0 = mem64[gctx + GC_REL0_BUF]
			t0 = mem64[gctx + GC_REL0_LEN]
			mem64[a0 + t0 * 8] = rva
			t0 += 1
			mem64[gctx + GC_REL0_LEN] = t0
			.rpr_ret:
		end
		ret
	end
.m_rel0_seg: byte "EXE1 PIC relocation (REL0) is forbidden in SEG_RX or SEG_RO (use relro or write region)", 0
.m_rel0_w:   byte "EXE1 PIC relocation (REL0) requires an 8-byte 'qword' slot", 0
.m_rel0_al:  byte "EXE1 PIC relocation (REL0) slot must be 8-byte aligned", 0
.m_rel0_cap: byte "EXE1 exceeded maximum 65536 REL0 relocations", 0

// ============================================================================
// DEP0 Provenance & Opt-In --embed-source LZ4 Capsule (RBY1) Builder
// ============================================================================

align 4
// _dep0_parse_hex32(a0=hex_ptr, a1=hex_len, a2=out32) -> r0=1 (ok) / 0 (invalid)
_dep0_parse_hex32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let hex @ abi.arg3, out @ abi.arg4, idx @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if a1 ~= 64 then
			r0 = 0
			ret
		end
		hex = a0
		out = a2
		idx = 0
		while idx <u 32 do
			a1 = idx
			a1 <<= 1
			t0 = mem8[hex + a1]
			if t0 >=u '0' then
				if t0 <=u '9' then
					t0 -= '0'
					goto .ph_hi_ok
				end
			end
			if t0 >=u 'a' then
				if t0 <=u 'f' then
					t0 -= 'a'
					t0 += 10
					goto .ph_hi_ok
				end
			end
			if t0 >=u 'A' then
				if t0 <=u 'F' then
					t0 -= 'A'
					t0 += 10
					goto .ph_hi_ok
				end
			end
			r0 = 0
			ret
			.ph_hi_ok:
			a1 += 1
			t1 = mem8[hex + a1]
			if t1 >=u '0' then
				if t1 <=u '9' then
					t1 -= '0'
					goto .ph_lo_ok
				end
			end
			if t1 >=u 'a' then
				if t1 <=u 'f' then
					t1 -= 'a'
					t1 += 10
					goto .ph_lo_ok
				end
			end
			if t1 >=u 'A' then
				if t1 <=u 'F' then
					t1 -= 'A'
					t1 += 10
					goto .ph_lo_ok
				end
			end
			r0 = 0
			ret
			.ph_lo_ok:
			t0 <<= 4
			t0 |= t1
			mem8[out + idx] = t0
			idx += 1
		end
		r0 = 1
		ret
	end

align 4
// _dep0_parse_semver(a0=ptr, a1=len) -> (r0=packed_u64, r1=ok)
_dep0_parse_semver:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_acc @ abi.s2, s_part @ abi.s3, s_ds @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			s_acc = 0
			s_part = 0
			while s_part <u 3 do
				if s_part >u 0 then
					if s_cur >=u s_end then
						goto .psv_bad
					end
					t0 = mem8[s_cur]
					if t0 ~= '.' then
						goto .psv_bad
					end
					s_cur += 1
				end
				s_ds = s_cur
				while s_cur <u s_end do
					t0 = mem8[s_cur]
					if t0 <u '0' then
						break
					end
					if t0 >u '9' then
						break
					end
					s_cur += 1
				end
				a0 = s_ds
				a1 = s_cur
				a1 -= s_ds
				invoke sys.parse_u16_dec_slice
				if r1 == 0 then
					goto .psv_bad
				end
				if s_part == 1 then
					r0 <<= 16
				elseif s_part == 2 then
					r0 <<= 32
				end
				s_acc |= r0
				s_part += 1
			end
			if s_cur ~= s_end then
				goto .psv_bad
			end
			r0 = s_acc
			r1 = 1
			goto .psv_ret
			.psv_bad:
			r0 = 0
			r1 = 0
			.psv_ret:
		end
		ret
	end

align 4
// _dep0_to_abs(a0=fs_path) -> r0=normalized_abs_cstr
_dep0_to_abs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let s_p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_p = a0
			if s_p == 0 then
				r0 = 0
				goto .dta_ret
			end
			t0 = mem8[s_p]
			if t0 == '/' then
				a0 = s_p
				invoke sys.path_normalize
				goto .dta_ret
			end
			invoke sys.getcwd
			if r0 ~= 0 then
				a0 := r0
				a1 = s_p
				invoke sys.path_join
				a0 := r0
				invoke sys.path_normalize
			else
				a0 = s_p
				invoke sys.path_normalize
			end
			.dta_ret:
		end
		ret
	end

align 4
// _dep0_strip_dir_prefix(a0=path, a1=dir) -> r0=rel_ptr_or_0
_dep0_strip_dir_prefix:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p @ abi.arg2, d @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		p = a0
		d = a1
		if p == 0 then
			r0 = 0
			ret
		end
		if d == 0 then
			r0 = 0
			ret
		end
		// Handle dir == "."
		t0 = mem8[d]
		if t0 == '.' then
			t1 = mem8[d + 1]
			if t1 == 0 then
				t0 = mem8[p]
				if t0 == '/' then
					r0 = 0
					ret
				end
				if t0 == '.' then
					t1 = mem8[p + 1]
					if t1 == '/' then
						p += 2
					end
				end
				t0 = mem8[p]
				if t0 == 0 then
					r0 = 0
					ret
				end
				r0 = p
				ret
			end
		end
		// Handle dir == "/"
		if t0 == '/' then
			t1 = mem8[d + 1]
			if t1 == 0 then
				t0 = mem8[p]
				if t0 == '/' then
					t1 = mem8[p + 1]
					if t1 ~= 0 then
						r0 = p
						r0 += 1
						ret
					end
				end
				r0 = 0
				ret
			end
		end
		// Measure dir length, trimming trailing '/'
		idx = 0
		t0 = mem8[d + idx]
		while t0 ~= 0 do
			idx += 1
			t0 = mem8[d + idx]
		end
		while idx >u 0 do
			t1 = idx
			t1 -= 1
			t0 = mem8[d + t1]
			if t0 ~= '/' then
				break
			end
			idx = t1
		end
		if idx == 0 then
			r0 = 0
			ret
		end
		// Match p[0..idx) == d[0..idx) and p[idx] == '/' and p[idx+1] != 0
		a1 = 0
		while a1 <u idx do
			t0 = mem8[p + a1]
			t1 = mem8[d + a1]
			if t0 ~= t1 then
				r0 = 0
				ret
			end
			a1 += 1
		end
		t0 = mem8[p + idx]
		if t0 ~= '/' then
			r0 = 0
			ret
		end
		idx += 1
		t0 = mem8[p + idx]
		if t0 == 0 then
			r0 = 0
			ret
		end
		r0 = p
		r0 += idx
		ret
	end

align 4
// _dep0_canon_logical(a0=fs_path, a1=bstate) -> (r0=logical_cstr, r1=kind)
// Derives canonical host-independent logical path (std/..., pkg:<name>/..., or relative to root dir).
_dep0_canon_logical:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_fs @ abi.s0, s_bs @ abi.s1, s_abs @ abi.s2, s_i @ abi.s3, s_tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(plen: u64, nlen: u64, rlen: u64, cslash: u64, nup: u64), align 16
			s_fs = a0
			s_bs = a1

			a0 = s_fs
			invoke _dep0_to_abs
			s_abs = r0

			// 1. Check under ST_STD_DIR -> "std/<rel>"
			a1 = mem64[s_bs + Dep0BuildState.std_abs]
			if a1 ~= 0 then
				a0 = s_abs
				invoke _dep0_strip_dir_prefix
				if r0 ~= 0 then
					s_tmp = r0
					addr.near @a0, .s_dep0_std
					a1 = s_tmp
					invoke sys.path_join
					r1 = exe.DEP0_KIND_STD
					goto .dcl_ret
				end
			end
			// Ruby/relative "std/..." direct match
			t0 = mem8[s_fs]
			if t0 == 's' then
				t0 = mem8[s_fs + 1]
				if t0 == 't' then
					t0 = mem8[s_fs + 2]
					if t0 == 'd' then
						t0 = mem8[s_fs + 3]
						if t0 == '/' then
							t0 = mem8[s_fs + 4]
							if t0 ~= 0 then
								r0 = s_fs
								r1 = exe.DEP0_KIND_STD
								goto .dcl_ret
							end
						end
					end
				end
			end

			// 2. Check sapphire.toml packages -> "pkg:<name>/<rel>"
			t0 = mem64[state + sapphire.ST_PKG_LEN]
			mem64[stack + frame.plen] = t0
			s_i = 0
			while s_i <u 64 do
				t0 = mem64[stack + frame.plen]
				if s_i >=u t0 then
					break
				end
				a0 = mem64[state + sapphire.ST_PKG_PATHS]
				a0 = mem64[a0 + s_i * 8]
				invoke _dep0_to_abs
				a1 := r0
				a0 = s_abs
				invoke _dep0_strip_dir_prefix
				if r0 ~= 0 then
					s_tmp = r0
					a0 = s_tmp
					invoke sys.strlen
					mem64[stack + frame.rlen] = r0
					a0 = mem64[state + sapphire.ST_PKG_NAMES]
					a0 = mem64[a0 + s_i * 8]
					invoke sys.strlen
					mem64[stack + frame.nlen] = r0
					// Allocate "pkg:" (4) + name + "/" (1) + rel + NUL (1)
					a0 := r0
					t0 = mem64[stack + frame.rlen]
					a0 += t0
					a0 += 6
					invoke sys.alloc
					s_abs = r0
					t0 = 'p'
					mem8[s_abs + 0] = t0
					t0 = 'k'
					mem8[s_abs + 1] = t0
					t0 = 'g'
					mem8[s_abs + 2] = t0
					t0 = ':'
					mem8[s_abs + 3] = t0
					a1 = mem64[state + sapphire.ST_PKG_NAMES]
					a1 = mem64[a1 + s_i * 8]
					a2 = mem64[stack + frame.nlen]
					t0 = 0
					while t0 <u a2 do
						t1 = mem8[a1 + t0]
						a0 = t0
						a0 += 4
						mem8[s_abs + a0] = t1
						t0 += 1
					end
					a0 = a2
					a0 += 4
					t0 = '/'
					mem8[s_abs + a0] = t0
					a0 += 1
					a2 = mem64[stack + frame.rlen]
					t0 = 0
					while t0 <u a2 do
						t1 = mem8[s_tmp + t0]
						mem8[s_abs + a0] = t1
						a0 += 1
						t0 += 1
					end
					t0 = 0
					mem8[s_abs + a0] = t0
					r0 = s_abs
					r1 = exe.DEP0_KIND_PKG
					goto .dcl_ret
				end
				s_i += 1
			end

			// 3. Relative to root .asm file's directory -> "<rel>"
			a1 = mem64[s_bs + Dep0BuildState.root_abs]
			if a1 ~= 0 then
				a0 = s_abs
				invoke _dep0_strip_dir_prefix
				if r0 ~= 0 then
					r1 = exe.DEP0_KIND_LOCAL
					goto .dcl_ret
				end
			end

			// 4. Relative to sapphire.toml project root -> "<rel>"
			a1 = mem64[s_bs + Dep0BuildState.proj_abs]
			if a1 ~= 0 then
				a0 = s_abs
				invoke _dep0_strip_dir_prefix
				if r0 ~= 0 then
					r1 = exe.DEP0_KIND_LOCAL
					goto .dcl_ret
				end
			end

			// 5. Fallback: compute relative path from root_abs if sharing >=1 dir component, else basename
			t0 = mem8[s_abs]
			if t0 == '/' then
				s_tmp = mem64[s_bs + Dep0BuildState.root_abs]
				if s_tmp ~= 0 then
					t0 = mem8[s_tmp]
					if t0 == '/' then
						// Find last matching '/' boundary
						a0 = 0
						t1 = 0
						while a0 <u 4095 do
							a1 = mem8[s_tmp + a0]
							a2 = mem8[s_abs + a0]
							if a1 == 0 then
								if a2 == '/' then
									t1 = a0
								end
								break
							end
							if a2 == 0 then
								break
							end
							if a1 ~= a2 then
								break
							end
							if a1 == '/' then
								t1 = a0
							end
							a0 += 1
						end
						if t1 >u 0 then
							mem64[stack + frame.cslash] = t1
							// Count directory segments remaining in root_abs after t1
							a0 = t1
							a1 = 0
							t0 = mem8[s_tmp + a0]
							if t0 == '/' then
								a0 += 1
							end
							t0 = mem8[s_tmp + a0]
							if t0 ~= 0 then
								a1 = 1
								while t0 ~= 0 do
									if t0 == '/' then
										t1 = a0
										t1 += 1
										t1 = mem8[s_tmp + t1]
										if t1 ~= 0 then
											a1 += 1
										end
									end
									a0 += 1
									t0 = mem8[s_tmp + a0]
								end
							end
							mem64[stack + frame.nup] = a1
							t1 = mem64[stack + frame.cslash]
							s_tmp = s_abs
							s_tmp += t1
							t0 = mem8[s_tmp]
							if t0 == '/' then
								s_tmp += 1
							end
							a0 = s_tmp
							invoke sys.strlen
							mem64[stack + frame.rlen] = r0
							a0 = mem64[stack + frame.nup]
							a1 = a0
							a0 += a0
							a0 += a1                // nup * 3
							t0 = mem64[stack + frame.rlen]
							a0 += t0
							a0 += 1
							invoke sys.alloc
							s_abs = r0
							a0 = 0
							a1 = mem64[stack + frame.nup]
							while a1 ~= 0 do
								t0 = '.'
								mem8[s_abs + a0] = t0
								a0 += 1
								t0 = '.'
								mem8[s_abs + a0] = t0
								a0 += 1
								t0 = '/'
								mem8[s_abs + a0] = t0
								a0 += 1
								a1 -= 1
							end
							a2 = mem64[stack + frame.rlen]
							t0 = 0
							while t0 <u a2 do
								t1 = mem8[s_tmp + t0]
								mem8[s_abs + a0] = t1
								a0 += 1
								t0 += 1
							end
							t0 = 0
							mem8[s_abs + a0] = t0
							r0 = s_abs
							r1 = exe.DEP0_KIND_LOCAL
							goto .dcl_ret
						end
					end
				end
				// No shared non-root dir: use basename so host paths never leak
				s_tmp = s_abs
				a0 = s_abs
				t0 = mem8[a0]
				while t0 ~= 0 do
					if t0 == '/' then
						s_tmp = a0
						s_tmp += 1
					end
					a0 += 1
					t0 = mem8[a0]
				end
				t0 = mem8[s_tmp]
				if t0 == 0 then
					addr.near @s_tmp, .s_dep0_fallback
				end
				r0 = s_tmp
				r1 = exe.DEP0_KIND_LOCAL
				goto .dcl_ret
			end

			// Relative path: strip leading "./"
			t0 = mem8[s_abs]
			if t0 == '.' then
				t1 = mem8[s_abs + 1]
				if t1 == '/' then
					s_abs += 2
				end
			end
			t0 = mem8[s_abs]
			if t0 == 0 then
				addr.near @s_abs, .s_dep0_fallback
			end
			r0 = s_abs
			r1 = exe.DEP0_KIND_LOCAL
			.dcl_ret:
		end
		ret
	end
.s_dep0_std:      byte "std", 0
.s_dep0_fallback: byte "input.asm", 0

align 4
// _dep0_add_input(a0=bstate, a1=Dep0BuildInput*)
// Deduplicates by canonical logical path (merging SURVIVED_PRUNE bit).
_dep0_add_input:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_bs @ abi.s0, s_in @ abi.s1, s_i @ abi.s2, s_cnt @ abi.s3, s_it @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_bs = a0
			s_in = a1
			t0 = mem64[s_in + Dep0BuildInput.path]
			if t0 == 0 then
				goto .dai_ret
			end
			t0 = mem64[s_in + Dep0BuildInput.path_len]
			if t0 == 0 then
				goto .dai_ret
			end

			s_cnt = mem64[s_bs + Dep0BuildState.count]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Dep0BuildInput.SIZE
				t0 *= t1
				s_it = mem64[s_bs + Dep0BuildState.items]
				s_it += t0
				a0 = mem64[s_it + Dep0BuildInput.path]
				a1 = mem64[s_in + Dep0BuildInput.path]
				invoke sys.streq
				if r0 ~= 0 then
					// Keep existing loaded module/incbin record; only merge SURVIVED_PRUNE when both are real or both are hydro
					t0 = mem64[s_it + Dep0BuildInput.data]
					t1 = mem64[s_in + Dep0BuildInput.data]
					if t0 == 0 then
						t0 = mem64[s_it + Dep0BuildInput.flags]
						t1 = mem64[s_in + Dep0BuildInput.flags]
						t0 |= t1
						mem64[s_it + Dep0BuildInput.flags] = t0
					elseif t1 ~= 0 then
						t0 = mem64[s_it + Dep0BuildInput.flags]
						t1 = mem64[s_in + Dep0BuildInput.flags]
						t0 |= t1
						mem64[s_it + Dep0BuildInput.flags] = t0
					end
					goto .dai_ret
				end
				s_i += 1
			end

			// Grow array if needed
			t0 = mem64[s_bs + Dep0BuildState.cap]
			if s_cnt >=u t0 then
				if t0 == 0 then
					t0 = 32
				else
					t0 <<= 1
				end
				mem64[s_bs + Dep0BuildState.cap] = t0
				a0 = t0
				t1 = Dep0BuildInput.SIZE
				a0 *= t1
				invoke sys.alloc
				a1 = mem64[s_bs + Dep0BuildState.items]
				a2 = s_cnt
				t1 = Dep0BuildInput.SIZE
				a2 *= t1
				t0 = 0
				while t0 <u a2 do
					t1 = mem64[a1 + t0]
					mem64[r0 + t0] = t1
					t0 += 8
				end
				mem64[s_bs + Dep0BuildState.items] = r0
			end

			t0 = s_cnt
			t1 = Dep0BuildInput.SIZE
			t0 *= t1
			s_it = mem64[s_bs + Dep0BuildState.items]
			s_it += t0
			t0 = 0
			while t0 <u Dep0BuildInput.SIZE do
				t1 = mem64[s_in + t0]
				mem64[s_it + t0] = t1
				t0 += 8
			end
			s_cnt += 1
			mem64[s_bs + Dep0BuildState.count] = s_cnt
			.dai_ret:
		end
		ret
	end

align 4
// _dep0_scan_hydro_prov(a0=bstate, a1=src_cstr, a2=survived_flag, a3=mod_path)
// Scans `// @hydro-provenance v1` ... `// @hydro-provenance-end` blocks in raw source text.
_dep0_scan_hydro_prov:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_bs @ abi.s0, s_cur @ abi.s1, s_lend @ abi.s2, s_inblk @ abi.s3, s_tok @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(surv: u64, tmp_in: u8[Dep0BuildInput.SIZE], tok_end: u64, is_asm: u64, mod_path: u64, line_no: u64, saw_b3: u64), align 16
			s_bs = a0
			s_cur = a1
			mem64[stack + frame.surv] = a2
			mem64[stack + frame.mod_path] = a3
			if s_cur == 0 then
				goto .shp_ret
			end
			s_inblk = 0
			t0 = 1
			mem64[stack + frame.line_no] = t0

			.shp_line:
			t0 = mem8[s_cur]
			if t0 == 0 then
				goto .shp_ret
			end
			// Find end of line (excluding trailing '\r')
			s_lend = s_cur
			t0 = mem8[s_lend]
			while t0 ~= 0 do
				if t0 == 10 then
					break
				end
				s_lend += 1
				t0 = mem8[s_lend]
			end
			a2 = s_lend
			if a2 >u s_cur then
				t0 = mem8[a2 - 1]
				if t0 == 13 then
					a2 -= 1
				end
			end

			// Skip leading whitespace
			while s_cur <u a2 do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end

			// Must start with "// @hydro-" (10 bytes)
			t0 = a2
			t0 -= s_cur
			if t0 <u 10 then
				goto .shp_next
			end
			addr.near @a0, .s_hp_pfx
			t1 = 0
			while t1 <u 10 do
				a1 = mem8[s_cur + t1]
				a3 = mem8[a0 + t1]
				if a1 ~= a3 then
					goto .shp_next
				end
				t1 += 1
			end

			if s_inblk == 0 then
				// Match "// @hydro-provenance v1" (23 bytes)
				t0 = a2
				t0 -= s_cur
				if t0 >=u 23 then
					addr.near @a0, .s_hp_start
					t1 = 0
					while t1 <u 23 do
						a1 = mem8[s_cur + t1]
						a3 = mem8[a0 + t1]
						if a1 ~= a3 then
							goto .shp_next
						end
						t1 += 1
					end
					s_inblk = 1
				end
				goto .shp_next
			end

			// Inside block: check "// @hydro-provenance-end" (24 bytes)
			t0 = a2
			t0 -= s_cur
			if t0 >=u 24 then
				addr.near @a0, .s_hp_end
				t1 = 0
				while t1 <u 24 do
					a1 = mem8[s_cur + t1]
					a3 = mem8[a0 + t1]
					if a1 ~= a3 then
						break
					end
					t1 += 1
				end
				if t1 == 24 then
					s_inblk = 0
					goto .shp_next
				end
			end

			// Check "// @hydro-tool " (15 bytes)
			t0 = a2
			t0 -= s_cur
			if t0 >=u 15 then
				addr.near @a0, .s_hp_tool
				t1 = 0
				while t1 <u 15 do
					a1 = mem8[s_cur + t1]
					a3 = mem8[a0 + t1]
					if a1 ~= a3 then
						break
					end
					t1 += 1
				end
				if t1 == 15 then
					t0 = 1
					mem64[s_bs + Dep0BuildState.has_hydro] = t0
					t0 = 0
					mem64[stack + frame.saw_b3] = t0
					s_tok = s_cur
					s_tok += 15
					.shp_tool_tok:
					while s_tok <u a2 do
						t0 = mem8[s_tok]
						if t0 ~= ' ' then
							if t0 ~= 9 then
								break
							end
						end
						s_tok += 1
					end
					if s_tok >=u a2 then
						t0 = mem64[stack + frame.saw_b3]
						if t0 == 0 then
							a0 = mem64[stack + frame.mod_path]
							a1 = mem64[stack + frame.line_no]
							addr.near @a2, .s_hp_err_tool_b3
							invoke sys.diag_err
						end
						goto .shp_next
					end
					a0 = s_tok
					while a0 <u a2 do
						t0 = mem8[a0]
						if t0 == ' ' then
							break
						end
						if t0 == 9 then
							break
						end
						a0 += 1
					end
					mem64[stack + frame.tok_end] = a0
					// Check ver=, commit=, blake3=
					t0 = a0
					t0 -= s_tok
					if t0 >u 4 then
						t1 = mem8[s_tok]
						if t1 == 'v' then
							t1 = mem8[s_tok + 1]
							if t1 == 'e' then
								t1 = mem8[s_tok + 2]
								if t1 == 'r' then
									t1 = mem8[s_tok + 3]
									if t1 == '=' then
										a0 = s_tok
										a0 += 4
										a1 = mem64[stack + frame.tok_end]
										a1 -= a0
										invoke _dep0_parse_semver
										if r1 ~= 0 then
											mem64[s_bs + Dep0BuildState.hydro_ver] = r0
										end
										goto .shp_tool_nx
									end
								end
							end
						end
					end
					if t0 >u 7 then
						addr.near @a1, .s_hp_k_commit
						t1 = 0
						while t1 <u 7 do
							a3 = mem8[s_tok + t1]
							a4 = mem8[a1 + t1]
							if a3 ~= a4 then
								break
							end
							t1 += 1
						end
						if t1 == 7 then
							a0 = s_bs
							a0 += Dep0BuildState.hydro_commit
							t1 = 0
							a3 = 0
							while t1 <u 16 do
								mem8[a0 + t1] = a3
								t1 += 1
							end
							a1 = mem64[stack + frame.tok_end]
							a1 -= s_tok
							a1 -= 7
							if a1 >u 16 then
								a1 = 16
							end
							t1 = 0
							a4 = s_tok
							a4 += 7
							while t1 <u a1 do
								a3 = mem8[a4 + t1]
								mem8[a0 + t1] = a3
								t1 += 1
							end
							goto .shp_tool_nx
						end
						addr.near @a1, .s_hp_k_b3
						t1 = 0
						while t1 <u 7 do
							a3 = mem8[s_tok + t1]
							a4 = mem8[a1 + t1]
							if a3 ~= a4 then
								break
							end
							t1 += 1
						end
						if t1 == 7 then
							t0 = 0
							mem64[stack + frame.saw_b3] = t0
							a0 = s_tok
							a0 += 7
							a1 = mem64[stack + frame.tok_end]
							a1 -= a0
							a2 = s_bs
							a2 += Dep0BuildState.hydro_blake3
							invoke _dep0_parse_hex32
							if r0 ~= 0 then
								a0 = s_bs
								a0 += Dep0BuildState.hydro_blake3
								t0 = mem64[a0]
								t1 = mem64[a0 + 8]
								t0 |= t1
								t1 = mem64[a0 + 16]
								t0 |= t1
								t1 = mem64[a0 + 24]
								t0 |= t1
								if t0 ~= 0 then
									t1 = 1
									mem64[stack + frame.saw_b3] = t1
								end
							end
							goto .shp_tool_nx
						end
					end
					.shp_tool_nx:
					a2 = s_lend
					if a2 >u s_cur then
						t0 = mem8[a2 - 1]
						if t0 == 13 then
							a2 -= 1
						end
					end
					s_tok = mem64[stack + frame.tok_end]
					goto .shp_tool_tok
				end
			end

			// Check "// @hydro-input " (16 bytes)
			t0 = a2
			t0 -= s_cur
			if t0 >=u 16 then
				addr.near @a0, .s_hp_input
				t1 = 0
				while t1 <u 16 do
					a1 = mem8[s_cur + t1]
					a3 = mem8[a0 + t1]
					if a1 ~= a3 then
						break
					end
					t1 += 1
				end
				if t1 == 16 then
					t0 = 1
					mem64[s_bs + Dep0BuildState.has_hydro] = t0
					addr_stack @a0, frame.tmp_in
					t0 = 0
					t1 = 0
					while t0 <u Dep0BuildInput.SIZE do
						mem64[a0 + t0] = t1
						t0 += 8
					end
					t0 = exe.DEP0_KIND_LOCAL
					mem64[a0 + Dep0BuildInput.kind] = t0
					t0 = mem64[stack + frame.surv]
					mem64[a0 + Dep0BuildInput.flags] = t0
					t0 = 0
					mem64[stack + frame.is_asm] = t0
					mem64[stack + frame.saw_b3] = t0

					s_tok = s_cur
					s_tok += 16
					.shp_in_tok:
					a2 = s_lend
					if a2 >u s_cur then
						t0 = mem8[a2 - 1]
						if t0 == 13 then
							a2 -= 1
						end
					end
					while s_tok <u a2 do
						t0 = mem8[s_tok]
						if t0 ~= ' ' then
							if t0 ~= 9 then
								break
							end
						end
						s_tok += 1
					end
					if s_tok >=u a2 then
						// Finalize and add @hydro-input
						addr_stack @a1, frame.tmp_in
						a0 = mem64[a1 + Dep0BuildInput.path]
						if a0 ~= 0 then
							t0 = mem64[stack + frame.saw_b3]
							if t0 == 0 then
								a0 = mem64[stack + frame.mod_path]
								a1 = mem64[stack + frame.line_no]
								addr.near @a2, .s_hp_err_in_b3
								invoke sys.diag_err
								goto .shp_next
							end
							t0 = mem64[stack + frame.is_asm]
							if t0 ~= 0 then
								// kind=asm: DEP0_KIND_STD if std/..., DEP0_KIND_PKG if pkg:..., else DEP0_KIND_LOCAL
								t1 = exe.DEP0_KIND_LOCAL
								a3 = mem8[a0]
								if a3 == 's' then
									a3 = mem8[a0 + 1]
									if a3 == 't' then
										a3 = mem8[a0 + 2]
										if a3 == 'd' then
											a3 = mem8[a0 + 3]
											if a3 == '/' then
												t1 = exe.DEP0_KIND_STD
											end
										end
									end
								elseif a3 == 'p' then
									a3 = mem8[a0 + 1]
									if a3 == 'k' then
										a3 = mem8[a0 + 2]
										if a3 == 'g' then
											a3 = mem8[a0 + 3]
											if a3 == ':' then
												t1 = exe.DEP0_KIND_PKG
											end
										end
									end
								end
								mem64[a1 + Dep0BuildInput.kind] = t1
							end
							a0 = s_bs
							invoke _dep0_add_input
						end
						goto .shp_next
					end
					a0 = s_tok
					while a0 <u a2 do
						t0 = mem8[a0]
						if t0 == ' ' then
							break
						end
						if t0 == 9 then
							break
						end
						a0 += 1
					end
					mem64[stack + frame.tok_end] = a0
					t0 = a0
					t0 -= s_tok
					if t0 >u 5 then
						// kind=
						t1 = mem8[s_tok]
						if t1 == 'k' then
							t1 = mem8[s_tok + 4]
							if t1 == '=' then
								a1 = s_tok
								a1 += 5
								t1 = mem8[a1]
								if t1 == 'h' then
									t0 = exe.DEP0_KIND_HYDRO
									mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = t0
								elseif t1 == 'a' then
									t0 = 1
									mem64[stack + frame.is_asm] = t0
								elseif t1 == 's' then
									t0 = exe.DEP0_KIND_STD
									mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = t0
								elseif t1 == 'p' then
									t0 = exe.DEP0_KIND_PKG
									mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = t0
								elseif t1 == 'i' then
									t0 = exe.DEP0_KIND_INCBIN
									mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = t0
								end
								goto .shp_in_nx
							end
						end
						// path=
						t1 = mem8[s_tok]
						if t1 == 'p' then
							t1 = mem8[s_tok + 1]
							if t1 == 'a' then
								t1 = mem8[s_tok + 2]
								if t1 == 't' then
									t1 = mem8[s_tok + 3]
									if t1 == 'h' then
										t1 = mem8[s_tok + 4]
										if t1 == '=' then
											a0 = s_tok
											a0 += 5
											a1 = mem64[stack + frame.tok_end]
											// Strip any leading '/'
											while a0 <u a1 do
												t0 = mem8[a0]
												if t0 ~= '/' then
													break
												end
												a0 += 1
											end
											a1 -= a0
											if a1 ~= 0 then
												mem64[stack + frame.tmp_in + Dep0BuildInput.path_len] = a1
												invoke sys.strndup
												mem64[stack + frame.tmp_in + Dep0BuildInput.path] = r0
											end
											goto .shp_in_nx
										end
									end
								end
							end
						end
					end
					if t0 >u 4 then
						t1 = mem8[s_tok]
						if t1 == 'v' then
							t1 = mem8[s_tok + 1]
							if t1 == 'e' then
								t1 = mem8[s_tok + 2]
								if t1 == 'r' then
									t1 = mem8[s_tok + 3]
									if t1 == '=' then
										a0 = s_tok
										a0 += 4
										a1 = mem64[stack + frame.tok_end]
										a1 -= a0
										invoke _dep0_parse_semver
										if r1 ~= 0 then
											mem64[stack + frame.tmp_in + Dep0BuildInput.ver] = r0
										end
										goto .shp_in_nx
									end
								end
							end
						end
					end
					if t0 >u 7 then
						addr.near @a1, .s_hp_k_b3
						t1 = 0
						while t1 <u 7 do
							a3 = mem8[s_tok + t1]
							a4 = mem8[a1 + t1]
							if a3 ~= a4 then
								break
							end
							t1 += 1
						end
						if t1 == 7 then
							t0 = 0
							mem64[stack + frame.saw_b3] = t0
							a0 = s_tok
							a0 += 7
							a1 = mem64[stack + frame.tok_end]
							a1 -= a0
							addr_stack @a2, frame.tmp_in
							a2 += Dep0BuildInput.blake3
							invoke _dep0_parse_hex32
							if r0 ~= 0 then
								addr_stack @a0, frame.tmp_in
								a0 += Dep0BuildInput.blake3
								t0 = mem64[a0]
								t1 = mem64[a0 + 8]
								t0 |= t1
								t1 = mem64[a0 + 16]
								t0 |= t1
								t1 = mem64[a0 + 24]
								t0 |= t1
								if t0 ~= 0 then
									t1 = 1
									mem64[stack + frame.saw_b3] = t1
								end
							end
						end
					end
					.shp_in_nx:
					s_tok = mem64[stack + frame.tok_end]
					goto .shp_in_tok
				end
			end

			.shp_next:
			s_cur = s_lend
			t0 = mem8[s_cur]
			if t0 == 10 then
				s_cur += 1
			end
			t0 = mem64[stack + frame.line_no]
			t0 += 1
			mem64[stack + frame.line_no] = t0
			goto .shp_line
			.shp_ret:
		end
		ret
	end
.s_hp_pfx:      byte "// @hydro-"
.s_hp_start:    byte "// @hydro-provenance v1"
.s_hp_end:      byte "// @hydro-provenance-end"
.s_hp_tool:     byte "// @hydro-tool "
.s_hp_input:    byte "// @hydro-input "
.s_hp_k_commit: byte "commit="
.s_hp_k_b3:     byte "blake3="
.s_hp_err_tool_b3: byte "@hydro-tool has missing, malformed, or all-zero blake3 digest", 0
.s_hp_err_in_b3:   byte "@hydro-input has missing, malformed, or all-zero blake3 digest", 0

align 4
// _dep0_read_stdlib_merkle(a0=out32)
// Reads stdlib_merkle from <ST_STD_DIR>/manifest.toml when available; zeroes out32 otherwise.
_dep0_read_stdlib_merkle:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_out @ abi.s0, s_cur @ abi.s1, s_end @ abi.s2, s_vs @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_out = a0
			t0 = 0
			t1 = 0
			while t0 <u 32 do
				mem64[s_out + t0] = t1
				t0 += 8
			end
			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 == 0 then
				goto .rsmk_ret
			end
			addr.near @a1, .s_man_toml
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				goto .rsmk_ret
			end
			s_cur = r0
			s_end = r0
			s_end += r1
			.rsmk_line:
			if s_cur >=u s_end then
				goto .rsmk_ret
			end
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end
			t0 = s_end
			t0 -= s_cur
			if t0 >=u 13 then
				addr.near @a0, .s_key_merkle
				t1 = 0
				while t1 <u 13 do
					a1 = mem8[s_cur + t1]
					a2 = mem8[a0 + t1]
					if a1 ~= a2 then
						break
					end
					t1 += 1
				end
				if t1 == 13 then
					s_vs = s_cur
					s_vs += 13
					while s_vs <u s_end do
						t0 = mem8[s_vs]
						if t0 ~= ' ' then
							if t0 ~= 9 then
								break
							end
						end
						s_vs += 1
					end
					if s_vs <u s_end then
						t0 = mem8[s_vs]
						if t0 == '=' then
							s_vs += 1
							while s_vs <u s_end do
								t0 = mem8[s_vs]
								if t0 ~= ' ' then
									if t0 ~= 9 then
										break
									end
								end
								s_vs += 1
							end
							if s_vs <u s_end then
								t0 = mem8[s_vs]
								if t0 == '"' then
									s_vs += 1
									a0 = s_vs
									while a0 <u s_end do
										t0 = mem8[a0]
										if t0 == '"' then
											a1 = a0
											a1 -= s_vs
											a0 = s_vs
											a2 = s_out
											invoke _dep0_parse_hex32
											goto .rsmk_ret
										end
										if t0 == 10 then
											break
										end
										a0 += 1
									end
								end
							end
						end
					end
				end
			end
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				s_cur += 1
				if t0 == 10 then
					break
				end
			end
			goto .rsmk_line
			.rsmk_ret:
		end
		ret
	end
.s_man_toml:   byte "manifest.toml", 0
.s_key_merkle: byte "stdlib_merkle"

align 4
// _dep0_sort_inputs(a0=Dep0BuildInput*, a1=count) — ascending ASCII sort by logical path
_dep0_sort_inputs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_arr @ abi.s0, s_cnt @ abi.s1, s_i @ abi.s2, s_j @ abi.s3, s_pa @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_arr = a0
			s_cnt = a1
			s_i = 1
			while s_i <u s_cnt do
				s_j = s_i
				while s_j >u 0 do
					t0 = s_j
					t0 -= 1
					t1 = Dep0BuildInput.SIZE
					t0 *= t1
					s_pa = s_arr
					s_pa += t0
					a0 = mem64[s_pa + Dep0BuildInput.path]
					a1 = mem64[s_pa + Dep0BuildInput.SIZE + Dep0BuildInput.path]
					invoke sys.strcmp
					if r0 <=s 0 then
						break
					end
					a0 = 0
					while a0 <u Dep0BuildInput.SIZE do
						t0 = mem64[s_pa + a0]
						a1 = a0
						a1 += Dep0BuildInput.SIZE
						t1 = mem64[s_pa + a1]
						mem64[s_pa + a0] = t1
						mem64[s_pa + a1] = t0
						a0 += 8
					end
					s_j -= 1
				end
				s_i += 1
			end
		end
		ret
	end

align 4
// _dep0_sort_defs(a0=Dep0BuildDef*, a1=count) — ascending ASCII sort by define name
_dep0_sort_defs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_arr @ abi.s0, s_cnt @ abi.s1, s_i @ abi.s2, s_j @ abi.s3, s_pa @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_arr = a0
			s_cnt = a1
			s_i = 1
			while s_i <u s_cnt do
				s_j = s_i
				while s_j >u 0 do
					t0 = s_j
					t0 -= 1
					t1 = Dep0BuildDef.SIZE
					t0 *= t1
					s_pa = s_arr
					s_pa += t0
					a0 = mem64[s_pa + Dep0BuildDef.name]
					a1 = mem64[s_pa + Dep0BuildDef.SIZE + Dep0BuildDef.name]
					invoke sys.strcmp
					if r0 <=s 0 then
						break
					end
					a0 = 0
					while a0 <u Dep0BuildDef.SIZE do
						t0 = mem64[s_pa + a0]
						a1 = a0
						a1 += Dep0BuildDef.SIZE
						t1 = mem64[s_pa + a1]
						mem64[s_pa + a0] = t1
						mem64[s_pa + a1] = t0
						a0 += 8
					end
					s_j -= 1
				end
				s_i += 1
			end
		end
		ret
	end

align 4
// build_dep0_payload(a0=gctx, a1=isa_mask) -> (r0=dep0_buf, r1=dep0_len)
build_dep0_payload:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_gctx @ abi.s0, s_buf @ abi.s1, s_i @ abi.s2, s_cnt @ abi.s3, s_ptr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(isa_mask: u64, surv_mods: u64, defs: u64, def_cnt: u64, in_off: u64, def_off: u64, str_off: u64, str_len: u64, cap_off: u64, cap_len: u64, cap_files: u64, cap_raw_sz: u64, cap_comp_buf: u64, cap_comp_sz: u64, total_sz: u64, flags: u64, cur_str: u64, cur_raw: u64, raw_buf: u64, bstate: u8[Dep0BuildState.SIZE], tmp_in: u8[Dep0BuildInput.SIZE], b3ctx: u8[blake3.Blake3Ctx.SIZE], rtuple: u8[32], dtuple: u8[16]), align 16
			s_gctx = a0
			mem64[stack + frame.isa_mask] = a1

			// Zero Dep0BuildState
			addr_stack @a0, frame.bstate
			t0 = 0
			t1 = 0
			while t0 <u Dep0BuildState.SIZE do
				mem64[a0 + t0] = t1
				t0 += 8
			end

			// Precompute normalized absolute directories for std, proj_root, and root file dir
			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 ~= 0 then
				invoke _dep0_to_abs
				mem64[stack + frame.bstate + Dep0BuildState.std_abs] = r0
			end
			a0 = mem64[state + sapphire.ST_PROJ_ROOT]
			if a0 ~= 0 then
				invoke _dep0_to_abs
				mem64[stack + frame.bstate + Dep0BuildState.proj_abs] = r0
			end
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if t0 >u 0 then
				a0 = 0
				invoke core.mod_ptr
				s_ptr = mem64[r0 + sapphire.MOD_PATH]
				a0 = s_ptr
				invoke sys.path_dirname
				mem64[stack + frame.bstate + Dep0BuildState.root_fs] = r0
				a0 = s_ptr
				invoke _dep0_to_abs
				a0 := r0
				invoke sys.path_dirname
				mem64[stack + frame.bstate + Dep0BuildState.root_abs] = r0
			end

			// 1. Compute SURVIVED_PRUNE bitmap over ST_MODS[0..ST_MOD_LEN)
			s_cnt = mem64[state + sapphire.ST_MOD_LEN]
			t0 = 0
			mem64[stack + frame.surv_mods] = t0
			if s_cnt >u 0 then
				a0 = s_cnt
				invoke sys.alloc
				mem64[stack + frame.surv_mods] = r0
				t1 = mem64[state + sapphire.ST_GC_PRUNED]
				if t1 == 0 then
					t1 = 1
				else
					t1 = 0
				end
				t0 = 0
				while t0 <u s_cnt do
					mem8[r0 + t0] = t1
					t0 += 1
				end
				t1 = mem64[state + sapphire.ST_GC_PRUNED]
				if t1 ~= 0 then
					s_i = 0
					t0 = mem64[state + sapphire.ST_STMT_LEN]
					while s_i <s t0 do
						a0 = s_i
						invoke core.stmt_ptr
						a1 = mem64[r0 + sapphire.SN_MOD]
						if a1 <u s_cnt then
							a2 = mem64[stack + frame.surv_mods]
							t1 = 1
							mem8[a2 + a1] = t1
						end
						s_i += 1
						t0 = mem64[state + sapphire.ST_STMT_LEN]
					end
				end
			end

			// 2. Collect all loaded Modules + parse any // @hydro-provenance v1 blocks
			s_i = 0
			while s_i <u s_cnt do
				a0 = s_i
				invoke core.mod_ptr
				s_ptr = r0

				// Zero tmp_in
				addr_stack @a0, frame.tmp_in
				t0 = 0
				t1 = 0
				while t0 <u Dep0BuildInput.SIZE do
					mem64[a0 + t0] = t1
					t0 += 8
				end

				a0 = mem64[s_ptr + sapphire.MOD_PATH]
				addr_stack @a1, frame.bstate
				invoke _dep0_canon_logical
				mem64[stack + frame.tmp_in + Dep0BuildInput.path] = r0
				mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = r1
				a0 := r0
				invoke sys.strlen
				mem64[stack + frame.tmp_in + Dep0BuildInput.path_len] = r0

				a0 = mem64[s_ptr + sapphire.MOD_SRC]
				mem64[stack + frame.tmp_in + Dep0BuildInput.data] = a0
				if a0 ~= 0 then
					invoke sys.strlen
					mem64[stack + frame.tmp_in + Dep0BuildInput.data_len] = r0
				end

				// Hash exact module bytes with BLAKE3-256
				a0 = mem64[stack + frame.tmp_in + Dep0BuildInput.data]
				a1 = mem64[stack + frame.tmp_in + Dep0BuildInput.data_len]
				addr_stack @a2, frame.tmp_in
				a2 += Dep0BuildInput.blake3
				a3 = 32
				invoke blake3.hash

				// SemVer from Module.flags (bits 16..63 -> wire SemVer u64)
				t0 = mem64[s_ptr + sapphire.MOD_FLAGS]
				t1 = t0
				t1 &= sapphire.MODF_HAS_VER
				if t1 ~= 0 then
					t0 >>= 16
					mem64[stack + frame.tmp_in + Dep0BuildInput.ver] = t0
				end

				// SURVIVED_PRUNE flag
				a0 = mem64[stack + frame.surv_mods]
				t0 = mem8[a0 + s_i]
				if t0 ~= 0 then
					t0 = exe.DEP0_IN_F_SURVIVED_PRUNE
					mem64[stack + frame.tmp_in + Dep0BuildInput.flags] = t0
				end

				addr_stack @a0, frame.bstate
				addr_stack @a1, frame.tmp_in
				invoke _dep0_add_input

				s_i += 1
			end

			// 2b. Scan raw source of all loaded modules for Hydro provenance blocks (after all real modules are registered)
			s_i = 0
			while s_i <u s_cnt do
				a0 = s_i
				invoke core.mod_ptr
				a3 = mem64[r0 + sapphire.MOD_PATH]
				a1 = mem64[r0 + sapphire.MOD_SRC]
				a0 = mem64[stack + frame.surv_mods]
				t0 = mem8[a0 + s_i]
				a2 = 0
				if t0 ~= 0 then
					a2 = exe.DEP0_IN_F_SURVIVED_PRUNE
				end
				addr_stack @a0, frame.bstate
				invoke _dep0_scan_hydro_prov
				s_i += 1
			end

			// 3. Collect all incbin assets recorded in ST_INCBINS
			s_cnt = mem64[state + sapphire.ST_INCBIN_LEN]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t0 <<= 5
				s_ptr = mem64[state + sapphire.ST_INCBINS]
				s_ptr += t0

				addr_stack @a0, frame.tmp_in
				t0 = 0
				t1 = 0
				while t0 <u Dep0BuildInput.SIZE do
					mem64[a0 + t0] = t1
					t0 += 8
				end

				a0 = mem64[s_ptr + sapphire.IB_PATH]
				addr_stack @a1, frame.bstate
				invoke _dep0_canon_logical
				mem64[stack + frame.tmp_in + Dep0BuildInput.path] = r0
				t0 = exe.DEP0_KIND_INCBIN
				mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = t0
				a0 := r0
				invoke sys.strlen
				mem64[stack + frame.tmp_in + Dep0BuildInput.path_len] = r0

				t0 = mem64[s_ptr + sapphire.IB_DATA]
				t1 = mem64[s_ptr + sapphire.IB_LEN]
				mem64[stack + frame.tmp_in + Dep0BuildInput.data] = t0
				mem64[stack + frame.tmp_in + Dep0BuildInput.data_len] = t1

				a0 = t0
				a1 = t1
				addr_stack @a2, frame.tmp_in
				a2 += Dep0BuildInput.blake3
				a3 = 32
				invoke blake3.hash

				// Determine SURVIVED_PRUNE for this incbin
				t0 = mem64[state + sapphire.ST_GC_PRUNED]
				if t0 == 0 then
					t0 = exe.DEP0_IN_F_SURVIVED_PRUNE
					mem64[stack + frame.tmp_in + Dep0BuildInput.flags] = t0
				else
					// Check if any surviving STMT_DATA references IB_DATA
					a1 = 0
					a2 = mem64[state + sapphire.ST_STMT_LEN]
					while a1 <s a2 do
						mem64[stack + frame.cur_raw] = a1
						a0 = a1
						invoke core.stmt_ptr
						t0:32 = mem32[r0 + sapphire.SN_KIND]
						if t0 == sapphire.STMT_DATA then
							t0 = mem64[r0 + sapphire.SN_ARG1]
							if t0 == 1 then
								a0 = mem64[r0 + sapphire.SN_ARG2]
								if a0 ~= 0 then
									t0 = mem64[a0 + sapphire.DI_PTR]
									t1 = mem64[s_ptr + sapphire.IB_DATA]
									if t0 == t1 then
										t0 = exe.DEP0_IN_F_SURVIVED_PRUNE
										mem64[stack + frame.tmp_in + Dep0BuildInput.flags] = t0
										break
									end
								end
							end
						end
						a1 = mem64[stack + frame.cur_raw]
						a1 += 1
						a2 = mem64[state + sapphire.ST_STMT_LEN]
					end
				end

				addr_stack @a0, frame.bstate
				addr_stack @a1, frame.tmp_in
				invoke _dep0_add_input
				s_i += 1
			end

			// 3b. Collect dynamic library dependencies (import_lib -> DEP0_KIND_EXE_LIB)
			s_cnt = mem64[state + sapphire.ST_LIB_IMP_LEN]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = core.LI_SIZE
				t0 *= t1
				s_ptr = mem64[state + sapphire.ST_LIB_IMPS]
				s_ptr += t0

				addr_stack @a0, frame.tmp_in
				t0 = 0
				t1 = 0
				while t0 <u Dep0BuildInput.SIZE do
					mem64[a0 + t0] = t1
					t0 += 8
				end

				a0 = mem64[s_ptr + core.LI_LEN]
				a0 += 5
				invoke sys.alloc
				s_buf = r0
				t0 = 'l'
				mem8[s_buf + 0] = t0
				t0 = 'i'
				mem8[s_buf + 1] = t0
				t0 = 'b'
				mem8[s_buf + 2] = t0
				t0 = ':'
				mem8[s_buf + 3] = t0
				a1 = mem64[s_ptr + core.LI_ID]
				a2 = mem64[s_ptr + core.LI_LEN]
				t0 = 0
				while t0 <u a2 do
					t1 = mem8[a1 + t0]
					a0 = t0
					a0 += 4
					mem8[s_buf + a0] = t1
					t0 += 1
				end
				a0 = a2
				a0 += 4
				t0 = 0
				mem8[s_buf + a0] = t0

				mem64[stack + frame.tmp_in + Dep0BuildInput.path] = s_buf
				mem64[stack + frame.tmp_in + Dep0BuildInput.path_len] = a0
				t0 = exe.DEP0_KIND_EXE_LIB
				mem64[stack + frame.tmp_in + Dep0BuildInput.kind] = t0
				t0 = exe.DEP0_IN_F_SURVIVED_PRUNE
				mem64[stack + frame.tmp_in + Dep0BuildInput.flags] = t0
				t0 = mem64[s_ptr + core.LI_REQ_VER]
				mem64[stack + frame.tmp_in + Dep0BuildInput.ver] = t0

				addr_stack @a0, frame.bstate
				addr_stack @a1, frame.tmp_in
				invoke _dep0_add_input
				s_i += 1
			end

			// 4. Sort inputs strictly ascending by canonical logical path
			a0 = mem64[stack + frame.bstate + Dep0BuildState.items]
			a1 = mem64[stack + frame.bstate + Dep0BuildState.count]
			invoke _dep0_sort_inputs

			// 5. Collect and sort CLI defines canonically by name
			s_cnt = mem64[state + sapphire.ST_CLI_DEF_LEN]
			mem64[stack + frame.def_cnt] = s_cnt
			t0 = 0
			mem64[stack + frame.defs] = t0
			if s_cnt >u 0 then
				a0 = s_cnt
				t1 = Dep0BuildDef.SIZE
				a0 *= t1
				invoke sys.alloc
				mem64[stack + frame.defs] = r0
				s_i = 0
				while s_i <u s_cnt do
					t0 = s_i
					t1 = 24
					t0 *= t1
					a1 = mem64[state + sapphire.ST_CLI_DEFS]
					a1 += t0
					s_ptr = mem64[stack + frame.defs]
					s_ptr += t0
					a0 = mem64[a1]
					mem64[s_ptr + Dep0BuildDef.name] = a0
					t1 = mem64[a1 + 8]
					mem64[s_ptr + Dep0BuildDef.val] = t1
					invoke sys.strlen
					mem64[s_ptr + Dep0BuildDef.name_len] = r0
					s_i += 1
				end
				a0 = mem64[stack + frame.defs]
				a1 = s_cnt
				invoke _dep0_sort_defs
			end

			// 6. Compute string pool size and section offsets inside DEP0
			t0 = 0
			mem64[stack + frame.str_len] = t0
			s_cnt = mem64[stack + frame.bstate + Dep0BuildState.count]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Dep0BuildInput.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.bstate + Dep0BuildState.items]
				s_ptr += t0
				t0 = mem64[s_ptr + Dep0BuildInput.path_len]
				t1 = mem64[stack + frame.str_len]
				t1 += t0
				mem64[stack + frame.str_len] = t1
				s_i += 1
			end
			s_cnt = mem64[stack + frame.def_cnt]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Dep0BuildDef.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.defs]
				s_ptr += t0
				t0 = mem64[s_ptr + Dep0BuildDef.name_len]
				t1 = mem64[stack + frame.str_len]
				t1 += t0
				mem64[stack + frame.str_len] = t1
				s_i += 1
			end

			movi @t0, exe.Dep0Header.SIZE
			s_cnt = mem64[stack + frame.bstate + Dep0BuildState.count]
			if s_cnt ~= 0 then
				mem64[stack + frame.in_off] = t0
				t1 = s_cnt
				t1 <<= 5
				a0 = s_cnt
				a0 <<= 4
				t1 += a0                            // s_cnt * 48
				t0 += t1
			else
				t1 = 0
				mem64[stack + frame.in_off] = t1
			end
			t0 += 7
			t0 &= ~7
			s_cnt = mem64[stack + frame.def_cnt]
			if s_cnt ~= 0 then
				mem64[stack + frame.def_off] = t0
				t1 = s_cnt
				t1 <<= 4                            // s_cnt * 16
				t0 += t1
			else
				t1 = 0
				mem64[stack + frame.def_off] = t1
			end
			t1 = mem64[stack + frame.str_len]
			if t1 ~= 0 then
				mem64[stack + frame.str_off] = t0
				t0 += t1
			else
				t1 = 0
				mem64[stack + frame.str_off] = t1
			end
			mem64[stack + frame.total_sz] = t0

			// 7. Compute Dep0Header.flags (before optional src_capsule)
			a0 = 0
			t0 = mem64[state + sapphire.ST_GC_PRUNED]
			if t0 ~= 0 then
				a0 |= exe.DEP0_F_PRUNED
			end
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_NO_SIMD
			if t0 ~= 0 then
				a0 |= exe.DEP0_F_NO_SIMD
			end
			t0 = mem64[s_gctx + GC_IS_PIC]
			if t0 ~= 0 then
				a0 |= exe.DEP0_F_PIC
			end
			t0 = mem64[stack + frame.bstate + Dep0BuildState.has_hydro]
			if t0 ~= 0 then
				a0 |= exe.DEP0_F_HAS_HYDRO
			end
			mem64[stack + frame.flags] = a0

			// 8. Optional --embed-source LZ4 Capsule ("RBY1")
			t0 = 0
			mem64[stack + frame.cap_off] = t0
			mem64[stack + frame.cap_len] = t0
			mem64[stack + frame.cap_files] = t0
			mem64[stack + frame.cap_raw_sz] = t0
			mem64[stack + frame.cap_comp_buf] = t0
			mem64[stack + frame.cap_comp_sz] = t0

			t0 = mem64[state + sapphire.ST_EMBED_SRC]
			if t0 ~= 0 then
				// Pass 8a: resolve readable .hydro files & measure raw stream size
				s_cnt = mem64[stack + frame.bstate + Dep0BuildState.count]
				s_i = 0
				while s_i <u s_cnt do
					t0 = s_i
					t1 = Dep0BuildInput.SIZE
					t0 *= t1
					s_ptr = mem64[stack + frame.bstate + Dep0BuildState.items]
					s_ptr += t0
					t0 = mem64[s_ptr + Dep0BuildInput.kind]
					if t0 ~= exe.DEP0_KIND_STD then
						t1 = mem64[s_ptr + Dep0BuildInput.data]
						if t1 == 0 then
							if t0 == exe.DEP0_KIND_HYDRO then
								a0 = mem64[stack + frame.bstate + Dep0BuildState.root_fs]
								if a0 ~= 0 then
									a1 = mem64[s_ptr + Dep0BuildInput.path]
									invoke sys.path_join
									a0 := r0
									invoke sys.read_file
									if r0 ~= 0 then
										mem64[s_ptr + Dep0BuildInput.data] = r0
										mem64[s_ptr + Dep0BuildInput.data_len] = r1
									end
								end
								t1 = mem64[s_ptr + Dep0BuildInput.data]
								if t1 == 0 then
									a0 = mem64[state + sapphire.ST_PROJ_ROOT]
									if a0 ~= 0 then
										a1 = mem64[s_ptr + Dep0BuildInput.path]
										invoke sys.path_join
										a0 := r0
										invoke sys.read_file
										if r0 ~= 0 then
											mem64[s_ptr + Dep0BuildInput.data] = r0
											mem64[s_ptr + Dep0BuildInput.data_len] = r1
										end
									end
								end
							end
						end
						t1 = mem64[s_ptr + Dep0BuildInput.data]
						if t1 ~= 0 then
							t0 = mem64[stack + frame.cap_files]
							t0 += 1
							mem64[stack + frame.cap_files] = t0
							t0 = mem64[stack + frame.cap_raw_sz]
							t0 += 6
							t1 = mem64[s_ptr + Dep0BuildInput.path_len]
							t0 += t1
							t1 = mem64[s_ptr + Dep0BuildInput.data_len]
							t0 += t1
							mem64[stack + frame.cap_raw_sz] = t0
						end
					end
					s_i += 1
				end

				// Pass 8b: pack raw stream (u16 path_len, u32 content_len, path, content)
				t0 = mem64[stack + frame.cap_raw_sz]
				if t0 >u 0 then
					a0 = t0
					invoke sys.alloc
					mem64[stack + frame.raw_buf] = r0
				else
					t1 = 0
					mem64[stack + frame.raw_buf] = t1
				end
				t0 = 0
				mem64[stack + frame.cur_raw] = t0
				s_cnt = mem64[stack + frame.bstate + Dep0BuildState.count]
				s_i = 0
				while s_i <u s_cnt do
					t0 = s_i
					t1 = Dep0BuildInput.SIZE
					t0 *= t1
					s_ptr = mem64[stack + frame.bstate + Dep0BuildState.items]
					s_ptr += t0
					t0 = mem64[s_ptr + Dep0BuildInput.kind]
					if t0 ~= exe.DEP0_KIND_STD then
						a2 = mem64[s_ptr + Dep0BuildInput.data]
						if a2 ~= 0 then
							a0 = mem64[stack + frame.raw_buf]
							a1 = mem64[stack + frame.cur_raw]
							a0 += a1
							t0 = mem64[s_ptr + Dep0BuildInput.path_len]
							mem16[a0] = t0:32
							t1 = mem64[s_ptr + Dep0BuildInput.data_len]
							mem32[a0 + 2] = t1:32
							a0 += 6
							a3 = mem64[s_ptr + Dep0BuildInput.path]
							a4 = 0
							while a4 <u t0 do
								a5 = mem8[a3 + a4]
								mem8[a0 + a4] = a5
								a4 += 1
							end
							a0 += t0
							a4 = 0
							while a4 <u t1 do
								a5 = mem8[a2 + a4]
								mem8[a0 + a4] = a5
								a4 += 1
							end
							a1 += 6
							a1 += t0
							a1 += t1
							mem64[stack + frame.cur_raw] = a1
						end
					end
					s_i += 1
				end

				// Pass 8c: LZ4 compress using caller-owned 4096-byte scratch table
				a0 = mem64[stack + frame.cap_raw_sz]
				invoke lz4.compress_bound
				s_cnt = r0                          // dst_cap
				a0 = s_cnt
				invoke sys.alloc
				mem64[stack + frame.cap_comp_buf] = r0
				movi @a0, lz4.LZ4_SCRATCH_BYTES
				invoke sys.alloc
				a4 := r0
				a0 = mem64[stack + frame.raw_buf]
				a1 = mem64[stack + frame.cap_raw_sz]
				a2 = mem64[stack + frame.cap_comp_buf]
				a3 = s_cnt
				invoke lz4.compress
				if r1 ~= 0 then
					mem64[stack + frame.cap_comp_sz] = r0
					t0 = mem64[stack + frame.total_sz]
					t0 += 7
					t0 &= ~7                        // 8-byte aligned src_capsule_off
					t1 = r0
					t1 += exe.Dep0CapsuleHeader.SIZE
					a0 = t0
					a0 += t1
					movi @a1, exe.EXE_MAX_DEP0_BYTES
					if a0 <=u a1 then
						mem64[stack + frame.cap_off] = t0
						mem64[stack + frame.cap_len] = t1
						mem64[stack + frame.total_sz] = a0
						t0 = mem64[stack + frame.flags]
						t0 |= exe.DEP0_F_HAS_SRC_CAPSULE
						mem64[stack + frame.flags] = t0
					end
				end
			end

			// 9. Allocate zero-initialized final DEP0 buffer
			a0 = mem64[stack + frame.total_sz]
			invoke sys.alloc
			s_buf = r0
			a1 = mem64[stack + frame.total_sz]
			t0 = 0
			t1 = 0
			while t0 <u a1 do
				mem8[s_buf + t0] = t1
				t0 += 1
			end

			// 10. Populate Dep0Header (272 bytes)
			t0 = exe.DEP0_VERSION
			mem16[s_buf + exe.Dep0Header.version] = t0:32
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = EXE_ARCH_ARM64
			else
				t1 = EXE_ARCH_X64
			end
			mem8[s_buf + exe.Dep0Header.arch] = t1
			t0 = mem64[state + sapphire.ST_ABI]
			mem8[s_buf + exe.Dep0Header.abi_id] = t0
			t0 = mem64[stack + frame.flags]
			mem32[s_buf + exe.Dep0Header.flags] = t0:32

			// sapphire_ver (0, 1, 0, 0) & sapphire_commit ("dev")
			t0 = sapphire.SAPPHIRE_VER_MAJOR
			mem16[s_buf + exe.Dep0Header.sapphire_ver + 0] = t0:32
			t0 = sapphire.SAPPHIRE_VER_MINOR
			mem16[s_buf + exe.Dep0Header.sapphire_ver + 2] = t0:32
			t0 = sapphire.SAPPHIRE_VER_PATCH
			mem16[s_buf + exe.Dep0Header.sapphire_ver + 4] = t0:32
			t0 = 0
			mem16[s_buf + exe.Dep0Header.sapphire_ver + 6] = t0:32
			t0 = 'd'
			mem8[s_buf + exe.Dep0Header.sapphire_commit + 0] = t0
			t0 = 'e'
			mem8[s_buf + exe.Dep0Header.sapphire_commit + 1] = t0
			t0 = 'v'
			mem8[s_buf + exe.Dep0Header.sapphire_commit + 2] = t0

			// sapphire_blake3 (hash executing binary if readlink_exe available, else zeros)
			invoke sys.readlink_exe
			if r0 ~= 0 then
				a0 := r0
				invoke sys.read_file
				if r0 ~= 0 then
					a0 := r0
					a1 := r1
					a2 = s_buf
					a2 += exe.Dep0Header.sapphire_blake3
					a3 = 32
					invoke blake3.hash
				end
			end

			// hydro_ver, hydro_commit, hydro_blake3
			t0 = mem64[stack + frame.bstate + Dep0BuildState.hydro_ver]
			mem64[s_buf + exe.Dep0Header.hydro_ver] = t0
			addr_stack @a0, frame.bstate
			a0 += Dep0BuildState.hydro_commit
			a1 = s_buf
			a1 += exe.Dep0Header.hydro_commit
			t0 = 0
			while t0 <u 16 do
				t1 = mem8[a0 + t0]
				mem8[a1 + t0] = t1
				t0 += 1
			end
			addr_stack @a0, frame.bstate
			a0 += Dep0BuildState.hydro_blake3
			a1 = s_buf
			a1 += exe.Dep0Header.hydro_blake3
			t0 = 0
			while t0 <u 32 do
				t1 = mem8[a0 + t0]
				mem8[a1 + t0] = t1
				t0 += 1
			end

			// org, stack_bytes (0), isa_mask_lo/hi
			t0 = mem64[state + sapphire.ST_HAS_ORG]
			if t0 ~= 0 then
				t1 = mem64[state + sapphire.ST_ORG]
			else
				t1 = 0
			end
			mem64[s_buf + exe.Dep0Header.org] = t1
			t0 = 0
			mem32[s_buf + exe.Dep0Header.stack_bytes] = t0:32
			t0 = mem64[stack + frame.isa_mask]
			mem32[s_buf + exe.Dep0Header.isa_mask_lo] = t0:32
			t0 >>= 32
			mem64[s_buf + exe.Dep0Header.isa_mask_hi] = t0

			// stdlib_merkle from std/manifest.toml
			a0 = s_buf
			a0 += exe.Dep0Header.stdlib_merkle
			invoke _dep0_read_stdlib_merkle

			// Table counts & offsets
			t0 = mem64[stack + frame.bstate + Dep0BuildState.count]
			mem32[s_buf + exe.Dep0Header.input_count] = t0:32
			t0 = mem64[stack + frame.def_cnt]
			mem32[s_buf + exe.Dep0Header.define_count] = t0:32
			t0 = mem64[stack + frame.in_off]
			mem32[s_buf + exe.Dep0Header.inputs_off] = t0:32
			t0 = mem64[stack + frame.def_off]
			mem32[s_buf + exe.Dep0Header.defines_off] = t0:32
			t0 = mem64[stack + frame.str_off]
			mem32[s_buf + exe.Dep0Header.strings_off] = t0:32
			t0 = mem64[stack + frame.str_len]
			mem32[s_buf + exe.Dep0Header.strings_len] = t0:32
			t0 = mem64[stack + frame.cap_off]
			mem32[s_buf + exe.Dep0Header.src_capsule_off] = t0:32
			t0 = mem64[stack + frame.cap_len]
			mem32[s_buf + exe.Dep0Header.src_capsule_len] = t0:32

			// 11. Emit Dep0Input[] + string pool entries
			t0 = 0
			mem64[stack + frame.cur_str] = t0
			s_cnt = mem64[stack + frame.bstate + Dep0BuildState.count]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Dep0BuildInput.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.bstate + Dep0BuildState.items]
				s_ptr += t0

				// Destination Dep0Input* at s_buf + in_off + s_i * 48
				a0 = s_i
				a0 <<= 5
				a1 = s_i
				a1 <<= 4
				a0 += a1
				t0 = mem64[stack + frame.in_off]
				a0 += t0
				a0 += s_buf

				a1 = mem64[stack + frame.cur_str]
				a2 = mem64[s_ptr + Dep0BuildInput.path_len]
				mem32[a0 + exe.Dep0Input.path_off] = a1:32
				mem16[a0 + exe.Dep0Input.path_len] = a2:32
				t0 = mem64[s_ptr + Dep0BuildInput.kind]
				mem8[a0 + exe.Dep0Input.kind] = t0
				t0 = mem64[s_ptr + Dep0BuildInput.flags]
				mem8[a0 + exe.Dep0Input.flags] = t0
				t0 = mem64[s_ptr + Dep0BuildInput.ver]
				mem64[a0 + exe.Dep0Input.ver] = t0
				a3 = s_ptr
				a3 += Dep0BuildInput.blake3
				a4 = a0
				a4 += exe.Dep0Input.blake3
				t0 = 0
				while t0 <u 32 do
					t1 = mem8[a3 + t0]
					mem8[a4 + t0] = t1
					t0 += 1
				end

				// Copy path bytes into string pool
				a3 = mem64[stack + frame.str_off]
				a3 += a1
				a3 += s_buf
				a4 = mem64[s_ptr + Dep0BuildInput.path]
				t0 = 0
				while t0 <u a2 do
					t1 = mem8[a4 + t0]
					mem8[a3 + t0] = t1
					t0 += 1
				end
				a1 += a2
				mem64[stack + frame.cur_str] = a1
				s_i += 1
			end

			// 12. Emit Dep0Define[] + string pool entries
			s_cnt = mem64[stack + frame.def_cnt]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Dep0BuildDef.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.defs]
				s_ptr += t0

				a0 = s_i
				a0 <<= 4
				t0 = mem64[stack + frame.def_off]
				a0 += t0
				a0 += s_buf

				a1 = mem64[stack + frame.cur_str]
				a2 = mem64[s_ptr + Dep0BuildDef.name_len]
				mem32[a0 + exe.Dep0Define.name_off] = a1:32
				mem16[a0 + exe.Dep0Define.name_len] = a2:32
				t0 = 1
				mem16[a0 + exe.Dep0Define.has_val] = t0:32
				t0 = mem64[s_ptr + Dep0BuildDef.val]
				mem64[a0 + exe.Dep0Define.val] = t0

				a3 = mem64[stack + frame.str_off]
				a3 += a1
				a3 += s_buf
				a4 = mem64[s_ptr + Dep0BuildDef.name]
				t0 = 0
				while t0 <u a2 do
					t1 = mem8[a4 + t0]
					mem8[a3 + t0] = t1
					t0 += 1
				end
				a1 += a2
				mem64[stack + frame.cur_str] = a1
				s_i += 1
			end

			// 13. Emit optional Dep0CapsuleHeader ("RBY1") + LZ4 compressed bytes
			t0 = mem64[stack + frame.cap_len]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.cap_off]
				a0 += s_buf
				movi @t0:32, exe.DEP0_CAPSULE_MAGIC
				mem32[a0 + exe.Dep0CapsuleHeader.magic] = t0:32
				t0 = mem64[stack + frame.cap_files]
				mem32[a0 + exe.Dep0CapsuleHeader.file_count] = t0:32
				t0 = mem64[stack + frame.cap_raw_sz]
				mem32[a0 + exe.Dep0CapsuleHeader.raw_bytes] = t0:32
				t0 = mem64[stack + frame.cap_comp_sz]
				mem32[a0 + exe.Dep0CapsuleHeader.comp_bytes] = t0:32
				a0 += exe.Dep0CapsuleHeader.SIZE
				a1 = mem64[stack + frame.cap_comp_buf]
				a2 = 0
				while a2 <u t0 do
					t1 = mem8[a1 + a2]
					mem8[a0 + a2] = t1
					a2 += 1
				end
			end

			// 14. Compute recipe_digest = BLAKE3-256(arch, abi_id, flags & ~HAS_SRC_CAPSULE, org, stack_bytes, isa_mask, sorted defines)
			addr_stack @a0, frame.b3ctx
			invoke blake3.init

			addr_stack @a1, frame.rtuple
			t0 = 0
			mem64[a1 + 0] = t0
			mem64[a1 + 8] = t0
			mem64[a1 + 16] = t0
			mem64[a1 + 24] = t0
			t0 = mem8[s_buf + exe.Dep0Header.arch]
			mem8[a1 + 0] = t0
			t0 = mem8[s_buf + exe.Dep0Header.abi_id]
			mem8[a1 + 1] = t0
			t0:32 = mem32[s_buf + exe.Dep0Header.flags]
			t1:32 = ~exe.DEP0_F_HAS_SRC_CAPSULE
			t0:32 &= t1:32
			mem32[a1 + 4] = t0:32
			t0 = mem64[s_buf + exe.Dep0Header.org]
			mem64[a1 + 8] = t0
			t0:32 = mem32[s_buf + exe.Dep0Header.stack_bytes]
			mem32[a1 + 16] = t0:32
			t0:32 = mem32[s_buf + exe.Dep0Header.isa_mask_lo]
			mem32[a1 + 20] = t0:32
			t0 = mem64[s_buf + exe.Dep0Header.isa_mask_hi]
			mem64[a1 + 24] = t0
			addr_stack @a0, frame.b3ctx
			a2 = 32
			invoke blake3.update

			s_cnt = mem64[stack + frame.def_cnt]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Dep0BuildDef.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.defs]
				s_ptr += t0
				addr_stack @a0, frame.b3ctx
				a1 = mem64[s_ptr + Dep0BuildDef.name]
				a2 = mem64[s_ptr + Dep0BuildDef.name_len]
				invoke blake3.update

				addr_stack @a1, frame.dtuple
				t0 = 0
				mem64[a1 + 0] = t0
				mem64[a1 + 8] = t0
				t0 = 1
				mem16[a1 + 2] = t0:32
				t0 = mem64[s_ptr + Dep0BuildDef.val]
				mem64[a1 + 8] = t0
				addr_stack @a0, frame.b3ctx
				a2 = 16
				invoke blake3.update
				s_i += 1
			end

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.recipe_digest
			a2 = 32
			invoke blake3.finish

			// 15. Compute inputs_merkle = BLAKE3-256(sapphire_ver || sapphire_blake3 || hydro_ver || hydro_blake3 || recipe_digest || sorted Dep0Input + paths)
			addr_stack @a0, frame.b3ctx
			invoke blake3.init

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.sapphire_ver
			a2 = 8
			invoke blake3.update

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.sapphire_blake3
			a2 = 32
			invoke blake3.update

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.hydro_ver
			a2 = 8
			invoke blake3.update

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.hydro_blake3
			a2 = 32
			invoke blake3.update

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.recipe_digest
			a2 = 32
			invoke blake3.update

			s_cnt = mem64[stack + frame.bstate + Dep0BuildState.count]
			s_i = 0
			while s_i <u s_cnt do
				a1 = s_i
				a1 <<= 5
				t0 = s_i
				t0 <<= 4
				a1 += t0
				t0 = mem64[stack + frame.in_off]
				a1 += t0
				a1 += s_buf
				s_ptr = a1
				addr_stack @a0, frame.b3ctx
				a2 = exe.Dep0Input.SIZE
				invoke blake3.update

				addr_stack @a0, frame.b3ctx
				a1:32 = mem32[s_ptr + exe.Dep0Input.path_off]
				t0 = mem64[stack + frame.str_off]
				a1 += t0
				a1 += s_buf
				a2 = mem16[s_ptr + exe.Dep0Input.path_len]
				invoke blake3.update
				s_i += 1
			end

			addr_stack @a0, frame.b3ctx
			a1 = s_buf
			a1 += exe.Dep0Header.inputs_merkle
			a2 = 32
			invoke blake3.finish

			r0 = s_buf
			r1 = mem64[stack + frame.total_sz]
		end
		ret
	end

// ============================================================================
// SYM0 Symbol Table & Contract Fingerprint Builder (Issue #95)
// ============================================================================

align 4
// _sym0_find_contract(a0=mod_idx, a1=sym_name) -> r0=ContractDecl*_or_0
_sym0_find_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_name @ abi.s1, s_i @ abi.s2, s_cnt @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_mod = a0
			s_name = a1
			s_cnt = mem64[state + sapphire.ST_CONTRACT_LEN]
			if s_name == 0 then
				r0 = 0
				goto .sfc_ret
			end
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = sapphire.CT_SIZE
				t0 *= t1
				s_cur = mem64[state + sapphire.ST_CONTRACTS]
				s_cur += t0
				t0 = mem64[s_cur + sapphire.CT_MOD]
				if t0 == s_mod then
					a0 = mem64[s_cur + sapphire.CT_NAME]
					a1 = s_name
					invoke sys.streq
					if r0 ~= 0 then
						r0 = s_cur
						goto .sfc_ret
					end
				end
				s_i += 1
			end
			r0 = 0
			.sfc_ret:
		end
		ret
	end

align 4
// _sym0_contract_hash(a0=ContractDecl*_or_0) -> r0=u64 (BLAKE3-64 over canonical ABI+contract tuple)
_sym0_contract_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ct @ abi.s0
		frame save abi.lr, abi.s0, locals(tuple: u8[88], out8: u8[8]), align 16
			s_ct = a0
			addr_stack @a1, frame.tuple
			t0 = 0
			t1 = 0
			while t0 <u 88 do
				mem64[a1 + t0] = t1
				t0 += 8
			end
			// Domain tag "SYM0CTV1" + target ST_ABI
			movi @t0, 0x31565443304d5953
			mem64[a1 + 0] = t0
			t0 = mem64[state + sapphire.ST_ABI]
			mem64[a1 + 8] = t0
			if s_ct ~= 0 then
				t0 = 1
				mem64[a1 + 16] = t0
				t0 = mem64[s_ct + sapphire.CT_IN_MASK]
				mem64[a1 + 24] = t0
				t0 = mem64[s_ct + sapphire.CT_IN_VEC]
				mem64[a1 + 32] = t0
				t0 = mem64[s_ct + sapphire.CT_OUT_MASK]
				mem64[a1 + 40] = t0
				t0 = mem64[s_ct + sapphire.CT_OUT_VEC]
				mem64[a1 + 48] = t0
				t0 = mem64[s_ct + sapphire.CT_CLOB_MASK]
				mem64[a1 + 56] = t0
				t0 = mem64[s_ct + sapphire.CT_CLOB_VEC]
				mem64[a1 + 64] = t0
				// Mask off stack_max presence and abstract callback marker so library & consumer signatures match identically
				t0 = mem64[s_ct + sapphire.CT_FLAGS]
				movi @t1, ~(sapphire.CT_FLG_HAS_SMAX | sapphire.CT_FLG_CALLBACK)
				t0 &= t1
				mem64[a1 + 72] = t0
				t0 = mem64[s_ct + sapphire.CT_STACK_NET]
				mem64[a1 + 80] = t0
			end
			addr_stack @a0, frame.tuple
			a1 = 88
			addr_stack @a2, frame.out8
			a3 = 8
			invoke blake3.hash
			r0 = mem64[stack + frame.out8]
		end
		ret
	end

align 4
// _sym0_resolve_lib_id() -> (r0=ptr, r1=len)
_sym0_resolve_lib_id:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_p @ abi.s0, s_base @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_p = mem64[state + sapphire.ST_EXE_LIB_ID]
			if s_p ~= 0 then
				a0 = s_p
				invoke sys.strlen
				r1 := r0
				r0 = s_p
				goto .srl_ret
			end
			t0 = mem64[state + sapphire.ST_MOD_LEN]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				goto .srl_ret
			end
			a0 = 0
			invoke core.mod_ptr
			s_p = mem64[r0 + sapphire.MOD_PATH]
			if s_p == 0 then
				r0 = 0
				r1 = 0
				goto .srl_ret
			end
			// Basename after last '/'
			s_base = s_p
			a0 = s_p
			t0 = mem8[a0]
			while t0 ~= 0 do
				if t0 == '/' then
					s_base = a0
					s_base += 1
				end
				a0 += 1
				t0 = mem8[a0]
			end
			a0 = s_base
			invoke sys.strlen
			// Strip trailing ".asm" (case-insensitive) if len > 4
			if r0 >u 4 then
				t0 = s_base
				t0 += r0
				t0 -= 4
				t1 = mem8[t0 + 0]
				if t1 == '.' then
					t1 = mem8[t0 + 1]
					t1 |= 0x20
					if t1 == 'a' then
						t1 = mem8[t0 + 2]
						t1 |= 0x20
						if t1 == 's' then
							t1 = mem8[t0 + 3]
							t1 |= 0x20
							if t1 == 'm' then
								r0 -= 4
							end
						end
					end
				end
			end
			r1 := r0
			r0 = s_base
			.srl_ret:
		end
		ret
	end

align 4
// build_sym0_payload(a0=gctx, a1=seg_va_ptr, a2=seg_msz_ptr, a3=seg_fsz_ptr, a4=img_base) -> (r0=sym0_buf_or_0, r1=sym0_len)
build_sym0_payload:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_gctx @ abi.s0, s_i @ abi.s1, s_cnt @ abi.s2, s_ptr @ abi.s3, s_buf @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seg_va: u64, seg_msz: u64, seg_fsz: u64, img_base: u64, is_lib: u64, lib_ptr: u64, lib_len: u64, lib_ver: u64, exp_buf: u64, exp_cnt: u64, imp_buf: u64, imp_cnt: u64, str_len: u64, exp_off: u64, imp_off: u64, str_off: u64, total_sz: u64, cur_str: u64, sym_p: u64, rva_v: u64, seg_k: u64, j_idx: u64, ct_p: u64), align 16
			s_gctx = a0
			mem64[stack + frame.seg_va] = a1
			mem64[stack + frame.seg_msz] = a2
			mem64[stack + frame.seg_fsz] = a3
			mem64[stack + frame.img_base] = a4

			t0 = mem64[state + sapphire.ST_EXE_IS_LIB]
			mem64[stack + frame.is_lib] = t0
			t1 = mem64[state + sapphire.ST_LIB_SLOT_LEN]
			if t0 == 0 then
				if t1 == 0 then
					r0 = 0
					r1 = 0
					goto .bs0_ret
				end
			end

			t0 = 0
			mem64[stack + frame.lib_ptr] = t0
			mem64[stack + frame.lib_len] = t0
			mem64[stack + frame.lib_ver] = t0
			mem64[stack + frame.exp_buf] = t0
			mem64[stack + frame.exp_cnt] = t0
			mem64[stack + frame.imp_buf] = t0
			mem64[stack + frame.imp_cnt] = t0
			mem64[stack + frame.str_len] = t0

			// 1. Collect library identity, version, and validated Sym0Export entries (when EXE_KIND_LIB)
			t0 = mem64[stack + frame.is_lib]
			if t0 ~= 0 then
				invoke _sym0_resolve_lib_id
				if r0 == 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_s0_libid
					invoke sys.diag_err
					r0 = 0
					r1 = 0
					goto .bs0_ret
				end
				if r1 == 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_s0_libid
					invoke sys.diag_err
					r0 = 0
					r1 = 0
					goto .bs0_ret
				end
				movi @t0, 65535
				if r1 >u t0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_s0_libid
					invoke sys.diag_err
					r0 = 0
					r1 = 0
					goto .bs0_ret
				end
				mem64[stack + frame.lib_ptr] = r0
				mem64[stack + frame.lib_len] = r1
				mem64[stack + frame.str_len] = r1

				a0 = 0
				invoke core.mod_ptr
				t0 = mem64[r0 + sapphire.MOD_FLAGS]
				t0 >>= 16
				mem64[stack + frame.lib_ver] = t0

				s_cnt = mem64[state + sapphire.ST_EXPORT_LEN]
				if s_cnt >u 0 then
					a0 = s_cnt
					t1 = Sym0BuildExp.SIZE
					a0 *= t1
					invoke sys.alloc
					mem64[stack + frame.exp_buf] = r0

					s_i = 0
					while s_i <u s_cnt do
						t0 = s_i
						t1 = sapphire.ED_SIZE
						t0 *= t1
						s_ptr = mem64[state + sapphire.ST_EXPORTS]
						s_ptr += t0

						// Deduplicate repeated export declarations of the same symbol name
						t0 = 0
						mem64[stack + frame.j_idx] = t0
						a4 = 0
						t1 = mem64[stack + frame.exp_cnt]
						while t0 <u t1 do
							a0 = t0
							a1 = Sym0BuildExp.SIZE
							a0 *= a1
							a1 = mem64[stack + frame.exp_buf]
							a0 += a1
							a0 = mem64[a0 + Sym0BuildExp.name]
							a1 = mem64[s_ptr + sapphire.ED_NAME]
							invoke sys.streq
							if r0 ~= 0 then
								a4 = 1
								break
							end
							t0 = mem64[stack + frame.j_idx]
							t0 += 1
							mem64[stack + frame.j_idx] = t0
							t1 = mem64[stack + frame.exp_cnt]
						end
						if a4 ~= 0 then
							s_i += 1
							continue
						end

						a0 = mem64[s_ptr + sapphire.ED_MOD]
						a1 = mem64[s_ptr + sapphire.ED_NAME]
						invoke core.find_ordinary_sym
						if r0 <s 0 then
							a0 = mem64[s_ptr + sapphire.ED_FILE]
							a1 = mem64[s_ptr + sapphire.ED_LINE]
							addr.near @a2, .m_s0_exp_undef
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end
						a0 := r0
						invoke core.resolve_alias_sym
						if r0 <s 0 then
							a0 = mem64[s_ptr + sapphire.ED_FILE]
							a1 = mem64[s_ptr + sapphire.ED_LINE]
							addr.near @a2, .m_s0_exp_undef
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end
						a0 := r0
						invoke core.sym_ptr
						mem64[stack + frame.sym_p] = r0
						t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
						if t0 == 0 then
							a0 = mem64[s_ptr + sapphire.ED_FILE]
							a1 = mem64[s_ptr + sapphire.ED_LINE]
							addr.near @a2, .m_s0_exp_undef
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end

						t0 = mem64[r0 + sapphire.SM_ADDR]
						t1 = mem64[stack + frame.img_base]
						t0 -= t1
						mem64[stack + frame.rva_v] = t0

						// Verify vaddr_rva lies strictly inside SEG_RX or SEG_RO
						t1 = 0
						mem64[stack + frame.seg_k] = t1
						a0 = 0
						a1 = mem64[s_gctx + GC_SEG_CNT]
						while a0 <u a1 do
							a2 = s_gctx
							a2 += GC_SEG_KIND
							a2 = mem64[a2 + a0 * 8]
							if a2 == EXE_SEG_RX then
								goto .bs0_chk_eb
							end
							if a2 == EXE_SEG_RO then
								.bs0_chk_eb:
								a3 = mem64[stack + frame.seg_va]
								a3 = mem64[a3 + a0 * 8]
								if t0 >=u a3 then
									a4 = mem64[stack + frame.seg_msz]
									a4 = mem64[a4 + a0 * 8]
									t1 = mem64[stack + frame.seg_fsz]
									t1 = mem64[t1 + a0 * 8]
									if t1 <u a4 then
										a4 = t1
									end
									a4 += a3
									if t0 <u a4 then
										mem64[stack + frame.seg_k] = a2
										break
									end
								end
							end
							a0 += 1
						end
						t0 = mem64[stack + frame.seg_k]
						if t0 == 0 then
							a0 = mem64[s_ptr + sapphire.ED_FILE]
							a1 = mem64[s_ptr + sapphire.ED_LINE]
							addr.near @a2, .m_s0_exp_seg
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end

						// Resolve contract and compute 64-bit fingerprint
						a0 = mem64[s_ptr + sapphire.ED_MOD]
						a1 = mem64[s_ptr + sapphire.ED_NAME]
						invoke _sym0_find_contract
						if r0 == 0 then
							t0 = mem64[stack + frame.sym_p]
							a0 = mem64[t0 + sapphire.SM_MOD]
							a1 = mem64[t0 + sapphire.SM_NAME]
							invoke _sym0_find_contract
						end
						a0 := r0
						invoke _sym0_contract_hash
						mem64[stack + frame.ct_p] = r0

						a0 = mem64[s_ptr + sapphire.ED_NAME]
						invoke sys.strlen
						if r0 == 0 then
							a0 = mem64[s_ptr + sapphire.ED_FILE]
							a1 = mem64[s_ptr + sapphire.ED_LINE]
							addr.near @a2, .m_s0_exp_undef
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end
						movi @t0, 65535
						if r0 >u t0 then
							a0 = mem64[s_ptr + sapphire.ED_FILE]
							a1 = mem64[s_ptr + sapphire.ED_LINE]
							addr.near @a2, .m_s0_exp_undef
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end

						t0 = mem64[stack + frame.exp_cnt]
						t1 = Sym0BuildExp.SIZE
						a1 = t0
						a1 *= t1
						a2 = mem64[stack + frame.exp_buf]
						a1 += a2
						t1 = mem64[s_ptr + sapphire.ED_NAME]
						mem64[a1 + Sym0BuildExp.name] = t1
						mem64[a1 + Sym0BuildExp.name_len] = r0
						t1 = mem64[stack + frame.seg_k]
						mem64[a1 + Sym0BuildExp.seg_kind] = t1
						t1 = mem64[stack + frame.rva_v]
						mem64[a1 + Sym0BuildExp.vaddr_rva] = t1
						t1 = mem64[stack + frame.ct_p]
						mem64[a1 + Sym0BuildExp.contract_hash] = t1

						t0 += 1
						mem64[stack + frame.exp_cnt] = t0
						t1 = mem64[stack + frame.str_len]
						t1 += r0
						mem64[stack + frame.str_len] = t1
						s_i += 1
					end
				end
			end

			// 2. Collect validated Sym0Import entries (when ST_LIB_SLOT_LEN > 0)
			s_cnt = mem64[state + sapphire.ST_LIB_SLOT_LEN]
			if s_cnt >u 0 then
				a0 = s_cnt
				t1 = Sym0BuildImp.SIZE
				a0 *= t1
				invoke sys.alloc
				mem64[stack + frame.imp_buf] = r0

				s_i = 0
				while s_i <u s_cnt do
					t0 = s_i
					t0 <<= 6
					s_ptr = mem64[state + sapphire.ST_LIB_SLOTS]
					s_ptr += t0

					a0 = mem64[s_ptr + core.LS_SLOT_SID]
					invoke core.sym_ptr
					mem64[stack + frame.sym_p] = r0
					t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
					if t0 == 0 then
						t1 = mem64[state + sapphire.ST_GC_PRUNED]
						if t1 ~= 0 then
							t1 = mem64[r0 + sapphire.SM_MOD]
							if t1 ~= 0 then
								a0 := t1
								invoke core.mod_ptr
								t1 = mem64[r0 + sapphire.MOD_FLAGS]
								t1 &= sapphire.MODF_UNIT
								if t1 == 0 then
									s_i += 1
									continue
								end
								r0 = mem64[stack + frame.sym_p]
							end
						end
						a0 = mem64[s_ptr + core.LS_FILE]
						a1 = mem64[s_ptr + core.LS_LINE]
						addr.near @a2, .m_s0_slot_undef
						invoke sys.diag_err
						r0 = 0
						r1 = 0
						goto .bs0_ret
					end

					t0 = mem64[r0 + sapphire.SM_ADDR]
					t1 = mem64[stack + frame.img_base]
					t0 -= t1
					mem64[stack + frame.rva_v] = t0

					// Verify 8-byte alignment and [slot_rva, slot_rva + 8) inside SEG_RO_REL
					t1 = t0
					t1 &= 7
					if t1 ~= 0 then
						a0 = mem64[s_ptr + core.LS_FILE]
						a1 = mem64[s_ptr + core.LS_LINE]
						addr.near @a2, .m_s0_slot_seg
						invoke sys.diag_err
						r0 = 0
						r1 = 0
						goto .bs0_ret
					end
					t1 = 0
					mem64[stack + frame.seg_k] = t1
					a0 = 0
					a1 = mem64[s_gctx + GC_SEG_CNT]
					while a0 <u a1 do
						a2 = s_gctx
						a2 += GC_SEG_KIND
						a2 = mem64[a2 + a0 * 8]
						if a2 == EXE_SEG_RO_REL then
							a3 = mem64[stack + frame.seg_va]
							a3 = mem64[a3 + a0 * 8]
							if t0 >=u a3 then
								a4 = mem64[stack + frame.seg_msz]
								a4 = mem64[a4 + a0 * 8]
								a4 += a3
								t1 = t0
								t1 += 8
								if t1 <=u a4 then
									mem64[stack + frame.seg_k] = a2
									break
								end
							end
						end
						a0 += 1
					end
					t0 = mem64[stack + frame.seg_k]
					if t0 == 0 then
						a0 = mem64[s_ptr + core.LS_FILE]
						a1 = mem64[s_ptr + core.LS_LINE]
						addr.near @a2, .m_s0_slot_seg
						invoke sys.diag_err
						r0 = 0
						r1 = 0
						goto .bs0_ret
					end

					// Resolve declared contract (explicit contract=<name> or default slot_label)
					a1 = mem64[s_ptr + core.LS_CT_NAME]
					if a1 ~= 0 then
						a0 = mem64[s_ptr + core.LS_MOD]
						invoke _sym0_find_contract
						if r0 == 0 then
							a0 = mem64[s_ptr + core.LS_FILE]
							a1 = mem64[s_ptr + core.LS_LINE]
							addr.near @a2, .m_s0_bad_ct
							invoke sys.diag_err
							r0 = 0
							r1 = 0
							goto .bs0_ret
						end
					else
						t0 = mem64[stack + frame.sym_p]
						a0 = mem64[s_ptr + core.LS_MOD]
						a1 = mem64[t0 + sapphire.SM_NAME]
						invoke _sym0_find_contract
					end
					a0 := r0
					invoke _sym0_contract_hash
					mem64[stack + frame.ct_p] = r0

					t0 = mem64[s_ptr + core.LS_LIB_IDX]
					t1 = core.LI_SIZE
					t0 *= t1
					a2 = mem64[state + sapphire.ST_LIB_IMPS]
					a2 += t0

					t0 = mem64[stack + frame.imp_cnt]
					t1 = Sym0BuildImp.SIZE
					a1 = t0
					a1 *= t1
					a3 = mem64[stack + frame.imp_buf]
					a1 += a3

					t1 = mem64[a2 + core.LI_ID]
					mem64[a1 + Sym0BuildImp.lib_id] = t1
					a3 = mem64[a2 + core.LI_LEN]
					mem64[a1 + Sym0BuildImp.lib_len] = a3
					t1 = mem64[s_ptr + core.LS_SYM_NAME]
					mem64[a1 + Sym0BuildImp.name] = t1
					a4 = mem64[s_ptr + core.LS_SYM_LEN]
					mem64[a1 + Sym0BuildImp.name_len] = a4
					t1 = mem64[a2 + core.LI_REQ_VER]
					mem64[a1 + Sym0BuildImp.req_ver] = t1
					t1 = mem64[stack + frame.rva_v]
					mem64[a1 + Sym0BuildImp.slot_rva] = t1
					t1 = mem64[stack + frame.ct_p]
					mem64[a1 + Sym0BuildImp.contract_hash] = t1

					t0 += 1
					mem64[stack + frame.imp_cnt] = t0
					t1 = mem64[stack + frame.str_len]
					t1 += a3
					t1 += a4
					mem64[stack + frame.str_len] = t1
					s_i += 1
				end
			end

			t0 = mem64[stack + frame.is_lib]
			t1 = mem64[stack + frame.imp_cnt]
			if t0 == 0 then
				if t1 == 0 then
					r0 = 0
					r1 = 0
					goto .bs0_ret
				end
			end

			// 3. Compute 8-byte-aligned SYM0 section offsets and total byte size
			movi @t0, exe.Sym0Header.SIZE
			s_cnt = mem64[stack + frame.exp_cnt]
			if s_cnt ~= 0 then
				mem64[stack + frame.exp_off] = t0
				t1 = s_cnt
				t1 <<= 4
				a0 = s_cnt
				a0 <<= 3
				t1 += a0                            // exp_cnt * 24
				t0 += t1
			else
				t1 = 0
				mem64[stack + frame.exp_off] = t1
			end
			s_cnt = mem64[stack + frame.imp_cnt]
			if s_cnt ~= 0 then
				mem64[stack + frame.imp_off] = t0
				t1 = s_cnt
				t1 <<= 5
				a0 = s_cnt
				a0 <<= 3
				t1 += a0                            // imp_cnt * 40
				t0 += t1
			else
				t1 = 0
				mem64[stack + frame.imp_off] = t1
			end
			t1 = mem64[stack + frame.str_len]
			if t1 ~= 0 then
				mem64[stack + frame.str_off] = t0
				t0 += t1
			else
				t1 = 0
				mem64[stack + frame.str_off] = t1
			end
			movi @t1, exe.EXE_CAP_SYM0
			if t0 >u t1 then
				a0 = 0
				a1 = 0
				addr.near @a2, .m_s0_cap
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .bs0_ret
			end
			mem64[stack + frame.total_sz] = t0

			// 4. Allocate zero-initialized SYM0 buffer
			a0 = t0
			invoke sys.alloc
			s_buf = r0
			a1 = mem64[stack + frame.total_sz]
			t0 = 0
			t1 = 0
			while t0 <u a1 do
				mem8[s_buf + t0] = t1
				t0 += 1
			end

			// 5. Populate Sym0Header (48 bytes)
			t0 = exe.SYM0_VERSION
			mem16[s_buf + exe.Sym0Header.version] = t0:32
			t0 = 0
			mem64[stack + frame.cur_str] = t0
			t1 = mem64[stack + frame.lib_len]
			if t1 ~= 0 then
				mem32[s_buf + exe.Sym0Header.lib_id_off] = t0:32
				mem16[s_buf + exe.Sym0Header.lib_id_len] = t1:32
				a0 = mem64[stack + frame.str_off]
				a0 += s_buf
				a1 = mem64[stack + frame.lib_ptr]
				a2 = 0
				while a2 <u t1 do
					a3 = mem8[a1 + a2]
					mem8[a0 + a2] = a3
					a2 += 1
				end
				mem64[stack + frame.cur_str] = t1
			end
			// Write lib_ver (8B at offset +0x0C) as 4 u16s for strict natural alignment
			t0 = mem64[stack + frame.lib_ver]
			mem16[s_buf + exe.Sym0Header.lib_ver + 0] = t0:32
			t0 >>= 16
			mem16[s_buf + exe.Sym0Header.lib_ver + 2] = t0:32
			t0 >>= 16
			mem16[s_buf + exe.Sym0Header.lib_ver + 4] = t0:32
			t0 = 0
			mem16[s_buf + exe.Sym0Header.lib_ver + 6] = t0:32

			t0 = mem64[stack + frame.exp_cnt]
			mem32[s_buf + exe.Sym0Header.export_count] = t0:32
			t0 = mem64[stack + frame.imp_cnt]
			mem32[s_buf + exe.Sym0Header.import_count] = t0:32
			t0 = mem64[stack + frame.exp_off]
			mem32[s_buf + exe.Sym0Header.exports_off] = t0:32
			t0 = mem64[stack + frame.imp_off]
			mem32[s_buf + exe.Sym0Header.imports_off] = t0:32
			t0 = mem64[stack + frame.str_off]
			mem32[s_buf + exe.Sym0Header.strings_off] = t0:32
			t0 = mem64[stack + frame.str_len]
			mem32[s_buf + exe.Sym0Header.strings_len] = t0:32

			// 6. Emit Sym0Export[] + export name strings
			s_cnt = mem64[stack + frame.exp_cnt]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Sym0BuildExp.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.exp_buf]
				s_ptr += t0

				a0 = s_i
				a0 <<= 4
				a1 = s_i
				a1 <<= 3
				a0 += a1
				t0 = mem64[stack + frame.exp_off]
				a0 += t0
				a0 += s_buf

				a1 = mem64[stack + frame.cur_str]
				a2 = mem64[s_ptr + Sym0BuildExp.name_len]
				mem32[a0 + exe.Sym0Export.name_off] = a1:32
				mem16[a0 + exe.Sym0Export.name_len] = a2:32
				t0 = mem64[s_ptr + Sym0BuildExp.seg_kind]
				mem8[a0 + exe.Sym0Export.seg_kind] = t0
				t0 = 0
				mem8[a0 + exe.Sym0Export._pad] = t0
				t0 = mem64[s_ptr + Sym0BuildExp.vaddr_rva]
				mem64[a0 + exe.Sym0Export.vaddr_rva] = t0
				t0 = mem64[s_ptr + Sym0BuildExp.contract_hash]
				mem64[a0 + exe.Sym0Export.contract_hash] = t0

				a3 = mem64[stack + frame.str_off]
				a3 += a1
				a3 += s_buf
				a4 = mem64[s_ptr + Sym0BuildExp.name]
				t0 = 0
				while t0 <u a2 do
					t1 = mem8[a4 + t0]
					mem8[a3 + t0] = t1
					t0 += 1
				end
				a1 += a2
				mem64[stack + frame.cur_str] = a1
				s_i += 1
			end

			// 7. Emit Sym0Import[] + (lib_id, sym_name) strings
			s_cnt = mem64[stack + frame.imp_cnt]
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t1 = Sym0BuildImp.SIZE
				t0 *= t1
				s_ptr = mem64[stack + frame.imp_buf]
				s_ptr += t0

				a0 = s_i
				a0 <<= 5
				a1 = s_i
				a1 <<= 3
				a0 += a1
				t0 = mem64[stack + frame.imp_off]
				a0 += t0
				a0 += s_buf

				// Copy lib_id string
				a1 = mem64[stack + frame.cur_str]
				a2 = mem64[s_ptr + Sym0BuildImp.lib_len]
				mem32[a0 + exe.Sym0Import.lib_off] = a1:32
				mem16[a0 + exe.Sym0Import.lib_len] = a2:32
				a3 = mem64[stack + frame.str_off]
				a3 += a1
				a3 += s_buf
				a4 = mem64[s_ptr + Sym0BuildImp.lib_id]
				t0 = 0
				while t0 <u a2 do
					t1 = mem8[a4 + t0]
					mem8[a3 + t0] = t1
					t0 += 1
				end
				a1 += a2

				// Copy symbol name string
				a2 = mem64[s_ptr + Sym0BuildImp.name_len]
				mem32[a0 + exe.Sym0Import.name_off] = a1:32
				mem16[a0 + exe.Sym0Import.name_len] = a2:32
				a3 = mem64[stack + frame.str_off]
				a3 += a1
				a3 += s_buf
				a4 = mem64[s_ptr + Sym0BuildImp.name]
				t0 = 0
				while t0 <u a2 do
					t1 = mem8[a4 + t0]
					mem8[a3 + t0] = t1
					t0 += 1
				end
				a1 += a2
				mem64[stack + frame.cur_str] = a1

				t0 = 0
				mem32[a0 + exe.Sym0Import._pad] = t0:32
				t0 = mem64[s_ptr + Sym0BuildImp.req_ver]
				mem64[a0 + exe.Sym0Import.req_ver] = t0
				t0 = mem64[s_ptr + Sym0BuildImp.slot_rva]
				mem64[a0 + exe.Sym0Import.slot_rva] = t0
				t0 = mem64[s_ptr + Sym0BuildImp.contract_hash]
				mem64[a0 + exe.Sym0Import.contract_hash] = t0
				s_i += 1
			end

			r0 = s_buf
			r1 = mem64[stack + frame.total_sz]
			.bs0_ret:
		end
		ret
	end
.m_s0_libid:      byte "EXE_KIND_LIB requires a valid non-empty library_id", 0
.m_s0_exp_undef:  byte "EXE_KIND_LIB 'export' symbol is undefined or not placed", 0
.m_s0_exp_seg:    byte "EXE_KIND_LIB 'export' symbol must reside in SEG_RX or SEG_RO (exports in SEG_RW or SEG_RO_REL are forbidden)", 0
.m_s0_slot_undef: byte "'import_sym' slot label was not placed in an emitted relro region", 0
.m_s0_slot_seg:   byte "'import_sym' slot must be 8-byte aligned inside a SEG_RO_REL (relro) segment", 0
.m_s0_bad_ct:     byte "unknown contract name referenced in 'import_sym'", 0
.m_s0_cap:        byte "EXE1 SYM0 payload exceeds 1 MiB maximum size cap", 0

align 4
// finalize_image()
finalize_image:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let gctx @ abi.s0, old_buf @ abi.s1, old_len @ abi.s2, new_buf @ abi.s3, cur_fo @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seg_cnt: u64, img_base: u64, img_span: u64, entry_rva: u64, isa_mask: u64, ext_cnt: u64, seg_end_fo: u64, total_va: u64, dbg_name: u64, dbg_nlen: u64, idx: u64, dep0_buf: u64, dep0_len: u64, sym0_buf: u64, sym0_len: u64, seg_va: u64[4], seg_msz: u64[4], seg_fo: u64[4], seg_fsz: u64[4], ext_tags: u64[8], ext_fo: u64[8], ext_sz: u64[8], dbg_id: u8[32]), align 16
			gctx = mem64[state + sapphire.ST_EXE_CTX]
			if gctx == 0 then
				goto .fg_ret
			end
			old_buf = mem64[state + sapphire.ST_OUT_BUF]
			old_len = mem64[state + sapphire.ST_OUT_LEN]
			t0 = mem64[state + sapphire.ST_ORG]
			mem64[stack + frame.img_base] = t0
			t0 = mem64[gctx + GC_SEG_CNT]
			mem64[stack + frame.seg_cnt] = t0
			mem64[stack + frame.total_va] = old_len

			// Scan statements for max virtual end (covers trailing NOBITS reserves)
			t0 = mem64[state + sapphire.ST_STMT_LEN]
			a1 = 0
			while a1 <s t0 do
				mem64[stack + frame.idx] = a1
				a0 = a1
				invoke core.stmt_ptr
				t1 = mem64[r0 + sapphire.SN_OFFSET]
				a2 = mem64[r0 + sapphire.SN_SIZE_B]
				t1 += a2
				a3 = mem64[stack + frame.total_va]
				if t1 >u a3 then
					mem64[stack + frame.total_va] = t1
				end
				a1 = mem64[stack + frame.idx]
				a1 += 1
				t0 = mem64[state + sapphire.ST_STMT_LEN]
			end
			t0 = mem64[stack + frame.total_va]
			movi @t1, EXE_PAGE_SIZE - 1
			t0 += t1
			t1 = ~t1
			t0 &= t1
			if t0 == 0 then
				movi @t0, EXE_PAGE_SIZE
			end
			mem64[stack + frame.img_span] = t0
			mem64[stack + frame.total_va] = t0

			// 1. Compute per-segment vaddr_rva, mem_size, file_size, file_off
			movi @cur_fo, EXE_PAGE_SIZE
			a1 = 0
			while a1 <u 8 do
				t0 = mem64[stack + frame.seg_cnt]
				if a1 >=u t0 then
					break
				end
				mem64[stack + frame.idx] = a1
				a2 = gctx
				a2 += GC_SEG_S0
				a0 = mem64[a2 + a1 * 8]
				invoke core.stmt_ptr
				a2 = mem64[r0 + sapphire.SN_OFFSET]
				a1 = mem64[stack + frame.idx]
				addr_stack @a0, frame.seg_va
				mem64[a0 + a1 * 8] = a2

				a3 = a1
				a3 += 1
				t0 = mem64[stack + frame.seg_cnt]
				if a3 <u t0 then
					a0 = gctx
					a0 += GC_SEG_S0
					a0 = mem64[a0 + a3 * 8]
					invoke core.stmt_ptr
					a3 = mem64[r0 + sapphire.SN_OFFSET]
					a1 = mem64[stack + frame.idx]
					addr_stack @a0, frame.seg_va
					a2 = mem64[a0 + a1 * 8]
				else
					a3 = mem64[stack + frame.img_span]
				end
				t0 = a3
				t0 -= a2
				if t0 == 0 then
					movi @t0, EXE_PAGE_SIZE
				end
				addr_stack @a0, frame.seg_msz
				mem64[a0 + a1 * 8] = t0

				a0 = gctx
				a0 += GC_SEG_KIND
				t1 = mem64[a0 + a1 * 8]
				if t1 ~= EXE_SEG_RW then
					addr_stack @a0, frame.seg_fsz
					mem64[a0 + a1 * 8] = t0
					addr_stack @a0, frame.seg_fo
					mem64[a0 + a1 * 8] = cur_fo
					cur_fo += t0
				else
					a0 = mem64[gctx + GC_RW_BSS_STMT]
					if a0 >=s 0 then
						invoke core.stmt_ptr
						a3 = mem64[r0 + sapphire.SN_OFFSET]
						a1 = mem64[stack + frame.idx]
						addr_stack @a0, frame.seg_va
						a2 = mem64[a0 + a1 * 8]
						addr_stack @a0, frame.seg_msz
						t0 = mem64[a0 + a1 * 8]
					else
						a3 = old_len
					end
					if a3 <=u a2 then
						t1 = 0
					else
						t1 = a3
						t1 -= a2
					end
					if t1 >u t0 then
						t1 = t0
					end
					addr_stack @a0, frame.seg_fsz
					mem64[a0 + a1 * 8] = t1
					addr_stack @a0, frame.seg_fo
					if t1 == 0 then
						mem64[a0 + a1 * 8] = t1
					else
						mem64[a0 + a1 * 8] = cur_fo
						movi @a2, EXE_PAGE_SIZE - 1
						t1 += a2
						a2 = ~a2
						t1 &= a2
						cur_fo += t1
					end
				end
				a1 += 1
			end
			mem64[stack + frame.seg_end_fo] = cur_fo

			// 2. Resolve entry point (_start) inside SEG_RX (EXE_KIND_LIB uses entry_rva = 0)
			t0 = mem64[state + sapphire.ST_EXE_IS_LIB]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.entry_rva] = t0
			else
				a0 = 0
				addr.near @a1, .kn_start
				invoke core.find_ordinary_sym
				if r0 <s 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_exe_noent
					invoke sys.diag_err
					goto .fg_ret
				end
				a0 := r0
				invoke core.sym_ptr
				t0 = mem64[r0 + sapphire.SM_ADDR_DEF]
				if t0 == 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_exe_noent
					invoke sys.diag_err
					goto .fg_ret
				end
				a2 = mem64[r0 + sapphire.SM_ADDR]
				t1 = mem64[stack + frame.img_base]
				a2 -= t1
				mem64[stack + frame.entry_rva] = a2

				a1 = 0
				t0 = 0
				while a1 <u 8 do
					a0 = mem64[stack + frame.seg_cnt]
					if a1 >=u a0 then
						break
					end
					a0 = gctx
					a0 += GC_SEG_KIND
					t1 = mem64[a0 + a1 * 8]
					if t1 == EXE_SEG_RX then
						addr_stack @a0, frame.seg_va
						a0 = mem64[a0 + a1 * 8]
						addr_stack @a3, frame.seg_fsz
						a3 = mem64[a3 + a1 * 8]
						a3 += a0
						if a2 >=u a0 then
							if a2 <u a3 then
								t0 = 1
								break
							end
						end
					end
					a1 += 1
				end
				if t0 == 0 then
					a0 = 0
					a1 = 0
					addr.near @a2, .m_exe_ent_rx
					invoke sys.diag_err
					goto .fg_ret
				end
			end

			// 3. Translate surviving RG_REQS into EXE ISA0 required_mask
			t0 = mem64[gctx + GC_ISA_REQS]
			a2 = 0
			t1 = mem64[state + sapphire.ST_ARCH]
			if t1 == sapphire.ARCH_AARCH64 then
				a0 = t0
				a0 &= sapphire.CPU_FEAT_ASIMD
				if a0 ~= 0 then
					a2 |= 1
				end
			else
				a0 = t0
				a0 &= sapphire.CPU_FEAT_SSE2
				if a0 ~= 0 then
					a2 |= 1
				end
				a0 = t0
				a0 &= sapphire.CPU_FEAT_SSE41
				if a0 ~= 0 then
					a2 |= 4
				end
				a0 = t0
				a0 &= sapphire.CPU_FEAT_AVX
				if a0 ~= 0 then
					a2 |= 16
				end
				a0 = t0
				a0 &= sapphire.CPU_FEAT_AVX2
				if a0 ~= 0 then
					a2 |= 32
				end
				a0 = t0
				a0 &= sapphire.CPU_FEAT_FMA3
				if a0 ~= 0 then
					a2 |= 64
				end
				a0 = t0
				a0 &= sapphire.CPU_FEAT_SHANI
				if a0 ~= 0 then
					a2 |= 1024
				end
			end
			mem64[stack + frame.isa_mask] = a2

			// Optional DBG0 sidecar basename
			t0 = 0
			mem64[stack + frame.dbg_name] = t0
			mem64[stack + frame.dbg_nlen] = t0
			a0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
			if a0 ~= 0 then
				a1 = a0
				a2 = a0
				movi @a3, 4096
				while t0 <u a3 do
					t1 = mem8[a2]
					if t1 == 0 then
						break
					end
					if t1 == '/' then
						a1 = a2
						a1 += 1
					end
					a2 += 1
					t0 += 1
				end
				a2 -= a1
				if a2 >u 256 then
					a2 = 256
				end
				mem64[stack + frame.dbg_name] = a1
				mem64[stack + frame.dbg_nlen] = a2
			end

			// Build unmapped SYM0 payload (when EXE_KIND_LIB or ST_LIB_SLOT_LEN > 0)
			a0 = gctx
			addr_stack @a1, frame.seg_va
			addr_stack @a2, frame.seg_msz
			addr_stack @a3, frame.seg_fsz
			a4 = mem64[stack + frame.img_base]
			invoke build_sym0_payload
			mem64[stack + frame.sym0_buf] = r0
			mem64[stack + frame.sym0_len] = r1
			t0 = mem64[state + sapphire.ST_ERR_COUNT]
			if t0 ~= 0 then
				goto .fg_ret
			end

			// Build unmapped DEP0 provenance payload (and optional --embed-source RBY1 capsule)
			a0 = gctx
			a1 = mem64[stack + frame.isa_mask]
			invoke build_dep0_payload
			mem64[stack + frame.dep0_buf] = r0
			mem64[stack + frame.dep0_len] = r1

			// 4. Plan extension table in ascending raw u32 LE order: ISA0 < DBG0 < REL0 < SYM0 < DEP0
			a1 = 0
			a2 = mem64[stack + frame.isa_mask]
			if a2 ~= 0 then
				movi @t0, EXE_TAG_ISA0
				addr_stack @a0, frame.ext_tags
				mem64[a0 + a1 * 8] = t0
				addr_stack @a0, frame.ext_fo
				mem64[a0 + a1 * 8] = cur_fo
				t0 = 16
				addr_stack @a0, frame.ext_sz
				mem64[a0 + a1 * 8] = t0
				cur_fo += 16
				a1 += 1
			end

			movi @t0, EXE_TAG_DBG0
			addr_stack @a0, frame.ext_tags
			mem64[a0 + a1 * 8] = t0
			addr_stack @a0, frame.ext_fo
			mem64[a0 + a1 * 8] = cur_fo
			t0 = EXE_DBG_HDR_SIZE
			t1 = mem64[stack + frame.dbg_nlen]
			t0 += t1
			addr_stack @a0, frame.ext_sz
			mem64[a0 + a1 * 8] = t0
			t0 += 7
			t0 &= ~7
			cur_fo += t0
			a1 += 1

			t0 = mem64[gctx + GC_REL0_LEN]
			if t0 ~= 0 then
				movi @t1, EXE_TAG_REL0
				addr_stack @a0, frame.ext_tags
				mem64[a0 + a1 * 8] = t1
				addr_stack @a0, frame.ext_fo
				mem64[a0 + a1 * 8] = cur_fo
				t0 <<= 3
				addr_stack @a0, frame.ext_sz
				mem64[a0 + a1 * 8] = t0
				cur_fo += t0
				a1 += 1
			end

			t0 = mem64[stack + frame.sym0_len]
			if t0 ~= 0 then
				cur_fo += 7
				cur_fo &= ~7
				movi @t1, EXE_TAG_SYM0
				addr_stack @a0, frame.ext_tags
				mem64[a0 + a1 * 8] = t1
				addr_stack @a0, frame.ext_fo
				mem64[a0 + a1 * 8] = cur_fo
				addr_stack @a0, frame.ext_sz
				mem64[a0 + a1 * 8] = t0
				cur_fo += t0
				a1 += 1
			end

			t0 = mem64[stack + frame.dep0_len]
			if t0 ~= 0 then
				cur_fo += 7
				cur_fo &= ~7
				movi @t1, EXE_TAG_DEP0
				addr_stack @a0, frame.ext_tags
				mem64[a0 + a1 * 8] = t1
				addr_stack @a0, frame.ext_fo
				mem64[a0 + a1 * 8] = cur_fo
				addr_stack @a0, frame.ext_sz
				mem64[a0 + a1 * 8] = t0
				cur_fo += t0
				a1 += 1
			end
			mem64[stack + frame.ext_cnt] = a1

			// Sort ExeExt[] strictly ascending by raw u32 tag
			a2 = 1
			while a2 <u a1 do
				a3 = a2
				while a3 >u 0 do
					addr_stack @a0, frame.ext_tags
					t0 = a3
					t0 <<= 3
					a0 += t0
					t0 = mem64[a0 - 8]
					t1 = mem64[a0]
					if t0 <=u t1 then
						break
					end
					mem64[a0 - 8] = t1
					mem64[a0] = t0
					addr_stack @a0, frame.ext_fo
					t0 = a3
					t0 <<= 3
					a0 += t0
					t0 = mem64[a0 - 8]
					t1 = mem64[a0]
					mem64[a0 - 8] = t1
					mem64[a0] = t0
					addr_stack @a0, frame.ext_sz
					t0 = a3
					t0 <<= 3
					a0 += t0
					t0 = mem64[a0 - 8]
					t1 = mem64[a0]
					mem64[a0 - 8] = t1
					mem64[a0] = t0
					a3 -= 1
				end
				a2 += 1
			end

			// 5. Allocate exact final EXE1 output buffer (sys.alloc returns zero-initialized pages)
			a0 = cur_fo
			invoke sys.alloc
			new_buf = r0

			// Copy file-backed segment payloads from old_buf -> new_buf (8B bulk + tail)
			a1 = 0
			while a1 <u 8 do
				t0 = mem64[stack + frame.seg_cnt]
				if a1 >=u t0 then
					break
				end
				addr_stack @a0, frame.seg_fsz
				a2 = mem64[a0 + a1 * 8]
				if a2 ~= 0 then
					addr_stack @a0, frame.seg_va
					a0 = mem64[a0 + a1 * 8]
					addr_stack @a3, frame.seg_fo
					a3 = mem64[a3 + a1 * 8]
					t0 = 0
					if a0 <u old_len then
						t0 = old_len
						t0 -= a0
						if t0 >u a2 then
							t0 = a2
						end
					end
					a0 += old_buf
					a3 += new_buf
					a4 = t0
					a4 &= ~7
					t1 = 0
					while t1 <u a4 do
						a2 = mem64[a0 + t1]
						mem64[a3 + t1] = a2
						t1 += 8
					end
					while t1 <u t0 do
						a2 = mem8[a0 + t1]
						mem8[a3 + t1] = a2
						t1 += 1
					end
				end
				a1 += 1
			end

			// Compute deterministic DBG0 build_id = SHA-256(segment payloads [4096 .. seg_end_fo))
			a0 = new_buf
			movi @t0, EXE_PAGE_SIZE
			a0 += t0
			a1 = mem64[stack + frame.seg_end_fo]
			a1 -= t0
			addr_stack @a2, frame.dbg_id
			invoke debug_info.sha256_compute

			// Write extension payloads into new_buf
			a1 = 0
			while a1 <u 8 do
				t0 = mem64[stack + frame.ext_cnt]
				if a1 >=u t0 then
					break
				end
				addr_stack @a0, frame.ext_tags
				a2 = mem64[a0 + a1 * 8]
				addr_stack @a0, frame.ext_fo
				a3 = mem64[a0 + a1 * 8]
				a3 += new_buf
				movi @t0, EXE_TAG_ISA0
				if a2 == t0 then
					t1 = mem64[stack + frame.isa_mask]
					mem64[a3 + 0] = t1
					t1 = 0
					mem64[a3 + 8] = t1
				else
					movi @t0, EXE_TAG_DBG0
					if a2 == t0 then
						addr_stack @a0, frame.dbg_id
						t0 = 0
						while t0 <u 32 do
							t1 = mem8[a0 + t0]
							mem8[a3 + t0] = t1
							t0 += 1
						end
						t0 = mem64[stack + frame.dbg_nlen]
						mem16[a3 + 32] = t0
						t1 = 0
						if t0 ~= 0 then
							t1 = 1
						end
						mem16[a3 + 34] = t1
						t1 = 0
						mem32[a3 + 36] = t1:32
						if t0 ~= 0 then
							a0 = mem64[stack + frame.dbg_name]
							a3 += 40
							t1 = 0
							while t1 <u t0 do
								a2 = mem8[a0 + t1]
								mem8[a3 + t1] = a2
								t1 += 1
							end
						end
					else
						movi @t0, EXE_TAG_REL0
						if a2 == t0 then
							a0 = mem64[gctx + GC_REL0_BUF]
							t0 = mem64[gctx + GC_REL0_LEN]
							t1 = 0
							while t1 <u t0 do
								a2 = mem64[a0 + t1 * 8]
								mem64[a3 + t1 * 8] = a2
								t1 += 1
							end
						else
							movi @t0, EXE_TAG_SYM0
							if a2 == t0 then
								a0 = mem64[stack + frame.sym0_buf]
								t0 = mem64[stack + frame.sym0_len]
								a4 = t0
								a4 &= ~7
								t1 = 0
								while t1 <u a4 do
									a2 = mem64[a0 + t1]
									mem64[a3 + t1] = a2
									t1 += 8
								end
								while t1 <u t0 do
									a2 = mem8[a0 + t1]
									mem8[a3 + t1] = a2
									t1 += 1
								end
							else
								movi @t0, EXE_TAG_DEP0
								if a2 == t0 then
									a0 = mem64[stack + frame.dep0_buf]
									t0 = mem64[stack + frame.dep0_len]
									a4 = t0
									a4 &= ~7
									t1 = 0
									while t1 <u a4 do
										a2 = mem64[a0 + t1]
										mem64[a3 + t1] = a2
										t1 += 8
									end
									while t1 <u t0 do
										a2 = mem8[a0 + t1]
										mem8[a3 + t1] = a2
										t1 += 1
									end
								end
							end
						end
					end
				end
				a1 += 1
			end

			// 6. Populate ExeHeader (64B) at new_buf + 0
			movi @t0:32, EXE_MAGIC
			mem32[new_buf + 0] = t0:32
			t0 = mem64[state + sapphire.ST_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t1 = EXE_ARCH_ARM64
			else
				t1 = EXE_ARCH_X64
			end
			mem8[new_buf + 4] = t1
			t0 = mem64[state + sapphire.ST_EXE_IS_LIB]
			if t0 ~= 0 then
				t1 = EXE_KIND_LIB
				a0:32 = EXE_F_PIC
			else
				t0 = mem64[gctx + GC_IS_PIC]
				if t0 ~= 0 then
					t1 = EXE_KIND_USER
					a0:32 = EXE_F_PIC
				else
					t1 = EXE_KIND_KERNEL
					a0:32 = EXE_F_FIXED
				end
			end
			mem8[new_buf + 5] = t1
			t0 = EXE_PAGE_SHIFT
			mem8[new_buf + 6] = t0
			t0 = mem64[stack + frame.seg_cnt]
			mem8[new_buf + 7] = t0
			t0 = mem64[stack + frame.ext_cnt]
			mem8[new_buf + 8] = t0
			mem32[new_buf + 12] = a0:32
			movi @t0:32, EXE_ABI_V1
			mem32[new_buf + 16] = t0:32
			t0 = mem64[stack + frame.img_base]
			mem64[new_buf + 24] = t0
			t0 = mem64[stack + frame.entry_rva]
			mem64[new_buf + 32] = t0
			t0 = mem64[stack + frame.img_span]
			mem64[new_buf + 40] = t0
			mem64[new_buf + 48] = cur_fo

			// Populate ExeSegment[seg_cnt] at new_buf + 64
			a1 = 0
			a3 = new_buf
			a3 += EXE_HDR_SIZE
			while a1 <u 8 do
				t0 = mem64[stack + frame.seg_cnt]
				if a1 >=u t0 then
					break
				end
				addr_stack @a0, frame.seg_va
				t0 = mem64[a0 + a1 * 8]
				mem64[a3 + 0] = t0
				addr_stack @a0, frame.seg_msz
				t0 = mem64[a0 + a1 * 8]
				mem64[a3 + 8] = t0
				addr_stack @a0, frame.seg_fo
				t0 = mem64[a0 + a1 * 8]
				mem64[a3 + 16] = t0
				addr_stack @a0, frame.seg_fsz
				t0 = mem64[a0 + a1 * 8]
				mem32[a3 + 24] = t0:32
				a0 = gctx
				a0 += GC_SEG_KIND
				t0 = mem64[a0 + a1 * 8]
				mem8[a3 + 28] = t0
				a3 += EXE_SEG_SIZE
				a1 += 1
			end

			// Populate ExeExt[ext_cnt] right after segments
			a1 = 0
			while a1 <u 8 do
				t0 = mem64[stack + frame.ext_cnt]
				if a1 >=u t0 then
					break
				end
				addr_stack @a0, frame.ext_tags
				t0 = mem64[a0 + a1 * 8]
				mem32[a3 + 0] = t0:32
				t0:32 = 0
				mem32[a3 + 4] = t0:32
				addr_stack @a0, frame.ext_fo
				t0 = mem64[a0 + a1 * 8]
				mem32[a3 + 8] = t0:32
				addr_stack @a0, frame.ext_sz
				t0 = mem64[a0 + a1 * 8]
				mem32[a3 + 12] = t0:32
				a3 += EXE_EXT_SIZE
				a1 += 1
			end

			// Compute header_crc32c over [0 .. meta_end) with [0x3C..0x40) == 0
			a1 = a3
			a1 -= new_buf
			a0 = new_buf
			invoke exe_crc32c_buf
			mem32[new_buf + 60] = r0:32

			// Matrix workers release the compilation arena before publishing output.
			// Keep the output mapping and its capacity paired across that boundary.
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			a0 = new_buf
			a1 = cur_fo
			invoke sys.out_bytes
			.fg_ret:
		end
		ret
	end
.kn_start:     byte "_start", 0
.m_exe_noent:  byte "EXE1 executable requires a defined '_start' entry label", 0
.m_exe_ent_rx: byte "EXE1 '_start' entry label must reside inside a SEG_RX executable segment", 0

align 4
// disassemble(a0=buf, a1=len) -> r0=1 ok / 0 malformed EXE1
disassemble:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let buf @ abi.s0, blen @ abi.s1, scnt @ abi.s2, segi @ abi.s3, garch @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(img_base: u64, dis_src: u64, exp_crc: u64), align 16
			buf = a0
			blen = a1
			if blen <u EXE_HDR_SIZE then
				goto .dg_bad
			end
			t0:32 = mem32[buf + 0]
			movi @t1:32, EXE_MAGIC
			if t0:32 ~= t1:32 then
				goto .dg_bad
			end
			garch = mem8[buf + 4]
			if garch ~= EXE_ARCH_X64 then
				if garch ~= EXE_ARCH_ARM64 then
					goto .dg_bad
				end
			end
			scnt = mem8[buf + 7]
			if scnt == 0 then
				goto .dg_bad
			end
			if scnt >u EXE_MAX_SEGS then
				goto .dg_bad
			end
			t0 = mem8[buf + 8]
			if t0 >u EXE_MAX_EXTS then
				goto .dg_bad
			end
			t1 = mem64[buf + 48]
			if t1 ~= blen then
				goto .dg_bad
			end
			a1 = scnt
			a1 <<= 5
			a1 += EXE_HDR_SIZE
			t0 <<= 4
			a1 += t0
			if a1 >u blen then
				goto .dg_bad
			end
			// Verify header_crc32c
			a2:32 = mem32[buf + 60]
			mem64[stack + frame.exp_crc] = a2
			t0:32 = 0
			mem32[buf + 60] = t0:32
			a0 = buf
			invoke exe_crc32c_buf
			a2 = mem64[stack + frame.exp_crc]
			mem32[buf + 60] = a2:32
			if r0:32 ~= a2:32 then
				goto .dg_bad
			end

			t0 = mem64[buf + 24]
			mem64[stack + frame.img_base] = t0
			t0 = mem64[state + sapphire.ST_DIS_SRC]
			mem64[stack + frame.dis_src] = t0

			if garch == EXE_ARCH_ARM64 then
				t0 = sapphire.ARCH_AARCH64
				mem64[state + sapphire.ST_ARCH] = t0
			else
				t0 = sapphire.ARCH_X86
				mem64[state + sapphire.ST_ARCH] = t0
				t0 = 64
				mem64[state + sapphire.ST_DIS_BITS] = t0
			end

			t0 = mem64[stack + frame.dis_src]
			if t0 == 0 then
				addr.near @a0, .dg_hdr_p
				invoke sys.out_cstr
				if garch == EXE_ARCH_ARM64 then
					addr.near @a0, .dg_a64
				else
					addr.near @a0, .dg_x64
				end
				invoke sys.out_cstr
				addr.near @a0, .dg_base
				invoke sys.out_cstr
				a0 = mem64[stack + frame.img_base]
				invoke sys.out_hex
				addr.near @a0, .dg_ent
				invoke sys.out_cstr
				a0 = mem64[stack + frame.img_base]
				t1 = mem64[buf + 32]
				a0 += t1
				invoke sys.out_hex
				a0 = 10
				invoke sys.out_push_byte
			end

			segi = 0
			while segi <u scnt do
				a2 = segi
				a2 <<= 5
				a2 += buf
				a2 += EXE_HDR_SIZE
				t0 = mem8[a2 + 28]
				if t0 == EXE_SEG_RX then
					t0 = mem64[a2 + 16]
					a1:32 = mem32[a2 + 24]
					t1 = t0
					t1 += a1
					if t1 >u blen then
						goto .dg_bad
					end
					a0 = mem64[stack + frame.img_base]
					t1 = mem64[a2 + 0]
					a0 += t1
					mem64[state + sapphire.ST_ORG] = a0
					a0 = buf
					a0 += t0
					if garch == EXE_ARCH_ARM64 then
						invoke a64_dis.disasm_buffer
					else
						invoke x86_dis.disasm_buffer
					end
				end
				segi += 1
			end
			r0 = 1
			goto .dg_ret
			.dg_bad:
			r0 = 0
			.dg_ret:
		end
		ret
	end
.dg_hdr_p: byte "; EXE1 (", 0
.dg_x64:   byte "x86_64", 0
.dg_a64:   byte "aarch64", 0
.dg_base:  byte ") base=", 0
.dg_ent:   byte " entry=", 0
