// src/test_runner.asm — Portable `sapphire test` subcommand
// Pure portable Sapphire assembly (sysv_x64 + aapcs64 + darwin_a64), 100% contract-verified.
// Discovers `test_*.asm` / `*_test.asm` recursively (or runs a single .asm file),
// builds each with `<self> build --target <abi> <file> -o <tmp>`, and executes
// natively or via auto-detected / user-specified QEMU runner.

// ============================================================================
// Contracts
// ============================================================================

contract has_substr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract is_test_asm_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end

contract collect_tests
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract detect_qemu
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract target_name_for_abi
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end

contract tr_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract tr_json_item
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_test_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

if_abi sysv_x64
	TR_HOST_ABI   = sapphire.ABI_SYSV_X64
	TR_HOST_LINUX = 1
elseif_abi aapcs64
	TR_HOST_ABI   = sapphire.ABI_AAPCS64
	TR_HOST_LINUX = 1
elseif_abi darwin_a64
	TR_HOST_ABI   = sapphire.ABI_DARWIN_A64
	TR_HOST_LINUX = 0
else
	TR_HOST_ABI   = sapphire.ABI_SYSV_X64
	TR_HOST_LINUX = 0
end

// ============================================================================
// String Literals
// ============================================================================

tr_s_tests:      byte "tests", 0
tr_s_dot:        byte ".", 0
tr_s_dotdot:     byte "..", 0
tr_s_build:      byte "build", 0
tr_s_target:     byte "--target", 0
tr_s_sign_macho: byte "--sign-macho", 0
tr_s_o:          byte "-o", 0
tr_s_self_fb:    byte "./sapphire", 0
tr_s_tmp_pfx:    byte "/tmp/sapphire_test_", 0
tr_s_us:         byte "_", 0
tr_s_sysv_x64:   byte "sysv_x64", 0
tr_s_win64_x64:  byte "win64_x64", 0
tr_s_darwin_x64: byte "darwin_x64", 0
tr_s_aapcs64:    byte "aapcs64", 0
tr_s_win64_a64:  byte "win64_a64", 0
tr_s_darwin_a64: byte "darwin_a64", 0
tr_s_qemu_a64_1: byte "/usr/bin/qemu-aarch64", 0
tr_s_qemu_a64_2: byte "/usr/bin/qemu-aarch64-static", 0
tr_s_qemu_x64_1: byte "/usr/bin/qemu-x86_64", 0
tr_s_qemu_x64_2: byte "/usr/bin/qemu-x86_64-static", 0
tr_s_pass:       byte "  PASS  ", 0
tr_s_fail:       byte "  FAIL  ", 0
tr_s_skip:       byte "  SKIP  ", 0
tr_s_sp2:        byte "  ", 0
tr_s_build_fail: byte " (build failed)\n", 0
tr_s_rc_pre:     byte " (exit=", 0
tr_s_rc_suf:     byte ")\n", 0
tr_s_no_runner:  byte " (no runner for target)\n", 0
tr_s_nl:         byte "\n", 0
tr_s_sum1:       byte "# test summary: ", 0
tr_s_sum2:       byte " passed, ", 0
tr_s_sum3:       byte " failed, ", 0
tr_s_sum4:       byte " skipped\n", 0
tr_s_notests:    byte "sapphire test: no matching tests found\n", 0
tr_s_bad_tgt:    byte "sapphire test: --target requires a full ABI profile (e.g. sysv_x64, aapcs64, darwin_a64)\n", 0
tr_s_no_path:    byte "sapphire test: path not found: ", 0
tr_j_open:       byte "{\"tests\":[", 0
tr_j_tgt:        byte "{\"target\":", 0
tr_j_file:       byte ",\"file\":", 0
tr_j_status:     byte ",\"status\":", 0
tr_j_rc:         byte ",\"exit_code\":", 0
tr_j_reason:     byte ",\"reason\":", 0
tr_j_st_pass:    byte "pass", 0
tr_j_st_fail:    byte "fail", 0
tr_j_st_skip:    byte "skip", 0
tr_j_rsn_build:  byte "build failed", 0
tr_j_rsn_norun:  byte "no runner for target", 0
tr_j_mid_ok:     byte "],\"ok\":true,\"summary\":{\"passed\":", 0
tr_j_mid_fail:   byte "],\"ok\":false,\"summary\":{\"passed\":", 0
tr_j_sum_f:      byte ",\"failed\":", 0
tr_j_sum_s:      byte ",\"skipped\":", 0
tr_j_end:        byte "}}\n", 0
tr_j_empty:      byte "{\"tests\":[],\"ok\":true,\"summary\":{\"passed\":0,\"failed\":0,\"skipped\":0}}\n", 0

align 4

// has_substr(arg0=haystack_cstr, arg1=needle_cstr) -> ret0=1 if needle in haystack else 0
has_substr:
	do
		let hay @ abi.arg0, ndl @ abi.arg1, i @ abi.arg2, j @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if ndl == 0 then
			res = 1
			ret
		end
		c2 = mem8[ndl]
		if c2:32 == 0 then
			res = 1
			ret
		end
		i = 0
		while hay == hay do
			c1 = mem8[hay + i]
			if c1:32 == 0 then
				res = 0
				ret
			end
			j = 0
			while hay == hay do
				c2 = mem8[ndl + j]
				if c2:32 == 0 then
					res = 1
					ret
				end
				c1 = i
				c1 += j
				c1 = mem8[hay + c1]
				if c1:32 ~= c2:32 then
					break
				end
				j += 1
			end
			i += 1
		end
		res = 0
		ret
	end

// is_test_asm_name(arg0=fname_cstr) -> ret0=1 if `test_*.asm` or `*_test.asm`, else 0
is_test_asm_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let nm @ abi.s0
		frame save abi.lr, abi.s0, align 16
			nm = a0
			invoke sys.strlen
			if r0 <u 9 then
				r0 = 0
				goto .itan_ret
			end
			// Must end with ".asm"
			a1 = nm
			a1 += r0
			a1 -= 4
			t0 = mem8[a1 + 0]
			if t0:32 ~= '.' then
				r0 = 0
				goto .itan_ret
			end
			t0 = mem8[a1 + 1]
			if t0:32 ~= 'a' then
				r0 = 0
				goto .itan_ret
			end
			t0 = mem8[a1 + 2]
			if t0:32 ~= 's' then
				r0 = 0
				goto .itan_ret
			end
			t0 = mem8[a1 + 3]
			if t0:32 ~= 'm' then
				r0 = 0
				goto .itan_ret
			end

			// Check prefix "test_"
			t0 = mem8[nm + 0]
			if t0:32 == 't' then
				t0 = mem8[nm + 1]
				if t0:32 == 'e' then
					t0 = mem8[nm + 2]
					if t0:32 == 's' then
						t0 = mem8[nm + 3]
						if t0:32 == 't' then
							t0 = mem8[nm + 4]
							if t0:32 == '_' then
								r0 = 1
								goto .itan_ret
							end
						end
					end
				end
			end

			// Check suffix "_test.asm"
			a1 = nm
			a1 += r0
			a1 -= 9
			t0 = mem8[a1 + 0]
			if t0:32 == '_' then
				t0 = mem8[a1 + 1]
				if t0:32 == 't' then
					t0 = mem8[a1 + 2]
					if t0:32 == 'e' then
						t0 = mem8[a1 + 3]
						if t0:32 == 's' then
							t0 = mem8[a1 + 4]
							if t0:32 == 't' then
								r0 = 1
								goto .itan_ret
							end
						end
					end
				end
			end
			r0 = 0
			.itan_ret:
		end
		ret
	end

// collect_tests(arg0=dir_cstr, arg1=filter_or_0, arg2=arr_ptr_slot*, arg3=len_slot*, arg4=cap_slot*)
// Recursively appends matching test file paths (dynamic doubling array, zero fixed cap).
collect_tests:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_dir @ abi.s0, s_ents @ abi.s1, s_cnt @ abi.s2, s_i @ abi.s3, s_full @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_flt: u64, f_arrp: u64, f_lenp: u64, f_capp: u64, f_nm: u64, f_isd: u64), align 16
			s_dir = a0
			mem64[stack + frame.f_flt] = a1
			mem64[stack + frame.f_arrp] = a2
			mem64[stack + frame.f_lenp] = a3
			mem64[stack + frame.f_capp] = a4

			a0 = s_dir
			invoke sys.list_dir
			if r0 == 0 then
				goto .ct_ret
			end
			s_ents = r0
			s_cnt = r1
			s_i = 0
			while s_i <u s_cnt do
				t0 = s_i
				t0 <<= 4
				t0 += s_ents
				a0 = mem64[t0 + 0]
				t1 = mem64[t0 + 8]
				mem64[stack + frame.f_nm] = a0
				mem64[stack + frame.f_isd] = t1

				// Skip hidden entries ('.', '..', '.git', '.cache', etc.)
				t0 = mem8[a0]
				if t0:32 == '.' then
					s_i += 1
					continue
				end

				a1 = a0
				a0 = s_dir
				invoke sys.path_join
				s_full = r0

				t0 = mem64[stack + frame.f_isd]
				if t0 ~= 0 then
					a0 = s_full
					a1 = mem64[stack + frame.f_flt]
					a2 = mem64[stack + frame.f_arrp]
					a3 = mem64[stack + frame.f_lenp]
					a4 = mem64[stack + frame.f_capp]
					invoke collect_tests
				else
					a0 = mem64[stack + frame.f_nm]
					invoke is_test_asm_name
					if r0 ~= 0 then
						a0 = s_full
						a1 = mem64[stack + frame.f_flt]
						invoke has_substr
						if r0 ~= 0 then
							// Append s_full to dynamic array
							a2 = mem64[stack + frame.f_lenp]
							a3 = mem64[stack + frame.f_capp]
							t0 = mem64[a2]
							t1 = mem64[a3]
							if t0 >=u t1 then
								if t1 == 0 then
									t1 = 32
								else
									t1 <<= 1
								end
								mem64[a3] = t1
								a0 = t1
								a0 <<= 3
								invoke sys.alloc
								a3 := r0
								a4 = mem64[stack + frame.f_arrp]
								a1 = mem64[a4]
								a2 = mem64[stack + frame.f_lenp]
								t1 = mem64[a2]
								t0 = 0
								while t0 <u t1 do
									a0 = mem64[a1 + t0 * 8]
									mem64[a3 + t0 * 8] = a0
									t0 += 1
								end
								mem64[a4] = a3
							end
							a4 = mem64[stack + frame.f_arrp]
							a1 = mem64[a4]
							a2 = mem64[stack + frame.f_lenp]
							t0 = mem64[a2]
							mem64[a1 + t0 * 8] = s_full
							t0 += 1
							mem64[a2] = t0
						end
					end
				end
				s_i += 1
			end
			.ct_ret:
		end
		ret
	end

// tr_append_u64(arg0=buf, arg1=pos, arg2=cap, arg3=u64_val) -> ret0=new_pos
// Full 64-bit unsigned hex formatter (zero u16 truncation on high Linux PIDs, 100% portable).
tr_append_u64:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap_in @ abi.arg2, val_in @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let buf @ abi.s0, pos @ abi.s1, cap @ abi.s2, val @ abi.s3, n @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(digs: u8[20]), align 16
			buf = buf_in
			pos = pos_in
			cap = cap_in
			val = val_in
			n = 0
			if val == 0 then
				t0 = '0'
				mem8[stack + frame.digs] = t0:32
				n = 1
			else
				while val >u 0 do
					t0 = val
					t0 &= 15
					if t0 <u 10 then
						t0 += '0'
					else
						t0 += 87
					end
					addr_stack @t1, frame.digs
					mem8[t1 + n] = t0:32
					n += 1
					val >>= 4
				end
			end
			while n >u 0 do
				n -= 1
				if pos <u cap then
					addr_stack @t1, frame.digs
					t0 = mem8[t1 + n]
					mem8[buf + pos] = t0:32
					pos += 1
				end
			end
			t0 = 0
			mem8[buf + pos] = t0:32
			r0 := pos
		end
		ret
	end

// target_name_for_abi(arg0=ABI_*) -> ret0=cstr*
target_name_for_abi:
	do
		let abi_id @ abi.arg0, r0 @ abi.ret0
		match abi_id
			when sapphire.ABI_SYSV_X64 then
				addr.near @r0, tr_s_sysv_x64
			when sapphire.ABI_WIN64_X64 then
				addr.near @r0, tr_s_win64_x64
			when sapphire.ABI_DARWIN_X64 then
				addr.near @r0, tr_s_darwin_x64
			when sapphire.ABI_AAPCS64 then
				addr.near @r0, tr_s_aapcs64
			when sapphire.ABI_WIN64_A64 then
				addr.near @r0, tr_s_win64_a64
			when sapphire.ABI_DARWIN_A64 then
				addr.near @r0, tr_s_darwin_a64
			else
				addr.near @r0, tr_s_sysv_x64
		end
		ret
	end

// detect_qemu(arg0=target_abi, arg1=user_qemu_or_0) -> ret0=runner_cstr (0=native, 1=unrunnable/skip, >1=qemu_path)
detect_qemu:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let tgt @ abi.s0, uq @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			tgt = a0
			uq = a1
			// Native execution check
			if tgt == TR_HOST_ABI then
				r0 = 0
				goto .dq_ret
			end

			// Explicit --qemu override
			if uq ~= 0 then
				r0 = uq
				goto .dq_ret
			end

			// Auto-detect Linux user-mode QEMU for cross-arch Linux ELF64 targets
			a0 = TR_HOST_LINUX
			if a0 ~= 0 then
				if tgt == sapphire.ABI_AAPCS64 then
					addr.near @a0, tr_s_qemu_a64_1
					invoke sys.file_exists
					if r0 ~= 0 then
						addr.near @r0, tr_s_qemu_a64_1
						goto .dq_ret
					end
					addr.near @a0, tr_s_qemu_a64_2
					invoke sys.file_exists
					if r0 ~= 0 then
						addr.near @r0, tr_s_qemu_a64_2
						goto .dq_ret
					end
				elseif tgt == sapphire.ABI_SYSV_X64 then
					addr.near @a0, tr_s_qemu_x64_1
					invoke sys.file_exists
					if r0 ~= 0 then
						addr.near @r0, tr_s_qemu_x64_1
						goto .dq_ret
					end
					addr.near @a0, tr_s_qemu_x64_2
					invoke sys.file_exists
					if r0 ~= 0 then
						addr.near @r0, tr_s_qemu_x64_2
						goto .dq_ret
					end
				end
			end
			r0 = 1
			.dq_ret:
		end
		ret
	end

// tr_json_item(arg0=target_cstr, arg1=file_cstr, arg2=status_cstr, arg3=exit_code, arg4=reason_cstr_or_0)
tr_json_item:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let s_tgt @ abi.s0, s_file @ abi.s1, s_st @ abi.s2, s_rc @ abi.s3, s_rsn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_tgt = a0
			s_file = a1
			s_st = a2
			s_rc = a3
			s_rsn = a4
			addr.near @a0, tr_j_tgt
			invoke sys.out_cstr
			a0 = s_tgt
			invoke sys.out_json_cstr
			addr.near @a0, tr_j_file
			invoke sys.out_cstr
			a0 = s_file
			invoke sys.out_json_cstr
			addr.near @a0, tr_j_status
			invoke sys.out_cstr
			a0 = s_st
			invoke sys.out_json_cstr
			addr.near @a0, tr_j_rc
			invoke sys.out_cstr
			a0 = s_rc
			invoke sys.out_dec
			if s_rsn ~= 0 then
				addr.near @a0, tr_j_reason
				invoke sys.out_cstr
				a0 = s_rsn
				invoke sys.out_json_cstr
			end
			a0 = '}'
			invoke sys.out_push_byte
		end
		ret
	end

// run_test_cmd(arg0=CliCfg*) -> ret0=exit_code (0 iff failed==0)
run_test_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let cfg @ abi.s0, fi @ abi.s1, ti @ abi.s2, self_exe @ abi.s3, pid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(files: u64, nfiles: u64, fcap: u64, ntgts: u64, tgts: u64[8], n_pass: u64, n_fail: u64, n_skip: u64, cur_file: u64, cur_abi: u64, cur_tname: u64, runner: u64, is_json: u64, j_cnt: u64, argv_b: u64[10], tmp_path: u8[256]), align 16
			cfg = a0
			t0 = 0
			mem64[stack + frame.files] = t0
			mem64[stack + frame.nfiles] = t0
			mem64[stack + frame.fcap] = t0
			mem64[stack + frame.n_pass] = t0
			mem64[stack + frame.n_fail] = t0
			mem64[stack + frame.n_skip] = t0
			mem64[stack + frame.j_cnt] = t0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			mem64[stack + frame.is_json] = t0

			invoke sys.getpid
			pid = r0

			invoke sys.readlink_exe
			if r0 ~= 0 then
				self_exe = r0
			else
				addr.near @self_exe, tr_s_self_fb
			end

			// Resolve target list (default to host ABI if --target omitted)
			t0 = mem64[cfg + cli.CFG_NTARGETS]
			if t0 >s 0 then
				mem64[stack + frame.ntgts] = t0
				ti = 0
				while ti <u t0 do
					a1 = cfg
					a1 += cli.CFG_TARGETS
					a0 = mem64[a1 + ti * 8]
					invoke cli.parse_target
					a2 = mem64[state + sapphire.ST_ABI]
					if a2 == 0 then
						a0 = 2
						addr.near @a1, tr_s_bad_tgt
						invoke sys.write_cstr
						r0 = 2
						goto .rtc_ret
					end
					addr_stack @a1, frame.tgts
					mem64[a1 + ti * 8] = a2
					ti += 1
					t0 = mem64[stack + frame.ntgts]
				end
			else
				t0 = 1
				mem64[stack + frame.ntgts] = t0
				t0 = TR_HOST_ABI
				addr_stack @a1, frame.tgts
				mem64[a1] = t0
			end

			// Discover tests from positional path/dir (default "tests" if dir, else ".")
			a0 = mem64[cfg + cli.CFG_IN]
			if a0 == 0 then
				addr.near @a0, tr_s_tests
				invoke sys.is_dir
				if r0 ~= 0 then
					addr.near @a0, tr_s_tests
				else
					addr.near @a0, tr_s_dot
				end
			end
			mem64[stack + frame.cur_file] = a0
			invoke sys.is_dir
			if r0 ~= 0 then
				a0 = mem64[stack + frame.cur_file]
				a1 = mem64[cfg + cli.CFG_KEY]
				addr_stack @a2, frame.files
				addr_stack @a3, frame.nfiles
				addr_stack @a4, frame.fcap
				invoke collect_tests
			else
				a0 = mem64[stack + frame.cur_file]
				invoke sys.file_exists
				if r0 == 0 then
					a0 = 2
					addr.near @a1, tr_s_no_path
					invoke sys.write_cstr
					a0 = 2
					a1 = mem64[stack + frame.cur_file]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, tr_s_nl
					invoke sys.write_cstr
					r0 = 2
					goto .rtc_ret
				end
				a0 = mem64[stack + frame.cur_file]
				a1 = mem64[cfg + cli.CFG_KEY]
				invoke has_substr
				if r0 ~= 0 then
					a0 = 8
					invoke sys.alloc
					t0 = mem64[stack + frame.cur_file]
					mem64[r0] = t0
					mem64[stack + frame.files] = r0
					t0 = 1
					mem64[stack + frame.nfiles] = t0
					mem64[stack + frame.fcap] = t0
				end
			end

			t0 = mem64[stack + frame.nfiles]
			if t0 == 0 then
				t1 = mem64[stack + frame.is_json]
				if t1 ~= 0 then
					a0 = 1
					addr.near @a1, tr_j_empty
					invoke sys.write_cstr
				else
					a0 = 2
					addr.near @a1, tr_s_notests
					invoke sys.write_cstr
				end
				r0 = 0
				goto .rtc_ret
			end

			t1 = mem64[stack + frame.is_json]
			if t1 ~= 0 then
				t1 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t1
				addr.near @a0, tr_j_open
				invoke sys.out_cstr
			end

			fi = 0
			while fi <u t0 do
				a1 = mem64[stack + frame.files]
				a0 = mem64[a1 + fi * 8]
				mem64[stack + frame.cur_file] = a0

				ti = 0
				t1 = mem64[stack + frame.ntgts]
				while ti <u t1 do
					addr_stack @a1, frame.tgts
					a0 = mem64[a1 + ti * 8]
					mem64[stack + frame.cur_abi] = a0
					invoke target_name_for_abi
					mem64[stack + frame.cur_tname] = r0

					a0 = mem64[stack + frame.cur_abi]
					a1 = mem64[cfg + cli.CFG_TRUST]
					invoke detect_qemu
					mem64[stack + frame.runner] = r0
					if r0 == 1 then
						t0 = mem64[stack + frame.n_skip]
						t0 += 1
						mem64[stack + frame.n_skip] = t0
						t0 = mem64[stack + frame.is_json]
						if t0 ~= 0 then
							t0 = mem64[stack + frame.j_cnt]
							if t0 ~= 0 then
								a0 = ','
								invoke sys.out_push_byte
							end
							t0 += 1
							mem64[stack + frame.j_cnt] = t0
							a0 = mem64[stack + frame.cur_tname]
							a1 = mem64[stack + frame.cur_file]
							addr.near @a2, tr_j_st_skip
							a3 = 0
							addr.near @a4, tr_j_rsn_norun
							invoke tr_json_item
						else
							a0 = 1
							addr.near @a1, tr_s_skip
							invoke sys.write_cstr
							a0 = 1
							a1 = mem64[stack + frame.cur_tname]
							invoke sys.write_cstr
							a0 = 1
							addr.near @a1, tr_s_sp2
							invoke sys.write_cstr
							a0 = 1
							a1 = mem64[stack + frame.cur_file]
							invoke sys.write_cstr
							a0 = 1
							addr.near @a1, tr_s_no_runner
							invoke sys.write_cstr
						end
						ti += 1
						t1 = mem64[stack + frame.ntgts]
						continue
					end

					// Format unique tmp binary path: /tmp/sapphire_test_<pid>_<fi>_<ti>
					addr_stack @a0, frame.tmp_path
					a1 = 0
					a2 = 255
					addr.near @a3, tr_s_tmp_pfx
					invoke sys.buf_append_cstr
					a1 := r0
					addr_stack @a0, frame.tmp_path
					a2 = 255
					a3 = pid
					invoke tr_append_u64
					a1 := r0
					addr_stack @a0, frame.tmp_path
					a2 = 255
					addr.near @a3, tr_s_us
					invoke sys.buf_append_cstr
					a1 := r0
					addr_stack @a0, frame.tmp_path
					a2 = 255
					a3 = fi
					invoke tr_append_u64
					a1 := r0
					addr_stack @a0, frame.tmp_path
					a2 = 255
					addr.near @a3, tr_s_us
					invoke sys.buf_append_cstr
					a1 := r0
					addr_stack @a0, frame.tmp_path
					a2 = 255
					a3 = ti
					invoke tr_append_u64

					// 1. Build: <self_exe> build --target <tname> [--sign-macho] <cur_file> -o <tmp_path>
					addr_stack @a1, frame.argv_b
					mem64[a1 + 0] = self_exe
					addr.near @t0, tr_s_build
					mem64[a1 + 8] = t0
					addr.near @t0, tr_s_target
					mem64[a1 + 16] = t0
					t0 = mem64[stack + frame.cur_tname]
					mem64[a1 + 24] = t0
					t1 = mem64[stack + frame.cur_abi]
					if t1 == sapphire.ABI_DARWIN_A64 then
						addr.near @t0, tr_s_sign_macho
						mem64[a1 + 32] = t0
						t0 = mem64[stack + frame.cur_file]
						mem64[a1 + 40] = t0
						addr.near @t0, tr_s_o
						mem64[a1 + 48] = t0
						addr_stack @t0, frame.tmp_path
						mem64[a1 + 56] = t0
						t0 = 0
						mem64[a1 + 64] = t0
					else
						t0 = mem64[stack + frame.cur_file]
						mem64[a1 + 32] = t0
						addr.near @t0, tr_s_o
						mem64[a1 + 40] = t0
						addr_stack @t0, frame.tmp_path
						mem64[a1 + 48] = t0
						t0 = 0
						mem64[a1 + 56] = t0
					end
					a0 = self_exe
					invoke sys.spawn_wait
					if r0 ~= 0 then
						mem64[stack + frame.runner] = r0
						t0 = mem64[stack + frame.n_fail]
						t0 += 1
						mem64[stack + frame.n_fail] = t0
						t0 = mem64[stack + frame.is_json]
						if t0 ~= 0 then
							t0 = mem64[stack + frame.j_cnt]
							if t0 ~= 0 then
								a0 = ','
								invoke sys.out_push_byte
							end
							t0 += 1
							mem64[stack + frame.j_cnt] = t0
							a0 = mem64[stack + frame.cur_tname]
							a1 = mem64[stack + frame.cur_file]
							addr.near @a2, tr_j_st_fail
							a3 = mem64[stack + frame.runner]
							addr.near @a4, tr_j_rsn_build
							invoke tr_json_item
						else
							a0 = 1
							addr.near @a1, tr_s_fail
							invoke sys.write_cstr
							a0 = 1
							a1 = mem64[stack + frame.cur_tname]
							invoke sys.write_cstr
							a0 = 1
							addr.near @a1, tr_s_sp2
							invoke sys.write_cstr
							a0 = 1
							a1 = mem64[stack + frame.cur_file]
							invoke sys.write_cstr
							a0 = 1
							addr.near @a1, tr_s_build_fail
							invoke sys.write_cstr
						end
					else
						// 2. Make executable & execute: native or via QEMU
						addr_stack @a0, frame.tmp_path
						invoke sys.chmod_exec
						t0 = mem64[stack + frame.runner]
						addr_stack @a1, frame.argv_b
						if t0 == 0 then
							addr_stack @a0, frame.tmp_path
							mem64[a1 + 0] = a0
							t0 = 0
							mem64[a1 + 8] = t0
						else
							a0 = t0
							mem64[a1 + 0] = a0
							addr_stack @t0, frame.tmp_path
							mem64[a1 + 8] = t0
							t0 = 0
							mem64[a1 + 16] = t0
						end
						invoke sys.spawn_wait
						if r0 == 0 then
							t0 = mem64[stack + frame.n_pass]
							t0 += 1
							mem64[stack + frame.n_pass] = t0
							t0 = mem64[stack + frame.is_json]
							if t0 ~= 0 then
								t0 = mem64[stack + frame.j_cnt]
								if t0 ~= 0 then
									a0 = ','
									invoke sys.out_push_byte
								end
								t0 += 1
								mem64[stack + frame.j_cnt] = t0
								a0 = mem64[stack + frame.cur_tname]
								a1 = mem64[stack + frame.cur_file]
								addr.near @a2, tr_j_st_pass
								a3 = 0
								a4 = 0
								invoke tr_json_item
							else
								a0 = 1
								addr.near @a1, tr_s_pass
								invoke sys.write_cstr
								a0 = 1
								a1 = mem64[stack + frame.cur_tname]
								invoke sys.write_cstr
								a0 = 1
								addr.near @a1, tr_s_sp2
								invoke sys.write_cstr
								a0 = 1
								a1 = mem64[stack + frame.cur_file]
								invoke sys.write_cstr
								a0 = 1
								addr.near @a1, tr_s_nl
								invoke sys.write_cstr
							end
						else
							mem64[stack + frame.runner] = r0
							t0 = mem64[stack + frame.n_fail]
							t0 += 1
							mem64[stack + frame.n_fail] = t0
							t0 = mem64[stack + frame.is_json]
							if t0 ~= 0 then
								t0 = mem64[stack + frame.j_cnt]
								if t0 ~= 0 then
									a0 = ','
									invoke sys.out_push_byte
								end
								t0 += 1
								mem64[stack + frame.j_cnt] = t0
								a0 = mem64[stack + frame.cur_tname]
								a1 = mem64[stack + frame.cur_file]
								addr.near @a2, tr_j_st_fail
								a3 = mem64[stack + frame.runner]
								a4 = 0
								invoke tr_json_item
							else
								a0 = 1
								addr.near @a1, tr_s_fail
								invoke sys.write_cstr
								a0 = 1
								a1 = mem64[stack + frame.cur_tname]
								invoke sys.write_cstr
								a0 = 1
								addr.near @a1, tr_s_sp2
								invoke sys.write_cstr
								a0 = 1
								a1 = mem64[stack + frame.cur_file]
								invoke sys.write_cstr
								a0 = 1
								addr.near @a1, tr_s_rc_pre
								invoke sys.write_cstr
								a0 = 1
								a1 = mem64[stack + frame.runner]
								invoke sys.write_dec
								a0 = 1
								addr.near @a1, tr_s_rc_suf
								invoke sys.write_cstr
							end
						end
					end

					// Unlink tmp binary unless --keep-tmp
					t0 = mem64[cfg + cli.CFG_FLAGS]
					t0 &= cli.CFGF_KEEP_TMP
					if t0 == 0 then
						addr_stack @a0, frame.tmp_path
						invoke sys.unlink_file
					end

					ti += 1
					t1 = mem64[stack + frame.ntgts]
				end
				fi += 1
				t0 = mem64[stack + frame.nfiles]
			end

			// Print summary
			t0 = mem64[stack + frame.is_json]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.n_fail]
				if t1 == 0 then
					addr.near @a0, tr_j_mid_ok
				else
					addr.near @a0, tr_j_mid_fail
				end
				invoke sys.out_cstr
				a0 = mem64[stack + frame.n_pass]
				invoke sys.out_dec
				addr.near @a0, tr_j_sum_f
				invoke sys.out_cstr
				a0 = mem64[stack + frame.n_fail]
				invoke sys.out_dec
				addr.near @a0, tr_j_sum_s
				invoke sys.out_cstr
				a0 = mem64[stack + frame.n_skip]
				invoke sys.out_dec
				addr.near @a0, tr_j_end
				invoke sys.out_cstr
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
			else
				a0 = 1
				addr.near @a1, tr_s_sum1
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[stack + frame.n_pass]
				invoke sys.write_dec
				a0 = 1
				addr.near @a1, tr_s_sum2
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[stack + frame.n_fail]
				invoke sys.write_dec
				a0 = 1
				addr.near @a1, tr_s_sum3
				invoke sys.write_cstr
				a0 = 1
				a1 = mem64[stack + frame.n_skip]
				invoke sys.write_dec
				a0 = 1
				addr.near @a1, tr_s_sum4
				invoke sys.write_cstr
			end

			t0 = mem64[stack + frame.n_fail]
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			.rtc_ret:
		end
		ret
	end
