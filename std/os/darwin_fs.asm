// std/os/darwin_fs.asm — Layer 2: macOS ARM64 File & Directory I/O (raw XNU syscalls)
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified & pin-safe.
//
// Mirrors std/os/linux_fs.asm surface with normalized `-errno` returns:
//   pread64 / pwrite64 / lseek / ftruncate / fsync / fdatasync / flock /
//   stat64 / fstat64 / file_size / mkdir / rmdir / unlink / rename /
//   openat / mkdirat / unlinkat / renameat / readlinkat / symlinkat / mkfifo /
//   chdir / getcwd / file_exists (alias exists) / read_file_buf / write_file_all /
//   mmap_file_ro / getdirentries64 / dir_walk_init / dir_walk_next / dir_walk_close

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

// ---- Pull-based Bounded Iterative DirWalker Structs (identical layout to linux_fs.asm) ----
struct DirWalkFrame, layout=c
	dirfd:    i32                   // +0
	path_len: u32                   // +4
end
assert DirWalkFrame.SIZE == 8
assert DirWalkFrame.dirfd == 0
assert DirWalkFrame.path_len == 4

struct DirWalkEntry, layout=c
	path_ptr: u64                   // +0  (NUL-terminated path in walker.path_buf)
	path_len: u32                   // +8  (bytes excluding NUL)
	d_type:   u8                    // +12 (DT_*)
	depth:    u8                    // +13 (0 = immediate child of root)
	_pad:     u16                   // +14
	d_ino:    u64                   // +16
end
assert DirWalkEntry.SIZE == 24
assert DirWalkEntry.path_ptr == 0
assert DirWalkEntry.path_len == 8
assert DirWalkEntry.d_type == 12
assert DirWalkEntry.depth == 13
assert DirWalkEntry.d_ino == 16

struct DirWalker, layout=c
	frames_ptr: u64                 // +0
	dent_buf:   u64                 // +8
	path_buf:   u64                 // +16
	dent_cap:   u32                 // +24
	dent_len:   u32                 // +28
	dent_pos:   u32                 // +32
	path_cap:   u32                 // +36
	depth:      u32                 // +40 (0 = done/closed, >= 1 = active frames)
	max_depth:  u32                 // +44 (max frames >= 1)
end
assert DirWalker.SIZE == 48
assert DirWalker.frames_ptr == 0
assert DirWalker.dent_buf == 8
assert DirWalker.path_buf == 16
assert DirWalker.dent_cap == 24
assert DirWalker.dent_len == 28
assert DirWalker.dent_pos == 32
assert DirWalker.path_cap == 36
assert DirWalker.depth == 40
assert DirWalker.max_depth == 44

struct _DarwinWalkFrame, layout=c
	dirfd:      i32                 // +0
	path_len:   u32                 // +4
	basep:      i64                 // +8  (XNU getdirentries64 block seek cookie)
	resume_off: u32                 // +16 (byte offset within block to resume after child pop)
	_pad:       u32                 // +20
end
assert _DarwinWalkFrame.SIZE == 24
assert _DarwinWalkFrame.basep == 8
assert _DarwinWalkFrame.resume_off == 16

if_abi darwin_a64

	alias exists = file_exists

	// hydro: function pread64(fd: i32, dst: *u8, len: usize, off: i64): isize
	contract pread64
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pwrite64(fd: i32, src: *const u8, len: usize, off: i64): isize
	contract pwrite64
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function lseek(fd: i32, off: i64, whence: i32): i64
	contract lseek
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function ftruncate(fd: i32, length: i64): i32
	contract ftruncate
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fsync(fd: i32): i32
	contract fsync
		inputs    x0
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fdatasync(fd: i32): i32
	contract fdatasync
		inputs    x0
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function flock(fd: i32, op: i32): i32
	contract flock
		inputs    x0, x1
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function stat64(path: *const u8, buf: *u8): i32
	contract stat64
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fstat64(fd: i32, buf: *u8): i32
	contract fstat64
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function file_size(path: *const u8): i64
	contract file_size
		inputs    x0
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function mkdir(path: *const u8, mode: u32): i32
	contract mkdir
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function rmdir(path: *const u8): i32
	contract rmdir
		inputs    x0
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function unlink(path: *const u8): i32
	contract unlink
		inputs    x0
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function rename(old_path: *const u8, new_path: *const u8): i32
	contract rename
		inputs    x0, x1
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function openat(dirfd: i32, path: *const u8, flags: i32, mode: u32): i32
	contract openat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mkdirat(dirfd: i32, path: *const u8, mode: u32): i32
	contract mkdirat
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function unlinkat(dirfd: i32, path: *const u8, flags: i32): i32
	contract unlinkat
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function renameat(olddirfd: i32, oldpath: *const u8, newdirfd: i32, newpath: *const u8): i32
	contract renameat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function readlinkat(dirfd: i32, path: *const u8, buf: *u8, bufsiz: usize): isize
	contract readlinkat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function symlinkat(target: *const u8, newdirfd: i32, linkpath: *const u8): i32
	contract symlinkat
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mkfifo(path: *const u8, mode: u32): i32
	contract mkfifo
		inputs    x0, x1
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function chdir(path: *const u8): i32
	contract chdir
		inputs    x0
		outputs   x0
		clobbers  x1, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getcwd(buf: *u8, size: usize): isize
	contract getcwd
		inputs    x0, x1
		outputs   x0
		clobbers  x1, x2, x3, x9, x10, x11, x12, x13, x16, flags
		stack_max 1040
		stack_net 0
	end

	// hydro: function file_exists(path: *const u8): u64
	contract file_exists
		inputs    x0
		outputs   x0
		clobbers  x1, x2, x3, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function read_file_buf(path: *const u8, dst: *u8, cap: usize): isize
	contract read_file_buf
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1, x2, x3, x9, x16, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function write_file_all(path: *const u8, src: *const u8, len: usize): isize
	contract write_file_all
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1, x2, x3, x9, x16, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function mmap_file_ro(path: *const u8, max_size: usize): (i64, u64)
	contract mmap_file_ro
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2, x3, x4, x5, x9, x10, x16, flags
		stack_max 208
		stack_net 0
	end

	// hydro: function getdirentries64(dir_fd: i32, buf: *u8, buf_size: usize, pos: *u64): isize
	contract getdirentries64
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function dir_walk_close(w: *DirWalker)
	contract dir_walk_close
		inputs    x0
		outputs   none
		clobbers  x0, x1, x9, x10, x11, x16, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function dir_walk_init(w: *DirWalker, root_path: *const u8, scratch: *u8, scratch_cap: usize, max_depth: usize): i32
	contract dir_walk_init
		inputs    x0, x1, x2, x3, x4
		outputs   x0
		clobbers  x1, x2, x3, x4, x5, x9, x10, x11, x12, x13, x16, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function dir_walk_next(w: *DirWalker, out: *DirWalkEntry): i32
	contract dir_walk_next
		inputs    x0, x1
		outputs   x0
		clobbers  x1, x2, x3, x4, x5, x9, x10, x11, x12, x13, x14, x15, x16, flags
		stack_max 160
		stack_net 0
	end

	region text, align=16

	// pread64(x0=fd, x1=dst, x2=len, x3=offset) -> x0=bytes or -errno
	align 4
	pread64: // advise:ignore posix-cruft
		mov x16, dar.SYS_PREAD
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// pwrite64(x0=fd, x1=src, x2=len, x3=offset) -> x0=bytes or -errno
		align 4
	pwrite64: // advise:ignore posix-cruft
		mov x16, dar.SYS_PWRITE
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// lseek(x0=fd, x1=off, x2=whence) -> x0=new_off or -errno
		align 4
	lseek:
		mov x16, dar.SYS_LSEEK
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// ftruncate(x0=fd, x1=length) -> x0=0 or -errno
		align 4
	ftruncate:
		mov x16, dar.SYS_FTRUNCATE
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// fsync(x0=fd) -> x0=0 or -errno
		align 4
	fsync:
		mov x16, dar.SYS_FSYNC
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// fdatasync(x0=fd) -> x0=0 or -errno
		align 4
	fdatasync:
		mov x16, dar.SYS_FDATASYNC
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// flock(x0=fd, x1=op) -> x0=0 or -errno
		align 4
	flock:
		mov x16, dar.SYS_FLOCK
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// stat64(x0=path_cstr, x1=buf_144B) -> x0=0 or -errno
		align 4
	stat64: // advise:ignore posix-cruft
		mov x16, dar.SYS_STAT64
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// fstat64(x0=fd, x1=buf_144B) -> x0=0 or -errno
		align 4
	fstat64: // advise:ignore posix-cruft
		mov x16, dar.SYS_FSTAT64
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// file_size(x0=path_cstr) -> x0=size_bytes or -errno
		align 4
	file_size:
		frame locals(st: u8[144]), align 16
			add x1, sp, frame.st
			mov x16, dar.SYS_STAT64
			svc 0x80
			b.cs .fsz_err
			ldr x0, [sp, frame.st + dar.STAT64_OFF_SIZE]
			b .fsz_done
		.fsz_err:
			neg x0, x0
		.fsz_done:
		end
		ret

		// mkdir(x0=path_cstr, x1=mode) -> x0=0 or -errno
		align 4
	mkdir:
		mov x16, dar.SYS_MKDIR
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// rmdir(x0=path_cstr) -> x0=0 or -errno
		align 4
	rmdir:
		mov x16, dar.SYS_RMDIR
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// unlink(x0=path_cstr) -> x0=0 or -errno
		align 4
	unlink:
		mov x16, dar.SYS_UNLINK
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// rename(x0=old_path, x1=new_path) -> x0=0 or -errno
		align 4
	rename:
		mov x16, dar.SYS_RENAME
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// openat(x0=dirfd, x1=path, x2=flags, x3=mode) -> x0=fd or -errno
		align 4
	openat:
		mov x16, dar.SYS_OPENAT
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// mkdirat(x0=dirfd, x1=path, x2=mode) -> x0=0 or -errno
		align 4
	mkdirat:
		mov x16, dar.SYS_MKDIRAT
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// unlinkat(x0=dirfd, x1=path, x2=flags) -> x0=0 or -errno
		align 4
	unlinkat:
		mov x16, dar.SYS_UNLINKAT
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// renameat(x0=olddirfd, x1=oldpath, x2=newdirfd, x3=newpath) -> x0=0 or -errno
		align 4
	renameat:
		mov x16, dar.SYS_RENAMEAT
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// readlinkat(x0=dirfd, x1=path, x2=buf, x3=bufsiz) -> x0=bytes or -errno
		align 4
	readlinkat:
		mov x16, dar.SYS_READLINKAT
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// symlinkat(x0=target, x1=newdirfd, x2=linkpath) -> x0=0 or -errno
		align 4
	symlinkat:
		mov x16, dar.SYS_SYMLINKAT
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// mkfifo(x0=path, x1=mode) -> x0=0 or -errno
		align 4
	mkfifo:
		mov x16, dar.SYS_MKFIFO
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// chdir(x0=path) -> x0=0 or -errno
		align 4
	chdir:
		mov x16, dar.SYS_CHDIR
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// getcwd(x0=buf, x1=size) -> x0=bytes_written (incl NUL) or -errno
		// Bounces through a 1024-byte stack buffer (XNU F_GETPATH writes up to MAXPATHLEN).
		align 4
	getcwd:
		cbz x0, .gc_einval
		cbz x1, .gc_einval
		frame locals(tmp: u8[1024]), align 16
			mov x9, x0                      // dst buf
			mov x10, x1                     // dst cap
			mov x0, dar.AT_FDCWD
			adr x1, _dfs_s_dot
			movi x2, dar.O_RDONLY | dar.O_CLOEXEC
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .gc_open_err
			mov x11, x0                     // dir fd
			mov x1, dar.F_GETPATH
			add x2, sp, frame.tmp
			mov x16, dar.SYS_FCNTL
			svc 0x80
			b.cs .gc_fc_err
			mov x12, 0                      // ok
			b .gc_close
		.gc_fc_err:
			neg x12, x0
		.gc_close:
			mov x0, x11
			mov x16, dar.SYS_CLOSE
			svc 0x80
			cbnz x12, .gc_ret_err
			add x11, sp, frame.tmp
			mov x12, 0                      // len
		.gc_len_lp:
			cmp x12, 1024
			b.hs .gc_erange
			ldrb w13, [x11, x12]
			add x12, x12, 1
			cbnz w13, .gc_len_lp
			cmp x12, x10
			b.hi .gc_erange
			mov x13, 0
		.gc_cp_lp:
			cmp x13, x12
			b.hs .gc_cp_done
			ldrb w2, [x11, x13]
			strb w2, [x9, x13]
			add x13, x13, 1
			b .gc_cp_lp
		.gc_cp_done:
			mov x0, x12
			b .gc_done
		.gc_erange:
			mov x0, -dar.ERANGE
			b .gc_done
		.gc_ret_err:
			mov x0, x12
			b .gc_done
		.gc_open_err:
			neg x0, x0
		.gc_done:
		end
		ret
	.gc_einval:
		mov x0, -dar.EINVAL
		ret
	_dfs_s_dot:
		byte ".", 0

		// file_exists(x0=path) -> x0=1 if faccessat(AT_FDCWD, path, 0, 0) == 0, else 0
		align 4
	file_exists:
		mov x1, x0
		mov x0, dar.AT_FDCWD
		mov x2, 0
		mov x3, 0
		mov x16, dar.SYS_FACCESSAT
		svc 0x80
		cset x0, cc
		ret

		// read_file_buf(x0=path, x1=dst, x2=cap) -> x0=total bytes read or -errno (-ENOSPC if file > cap)
		align 4
	read_file_buf:
		frame save x19, x20, x21, x22, locals(probe: u8[8]), align 16
			mov x20, x1                     // dst
			mov x21, x2                     // cap
			mov x1, x0                      // path
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_RDONLY | dar.O_CLOEXEC
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .rfb_open_err
			mov x19, x0                     // fd
			mov x22, 0                      // total
		.rfb_lp:
			cmp x22, x21
			b.hs .rfb_probe
			mov x0, x19
			add x1, x20, x22
			sub x2, x21, x22
			mov x16, dar.SYS_READ
			svc 0x80
			b.cs .rfb_rd_err
			cbz x0, .rfb_close
			add x22, x22, x0
			b .rfb_lp
		.rfb_rd_err:
			cmp x0, dar.EINTR
			b.eq .rfb_lp
			neg x22, x0
			b .rfb_close
		.rfb_probe:
			mov x0, x19
			add x1, sp, frame.probe
			mov x2, 1
			mov x16, dar.SYS_READ
			svc 0x80
			b.cs .rfb_pr_err
			cbz x0, .rfb_close
			mov x22, -dar.ENOSPC
			b .rfb_close
		.rfb_pr_err:
			cmp x0, dar.EINTR
			b.eq .rfb_probe
			neg x22, x0
		.rfb_close:
			mov x0, x19
			mov x16, dar.SYS_CLOSE
			svc 0x80
			mov x0, x22
			b .rfb_done
		.rfb_open_err:
			neg x0, x0
		.rfb_done:
		end
		ret

		// write_file_all(x0=path, x1=src, x2=len) -> x0=0 or -errno
		align 4
	write_file_all:
		frame save x19, x20, x21, x22, align 16
			mov x20, x1                     // cur
			mov x21, x2                     // rem
			mov x1, x0                      // path
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_WRCREAT | dar.O_CLOEXEC
			mov x3, 0x1a4
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .wfa_open_err
			mov x19, x0                     // fd
			mov x22, 0                      // err
		.wfa_lp:
			cbz x21, .wfa_close
			mov x0, x19
			mov x1, x20
			mov x2, x21
			mov x16, dar.SYS_WRITE
			svc 0x80
			b.cs .wfa_wr_err
			cbz x0, .wfa_eio
			add x20, x20, x0
			sub x21, x21, x0
			b .wfa_lp
		.wfa_eio:
			mov x22, -dar.EIO
			b .wfa_close
		.wfa_wr_err:
			cmp x0, dar.EINTR
			b.eq .wfa_lp
			neg x22, x0
		.wfa_close:
			mov x0, x19
			mov x16, dar.SYS_CLOSE
			svc 0x80
			b.cc .wfa_cl_ok
			cbnz x22, .wfa_ret_err
			neg x0, x0
			b .wfa_done
		.wfa_cl_ok:
			mov x0, x22
			b .wfa_done
		.wfa_ret_err:
			mov x0, x22
			b .wfa_done
		.wfa_open_err:
			neg x0, x0
		.wfa_done:
		end
		ret

		// mmap_file_ro(x0=path, x1=max_size) -> (x0=addr_or_neg_errno, x1=size_or_0)
		align 4
	mmap_file_ro:
		frame save x19, x20, x21, x22, locals(st: u8[dar.STAT64_SIZE]), align 16
			mov x20, x1                     // max_sz
			mov x21, 0                      // out_addr
			mov x22, 0                      // out_len
			mov x1, x0                      // path
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_RDONLY | dar.O_CLOEXEC | dar.O_NONBLOCK
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .mfr_open_err
			mov x19, x0                     // fd

			add x1, sp, frame.st
			mov x16, dar.SYS_FSTAT64
			svc 0x80
			b.cs .mfr_stat_err

			ldrh w9, [sp, frame.st + dar.STAT64_OFF_MODE]
			and w9, w9, dar.S_IFMT
			cmp w9, dar.S_IFDIR
			b.eq .mfr_eisdir
			cmp w9, dar.S_IFREG
			b.ne .mfr_einval

			ldr x9, [sp, frame.st + dar.STAT64_OFF_SIZE]
			cmp x9, 0
			b.lt .mfr_einval
			cbz x9, .mfr_close

			cbz x20, .mfr_do_map
			cmp x9, x20
			b.hi .mfr_enospc

		.mfr_do_map:
			mov x22, x9                     // out_len
			mov x0, 0
			mov x1, x22
			mov x2, dar.PROT_READ
			mov x3, dar.MAP_PRIVATE
			mov x4, x19
			mov x5, 0
			mov x16, dar.SYS_MMAP
			svc 0x80
			b.cs .mfr_map_err
			mov x21, x0
			b .mfr_close
		.mfr_map_err:
			neg x21, x0
			mov x22, 0
			b .mfr_close
		.mfr_eisdir:
			mov x21, -dar.EISDIR
			b .mfr_close
		.mfr_einval:
			mov x21, -dar.EINVAL
			b .mfr_close
		.mfr_enospc:
			mov x21, -dar.ENOSPC
			b .mfr_close
		.mfr_stat_err:
			neg x21, x0
		.mfr_close:
			mov x0, x19
			mov x16, dar.SYS_CLOSE
			svc 0x80
			mov x0, x21
			mov x1, x22
			b .mfr_done
		.mfr_open_err:
			neg x0, x0
			mov x1, 0
		.mfr_done:
		end
		ret

		// getdirentries64(x0=dir_fd, x1=buf, x2=buf_size, x3=pos_u64_ptr) -> x0=bytes_read (0=EOF) or -errno
		align 4
	getdirentries64:
		mov x16, dar.SYS_GETDIRENTRIES64
		svc 0x80
		b.cs .err
		ret
	.err:
		neg x0, x0
		ret

		// dir_walk_close(x0=w)
		align 4
	dir_walk_close:
		cbz x0, .dwc_done
		mov x9, x0
		ldr w10, [x9, DirWalker.depth]
		ldr x11, [x9, DirWalker.frames_ptr]
		cbz x11, .dwc_zero
	.dwc_lp:
		cbz w10, .dwc_zero
		sub w10, w10, 1
		add x1, x10, x10, lsl 1             // idx * 3
		add x1, x11, x1, lsl 3              // frames_ptr + idx * 24
		ldrsw x0, [x1, _DarwinWalkFrame.dirfd]
		cmp x0, 0
		b.lt .dwc_lp
		mov x16, dar.SYS_CLOSE
		svc 0x80
		b .dwc_lp
	.dwc_zero:
		str wzr, [x9, DirWalker.depth]
		str wzr, [x9, DirWalker.dent_pos]
		str wzr, [x9, DirWalker.dent_len]
	.dwc_done:
		ret

		// dir_walk_init(x0=w, x1=root_path, x2=scratch, x3=scratch_cap, x4=max_depth) -> x0=0 or -errno
		align 4
	dir_walk_init:
		frame save x19, x20, x21, x22, x23, locals(dent_cap: u64, path_cap: u64, max_depth: u64, root_len: u64), align 16
			mov x19, x0                     // w
			mov x20, x1                     // root
			mov x22, x2                     // scratch
			mov x23, x3                     // scratch_cap
			str x4, [sp, frame.max_depth]

			cbz x19, .dwi_einval
			str xzr, [x19, DirWalker.frames_ptr]
			str wzr, [x19, DirWalker.depth]
			str wzr, [x19, DirWalker.dent_pos]
			str wzr, [x19, DirWalker.dent_len]

			cbz x20, .dwi_einval
			cbz x22, .dwi_einval
			cbz x4, .dwi_einval

			// Compute root_len and strip trailing '/' (keeping "/" as len 1)
			mov x9, 0
		.dwi_len_lp:
			ldrb w10, [x20, x9]
			cbz w10, .dwi_len_done
			add x9, x9, 1
			b .dwi_len_lp
		.dwi_len_done:
			cbz x9, .dwi_einval
		.dwi_trim_lp:
			cmp x9, 1
			b.ls .dwi_trim_done
			sub x10, x9, 1
			ldrb w11, [x20, x10]
			cmp w11, '/'
			b.ne .dwi_trim_done
			mov x9, x10
			b .dwi_trim_lp
		.dwi_trim_done:
			str x9, [sp, frame.root_len]

			// Align frames_ptr up to 8 bytes inside scratch
			add x21, x22, 7
			and x21, x21, -8                // frames_p
			sub x10, x21, x22               // align_pad
			cmp x10, x23
			b.hs .dwi_enospc
			movi x11, 0x05000000
			cmp x4, x11
			b.hi .dwi_enospc

			sub x11, x23, x10               // rem after pad
			add x12, x4, x4, lsl 1          // max_depth * 3
			lsl x12, x12, 3                 // frames_bytes = max_depth * 24
			cmp x12, x11
			b.hs .dwi_enospc
			sub x11, x11, x12               // rem after frames
			add x22, x21, x12               // dent_p

			add x12, x9, 2                  // min path_cap = root_len + 2
			add x13, x12, 1048              // min total = path_min + 1048 (__DARWIN_STRUCT_DIRENTRY)
			cmp x11, x13
			b.lo .dwi_enospc

			lsr x10, x11, 1                 // dent_cap = rem / 2
			cmp x10, 1048
			b.hs .dwi_dc_min_ok
			mov x10, 1048
		.dwi_dc_min_ok:
			movi x13, 4096
			cmp x10, x13
			b.ls .dwi_dc_max_ok
			mov x10, x13
		.dwi_dc_max_ok:
			sub x13, x11, x10               // path_cap = rem - dent_cap
			cmp x13, x12
			b.hs .dwi_pc_min_ok
			mov x13, x12
			sub x10, x11, x13
		.dwi_pc_min_ok:
			movi x12, 0x7fffffff
			cmp x13, x12
			b.ls .dwi_pc_max_ok
			mov x13, x12
		.dwi_pc_max_ok:
			str x10, [sp, frame.dent_cap]
			str x13, [sp, frame.path_cap]
			add x23, x22, x10               // path_p = dent_p + dent_cap

			// Copy root prefix into path_p
			mov x10, 0
		.dwi_cp_lp:
			cmp x10, x9
			b.hs .dwi_cp_done
			ldrb w11, [x20, x10]
			strb w11, [x23, x10]
			add x10, x10, 1
			b .dwi_cp_lp
		.dwi_cp_done:
			strb wzr, [x23, x9]

			// Open root directory
			mov x0, dar.AT_FDCWD
			mov x1, x20
			movi x2, dar.O_RDONLY | dar.O_DIRECTORY | dar.O_CLOEXEC
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .dwi_open_err

			str w0, [x21, _DarwinWalkFrame.dirfd]
			ldr x9, [sp, frame.root_len]
			str w9, [x21, _DarwinWalkFrame.path_len]
			str xzr, [x21, _DarwinWalkFrame.basep]
			str wzr, [x21, _DarwinWalkFrame.resume_off]
			str x21, [x19, DirWalker.frames_ptr]
			str x22, [x19, DirWalker.dent_buf]
			str x23, [x19, DirWalker.path_buf]
			ldr x9, [sp, frame.dent_cap]
			str w9, [x19, DirWalker.dent_cap]
			str wzr, [x19, DirWalker.dent_len]
			str wzr, [x19, DirWalker.dent_pos]
			ldr x9, [sp, frame.path_cap]
			str w9, [x19, DirWalker.path_cap]
			mov w9, 1
			str w9, [x19, DirWalker.depth]
			ldr x9, [sp, frame.max_depth]
			str w9, [x19, DirWalker.max_depth]
			mov x0, 0
			b .dwi_done
		.dwi_open_err:
			neg x0, x0
			b .dwi_done
		.dwi_enospc:
			mov x0, -dar.ENOSPC
			b .dwi_done
		.dwi_einval:
			mov x0, -dar.EINVAL
		.dwi_done:
		end
		ret

		// dir_walk_next(x0=w, x1=out) -> x0=1 (entry), 0 (done), or <0 (-errno)
		// Uses XNU getdirentries64 basep + per-frame resume_off (never relies on optional d_seekoff).
		align 4
	dir_walk_next:
		frame save x19, x20, x21, x22, x23, x29, x30, locals(cur_depth: u64, dtype: u64, d_ino: u64, name_ptr: u64, full_len: u64, basep: u64, saved_resume: u64), align 16
			mov x19, x0                     // w
			mov x20, x1                     // out
			cbz x19, .dwn_einval
			cbz x20, .dwn_einval

		.dwn_loop:
			ldr w9, [x19, DirWalker.depth]
			cbz w9, .dwn_eof
			str x9, [sp, frame.cur_depth]
			sub x10, x9, 1
			add x10, x10, x10, lsl 1        // (depth - 1) * 3
			ldr x11, [x19, DirWalker.frames_ptr]
			add x23, x11, x10, lsl 3        // cur_frame_ptr (frames_ptr + idx * 24)
			ldrsw x21, [x23, _DarwinWalkFrame.dirfd]   // cur_fd
			ldr w22, [x23, _DarwinWalkFrame.path_len]  // prefix_len

			ldr w10, [x19, DirWalker.dent_pos]
			ldr w11, [x19, DirWalker.dent_len]
			cmp w10, w11
			b.lo .dwn_parse

			// Refill: if resuming a parent frame mid-block, seek back to saved basep first
			ldr w9, [x23, _DarwinWalkFrame.resume_off]
			str x9, [sp, frame.saved_resume]
			cbz w9, .dwn_refill
			str wzr, [x23, _DarwinWalkFrame.resume_off]
			mov x0, x21
			ldr x1, [x23, _DarwinWalkFrame.basep]
			mov x2, dar.SEEK_SET
			mov x16, dar.SYS_LSEEK
			svc 0x80

		.dwn_refill:
			str xzr, [sp, frame.basep]
			mov x0, x21
			ldr x1, [x19, DirWalker.dent_buf]
			ldr w2, [x19, DirWalker.dent_cap]
			add x3, sp, frame.basep
			mov x16, dar.SYS_GETDIRENTRIES64
			svc 0x80
			b.cs .dwn_gd_err
			cbz x0, .dwn_pop
			ldr x9, [sp, frame.basep]
			str x9, [x23, _DarwinWalkFrame.basep]
			str w0, [x19, DirWalker.dent_len]
			ldr x10, [sp, frame.saved_resume]
			cmp x10, x0
			b.lo .dwn_res_ok
			str w0, [x19, DirWalker.dent_pos]
			b .dwn_loop
		.dwn_res_ok:
			str w10, [x19, DirWalker.dent_pos]
			mov w11, w0
			b .dwn_parse

		.dwn_gd_err:
			cmp x0, dar.EINTR
			b.eq .dwn_refill
			neg x9, x0
			str x9, [sp, frame.full_len]
			mov x0, x19
			bl dir_walk_close
			ldr x0, [sp, frame.full_len]
			b .dwn_done

		.dwn_pop:
			mov x0, x21
			mov x16, dar.SYS_CLOSE
			svc 0x80
			ldr x9, [sp, frame.cur_depth]
			sub x9, x9, 1
			str w9, [x19, DirWalker.depth]
			str wzr, [x19, DirWalker.dent_pos]
			str wzr, [x19, DirWalker.dent_len]
			b .dwn_loop

		.dwn_parse:
			// Validate remaining bytes >= 22 (DIRENT64_OFF_NAME + 1) and d_reclen in [22, rem]
			sub w12, w11, w10               // rem = dent_len - dent_pos
			cmp w12, 22
			b.hs .dwn_hdr_ok
			str w11, [x19, DirWalker.dent_pos]
			b .dwn_loop
		.dwn_hdr_ok:
			ldr x9, [x19, DirWalker.dent_buf]
			add x9, x9, x10
			ldrh w13, [x9, dar.DIRENT64_OFF_RECLEN]
			cmp w13, 22
			b.lo .dwn_bad_rec
			cmp w13, w12
			b.ls .dwn_rec_ok
		.dwn_bad_rec:
			str w11, [x19, DirWalker.dent_pos]
			b .dwn_loop
		.dwn_rec_ok:
			add w10, w10, w13
			str w10, [x19, DirWalker.dent_pos]

			// Skip deleted/whiteout entries (d_ino == 0)
			ldr x12, [x9, dar.DIRENT64_OFF_INO]
			cbz x12, .dwn_loop
			str x12, [sp, frame.d_ino]
			ldrb w13, [x9, dar.DIRENT64_OFF_TYPE]
			str x13, [sp, frame.dtype]
			add x14, x9, dar.DIRENT64_OFF_NAME
			str x14, [sp, frame.name_ptr]

			// Skip "." and ".."
			ldrb w12, [x14]
			cmp w12, '.'
			b.ne .dwn_name_len
			ldrb w12, [x14, 1]
			cbz w12, .dwn_loop
			cmp w12, '.'
			b.ne .dwn_name_len
			ldrb w12, [x14, 2]
			cbz w12, .dwn_loop

		.dwn_name_len:
			mov x12, 0
		.dwn_nl_lp:
			ldrb w13, [x14, x12]
			cbz w13, .dwn_nl_done
			add x12, x12, 1
			b .dwn_nl_lp
		.dwn_nl_done:
			ldr x9, [x19, DirWalker.path_buf]
			ldr w10, [x19, DirWalker.path_cap]
			mov x11, 1                      // need_slash
			cmp x22, 1
			b.ne .dwn_calc_full
			ldrb w13, [x9]
			cmp w13, '/'
			b.ne .dwn_calc_full
			mov x11, 0
		.dwn_calc_full:
			add x13, x22, x11
			add x13, x13, x12               // full_len
			str x13, [sp, frame.full_len]
			add x15, x13, 1
			cmp x15, x10
			b.ls .dwn_build_path
			mov x0, x19
			bl dir_walk_close
			mov x0, -dar.ENAMETOOLONG
			b .dwn_done

		.dwn_build_path:
			mov x10, x22
			cbz x11, .dwn_cp_nm_init
			mov w15, '/'
			strb w15, [x9, x10]
			add x10, x10, 1
		.dwn_cp_nm_init:
			mov x11, 0
		.dwn_cp_nm:
			cmp x11, x12
			b.hs .dwn_cp_nm_done
			ldrb w15, [x14, x11]
			strb w15, [x9, x10]
			add x11, x11, 1
			add x10, x10, 1
			b .dwn_cp_nm
		.dwn_cp_nm_done:
			strb wzr, [x9, x10]

			// Fill DirWalkEntry *out
			str x9, [x20, DirWalkEntry.path_ptr]
			str w13, [x20, DirWalkEntry.path_len]
			ldr x10, [sp, frame.dtype]
			strb w10, [x20, DirWalkEntry.d_type]
			ldr x11, [sp, frame.cur_depth]
			sub x12, x11, 1
			strb w12, [x20, DirWalkEntry.depth]
			strh wzr, [x20, DirWalkEntry._pad]
			ldr x12, [sp, frame.d_ino]
			str x12, [x20, DirWalkEntry.d_ino]

			// Descend if (dtype == DT_DIR || dtype == DT_UNKNOWN) && cur_depth < max_depth
			ldr w12, [x19, DirWalker.max_depth]
			cmp x11, x12
			b.hs .dwn_ret1
			cmp x10, dar.DT_DIR
			b.eq .dwn_try_desc
			cbnz x10, .dwn_ret1

		.dwn_try_desc:
			mov x0, x21
			ldr x1, [sp, frame.name_ptr]
			movi x2, dar.O_RDONLY | dar.O_DIRECTORY | dar.O_NOFOLLOW | dar.O_CLOEXEC
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .dwn_desc_err

			mov x22, x0                     // child_fd
			ldr x10, [sp, frame.dtype]
			cbnz x10, .dwn_save_resume
			mov w10, dar.DT_DIR
			strb w10, [x20, DirWalkEntry.d_type]
		.dwn_save_resume:
			// Save parent block resume offset if unread entries remain in current block
			ldr w10, [x19, DirWalker.dent_pos]
			ldr w11, [x19, DirWalker.dent_len]
			cmp w10, w11
			b.hs .dwn_no_resume
			str w10, [x23, _DarwinWalkFrame.resume_off]
			b .dwn_push
		.dwn_no_resume:
			str wzr, [x23, _DarwinWalkFrame.resume_off]
		.dwn_push:
			str wzr, [x19, DirWalker.dent_pos]
			str wzr, [x19, DirWalker.dent_len]
			ldr x9, [sp, frame.cur_depth]
			add x10, x9, x9, lsl 1          // cur_depth * 3
			ldr x11, [x19, DirWalker.frames_ptr]
			add x10, x11, x10, lsl 3        // child_frame = frames_ptr + cur_depth * 24
			str w22, [x10, _DarwinWalkFrame.dirfd]
			ldr x11, [sp, frame.full_len]
			str w11, [x10, _DarwinWalkFrame.path_len]
			str xzr, [x10, _DarwinWalkFrame.basep]
			str wzr, [x10, _DarwinWalkFrame.resume_off]
			add x9, x9, 1
			str w9, [x19, DirWalker.depth]
			b .dwn_ret1

		.dwn_desc_err:
			ldr x10, [sp, frame.dtype]
			cbnz x10, .dwn_ret1
			cmp x0, dar.ELOOP
			b.ne .dwn_ret1
			mov w10, dar.DT_LNK
			strb w10, [x20, DirWalkEntry.d_type]

		.dwn_ret1:
			mov x0, 1
			b .dwn_done
		.dwn_eof:
			mov x0, 0
			b .dwn_done
		.dwn_einval:
			mov x0, -dar.EINVAL
		.dwn_done:
		end
		ret

	end

end
