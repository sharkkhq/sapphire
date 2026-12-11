// std/os/fs.asm — Layer 2: Unified Cross-OS Zero-Byte Filesystem Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> std/os/linux_fs.asm
//   - macOS  (`darwin_a64`)             -> std/os/darwin_fs.asm
//   - Win64  (`win64_x64`, `win64_a64`) -> std/os/win32_fs.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS Aliases (all 5 targets):
//   pread, pwrite, seek, flush
// Plus OS-native exports forwarded directly without thunks.

module_version 1, 0, 0

// ---- Unified Pull-based Iterative DirWalker Structs (Linux & Darwin) ----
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

if_abi linux
	import "linux_fs.asm" as impl

	alias pread                   = impl.pread64
	alias pwrite                  = impl.pwrite64
	alias seek                    = impl.lseek
	alias flush                   = impl.fsync
	alias fdatasync               = impl.fdatasync
	alias flock                   = impl.flock
	alias file_size               = impl.file_size
	alias ftruncate               = impl.ftruncate
	alias mkdir                   = impl.mkdir
	alias rmdir                   = impl.rmdir
	alias unlink                  = impl.unlink
	alias rename                  = impl.rename
	alias openat                  = impl.openat
	alias mkdirat                 = impl.mkdirat
	alias unlinkat                = impl.unlinkat
	alias renameat                = impl.renameat
	alias renameat2               = impl.renameat2
	alias readlinkat              = impl.readlinkat
	alias symlinkat               = impl.symlinkat
	alias mkfifo                  = impl.mkfifo
	alias getcwd                  = impl.getcwd
	alias chdir                   = impl.chdir
	alias exists                  = impl.file_exists
	alias file_exists             = impl.file_exists
	alias pipe2                   = impl.pipe2
	alias read_file_buf           = impl.read_file_buf
	alias write_file_all          = impl.write_file_all
	alias mmap_file_ro            = impl.mmap_file_ro
	alias getdents64              = impl.getdents64
	alias openat2                 = impl.openat2
	alias dir_walk_init           = impl.dir_walk_init
	alias dir_walk_next           = impl.dir_walk_next
	alias dir_walk_close          = impl.dir_walk_close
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

	alias pread           = impl.pread64
	alias pwrite          = impl.pwrite64
	alias seek            = impl.lseek
	alias flush           = impl.fsync
	alias fdatasync       = impl.fdatasync
	alias flock           = impl.flock
	alias mkdir           = impl.mkdir
	alias rmdir           = impl.rmdir
	alias rename          = impl.rename
	alias unlink          = impl.unlink
	alias openat          = impl.openat
	alias mkdirat         = impl.mkdirat
	alias unlinkat        = impl.unlinkat
	alias renameat        = impl.renameat
	alias readlinkat      = impl.readlinkat
	alias symlinkat       = impl.symlinkat
	alias mkfifo          = impl.mkfifo
	alias chdir           = impl.chdir
	alias getcwd          = impl.getcwd
	alias exists          = impl.file_exists
	alias file_exists     = impl.file_exists
	alias file_size       = impl.file_size
	alias ftruncate       = impl.ftruncate
	alias stat64          = impl.stat64 // advise:ignore posix-cruft
	alias fstat64         = impl.fstat64 // advise:ignore posix-cruft
	alias read_file_buf   = impl.read_file_buf
	alias write_file_all  = impl.write_file_all
	alias mmap_file_ro    = impl.mmap_file_ro
	alias getdirentries64 = impl.getdirentries64
	alias dir_walk_init   = impl.dir_walk_init
	alias dir_walk_next   = impl.dir_walk_next
	alias dir_walk_close  = impl.dir_walk_close

	region text, align=16
		emit impl.text
	end
elseif_abi win64
	import "win32_fs.asm" as impl

	alias pread         = impl.pread
	alias pwrite        = impl.pwrite
	alias seek          = impl.seek
	alias flush         = impl.flush
	alias mkdir         = impl.mkdir
	alias rmdir         = impl.rmdir
	alias rename        = impl.rename
	alias delete        = impl.delete
	alias getcwd        = impl.getcwd
	alias chdir         = impl.chdir
	alias exists        = impl.exists
	alias file_size     = impl.file_size
	alias open          = impl.open
	alias close         = impl.close
	alias read          = impl.read
	alias write         = impl.write
	alias write_all     = impl.write_all
	alias is_dir        = impl.is_dir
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
