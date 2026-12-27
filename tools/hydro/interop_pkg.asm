// tools/hydro/interop_pkg.asm — Local package manifest (`sapphire.toml`) resolution & import-chain diagnostics
// Included once inside tools/hydro/interop.asm (shares `interop` namespace).

struct PkgEntry, layout=c
	name_ptr: u64
	name_len: u64
	dir_ptr:  u64
	dir_len:  u64
	line:     u64
	next:     u64
end
assert PkgEntry.SIZE == 48

struct PkgManifest, layout=c
	dir_ptr:      u64
	dir_len:      u64
	path_ptr:     u64
	path_len:     u64
	hydro_ptr:    u64
	hydro_len:    u64
	hydro_line:   u64
	sapphire_ptr: u64
	sapphire_len: u64
	entries_head: u64
	parsed_err:   u64
	next:         u64
	entry_ptr:    u64
	entry_len:    u64
	entry_line:   u64
end
assert PkgManifest.SIZE == 120

struct ImpFrame, layout=c
	path_ptr: u64
	path_len: u64
	line:     u64
	prev:     u64
end
assert ImpFrame.SIZE == 32

contract push_imp_frame
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract pop_imp_frame
	inputs    state
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract format_imp_chain
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract emit_cycle_err
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract pkg_has_dotdot
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract pkg_diag_manifest
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract pkg_parse_quoted
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract pkg_lookup_entry
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract pkg_parse_manifest
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract pkg_load_manifest_dir
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract pkg_find_nearest_manifest
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract resolve_pkg_import
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

// ---- String Constants ----
s_pkg_toml:        byte "sapphire.toml", 0
s_pkg_sec_pkg:     byte "package", 0
s_pkg_sec_pkgs:    byte "packages", 0
s_pkg_k_entry:     byte "entry", 0
s_pkg_k_hydro:     byte "hydro", 0
s_pkg_k_sapphire:  byte "sapphire", 0
s_pkg_k_std:       byte "std", 0
s_pkg_err_mixed:   byte "cannot mix [package] entry with legacy sapphire/hydro keys", 0
s_pkg_asm_ext:     byte ".asm", 0
s_pkg_chain_pfx:   byte " (import chain: ", 0
s_pkg_chain_arr:   byte " -> ", 0
s_pkg_chain_end:   byte ")", 0
s_pkg_cyc_pfx:     byte "cyclic .hydro import of '", 0
s_pkg_quote_end:   byte "'", 0
s_pkg_colon_sp:    byte ": ", 0
s_pkg_colon:       byte ":", 0
s_pkg_err_sec_dup: byte "duplicate [package] or [packages] section in manifest", 0
s_pkg_err_sec_ut:  byte "unterminated section header in manifest", 0
s_pkg_err_bad_kv:  byte "malformed key/value in manifest", 0
s_pkg_err_dup_k:   byte "duplicate/ambiguous key in manifest", 0
s_pkg_err_res_std: byte "reserved package name 'std' in [packages]", 0
s_pkg_err_abs:     byte "absolute path not allowed in manifest", 0
s_pkg_err_dotdot:  byte "'..' path traversal not allowed in [package] entry", 0
s_pkg_err_no_toml: byte "package '", 0
s_pkg_err_no_t2:   byte "' has no sapphire.toml at '", 0
s_pkg_err_no_ent:  byte "' does not declare [package] hydro entry in '", 0
s_pkg_err_miss1:   byte "' hydro entry '", 0
s_pkg_err_miss2:   byte "' not found (declared in '", 0
s_pkg_err_miss3:   byte "')", 0
s_pkg_read_error: byte "cannot read package manifest", 0
s_pkg_path_error: byte "package path exceeds resolver storage", 0
s_pkg_no_subpath: byte "mapped package subpath not found", 0
s_pkg_err_sub_dd:  byte "invalid '..' traversal in package subpath import", 0

// ---- Import Chain Stack ----

align 4
push_imp_frame:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let sp_ptr @ abi.s0, sp_len @ abi.s1, sp_line @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sp_ptr := a0
			sp_len := a1
			sp_line := a2
			a0 = ImpFrame.SIZE
			invoke hsys.alloc
			if r0 ~= 0 then
				mem64[r0 + ImpFrame.path_ptr] = sp_ptr
				mem64[r0 + ImpFrame.path_len] = sp_len
				mem64[r0 + ImpFrame.line] = sp_line
				t0 = mem64[state + defs.State.imp_chain]
				mem64[r0 + ImpFrame.prev] = t0
				mem64[state + defs.State.imp_chain] = r0
			end
		end
		ret
	end

align 4
pop_imp_frame:
	do
		let t0 @ abi.t0
		t0 = mem64[state + defs.State.imp_chain]
		if t0 ~= 0 then
			t0 = mem64[t0 + ImpFrame.prev]
			mem64[state + defs.State.imp_chain] = t0
		end
		ret
	end

// format_imp_chain(buf: arg0, pos: arg1, cap: arg2) -> new_pos: ret0
// Appends " (import chain: a -> b -> c)" in root-to-leaf order when active frames exist.
align 4
format_imp_chain:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_pos @ abi.s1, s_cap @ abi.s2, s_cnt @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ptrs: u64[defs.MAX_IMPORT_DEPTH + 1]), align 16
			s_buf := a0
			s_pos := a1
			s_cap := a2
			s_cur = mem64[state + defs.State.imp_chain]
			if s_cur == 0 then
				r0 := s_pos
				goto .ret
			end
			// Include the root as well as the active imports.
			s_cnt = 0
			while s_cur ~= 0 do
				if s_cnt >=u defs.MAX_IMPORT_DEPTH + 1 then
					break
				end
				addr_stack @t0, frame.ptrs
				t1 := s_cnt
				t1 <<= 3
				mem64[t0 + t1] = s_cur
				s_cnt += 1
				s_cur = mem64[s_cur + ImpFrame.prev]
			end
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			addr.near @a3, s_pkg_chain_pfx
			invoke interop.buf_app_cstr
			s_pos := r0

			// Print root -> ... -> leaf
			while s_cnt >u 0 do
				s_cnt -= 1
				addr_stack @t0, frame.ptrs
				t1 := s_cnt
				t1 <<= 3
				s_cur = mem64[t0 + t1]
				a0 := s_buf
				a1 := s_pos
				a2 := s_cap
				a3 = mem64[s_cur + ImpFrame.path_ptr]
				a4 = mem64[s_cur + ImpFrame.path_len]
				invoke interop.buf_app_slice
				s_pos := r0
				if s_cnt >u 0 then
					a0 := s_buf
					a1 := s_pos
					a2 := s_cap
					addr.near @a3, s_pkg_chain_arr
					invoke interop.buf_app_cstr
					s_pos := r0
				end
			end
			a0 := s_buf
			a1 := s_pos
			a2 := s_cap
			addr.near @a3, s_pkg_chain_end
			invoke interop.buf_app_cstr
			s_pos := r0
			r0 := s_pos
		.ret:
		end
		ret
	end

// emit_cycle_err(line: arg0, target_ptr: arg1, target_len: arg2)
align 4
emit_cycle_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let s_line @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_buf @ abi.s3, s_pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ebuf: u8[768]), align 16
			s_line := a0
			s_ptr := a1
			s_len := a2
			addr_stack @s_buf, frame.ebuf
			s_pos = 0
			a0 := s_buf
			a1 := s_pos
			a2 = 760
			addr.near @a3, s_pkg_cyc_pfx
			invoke interop.buf_app_cstr
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 = 760
			a3 := s_ptr
			a4 := s_len
			invoke interop.buf_app_slice
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 = 760
			addr.near @a3, s_pkg_quote_end
			invoke interop.buf_app_cstr
			s_pos := r0
			a0 := s_buf
			a1 := s_pos
			a2 = 760
			invoke format_imp_chain
			s_pos := r0
			a0 := s_line
			a1 := s_buf
			invoke hsys.diag_err
		end
		ret
	end

// ---- Path & TOML Helpers ----

// pkg_has_dotdot(ptr: arg0, len: arg1) -> ret0 (1 if '..' path component exists, else 0)
align 4
pkg_has_dotdot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		a2 = 0
	.loop:
		if a2 >=u a1 then
			r0 = 0
			ret
		end
		t0 = mem8[a0 + a2]
		if t0 == '.' then
			t1 := a2
			t1 += 1
			if t1 <u a1 then
				t0 = mem8[a0 + t1]
				if t0 == '.' then
					t1 += 1
					if t1 == a1 then
						r0 = 1
						ret
					end
					t0 = mem8[a0 + t1]
					if t0 == '/' then
						r0 = 1
						ret
					end
				end
			end
		end
		// Advance to next component after '/'
		while a2 <u a1 do
			t0 = mem8[a0 + a2]
			a2 += 1
			if t0 == '/' then
				break
			end
		end
		goto .loop
	end

// pkg_diag_manifest(path_ptr: arg0, path_len: arg1, line: arg2, msg_cstr: arg3)
align 4
pkg_diag_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let s_pptr @ abi.s0, s_plen @ abi.s1, s_line @ abi.s2, s_msg @ abi.s3, s_pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ebuf: u8[768]), align 16
			s_pptr := a0
			s_plen := a1
			s_line := a2
			s_msg := a3
			addr_stack @a0, frame.ebuf
			a1 = 0
			a2 = 760
			a3 := s_pptr
			a4 := s_plen
			invoke interop.buf_app_slice
			s_pos := r0
			addr_stack @a0, frame.ebuf
			a1 := s_pos
			a2 = 760
			addr.near @a3, s_pkg_colon
			invoke interop.buf_app_cstr
			s_pos := r0
			addr_stack @a0, frame.ebuf
			a1 := s_pos
			a2 = 760
			a3 := s_line
			invoke interop.buf_app_u16
			s_pos := r0
			addr_stack @a0, frame.ebuf
			a1 := s_pos
			a2 = 760
			addr.near @a3, s_pkg_colon_sp
			invoke interop.buf_app_cstr
			s_pos := r0
			addr_stack @a0, frame.ebuf
			a1 := s_pos
			a2 = 760
			a3 := s_msg
			invoke interop.buf_app_cstr
			s_pos := r0
			addr_stack @a0, frame.ebuf
			a1 := s_pos
			a2 = 760
			invoke format_imp_chain
			a0 = 0
			addr_stack @a1, frame.ebuf
			invoke hsys.diag_err
		end
		ret
	end

// pkg_parse_quoted(p: arg0, eol: arg1) -> (vptr: ret0, vlen: ret1) [0 on error]
align 4
pkg_parse_quoted:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 >=u a1 then
			r0 = 0
			r1 = 0
			ret
		end
		t0 = mem8[a0]
		if t0 ~= '"' then
			r0 = 0
			r1 = 0
			ret
		end
		a0 += 1
		a2 := a0
		while a0 <u a1 do
			t0 = mem8[a0]
			if t0 == '"' then
				t1 := a0
				t1 -= a2
				if t1 == 0 then
					r0 = 0
					r1 = 0
					ret
				end
				// Ensure only whitespace or '#' comment follows closing quote
				a0 += 1
				while a0 <u a1 do
					t0 = mem8[a0]
					if t0 == '#' then
						break
					end
					if t0 ~= ' ' then
						if t0 ~= 9 then
							if t0 ~= 13 then
								r0 = 0
								r1 = 0
								ret
							end
						end
					end
					a0 += 1
				end
				r0 := a2
				r1 := t1
				ret
			end
			if t0 <u 32 then
				r0 = 0
				r1 = 0
				ret
			end
			a0 += 1
		end
		r0 = 0
		r1 = 0
		ret
	end

// pkg_lookup_entry(head: arg0, name_ptr: arg1, name_len: arg2) -> entry_ptr: ret0
align 4
pkg_lookup_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let s_cur @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_cur := a0
			s_ptr := a1
			s_len := a2
			while s_cur ~= 0 do
				a0 := s_ptr
				a1 := s_len
				a2 = mem64[s_cur + PkgEntry.name_ptr]
				a3 = mem64[s_cur + PkgEntry.name_len]
				invoke hsys.streq_slice
				if r0 ~= 0 then
					r0 := s_cur
					goto .ret
				end
				s_cur = mem64[s_cur + PkgEntry.next]
			end
			r0 = 0
		.ret:
		end
		ret
	end

// pkg_parse_manifest(dir_ptr: arg0, dir_len: arg1, path_ptr: arg2, path_len: arg3) -> manifest_ptr: ret0
align 4
pkg_parse_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_man @ abi.s0, s_p @ abi.s1, s_end @ abi.s2, s_eol @ abi.s3, s_sec @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dptr: u64, dlen: u64, pptr: u64, plen: u64, lno: u64, seen: u64, kptr: u64, klen: u64, vptr: u64, vlen: u64, jbuf: u8[4096], nbuf: u8[4096]), align 16
			mem64[stack + frame.dptr] = a0
			mem64[stack + frame.dlen] = a1
			mem64[stack + frame.pptr] = a2
			mem64[stack + frame.plen] = a3

			a0 = PkgManifest.SIZE
			invoke hsys.alloc
			s_man := r0
			if s_man == 0 then
				r0 = 0
				goto .ret
			end
			t0 = 0
			t1 = 0
			while t0 <u PkgManifest.SIZE do
				mem64[s_man + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.dptr]
			mem64[s_man + PkgManifest.dir_ptr] = t0
			t0 = mem64[stack + frame.dlen]
			mem64[s_man + PkgManifest.dir_len] = t0
			t0 = mem64[stack + frame.pptr]
			mem64[s_man + PkgManifest.path_ptr] = t0
			t0 = mem64[stack + frame.plen]
			mem64[s_man + PkgManifest.path_len] = t0

			a0 = mem64[stack + frame.pptr]
			invoke hsys.read_file
			if r0 == 0 then
				a0 = mem64[stack + frame.pptr]
				a1 = mem64[stack + frame.plen]
				a2 = 1
				addr.near @a3, s_pkg_read_error
				invoke pkg_diag_manifest
				t0 = 1
				mem64[s_man + PkgManifest.parsed_err] = t0
				r0 := s_man
				goto .ret
			end
			s_p := r0
			s_end := r0
			s_end += r1
			s_sec = 0
			t0 = 0
			mem64[stack + frame.lno] = t0
			mem64[stack + frame.seen] = t0

		.line_loop:
			if s_p >=u s_end then
				r0 := s_man
				goto .ret
			end
			t0 = mem64[stack + frame.lno]
			t0 += 1
			mem64[stack + frame.lno] = t0

			// Find end of line
			s_eol := s_p
			while s_eol <u s_end do
				t0 = mem8[s_eol]
				if t0 == 10 then
					break
				end
				s_eol += 1
			end

			// Skip leading whitespace
			while s_p <u s_eol do
				t0 = mem8[s_p]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						if t0 ~= 13 then
							break
						end
					end
				end
				s_p += 1
			end

			if s_p >=u s_eol then
				goto .next_line
			end
			t0 = mem8[s_p]
			if t0 == '#' then
				goto .next_line
			end

			// Section header: [...]
			if t0 == '[' then
				s_p += 1
				while s_p <u s_eol do
					t0 = mem8[s_p]
					if t0 ~= ' ' then
						if t0 ~= 9 then
							break
						end
					end
					s_p += 1
				end
				mem64[stack + frame.kptr] = s_p
				while s_p <u s_eol do
					t0 = mem8[s_p]
					if t0 == ']' then
						break
					end
					s_p += 1
				end
				if s_p >=u s_eol then
					t0 = 1
					mem64[s_man + PkgManifest.parsed_err] = t0
					a0 = mem64[stack + frame.pptr]
					a1 = mem64[stack + frame.plen]
					a2 = mem64[stack + frame.lno]
					addr.near @a3, s_pkg_err_sec_ut
					invoke pkg_diag_manifest
					goto .next_line
				end
				// Trim trailing spaces before ']'
				t1 := s_p
				t0 = mem64[stack + frame.kptr]
				while t1 >u t0 do
					a0 := t1
					a0 -= 1
					a1 = mem8[a0]
					if a1 ~= ' ' then
						if a1 ~= 9 then
							break
						end
					end
					t1 -= 1
				end
				t1 -= t0
				mem64[stack + frame.klen] = t1

				// Match "package" or "packages"
				a0 = mem64[stack + frame.kptr]
				a1 = mem64[stack + frame.klen]
				addr.near @a2, s_pkg_sec_pkg
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					t0 = mem64[stack + frame.seen]
					t1 := t0
					t1 &= 1
					if t1 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_sec_dup
						invoke pkg_diag_manifest
					else
						t0 |= 1
						mem64[stack + frame.seen] = t0
					end
					s_sec = 1
					goto .next_line
				end

				a0 = mem64[stack + frame.kptr]
				a1 = mem64[stack + frame.klen]
				addr.near @a2, s_pkg_sec_pkgs
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					t0 = mem64[stack + frame.seen]
					t1 := t0
					t1 &= 2
					if t1 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_sec_dup
						invoke pkg_diag_manifest
					else
						t0 |= 2
						mem64[stack + frame.seen] = t0
					end
					s_sec = 2
					goto .next_line
				end

				s_sec = 0
				goto .next_line
			end

			// Ignore lines outside [package] and [packages]
			if s_sec == 0 then
				goto .next_line
			end

			// Parse key = "val"
			mem64[stack + frame.kptr] = s_p
			while s_p <u s_eol do
				t0 = mem8[s_p]
				if t0 == '=' then
					break
				end
				if t0 == ' ' then
					break
				end
				if t0 == 9 then
					break
				end
				s_p += 1
			end
			t0 = mem64[stack + frame.kptr]
			t1 := s_p
			t1 -= t0
			mem64[stack + frame.klen] = t1
			if t1 == 0 then
				goto .bad_kv
			end
			while s_p <u s_eol do
				t0 = mem8[s_p]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_p += 1
			end
			if s_p >=u s_eol then
				goto .bad_kv
			end
			t0 = mem8[s_p]
			if t0 ~= '=' then
				goto .bad_kv
			end
			s_p += 1
			while s_p <u s_eol do
				t0 = mem8[s_p]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_p += 1
			end
			a0 := s_p
			a1 := s_eol
			invoke pkg_parse_quoted
			if r0 == 0 then
			.bad_kv:
				t0 = 1
				mem64[s_man + PkgManifest.parsed_err] = t0
				a0 = mem64[stack + frame.pptr]
				a1 = mem64[stack + frame.plen]
				a2 = mem64[stack + frame.lno]
				addr.near @a3, s_pkg_err_bad_kv
				invoke pkg_diag_manifest
				goto .next_line
			end
			mem64[stack + frame.vptr] = r0
			mem64[stack + frame.vlen] = r1

			if s_sec == 1 then
				// [package] section: entry (authoritative) or legacy hydro / sapphire
				a0 = mem64[stack + frame.kptr]
				a1 = mem64[stack + frame.klen]
				addr.near @a2, s_pkg_k_entry
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					t0 = mem64[s_man + PkgManifest.entry_ptr]
					if t0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_dup_k
						invoke pkg_diag_manifest
						goto .next_line
					end
					t0 = mem64[s_man + PkgManifest.hydro_ptr]
					t1 = mem64[s_man + PkgManifest.sapphire_ptr]
					t0 |= t1
					if t0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_mixed
						invoke pkg_diag_manifest
						goto .next_line
					end
					a0 = mem64[stack + frame.vptr]
					t0 = mem8[a0]
					if t0 == '/' then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_abs
						invoke pkg_diag_manifest
						goto .next_line
					end
					a0 = mem64[stack + frame.vptr]
					a1 = mem64[stack + frame.vlen]
					invoke pkg_has_dotdot
					if r0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_dotdot
						invoke pkg_diag_manifest
						goto .next_line
					end
					t0 = mem64[stack + frame.vptr]
					mem64[s_man + PkgManifest.entry_ptr] = t0
					t0 = mem64[stack + frame.vlen]
					mem64[s_man + PkgManifest.entry_len] = t0
					t0 = mem64[stack + frame.lno]
					mem64[s_man + PkgManifest.entry_line] = t0
					goto .next_line
				end

				a0 = mem64[stack + frame.kptr]
				a1 = mem64[stack + frame.klen]
				addr.near @a2, s_pkg_k_hydro
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					t0 = mem64[s_man + PkgManifest.entry_ptr]
					if t0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_mixed
						invoke pkg_diag_manifest
						goto .next_line
					end
					t0 = mem64[s_man + PkgManifest.hydro_ptr]
					if t0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_dup_k
						invoke pkg_diag_manifest
						goto .next_line
					end
					a0 = mem64[stack + frame.vptr]
					t0 = mem8[a0]
					if t0 == '/' then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_abs
						invoke pkg_diag_manifest
						goto .next_line
					end
					a0 = mem64[stack + frame.vptr]
					a1 = mem64[stack + frame.vlen]
					invoke pkg_has_dotdot
					if r0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_dotdot
						invoke pkg_diag_manifest
						goto .next_line
					end
					t0 = mem64[stack + frame.vptr]
					mem64[s_man + PkgManifest.hydro_ptr] = t0
					t0 = mem64[stack + frame.vlen]
					mem64[s_man + PkgManifest.hydro_len] = t0
					t0 = mem64[stack + frame.lno]
					mem64[s_man + PkgManifest.hydro_line] = t0
					goto .next_line
				end

				a0 = mem64[stack + frame.kptr]
				a1 = mem64[stack + frame.klen]
				addr.near @a2, s_pkg_k_sapphire
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					t0 = mem64[s_man + PkgManifest.entry_ptr]
					if t0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_mixed
						invoke pkg_diag_manifest
						goto .next_line
					end
					t0 = mem64[s_man + PkgManifest.sapphire_ptr]
					if t0 ~= 0 then
						t0 = 1
						mem64[s_man + PkgManifest.parsed_err] = t0
						a0 = mem64[stack + frame.pptr]
						a1 = mem64[stack + frame.plen]
						a2 = mem64[stack + frame.lno]
						addr.near @a3, s_pkg_err_dup_k
						invoke pkg_diag_manifest
						goto .next_line
					end
					t0 = mem64[stack + frame.vptr]
					mem64[s_man + PkgManifest.sapphire_ptr] = t0
					t0 = mem64[stack + frame.vlen]
					mem64[s_man + PkgManifest.sapphire_len] = t0
				end
				goto .next_line
			end

			// s_sec == 2: [packages] section
			a0 = mem64[stack + frame.kptr]
			a1 = mem64[stack + frame.klen]
			addr.near @a2, s_pkg_k_std
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				t0 = 1
				mem64[s_man + PkgManifest.parsed_err] = t0
				a0 = mem64[stack + frame.pptr]
				a1 = mem64[stack + frame.plen]
				a2 = mem64[stack + frame.lno]
				addr.near @a3, s_pkg_err_res_std
				invoke pkg_diag_manifest
				goto .next_line
			end

			// Reject duplicate package name in same manifest
			a0 = mem64[s_man + PkgManifest.entries_head]
			a1 = mem64[stack + frame.kptr]
			a2 = mem64[stack + frame.klen]
			invoke pkg_lookup_entry
			if r0 ~= 0 then
				t0 = 1
				mem64[s_man + PkgManifest.parsed_err] = t0
				a0 = mem64[stack + frame.pptr]
				a1 = mem64[stack + frame.plen]
				a2 = mem64[stack + frame.lno]
				addr.near @a3, s_pkg_err_dup_k
				invoke pkg_diag_manifest
				goto .next_line
			end

			// Reject absolute path in [packages]
			a0 = mem64[stack + frame.vptr]
			t0 = mem8[a0]
			if t0 == '/' then
				t0 = 1
				mem64[s_man + PkgManifest.parsed_err] = t0
				a0 = mem64[stack + frame.pptr]
				a1 = mem64[stack + frame.plen]
				a2 = mem64[stack + frame.lno]
				addr.near @a3, s_pkg_err_abs
				invoke pkg_diag_manifest
				goto .next_line
			end

			// Include both the optional separator and terminating NUL before copying.
			t0 = mem64[stack + frame.dlen]
			t1 = mem64[stack + frame.vlen]
			t0 += t1
			if t0 >u 4094 then
				t0 = 1
				mem64[s_man + PkgManifest.parsed_err] = t0
				a0 = mem64[stack + frame.pptr]
				a1 = mem64[stack + frame.plen]
				a2 = mem64[stack + frame.lno]
				addr.near @a3, s_pkg_path_error
				invoke pkg_diag_manifest
				goto .next_line
			end
			addr_stack @a0, frame.jbuf
			t0 = mem64[stack + frame.dlen]
			if t0 >u 0 then
				a1 = mem64[stack + frame.dptr]
				a2 := t0
				invoke interop.copy_bytes
				t1 = mem8[r0 - 1]
				if t1 ~= '/' then
					t1 = '/'
					mem8[r0] = t1
					r0 += 1
				end
				a0 := r0
			end
			a1 = mem64[stack + frame.vptr]
			a2 = mem64[stack + frame.vlen]
			invoke interop.copy_bytes
			t0 = 0
			mem8[r0] = t0

			addr_stack @a0, frame.nbuf
			addr_stack @a1, frame.jbuf
			invoke interop.normalize_path
			mem64[stack + frame.vlen] = r0
			// Normalize "." -> ""
			if r0 == 1 then
				addr_stack @a0, frame.nbuf
				t0 = mem8[a0]
				if t0 == '.' then
					t0 = 0
					mem64[stack + frame.vlen] = t0
					mem8[a0] = t0
				end
			end

			a0 = mem64[stack + frame.vlen]
			a0 += 1
			invoke hsys.alloc
			if r0 == 0 then
				goto .next_line
			end
			mem64[stack + frame.vptr] = r0
			a0 := r0
			addr_stack @a1, frame.nbuf
			a2 = mem64[stack + frame.vlen]
			a2 += 1
			invoke interop.copy_bytes

			a0 = PkgEntry.SIZE
			invoke hsys.alloc
			if r0 ~= 0 then
				t0 = mem64[stack + frame.kptr]
				mem64[r0 + PkgEntry.name_ptr] = t0
				t0 = mem64[stack + frame.klen]
				mem64[r0 + PkgEntry.name_len] = t0
				t0 = mem64[stack + frame.vptr]
				mem64[r0 + PkgEntry.dir_ptr] = t0
				t0 = mem64[stack + frame.vlen]
				mem64[r0 + PkgEntry.dir_len] = t0
				t0 = mem64[stack + frame.lno]
				mem64[r0 + PkgEntry.line] = t0
				t0 = mem64[s_man + PkgManifest.entries_head]
				mem64[r0 + PkgEntry.next] = t0
				mem64[s_man + PkgManifest.entries_head] = r0
			end

		.next_line:
			s_p := s_eol
			if s_p <u s_end then
				s_p += 1
			end
			goto .line_loop

		.ret:
		end
		ret
	end

// pkg_load_manifest_dir(dir_ptr: arg0, dir_len: arg1) -> manifest_ptr: ret0 (0 if no sapphire.toml)
align 4
pkg_load_manifest_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_dptr @ abi.s0, s_dlen @ abi.s1, s_cur @ abi.s2, s_pptr @ abi.s3, s_plen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u8[4096], nbuf: u8[4096]), align 16
			s_cur := a0
			s_dlen := a1
			addr_stack @s_dptr, frame.nbuf
			t0 = 0
			mem8[s_dptr] = t0
			if s_dlen >u 0 then
				if s_dlen <u 3900 then
					addr_stack @a0, frame.tmp
					a1 := s_cur
					a2 := s_dlen
					invoke interop.copy_bytes
					t0 = 0
					mem8[r0] = t0
					a0 := s_dptr
					addr_stack @a1, frame.tmp
					invoke interop.normalize_path
					s_dlen := r0
					// Strip trailing '/' if len > 1
					if s_dlen >u 1 then
						t0 := s_dlen
						t0 -= 1
						t1 = mem8[s_dptr + t0]
						if t1 == '/' then
							s_dlen := t0
							t0 = 0
							mem8[s_dptr + s_dlen] = t0
						end
					end
					// Normalize "." -> ""
					if s_dlen == 1 then
						t0 = mem8[s_dptr]
						if t0 == '.' then
							s_dlen = 0
							t0 = 0
							mem8[s_dptr] = t0
						end
					end
				else
					r0 = 0
					goto .ret
				end
			end

			// Lookup in State.pkg_manifests cache
			s_cur = mem64[state + defs.State.pkg_manifests]
			while s_cur ~= 0 do
				a0 := s_dptr
				a1 := s_dlen
				a2 = mem64[s_cur + PkgManifest.dir_ptr]
				a3 = mem64[s_cur + PkgManifest.dir_len]
				invoke hsys.streq_slice
				if r0 ~= 0 then
					t0 = mem64[s_cur + PkgManifest.path_ptr]
					if t0 == 0 then
						r0 = 0
					else
						r0 := s_cur
					end
					goto .ret
				end
				s_cur = mem64[s_cur + PkgManifest.next]
			end

			// Build "<dir>/sapphire.toml" (or "sapphire.toml" if dir is empty) in tmp
			addr_stack @a0, frame.tmp
			if s_dlen >u 0 then
				a1 := s_dptr
				a2 := s_dlen
				invoke interop.copy_bytes
				t0 = mem8[r0 - 1]
				if t0 ~= '/' then
					t0 = '/'
					mem8[r0] = t0
					r0 += 1
				end
				a0 := r0
			end
			addr.near @a1, s_pkg_toml
			a2 = 13
			invoke interop.copy_bytes
			t0 = 0
			mem8[r0] = t0
			addr_stack @t1, frame.tmp
			s_plen := r0
			s_plen -= t1

			// Probe file_exists
			addr_stack @a0, frame.tmp
			invoke hsys.file_exists
			if r0 == 0 then
				// Cache negative entry (path_ptr == 0)
				a0 := s_dlen
				a0 += 1
				invoke hsys.alloc
				s_pptr := r0
				if s_pptr ~= 0 then
					a0 := s_pptr
					a1 := s_dptr
					a2 := s_dlen
					a2 += 1
					invoke interop.copy_bytes
					a0 = PkgManifest.SIZE
					invoke hsys.alloc
					if r0 ~= 0 then
						t0 = 0
						t1 = 0
						while t0 <u PkgManifest.SIZE do
							mem64[r0 + t0] = t1
							t0 += 8
						end
						mem64[r0 + PkgManifest.dir_ptr] = s_pptr
						mem64[r0 + PkgManifest.dir_len] = s_dlen
						t0 = mem64[state + defs.State.pkg_manifests]
						mem64[r0 + PkgManifest.next] = t0
						mem64[state + defs.State.pkg_manifests] = r0
					end
				end
				r0 = 0
				goto .ret
			end

			// Allocate persistent copies of dir_ptr and path_ptr in arena
			a0 := s_dlen
			a0 += 1
			invoke hsys.alloc
			s_cur := r0
			if s_cur == 0 then
				r0 = 0
				goto .ret
			end
			a0 := s_cur
			a1 := s_dptr
			a2 := s_dlen
			a2 += 1
			invoke interop.copy_bytes

			a0 := s_plen
			a0 += 1
			invoke hsys.alloc
			s_pptr := r0
			if s_pptr == 0 then
				r0 = 0
				goto .ret
			end
			a0 := s_pptr
			addr_stack @a1, frame.tmp
			a2 := s_plen
			a2 += 1
			invoke interop.copy_bytes

			a0 := s_cur
			a1 := s_dlen
			a2 := s_pptr
			a3 := s_plen
			invoke pkg_parse_manifest
			if r0 ~= 0 then
				t0 = mem64[state + defs.State.pkg_manifests]
				mem64[r0 + PkgManifest.next] = t0
				mem64[state + defs.State.pkg_manifests] = r0
			end
		.ret:
		end
		ret
	end

// pkg_find_nearest_manifest(src_dir_ptr: arg0, src_dir_len: arg1) -> manifest_ptr: ret0
align 4
pkg_find_nearest_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_len @ abi.s1, s_up @ abi.s2, s_is_abs @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dbuf: u8[4096], tbuf: u8[4096]), align 16
			s_len := a1
			addr_stack @s_buf, frame.dbuf
			t0 = 0
			mem8[s_buf] = t0
			s_is_abs = 0
			if s_len >u 0 then
				if s_len <u 3900 then
					a1 := a0
					addr_stack @a0, frame.tbuf
					a2 := s_len
					invoke interop.copy_bytes
					t0 = 0
					mem8[r0] = t0
					a0 := s_buf
					addr_stack @a1, frame.tbuf
					invoke interop.normalize_path
					s_len := r0
					if s_len >u 1 then
						t0 := s_len
						t0 -= 1
						t1 = mem8[s_buf + t0]
						if t1 == '/' then
							s_len := t0
							t0 = 0
							mem8[s_buf + s_len] = t0
						end
					end
					if s_len == 1 then
						t0 = mem8[s_buf]
						if t0 == '.' then
							s_len = 0
							t0 = 0
							mem8[s_buf] = t0
						end
					end
					if s_len >u 0 then
						t0 = mem8[s_buf]
						if t0 == '/' then
							s_is_abs = 1
						end
					end
				else
					r0 = 0
					goto .ret
				end
			end

			// Walk upward by stripping trailing path components
		.walk_down:
			a0 := s_buf
			a1 := s_len
			invoke pkg_load_manifest_dir
			if r0 ~= 0 then
				goto .ret
			end
			if s_len == 0 then
				goto .walk_up_rel
			end
			if s_is_abs ~= 0 then
				if s_len == 1 then
					r0 = 0
					goto .ret
				end
				// Find previous '/'
				t0 := s_len
				while t0 >u 0 do
					t0 -= 1
					t1 = mem8[s_buf + t0]
					if t1 == '/' then
						break
					end
				end
				if t0 == 0 then
					s_len = 1
				else
					s_len := t0
				end
				t0 = 0
				mem8[s_buf + s_len] = t0
				goto .walk_down
			end

			// Relative path: if it is pure ".." or ends with "/..", stop stripping and prepend "../"
			if s_len == 2 then
				t0 = mem8[s_buf]
				if t0 == '.' then
					t0 = mem8[s_buf + 1]
					if t0 == '.' then
						goto .walk_up_rel
					end
				end
			end
			if s_len >=u 3 then
				a0 := s_buf
				a0 += s_len
				a0 -= 3
				t1 = mem8[a0]
				if t1 == '/' then
					t1 = mem8[a0 + 1]
					if t1 == '.' then
						t1 = mem8[a0 + 2]
						if t1 == '.' then
							goto .walk_up_rel
						end
					end
				end
			end

			// Strip last relative component
			t0 := s_len
			t1 = 0
			while t0 >u 0 do
				t0 -= 1
				a0 = mem8[s_buf + t0]
				if a0 == '/' then
					s_len := t0
					t1 = 1
					break
				end
			end
			if t1 == 0 then
				s_len = 0
			end
			t0 = 0
			mem8[s_buf + s_len] = t0
			goto .walk_down

		.walk_up_rel:
			if s_is_abs ~= 0 then
				r0 = 0
				goto .ret
			end
			// A normalized relative base here is empty or a chain of '..' components.
			s_up = mem64[state + defs.State.parent_depth]
			t0 := s_len
			while t0 >=u 2 do
				if s_up == 0 then
					break
				end
				s_up -= 1
				if t0 <u 3 then
					break
				end
				t0 -= 3
			end
		.rel_up_loop:
			if s_up == 0 then
				r0 = 0
				goto .ret
			end
			s_up -= 1
			if s_len == 0 then
				t0 = '.'
				mem8[s_buf] = t0
				mem8[s_buf + 1] = t0
				t0 = 0
				mem8[s_buf + 2] = t0
				s_len = 2
			else
				t0 := s_len
				t0 += 3
				if t0 >=u 3900 then
					r0 = 0
					goto .ret
				end
				a0 := s_buf
				a0 += s_len
				t1 = '/'
				mem8[a0] = t1
				t1 = '.'
				mem8[a0 + 1] = t1
				mem8[a0 + 2] = t1
				t1 = 0
				mem8[a0 + 3] = t1
				s_len := t0
			end
			a0 := s_buf
			a1 := s_len
			invoke pkg_load_manifest_dir
			if r0 ~= 0 then
				goto .ret
			end
			goto .rel_up_loop

		.ret:
		end
		ret
	end

// resolve_pkg_import(src_dir_ptr: arg0, src_dir_len: arg1, path_ptr: arg2, path_len: arg3, out_buf: arg4, line: arg5)
//   -> (status: ret0 [0=not pkg, 1=resolved, -1=pkg error diagnosed], out_len: ret1)
align 4
resolve_pkg_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_pptr @ abi.s0, s_plen @ abi.s1, s_out @ abi.s2, s_ent @ abi.s3, s_man @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dptr: u64, dlen: u64, line: u64, slash: u64, epos: u64, ebuf: u8[768]), align 16
			mem64[stack + frame.dptr] = a0
			mem64[stack + frame.dlen] = a1
			s_pptr := a2
			s_plen := a3
			s_out := a4
			mem64[stack + frame.line] = a5

			if s_plen == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			// Never treat absolute paths or explicit relative ('./', '../') paths as package names
			t0 = mem8[s_pptr]
			if t0 == '/' then
				r0 = 0
				r1 = 0
				goto .ret
			end
			if t0 == '.' then
				r0 = 0
				r1 = 0
				goto .ret
			end

			// Find nearest enclosing sapphire.toml for the importing file
			a0 = mem64[stack + frame.dptr]
			a1 = mem64[stack + frame.dlen]
			invoke pkg_find_nearest_manifest
			s_man := r0
			if s_man == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			t0 = mem64[s_man + PkgManifest.parsed_err]
			if t0 ~= 0 then
				r0 = 2
				r1 = 0
				goto .ret
			end

			// Scan for first '/' (slash == s_plen means not found)
			t0 = 0
			t1 := s_plen
			while t0 <u s_plen do
				a0 = mem8[s_pptr + t0]
				if a0 == '/' then
					t1 := t0
					break
				end
				t0 += 1
			end
			mem64[stack + frame.slash] = t1

			if t1 == s_plen then
				// Bare import: ignore if it ends with ".hydro" or ".asm"
				if s_plen >=u 6 then
					a0 := s_pptr
					a0 += s_plen
					a0 -= 6
					a1 = 6
					addr.near @a2, interop.s_hydro_ext
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 0
						r1 = 0
						goto .ret
					end
				end
				if s_plen >=u 4 then
					a0 := s_pptr
					a0 += s_plen
					a0 -= 4
					a1 = 4
					addr.near @a2, s_pkg_asm_ext
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 0
						r1 = 0
						goto .ret
					end
				end

				// Lookup bare package name in nearest manifest's [packages]
				a0 = mem64[s_man + PkgManifest.entries_head]
				a1 := s_pptr
				a2 := s_plen
				invoke pkg_lookup_entry
				s_ent := r0
				if s_ent == 0 then
					r0 = 0
					r1 = 0
					goto .ret
				end

				// Load the target package's own sapphire.toml
				a0 = mem64[s_ent + PkgEntry.dir_ptr]
				a1 = mem64[s_ent + PkgEntry.dir_len]
				invoke pkg_load_manifest_dir
				s_man := r0
				if s_man == 0 then
					addr_stack @a0, frame.ebuf
					a1 = 0
					a2 = 760
					addr.near @a3, s_pkg_err_no_toml
					invoke interop.buf_app_cstr
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					a3 := s_pptr
					a4 := s_plen
					invoke interop.buf_app_slice
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					addr.near @a3, s_pkg_err_no_t2
					invoke interop.buf_app_cstr
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					a3 = mem64[s_ent + PkgEntry.dir_ptr]
					a4 = mem64[s_ent + PkgEntry.dir_len]
					invoke interop.buf_app_slice
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					addr.near @a3, s_pkg_quote_end
					invoke interop.buf_app_cstr
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					invoke format_imp_chain
					a0 = mem64[stack + frame.line]
					addr_stack @a1, frame.ebuf
					invoke hsys.diag_err
					r0 = 2
					r1 = 0
					goto .ret
				end
				t0 = mem64[s_man + PkgManifest.parsed_err]
				if t0 ~= 0 then
					r0 = 2
					r1 = 0
					goto .ret
				end
				t0 = mem64[s_man + PkgManifest.entry_ptr]
				t1 = mem64[s_man + PkgManifest.entry_len]
				if t0 == 0 then
					t0 = mem64[s_man + PkgManifest.hydro_ptr]
					t1 = mem64[s_man + PkgManifest.hydro_len]
				end
				if t0 == 0 then
					addr_stack @a0, frame.ebuf
					a1 = 0
					a2 = 760
					addr.near @a3, s_pkg_err_no_toml
					invoke interop.buf_app_cstr
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					a3 := s_pptr
					a4 := s_plen
					invoke interop.buf_app_slice
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					addr.near @a3, s_pkg_err_no_ent
					invoke interop.buf_app_cstr
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					a3 = mem64[s_man + PkgManifest.path_ptr]
					a4 = mem64[s_man + PkgManifest.path_len]
					invoke interop.buf_app_slice
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					addr.near @a3, s_pkg_quote_end
					invoke interop.buf_app_cstr
					mem64[stack + frame.epos] = r0
					addr_stack @a0, frame.ebuf
					a1 = mem64[stack + frame.epos]
					a2 = 760
					invoke format_imp_chain
					a0 = mem64[stack + frame.line]
					addr_stack @a1, frame.ebuf
					invoke hsys.diag_err
					r0 = 2
					r1 = 0
					goto .ret
				end

				t0 = mem64[s_ent + PkgEntry.dir_len]
				t0 += t1
				if t0 >u defs.IMPORT_PATH_BYTES - 2 then
					goto .too_long
				end
				a0 := s_out
				t0 = mem64[s_ent + PkgEntry.dir_len]
				if t0 >u 0 then
					a1 = mem64[s_ent + PkgEntry.dir_ptr]
					a2 := t0
					invoke interop.copy_bytes
					t1 = mem8[r0 - 1]
					if t1 ~= '/' then
						t1 = '/'
						mem8[r0] = t1
						r0 += 1
					end
					a0 := r0
				end
				a1 = mem64[s_man + PkgManifest.entry_ptr]
				a2 = mem64[s_man + PkgManifest.entry_len]
				if a1 == 0 then
					a1 = mem64[s_man + PkgManifest.hydro_ptr]
					a2 = mem64[s_man + PkgManifest.hydro_len]
				end
				invoke interop.copy_bytes
				t0 = 0
				mem8[r0] = t0
				t1 := r0
				t1 -= s_out
				mem64[stack + frame.epos] = t1

				a0 := s_out
				invoke hsys.file_exists
				if r0 ~= 0 then
					r0 = 1
					r1 = mem64[stack + frame.epos]
					goto .ret
				end

				// Missing entry file diagnostic
				addr_stack @a0, frame.ebuf
				a1 = 0
				a2 = 760
				addr.near @a3, s_pkg_err_no_toml
				invoke interop.buf_app_cstr
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				a3 := s_pptr
				a4 := s_plen
				invoke interop.buf_app_slice
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				addr.near @a3, s_pkg_err_miss1
				invoke interop.buf_app_cstr
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				a3 = mem64[s_man + PkgManifest.entry_ptr]
				a4 = mem64[s_man + PkgManifest.entry_len]
				if a3 == 0 then
					a3 = mem64[s_man + PkgManifest.hydro_ptr]
					a4 = mem64[s_man + PkgManifest.hydro_len]
				end
				invoke interop.buf_app_slice
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				addr.near @a3, s_pkg_err_miss2
				invoke interop.buf_app_cstr
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				a3 = mem64[s_man + PkgManifest.path_ptr]
				a4 = mem64[s_man + PkgManifest.path_len]
				invoke interop.buf_app_slice
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				addr.near @a3, s_pkg_err_miss3
				invoke interop.buf_app_cstr
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				invoke format_imp_chain
				a0 = mem64[stack + frame.line]
				addr_stack @a1, frame.ebuf
				invoke hsys.diag_err
				r0 = 2
				r1 = 0
				goto .ret
			end

			// Subpath import: <pkg>/<rest>
			a0 = mem64[s_man + PkgManifest.entries_head]
			a1 := s_pptr
			a2 = mem64[stack + frame.slash]
			invoke pkg_lookup_entry
			s_ent := r0
			if s_ent == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end

			// Reject '..' in <rest>
			t0 = mem64[stack + frame.slash]
			t0 += 1
			a0 := s_pptr
			a0 += t0
			a1 := s_plen
			a1 -= t0
			invoke pkg_has_dotdot
			if r0 ~= 0 then
				a0 = mem64[stack + frame.line]
				addr.near @a1, s_pkg_err_sub_dd
				invoke hsys.diag_err
				r0 = 2
				r1 = 0
				goto .ret
			end

			t0 = mem64[stack + frame.slash]
			t1 := s_plen
			t1 -= t0
			t0 = mem64[s_ent + PkgEntry.dir_len]
			t1 += t0
			if t1 >=u defs.IMPORT_PATH_BYTES then
				goto .too_long
			end
			a0 := s_out
			t0 = mem64[s_ent + PkgEntry.dir_len]
			if t0 >u 0 then
				a1 = mem64[s_ent + PkgEntry.dir_ptr]
				a2 := t0
				invoke interop.copy_bytes
				t1 = mem8[r0 - 1]
				if t1 ~= '/' then
					t1 = '/'
					mem8[r0] = t1
					r0 += 1
				end
				a0 := r0
			end
			t0 = mem64[stack + frame.slash]
			t0 += 1
			a1 := s_pptr
			a1 += t0
			a2 := s_plen
			a2 -= t0
			invoke interop.copy_bytes
			t0 = 0
			mem8[r0] = t0
			t1 := r0
			t1 -= s_out
			mem64[stack + frame.epos] = t1

			a0 := s_out
			invoke hsys.file_exists
			if r0 ~= 0 then
				r0 = 1
				r1 = mem64[stack + frame.epos]
				goto .ret
			end
			addr.near @a3, s_pkg_no_subpath
			goto .package_error
		.too_long:
			addr.near @a3, s_pkg_path_error
		.package_error:
			a0 = mem64[s_man + PkgManifest.path_ptr]
			a1 = mem64[s_man + PkgManifest.path_len]
			a2 = mem64[s_ent + PkgEntry.line]
			invoke pkg_diag_manifest
			r0 = 2
			r1 = 0
		.ret:
		end
		ret
	end
