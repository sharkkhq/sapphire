// std/os/darwin_fs.asm — Layer 2: macOS File & Directory I/O (raw XNU syscalls)
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified & pin-safe.
//
// Mirrors std/os/linux_fs.asm surface with normalized `-errno` returns:
//   pread / pwrite / lseek / ftruncate / fsync / fdatasync / flock /
//   stat / fstat / file_size / mkdir / rmdir / unlink / rename /
//   openat / mkdirat / unlinkat / renameat / readlinkat / symlinkat / mkfifo /
//   chdir / getcwd / file_exists (alias exists) / read_file_buf / write_file_all /
//   mmap_file_ro / getdirentries64 / dir_walk_init / dir_walk_next / dir_walk_close

module_version 1, 0, 0

import "../abi/darwin.asm" as dar
import "file_metadata.asm" as meta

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

if_abi darwin

	alias exists = file_exists
	alias remove = unlink
	alias delete = unlink

	// hydro: function open_ro(path: *const u8): i64
	contract open_ro
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function open_rw_create(path: *const u8): i64
	contract open_rw_create
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function open_write_trunc(path: *const u8): i64
	contract open_write_trunc
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function close(handle: i64): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function read(handle: i64, dst: *u8, len: usize): isize
	contract read
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function write(handle: i64, src: *const u8, len: usize): isize
	contract write
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pread(handle: i64, dst: *u8, len: usize, offset: u64): isize
	contract pread
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function pwrite(handle: i64, src: *const u8, len: usize, offset: u64): isize
	contract pwrite
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function lseek(handle: i64, offset: i64, whence: u32): i64
	contract lseek
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function ftruncate(handle: i64, size: u64): i64
	contract ftruncate
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fsync(handle: i64): i64
	contract fsync
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fdatasync(handle: i64): i64
	contract fdatasync
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function flock(handle: i64, op: u32): i64
	contract flock
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function ioctl(fd: i64, req: i64, arg: u64): i64
	contract ioctl
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function open_excl_temp(path_cstr: *const u8): i64
	contract open_excl_temp
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function stat(path: *const u8, buf: *u8): i32
	contract stat
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function fstat(fd: i32, buf: *u8): i32
	contract fstat
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function file_size(path: *const u8): i64
	contract file_size
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function handle_size(handle: i64): i64
	contract handle_size
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function is_dir(path: *const u8): i64
	contract is_dir
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function mkdir(path: *const u8, mode: u32): i64
	contract mkdir
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function rmdir(path: *const u8): i64
	contract rmdir
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function unlink(path: *const u8): i64
	contract unlink
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function rename(old_path: *const u8, new_path: *const u8): i64
	contract rename
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function openat(dirfd: i32, path: *const u8, flags: i32, mode: u32): i32
	contract openat
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mkdirat(dirfd: i32, path: *const u8, mode: u32): i32
	contract mkdirat
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function unlinkat(dirfd: i32, path: *const u8, flags: i32): i32
	contract unlinkat
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function renameat(olddirfd: i32, oldpath: *const u8, newdirfd: i32, newpath: *const u8): i32
	contract renameat
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function readlinkat(dirfd: i32, path: *const u8, buf: *u8, bufsiz: usize): isize
	contract readlinkat
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function symlinkat(target: *const u8, newdirfd: i32, linkpath: *const u8): i32
	contract symlinkat
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mkfifo(path: *const u8, mode: u32): i32
	contract mkfifo
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function chdir(path: *const u8): i64
	contract chdir
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getcwd(buf: *u8, size: usize): isize
	contract getcwd
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 1088
		stack_net 0
	end

	// hydro: function file_exists(path: *const u8): u64
	contract file_exists
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function read_file_buf(path: *const u8, dst: *u8, cap: usize): isize
	contract read_file_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function write_file_all(path: *const u8, src: *const u8, len: usize): i64
	contract write_file_all
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function mmap_file_ro(path: *const u8, max_size: usize): (i64, u64)
	contract mmap_file_ro
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 224
		stack_net 0
	end

	// hydro: function unmap_file_ro(addr: u64, len: usize): i64
	contract unmap_file_ro
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function getdirentries64(dir_fd: i32, buf: *u8, buf_size: usize, pos: *u64): isize
	contract getdirentries64
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function dir_walk_close(w: *DirWalker)
	contract dir_walk_close
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function dir_walk_init(w: *DirWalker, root_path: *const u8, scratch: *u8, scratch_cap: usize, max_depth: usize): i64
	contract dir_walk_init
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function dir_walk_next(w: *DirWalker, out: *DirWalkEntry): i64
	contract dir_walk_next
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end

	contract native_open
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end
	contract native_info
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end
	// hydro: function native_stat_at(parent: i64, path: *const u8, flags: u64, out: *meta.FileMetadata): i64
	contract native_stat_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end
	// hydro: function native_fstat(handle: i64, out: *meta.FileMetadata): i64
	contract native_fstat
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 160
		stack_net 0
	end
	// hydro: function native_readlink_at(parent: i64, path: *const u8, dest: *u8, capacity: usize): i64
	contract native_readlink_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 16
		stack_net 0
	end
	// hydro: function native_symlink_at(target: *const u8, parent: i64, path: *const u8, flags: u64): i64
	contract native_symlink_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end
	contract _metadata_from_stat
		inputs abi.arg0, abi.arg1
		outputs none
		clobbers abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end
	contract native_append
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end
	contract native_sync_directory
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	region native_text, exec, align=16
	native_open:
		do
			let parent @ abi.arg0, name @ abi.arg1, mode @ abi.arg2, options @ abi.t0, permission @ abi.t1
			options = -100
			if parent == options then
				parent = dar.AT_FDCWD
			end
			movi @options, dar.O_RDWR | dar.O_CLOEXEC | dar.O_NOFOLLOW
			permission = 0
			if mode == 1 then
				permission = 0xa00
				options |= permission
				permission = 384
			elseif mode == 2 then
				movi @options, dar.O_RDONLY | dar.O_CLOEXEC | dar.O_DIRECTORY | dar.O_NOFOLLOW
			end
			mode := options
			if_arch x86
				mov r10, @permission
			elseif_arch aarch64
				mov x3, @permission
			end
			if_arch x86
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .error
			elseif_arch aarch64
				mov x16, dar.SYS_OPENAT
				svc 0x80
				b.cs .error
			end
			ret
			.error:
			if_arch x86
				neg rax
			elseif_arch aarch64
				neg x0, x0
			end
			ret
		end
	native_info:
		do
			let handle @ abi.arg0, out @ abi.arg1, result @ abi.ret0, value @ abi.t0, kind @ abi.t1
			frame save abi.lr, abi.s0, locals(st: u8[144]), align 16
				let saved @ abi.s0
				saved := out
				addr_stack @out, frame.st
				invoke fstat
				if result ~= 0 then
					goto .done
				end
				value = mem16[stack + frame.st + dar.STAT64_OFF_MODE]
				value &= dar.S_IFMT
				value >>= 12
				kind = 4
				if value == 8 then
					kind = 1
				elseif value == 4 then
					kind = 2
				elseif value == 10 then
					kind = 3
				end
				mem64[saved] = kind
				value = mem64[stack + frame.st + dar.STAT64_OFF_SIZE]
				mem64[saved + 8] = value
				value = mem32[stack + frame.st]
				mem64[saved + 16] = value
				value = mem64[stack + frame.st + 8]
				mem64[saved + 24] = value
				result = 0
				.done:
			end
			ret
		end
	native_stat_at:
		do
			let parent @ abi.arg0, path @ abi.arg1, options @ abi.arg2, out @ abi.arg3, value @ abi.t0, result @ abi.ret0, saved @ abi.s0
			frame save abi.lr, abi.s0, locals(st: dar.DarwinStat), align 16
				value = -100
				if parent == value then
					parent = dar.AT_FDCWD
				end
				saved := out
				value = 0
				if options == 1 then
					value = dar.AT_SYMLINK_NOFOLLOW
				end
				addr_stack @options, frame.st
				if_arch x86
					mov eax, 0x2000000 | dar.SYS_FSTATAT64
					syscall
					jc .error
				elseif_arch aarch64
					mov @out, @value
					mov x16, dar.SYS_FSTATAT64
					svc 0x80
					b.cs .error
				end
				addr_stack @parent, frame.st
				path := saved
				invoke _metadata_from_stat
				result = 0
				goto .done
				.error:
				if_arch x86
					neg rax
				elseif_arch aarch64
					neg x0, x0
				end
				.done:
			end
			ret
		end
	native_fstat:
		do
			let handle @ abi.arg0, out @ abi.arg1, result @ abi.ret0, saved @ abi.s0
			frame save abi.lr, abi.s0, locals(st: dar.DarwinStat), align 16
				saved := out
				addr_stack @out, frame.st
				if_arch x86
					mov eax, 0x2000000 | dar.SYS_FSTAT64
					syscall
					jc .error
				elseif_arch aarch64
					mov x16, dar.SYS_FSTAT64
					svc 0x80
					b.cs .error
				end
				addr_stack @handle, frame.st
				out := saved
				invoke _metadata_from_stat
				result = 0
				goto .done
				.error:
				if_arch x86
					neg rax
				elseif_arch aarch64
					neg x0, x0
				end
				.done:
			end
			ret
		end
	_metadata_from_stat:
		do
			let st @ abi.arg0, out @ abi.arg1, value @ abi.t0, kind @ abi.t1
			value = mem16[st + dar.DarwinStat.st_mode]
			mem64[out + meta.FileMetadata.mode] = value
			value &= dar.S_IFMT
			value >>= 12
			kind = 4
			if value == 8 then
				kind = 1
			elseif value == 4 then
				kind = 2
			elseif value == 10 then
				kind = 3
			end
			mem64[out + meta.FileMetadata.kind] = kind
			value = mem64[st + dar.DarwinStat.st_size]
			mem64[out + meta.FileMetadata.size] = value
			value = mem32[st + dar.DarwinStat.st_dev]
			mem64[out + meta.FileMetadata.device] = value
			value = mem64[st + dar.DarwinStat.st_ino]
			mem64[out + meta.FileMetadata.inode] = value
			value = mem16[st + dar.DarwinStat.st_nlink]
			mem64[out + meta.FileMetadata.nlink] = value
			value = mem32[st + dar.DarwinStat.st_uid]
			mem64[out + meta.FileMetadata.uid] = value
			value = mem32[st + dar.DarwinStat.st_gid]
			mem64[out + meta.FileMetadata.gid] = value
			value = mem64[st + dar.DarwinStat.st_atime]
			mem64[out + meta.FileMetadata.atime] = value
			value = mem64[st + dar.DarwinStat.st_atime_nsec]
			mem64[out + meta.FileMetadata.atime_ns] = value
			value = mem64[st + dar.DarwinStat.st_mtime]
			mem64[out + meta.FileMetadata.mtime] = value
			value = mem64[st + dar.DarwinStat.st_mtime_nsec]
			mem64[out + meta.FileMetadata.mtime_ns] = value
			value = mem64[st + dar.DarwinStat.st_ctime]
			mem64[out + meta.FileMetadata.ctime] = value
			value = mem64[st + dar.DarwinStat.st_ctime_nsec]
			mem64[out + meta.FileMetadata.ctime_ns] = value
			ret
		end
	native_readlink_at:
		do
			let parent @ abi.arg0, capacity @ abi.arg3, limit @ abi.s0, result @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				limit := capacity
				let value @ abi.t1
				value = -100
				if parent == value then
					parent = dar.AT_FDCWD
				end
				invoke readlinkat
				if result >=s 0 then
					if result >=u limit then
						result = -3
					end
				end
			end
			ret
		end
	native_symlink_at:
		do
			let parent @ abi.arg1, value @ abi.t0
			value = -100
			if parent == value then
				parent = dar.AT_FDCWD
			end
			tail_invoke symlinkat
		end
	native_append:
		do
			let command @ abi.arg1, arg @ abi.arg2, result @ abi.ret0
			command = dar.F_GETFL
			arg = 0
			if_arch x86
				mov eax, 0x2000000 | dar.SYS_FCNTL
				syscall
				jc .error
			elseif_arch aarch64
				mov x16, dar.SYS_FCNTL
				svc 0x80
				b.cs .error
			end
			result &= dar.O_APPEND
			if result ~= 0 then
				result = 1
			end
			ret
			.error:
			if_arch x86
				neg rax
			elseif_arch aarch64
				neg x0, x0
			end
			ret
		end
	native_sync_directory:
		do
			let result @ abi.ret0, value @ abi.t0
			frame save abi.lr, align 16
				invoke fsync
			end
			value = -22
			if result == value then
				result = -95
			end
			ret
		end
	end

	region text, align=16
		emit native_text

	if_arch aarch64

		// open_ro(x0=path) -> x0=fd or -errno
		align 4
		open_ro:
			mov x1, x0
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_RDONLY | dar.O_CLOEXEC
			mov x3, 0
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// open_rw_create(x0=path) -> x0=fd or -errno
			align 4
		open_rw_create:
			mov x1, x0
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_RDWR | dar.O_CREAT | dar.O_CLOEXEC
			mov x3, 0x1a4
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// open_write_trunc(x0=path) -> x0=fd or -errno
			align 4
		open_write_trunc:
			mov x1, x0
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_WRCREAT | dar.O_CLOEXEC
			mov x3, 0x1a4
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// close(x0=fd) -> x0=0 or -errno
			align 4
		close:
			mov x16, dar.SYS_CLOSE
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// read(x0=fd, x1=dst, x2=len) -> x0=bytes or -errno
			align 4
		read:
			mov x16, dar.SYS_READ
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// write(x0=fd, x1=src, x2=len) -> x0=bytes or -errno
			align 4
		write:
			mov x16, dar.SYS_WRITE
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// pread(x0=fd, x1=dst, x2=len, x3=offset) -> x0=bytes or -errno
			align 4
		pread:
			mov x16, dar.SYS_PREAD
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// pwrite(x0=fd, x1=src, x2=len, x3=offset) -> x0=bytes or -errno
			align 4
		pwrite:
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

			// ioctl(x0=fd, x1=req, x2=arg) -> x0=result or -errno
			align 4
		ioctl:
			mov x16, dar.SYS_IOCTL
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// open_excl_temp(x0=path_cstr) -> x0=fd or -errno (O_RDWR|O_CREAT|O_EXCL, 0600)
			align 4
		open_excl_temp:
			mov x1, x0
			mov x0, dar.AT_FDCWD
			movi x2, dar.O_RDWR | dar.O_CREAT | dar.O_EXCL
			mov x3, 0x180
			mov x16, dar.SYS_OPENAT
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// stat(x0=path_cstr, x1=buf_144B) -> x0=0 or -errno
			align 4
		stat:
			mov x16, dar.SYS_STAT64
			svc 0x80
			b.cs .err
			ret
		.err:
			neg x0, x0
			ret

			// fstat(x0=fd, x1=buf_144B) -> x0=0 or -errno
			align 4
		fstat:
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

			// handle_size(x0=fd) -> x0=size_bytes or -errno
			align 4
		handle_size:
			frame locals(st: u8[144]), align 16
				add x1, sp, frame.st
				mov x16, dar.SYS_FSTAT64
				svc 0x80
				b.cs .hsz_err
				ldr x0, [sp, frame.st + dar.STAT64_OFF_SIZE]
				b .hsz_done
			.hsz_err:
				neg x0, x0
			.hsz_done:
			end
			ret

			// is_dir(x0=path_cstr) -> x0=1 if directory, 0 otherwise
			align 4
		is_dir:
			frame locals(st: u8[144]), align 16
				add x1, sp, frame.st
				mov x16, dar.SYS_STAT64
				svc 0x80
				b.cs .id_no
				ldrh w0, [sp, frame.st + dar.STAT64_OFF_MODE]
				and w0, w0, dar.S_IFMT
				cmp w0, dar.S_IFDIR
				cset x0, eq
				b .id_done
			.id_no:
				mov x0, 0
			.id_done:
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

			// unmap_file_ro(x0=addr, x1=len) -> x0=0 or -errno
			align 4
		unmap_file_ro:
			cbz x0, .um_zero
			cbz x1, .um_zero
			mov x16, dar.SYS_MUNMAP
			svc 0x80
			b.cs .um_err
			ret
		.um_err:
			neg x0, x0
			ret
		.um_zero:
			mov x0, 0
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

		elseif_arch x86_64

			// open_ro(rdi=path) -> rax=fd or -errno
			align 16
		open_ro:
			mov rsi, rdi
			mov rdi, dar.AT_FDCWD
			mov edx, dar.O_RDONLY | dar.O_CLOEXEC
			xor r10d, r10d
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// open_rw_create(rdi=path) -> rax=fd or -errno
			align 16
		open_rw_create:
			mov rsi, rdi
			mov rdi, dar.AT_FDCWD
			mov edx, dar.O_RDWR | dar.O_CREAT | dar.O_CLOEXEC
			mov r10d, 0x1a4
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// open_write_trunc(rdi=path) -> rax=fd or -errno
			align 16
		open_write_trunc:
			mov rsi, rdi
			mov rdi, dar.AT_FDCWD
			mov edx, dar.O_WRCREAT | dar.O_CLOEXEC
			mov r10d, 0x1a4
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// close(rdi=fd) -> rax=0 or -errno
			align 16
		close:
			mov eax, 0x2000000 | dar.SYS_CLOSE
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// read(rdi=fd, rsi=dst, rdx=len) -> rax=bytes or -errno
			align 16
		read:
			mov eax, 0x2000000 | dar.SYS_READ
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// write(rdi=fd, rsi=src, rdx=len) -> rax=bytes or -errno
			align 16
		write:
			mov eax, 0x2000000 | dar.SYS_WRITE
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// pread(rdi=fd, rsi=dst, rdx=len, rcx=offset) -> rax=bytes or -errno
			align 16
		pread:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_PREAD
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// pwrite(rdi=fd, rsi=src, rdx=len, rcx=offset) -> rax=bytes or -errno
			align 16
		pwrite:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_PWRITE
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// lseek(rdi=fd, rsi=off, rdx=whence) -> rax=new_off or -errno
			align 16
		lseek:
			mov eax, 0x2000000 | dar.SYS_LSEEK
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// ftruncate(rdi=fd, rsi=length) -> rax=0 or -errno
			align 16
		ftruncate:
			mov eax, 0x2000000 | dar.SYS_FTRUNCATE
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// fsync(rdi=fd) -> rax=0 or -errno
			align 16
		fsync:
			mov eax, 0x2000000 | dar.SYS_FSYNC
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// fdatasync(rdi=fd) -> rax=0 or -errno
			align 16
		fdatasync:
			mov eax, 0x2000000 | dar.SYS_FDATASYNC
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// flock(rdi=fd, rsi=op) -> rax=0 or -errno
			align 16
		flock:
			mov eax, 0x2000000 | dar.SYS_FLOCK
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// ioctl(rdi=fd, rsi=req, rdx=arg) -> rax=result or -errno
			align 16
		ioctl:
			mov eax, 0x2000000 | dar.SYS_IOCTL
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// open_excl_temp(rdi=path_cstr) -> rax=fd or -errno (O_RDWR|O_CREAT|O_EXCL, 0600)
			align 16
		open_excl_temp:
			mov rsi, rdi
			mov rdi, dar.AT_FDCWD
			mov edx, dar.O_RDWR | dar.O_CREAT | dar.O_EXCL
			mov r10d, 0x180
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// stat(rdi=path_cstr, rsi=buf_144B) -> rax=0 or -errno
			align 16
		stat:
			mov eax, 0x2000000 | dar.SYS_STAT64
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// fstat(rdi=fd, rsi=buf_144B) -> rax=0 or -errno
			align 16
		fstat:
			mov eax, 0x2000000 | dar.SYS_FSTAT64
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// file_size(rdi=path_cstr) -> rax=size_bytes or -errno
			align 16
		file_size:
			frame locals(st: u8[144]), align 16
				lea rsi, [rsp + frame.st]
				mov eax, 0x2000000 | dar.SYS_STAT64
				syscall
				jc .fsz_err
				mov rax, [rsp + frame.st + dar.STAT64_OFF_SIZE]
				jmp .fsz_done
			.fsz_err:
				neg rax
			.fsz_done:
			end
			ret

			// handle_size(rdi=fd) -> rax=size_bytes or -errno
			align 16
		handle_size:
			frame locals(st: u8[144]), align 16
				lea rsi, [rsp + frame.st]
				mov eax, 0x2000000 | dar.SYS_FSTAT64
				syscall
				jc .hsz_err
				mov rax, [rsp + frame.st + dar.STAT64_OFF_SIZE]
				jmp .hsz_done
			.hsz_err:
				neg rax
			.hsz_done:
			end
			ret

			// is_dir(rdi=path_cstr) -> rax=1 if directory, 0 otherwise
			align 16
		is_dir:
			frame locals(st: u8[144]), align 16
				lea rsi, [rsp + frame.st]
				mov eax, 0x2000000 | dar.SYS_STAT64
				syscall
				jc .id_no
				movzx eax, word [rsp + frame.st + dar.STAT64_OFF_MODE]
				and eax, dar.S_IFMT
				cmp eax, dar.S_IFDIR
				sete al
				movzx eax, al
				jmp .id_done
			.id_no:
				xor eax, eax
			.id_done:
			end
			ret

			// mkdir(rdi=path_cstr, rsi=mode) -> rax=0 or -errno
			align 16
		mkdir:
			mov eax, 0x2000000 | dar.SYS_MKDIR
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// rmdir(rdi=path_cstr) -> rax=0 or -errno
			align 16
		rmdir:
			mov eax, 0x2000000 | dar.SYS_RMDIR
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// unlink(rdi=path_cstr) -> rax=0 or -errno
			align 16
		unlink:
			mov eax, 0x2000000 | dar.SYS_UNLINK
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// rename(rdi=old_path, rsi=new_path) -> rax=0 or -errno
			align 16
		rename:
			mov eax, 0x2000000 | dar.SYS_RENAME
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// openat(rdi=dirfd, rsi=path, rdx=flags, rcx=mode) -> rax=fd or -errno
			align 16
		openat:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_OPENAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// mkdirat(rdi=dirfd, rsi=path, rdx=mode) -> rax=0 or -errno
			align 16
		mkdirat:
			mov eax, 0x2000000 | dar.SYS_MKDIRAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// unlinkat(rdi=dirfd, rsi=path, rdx=flags) -> rax=0 or -errno
			align 16
		unlinkat:
			mov eax, 0x2000000 | dar.SYS_UNLINKAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// renameat(rdi=olddirfd, rsi=oldpath, rdx=newdirfd, rcx=newpath) -> rax=0 or -errno
			align 16
		renameat:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_RENAMEAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// readlinkat(rdi=dirfd, rsi=path, rdx=buf, rcx=bufsiz) -> rax=bytes or -errno
			align 16
		readlinkat:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_READLINKAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// symlinkat(rdi=target, rsi=newdirfd, rdx=linkpath) -> rax=0 or -errno
			align 16
		symlinkat:
			mov eax, 0x2000000 | dar.SYS_SYMLINKAT
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// mkfifo(rdi=path, rsi=mode) -> rax=0 or -errno
			align 16
		mkfifo:
			mov eax, 0x2000000 | dar.SYS_MKFIFO
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// chdir(rdi=path) -> rax=0 or -errno
			align 16
		chdir:
			mov eax, 0x2000000 | dar.SYS_CHDIR
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// getcwd(rdi=buf, rsi=size) -> rax=bytes_written (incl NUL) or -errno
			// Bounces through a 1024-byte stack buffer (XNU F_GETPATH writes up to MAXPATHLEN).
			align 16
		getcwd:
			test rdi, rdi
			jz .gc_einval
			test rsi, rsi
			jz .gc_einval
			frame save rbx, r12, r13, r14, locals(tmp: u8[1024]), align 16
				mov rbx, rdi                    // dst buf
				mov r12, rsi                    // dst cap
				mov rdi, dar.AT_FDCWD
				lea rsi, [rel _dfs_s_dot]
				mov edx, dar.O_RDONLY | dar.O_CLOEXEC
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .gc_open_err
				mov r13, rax                    // dir fd
				mov rdi, r13
				mov esi, dar.F_GETPATH
				lea rdx, [rsp + frame.tmp]
				mov eax, 0x2000000 | dar.SYS_FCNTL
				syscall
				jc .gc_fc_err
				xor r14d, r14d                  // ok
				jmp .gc_close
			.gc_fc_err:
				neg rax
				mov r14, rax
			.gc_close:
				mov rdi, r13
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				test r14, r14
				jnz .gc_ret_err
				lea r8, [rsp + frame.tmp]
				xor ecx, ecx                    // len
			.gc_len_lp:
				cmp rcx, 1024
				jae .gc_erange
				mov al, [r8 + rcx]
				add rcx, 1
				test al, al
				jnz .gc_len_lp
				cmp rcx, r12
				ja .gc_erange
				xor edx, edx
			.gc_cp_lp:
				cmp rdx, rcx
				jae .gc_cp_done
				mov al, [r8 + rdx]
				mov [rbx + rdx], al
				add rdx, 1
				jmp .gc_cp_lp
			.gc_cp_done:
				mov rax, rcx
				jmp .gc_done
			.gc_erange:
				mov rax, -dar.ERANGE
				jmp .gc_done
			.gc_ret_err:
				mov rax, r14
				jmp .gc_done
			.gc_open_err:
				neg rax
			.gc_done:
			end
			ret
		.gc_einval:
			mov rax, -dar.EINVAL
			ret
		_dfs_s_dot:
			byte ".", 0

			// file_exists(rdi=path) -> rax=1 if faccessat(AT_FDCWD, path, 0, 0) == 0, else 0
			align 16
		file_exists:
			mov rsi, rdi
			mov rdi, dar.AT_FDCWD
			xor edx, edx
			xor r10d, r10d
			mov eax, 0x2000000 | dar.SYS_FACCESSAT
			syscall
			setnc al
			movzx eax, al
			ret

			// read_file_buf(rdi=path, rsi=dst, rdx=cap) -> rax=total bytes read or -errno (-ENOSPC if file > cap)
			align 16
		read_file_buf:
			frame save rbx, r12, r13, r14, locals(probe: u8[8]), align 16
				mov r12, rsi                    // dst
				mov r13, rdx                    // cap
				mov rsi, rdi                    // path
				mov rdi, dar.AT_FDCWD
				mov edx, dar.O_RDONLY | dar.O_CLOEXEC
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .rfb_open_err
				mov rbx, rax                    // fd
				xor r14d, r14d                  // total
			.rfb_lp:
				cmp r14, r13
				jae .rfb_probe
				mov rdi, rbx
				lea rsi, [r12 + r14]
				mov rdx, r13
				sub rdx, r14
				mov eax, 0x2000000 | dar.SYS_READ
				syscall
				jc .rfb_rd_err
				test rax, rax
				jz .rfb_close
				add r14, rax
				jmp .rfb_lp
			.rfb_rd_err:
				cmp rax, dar.EINTR
				je .rfb_lp
				neg rax
				mov r14, rax
				jmp .rfb_close
			.rfb_probe:
				mov rdi, rbx
				lea rsi, [rsp + frame.probe]
				mov edx, 1
				mov eax, 0x2000000 | dar.SYS_READ
				syscall
				jc .rfb_pr_err
				test rax, rax
				jz .rfb_close
				mov r14, -dar.ENOSPC
				jmp .rfb_close
			.rfb_pr_err:
				cmp rax, dar.EINTR
				je .rfb_probe
				neg rax
				mov r14, rax
			.rfb_close:
				mov rdi, rbx
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				mov rax, r14
				jmp .rfb_done
			.rfb_open_err:
				neg rax
			.rfb_done:
			end
			ret

			// write_file_all(rdi=path, rsi=src, rdx=len) -> rax=0 or -errno
			align 16
		write_file_all:
			frame save rbx, r12, r13, r14, align 16
				mov r12, rsi                    // cur
				mov r13, rdx                    // rem
				mov rsi, rdi                    // path
				mov rdi, dar.AT_FDCWD
				mov edx, dar.O_WRCREAT | dar.O_CLOEXEC
				mov r10d, 0x1a4
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .wfa_open_err
				mov rbx, rax                    // fd
				xor r14d, r14d                  // err
			.wfa_lp:
				test r13, r13
				jz .wfa_close
				mov rdi, rbx
				mov rsi, r12
				mov rdx, r13
				mov eax, 0x2000000 | dar.SYS_WRITE
				syscall
				jc .wfa_wr_err
				test rax, rax
				jz .wfa_eio
				add r12, rax
				sub r13, rax
				jmp .wfa_lp
			.wfa_eio:
				mov r14, -dar.EIO
				jmp .wfa_close
			.wfa_wr_err:
				cmp rax, dar.EINTR
				je .wfa_lp
				neg rax
				mov r14, rax
			.wfa_close:
				mov rdi, rbx
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				jnc .wfa_cl_ok
				test r14, r14
				jnz .wfa_ret_err
				neg rax
				jmp .wfa_done
			.wfa_cl_ok:
				mov rax, r14
				jmp .wfa_done
			.wfa_ret_err:
				mov rax, r14
				jmp .wfa_done
			.wfa_open_err:
				neg rax
			.wfa_done:
			end
			ret

			// mmap_file_ro(rdi=path, rsi=max_size) -> (rax=addr_or_neg_errno, rdx=size_or_0)
			align 16
		mmap_file_ro:
			frame save rbx, r12, r13, r14, locals(st: u8[dar.STAT64_SIZE]), align 16
				mov r12, rsi                    // max_sz
				xor r13d, r13d                  // out_addr
				xor r14d, r14d                  // out_len
				mov rsi, rdi                    // path
				mov rdi, dar.AT_FDCWD
				mov edx, dar.O_RDONLY | dar.O_CLOEXEC | dar.O_NONBLOCK
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .mfr_open_err
				mov rbx, rax                    // fd

				mov rdi, rbx
				lea rsi, [rsp + frame.st]
				mov eax, 0x2000000 | dar.SYS_FSTAT64
				syscall
				jc .mfr_stat_err

				movzx eax, word [rsp + frame.st + dar.STAT64_OFF_MODE]
				and eax, dar.S_IFMT
				cmp eax, dar.S_IFDIR
				je .mfr_eisdir
				cmp eax, dar.S_IFREG
				jne .mfr_einval

				mov r8, [rsp + frame.st + dar.STAT64_OFF_SIZE]
				test r8, r8
				js .mfr_einval
				jz .mfr_close

				test r12, r12
				jz .mfr_do_map
				cmp r8, r12
				ja .mfr_enospc

			.mfr_do_map:
				mov r14, r8                     // out_len
				xor edi, edi
				mov rsi, r14
				mov edx, dar.PROT_READ
				mov r10d, dar.MAP_PRIVATE
				mov r8, rbx
				xor r9d, r9d
				mov eax, 0x2000000 | dar.SYS_MMAP
				syscall
				jc .mfr_map_err
				mov r13, rax
				jmp .mfr_close
			.mfr_map_err:
				neg rax
				mov r13, rax
				xor r14d, r14d
				jmp .mfr_close
			.mfr_eisdir:
				mov r13, -dar.EISDIR
				jmp .mfr_close
			.mfr_einval:
				mov r13, -dar.EINVAL
				jmp .mfr_close
			.mfr_enospc:
				mov r13, -dar.ENOSPC
				jmp .mfr_close
			.mfr_stat_err:
				neg rax
				mov r13, rax
			.mfr_close:
				mov rdi, rbx
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				mov rax, r13
				mov rdx, r14
				jmp .mfr_done
			.mfr_open_err:
				neg rax
				xor edx, edx
			.mfr_done:
			end
			ret

			// unmap_file_ro(rdi=addr, rsi=len) -> rax=0 or -errno
			align 16
		unmap_file_ro:
			test rdi, rdi
			jz .um_zero
			test rsi, rsi
			jz .um_zero
			mov eax, 0x2000000 | dar.SYS_MUNMAP
			syscall
			jc .um_err
			ret
		.um_err:
			neg rax
			ret
		.um_zero:
			xor eax, eax
			ret

			// getdirentries64(rdi=dir_fd, rsi=buf, rdx=buf_size, rcx=pos_u64_ptr) -> rax=bytes_read (0=EOF) or -errno
			align 16
		getdirentries64:
			mov r10, rcx
			mov eax, 0x2000000 | dar.SYS_GETDIRENTRIES64
			syscall
			jc .err
			ret
		.err:
			neg rax
			ret

			// dir_walk_close(rdi=w)
			align 16
		dir_walk_close:
			test rdi, rdi
			jz .dwc_done
			mov r8, rdi
			mov r9d, [r8 + DirWalker.depth]
			mov r10, [r8 + DirWalker.frames_ptr]
			test r10, r10
			jz .dwc_zero
		.dwc_lp:
			test r9d, r9d
			jz .dwc_zero
			sub r9d, 1
			lea rax, [r9 + r9 * 2]          // idx * 3
			lea rax, [r10 + rax * 8]        // frames_ptr + idx * 24
			movsxd rdi, dword [rax + _DarwinWalkFrame.dirfd]
			test rdi, rdi
			js .dwc_lp
			mov eax, 0x2000000 | dar.SYS_CLOSE
			syscall
			jmp .dwc_lp
		.dwc_zero:
			mov dword [r8 + DirWalker.depth], 0
			mov dword [r8 + DirWalker.dent_pos], 0
			mov dword [r8 + DirWalker.dent_len], 0
		.dwc_done:
			ret

			// dir_walk_init(rdi=w, rsi=root_path, rdx=scratch, rcx=scratch_cap, r8=max_depth) -> rax=0 or -errno
			align 16
		dir_walk_init:
			frame save rbx, r12, r13, r14, locals(dent_cap: u64, path_cap: u64, max_depth: u64, root_len: u64, path_p: u64), align 16
				mov rbx, rdi                    // w
				mov r12, rsi                    // root
				mov r13, rdx                    // scratch
				mov r14, rcx                    // scratch_cap
				mov [rsp + frame.max_depth], r8

				test rbx, rbx
				jz .dwi_einval
				mov qword [rbx + DirWalker.frames_ptr], 0
				mov dword [rbx + DirWalker.depth], 0
				mov dword [rbx + DirWalker.dent_pos], 0
				mov dword [rbx + DirWalker.dent_len], 0

				test r12, r12
				jz .dwi_einval
				test r13, r13
				jz .dwi_einval
				test r8, r8
				jz .dwi_einval

				// Compute root_len (r9) and strip trailing '/' (keeping "/" as len 1)
				xor r9d, r9d
			.dwi_len_lp:
				cmp byte [r12 + r9], 0
				je .dwi_len_done
				add r9, 1
				jmp .dwi_len_lp
			.dwi_len_done:
				test r9, r9
				jz .dwi_einval
			.dwi_trim_lp:
				cmp r9, 1
				jbe .dwi_trim_done
				cmp byte [r12 + r9 - 1], '/'
				jne .dwi_trim_done
				sub r9, 1
				jmp .dwi_trim_lp
			.dwi_trim_done:
				mov [rsp + frame.root_len], r9

				// Align frames_ptr up to 8 bytes inside scratch
				lea rax, [r13 + 7]
				and rax, -8                     // frames_p
				mov r10, rax
				sub r10, r13                    // align_pad
				cmp r10, r14
				jae .dwi_enospc
				cmp r8, 0x05000000
				ja .dwi_enospc

				mov r11, r14
				sub r11, r10                    // rem after pad
				lea rcx, [r8 + r8 * 2]          // max_depth * 3
				shl rcx, 3                      // frames_bytes = max_depth * 24
				cmp rcx, r11
				jae .dwi_enospc
				sub r11, rcx                    // rem after frames
				mov r13, rax                    // frames_p
				lea r14, [r13 + rcx]            // dent_p

				lea rcx, [r9 + 2]               // min path_cap = root_len + 2
				lea rdx, [rcx + 1048]           // min total = path_min + 1048
				cmp r11, rdx
				jb .dwi_enospc

				mov r10, r11
				shr r10, 1                      // dent_cap = rem / 2
				cmp r10, 1048
				jae .dwi_dc_min_ok
				mov r10d, 1048
			.dwi_dc_min_ok:
				cmp r10, 4096
				jbe .dwi_dc_max_ok
				mov r10d, 4096
			.dwi_dc_max_ok:
				mov rdx, r11
				sub rdx, r10                    // path_cap = rem - dent_cap
				cmp rdx, rcx
				jae .dwi_pc_min_ok
				mov rdx, rcx
				mov r10, r11
				sub r10, rdx
			.dwi_pc_min_ok:
				mov eax, 0x7fffffff
				cmp rdx, rax
				cmova rdx, rax
				mov [rsp + frame.dent_cap], r10
				mov [rsp + frame.path_cap], rdx
				lea rsi, [r14 + r10]            // path_p = dent_p + dent_cap
				mov [rsp + frame.path_p], rsi

				// Copy root prefix into path_p
				xor ecx, ecx
			.dwi_cp_lp:
				cmp rcx, r9
				jae .dwi_cp_done
				mov al, [r12 + rcx]
				mov [rsi + rcx], al
				add rcx, 1
				jmp .dwi_cp_lp
			.dwi_cp_done:
				mov byte [rsi + r9], 0

				// Open root directory
				mov rdi, dar.AT_FDCWD
				mov rsi, r12
				mov edx, dar.O_RDONLY | dar.O_DIRECTORY | dar.O_CLOEXEC
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .dwi_open_err

				mov [r13 + _DarwinWalkFrame.dirfd], eax
				mov rax, [rsp + frame.root_len]
				mov [r13 + _DarwinWalkFrame.path_len], eax
				mov qword [r13 + _DarwinWalkFrame.basep], 0
				mov dword [r13 + _DarwinWalkFrame.resume_off], 0
				mov [rbx + DirWalker.frames_ptr], r13
				mov [rbx + DirWalker.dent_buf], r14
				mov rax, [rsp + frame.path_p]
				mov [rbx + DirWalker.path_buf], rax
				mov rax, [rsp + frame.dent_cap]
				mov [rbx + DirWalker.dent_cap], eax
				mov dword [rbx + DirWalker.dent_len], 0
				mov dword [rbx + DirWalker.dent_pos], 0
				mov rax, [rsp + frame.path_cap]
				mov [rbx + DirWalker.path_cap], eax
				mov dword [rbx + DirWalker.depth], 1
				mov rax, [rsp + frame.max_depth]
				mov [rbx + DirWalker.max_depth], eax
				xor eax, eax
				jmp .dwi_done
			.dwi_open_err:
				neg rax
				jmp .dwi_done
			.dwi_enospc:
				mov rax, -dar.ENOSPC
				jmp .dwi_done
			.dwi_einval:
				mov rax, -dar.EINVAL
			.dwi_done:
			end
			ret

			// dir_walk_next(rdi=w, rsi=out) -> rax=1 (entry), 0 (done), or <0 (-errno)
			align 16
		dir_walk_next:
			frame save rbx, r12, r13, r14, locals(cur_depth: u64, dtype: u64, d_ino: u64, name_ptr: u64, full_len: u64, basep: u64, saved_resume: u64, prefix_len: u64), align 16
				mov rbx, rdi                    // w
				mov r12, rsi                    // out
				test rbx, rbx
				jz .dwn_einval
				test r12, r12
				jz .dwn_einval

			.dwn_loop:
				mov eax, [rbx + DirWalker.depth]
				test eax, eax
				jz .dwn_eof
				mov [rsp + frame.cur_depth], rax
				sub rax, 1
				lea rax, [rax + rax * 2]        // (depth - 1) * 3
				mov rdx, [rbx + DirWalker.frames_ptr]
				lea r14, [rdx + rax * 8]        // cur_frame_ptr (frames_ptr + idx * 24)
				movsxd r13, dword [r14 + _DarwinWalkFrame.dirfd]
				mov eax, [r14 + _DarwinWalkFrame.path_len]
				mov [rsp + frame.prefix_len], rax

				mov ecx, [rbx + DirWalker.dent_pos]
				mov edx, [rbx + DirWalker.dent_len]
				cmp ecx, edx
				jb .dwn_parse

				// Refill: if resuming a parent frame mid-block, seek back to saved basep first
				mov eax, [r14 + _DarwinWalkFrame.resume_off]
				mov [rsp + frame.saved_resume], rax
				test eax, eax
				jz .dwn_refill
				mov dword [r14 + _DarwinWalkFrame.resume_off], 0
				mov rdi, r13
				mov rsi, [r14 + _DarwinWalkFrame.basep]
				xor edx, edx                    // dar.SEEK_SET (0)
				mov eax, 0x2000000 | dar.SYS_LSEEK
				syscall

			.dwn_refill:
				mov qword [rsp + frame.basep], 0
				mov rdi, r13
				mov rsi, [rbx + DirWalker.dent_buf]
				mov edx, [rbx + DirWalker.dent_cap]
				lea r10, [rsp + frame.basep]
				mov eax, 0x2000000 | dar.SYS_GETDIRENTRIES64
				syscall
				jc .dwn_gd_err
				test rax, rax
				jz .dwn_pop
				mov r8, [rsp + frame.basep]
				mov [r14 + _DarwinWalkFrame.basep], r8
				mov [rbx + DirWalker.dent_len], eax
				mov rcx, [rsp + frame.saved_resume]
				cmp rcx, rax
				jb .dwn_res_ok
				mov [rbx + DirWalker.dent_pos], eax
				jmp .dwn_loop
			.dwn_res_ok:
				mov [rbx + DirWalker.dent_pos], ecx
				mov edx, eax
				jmp .dwn_parse

			.dwn_gd_err:
				cmp rax, dar.EINTR
				je .dwn_refill
				neg rax
				mov [rsp + frame.full_len], rax
				mov rdi, rbx
				call dir_walk_close
				mov rax, [rsp + frame.full_len]
				jmp .dwn_done

			.dwn_pop:
				mov rdi, r13
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				mov rax, [rsp + frame.cur_depth]
				sub rax, 1
				mov [rbx + DirWalker.depth], eax
				mov dword [rbx + DirWalker.dent_pos], 0
				mov dword [rbx + DirWalker.dent_len], 0
				jmp .dwn_loop

			.dwn_parse:
				// Validate remaining bytes >= 22 (DIRENT64_OFF_NAME + 1) and d_reclen in [22, rem]
				mov r8d, edx
				sub r8d, ecx                    // rem = dent_len - dent_pos
				cmp r8d, 22
				jae .dwn_hdr_ok
				mov [rbx + DirWalker.dent_pos], edx
				jmp .dwn_loop
			.dwn_hdr_ok:
				mov r9, [rbx + DirWalker.dent_buf]
				add r9, rcx
				movzx r10d, word [r9 + dar.DIRENT64_OFF_RECLEN]
				cmp r10d, 22
				jb .dwn_bad_rec
				cmp r10d, r8d
				jbe .dwn_rec_ok
			.dwn_bad_rec:
				mov [rbx + DirWalker.dent_pos], edx
				jmp .dwn_loop
			.dwn_rec_ok:
				add ecx, r10d
				mov [rbx + DirWalker.dent_pos], ecx

				// Skip deleted/whiteout entries (d_ino == 0)
				mov rax, [r9 + dar.DIRENT64_OFF_INO]
				test rax, rax
				jz .dwn_loop
				mov [rsp + frame.d_ino], rax
				movzx eax, byte [r9 + dar.DIRENT64_OFF_TYPE]
				mov [rsp + frame.dtype], rax
				lea rsi, [r9 + dar.DIRENT64_OFF_NAME]
				mov [rsp + frame.name_ptr], rsi

				// Skip "." and ".."
				cmp byte [rsi], '.'
				jne .dwn_name_len
				cmp byte [rsi + 1], 0
				je .dwn_loop
				cmp byte [rsi + 1], '.'
				jne .dwn_name_len
				cmp byte [rsi + 2], 0
				je .dwn_loop

			.dwn_name_len:
				xor ecx, ecx
			.dwn_nl_lp:
				cmp byte [rsi + rcx], 0
				je .dwn_nl_done
				add rcx, 1
				jmp .dwn_nl_lp
			.dwn_nl_done:
				mov r8, [rbx + DirWalker.path_buf]
				mov r9d, [rbx + DirWalker.path_cap]
				mov r10, [rsp + frame.prefix_len]
				mov r11d, 1                     // need_slash
				cmp r10, 1
				jne .dwn_calc_full
				cmp byte [r8], '/'
				jne .dwn_calc_full
				xor r11d, r11d
			.dwn_calc_full:
				lea rdx, [r10 + r11]
				add rdx, rcx                    // full_len
				mov [rsp + frame.full_len], rdx
				lea rax, [rdx + 1]
				cmp rax, r9
				jbe .dwn_build_path
				mov rdi, rbx
				call dir_walk_close
				mov rax, -dar.ENAMETOOLONG
				jmp .dwn_done

			.dwn_build_path:
				test r11, r11
				jz .dwn_cp_nm_init
				mov byte [r8 + r10], '/'
				add r10, 1
			.dwn_cp_nm_init:
				xor r9d, r9d
			.dwn_cp_nm:
				cmp r9, rcx
				jae .dwn_cp_nm_done
				mov al, [rsi + r9]
				mov [r8 + r10], al
				add r9, 1
				add r10, 1
				jmp .dwn_cp_nm
			.dwn_cp_nm_done:
				mov byte [r8 + r10], 0

				// Fill DirWalkEntry *out
				mov [r12 + DirWalkEntry.path_ptr], r8
				mov [r12 + DirWalkEntry.path_len], edx
				mov rax, [rsp + frame.dtype]
				mov [r12 + DirWalkEntry.d_type], al
				mov rcx, [rsp + frame.cur_depth]
				lea rdx, [rcx - 1]
				mov [r12 + DirWalkEntry.depth], dl
				mov word [r12 + DirWalkEntry._pad], 0
				mov rdx, [rsp + frame.d_ino]
				mov [r12 + DirWalkEntry.d_ino], rdx

				// Descend if (dtype == DT_DIR || dtype == DT_UNKNOWN) && cur_depth < max_depth
				mov edx, [rbx + DirWalker.max_depth]
				cmp rcx, rdx
				jae .dwn_ret1
				cmp rax, dar.DT_DIR
				je .dwn_try_desc
				test rax, rax
				jnz .dwn_ret1

			.dwn_try_desc:
				mov rdi, r13
				mov rsi, [rsp + frame.name_ptr]
				mov edx, dar.O_RDONLY | dar.O_DIRECTORY | dar.O_NOFOLLOW | dar.O_CLOEXEC
				xor r10d, r10d
				mov eax, 0x2000000 | dar.SYS_OPENAT
				syscall
				jc .dwn_desc_err

				mov r13, rax                    // child_fd
				mov rax, [rsp + frame.dtype]
				test rax, rax
				jnz .dwn_save_resume
				mov byte [r12 + DirWalkEntry.d_type], dar.DT_DIR
			.dwn_save_resume:
				mov eax, [rbx + DirWalker.dent_pos]
				mov ecx, [rbx + DirWalker.dent_len]
				cmp eax, ecx
				jae .dwn_no_resume
				mov [r14 + _DarwinWalkFrame.resume_off], eax
				jmp .dwn_push
			.dwn_no_resume:
				mov dword [r14 + _DarwinWalkFrame.resume_off], 0
			.dwn_push:
				mov dword [rbx + DirWalker.dent_pos], 0
				mov dword [rbx + DirWalker.dent_len], 0
				mov rax, [rsp + frame.cur_depth]
				lea rcx, [rax + rax * 2]        // cur_depth * 3
				mov rdx, [rbx + DirWalker.frames_ptr]
				lea rcx, [rdx + rcx * 8]        // child_frame = frames_ptr + cur_depth * 24
				mov [rcx + _DarwinWalkFrame.dirfd], r13d
				mov rdx, [rsp + frame.full_len]
				mov [rcx + _DarwinWalkFrame.path_len], edx
				mov qword [rcx + _DarwinWalkFrame.basep], 0
				mov dword [rcx + _DarwinWalkFrame.resume_off], 0
				add rax, 1
				mov [rbx + DirWalker.depth], eax
				jmp .dwn_ret1

			.dwn_desc_err:
				mov rcx, [rsp + frame.dtype]
				test rcx, rcx
				jnz .dwn_ret1
				cmp rax, dar.ELOOP
				jne .dwn_ret1
				mov byte [r12 + DirWalkEntry.d_type], dar.DT_LNK

			.dwn_ret1:
				mov eax, 1
				jmp .dwn_done
			.dwn_eof:
				xor eax, eax
				jmp .dwn_done
			.dwn_einval:
				mov rax, -dar.EINVAL
			.dwn_done:
			end
			ret

		else
			assert 0
	end

	end

end
