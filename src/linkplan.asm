// src/linkplan.asm — Transitive link planning from entry symbols (`link ... as <image>`, #329)
// The link directive plans; emit <image>.<section> places planned regions into the image.
// Portable across sysv_x64 / aapcs64 / darwin_a64; diagnostics carry source locations and a
// deterministic inclusion path from a root.

// Linker plan scratch context (heap allocated, 96 bytes)
LK_PLAN      = 0
LK_REGMAP    = 8
LK_SYM_SEEN  = 16
LK_CONST_SEEN = 24
LK_PARENT    = 32
LK_ROOT      = 40
LK_FROM      = 48
LK_REF_FILE  = 56
LK_REF_LINE  = 64
LK_DEF_FILE  = 72
LK_DEF_LINE  = 80
LK_OK        = 88
LK_SIZE      = 96

contract begin_image
	inputs state
	clobbers abi.t0, flags
	stack_net 0
end
contract finish_image
	inputs state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract capture_emitted
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract find_plan
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
contract get_or_create_plan
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract add_plan_root
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract emit_plan_section
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1664
	stack_net 0
end
contract _lp_append
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end
contract _lp_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 16
	stack_net 0
end
contract _lp_append_path
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract report_diag
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 1344
	stack_net 0
end
contract diag_root_missing
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end
contract add_region
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract note_symbol
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract link_walk_expr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract link_scan_stmt_refs
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract process_region
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract classify_region
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end
contract build_plan
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end
contract check_report_path
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
check_report_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
		let report @ abi.s0, cursor @ abi.s1, count @ abi.s2, stride @ abi.s3, phase @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(outputs: u64[5]), align 16
			addr_stack @cursor, frame.outputs
			mem64[cursor] = a0
			a0 = mem64[state + sapphire.ST_LINK_REPORT_PATH]
			if a0 == 0 then
				goto .ok
			end
			invoke sys.canon_path
			report := result
			t0 = mem64[state + sapphire.ST_LIST_PATH]
			mem64[cursor + 8] = t0
			t0 = mem64[state + sapphire.ST_MAP_PATH]
			mem64[cursor + 16] = t0
			t0 = mem64[state + sapphire.ST_DEP_PATH]
			mem64[cursor + 24] = t0
			t0 = mem64[state + sapphire.ST_DEFOGGER_PATH]
			mem64[cursor + 32] = t0
			count = 5
			stride = 8
			phase = 0
		.scan:
			while count ~= 0 do
				a0 = mem64[cursor]
				if a0 ~= 0 then
					invoke sys.canon_path
					a0 := result
					a1 := report
					invoke sys.streq
					if result ~= 0 then
						a0 = 2
						addr.near @a1, .error
						invoke sys.write_cstr
						result = 0
						goto .done
					end
				end
				cursor += stride
				count -= 1
			end
			if phase == 0 then
				cursor = mem64[state + sapphire.ST_MODS]
				cursor += sapphire.MOD_PATH
				count = mem64[state + sapphire.ST_MOD_LEN]
				stride = sapphire.MOD_SIZE
				phase = 1
				goto .scan
			elseif phase == 1 then
				cursor = mem64[state + sapphire.ST_PKG_MANIFESTS]
				cursor += sapphire.PM_PATH
				count = mem64[state + sapphire.ST_PKG_MANIFEST_LEN]
				stride = sapphire.PM_SIZE
				phase = 2
				goto .scan
			end
		.ok:
			result = 1
		.done:
		end
		ret
	end
.error: byte "sapphire: --link-report must be distinct from inputs and other outputs\n", 0

contract write_link_report
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

align 4
// capture_emitted(arg0=rid) -> 1 ok / 0 invalid
// Snapshot a region's statements before manual/plan emission consumes them so link
// traversal still discovers dependencies of reachable already-placed explicit regions
// (including nested emit chains).
capture_emitted:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let rid @ abi.s0, reg @ abi.s1, idx @ abi.s2, len @ abi.s3, copy @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, dst: u64, bytes: u64, stmtp: u64, child: u64), align 16
			rid = a0
			if rid <s 0 then
				r0 = 0
				goto .ce_ret
			end
			t0 = mem64[state + sapphire.ST_REG_LEN]
			if rid >=s t0 then
				r0 = 0
				goto .ce_ret
			end
			a0 = rid
			invoke core.reg_ptr
			reg = r0
			len = mem64[reg + sapphire.RG_STMT_LEN]
			if len == 0 then
				r0 = 1
				goto .ce_ret
			end
			t0 = mem64[reg + sapphire.RG_LINK_STMTS]
			if t0 ~= 0 then
				r0 = 1
				goto .ce_ret
			end
			a0 = len
			t0 = sapphire.SN_SIZE
			a0 *= t0
			invoke sys.alloc
			copy = r0
			t0 = mem64[reg + sapphire.RG_STMTS]
			mem64[stack + frame.src] = t0
			mem64[stack + frame.dst] = copy
			t0 = len
			t1 = sapphire.SN_SIZE
			t0 *= t1
			mem64[stack + frame.bytes] = t0
			.ce_copy:
			t0 = mem64[stack + frame.bytes]
			if t0 == 0 then
				goto .ce_copied
			end
			t1 = mem64[stack + frame.src]
			a0 = mem64[t1]
			t1 = mem64[stack + frame.dst]
			mem64[t1] = a0
			t0 = mem64[stack + frame.src]
			t0 += 8
			mem64[stack + frame.src] = t0
			t0 = mem64[stack + frame.dst]
			t0 += 8
			mem64[stack + frame.dst] = t0
			t0 = mem64[stack + frame.bytes]
			t0 -= 8
			mem64[stack + frame.bytes] = t0
			goto .ce_copy
			.ce_copied:
			mem64[reg + sapphire.RG_LINK_STMTS] = copy
			mem64[reg + sapphire.RG_LINK_STMT_LEN] = len
			idx = 0
			.ce_scan:
			if idx >=s len then
				goto .ce_done
			end
			t0 = sapphire.SN_SIZE
			t1 = idx
			t1 *= t0
			t0 = copy
			t0 += t1
			mem64[stack + frame.stmtp] = t0
			t1:32 = mem32[t0 + sapphire.SN_KIND]
			if t1 == sapphire.STMT_EMIT_REG then
				t1 = mem64[t0 + sapphire.SN_ARG1]
				mem64[stack + frame.child] = t1
				if t1 >=s 0 then
					t0 = mem64[state + sapphire.ST_REG_LEN]
					if t1 <s t0 then
						a0 = t1
						invoke core.reg_ptr
						t0 = mem64[r0 + sapphire.RG_EMITTED]
						if t0 == 0 then
							a0 = mem64[stack + frame.child]
							invoke capture_emitted
						end
					end
				end
			end
			idx += 1
			goto .ce_scan
			.ce_done:
			r0 = 1
			.ce_ret:
		end
		ret
	end

align 4
begin_image:
	do
		let zeroed @ abi.t0
		zeroed = 0
		mem64[state + sapphire.ST_LINK_LEN] = zeroed
		mem64[state + sapphire.ST_LINK_CAP] = zeroed
		mem64[state + sapphire.ST_LINK_PLANS] = zeroed
		ret
	end

// Check after all manual emits, before pruning or layout can hide a missing section.
finish_image:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, plan @ abi.s1, item @ abi.s2, pos @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			idx = 0
			plan = mem64[state + sapphire.ST_LINK_PLANS]
			t0 = mem64[state + sapphire.ST_LINK_LEN]
			while idx <u t0 do
				a0 := idx
				invoke build_plan
				if result == 0 then
					goto .done
				end
				item = mem64[plan + sapphire.LP_ITEMS]
				pos = 0
				t0 = mem64[plan + sapphire.LP_ITEM_LEN]
				while pos <u t0 do
					t1 = mem64[item + sapphire.LI_EMITTED]
					if t1 == 0 then
						a0 = mem64[item + sapphire.LI_RID]
						invoke core.reg_ptr
						t1 = mem64[result + sapphire.RG_EMITTED]
						if t1 == 0 then
							a3 = mem64[result + sapphire.RG_NAME]
							a4 = mem64[item + sapphire.LI_MOD]
							a0 := idx
							a1 := pos
							a2 = 6
							invoke report_diag
							goto .done
						end
						t1 = 1
						mem64[item + sapphire.LI_EXPLICIT] = t1
					end
					item += sapphire.LI_SIZE
					pos += 1
					t0 = mem64[plan + sapphire.LP_ITEM_LEN]
				end
				idx += 1
				plan += sapphire.LP_SIZE
				t0 = mem64[state + sapphire.ST_LINK_LEN]
			end
		.done:
		end
		ret
	end

// find_plan(arg0=name_cstr) -> idx or -1
find_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let name @ abi.s0, tbl @ abi.s1, len @ abi.s2, i @ abi.s3, rec @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			name = a0
			tbl = mem64[state + sapphire.ST_LINK_PLANS]
			len = mem64[state + sapphire.ST_LINK_LEN]
			i = 0
			while i <s len do
				rec = sapphire.LP_SIZE
				rec *= i
				rec += tbl
				a0 = mem64[rec + sapphire.LP_NAME]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = i
					goto .fp_ret
				end
				i += 1
			end
			r0 = -1
			.fp_ret:
		end
		ret
	end

align 4
// get_or_create_plan(arg0=name_cstr, arg1=file, arg2=line) -> plan idx
get_or_create_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let name @ abi.s0, file @ abi.s1, line @ abi.s2, len @ abi.s3, cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbl: u64, ncap: u64, bytes: u64, src: u64, dst: u64, rec: u64, nm: u64), align 16
			name = a0
			file = a1
			line = a2
			a0 = name
			invoke find_plan
			if r0 >=s 0 then
				goto .gcp_ret
			end
			a0 = name
			invoke sys.strlen
			a1 = r0
			a0 = name
			invoke sys.strndup
			mem64[stack + frame.nm] = r0
			len = mem64[state + sapphire.ST_LINK_LEN]
			cap = mem64[state + sapphire.ST_LINK_CAP]
			if len >=u cap then
				if cap == 0 then
					cap = 4
				else
					cap <<= 1
				end
				mem64[stack + frame.ncap] = cap
				a0 = cap
				t1 = sapphire.LP_SIZE
				a0 *= t1
				invoke sys.alloc
				mem64[stack + frame.tbl] = r0
				t1 = mem64[state + sapphire.ST_LINK_PLANS]
				mem64[stack + frame.src] = t1
				mem64[stack + frame.dst] = r0
				t0 = len
				t1 = sapphire.LP_SIZE
				t0 *= t1
				mem64[stack + frame.bytes] = t0
				while t0 ~= 0 do
					t1 = mem64[stack + frame.src]
					a0 = mem64[t1]
					t1 = mem64[stack + frame.dst]
					mem64[t1] = a0
					t0 = mem64[stack + frame.src]
					t0 += 8
					mem64[stack + frame.src] = t0
					t0 = mem64[stack + frame.dst]
					t0 += 8
					mem64[stack + frame.dst] = t0
					t0 = mem64[stack + frame.bytes]
					t0 -= 8
					mem64[stack + frame.bytes] = t0
				end
				t0 = mem64[stack + frame.tbl]
				mem64[state + sapphire.ST_LINK_PLANS] = t0
				t0 = mem64[stack + frame.ncap]
				mem64[state + sapphire.ST_LINK_CAP] = t0
			end
			t0 = mem64[state + sapphire.ST_LINK_PLANS]
			t1 = len
			a0 = sapphire.LP_SIZE
			t1 *= a0
			t0 += t1
			mem64[stack + frame.rec] = t0
			t1 = mem64[stack + frame.nm]
			mem64[t0 + sapphire.LP_NAME] = t1
			mem64[t0 + sapphire.LP_FILE] = file
			mem64[t0 + sapphire.LP_LINE] = line
			t1 = 0
			mem64[t0 + sapphire.LP_BUILT] = t1
			mem64[t0 + sapphire.LP_FAILED] = t1
			mem64[t0 + sapphire.LP_ROOTS] = t1
			mem64[t0 + sapphire.LP_ROOT_LEN] = t1
			mem64[t0 + sapphire.LP_ROOT_CAP] = t1
			mem64[t0 + sapphire.LP_ITEMS] = t1
			mem64[t0 + sapphire.LP_ITEM_LEN] = t1
			mem64[t0 + sapphire.LP_ITEM_CAP] = t1
			mem64[t0 + sapphire.LP_CHAIN] = t1
			t1 = len
			t1 += 1
			mem64[state + sapphire.ST_LINK_LEN] = t1
			r0 = len
			.gcp_ret:
		end
		ret
	end

align 4
// add_plan_root(arg0=plan_idx, arg1=mod_idx, arg2=sym_name, arg3=file) -> 1 ok / 0 fail
add_plan_root:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pidx @ abi.s0, mod @ abi.s1, sym @ abi.s2, file @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(plan: u64, roots: u64, len: u64, cap: u64, ncap: u64, newp: u64, bytes: u64, src: u64, dst: u64), align 16
			pidx = a0
			mod = a1
			sym = a2
			file = a3
			line = a4
			t0 = sapphire.LP_SIZE
			t0 *= pidx
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.plan] = t0
			t1 = mem64[t0 + sapphire.LP_BUILT]
			if t1 ~= 0 then
				r0 = 0
				goto .apr_ret
			end
			a0 = sym
			invoke sys.strlen
			a1 = r0
			a0 = sym
			invoke sys.strndup
			sym = r0
			t0 = mem64[stack + frame.plan]
			t1 = mem64[t0 + sapphire.LP_ROOTS]
			mem64[stack + frame.roots] = t1
			t1 = mem64[t0 + sapphire.LP_ROOT_LEN]
			mem64[stack + frame.len] = t1
			t1 = mem64[t0 + sapphire.LP_ROOT_CAP]
			mem64[stack + frame.cap] = t1
			t0 = mem64[stack + frame.len]
			t1 = mem64[stack + frame.cap]
			if t0 <u t1 then
				goto .apr_append
			end
			if t1 == 0 then
				t1 = 4
			else
				t1 <<= 1
			end
			mem64[stack + frame.ncap] = t1
			a0 = t1
			t0 = sapphire.LR_SIZE
			a0 *= t0
			invoke sys.alloc
			mem64[stack + frame.newp] = r0
			t1 = mem64[stack + frame.roots]
			mem64[stack + frame.src] = t1
			mem64[stack + frame.dst] = r0
			t0 = mem64[stack + frame.len]
			t1 = sapphire.LR_SIZE
			t0 *= t1
			mem64[stack + frame.bytes] = t0
			.apr_copy:
			t0 = mem64[stack + frame.bytes]
			if t0 == 0 then
				goto .apr_copy_done
			end
			t1 = mem64[stack + frame.src]
			a0 = mem64[t1]
			t1 = mem64[stack + frame.dst]
			mem64[t1] = a0
			t0 = mem64[stack + frame.src]
			t0 += 8
			mem64[stack + frame.src] = t0
			t0 = mem64[stack + frame.dst]
			t0 += 8
			mem64[stack + frame.dst] = t0
			t0 = mem64[stack + frame.bytes]
			t0 -= 8
			mem64[stack + frame.bytes] = t0
			goto .apr_copy
			.apr_copy_done:
			t0 = mem64[stack + frame.newp]
			mem64[stack + frame.roots] = t0
			t1 = mem64[stack + frame.plan]
			mem64[t1 + sapphire.LP_ROOTS] = t0
			t0 = mem64[stack + frame.ncap]
			mem64[t1 + sapphire.LP_ROOT_CAP] = t0
			.apr_append:
			t0 = mem64[stack + frame.len]
			t1 = sapphire.LR_SIZE
			t1 *= t0
			t0 = mem64[stack + frame.roots]
			t0 += t1
			mem64[t0 + sapphire.LR_MOD] = mod
			mem64[t0 + sapphire.LR_NAME] = sym
			mem64[t0 + sapphire.LR_FILE] = file
			mem64[t0 + sapphire.LR_LINE] = line
			t1 = -1
			mem64[t0 + sapphire.LR_SYM] = t1
			t1 = mem64[stack + frame.len]
			mem64[t0 + sapphire.LR_SEQ] = t1
			t1 += 1
			t0 = mem64[stack + frame.plan]
			mem64[t0 + sapphire.LP_ROOT_LEN] = t1
			r0 = 1
			.apr_ret:
		end
		ret
	end

align 4
// _lp_append_u64(buf, pos, cap, val) -> new pos (wraps sys.buf_append_u64)
_lp_append_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sys.buf_append_u64
		end
		ret
	end

align 4
// _lp_append(buf, pos_ptr, cap, src) -> none; updates *pos_ptr
_lp_append:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let buf @ abi.s0, ppos @ abi.s1, cap @ abi.s2, src @ abi.s3, pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			ppos = a1
			cap = a2
			src = a3
			pos = mem64[ppos]
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = src
			invoke sys.buf_append_cstr
			pos = r0
			mem64[ppos] = pos
		end
		ret
	end

align 4
// report_diag(arg0=plan_idx, arg1=item_idx, arg2=kind, arg3=name_cstr, arg4=mod_idx)
// Diagnostics for link planning with source location + inclusion path from a root.
report_diag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pidx @ abi.s0, iidx @ abi.s1, kind @ abi.s2, name @ abi.s3, mod_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(plan: u64, item: u64, pos: u64, file: u64, line: u64, modname: u64, buf: u8[1024]), align 16
			pidx = a0
			iidx = a1
			kind = a2
			name = a3
			mod_idx = a4
			t0 = sapphire.LP_SIZE
			t0 *= pidx
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.plan] = t0
			t1 = 0
			mem64[stack + frame.modname] = t1
			if mod_idx >=s 0 then
				a0 = mod_idx
				invoke core.mod_ptr
				t1 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.modname] = t1
			end
			t0 = mem64[stack + frame.plan]
			t1 = mem64[t0 + sapphire.LP_FILE]
			mem64[stack + frame.file] = t1
			t1 = mem64[t0 + sapphire.LP_LINE]
			mem64[stack + frame.line] = t1
			if iidx >=s 0 then
				t0 = mem64[t0 + sapphire.LP_ITEMS]
				t1 = sapphire.LI_SIZE
				t1 *= iidx
				t0 += t1
				mem64[stack + frame.item] = t0
				t1 = mem64[t0 + sapphire.LI_REF_FILE]
				if t1 ~= 0 then
					mem64[stack + frame.file] = t1
				end
				t1 = mem64[t0 + sapphire.LI_REF_LINE]
				mem64[stack + frame.line] = t1
			end
			t0 = 0
			mem64[stack + frame.pos] = t0
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 1023
			addr.near @a3, lp_s_link
			invoke _lp_append
			t0 = mem64[stack + frame.plan]
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 1023
			a3 = mem64[t0 + sapphire.LP_NAME]
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 1023
			addr.near @a3, lp_s_colon
			invoke _lp_append
			if kind == 1 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_uncls1
				invoke _lp_append
			elseif kind == 2 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_ambig1
				invoke _lp_append
			elseif kind == 3 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_param1
				invoke _lp_append
			elseif kind == 4 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_unres1
				invoke _lp_append
			else
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_unplaced1
				if kind == 6 then
					addr.near @a3, lp_s_uncls1
				end
				invoke _lp_append
			end
			t0 = mem64[stack + frame.modname]
			if t0 ~= 0 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				a3 = t0
				invoke _lp_append
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_dot
				invoke _lp_append
			end
			if name ~= 0 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				a3 = name
				invoke _lp_append
			end
			if kind == 1 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_uncls2
				invoke _lp_append
			elseif kind == 2 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_ambig2
				invoke _lp_append
			elseif kind == 3 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_param2
				invoke _lp_append
			elseif kind == 4 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_unres2
				invoke _lp_append
			else
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_unplaced2
				if kind == 6 then
					addr.near @a3, lp_s_missing
				end
				invoke _lp_append
			end
			if iidx >=s 0 then
				addr_stack @a0, frame.buf
				addr_stack @a1, frame.pos
				a2 = 1023
				addr.near @a3, lp_s_path
				invoke _lp_append
				// _lp_append_path needs buf/pos/cap/pidx/iidx
				addr_stack @a0, frame.buf
				a1 = mem64[stack + frame.pos]
				a2 = 1023
				a3 = pidx
				a4 = iidx
				invoke _lp_append_path
				mem64[stack + frame.pos] = r0
			end
			a0 = mem64[stack + frame.file]
			a1 = mem64[stack + frame.line]
			addr_stack @a2, frame.buf
			invoke sys.diag_err
		end
		ret
	end

align 4
// diag_root_missing(plan_idx, root_idx) — report missing root symbol with link location
diag_root_missing:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pidx @ abi.s0, ridx @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(plan: u64, rootp: u64, pos: u64, modname: u64, file: u64, line: u64, buf: u8[512]), align 16
			pidx = a0
			ridx = a1
			t0 = sapphire.LP_SIZE
			t0 *= pidx
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.plan] = t0
			t0 = mem64[t0 + sapphire.LP_ROOTS]
			t1 = sapphire.LR_SIZE
			t1 *= ridx
			t0 += t1
			mem64[stack + frame.rootp] = t0
			t1 = mem64[t0 + sapphire.LR_FILE]
			mem64[stack + frame.file] = t1
			t1 = mem64[t0 + sapphire.LR_LINE]
			mem64[stack + frame.line] = t1
			a0 = mem64[t0 + sapphire.LR_MOD]
			invoke core.mod_ptr
			t1 = mem64[r0 + sapphire.MOD_NAME]
			mem64[stack + frame.modname] = t1
			t0 = 0
			mem64[stack + frame.pos] = t0
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			addr.near @a3, lp_s_link
			invoke _lp_append
			t0 = mem64[stack + frame.plan]
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			a3 = mem64[t0 + sapphire.LP_NAME]
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			addr.near @a3, lp_s_colon
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			addr.near @a3, lp_s_unres1
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			a3 = mem64[stack + frame.modname]
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			addr.near @a3, lp_s_dot
			invoke _lp_append
			t0 = mem64[stack + frame.rootp]
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			a3 = mem64[t0 + sapphire.LR_NAME]
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			addr.near @a3, lp_s_unres2
			invoke _lp_append
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			addr.near @a3, lp_s_rootpath
			invoke _lp_append
			t0 = mem64[stack + frame.rootp]
			addr_stack @a0, frame.buf
			addr_stack @a1, frame.pos
			a2 = 511
			a3 = mem64[t0 + sapphire.LR_NAME]
			invoke _lp_append
			a0 = mem64[stack + frame.file]
			a1 = mem64[stack + frame.line]
			addr_stack @a2, frame.buf
			invoke sys.diag_err
		end
		ret
	end

align 4
// _lp_append_path(buf, pos, cap, plan_idx, item_idx) -> pos
_lp_append_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let buf @ abi.s0, cap @ abi.s1, pidx @ abi.s2, iidx @ abi.s3, pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(plan: u64, chain: u64, depth: u64, cur: i64, k: u64, itemp: u64, regp: u64, modp: u64, tmp: u64), align 16
			buf = a0
			pos = a1
			cap = a2
			pidx = a3
			iidx = a4
			t0 = sapphire.LP_SIZE
			t0 *= pidx
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.plan] = t0
			t1 = mem64[t0 + sapphire.LP_CHAIN]
			if t1 == 0 then
				a0 = mem64[t0 + sapphire.LP_ITEM_LEN]
				a0 <<= 3
				invoke sys.alloc
				t0 = mem64[stack + frame.plan]
				t1 := r0
				mem64[t0 + sapphire.LP_CHAIN] = t1
			end
			mem64[stack + frame.chain] = t1
			t0 = iidx
			mem64[stack + frame.cur] = t0
			t0 = 0
			mem64[stack + frame.depth] = t0
			.lpa_fill:
			t0 = mem64[stack + frame.cur]
			if t0 <s 0 then
				goto .lpa_filled
			end
			t1 = sapphire.LI_SIZE
			t1 *= t0
			t0 = mem64[stack + frame.plan]
			t0 = mem64[t0 + sapphire.LP_ITEMS]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			t1 = mem64[stack + frame.depth]
			t1 <<= 3
			t0 = mem64[stack + frame.chain]
			t0 += t1
			t1 = mem64[stack + frame.cur]
			mem64[t0] = t1
			t0 = mem64[stack + frame.depth]
			t0 += 1
			mem64[stack + frame.depth] = t0
			t0 = mem64[stack + frame.itemp]
			t0 = mem64[t0 + sapphire.LI_PARENT]
			mem64[stack + frame.cur] = t0
			goto .lpa_fill
			.lpa_filled:
			// "root <sym>"
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, lp_s_root
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[stack + frame.plan]
			t0 = mem64[t0 + sapphire.LP_ITEMS]
			t1 = sapphire.LI_SIZE
			t1 *= iidx
			t0 += t1
			t1 = mem64[t0 + sapphire.LI_ROOT]
			t0 = sapphire.LR_SIZE
			t0 *= t1
			t1 = mem64[stack + frame.plan]
			t1 = mem64[t1 + sapphire.LP_ROOTS]
			t0 += t1
			t0 = mem64[t0 + sapphire.LR_NAME]
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = t0
			invoke sys.buf_append_cstr
			pos = r0
			// reversed region chain
			t0 = mem64[stack + frame.depth]
			mem64[stack + frame.k] = t0
			.lpa_chain:
			t0 = mem64[stack + frame.k]
			if t0 == 0 then
				goto .lpa_done
			end
			t0 -= 1
			mem64[stack + frame.k] = t0
			t0 <<= 3
			t1 = mem64[stack + frame.chain]
			t0 += t1
			t0 = mem64[t0]
			mem64[stack + frame.cur] = t0
			t1 = mem64[stack + frame.cur]
			t0 = sapphire.LI_SIZE
			t0 *= t1
			t1 = mem64[stack + frame.plan]
			t1 = mem64[t1 + sapphire.LP_ITEMS]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			t0 = mem64[t0 + sapphire.LI_RID]
			mem64[stack + frame.regp] = t0
			t0 = mem64[stack + frame.itemp]
			t0 = mem64[t0 + sapphire.LI_MOD]
			mem64[stack + frame.modp] = t0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, lp_s_arrow
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[stack + frame.modp]
			a0 = t0
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_NAME]
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = t0
			invoke sys.buf_append_cstr
			pos = r0
			a0 = buf
			a1 = pos
			a2 = cap
			addr.near @a3, lp_s_dot
			invoke sys.buf_append_cstr
			pos = r0
			t0 = mem64[stack + frame.regp]
			a0 = t0
			invoke core.reg_ptr
			t0 = mem64[r0 + sapphire.RG_NAME]
			a0 = buf
			a1 = pos
			a2 = cap
			a3 = t0
			invoke sys.buf_append_cstr
			pos = r0
			goto .lpa_chain
			.lpa_done:
			r0 = pos
		end
		ret
	end

align 4
// add_region(ctx, rid, target_name_ptr) -> 1 ok
add_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, rid @ abi.s1, name @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(planp: u64, itemp: u64, len: u64, cap: u64, ncap: u64, items: u64, nitem: u64, bytes: u64, src: u64, dst: u64, reg: u64, mod: u64, ex: u64, off: u64), align 16
			ctx = a0
			rid = a1
			name = a2
			r0 = 1
			if rid <s 0 then
				goto .ar_ret
			end
			t0 = mem64[state + sapphire.ST_REG_LEN]
			if rid >=s t0 then
				goto .ar_ret
			end
			t0 = mem64[ctx + LK_REGMAP]
			t1 = rid
			t1 <<= 3
			t0 += t1
			t1 = mem64[t0]
			a0 = -1
			if t1 == a0 then
				goto .ar_new
			end
			// already planned: count deduplicated reference
			mem64[stack + frame.ex] = t1
			t0 = mem64[ctx + LK_PLAN]
			t1 = sapphire.LP_SIZE
			t1 *= t0
			t0 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.planp] = t0
			t0 = mem64[t0 + sapphire.LP_ITEMS]
			t1 = mem64[stack + frame.ex]
			a0 = sapphire.LI_SIZE
			t1 *= a0
			t0 += t1
			t1 = mem64[t0 + sapphire.LI_DUP]
			t1 += 1
			mem64[t0 + sapphire.LI_DUP] = t1
			goto .ar_ret
			.ar_new:
			a0 = rid
			invoke core.reg_ptr
			mem64[stack + frame.reg] = r0
			t1 = mem64[r0 + sapphire.RG_MOD]
			mem64[stack + frame.mod] = t1
			t0 = mem64[ctx + LK_PLAN]
			t1 = sapphire.LP_SIZE
			t1 *= t0
			t0 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.planp] = t0
			t1 = mem64[t0 + sapphire.LP_ITEMS]
			mem64[stack + frame.items] = t1
			t1 = mem64[t0 + sapphire.LP_ITEM_LEN]
			mem64[stack + frame.len] = t1
			t1 = mem64[t0 + sapphire.LP_ITEM_CAP]
			mem64[stack + frame.cap] = t1
			t1 = mem64[stack + frame.len]
			t0 = mem64[stack + frame.cap]
			if t1 <u t0 then
				goto .ar_append
			end
			if t0 == 0 then
				t0 = 8
			else
				t0 <<= 1
			end
			mem64[stack + frame.ncap] = t0
			a0 = t0
			t1 = sapphire.LI_SIZE
			a0 *= t1
			invoke sys.alloc
			mem64[stack + frame.nitem] = r0
			t1 = mem64[stack + frame.items]
			mem64[stack + frame.src] = t1
			mem64[stack + frame.dst] = r0
			t0 = mem64[stack + frame.len]
			t1 = sapphire.LI_SIZE
			t0 *= t1
			mem64[stack + frame.bytes] = t0
			.ar_copy:
			t0 = mem64[stack + frame.bytes]
			if t0 == 0 then
				goto .ar_copy_done
			end
			t1 = mem64[stack + frame.src]
			a0 = mem64[t1]
			t1 = mem64[stack + frame.dst]
			mem64[t1] = a0
			t0 = mem64[stack + frame.src]
			t0 += 8
			mem64[stack + frame.src] = t0
			t0 = mem64[stack + frame.dst]
			t0 += 8
			mem64[stack + frame.dst] = t0
			t0 = mem64[stack + frame.bytes]
			t0 -= 8
			mem64[stack + frame.bytes] = t0
			goto .ar_copy
			.ar_copy_done:
			t0 = mem64[stack + frame.nitem]
			mem64[stack + frame.items] = t0
			t1 = mem64[stack + frame.planp]
			mem64[t1 + sapphire.LP_ITEMS] = t0
			t0 = mem64[stack + frame.ncap]
			mem64[t1 + sapphire.LP_ITEM_CAP] = t0
			.ar_append:
			t0 = mem64[stack + frame.len]
			t1 = sapphire.LI_SIZE
			t0 *= t1
			t1 = mem64[stack + frame.items]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			mem64[t0 + sapphire.LI_RID] = rid
			t1 = mem64[stack + frame.mod]
			mem64[t0 + sapphire.LI_MOD] = t1
			t1 = mem64[ctx + LK_PARENT]
			mem64[t0 + sapphire.LI_PARENT] = t1
			t1 = mem64[ctx + LK_ROOT]
			mem64[t0 + sapphire.LI_ROOT] = t1
			t1 = mem64[ctx + LK_REF_FILE]
			mem64[t0 + sapphire.LI_REF_FILE] = t1
			t1 = mem64[ctx + LK_REF_LINE]
			mem64[t0 + sapphire.LI_REF_LINE] = t1
			mem64[t0 + sapphire.LI_REF_SYM] = name
			t1 = mem64[ctx + LK_FROM]
			mem64[t0 + sapphire.LI_FROM_SYM] = t1
			t1 = 0
			mem64[t0 + sapphire.LI_DUP] = t1
			mem64[t0 + sapphire.LI_CLASS] = t1
			mem64[t0 + sapphire.LI_EXPLICIT] = t1
			mem64[t0 + sapphire.LI_EMITTED] = t1
			t1 = mem64[stack + frame.len]
			mem64[t0 + sapphire.LI_SEQ] = t1
			t1 += 1
			t0 = mem64[stack + frame.planp]
			mem64[t0 + sapphire.LP_ITEM_LEN] = t1
			t0 = mem64[ctx + LK_REGMAP]
			t1 = rid
			t1 <<= 3
			t0 += t1
			t1 = mem64[stack + frame.len]
			mem64[t0] = t1
			r0 = 1
			.ar_ret:
		end
		ret
	end

// ============================================================================
// Reachability: symbols, constants, expressions and region statements
// ============================================================================

align 4
// note_symbol(ctx, sym_idx) -> 1 ok / 0 diagnosed
note_symbol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, sid @ abi.s1, symp @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cur: i64, hops: u64, kind: u64, regv: i64, modv: u64, name: u64, sv_from: u64, sv_df: u64, sv_dl: u64, seenp: u64), align 16
			ctx = a0
			sid = a1
			r0 = 1
			if sid <s 0 then
				goto .ns_ret
			end
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			if sid >=s t0 then
				goto .ns_ret
			end
			t0 = mem64[ctx + LK_SYM_SEEN]
			mem64[stack + frame.seenp] = t0
			t1 = sid
			t0 += t1
			t1:32 = mem8[t0]
			if t1:32 == 0 then
				goto .ns_mark
			end
			// Already visited: count deduplicated region ownership
			a0 = sid
			invoke core.sym_ptr
			symp = r0
			t0 = mem64[symp + sapphire.SM_KIND]
			if t0 == sapphire.SYM_LABEL then
				goto .ns_seen_lbl
			end
			if t0 == sapphire.SYM_PRIVATE_LABEL then
				goto .ns_seen_lbl
			end
			if t0 == sapphire.SYM_LOCAL_LABEL then
				goto .ns_seen_lbl
			end
			goto .ns_ret
			.ns_seen_lbl:
			t0 = mem64[symp + sapphire.SM_REG_IDX]
			if t0 <s 0 then
				goto .ns_ret
			end
			a0 = ctx
			a1 = t0
			a2 = mem64[symp + sapphire.SM_NAME]
			invoke add_region
			goto .ns_ret
			.ns_mark:
			t1 = 1
			mem8[t0] = t1:32
			t0 = sid
			mem64[stack + frame.cur] = t0
			t0 = 0
			mem64[stack + frame.hops] = t0
			.ns_loop:
			t0 = mem64[stack + frame.cur]
			a0 = t0
			invoke core.sym_ptr
			symp = r0
			t0 = mem64[symp + sapphire.SM_KIND]
			mem64[stack + frame.kind] = t0
			if t0 == sapphire.SYM_ALIAS then
				a0 = mem64[stack + frame.cur]
				invoke core.resolve_alias_sym
				if r0 <s 0 then
					goto .ns_alias_unres
				end
				mem64[stack + frame.cur] = r0
				t0 = mem64[stack + frame.hops]
				t0 += 1
				mem64[stack + frame.hops] = t0
				t1 = mem64[state + sapphire.ST_SYM_LEN]
				if t0 >u t1 then
					goto .ns_alias_unres
				end
				t0 = mem64[stack + frame.seenp]
				t1 = mem64[stack + frame.cur]
				t0 += t1
				t1:32 = mem8[t0]
				if t1:32 ~= 0 then
					goto .ns_ret
				end
				t1 = 1
				mem8[t0] = t1:32
				goto .ns_loop
			end
			if t0 == sapphire.SYM_CONST then
				t0 = mem64[ctx + LK_FROM]
				mem64[stack + frame.sv_from] = t0
				t0 = mem64[ctx + LK_DEF_FILE]
				mem64[stack + frame.sv_df] = t0
				t0 = mem64[ctx + LK_DEF_LINE]
				mem64[stack + frame.sv_dl] = t0
				t0 = mem64[symp + sapphire.SM_FILE]
				mem64[ctx + LK_DEF_FILE] = t0
				t0 = mem64[symp + sapphire.SM_LINE]
				mem64[ctx + LK_DEF_LINE] = t0
				t0 = mem64[symp + sapphire.SM_NAME]
				mem64[ctx + LK_FROM] = t0
				a0 = ctx
				a1 = mem64[symp + sapphire.SM_ADDR]
				a2 = mem64[symp + sapphire.SM_MOD]
				a3 = mem64[symp + sapphire.SM_PARENT]
				a4 = mem64[symp + sapphire.SM_REG_IDX]
				invoke link_walk_expr
				t0 = mem64[stack + frame.sv_from]
				mem64[ctx + LK_FROM] = t0
				t0 = mem64[stack + frame.sv_df]
				mem64[ctx + LK_DEF_FILE] = t0
				t0 = mem64[stack + frame.sv_dl]
				mem64[ctx + LK_DEF_LINE] = t0
				goto .ns_ret
			end
			if t0 == sapphire.SYM_EXTERN then
				goto .ns_ret
			end
			t0 = mem64[symp + sapphire.SM_MOD]
			mem64[stack + frame.modv] = t0
			t0 = mem64[symp + sapphire.SM_REG_IDX]
			mem64[stack + frame.regv] = t0
			t0 = mem64[symp + sapphire.SM_NAME]
			mem64[stack + frame.name] = t0
			t0 = mem64[stack + frame.regv]
			if t0 <s 0 then
				t0 = mem64[stack + frame.modv]
				if t0 == 0 then
					goto .ns_ret
				end
				goto .ns_unplaced
			end
			a0 = ctx
			a1 = mem64[stack + frame.regv]
			a2 = mem64[stack + frame.name]
			invoke add_region
			goto .ns_ret
			.ns_alias_unres:
			t0 = mem64[symp + sapphire.SM_MOD]
			mem64[stack + frame.modv] = t0
			t0 = mem64[symp + sapphire.SM_NAME]
			mem64[stack + frame.name] = t0
			.ns_unres:
			a0 = mem64[ctx + LK_PLAN]
			a1 = mem64[ctx + LK_PARENT]
			t0 = 4
			a2 = t0
			a3 = mem64[stack + frame.name]
			a4 = mem64[stack + frame.modv]
			invoke report_diag
			t0 = 0
			mem64[ctx + LK_OK] = t0
			r0 = 0
			goto .ns_ret
			.ns_unplaced:
			a0 = mem64[ctx + LK_PLAN]
			a1 = mem64[ctx + LK_PARENT]
			t0 = 5
			a2 = t0
			a3 = mem64[stack + frame.name]
			a4 = mem64[stack + frame.modv]
			invoke report_diag
			t0 = 0
			mem64[ctx + LK_OK] = t0
			r0 = 0
			.ns_ret:
		end
		ret
	end

align 4
// link_walk_expr(ctx, Expr*, mod_id, scope, src_reg)
link_walk_expr:
	do
		let ctx_in @ abi.arg0, expr_in @ abi.arg1, mod_in @ abi.arg2, scope_in @ abi.arg3, sreg_in @ abi.arg4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0
		let ctx @ abi.s0, expr @ abi.s1, mod_id @ abi.s2, scope @ abi.s3, sreg @ abi.s4
		if expr_in == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_p: u64, rp_arr: u64, rp_len: u64, rp_i: u64, rp_cur: u64, hit: u64), align 16
			ctx = ctx_in
			expr = expr_in
			mod_id = mod_in
			scope = scope_in
			sreg = sreg_in
			// record reference site from expression node
			t0 = mem64[expr + sapphire.EX_FILE]
			if t0 == 0 then
				t0 = mem64[ctx + LK_DEF_FILE]
			end
			mem64[ctx + LK_REF_FILE] = t0
			t0 = mem64[expr + sapphire.EX_LINE]
			if t0 == 0 then
				t0 = mem64[ctx + LK_DEF_LINE]
			end
			mem64[ctx + LK_REF_LINE] = t0
			t0:32 = mem32[expr + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_INT then
			elseif t0 == sapphire.EXPR_DOLLAR then
			elseif t0 == sapphire.EXPR_UNARY then
				a0 = ctx
				a1 = mem64[expr + sapphire.EX_A]
				a2 = mod_id
				a3 = scope
				a4 = sreg
				invoke link_walk_expr
			elseif t0 == sapphire.EXPR_RELOC then
				a0 = ctx
				a1 = mem64[expr + sapphire.EX_A]
				a2 = mod_id
				a3 = scope
				a4 = sreg
				invoke link_walk_expr
			elseif t0 == sapphire.EXPR_BINARY then
				a0 = ctx
				a1 = mem64[expr + sapphire.EX_A]
				a2 = mod_id
				a3 = scope
				a4 = sreg
				invoke link_walk_expr
				a0 = ctx
				a1 = mem64[expr + sapphire.EX_B]
				a2 = mod_id
				a3 = scope
				a4 = sreg
				invoke link_walk_expr
			elseif t0 == sapphire.EXPR_PRIV_SYM then
				a0 = ctx
				a1 = mem64[expr + sapphire.EX_LO]
				invoke note_symbol
			elseif t0 == sapphire.EXPR_LOCAL then
				if scope >=s 0 then
					a0 = scope
					a1 = mem64[expr + sapphire.EX_B]
					invoke core.find_local_sym
					t1 = r0
					if t1 >=s 0 then
						a0 = ctx
						a1 = t1
						invoke note_symbol
					end
				end
			elseif t0 == sapphire.EXPR_QUAL then
				a0 = mod_id
				a1 = mem64[expr + sapphire.EX_A]
				invoke core.find_mod_in_scope
				t1 = r0
				if t1 >=s 0 then
					a0 = t1
					a1 = mem64[expr + sapphire.EX_B]
					invoke core.find_ordinary_sym
					t1 = r0
					if t1 >=s 0 then
						a0 = ctx
						a1 = t1
						invoke note_symbol
					end
				else
					a0 = mem64[expr + sapphire.EX_A]
					a1 = mem64[expr + sapphire.EX_B]
					invoke sys.str_join_dot
					a1 = r0
					a0 = mod_id
					invoke core.find_ordinary_sym
					t1 = r0
					if t1 >=s 0 then
						a0 = ctx
						a1 = t1
						invoke note_symbol
					end
				end
			else
				// EXPR_SYM: region param binding first, then module ordinary symbol
				t1 = 0
				mem64[stack + frame.hit] = t1
				if sreg >=s 0 then
					a0 = sreg
					invoke core.reg_ptr
					mem64[stack + frame.reg_p] = r0
					t0 = mem64[r0 + sapphire.RG_PARAM_LEN]
					if t0 ~= 0 then
						mem64[stack + frame.rp_len] = t0
						t1 = mem64[r0 + sapphire.RG_PARAMS]
						mem64[stack + frame.rp_arr] = t1
						t1 = 0
						mem64[stack + frame.rp_i] = t1
						while t1 <s t0 do
							t0 = sapphire.RP_SIZE
							a0 = t1
							a0 *= t0
							t0 = mem64[stack + frame.rp_arr]
							a0 += t0
							mem64[stack + frame.rp_cur] = a0
							a0 = mem64[a0 + sapphire.RP_NAME]
							a1 = mem64[expr + sapphire.EX_B]
							invoke sys.streq
							if r0 ~= 0 then
								t0 = 1
								mem64[stack + frame.hit] = t0
								t0 = mem64[stack + frame.rp_cur]
								a1 = mem64[t0 + sapphire.RP_ARG]
								if a1 ~= 0 then
									a0 = ctx
									a2 = mem64[t0 + sapphire.RP_ARG_MOD]
									a3 = mem64[t0 + sapphire.RP_ARG_SCOPE]
									a4 = mem64[t0 + sapphire.RP_ARG_REGION]
									invoke link_walk_expr
								else
									a0 = ctx
									a1 = mem64[t0 + sapphire.RP_DEFAULT]
									t1 = mem64[stack + frame.reg_p]
									a2 = mem64[t1 + sapphire.RG_MOD]
									a3 = -1
									a4 = sreg
									invoke link_walk_expr
								end
								t0 = mem64[stack + frame.rp_len]
								t1 = t0
							else
								t1 = mem64[stack + frame.rp_i]
								t1 += 1
								mem64[stack + frame.rp_i] = t1
								t0 = mem64[stack + frame.rp_len]
							end
						end
					end
				end
				t0 = mem64[stack + frame.hit]
				if t0 == 0 then
					a0 = mod_id
					a1 = mem64[expr + sapphire.EX_B]
					invoke core.find_ordinary_sym
					t1 = r0
					if t1 >=s 0 then
						a0 = ctx
						a1 = t1
						invoke note_symbol
					end
				end
			end
		end
		ret
	end

align 4
// link_scan_stmt_refs(ctx, Stmt*)
link_scan_stmt_refs:
	do
		let ctx_in @ abi.arg0, stmt_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, idx @ abi.s1, nops @ abi.s2, base @ abi.s3, op_p @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mod_id: u64, scope: u64, src_reg: u64), align 16
			ctx = ctx_in
			t0 = mem64[stmt_in + sapphire.SN_MOD]
			mem64[stack + frame.mod_id] = t0
			t0 = mem64[stmt_in + sapphire.SN_SCOPE]
			mem64[stack + frame.scope] = t0
			t0 = mem64[stmt_in + sapphire.SN_SRC_REG]
			mem64[stack + frame.src_reg] = t0
			t0 = mem64[stmt_in + sapphire.SN_FILE]
			mem64[ctx + LK_DEF_FILE] = t0
			t0 = mem64[stmt_in + sapphire.SN_LINE]
			mem64[ctx + LK_DEF_LINE] = t0
			t0:32 = mem32[stmt_in + sapphire.SN_KIND]
			if t0 == sapphire.STMT_DATA then
				base = mem64[stmt_in + sapphire.SN_ARG2]
				nops = mem64[stmt_in + sapphire.SN_ARG3]
				idx = 0
				while idx <s nops do
					t0 = sapphire.DI_SIZE
					op_p = idx
					op_p *= t0
					op_p += base
					t0 = mem64[op_p + sapphire.DI_KIND]
					if t0 == 0 then
						a0 = ctx
						a1 = mem64[op_p + sapphire.DI_PTR]
						a2 = mem64[stack + frame.mod_id]
						a3 = mem64[stack + frame.scope]
						a4 = mem64[stack + frame.src_reg]
						invoke link_walk_expr
					end
					idx += 1
				end
			elseif t0 == sapphire.STMT_INSN then
				t0 = mem64[state + sapphire.ST_ARCH]
				if t0 == sapphire.ARCH_AARCH64 then
					base = mem64[stmt_in + sapphire.SN_ARG1]
					nops = mem64[base + a64_enc.AI_NOPS]
					idx = 0
					while idx <s nops do
						t0 = a64_enc.AO_SIZE
						op_p = idx
						op_p *= t0
						op_p += base
						op_p += a64_enc.AI_OPS
						t0:32 = mem16[op_p + a64_enc.AO_KIND]
						if t0 == a64_enc.AOP_IMM then
							a0 = ctx
							a1 = mem64[op_p + a64_enc.AO_E]
							a2 = mem64[stack + frame.mod_id]
							a3 = mem64[stack + frame.scope]
							a4 = mem64[stack + frame.src_reg]
							invoke link_walk_expr
						elseif t0 == a64_enc.AOP_MOD then
							a1 = mem64[op_p + a64_enc.AO_B]
							if a1 ~= 0 then
								a0 = ctx
								a2 = mem64[stack + frame.mod_id]
								a3 = mem64[stack + frame.scope]
								a4 = mem64[stack + frame.src_reg]
								invoke link_walk_expr
							end
						elseif t0 == a64_enc.AOP_MEM then
							t1:32 = mem16[op_p + a64_enc.AO_A]
							if t1 <=s a64_enc.AMEM_POST then
								a1 = mem64[op_p + a64_enc.AO_E]
								if a1 ~= 0 then
									a0 = ctx
									a2 = mem64[stack + frame.mod_id]
									a3 = mem64[stack + frame.scope]
									a4 = mem64[stack + frame.src_reg]
									invoke link_walk_expr
								end
							elseif t1 == a64_enc.AMEM_REG then
								a1 = mem64[op_p + a64_enc.AO_G]
								if a1 ~= 0 then
									a0 = ctx
									a2 = mem64[stack + frame.mod_id]
									a3 = mem64[stack + frame.scope]
									a4 = mem64[stack + frame.src_reg]
									invoke link_walk_expr
								end
							end
						end
						idx += 1
					end
				else
					base = mem64[stmt_in + sapphire.SN_ARG1]
					nops:32 = mem8[base + x86_enc.XI_NOPS]
					idx = 0
					while idx <s nops do
						t0 = x86_enc.XO_SIZE
						op_p = idx
						op_p *= t0
						op_p += base
						op_p += x86_enc.XI_OPS
						t0:32 = mem8[op_p + x86_enc.XO_KIND]
						if t0 == x86_enc.XOP_IMM then
							a0 = ctx
							a1 = mem64[op_p + x86_enc.XO_BASE_CLS]
							a2 = mem64[stack + frame.mod_id]
							a3 = mem64[stack + frame.scope]
							a4 = mem64[stack + frame.src_reg]
							invoke link_walk_expr
						elseif t0 == x86_enc.XOP_MEM then
							a1 = mem64[op_p + x86_enc.XO_DISP]
							if a1 ~= 0 then
								a0 = ctx
								a2 = mem64[stack + frame.mod_id]
								a3 = mem64[stack + frame.scope]
								a4 = mem64[stack + frame.src_reg]
								invoke link_walk_expr
							end
						elseif t0 == x86_enc.XOP_FAR_PTR then
							a0 = ctx
							a1 = mem64[op_p + x86_enc.XO_BASE_CLS]
							a2 = mem64[stack + frame.mod_id]
							a3 = mem64[stack + frame.scope]
							a4 = mem64[stack + frame.src_reg]
							invoke link_walk_expr
							a0 = ctx
							a1 = mem64[op_p + x86_enc.XO_BASE_NUM]
							a2 = mem64[stack + frame.mod_id]
							a3 = mem64[stack + frame.scope]
							a4 = mem64[stack + frame.src_reg]
							invoke link_walk_expr
						end
						idx += 1
					end
				end
			end
		end
		ret
	end

align 4
// process_region(ctx, rid) -> 1 ok / 0 fail
process_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let a3 @ abi.arg3, a4 @ abi.arg4
		let ctx @ abi.s0, rid @ abi.s1, reg @ abi.s2, arr @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64, from_name: u64, stmtp: u64, kind: u64, symp: u64, child: u64, rname: u64), align 16
			ctx = a0
			rid = a1
			r0 = 1
			a0 = rid
			invoke core.reg_ptr
			reg = r0
			t0 = mem64[reg + sapphire.RG_PARAM_LEN]
			if t0 == 0 then
				goto .pr_params_ok
			end
			t0 = mem64[reg + sapphire.RG_EMITTED]
			if t0 ~= 0 then
				goto .pr_params_ok
			end
			a0 = mem64[ctx + LK_PLAN]
				a1 = mem64[ctx + LK_PARENT]
				t0 = 3
				a2 = t0
				a3 = mem64[reg + sapphire.RG_NAME]
				t0 = mem64[reg + sapphire.RG_MOD]
				a4 = t0
				invoke report_diag
				t0 = 0
				mem64[ctx + LK_OK] = t0
			r0 = 0
			goto .pr_ret
			.pr_params_ok:
			t0 = mem64[reg + sapphire.RG_NAME]
			mem64[stack + frame.from_name] = t0
			mem64[ctx + LK_FROM] = t0
			t0 = mem64[reg + sapphire.RG_STMT_LEN]
			mem64[stack + frame.i] = t0
			t0 = mem64[reg + sapphire.RG_STMTS]
			arr = t0
			// Manually/plan-emitted regions consume RG_STMTS; traverse the pre-emit
			// snapshot instead so placement never hides reachable dependencies.
			t0 = mem64[stack + frame.i]
			if t0 == 0 then
				t1 = mem64[reg + sapphire.RG_LINK_STMTS]
				if t1 ~= 0 then
					arr = t1
					t1 = mem64[reg + sapphire.RG_LINK_STMT_LEN]
					mem64[stack + frame.i] = t1
				end
			end
			cnt = 0
			.pr_loop:
			t0 = mem64[stack + frame.i]
			if cnt >=s t0 then
				goto .pr_done
			end
			t0 = sapphire.SN_SIZE
			t0 *= cnt
			t0 += arr
			mem64[stack + frame.stmtp] = t0
			t1:32 = mem32[t0 + sapphire.SN_KIND]
			mem64[stack + frame.kind] = t1
			if t1 == 0 then
				a0 = mem64[t0 + sapphire.SN_ARG1]
				if a0 >=s 0 then
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_NAME]
					t1:32 = mem8[t0]
					if t1:32 ~= 0 then
						mem64[stack + frame.from_name] = t0
						mem64[ctx + LK_FROM] = t0
					end
				end
			elseif t1 == sapphire.STMT_ANCHOR then
				a0 = mem64[t0 + sapphire.SN_ARG1]
				if a0 >=s 0 then
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_NAME]
					t1:32 = mem8[t0]
					if t1:32 ~= 0 then
						mem64[stack + frame.from_name] = t0
						mem64[ctx + LK_FROM] = t0
					end
				end
			elseif t1 == sapphire.STMT_EMIT_REG then
				t1 = mem64[t0 + sapphire.SN_ARG1]
				mem64[stack + frame.child] = t1
				if t1 >=s 0 then
					t0 = mem64[state + sapphire.ST_REG_LEN]
					if t1 <s t0 then
						t0 = mem64[stack + frame.stmtp]
						t1 = mem64[t0 + sapphire.SN_FILE]
						mem64[ctx + LK_REF_FILE] = t1
						t1 = mem64[t0 + sapphire.SN_LINE]
						mem64[ctx + LK_REF_LINE] = t1
						a0 = mem64[stack + frame.child]
						invoke core.reg_ptr
						mem64[stack + frame.rname] = r0
						t1 = mem64[r0 + sapphire.RG_NAME]
						a0 = ctx
						a1 = mem64[stack + frame.child]
						a2 = t1
						invoke add_region
					end
				end
			elseif t1 == sapphire.STMT_INSN then
				a0 = ctx
				a1 = mem64[stack + frame.stmtp]
				invoke link_scan_stmt_refs
				t0 = mem64[ctx + LK_OK]
				if t0 == 0 then
					r0 = 0
					goto .pr_ret
				end
			elseif t1 == sapphire.STMT_DATA then
				a0 = ctx
				a1 = mem64[stack + frame.stmtp]
				invoke link_scan_stmt_refs
				t0 = mem64[ctx + LK_OK]
				if t0 == 0 then
					r0 = 0
					goto .pr_ret
				end
			end
			cnt += 1
			goto .pr_loop
			.pr_done:
			.pr_ret:
		end
		ret
	end

// ============================================================================
// Classification, Plan Build, Emission and Report
// ============================================================================

align 4
// classify_region(reg_ptr) -> (ret0=class 1..4, ret1=0 ok / 1 unclassified / 2 ambiguous)
classify_region:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let reg @ abi.s0, attrs @ abi.s1, nm @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cls: u64, err: u64), align 16
			reg = a0
			t0 = 0
			mem64[stack + frame.cls] = t0
			t0 = 0
			mem64[stack + frame.err] = t0
			attrs = mem64[reg + sapphire.RG_ATTRS]
			nm = mem64[reg + sapphire.RG_NAME]
			// W^X / permission ambiguity checks
			t0 = attrs
			t0 &= sapphire.REG_ATTR_EXEC
			if t0 ~= 0 then
				t0 = attrs
				movi @t1, 42
				t0 &= t1
				if t0 ~= 0 then
					t0 = 2
					mem64[stack + frame.err] = t0
					goto .cr_ret
				end
				t0 = sapphire.LINK_CLS_TEXT
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			t0 = attrs
			t0 &= sapphire.REG_ATTR_RELRO
			if t0 ~= 0 then
				t0 = attrs
				movi @t1, 10
				t0 &= t1
				if t0 ~= 0 then
					t0 = 2
					mem64[stack + frame.err] = t0
					goto .cr_ret
				end
				t0 = sapphire.LINK_CLS_RODATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			t0 = attrs
			t0 &= sapphire.REG_ATTR_NOBITS
			if t0 ~= 0 then
				t0 = sapphire.LINK_CLS_BSS
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			t0 = attrs
			t0 &= sapphire.REG_ATTR_WRITE
			if t0 ~= 0 then
				t0 = sapphire.LINK_CLS_DATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			t0 = attrs
			t0 &= sapphire.REG_ATTR_ALLOC
			if t0 ~= 0 then
				t0 = sapphire.LINK_CLS_RODATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			// Name-based defaults when explicit attributes omitted
			t0:32 = mem8[nm]
			if t0:32 == '.' then
				nm += 1
			end
			a0 = nm
			addr.near @a1, lp_n_text
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_TEXT
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			a0 = nm
			addr.near @a1, lp_n_rodata
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_RODATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			a0 = nm
			addr.near @a1, lp_n_rdata
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_RODATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			a0 = nm
			addr.near @a1, lp_n_relro
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_RODATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			a0 = nm
			addr.near @a1, lp_n_data
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_DATA
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			a0 = nm
			addr.near @a1, lp_n_bss
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_BSS
				mem64[stack + frame.cls] = t0
				goto .cr_ret
			end
			t0 = 0
			mem64[stack + frame.cls] = t0
			t0 = 1
			mem64[stack + frame.err] = t0
			.cr_ret:
			r0 = mem64[stack + frame.cls]
			r1 = mem64[stack + frame.err]
		end
		ret
	end

align 4
// build_plan(plan_idx) -> 1 ok / 0 fail
build_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let r1 @ abi.ret1
		let pidx @ abi.s0, ctx @ abi.s1, i @ abi.s2, n @ abi.s3, ridx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(planp: u64, rootsp: u64, rootp: u64, itemp: u64, sid: u64, regp: u64, reglen: u64, cls: u64, ridv: u64, modv: u64, nm: u64, rmap: u64, sseen: u64, cseen: u64, tmp: u64), align 16
			pidx = a0
			t0 = sapphire.LP_SIZE
			t0 *= pidx
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.planp] = t0
			t1 = mem64[t0 + sapphire.LP_BUILT]
			if t1 ~= 0 then
				t1 = mem64[t0 + sapphire.LP_FAILED]
				if t1 ~= 0 then
					r0 = 0
				else
					r0 = 1
				end
				goto .bp_ret
			end
			t1 = mem64[t0 + sapphire.LP_ROOT_LEN]
			if t1 == 0 then
				t0 = mem64[stack + frame.planp]
				t1 = 1
				mem64[t0 + sapphire.LP_BUILT] = t1
				mem64[t0 + sapphire.LP_FAILED] = t1
				r0 = 0
				goto .bp_ret
			end
			t0 = mem64[state + sapphire.ST_REG_LEN]
			mem64[stack + frame.reglen] = t0
			a0 = t0
			a0 <<= 3
			invoke sys.alloc
			mem64[stack + frame.rmap] = r0
			i = 0
			.bp_rmap_init:
			t0 = mem64[stack + frame.reglen]
			if i >=s t0 then
				goto .bp_rmap_done
			end
			t1 = i
			t1 <<= 3
			t0 = mem64[stack + frame.rmap]
			t0 += t1
			t1 = -1
			mem64[t0] = t1
			i += 1
			goto .bp_rmap_init
			.bp_rmap_done:
			a0 = mem64[state + sapphire.ST_SYM_LEN]
			a0 += 8
			invoke sys.alloc
			mem64[stack + frame.sseen] = r0
			a0 = mem64[state + sapphire.ST_SYM_LEN]
			a0 += 8
			invoke sys.alloc
			mem64[stack + frame.cseen] = r0
			a0 = LK_SIZE
			invoke sys.alloc
			ctx = r0
			mem64[ctx + LK_PLAN] = pidx
			t0 = mem64[stack + frame.rmap]
			mem64[ctx + LK_REGMAP] = t0
			t0 = mem64[stack + frame.sseen]
			mem64[ctx + LK_SYM_SEEN] = t0
			t0 = mem64[stack + frame.cseen]
			mem64[ctx + LK_CONST_SEEN] = t0
			t0 = 1
			mem64[ctx + LK_OK] = t0
			// Resolve roots
			t0 = mem64[stack + frame.planp]
			t1 = mem64[t0 + sapphire.LP_ROOTS]
			mem64[stack + frame.rootsp] = t1
			n = mem64[t0 + sapphire.LP_ROOT_LEN]
			ridx = 0
			.bp_root_loop:
			if ridx >=s n then
				goto .bp_roots_done
			end
			t0 = sapphire.LR_SIZE
			t0 *= ridx
			t1 = mem64[stack + frame.rootsp]
			t0 += t1
			mem64[stack + frame.rootp] = t0
			a0 = mem64[t0 + sapphire.LR_MOD]
			a1 = mem64[t0 + sapphire.LR_NAME]
			invoke core.find_ordinary_sym
			mem64[stack + frame.sid] = r0
			if r0 <s 0 then
				a0 = pidx
				a1 = ridx
				invoke diag_root_missing
				t0 = mem64[stack + frame.planp]
				t1 = 1
				mem64[t0 + sapphire.LP_BUILT] = t1
				mem64[t0 + sapphire.LP_FAILED] = t1
				r0 = 0
				goto .bp_ret
			end
			t0 = mem64[stack + frame.rootp]
			t1 = mem64[stack + frame.sid]
			mem64[t0 + sapphire.LR_SYM] = t1
			t1 = -1
			mem64[ctx + LK_PARENT] = t1
			mem64[ctx + LK_ROOT] = ridx
			t1 = mem64[t0 + sapphire.LR_NAME]
			mem64[ctx + LK_FROM] = t1
			t1 = mem64[t0 + sapphire.LR_FILE]
			mem64[ctx + LK_DEF_FILE] = t1
			mem64[ctx + LK_REF_FILE] = t1
			t1 = mem64[t0 + sapphire.LR_LINE]
			mem64[ctx + LK_DEF_LINE] = t1
			mem64[ctx + LK_REF_LINE] = t1
			a0 = ctx
			a1 = mem64[stack + frame.sid]
			invoke note_symbol
			t0 = mem64[ctx + LK_OK]
			if t0 == 0 then
				goto .bp_fail
			end
			ridx += 1
			goto .bp_root_loop
			.bp_roots_done:
			// BFS over planned regions
			i = 0
			.bp_bfs:
			t0 = mem64[stack + frame.planp]
			n = mem64[t0 + sapphire.LP_ITEM_LEN]
			if i >=s n then
				goto .bp_bfs_done
			end
			t1 = sapphire.LI_SIZE
			t1 *= i
			t0 = mem64[t0 + sapphire.LP_ITEMS]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			mem64[ctx + LK_PARENT] = i
			t1 = mem64[t0 + sapphire.LI_ROOT]
			mem64[ctx + LK_ROOT] = t1
			t1 = mem64[t0 + sapphire.LI_REF_FILE]
			mem64[ctx + LK_REF_FILE] = t1
			mem64[ctx + LK_DEF_FILE] = t1
			t1 = mem64[t0 + sapphire.LI_REF_LINE]
			mem64[ctx + LK_REF_LINE] = t1
			mem64[ctx + LK_DEF_LINE] = t1
			a0 = ctx
			a1 = mem64[t0 + sapphire.LI_RID]
			invoke process_region
			t0 = mem64[ctx + LK_OK]
			if t0 == 0 then
				goto .bp_fail
			end
			i += 1
			goto .bp_bfs
			.bp_bfs_done:
			// Classify all planned regions
			t0 = mem64[stack + frame.planp]
			n = mem64[t0 + sapphire.LP_ITEM_LEN]
			i = 0
			.bp_cls_loop:
			if i >=s n then
				goto .bp_cls_done
			end
			t1 = sapphire.LI_SIZE
			t1 *= i
			t0 = mem64[stack + frame.planp]
			t0 = mem64[t0 + sapphire.LP_ITEMS]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			a0 = mem64[t0 + sapphire.LI_RID]
			invoke core.reg_ptr
			mem64[stack + frame.regp] = r0
			t1 = mem64[r0 + sapphire.RG_EMITTED]
			if t1 ~= 0 then
				t1 = 1
				t0 = mem64[stack + frame.itemp]
				mem64[t0 + sapphire.LI_EXPLICIT] = t1
				goto .bp_cls_next
			end
			a0 := r0
			invoke classify_region
			mem64[stack + frame.cls] = r0
			t0 = r1
			if t0 ~= 0 then
				t1 = mem64[stack + frame.regp]
				a0 = pidx
				a1 = i
				a2 = t0
				a3 = mem64[t1 + sapphire.RG_NAME]
				a4 = mem64[t1 + sapphire.RG_MOD]
				invoke report_diag
				goto .bp_fail
			end
			t0 = mem64[stack + frame.itemp]
			t1 = mem64[stack + frame.cls]
			mem64[t0 + sapphire.LI_CLASS] = t1
			.bp_cls_next:
			i += 1
			goto .bp_cls_loop
			.bp_cls_done:
			t0 = mem64[stack + frame.planp]
			t1 = 1
			mem64[t0 + sapphire.LP_BUILT] = t1
			t0 = 0
			t1 = mem64[stack + frame.planp]
			mem64[t1 + sapphire.LP_FAILED] = t0
			r0 = 1
			goto .bp_ret
			.bp_fail:
			t0 = mem64[stack + frame.planp]
			t1 = 1
			mem64[t0 + sapphire.LP_BUILT] = t1
			mem64[t0 + sapphire.LP_FAILED] = t1
			r0 = 0
			.bp_ret:
		end
		ret
	end

align 4
// emit_plan_section(arg0=plan_name, arg1=section_name, arg2=file, arg3=line)
// -> ret0 = 0 (not a link plan), 1 (emitted ok), -1 (link diagnostic/error)
emit_plan_section:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pname @ abi.s0, sname @ abi.s1, file @ abi.s2, line @ abi.s3, pidx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(planp: u64, cls: u64, n: u64, i: u64, itemp: u64, ridv: u64, regp: u64), align 16
			pname = a0
			sname = a1
			file = a2
			line = a3
			a0 = pname
			invoke find_plan
			if r0 <s 0 then
				r0 = 0
				goto .eps_ret
			end
			pidx = r0
			t0 = sapphire.LP_SIZE
			t0 *= pidx
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.planp] = t0
			t0 = mem64[t0 + sapphire.LP_BUILT]
			if t0 == 0 then
				a0 = pidx
				invoke build_plan
				if r0 == 0 then
					r0 = -1
					goto .eps_ret
				end
			end
			t0 = mem64[stack + frame.planp]
			t0 = mem64[t0 + sapphire.LP_FAILED]
			if t0 ~= 0 then
				r0 = -1
				goto .eps_ret
			end
			a0 = sname
			addr.near @a1, lp_n_text
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_TEXT
				mem64[stack + frame.cls] = t0
				goto .eps_cls_ok
			end
			a0 = sname
			addr.near @a1, lp_n_rodata
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_RODATA
				mem64[stack + frame.cls] = t0
				goto .eps_cls_ok
			end
			a0 = sname
			addr.near @a1, lp_n_data
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_DATA
				mem64[stack + frame.cls] = t0
				goto .eps_cls_ok
			end
			a0 = sname
			addr.near @a1, lp_n_bss
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.LINK_CLS_BSS
				mem64[stack + frame.cls] = t0
				goto .eps_cls_ok
			end
			a0 = file
			a1 = line
			addr.near @a2, lp_e_badsection
			invoke sys.diag_err
			r0 = -1
			goto .eps_ret
			.eps_cls_ok:
			t0 = mem64[stack + frame.planp]
			t1 = mem64[t0 + sapphire.LP_ITEM_LEN]
			mem64[stack + frame.n] = t1
			t1 = 0
			mem64[stack + frame.i] = t1
			.eps_loop:
			t0 = mem64[stack + frame.i]
			t1 = mem64[stack + frame.n]
			if t0 >=s t1 then
				goto .eps_done
			end
			t1 = sapphire.LI_SIZE
			t1 *= t0
			t0 = mem64[stack + frame.planp]
			t0 = mem64[t0 + sapphire.LP_ITEMS]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			t1 = mem64[t0 + sapphire.LI_EMITTED]
			if t1 ~= 0 then
				goto .eps_next
			end
			t1 = mem64[t0 + sapphire.LI_CLASS]
			t0 = mem64[stack + frame.cls]
			if t1 ~= t0 then
				goto .eps_next
			end
			t0 = mem64[stack + frame.itemp]
			t1 = mem64[t0 + sapphire.LI_RID]
			mem64[stack + frame.ridv] = t1
			a0 = t1
			invoke core.reg_ptr
			mem64[stack + frame.regp] = r0
			t0 = mem64[r0 + sapphire.RG_EMITTED]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.itemp]
				t1 = 1
				mem64[t0 + sapphire.LI_EMITTED] = t1
				mem64[t0 + sapphire.LI_EXPLICIT] = t1
				goto .eps_next
			end
			a0 = mem64[stack + frame.ridv]
			invoke capture_emitted
			a0 = mem64[stack + frame.ridv]
			invoke core_decl.emit_region_into_current
			t0 = mem64[stack + frame.itemp]
			t1 = 1
			mem64[t0 + sapphire.LI_EMITTED] = t1
			.eps_next:
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .eps_loop
			.eps_done:
			r0 = 1
			.eps_ret:
		end
		ret
	end

align 4
// write_link_report(arg0=report_path) -> 0 ok / -1 error
write_link_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, buf @ abi.s1, cap @ abi.s2, plan_len @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, planp: u64, j: u64, n: u64, itemp: u64, rootp: u64, rootsp: u64, tmp: u64, tmp2: u64, cap_init: u64), align 16
			path = a0
			plan_len = mem64[state + sapphire.ST_LINK_LEN]
			t0 = 512
			t1 = plan_len
			t1 <<= 8
			t0 += t1
			mem64[stack + frame.cap_init] = t0
			i = 0
			.lr_cap_loop:
			if i >=s plan_len then
				goto .lr_cap_done
			end
			t0 = sapphire.LP_SIZE
			t0 *= i
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			t1 = mem64[t0 + sapphire.LP_ROOT_LEN]
			a0 = 160
			t1 *= a0
			t0 = mem64[stack + frame.cap_init]
			t0 += t1
			mem64[stack + frame.cap_init] = t0
			t1 = sapphire.LP_SIZE
			t1 *= i
			t0 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			t1 = mem64[t0 + sapphire.LP_ITEM_LEN]
			a0 = 768
			t1 *= a0
			t0 = mem64[stack + frame.cap_init]
			t0 += t1
			mem64[stack + frame.cap_init] = t0
			i += 1
			goto .lr_cap_loop
			.lr_cap_done:
			cap = mem64[stack + frame.cap_init]
		.retry_report:
			a0 = cap
			a0 += 1
			invoke sys.alloc
			buf = r0
			t0 = 0
			mem64[stack + frame.pos] = t0
			i = 0
			.lr_plan_loop:
			if i >=s plan_len then
				goto .lr_plans_done
			end
			t0 = sapphire.LP_SIZE
			t0 *= i
			t1 = mem64[state + sapphire.ST_LINK_PLANS]
			t0 += t1
			mem64[stack + frame.planp] = t0
			// link <name>
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_link
			invoke _lp_append
			t0 = mem64[stack + frame.planp]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = mem64[t0 + sapphire.LP_NAME]
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_colon
			invoke _lp_append
			// roots=<n>
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_roots
			invoke _lp_append
			a0 = buf
			a1 = mem64[stack + frame.pos]
			a2 = cap
			t0 = mem64[stack + frame.planp]
			a3 = mem64[t0 + sapphire.LP_ROOT_LEN]
			invoke _lp_append_u64
			mem64[stack + frame.pos] = r0
			// regions=<m>
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_regions
			invoke _lp_append
			a0 = buf
			a1 = mem64[stack + frame.pos]
			a2 = cap
			t0 = mem64[stack + frame.planp]
			a3 = mem64[t0 + sapphire.LP_ITEM_LEN]
			invoke _lp_append_u64
			mem64[stack + frame.pos] = r0
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_nl
			invoke _lp_append
			// roots
			t0 = mem64[stack + frame.planp]
			t1 = mem64[t0 + sapphire.LP_ROOT_LEN]
			mem64[stack + frame.n] = t1
			t0 = mem64[t0 + sapphire.LP_ROOTS]
			mem64[stack + frame.rootsp] = t0
			t0 = 0
			mem64[stack + frame.j] = t0
			.lr_root_loop:
			t0 = mem64[stack + frame.j]
			t1 = mem64[stack + frame.n]
			if t0 >=s t1 then
				goto .lr_regions
			end
			t1 = sapphire.LR_SIZE
			t1 *= t0
			t0 = t1
			t1 = mem64[stack + frame.rootsp]
			t0 += t1
			mem64[stack + frame.rootp] = t0
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_rootline
			invoke _lp_append
			t0 = mem64[stack + frame.rootp]
			a0 = mem64[t0 + sapphire.LR_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_NAME]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = t0
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_dot
			invoke _lp_append
			t0 = mem64[stack + frame.rootp]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = mem64[t0 + sapphire.LR_NAME]
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_nl
			invoke _lp_append
			t0 = mem64[stack + frame.j]
			t0 += 1
			mem64[stack + frame.j] = t0
			goto .lr_root_loop
			.lr_regions:
			t0 = mem64[stack + frame.planp]
			t1 = mem64[t0 + sapphire.LP_ITEM_LEN]
			mem64[stack + frame.n] = t1
			t0 = 0
			mem64[stack + frame.j] = t0
			.lr_item_loop:
			t0 = mem64[stack + frame.j]
			t1 = mem64[stack + frame.n]
			if t0 >=s t1 then
				goto .lr_plan_next
			end
			t1 = sapphire.LI_SIZE
			t1 *= t0
			t0 = t1
			t1 = mem64[stack + frame.planp]
			t1 = mem64[t1 + sapphire.LP_ITEMS]
			t0 += t1
			mem64[stack + frame.itemp] = t0
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_region
			invoke _lp_append
			// region <mod>.<region> owner=<mod> (<mod path>)
			t0 = mem64[stack + frame.itemp]
			a0 = mem64[t0 + sapphire.LI_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_NAME]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = t0
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_dot
			invoke _lp_append
			t0 = mem64[stack + frame.itemp]
			a0 = mem64[t0 + sapphire.LI_RID]
			invoke core.reg_ptr
			t0 = mem64[r0 + sapphire.RG_NAME]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = t0
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_owner
			invoke _lp_append
			t0 = mem64[stack + frame.itemp]
			a0 = mem64[t0 + sapphire.LI_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_NAME]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = t0
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_paren
			invoke _lp_append
			t0 = mem64[stack + frame.itemp]
			a0 = mem64[t0 + sapphire.LI_MOD]
			invoke core.mod_ptr
			t0 = mem64[r0 + sapphire.MOD_PATH]
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = t0
			invoke _lp_append
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_rparen
			invoke _lp_append
			// section=<class>
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_section
			invoke _lp_append
			t0 = mem64[stack + frame.itemp]
			t1 = mem64[t0 + sapphire.LI_CLASS]
			addr.near @a3, lp_s_unknown
			if t1 == sapphire.LINK_CLS_TEXT then
				addr.near @a3, lp_n_text
			elseif t1 == sapphire.LINK_CLS_RODATA then
				addr.near @a3, lp_n_rodata
			elseif t1 == sapphire.LINK_CLS_DATA then
				addr.near @a3, lp_n_data
			elseif t1 == sapphire.LINK_CLS_BSS then
				addr.near @a3, lp_n_bss
			end
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			invoke _lp_append
			// status= planned|explicit
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_status
			invoke _lp_append
			t0 = mem64[stack + frame.itemp]
			t1 = mem64[t0 + sapphire.LI_EXPLICIT]
			addr.near @t0, lp_s_planned
			if t1 ~= 0 then
				addr.near @t0, lp_s_explicit
			end
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			a3 = t0
			invoke _lp_append
			// dedup=<n>
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_dedup
			invoke _lp_append
			a0 = buf
			a1 = mem64[stack + frame.pos]
			a2 = cap
			t0 = mem64[stack + frame.itemp]
			a3 = mem64[t0 + sapphire.LI_DUP]
			invoke _lp_append_u64
			mem64[stack + frame.pos] = r0
			// path=<root -> ...>
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_path
			invoke _lp_append
			a0 = buf
			a1 = mem64[stack + frame.pos]
			a2 = cap
			a3 = i
			a4 = mem64[stack + frame.j]
			invoke _lp_append_path
			mem64[stack + frame.pos] = r0
			a0 = buf
			addr_stack @a1, frame.pos
			a2 = cap
			addr.near @a3, lp_s_nl
			invoke _lp_append
			t0 = mem64[stack + frame.j]
			t0 += 1
			mem64[stack + frame.j] = t0
			goto .lr_item_loop
			.lr_plan_next:
			i += 1
			goto .lr_plan_loop
			.lr_plans_done:
			t0 = mem64[stack + frame.pos]
			if t0 >=u cap then
				cap <<= 1
				goto .retry_report
			end
			a0 = path
			a1 = buf
			a2 = mem64[stack + frame.pos]
			invoke sys.write_file
			if r0 ~= 0 then
				r0 = -1
			else
				r0 = 0
			end
		end
		ret
	end

// ============================================================================
// String Constants
// ============================================================================

align 4
lp_s_link:       byte "link ", 0
lp_s_colon:      byte ": ", 0
lp_s_dot:        byte ".", 0
lp_s_arrow:      byte " -> ", 0
lp_s_nl:         byte "\n", 0
lp_s_root:       byte "root ", 0
lp_s_roots:      byte " roots=", 0
lp_s_regions:    byte " regions=", 0
lp_s_rootline:   byte "root ", 0
lp_s_region:     byte "  region ", 0
lp_s_owner:      byte " owner=", 0
lp_s_paren:      byte " (", 0
lp_s_rparen:     byte ")", 0
lp_s_section:    byte " section=", 0
lp_s_dedup:      byte " dedup=", 0
lp_s_status:     byte " status=", 0
lp_s_planned:    byte "planned", 0
lp_s_explicit:   byte "explicit", 0
lp_s_path:       byte " path=", 0
lp_s_rootpath:   byte " path=root ", 0
lp_s_unknown:    byte "unknown", 0

lp_n_text:       byte "text", 0
lp_n_rodata:     byte "rodata", 0
lp_n_rdata:      byte "rdata", 0
lp_n_relro:      byte "relro", 0
lp_n_data:       byte "data", 0
lp_n_bss:        byte "bss", 0

lp_s_uncls1:     byte "region '", 0
lp_s_uncls2:     byte "' has no unambiguous section class; emit it explicitly or add exec/alloc/write/nobits", 0
lp_s_ambig1:     byte "region '", 0
lp_s_ambig2:     byte "' has conflicting attributes; emit it explicitly or fix its attributes", 0
lp_s_param1:     byte "parameterized region '", 0
lp_s_param2:     byte "' requires explicit emit with arguments", 0
lp_s_unres1:     byte "unresolved reference '", 0
lp_s_unres2:     byte "'", 0
lp_s_unplaced1:  byte "imported symbol '", 0
lp_s_unplaced2:  byte "' is not in a named region; place it in a classified region", 0
lp_s_missing: byte "' has no placement; emit its image section or place it explicitly", 0
lp_e_badsection: byte "unknown link image section (expected text, rodata, data, bss)", 0
