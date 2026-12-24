// src/sys_common.asm — Pure OS-independent portable runtime helpers
// Shared by src/sys.asm (Linux/Darwin POSIX seam) and src/os_ruby.asm (Ruby capability seam).

// Small arrays stay in the bump pool. Larger ones own a slab, so all
// outstanding mappings (including parse failures) share normal teardown.
POOLED_BYTES = 16384

contract no_remap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	stack_max 0
	stack_net 0
end
contract release_array
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract grow_array
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
no_remap:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

// release_array(data, capacity, stride). Pooled allocations expire with the arena.
release_array:
	do
		let data @ abi.arg0, bytes @ abi.arg1, stride @ abi.arg2
		let prev @ abi.t0, next @ abi.t1
		bytes *= stride
		movi @prev, POOLED_BYTES
		if bytes <=u prev then
			ret
		end
		data -= sapphire.SLAB_HDR_SIZE
		next = mem64[data]
		prev = mem64[data + 16]
		if prev == 0 then
			mem64[state + sapphire.ST_SLAB_HEAD] = next
		else
			mem64[prev] = next
		end
		if next ~= 0 then
			mem64[next + 16] = prev
		end
		bytes = mem64[data + 8]
		tail_invoke sys.munmap_anon
	end

// grow_array(data, capacity, stride, required) -> (data, capacity).
// Only for full arrays of whole words. Growth invalidates interior pointers.
grow_array:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let result @ abi.ret0, count @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let old @ abi.s0, used @ abi.s1, stride @ abi.s2, target @ abi.s3, bytes @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fresh: u64), align 16
			old = a0
			used = a1
			stride = a2
			a0 = used
			a1 = a3
			invoke sys.next_capacity
			target = result
			if target == 0 then
				goto .overflow
			end
			bytes = target
			bytes *= stride
			movi @t0, POOLED_BYTES
			if bytes <=u t0 then
				a0 = bytes
				invoke sys.alloc
				goto .copy
			end
			movi @t0, sapphire.SLAB_HDR_SIZE + 0x3fff
			t0 += bytes
			if t0 <u bytes then
				goto .overflow
			end
			movi @bytes, ~0x3fff
			bytes &= t0
			t0 = used
			t0 *= stride
			movi @t1, POOLED_BYTES
			if t0 >u t1 then
				a0 = old
				a0 -= sapphire.SLAB_HDR_SIZE
				a1 = mem64[a0 + 8]
				a2 = bytes
				invoke sys.try_remap
				if result ~= 0 then
					t0 = mem64[result + 16]
					if t0 == 0 then
						mem64[state + sapphire.ST_SLAB_HEAD] = result
					else
						mem64[t0] = result
					end
					t0 = mem64[result]
					if t0 ~= 0 then
						mem64[t0 + 16] = result
					end
					mem64[result + 8] = bytes
					result += sapphire.SLAB_HDR_SIZE
					goto .done
				end
			end
			a0 = bytes
			invoke sys.mmap_anon
			t0 = mem64[state + sapphire.ST_SLAB_HEAD]
			if t0 ~= 0 then
				mem64[t0 + 16] = result
			end
			mem64[result] = t0
			mem64[result + 8] = bytes
			mem64[state + sapphire.ST_SLAB_HEAD] = result
			result += sapphire.SLAB_HDR_SIZE
		.copy:
			if used ~= 0 then
				mem64[stack + frame.fresh] = result
				bytes = used
				bytes *= stride
				t0 = 0
				while t0 <u bytes do
					t1 = mem64[old + t0]
					mem64[result + t0] = t1
					t0 += 8
				end
				a0 = old
				a1 = used
				a2 = stride
				invoke release_array
				result = mem64[stack + frame.fresh]
			end
		.done:
			count = target
			goto .ret
		.overflow:
			a0 = 2
			addr.near @a1, .message
			invoke sys.write_cstr
			a0 = 2
			invoke sys.exit
		.ret:
		end
		ret
	end
.message: byte "fatal: array capacity overflow\n", 0
align 4

contract release_scratch
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract release_compilation
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// The lexer slots and portable block scratch are consecutive (pointer, bytes) pairs.
assert sapphire.ST_DO_SCRATCH == sapphire.ST_LEX_SCRATCH + 64
assert sapphire.ST_DO_SCRATCH_CAP == sapphire.ST_DO_SCRATCH + 8
release_scratch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		let slot @ abi.s0, stop @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			movi @slot, sapphire.ST_LEX_SCRATCH
			slot += state
			stop = slot
			stop += 80
			while slot <u stop do
				a0 = mem64[slot]
				if a0 ~= 0 then
					a1 = mem64[slot + 8]
					t0 = 0
					mem64[slot] = t0
					mem64[slot + 8] = t0
					invoke sys.munmap_anon
				end
				slot += 16
			end
		end
		ret
	end

// Called before restoring the enclosing State for a target, trial or RPC.
release_compilation:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, slab @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke release_scratch
			slab = mem64[state + sapphire.ST_SLAB_HEAD]
			t0 = 0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0
			while slab ~= 0 do
				a0 = slab
				a1 = mem64[slab + 8]
				slab = mem64[slab]
				invoke sys.munmap_anon
			end
		end
		ret
	end

contract strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract streq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract tolower_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(zext32(old(abi.arg0)) >=u 65 && zext32(old(abi.arg0)) <=u 90, zext32(old(abi.arg0)) + 32, old(abi.arg0))
end
contract strcaseeq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract is_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if((zext32(old(abi.arg0)) >=u 65 && zext32(old(abi.arg0)) <=u 90) || (zext32(old(abi.arg0)) >=u 97 && zext32(old(abi.arg0)) <=u 122) || zext32(old(abi.arg0)) == 95, 1, 0)
end
contract is_ident_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if((zext32(old(abi.arg0)) >=u 65 && zext32(old(abi.arg0)) <=u 90) || (zext32(old(abi.arg0)) >=u 97 && zext32(old(abi.arg0)) <=u 122) || (zext32(old(abi.arg0)) >=u 48 && zext32(old(abi.arg0)) <=u 57) || zext32(old(abi.arg0)) == 95, 1, 0)
end
contract is_valid_ident
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 48
	stack_net 0
end
contract parse_u64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end
contract i128_fits_signed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
	requires  abi.arg2 >=u 1 && abi.arg2 <=u 64
	ensures   abi.ret0 == if((old(abi.arg1) == 0 && old(abi.arg0) <=u ((1 << (old(abi.arg2) - 1)) - 1)) || (old(abi.arg1) == -1 && old(abi.arg0) >=u (0 - (1 << (old(abi.arg2) - 1)))), 1, 0)
end
contract i128_fits_unsigned
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, flags
	stack_max 0
	stack_net 0
	requires  abi.arg2 >=u 1 && abi.arg2 <=u 64
	ensures   abi.ret0 == if(old(abi.arg1) == 0 && (old(abi.arg2) == 64 || old(abi.arg0) <=u ((1 << old(abi.arg2)) - 1)), 1, 0)
end
contract i128_fits_data_width
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
	requires  abi.arg2 >=u 1 && abi.arg2 <=u 64
	ensures   abi.ret0 == if((old(abi.arg1) == 0 && (old(abi.arg2) == 64 || old(abi.arg0) <=u ((1 << old(abi.arg2)) - 1))) || (old(abi.arg1) == -1 && old(abi.arg0) >=u (0 - (1 << (old(abi.arg2) - 1)))), 1, 0)
end
contract str_has_char
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract i128_cmp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   (old(abi.arg1) <s old(abi.arg3) || (old(abi.arg1) == old(abi.arg3) && old(abi.arg0) <u old(abi.arg2))) ==> (abi.ret0 == -1)
	ensures   (old(abi.arg1) == old(abi.arg3) && old(abi.arg0) == old(abi.arg2)) ==> (abi.ret0 == 0)
	ensures   (old(abi.arg1) >s old(abi.arg3) || (old(abi.arg1) == old(abi.arg3) && old(abi.arg0) >u old(abi.arg2))) ==> (abi.ret0 == 1)
end
contract parse_i64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 48
	stack_net 0
end
contract strcmp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
contract parse_u16_dec_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract semver_caret_matches
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	ensures   (old(abi.arg3) >u 0) ==> (abi.ret0 == if(old(abi.arg0) == old(abi.arg3) && (old(abi.arg1) >u old(abi.arg4) || (old(abi.arg1) == old(abi.arg4) && old(abi.arg2) >=u old(abi.arg5))), 1, 0))
	ensures   (old(abi.arg3) == 0 && old(abi.arg4) >u 0) ==> (abi.ret0 == if(old(abi.arg0) == 0 && old(abi.arg1) == old(abi.arg4) && old(abi.arg2) >=u old(abi.arg5), 1, 0))
	ensures   (old(abi.arg3) == 0 && old(abi.arg4) == 0) ==> (abi.ret0 == if(old(abi.arg0) == 0 && old(abi.arg1) == 0 && old(abi.arg2) == old(abi.arg5), 1, 0))
end
contract buf_append_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract buf_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract solver_proc_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, SP_SIZE)
	writes    abi.arg0, SP_SIZE
	ensures   mem64[old(abi.arg0) + SP_PID] == -1
	ensures   mem64[old(abi.arg0) + SP_IN_WR] == -1
	ensures   mem64[old(abi.arg0) + SP_OUT_RD] == -1
	ensures   mem64[old(abi.arg0) + SP_EXE] == 0
	ensures   mem64[old(abi.arg0) + SP_OBUF] == 0
	ensures   mem64[old(abi.arg0) + SP_OCAP] == 0
end

struct SolverProc
	pid:     i64
	in_wr:   i64
	out_rd:  i64
	exe:     u64
	out_buf: u64
	out_cap: u64
end
assert SolverProc.SIZE == 48
SP_PID    = SolverProc.pid
SP_IN_WR  = SolverProc.in_wr
SP_OUT_RD = SolverProc.out_rd
SP_EXE    = SolverProc.exe
SP_OBUF   = SolverProc.out_buf
SP_OCAP   = SolverProc.out_cap
SP_SIZE   = SolverProc.SIZE

struct SpawnPipeArgs
	exe_path:    u64
	argv_ptr:    u64
	in_buf:      u64
	in_len:      u64
	out_buf_ptr: u64
	out_len_ptr: u64
	timeout_ms:  u64
end
assert SpawnPipeArgs.SIZE == 56
SPA_EXE      = SpawnPipeArgs.exe_path
SPA_ARGV     = SpawnPipeArgs.argv_ptr
SPA_IN_BUF   = SpawnPipeArgs.in_buf
SPA_IN_LEN   = SpawnPipeArgs.in_len
SPA_OUT_BUF  = SpawnPipeArgs.out_buf_ptr
SPA_OUT_LEN  = SpawnPipeArgs.out_len_ptr
SPA_TIMEOUT  = SpawnPipeArgs.timeout_ms
SPA_SIZE     = SpawnPipeArgs.SIZE


align 4
// strlen(arg0=s) -> ret0=len
strlen:
	do
		let start @ abi.arg0, cursor @ abi.arg1, byte_val @ abi.arg2
		let result @ abi.ret0
		cursor = start
		byte_val = mem8[cursor]
		if byte_val ~= 0 then
			repeat
				cursor += 1
				byte_val = mem8[cursor]
			until byte_val == 0
		end
		cursor -= start
		result = cursor
		ret
	end

hex_digits: byte "0123456789abcdef"

align 4
// streq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
streq:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
		let result @ abi.ret0
		if a == b then
			result = 1
			ret
		end
		ca = mem8[a]
		cb = mem8[b]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		.lp:
		ca = mem8[a + 1]
		cb = mem8[b + 1]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 2]
		cb = mem8[b + 2]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 3]
		cb = mem8[b + 3]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		ca = mem8[a + 4]
		cb = mem8[b + 4]
		if ca:32 ~= cb:32 then
			result = 0
			ret
		end
		if ca:32 == 0 then
			result = 1
			ret
		end
		a += 4
		b += 4
		goto .lp
	end

// tolower_char(arg0=c) -> ret0=c
tolower_char:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 >=s 'A' then
			if c:32 <=s 'Z' then
				c:32 += 32
			end
		end
		res := c
		ret
	end

// strcaseeq(arg0=a, arg1=b) -> ret0=1 if ASCII case-insensitive equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
strcaseeq:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
		let res @ abi.ret0
		if a == b then
			res = 1
			ret
		end
		ca = mem8[a]
		cb = mem8[b]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		.lp:
		ca = mem8[a + 1]
		cb = mem8[b + 1]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		ca = mem8[a + 2]
		cb = mem8[b + 2]
		if ca:32 ~= cb:32 then
			cb:32 ~= ca:32
			if cb:32 ~= 0x20 then
				res = 0
				ret
			end
			cb:32 |= ca:32
			cb:32 -= 'a'
			if cb:32 >=u 26 then
				res = 0
				ret
			end
		elseif ca:32 == 0 then
			res = 1
			ret
		end
		a += 2
		b += 2
		goto .lp
	end

// is_ident_start(arg0=c) -> ret0=1/0
is_ident_start:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 == '_' then
			res = 1
			ret
		end
		res := c
		res:32 |= 32
		res:32 -= 'a'
		if res:32 <u 26 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// is_ident_char(arg0=c) -> ret0=1/0
is_ident_char:
	do
		let c @ abi.arg0, res @ abi.ret0
		if c:32 == '_' then
			res = 1
			ret
		end
		res := c
		res:32 -= '0'
		if res:32 <u 10 then
			res = 1
			ret
		end
		res:32 += '0'
		res:32 |= 32
		res:32 -= 'a'
		if res:32 <u 26 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// is_valid_ident(arg0=s) -> ret0=1/0
is_valid_ident:
	do
		let a0 @ abi.arg0, res @ abi.ret0, p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			p = a0
			a0 = mem8[p]
			invoke is_ident_start
			if res ~= 0 then
				repeat
					p += 1
					a0 = mem8[p]
					if a0 == 0 then
						res = 1
						break
					end
					invoke is_ident_char
				until res == 0
			end
		end
		ret
	end

// parse_u64(arg0=cstr) -> ret0=val, ret1=ok(1/0)
parse_u64:
	do
		let s @ abi.arg0, next_c @ abi.arg1
		let val @ abi.arg3, c @ abi.arg4, ten @ abi.arg5
		let res0 @ abi.ret0, res1 @ abi.ret1
		assert_distinct val, res0
		assert_distinct val, res1
		val = 0
		c = mem8[s]
		if c:32 == 0 then
			res0 = 0
			res1 = 0
			ret
		end
		if c:32 == '0' then
			next_c = mem8[s + 1]
			next_c:32 |= 32
			if next_c:32 == 'x' then
				s += 2
				c = mem8[s]
				if c:32 == 0 then
					res0 = 0
					res1 = 0
					ret
				end
				while c:32 ~= 0 do
					if c:32 >=s '0' then
						if c:32 <=s '9' then
							c:32 -= '0'
						else
							c:32 |= 32
							if c:32 <s 'a' then
								res0 = 0
								res1 = 0
								ret
							end
							if c:32 >s 'f' then
								res0 = 0
								res1 = 0
								ret
							end
							c:32 -= 'a'
							c:32 += 10
						end
					else
						res0 = 0
						res1 = 0
						ret
					end
					val <<= 4
					val |= c
					s += 1
					c = mem8[s]
				end
				res0 = val
				res1 = 1
				ret
			end
		end
		ten = 10
		while c:32 ~= 0 do
			c:32 -= '0'
			if c:32 >u 9 then
				res0 = 0
				res1 = 0
				ret
			end
			val *= ten
			val += c
			s += 1
			c = mem8[s]
		end
		res0 = val
		res1 = 1
		ret
	end

// ---- 128-bit Exact Arithmetic Helpers ----
// Value is (arg0=lo, arg1=hi) two's complement signed 128-bit

// i128_fits_signed(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_signed:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, pow2 @ abi.arg4, bound @ abi.arg5
		let res @ abi.ret0
		if nbits == 64 then
			if hi == 0 then
				if lo >=s 0 then
					res = 1
				else
					res = 0
				end
				ret
			end
			bound = -1
			if hi == bound then
				if lo <s 0 then
					res = 1
				else
					res = 0
				end
				ret
			end
			res = 0
			ret
		end
		sh = nbits
		sh -= 1
		pow2 = 1
		if_arch aarch64
			lsl @pow2, @pow2, @sh
		elseif_arch x86
			shl @pow2, cl
		end
		if hi == 0 then
			bound = pow2
			bound -= 1
			if lo <=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		bound = -1
		if hi == bound then
			bound = pow2
			bound = -bound
			if lo >=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		res = 0
		ret
	end

// i128_fits_unsigned(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_unsigned:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, mask @ abi.arg4, res @ abi.ret0
		if hi ~= 0 then
			res = 0
			ret
		end
		if nbits == 64 then
			res = 1
			ret
		end
		sh = nbits
		mask = 1
		if_arch aarch64
			lsl @mask, @mask, @sh
		elseif_arch x86
			shl @mask, cl
		end
		mask -= 1
		if lo <=u mask then
			res = 1
		else
			res = 0
		end
		ret
	end

// i128_fits_data_width(arg0=lo, arg1=hi, arg2=nbits [8,16,32,64]) -> ret0=1/0
// Accepts [-2^(W-1), 2^W - 1]
i128_fits_data_width:
	do
		let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
		let sh @ abi.arg3, bound @ abi.arg4, neg1 @ abi.arg5
		let res @ abi.ret0
		if nbits == 64 then
			if hi == 0 then
				res = 1
				ret
			end
			neg1 = -1
			if hi == neg1 then
				if lo <s 0 then
					res = 1
					ret
				end
			end
			res = 0
			ret
		end
		if hi == 0 then
			sh = nbits
			bound = 1
			if_arch aarch64
				lsl @bound, @bound, @sh
			elseif_arch x86
				shl @bound, cl
			end
			bound -= 1
			if lo <=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		neg1 = -1
		if hi == neg1 then
			sh = nbits
			sh -= 1
			bound = 1
			if_arch aarch64
				lsl @bound, @bound, @sh
			elseif_arch x86
				shl @bound, cl
			end
			bound = -bound
			if lo >=u bound then
				res = 1
			else
				res = 0
			end
			ret
		end
		res = 0
		ret
	end

// str_has_char(arg0=s, arg1=c) -> ret0=1 if found else 0
str_has_char:
	do
		let s @ abi.arg0, target @ abi.arg1, c @ abi.arg2, res @ abi.ret0
		repeat
			c = mem8[s]
			s += 1
			if c:32 == 0 then
				res = 0
				ret
			end
		until c:32 == target:32
		res = 1
		ret
	end

// i128_cmp(arg0=a.lo, arg1=a.hi, arg2=b.lo, arg3=b.hi) -> ret0 = -1, 0, or +1 (signed 128-bit)
i128_cmp:
	do
		let a_lo @ abi.arg0, a_hi @ abi.arg1, b_lo @ abi.arg2, b_hi @ abi.arg3
		let res @ abi.ret0
		if a_hi <s b_hi then
			res = -1
			ret
		end
		if a_hi >s b_hi then
			res = 1
			ret
		end
		if a_lo <u b_lo then
			res = -1
			ret
		end
		if a_lo >u b_lo then
			res = 1
			ret
		end
		res = 0
		ret
	end

// parse_i64(arg0=str) -> ret0=val, ret1=ok(1/0); handles optional leading '-' and 0x/dec
parse_i64:
	do
		let s @ abi.arg0, c @ abi.arg1
		let val @ abi.ret0, ok @ abi.ret1
		let is_neg @ abi.s0
		frame save abi.lr, abi.s0, align 16
			is_neg = 0
			c = mem8[s]
			if c:32 == 0 then
				val = 0
				ok = 0
			else
				if c:32 == '-' then
					is_neg = 1
					s += 1
				end
				invoke parse_u64
				if ok == 0 then
					val = 0
					ok = 0
				else
					if is_neg ~= 0 then
						val = -val
					end
					ok = 1
				end
			end
		end
		ret
	end

// strcmp(arg0=a, arg1=b) -> ret0 = -1 (a < b), 0 (a == b), 1 (a > b)
align 4
strcmp:
	do
		let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3, res @ abi.ret0
		repeat
			ca = mem8[a]
			cb = mem8[b]
			if ca:32 ~= cb:32 then
				if ca:32 <u cb:32 then
					res = -1
				else
					res = 1
				end
				ret
			end
			if ca:32 == 0 then
				res = 0
				ret
			end
			a += 1
			b += 1
		until ca:32 == 0
		res = 0
		ret
	end

// parse_u16_dec_slice(arg0=ptr, arg1=len) -> ret0=val, ret1=ok(1/0)
align 4
parse_u16_dec_slice:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1
		let p @ abi.arg2, n @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		p := ptr_in
		n := len_in
		if n == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		r0 = 0
		idx = 0
		while idx <u n do
			t0:32 = mem8[p + idx]
			if t0 <u '0' then
				r0 = 0
				r1 = 0
				ret
			end
			if t0 >u '9' then
				r0 = 0
				r1 = 0
				ret
			end
			t0 -= '0'
			t1 := r0
			t1 <<= 3
			r0 <<= 1
			r0 += t1
			r0 += t0
			movi @t1, 65535
			if r0 >u t1 then
				r0 = 0
				r1 = 0
				ret
			end
			idx += 1
		end
		r1 = 1
		ret
	end

// semver_caret_matches(arg0=mod_maj, arg1=mod_min, arg2=mod_pat, arg3=req_maj, arg4=req_min, arg5=req_pat) -> ret0=1/0
align 4
semver_caret_matches:
	do
		let mmaj @ abi.arg0, mmin @ abi.arg1, mpat @ abi.arg2
		let rmaj @ abi.arg3, rmin @ abi.arg4, rpat @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 := mmaj
		if rmaj >u 0 then
			if t0 ~= rmaj then
				r0 = 0
				ret
			end
			if mmin >u rmin then
				r0 = 1
				ret
			end
			if mmin == rmin then
				if mpat >=u rpat then
					r0 = 1
					ret
				end
			end
			r0 = 0
			ret
		end
		if rmin >u 0 then
			if t0 ~= 0 then
				r0 = 0
				ret
			end
			if mmin == rmin then
				if mpat >=u rpat then
					r0 = 1
					ret
				end
			end
			r0 = 0
			ret
		end
		if t0 == 0 then
			if mmin == 0 then
				if mpat == rpat then
					r0 = 1
					ret
				end
			end
		end
		r0 = 0
		ret
	end

// buf_append_cstr(arg0=buf, arg1=pos, arg2=cap, arg3=cstr) -> ret0=new_pos
align 4
buf_append_cstr:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, src @ abi.arg3
		let buf @ abi.arg4, t0 @ abi.t0, r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		repeat
			t0:32 = mem8[src]
			if t0:32 == 0 then
				break
			end
			if r0 >=u cap then
				break
			end
			mem8[buf + r0] = t0
			r0 += 1
			src += 1
		until t0:32 == 0
		t0 = 0
		mem8[buf + r0] = t0
		ret
	end

// buf_append_u64(arg0=buf, arg1=pos, arg2=cap, arg3=u16_val) -> ret0=new_pos
align 4
buf_append_u64:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, val @ abi.arg3
		let buf @ abi.arg4, started @ abi.arg5, dig @ abi.t0, p10 @ abi.t1
		let r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		started = 0
		movi @p10, 10000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 1000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 100
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 10
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		if r0 <u cap then
			val += '0'
			mem8[buf + r0] = val
			r0 += 1
		end
		dig = 0
		mem8[buf + r0] = dig
		ret
	end

// solver_proc_init(arg0=SolverProc*)
solver_proc_init:
	do
		let p @ abi.arg0, t0 @ abi.t0
		t0 = -1
		mem64[p + SP_PID] = t0
		mem64[p + SP_IN_WR] = t0
		mem64[p + SP_OUT_RD] = t0
		t0 = 0
		mem64[p + SP_EXE] = t0
		mem64[p + SP_OBUF] = t0
		mem64[p + SP_OCAP] = t0
		ret
	end

