// std/os/linux_fs.asm — Layer 2: Portable Dual-Arch Linux File & Directory I/O
// Dependencies: Layer 0 (std/abi/linux.asm)
// Regions: text (0 bytes emitted on import)

module_version 1, 0, 0

import "../abi/linux.asm" as sys
import "file_metadata.asm" as meta

if_arch aarch64
	_SYS_MKNODAT   = 33
	_SYS_SYMLINKAT = 36
elseif_arch x86
	_SYS_MKNODAT   = 259
	_SYS_SYMLINKAT = 266
end
_S_IFIFO    = 0x1000
_STATX_TYPE = 0x1
_STATX_SIZE = 0x200

alias exists = file_exists
alias remove = unlink
alias delete = unlink

// ---- Linux struct linux_dirent64 header (19 bytes; d_name follows at offset 19) ----
// Layout is identical on x86-64 and AArch64.
struct LinuxDirent64
	d_ino:    u64               // +0
	d_off:    i64               // +8
	d_reclen: u16               // +16
	d_type:   u8                // +18
end
assert LinuxDirent64.d_ino == 0
assert LinuxDirent64.d_off == 8
assert LinuxDirent64.d_reclen == 16
assert LinuxDirent64.d_type == 18
assert LinuxDirent64.SIZE == 19

// ---- Pull-based Bounded Iterative DirWalker Structs ----
struct DirWalkFrame, layout=c
	dirfd:    i32               // +0
	path_len: u32               // +4
end
assert DirWalkFrame.SIZE == 8
assert DirWalkFrame.dirfd == 0
assert DirWalkFrame.path_len == 4

struct DirWalkEntry, layout=c
	path_ptr: u64               // +0  (NUL-terminated path in walker.path_buf)
	path_len: u32               // +8  (bytes excluding NUL)
	d_type:   u8                // +12 (DT_*)
	depth:    u8                // +13 (0 = immediate child of root)
	_pad:     u16               // +14
	d_ino:    u64               // +16
end
assert DirWalkEntry.SIZE == 24
assert DirWalkEntry.path_ptr == 0
assert DirWalkEntry.path_len == 8
assert DirWalkEntry.d_type == 12
assert DirWalkEntry.depth == 13
assert DirWalkEntry.d_ino == 16

struct DirWalker, layout=c
	frames_ptr: u64             // +0
	dent_buf:   u64             // +8
	path_buf:   u64             // +16
	dent_cap:   u32             // +24
	dent_len:   u32             // +28
	dent_pos:   u32             // +32
	path_cap:   u32             // +36
	depth:      u32             // +40 (0 = done/closed, >= 1 = active frames)
	max_depth:  u32             // +44 (max frames >= 1; e.g. 1 = root only, 2 = root + 1 subdir level)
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

// ---- Routine Contracts ----

// hydro: function open_ro(path: *const u8): i64
contract open_ro
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function open_rw_create(path: *const u8): i64
contract open_rw_create
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function open_write_trunc(path: *const u8): i64
contract open_write_trunc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function close(handle: i64): i64
contract close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function read(handle: i64, dst: *u8, len: usize): isize
contract read
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function write(handle: i64, src: *const u8, len: usize): isize
contract write
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function pread(handle: i64, dst: *u8, len: usize, offset: u64): isize
contract pread
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function pwrite(handle: i64, src: *const u8, len: usize, offset: u64): isize
contract pwrite
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function lseek(handle: i64, offset: i64, whence: u32): i64
contract lseek
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function fsync(handle: i64): i64
contract fsync
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function fdatasync(handle: i64): i64
contract fdatasync
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getdents64(fd: i32, buf: *u8, len: usize): isize
contract getdents64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function mkdirat(dirfd: i32, path: *const u8, mode: u32): i32
contract mkdirat
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function unlinkat(dirfd: i32, path: *const u8, flags: i32): i32
contract unlinkat
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function renameat2(olddirfd: i32, oldpath: *const u8, newdirfd: i32, newpath: *const u8, flags: u32): i32
contract renameat2
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function getcwd(buf: *u8, size: usize): isize
contract getcwd
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function chdir(path: *const u8): i64
contract chdir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function pipe2(fds: *i32, flags: i32): i32
contract pipe2
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function readlinkat(dirfd: i32, path: *const u8, buf: *u8, bufsiz: usize): isize
contract readlinkat
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function openat2(dirfd: i32, path: *const u8, how: *const OpenHow, size: usize): i32
contract openat2
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function flock(handle: i64, op: u32): i64
contract flock
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function ioctl(fd: i64, req: i64, arg: u64): i64
contract ioctl
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function open_excl_temp(path_cstr: *const u8): i64
contract open_excl_temp
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function auxv_get(envp: **const u8, tag: u64): (u64, u64)
contract auxv_get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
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
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function read_file_jailed_buf(root_fd: i32, rel_path: *const u8, dst: *u8, cap: usize): isize
contract read_file_jailed_buf
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 256
	stack_net 0
end

// hydro: function read_file_jailed(root_fd: i32, rel_path: *const u8, max_bytes: usize): (i64, u64)
contract read_file_jailed
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
	stack_max 256
	stack_net 0
end

// hydro: function write_file_jailed(root_fd: i32, rel_path: *const u8, src: *const u8, len: usize): isize
contract write_file_jailed
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 128
	stack_net 0
end

// hydro: function read_file_jailed_slice(root_fd: i32, rel_ptr: *const u8, rel_len: usize, dst: *u8, cap: usize): isize
contract read_file_jailed_slice
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 4608
	stack_net 0
end

// hydro: function write_file_jailed_slice(root_fd: i32, rel_ptr: *const u8, rel_len: usize, src: *const u8, len: usize): isize
contract write_file_jailed_slice
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 4608
	stack_net 0
end

// hydro: function write_file_all(path: *const u8, src: *const u8, len: usize): i64
contract write_file_all
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function mmap_file_ro(path: *const u8, max_size: usize): (i64, u64)
contract mmap_file_ro
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
	stack_max 208
	stack_net 0
end

// hydro: function unmap_file_ro(addr: u64, len: usize): i64
contract unmap_file_ro
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function dir_walk_close(w: *DirWalker)
contract dir_walk_close
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

// hydro: function dir_walk_init(w: *DirWalker, root_path: *const u8, scratch: *u8, scratch_cap: usize, max_depth: usize): i64
contract dir_walk_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
	stack_max 96
	stack_net 0
end

// hydro: function dir_walk_next(w: *DirWalker, out: *DirWalkEntry): i64
contract dir_walk_next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
	stack_max 160
	stack_net 0
end

// hydro: function openat(dirfd: i32, path: *const u8, flags: i32, mode: u32): i32
contract openat
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function ftruncate(handle: i64, size: u64): i64
contract ftruncate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function file_size(path: *const u8): i64
contract file_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 272
	stack_net 0
end

// hydro: function handle_size(handle: i64): i64
contract handle_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.syscall_clobbers, flags
	stack_max 160
	stack_net 0
end

// hydro: function is_dir(path: *const u8): i64
contract is_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 272
	stack_net 0
end

// hydro: function mkdir(path: *const u8, mode: u32): i64
contract mkdir
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function rmdir(path: *const u8): i64
contract rmdir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function unlink(path: *const u8): i64
contract unlink
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function rename(old_path: *const u8, new_path: *const u8): i64
contract rename
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function renameat(olddirfd: i32, oldpath: *const u8, newdirfd: i32, newpath: *const u8): i32
contract renameat
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function symlinkat(target: *const u8, newdirfd: i32, linkpath: *const u8): i32
contract symlinkat
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

// hydro: function mkfifo(path: *const u8, mode: u32): i32
contract mkfifo
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract native_open
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
contract native_info
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 160
	stack_net 0
end
// hydro: function native_stat_at(parent: i64, path: *const u8, flags: u64, out: *meta.FileMetadata): i64
contract native_stat_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 160
	stack_net 0
end
// hydro: function native_fstat(handle: i64, out: *meta.FileMetadata): i64
contract native_fstat
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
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
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

region native_text, exec, align=16
native_open:
	do
		let parent @ abi.arg0, name @ abi.arg1, mode @ abi.arg2, a3 @ abi.arg3, options @ abi.t0, permission @ abi.t1, result @ abi.ret0
		options = -100
		if parent == options then
			parent = sys.AT_FDCWD
		end
		movi @options, sys.O_RDWR | sys.O_CLOEXEC | sys.O_NOFOLLOW
		permission = 0
		if mode == 1 then
			options |= sys.O_CREAT | sys.O_EXCL
			permission = 384
		elseif mode == 2 then
			movi @options, sys.O_RDONLY | sys.O_CLOEXEC | sys.O_DIRECTORY | sys.O_NOFOLLOW
		end
		mode := options
		if_arch x86
			mov r10, @permission
		elseif_arch aarch64
			mov @a3, @permission
		end
		sys_trap sys.SYS_OPENAT
		ret
	end
native_info:
	do
		let handle @ abi.arg0, out @ abi.arg1, result @ abi.ret0, value @ abi.t0, kind @ abi.t1
		frame save abi.lr, abi.s0, locals(st: sys.LinuxStat), align 16
			let saved @ abi.s0
			saved := out
			addr_stack @out, frame.st
			sys_trap sys.SYS_FSTAT
			if result ~= 0 then
				goto .done
			end
			value = mem32[stack + frame.st + sys.LinuxStat.st_mode]
			value &= sys.S_IFMT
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
			value = mem64[stack + frame.st + sys.LinuxStat.st_size]
			mem64[saved + 8] = value
			value = mem64[stack + frame.st + sys.LinuxStat.st_dev]
			mem64[saved + 16] = value
			value = mem64[stack + frame.st + sys.LinuxStat.st_ino]
			mem64[saved + 24] = value
			result = 0
			.done:
		end
		ret
	end
native_stat_at:
	do
		let parent @ abi.arg0, path @ abi.arg1, options @ abi.arg2, out @ abi.arg3, value @ abi.t0, result @ abi.ret0, saved @ abi.s0
		frame save abi.lr, abi.s0, locals(st: sys.LinuxStat), align 16
			saved := out
			value = 0
			if options == 1 then
				value = sys.AT_SYMLINK_NOFOLLOW
			end
			addr_stack @options, frame.st
			if_arch x86
			elseif_arch aarch64
				mov @out, @value
			end
			sys_trap sys.SYS_NEWFSTATAT
			if result <s 0 then
				goto .done
			end
			addr_stack @parent, frame.st
			path := saved
			invoke _metadata_from_stat
			result = 0
			.done:
		end
		ret
	end
native_fstat:
	do
		let handle @ abi.arg0, out @ abi.arg1, result @ abi.ret0, saved @ abi.s0
		frame save abi.lr, abi.s0, locals(st: sys.LinuxStat), align 16
			saved := out
			addr_stack @out, frame.st
			sys_trap sys.SYS_FSTAT
			if result <s 0 then
				goto .done
			end
			addr_stack @handle, frame.st
			out := saved
			invoke _metadata_from_stat
			result = 0
			.done:
		end
		ret
	end
_metadata_from_stat:
	do
		let st @ abi.arg0, out @ abi.arg1, value @ abi.t0, kind @ abi.t1
		value = mem32[st + sys.LinuxStat.st_mode]
		mem64[out + meta.FileMetadata.mode] = value
		value &= sys.S_IFMT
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
		value = mem64[st + sys.LinuxStat.st_size]
		mem64[out + meta.FileMetadata.size] = value
		value = mem64[st + sys.LinuxStat.st_dev]
		mem64[out + meta.FileMetadata.device] = value
		value = mem64[st + sys.LinuxStat.st_ino]
		mem64[out + meta.FileMetadata.inode] = value
		if_arch x86
			mov @value, qword [@st + sys.LinuxStat.st_nlink]
		elseif_arch aarch64
			ldr w9, [@st, sys.LinuxStat.st_nlink]
		end
		mem64[out + meta.FileMetadata.nlink] = value
		value = mem32[st + sys.LinuxStat.st_uid]
		mem64[out + meta.FileMetadata.uid] = value
		value = mem32[st + sys.LinuxStat.st_gid]
		mem64[out + meta.FileMetadata.gid] = value
		value = mem64[st + sys.LinuxStat.st_atime]
		mem64[out + meta.FileMetadata.atime] = value
		value = mem64[st + sys.LinuxStat.st_atime_nsec]
		mem64[out + meta.FileMetadata.atime_ns] = value
		value = mem64[st + sys.LinuxStat.st_mtime]
		mem64[out + meta.FileMetadata.mtime] = value
		value = mem64[st + sys.LinuxStat.st_mtime_nsec]
		mem64[out + meta.FileMetadata.mtime_ns] = value
		value = mem64[st + sys.LinuxStat.st_ctime]
		mem64[out + meta.FileMetadata.ctime] = value
		value = mem64[st + sys.LinuxStat.st_ctime_nsec]
		mem64[out + meta.FileMetadata.ctime_ns] = value
		ret
	end
native_readlink_at:
	do
		let capacity @ abi.arg3, limit @ abi.s0, result @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			limit := capacity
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
		tail_invoke symlinkat
	end
native_append:
	do
		let command @ abi.arg1, arg @ abi.arg2, result @ abi.ret0
		command = sys.F_GETFL
		arg = 0
		sys_trap sys.SYS_FCNTL
		if result <s 0 then
			ret
		end
		result &= sys.O_APPEND
		if result ~= 0 then
			result = 1
		end
		ret
	end
native_sync_directory:
	do
		let result @ abi.ret0, value @ abi.t0
		sys_trap sys.SYS_FSYNC
		value = -22
		if result == value then
			result = -95
		end
		ret
	end
end

region text
	emit native_text

align 4
// open_ro(arg0=path) -> ret0=fd or -errno
open_ro:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a1 = a0
		a0 = sys.AT_FDCWD
		movi @a2, sys.O_RDONLY | sys.O_CLOEXEC
		if_arch x86
			xor r10d, r10d
		elseif_arch aarch64
			mov @a3, 0
		end
		sys_trap sys.SYS_OPENAT
		ret
	end

// open_rw_create(arg0=path) -> ret0=fd or -errno
open_rw_create:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a1 = a0
		a0 = sys.AT_FDCWD
		movi @a2, sys.O_RDWR | sys.O_CREAT | sys.O_CLOEXEC
		if_arch x86
			mov r10d, 0x1a4
		elseif_arch aarch64
			mov @a3, 0x1a4
		end
		sys_trap sys.SYS_OPENAT
		ret
	end

// open_write_trunc(arg0=path) -> ret0=fd or -errno
open_write_trunc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a1 = a0
		a0 = sys.AT_FDCWD
		movi @a2, sys.O_WRCREAT | sys.O_CLOEXEC
		if_arch x86
			mov r10d, 0x1a4
		elseif_arch aarch64
			mov @a3, 0x1a4
		end
		sys_trap sys.SYS_OPENAT
		ret
	end

// close(arg0=fd) -> ret0=0 or -errno
close:
	do
		sys_trap sys.SYS_CLOSE
		ret
	end

// read(arg0=fd, arg1=dst, arg2=len) -> ret0=bytes read or -errno
read:
	do
		sys_trap sys.SYS_READ
		ret
	end

// write(arg0=fd, arg1=src, arg2=len) -> ret0=bytes written or -errno
write:
	do
		sys_trap sys.SYS_WRITE
		ret
	end

// pread(arg0=fd, arg1=dst, arg2=len, arg3=off) -> ret0=bytes read or -errno
pread:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_PREAD64
		ret
	end

// pwrite(arg0=fd, arg1=src, arg2=len, arg3=off) -> ret0=bytes written or -errno
pwrite:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_PWRITE64
		ret
	end

// lseek(arg0=fd, arg1=off, arg2=whence) -> ret0=new offset or -errno
lseek:
	do
		sys_trap sys.SYS_LSEEK
		ret
	end

// fsync(arg0=fd) -> ret0=0 or -errno
fsync:
	do
		sys_trap sys.SYS_FSYNC
		ret
	end

// fdatasync(arg0=fd) -> ret0=0 or -errno
fdatasync:
	do
		sys_trap sys.SYS_FDATASYNC
		ret
	end

// getdents64(arg0=fd, arg1=buf, arg2=len) -> ret0=bytes read or -errno
getdents64:
	do
		sys_trap sys.SYS_GETDENTS64
		ret
	end

// mkdirat(arg0=dirfd, arg1=path, arg2=mode) -> ret0=0 or -errno
mkdirat:
	do
		sys_trap sys.SYS_MKDIRAT
		ret
	end

// unlinkat(arg0=dirfd, arg1=path, arg2=flags) -> ret0=0 or -errno
unlinkat:
	do
		sys_trap sys.SYS_UNLINKAT
		ret
	end

// renameat2(arg0=olddirfd, arg1=oldpath, arg2=newdirfd, arg3=newpath, arg4=flags) -> ret0=0 or -errno
renameat2:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_RENAMEAT2
		ret
	end

// getcwd(arg0=buf, arg1=size) -> ret0=bytes written (incl NUL) or -errno
getcwd:
	do
		sys_trap sys.SYS_GETCWD
		ret
	end

// chdir(arg0=path) -> ret0=0 or -errno
chdir:
	do
		sys_trap sys.SYS_CHDIR
		ret
	end

// pipe2(arg0=fds, arg1=flags) -> ret0=0 or -errno
pipe2:
	do
		sys_trap sys.SYS_PIPE2
		ret
	end

// readlinkat(arg0=dirfd, arg1=path, arg2=buf, arg3=bufsiz) -> ret0=bytes placed or -errno
readlinkat:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_READLINKAT
		ret
	end

// openat2(arg0=dirfd, arg1=path, arg2=how, arg3=size) -> ret0=fd or -errno
openat2:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_OPENAT2
		ret
	end

// flock(arg0=fd, arg1=op) -> ret0=0 or -errno
flock:
	do
		sys_trap sys.SYS_FLOCK
		ret
	end

// ioctl(arg0=fd, arg1=req, arg2=arg) -> ret0=result or -errno
ioctl:
	do
		sys_trap sys.SYS_IOCTL
		ret
	end

// open_excl_temp(arg0=path_cstr) -> ret0=fd or -errno (O_RDWR|O_CREAT|O_EXCL, 0600)
open_excl_temp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a1 = a0
		a0 = sys.AT_FDCWD
		movi @a2, sys.O_RDWR | sys.O_CREAT | sys.O_EXCL
		if_arch x86
			mov r10d, 0x180
		elseif_arch aarch64
			mov @a3, 0x180
		end
		sys_trap sys.SYS_OPENAT
		ret
	end

// auxv_get(arg0=envp, arg1=tag) -> (ret0=val, ret1=ok)
// Walks past NULL-terminated Linux startup envp into ELF64 auxiliary vector.
// Returns (a_val, 1) on match (even when a_val == 0); returns (0, 0) if absent,
// envp == NULL, or tag == AT_NULL.
auxv_get:
	do
		let cur @ abi.arg0, tag @ abi.arg1, entry @ abi.t0
		let val @ abi.ret0, ok @ abi.ret1
		if cur ~= 0 then
			if tag ~= sys.AT_NULL then
				repeat
					entry = mem64[cur]
					cur += 8
				until entry == 0
				entry = mem64[cur + sys.Elf64Auxv.a_type]
				while entry ~= sys.AT_NULL do
					if entry == tag then
						val = mem64[cur + sys.Elf64Auxv.a_val]
						ok = 1
						ret
					end
					cur += sys.Elf64Auxv.SIZE
					entry = mem64[cur + sys.Elf64Auxv.a_type]
				end
			end
		end
		val = 0
		ok = 0
		ret
	end

// file_exists(arg0=path) -> ret0=1 if faccessat(AT_FDCWD, path, 0, 0) == 0, else 0
file_exists:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		a1 = a0
		a0 = sys.AT_FDCWD
		a2 = 0
		if_arch x86
			xor r10d, r10d
		elseif_arch aarch64
			mov @a3, 0
		end
		sys_trap sys.SYS_FACCESSAT
		if res == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

// read_file_buf(arg0=path, arg1=dst, arg2=cap) -> ret0=total bytes read or -errno (-ENOSPC if file > cap)
read_file_buf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let neg_eintr @ abi.arg4, res @ abi.ret0
		let fd @ abi.s0, dst @ abi.s1, cap @ abi.s2, total @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(probe: u8[8]), align 16
			dst = a1
			cap = a2
			a1 = a0
			a0 = sys.AT_FDCWD
			a2 = sys.O_RDONLY
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_OPENAT
			if res >=s 0 then
				fd = res
				total = 0
				neg_eintr = -sys.EINTR
				while total <u cap do
					a0 = fd
					a1 = dst
					a1 += total
					a2 = cap
					a2 -= total
					sys_trap sys.SYS_READ
					if res >s 0 then
						total += res
					elseif res == 0 then
						break
					else
						if res ~= neg_eintr then
							total = res
							break
						end
					end
				end
				// If buffer filled to exact cap, probe 1 byte to detect truncation (> cap -> -ENOSPC)
				if total == cap then
					repeat
						a0 = fd
						addr_stack @a1, frame.probe
						a2 = 1
						sys_trap sys.SYS_READ
					until res ~= neg_eintr
					if res >s 0 then
						total = -sys.ENOSPC
					elseif res <s 0 then
						total = res
					end
				end
				a0 = fd
				sys_trap sys.SYS_CLOSE
				res = total
			end
		end
		ret
	end

// read_file_jailed_buf(arg0=root_fd, arg1=rel_path, arg2=dst, arg3=cap) -> ret0=bytes read or -errno
// Opens rel_path confined strictly beneath root_fd via openat2(O_RDONLY|O_CLOEXEC,
// RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS), verifies regular file via fstat
// (-EISDIR for directories, -EINVAL for non-regular), enforces st_size <= cap (-EFBIG),
// reads until EOF (retrying -EINTR; > cap before EOF -> -EFBIG), and always closes fd.
read_file_jailed_buf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let neg_eintr @ abi.arg4, t0 @ abi.t0, res @ abi.ret0
		let fd @ abi.s0, dst @ abi.s1, cap @ abi.s2, total @ abi.s3

		if a1 == 0 then
			res = -sys.EINVAL
			ret
		end
		if a3 ~= 0 then
			if a2 == 0 then
				res = -sys.EINVAL
				ret
			end
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(how: sys.OpenHow, st: sys.LinuxStat, probe: u8[8]), align 16
			dst = a2
			cap = a3

			movi @t0, sys.O_RDONLY | sys.O_CLOEXEC | sys.O_NONBLOCK
			mem64[stack + frame.how + sys.OpenHow.flags] = t0
			t0 = 0
			mem64[stack + frame.how + sys.OpenHow.mode] = t0
			movi @t0, sys.RESOLVE_BENEATH | sys.RESOLVE_NO_SYMLINKS | sys.RESOLVE_NO_MAGICLINKS
			mem64[stack + frame.how + sys.OpenHow.resolve] = t0

			addr_stack @a2, frame.how
			if_arch x86
				mov r10d, sys.OpenHow.SIZE
			elseif_arch aarch64
				mov @a3, sys.OpenHow.SIZE
			end
			sys_trap sys.SYS_OPENAT2
			if res >=s 0 then
				fd = res
				a0 = fd
				addr_stack @a1, frame.st
				sys_trap sys.SYS_FSTAT
				if res <s 0 then
					total = res
				else
					a0 = mem32[stack + frame.st + sys.LinuxStat.st_mode]
					movi @a1, sys.S_IFMT
					a0 &= a1
					movi @a1, sys.S_IFDIR
					if a0 == a1 then
						total = -sys.EISDIR
					else
						movi @a1, sys.S_IFREG
						if a0 ~= a1 then
							total = -sys.EINVAL
						else
							a2 = mem64[stack + frame.st + sys.LinuxStat.st_size]
							if a2 <s 0 then
								total = -sys.EINVAL
							elseif a2 >u cap then
								total = -sys.EFBIG
							else
								total = 0
								neg_eintr = -sys.EINTR
								while total <u cap do
									a0 = fd
									a1 = dst
									a1 += total
									a2 = cap
									a2 -= total
									sys_trap sys.SYS_READ
									if res >s 0 then
										total += res
									elseif res == 0 then
										break
									else
										if res ~= neg_eintr then
											total = res
											break
										end
									end
								end
								// If buffer filled to exact cap, probe 1 byte to detect file > cap -> -EFBIG
								if total == cap then
									repeat
										a0 = fd
										addr_stack @a1, frame.probe
										a2 = 1
										sys_trap sys.SYS_READ
									until res ~= neg_eintr
									if res >s 0 then
										total = -sys.EFBIG
									elseif res <s 0 then
										total = res
									end
								end
							end
						end
					end
				end
				a0 = fd
				sys_trap sys.SYS_CLOSE
				res = total
			end
		end
		ret
	end

// read_file_jailed(arg0=root_fd, arg1=rel_path, arg2=max_bytes) -> (ret0=buf_or_neg_errno, ret1=len)
// Opens rel_path confined strictly beneath root_fd via openat2(O_RDONLY|O_CLOEXEC,
// RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS), verifies regular file via fstat
// (-EISDIR for directories, -EINVAL for non-regular), enforces st_size <= max_bytes (-EFBIG),
// allocates alloc_sz = (st_size > 0 ? st_size : 4096) via anonymous RW mmap so buf is always a
// valid page-aligned non-null pointer >= 0 on success (caller frees with munmap(buf, len > 0 ? len : 4096)),
// reads full file (retrying -EINTR), closes fd, and unmaps on read error returning (-errno, 0).
read_file_jailed:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0
		let res @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, alloc_sz @ abi.s1, buf @ abi.s2, fsize @ abi.s3, total @ abi.s4

		if a1 == 0 then
			res = -sys.EINVAL
			res1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(how: sys.OpenHow, st: sys.LinuxStat), align 16
			alloc_sz = a2               // initially holds max_bytes
			buf = 0
			total = 0

			movi @t0, sys.O_RDONLY | sys.O_CLOEXEC | sys.O_NONBLOCK
			mem64[stack + frame.how + sys.OpenHow.flags] = t0
			t0 = 0
			mem64[stack + frame.how + sys.OpenHow.mode] = t0
			movi @t0, sys.RESOLVE_BENEATH | sys.RESOLVE_NO_SYMLINKS | sys.RESOLVE_NO_MAGICLINKS
			mem64[stack + frame.how + sys.OpenHow.resolve] = t0

			addr_stack @a2, frame.how
			if_arch x86
				mov r10d, sys.OpenHow.SIZE
			elseif_arch aarch64
				mov @a3, sys.OpenHow.SIZE
			end
			sys_trap sys.SYS_OPENAT2
			if res <s 0 then
				buf = res
			else
				fd = res
				a0 = fd
				addr_stack @a1, frame.st
				sys_trap sys.SYS_FSTAT
				if res <s 0 then
					buf = res
				else
					a0 = mem32[stack + frame.st + sys.LinuxStat.st_mode]
					movi @a1, sys.S_IFMT
					a0 &= a1
					movi @a1, sys.S_IFDIR
					if a0 == a1 then
						buf = -sys.EISDIR
					else
						movi @a1, sys.S_IFREG
						if a0 ~= a1 then
							buf = -sys.EINVAL
						else
							fsize = mem64[stack + frame.st + sys.LinuxStat.st_size]
							if fsize <s 0 then
								buf = -sys.EINVAL
							elseif fsize >u alloc_sz then
								buf = -sys.EFBIG
							else
								if fsize == 0 then
									movi @alloc_sz, 4096
								else
									alloc_sz = fsize
								end
								a0 = 0
								a1 = alloc_sz
								a2 = sys.PROT_READ | sys.PROT_WRITE
								a4 = -1
								a5 = 0
								if_arch x86
									mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
								elseif_arch aarch64
									mov @a3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
								end
								sys_trap sys.SYS_MMAP
								buf = res
								if buf >=s 0 then
									total = 0
									a4 = -sys.EINTR
									while total <u fsize do
										a0 = fd
										a1 = buf
										a1 += total
										a2 = fsize
										a2 -= total
										sys_trap sys.SYS_READ
										if res >s 0 then
											total += res
										elseif res == 0 then
											break
										else
											if res ~= a4 then
												fsize = res
												a0 = buf
												a1 = alloc_sz
												sys_trap sys.SYS_MUNMAP
												buf = fsize
												total = 0
												break
											end
										end
									end
								end
							end
						end
					end
				end
				a0 = fd
				sys_trap sys.SYS_CLOSE
			end
			res = buf
			res1 = total
		end
		ret
	end

// write_file_jailed(arg0=root_fd, arg1=rel_path, arg2=src, arg3=len) -> ret0=bytes written or -errno
// Opens rel_path strictly beneath root_fd via openat2(O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC, mode=0644,
// RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS), writes all len bytes (handling partial
// writes and retrying -EINTR), and always closes fd on both success and error paths.
write_file_jailed:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let neg_eintr @ abi.arg4, t0 @ abi.t0, res @ abi.ret0
		let fd @ abi.s0, src @ abi.s1, len @ abi.s2, total @ abi.s3, err @ abi.s4

		if a1 == 0 then
			res = -sys.EINVAL
			ret
		end
		if a3 ~= 0 then
			if a2 == 0 then
				res = -sys.EINVAL
				ret
			end
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(how: sys.OpenHow), align 16
			src = a2
			len = a3

			movi @t0, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC | sys.O_CLOEXEC
			mem64[stack + frame.how + sys.OpenHow.flags] = t0
			t0 = 0x1a4
			mem64[stack + frame.how + sys.OpenHow.mode] = t0
			movi @t0, sys.RESOLVE_BENEATH | sys.RESOLVE_NO_SYMLINKS | sys.RESOLVE_NO_MAGICLINKS
			mem64[stack + frame.how + sys.OpenHow.resolve] = t0

			addr_stack @a2, frame.how
			if_arch x86
				mov r10d, sys.OpenHow.SIZE
			elseif_arch aarch64
				mov @a3, sys.OpenHow.SIZE
			end
			sys_trap sys.SYS_OPENAT2
			if res >=s 0 then
				fd = res
				total = 0
				err = 0
				neg_eintr = -sys.EINTR
				while total <u len do
					a0 = fd
					a1 = src
					a1 += total
					a2 = len
					a2 -= total
					sys_trap sys.SYS_WRITE
					if res >s 0 then
						total += res
					elseif res == 0 then
						err = -sys.EIO
						break
					else
						if res ~= neg_eintr then
							err = res
							break
						end
					end
				end
				a0 = fd
				sys_trap sys.SYS_CLOSE
				if err ~= 0 then
					res = err
				else
					if res >=s 0 then
						res = total
					end
				end
			end
		end
		ret
	end

// read_file_jailed_slice(arg0=root_fd, arg1=rel_ptr, arg2=rel_len, arg3=dst, arg4=cap) -> ret0=bytes read or -errno
// Validates rel_ptr != 0, rel_len < 4096 (-ENAMETOOLONG), no embedded NUL (-EINVAL),
// copies and NUL-terminates into a stack buffer, and delegates to read_file_jailed_buf.
read_file_jailed_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if a1 == 0 then
			res = -sys.EINVAL
			ret
		end
		movi @t0, 4096
		if a2 >=u t0 then
			res = -sys.ENAMETOOLONG
			ret
		end

		frame save abi.lr, locals(path_buf: u8[4096]), align 16
			addr_stack @a5, frame.path_buf
			t0 = 0
			while t0 <u a2 do
				t1 = mem8[a1 + t0]
				if t1 == 0 then
					break
				end
				mem8[a5 + t0] = t1
				t0 += 1
			end
			if t0 ~= a2 then
				res = -sys.EINVAL
			else
				t1 = 0
				mem8[a5 + a2] = t1
				a1 = a5
				a2 = a3
				a3 = a4
				invoke read_file_jailed_buf
			end
		end
		ret
	end

// write_file_jailed_slice(arg0=root_fd, arg1=rel_ptr, arg2=rel_len, arg3=src, arg4=len) -> ret0=bytes written or -errno
// Validates rel_ptr != 0, rel_len < 4096 (-ENAMETOOLONG), no embedded NUL (-EINVAL),
// copies and NUL-terminates into a stack buffer, and delegates to write_file_jailed.
write_file_jailed_slice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if a1 == 0 then
			res = -sys.EINVAL
			ret
		end
		movi @t0, 4096
		if a2 >=u t0 then
			res = -sys.ENAMETOOLONG
			ret
		end

		frame save abi.lr, locals(path_buf: u8[4096]), align 16
			addr_stack @a5, frame.path_buf
			t0 = 0
			while t0 <u a2 do
				t1 = mem8[a1 + t0]
				if t1 == 0 then
					break
				end
				mem8[a5 + t0] = t1
				t0 += 1
			end
			if t0 ~= a2 then
				res = -sys.EINVAL
			else
				t1 = 0
				mem8[a5 + a2] = t1
				a1 = a5
				a2 = a3
				a3 = a4
				invoke write_file_jailed
			end
		end
		ret
	end

// write_file_all(arg0=path, arg1=src, arg2=len) -> ret0=0 or -errno
write_file_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let neg_eintr @ abi.arg4, res @ abi.ret0
		let fd @ abi.s0, cur @ abi.s1, rem @ abi.s2, err @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cur = a1
			rem = a2
			a1 = a0
			a0 = sys.AT_FDCWD
			a2 = sys.O_WRCREAT
			if_arch x86
				mov r10d, 0x1a4
			elseif_arch aarch64
				mov @a3, 0x1a4
			end
			sys_trap sys.SYS_OPENAT
			if res >=s 0 then
				fd = res
				err = 0
				neg_eintr = -sys.EINTR
				while rem ~= 0 do
					a0 = fd
					a1 = cur
					a2 = rem
					sys_trap sys.SYS_WRITE
					if res >s 0 then
						cur += res
						rem -= res
					elseif res == 0 then
						err = -sys.EIO
						break
					else
						if res ~= neg_eintr then
							err = res
							break
						end
					end
				end
				a0 = fd
				sys_trap sys.SYS_CLOSE
				if err ~= 0 then
					res = err
				else
					if res >=s 0 then
						res = 0
					end
				end
			end
		end
		ret
	end

// mmap_file_ro(arg0=path, arg1=max_size) -> (ret0=addr_or_err, ret1=size_or_0)
// Opens path read-only (O_CLOEXEC|O_NONBLOCK), validates regular file via fstat,
// enforces optional max_size, maps PROT_READ|MAP_PRIVATE, and always closes fd.
// Returns (0, 0) for empty regular files, (-EISDIR, 0) for directories,
// (-EINVAL, 0) for non-regular files, (-ENOSPC, 0) if st_size > max_size.
mmap_file_ro:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let res @ abi.ret0, res1 @ abi.ret1
		let fd @ abi.s0, max_sz @ abi.s1, out_addr @ abi.s2, out_len @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(st: sys.LinuxStat), align 16
			max_sz = a1
			out_addr = 0
			out_len = 0
			a1 = a0
			a0 = sys.AT_FDCWD
			movi @a2, sys.O_RDONLY | sys.O_CLOEXEC | sys.O_NONBLOCK
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_OPENAT
			if res <s 0 then
				out_addr = res
			else
				fd = res
				a0 = fd
				addr_stack @a1, frame.st
				sys_trap sys.SYS_FSTAT
				if res <s 0 then
					out_addr = res
				else
					a0 = mem32[stack + frame.st + sys.LinuxStat.st_mode]
					movi @a1, sys.S_IFMT
					a0 &= a1
					movi @a1, sys.S_IFDIR
					if a0 == a1 then
						out_addr = -sys.EISDIR
					else
						movi @a1, sys.S_IFREG
						if a0 ~= a1 then
							out_addr = -sys.EINVAL
						else
							a2 = mem64[stack + frame.st + sys.LinuxStat.st_size]
							if a2 <s 0 then
								out_addr = -sys.EINVAL
							elseif a2 ~= 0 then
								if max_sz ~= 0 then
									if a2 >u max_sz then
										out_addr = -sys.ENOSPC
									end
								end
								if out_addr == 0 then
									out_len = a2
									a0 = 0
									a1 = out_len
									a2 = sys.PROT_READ
									a4 = fd
									a5 = 0
									if_arch x86
										mov r10d, sys.MAP_PRIVATE
									elseif_arch aarch64
										mov @a3, sys.MAP_PRIVATE
									end
									sys_trap sys.SYS_MMAP
									out_addr = res
									if out_addr <s 0 then
										out_len = 0
									end
								end
							end
						end
					end
				end
				a0 = fd
				sys_trap sys.SYS_CLOSE
			end
			res = out_addr
			res1 = out_len
		end
		ret
	end

// unmap_file_ro(arg0=addr, arg1=len) -> ret0=0 or -errno
unmap_file_ro:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
		if a0 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = 0
			ret
		end
		sys_trap sys.SYS_MUNMAP
		ret
	end

// dir_walk_close(arg0=w)
// Idempotently closes all open directory FDs and resets walker depth/buffer cursors.
dir_walk_close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let w @ abi.s0, frames @ abi.s1, d @ abi.s2
		frame save abi.s0, abi.s1, abi.s2, align 16
			w = a0
			if w ~= 0 then
				d = mem32[w + DirWalker.depth]
				frames = mem64[w + DirWalker.frames_ptr]
				if frames ~= 0 then
					while d >u 0 do
						d -= 1
						a0 = d
						a0 <<= 3
						a0 += frames
						a0 = mem32[a0 + DirWalkFrame.dirfd]
						if a0:32 >=s 0 then
							sys_trap sys.SYS_CLOSE
						end
					end
				end
				a1 = 0
				mem32[w + DirWalker.depth] = a1:32
				mem32[w + DirWalker.dent_pos] = a1:32
				mem32[w + DirWalker.dent_len] = a1:32
			end
		end
		ret
	end

// dir_walk_init(arg0=w, arg1=root_path, arg2=scratch, arg3=scratch_cap, arg4=max_depth) -> ret0=0 or -errno
dir_walk_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, res @ abi.ret0
		let w @ abi.s0, root @ abi.s1, frames_p @ abi.s2
		let dent_p @ abi.s3, path_p @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dent_cap: u64, path_cap: u64, max_depth: u64, root_len: u64), align 16
			w = a0
			root = a1
			dent_p = a2
			path_p = a3
			mem64[stack + frame.max_depth] = a4
			if w == 0 then
				res = -sys.EINVAL
			else
				a0 = 0
				mem64[w + DirWalker.frames_ptr] = a0
				mem32[w + DirWalker.depth] = a0:32
				mem32[w + DirWalker.dent_pos] = a0:32
				mem32[w + DirWalker.dent_len] = a0:32
				a4 = mem64[stack + frame.max_depth]
				if root == 0 then
					res = -sys.EINVAL
				elseif dent_p == 0 then
					res = -sys.EINVAL
				elseif a4 == 0 then
					res = -sys.EINVAL
				else
					a5 = 0
					a0 = mem8[root + a5]
					while a0 ~= 0 do
						a5 += 1
						a0 = mem8[root + a5]
					end
					if a5 == 0 then
						res = -sys.EINVAL
					else
						while a5 >u 1 do
							a0 = a5
							a0 -= 1
							a1 = mem8[root + a0]
							if a1 ~= '/' then
								break
							end
							a5 = a0
						end
						mem64[stack + frame.root_len] = a5
						frames_p = dent_p
						frames_p += 7
						a0 = -8
						frames_p &= a0
						a0 = frames_p
						a0 -= dent_p
						a4 = mem64[stack + frame.max_depth]
						movi @a1, 0x10000000
						if a0 >=u path_p then
							res = -sys.ENOSPC
						elseif a4 >u a1 then
							res = -sys.ENOSPC
						else
							a2 = path_p
							a2 -= a0
							a3 = a4
							a3 <<= 3
							if a3 >=u a2 then
								res = -sys.ENOSPC
							else
								a2 -= a3
								dent_p = frames_p
								dent_p += a3
								a5 = mem64[stack + frame.root_len]
								a5 += 2
								a1 = a5
								a1 += 280
								if a2 <u a1 then
									res = -sys.ENOSPC
								else
									a0 = a2
									a0 >>= 1
									if a0 <u 280 then
										a0 = 280
									end
									movi @t0, 4096
									if a0 >u t0 then
										a0 = t0
									end
									a1 = a2
									a1 -= a0
									if a1 <u a5 then
										a1 = a5
										a0 = a2
										a0 -= a1
									end
									movi @t0, 0x7fffffff
									if a1 >u t0 then
										a1 = t0
									end
									mem64[stack + frame.dent_cap] = a0
									mem64[stack + frame.path_cap] = a1
									path_p = dent_p
									path_p += a0
									a2 = mem64[stack + frame.root_len]
									a0 = 0
									while a0 <u a2 do
										a1 = mem8[root + a0]
										mem8[path_p + a0] = a1
										a0 += 1
									end
									a1 = 0
									mem8[path_p + a2] = a1
									a0 = sys.AT_FDCWD
									a1 = root
									movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
									if_arch x86
										xor r10d, r10d
									elseif_arch aarch64
										mov @a3, 0
									end
									sys_trap sys.SYS_OPENAT
									if res >=s 0 then
										mem32[frames_p + DirWalkFrame.dirfd] = res:32
										a0 = mem64[stack + frame.root_len]
										mem32[frames_p + DirWalkFrame.path_len] = a0:32
										mem64[w + DirWalker.frames_ptr] = frames_p
										mem64[w + DirWalker.dent_buf] = dent_p
										mem64[w + DirWalker.path_buf] = path_p
										a0 = mem64[stack + frame.dent_cap]
										mem32[w + DirWalker.dent_cap] = a0:32
										a0 = 0
										mem32[w + DirWalker.dent_len] = a0:32
										mem32[w + DirWalker.dent_pos] = a0:32
										a0 = mem64[stack + frame.path_cap]
										mem32[w + DirWalker.path_cap] = a0:32
										a0 = 1
										mem32[w + DirWalker.depth] = a0:32
										a0 = mem64[stack + frame.max_depth]
										mem32[w + DirWalker.max_depth] = a0:32
										res = 0
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// dir_walk_next(arg0=w, arg1=out) -> ret0=1 (entry), 0 (done), or <0 (-errno)
dir_walk_next:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, res @ abi.ret0
		let w @ abi.s0, out @ abi.s1, cur_fd @ abi.s2
		let prefix_len @ abi.s3, d_off @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur_depth: u64, dtype: u64, d_ino: u64, name_ptr: u64, full_len: u64), align 16
			w = a0
			out = a1
			if w == 0 then
				res = -sys.EINVAL
			elseif out == 0 then
				res = -sys.EINVAL
			else
				a1 = mem32[w + DirWalker.depth]
				while a1 ~= 0 do
					mem64[stack + frame.cur_depth] = a1
					a1 -= 1
					a1 <<= 3
					a2 = mem64[w + DirWalker.frames_ptr]
					a1 += a2
					cur_fd = mem32[a1 + DirWalkFrame.dirfd]
					prefix_len = mem32[a1 + DirWalkFrame.path_len]

					a4 = mem32[w + DirWalker.dent_pos]
					a5 = mem32[w + DirWalker.dent_len]
					t0 = 1
					if a4 >=u a5 then
						repeat
							a0 = cur_fd
							a1 = mem64[w + DirWalker.dent_buf]
							a2 = mem32[w + DirWalker.dent_cap]
							sys_trap sys.SYS_GETDENTS64
							a3 = -sys.EINTR
						until res ~= a3
						if res == 0 then
							a0 = cur_fd
							sys_trap sys.SYS_CLOSE
							a0 = mem64[stack + frame.cur_depth]
							a0 -= 1
							mem32[w + DirWalker.depth] = a0:32
							a1 = 0
							mem32[w + DirWalker.dent_pos] = a1:32
							mem32[w + DirWalker.dent_len] = a1:32
							t0 = 0
						elseif res <s 0 then
							mem64[stack + frame.full_len] = res
							a0 = w
							invoke dir_walk_close
							res = mem64[stack + frame.full_len]
							goto .dw_ret
						else
							mem32[w + DirWalker.dent_len] = res:32
							a4 = 0
							mem32[w + DirWalker.dent_pos] = a4:32
							a5 = res
						end
					end

					if t0 ~= 0 then
						// Parse LinuxDirent64 at dent_buf + dent_pos (a4)
						a0 = mem64[w + DirWalker.dent_buf]
						a0 += a4
						a1 = mem64[a0 + LinuxDirent64.d_ino]
						mem64[stack + frame.d_ino] = a1
						d_off = mem64[a0 + LinuxDirent64.d_off]
						a2 = mem16[a0 + LinuxDirent64.d_reclen]
						a3 = mem8[a0 + LinuxDirent64.d_type]
						mem64[stack + frame.dtype] = a3
						a1 = a0
						a1 += LinuxDirent64.SIZE
						mem64[stack + frame.name_ptr] = a1
						if a2 == 0 then
							mem32[w + DirWalker.dent_pos] = a5:32
							t0 = 0
						else
							a4 += a2
							mem32[w + DirWalker.dent_pos] = a4:32
							// Skip "." and ".."
							a0 = mem8[a1]
							if a0 == '.' then
								a2 = mem8[a1 + 1]
								if a2 == 0 then
									t0 = 0
								elseif a2 == '.' then
									a3 = mem8[a1 + 2]
									if a3 == 0 then
										t0 = 0
									end
								end
							end
						end
					end

					if t0 ~= 0 then
						// Compute name_len
						a1 = mem64[stack + frame.name_ptr]
						a2 = 0
						a0 = mem8[a1 + a2]
						while a0 ~= 0 do
							a2 += 1
							a0 = mem8[a1 + a2]
						end
						// Build full path in path_buf
						a3 = mem64[w + DirWalker.path_buf]
						a4 = mem32[w + DirWalker.path_cap]
						a5 = 1
						if prefix_len == 1 then
							a0 = mem8[a3]
							if a0 == '/' then
								a5 = 0
							end
						end
						t0 = prefix_len
						t0 += a5
						t0 += a2
						mem64[stack + frame.full_len] = t0
						a0 = t0
						a0 += 1
						if a0 >u a4 then
							a0 = w
							invoke dir_walk_close
							res = -sys.ENAMETOOLONG
							goto .dw_ret
						end
						a0 = prefix_len
						if a5 ~= 0 then
							t0 = '/'
							mem8[a3 + a0] = t0
							a0 += 1
						end
						a4 = 0
						while a4 <u a2 do
							t0 = mem8[a1 + a4]
							mem8[a3 + a0] = t0
							a4 += 1
							a0 += 1
						end
						t0 = 0
						mem8[a3 + a0] = t0

						// Fill DirWalkEntry *out
						mem64[out + DirWalkEntry.path_ptr] = a3
						t0 = mem64[stack + frame.full_len]
						mem32[out + DirWalkEntry.path_len] = t0:32
						a0 = mem64[stack + frame.dtype]
						mem8[out + DirWalkEntry.d_type] = a0
						a1 = mem64[stack + frame.cur_depth]
						a2 = a1
						a2 -= 1
						mem8[out + DirWalkEntry.depth] = a2
						t0 = 0
						mem16[out + DirWalkEntry._pad] = t0
						a2 = mem64[stack + frame.d_ino]
						mem64[out + DirWalkEntry.d_ino] = a2

						// Descend if (dtype == DT_DIR || dtype == DT_UNKNOWN) && cur_depth < max_depth
						a3 = mem32[w + DirWalker.max_depth]
						t0 = 0
						if a1 <u a3 then
							if a0 == sys.DT_DIR then
								t0 = 1
							elseif a0 == sys.DT_UNKNOWN then
								t0 = 1
							end
						end
						if t0 ~= 0 then
							a0 = cur_fd
							a1 = mem64[stack + frame.name_ptr]
							movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_NOFOLLOW | sys.O_CLOEXEC
							if_arch x86
								xor r10d, r10d
							elseif_arch aarch64
								mov @a3, 0
							end
							sys_trap sys.SYS_OPENAT
							if res >=s 0 then
								prefix_len = res
								a0 = mem64[stack + frame.dtype]
								if a0 == sys.DT_UNKNOWN then
									a1 = sys.DT_DIR
									mem8[out + DirWalkEntry.d_type] = a1
								end
								a1 = mem32[w + DirWalker.dent_pos]
								a2 = mem32[w + DirWalker.dent_len]
								if a1 <u a2 then
									a0 = cur_fd
									a1 = d_off
									a2 = sys.SEEK_SET
									sys_trap sys.SYS_LSEEK
								end
								a0 = 0
								mem32[w + DirWalker.dent_pos] = a0:32
								mem32[w + DirWalker.dent_len] = a0:32
								a0 = mem64[stack + frame.cur_depth]
								a1 = mem64[w + DirWalker.frames_ptr]
								a2 = a0
								a2 <<= 3
								a1 += a2
								mem32[a1 + DirWalkFrame.dirfd] = prefix_len:32
								t0 = mem64[stack + frame.full_len]
								mem32[a1 + DirWalkFrame.path_len] = t0:32
								a0 += 1
								mem32[w + DirWalker.depth] = a0:32
							else
								t0 = mem64[stack + frame.dtype]
								if t0 == sys.DT_UNKNOWN then
									a1 = -sys.ELOOP
									if res == a1 then
										a2 = sys.DT_LNK
										mem8[out + DirWalkEntry.d_type] = a2
									end
								end
							end
						end
						res = 1
						goto .dw_ret
					end
					a1 = mem32[w + DirWalker.depth]
				end
				res = 0
			end
			.dw_ret:
		end
		ret
	end

// openat(arg0=dirfd, arg1=path, arg2=flags, arg3=mode) -> ret0=fd or -errno
openat:
	do
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_OPENAT
		ret
	end

// ftruncate(arg0=fd, arg1=length) -> ret0=0 or -errno
ftruncate:
	do
		sys_trap sys.SYS_FTRUNCATE
		ret
	end

// file_size(arg0=path) -> ret0=size_bytes or -errno
file_size:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let res @ abi.ret0
		frame locals(stx: u8[256]), align 16
			a1 = a0
			a0 = sys.AT_FDCWD
			a2 = 0
			addr_stack @a4, frame.stx
			if_arch x86
				mov r10d, _STATX_SIZE
			elseif_arch aarch64
				mov @a3, _STATX_SIZE
			end
			sys_trap sys.SYS_STATX
			if res == 0 then
				res = mem64[stack + frame.stx + 40]
			end
		end
		ret
	end

// handle_size(arg0=fd) -> ret0=size_bytes or -errno
handle_size:
	do
		let a1 @ abi.arg1, res @ abi.ret0
		frame locals(st: sys.LinuxStat), align 16
			addr_stack @a1, frame.st
			sys_trap sys.SYS_FSTAT
			if res == 0 then
				res = mem64[stack + frame.st + sys.LinuxStat.st_size]
			end
		end
		ret
	end

// is_dir(arg0=path) -> ret0=1 if directory, 0 otherwise
is_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let res @ abi.ret0
		frame locals(stx: u8[256]), align 16
			a1 = a0
			a0 = sys.AT_FDCWD
			a2 = 0
			addr_stack @a4, frame.stx
			if_arch x86
				mov r10d, _STATX_TYPE
			elseif_arch aarch64
				mov @a3, _STATX_TYPE
			end
			sys_trap sys.SYS_STATX
			if res == 0 then
				a0 = mem16[stack + frame.stx + 28]
				movi @a1, sys.S_IFMT
				a0 &= a1
				movi @a1, sys.S_IFDIR
				if a0 == a1 then
					res = 1
				else
					res = 0
				end
			else
				res = 0
			end
		end
		ret
	end

// mkdir(arg0=path, arg1=mode) -> ret0=0 or -errno
mkdir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 = a1
		a1 = a0
		a0 = sys.AT_FDCWD
		sys_trap sys.SYS_MKDIRAT
		ret
	end

// rmdir(arg0=path) -> ret0=0 or -errno
rmdir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a1 = a0
		a0 = sys.AT_FDCWD
		a2 = sys.AT_REMOVEDIR
		sys_trap sys.SYS_UNLINKAT
		ret
	end

// unlink(arg0=path) -> ret0=0 or -errno
unlink:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a1 = a0
		a0 = sys.AT_FDCWD
		a2 = 0
		sys_trap sys.SYS_UNLINKAT
		ret
	end

// rename(arg0=old_path, arg1=new_path) -> ret0=0 or -errno
rename:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		a3 = a1
		a1 = a0
		a0 = sys.AT_FDCWD
		a2 = sys.AT_FDCWD
		a4 = 0
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_RENAMEAT2
		ret
	end

// renameat(arg0=olddirfd, arg1=oldpath, arg2=newdirfd, arg3=newpath) -> ret0=0 or -errno
renameat:
	do
		let a4 @ abi.arg4
		a4 = 0
		if_arch x86
			mov r10, rcx
		elseif_arch aarch64
		end
		sys_trap sys.SYS_RENAMEAT2
		ret
	end

// symlinkat(arg0=target, arg1=newdirfd, arg2=linkpath) -> ret0=0 or -errno
symlinkat:
	do
		sys_trap _SYS_SYMLINKAT
		ret
	end

// mkfifo(arg0=path, arg1=mode) -> ret0=0 or -errno
mkfifo:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a2 = a1
		a2 &= 0xfff
		a2 |= _S_IFIFO
		a1 = a0
		a0 = sys.AT_FDCWD
		if_arch x86
			xor r10d, r10d
		elseif_arch aarch64
			mov @a3, 0
		end
		sys_trap _SYS_MKNODAT
		ret
	end

end
