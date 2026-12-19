// std/os/darwin.asm — Layer 2: macOS BSD Syscall Wrappers (normalized -errno convention)
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Emits 0 bytes on import. Every wrapper normalizes XNU's Carry-flag (C=1 -> positive errno)
// return convention into negative -errno (matching std/os/linux.asm), with 100% proven contracts.

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin

	// ---- Machine-Checkable Contracts ----

	contract exit
		inputs    abi.arg0
		outputs   none
		clobbers  abi.arg0, abi.ret0, abi.syscall_clobbers, flags
		stack_max 0
		noreturn
	end

	contract read
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract write
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract write_all
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	contract openat
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract faccessat
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract mmap
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract munmap
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract mprotect
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract getpid
		inputs    none
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract getcwd
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	contract exe_path
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 4160
		stack_net 0
	end

	// hydro: function clock_monotonic_ns(): u64
	contract clock_monotonic_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function isatty(fd: i64): i64
	contract isatty
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.ret1, abi.syscall_clobbers, flags
		stack_max 88
		stack_net 0
	end

	if_arch aarch64
		region text, align=16

		// exit(x0=code) [noreturn]
		exit:
			mov x16, dar.SYS_EXIT
			svc 0x80

			// read(x0=fd, x1=buf, x2=len) -> x0=bytes_read or -errno
		read:
			mov x16, dar.SYS_READ
			svc 0x80
			b.cc .rd_ok
			neg x0, x0
		.rd_ok:
			ret

			// write(x0=fd, x1=buf, x2=len) -> x0=bytes_written or -errno
		write:
			mov x16, dar.SYS_WRITE
			svc 0x80
			b.cc .wr_ok
			neg x0, x0
		.wr_ok:
			ret

			// write_all(x0=fd, x1=buf, x2=len) -> x0=total_written or -errno (retries EINTR=4)
		write_all:
			mov x3, x0                      // fd
			mov x4, x1                      // cur_buf
			mov x5, x2                      // rem
			mov x6, 0                       // total
		.wa_lp:
			cbz x5, .wa_done
			mov x0, x3
			mov x1, x4
			mov x2, x5
			mov x16, dar.SYS_WRITE
			svc 0x80
			b.cc .wa_ok
			cmp x0, 4                       // EINTR
			b.eq .wa_lp
			neg x0, x0
			ret
		.wa_ok:
			cbz x0, .wa_done
			add x4, x4, x0
			sub x5, x5, x0
			add x6, x6, x0
			b .wa_lp
		.wa_done:
			mov x0, x6
			ret

			// openat(x0=dirfd, x1=path, x2=flags, x3=mode) -> x0=fd or -errno
		openat:
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cc .oa_ok
			neg x0, x0
		.oa_ok:
			ret

			// close(x0=fd) -> x0=0 or -errno
		close:
			mov x16, dar.SYS_CLOSE
			svc 0x80
			b.cc .cl_ok
			neg x0, x0
		.cl_ok:
			ret

			// faccessat(x0=dirfd, x1=path, x2=mode, x3=flags) -> x0=0 or -errno
		faccessat:
			mov x16, dar.SYS_FACCESSAT
			svc 0x80
			b.cc .fa_ok
			neg x0, x0
		.fa_ok:
			ret

			// mmap(x0=addr, x1=len, x2=prot, x3=flags, x4=fd, x5=off) -> x0=ptr or -errno
		mmap:
			mov x16, dar.SYS_MMAP
			svc 0x80
			b.cc .mm_ok
			neg x0, x0
		.mm_ok:
			ret

			// munmap(x0=addr, x1=len) -> x0=0 or -errno
		munmap:
			mov x16, dar.SYS_MUNMAP
			svc 0x80
			b.cc .mu_ok
			neg x0, x0
		.mu_ok:
			ret

			// mprotect(x0=addr, x1=len, x2=prot) -> x0=0 or -errno
		mprotect:
			mov x16, dar.SYS_MPROTECT
			svc 0x80
			b.cc .mp_ok
			neg x0, x0
		.mp_ok:
			ret

			// getpid() -> x0=pid
		getpid:
			mov x16, dar.SYS_GETPID
			svc 0x80
			ret

			// getcwd(x0=buf_1024B) -> x0=0 on success (NUL-terminated path in buf) or -errno
		getcwd:
			mov x9, x0
			mov x0, dar.AT_FDCWD
			adr x1, _dar_s_dot
			mov x2, dar.O_RDONLY
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cc .gc_open_ok
			neg x0, x0
			ret
		.gc_open_ok:
			mov x10, x0                     // fd
			mov x1, dar.F_GETPATH
			mov x2, x9
			mov x16, dar.SYS_FCNTL
			svc 0x80
			b.cc .gc_fc_ok
			neg x3, x0
			b .gc_cl
		.gc_fc_ok:
			mov x3, 0
		.gc_cl:
			mov x0, x10
			mov x16, dar.SYS_CLOSE
			svc 0x80
			mov x0, x3
			ret
		_dar_s_dot: byte ".", 0

		align 4
		// exe_path(x0=buf, x1=buf_cap) -> x0=0 on success (NUL-terminated path in buf) or -errno
		// Always bounces through a 4096-byte (PROC_PIDPATHINFO_MAXSIZE) stack buffer because XNU
		// rejects bufsize < PROC_PIDPATHINFO_SIZE (1024) with ENOMEM and > 4096 with EOVERFLOW.
		// Rejects buf_cap <= 1 (-EINVAL) and truncated/unterminated paths (-ERANGE).
		exe_path:
			cmp x1, 1
			b.hi .ep_have_cap
			mov x0, -dar.EINVAL
			ret
		.ep_have_cap:
			sub sp, sp, dar.PROC_PIDPATHINFO_MAXSIZE
			mov x9, x0                      // out_buf
			mov x10, x1                     // out_cap
			mov x11, sp                     // bounce buffer (4096B)
			mov x16, dar.SYS_GETPID
			svc 0x80
			mov x1, x0                      // pid
			mov x0, dar.PROC_INFO_CALL_PIDINFO
			mov x2, dar.PROC_PIDPATHINFO
			mov x3, 0
			mov x4, x11
			mov x5, dar.PROC_PIDPATHINFO_MAXSIZE
			mov x16, dar.SYS_PROC_INFO
			svc 0x80
			b.cc .ep_copy
			neg x0, x0
			add sp, sp, dar.PROC_PIDPATHINFO_MAXSIZE
			ret
		.ep_copy:
			// Clamp scan limit to min(out_cap, PROC_PIDPATHINFO_MAXSIZE) so [sp + 4096] is never read
			mov x12, dar.PROC_PIDPATHINFO_MAXSIZE
			cmp x10, x12
			b.ls .ep_lim_ok
			mov x10, x12
		.ep_lim_ok:
			mov x12, 0                      // idx
		.ep_lp:
			cmp x12, x10
			b.hs .ep_range
			ldrb w1, [x11, x12]
			cbz w1, .ep_nul
			strb w1, [x9, x12]
			add x12, x12, 1
			b .ep_lp
		.ep_nul:
			cbz x12, .ep_range
			strb wzr, [x9, x12]
			add sp, sp, dar.PROC_PIDPATHINFO_MAXSIZE
			mov x0, 0
			ret
		.ep_range:
			strb wzr, [x9]
			add sp, sp, dar.PROC_PIDPATHINFO_MAXSIZE
			mov x0, -dar.ERANGE
			ret

			align 4
			// clock_monotonic_ns() -> x0=monotonic nanoseconds (zero-syscall EL0 cntvct_el0/cntfrq_el0)
			// Overflow-safe: sec = cnt / frq; rem = cnt % frq; ns = sec * 1_000_000_000 + (rem * 1_000_000_000) / frq.
		clock_monotonic_ns:
			isb
			mrs x0, cntvct_el0
			mrs x1, cntfrq_el0
			cbz x1, .cmn_zero
			udiv x2, x0, x1
			msub x3, x2, x1, x0
			movi x4, 1000000000
			mul x2, x2, x4
			mul x3, x3, x4
			udiv x3, x3, x1
			add x0, x2, x3
			ret
		.cmn_zero:
			mov x0, 0
			ret

			align 4
			// isatty(x0=fd) -> x0=1 if terminal, 0 otherwise (TIOCGETA=0x40487413)
		isatty:
			frame locals(tio: u8[80]), align 16
				movz x1, 0x7413
				movk x1, 0x4048, lsl 16
				add x2, sp, frame.tio
				mov x16, dar.SYS_IOCTL
				svc 0x80
				cset x0, cc
			end
			ret

		end
	elseif_arch x86_64
		region text, align=16

		// exit(rdi=code) [noreturn]
		align 16
		exit:
			mov eax, 0x2000000 | dar.SYS_EXIT
			syscall

			// read(rdi=fd, rsi=buf, rdx=len) -> rax=bytes_read or -errno
			align 16
		read:
			mov eax, 0x2000000 | dar.SYS_READ
			syscall
			jnc .rd_ok
			neg rax
		.rd_ok:
			ret

			// write(rdi=fd, rsi=buf, rdx=len) -> rax=bytes_written or -errno
			align 16
		write:
			mov eax, 0x2000000 | dar.SYS_WRITE
			syscall
			jnc .wr_ok
			neg rax
		.wr_ok:
			ret

			// write_all(rdi=fd, rsi=buf, rdx=len) -> rax=total_written or -errno (retries EINTR=4)
			align 16
		write_all:
			frame save rbx, align 16
				mov r8, rdi                     // fd
				mov r9, rsi                     // cur_buf
				mov r10, rdx                    // rem
				xor ebx, ebx                    // total
			.wa_lp:
				test r10, r10
				jz .wa_done
				mov rdi, r8
				mov rsi, r9
				mov rdx, r10
				mov eax, 0x2000000 | dar.SYS_WRITE
				syscall
				jnc .wa_ok
				cmp rax, dar.EINTR
				je .wa_lp
				neg rax
				jmp .wa_ret
			.wa_ok:
				test rax, rax
				jz .wa_done
				add r9, rax
				sub r10, rax
				add rbx, rax
				jmp .wa_lp
			.wa_done:
				mov rax, rbx
			.wa_ret:
			end
			ret

			// openat(rdi=dirfd, rsi=path, rdx=flags, rcx=mode) -> rax=fd or -errno
			align 16
		openat:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jnc .oa_ok
			neg rax
		.oa_ok:
			ret

			// close(rdi=fd) -> rax=0 or -errno
			align 16
		close:
			mov eax, 0x2000000 | dar.SYS_CLOSE
			syscall
			jnc .cl_ok
			neg rax
		.cl_ok:
			ret

			// faccessat(rdi=dirfd, rsi=path, rdx=mode, rcx=flags) -> rax=0 or -errno
			align 16
		faccessat:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_FACCESSAT
			syscall
			jnc .fa_ok
			neg rax
		.fa_ok:
			ret

			// mmap(rdi=addr, rsi=len, rdx=prot, rcx=flags, r8=fd, r9=off) -> rax=ptr or -errno
			align 16
		mmap:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_MMAP
			syscall
			jnc .mm_ok
			neg rax
		.mm_ok:
			ret

			// munmap(rdi=addr, rsi=len) -> rax=0 or -errno
			align 16
		munmap:
			mov eax, 0x2000000 | dar.SYS_MUNMAP
			syscall
			jnc .mu_ok
			neg rax
		.mu_ok:
			ret

			// mprotect(rdi=addr, rsi=len, rdx=prot) -> rax=0 or -errno
			align 16
		mprotect:
			mov eax, 0x2000000 | dar.SYS_MPROTECT
			syscall
			jnc .mp_ok
			neg rax
		.mp_ok:
			ret

			// getpid() -> rax=pid
			align 16
		getpid:
			mov eax, 0x2000000 | dar.SYS_GETPID
			syscall
			ret

			// getcwd(rdi=buf_1024B) -> rax=0 on success (NUL-terminated path in buf) or -errno
			align 16
		getcwd:
			mov r8, rdi
			mov rdi, dar.AT_FDCWD
			lea rsi, [rel _dar_s_dot]
			xor edx, edx                    // dar.O_RDONLY (0)
			xor r10d, r10d
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jnc .gc_open_ok
			neg rax
			ret
		.gc_open_ok:
			mov r9, rax                     // fd
			mov rdi, r9
			mov esi, dar.F_GETPATH
			mov rdx, r8
			mov eax, 0x2000000 | dar.SYS_FCNTL
			syscall
			jnc .gc_fc_ok
			neg rax
			mov r8, rax
			jmp .gc_cl
		.gc_fc_ok:
			xor r8d, r8d
		.gc_cl:
			mov rdi, r9
			mov eax, 0x2000000 | dar.SYS_CLOSE
			syscall
			mov rax, r8
			ret
		_dar_s_dot: byte ".", 0

		align 16
		// exe_path(rdi=buf, rsi=buf_cap) -> rax=0 on success (NUL-terminated path in buf) or -errno
		exe_path:
			cmp rsi, 1
			ja .ep_have_cap
			mov rax, -dar.EINVAL
			ret
		.ep_have_cap:
			frame save rbx, r12, locals(bounce: u8[dar.PROC_PIDPATHINFO_MAXSIZE]), align 16
				mov rbx, rdi                    // out_buf
				mov r12, rsi                    // out_cap
				mov eax, 0x2000000 | dar.SYS_GETPID
				syscall
				mov rsi, rax                    // pid
				mov edi, dar.PROC_INFO_CALL_PIDINFO
				mov edx, dar.PROC_PIDPATHINFO
				xor r10d, r10d
				lea r8, [rsp + frame.bounce]
				mov r9d, dar.PROC_PIDPATHINFO_MAXSIZE
				mov eax, 0x2000000 | dar.SYS_PROC_INFO
				syscall
				jnc .ep_copy
				neg rax
				jmp .ep_done
			.ep_copy:
				mov eax, dar.PROC_PIDPATHINFO_MAXSIZE
				cmp r12, rax
				cmova r12, rax
				lea rdx, [rsp + frame.bounce]
				xor ecx, ecx
			.ep_lp:
				cmp rcx, r12
				jae .ep_range
				mov al, [rdx + rcx]
				test al, al
				jz .ep_nul
				mov [rbx + rcx], al
				inc rcx
				jmp .ep_lp
			.ep_nul:
				test rcx, rcx
				jz .ep_range
				mov byte [rbx + rcx], 0
				xor eax, eax
				jmp .ep_done
			.ep_range:
				mov byte [rbx], 0
				mov rax, -dar.ERANGE
			.ep_done:
			end
			ret

			align 16
			// clock_monotonic_ns() -> rax=monotonic nanoseconds (zero-syscall Apple XNU commpage time)
			// _COMM_PAGE_TIME_DATA_START = 0x00007fffffe00050:
			//   +0x00 _NT_TSC_BASE (u64), +0x08 _NT_SCALE (u32), +0x0c _NT_SHIFT (u32),
			//   +0x10 _NT_NS_BASE (u64), +0x18 _NT_GENERATION (u32).
		clock_monotonic_ns:
			mov r8, 0x00007fffffe00050
		.cmn_retry:
			mov esi, [r8 + 0x18]            // gen = _NT_GENERATION
			test esi, esi
			jz .cmn_retry
			lfence
			rdtsc
			shl rdx, 32
			or rax, rdx                     // tsc
			sub rax, [r8 + 0x00]            // delta = tsc - _NT_TSC_BASE
			mov ecx, [r8 + 0x0c]            // _NT_SHIFT
			and ecx, 0x1f
			shl rax, cl                     // delta <<= (_NT_SHIFT & 0x1f)
			mov edx, [r8 + 0x08]            // _NT_SCALE (zero-extended u32)
			mul rdx                         // rdx:rax = delta * _NT_SCALE
			shrd rax, rdx, 32               // (lo >> 32) | (hi << 32)
			add rax, [r8 + 0x10]            // + _NT_NS_BASE
			cmp [r8 + 0x18], esi
			jne .cmn_retry
			ret

			align 16
			// isatty(rdi=fd) -> rax=1 if terminal, 0 otherwise (TIOCGETA=0x40487413)
		isatty:
			frame locals(tio: u8[80]), align 16
				mov esi, 0x40487413
				lea rdx, [rsp + frame.tio]
				mov eax, 0x2000000 | dar.SYS_IOCTL
				syscall
				setnc al
				movzx eax, al
			end
			ret

		end
	else
		assert 0
	end
end
