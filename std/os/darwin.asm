// std/os/darwin.asm — Layer 2: macOS ARM64 BSD Syscall Wrappers (normalized -errno convention)
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Emits 0 bytes on import. Every wrapper normalizes XNU's Carry-flag (C=1 -> positive errno)
// return convention into negative -errno (matching std/os/linux.asm), with 100% proven contracts.

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin_a64

	// ---- Machine-Checkable Contracts ----

	contract exit
		inputs    x0
		outputs   none
		clobbers  x0, x16
		stack_max 0
		noreturn
	end

	contract read
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract write
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract write_all
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x6, x16, flags
		stack_max 0
		stack_net 0
	end

	contract openat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract close
		inputs    x0
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract faccessat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract mmap
		inputs    x0, x1, x2, x3, x4, x5
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract munmap
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract mprotect
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	contract getpid
		inputs    none
		outputs   x0
		clobbers  x16
		stack_max 0
		stack_net 0
	end

	contract getcwd
		inputs    x0
		outputs   x0
		clobbers  x1..x3, x9, x10, x16, flags
		stack_max 0
		stack_net 0
	end

	contract exe_path
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x5, x9..x12, x16, flags
		stack_max 4096
		stack_net 0
	end

	// hydro: function clock_monotonic_ns(): u64
	contract clock_monotonic_ns
		inputs    none
		outputs   x0
		clobbers  x1, x2, x3, x4, flags
		stack_max 0
		stack_net 0
	end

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

	end
end
