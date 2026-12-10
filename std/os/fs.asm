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

if_abi linux
	import "linux_fs.asm" as impl

	alias pread                   = impl.pread64
	alias pwrite                  = impl.pwrite64
	alias seek                    = impl.lseek
	alias flush                   = impl.fsync
	alias getcwd                  = impl.getcwd
	alias chdir                   = impl.chdir
	alias exists                  = impl.file_exists
	alias mkdirat                 = impl.mkdirat
	alias unlinkat                = impl.unlinkat
	alias renameat2               = impl.renameat2
	alias fdatasync               = impl.fdatasync
	alias pipe2                   = impl.pipe2
	alias read_file_buf           = impl.read_file_buf
	alias write_file_all          = impl.write_file_all
	alias mmap_file_ro            = impl.mmap_file_ro
	alias flock                   = impl.flock
	alias getdents64              = impl.getdents64
	alias readlinkat              = impl.readlinkat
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
	alias mkdir           = impl.mkdir
	alias rmdir           = impl.rmdir
	alias rename          = impl.rename
	alias unlink          = impl.unlink
	alias file_size       = impl.file_size
	alias ftruncate       = impl.ftruncate
	alias stat64          = impl.stat64
	alias fstat64         = impl.fstat64
	alias getdirentries64 = impl.getdirentries64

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
