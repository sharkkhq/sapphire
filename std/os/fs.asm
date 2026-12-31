// std/os/fs.asm — Layer 2: Unified Cross-OS Zero-Byte Filesystem Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> std/os/linux_fs.asm
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/darwin_fs.asm
//   - Win64  (`win64_x64`, `win64_a64`)    -> std/os/win32_fs.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Unified Cross-OS Aliases (all 6 targets):
//   open_ro, open_rw_create, open_write_trunc, close, read, write, pread, pwrite,
//   seek, flush, fdatasync, ftruncate, flock, file_size, handle_size, remove
//   (aliases: unlink, delete), rename, mkdir, rmdir, getcwd, chdir, is_dir,
//   exists, read_file_buf, write_file_all, mmap_file_ro, unmap_file_ro,
//   dir_walk_init, dir_walk_next, dir_walk_close, path_metadata, link_metadata,
//   handle_metadata, stat_at, readlink, readlink_at, symlink, symlink_at
// Plus OS-native exports forwarded directly without thunks.

module_version 1, 0, 0

OK = 0
ERR_EOF = -1
ERR_ZERO = -2
ERR_RANGE = -3
ERR_INVALID = -4
ERR_APPEND = -5
ERR_OS = -1000
MISSING = -2
EXISTS = -17
DENIED = -13
UNSUPPORTED = -95
CWD = -100
KIND_UNKNOWN = 0
KIND_FILE = 1 + 0
KIND_DIRECTORY = 2 + 0
KIND_SYMLINK = 3 + 0
KIND_OTHER = 4 + 0

struct Span, layout=c
	data: u64
	len: u64
end
assert Span.SIZE == 16

struct Transfer, layout=c
	handle: i64
	span: Span
	offset: u64
	transferred: u64
	callback: u64
	limit: u64
	writing: u64
end
assert Transfer.SIZE == 64

struct FileInfo, layout=c
	kind: u64
	size: u64
	device: u64
	inode: u64
end
assert FileInfo.SIZE == 32

import "file_metadata.asm" as meta
alias FileMetadata = meta.FileMetadata
NOFOLLOW = 1
LINK_DIRECTORY = 1

// Darwin exports stat/fstat with native layouts. Use these portable metadata
// entry points on all targets; Hydro exposes stat/lstat/fstat.
// hydro: function path_metadata(path: *const u8, out: *meta.FileMetadata): i64
contract path_metadata
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function link_metadata(path: *const u8, out: *meta.FileMetadata): i64
contract link_metadata
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function handle_metadata(handle: i64, out: *meta.FileMetadata): i64
contract handle_metadata
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function stat_at(parent: i64, path: *const u8, flags: u64, out: *meta.FileMetadata): i64
contract stat_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function readlink(path: *const u8, dest: *u8, capacity: usize): i64
contract readlink
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function readlink_at(parent: i64, path: *const u8, dest: *u8, capacity: usize): i64
contract readlink_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function symlink(target: *const u8, path: *const u8): i64
contract symlink
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end
// hydro: function symlink_at(target: *const u8, parent: i64, path: *const u8, flags: u64): i64
contract symlink_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end

if_abi win64
	// hydro: function read_exact_at(handle: i64, span: *const Span, offset: u64, out: *usize): i64
	contract read_exact_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end
	// hydro: function write_all_at(handle: i64, span: *const Span, offset: u64, out: *usize): i64
	contract write_all_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end
	// hydro: function transfer(request: *Transfer): i64
	contract transfer
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 320
		stack_net 0
	end
	// hydro: function open_existing(parent: i64, name: *const u8): i64
	contract open_existing
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	// hydro: function create_new(parent: i64, name: *const u8): i64
	contract create_new
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	// hydro: function open_existing_at(parent: i64, name: *const u8): i64
	contract open_existing_at
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	// hydro: function create_new_at(parent: i64, name: *const u8): i64
	contract create_new_at
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	// hydro: function open_directory(path: *const u8): i64
	contract open_directory
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	// hydro: function open_directory_at(parent: i64, name: *const u8): i64
	contract open_directory_at
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	// hydro: function file_info(handle: i64, out: *FileInfo): i64
	contract file_info
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end
	// hydro: function identity_equal(a: i64, b: i64): i64
	contract identity_equal
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end
	// hydro: function sync_directory(handle: i64): i64
	contract sync_directory
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end
	contract _open
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end
	contract _position
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end
else
	// hydro: function read_exact_at(handle: i64, span: *const Span, offset: u64, out: *usize): i64
	contract read_exact_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 320
		stack_net 0
	end
	// hydro: function write_all_at(handle: i64, span: *const Span, offset: u64, out: *usize): i64
	contract write_all_at
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 320
		stack_net 0
	end
	// hydro: function transfer(request: *Transfer): i64
	contract transfer
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 192
		stack_net 0
	end
	// hydro: function open_existing(parent: i64, name: *const u8): i64
	contract open_existing
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function create_new(parent: i64, name: *const u8): i64
	contract create_new
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function open_existing_at(parent: i64, name: *const u8): i64
	contract open_existing_at
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function create_new_at(parent: i64, name: *const u8): i64
	contract create_new_at
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function open_directory(path: *const u8): i64
	contract open_directory
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function open_directory_at(parent: i64, name: *const u8): i64
	contract open_directory_at
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function file_info(handle: i64, out: *FileInfo): i64
	contract file_info
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 160
		stack_net 0
	end
	// hydro: function identity_equal(a: i64, b: i64): i64
	contract identity_equal
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 288
		stack_net 0
	end
	// hydro: function sync_directory(handle: i64): i64
	contract sync_directory
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 256
		stack_net 0
	end
	contract _open
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 32
		stack_net 0
	end
	contract _position
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 320
		stack_net 0
	end
end

// ---- Portable Seek & DirWalk Constants (identical across Linux, Darwin, Win64) ----
SEEK_SET   = 0
SEEK_CUR   = 1
SEEK_END   = 2

DT_UNKNOWN = 0
DT_DIR     = 4
DT_REG     = 8
DT_LNK     = 10

LOCK_SH    = 1
LOCK_EX    = 2
LOCK_NB    = 4
LOCK_UN    = 8

// ---- Unified Pull-based Iterative DirWalker Structs (all 6 targets) ----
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

region position_text, exec, align=16
end

// Canonical Hydro FFI signatures for cross-OS dir_walk_* aliases (bind nominal DirWalker/DirWalkEntry to this facade)
// hydro: function dir_walk_init(w: *DirWalker, root_path: *const u8, scratch: *u8, scratch_cap: usize, max_depth: usize): i64
// hydro: function dir_walk_next(w: *DirWalker, out: *DirWalkEntry): i64
// hydro: function dir_walk_close(w: *DirWalker)

if_abi linux
	import "linux_fs.asm" as impl

	// Unified cross-OS aliases
	alias open_ro          = impl.open_ro
	alias open_rw_create   = impl.open_rw_create
	alias open_write_trunc = impl.open_write_trunc
	alias close            = impl.close
	alias read             = impl.read
	alias write            = impl.write
	alias pread            = impl.pread
	alias pwrite           = impl.pwrite
	alias _native_open = impl.native_open
	alias _native_info = impl.native_info
	alias _native_sync_directory = impl.native_sync_directory
	alias _native_append = impl.native_append
	alias seek             = impl.lseek
	alias flush            = impl.fsync
	alias fdatasync        = impl.fdatasync
	alias ftruncate        = impl.ftruncate
	alias flock            = impl.flock
	alias file_size        = impl.file_size
	alias handle_size      = impl.handle_size
	alias remove           = impl.unlink
	alias unlink           = impl.unlink
	alias delete           = impl.unlink
	alias rename           = impl.rename
	alias mkdir            = impl.mkdir
	alias rmdir            = impl.rmdir
	alias getcwd           = impl.getcwd
	alias chdir            = impl.chdir
	alias is_dir           = impl.is_dir
	alias exists           = impl.file_exists
	alias read_file_buf    = impl.read_file_buf
	alias write_file_all   = impl.write_file_all
	alias mmap_file_ro     = impl.mmap_file_ro
	alias unmap_file_ro    = impl.unmap_file_ro
	alias dir_walk_init    = impl.dir_walk_init
	alias dir_walk_next    = impl.dir_walk_next
	alias dir_walk_close   = impl.dir_walk_close

	// Linux-native exports
	alias file_exists             = impl.file_exists
	alias openat                  = impl.openat
	alias open_excl_temp          = impl.open_excl_temp
	alias ioctl                   = impl.ioctl
	alias mkdirat                 = impl.mkdirat
	alias unlinkat                = impl.unlinkat
	alias renameat                = impl.renameat
	alias renameat2               = impl.renameat2
	alias readlinkat              = impl.readlinkat
	alias symlinkat               = impl.symlinkat
	alias mkfifo                  = impl.mkfifo
	alias pipe2                   = impl.pipe2
	alias getdents64              = impl.getdents64
	alias openat2                 = impl.openat2
	alias read_file_jailed        = impl.read_file_jailed
	alias read_file_jailed_buf    = impl.read_file_jailed_buf
	alias write_file_jailed       = impl.write_file_jailed
	alias read_file_jailed_slice  = impl.read_file_jailed_slice
	alias write_file_jailed_slice = impl.write_file_jailed_slice
	alias auxv_get                = impl.auxv_get

	region text, align=16
		emit impl.text
		emit position_text
	end
elseif_abi darwin
	import "darwin_fs.asm" as impl

	// Unified cross-OS aliases
	alias open_ro          = impl.open_ro
	alias open_rw_create   = impl.open_rw_create
	alias open_write_trunc = impl.open_write_trunc
	alias close            = impl.close
	alias read             = impl.read
	alias write            = impl.write
	alias pread            = impl.pread
	alias pwrite           = impl.pwrite
	alias _native_open = impl.native_open
	alias _native_info = impl.native_info
	alias _native_sync_directory = impl.native_sync_directory
	alias _native_append = impl.native_append
	alias seek             = impl.lseek
	alias flush            = impl.fsync
	alias fdatasync        = impl.fdatasync
	alias ftruncate        = impl.ftruncate
	alias flock            = impl.flock
	alias file_size        = impl.file_size
	alias handle_size      = impl.handle_size
	alias remove           = impl.unlink
	alias unlink           = impl.unlink
	alias delete           = impl.unlink
	alias rename           = impl.rename
	alias mkdir            = impl.mkdir
	alias rmdir            = impl.rmdir
	alias getcwd           = impl.getcwd
	alias chdir            = impl.chdir
	alias is_dir           = impl.is_dir
	alias exists           = impl.file_exists
	alias read_file_buf    = impl.read_file_buf
	alias write_file_all   = impl.write_file_all
	alias mmap_file_ro     = impl.mmap_file_ro
	alias unmap_file_ro    = impl.unmap_file_ro
	alias dir_walk_init    = impl.dir_walk_init
	alias dir_walk_next    = impl.dir_walk_next
	alias dir_walk_close   = impl.dir_walk_close

	// Darwin-native exports
	alias file_exists     = impl.file_exists
	alias openat          = impl.openat
	alias open_excl_temp  = impl.open_excl_temp
	alias ioctl           = impl.ioctl
	alias mkdirat         = impl.mkdirat
	alias unlinkat        = impl.unlinkat
	alias renameat        = impl.renameat
	alias readlinkat      = impl.readlinkat
	alias symlinkat       = impl.symlinkat
	alias mkfifo          = impl.mkfifo
	alias stat            = impl.stat
	alias fstat           = impl.fstat
	alias getdirentries64 = impl.getdirentries64

	region text, align=16
		emit impl.text
		emit position_text
	end
elseif_abi win64
	import "win32_fs.asm" as impl

	// Unified cross-OS aliases
	alias open_ro          = impl.open_ro
	alias open_rw_create   = impl.open_rw_create
	alias open_write_trunc = impl.open_write_trunc
	alias close            = impl.close
	alias read             = impl.read
	alias write            = impl.write
	alias pread            = impl.pread
	alias pwrite           = impl.pwrite
	alias _native_open = impl.native_open
	alias _native_info = impl.native_info
	alias _native_sync_directory = impl.native_sync_directory
	alias _native_append = impl.native_append
	alias seek             = impl.seek
	alias flush            = impl.flush
	alias fdatasync        = impl.fdatasync
	alias ftruncate        = impl.ftruncate
	alias flock            = impl.flock
	alias file_size        = impl.path_file_size
	alias handle_size      = impl.handle_size
	alias remove           = impl.delete
	alias unlink           = impl.delete
	alias delete           = impl.delete
	alias rename           = impl.rename
	alias mkdir            = impl.mkdir
	alias rmdir            = impl.rmdir
	alias getcwd           = impl.getcwd
	alias chdir            = impl.chdir
	alias is_dir           = impl.is_dir
	alias exists           = impl.exists
	alias read_file_buf    = impl.read_file_buf
	alias write_file_all   = impl.write_file_all
	alias mmap_file_ro     = impl.mmap_file_ro
	alias unmap_file_ro    = impl.unmap_file_ro
	alias dir_walk_init    = impl.dir_walk_init
	alias dir_walk_next    = impl.dir_walk_next
	alias dir_walk_close   = impl.dir_walk_close

	// Win32-native exports
	alias open          = impl.open
	alias write_all     = impl.write_all
	alias get_temp_path = impl.get_temp_path
	alias find_first    = impl.find_first
	alias find_next     = impl.find_next
	alias find_close    = impl.find_close

	region text, align=16
		emit impl.text
		emit position_text
	end

	region iat, align=8
		emit impl.iat
	end

	region idt, align=4
		emit impl.idt
	end

	region rdata, align=8
		emit impl.rdata
	end
end

if_abi win64
	contract _callback
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end
else
	contract _callback
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.lr, flags
		stack_max 64
		stack_net 0
	end
end

region position_text, exec, align=16
read_exact_at:
	do
		let mode @ abi.t0
		mode = 0
		tail_invoke _position
	end
write_all_at:
	do
		let mode @ abi.t0
		mode = 1
		tail_invoke _position
	end
_position:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0
		let handle @ abi.s0, span @ abi.s1, offset @ abi.s2, out @ abi.s3, writing @ abi.s4
		if a3 == 0 then
			result = ERR_INVALID
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(request: Transfer), align 16
			handle := a0
			span := a1
			offset := a2
			out := a3
			writing := t0
			t0 = 0
			mem64[out] = t0
			if span == 0 then
				result = ERR_INVALID
				goto .done
			end
			mem64[stack + frame.request + Transfer.handle] = handle
			t0 = mem64[span + Span.data]
			mem64[stack + frame.request + Transfer.span + Span.data] = t0
			t0 = mem64[span + Span.len]
			mem64[stack + frame.request + Transfer.span + Span.len] = t0
			mem64[stack + frame.request + Transfer.offset] = offset
			t0 = 0
			mem64[stack + frame.request + Transfer.transferred] = t0
			mem64[stack + frame.request + Transfer.callback] = t0
			mem64[stack + frame.request + Transfer.limit] = t0
			mem64[stack + frame.request + Transfer.writing] = writing
			addr_stack @a0, frame.request
			invoke transfer
			t0 = mem64[stack + frame.request + Transfer.transferred]
			mem64[out] = t0
			.done:
		end
		ret
	end
transfer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let request @ abi.s0, data @ abi.s1, remaining @ abi.s2, offset @ abi.s3, callback @ abi.s4
		if a0 == 0 then
			result = ERR_INVALID
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(total: u64, writing: u64, limit: u64), outargs 32, align 16
			request := a0
			data = mem64[request + Transfer.span + Span.data]
			remaining = mem64[request + Transfer.span + Span.len]
			offset = mem64[request + Transfer.offset]
			callback = mem64[request + Transfer.callback]
			t0 = mem64[request + Transfer.limit]
			if_abi linux
				movi @t1, 0x7ffff000
			elseif_abi darwin
				movi @t1, 0x7fffffff
			elseif_abi win64
				movi @t1, 0xffffffff
			end
			if t0 == 0 then
				t0 := t1
			elseif t0 >u t1 then
				t0 := t1
			end
			mem64[stack + frame.limit] = t0
			t0 = mem64[request + Transfer.writing]
			mem64[stack + frame.writing] = t0
			t0 = 0
			mem64[request + Transfer.transferred] = t0
			mem64[stack + frame.total] = t0
			if remaining == 0 then
				result = OK
				goto .done
			end
			if data == 0 then
				result = ERR_INVALID
				goto .done
			end
			movi @t0, 0x7fffffffffffffff
			if offset >u t0 then
				result = ERR_RANGE
				goto .done
			end
			t0 -= offset
			if remaining >u t0 then
				result = ERR_RANGE
				goto .done
			end
			t0 = mem64[stack + frame.writing]
			if t0 ~= 0 then
				if callback == 0 then
					a0 = mem64[request + Transfer.handle]
					invoke _native_append
					if result ~= 0 then
						if result >s 0 then
							result = ERR_APPEND
						else
							t0 = ERR_OS
							result += t0
						end
						goto .done
					end
				end
			end
			while remaining ~= 0 do
				a0 = mem64[request + Transfer.handle]
				a1 := data
				a2 := remaining
				t0 = mem64[stack + frame.limit]
				if a2 >u t0 then
					a2 := t0
				end
				a3 := offset
				if callback ~= 0 then
					invoke_ind @callback // advise:contract _callback
				else
					t0 = mem64[stack + frame.writing]
					if t0 == 0 then
						invoke pread
					else
						invoke pwrite
					end
				end
				if result >s 0 then
					t0 = mem64[stack + frame.limit]
					if remaining <u t0 then
						t0 := remaining
					end
					if result >u t0 then
						result = ERR_INVALID
						goto .done
					end
					remaining -= result
					data += result
					offset += result
					t0 = mem64[stack + frame.total]
					t0 += result
					mem64[stack + frame.total] = t0
					mem64[request + Transfer.transferred] = t0
				elseif result == 0 then
					t0 = mem64[stack + frame.writing]
					if t0 == 0 then
						result = ERR_EOF
					else
						result = ERR_ZERO
					end
					goto .done
				else
					t0 = -4
					if result == t0 then
						continue
					end
					if result <s 0 then
						t0 = ERR_OS
						result += t0
					end
					goto .done
				end
			end
			result = OK
			.done:
		end
		ret
	end
open_existing:
open_existing_at:
	do
		let a2 @ abi.arg2
		a2 = 0
		tail_invoke _open
	end
create_new:
create_new_at:
	do
		let a2 @ abi.arg2
		a2 = 1
		tail_invoke _open
	end
open_directory:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a1 := a0
		a0 = CWD
		a2 = 2
		tail_invoke _open
	end
open_directory_at:
	do
		let a2 @ abi.arg2
		a2 = 2
		tail_invoke _open
	end
_open:
	do
		let parent @ abi.arg0, name @ abi.arg1, mode @ abi.arg2, value @ abi.t0, index @ abi.t1, result @ abi.ret0
		if name == 0 then
			result = ERR_INVALID
			ret
		end
		value = mem8[name]
		if value == 0 then
			result = ERR_INVALID
			ret
		end
		index = CWD
		if parent ~= index then
			index = 0
			while value ~= 0 do
				if value == '/' then
					result = ERR_INVALID
					ret
				end
				if value == 92 then
					result = ERR_INVALID
					ret
				end
				index += 1
				value = mem8[name + index]
			end
			if index == 1 then
				value = mem8[name]
				if value == '.' then
					result = ERR_INVALID
					ret
				end
			elseif index == 2 then
				value = mem8[name]
				if value == '.' then
					value = mem8[name + 1]
					if value == '.' then
						result = ERR_INVALID
						ret
					end
				end
			end
		end
		tail_invoke _native_open
	end
file_info:
	do
		let a1 @ abi.arg1, result @ abi.ret0
		if a1 == 0 then
			result = ERR_INVALID
			ret
		end
		tail_invoke _native_info
	end
path_metadata:
	do
		let path @ abi.arg0, out @ abi.arg1, flags_in @ abi.arg2, dest @ abi.arg3
		dest := out
		out := path
		path = CWD
		flags_in = 0
		tail_invoke stat_at
	end
link_metadata:
	do
		let path @ abi.arg0, out @ abi.arg1, flags_in @ abi.arg2, dest @ abi.arg3
		dest := out
		out := path
		path = CWD
		flags_in = NOFOLLOW
		tail_invoke stat_at
	end
stat_at:
	do
		let path @ abi.arg1, options @ abi.arg2, out @ abi.arg3, result @ abi.ret0
		if path == 0 then
			result = ERR_INVALID
			ret
		end
		if out == 0 then
			result = ERR_INVALID
			ret
		end
		if options >u NOFOLLOW then
			result = ERR_INVALID
			ret
		end
		tail_invoke impl.native_stat_at
	end
handle_metadata:
	do
		let out @ abi.arg1, result @ abi.ret0
		if out == 0 then
			result = ERR_INVALID
			ret
		end
		tail_invoke impl.native_fstat
	end
readlink:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a3 := a2
		a2 := a1
		a1 := a0
		a0 = CWD
		tail_invoke readlink_at
	end
readlink_at:
	do
		let path @ abi.arg1, dest @ abi.arg2, capacity @ abi.arg3, result @ abi.ret0
		if path == 0 then
			result = ERR_INVALID
			ret
		end
		if dest == 0 then
			result = ERR_INVALID
			ret
		end
		if capacity == 0 then
			result = ERR_RANGE
			ret
		end
		tail_invoke impl.native_readlink_at
	end
symlink:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		a2 := a1
		a1 = CWD
		a3 = 0
		tail_invoke symlink_at
	end
symlink_at:
	do
		let target_path @ abi.arg0, path @ abi.arg2, options @ abi.arg3, result @ abi.ret0
		if target_path == 0 then
			result = ERR_INVALID
			ret
		end
		if path == 0 then
			result = ERR_INVALID
			ret
		end
		if options >u LINK_DIRECTORY then
			result = ERR_INVALID
			ret
		end
		tail_invoke impl.native_symlink_at
	end
identity_equal:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let second @ abi.s0
		frame save abi.lr, abi.s0, locals(left: FileInfo, right: FileInfo), outargs 32, align 16
			second := a1
			addr_stack @a1, frame.left
			invoke file_info
			if result ~= 0 then
				goto .done
			end
			a0 := second
			addr_stack @a1, frame.right
			invoke file_info
			if result ~= 0 then
				goto .done
			end
			t0 = mem64[stack + frame.left + FileInfo.device]
			t1 = mem64[stack + frame.right + FileInfo.device]
			if t0 ~= t1 then
				result = 0
				goto .done
			end
			t0 = mem64[stack + frame.left + FileInfo.inode]
			t1 = mem64[stack + frame.right + FileInfo.inode]
			if t0 ~= t1 then
				result = 0
				goto .done
			end
			result = 1
			.done:
		end
		ret
	end
sync_directory:
	do
		let handle @ abi.arg0, out @ abi.arg1, result @ abi.ret0, value @ abi.t0
		let saved @ abi.s0
		frame save abi.lr, abi.s0, locals(info: FileInfo), outargs 32, align 16
			saved := handle
			addr_stack @out, frame.info
			invoke file_info
			if result ~= 0 then
				goto .done
			end
			value = mem64[stack + frame.info + FileInfo.kind]
			if value ~= KIND_DIRECTORY then
				result = ERR_INVALID
				goto .done
			end
			handle := saved
			invoke _native_sync_directory
			.done:
		end
		ret
	end
end
