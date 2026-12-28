// tools/hydro/sys_common.asm — Shared portable runtime helpers (allocator, strings, diagnostics, output buffer)
// Included once by `sys.asm` (native Linux/macOS) and `os_ruby.asm` (Ruby capability seam).
// OS-specific primitives (exit, mmap_anon, munmap_anon, write_fd) resolve via `sys.*`.

// ---- Function Contracts ----

contract init_tables
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 256
	stack_net 0
end

contract alloc
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 224
	stack_net 0
end

contract write_cstr
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract write_u64_fd
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 128
	stack_net 0
end

contract strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract streq_slice
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end

contract streq_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract diag_err
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 384
	stack_net 0
end

contract grow_out
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 256
	stack_net 0
end

contract out_bytes
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

contract out_cstr
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 384
	stack_net 0
end

contract out_json_str
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract out_json_cstr
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract out_ch
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

contract out_u64
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 384
	stack_net 0
end

contract out_i64
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 416
	stack_net 0
end

contract out_nl
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 320
	stack_net 0
end

// ---- Portable Runtime Helpers ----

align 4
// init_tables() — portable initialization of dynamically growing compiler tables
init_tables:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_dir @ abi.s0
		frame save abi.lr, abi.s0, align 16
			// Output buffer (dedicated mmap, doubles on demand)
			movi @a0, defs.OUT_INIT_CAP
			invoke hsys.mmap_anon
			mem64[state + defs.State.out_buf] = r0
			movi @t0, defs.OUT_INIT_CAP
			mem64[state + defs.State.out_cap] = t0
			t0 = 0
			mem64[state + defs.State.out_len] = t0

			// Embedded workspaces usually borrow tokens. On a miss the lexer
			// sizes its first mapping from the source length.
			t0 = mem64[state + defs.State.embedded_mode]
			if t0 == 0 then
				movi @a0, defs.TOK_INIT_CAP * defs.Token.SIZE
				invoke hsys.mmap_anon
				mem64[state + defs.State.toks] = r0
				movi @t0, defs.TOK_INIT_CAP
				mem64[state + defs.State.tok_cap] = t0
			end

			// AST node paged storage (directory + initial page 0; reserve node 0 as NK_NONE)
			movi @a0, defs.DIR_INIT_CAP * 8
			invoke alloc
			s_dir := r0
			mem64[state + defs.State.nodes] = s_dir
			movi @t0, defs.DIR_INIT_CAP
			mem64[state + defs.State.node_page_cap] = t0
			movi @a0, defs.NODE_PAGE_BYTES
			invoke alloc
			mem64[s_dir] = r0
			movi @t0, defs.NODE_PAGE_CNT
			mem64[state + defs.State.node_cap] = t0
			t0 = 1
			mem64[state + defs.State.node_cnt] = t0

			// TypeDesc paged storage (directory + initial page 0)
			movi @a0, defs.DIR_INIT_CAP * 8
			invoke alloc
			s_dir := r0
			mem64[state + defs.State.types] = s_dir
			movi @t0, defs.DIR_INIT_CAP
			mem64[state + defs.State.type_page_cap] = t0
			movi @a0, defs.TYPE_PAGE_BYTES
			invoke alloc
			mem64[s_dir] = r0
			movi @t0, defs.TYPE_PAGE_CNT
			mem64[state + defs.State.type_cap] = t0

			// Sym paged storage (directory + initial page 0; reserve sym 0 as SYMK_NONE)
			movi @a0, defs.DIR_INIT_CAP * 8
			invoke alloc
			s_dir := r0
			mem64[state + defs.State.syms] = s_dir
			movi @t0, defs.DIR_INIT_CAP
			mem64[state + defs.State.sym_page_cap] = t0
			movi @a0, defs.SYM_PAGE_BYTES
			invoke alloc
			mem64[s_dir] = r0
			movi @t0, defs.SYM_PAGE_CNT
			mem64[state + defs.State.sym_cap] = t0
			t0 = 1
			mem64[state + defs.State.sym_cnt] = t0

			// Symbol hash table and growable scope start stack
			movi @a0, defs.SYM_HT_BUCKETS * 8
			invoke alloc
			mem64[state + defs.State.sym_ht] = r0
			movi @a0, defs.SCOPE_INIT_CAP * 8
			invoke alloc
			mem64[state + defs.State.scope_starts] = r0
			movi @t0, defs.SCOPE_INIT_CAP
			mem64[state + defs.State.scope_cap] = t0
		end
		ret
	end

align 4
// alloc(arg0=bytes) -> ret0=zeroed 8-byte aligned pointer (chains mmap slabs on demand)
alloc:
	do
		let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0
		let s_sz @ abi.s0, s_slab @ abi.s1
		movi @t0, 0x7ffffffffffffff0
		if sz >u t0 then
			goto .oom_slow
		end
		sz += 7
		sz &= ~7
		if sz == 0 then
			sz = 8
		end
		cur = mem64[state + defs.State.arena_cur]
		next = cur
		next += sz
		endp = mem64[state + defs.State.arena_end]
		if next >=u cur then
			if next <=u endp then
				mem64[state + defs.State.arena_cur] = next
				res = cur
				ret
			end
		end
		// Slow path: allocate a fresh anonymous RW slab via mmap_anon
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_sz := sz
			movi @s_slab, defs.ARENA_SLAB_MIN
			movi @t0, 0x4000
			t0 += s_sz
			if t0 >u s_slab then
				s_slab := t0
			end
			movi @t0, 0x3fff
			s_slab += t0
			movi @t0, ~0x3fff
			s_slab &= t0
			sz := s_slab
			invoke hsys.mmap_anon
			if res == 0 then
				cur = mem64[state + defs.State.fatal_err]
				if cur == 0 then
					cur = 1
					mem64[state + defs.State.fatal_err] = cur
				end
				goto .alloc_ret
			end
			// Only replace active bump slab if the new slab has more remaining space
			// than the current slab; otherwise return res directly as a dedicated slab.
			t0 := s_slab
			t0 -= s_sz
			cur = mem64[state + defs.State.arena_cur]
			endp = mem64[state + defs.State.arena_end]
			endp -= cur
			if t0 >u endp then
				cur := res
				cur += s_sz
				endp := res
				endp += s_slab
				mem64[state + defs.State.arena_cur] = cur
				mem64[state + defs.State.arena_end] = endp
			end
		.alloc_ret:
		end
		ret
	.oom_slow:
		frame save abi.lr, align 16
			cur = mem64[state + defs.State.embedded_mode]
			if cur ~= 0 then
				cur = 1
				mem64[state + defs.State.fatal_err] = cur
				cur = mem64[state + defs.State.err_cnt]
				cur += 1
				mem64[state + defs.State.err_cnt] = cur
				cur = mem64[state + defs.State.last_err_msg]
				if cur == 0 then
					addr.near @cur, .s_oom
					mem64[state + defs.State.last_err_msg] = cur
					cur = mem64[state + defs.State.src_path]
					mem64[state + defs.State.last_err_file] = cur
				end
				res = 0
			else
				sz = 2
				addr.near @cur, .s_oom
				invoke write_cstr
				sz = 2
				invoke hsys.exit
			end
		end
		ret
	end
.s_oom: byte "fatal: out of arena memory\n", 0

// strlen(arg0=cstr) -> ret0=len (aligned 64-bit SWAR word-at-a-time scan)
strlen:
	do
		let start @ abi.arg0, cursor @ abi.arg1, chunk @ abi.arg2, tmp @ abi.arg3
		let mask @ abi.t1, res @ abi.ret0
		cursor := start
		tmp := cursor
		tmp &= 7
		while tmp ~= 0 do
			chunk = mem8[cursor]
			if chunk:32 == 0 then
				cursor -= start
				res := cursor
				ret
			end
			cursor += 1
			tmp := cursor
			tmp &= 7
		end
		movi @mask, 0x0101010101010101
	.word_loop:
		chunk = mem64[cursor]
		tmp := chunk
		tmp -= mask
		chunk = ~chunk
		tmp &= chunk
		chunk := mask
		chunk <<= 7
		tmp &= chunk
		if tmp == 0 then
			cursor += 8
			goto .word_loop
		end
		chunk = mem8[cursor]
		while chunk:32 ~= 0 do
			cursor += 1
			chunk = mem8[cursor]
		end
		cursor -= start
		res := cursor
		ret
	end

// write_cstr(arg0=fd, arg1=cstr)
write_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
		let fd @ abi.s0, str_p @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			fd = a0
			str_p = a1
			a0 = str_p
			invoke strlen
			a2 = res
			a0 = fd
			a1 = str_p
			invoke hsys.write_fd
		end
		ret
	end

// write_u64_fd(arg0=fd, arg1=u64 val)
write_u64_fd:
	do
		let fd @ abi.s0
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		frame save abi.lr, abi.s0, locals(buf: u8[33]), align 16
			fd = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
					if_abi win64_x64
						mov @rem, rdx
					else
						mov @rem:32, edx
					end
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem
				val = q
			until val == 0
			a0 = fd
			val = ptr
			end_p -= ptr
			rem = end_p
			invoke hsys.write_fd
		end
		ret
	end

// streq_slice(arg0=p1, arg1=l1, arg2=p2, arg3=l2) -> ret0=1 if equal, 0 otherwise
streq_slice:
	do
		let p1 @ abi.arg0, l1 @ abi.arg1, p2 @ abi.arg2, l2 @ abi.arg3
		let lhs @ abi.arg4, rhs @ abi.arg5, res @ abi.ret0
		if l1 ~= l2 then
			res = 0
			ret
		end
		if l1 == 0 then
			res = 1
			ret
		end
		if p1 == p2 then
			res = 1
			ret
		end
		while l1 >=u 8 do
			lhs = mem64[p1]
			rhs = mem64[p2]
			if lhs ~= rhs then
				res = 0
				ret
			end
			p1 += 8
			p2 += 8
			l1 -= 8
		end
		if l1 >=u 4 then
			lhs:32 = mem32[p1]
			rhs:32 = mem32[p2]
			if lhs:32 ~= rhs:32 then
				res = 0
				ret
			end
			p1 += 4
			p2 += 4
			l1 -= 4
		end
		while l1 ~= 0 do
			lhs = mem8[p1]
			rhs = mem8[p2]
			if lhs:32 ~= rhs:32 then
				res = 0
				ret
			end
			p1 += 1
			p2 += 1
			l1 -= 1
		end
		res = 1
		ret
	end

// streq_cstr(arg0=p1, arg1=l1, arg2=cstr) -> ret0=1 if equal, 0 otherwise
// Uses aligned 64-bit SWAR word comparison on cstr (never crosses page boundaries).
streq_cstr:
	do
		let p1 @ abi.arg0, l1 @ abi.arg1, cstr_p @ abi.arg2
		let lhs @ abi.arg3, rhs @ abi.arg4, tmp @ abi.t0, res @ abi.ret0
		if l1 >=u 8 then
			tmp := cstr_p
			tmp &= 7
			while tmp ~= 0 do
				lhs = mem8[p1]
				rhs = mem8[cstr_p]
				if lhs:32 ~= rhs:32 then
					res = 0
					ret
				end
				if rhs:32 == 0 then
					res = 0
					ret
				end
				p1 += 1
				cstr_p += 1
				l1 -= 1
				if l1 <u 8 then
					break
				end
				tmp := cstr_p
				tmp &= 7
			end
			while l1 >=u 8 do
				lhs = mem64[p1]
				rhs = mem64[cstr_p]
				if lhs ~= rhs then
					res = 0
					ret
				end
				// Reject embedded NUL in matched 8-byte word: ((rhs - 0x0101...) & ~rhs & 0x8080...) != 0
				movi @tmp, 0x0101010101010101
				lhs -= tmp
				rhs = ~rhs
				lhs &= rhs
				tmp <<= 7
				lhs &= tmp
				if lhs ~= 0 then
					res = 0
					ret
				end
				p1 += 8
				cstr_p += 8
				l1 -= 8
			end
		end
		while l1 ~= 0 do
			lhs = mem8[p1]
			rhs = mem8[cstr_p]
			if lhs:32 ~= rhs:32 then
				res = 0
				ret
			end
			if rhs:32 == 0 then
				res = 0
				ret
			end
			p1 += 1
			cstr_p += 1
			l1 -= 1
		end
		rhs = mem8[cstr_p]
		if rhs:32 == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

// diag_err(arg0=line, arg1=msg_cstr)
diag_err:
	do
		let line @ abi.s0, msg @ abi.s1, src_p @ abi.s2
		let slen @ abi.s3, mlen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, ptr @ abi.arg4, end_p @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		assert_distinct a1, r0
		assert_distinct a1, a2
		assert_distinct a3, r0
		assert_distinct a3, a2
		assert_distinct t0, r0
		assert_distinct t0, a2
		assert_distinct ptr, r0
		assert_distinct ptr, a2
		assert_distinct end_p, r0
		assert_distinct end_p, a2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[256]), align 16
			line = a0
			msg = a1
			a2 = mem64[state + defs.State.err_cnt]
			a2 += 1
			mem64[state + defs.State.err_cnt] = a2
			src_p = mem64[state + defs.State.src_path]
			a2 = mem64[state + defs.State.last_err_msg]
			if a2 == 0 then
				mem64[state + defs.State.last_err_line] = line
				mem64[state + defs.State.last_err_msg] = msg
				mem64[state + defs.State.last_err_file] = src_p
			end
			a2 = mem64[state + defs.State.diag_suppressed]
			if a2 ~= 0 then
				goto .done
			end
			a0 = msg
			invoke strlen
			mlen := r0
			if src_p ~= 0 then
				a0 = src_p
				invoke strlen
				slen := r0
				// Total <= slen + 1 (':') + 20 (u64) + 9 (": error: ") + mlen + 1 ('\n') = slen + mlen + 31
				t0 := slen
				t0 += mlen
				if t0 <u slen then
					goto .fallback_src
				end
				if t0 >u 224 then
					goto .fallback_src
				end
				addr_stack @a3, frame.buf
				a1 := src_p
				a2 := slen
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a3] = t0
					a3 += 1
					a1 += 1
					a2 -= 1
				end
				t0 = ':'
				mem8[a3] = t0
				a3 += 1
				addr_stack @end_p, frame.buf + 255
				ptr := end_p
				a1 := line
				t0 = 10
				repeat
					if_arch aarch64
						udiv @r0, @a1, @t0
						msub @a2, @r0, @t0, @a1
					elseif_arch x86
						mov rax, @a1
						xor edx, edx
						div @t0
						if_abi win64_x64
							mov @a2, rdx
						else
							mov @a2:32, edx
						end
					end
					a2:32 += '0'
					ptr -= 1
					mem8[ptr] = a2
					a1 = r0
				until a1 == 0
				while ptr <u end_p do
					t0 = mem8[ptr]
					mem8[a3] = t0
					a3 += 1
					ptr += 1
				end
				addr.near @a1, .s_col_err
				a2 = 9
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a3] = t0
					a3 += 1
					a1 += 1
					a2 -= 1
				end
				a1 := msg
				a2 := mlen
				while a2 ~= 0 do
					t0 = mem8[a1]
					mem8[a3] = t0
					a3 += 1
					a1 += 1
					a2 -= 1
				end
				t0 = 10
				mem8[a3] = t0
				a3 += 1
				addr_stack @a1, frame.buf
				a2 := a3
				a2 -= a1
				a0 = 2
				invoke hsys.write_fd
				goto .done
			.fallback_src:
				a0 = 2
				a1 = src_p
				a2 = slen
				invoke hsys.write_fd
				a0 = 2
				addr.near @a1, .s_colon
				a2 = 1
				invoke hsys.write_fd
				addr_stack @end_p, frame.buf + 255
				ptr := end_p
				a1 := line
				t0 = 10
				repeat
					if_arch aarch64
						udiv @r0, @a1, @t0
						msub @a2, @r0, @t0, @a1
					elseif_arch x86
						mov rax, @a1
						xor edx, edx
						div @t0
						if_abi win64_x64
							mov @a2, rdx
						else
							mov @a2:32, edx
						end
					end
					a2:32 += '0'
					ptr -= 1
					mem8[ptr] = a2
					a1 = r0
				until a1 == 0
				a0 = 2
				a1 := ptr
				a2 := end_p
				a2 -= ptr
				invoke hsys.write_fd
				a0 = 2
				addr.near @a1, .s_col_err
				a2 = 9
				invoke hsys.write_fd
				a0 = 2
				a1 = msg
				a2 = mlen
				invoke hsys.write_fd
				a0 = 2
				addr.near @a1, .s_nl
				a2 = 1
				invoke hsys.write_fd
			else
				if mlen >u 248 then
					a0 = 2
					addr.near @a1, .s_err
					a2 = 7
					invoke hsys.write_fd
					a0 = 2
					a1 = msg
					a2 = mlen
					invoke hsys.write_fd
					a0 = 2
					addr.near @a1, .s_nl
					a2 = 1
					invoke hsys.write_fd
				else
					addr_stack @a3, frame.buf
					addr.near @a1, .s_err
					a2 = 7
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a3] = t0
						a3 += 1
						a1 += 1
						a2 -= 1
					end
					a1 := msg
					a2 := mlen
					while a2 ~= 0 do
						t0 = mem8[a1]
						mem8[a3] = t0
						a3 += 1
						a1 += 1
						a2 -= 1
					end
					t0 = 10
					mem8[a3] = t0
					a3 += 1
					addr_stack @a1, frame.buf
					a2 := a3
					a2 -= a1
					a0 = 2
					invoke hsys.write_fd
				end
			end
		.done:
		end
		ret
	end
.s_colon:   byte ":", 0
.s_col_err: byte ": error: ", 0
.s_err:     byte "error: ", 0
.s_nl:      byte "\n", 0

align 4
// out_bytes(arg0=buf, arg1=len)
// grow_out(arg0=additional_bytes_needed) — geometrically grows State.out_buf via mmap_anon
grow_out:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_old @ abi.s0, s_ocap @ abi.s1, s_len @ abi.s2, s_ncap @ abi.s3, s_new @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_old = mem64[state + defs.State.out_buf]
			s_ocap = mem64[state + defs.State.out_cap]
			s_len = mem64[state + defs.State.out_len]
			t0 := s_len
			t0 += a0
			if t0 <u s_len then
				goto .ovf
			end
			a0 = s_ocap
			if a0 == 0 then
				movi @a0, defs.OUT_INIT_CAP
			end
			a1 = t0
			a2 = 1
			invoke growth.next_capacity
			if r0 == 0 then
				goto .ovf
			end
			s_ncap = r0
			a0 := s_ncap
			invoke hsys.mmap_anon
			if r0 == 0 then
				goto .ovf
			end
			s_new := r0
			// Copy s_len bytes from s_old to s_new
			a0 := s_new
			a1 := s_old
			a2 := s_len
			while a2 >=u 8 do
				t0 = mem64[a1]
				mem64[a0] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0 = mem8[a1]
				mem8[a0] = t0
				a0 += 1
				a1 += 1
				a2 -= 1
			end
			mem64[state + defs.State.out_buf] = s_new
			mem64[state + defs.State.out_cap] = s_ncap
			a0 := s_old
			a1 := s_ocap
			invoke hsys.munmap_anon
			goto .ret
		.ovf:
			t0 = mem64[state + defs.State.embedded_mode]
			if t0 ~= 0 then
				t0 = 1
				mem64[state + defs.State.fatal_err] = t0
				t0 = mem64[state + defs.State.err_cnt]
				t0 += 1
				mem64[state + defs.State.err_cnt] = t0
				t0 = mem64[state + defs.State.last_err_msg]
				if t0 == 0 then
					addr.near @t0, .s_out_ovf
					mem64[state + defs.State.last_err_msg] = t0
					t0 = mem64[state + defs.State.src_path]
					mem64[state + defs.State.last_err_file] = t0
				end
			else
				a0 = 2
				addr.near @a1, .s_out_ovf
				invoke write_cstr
				a0 = 2
				invoke hsys.exit
			end
		.ret:
		end
		ret
	end
.s_out_ovf: byte "fatal: output buffer overflow\n", 0

align 4
// out_bytes(arg0=buf, arg1=len)
out_bytes:
	do
		let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
		let cap @ abi.arg4, end_len @ abi.arg5
		let s_src @ abi.s0, s_cnt @ abi.s1
		dst = mem64[state + defs.State.out_buf]
		cur = mem64[state + defs.State.out_len]
		cap = mem64[state + defs.State.out_cap]
		end_len = cur
		end_len += cnt
		if end_len >=u cur then
			if end_len <=u cap then
				dst += cur
				while cnt >=u 8 do
					cap = mem64[src]
					mem64[dst] = cap
					src += 8
					dst += 8
					cnt -= 8
				end
				while cnt ~= 0 do
					cap = mem8[src]
					mem8[dst] = cap
					src += 1
					dst += 1
					cnt -= 1
				end
				mem64[state + defs.State.out_len] = end_len
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_src := src
			s_cnt := cnt
			src := s_cnt
			invoke grow_out
			dst = mem64[state + defs.State.out_buf]
			cur = mem64[state + defs.State.out_len]
			end_len := cur
			end_len += s_cnt
			dst += cur
			src := s_src
			cnt := s_cnt
			while cnt >=u 8 do
				cap = mem64[src]
				mem64[dst] = cap
				src += 8
				dst += 8
				cnt -= 8
			end
			while cnt ~= 0 do
				cap = mem8[src]
				mem8[dst] = cap
				src += 1
				dst += 1
				cnt -= 1
			end
			mem64[state + defs.State.out_len] = end_len
		end
		ret
	end

// out_cstr(arg0=cstr) — single-pass 4x-unrolled pointer copy into growable out_buf
out_cstr:
	do
		let src @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let dst @ abi.arg2, len @ abi.arg3, cap @ abi.arg4, bval @ abi.arg5
		let t0 @ abi.t0
		let s_src @ abi.s0
		bval = mem8[src]
		if bval:32 == 0 then
			ret
		end
		dst = mem64[state + defs.State.out_buf]
		len = mem64[state + defs.State.out_len]
		cap = mem64[state + defs.State.out_cap]
		dst += len
		// Fast 4-byte unrolled loop while >= 4 bytes of headroom remain
		.fast4:
		t0 = len
		t0 += 4
		if t0 >u cap then
			goto .byte_lp
		end
		mem8[dst] = bval
		bval = mem8[src + 1]
		if bval:32 == 0 then
			len += 1
			mem64[state + defs.State.out_len] = len
			ret
		end
		mem8[dst + 1] = bval
		bval = mem8[src + 2]
		if bval:32 == 0 then
			len += 2
			mem64[state + defs.State.out_len] = len
			ret
		end
		mem8[dst + 2] = bval
		bval = mem8[src + 3]
		if bval:32 == 0 then
			len += 3
			mem64[state + defs.State.out_len] = len
			ret
		end
		mem8[dst + 3] = bval
		src += 4
		dst += 4
		len += 4
		bval = mem8[src]
		if bval:32 ~= 0 then
			goto .fast4
		end
		mem64[state + defs.State.out_len] = len
		ret
		.byte_lp:
		repeat
			if len >=u cap then
				goto .slow
			end
			mem8[dst] = bval
			dst += 1
			len += 1
			src += 1
			bval = mem8[src]
		until bval:32 == 0
		mem64[state + defs.State.out_len] = len
		ret
	.slow:
		mem64[state + defs.State.out_len] = len
		frame save abi.lr, abi.s0, align 16
			s_src := src
			invoke strlen
			a1 := r0
			src := s_src
			invoke out_bytes
		end
		ret
	end

align 4
// out_json_str(arg0=ptr, arg1=len) — emits JSON-quoted & escaped string to out_buf
out_json_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let p @ abi.s0, len @ abi.s1, idx @ abi.s2, run_start @ abi.s3, chr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p = a0
			len = a1
			a0 = '"'
			invoke out_ch
			idx = 0
			run_start = 0
			while idx <u len do
				chr:32 = mem8[p + idx]
				if chr:32 >=u 32 then
					if chr:32 ~= '"' then
						if chr:32 ~= '\\' then
							idx += 1
							continue
						end
					end
				end
				if idx >u run_start then
					a0 := p
					a0 += run_start
					a1 := idx
					a1 -= run_start
					invoke out_bytes
				end
				if chr:32 == '"' then
					addr.near @a0, .s_je_quot
					a1 = 2
					invoke out_bytes
				elseif chr:32 == '\\' then
					addr.near @a0, .s_je_bsl
					a1 = 2
					invoke out_bytes
				elseif chr:32 == 10 then
					addr.near @a0, .s_je_n
					a1 = 2
					invoke out_bytes
				elseif chr:32 == 13 then
					addr.near @a0, .s_je_r
					a1 = 2
					invoke out_bytes
				elseif chr:32 == 9 then
					addr.near @a0, .s_je_t
					a1 = 2
					invoke out_bytes
				else
					// Remaining C0 control bytes: \u00XX
					addr.near @a0, .s_je_u00
					a1 = 4
					invoke out_bytes
					a0 := chr
					a0 >>= 4
					a0 += '0'
					invoke out_ch
					addr.near @a1, .s_je_hex
					a0 := chr
					a0 &= 15
					a0 = mem8[a1 + a0]
					invoke out_ch
				end
				idx += 1
				run_start := idx
			end
			if idx >u run_start then
				a0 := p
				a0 += run_start
				a1 := idx
				a1 -= run_start
				invoke out_bytes
			end
			a0 = '"'
			invoke out_ch
		end
		ret
	end
.s_je_quot: byte "\\\""
.s_je_bsl:  byte "\\\\"
.s_je_n:    byte "\\n"
.s_je_r:    byte "\\r"
.s_je_t:    byte "\\t"
.s_je_hex:  byte "0123456789abcdef"
.s_je_u00:  byte "\\u00"

align 4
// out_json_cstr(arg0=cstr_or_0)
out_json_cstr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s = a0
			if s == 0 then
				a0 = '"'
				invoke out_ch
				a0 = '"'
				invoke out_ch
			else
				invoke strlen
				a1 := r0
				a0 = s
				invoke out_json_str
			end
		end
		ret
	end

// out_ch(arg0=ch)
out_ch:
	do
		let bval @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
		let s_ch @ abi.s0
		buf = mem64[state + defs.State.out_buf]
		len = mem64[state + defs.State.out_len]
		cap = mem64[state + defs.State.out_cap]
		if len <u cap then
			mem8[buf + len] = bval
			len += 1
			mem64[state + defs.State.out_len] = len
			ret
		end
		frame save abi.lr, abi.s0, align 16
			s_ch := bval
			bval = 1
			invoke grow_out
			buf = mem64[state + defs.State.out_buf]
			len = mem64[state + defs.State.out_len]
			mem8[buf + len] = s_ch
			len += 1
			mem64[state + defs.State.out_len] = len
		end
		ret
	end

// out_u64(arg0=val)
out_u64:
	do
		let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2, cap @ abi.arg3
		let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
		let ten @ abi.t0
		assert_distinct val, q
		assert_distinct val, rem
		assert_distinct ten, q
		assert_distinct ten, rem
		assert_distinct ptr, q
		assert_distinct ptr, rem
		assert_distinct end_p, q
		assert_distinct end_p, rem
		if a0 <u 10 then
			val = mem64[state + defs.State.out_buf]
			rem = mem64[state + defs.State.out_len]
			cap = mem64[state + defs.State.out_cap]
			if rem <u cap then
				a0:32 += '0'
				mem8[val + rem] = a0
				rem += 1
				mem64[state + defs.State.out_len] = rem
				ret
			end
		end
		frame save abi.lr, locals(buf: u8[33]), align 16
			val = a0
			addr_stack @ptr, frame.buf + 32
			end_p = ptr
			ten = 10
			repeat
				if_arch aarch64
					udiv @q, @val, @ten
					msub @rem, @q, @ten, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @ten
					if_abi win64_x64
						mov @rem, rdx
					else
						mov @rem:32, edx
					end
				end
				rem:32 += '0'
				ptr -= 1
				mem8[ptr] = rem
				val = q
			until val == 0
			a0 = ptr
			end_p -= ptr
			val = end_p
			invoke out_bytes
		end
		ret
	end

// out_i64(arg0=val) — handles INT64_MIN safely via unsigned negation
out_i64:
	do
		let a0 @ abi.arg0, val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			val = a0
			if val <s 0 then
				a0:32 = '-'
				invoke out_ch
				val = -val
			end
			a0 = val
			invoke out_u64
		end
		ret
	end

// out_nl()
out_nl:
	do
		let a0 @ abi.arg0
		a0:32 = 10
		tail_invoke out_ch
	end
