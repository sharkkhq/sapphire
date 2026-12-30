// tools/hydro/sys.asm — System runtime, bump allocator, file I/O, strings, diagnostics, output buffer
// Portable across AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).
// All non-exiting functions preserve callee-saved regs, `state`, and `x8` on AArch64.

if_abi darwin_a64
    import "std/abi/darwin.asm" as dsys
    DIRENT_DTYPE_OFF = 20
    DIRENT_NAME_OFF  = 21
    SYS_CHMOD_NUM    = 15
else
    import "std/abi/linux.asm" as lsys
    DIRENT_DTYPE_OFF = 18
    DIRENT_NAME_OFF  = 19
    if_arch aarch64
        SYS_FCHMODAT_NUM = 53
    else
        SYS_FCHMODAT_NUM = 268
    end
end

include once "sys_common.asm"
alias init_tables = sys_common.init_tables
alias alloc = sys_common.alloc
alias write_cstr = sys_common.write_cstr
alias write_u64_fd = sys_common.write_u64_fd
alias strlen = sys_common.strlen
alias streq_slice = sys_common.streq_slice
alias streq_cstr = sys_common.streq_cstr
alias diag_err = sys_common.diag_err
alias grow_out = sys_common.grow_out
alias out_bytes = sys_common.out_bytes
alias out_cstr = sys_common.out_cstr
alias out_json_str = sys_common.out_json_str
alias out_json_cstr = sys_common.out_json_cstr
alias out_ch = sys_common.out_ch
alias out_u64 = sys_common.out_u64
alias out_i64 = sys_common.out_i64
alias out_nl = sys_common.out_nl

// ---- Function Contracts ----

contract exit
    inputs    abi.arg0
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    noreturn
end

contract mmap_anon
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract munmap_anon
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract write_fd
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 16896
	stack_net 0
end

contract plan_destination_ok
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _file_identity
	inputs abi.arg0
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract write_file
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract file_exists
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract readlink_exe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 4160
	stack_net 0
end

contract _open_dir
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

contract _close_fd
    inputs    abi.arg0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

contract is_dir
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_net 0
end

contract list_dir
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_net 0
end

contract getpid
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

contract chmod_exec
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

contract unlink_file
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

contract spawn_wait
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_net 0
end

contract hash_blake3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

// ---- Process & Memory ----

align 4
// exit(arg0=code) [noreturn]
exit:
    do
        let code @ abi.arg0
        if_abi darwin_a64
            mov x16, dsys.SYS_EXIT
            svc 0x80
        elseif_arch aarch64
            mov x8, lsys.SYS_EXIT
            svc 0
        elseif_arch x86
            mov eax, lsys.SYS_EXIT
            syscall
        end
    end

// mmap_anon(arg0=bytes) -> ret0=zeroed 16KiB-aligned anonymous RW mapping (fatals on failure)
align 4
mmap_anon:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let t0 @ abi.t0
        let s_sz @ abi.s0
        frame save abi.lr, abi.s0, locals(saved_x8: u64, saved_ptr: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            s_sz := a0
            if s_sz == 0 then
                movi @s_sz, 0x4000
            else
                movi @t0, 0x3fff
                t0 += s_sz
                if t0 <u s_sz then
                    goto .oom
                end
                s_sz := t0
                movi @t0, ~0x3fff
                s_sz &= t0
            end
            if_abi darwin_a64
                mov x0, 0
                mov x1, @s_sz
                mov x2, dsys.PROT_READ | dsys.PROT_WRITE
                mov x3, dsys.MAP_PRIV_ANON
                mov x4, -1
                mov x5, 0
                mov x16, dsys.SYS_MMAP
                svc 0x80
                b.cs .oom
            elseif_arch aarch64
                mov x0, 0
                mov x1, @s_sz
                mov x2, 3
                mov x3, 0x22
                mov x4, -1
                mov x5, 0
                mov x8, lsys.SYS_MMAP
                svc 0
                cmn x0, 4096
                b.hi .oom
            elseif_arch x86
                xor edi, edi
                mov rsi, @s_sz
                mov edx, 3
                mov r10d, 0x22
                mov r8, -1
                xor r9d, r9d
                mov eax, lsys.SYS_MMAP
                syscall
                cmp rax, -4096
                ja .oom
            end
            movi @t0, 2097152
            if s_sz >=u t0 then
                if_abi darwin_a64
                elseif_arch aarch64
                    str x0, [sp, frame.saved_ptr]
                    mov x1, @s_sz
                    mov x2, 14
                    mov x8, 233
                    svc 0
                    ldr x0, [sp, frame.saved_ptr]
                elseif_arch x86
                    mov [rsp + frame.saved_ptr], rax
                    mov rdi, rax
                    mov rsi, @s_sz
                    mov edx, 14
                    mov eax, 28
                    syscall
                    mov rax, [rsp + frame.saved_ptr]
                end
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            goto .ret
        .oom:
            a0 = 2
            addr.near @a1, .s_mmap_oom
            invoke write_cstr
            a0 = 2
            invoke exit
        .ret:
        end
        ret
    end
.s_mmap_oom: byte "fatal: out of memory (mmap failed)\n", 0

align 4
// munmap_anon(arg0=ptr, arg1=bytes)
munmap_anon:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
        let s_p @ abi.s0, s_sz @ abi.s1
        frame save abi.s0, abi.s1, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            s_p := a0
            s_sz := a1
			if s_p ~= 0 then
				if s_sz ~= 0 then
					movi @t0, 0x3fff
					t0 += s_sz
					if t0 >=u s_sz then
						s_sz := t0
						movi @t0, ~0x3fff
						s_sz &= t0
						if_abi darwin_a64
							mov x0, @s_p
							mov x1, @s_sz
							mov x16, dsys.SYS_MUNMAP
							svc 0x80
						elseif_arch aarch64
							mov x0, @s_p
							mov x1, @s_sz
							mov x8, lsys.SYS_MUNMAP
							svc 0
						elseif_arch x86
							mov rdi, @s_p
							mov rsi, @s_sz
							mov eax, lsys.SYS_MUNMAP
							syscall
						end
					end
				end
			end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// ---- Low-Level I/O (preserves x8 on AArch64) ----

align 4
// write_fd(arg0=fd, arg1=buf, arg2=len) -> ret0=1 on full write, 0 on error
write_fd:
	do
		let fd @ abi.s0, buf @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, nw @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, locals(saved_x8: u64), align 16
			if_abi darwin_a64
				str x16, [sp, frame.saved_x8]
			elseif_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			fd = a0
			buf = a1
			rem = a2
			while rem ~= 0 do
				a0 = fd
				a1 = buf
				a2 = rem
				if_abi darwin_a64
					mov x16, dsys.SYS_WRITE
					svc 0x80
					b.cc .hwfd_ok
					neg x0, x0
				.hwfd_ok:
				elseif_arch aarch64
					mov x8, lsys.SYS_WRITE
					svc 0
				elseif_arch x86
					mov eax, lsys.SYS_WRITE
					syscall
				end
				if nw <s 0 then
					a1 = -4
					if nw == a1 then
						continue
					end
					break
				end
				if nw == 0 then
					break
				end
				buf += nw
				rem -= nw
			end
			if rem == 0 then
				nw = 1
			else
				nw = 0
			end
			if_abi darwin_a64
				ldr x16, [sp, frame.saved_x8]
			elseif_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

READ_STACK_CAP = 16352  // 32B scalars + 16352B sbuf = exact 16KiB (0x4000) AArch64 split frame

// read_file(arg0=path) -> ret0=buf (NUL-terminated, 0 on error), ret1=len
// Reads small files (<READ_STACK_CAP) into a stack buffer and copies straight into sys.alloc (zero mmap/munmap).
// Larger files (>=READ_STACK_CAP) promote to growable mmap_anon; files <64KiB compact into sys.alloc.
read_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res0 @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let fd @ abi.s0, cap @ abi.s1, buf @ abi.s2, total @ abi.s3, had_err @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_x8: u64, nbuf: u64, ncap: u64, is_stdin: u64, sbuf: u8[READ_STACK_CAP]), align 16
			if_abi darwin_a64
				str x16, [sp, frame.saved_x8]
			elseif_arch aarch64
				str x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
			t0 = 0
			mem64[stack + frame.is_stdin] = t0
			// Support standalone '-' as stdin (fd 0)
			t0:32 = mem8[a0]
			if t0:32 == '-' then
				t0:32 = mem8[a0 + 1]
				if t0:32 == 0 then
					fd = 0
					t0 = 1
					mem64[stack + frame.is_stdin] = t0
					goto .hrf_have_fd
				end
			end
			if_abi darwin_a64
				mov x1, x0
				mov x0, dsys.AT_FDCWD
				mov x2, dsys.O_RDONLY
				mov x3, 0
				mov x16, dsys.SYS_OPENAT
				svc 0x80
				b.cc .hrf_o_ok
				neg x0, x0
			.hrf_o_ok:
			elseif_arch aarch64
				mov x1, x0
				mov x0, lsys.AT_FDCWD
				mov x2, lsys.O_RDONLY
				mov x3, 0
				mov x8, lsys.SYS_OPENAT
				svc 0
			elseif_arch x86
				mov rsi, rdi
				mov rdi, lsys.AT_FDCWD
				mov edx, lsys.O_RDONLY
				xor r10d, r10d
				mov eax, lsys.SYS_OPENAT
				syscall
			end
			if res0 <s 0 then
				res0 = 0
				res1 = 0
				goto .restore_x8
			end
			fd := res0
		.hrf_have_fd:
			addr_stack @buf, frame.sbuf
			movi @cap, READ_STACK_CAP
			total = 0
			had_err = 0

			// Fast path: read up to 16KiB into stack buffer (zero mmap/munmap syscalls)
		.rd_stack_loop:
			if total >=u cap then
				goto .promote_mmap
			end
			a2 := cap
			a2 -= total
			a1 := buf
			a1 += total
			if_abi darwin_a64
				mov x0, @fd
				mov x16, dsys.SYS_READ
				svc 0x80
				b.cc .hrf_sr_ok
				neg x0, x0
			.hrf_sr_ok:
			elseif_arch aarch64
				mov x0, @fd
				mov x8, lsys.SYS_READ
				svc 0
			elseif_arch x86
				mov rdi, @fd
				mov eax, lsys.SYS_READ
				syscall
			end
			if res0 <s 0 then
				a1 = -4
				if res0 == a1 then
					goto .rd_stack_loop
				end
				had_err = 1
				goto .rd_stack_done
			end
			if res0 == 0 then
				goto .rd_stack_done
			end
			total += res0
			goto .rd_stack_loop

		.rd_stack_done:
			t0 = mem64[stack + frame.is_stdin]
			if t0 == 0 then
				if_abi darwin_a64
					mov x0, @fd
					mov x16, dsys.SYS_CLOSE
					svc 0x80
				elseif_arch aarch64
					mov x0, @fd
					mov x8, lsys.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					mov eax, lsys.SYS_CLOSE
					syscall
				end
			end
			if had_err ~= 0 then
				res0 = 0
				res1 = 0
				goto .restore_x8
			end
			a0 := total
			a0 += 1
			invoke alloc
			mem64[stack + frame.nbuf] = res0
			a0 := res0
			a1 := buf
			a2 := total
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
			t0 = 0
			mem8[a0] = t0
			res0 = mem64[stack + frame.nbuf]
			res1 := total
			goto .restore_x8

			// Slow path (>= 16KiB): promote stack buffer into growable mmap_anon
		.promote_mmap:
			movi @cap, 65536
			a0 := cap
			invoke mmap_anon
			a0 := res0
			a1 := buf
			a2 := total
			buf := res0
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

		.rd_loop:
			// Ensure room for at least 1 read byte + NUL terminator
			t0 := total
			t0 += 1
			if t0 >=u cap then
				t1 := cap
				t1 <<= 1
				if t1 <=u cap then
					had_err = 1
					goto .rd_done
				end
				mem64[stack + frame.ncap] = t1
				a0 := t1
				invoke mmap_anon
				mem64[stack + frame.nbuf] = res0
				// Copy total bytes from buf to nbuf
				a0 := res0
				a1 := buf
				a2 := total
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
				a0 := buf
				a1 := cap
				invoke munmap_anon
				buf = mem64[stack + frame.nbuf]
				cap = mem64[stack + frame.ncap]
			end

			a2 := cap
			a2 -= 1
			a2 -= total
			a1 := buf
			a1 += total
			if_abi darwin_a64
				mov x0, @fd
				mov x16, dsys.SYS_READ
				svc 0x80
				b.cc .hrf_r_ok
				neg x0, x0
			.hrf_r_ok:
			elseif_arch aarch64
				mov x0, @fd
				mov x8, lsys.SYS_READ
				svc 0
			elseif_arch x86
				mov rdi, @fd
				mov eax, lsys.SYS_READ
				syscall
			end
			if res0 <s 0 then
				a1 = -4
				if res0 == a1 then
					goto .rd_loop
				end
				had_err = 1
				goto .rd_done
			end
			if res0 == 0 then
				goto .rd_done
			end
			total += res0
			goto .rd_loop

		.rd_done:
			t0 = mem64[stack + frame.is_stdin]
			if t0 == 0 then
				if_abi darwin_a64
					mov x0, @fd
					mov x16, dsys.SYS_CLOSE
					svc 0x80
				elseif_arch aarch64
					mov x0, @fd
					mov x8, lsys.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					mov eax, lsys.SYS_CLOSE
					syscall
				end
			end
			if had_err ~= 0 then
				a0 := buf
				a1 := cap
				invoke munmap_anon
				res0 = 0
				res1 = 0
			else
				t0 = 0
				mem8[buf + total] = t0
				// Compact small files (<64KiB) into bump arena to avoid VMA proliferation
				t0 := total
				t0 += 1
				movi @t1, 65536
				if t0 <u t1 then
					a0 := t0
					invoke alloc
					mem64[stack + frame.nbuf] = res0
					a0 := res0
					a1 := buf
					a2 := total
					a2 += 1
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
					a0 := buf
					a1 := cap
					invoke munmap_anon
					res0 = mem64[stack + frame.nbuf]
					res1 := total
				else
					res0 := buf
					res1 := total
				end
			end
		.restore_x8:
			if_abi darwin_a64
				ldr x16, [sp, frame.saved_x8]
			elseif_arch aarch64
				ldr x8, [sp, frame.saved_x8]
			elseif_arch x86
			end
		end
		ret
	end

// An existing plan may alias another file through a link or an absolute
// spelling. Check after the other outputs exist, before truncating it.
plan_destination_ok:
	do
		let a0 @ abi.arg0, result @ abi.ret0, second @ abi.ret1, t0 @ abi.t0
		let device @ abi.s0, inode @ abi.s1, cursor @ abi.s2, remaining @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(names: u64[3]), align 16
			a0 = mem64[state + defs.State.plan_path]
			invoke _file_identity
			movi @t0, -2
			if result == t0 then
				goto .ok
			end
			if result <s 0 then
				goto .bad
			end
			device := result
			inode := second
			addr_stack @cursor, frame.names
			t0 = mem64[state + defs.State.src_path]
			mem64[cursor] = t0
			t0 = mem64[state + defs.State.out_path]
			mem64[cursor + 8] = t0
			t0 = mem64[state + defs.State.dep_path]
			mem64[cursor + 16] = t0
			remaining = 3
			while remaining ~= 0 do
				a0 = mem64[cursor]
				if a0 ~= 0 then
					invoke _file_identity
					if result <s 0 then
						goto .bad
					end
					if result == device then
						if second == inode then
							goto .bad
						end
					end
				end
				cursor += 8
				remaining -= 1
			end
			cursor = mem64[state + defs.State.mod_cache]
			remaining = mem64[state + defs.State.mod_cache_cnt]
			while remaining ~= 0 do
				a0 = mem64[cursor + defs.ModCacheEntry.path_ptr]
				invoke _file_identity
				if result <s 0 then
					goto .bad
				end
				if result == device then
					if second == inode then
						goto .bad
					end
				end
				cursor += defs.ModCacheEntry.SIZE
				remaining -= 1
			end
		.ok:
			result = 1
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end

// (device, inode) or negative errno.
_file_identity:
	do
		frame locals(info: u8[256], saved_number: u64), align 16
			if_abi darwin_a64
				str x16, [sp, frame.saved_number]
				mov x1, sp
				mov x16, dsys.SYS_STAT64
				svc 0x80
				b.cc .ok
				neg x0, x0
				b .done
			.ok:
				ldr w0, [sp]
				ldr x1, [sp, 8]
			elseif_arch aarch64
				str x8, [sp, frame.saved_number]
				mov x1, x0
				mov x0, lsys.AT_FDCWD
				mov x2, 0
				mov x3, 0x100
				mov x4, sp
				mov x8, lsys.SYS_STATX
				svc 0
				cbnz x0, .done
				ldr x0, [sp, 136]
				ldr x1, [sp, 32]
			elseif_arch x86
				mov rsi, rdi
				mov rdi, lsys.AT_FDCWD
				xor edx, edx
				mov r10d, 0x100
				mov r8, rsp
				mov eax, lsys.SYS_STATX
				syscall
				test rax, rax
				jnz .done
				mov rax, [rsp + 136]
				mov rdx, [rsp + 32]
			end
		.done:
			if_abi darwin_a64
				ldr x16, [sp, frame.saved_number]
			elseif_arch aarch64
				ldr x8, [sp, frame.saved_number]
			elseif_arch x86
			end
		end
		ret
	end

// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=1 on success, 0 on failure
write_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let fd @ abi.s0, buf @ abi.s1, len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            buf = a1
            len = a2
            if_abi darwin_a64
                mov x1, x0
                mov x0, dsys.AT_FDCWD
                mov x2, dsys.O_WRCREAT
                mov x3, 0x1a4
                mov x16, dsys.SYS_OPENAT
                svc 0x80
                b.cc .hwf_o_ok
                neg x0, x0
            .hwf_o_ok:
            elseif_arch aarch64
                mov x1, x0
                mov x0, lsys.AT_FDCWD
                mov x2, lsys.O_WRCREAT
                mov x3, 0x1a4
                mov x8, lsys.SYS_OPENAT
                svc 0
            elseif_arch x86
                mov rsi, rdi
                mov rdi, lsys.AT_FDCWD
                mov edx, lsys.O_WRCREAT
                mov r10d, 0x1a4
                mov eax, lsys.SYS_OPENAT
                syscall
            end
			if res <s 0 then
				res = 0
			else
				fd = res
				a0 = fd
				a1 = buf
				a2 = len
				invoke write_fd
				buf = res
				if_abi darwin_a64
					mov x0, @fd
					mov x16, dsys.SYS_CLOSE
					svc 0x80
					b.cc .hwf_c_ok
					neg x0, x0
				.hwf_c_ok:
				elseif_arch aarch64
					mov x0, @fd
					mov x8, lsys.SYS_CLOSE
					svc 0
				elseif_arch x86
					mov rdi, @fd
					mov eax, lsys.SYS_CLOSE
					syscall
				end
				if res <s 0 then
					res = 0
				else
					res = buf
				end
			end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// file_exists(arg0=path) -> ret0=1 if exists, 0 otherwise
file_exists:
    do
        let res @ abi.ret0
        frame locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
                mov x1, x0
                mov x0, dsys.AT_FDCWD
                mov x2, 0
                mov x3, 0
                mov x16, dsys.SYS_FACCESSAT
                svc 0x80
                b.cc .hfe_ok
                neg x0, x0
            .hfe_ok:
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
                mov x1, x0
                mov x0, lsys.AT_FDCWD
                mov x2, 0
                mov x3, 0
                mov x8, lsys.SYS_FACCESSAT
                svc 0
            elseif_arch x86
                mov rsi, rdi
                mov rdi, lsys.AT_FDCWD
                xor edx, edx
                xor r10d, r10d
                mov eax, lsys.SYS_FACCESSAT
                syscall
            end
            if res == 0 then
                res = 1
            else
                res = 0
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// readlink_exe(arg0=buf, arg1=cap) -> ret0=len (NUL-terminated, 0 on error)
readlink_exe:
	if_abi darwin_a64
		stp x19, x20, [sp, -32]!
		str x16, [sp, 16]
		sub sp, sp, dsys.PROC_PIDPATHINFO_MAXSIZE
		mov x19, x0
		mov x20, x1
		cmp x20, 1
		b.ls .hrle_dar_fail
		mov x16, dsys.SYS_GETPID
		svc 0x80
		mov x1, x0
		mov x0, dsys.PROC_INFO_CALL_PIDINFO
		mov x2, dsys.PROC_PIDPATHINFO
		mov x3, 0
		mov x4, sp
		mov x5, dsys.PROC_PIDPATHINFO_MAXSIZE
		mov x16, dsys.SYS_PROC_INFO
		svc 0x80
		b.cs .hrle_dar_fail
		mov x9, sp
		// Clamp scan limit to min(cap, PROC_PIDPATHINFO_MAXSIZE) so [sp + 4096] is never read
		mov x10, dsys.PROC_PIDPATHINFO_MAXSIZE
		cmp x20, x10
		b.hs .hrle_dar_lim_ok
		mov x10, x20
	.hrle_dar_lim_ok:
		mov x0, 0
	.hrle_dar_cp:
		cmp x0, x10
		b.hs .hrle_dar_fail
		ldrb w1, [x9, x0]
		cbz w1, .hrle_dar_nul
		strb w1, [x19, x0]
		add x0, x0, 1
		b .hrle_dar_cp
	.hrle_dar_nul:
		strb wzr, [x19, x0]
		b .hrle_dar_done
	.hrle_dar_fail:
		mov x0, 0
	.hrle_dar_done:
		add sp, sp, dsys.PROC_PIDPATHINFO_MAXSIZE
		ldr x16, [sp, 16]
		ldp x19, x20, [sp], 32
		ret
	else
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3, res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let buf @ abi.s0, cap @ abi.s1
			frame save abi.s0, abi.s1, locals(saved_x8: u64), align 16
				if_arch aarch64
					str x8, [sp, frame.saved_x8]
				elseif_arch x86
				end
				buf := a0
				cap := a1
				if cap <=u 1 then
					res = 0
					goto .done
				end
				a3 := cap
				a3 -= 1
				addr.near @a1, .s_proc_self_exe
				if_arch aarch64
					mov x2, @buf
					mov x0, lsys.AT_FDCWD
					mov x8, lsys.SYS_READLINKAT
					svc 0
				elseif_arch x86
					mov rdx, @buf
					mov r10, @a3
					mov rdi, lsys.AT_FDCWD
					mov eax, lsys.SYS_READLINKAT
					syscall
				end
				t0 := cap
				t0 -= 1
				if res <=s 0 then
					res = 0
				elseif res >=u t0 then
					res = 0
				else
					t0 = 0
					mem8[buf + res] = t0
				end
			.done:
				if_arch aarch64
					ldr x8, [sp, frame.saved_x8]
				elseif_arch x86
				end
			end
			ret
		end
	.s_proc_self_exe: byte "/proc/self/exe", 0
	align 4
	end

import "std/os/fs.asm" as osfs

contract parent_depth
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
parent_depth:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, path @ abi.t0, value @ abi.t1
		frame save abi.lr, locals(directory: u8[4096]), align 16
			addr_stack @a0, frame.directory
			a1 = 4096
			invoke osfs.getcwd
			if result <=s 0 then
				result = 0
				goto .done
			end
			addr_stack @path, frame.directory
			result = 0
			repeat
				value = mem8[path]
				if value == '/' then
					value = mem8[path + 1]
					if value ~= 0 then
						result += 1
					end
				end
				path += 1
			until value == 0
		.done:
		end
		ret
	end

// ---- Directory & Process Helpers (for `hydro test`) ----

align 4
_open_dir:
	do
		let path @ abi.arg0, res @ abi.ret0
		if_abi darwin_a64
			mov x1, @path
			mov x0, dsys.AT_FDCWD
			movi x2, dsys.O_RDONLY | dsys.O_DIRECTORY | dsys.O_NOFOLLOW
			mov x3, 0
			mov x16, dsys.SYS_OPENAT
			svc 0x80
			b.cc .hod_ok
			mov x0, -1
		.hod_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			movi x2, lsys.O_RDONLY | lsys.O_DIRECTORY | lsys.O_NOFOLLOW
			mov x3, 0
			mov x8, lsys.SYS_OPENAT
			svc 0
			cmp x0, 0
			b.ge .hod_ok
			mov x0, -1
		.hod_ok:
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			mov edx, lsys.O_RDONLY | lsys.O_DIRECTORY | lsys.O_NOFOLLOW
			xor r10d, r10d
			mov eax, lsys.SYS_OPENAT
			syscall
			test rax, rax
			jns .hod_ok
			mov rax, -1
		.hod_ok:
		end
		ret
	end

align 4
_close_fd:
	do
		let fd @ abi.arg0
		if_abi darwin_a64
			mov x16, dsys.SYS_CLOSE
			svc 0x80
		elseif_arch aarch64
			mov x8, lsys.SYS_CLOSE
			svc 0
		elseif_arch x86
			mov eax, lsys.SYS_CLOSE
			syscall
		end
		ret
	end

align 4
// is_dir(arg0=path) -> ret0=1 if directory else 0
is_dir:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke _open_dir
			if r0 >=s 0 then
				a0 := r0
				invoke _close_fd
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 4
// list_dir(arg0=dir_path) -> ret0=DirEntry* (16B: name_cstr, is_dir; 0 on error), ret1=count
// Skips hidden entries starting with '.' (including "." and ".."). Dynamic doubling array, zero fixed cap.
list_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_dir @ abi.s0, s_fd @ abi.s1, s_arr @ abi.s2, s_cnt @ abi.s3, s_cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(basep: u64, off: u64, nread: u64, reclen: u64, dtype: u64, namep: u64, nlen: u64, isdir: u64, dlen: u64, dbuf: u8[4096], _pad: u8[4024]), align 16
			s_dir := a0
			invoke strlen
			mem64[stack + frame.dlen] = r0
			a0 := s_dir
			invoke _open_dir
			if r0 <s 0 then
				r0 = 0
				r1 = 0
				goto .ld_ret
			end
			s_fd := r0
			s_cnt = 0
			s_cap = 32
			a0 = 32 * 16
			invoke alloc
			s_arr := r0
			t0 = 0
			mem64[stack + frame.basep] = t0

		.ld_read_lp:
			addr_stack @a1, frame.dbuf
			movi @a2, 4096
			addr_stack @a3, frame.basep
			if_abi darwin_a64
				mov x0, @s_fd
				mov x16, dsys.SYS_GETDIRENTRIES64
				svc 0x80
				b.cc .ld_rd_ok
				neg x0, x0
			.ld_rd_ok:
			elseif_arch aarch64
				mov x0, @s_fd
				mov x8, lsys.SYS_GETDENTS64
				svc 0
			elseif_arch x86
				mov rdi, @s_fd
				mov eax, lsys.SYS_GETDENTS64
				syscall
			end
			if r0 <=s 0 then
				goto .ld_done
			end
			mem64[stack + frame.nread] = r0
			t0 = 0
			mem64[stack + frame.off] = t0

		.ld_ent_lp:
			t0 = mem64[stack + frame.off]
			t1 = mem64[stack + frame.nread]
			if t0 >=u t1 then
				goto .ld_read_lp
			end
			addr_stack @a0, frame.dbuf
			a0 += t0
			t1 = mem16[a0 + 16]
			if t1 == 0 then
				goto .ld_done
			end
			mem64[stack + frame.reclen] = t1
			t1 = mem8[a0 + DIRENT_DTYPE_OFF]
			mem64[stack + frame.dtype] = t1
			a0 += DIRENT_NAME_OFF
			mem64[stack + frame.namep] = a0

			// Skip hidden entries (leading '.')
			t0 = mem8[a0]
			if t0:32 == '.' then
				goto .ld_next
			end

			invoke strlen
			mem64[stack + frame.nlen] = r0

			// Determine is_dir (DT_DIR == 4; DT_UNKNOWN == 0 -> probe is_dir)
			t0 = mem64[stack + frame.dtype]
			if t0 == 4 then
				t1 = 1
				mem64[stack + frame.isdir] = t1
			elseif t0 == 0 then
				a0 = mem64[stack + frame.dlen]
				t0 = mem64[stack + frame.nlen]
				a0 += t0
				a0 += 2
				invoke alloc
				a1 := r0
				t0 = 0
				t1 = mem64[stack + frame.dlen]
				while t0 <u t1 do
					a2 = mem8[s_dir + t0]
					mem8[a1 + t0] = a2
					t0 += 1
				end
				a2 = '/'
				mem8[a1 + t0] = a2
				t0 += 1
				a3 = mem64[stack + frame.namep]
				a2 = 0
				t1 = mem64[stack + frame.nlen]
				while a2 <u t1 do
					r0 = mem8[a3 + a2]
					mem8[a1 + t0] = r0
					t0 += 1
					a2 += 1
				end
				a2 = 0
				mem8[a1 + t0] = a2
				a0 := a1
				invoke is_dir
				mem64[stack + frame.isdir] = r0
			else
				t1 = 0
				mem64[stack + frame.isdir] = t1
			end

			// Grow array if full
			if s_cnt >=u s_cap then
				s_cap <<= 1
				a0 := s_cap
				a0 <<= 4
				invoke alloc
				t0 = 0
				t1 := s_cnt
				t1 <<= 4
				while t0 <u t1 do
					a2 = mem64[s_arr + t0]
					mem64[r0 + t0] = a2
					t0 += 8
				end
				s_arr := r0
			end

			// Copy name into arena
			a0 = mem64[stack + frame.nlen]
			a0 += 1
			invoke alloc
			a1 = mem64[stack + frame.namep]
			t0 = 0
			t1 = mem64[stack + frame.nlen]
			while t0 <u t1 do
				a2 = mem8[a1 + t0]
				mem8[r0 + t0] = a2
				t0 += 1
			end
			a2 = 0
			mem8[r0 + t0] = a2

			t0 := s_cnt
			t0 <<= 4
			mem64[s_arr + t0] = r0
			t0 += 8
			t1 = mem64[stack + frame.isdir]
			mem64[s_arr + t0] = t1
			s_cnt += 1

		.ld_next:
			t0 = mem64[stack + frame.off]
			t1 = mem64[stack + frame.reclen]
			t0 += t1
			mem64[stack + frame.off] = t0
			goto .ld_ent_lp

		.ld_done:
			a0 := s_fd
			invoke _close_fd
			r0 := s_arr
			r1 := s_cnt
		.ld_ret:
		end
		ret
	end

align 4
// getpid() -> ret0=pid
getpid:
	do
		if_abi darwin_a64
			mov x16, dsys.SYS_GETPID
			svc 0x80
		elseif_arch aarch64
			mov x8, lsys.SYS_GETPID
			svc 0
		elseif_arch x86
			mov eax, lsys.SYS_GETPID
			syscall
		end
		ret
	end

align 4
// chmod_exec(arg0=path) -> ret0=0 on success, -errno on error (0755)
chmod_exec:
	do
		let path @ abi.arg0
		if_abi darwin_a64
			mov x1, 0x1ed
			mov x16, SYS_CHMOD_NUM
			svc 0x80
			b.cc .hcm_ok
			neg x0, x0
		.hcm_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			mov x2, 0x1ed
			mov x3, 0
			mov x8, SYS_FCHMODAT_NUM
			svc 0
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			mov edx, 0x1ed
			xor r10d, r10d
			mov eax, SYS_FCHMODAT_NUM
			syscall
		end
		ret
	end

align 4
// unlink_file(arg0=path) -> ret0=0 on success, -errno on error
unlink_file:
	do
		let path @ abi.arg0
		if_abi darwin_a64
			mov x16, dsys.SYS_UNLINK
			svc 0x80
			b.cc .hul_ok
			neg x0, x0
		.hul_ok:
		elseif_arch aarch64
			mov x1, @path
			mov x0, lsys.AT_FDCWD
			mov x2, 0
			mov x8, lsys.SYS_UNLINKAT
			svc 0
		elseif_arch x86
			mov rsi, @path
			mov rdi, lsys.AT_FDCWD
			xor edx, edx
			mov eax, lsys.SYS_UNLINKAT
			syscall
		end
		ret
	end

align 4
// spawn_wait(arg0=exe_path, arg1=argv_ptr) -> ret0=child_exit_code (or -1 on error)
spawn_wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_exe @ abi.s0, s_argv @ abi.s1, s_pid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(wstat: i32, empty_env: u64), align 16
			s_exe := a0
			s_argv := a1
			t0 = 0
			mem64[stack + frame.empty_env] = t0
			mem32[stack + frame.wstat] = t0:32

			if_abi darwin_a64
				mov x16, dsys.SYS_FORK
				svc 0x80
				b.cc .hsw_fork_ok
				mov x0, -1
				b .hsw_fork_done
			.hsw_fork_ok:
				cbz x1, .hsw_fork_done
				mov x0, 0
			.hsw_fork_done:
			elseif_arch aarch64
				mov x0, lsys.SIGCHLD
				mov x1, 0
				mov x2, 0
				mov x3, 0
				mov x4, 0
				mov x8, lsys.SYS_CLONE
				svc 0
			elseif_arch x86
				mov edi, lsys.SIGCHLD
				xor esi, esi
				xor edx, edx
				xor r10d, r10d
				xor r8d, r8d
				mov eax, lsys.SYS_CLONE
				syscall
			end

			if r0 <s 0 then
				r0 = -1
				goto .hsw_ret
			end
			if r0 == 0 then
				// A graph worker inherits the resolved graph copy-on-write, without exec.
				if s_exe == 0 then
					r0 = -2
					goto .hsw_ret
				end
				a0 := s_exe
				a1 := s_argv
				addr_stack @a2, frame.empty_env
				if_abi darwin_a64
					mov x16, dsys.SYS_EXECVE
					svc 0x80
				elseif_arch aarch64
					mov x8, lsys.SYS_EXECVE
					svc 0
				elseif_arch x86
					mov eax, lsys.SYS_EXECVE
					syscall
				end
				a0 = 127
				invoke exit
			end

			s_pid := r0
		.hsw_wait:
			a0 := s_pid
			addr_stack @a1, frame.wstat
			if_abi darwin_a64
				mov x2, 0
				mov x3, 0
				mov x16, dsys.SYS_WAIT4
				svc 0x80
				b.cc .hsw_w_ok
				neg x0, x0
			.hsw_w_ok:
			elseif_arch aarch64
				mov x2, 0
				mov x3, 0
				mov x8, lsys.SYS_WAIT4
				svc 0
			elseif_arch x86
				xor edx, edx
				xor r10d, r10d
				mov eax, lsys.SYS_WAIT4
				syscall
			end
			if r0 <s 0 then
				t0 = -4
				if r0 == t0 then
					goto .hsw_wait
				end
				r0 = -1
				goto .hsw_ret
			end
			t0:32 = mem32[stack + frame.wstat]
			t1:32 = t0:32
			t1:32 &= 0x7f
			if t1:32 == 0 then
				r0:32 = t0:32
				r0:32 >>= 8
				r0:32 &= 0xff
			else
				r0:32 = t1:32
				r0:32 += 128
			end
		.hsw_ret:
		end
		ret
	end

align 4
// hash_blake3(arg0=data, arg1=len, arg2=out32) — AVX2 8-chunk parallel on sysv_x64 (>=8 KiB), scalar fallback
if_abi sysv_x64
contract _hash_blake3_avx2_saved
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 16
_hash_blake3_avx2_saved:
	sub rsp, 520
	vmovdqu yword [rsp + 0], ymm0
	vmovdqu yword [rsp + 32], ymm1
	vmovdqu yword [rsp + 64], ymm2
	vmovdqu yword [rsp + 96], ymm3
	vmovdqu yword [rsp + 128], ymm4
	vmovdqu yword [rsp + 160], ymm5
	vmovdqu yword [rsp + 192], ymm6
	vmovdqu yword [rsp + 224], ymm7
	vmovdqu yword [rsp + 256], ymm8
	vmovdqu yword [rsp + 288], ymm9
	vmovdqu yword [rsp + 320], ymm10
	vmovdqu yword [rsp + 352], ymm11
	vmovdqu yword [rsp + 384], ymm12
	vmovdqu yword [rsp + 416], ymm13
	vmovdqu yword [rsp + 448], ymm14
	vmovdqu yword [rsp + 480], ymm15
	call blake3.hash_avx2
	vmovdqu ymm0, yword [rsp + 0]
	vmovdqu ymm1, yword [rsp + 32]
	vmovdqu ymm2, yword [rsp + 64]
	vmovdqu ymm3, yword [rsp + 96]
	vmovdqu ymm4, yword [rsp + 128]
	vmovdqu ymm5, yword [rsp + 160]
	vmovdqu ymm6, yword [rsp + 192]
	vmovdqu ymm7, yword [rsp + 224]
	vmovdqu ymm8, yword [rsp + 256]
	vmovdqu ymm9, yword [rsp + 288]
	vmovdqu ymm10, yword [rsp + 320]
	vmovdqu ymm11, yword [rsp + 352]
	vmovdqu ymm12, yword [rsp + 384]
	vmovdqu ymm13, yword [rsp + 416]
	vmovdqu ymm14, yword [rsp + 448]
	vmovdqu ymm15, yword [rsp + 480]
	add rsp, 520
	ret

hash_blake3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_out @ abi.s2
		movi @t0, 8192
		if a1 >=u t0 then
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				s_ptr := a0
				s_len := a1
				s_out := a2
				invoke cpu.has_avx2
				if r0 ~= 0 then
					addr.near @t0, _hash_blake3_avx2_saved
				else
					addr.near @t0, blake3.hash
				end
				a0 := s_ptr
				a1 := s_len
				a2 := s_out
				a3 = 32
				invoke_ind @t0 // advise:contract _hash_blake3_avx2_saved
			end
			ret
		end
		a3 = 32
		tail_invoke blake3.hash
	end
else
hash_blake3:
	do
		let a3 @ abi.arg3
		a3 = 32
		tail_invoke blake3.hash
	end
end

// The standalone compiler has no host compilation spanning several workspaces.
contract iface_fill_in
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers flags
	stack_net 0
end
contract reset_interface_cache
	clobbers flags
	stack_net 0
end
align 4
iface_fill_in:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
reset_interface_cache:
	do
		ret
	end
