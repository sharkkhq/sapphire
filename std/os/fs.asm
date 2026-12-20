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
//   dir_walk_init, dir_walk_next, dir_walk_close
// Plus OS-native exports forwarded directly without thunks.

module_version 1, 0, 0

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
	alias pread            = impl.pread64
	alias pwrite           = impl.pwrite64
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
	alias pread            = impl.pread64
	alias pwrite           = impl.pwrite64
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
	alias stat64          = impl.stat64 // advise:ignore posix-cruft
	alias fstat64         = impl.fstat64 // advise:ignore posix-cruft
	alias getdirentries64 = impl.getdirentries64

	region text, align=16
		emit impl.text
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
