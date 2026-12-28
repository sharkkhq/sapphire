// src/sys_common.asm — Pure OS-independent portable runtime helpers
// Shared by src/sys.asm (Linux/Darwin POSIX seam) and src/os_ruby.asm (Ruby capability seam).

include once "src/scan_common.hydro" as scan_common
align 4
emit scan_common.text

// String callers keep live registers outside the narrow sys ABI across scans.
contract strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, flags
	stack_net 0
end
contract _scan_strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract streq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract _scan_streq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract tolower_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_net 0
	ensures   abi.ret0 == if(zext32(old(abi.arg0)) >=u 65 && zext32(old(abi.arg0)) <=u 90, zext32(old(abi.arg0)) + 32, old(abi.arg0))
end
contract strcaseeq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract _scan_strcaseeq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract is_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_net 0
	ensures   abi.ret0 == if((zext32(old(abi.arg0)) >=u 65 && zext32(old(abi.arg0)) <=u 90) || (zext32(old(abi.arg0)) >=u 97 && zext32(old(abi.arg0)) <=u 122) || zext32(old(abi.arg0)) == 95, 1, 0)
end
contract is_ident_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_net 0
	ensures   abi.ret0 == if((zext32(old(abi.arg0)) >=u 65 && zext32(old(abi.arg0)) <=u 90) || (zext32(old(abi.arg0)) >=u 97 && zext32(old(abi.arg0)) <=u 122) || (zext32(old(abi.arg0)) >=u 48 && zext32(old(abi.arg0)) <=u 57) || zext32(old(abi.arg0)) == 95, 1, 0)
end
contract is_valid_ident
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_u64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract i128_fits_signed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
	requires  abi.arg2 >=u 1 && abi.arg2 <=u 64
	ensures   abi.ret0 == if((old(abi.arg1) == 0 && old(abi.arg0) <=u ((1 << (old(abi.arg2) - 1)) - 1)) || (old(abi.arg1) == -1 && old(abi.arg0) >=u (0 - (1 << (old(abi.arg2) - 1)))), 1, 0)
end
contract i128_fits_unsigned
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
	requires  abi.arg2 >=u 1 && abi.arg2 <=u 64
	ensures   abi.ret0 == if(old(abi.arg1) == 0 && (old(abi.arg2) == 64 || old(abi.arg0) <=u ((1 << old(abi.arg2)) - 1)), 1, 0)
end
contract i128_fits_data_width
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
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
	stack_net 0
	ensures   (old(abi.arg1) <s old(abi.arg3) || (old(abi.arg1) == old(abi.arg3) && old(abi.arg0) <u old(abi.arg2))) ==> (abi.ret0 == -1)
	ensures   (old(abi.arg1) == old(abi.arg3) && old(abi.arg0) == old(abi.arg2)) ==> (abi.ret0 == 0)
	ensures   (old(abi.arg1) >s old(abi.arg3) || (old(abi.arg1) == old(abi.arg3) && old(abi.arg0) >u old(abi.arg2))) ==> (abi.ret0 == 1)
end
contract parse_i64
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract strcmp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract _scan_strcmp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract parse_u16_dec_slice
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_net 0
end
contract semver_caret_matches
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
	ensures   (old(abi.arg3) >u 0) ==> (abi.ret0 == if(old(abi.arg0) == old(abi.arg3) && (old(abi.arg1) >u old(abi.arg4) || (old(abi.arg1) == old(abi.arg4) && old(abi.arg2) >=u old(abi.arg5))), 1, 0))
	ensures   (old(abi.arg3) == 0 && old(abi.arg4) >u 0) ==> (abi.ret0 == if(old(abi.arg0) == 0 && old(abi.arg1) == old(abi.arg4) && old(abi.arg2) >=u old(abi.arg5), 1, 0))
	ensures   (old(abi.arg3) == 0 && old(abi.arg4) == 0) ==> (abi.ret0 == if(old(abi.arg0) == 0 && old(abi.arg1) == 0 && old(abi.arg2) == old(abi.arg5), 1, 0))
end
contract buf_append_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_net 0
end
contract buf_append_u64
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
contract solver_proc_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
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
	if_arch aarch64
		frame save x3..x17, x30, align 16
			do
				invoke _scan_strlen
			end
		end
	else
		frame save rdi, rcx, r8..r11, align 16
			do
				invoke _scan_strlen
			end
		end
	end
	ret

_scan_strlen:
	do
		tail_invoke scan_common.strlen
	end

hex_digits: byte "0123456789abcdef"

align 4
// streq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
streq:
	do
		let left @ abi.arg0, right @ abi.arg1, first @ abi.arg2, other @ abi.arg3, result @ abi.ret0
		if left == right then
			result = 1
			ret
		end
		first = mem8[left]
		other = mem8[right]
		if first ~= other then
			result = 0
			ret
		end
		if first == 0 then
			result = 1
			ret
		end
		left += 1
		right += 1
	end
	if_arch aarch64
		frame save x4..x17, x30, align 16
			do
				invoke _scan_streq
			end
		end
	else
		frame save r8..r11, align 16
			do
				invoke _scan_streq
			end
		end
	end
	ret

_scan_streq:
	do
		tail_invoke scan_common.streq
	end

// tolower_char(arg0=c) -> ret0=c
tolower_char:
	if_arch aarch64
		frame save x1..x17, x30, align 16
			do
				invoke scan_common.tolower_char
			end
		end
	else
		frame save rdi, rsi, rdx, rcx, r8..r11, align 16
			do
				invoke scan_common.tolower_char
			end
		end
	end
	ret

// strcaseeq(arg0=a, arg1=b) -> ret0=1 if ASCII case-insensitive equal, 0 otherwise
// Guard-page safe: never reads past NUL terminator.
strcaseeq:
	do
		let left @ abi.arg0, right @ abi.arg1, first @ abi.arg2, other @ abi.arg3, result @ abi.ret0
		if left == right then
			result = 1
			ret
		end
		// Reject before saving volatile registers. The full comparison still
		// distinguishes punctuation pairs that differ only by the case bit.
		first = mem8[left]
		other = mem8[right]
		first ~= other
		first &= ~32
		if first ~= 0 then
			result = 0
			ret
		end
	end
	if_arch aarch64
		frame save x4..x17, x30, align 16
			do
				invoke _scan_strcaseeq
			end
		end
	else
		frame save r8..r11, align 16
			do
				invoke _scan_strcaseeq
			end
		end
	end
	ret

_scan_strcaseeq:
	do
		tail_invoke scan_common.strcaseeq
	end

// is_ident_start(arg0=c) -> ret0=1/0
is_ident_start:
	if_arch aarch64
		frame save x1..x17, x30, align 16
			do
				invoke scan_common.is_ident_start
			end
		end
	else
		frame save rdi, rsi, rdx, rcx, r8..r11, align 16
			do
				invoke scan_common.is_ident_start
			end
		end
	end
	ret

// is_ident_char(arg0=c) -> ret0=1/0
is_ident_char:
	if_arch aarch64
		frame save x1..x17, x30, align 16
			do
				invoke scan_common.is_ident_char
			end
		end
	else
		frame save rdi, rsi, rdx, rcx, r8..r11, align 16
			do
				invoke scan_common.is_ident_char
			end
		end
	end
	ret

// is_valid_ident(arg0=s) -> ret0=1/0
is_valid_ident:
	do
		tail_invoke scan_common.is_valid_ident
	end

// parse_u64(arg0=cstr) -> ret0=val, ret1=ok(1/0)
parse_u64:
	do
		tail_invoke scan_common.parse_u64
	end

// ---- 128-bit Exact Arithmetic Helpers ----
// Value is (arg0=lo, arg1=hi) two's complement signed 128-bit

// i128_fits_signed(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_signed:
	do
		tail_invoke scan_common.i128_fits_signed
	end

// i128_fits_unsigned(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_unsigned:
	do
		tail_invoke scan_common.i128_fits_unsigned
	end

// i128_fits_data_width(arg0=lo, arg1=hi, arg2=nbits [8,16,32,64]) -> ret0=1/0
// Accepts [-2^(W-1), 2^W - 1]
i128_fits_data_width:
	if_arch aarch64
		frame save x1, x2, x6..x17, x30, align 16
			do
				invoke scan_common.i128_fits_data_width
			end
		end
	else
		frame save rdi, rsi, rdx, r10, r11, align 16
			do
				invoke scan_common.i128_fits_data_width
			end
		end
	end
	ret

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
	if_arch aarch64
		frame save x1..x17, x30, align 16
			do
				invoke scan_common.i128_cmp
			end
		end
	else
		frame save rdi, rsi, rdx, rcx, r8..r11, align 16
			do
				invoke scan_common.i128_cmp
			end
		end
	end
	ret

// parse_i64(arg0=str) -> ret0=val, ret1=ok(1/0); handles optional leading '-' and 0x/dec
parse_i64:
	do
		tail_invoke scan_common.parse_i64
	end

// strcmp(arg0=a, arg1=b) -> ret0 = -1 (a < b), 0 (a == b), 1 (a > b)
align 4
strcmp:
	if_arch aarch64
		frame save x4..x17, x30, align 16
			do
				invoke _scan_strcmp
			end
		end
	else
		frame save r8..r11, align 16
			do
				invoke _scan_strcmp
			end
		end
	end
	ret

_scan_strcmp:
	do
		tail_invoke scan_common.strcmp
	end

// parse_u16_dec_slice(arg0=ptr, arg1=len) -> ret0=val, ret1=ok(1/0)
align 4
parse_u16_dec_slice:
	if_arch aarch64
		frame save x5..x8, x11..x17, x30, align 16
			do
				invoke scan_common.parse_u16_dec_slice
			end
		end
	else
		frame save rdi, rsi, r9, align 16
			do
				invoke scan_common.parse_u16_dec_slice
			end
		end
	end
	ret

// semver_caret_matches(arg0=mod_maj, arg1=mod_min, arg2=mod_pat, arg3=req_maj, arg4=req_min, arg5=req_pat) -> ret0=1/0
align 4
semver_caret_matches:
	do
		tail_invoke scan_common.semver_caret_matches
	end

// buf_append_cstr(arg0=buf, arg1=pos, arg2=cap, arg3=cstr) -> ret0=new_pos
align 4
buf_append_cstr:
	if_arch aarch64
		frame save x1, x2, x5..x8, x10..x17, x30, align 16
			do
				invoke scan_common.buf_append_cstr
			end
		end
	else
		frame save rdi, rsi, rdx, r9, r11, align 16
			do
				invoke scan_common.buf_append_cstr
			end
		end
	end
	ret

// buf_append_u64(arg0=buf, arg1=pos, arg2=cap, arg3=value) -> ret0=new_pos
align 4
buf_append_u64:
	if_arch aarch64
		frame save x1, x2, x6..x8, x11..x17, x30, align 16
			do
				invoke scan_common.buf_append_u64
			end
		end
	else
		frame save rdi, rsi, rdx, align 16
			do
				invoke scan_common.buf_append_u64
			end
		end
	end
	ret

// solver_proc_init(arg0=SolverProc*)
solver_proc_init:
	do
		tail_invoke scan_common.solver_proc_init
	end

